extends "res://game/induction/cg/knock_study.gd"
## Isolated E11 performance. The inherited South Bank study supplies the
## approved left glove, seal, bracer, review cameras and independent probe.
## No instance of this scene or its cameras is attached to the live cart.

const CURLED: Array[Vector3] = [
	Vector3(30, 43, 20),
	Vector3(19, 30, 16),
	Vector3(20, 31, 15),
	Vector3(26, 32, 15),
]
const OPEN: Array[Vector3] = [
	Vector3(-7.96, 6, 21),
	Vector3(-6.35, 8, 1),
	Vector3(-1.6, 6, 2),
	Vector3(4, 6, 2),
]
const SPREAD: Array[float] = [-4.0, -1.0, 1.0, 3.0]
const RAIL = preload("res://game/greyline/dawn/cg/rail_reply.gd")
const LIFT := 0.154
const UNFURL := 1.180
const SUPPORTED := 1.743

var _tip_points: PackedVector3Array
var _heel_points: PackedVector3Array
var _mapped: PackedVector3Array

@onready var rail: Node3D = $"../SeatRail/RailReply"


func _ready() -> void:
	super._ready()
	$Plate.hide()
	$Impact/Drops.hide()
	# Populate the original skin arrays once. South Bank hardware is hidden.
	super.contact_snapshot()
	_hardware.clear()
	for i: int in _points.size():
		if _weights[i * 4] < 0.99999:
			continue
		var index: int = _indices[i * 4]
		if index == 3:
			_tip_points.append(_glove.skin.get_bind_pose(3) * _points[i])
		elif index == 0:
			_heel_points.append(_points[i])
	_mapped.resize(_tip_points.size())
	# The hand root is precisely the cap's upper face in cart coordinates.
	transform = rail.get_parent().transform * rail.transform
	sample(0.0)


func sample(t: float) -> void:
	_clock = t
	var up: float = smoothstep(LIFT, 0.419, t)
	var gather: float = smoothstep(0.613, 0.969, t)
	var lift: float = 0.027 * (1.0 - _stroke(0.0, RAIL.FIRST, t))
	lift += (0.024 * up + 0.008 * gather) * (1.0 - _stroke(0.978, RAIL.SECOND, t))
	var spring: float = lift / 0.032
	var open: float = smoothstep(UNFURL, SUPPORTED, t)
	_fingers(t, spring, open)
	var pitch: float = (-5.0 - 14.47 * open + 5.0 * spring) * DEG
	var roll: float = (12.0 - 5.5 * open - 1.7 * spring) * DEG
	var rearward: float = smoothstep(0.11, 0.44, t) - smoothstep(0.5, 1.06, t)
	var yaw: float = 0.17 - 0.048 * rearward
	var attitude: Basis = Basis(Vector3.UP, yaw) * Basis(Vector3.BACK, pitch)
	attitude *= Basis(Vector3.RIGHT, roll)
	var tip: Vector3 = _footprint(attitude)
	var anchor: Vector3 = (
			rail.contact.position
			+ Vector3(-0.008 * spring, lift, -0.009 * rearward * spring)
	)
	var pivot: Vector3 = anchor - tip
	# The nose points along cart -Z. A sleeve lag toward cart +Z is
	# negative local Z here. Once the heel lands the elbow can still yield.
	var tug: float = 0.116 * rearward + 0.09 * smoothstep(1.12, 1.56, t)
	tug -= 0.043 * smoothstep(1.57, 1.9, t)
	var arm := Basis(Vector3.UP, 0.27 - tug)
	arm *= Basis(Vector3.BACK, (-10.4 + 2.3 * open + 1.8 * spring) * DEG)
	arm *= Basis(Vector3.RIGHT, 9.0 * DEG)
	_wrist.transform = Transform3D(arm, pivot)
	_palm.basis = (arm.transposed() * attitude).scaled(Vector3.ONE * 0.01)
	_phase = _moment(t)
	$Impact.visible = _impacts
	if _impacts:
		_shadows(anchor, pivot, open)


