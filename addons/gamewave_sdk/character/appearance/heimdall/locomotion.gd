extends RefCounted
## Builds the same motion set on the visual's rest skeleton at load time.

const CapturedGait := preload("res://addons/gamewave_sdk/character/appearance/heimdall/captured_gait.gd")
const SharedMotions := preload("res://addons/gamewave_sdk/character/appearance/heimdall/shared_motions.gd")

const SHARED_GAIT_PATH := "res://addons/gamewave_sdk/character/appearance/heimdall/gait_actions.res"
const WALKS_AT := 3.3
const RUNS_AT := 6.6
const WALK_STANCE := 0.60
const RUN_STANCE := 0.36
## Natural ankle separation relative to hip joint spacing.
const STANCE_HIP_RATIO := 1.1
## Narrower stance ratio for compact wide-hipped rigs.
const COMPACT_STANCE_HIP_RATIO := 0.90
## Leg length in world units for the reference walking and running periods.
const REFERENCE_LEG_LENGTH := 1.45
const TOE_OUT := 0.14
## Torso-to-leg rest ratio ramp blending standard (<=0.98) to compact (>=1.22) proportions.
const COMPACT_RATIO_MIN := 0.98
const COMPACT_RATIO_MAX := 1.22
## Outward upper-arm spread bounds (degrees) blended continuously from standard to compact rigs.
const _STANDARD_ARM_SPREAD_DEGREES := {"idle": 9.0, "walk": 10.0, "run": 4.0}
const _COMPACT_ARM_SPREAD_DEGREES := {"idle": 4.0, "walk": 4.0, "run": 0.0}
## Preserves historical upper-arm spread for creator-owned project locomotion.res clips.
const _PROJECT_ARM_SPREAD_DEGREES := {"walk": 14.0, "run": 7.0}
## Minimum comfortable cycle durations (seconds) at reference speeds so
## short-legged avatars never scramble at excessive step frequencies.
const MIN_WALK_CYCLE := 0.68
const MIN_RUN_CYCLE := 0.76
## CMU subject 35 walks about 1.6 leg lengths per full stride and jogs about 2.8.
## At the reference speeds these distances set the walk and run periods.
const CLIPS := {"idle": 5.6, "walk": 0.70, "run": 0.61, "jump": 0.245, "fall": 3.8, "land": 0.18}
const LIMBS := [
	["LeftUpLeg", "LeftLeg", "LeftFoot"], ["RightUpLeg", "RightLeg", "RightFoot"],
	["LeftArm", "LeftForeArm", "LeftHand"], ["RightArm", "RightForeArm", "RightHand"],
]
const REQUIRED := [
	"Hips", "Spine1", "Neck", "Head", "LeftUpLeg", "LeftLeg", "LeftFoot", "LeftToeBase",
	"RightUpLeg", "RightLeg", "RightFoot", "RightToeBase",
	"LeftArm", "LeftForeArm", "LeftHand", "RightArm", "RightForeArm", "RightHand",
]

class SoleSurface extends RefCounted:
	var leg_sides := PackedInt32Array()
	var binds: Array[Transform3D]
	var vertices: PackedVector3Array
	var bones: PackedInt32Array
	var weights: PackedFloat32Array

var _captured_gait: AnimationLibrary
var _project_gait := false
var _compact := 0.0
var _sole_surfaces: Array[SoleSurface] = []
var _names: Array[StringName] = []
var _parents := PackedInt32Array()
var _order := PackedInt32Array()
var _local_rest: Array[Transform3D] = []
var _to_view: Transform3D
var _bones: Dictionary[String, int] = {}
var _rest: Array[Transform3D] = []
var _limbs: Array[Vector3i] = []
var _ankles: Array[Vector3] = []
var _foot_turns: Array[Basis] = []
var _foot_contacts: Array[Vector3] = []
var _leg: float
var _floor: float
var _neck_level := Basis.IDENTITY
var _inner_reach := Vector2.ZERO


static func compact_proportion(torso_length: float, leg_length: float) -> float:
	if leg_length < 0.05:
		return 0.0
	return clampf((torso_length / leg_length - COMPACT_RATIO_MIN) / (COMPACT_RATIO_MAX - COMPACT_RATIO_MIN), 0.0, 1.0)


static func torso_to_leg_ratio(rig: Skeleton3D) -> float:
	if rig == null:
		return 0.0
	var indices := {}
	for key: String in ["Hips", "Head", "LeftUpLeg", "LeftLeg", "LeftFoot", "RightUpLeg", "RightLeg", "RightFoot"]:
		var idx := rig.find_bone("mixamorig_" + key)
		if idx < 0:
			idx = rig.find_bone("mixamorig:" + key)
		if idx < 0:
			idx = rig.find_bone(key)
		if idx < 0:
			return 0.0
		indices[key] = idx
	var pos := func(key: String) -> Vector3:
		return rig.get_bone_global_rest(int(indices[key])).origin
	var left_leg := (pos.call("LeftUpLeg") as Vector3).distance_to(pos.call("LeftLeg") as Vector3) \
		+ (pos.call("LeftLeg") as Vector3).distance_to(pos.call("LeftFoot") as Vector3)
	var right_leg := (pos.call("RightUpLeg") as Vector3).distance_to(pos.call("RightLeg") as Vector3) \
		+ (pos.call("RightLeg") as Vector3).distance_to(pos.call("RightFoot") as Vector3)
	var leg := (left_leg + right_leg) * 0.5
	if leg < 0.05:
		return 0.0
	return (pos.call("Hips") as Vector3).distance_to(pos.call("Head") as Vector3) / leg


