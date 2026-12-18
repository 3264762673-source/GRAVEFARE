extends Node3D
## Playback is a pure function of the current shot. Either branch can come
## first. Only the last line confirms both returns, regardless of valve order.

# Start time and duration. The opening reaches zero as the first reply starts.
const CUTS: Dictionary[StringName, Vector2] = {
	&"dark": Vector2(-4.8, 4.8),
	&"heat": Vector2(0.0, 3.9),
	&"asks": Vector2(8.4, 3.5),
	&"down": Vector2(18.0, 3.8),
	&"above": Vector2(18.0, 4.1),
	&"welcome": Vector2(31.0, 3.6),
}

@export_range(0.0, 1.0) var vibration: float = 0.83
@export_range(0.0, 160.0) var recovered_rpm: float = 12.0
@onready var _metal: ShaderMaterial = $Regulator.material_override as ShaderMaterial
@onready var _needle: MeshInstance3D = $Regulator/Needle
@onready var _gear: MeshInstance3D = $Regulator/Flywheel
@onready var _handwheel: MeshInstance3D = $Regulator/Handwheel
@onready var _start: float = _handwheel.rotation.z


## Shared by the gauge and exhaust. X is the shot clock, Y and Z are the
## high and low returns. The line names describe Seven's next destination.
static func flow_at(id: StringName, u: float) -> Vector3:
	var cut: Vector2 = CUTS.get(id, Vector2.ZERO)
	var flow: Vector3
	flow.x = cut.x + cut.y * u
	match id:
		&"down":
			# The high valve stopped the steam on the lower floor.
			flow.y = smoothstep(0.31, 0.76, u)
		&"above":
			# The low valve raised the ramp to the upper gallery.
			flow.z = smoothstep(0.31, 0.76, u)
		&"welcome":
			flow.y = 1.0
			flow.z = 1.0
	return flow


func frame(id: StringName, t: float) -> void:
	var u: float = clampf(t, 0.0, 1.0)
	var flow: Vector3 = flow_at(id, u)
	var seconds: float = flow.x
	var high: float = flow.y
	var low: float = flow.z
	var turn: float = 0.0
	if id in [&"down", &"above"]:
		turn = smoothstep(0.09, 0.64, u)
	elif id == &"welcome":
		turn = 2.0
	var stable: float = minf(low, high)
	var pressure: float = 1.0 - 0.5 * (low + high)
	var shake: float = vibration * pressure * (sin(seconds * 9.7) + sin(seconds * 23.5) * 0.6)
	_needle.rotation.z = deg_to_rad(98.0 - 205.0 * pressure + 3.8 * shake)
	_handwheel.rotation.z = _start + turn * 2.91 + shake * 0.009
	var speed: float = lerpf(0.075, recovered_rpm * TAU / 60.0, stable)
	_gear.rotation.z = -seconds * speed - turn * 1.32
	# The needle mesh points along local +Y. Project into the regulator
	# plane so the shadow follows pressure, vibration and backward seeks.
	var axis: Vector3 = _needle.transform.basis.y
	var pivot: Vector3 = _needle.position
	_metal.set_shader_parameter(&"dial", Vector4(pivot.x, pivot.y, axis.x, axis.y))
	_metal.set_shader_parameter(&"seconds", seconds)
	_metal.set_shader_parameter(&"returns", Vector2(low, high))
