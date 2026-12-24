extends Node3D
## P06 through P14. Metres in the existing breaker frame. Left fingers
## alone use the source rig's centimetres. Everything is seekable.

const Fitting = preload("res://game/induction/cg/reach/transmit.gd")
const DEG := PI / 180.0
const PAD := 4464
const TIP := 1778
const FAN: Array[float] = [-5.0, -1.0, 2.0, 4.0]
const OPEN: Array[Vector3] = [
	Vector3(-4, 3, 2),
	Vector3(4, 13, 3),
	Vector3(9, 21, 5),
	Vector3(16, 30, 15),
]
const REST: Array[Vector3] = [
	Vector3(19, 26, 14),
	Vector3(24, 41, 19),
	Vector3(28, 49, 22),
	Vector3(32, 52, 24),
]
const PRESS: Array[Vector3] = [
	Vector3(37, 49, 23),
	Vector3(31, 49, 21),
	Vector3(39, 49, 26),
	Vector3(43, 49, 23),
]
const PINCH: Array[Vector3] = [
	Vector3(43, 62, 33),
	Vector3(41, 68, 43),
	Vector3(38, 68, 42),
	Vector3(41, 67, 40),
]
# The 29 mm ribbon turns on edge between Thumb3 and Index2. At full
# load the two opposing glove surfaces are 4 mm apart in the die frame.
const FOLD := Vector3(0.101, 0.059, 0)
const PINCH_OFFSET := Vector3(0.105, -0.066, 0.04115)

var _tip: Vector3
var _pad: Vector3
var _joint: int = -1
@onready var _chest: MeshInstance3D = $Chest
@onready var fitting: Fitting = $Transmit
@onready var _cover: Node3D = get_parent()
@onready var _wrist: Node3D = $"../Wrist"
@onready var _palm: Skeleton3D = $"../Wrist/Palm"
@onready var _sleeve: MeshInstance3D = $"../Wrist/Sleeve"
@onready var _rest_sleeve: Transform3D = _sleeve.transform
@onready var _glove: MeshInstance3D = $"../Wrist/Palm/Glove"


func _ready() -> void:
	_chest.material_override = fitting.body
	var raw: PackedVector3Array = _glove.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	_tip = _glove.skin.get_bind_pose(3) * raw[TIP]
	_pad = _glove.skin.get_bind_pose(15) * raw[PAD]


func reset() -> void:
	hide()
	fitting.press(0.0)
	_sleeve.transform = _rest_sleeve


func review_mode(clay: bool) -> void:
	fitting.review_mode(clay)


func _frame(yaw: float, pitch: float, twist: float) -> Basis:
	return (
			Basis(Vector3.UP, yaw * DEG)
			* Basis(Vector3.BACK, pitch * DEG)
			* Basis(Vector3.RIGHT, twist * DEG)
	)


func _span(start: float, top: float, release: float, end: float, t: float) -> float:
	return smoothstep(start, top, t) * (1.0 - smoothstep(release, end, t))


