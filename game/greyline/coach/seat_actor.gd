extends Node3D
## One seated performance. The camera approaches with the moving carriage.
## A shift in the cabin light carries the final glance through the window.

const Limbs = preload("res://game/seven/performance/limb_pose.gd")
const FreeHand = preload("res://game/greyline/coach/passenger/free_hand.gd")
const CONTACT := 1.2
const LOW := 1.4
const SETTLED := 1.7
const REST := 3.4
const FLOOR_Y := -0.001
# Original ReachBody indices for the rear seam, knuckle, and the three
# corners of its support triangle on the right knee. No generated markers.
const CONTACTS := [4313, 16497, 11433, 18906, 18905]

@onready var _rig: Skeleton3D = $Marine/Model/Armature/Skeleton3D
@onready var _body: MeshInstance3D = $Marine/Model/Armature/Skeleton3D/char1
@onready var _pose: AnimationPlayer = $Marine/AnimationPlayer
@onready var _acting: SkeletonModifier3D = $Marine/Model/Armature/Skeleton3D/Acting
@onready var _ride: SkeletonModifier3D = $Marine/Model/Armature/Skeleton3D/Ride
@onready var _pennant: Node3D = $Marine/Model/Armature/Skeleton3D/Plate/Pennant
@onready var _signal: Node3D = $Marine/Model/Armature/Skeleton3D/Answer
@onready var _fingers: Node3D = $Marine/Model/Armature/Skeleton3D/HandAct
@onready var _glove: Skeleton3D = _fingers.get_node("Wrist/Fingers")
@onready var _fare: MeshInstance3D = _fingers.get_node("Wrist/Fare")
@onready var _key: OmniLight3D = $Key
@onready var _rim: OmniLight3D = $Rim


var _left: Limbs.Chain
var _right: Limbs.Chain
var _palm: Limbs.Chain
var _free: FreeHand = FreeHand.new()
var _palm_bind: Basis
var _palm_slot: int
var _wrist: int
var _elbow: int
var _hips: int
var _chest: int
var _neck: int
var _arm: int
var _time: float
var _coach: Node3D
var _seated_mesh: ArrayMesh
var _walking_mesh: ArrayMesh
var _joint: PackedInt32Array
var _point: PackedVector3Array
var _weight: PackedFloat32Array


func _ready() -> void:
	_pose.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	_hips = _rig.find_bone(&"Hips")
	_chest = _rig.find_bone(&"Spine02")
	_neck = _rig.find_bone(&"neck")
	_arm = _rig.find_bone(&"LeftArm")
	_left = Limbs.Chain.new(_rig, &"LeftFoot")
	_right = Limbs.Chain.new(_rig, &"RightFoot")
	_palm = Limbs.Chain.new(_rig, &"RightHand")
	_wrist = _rig.find_bone(&"LeftHand")
	_elbow = _rig.get_bone_parent(_wrist)
	_walking_mesh = _fingers.reach_body
	_ride.modification_processed.connect(_support)


func begin() -> void:
	reset()
	if _seated_mesh == null:
		_seated_mesh = _plant_treads()
		_free.setup(
				_rig, _body, _rig.get_node("Harness/Fittings"),
				_seated_mesh, _fingers.reach_fittings, _palm_slot
		)
	_fingers.reach_body = _seated_mesh
	_pose.play(&"idle_look")
	_pose.advance(0.0)
	show()


func reset() -> void:
	hide()
	_pose.stop()
	_ride.pose(false, 0.0)
	_free.release()
	_fingers.reset()
	_fingers.reach_body = _walking_mesh
	if is_instance_valid(_coach):
		_coach.load_cushion(0.0)
	_coach = null
	_signal.reset()


