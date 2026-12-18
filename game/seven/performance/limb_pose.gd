extends RefCounted
## Stateless two-link solve in the imported performer's skeleton space.
## Only the bone indices are cached. Centres, poles and contact orientations
## come from the current clip every time, including a backwards seek.

var _rig_id: int = 0
var _version: int = -1
var _hips: int
var _head: int
var _left: Chain
var _right: Chain
var _glove: Chain


func bind(rig: Skeleton3D) -> void:
	if _rig_id == rig.get_instance_id() and _version == rig.get_version():
		return
	_rig_id = rig.get_instance_id()
	_version = rig.get_version()
	_hips = rig.find_bone(&"Hips")
	_head = rig.find_bone(&"Head")
	_left = Chain.new(rig, &"LeftFoot")
	_right = Chain.new(rig, &"RightFoot")
	_glove = Chain.new(rig, &"LeftHand")


func shift(rig: Skeleton3D, offset: Vector3) -> void:
	if _hips < 0 or _left.top < 0 or _right.top < 0 or offset.is_zero_approx():
		return
	var left: Transform3D = rig.get_bone_global_pose(_left.end)
	var right: Transform3D = rig.get_bone_global_pose(_right.end)
	var safe: float = minf(_left.limit(rig, offset), _right.limit(rig, offset))
	rig.set_bone_pose_position(_hips, rig.get_bone_pose_position(_hips) + offset * safe)
	_left.plant(rig, left)
	_right.plant(rig, right)


func reach(rig: Skeleton3D, weights: Vector3, mark: Vector3, roll: float) -> void:
	if _head < 0 or _glove.top < 0 or weights.is_zero_approx():
		return
	var start: Vector3 = rig.get_bone_global_pose(_glove.end).origin
	var shoulder: Vector3 = rig.get_bone_global_pose(_glove.top).origin
	var head: Vector3 = rig.get_bone_global_pose(_head).origin
	var sum: float = weights.x + weights.y + weights.z
	weights /= maxf(1.0, sum)
	var amount: float = minf(1.0, sum)
	# Smoothly follow whichever sits farther forward, the ear or the
	# pauldron. The latter overtakes the visor during the winch recoil.
	var radio: Vector3 = head + Vector3(27, -3, 26)
	var clearance: float = shoulder.z + 27.0 - radio.z
	radio.z += 0.5 * (clearance + sqrt(clearance * clearance + 4.0))
	var goal: Vector3 = start * (1.0 - amount)
	goal += radio * weights.x
	goal += (shoulder + Vector3(-19, -15, 22)) * weights.y
	goal += (shoulder + mark) * weights.z
	# Sweep around the breastplate on the way to the receiver, and turn
	# the raised forearm outward to clear the lower shoulder rim.
	goal += Vector3(3, -1, 8) * (4.0 * amount * (1.0 - amount))
	goal.z += 8.0 * weights.x * weights.y
	_glove.solve(rig, goal, Vector3(16, -26, -7), amount)
	roll -= deg_to_rad(26.0) * weights.x
	if not is_zero_approx(roll):
		# Turn the vambrace with the glove, about the elbow-to-wrist axis.
		# In forearm-local space this is the hand's translation direction.
		var axis: Vector3 = rig.get_bone_pose_position(_glove.end).normalized()
		var rest: Quaternion = rig.get_bone_pose_rotation(_glove.hinge)
		rig.set_bone_pose_rotation(_glove.hinge, (rest * Quaternion(axis, roll)).normalized())


## Preserve the authored knuckle orientation while shifting the elbow and
## wrist together. A contact track never feeds back into the next sample.
func seat_glove(rig: Skeleton3D, offset: Vector3) -> void:
	if offset.is_zero_approx():
		return
	bind(rig)
	if _glove.top < 0:
		return
	var target: Transform3D = rig.get_bone_global_pose(_glove.end)
	target.origin += offset
	_glove.plant(rig, target)


class Chain:
	var top: int
	var hinge: int
	var end: int

	func _init(rig: Skeleton3D, bone: StringName) -> void:
		end = rig.find_bone(bone)
		hinge = rig.get_bone_parent(end) if end >= 0 else -1
		top = rig.get_bone_parent(hinge) if hinge >= 0 else -1

	# Maximum travel before the effective length of a planted leg runs out.
	func limit(rig: Skeleton3D, offset: Vector3) -> float:
		var a: Vector3 = rig.get_bone_global_pose(top).origin
		var b: Vector3 = rig.get_bone_global_pose(hinge).origin
		var c: Vector3 = rig.get_bone_global_pose(end).origin
		var length: float = a.distance_to(b) + b.distance_to(c)
		var slack: float = maxf(0.0, length * length - a.distance_squared_to(c))
		var dot: float = (c - a).dot(offset)
		var step: float = offset.length_squared()
		return clampf((dot + sqrt(dot * dot + step * slack)) / step, 0.0, 1.0)

	func plant(rig: Skeleton3D, target: Transform3D) -> void:
		solve(rig, target.origin)
		var parent: Quaternion = rig.get_bone_global_pose(hinge).basis.get_rotation_quaternion()
		var sole: Quaternion = target.basis.get_rotation_quaternion()
		rig.set_bone_pose_rotation(end, (parent.inverse() * sole).normalized())

	func solve(
			rig: Skeleton3D,
			target: Vector3,
			pole: Vector3 = Vector3.ZERO,
			influence: float = 0.0
	) -> void:
		var a: Vector3 = rig.get_bone_global_pose(top).origin
		var b: Vector3 = rig.get_bone_global_pose(hinge).origin
		var c: Vector3 = rig.get_bone_global_pose(end).origin
		var upper: float = a.distance_to(b)
		var lower: float = b.distance_to(c)
		var axis: Vector3 = a.direction_to(target)
		var distance: float = clampf(
				a.distance_to(target),
				absf(upper - lower) + 0.001,
				upper + lower - 0.001
		)
		var along: float = (upper * upper + distance * distance - lower * lower) / (2.0 * distance)
		var height: float = sqrt(maxf(0.0, upper * upper - along * along))
		var bend: Vector3 = (b - a).lerp(pole, influence).slide(axis).normalized()
		if bend.is_zero_approx() or axis.is_zero_approx():
			return
		var first: Vector3 = axis * along + bend * height
		_aim(rig, top, b - a, first)
		var second: Vector3 = rig.get_bone_global_pose(end).origin - (a + first)
		_aim(rig, hinge, second, axis * distance - first)

	func _aim(rig: Skeleton3D, joint: int, source: Vector3, desired: Vector3) -> void:
		var offset := Quaternion(source.normalized(), desired.normalized())
		var frame: Quaternion = rig.get_bone_global_pose(joint).basis.get_rotation_quaternion()
		var local: Quaternion = frame.inverse() * offset * frame
		rig.set_bone_pose_rotation(joint, (rig.get_bone_pose_rotation(joint) * local).normalized())