func pose(t: float, eye: Transform3D, actor: Skeleton3D, _gun: Marker3D) -> void:
	show()
	if _joint < 0:
		_joint = actor.find_bone(&"LeftArm")
	var body := Transform3D(Basis(Vector3.UP, eye.basis.get_euler().y), eye.origin)
	var wake: float = smoothstep(13.95, 15.42, t)
	var lean: float = smoothstep(48.75, 51.04, t)
	body.origin.y = lerpf(0.38 + 0.55 * wake - 0.331 * lean, body.origin.y, 0.28)
	body = _cover.transform.affine_inverse() * body
	var draw: float = _span(18.7, 22.63, 25.32, 27.24, t)
	var slip: float = smoothstep(22.63, 23.17, t)
	var answer: float = smoothstep(43.66, 44.57, t)
	var contact: float = _span(27.95, 28.59, 34.565, 34.9, t)
	contact += _span(35.32, 36.09, 40.673, 41.21, t)
	var pressure: float = _span(28.59, 28.74, 34.46, 34.565, t)
	pressure += _span(36.09, 36.37, 40.52, 40.673, t)
	var grip: float = _span(46.69, 47.30, 49.02, 49.52, t)
	var hook: float = _span(45.62, 47.3, 49.21, 50.23, t)
	var close: float = smoothstep(25.56, 28.37, t)
	var handoff: float = smoothstep(49.88, 50.78, t)
	# The close camera sees beyond the forearm on the chest insert.
	# Carry the sleeve back to the left edge, keeping the wrist ring fixed.
	var sleeve_tail := _span(25.32, 26.74, 46.52, 48.72, t)
	_sleeve.transform = _rest_sleeve.scaled(Vector3(1.0 + 0.77 * sleeve_tail, 1.0, 1.0))
	_digits(t, draw, contact, close, grip, hook, handoff)
	var press_pad: Vector3 = (_palm.get_bone_global_pose(15) * _pad) * 0.01
	var fingertip: Vector3 = (_palm.get_bone_global_pose(3) * _tip) * 0.01
	var target: Vector3 = actor.to_global(actor.get_bone_global_pose(_joint).origin)
	var friend: Vector3 = body.affine_inverse() * to_local(target)
	var settle: float = _span(15.02, 15.52, 15.63, 16.96, t)
	var push_up: float = smoothstep(14.42, 15.38, t)
	var breath: float = _span(16.48, 16.90, 16.95, 17.87, t)
	var base := Vector3(-0.228 - 0.067 * wake, 0.1, -0.043 - wake * 0.112)
	base.y += push_up * 0.215 - settle * 0.026 + 0.012 * breath
	var aim: Basis = _frame(66.0 - 5.0 * slip, 6.1 - 3.6 * slip, -20.0 + 12.0 * slip)
	var limit: Vector3 = friend.normalized() * (0.643 - slip * 0.057)
	limit += Vector3(-0.166 - 0.019 * slip, -0.106 - 0.032 * slip, 0.0)
	var socket: Vector3 = base.lerp(body * (limit - aim * fingertip), draw)
	var arm: Basis = _frame(37, 4, 9).slerp(body.basis * _frame(60, 27 + 10 * slip, 9), draw)
	var palm: Basis = _frame(31, -8 + 5 * wake, 14).slerp(body.basis * aim, draw)
	fitting.visible = t >= 25.32 and t < 49.9
	_chest.visible = fitting.visible
	if t >= 25.32:
		var relay: Transform3D = _relay(body, pressure, grip)
		var release: float = smoothstep(49.05, 49.88, t)
		var depart: float = smoothstep(46.01, 47.30, t)
		var gap: float = (1.0 - contact) * (0.022 + 0.018 * answer)
		var push: Vector3 = fitting.shoe.position - _frame(8, -6, 12) * press_pad
		push += Vector3(-0.02 * (1.0 - contact), gap, -0.008 * (1.0 - contact))
		var pinch: Vector3 = fitting.lead.position + FOLD - PINCH_OFFSET
		var handle: Vector3 = push.lerp(pinch, depart)
		handle.y += 0.048 * sin(depart * PI)
		handle.y += 0.052 * _span(26.82, 27.73, 27.97, 28.42, t)
		handle.y += 0.062 * _span(49.02, 49.46, 49.63, 50.24, t)
		var lift: Vector3 = body * Vector3(-0.192, -0.062, -0.372)
		lift = lift.lerp(Vector3(-0.274, 0.186, 0.035), smoothstep(49.81, 50.51, t))
		var support: Vector3 = (relay * handle).lerp(lift, release)
		socket = socket.lerp(support, close)
		socket += body.basis * Vector3(-0.064, 0.09, -0.045) * _span(25.32, 26.80, 26.9, 28.29, t)
		socket += body.basis * Vector3(-0.055, 0.018, -0.018) * _span(49.04, 49.40, 49.52, 49.97, t)
		arm = arm.slerp(body.basis * _frame(6 + 2 * hook, -1 - 4 * hook, 22), close)
		palm = palm.slerp(relay.basis * _frame(8, -6, 12), close)
		arm = arm.slerp(_frame(48, 2, 9), release)
		palm = palm.slerp(_frame(31, -5, 15), release)
	if handoff > 0.0:
		palm = palm.slerp((_wrist.basis * _palm.basis).orthonormalized(), handoff)
		arm = arm.slerp(_wrist.basis, handoff)
		socket = socket.lerp(_wrist.position, handoff)
	_wrist.transform = Transform3D(arm, socket)
	_palm.basis = (arm.transposed() * palm).scaled(Vector3.ONE * 0.01)


