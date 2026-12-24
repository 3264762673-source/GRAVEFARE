extends Node3D
## The two gauntlets are fitted in the bolter's native metre space. Neither
## the 1.32 world rifle nor the helmet rifle rescales individual phalanges.

const DEG := PI / 180.0
const STOCK := Vector3(0.0, 0.1097, 0.189)
const SHOULDER_SEAM := 192
const RIGHT := Vector3(0.0714763, -0.0402115, 0.0831041)
const LEFT := Vector3(-0.0728085, -0.0110602, -0.3489849)
const GRIP: Array[Vector4] = [
	Vector4(14.815, 38.732, 8.504, -3.814),
	Vector4(17.996, 70.405, 36.418, -3.639),
	Vector4(32.388, 78.602, 60.900, -5.132),
	Vector4(48.072, 46.165, 41.903, 4.734),
]
const CRADLE: Array[Vector4] = [
	Vector4(26.941, 16.710, 3.973, -5.176),
	Vector4(23.302, 34.822, 4.086, -1.319),
	Vector4(26.795, 38.786, 4.208, -1.336),
	Vector4(23.271, 44.812, 4.115, 7.782),
]

@export var finger_film: Material
var _plate_bones: PackedInt32Array
var _plate_weights: PackedFloat32Array
var _plate_points: PackedVector3Array
@onready var _left: Skeleton3D = $Support
@onready var _right: Skeleton3D = $Trigger
@onready var _left_arm: Node3D = $SupportArm
@onready var _right_arm: Node3D = $TriggerArm


func _ready() -> void:
	# The project supplies a left-hand bind. Only the right instantiation
	# reverses the thumb axis. Its index and thumb have their own poses.
	_place(
			_right,
			RIGHT,
			Basis(Vector3.FORWARD, Vector3.RIGHT, Vector3.UP),
			Vector3(7.139, -8.786, -2.949)
	)
	_place(
			_left,
			LEFT,
			Basis(Vector3.RIGHT, Vector3.DOWN, Vector3.FORWARD),
			Vector3(-2.019, -30.362, -7.080)
	)
	for i: int in 4:
		_bend(_left, i, CRADLE[i])
		_bend(_right, i, GRIP[i])
	_thumb(_right, -76.701, 38.763, 65.355, 31.256, 24.544)
	_thumb(_left, -32.473, 67.956, 39.274, 27.827, 12.508)


func _place(hand: Skeleton3D, at: Vector3, frame: Basis, angles: Vector3) -> void:
	var orientation: Basis = frame * Basis.from_euler(angles * DEG)
	hand.transform = Transform3D(orientation.scaled(Vector3.ONE * 0.01), at)
	hand.get_node("Glove").material_overlay = finger_film


func _bend(hand: Skeleton3D, digit: int, angles: Vector4) -> void:
	var base: int = 1 + digit * 3
	var spread := Quaternion(Vector3.UP, DEG * angles.w)
	hand.set_bone_pose_rotation(base, spread * Quaternion(Vector3.FORWARD, DEG * angles.x))
	hand.set_bone_pose_rotation(base + 1, Quaternion(Vector3.FORWARD, DEG * angles.y))
	hand.set_bone_pose_rotation(base + 2, Quaternion(Vector3.FORWARD, DEG * angles.z))


func _thumb(
		hand: Skeleton3D,
		yaw: float,
		flex: float,
		roll: float,
		second: float,
		tip: float
) -> void:
	var swivel := Quaternion(Vector3.UP, DEG * yaw) * Quaternion(Vector3.FORWARD, DEG * flex)
	hand.set_bone_pose_rotation(13, swivel * Quaternion(Vector3.RIGHT, DEG * roll))
	hand.set_bone_pose_rotation(14, Quaternion(Vector3.FORWARD, DEG * second))
	hand.set_bone_pose_rotation(15, Quaternion(Vector3.FORWARD, DEG * tip))


# Only the local Ward instance omits the two baked open gloves. Cache
# the skin weights on the right rim of the gorget, under the stock pad.
func fit(performer: Skeleton3D) -> void:
	var plate: MeshInstance3D = performer.get_node("Gorget/Enamel")
	var bind: Array = plate.mesh.surface_get_arrays(0)
	var vertex: Vector3 = bind[Mesh.ARRAY_VERTEX][SHOULDER_SEAM]
	for i: int in 4:
		var slot: int = 4 * SHOULDER_SEAM + i
		var bone: int = bind[Mesh.ARRAY_BONES][slot]
		var weight: float = bind[Mesh.ARRAY_WEIGHTS][slot]
		if weight > 0.0:
			var key: StringName = plate.skin.get_bind_name(bone)
			_plate_bones.append(performer.find_bone(key) if key else plate.skin.get_bind_bone(bone))
			_plate_points.append(plate.skin.get_bind_pose(bone) * vertex)
			_plate_weights.append(weight)
	for item: MeshInstance3D in [
		performer.get_node("char1"),
		performer.get_node("Harness/Fittings"),
	]:
		var data: Array = item.mesh.surface_get_arrays(0)
		var points: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
		var faces: PackedInt32Array = data[Mesh.ARRAY_INDEX]
		var count: int = 0
		for i: int in range(0, faces.size(), 3):
			if (
					absf(points[faces[i]].x) > 0.731
					or absf(points[faces[i + 1]].x) > 0.731
					or absf(points[faces[i + 2]].x) > 0.731
			):
				continue
			faces[count] = faces[i]
			faces[count + 1] = faces[i + 1]
			faces[count + 2] = faces[i + 2]
			count += 3
		faces.resize(count)
		data[Mesh.ARRAY_INDEX] = faces
		if item.name == &"char1":
			_fix_sole(item.skin, data, points)
		var sleeved := ArrayMesh.new()
		sleeved.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, data)
		item.mesh = sleeved