func capture(rig: Skeleton3D, to_view: Transform3D, model: Node3D) -> bool:
	if rig.get_bone_count() > 96 or not to_view.is_finite() or to_view.basis.determinant() <= 0.0:
		return false
	_captured_gait = CapturedGait.project_library()
	_project_gait = _captured_gait != null
	_to_view = to_view
	for name: String in REQUIRED:
		var index := rig.find_bone("mixamorig_" + name)
		if index < 0:
			index = rig.find_bone("mixamorig:" + name)
		if index < 0:
			index = rig.find_bone(name)
		if index < 0:
			return false
		_bones[name] = index
	for index in rig.get_bone_count():
		var rest := to_view * rig.get_bone_global_rest(index)
		if not rest.is_finite() or rest.basis.determinant() <= 0.0:
			return false
		_rest.append(rest)
		_names.append(rig.get_bone_name(index))
		_parents.append(rig.get_bone_parent(index))
		_local_rest.append(rig.get_bone_rest(index))
	_order = SharedMotions.topological_order(_parents)
	if _order.size() != _parents.size():
		return false
	for names: Array in LIMBS:
		var limb := Vector3i(_bones[names[0]], _bones[names[1]], _bones[names[2]])
		if rig.get_bone_parent(limb.z) != limb.y or rig.get_bone_parent(limb.y) != limb.x:
			return false
		_limbs.append(limb)
	var left := _limbs[0]
	var right := _limbs[1]
	_leg = (_length(left) + _length(right)) * 0.5
	if _leg < 0.15 or _leg > 4.0 or _length(left) < 0.8 * _leg or _length(right) < 0.8 * _leg \
			or _rest[left.z].origin.x <= _rest[right.z].origin.x:
		return false
	for limb: Vector3i in _limbs:
		if _rest[limb.x].origin.distance_to(_rest[limb.y].origin) < 0.025 \
				or _rest[limb.y].origin.distance_to(_rest[limb.z].origin) < 0.025:
			return false
	# Level the neck in the frontal plane. Retain the model's forward head angle.
	var neck_to_head := _rest[_bones["Head"]].origin - _rest[_bones["Neck"]].origin
	if neck_to_head.y > 0.0:
		_neck_level = Basis(Vector3.BACK, atan2(neck_to_head.x, neck_to_head.y))
	_compact = compact_proportion(_rest[_bones["Hips"]].origin.distance_to(_rest[_bones["Head"]].origin), _leg)
	if _captured_gait == null and ResourceLoader.exists(SHARED_GAIT_PATH):
		_captured_gait = load(SHARED_GAIT_PATH) as AnimationLibrary
	_capture_sole_surfaces(rig, model)
	return true

# The worker consumes a detached snapshot and only creates Animation resources.
func bake(captured_only := false) -> AnimationLibrary:
	_fit_feet()
	_sole_surfaces.clear()
	var library := AnimationLibrary.new()
	for clip: String in CLIPS:
		if captured_only and clip not in ["walk", "run"]:
			continue
		var motion: Animation
		var src_clip: Animation
		if clip in ["walk", "run"] and _captured_gait != null and _captured_gait.has_animation(clip):
			src_clip = _captured_gait.get_animation(clip)
			var reference_speed := _reference_speed_for_clip(src_clip, clip)
			motion = CapturedGait.fit(src_clip, _names, _parents, _rest, _local_rest, _to_view, _floor, _leg, reference_speed, clip == "run")
		if motion == null:
			if captured_only:
				continue
			motion = _clip(clip, _period(clip))
		var arm_spread := _upper_arm_spread_degrees(clip)
		if arm_spread > 0.05:
			_spread_upper_arms(motion, deg_to_rad(arm_spread))
		if src_clip != null:
			var leg_adduct := _upper_leg_adduction(src_clip, clip)
			if absf(leg_adduct) > 0.002:
				_adduct_upper_legs(motion, leg_adduct)
		library.add_animation(clip, motion)
	return library


func _upper_arm_spread_degrees(clip: String) -> float:
	if _project_gait and _PROJECT_ARM_SPREAD_DEGREES.has(clip):
		return float(_PROJECT_ARM_SPREAD_DEGREES[clip])
	if not _STANDARD_ARM_SPREAD_DEGREES.has(clip):
		return 0.0
	return lerpf(float(_STANDARD_ARM_SPREAD_DEGREES[clip]), float(_COMPACT_ARM_SPREAD_DEGREES[clip]), _compact)