func sample(camera: Camera3D, coach: Node3D, seconds: float, progress: float) -> void:
	_time = seconds
	_coach = coach
	coach.load_cushion(_compression(seconds))
	var sit := clampf(seconds / 6.0, 0.0, 1.0)
	_pose.seek(lerpf(3.5, 3.97, sit), true)
	_acting.sample_passenger(seconds, progress)
	_pennant.seek(seconds)
	_ride.pose(true, sit)
	_fingers.frame(&"home", sit)
	_signal.frame(&"home", sit)
	coach.pass_fare(_fingers, &"home", sit)
	_hold_edge()
	if seconds < REST:
		_free.pose(seconds)
	else:
		_free.release()
	var narrow := 1.0 - smoothstep(1.20, 1.88, camera.get_viewport().get_visible_rect().size.aspect())
	camera.rotate_object_local(Vector3.UP, -0.124 * narrow)
	camera.fov += 4.0 * narrow
	global_position = coach.to_global(Vector3(0.33, 0.0, 0.35))
	scale = Vector3.ONE * 0.83
	rotation.y = deg_to_rad(168.0)
	var lean := smoothstep(0.0, 0.32, sit)
	var light := smoothstep(0.615, 0.909, progress)
	_key.light_color = Color("d8e6eb").lerp(Color("ffdab0"), light)
	_key.light_energy = (1.36 + 0.7 * lean) * lerpf(0.72, 1.09, light)
	_rim.light_color = Color("adbfd6").lerp(Color("ffc377"), light)
	_rim.light_energy = (3.7 + 2.6 * lean) * lerpf(0.62, 1.16, light)


# The foot and toe share the tread. The walking skin lets the shins drag
# up to 43% of each heel. Transfer just that influence, below the cuffs,
# on this hand-performance mesh. The original skin and clips stay shared.
func _plant_treads() -> ArrayMesh:
	var data: Array = _walking_mesh.surface_get_arrays(0)
	var points: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
	var bones: PackedInt32Array = data[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = data[Mesh.ARRAY_WEIGHTS]
	var skin: Skin = _body.skin
	var slots: Dictionary[StringName, int] = {}
	for b: int in skin.get_bind_count():
		var key: StringName = skin.get_bind_name(b)
		slots[key if key else _rig.get_bone_name(skin.get_bind_bone(b))] = b
	for id: int in CONTACTS:
		for j: int in 4:
			var slot: int = id * 4 + j
			var bind: int = bones[slot]
			var key: StringName = skin.get_bind_name(bind)
			_joint.append(_rig.find_bone(key) if key else skin.get_bind_bone(bind))
			_point.append(skin.get_bind_pose(bind) * points[id])
			_weight.append(weights[slot])
	for i: int in points.size():
		var v: Vector3 = points[i]
		if v.y >= 0.145:
			continue
		var foot: int = slots[&"LeftFoot" if v.x > 0.0 else &"RightFoot"]
		var shin: int = slots[&"LeftLeg" if v.x > 0.0 else &"RightLeg"]
		var ankle: int = -1
		var calf: int = -1
		for j: int in 4:
			var slot: int = 4 * i + j
			if bones[slot] == foot:
				ankle = slot
			elif bones[slot] == shin:
				calf = slot
		if ankle >= 0 and calf >= 0:
			var part: float = weights[calf] * (1.0 - smoothstep(0.035, 0.145, v.y))
			weights[ankle] += part
			weights[calf] -= part
	data[Mesh.ARRAY_WEIGHTS] = weights
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, data)
	mesh.surface_set_material(0, _walking_mesh.surface_get_material(0))
	_palm_slot = slots[&"RightHand"]
	_palm_bind = skin.get_bind_pose(_palm_slot).basis.orthonormalized()
	return mesh


# At first contact the cushion takes the downward velocity. One shallow
# return follows the maximum depression. There is no free-running spring.
func _compression(seconds: float) -> float:
	var fill: float = clampf((seconds - CONTACT) / (LOW - CONTACT), 0.0, 1.0)
	return 0.023 * fill * (2.0 - fill) - 0.007 * smoothstep(LOW, SETTLED, seconds)


func _clearance(seconds: float) -> float:
	var t: float = clampf(seconds / CONTACT, 0.0, 1.0)
	return (1.0 - t) * (0.195 * (1.0 + t) - 0.114 * t * t)


# Ride has resolved both hand targets. Finish the lower-body solve in the
# same modifier pass, before the skin and bone attachments are updated.
func _support() -> void:
	if not is_instance_valid(_coach) or not is_visible_in_tree():
		return
	var unit: float = _rig.global_basis.y.length()
	var anchor: Transform3D = _rig.get_bone_global_pose(_hips)
	var gap: float = _clearance(_time)
	var depth: float = _compression(_time)
	anchor.origin.y = (0.78 + gap - depth) / unit
	_rig.set_bone_global_pose(_hips, anchor)
	_brace()
	var mount: Transform3D = _coach.global_transform.affine_inverse() * _rig.global_transform
	for pass_index: int in 3:
		_plant(_left, 1.0, unit)
		_plant(_right, -1.0, unit)
		if pass_index == 2:
			break
		var seam: Vector3 = mount * _contact(0)
		# The front panel runs from the crown at 466.5 mm down by 5 mm
		# over 201.6 mm of leather. Both vertices follow the same load.
		var leather: float = 0.4665 - (seam.z - 0.391) * 0.005 / 0.2016
		anchor.origin.y += (leather - depth + gap - seam.y) / unit
		_rig.set_bone_global_pose(_hips, anchor)

	# Resolve the original moving knee target even while the wrist is
	# raised. Its complete pose is the endpoint of the withdrawal.
	var rest: Vector3 = 0.40 * _contact(2) + 0.45 * _contact(3) + 0.15 * _contact(4)
	var palm: Transform3D = _rig.get_bone_global_pose(_palm.end)
	for pass_index: int in 2:
		palm.origin += rest - _contact(1)
		_palm.plant(_rig, palm)
	if _time < REST:
		_withdraw(mount)


