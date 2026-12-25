extends RefCounted
## Retargets shared and project locomotion to the live visual's rest geometry.

const SharedMotions := preload("res://addons/gamewave_sdk/character/appearance/heimdall/shared_motions.gd")
const CLAVICLE_SWING_WEIGHT := 0.2
const PATH := "res://gamewave_motions/locomotion.res"
const MAIN_CHILD := {
	"Arm": "ForeArm", "ForeArm": "Hand", "UpLeg": "Leg",
	"Leg": "Foot", "Foot": "ToeBase", "Hand": "HandMiddle1",
}

static func project_library() -> AnimationLibrary:
	if ResourceLoader.exists(PATH, "AnimationLibrary"):
		return load(PATH) as AnimationLibrary
	return null

static func _palm(points: Dictionary, side: String) -> Basis:
	var hand := side + "Hand"
	if not points.has(hand + "Middle1") or not points.has(hand + "Index1") or not points.has(hand + "Pinky1"):
		return Basis()
	var along: Vector3 = ((points[hand + "Middle1"] as Vector3) - points[hand]).normalized()
	var across: Vector3 = ((points[hand + "Index1"] as Vector3) - points[hand + "Pinky1"]).slide(along).normalized()
	if along.is_zero_approx() or across.is_zero_approx():
		return Basis()
	return Basis(across, along, across.cross(along))

static func _alignments(names: Array[String], source: Dictionary, target: Dictionary) -> Dictionary:
	var result := {}
	for side in ["Left", "Right"]:
		var hand: String = side + "Hand"
		var palm := Basis.IDENTITY
		if source.has(hand + "Middle1") and source.has(hand + "Index1") and source.has(hand + "Pinky1") and target.has(hand + "Middle1") and target.has(hand + "Index1") and target.has(hand + "Pinky1"):
			palm = _palm(source, side) * _palm(target, side).inverse()
		for name in names:
			if not name.begins_with(side) or not source.has(name):
				continue
			var suffix := name.trim_prefix(side)
			var child := ""
			var base := palm if suffix in ["ForeArm", "Arm"] else Basis.IDENTITY
			if name.begins_with(hand):
				base = palm
				if name != hand and name.right(1).is_valid_int():
					child = name.left(-1) + str(name.right(1).to_int() + 1)
			if MAIN_CHILD.has(suffix):
				child = side + MAIN_CHILD[suffix]
			if target.has(child) and source.has(child):
				var from: Vector3 = (base * ((target[child] as Vector3) - target[name])).normalized()
				var to: Vector3 = ((source[child] as Vector3) - source[name]).normalized()
				if not from.is_zero_approx() and not to.is_zero_approx():
					base = Basis(Quaternion(from, to)) * base
			result[name] = base
	return result

