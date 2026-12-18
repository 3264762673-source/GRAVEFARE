class_name XenoStrikePose
extends SkeletonModifier3D
## D54-FEEL (委托 B §五) procedural layer over the V2-XENO clips for the three-stage strike, read
## from the owning XenoEnemy (strike_phase / strike_progress; presentation only):
##   windup  – feet planted: the chest turns the right shoulder back, the attack arm lifts away
##             from the torso outline and the spine leans back a little (coil);
##   strike  – weight forward: the chest swings the shoulder through, the spine leans in and the
##             arm sweeps across the front where the hit window is open;
##   recover – everything eases back (a whiff recovers longer: the xeno's recover state is longer).
## Angles are degrees in the xeno body frame (forward -Z, right +X, up +Y).

@export var chest_bone: StringName = &"Spine02"
@export var spine_bone: StringName = &"Spine"
@export var arm_bone: StringName = &"RightArm"
@export var coil_chest_yaw: float = -28.0
@export var coil_spine_pitch: float = 8.0
@export var coil_arm_raise: float = 55.0
@export var coil_arm_back: float = -25.0
@export var strike_chest_yaw: float = 30.0
@export var strike_spine_pitch: float = -16.0
@export var strike_arm_raise: float = 30.0
@export var strike_arm_sweep: float = 70.0

var _xeno: Node3D
var _bones: Dictionary = {}
var _weight: float = 0.0
## Attack-hand position in the xeno body frame after this layer ran (read by checks).
var hand_in_body: Vector3 = Vector3.ZERO


func _ready() -> void:
	var node: Node = get_parent()
	while node != null and not node.has_method(&"uses_strike"):
		node = node.get_parent()
	_xeno = node as Node3D


func _bone(name_id: StringName) -> int:
	if not _bones.has(name_id):
		var skeleton := get_skeleton()
		_bones[name_id] = skeleton.find_bone(String(name_id)) if skeleton != null else -1
	return int(_bones[name_id])


## Pose amounts for the current strike phase: (chest yaw, spine pitch, arm raise, arm sweep/back).
func pose_now() -> Vector4:
	if _xeno == null or not is_instance_valid(_xeno):
		return Vector4.ZERO
	var phase: StringName = _xeno.get(&"strike_phase")
	var k: float = float(_xeno.get(&"strike_progress"))
	var coil := Vector4(coil_chest_yaw, coil_spine_pitch, coil_arm_raise, coil_arm_back)
	var hit := Vector4(strike_chest_yaw, strike_spine_pitch, strike_arm_raise, strike_arm_sweep)
	match phase:
		&"windup":
			return coil * smoothstep(0.0, 0.7, k)
		&"strike":
			return coil.lerp(hit, smoothstep(0.0, 1.0, k))
		&"recover":
			return hit * (1.0 - smoothstep(0.0, 1.0, k))
	return Vector4.ZERO


func _process_modification_with_delta(delta: float) -> void:
	var skeleton := get_skeleton()
	if skeleton == null or _xeno == null or not is_instance_valid(_xeno):
		return
	var pose := pose_now()
	_weight = move_toward(_weight, 1.0 if pose != Vector4.ZERO else 0.0, delta * 10.0)
	if _weight <= 0.001:
		return
	pose *= _weight
	# Body frame expressed in skeleton space (the model is turned 180 degrees and may be scaled).
	var body_to_skel := (skeleton.global_transform.affine_inverse() * _xeno.global_transform).basis.orthonormalized()
	var up := (body_to_skel * Vector3.UP).normalized()
	var right := (body_to_skel * Vector3.RIGHT).normalized()
	var forward := (body_to_skel * Vector3.FORWARD).normalized()
	_rotate_global(skeleton, _bone(spine_bone), Basis(right, deg_to_rad(pose.y)))
	_rotate_global(skeleton, _bone(chest_bone), Basis(up, deg_to_rad(pose.x)))
	# Arm: lift out from the torso (about forward), then swing back (coil) or across the front.
	_rotate_global(skeleton, _bone(arm_bone), Basis(up, deg_to_rad(pose.w)) * Basis(forward, deg_to_rad(-pose.z)))
	var hand := _bone(&"RightHand")
	if hand >= 0:
		hand_in_body = (_xeno.global_transform.affine_inverse() * skeleton.global_transform) * skeleton.get_bone_global_pose(hand).origin


## Rotate a bone about its own origin by a skeleton-space rotation, keeping children attached.
func _rotate_global(skeleton: Skeleton3D, bone: int, rotation_skel: Basis) -> void:
	if bone < 0:
		return
	var global_pose := skeleton.get_bone_global_pose(bone)
	var parent := skeleton.get_bone_parent(bone)
	var parent_pose := skeleton.get_bone_global_pose(parent) if parent >= 0 else Transform3D.IDENTITY
	var turned := Transform3D(rotation_skel * global_pose.basis.orthonormalized(), global_pose.origin)
	var local := parent_pose.affine_inverse() * turned
	skeleton.set_bone_pose_rotation(bone, local.basis.get_rotation_quaternion())
