extends SkeletonModifier3D
## Hand over the last displayed pose to a different rigid body. Its death
## clip and physics start on time. Only the pose difference decays, in local
## bone space, so the head, mask, hands and hanging armour stay connected.

@export_range(0.08, 0.35, 0.01) var seconds: float = 0.16

var _age: float
var _from: Array[Transform3D] = []


func catch_pose(source: Skeleton3D, turned: Dictionary[int, Quaternion]) -> void:
	var rig: Skeleton3D = get_skeleton()
	if rig == null or source.get_bone_count() != rig.get_bone_count():
		return
	_from.resize(rig.get_bone_count())
	for i: int in _from.size():
		var pose: Transform3D = source.get_bone_pose(i)
		if turned.has(i):
			pose.basis = Basis(turned[i]).scaled_local(pose.basis.get_scale())
		_from[i] = pose
		rig.set_bone_pose(i, pose)
	_age = 0.0
	active = true
	# The body can arrive between animation updates. Apply its first pose
	# now, before the first screen draw or physics movement.
	rig.advance(0.0)


func _process_modification_with_delta(delta: float) -> void:
	var rig: Skeleton3D = get_skeleton()
	if rig == null or _from.is_empty():
		return
	if _age >= seconds:
		_from.clear()
		active = false
		return
	var blend: float = smoothstep(0.0, seconds, _age)
	for i: int in _from.size():
		rig.set_bone_pose(i, _from[i].interpolate_with(rig.get_bone_pose(i), blend))
	_age += delta
