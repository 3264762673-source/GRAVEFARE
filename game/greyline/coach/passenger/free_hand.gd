extends RefCounted
## Articulate the existing passenger glove. The shared actor ends at RightHand.
## The four bent finger shells and the opposed thumb already exist on both
## skinned surfaces. Add child joints only to this skeleton, with the pivots
## in the original ReachBody bind coordinates. No replacement geometry.

# Each row runs from the first knuckle to the distal joint. The fourth
# coordinate gives the opening from the modelled fist, in degrees.
const JOINTS: Array[Vector4] = [
	Vector4(-0.808, 1.374, 0.0355, 30),
	Vector4(-0.832, 1.349, 0.0355, 39),
	Vector4(-0.823, 1.319, 0.0355, 32),
	Vector4(-0.811, 1.378, 0.0638, 33),
	Vector4(-0.840, 1.351, 0.0638, 44),
	Vector4(-0.829, 1.315, 0.0638, 35),
	Vector4(-0.815, 1.382, 0.0966, 36),
	Vector4(-0.847, 1.352, 0.0966, 47),
	Vector4(-0.833, 1.311, 0.0966, 38),
	Vector4(-0.813, 1.381, 0.1307, 38),
	Vector4(-0.842, 1.351, 0.1307, 51),
	Vector4(-0.831, 1.313, 0.1307, 41),
	Vector4(-0.735, 1.356, 0.134, 16),
	Vector4(-0.765, 1.348, 0.149, 17),
]
const FAN := [-4.8, -1.3, 1.0, 4.7]
const RELAX := [2.27, 2.18, 2.09, 2.00, 1.91]
# ReachFittings contains three solid plates per finger and one inlay on
# the proximal plate. The two side rivets turn with the middle plates.
const PLATES := [
	9166,
	9239,
	9300,
	9373,
	9393,
	9466,
	9527,
	9600,
	9620,
	9720,
	9806,
	9906,
	9936,
	10036,
	10122,
	10222,
	10242,
]
var _rig: Skeleton3D
var _first: int
var _wrist: int
var _slot: int
var _bind: Transform3D
var _pivots := PackedVector3Array()
var _surfaces: Array[MeshInstance3D]
var _originals: Array[ArrayMesh]
var _skins: Array[Skin]
var _posed: Array[ArrayMesh]
var _active_skins: Array[Skin]
var _active := false


func setup(
		rig: Skeleton3D,
		body: MeshInstance3D,
		gear: MeshInstance3D,
		seated: ArrayMesh,
		armour: ArrayMesh,
		wrist_slot: int
) -> void:
	_rig = rig
	_first = rig.get_bone_count()
	_wrist = rig.find_bone(&"RightHand")
	_slot = wrist_slot
	_bind = body.skin.get_bind_pose(_slot)
	_surfaces = [body, gear]
	_originals = [seated, armour]
	_skins = [body.skin, gear.skin]
	for i: int in JOINTS.size():
		var key: Vector4 = JOINTS[i]
		var pivot: Vector3 = _bind * Vector3(key.x, key.y, key.z)
		var bone: int = rig.add_bone("PassengerDigit%d" % i)
		var root: bool = i % 3 == 0
		rig.set_bone_parent(bone, _wrist if root else bone - 1)
		var offset: Vector3 = pivot if root else pivot - _pivots[i - 1]
		rig.set_bone_rest(bone, Transform3D(Basis.IDENTITY, offset))
		rig.reset_bone_pose(bone)
		_pivots.append(pivot)
	for side: int in 2:
		var skin: Skin = _skins[side].duplicate()
		var start: int = skin.get_bind_count()
		for i: int in JOINTS.size():
			var local: Transform3D = skin.get_bind_pose(_slot)
			local.origin -= _pivots[i]
			skin.add_bind(_first + i, local)
		_active_skins.append(skin)
		_posed.append(_attach(_originals[side], start, side == 1))


