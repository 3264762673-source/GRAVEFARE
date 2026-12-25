extends RefCounted
## Fixed Ward capture rig. Same assembly as the Lowbank witness.
## The original March scene owns the glove fit, sleeve, stock and tread.

const Limbs = preload("res://game/seven/performance/limb_pose.gd")
const March = preload("res://tests/induction/cg_march_check.gd")
const Hands = preload("res://game/induction/cg/march/rifle_hands.gd")
const BODY := "res://game/induction/cg/march/Ward.tscn"
const GUN := "res://assets/models/V2-BOLTER/V2-BOLTER.tscn"
const GRIP := "res://game/induction/cg/march/RifleHands.tscn"
const D := PI / 180.0
const ANKLES := [0.2426, 0.2374]

var ward: Node3D
var gun: Node3D
var hands: Node3D
var rig: Skeleton3D
var pose: AnimationPlayer
var links: Array
var support: Skeleton3D
var sole: March.SkinProbe
var grip_probe: March.SkinProbe
var plate: March.SkinProbe
var pointer: March.SkinProbe
var floor_group := [PackedInt32Array(), PackedInt32Array()]
var origin: Vector3
var basis: Basis
var stock: Vector3


func place(stage: Node3D, center: Vector3) -> void:
	origin = center
	basis = Basis(Vector3.UP, -46.0 * D)
	ward = load(BODY).instantiate()
	gun = load(GUN).instantiate()
	hands = load(GRIP).instantiate()
	gun.add_child(hands)
	stage.add_child(ward)
	stage.add_child(gun)
	ward.transform = Transform3D(basis, center)
	pose = ward.get_node("AnimationPlayer")
	pose.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	pose.play(&"stance")
	rig = ward.get_node("Model/Armature/Skeleton3D")
	hands.call(&"fit", rig)
	links = [rig]
	for end: StringName in [&"RightHand", &"LeftHand", &"RightFoot", &"LeftFoot"]:
		links.append(Limbs.Chain.new(rig, end))
	support = hands.get_node("Support")
	sole = March.SkinProbe.new(rig.get_node("char1"), rig)
	plate = March.SkinProbe.new(rig.get_node("Gorget/Enamel"), rig)
	grip_probe = March.SkinProbe.new(support.get_node("Glove"), support)
	pointer = March.SkinProbe.new(hands.get_node("Trigger/Glove"), hands.get_node("Trigger"))
	for n: int in sole.points.size():
		if sole.points[n].y < 0.006:
			floor_group[0 if sole.points[n].x < 0 else 1].append(n)


func _turn(key: StringName, pitch: float, yaw: float, roll: float) -> void:
	var id: int = rig.find_bone(key)
	var axes := rig.get_bone_global_pose(id).basis.orthonormalized()
	var local := axes.inverse() * Basis.from_euler(Vector3(pitch, yaw, roll) * D) * axes
	rig.set_bone_pose_rotation(
			id,
			(rig.get_bone_pose_rotation(id) * local.get_rotation_quaternion()).normalized()
	)


func joint(key: StringName) -> Vector3:
	return rig.to_global(rig.get_bone_global_pose(rig.find_bone(key)).origin)


func _braced(phase: float, crouch: float, shift: float, twist: float, lean: float) -> void:
	var hips: int = rig.find_bone(&"Hips")
	var root := origin + basis * Vector3(shift, 1.108 - crouch, -lean)
	var delta := rig.to_local(root) - rig.get_bone_global_pose(hips).origin
	rig.set_bone_pose_position(hips, rig.get_bone_pose_position(hips) + delta)
	rig.set_bone_pose_rotation(
			hips,
			(
					rig.get_bone_rest(hips).basis.get_rotation_quaternion()
					* Quaternion(Vector3.UP, twist * D)
			).normalized()
	)
	for side: int in 2:
		var chain: Limbs.Chain = links[side + 3]
		var sign_x := 1.0 if side == 0 else -1.0
		var ankle := origin + basis * Vector3(sign_x * 0.244, ANKLES[side], sign_x * 0.118)
		var pole := Vector3(-sign_x * 0.25 + phase, 0.0, 1.0)
		chain.solve(rig, rig.to_local(ankle), pole * 82.0, 1.0)
		var foot := rig.get_bone_global_rest(chain.end).basis.orthonormalized()
		var parent := rig.get_bone_global_pose(chain.hinge).basis.orthonormalized()
		foot = Basis(Vector3.UP, -sign_x * 0.123) * foot
		rig.set_bone_pose_rotation(chain.end, (parent.inverse() * foot).get_rotation_quaternion())
		rig.reset_bone_pose(rig.find_bone(&"RightToeBase" if side == 0 else &"LeftToeBase"))


func measure(stage: Node3D) -> PackedFloat64Array:
	sole.evaluate(stage)
	var values := PackedFloat64Array()
	for side: int in 2:
		var center := Vector3.ZERO
		var low := INF
		for index: int in floor_group[side]:
			var p: Vector3 = sole.at(index)
			center += p
			low = minf(low, p.y)
		center /= float(floor_group[side].size())
		values.append_array(PackedFloat64Array([center.x, center.y, center.z, low - origin.y]))
	for side: int in 2:
		var hand: Node3D = hands.get_node("Trigger" if side == 0 else "Support")
		var wrist: Vector3 = joint(&"RightHand" if side == 0 else &"LeftHand")
		values.append(wrist.distance_to(hand.to_global(Vector3(-1.8, 0, 0))))
	return values