func _moment(t: float) -> String:
	if t < RAIL.FIRST:
		return "down_1"
	if t < LIFT:
		return "contact_1"
	if t < 0.978:
		return "release"
	if t < RAIL.SECOND:
		return "down_2"
	if t < UNFURL:
		return "contact_2"
	return "flatten" if t < SUPPORTED else "palm"


func _fingers(t: float, spring: float, s: float) -> void:
	# The index stays on the rail through the second transfer. The
	# remaining fingers relax in order before their heel takes weight.
	for finger: int in 4:
		var delay: float = 0.034 * float(finger)
		var relax: float = smoothstep(0.16 + delay, 0.48 + delay, t)
		relax *= 1.0 - smoothstep(0.72 + delay, 1.08, t)
		var angle: Vector3 = CURLED[finger].lerp(OPEN[finger], s)
		angle += Vector3(-0.4, 2.0, 2.9) * spring + Vector3(0, -3.7, -4.0) * relax
		var fan: float = lerpf(FAN[finger], SPREAD[finger], s)
		var base: int = 1 + finger * 3
		var mcp := Quaternion(Vector3.UP, fan * DEG)
		mcp *= Quaternion(Vector3.BACK, -angle.x * DEG)
		_palm.set_bone_pose_rotation(base, mcp)
		_palm.set_bone_pose_rotation(base + 1, Quaternion(Vector3.BACK, -angle.y * DEG))
		_palm.set_bone_pose_rotation(base + 2, Quaternion(Vector3.BACK, -angle.z * DEG))
	var thumb := Quaternion(Vector3.UP, (-56.0 + 5.0 * s) * DEG)
	thumb *= Quaternion(Vector3.BACK, (45.0 - 21.0 * s - 4.0 * spring) * DEG)
	thumb *= Quaternion(Vector3.RIGHT, (72.0 - 4.0 * s) * DEG)
	_palm.set_bone_pose_rotation(13, thumb)
	_palm.set_bone_pose_rotation(14, Quaternion(Vector3.BACK, (-21.0 - s) * DEG))
	_palm.set_bone_pose_rotation(15, Quaternion(Vector3.BACK, (-26.0 + 8.0 * s) * DEG))


func _footprint(attitude: Basis) -> Vector3:
	# Use the exact minimum height for support. Weight the tiny rolling
	# patch horizontally so a change of mesh facet cannot pop the wrist.
	var distal: Transform3D = _palm.get_bone_global_pose(3)
	var bottom: float = INF
	for i: int in _tip_points.size():
		var point: Vector3 = attitude * (distal * _tip_points[i]) * 0.01
		_mapped[i] = point
		bottom = minf(bottom, point.y)
	var total: float = 0.0
	var centre: Vector3 = Vector3.ZERO
	for point: Vector3 in _mapped:
		var w: float = exp((bottom - point.y) / 0.0002)
		centre += w * point
		total += w
	centre /= total
	centre.y = bottom
	return centre


func _shadows(tip: Vector3, pivot: Vector3, open: float) -> void:
	_patch.position = Vector3(tip.x, 0.00028, tip.z)
	_patch.scale = Vector3(0.88, 1.0, 0.97)
	_patch.material_override.set_shader_parameter(
			&"density",
			lerpf(0.81, 0.08, smoothstep(0.0, 0.032, tip.y))
	)
	_shade.position = Vector3(maxf(pivot.x + 0.049, -0.064), 0.0002, pivot.z)
	_shade.scale = Vector3(1.46, 1.0, 2.3)
	_shade.material_override.set_shader_parameter(&"density", 0.15 + 0.57 * open)


func contact_snapshot() -> Dictionary:
	var s: Dictionary = super.contact_snapshot()
	var heel: Vector3 = _bottom(_heel_points, _wrist.transform * _palm.transform)
	s["palm_mm"] = heel.y * 1000.0
	s["palm_local"] = heel
	s["wrist_local"] = _wrist.position
	s["drops"] = rail.water.visible_instance_count
	s["warmth"] = rail.warmth
	return s
