extends MultiMeshInstance3D
## Condensate at a fixed Burst elbow. Resolve a real landing once, then
## advance only a small local clock. The mission owns the floor and pause.

# Same bore and lip dimensions as burst() in tools/field/breakage.py.
const AXIS := Vector3(-.78, -.68, .31)
const MOUTH := Vector3(1.24, .06, .45)
const LENGTH := 1.06
const BORE := .218
const RANGE := 8.0
const FULL := 1 + 12 + 16 * 4
const REDUCED := 1 + 12 + 8 * 4

@export_node_path("MeshInstance3D") var outlet: NodePath
@export var reflection := Color(.486, .738, .83)
var _water: ShaderMaterial
var _elapsed: float = 0.0
var _preset: StringName
var _bound := false


func _ready() -> void:
	set_process(false)
	set_physics_process(false)
	process_mode = Node.PROCESS_MODE_PAUSABLE
	if DisplayServer.get_name() == "headless" or OS.has_feature("dedicated_server"):
		return
	var director := EffectsDirector.find(self)
	if director == null:
		return
	_water = material_override as ShaderMaterial
	director.quality_changed.connect(_quality)
	_quality(director.quality_level, director.budget_scale)


func _quality(tier: StringName, _budget: float) -> void:
	_preset = tier
	if not _bound:
		# On Web, resolve the static landing while the loading cover is up.
		# Only the one-off query can run during pause. Never advance water.
		if OS.has_feature("web"):
			process_mode = Node.PROCESS_MODE_ALWAYS if tier != &"low" else Node.PROCESS_MODE_PAUSABLE
		set_physics_process(tier != &"low")
		return
	visible = tier != &"low"
	set_process(visible)
	visibility_range_end = 27.0 if tier == &"high" else 18.0
	multimesh.visible_instance_count = FULL if tier == &"high" else REDUCED
	_water.set_shader_parameter(&"reach", visibility_range_end - 1.0)


func _physics_process(_delta: float) -> void:
	set_physics_process(false)
	process_mode = Node.PROCESS_MODE_PAUSABLE
	_resolve_landing()
	# A freshly entered world may not have registered its static floor yet.
	# Retain the original first live tick as a fallback in that case.
	if not _bound and get_tree().paused:
		set_physics_process(true)


func _resolve_landing() -> void:
	var face := get_node_or_null(outlet) as MeshInstance3D
	if face == null or not face.is_inside_tree():
		return
	var axis := AXIS.normalized()
	var down := Vector3.DOWN.slide(axis).normalized()
	var start := face.to_global(MOUTH + axis * LENGTH + down * BORE * .8)
	var direction := (face.global_basis * axis) * Vector3(1, 0, 1)
	var fall_line := start + direction.normalized() * .325
	# Keep off moving doors and lift platforms. A missing catchment is dry.
	var ray := PhysicsRayQueryParameters3D.create(fall_line, fall_line + Vector3.DOWN * RANGE, 1)
	var hit := get_world_3d().direct_space_state.intersect_ray(ray)
	if hit.is_empty() or not hit.collider is StaticBody3D or hit.normal.y < .999:
		return
	var floor_point: Vector3 = hit.position
	var height := start.y - floor_point.y
	if height < .72 or height > RANGE:
		return
	global_transform = Transform3D(Basis.IDENTITY, floor_point + Vector3.UP * .014)
	custom_aabb = AABB(Vector3(-1.35, -.06, -1.35), Vector3(2.70, height + .31, 2.70))
	_water.set_shader_parameter(&"source", start - global_position)
	_water.set_shader_parameter(&"reflection", reflection)
	# All instances share the same frame. INSTANCE_ID supplies each fall,
	# secondary splash and ripple without any per-drop allocation.
	multimesh.instance_count = FULL
	for i in FULL:
		multimesh.set_instance_transform(i, Transform3D.IDENTITY)
	_bound = true
	_quality(_preset, 1.0)


func _process(delta: float) -> void:
	# The shader uses a two-second cycle, including the randomized sleep.
	_elapsed = fposmod(_elapsed + delta, 24.0)
	_water.set_shader_parameter(&"elapsed", _elapsed)
