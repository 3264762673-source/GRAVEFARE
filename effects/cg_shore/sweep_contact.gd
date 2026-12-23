extends RefCounted
## P05 only. The POV has no physical helmet. Use a registered sample of
## Ward's existing cyan lens, in the level optical frame at the instant of
## impact. The head mesh points along +Z and is authored in bone units.
const PUPIL := Vector3(-1.15, 8.15, 8.40)
const EDGE := Vector3(-9.217557, 11.149928, 15.136003) # Head.res, vertex 5024.
const SCALE := Vector3(-0.012941176, 0.012941176, -0.012941176)
const CONTACT := (EDGE - PUPIL) * SCALE
const TIP := Vector3(-6.742302, 34.442593, 4.418503) # char1, vertex 3683 in RightHand.
const Limbs = preload("res://game/seven/performance/limb_pose.gd")

var _arm: RefCounted
var _basis := Basis(Vector3.UP, 0.26)


func plane() -> Transform3D:
	return Transform3D(_basis, Vector3(0.0, 1.62, 0.0))


func seat(age: float, stage: Node3D, rig: Skeleton3D) -> void:
	if age <= -0.122 or age >= 0.096:
		return
	if not _arm:
		_arm = Limbs.Chain.new(rig, &"RightHand")
	# Each solve starts from the just-sampled attack_sweep. Rotate the
	# hooked tip to lead the wrist, preserving both links and the bind pose.
	var to_eye := (
			plane().affine_inverse()
			* stage.global_transform.affine_inverse()
			* rig.global_transform
	)
	var hand: Transform3D = rig.get_bone_global_pose(_arm.end)
	var tip: Vector3 = to_eye * (hand * TIP)
	var target := tip
	if age < 0.0:
		var before := -age
		var edge := CONTACT + Vector3(-3.4, -2.5, -4.8) * before
		edge.x -= 232.0 * before * before
		var advance := smoothstep(-0.122, -0.025, age)
		target = tip + Vector3(0.181, 0.064, -0.027) * advance
		target = target.lerp(edge, smoothstep(-0.039, -0.016, age))
	else:
		var follow := CONTACT + Vector3(2.65, 2.02, -1.64) * age
		target = follow.lerp(tip, smoothstep(0.008, 0.096, age))
	var local_target := to_eye.affine_inverse() * target
	var vector := hand.basis * TIP
	var align := Quaternion(vector.normalized(), hand.origin.direction_to(local_target))
	hand.basis = Basis(align) * hand.basis
	hand.origin = local_target - hand.basis * TIP
	_arm.plant(rig, hand)
