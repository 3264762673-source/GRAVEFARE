extends SceneTree
## A small fixture for any renderer. Isolate the actual film rig so the test
## does not start a campaign. Exercise both a dense sweep and the real
## SkeletonModifier3D update path, including frozen and out-of-order samples.

const Actor = preload("res://game/induction/acting.gd")
const Score = preload("res://game/seven/performance/role_score.gd")
const Gestures = preload("res://game/seven/performance/gestures.gd")
const Story = preload("res://game/induction/last_train_story.gd")
const RATE: float = 60.0

var rig: Skeleton3D
var clip: AnimationPlayer
var actor: SkeletonModifier3D
var clips: Array[StringName]
var checks: int = 0
var failures: int = 0
var samples: int = 0
var observed: int = 0
var boot_error: float = 0.0
var wrist_speed: float = 0.0
var arm_speed: float = 0.0
var head_speed: float = 0.0
var first: Array[Transform3D] = []
var last: Array[Transform3D] = []
var base: Array[Transform3D] = []
var rotations: Array[Quaternion] = []
var head: int
var wrist: int
var hips: int
var elbow: int
var contacts: Array[int] = []


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, note: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		print("ACTING FAILED ", note)


func _run() -> void:
	var film: Node = load("res://game/induction/Orders.tscn").instantiate()
	clips = film.CLIPS
	var duration: float = film.seconds
	var marine: Node3D = film.get_node("Stage/Marine")
	marine.get_parent().remove_child(marine)
	film.free()
	root.add_child(marine)
	rig = marine.get_node("Model/Armature/Skeleton3D")
	rig.get_node("SwordAttach").hide()
	rig.get_node("BolterAttach").hide()
	actor = rig.get_node("Acting")
	clip = marine.get_node("AnimationPlayer")
	clip.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	rig.modifier_callback_mode_process = Skeleton3D.MODIFIER_CALLBACK_MODE_PROCESS_MANUAL
	first.resize(rig.get_bone_count())
	last.resize(first.size())
	base.resize(first.size())
	rotations.resize(first.size())
	head = rig.find_bone(&"Head")
	wrist = rig.find_bone(&"LeftHand")
	elbow = rig.find_bone(&"LeftForeArm")
	hips = rig.find_bone(&"Hips")
	for name: StringName in [&"LeftFoot", &"RightFoot", &"LeftToeBase", &"RightToeBase"]:
		contacts.append(rig.find_bone(name))
	var story: Story = Story.new()
	var count: int = 0
	for order: int in story.sequences:
		var start: float = 0.0
		for part: Story.Beat in story.sequences[order]:
			var key := StringName(part.id)
			_sweep(key, part.duration, start, story.length_of(order))
			start += part.duration
			count += 1
	_check(count == 32, "dialogue count")
	for key: StringName in Actor.ACTIONS:
		_sweep(key, duration, 0.0, duration)
	_check(Actor.ACTIONS.size() == 8, "silent cues")
	_check(Score.LOOK.size() == count + Actor.ACTIONS.size(), "track count")
	_check(Gestures.HAND.size() == count - Actor.IN_MOTION.size(), "planted gestures")
	_check(boot_error < 0.0002, "maximum contact error in metres: %f" % boot_error)
	_check(wrist_speed < 4.0, "maximum wrist speed in m/s: %f" % wrist_speed)
	_check(arm_speed < 660.0, "forearm motion in degrees/s: %f" % arm_speed)
	_check(head_speed < 290.0, "head motion in degrees/s: %f" % head_speed)
	_check_resets()
	await _live_updates()
	print(
			"ACTING_MOTION samples=%d foot_mm=%.5f wrist_mps=%.3f forearm_dps=%.2f visor_dps=%.2f"
			% [
				samples,
				boot_error * 1000.0,
				wrist_speed,
				arm_speed,
				head_speed,
			]
	)
	marine.queue_free()
	await process_frame
	print("ACTING_TRACKS_RESULT checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)


func _track_ok(track: Array, duration: float) -> bool:
	if track.size() < 2 or track[0].x != 0.0 or track.back().x > duration + 0.001:
		return false
	for i: int in range(1, track.size()):
		var a: Vector4 = track[i - 1]
		var b: Vector4 = track[i]
		if b.x <= a.x:
			return false
		var lo := Vector3(a.y, a.z, a.w)
		var hi := Vector3(b.y, b.z, b.w)
		if not Score.sample(track, a.x).is_equal_approx(lo):
			return false
		for j: int in range(1, 8):
			var p: Vector3 = Score.sample(track, lerpf(a.x, b.x, float(j) / 8.0))
			if not p.is_equal_approx(p.clamp(lo.min(hi), lo.max(hi))):
				return false
	return true


func _play(clip_name: StringName) -> void:
	clip.stop()
	clip.play(clip_name)
	clip.advance(0.0)


func _sweep(key: StringName, duration: float, start: float, total: float) -> void:
	var planted: bool = Gestures.HAND.has(key)
	_check(Score.LOOK.has(key) and Score.CHEST.has(key), "%s score" % key)
	if not Score.LOOK.has(key) or not Score.CHEST.has(key):
		return
	var nominal: float = Score.LOOK[key].back().x
	_check(_track_ok(Score.LOOK[key], nominal), "%s visor holds" % key)
	_check(_track_ok(Score.CHEST[key], nominal), "%s shoulder holds" % key)
	if Gestures.RIGHT.has(key):
		_check(_track_ok(Gestures.RIGHT[key], nominal), "%s right arm holds" % key)
	if Gestures.TURN.has(key):
		_check(_track_ok(Gestures.TURN[key], nominal), "%s wrist turn holds" % key)
	if planted:
		_check(_track_ok(Gestures.HAND[key], nominal), "%s glove holds" % key)
		for p: Vector4 in Gestures.HAND[key]:
			_check(p.w <= 0.0 or Gestures.MARK.has(key), "%s hand mark" % key)
	var action: int = Actor.ACTIONS.get(key, Actor.IN_MOTION.get(key, -1))
	var name: StringName = &"idle_look" if planted else clips[action]
	_play(name)
	var frames: int = ceili(duration * RATE)
	var head_delta: float = 0.0
	var wrist_delta: float = 0.0
	var stance_delta: float = 0.0
	var peak_hand: float = 0.0
	var peak_arm: float = 0.0
	var peak_head: float = 0.0
	var valid: bool = true
	var scale: float = rig.global_basis.x.length()
	for step: int in range(frames + 1):
		var t: float = float(step) / float(frames)
		var pose: float = minf(0.995, t * 1.09) * clip.current_animation_length
		if planted:
			pose = lerpf(3.5, 3.97, t)
		elif String(name).begins_with("walk"):
			pose = t * duration
		clip.seek(pose, true)
		_save_base()
		_read(first)
		actor.call(&"sample_role", key, t * duration, duration, (start + t * duration) / total)
		actor.call(&"_process_modification_with_delta", 1.0 / RATE)
		samples += 1
		for i: int in first.size():
			var current: Transform3D = rig.get_bone_global_pose(i)
			if not current.is_finite() or current.basis.determinant() <= 0.0:
				valid = false
			if i in contacts:
				boot_error = maxf(boot_error, current.origin.distance_to(first[i].origin) * scale)
				if not current.basis.is_equal_approx(first[i].basis):
					valid = false
			if i == head:
				head_delta = maxf(head_delta, _angle(current, first[i]))
			elif i == wrist:
				wrist_delta = maxf(wrist_delta, current.origin.distance_to(first[i].origin) * scale)
			elif i == hips:
				(
						stance_delta
				) = maxf(stance_delta, current.origin.distance_to(first[i].origin) * scale)
			if step > 0 and planted:
				if i == wrist:
					(
							peak_hand
					) = maxf(peak_hand, current.origin.distance_to(last[i].origin) * scale * RATE)
				if i == elbow or i == wrist:
					peak_arm = maxf(peak_arm, _angle(current, last[i]) * RATE)
				if i == head:
					peak_head = maxf(peak_head, _angle(current, last[i]) * RATE)
			last[i] = current
		_restore_base()
	_check(valid, "%s finite poses, planted foot rotations" % key)
	_check(head_delta > 5.0, "%s active visor" % key)
	if planted:
		_check(wrist_delta > 0.19, "%s readable hand travel" % key)
		_check(stance_delta > 0.009, "%s weight transfer" % key)
		wrist_speed = maxf(wrist_speed, peak_hand)
		arm_speed = maxf(arm_speed, peak_arm)
		head_speed = maxf(head_speed, peak_head)
		print("ACTING_TAKE %s mps=%.2f arm=%.2f head=%.2f" % [key, peak_hand, peak_arm, peak_head])
	else:
		_check(stance_delta < 0.00001, "%s unmodified clip travel" % key)


func _angle(p: Transform3D, q: Transform3D) -> float:
	var a: Quaternion = p.basis.get_rotation_quaternion()
	var b: Quaternion = q.basis.get_rotation_quaternion()
	return rad_to_deg(a.angle_to(b))


func _save_base() -> void:
	for i: int in base.size():
		base[i] = rig.get_bone_pose(i)
		rotations[i] = rig.get_bone_pose_rotation(i)


func _restore_base() -> void:
	for i: int in base.size():
		rig.set_bone_pose_position(i, base[i].origin)
		rig.set_bone_pose_rotation(i, rotations[i])


func _read(target: Array[Transform3D]) -> void:
	for i: int in target.size():
		target[i] = rig.get_bone_global_pose(i)


func _same() -> bool:
	for i: int in first.size():
		if not first[i].is_equal_approx(last[i]):
			return false
	return true


func _check_resets() -> void:
	_play(&"idle_look")
	clip.seek(3.71, true)
	_save_base()
	for key: StringName in Score.LOOK:
		actor.call(&"sample_role", key, 0.42, 1.0, 0.47)
		actor.call(&"_process_modification_with_delta", 0.0)
		_read(first)
		_restore_base()
		actor.call(&"sample_role", &"here", 3.0, 4.1, 0.75)
		actor.call(&"sample_radio", 12, 0.86)
		actor.call(&"sample_order", 10, 0.34)
		actor.call(&"sample_role", key, 0.42, 1.0, 0.47)
		actor.call(&"sample_role", key, 0.42, 1.0, 0.47)
		actor.call(&"_process_modification_with_delta", 0.5)
		_read(last)
		_check(_same(), "%s repeats after cuts" % key)
		_restore_base()
	_read(first)
	actor.call(&"sample_role", &"window", 1.21, 3.9, 0.56)
	actor.call(&"sample_role", &"invalid", 1.0, 1.0, 1.0)
	actor.call(&"_process_modification_with_delta", 0.0)
	_read(last)
	_check(_same(), "unrecognised cue clears the modifier")
	_restore_base()
	actor.call(&"sample_role", &"flood", 1.32, 4.5, 0.3)
	actor.call(&"sample_role", &"flood", 0.0, 0.0, 0.0)
	actor.call(&"_process_modification_with_delta", 0.0)
	_read(last)
	_check(_same(), "empty cue clears the modifier")
	_restore_base()


func _record() -> void:
	_read(last)
	observed += 1


func _live_updates() -> void:
	# A normal frame restores the clip after the modifier. The signal must
	# expose the staged pose while leaving the clip intact for the next seek.
	await process_frame
	rig.skeleton_updated.connect(_record)
	for key: StringName in [&"flood", &"home", &"order_1", &"here", &"window", &"flood"]:
		clip.seek(3.63, true)
		_save_base()
		actor.call(&"sample_role", key, 0.63, 1.0, 0.47)
		actor.call(&"_process_modification_with_delta", 0.0)
		_read(first)
		_restore_base()
		var before: int = observed
		rig.advance(1.0 / RATE)
		await process_frame
		_check(observed > before and _same(), "%s live modifier frame" % key)
		_check(rig.get_bone_pose(wrist).is_equal_approx(base[wrist]), "%s restored clip" % key)
	rig.skeleton_updated.disconnect(_record)
