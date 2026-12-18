extends Node3D
## Dialogue only. The existing actor drives the wrist. A second, local skeleton
## opens the fingers independently, without adding tracks to the shared clips.

const Passenger = preload("res://game/greyline/through/passenger_detail.gd")
const ORIGINAL_BODY: ArrayMesh = preload("res://assets/models/FieldRegalia/performer.res")
const ORIGINAL_GEAR: ArrayMesh = preload("res://assets/models/Spanwatch/Fittings.res")

# Normalized line time, extension, thumb release and fan. Endpoints match
# between the three consecutive shots in the last carriage.
const LINES: Dictionary[StringName, Array] = {
	&"promise": [
		Vector4(0, 0, 0, 0),
		Vector4(0.18, 0.06, 0.10, 0.02),
		Vector4(0.31, 0.02, 0.29, 0.06),
		Vector4(0.46, 0.71, 0.78, 0.64),
		Vector4(0.51, 0.67, 0.76, 0.58),
		Vector4(0.66, 0.96, 0.94, 0.86),
		Vector4(0.75, 0.78, 0.83, 0.73),
		Vector4(0.91, 0.10, 0.17, 0.06),
		Vector4(0.96, 0, 0, 0),
	],
	&"window": [
		Vector4(0, 0, 0, 0),
		Vector4(0.10, 0.04, 0.21, 0.03),
		Vector4(0.24, 0.34, 0.54, 0.22),
		Vector4(0.35, 0.07, 0.19, 0.04),
		Vector4(0.45, 0.07, 0.19, 0.04),
		Vector4(0.58, 0.36, 0.59, 0.21),
		Vector4(0.69, 0.73, 0.78, 0.47),
		Vector4(0.76, 0.46, 0.53, 0.29),
		Vector4(0.80, 0.46, 0.53, 0.29),
		Vector4(0.88, 0.54, 0.65, 0.44),
		Vector4(0.965, 0, 0, 0),
	],
	&"late": [
		Vector4(0, 0, 0, 0),
		Vector4(0.17, 0.05, 0.11, 0.03),
		Vector4(0.29, 0.26, 0.46, 0.18),
		Vector4(0.43, 0.93, 0.85, 0.87),
		Vector4(0.54, 0.69, 0.71, 0.64),
		Vector4(0.65, 0.61, 0.67, 0.52),
		Vector4(0.84, 0.13, 0.29, 0.06),
		Vector4(0.95, 0, 0, 0),
	],
	&"here": [
		Vector4(0, 0, 0, 0),
		Vector4(0.24, 0.08, 0.12, 0.03),
		Vector4(0.36, 0.13, 0.39, 0.09),
		Vector4(0.53, 0.62, 0.78, 0.45),
		Vector4(0.69, 1, 1, 0.97),
		Vector4(0.79, 0.91, 0.90, 0.74),
		Vector4(0.93, 0.80, 0.74, 0.58),
	],
	&"ticket": [
		Vector4(0, 0.80, 0.74, 0.58),
		Vector4(0.08, 0.80, 0.74, 0.58),
		Vector4(0.21, 0.54, 0.37, 0.25),
		Vector4(0.33, 0.17, 0.21, 0.08),
		Vector4(0.43, 0.25, 0.24, 0.12),
		Vector4(0.61, 0.09, 0.17, 0.03),
		Vector4(0.79, 0.12, 0.18, 0.06),
		Vector4(0.94, 0.06, 0.09, 0.04),
	],
	&"home": [
		Vector4(0, 0.06, 0.09, 0.04),
		Vector4(0.14, 0.14, 0.32, 0.13),
		Vector4(0.27, 0.05, 0.11, 0.03),
		Vector4(0.39, 0.08, 0.27, 0.06),
		Vector4(0.53, 0.49, 0.62, 0.38),
		Vector4(0.68, 0.63, 0.68, 0.36),
		Vector4(0.84, 0.21, 0.39, 0.11),
		Vector4(0.96, 0, 0, 0),
	],
}

# Flexion at the three phalanges. The index starts the release and the
# shorter fingers follow in sequence. A relaxed palm keeps a little curl.
const CLOSED: Array[Vector3] = [
	Vector3(36, 68, 56), Vector3(36, 72, 56), Vector3(39, 72, 55), Vector3(43, 70, 52)
]
const OPEN: Array[Vector3] = [
	Vector3(1, 4, 4), Vector3(2, 5, 5), Vector3(5, 8, 7), Vector3(9, 11, 10)
]
const SPREAD: Array[float] = [-9.5, -2.2, 4.5, 12.5]

@export var enabled: bool = true:
	set(value):
		enabled = value
		if not value and is_node_ready():
			reset()
@export var reach_body: ArrayMesh
@export var reach_fittings: ArrayMesh

@onready var _body: MeshInstance3D = get_node_or_null("../char1")
@onready var _fittings: MeshInstance3D = get_node_or_null("../Harness/Fittings")
@onready var _fingers: Skeleton3D = $Wrist/Fingers
@onready var _glove: MeshInstance3D = $Wrist/Fingers/Glove
@onready var _fare: MeshInstance3D = $Wrist/Fare
var _wearing: bool = false