# In the imported idle, the shins can contribute forty percent of a boot
# pad's movement. Make the tread follow ankle and toe together on landing.
func _fix_sole(skin: Skin, data: Array, points: PackedVector3Array) -> void:
	var slots: Dictionary[StringName, int] = {}
	for i: int in skin.get_bind_count():
		slots[skin.get_bind_name(i)] = i
	var bones: PackedInt32Array = data[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = data[Mesh.ARRAY_WEIGHTS]
	for j: int in points.size():
		if points[j].y >= 0.145:
			continue
		var foot: int = slots[&"LeftFoot" if points[j].x > 0 else &"RightFoot"]
		var shin: int = slots[&"LeftLeg" if points[j].x > 0 else &"RightLeg"]
		var ankle: int = -1
		var calf: int = -1
		for k: int in 4:
			var id: int = j * 4 + k
			if bones[id] == foot:
				ankle = id
			elif bones[id] == shin:
				calf = id
		if calf >= 0 and ankle >= 0:
			var transfer: float = weights[calf] * (1.0 - smoothstep(0.035, 0.145, points[j].y))
			weights[calf] -= transfer
			weights[ankle] += transfer
	data[Mesh.ARRAY_WEIGHTS] = weights


func aim(gun: Node3D, actor: Skeleton3D, hands: Array, target: Vector3, punch: float) -> void:
	var pad := Vector3.ZERO
	for k: int in _plate_bones.size():
		pad += (actor.get_bone_global_pose(_plate_bones[k]) * _plate_points[k]) * _plate_weights[k]
	pad = actor.to_global(pad)
	var right: Vector3 = actor.to_global(actor.get_bone_global_pose(hands[1].top).origin)
	var line: Basis = Basis.looking_at(target - pad, Vector3.UP)
	var height: float = clampf(STOCK.y + (line.y.dot(pad - right) + 0.071) / 1.32, 0.04, 0.144)
	# Keep the bore aimed at the original subject while the heel bears on
	# the shoulder trim. Recoil pivots around that contact, never the lens.
	var contact := Vector3(-0.0304, height, 0.191 - 0.0165 * height)
	var axis: Vector3 = pad + line * ((STOCK - contact) * 1.32)
	line = Basis.looking_at(target - axis, Vector3.UP)
	line = line.rotated(line.x, punch * 0.063).scaled(Vector3.ONE * 1.32)
	gun.global_transform = Transform3D(line, pad - line * contact)
	for side: int in 2:
		var arm: RefCounted = hands[side + 1]
		var glove: Skeleton3D = _right if side == 0 else _left
		var bracer: Node3D = _right_arm if side == 0 else _left_arm
		var into: Transform3D = actor.global_transform.affine_inverse() * global_transform
		var wrist: Vector3 = glove.position - glove.basis.x * 1.8
		var pole := Vector3(-32 if side == 0 else 32, -42, -6)
		arm.solve(actor, into * wrist, pole, 1.0)
		var elbow: Vector3 = into.affine_inverse() * actor.get_bone_global_pose(arm.hinge).origin
		_sleeve(bracer, glove.position, glove.position - elbow, false)


func perform(t: float, age: float, body: bool) -> void:
	# The hand on the breaker exits below the lens before the rifle rises.
	_left.visible = t < 13.8 or t >= 56.93
	_left_arm.visible = _left.visible
	if not get_parent().visible:
		return
	var squeeze: float = 1.0 - smoothstep(0.01, 0.123, age)
	var trigger: Vector4 = GRIP[0]
	trigger.y -= 2.2 * (1.0 - squeeze)
	trigger.z -= 4.8 * (1.0 - squeeze)
	_bend(_right, 0, trigger)
	if not body:
		_sleeve(_left_arm, LEFT, Vector3(0.701, 0.523, -0.484), true)
		_sleeve(_right_arm, RIGHT, Vector3(-0.338, 0.476, -0.81), true)


func _sleeve(sleeve: Node3D, origin: Vector3, towards: Vector3, first_person: bool) -> void:
	var forward: Vector3 = towards.normalized()
	var up: Vector3 = Vector3.UP.slide(forward).normalized()
	sleeve.transform = Transform3D(Basis(forward, up, forward.cross(up)), origin)
	sleeve.get_node("Sleeve").visible = first_person
