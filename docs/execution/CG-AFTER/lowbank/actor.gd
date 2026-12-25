extends RefCounted
## Absolute-time physical performance for the train insert.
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
var glance: float
var give: float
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


func _fingers(f: float) -> void:
	# Five pads including the thumb and palm stay in contact. The little
	# finger begins to yield, catches on the word, relaxes, then returns.
	give = 0.31 * smoothstep(279.5, 292.5, f)
	give += 0.69 * smoothstep(306.0, 323.5, f)
	give -= smoothstep(327.0, 349.5, f)
	var curl: Vector4 = Hands.CRADLE[3] - Vector4(12.8, 18.0, 2.0, -1.8) * give
	hands.call(&"_bend", support, 3, curl)


func sample(f: float) -> void:
	var t: float = f / 30.0
	pose.seek(0.71 * 3.9, true)
	rig.get_node("Plate/Pennant").call(&"run", t + 1.6, 0.82 + t * 1.48)
	var breath := sin(t * 1.72 + 0.24) + 0.18 * sin(3.32 * t)
	var brace := smoothstep(20.0, 39.0, f) - smoothstep(43.0, 78.0, f)
	var settle := smoothstep(57.0, 72.0, f) - smoothstep(72.0, 105.0, f)
	var unload := smoothstep(155.0, 228.0, f) - 0.33 * smoothstep(229.0, 274.0, f)
	var sweep := smoothstep(129.0, 193.0, f) - smoothstep(191.0, 255.0, f)
	var start := smoothstep(270.0, 292.0, f)
	var weight := smoothstep(29.0, 72.0, f)
	var look := smoothstep(15.0, 44.0, f)
	var trunk := smoothstep(26.0, 64.0, f)
	var rifle := smoothstep(29.0, 67.0, f)
	glance = smoothstep(308.0, 347.0, f) + 0.16 * smoothstep(357.0, 384.0, f)
	var rest := smoothstep(330.0, 390.0, f)
	var twist := -17.0 + 30.0 * weight + 1.7 * settle
	_braced(
			0.11 * weight,
			0.05 + 0.048 * brace + 0.017 * settle - 0.012 * breath + 0.017 * rest,
			0.027 - 0.078 * weight + 0.017 * sweep,
			twist,
			0.017 + 0.042 * weight
	)
	var across: Vector3 = joint(&"RightArm") - joint(&"LeftArm")
	var shoulder := -83.0 + 37.0 * trunk + 3.6 * settle - 5.0 * sweep - rest
	var yaw_delta := wrapf(shoulder - atan2(-across.z, across.x) / D, -180.0, 180.0)
	_turn(&"Spine", 4.3 + 1.9 * brace, yaw_delta * 0.43, 0.5 * breath - 1.5 * brace)
	_turn(
			&"Spine01",
			4.0 + 0.7 * breath + 1.0 * rest,
			yaw_delta * 0.57,
			-1.1 * settle + 0.5 * breath
	)
	_turn(&"LeftShoulder", 1.24, -27.62, 0.0)
	var yaw := 27.0 + (look - trunk) * 33.0 - 76.0 * (1.0 - look) - 56.0 * glance - 5.6 * sweep
	var neck := -21.8 + 4.0 * brace + 3.1 * unload + breath - 5.3 * glance
	_turn(&"neck", neck * 0.22, yaw * 0.28, -0.6 * brace - 1.4 * glance)
	_turn(&"Head", neck * 0.78, yaw * 0.72, -1.39 * brace - 2.6 * glance)
	var bearing := -34.0 + 29.0 * rifle + 4.4 * settle - 6.2 * sweep + 0.4 * breath + 1.35 * start
	var rise := (
			-23.0 + 20.0 * rifle + 2.75 * settle - 8.5 * unload - 2.6 * start - 2.1 * rest
			+ 0.54 * breath
	)
	var aim := Basis.from_euler(Vector3(rise, bearing, 0.0) * D) * Vector3.FORWARD
	hands.call(&"aim", gun, rig, links, origin + Vector3.UP * 1.47 + aim * 30.0, 0.0)
	hands.call(&"perform", 3.9, 0.24, true)
	_fingers(f)
	plate.evaluate(gun)
	stock = plate.at(Hands.SHOULDER_SEAM)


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