func _reference_speed_for_clip(src_clip: Animation, clip: String) -> float:
	var base_ref := RUNS_AT if clip == "run" else WALKS_AT
	if _project_gait or src_clip == null:
		return base_ref
	var src_pts: Dictionary = src_clip.get_meta("source_rest_points", {})
	if not src_pts.has("LeftUpLeg") or not src_pts.has("LeftLeg") or not src_pts.has("LeftFoot"):
		return base_ref
	var src_leg := (src_pts["LeftUpLeg"] as Vector3).distance_to(src_pts["LeftLeg"] as Vector3) \
		+ (src_pts["LeftLeg"] as Vector3).distance_to(src_pts["LeftFoot"] as Vector3)
	if src_leg < 0.001:
		return base_ref
	var raw_stride := float(src_clip.get_meta("forward_stride", 0.0)) * (_leg / src_leg)
	if raw_stride <= _leg * 0.1:
		return base_ref
	var min_cycle := MIN_RUN_CYCLE if clip == "run" else MIN_WALK_CYCLE
	return minf(base_ref, raw_stride / min_cycle)


func _upper_leg_adduction(src_clip: Animation, clip: String) -> float:
	if _project_gait or src_clip == null or _leg < 0.001:
		return 0.0
	var src_pts: Dictionary = src_clip.get_meta("source_rest_points", {})
	for key: String in ["LeftUpLeg", "RightUpLeg", "LeftLeg", "LeftFoot"]:
		if not src_pts.has(key):
			return 0.0
	var src_leg := (src_pts["LeftUpLeg"] as Vector3).distance_to(src_pts["LeftLeg"] as Vector3) \
		+ (src_pts["LeftLeg"] as Vector3).distance_to(src_pts["LeftFoot"] as Vector3)
	if src_leg < 0.001:
		return 0.0
	var src_hip_ratio := (absf((src_pts["LeftUpLeg"] as Vector3).x - (src_pts["RightUpLeg"] as Vector3).x) * 0.5) / src_leg
	var dst_hip_ratio := (absf(_rest[_limbs[0].x].origin.x - _rest[_limbs[1].x].origin.x) * 0.5) / _leg
	# Positive hip_diff means the target's hips are narrower than the motion source,
	# so legs splay outward to prevent foot crossing; negative adducts gently inward.
	var hip_diff := src_hip_ratio - dst_hip_ratio
	var shoe_half_ratio := ((_inner_reach.x + _inner_reach.y) * 0.5) / _leg
	var outward := asin(clampf(hip_diff + maxf(0.0, shoe_half_ratio - dst_hip_ratio * 0.65) * 0.5, -0.09, 0.14))
	if clip == "run":
		outward *= 0.90
	return -outward


func _adduct_upper_legs(motion: Animation, radians: float) -> void:
	var left := _limbs[0].x
	var right := _limbs[1].x
	var pelvis := (_rest[left].origin + _rest[right].origin) * 0.5
	var down := (_rest[_limbs[0].z].origin + _rest[_limbs[1].z].origin) * 0.5 - pelvis
	var axis := down.cross(_rest[left].origin - _rest[right].origin).normalized()
	if axis.is_zero_approx():
		return
	for hip: int in [left, right]:
		var track := motion.find_track(NodePath(".:" + String(_names[hip])), Animation.TYPE_ROTATION_3D)
		if track < 0:
			continue
		var parent := _parents[hip]
		var parent_basis := _rest[parent].basis if parent >= 0 else _to_view.basis
		var local_axis := (parent_basis.orthonormalized().inverse() * axis).normalized()
		# Negative angle around +Z brings LeftUpLeg (+X) inward toward midline.
		var turn := Quaternion(local_axis, -radians if hip == left else radians)
		for key in motion.track_get_key_count(track):
			var pose: Quaternion = motion.track_get_key_value(track, key)
			motion.track_set_key_value(track, key, (turn * pose).normalized())


func _spread_upper_arms(motion: Animation, radians: float) -> void:
	var left := _bones["LeftArm"]
	var right := _bones["RightArm"]
	var shoulders := (_rest[left].origin + _rest[right].origin) * 0.5
	var down := _rest[_bones["Hips"]].origin - shoulders
	var axis := down.cross(_rest[left].origin - _rest[right].origin).normalized()
	if axis.is_zero_approx():
		return
	for arm: int in [left, right]:
		var track := motion.find_track(NodePath(".:" + String(_names[arm])), Animation.TYPE_ROTATION_3D)
		if track < 0:
			continue
		# Express the outward turn in the parent joint's rest frame.
		var parent := _parents[arm]
		var parent_basis := _rest[parent].basis if parent >= 0 else _to_view.basis
		var local_axis := (parent_basis.orthonormalized().inverse() * axis).normalized()
		var turn := Quaternion(local_axis, radians if arm == left else -radians)
		for key in motion.track_get_key_count(track):
			var pose: Quaternion = motion.track_get_key_value(track, key)
			motion.track_set_key_value(track, key, (turn * pose).normalized())