func _withdraw(mount: Transform3D) -> void:
	var hand: Transform3D = _rig.get_bone_global_pose(_palm.end)
	var shoulder: Vector3 = _rig.get_bone_global_pose(_palm.top).origin
	var home: Transform3D = mount.affine_inverse()
	var relax: float = smoothstep(SETTLED, 2.23, _time)
	var fall: float = smoothstep(1.86, REST, _time)
	# The opened palm is already up as the passenger comes into view.
	# Carry the shoulder's descent, then swing outside the rising armour.
	var settle: float = 1.0 - smoothstep(0.18, SETTLED, _time)
	var raised := Vector3(-0.173, -0.098, 0.288)
	raised += Vector3(-0.007, 0.012, -0.013) * settle
	var away := Vector3(-0.046, 0.014, 0.043) * (4.0 * fall * (1.0 - fall))
	var goal: Vector3 = (shoulder + home.basis * raised).lerp(hand.origin, fall)
	var pole: Vector3 = home.basis * Vector3(-0.157, -0.259, 0.008)
	_palm.solve(_rig, goal + home.basis * away, pole, 1.0 - fall)
	# Bind-space -X follows the knuckles. -Y is the inside of the palm.
	var forward := Vector3(0.025, -0.922, -0.388)
	var back := Vector3(-0.210, 0.380, -0.904)
	var palm := Basis(forward, back, forward.cross(back)).orthonormalized()
	palm = Basis(Vector3.RIGHT, -0.064 * settle) * palm
	var held: Basis = home.basis.orthonormalized() * palm * _palm_bind.inverse()
	var roll: float = 0.23 * relax + 0.77 * smoothstep(1.98, REST, _time)
	var target: Basis = held.slerp(hand.basis, roll)
	var forearm: Transform3D = _rig.get_bone_global_pose(_palm.hinge)
	var axis: Vector3 = forearm.origin.direction_to(_rig.get_bone_global_pose(_palm.end).origin)
	# Carry the turn through the forearm about its long axis, avoiding
	# a counter-twist across the cuff as the palm rolls down.
	var thumb: Vector3 = _palm_bind.z
	var glove: Vector3 = (_rig.get_bone_global_pose(_palm.end).basis * thumb).slide(axis)
	var turn: float = glove.signed_angle_to((target * thumb).slide(axis), axis)
	forearm.basis = Basis(axis, turn * (1.0 - fall)) * forearm.basis
	_rig.set_bone_global_pose(_palm.hinge, forearm)
	var hand_local: Basis = forearm.basis.inverse() * target
	_rig.set_bone_pose_rotation(_palm.end, hand_local.get_rotation_quaternion())


func _contact(id: int) -> Vector3:
	var p := Vector3.ZERO
	for i: int in range(id * 4, id * 4 + 4):
		if _weight[i] > 0.0:
			p += (_rig.get_bone_global_pose(_joint[i]) * _point[i]) * _weight[i]
	return p


