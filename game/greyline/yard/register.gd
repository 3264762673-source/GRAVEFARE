extends Node3D
## Mechanical signal arms and punched glass. The long arms can still be
## read against the skyline with the distant lights culled on mobile.

var raised: Vector2 = Vector2.ZERO
var _goal: Vector2 = Vector2.ZERO
@onready var _body: ShaderMaterial = $Body.material_override
@onready var _west: Node3D = $West
@onready var _east: Node3D = $East
@onready var _left: ShaderMaterial = $West/Arm.material_override
@onready var _right: ShaderMaterial = $East/Arm.material_override


func _ready() -> void:
	_settle()
	set_process(false)


func set_points(west: bool, east: bool, snap: bool) -> void:
	_goal = Vector2(float(west), float(east))
	if snap:
		raised = _goal
		_body.set_shader_parameter(&"delivered", 0.0)
		_settle()
	set_process(raised != _goal)


func _process(delta: float) -> void:
	raised = raised.move_toward(_goal, delta * 2.45)
	_settle()
	if raised == _goal:
		set_process(false)


func _settle() -> void:
	_west.rotation.z = PI + 0.45 - 1.12 * smoothstep(0.0, 1.0, raised.x)
	_east.rotation.z = -0.45 + 1.12 * smoothstep(0.0, 1.0, raised.y)
	_body.set_shader_parameter(&"points", raised)
	_left.set_shader_parameter(&"ready", raised.x)
	_right.set_shader_parameter(&"ready", raised.y)


func receive() -> void:
	_body.set_shader_parameter(&"delivered", 1.0)