func _period(clip: String) -> float:
	if clip in ["walk", "run"]:
		# Shorter strides at the same travel speed require more steps per second.
		return CLIPS[clip] * _leg / REFERENCE_LEG_LENGTH
	return CLIPS[clip]


func _length(limb: Vector3i) -> float:
	return _rest[limb.x].origin.distance_to(_rest[limb.y].origin) \
		+ _rest[limb.y].origin.distance_to(_rest[limb.z].origin)


func _fit_feet() -> void:
	var left := _limbs[0]
	var right := _limbs[1]
	var feet_mid := (_rest[left.z].origin + _rest[right.z].origin) * 0.5
	var hips_mid := (_rest[left.x].origin + _rest[right.x].origin) * 0.5
	var hip_ratio := lerpf(STANCE_HIP_RATIO, COMPACT_STANCE_HIP_RATIO, _compact)
	var width := absf(_rest[left.x].origin.x - _rest[right.x].origin.x) * hip_ratio
	var floors := _sole_heights(feet_mid.x)
	# A hip-based stance can overlap wide trouser legs or shoes. Preserve enough
	# space for their inward-facing surfaces without widening beyond the rest stance.
	var rest_width := absf(_rest[left.z].origin.x - _rest[right.z].origin.x)
	width = maxf(width, minf(rest_width, _inner_reach.x + _inner_reach.y + _leg * 0.05))
	for side in 2:
		var sign_x := 1.0 if side == 0 else -1.0
		var ankle := _rest[_limbs[side].z].origin
		var toe := _rest[_bones["LeftToeBase" if side == 0 else "RightToeBase"]].origin
		var yaw := atan2(toe.x - ankle.x, toe.z - ankle.z)
		_foot_turns.append(Basis(Vector3.UP, sign_x * TOE_OUT - yaw))
		if not is_finite(floors[side]) or floors[side] > toe.y or toe.y - floors[side] > _leg * 0.42:
			floors[side] = toe.y - _leg * 0.11
	_floor = (floors.x + floors.y) * 0.5
	for side in 2:
		var sign_x := 1.0 if side == 0 else -1.0
		var ankle := _rest[_limbs[side].z].origin
		var toe := _rest[_bones["LeftToeBase" if side == 0 else "RightToeBase"]].origin
		var foot_length := clampf((toe - ankle).slide(Vector3.UP).length(), _leg * 0.08, _leg * 0.45)
		var sole_depth := ankle.y - floors[side]
		_ankles.append(Vector3(hips_mid.x + sign_x * width * 0.5, _floor + sole_depth, feet_mid.z))
		_foot_contacts.append(Vector3(-foot_length * 0.45, -sole_depth, foot_length * 0.92))


func _capture_sole_surfaces(rig: Skeleton3D, model: Node3D) -> void:
	var joint_sides := PackedInt32Array()
	joint_sides.resize(_parents.size())
	joint_sides.fill(-1)
	for bone: int in _order:
		if bone == _limbs[0].x:
			joint_sides[bone] = 0
		elif bone == _limbs[1].x:
			joint_sides[bone] = 1
		elif _parents[bone] >= 0:
			joint_sides[bone] = joint_sides[_parents[bone]]
	var models := model.find_children("*", "MeshInstance3D", true, false)
	for mesh: MeshInstance3D in models.slice(0, 24):
		var skin := mesh.skin
		if mesh.mesh == null or skin == null or mesh.get_node_or_null(mesh.skeleton) != rig or skin.get_bind_count() > 96:
			continue
		var binds: Array[Transform3D] = []
		var leg_sides := PackedInt32Array()
		for bind in skin.get_bind_count():
			var index := rig.find_bone(skin.get_bind_name(bind))
			if index < 0:
				index = skin.get_bind_bone(bind)
			if index < 0 or index >= _rest.size():
				break
			binds.append(_rest[index] * skin.get_bind_pose(bind))
			leg_sides.append(joint_sides[index])
		if binds.size() != skin.get_bind_count():
			continue
		for surface in mini(mesh.mesh.get_surface_count(), 8):
			var data := mesh.mesh.surface_get_arrays(surface)
			if data.is_empty() or not data[Mesh.ARRAY_BONES] is PackedInt32Array:
				continue
			var samples := SoleSurface.new()
			samples.binds = binds
			samples.leg_sides = leg_sides
			samples.vertices = data[Mesh.ARRAY_VERTEX]
			samples.bones = data[Mesh.ARRAY_BONES]
			samples.weights = data[Mesh.ARRAY_WEIGHTS]
			if not samples.vertices.is_empty() and samples.weights.size() == samples.bones.size():
				_sole_surfaces.append(samples)