# Keep the outlets off the backrest. The lower spine gives under their
# weight after the hips land, without steering the neck or visor.
func _brace() -> void:
	var pitch: float = 0.272 + 0.019 * smoothstep(0.23, 0.94, _time)
	pitch -= 0.051 * smoothstep(LOW - 0.055, LOW + 0.105, _time)
	pitch += 0.013 * smoothstep(LOW + 0.105, SETTLED, _time)
	var torso: Transform3D = _rig.get_bone_global_pose(_chest)
	var axis: Vector3 = (_rig.global_basis.inverse() * Vector3.RIGHT).normalized()
	var head: Basis = _rig.get_bone_global_pose(_neck).basis
	var arm: Basis = _rig.get_bone_global_pose(_arm).basis
	torso.basis = Basis(axis, pitch) * torso.basis
	_rig.set_bone_global_pose(_chest, torso)
	var gaze: Transform3D = _rig.get_bone_global_pose(_neck)
	gaze.basis = head
	_rig.set_bone_global_pose(_neck, gaze)
	# Keep the forearm on its original arc, clear of the rising knee.
	var shoulder: Transform3D = _rig.get_bone_global_pose(_arm)
	shoulder.basis = arm
	_rig.set_bone_global_pose(_arm, shoulder)
	# Settle the ticket outside the knee in the existing wrist-lowering
	# interval. Roll mainly about the elbow-to-wrist axis.
	var lower: float = smoothstep(0.37, 0.64, _time / 6.0)
	var elbow: Transform3D = _rig.get_bone_global_pose(_elbow)
	var fore: Vector3 = elbow.origin.direction_to(_rig.get_bone_global_pose(_wrist).origin)
	elbow.basis = Basis(fore, deg_to_rad(-25.0) * lower) * elbow.basis
	_rig.set_bone_global_pose(_elbow, elbow)
	var wrist: Transform3D = _rig.get_bone_global_pose(_wrist)
	var roll: Vector3 = (_rig.global_basis.inverse() * Vector3.BACK).normalized()
	wrist.basis = Basis(roll, deg_to_rad(-14.0) * lower) * wrist.basis
	_rig.set_bone_global_pose(_wrist, wrist)


func _plant(chain: Limbs.Chain, side: float, unit: float) -> void:
	var foot: Transform3D = _rig.get_bone_global_rest(chain.end)
	foot.origin.x = 19.0 if side > 0.0 else -20.0
	foot.origin.z = 68.0 if side > 0.0 else 62.0
	foot.origin.y += FLOOR_Y / unit
	chain.solve(_rig, foot.origin, Vector3(13.0 * side, 8.0, 49.0), 1.0)
	var ankle: Basis = _rig.get_bone_global_pose(chain.hinge).basis
	_rig.set_bone_pose_rotation(chain.end, (ankle.inverse() * foot.basis).get_rotation_quaternion())
	var toe: int = _rig.find_bone(&"LeftToeBase" if side > 0.0 else &"RightToeBase")
	_rig.set_bone_pose_position(toe, _rig.get_bone_rest(toe).origin)
	_rig.set_bone_pose_rotation(toe, _rig.get_bone_rest(toe).basis.get_rotation_quaternion())


# Only the two digits carrying the ticket are fixed in the palm. The other
# fingers still follow the home gesture. Both padded tips grip the outer
# edge throughout the wrist turn, clear of the stamped face and knee.
func _hold_edge() -> void:
	var index := Quaternion(Vector3.RIGHT, deg_to_rad(-41.620))
	index *= Quaternion(Vector3.UP, deg_to_rad(-27.219))
	_glove.set_bone_pose_rotation(1, index * Quaternion(Vector3.FORWARD, deg_to_rad(79.933)))
	_glove.set_bone_pose_rotation(2, Quaternion(Vector3.FORWARD, deg_to_rad(35.060)))
	_glove.set_bone_pose_rotation(3, Quaternion(Vector3.FORWARD, deg_to_rad(19.056)))
	var thumb := Quaternion(Vector3.UP, deg_to_rad(-20.608))
	thumb *= Quaternion(Vector3.FORWARD, deg_to_rad(21.607))
	_glove.set_bone_pose_rotation(13, thumb * Quaternion(Vector3.RIGHT, deg_to_rad(35.577)))
	_glove.set_bone_pose_rotation(14, Quaternion(Vector3.FORWARD, deg_to_rad(22.286)))
	_glove.set_bone_pose_rotation(15, Quaternion(Vector3.FORWARD, deg_to_rad(12.581)))
	var grip := Basis(
			Vector3(-0.39037, 0.89859, -0.20036),
			Vector3(0.59440, 0.41218, 0.69051),
			Vector3(0.70307, 0.15046, -0.69502)
	).orthonormalized()
	var palm: Transform3D = _glove.get_bone_global_pose(0)
	var size: float = (_glove.transform.affine_inverse() * _fare.transform).basis.x.length()
	var edge := Transform3D(grip.scaled(Vector3.ONE * size), Vector3(12.82004, -12.94593, 10.67445))
	_fare.transform = _glove.transform * palm * edge
