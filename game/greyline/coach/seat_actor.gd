extends Node3D
## One seated performance. The camera approaches with the moving carriage.
## A shift in the cabin light carries the final glance through the window.

const Limbs = preload("res://game/seven/performance/limb_pose.gd")
const CONTACT := 1.2
const LOW := 1.4
const SETTLED := 1.7
const FLOOR_Y := -0.001
# Lowest rear seam of the original ReachBody over the forward leather panel.
const SEAM := 4313

@onready var _rig: Skeleton3D = $Marine/Model/Armature/Skeleton3D
@onready var _body: MeshInstance3D = $Marine/Model/Armature/Skeleton3D/char1
@onready var _pose: AnimationPlayer = $Marine/AnimationPlayer
@onready var _acting: SkeletonModifier3D = $Marine/Model/Armature/Skeleton3D/Acting
@onready var _ride: SkeletonModifier3D = $Marine/Model/Armature/Skeleton3D/Ride
@onready var _pennant: Node3D = $Marine/Model/Armature/Skeleton3D/Plate/Pennant
@onready var _signal: Node3D = $Marine/Model/Armature/Skeleton3D/Answer
@onready var _fingers: Node3D = $Marine/Model/Armature/Skeleton3D/HandAct
@onready var _key: OmniLight3D = $Key
@onready var _rim: OmniLight3D = $Rim


var _left: Limbs.Chain
var _right: Limbs.Chain
var _hips: int
var _chest: int
var _neck: int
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
	_left = Limbs.Chain.new(_rig, &"LeftFoot")
	_right = Limbs.Chain.new(_rig, &"RightFoot")
	_walking_mesh = _fingers.reach_body
	_ride.modification_processed.connect(_support)


func begin() -> void:
	reset()
	if _seated_mesh == null:
		_seated_mesh = _plant_treads()
	_fingers.reach_body = _seated_mesh
	_pose.play(&"idle_look")
	_pose.advance(0.0)
	show()


func reset() -> void:
	hide()
	_pose.stop()
	_ride.pose(false, 0.0)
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
	for j: int in 4:
		var slot: int = SEAM * 4 + j
		var bind: int = bones[slot]
		var key: StringName = skin.get_bind_name(bind)
		_joint.append(_rig.find_bone(key) if key else skin.get_bind_bone(bind))
		_point.append(skin.get_bind_pose(bind) * points[SEAM])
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
		var seam := Vector3.ZERO
		for i: int in _joint.size():
			seam += (_rig.get_bone_global_pose(_joint[i]) * _point[i]) * _weight[i]
		seam = mount * seam
		# The front panel runs from the crown at 466.5 mm down by 5 mm
		# over 201.6 mm of leather. Both vertices follow the same load.
		var leather: float = 0.4665 - (seam.z - 0.391) * 0.005 / 0.2016
		anchor.origin.y += (leather - depth + gap - seam.y) / unit
		_rig.set_bone_global_pose(_hips, anchor)


# Keep the outlets off the backrest. The lower spine gives under their
# weight 80 ms later than the hips, without steering the neck or visor.
func _brace() -> void:
	var pitch: float = 0.253 + 0.019 * smoothstep(0.23, 0.94, _time)
	pitch -= 0.032 * smoothstep(CONTACT, LOW + 0.08, _time)
	pitch += 0.013 * smoothstep(LOW + 0.08, SETTLED, _time)
	var torso: Transform3D = _rig.get_bone_global_pose(_chest)
	var axis: Vector3 = (_rig.global_basis.inverse() * Vector3.RIGHT).normalized()
	var head: Basis = _rig.get_bone_global_pose(_neck).basis
	torso.basis = Basis(axis, pitch) * torso.basis
	_rig.set_bone_global_pose(_chest, torso)
	var gaze: Transform3D = _rig.get_bone_global_pose(_neck)
	gaze.basis = head
	_rig.set_bone_global_pose(_neck, gaze)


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