func _sole_heights(center_x: float) -> Vector2:
	# Bind transforms bring the original surface vertices into rig rest space.
	var heights := Vector2(INF, INF)
	for surface in _sole_surfaces:
		var influences := surface.bones.size() / surface.vertices.size()
		if influences != 4 and influences != 8:
			continue
		var stride := maxi(1, ceili(surface.vertices.size() / 512.0))
		for vertex in range(0, surface.vertices.size(), stride):
			var point := Vector3.ZERO
			var total := 0.0
			var leg_weights := Vector2.ZERO
			for offset in influences:
				var slot := vertex * influences + offset
				var joint := surface.bones[slot]
				var weight := surface.weights[slot]
				if weight > 0.0 and joint >= 0 and joint < surface.binds.size():
					point += (surface.binds[joint] * surface.vertices[vertex]) * weight
					total += weight
					var side := surface.leg_sides[joint]
					if side >= 0:
						leg_weights[side] += weight
			if absf(total - 1.0) < 0.02 and point.is_finite():
				var side := 0 if point.x > center_x else 1
				heights[side] = minf(heights[side], point.y)
				var leg_side := 0 if leg_weights.x > leg_weights.y else 1
				if leg_weights[leg_side] < 0.8:
					continue
				var ankle := _rest[_limbs[leg_side].z].origin
				var knee := _rest[_limbs[leg_side].y].origin
				var shin_height := knee.y - ankle.y
				if shin_height <= 0.0 or point.y > ankle.y + shin_height * 0.75:
					continue
				var axis_x := lerpf(ankle.x, knee.x, clampf((point.y - ankle.y) / shin_height, 0.0, 1.0))
				var inward := axis_x - point.x if leg_side == 0 else point.x - axis_x
				_inner_reach[leg_side] = maxf(_inner_reach[leg_side], inward)
	return heights


func _clip(name: String, duration: float) -> Animation:
	var clip := Animation.new()
	clip.length = duration
	var hips := _bones["Hips"]
	var position_track := clip.add_track(Animation.TYPE_POSITION_3D)
	clip.track_set_path(position_track, NodePath(".:" + String(_names[hips])))
	var animated := [_bones["Spine1"], _bones["Neck"], _bones["Head"], hips]
	for limb: Vector3i in _limbs:
		animated.append_array([limb.x, limb.y, limb.z])
	var tracks: Dictionary[int, int] = {}
	for index in _names.size():
		var track := clip.add_track(Animation.TYPE_ROTATION_3D)
		clip.track_set_path(track, NodePath(".:" + String(_names[index])))
		if index in animated:
			tracks[index] = track
		else:
			clip.rotation_track_insert_key(track, 0.0, _local_rest[index].basis.get_rotation_quaternion())
	var key_times := PackedFloat32Array()
	var count := maxi(2, ceili(duration * (10.0 if name in ["idle", "fall"] else 60.0)))
	if name in ["walk", "run"]:
		# Short legs complete a cycle faster. Sample by phase as well as by time,
		# including the exact touchdown and toe-off of each foot.
		count = maxi(50, count)
		var stance := RUN_STANCE if name == "run" else WALK_STANCE
		for contact_phase in [0.0, stance, 0.5, stance + 0.5]:
			key_times.append(fposmod(contact_phase - 0.25, 1.0) * duration)
	for sample in count + 1:
		key_times.append(float(sample) * duration / count)
	if name == "fall":
		# Keep the short transition out of the apex pose well sampled.
		for frame in range(1, 10):
			key_times.append(frame / 60.0)
	key_times.sort()
	var inverse_view := _to_view.affine_inverse()
	for time: float in key_times:
		var phase := time / duration
		var pose := _sample(name, phase, duration)
		for index: int in tracks:
			var parent_bone := _parents[index]
			var parent := pose[parent_bone].affine_inverse() if parent_bone >= 0 else inverse_view
			var local: Transform3D = parent * pose[index]
			clip.rotation_track_insert_key(tracks[index], time, local.basis.orthonormalized().get_rotation_quaternion())
			if index == hips:
				clip.position_track_insert_key(position_track, time, local.origin)
	return clip