func frame(id: StringName, t: float) -> void:
	if id not in [&"here", &"ticket", &"home"]:
		_fare.hide()
	var through: bool = Passenger.LINES.has(id)
	if not enabled or (not through and not LINES.has(id)) or not is_finite(t):
		reset()
		return
	if not _wearing and not _fit():
		return
	var keys: Array = Passenger.LINES[id] if through else LINES[id]
	var moment: float = clampf(t, 0.0, 1.0)
	# The return to the breastplate turns around the wrist centre, keeping
	# the thumb clear of the raised insignia. Preserve the turn across cuts.
	var contact: float = 0.0
	if id == &"late":
		contact = smoothstep(0.0, 0.13, moment) * (1.0 - smoothstep(0.22, 0.42, moment))
	elif id == &"window":
		contact = smoothstep(0.62, 0.76, moment) * (1.0 - smoothstep(0.82, 0.94, moment))
	elif id == &"ticket":
		contact = smoothstep(0.42, 0.66, moment)
	elif id == &"home":
		contact = 1.0 - smoothstep(0.34, 0.56, moment)
	var turn_out: Quaternion = Quaternion(Vector3.UP, deg_to_rad(14.0 * contact))
	turn_out *= Quaternion(Vector3.BACK, deg_to_rad(10.0 * contact))
	var pivot: Vector3 = Vector3(-0.05, 2.6, 0.42)
	_fingers.set_bone_pose_rotation(0, turn_out)
	_fingers.set_bone_pose_position(0, pivot - turn_out * pivot)
	for digit: int in 4:
		var pose: Vector3 = _sample(keys, moment - 0.011 * digit)
		var bend: Vector3 = CLOSED[digit].lerp(OPEN[digit], pose.x)
		# The palm leads the glide. The ends stay curled a beat longer.
		var follow: float = pose.x * (1.0 - pose.x)
		bend.x -= 8.0 * follow
		bend.z += 12.0 * follow
		var joint: int = 1 + digit * 3
		var fan: Quaternion = Quaternion(Vector3.UP, deg_to_rad(SPREAD[digit] * pose.z))
		_fingers.set_bone_pose_rotation(joint, fan * _flex(bend.x))
		_fingers.set_bone_pose_rotation(joint + 1, _flex(bend.y))
		_fingers.set_bone_pose_rotation(joint + 2, _flex(bend.z))
	var thumb: float = _sample(keys, moment).y
	var turn: Quaternion = Quaternion(Vector3.UP, deg_to_rad(lerpf(-50.0, -59.0, thumb)))
	var roll: Quaternion = Quaternion(Vector3.RIGHT, deg_to_rad(lerpf(71.0, 45.0, thumb)))
	_fingers.set_bone_pose_rotation(13, turn * _flex(lerpf(6.0, 16.0, thumb)) * roll)
	_fingers.set_bone_pose_rotation(14, _flex(lerpf(26.0, 12.0, thumb)))
	_fingers.set_bone_pose_rotation(15, _flex(lerpf(27.0, 8.0, thumb)))


## Hold the drawing between the two padded tips. This grip was fitted to
## the skinned glove on both sides of the paper. The other three fingers
## keep their independent curl and the wrist carries the full gesture.
func hold_drawing(weight: float) -> void:
	if not _wearing:
		return
	var index := Quaternion(Vector3.RIGHT, deg_to_rad(10.315))
	index *= Quaternion(Vector3.UP, deg_to_rad(2.194))
	_bend_link(1, index * _flex(40.45), weight)
	_bend_link(2, _flex(64.539), weight)
	_bend_link(3, _flex(28.794), weight)
	var thumb := Quaternion(Vector3.UP, deg_to_rad(-48.838))
	var roll := Quaternion(Vector3.RIGHT, deg_to_rad(60.993))
	_bend_link(13, thumb * _flex(22.964) * roll, weight)
	_bend_link(14, _flex(28.499), weight)
	_bend_link(15, _flex(18.36), weight)


## Pin the thumb to the brass die. The index folds under the narrow lip
## before the thumb takes the weight. The other three digits still follow
## the acting track, so the loose hand stays expressive on the way down.
func _pinch(reach: float, lift: float, lower: float) -> void:
	var tip: Vector3 = Vector3(52.2, 61.5, 48.9).lerp(Vector3(67.5, 28.7, 18.2), lift)
	tip = tip.lerp(Vector3(63.2, 55.1, 35.5), lower)
	var turn: float = lerpf(lerpf(-26.1, -28.0, lift), -36.8, lower)
	var spread: float = lerpf(lerpf(-3.7, -8.6, lift), 0.0, lower)
	# Offset the middle of the arc. Straight interpolation would put
	# the two pads through the brass as its face turns towards the lens.
	var arch: float = 4.0 * lift * (1.0 - lift)
	var phase: float = lift - 0.5
	tip += (Vector3(7.27, -13.45, -9.0) + Vector3(22.55, -24.61, -20.12) * phase) * arch
	turn += (9.31 - 4.78 * phase) * arch
	spread += (2.82 - 2.74 * phase) * arch
	var base: Quaternion = Quaternion(Vector3.RIGHT, deg_to_rad(turn))
	base *= Quaternion(Vector3.UP, deg_to_rad(spread))
	_bend_link(1, base * _flex(tip.x), reach)
	_bend_link(2, _flex(tip.y), reach)
	_bend_link(3, _flex(tip.z), reach)
	var roll: Quaternion = Quaternion(Vector3.RIGHT, deg_to_rad(66.8))
	var thumb: Quaternion = Quaternion(Vector3.UP, deg_to_rad(-35.5))
	_bend_link(13, thumb * _flex(6.0) * roll, lift)
	_bend_link(14, _flex(19.5), lift)
	_bend_link(15, _flex(17.8), lift)