static func fit(source_clip: Animation, labels: Array[StringName], parents: PackedInt32Array,
		rest: Array[Transform3D], local_rest: Array[Transform3D], placement: Transform3D,
		floor_y: float, leg_length: float, reference_speed: float, running: bool) -> Animation:
	var source: Dictionary = source_clip.get_meta("source_rest_points", {})
	var hip_input := source_clip.find_track(^".:Hips", Animation.TYPE_POSITION_3D)
	if hip_input < 0 or source_clip.track_get_key_count(hip_input) < 2:
		return null
	var order := SharedMotions.topological_order(parents)
	if order.size() != labels.size():
		return null
	var names: Array[String] = []
	var target := {}
	for i in labels.size():
		var name := String(labels[i]).trim_prefix("mixamorig_").trim_prefix("mixamorig:")
		names.append(name)
		target[name] = rest[i].origin
	for name in ["Hips", "LeftUpLeg", "LeftLeg", "LeftFoot", "RightFoot"]:
		if not source.has(name) or not target.has(name):
			return null
	var source_leg := (source.LeftUpLeg as Vector3).distance_to(source.LeftLeg) + (source.LeftLeg as Vector3).distance_to(source.LeftFoot)
	if source_leg < 0.001:
		return null
	var scale := leg_length / source_leg
	var calibration := _alignments(names, source, target)
	var clip := Animation.new()
	var stride := float(source_clip.get_meta("forward_stride", 0.0)) * scale
	clip.length = stride / reference_speed if stride > leg_length * 0.1 else source_clip.length
	var time_scale := clip.length / source_clip.length
	clip.loop_mode = Animation.LOOP_LINEAR
	var left_shoulder := names.find("LeftShoulder")
	var right_shoulder := names.find("RightShoulder")
	var inputs := PackedInt32Array()
	var outputs := PackedInt32Array()
	var offsets: Array[Basis] = []
	for i in names.size():
		inputs.append(source_clip.find_track(NodePath(".:" + names[i]), Animation.TYPE_ROTATION_3D))
		outputs.append(clip.add_track(Animation.TYPE_ROTATION_3D))
		clip.track_set_path(outputs[i], NodePath(".:" + String(labels[i])))
		offsets.append(calibration.get(names[i], Basis.IDENTITY) * rest[i].basis.orthonormalized())
	var hips := names.find("Hips")
	var pos := clip.add_track(Animation.TYPE_POSITION_3D)
	clip.track_set_path(pos, NodePath(".:" + String(labels[hips])))
	var contacts := PackedInt32Array()
	for name in ["LeftFoot", "LeftToeBase", "RightFoot", "RightToeBase"]:
		if names.has(name):
			contacts.append(names.find(name))
	var lowest := INF
	var hip_keys := PackedVector3Array()
	# Apply the same relaxed grip on every skeleton. Measure curl against the
	# captured pose so an already bent joint can also relax towards the target.
	var grip := Vector3(30, 39, 21) if running else Vector3(10, 14, 7)
	var digits := {}
	var wrists := {}
	for side: String in ["Left", "Right"]:
		var hand := side + "Hand"
		var wrist := names.find(hand)
		var forearm := names.find(side + "ForeArm")
		if wrist < 0 or forearm < 0 or inputs[wrist] < 0 or inputs[forearm] < 0:
			continue
		if not source.has(hand + "Middle1") or not source.has(hand + "Index1") or not source.has(hand + "Pinky1"):
			continue
		var palm := _palm(source, side)
		var axis := palm.x * (-1.0 if side == "Left" else 1.0)
		wrists[wrist] = {
			"forearm": forearm, "along": palm.y,
			"incoming": ((source[hand] as Vector3) - source[side + "ForeArm"]).normalized()
		}
		for digit: String in ["Index", "Middle", "Ring", "Pinky", "Thumb"]:
			for segment in 3:
				var name := hand + digit + str(segment + 1)
				var i := names.find(name)
				var tip := hand + digit + str(segment + 2)
				if i < 0 or parents[i] < 0 or inputs[parents[i]] < 0 or inputs[i] < 0 or not source.has(tip):
					continue
				var ray: Vector3 = ((source[tip] as Vector3) - source[name]).normalized()
				var thumb_base := digit == "Thumb" and segment == 0
				if digit == "Thumb" and (not thumb_base or not source.has(hand + "Index2")):
					continue
				digits[i] = {"wrist": wrist, "axis": axis, "ray": ray, "bend": deg_to_rad(grip[segment])}
				if thumb_base:
					digits[i]["toward_index"] = ((source[hand + "Index2"] as Vector3) - source[name]).normalized()
	for key in source_clip.track_get_key_count(hip_input):
		var time := source_clip.track_get_key_time(hip_input, key)
		var sample := time if key + 1 < source_clip.track_get_key_count(hip_input) else 0.0
		var pose: Array[Transform3D] = []
		pose.resize(names.size())
		var corrections: Array[Basis] = []
		corrections.resize(names.size())
		corrections.fill(Basis.IDENTITY)
		var motions: Array[Quaternion] = []
		motions.resize(names.size())
		motions.fill(Quaternion.IDENTITY)
		for i in names.size():
			if inputs[i] >= 0:
				motions[i] = source_clip.rotation_track_interpolate(inputs[i], sample)
		for i: int in order:
			var parent := placement if parents[i] < 0 else pose[parents[i]]
			var bone := parent * local_rest[i]
			var adjustment := Basis.IDENTITY if parents[i] < 0 else corrections[parents[i]]
			var motion := motions[i]
			if inputs[i] >= 0:
				if wrists.has(i):
					var wrist: Dictionary = wrists[i]
					var incoming: Vector3 = motions[wrist.forearm] * wrist.incoming
					var along: Vector3 = motion * wrist.along
					# Ease out wrist bend while retaining the captured forearm roll.
					adjustment *= Basis(Quaternion.IDENTITY.slerp(Quaternion(along, incoming), 0.70))
				elif digits.has(i):
					var digit: Dictionary = digits[i]
					var hand_motion := motions[int(digit.wrist)]
					var current: Vector3 = motion * digit.ray
					if digit.has("toward_index"):
						var toward: Vector3 = hand_motion * digit.toward_index
						var swing := Quaternion(current, toward)
						var limit := deg_to_rad(18.0 if running else 8.0)
						adjustment *= Basis(Quaternion.IDENTITY.slerp(swing, minf(0.55, limit / maxf(swing.get_angle(), 0.001))))
					else:
						var axis: Vector3 = hand_motion * digit.axis
						var straight: Vector3 = motions[parents[i]] * digit.ray
						var bend := straight.slide(axis).signed_angle_to(current.slide(axis), axis)
						adjustment *= Basis(axis, 0.85 * wrapf(float(digit.bend) - bend, -PI, PI))
				var orientation := adjustment * Basis(motion) * offsets[i]
				if i == left_shoulder or i == right_shoulder:
					# Keep the clavicle near its neutral orientation relative to the
					# moving chest. The upper arm still follows its own world track.
					orientation = bone.basis.orthonormalized().slerp(orientation, CLAVICLE_SWING_WEIGHT)
				bone.basis = orientation * Basis.from_scale(rest[i].basis.get_scale())
			corrections[i] = adjustment
			if i == hips:
				bone.origin = rest[i].origin + source_clip.position_track_interpolate(hip_input, sample) * scale
				hip_keys.append(parent.affine_inverse() * bone.origin)
			pose[i] = bone
			var rotation := parent.basis.orthonormalized().inverse() * bone.basis.orthonormalized()
			clip.rotation_track_insert_key(outputs[i], time * time_scale, rotation.get_rotation_quaternion())
		for i in contacts:
			lowest = minf(lowest, pose[i].origin.y - (rest[i].origin.y - floor_y))
	var hip_parent := placement if parents[hips] < 0 else rest[parents[hips]]
	var lift := hip_parent.basis.inverse() * Vector3.DOWN * lowest
	for key in hip_keys.size():
		clip.position_track_insert_key(pos, source_clip.track_get_key_time(hip_input, key) * time_scale, hip_keys[key] + lift)
	return clip
