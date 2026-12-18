extends Node3D
## Ground warning under a red brute attack (docs/design_v2.md §16.2): a fan for the sweep, a
## straight strip for the charge and a circle for the boss slam. Presentation only; the brute owns
## the hit test. D40-FX may replace the look; keep show_* / hide_warning / warning_state.
## D54-VFX look (xeno_brute_warning.gdshader): crisp border at the real range, low-alpha fill and
## chevrons (effects/d54/textures/hazard_chevron.png) scrolling toward the attack direction.
## `hidden_at_physics_frame` records when the warning went away (checks compare it with the hit).

@export var color: Color = Color(1.0, 0.22, 0.05, 1.0)
## Metres above the owner's feet (avoids z-fighting with the floor).
@export var height: float = 0.06
@export var pulse_hz: float = 6.0

var shape: StringName = &""
## While unlocked the warning follows the owner's position and yaw every frame.
var follow: Node3D
var locked: bool = false
## Engine.get_physics_frames() of the last hide_warning() (-1 = never hidden).
var hidden_at_physics_frame: int = -1
var _seconds: float = 1.0
var _t: float = 0.0
var _size: Vector2 = Vector2.ONE
var _material: ShaderMaterial

@onready var mesh: MeshInstance3D = $Mesh


func _ready() -> void:
	top_level = true
	visible = false
	_material = mesh.material_override as ShaderMaterial
	set_process(false)
	# D54-VFX: the warning ends on the frame its owner's attack resolves (the charge strip used to
	# linger while the brute finished its run after the hit).
	var bus: Node = get_node_or_null(^"/root/CombatEvents")
	if bus != null and bus.has_signal(&"enemy_attack"):
		bus.connect(&"enemy_attack", _on_enemy_attack)


func _on_enemy_attack(enemy: Node3D, _attack_id: StringName) -> void:
	if visible and enemy != null and enemy == follow:
		hide_warning()


func show_fan(owner_node: Node3D, radius: float, half_angle: float, seconds: float) -> void:
	_begin(&"fan", owner_node, seconds, Vector2(radius, radius))
	mesh.transform = Transform3D(Basis.from_scale(Vector3(radius, 1.0, radius)), Vector3.ZERO)
	_material.set_shader_parameter(&"shape_id", 0)
	_material.set_shader_parameter(&"half_angle", half_angle)
	_material.set_shader_parameter(&"world_size", radius * 2.0)


func show_line(owner_node: Node3D, length: float, width: float, seconds: float) -> void:
	_begin(&"line", owner_node, seconds, Vector2(width, length))
	(
			mesh.transform
	) = Transform3D(
			Basis.from_scale(Vector3(width * 0.5, 1.0, length * 0.5)),
			Vector3(0.0, 0.0, -length * 0.5)
	)
	_material.set_shader_parameter(&"shape_id", 1)
	_material.set_shader_parameter(&"world_size", maxf(width, 0.5))
	_material.set_shader_parameter(&"chevron_tiles", Vector2(1.0, maxf(1.0, length / maxf(width, 0.5))))


func show_circle(owner_node: Node3D, radius: float, seconds: float) -> void:
	_begin(&"circle", owner_node, seconds, Vector2(radius, radius))
	mesh.transform = Transform3D(Basis.from_scale(Vector3(radius, 1.0, radius)), Vector3.ZERO)
	_material.set_shader_parameter(&"shape_id", 2)
	_material.set_shader_parameter(&"world_size", radius * 2.0)


## Stop following the owner (the charge strip stays on the ground while the brute runs it).
func lock() -> void:
	locked = true


func hide_warning() -> void:
	if visible:
		hidden_at_physics_frame = Engine.get_physics_frames()
	shape = &""
	visible = false
	set_process(false)


## {"shape": StringName, "visible": bool, "size": Vector2 (radius or width/length), "progress": float}.
func warning_state() -> Dictionary:
	return {
		"shape": shape,
		"visible": visible,
		"size": _size,
		"progress": clampf(_t / maxf(_seconds, 0.01), 0.0, 1.0),
	}


func _begin(kind: StringName, owner_node: Node3D, seconds: float, size: Vector2) -> void:
	shape = kind
	follow = owner_node
	locked = false
	_seconds = maxf(seconds, 0.05)
	_t = 0.0
	_size = size
	_material.set_shader_parameter(&"color", color)
	_material.set_shader_parameter(&"progress", 0.0)
	_material.set_shader_parameter(&"chevron_tiles", Vector2(2.0, 3.0))
	_follow_owner()
	visible = true
	set_process(true)


func _follow_owner() -> void:
	if follow == null or not is_instance_valid(follow):
		return
	var at := follow.global_position + Vector3(0.0, height, 0.0)
	global_transform = Transform3D(Basis(Vector3.UP, follow.global_rotation.y), at)


func _process(delta: float) -> void:
	_t += delta
	if not locked:
		_follow_owner()
	_material.set_shader_parameter(&"progress", clampf(_t / _seconds, 0.0, 1.0))
	_material.set_shader_parameter(&"pulse", 0.5 + 0.5 * sin(_t * TAU * pulse_hz))