func _sample(name: String, phase: float, duration: float) -> Array[Transform3D]:
	var feet: Array[Vector3] = _ankles.duplicate()
	var pitch := [0.0, 0.0]
	var hand_forward := 0.05
	var arm_phase := 0.0
	var cycle := fposmod(phase + 0.25, 1.0)
	var moving := name in ["walk", "run"]
	var running := name == "run"
	var spread := 0.30
	var hand_raise := 0.0
	var pelvis := Vector3(0.0, -0.024, 0.0)
	var lean := 0.0
	var yaw := 0.0
	var look := 0.0
	if moving:
		var stance := RUN_STANCE if running else WALK_STANCE
		var speed := RUNS_AT if running else WALKS_AT
		var stride := speed * duration * stance
		var swing := cos(TAU * cycle)
		# Shift toward the loaded leg, reaching it at midstance.
		pelvis.x = (0.018 if running else 0.035) * cos(TAU * (cycle - stance * 0.5))
		pelvis.z = 0.025 if running else 0.0
		lean = 0.17 if running else 0.045
		yaw = swing * (0.085 if running else 0.048)
		# Match the wrist swing to the opposite ankle. The flexed running elbow
		# delays the wrist, so the shoulder starts its swing earlier.
		arm_phase = TAU * (cycle + (0.058 if running else -0.005))
		for side in 2:
			var step := fposmod(cycle + side * 0.5, 1.0)
			var foot := _step(step, stance, stride, running)
			feet[side] = _ankle_target(side, foot)
			pitch[side] = foot.y
	elif name == "idle":
		var breath := sin(TAU * phase)
		lean = breath * 0.025
		look = sin(TAU * phase) * 0.065
		spread += breath * 0.018
		pelvis.y += breath * 0.008
	else:
		# Same pose at the jump/fall boundary, followed by a quiet reach and
		# a short landing compression. The simulation supplies actual lift.
		var tuck := 0.0
		if name == "jump":
			tuck = smoothstep(0.0, 0.84, phase)
		elif name == "fall":
			tuck = 1.0 - smoothstep(0.0, 0.15, phase * duration)
		else:
			pelvis.y -= sin(PI * phase) * 0.13
		hand_forward += 0.22 * tuck
		spread += 0.12 * tuck
		hand_raise += 0.24 * tuck
		lean = 0.12 * tuck
		for side in 2:
			feet[side].y += _leg * tuck * (0.24 if side == 0 else 0.21)
			feet[side].z += _leg * tuck * (0.22 if side == 0 else 0.16)
			pitch[side] = 0.14 * tuck

	var hips := _bones["Hips"]
	var hip_shift := pelvis * _leg
	var hip_position := _rest[hips].origin
	if moving:
		hip_shift = _gait_pelvis(cycle, duration, running, hip_shift)
	for side in 2:
		var limb := _limbs[side]
		if moving and fposmod(cycle + side * 0.5, 1.0) >= (RUN_STANCE if running else WALK_STANCE):
			continue
		var joint := _rest[limb.x].origin + hip_shift
		var horizontal := (feet[side] - joint).slide(Vector3.UP).length()
		# Keep the ankle reachable even when both feet touch during a transfer.
		var length := _length(limb) * (0.9995 if moving else 0.988)
		var margin := 0.0 if moving else 0.015 * _leg * _leg
		hip_shift.y = minf(hip_shift.y, feet[side].y + sqrt(maxf(0.0, length * length - horizontal * horizontal - margin)) - _rest[limb.x].origin.y)
	if moving:
		_lift_swing_feet(feet, cycle, running, hip_shift)
	hip_shift.y -= _floor
	for side in 2:
		feet[side].y -= _floor

	var pose: Array[Transform3D] = _rest.duplicate()
	pose[hips] = Transform3D(Basis(Vector3.UP, yaw * 0.4) * _rest[hips].basis, hip_position + hip_shift)
	for index: int in _order:
		var parent := _parents[index]
		if index != hips and parent >= 0:
			pose[index] = pose[parent] * _local_rest[index]
		if index == _bones["Spine1"]:
			pose[index].basis = Basis(Vector3.RIGHT, lean) * Basis(Vector3.UP, -yaw) * pose[index].basis
		elif index == _bones["Neck"]:
			# Apply the neutral correction in the torso's frame so locomotion still turns and leans.
			var parent_turn := pose[parent].basis * _rest[parent].basis.inverse() if parent >= 0 else Basis.IDENTITY
			pose[index].basis = parent_turn * _neck_level * _rest[index].basis
		elif index == _bones["Head"]:
			pose[index].basis = Basis(Vector3.UP, look + yaw * 0.35) * Basis(Vector3.RIGHT, -lean * 0.75) * pose[index].basis

	for side in 2:
		var sign_x := 1.0 if side == 0 else -1.0
		var leg := _limbs[side]
		var knee_direction := Vector3.BACK.rotated(Vector3.UP, sign_x * TOE_OUT)
		_aim(pose, leg, feet[side], knee_direction)
		pose[leg.z].basis = Basis(Vector3.RIGHT, pitch[side]) * _foot_turns[side] * _rest[leg.z].basis
		var arm := _limbs[side + 2]
		if running:
			_run_arm(pose, arm, side, arm_phase)
			continue
		var wrist := Vector3(sign_x * spread, -0.97 + hand_raise, hand_forward).limit_length(0.98)
		if moving:
			wrist = _walking_wrist(-sign_x * cos(arm_phase), sign_x)
		# Aim relative to the shoulder so short arms and broad shoulders can
		# use the same motion without crossing the torso.
		var shoulder := pose[arm.x].origin
		_aim(pose, arm, shoulder + wrist * _length(arm), Vector3(sign_x * 0.62, -0.58, -1.0))
		if moving:
			var follow := sign_x * sin(arm_phase) * 0.045
			pose[arm.z].basis = Basis(Vector3.RIGHT, follow) * pose[arm.z].basis
	return pose