func _bend_link(bone: int, pose: Quaternion, weight: float) -> void:
	var played: Quaternion = _fingers.get_bone_pose_rotation(bone)
	_fingers.set_bone_pose_rotation(bone, played.slerp(pose, weight).normalized())


## The cushion and the actor are on different depth planes. These are
## the die's two edges at contact in palm space. Keep the projected size
## through the cut from the child's hand, then turn towards the chest.
func receive_fare(stub: MeshInstance3D, id: StringName, t: float) -> float:
	if not _wearing:
		return 0.0
	var seconds: float = t * 4.1 if id == &"here" else 4.1
	var reach: float = smoothstep(2.11, 2.79, seconds)
	var lift: float = smoothstep(2.79, 3.58, seconds)
	var fold: float = smoothstep(0.12, 0.60, t) if id == &"ticket" else float(id == &"home")
	var lower: float = smoothstep(0.37, 0.64, t) if id == &"home" else 0.0
	if reach > 0.0:
		_pinch(reach, lift, lower)
	if lift <= 0.0:
		_fare.hide()
		return 0.0
	if _fare.mesh != stub.mesh:
		_fare.mesh = stub.mesh
		_fare.layers = _glove.layers
	if _fare.material_override != stub.material_override:
		_fare.material_override = stub.material_override
	var thumb: Vector3 = _fingers.get_bone_global_pose(15) * Vector3(2.0, 0.0, 0.0)
	var palm: Basis = _fingers.get_bone_global_pose(0).basis
	var x: Vector3 = Vector3(-0.905, 0.416, -0.094).lerp(Vector3(-0.90, 0.14, -0.38), lift)
	x = x.lerp(Vector3(-0.83, 0.45, 0.33), fold)
	x = x.lerp(Vector3(-0.51, 0.45, -0.72), lower)
	var y: Vector3 = Vector3(-0.402, -0.906, -0.135).lerp(Vector3(-0.28, 0.38, 0.86), lift)
	y = y.lerp(Vector3(0.47, 0.24, 0.85), fold)
	y = y.lerp(Vector3(-0.14, 0.93, 0.34), lower)
	var axis: Basis = palm * Basis(x, y, x.cross(y)).orthonormalized()
	var size: float = lerpf(184.0, 116.0, lift)
	var grip: Vector3 = thumb - axis.z * 1.63
	var edge: Vector3 = grip - axis.x * (0.058 * size)
	_fare.transform = _fingers.transform * Transform3D(axis.scaled(Vector3.ONE * size), edge)
	_fare.show()
	return lift


func reset() -> void:
	if not _wearing:
		return
	_fare.hide()
	_fare.material_override = null
	_fare.mesh = null
	hide()
	if is_instance_valid(_body) and _body.mesh == reach_body:
		_body.mesh = ORIGINAL_BODY
	if is_instance_valid(_fittings) and _fittings.mesh == reach_fittings:
		_fittings.mesh = ORIGINAL_GEAR
	_wearing = false


func _fit() -> bool:
	if not is_instance_valid(_body) or not is_instance_valid(_fittings):
		return false
	var actor: Skeleton3D = get_parent() as Skeleton3D
	if actor == null or actor.find_bone(&"LeftHand") < 0 or _glove.mesh == null:
		return false
	if _body.mesh != ORIGINAL_BODY or _fittings.mesh != ORIGINAL_GEAR:
		return false
	if reach_body == null or reach_fittings == null or _fingers.get_bone_count() != 16:
		return false
	_body.mesh = reach_body
	_fittings.mesh = reach_fittings
	_glove.layers = _body.layers
	_wearing = true
	show()
	return true


func _exit_tree() -> void:
	reset()


func _flex(degrees: float) -> Quaternion:
	return Quaternion(Vector3.BACK, deg_to_rad(-degrees))


func _sample(keys: Array, t: float) -> Vector3:
	var a: Vector4 = keys[0]
	for i: int in range(1, keys.size()):
		var b: Vector4 = keys[i]
		if t < b.x:
			var pose: Vector4 = a.lerp(b, smoothstep(a.x, b.x, t))
			return Vector3(pose.y, pose.z, pose.w)
		a = b
	return Vector3(a.y, a.z, a.w)