func release() -> void:
	if not _active:
		return
	for i: int in 2:
		_surfaces[i].mesh = _originals[i]
		_surfaces[i].skin = _skins[i]
	for i: int in JOINTS.size():
		_rig.reset_bone_pose(_first + i)
	_active = false


func pose(seconds: float) -> void:
	if not _active:
		for i: int in 2:
			_surfaces[i].skin = _active_skins[i]
			_surfaces[i].mesh = _posed[i]
		_active = true
	var curl: Vector3 = -_bind.basis.z.normalized()
	var spread: Vector3 = _bind.basis.y.normalized()
	for i: int in JOINTS.size():
		var finger: int = floori(i / 3.0)
		var onset: float = RELAX[finger] + 0.033 * (i % 3)
		var amount: float = 1.0 - smoothstep(onset, onset + 0.72, seconds)
		var angle: float = deg_to_rad(JOINTS[i].w) * amount
		var turn := Quaternion(curl, angle)
		if finger == 4:
			turn = Quaternion(spread, angle) * Quaternion(curl, angle * 0.35)
		elif i % 3 == 0:
			turn = Quaternion(spread, deg_to_rad(FAN[finger]) * amount) * turn
		_rig.set_bone_pose_rotation(_first + i, turn)


func _attach(original: ArrayMesh, start: int, rigid: bool) -> ArrayMesh:
	var data: Array = original.surface_get_arrays(0)
	var points: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
	var ids: PackedInt32Array = data[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = data[Mesh.ARRAY_WEIGHTS]
	for i: int in points.size():
		var k: int = i * 4
		if ids[k] != _slot:
			continue
		if rigid:
			var plate: int = _plate(i)
			if plate >= 0:
				ids[k] = start + plate
			continue
		var link: Vector2 = _link(points[i])
		if link.y <= 0.0:
			continue
		var base: int = start + int(link.x)
		var lower: int = floori(link.y)
		if lower > 0:
			ids[k] = base + lower - 1
		# Split only the original wrist share. Preserve the forearm
		# influence in slot one, including at the thumb root.
		var part: float = link.y - lower
		if part > 0.0:
			ids[k + 2] = base + lower
			weights[k + 2] = weights[k] * part
			weights[k] -= weights[k + 2]
	data[Mesh.ARRAY_BONES] = ids
	data[Mesh.ARRAY_WEIGHTS] = weights
	var result := ArrayMesh.new()
	result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, data)
	result.surface_set_material(0, original.surface_get_material(0))
	return result


func _plate(i: int) -> int:
	if i >= 8866 and i < 8946:
		return 12 if i < 8906 else 13
	if i >= 9006 and i < 9166:
		return 10 if i < 9086 else 1
	if i < PLATES[0] or i >= PLATES[-1]:
		return -1
	var section: int = PLATES.bsearch(i, false) - 1
	var part: int = section % 4
	return 3 * floori(section / 4.0) + (0 if part == 3 else part)


func _link(p: Vector3) -> Vector2:
	# Follow the arc of the curled glove, from the back of the knuckle
	# to the padded tip. This also gives coincident seam vertices the
	# same pair of joints on either side of a UV split.
	if p.z > 0.136 and p.x > -0.810 and p.y < 1.363:
		var thumb: float = smoothstep(0.734, 0.760, -p.x) + smoothstep(0.760, 0.785, -p.x)
		return Vector2(12, thumb)
	if p.x > -0.785 or (p.x > -0.807 and p.y >= 1.333):
		return Vector2.ZERO
	var base: int = 0 if p.z < 0.0496 else 3
	if p.z >= 0.078:
		base = 6 if p.z < 0.115 else 9
	var angle: float = atan2(1.346 - p.y, -p.x - 0.807)
	var level: float = smoothstep(-1.60, -0.89, angle)
	level += smoothstep(-0.57, 0.34, angle) + smoothstep(0.66, 1.41, angle)
	return Vector2(base, level)
