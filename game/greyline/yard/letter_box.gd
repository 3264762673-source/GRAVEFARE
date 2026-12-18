extends Node3D
## The two runners slide over the letters as their corresponding point
## closes. The cart's real movement drives the suspension and the escort lamp.

var pace: float = 0.0
var sealed: Vector2 = Vector2.ZERO
var _goal: Vector2 = Vector2.ZERO
var _prior_pace: float = -1.0
var _received: bool = false
var _fault: bool = false

@onready var _car: D54TransportCart = get_parent() as D54TransportCart
@onready var _key: OmniLight3D = $"../CoreGlow"
@onready var _die_l: MeshInstance3D = $West
@onready var _die_r: MeshInstance3D = $East
@onready var _ink: ShaderMaterial = $Body.material_override


func set_points(west: bool, east: bool, snap: bool) -> void:
	_goal = Vector2(float(west), float(east))
	if snap:
		sealed = _goal
		_received = false
		_ink.set_shader_parameter(&"delivered", 0.0)
		_prior_pace = -1.0
		_pose()


func receive() -> void:
	_received = true
	_ink.set_shader_parameter(&"delivered", 1.0)
	_key.light_color = Color(1.0, 0.81, 0.52)
	_key.light_energy = 1.22


func _process(delta: float) -> void:
	if _received:
		return
	var next: Vector2 = sealed.move_toward(_goal, delta * 3.3)
	if sealed != next:
		sealed = next
		_pose()
	var fault: bool = _car.is_disabled()
	if fault != _fault or absf(_prior_pace - pace) > 0.008:
		_fault = fault
		_prior_pace = pace
		_ink.set_shader_parameter(&"express", pace)
		_ink.set_shader_parameter(&"trouble", float(fault))
		_key.light_energy = 0.54 if fault else lerpf(0.72, 1.12, pace)
		_key.light_color = (
				Color(1.0, 0.24, 0.11) if fault
				else Color(1.0, 0.69, 0.36).lerp(Color(0.45, 0.86, 0.94), pace)
		)
	if _car.is_moving():
		var shake: float = 0.013 * sin(_car.progress_m * 8.35)
		_die_l.position.y = 0.655 + shake
		_die_r.position.y = 0.655 - shake


func _pose() -> void:
	_die_l.position.x = -0.498 + 0.336 * smoothstep(0.0, 1.0, sealed.x)
	_die_r.position.x = 0.498 - 0.336 * smoothstep(0.0, 1.0, sealed.y)
	_ink.set_shader_parameter(&"points", sealed)