func _relay(body: Transform3D, pressure: float, grip: float) -> Transform3D:
	# This local frame belongs to the sternum, never to the camera or wrist.
	# The plunger travels back and down into the upper slope of the cuirass.
	var up := Vector3(0.0, 0.68, 0.73).normalized()
	var frame := Basis(up, Vector3.LEFT.cross(up), Vector3.LEFT)
	var mount := body * Transform3D(frame, Vector3(-0.063, -0.32, -0.147))
	_chest.transform = mount
	fitting.transform = mount
	fitting.press(pressure)
	var strap := fitting.transform * fitting.lead.transform
	var top := strap.affine_inverse() * (mount * Vector3(0.239, -0.02, 0.071))
	fitting.web(fitting.sling, Vector3(0.058, 0, 0), Vector3(0.134, 0.0, 0.017), top)
	fitting.sling.set_shader_parameter(&"fold", FOLD)
	fitting.sling.set_shader_parameter(&"grip", grip)
	var chest := fitting.transform * fitting.tail.transform
	var waist := chest.affine_inverse() * (mount * Vector3(-0.250, -0.100, -0.005))
	fitting.web(fitting.chest, Vector3(0.082, 0, 0), Vector3(0.138, -0.029, 0.0), waist)
	return fitting.transform


func _bend(index: int, rotation: Quaternion, fade: float) -> void:
	if fade > 0.0:
		rotation = rotation.slerp(_palm.get_bone_pose_rotation(index), fade)
	_palm.set_bone_pose_rotation(index, rotation)


func _digits(
		t: float,
		draw: float,
		touch: float,
		close: float,
		grip: float,
		hook: float,
		fade: float
) -> void:
	var strain: float = _span(22.63, 23.05, 25.32, 25.97, t)
	var inhale: float = 0.55 + 0.45 * cos(2.38 * t)
	for digit: int in 4:
		var lag: float = 0.079 * digit
		var extend: float = _span(18.7 + lag, 22.26 + lag, 25.32 + lag, 26.21 + lag, t)
		var angles: Vector3 = REST[digit].lerp(OPEN[digit], extend)
		angles += Vector3(3, 5, 3) * strain + Vector3(0.44, 0.81, 0.3) * inhale
		var open: float = _span(41.4 + lag, 42.84 + lag, 43.66, 44.59, t)
		var hold: Vector3 = REST[digit].lerp(PRESS[digit], 0.65 + touch * 0.35 - 0.55 * open)
		angles = angles.lerp(hold, close)
		angles = angles.lerp(PINCH[digit], grip)
		var fan: float = FAN[digit] * (1.0 + draw)
		if digit == 0:
			fan = lerpf(fan, -7.0, close)
			fan = lerpf(fan, -12.0, grip)
		var i: int = 1 + 3 * digit
		var root := Quaternion(Vector3.UP, fan * DEG)
		_bend(i, root * Quaternion(Vector3.BACK, -angles.x * DEG), fade)
		_bend(i + 1, Quaternion(Vector3.BACK, -angles.y * DEG), fade)
		_bend(i + 2, Quaternion(Vector3.BACK, -angles.z * DEG), fade)
	var rest := Vector3(-44 - 12 * draw, 9 - 8 * draw, 43 - 13 * draw)
	var lift: float = (1.0 - touch) * (1.0 - hook)
	var turn: Vector3 = rest.lerp(Vector3(-56, 15 * lift, 35), close)
	turn.x = lerpf(turn.x, -42.84, grip)
	_bend(13, _frame(turn.x, turn.y, turn.z).get_rotation_quaternion(), fade)
	_bend(14, Quaternion(Vector3.BACK, (-30 + 6 * lift + 16 * draw) * DEG), fade)
	_bend(15, Quaternion(Vector3.BACK, (-13 + 4 * lift + 5 * draw) * DEG), fade)