func _lift_swing_feet(feet: Array[Vector3], cycle: float, running: bool, hip_shift: Vector3) -> void:
	var stance := RUN_STANCE if running else WALK_STANCE
	for side in 2:
		var step := fposmod(cycle + side * 0.5, 1.0)
		if step <= stance:
			continue
		# The free heel folds toward the body, then opens for contact. Lifting the
		# swinging ankle keeps the supporting knee from crouching to reach it.
		var peak := 0.69 if running else 0.75
		var toe_off := 14.0 if running else 30.0
		var maximum := 86.0 if running else 62.0
		var heel_strike := 10.0 if running else 5.0
		var flex := lerpf(toe_off, maximum, smoothstep(stance, peak, step))
		flex -= (maximum - heel_strike) * smoothstep(peak, 0.97, step)
		var upper := _rest[_limbs[side].x].origin + hip_shift
		var height := upper.y - _vertical_reach(side, upper, feet[side], flex)
		var t := (step - stance) / (1.0 - stance)
		var clearance := _leg * 0.025 * sin(PI * t)
		feet[side].y = maxf(feet[side].y + clearance, height)


func _gait_pelvis(cycle: float, duration: float, running: bool, hip_shift: Vector3) -> Vector3:
	var side := 0 if cycle < 0.5 else 1
	var step := fposmod(cycle, 0.5)
	var support := RUN_STANCE if running else WALK_STANCE
	if not running:
		var overlap := support - 0.5
		if step <= overlap:
			hip_shift.z = _transfer_forward(side, step, duration, hip_shift)
		else:
			# Interpolate between transfers while the other leg is free to swing.
			var exit := _transfer_forward(side, overlap, duration, hip_shift)
			var entry := _transfer_forward(1 - side, 0.0, duration, hip_shift)
			hip_shift.z = lerpf(exit, entry, smoothstep(overlap, 0.5, step))
	hip_shift.y = _support_height(side, minf(step, support), duration, running, hip_shift)
	if running and step > support:
		# Interpolate between takeoff and the next landing while both feet are airborne.
		var flight := (step - support) / (0.5 - support)
		var landing := _support_height(1 - side, 0.0, duration, true, hip_shift)
		hip_shift.y = lerpf(hip_shift.y, landing, flight) + _leg * 0.04 * sin(PI * flight)
	return hip_shift


# Infer the height of the pelvis from the planted foot and loading knee, using
# the two actual segment lengths. The percentages describe time within one stride.
func _support_height(side: int, phase: float, duration: float, running: bool, shift: Vector3) -> float:
	var stance := RUN_STANCE if running else WALK_STANCE
	var speed := RUNS_AT if running else WALKS_AT
	var foot := _step(phase, stance, speed * duration * stance, running)
	var ankle := _ankle_target(side, foot)
	var hip := _rest[_limbs[side].x].origin
	return ankle.y + _vertical_reach(side, hip + shift, ankle, _support_knee(phase, running)) - hip.y


func _support_knee(phase: float, running: bool) -> float:
	var load := smoothstep(0.0, 0.15, phase)
	if running:
		return lerpf(10.0, 42.0, load) - 28.0 * smoothstep(0.15, RUN_STANCE, phase)
	return lerpf(5.0, 15.0, load) - 11.0 * smoothstep(0.15, 0.40, phase) + 26.0 * smoothstep(0.44, WALK_STANCE, phase)


# With both feet on the floor, the pelvis must be reachable from BOTH ankles
# at their respective knee angles. Intersect their reach circles in side view.
func _transfer_forward(lead: int, step: float, duration: float, shift: Vector3) -> float:
	var centers := PackedVector2Array()
	var radii := Vector2.ZERO
	for i in 2:
		var side := lead if i == 0 else 1 - lead
		var phase := step + 0.5 * i
		var foot := _step(phase, WALK_STANCE, WALKS_AT * duration * WALK_STANCE, false)
		var ankle := _ankle_target(side, foot)
		var hip := _rest[_limbs[side].x].origin
		centers.append(Vector2(ankle.z - hip.z, ankle.y - hip.y))
		var dx := ankle.x - hip.x - shift.x
		radii[i] = maxf(0.0, _span_squared(side, _support_knee(phase, false)) - dx * dx)
	var axis := centers[1] - centers[0]
	var distance := maxf(0.0001, axis.length())
	var along := clampf((radii.x - radii.y + distance * distance) / (2.0 * distance), -sqrt(radii.x), sqrt(radii.x))
	var rise := sqrt(maxf(0.0, radii.x - along * along))
	var direction := axis / distance
	var normal := Vector2(-direction.y, direction.x)
	return centers[0].x + direction.x * along + signf(normal.y) * normal.x * rise


func _vertical_reach(side: int, hip: Vector3, ankle: Vector3, knee_degrees: float) -> float:
	return sqrt(maxf(0.0, _span_squared(side, knee_degrees) - (ankle - hip).slide(Vector3.UP).length_squared()))


func _span_squared(side: int, knee_degrees: float) -> float:
	var limb := _limbs[side]
	var first := _rest[limb.x].origin.distance_to(_rest[limb.y].origin)
	var second := _rest[limb.y].origin.distance_to(_rest[limb.z].origin)
	return first * first + second * second + 2.0 * first * second * cos(deg_to_rad(knee_degrees))


