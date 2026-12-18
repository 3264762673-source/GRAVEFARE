extends Node
## Lesson-only styling of the inherited cues. The original components still
## own their visibility, light pulses, hit footprints and lifetime.

const ARC := preload("res://effects/field_warning/side_arc.gdshader")
const FOOTPRINT := preload("res://effects/field_warning/footprint.gdshader")
const WING_SEAL := preload("res://effects/field_warning/WingSeal.tres")
const GROUND_SCENE := "res://game/v2/enemies/XenoBruteWarning.tscn"
const GLOW_SCENE := "res://game/v2/combat/TelegraphGlow.tscn"
const CORE_SCENE := "res://effects/v2_defence/BloaterCoreGlow.tscn"

@export_range(0.48, 1.2, 0.01) var radius: float = 0.66
@export_range(0.0, 1.5, 0.05) var light_energy: float = 0.75
@export var marker_only: bool = false
@onready var _actor: Enemy = get_parent() as Enemy

var _ring: MeshInstance3D
var _arc: ShaderMaterial
var _start: float
var _span: float


func _ready() -> void:
	set_process(false)
	_actor.child_entered_tree.connect(_on_effect)
	if marker_only:
		return
	var core: Node3D = _actor.get_node_or_null(^"Model/CoreBone/Core") as Node3D
	if core != null:
		core.child_entered_tree.connect(_on_core)
		# The blast circle is a sibling of the creature. Bind only our own
		# circle once the original warning has identified its owner.
		_actor.get_parent().child_entered_tree.connect(_on_sibling)


func _on_effect(effect: Node) -> void:
	if effect.scene_file_path == GROUND_SCENE and not marker_only:
		_style_floor(effect)
	elif effect.scene_file_path == GLOW_SCENE:
		# Keep the original visibility owner. Do not edit the box or its
		# material, both shared with the campaign. The new quad owns its ink.
		var marker: MeshInstance3D = effect.get_node(^"Marker") as MeshInstance3D
		marker.set_surface_override_material(0, null)
		marker.mesh = WING_SEAL
		marker.extra_cull_margin = 0.7
		if marker_only:
			return
		effect.set(&"light_energy", light_energy)
		var light: OmniLight3D = effect.get_node(^"GlowLight") as OmniLight3D
		light.omni_range = 1.65
		light.light_specular = 0.25
		light.distance_fade_enabled = true
		light.distance_fade_begin = 12.0
		light.distance_fade_length = 6.0
		_ring = effect.get_node(^"Ring") as MeshInstance3D
		# Leave the inherited surface material intact for the glow controller.
		_arc = ShaderMaterial.new()
		_arc.shader = ARC
		_ring.material_override = _arc
		_ring.extra_cull_margin = 0.75
		_ring.visibility_changed.connect(_ring_changed)


func _ring_changed() -> void:
	var active: bool = _ring.is_visible_in_tree() and _actor.telegraph_kind() != &""
	set_process(active)
	if active:
		_start = _actor._state_time
		_span = maxf(_actor.windup_time, 0.01)
		var evade: bool = _actor.telegraph_kind() == &"unblockable"
		# Only the cross-body sweep needs room for its lowered shoulder.
		# The inherited footprint still describes the affected area.
		var reach: float = radius * (1.16 if _actor.state == &"sweep" else 1.0)
		_arc.set_shader_parameter(&"radius", reach)
		_arc.set_shader_parameter(&"evade", evade)
		_arc.set_shader_parameter(&"progress", 0.0)


func _process(_delta: float) -> void:
	# Hit-stop freezes this clock. The charge can keep its cue after launch.
	var t: float = clampf((_actor._state_time - _start) / _span, 0.0, 1.0)
	var committed: bool = _actor.state in [&"charge", &"attack", &"lunge"]
	_arc.set_shader_parameter(&"progress", 1.0 if committed else t)


## Project the luminous wings without blocking the entire floor between
## them. The envelope includes the opening and the last flare of side_arc.
func reserve_arcs(camera: Camera3D, blocks: Array[Rect2]) -> void:
	if not is_processing() or _ring == null or not _ring.is_visible_in_tree():
		return
	var centre: Vector3 = _ring.global_position
	var forward: Vector3 = camera.global_position - centre
	forward.y = 0.0
	if forward.length_squared() < 0.0001:
		return
	var reach: float = _arc.get_shader_parameter(&"radius")
	forward = forward.normalized() * reach
	var side: Vector3 = forward.cross(Vector3.UP)
	for signum: float in [-1.0, 1.0]:
		var inner: Vector3 = centre + side * (0.69 * signum)
		var outer: Vector3 = centre + side * (1.12 * signum)
		var first: bool = true
		var band := Rect2()
		for edge: Vector3 in [inner, outer]:
			for depth: float in [-0.56, 0.72]:
				var p: Vector3 = edge + forward * depth
				if camera.is_position_behind(p):
					continue
				var at: Vector2 = camera.unproject_position(p)
				if first:
					band.position = at
					first = false
				else:
					band = band.expand(at)
		if not first:
			blocks.append(band.grow(8.0))


func _on_core(effect: Node) -> void:
	if effect.scene_file_path == CORE_SCENE:
		# The body already has a local light. Confine the extra animated
		# billboard to the nucleus and avoid a second overlapping point light.
		var glint: MeshInstance3D = effect.get_node(^"Core") as MeshInstance3D
		glint.scale = Vector3.ONE * 0.33
		(effect.get_node(^"Light") as OmniLight3D).visible = false


func _on_sibling(node: Node) -> void:
	if node.scene_file_path == GROUND_SCENE:
		var warning: Node3D = node as Node3D
		warning.visibility_changed.connect(_claim_blast.bind(warning))


func _claim_blast(warning: Node3D) -> void:
	if warning.visible and warning.get(&"follow") == _actor:
		_style_floor(warning)
		warning.visibility_changed.disconnect(_claim_blast.bind(warning))


func _style_floor(warning: Node) -> void:
	# This material is local to each V2 warning and cached by its script.
	# Swap just its shader, preserving the geometry and all future updates.
	var mesh: MeshInstance3D = warning.get_node(^"Mesh") as MeshInstance3D
	var mat: ShaderMaterial = mesh.material_override as ShaderMaterial
	mat.shader = FOOTPRINT
	mat.set_shader_parameter(&"color", warning.get(&"color"))
