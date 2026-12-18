@tool
extends SkeletonModifier3D
## The imported idle owns the lower body. Keep both grips clear of the
## thighs and layer a short lookout performance above the belt.

@export var left_arm_bone: StringName = &"LeftArm"
@export var right_arm_bone: StringName = &"RightArm"
@export var left_forearm_bone: StringName = &"LeftForeArm"
@export var right_forearm_bone: StringName = &"RightForeArm"
## Extra rotation of each upper arm (Euler, degrees, bone-local).
@export var left_arm_euler: Vector3 = Vector3(0, 0, 22)
@export var right_arm_euler: Vector3 = Vector3(0, 0, -22)
## Extra rotation of each forearm (Euler, degrees, bone-local).
@export var left_forearm_euler: Vector3 = Vector3(-18, 0, 0)
@export var right_forearm_euler: Vector3 = Vector3(-18, 0, 0)
@export_range(0.0, 1.5, 0.05) var expression: float = 1.0
@export_range(7.0, 24.0, 0.5) var lookout_seconds: float = 12.0

var _gaze: Vector3
var _chest: Vector3
var _left: Vector3
var _right: Vector3
var _indices: Dictionary[StringName, int] = {}


## The eyes lead a glance towards the gallery. The near shoulder follows.
## A second prompt overhead draws the eyes up, then the gauntlets settle.
func perform(seconds: float, breath: float) -> void:
	var t: float = fposmod(seconds, maxf(lookout_seconds, 0.1)) / maxf(lookout_seconds, 0.1)
	var alert: float = _beat(t, 0.112, 0.158, 0.238, 0.332)
	var lean: float = _beat(t, 0.134, 0.218, 0.256, 0.381)
	var listen: float = _beat(t, 0.469, 0.541, 0.662, 0.753)
	var straighten: float = _beat(t, 0.493, 0.610, 0.692, 0.791)
	var settle: float = _beat(t, 0.721, 0.807, 0.832, 0.939)
	_gaze = Vector3(-3.0 - 0.9 * cos(breath), -7.0, 0.0)
	_gaze += Vector3(3, -19, -4) * alert + Vector3(-12, 16, 3) * listen + Vector3(6, 0, 0) * settle
	_chest = Vector3(-1.45 * sin(breath), 4.0, 0.0)
	_chest += Vector3(2, -6, -2) * lean + Vector3(-4, 4, 1) * straighten
	_left = Vector3(-6, 1, 3) * lean + Vector3(3, -2, -1) * settle
	_right = Vector3(-8, -1, -5) * straighten + Vector3(4, 3, 2) * settle


func _beat(t: float, start: float, peak: float, hold: float, end: float) -> float:
	return smoothstep(start, peak, t) - smoothstep(hold, end, t)


func _process_modification_with_delta(_delta: float) -> void:
	var skel: Skeleton3D = get_skeleton()
	if skel == null or not skel.is_visible_in_tree():
		return
	_add(skel, left_arm_bone, left_arm_euler)
	_add(skel, right_arm_bone, right_arm_euler)
	_add(skel, left_forearm_bone, left_forearm_euler)
	_add(skel, right_forearm_bone, right_forearm_euler)
	_turn(skel, &"Spine", _chest * 0.36)
	_turn(skel, &"Spine01", _chest * 0.64)
	_turn(skel, &"neck", _gaze * 0.34)
	_turn(skel, &"Head", _gaze * 0.66)
	_turn(skel, left_arm_bone, _left * 0.36)
	_turn(skel, left_forearm_bone, _left * 0.64)
	_turn(skel, right_arm_bone, _right * 0.36)
	_turn(skel, right_forearm_bone, _right * 0.64)


func _turn(skel: Skeleton3D, joint: StringName, degrees: Vector3) -> void:
	if degrees.is_zero_approx() or is_zero_approx(expression):
		return
	if not _indices.has(joint):
		_indices[joint] = skel.find_bone(joint)
	var bone: int = _indices[joint]
	if bone < 0:
		return
	# Convert from actor space each sample so the arms' different rest axes
	# do not invert the motion as the torso turns.
	var axes: Quaternion = skel.get_bone_global_pose(bone).basis.get_rotation_quaternion()
	var extra: Quaternion = Quaternion.from_euler(degrees * (PI / 180.0) * expression)
	var turn: Quaternion = axes.inverse() * extra * axes
	skel.set_bone_pose_rotation(bone, (skel.get_bone_pose_rotation(bone) * turn).normalized())


func _add(skel: Skeleton3D, bone_name: StringName, euler_deg: Vector3) -> void:
	var bone := skel.find_bone(bone_name)
	if bone < 0 or euler_deg == Vector3.ZERO:
		return
	var extra := Quaternion.from_euler(euler_deg * (PI / 180.0))
	skel.set_bone_pose_rotation(bone, skel.get_bone_pose_rotation(bone) * extra)
