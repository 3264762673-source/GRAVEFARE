extends SkeletonModifier3D
## The last movement of the scene is the weight of a passenger finally
## touching the cushion. The lower body settles under the performed salute.

const Limbs = preload("res://game/seven/performance/limb_pose.gd")

@export_range(0.2, 0.65, 0.01) var seat_drop: float = 0.407
var _left: Limbs.Chain
var _right: Limbs.Chain
var _palm: Limbs.Chain
var _salute: Limbs.Chain
var _hips: int
var _clock: float


func _ready() -> void:
	var rig: Skeleton3D = get_skeleton()
	_left = Limbs.Chain.new(rig, &"LeftFoot")
	_right = Limbs.Chain.new(rig, &"RightFoot")
	_palm = Limbs.Chain.new(rig, &"RightHand")
	_salute = Limbs.Chain.new(rig, &"LeftHand")
	_hips = rig.find_bone(&"Hips")


func pose(enabled: bool, t: float) -> void:
	active = enabled
	_clock = t * 5.2


func _process_modification_with_delta(_delta: float) -> void:
	var rig: Skeleton3D = get_skeleton()
	if _hips < 0 or _left.top < 0 or not rig.is_visible_in_tree():
		return
	var plant: float = smoothstep(0.0, 1.38, _clock)
	var release: float = maxf(0.0, _clock - 1.27)
	var spring: float = sin(9.8 * release) * exp(-4.3 * release)
	var seat: float = seat_drop * (0.36 + 0.64 * plant) + 0.022 * spring
	var delta_y: float = seat / maxf(0.001, rig.global_basis.y.length())
	var a: Transform3D = rig.get_bone_global_pose(_left.end)
	var b: Transform3D = rig.get_bone_global_pose(_right.end)
	rig.set_bone_pose_position(_hips, rig.get_bone_pose_position(_hips) - Vector3.UP * delta_y)
	# The cushion is high enough for the toes to stay planted. The knees
	# open slightly to clear the overlapping thigh plates.
	a.origin = Vector3(19.0, 19.5, 68.0)
	b.origin = Vector3(-20.0, 19.5, 62.0)
	_bend(rig, _left, a, 1.0)
	_bend(rig, _right, b, -1.0)
	var knee: Vector3 = rig.get_bone_global_pose(_right.hinge).origin
	var palm: Vector3 = knee + Vector3(-8.0, 12.4 + 2.1 * (1.0 - plant), -7.3)
	_palm.solve(rig, palm, Vector3(-29.0, -20.0, -12.0), 0.96)
	# Allow the salute to finish before laying the open hand on the outer
	# knee. Bring the elbow around the thigh, then ease the fingers down.
	var let_go: float = smoothstep(1.93, 3.3, _clock)
	if let_go > 0.0:
		var origin: Vector3 = rig.get_bone_global_pose(_salute.end).origin
		var support: Vector3 = rig.get_bone_global_pose(_left.hinge).origin
		var destination: Vector3 = support + Vector3(12.0, 15.2, -7.5)
		var arc: Vector3 = Vector3(7.5, 6.9, 2.8) * sin(PI * let_go)
		var wrist: Vector3 = origin.lerp(destination, let_go) + arc
		_salute.solve(rig, wrist, Vector3(28.0, -17.0, -12.0), 0.96 * let_go)


func _bend(rig: Skeleton3D, chain: Limbs.Chain, foot: Transform3D, side: float) -> void:
	chain.solve(rig, foot.origin, Vector3(13.0 * side, 8.0, 49.0), 1.0)
	var ankle: Quaternion = rig.get_bone_global_pose(chain.hinge).basis.get_rotation_quaternion()
	var sole: Quaternion = foot.basis.get_rotation_quaternion()
	rig.set_bone_pose_rotation(chain.end, (ankle.inverse() * sole).normalized())
