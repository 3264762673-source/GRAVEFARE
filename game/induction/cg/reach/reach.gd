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
@onready var fitting: Fitting = $Transmit
@onready var _cover: Node3D = get_parent()
@onready var _wrist: Node3D = $"../Wrist"
@onready var _palm: Skeleton3D = $"../Wrist/Palm"
@onready var _glove: MeshInstance3D = $"../Wrist/Palm/Glove"


func _ready() -> void:
	var raw: PackedVector3Array = _glove.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	_tip = _glove.skin.get_bind_pose(3) * raw[TIP]
	_pad = _glove.skin.get_bind_pose(15) * raw[PAD]


func reset() -> void:
	hide()
	fitting.press(0.0)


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


func pose(t: float, eye: Transform3D, actor: Skeleton3D, gun: Marker3D) -> void:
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
	var load: float = _span(47.3, 48.54, 49.02, 49.69, t)
	var hook: float = _span(45.62, 47.3, 49.21, 50.23, t)
	var close: float = smoothstep(26.24, 28.37, t)
	var handoff: float = smoothstep(49.88, 50.78, t)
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
	fitting.visible = t >= 25.32 and t < 50.7
	if t >= 25.32:
		var relay: Transform3D = _relay(t, body, gun, answer, pressure, grip, load)
		var release: float = smoothstep(49.08, 49.69, t)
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
		arm = arm.slerp(body.basis * _frame(26 + 12 * hook, 22 - 8 * hook, 14), close)
		palm = palm.slerp(relay.basis * _frame(8, -6, 12), close)
		arm = arm.slerp(_frame(48, 2, 9), release)
		palm = palm.slerp(_frame(31, -5, 15), release)
	if handoff > 0.0:
		palm = palm.slerp((_wrist.basis * _palm.basis).orthonormalized(), handoff)
		arm = arm.slerp(_wrist.basis, handoff)
		socket = socket.lerp(_wrist.position, handoff)
	_wrist.transform = Transform3D(arm, socket)
	_palm.basis = (arm.transposed() * palm).scaled(Vector3.ONE * 0.01)


func _relay(
		t: float,
		body: Transform3D,
		gun: Marker3D,
		answer: float,
		pressure: float,
		grip: float,
		load: float
) -> Transform3D:
	var raise: float = smoothstep(25.97, 28.34, t)
	var lower: float = smoothstep(35.56, 40.42, t)
	var hear: float = smoothstep(44.1, 46.35, t)
	var stow: float = smoothstep(49.27, 50.38, t)
	var breathe: float = 0.0028 * sin((t - 27.0) * 1.95)
	var seated := Vector3(-0.207 + 0.019 * hear, -0.2 - 0.102 * lower + 0.112 * hear, -0.376)
	seated.y += breathe - 0.004 * pressure - 0.012 * answer
	seated += Vector3(-0.022, 0.028, 0.049) * load
	var origin := Vector3(-0.237, -0.412, -0.096).lerp(seated, raise)
	origin = origin.lerp(Vector3(-0.296, -0.239, 0.013), stow)
	origin.y = maxf(origin.y, 0.115 - body.origin.y)
	var orientation: Basis = _frame(8 - 7 * hear + 5 * load, -4.3 * load, 25 - 4 * lower + 4 * hear)
	fitting.transform = body * Transform3D(orientation, origin)
	fitting.press(pressure)
	var strap: Transform3D = fitting.transform * fitting.lead.transform
	# The lower continuation disappears below the frame on the existing
	# Support ray, before it would meet the breaker or the camera near plane.
	var support: Vector3 = to_local(gun.global_position)
	var exit: Vector3 = body.origin.lerp(
			support,
			minf(0.5, (body.origin.y - 0.079) / (body.origin.y - support.y))
	)
	var end: Vector3 = strap.affine_inverse() * exit
	fitting.web(fitting.sling, Vector3(0.088, 0, 0), end * 0.8 + Vector3(0.02, -0.022, 0), end)
	fitting.sling.set_shader_parameter(&"fold", FOLD)
	fitting.sling.set_shader_parameter(&"grip", grip)
	var chest: Transform3D = fitting.transform * fitting.tail.transform
	var near: Vector3 = chest.affine_inverse() * (body * Vector3(-0.343, -0.155, 0.022))
	fitting.web(fitting.chest, Vector3(0.083, 0, 0), near * 0.78 + Vector3(0.037, -0.008, 0), near)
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