func _run_arm(pose: Array[Transform3D], arm: Vector3i, side: int, phase: float) -> void:
	# Swing from the shoulder opposite the leading leg. Let the forearm finish
	# folding just after the upper arm changes direction at the front.
	var outward := 1.0 if side == 0 else -1.0
	var stroke := phase + (PI if side == 0 else 0.0)
	var drive := cos(stroke)
	var shoulder_angle := deg_to_rad(-11.0 + 35.0 * drive)
	var elbow_flex := deg_to_rad(80.0 + 14.0 * cos(stroke - 0.45))
	var fore_angle := shoulder_angle + elbow_flex
	# These directions belong to the shared run cycle in chest space.
	# The target's segment lengths only locate its elbow and wrist.
	var outward_angle := deg_to_rad(29.0 - 1.8 * drive)
	var upper := Vector3(outward * tan(outward_angle), -cos(shoulder_angle), sin(shoulder_angle)).normalized()
	var near_hip := 1.0 - smoothstep(0.05, 0.95, drive)
	var lower := Vector3(outward * (0.17 - 0.09 * drive + 0.39 * near_hip), -cos(fore_angle), sin(fore_angle))
	# Rotate the forearm out around the upper arm without straightening the elbow.
	lower = upper * cos(elbow_flex) + lower.slide(upper).normalized() * sin(elbow_flex)
	var chest := _bones["Spine1"]
	var turn := (pose[chest].basis * _rest[chest].basis.inverse()).orthonormalized()
	upper = turn * upper
	lower = turn * lower
	var shoulder := pose[arm.x].origin
	var elbow := shoulder + upper * _rest[arm.x].origin.distance_to(_rest[arm.y].origin)
	var wrist := elbow + lower * _rest[arm.y].origin.distance_to(_rest[arm.z].origin)
	_aim(pose, arm, wrist, upper)


func _walking_wrist(drive: float, side: float) -> Vector3:
	var reach := lerpf(0.98, 0.95, 0.5 + 0.5 * drive)
	var spread := 0.37
	var angle := drive * 0.28 + 0.035
	var radius := sqrt(reach * reach - spread * spread)
	return Vector3(side * spread, -cos(angle) * radius, sin(angle) * radius)


func _ankle_target(side: int, foot: Vector2) -> Vector3:
	return _ankles[side] + Vector3.BACK * foot.x + _rocker_offset(side, foot.y)


# Returns forward travel and foot pitch, relative to the upright ankle.
func _step(phase: float, stance: float, stride: float, running: bool) -> Vector2:
	var touchdown := -0.10 if running else -0.20
	var push_off := 0.56 if running else 0.44
	if phase < stance:
		var planted := phase / stance
		var heel := touchdown * (1.0 - smoothstep(0.0, 0.28, planted))
		var toe := push_off * smoothstep(0.63, 1.0, planted)
		return Vector2(stride * (0.5 - planted), heel + toe)
	var t := (phase - stance) / (1.0 - stance)
	# Match the ground speed at contact and release. Limit the extra
	# outward travel to the ends of the swing.
	var edge := t * pow(1.0 - t, 7.0) - (1.0 - t) * pow(t, 7.0)
	var travel := smoothstep(0.0, 1.0, t) - (1.0 - stance) / stance * edge
	# A running heel trails the knee before the shin unfolds. A walking
	# heel advances earlier to prepare its next contact. End velocities match.
	var mid_swing := 16.0 * t * t * (1.0 - t) * (1.0 - t)
	travel += (-0.22 if running else 0.10) * mid_swing
	var pitch := lerpf(push_off, touchdown, smoothstep(0.05, 0.88, t))
	return Vector2(stride * (travel - 0.5), pitch)


func _rocker_offset(side: int, pitch: float) -> Vector3:
	# Rotate around the heel at contact and around the front of the sole
	# at release. Keep that point on the original planted trajectory.
	var fit := _foot_contacts[side]
	var contact := Vector3(0.0, fit.y, fit.x if pitch < 0.0 else fit.z)
	return contact - contact.rotated(Vector3.RIGHT, pitch)


func _aim(pose: Array[Transform3D], limb: Vector3i, target: Vector3, pole: Vector3) -> void:
	var upper := pose[limb.x]
	var lower := pose[limb.y]
	var tip := pose[limb.z]
	var first := lower.origin - upper.origin
	var second := tip.origin - lower.origin
	var a := first.length()
	var b := second.length()
	var axis := (target - upper.origin).normalized()
	var distance := clampf(target.distance_to(upper.origin), absf(a - b) + 0.001, a + b - 0.001)
	var along := (a * a - b * b + distance * distance) / (2.0 * distance)
	var bend := pole.slide(axis).normalized()
	var knee := upper.origin + axis * along + bend * sqrt(maxf(0.0, a * a - along * along))
	var upper_turn := Basis(Quaternion(first.normalized(), (knee - upper.origin).normalized()))
	var end := upper.origin + axis * distance
	var lower_turn := Basis(Quaternion((upper_turn * second).normalized(), (end - knee).normalized()))
	pose[limb.x].basis = upper_turn * upper.basis
	pose[limb.y] = Transform3D(lower_turn * upper_turn * lower.basis, knee)
	pose[limb.z] = Transform3D(lower_turn * upper_turn * tip.basis, end)
