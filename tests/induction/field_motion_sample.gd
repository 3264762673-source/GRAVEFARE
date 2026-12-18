extends SceneTree
## Sample the real skeleton and shell at authored instants. Set MOTION_FPS
## to match --fixed-fps (24, 30 or 60). field_threats.gd covers real combat.

const Util := preload("res://tests/doom/check_util.gd")
const TYPES: Array[String] = ["Xeno", "Spitter", "Bloater", "Elite"]
const HEIGHTS: Array[float] = [1.85, 1.75, 1.65, 2.8]
const WILTS: Array[StringName] = [&"droop", &"close_fans", &"cradle", &"drop_guard"]
const TELLS: Array[StringName] = [&"hook", &"splay", &"flare", &"wind_across"]
const MARKER := "FIELD_MOTION_SAMPLE_RESULT"

var _u: RefCounted
var _player: CharacterBody3D
var _lens: Camera3D
var _mark: Vector3
var _kind: int
var _actor: CharacterBody3D
var _skin: Skeleton3D
var _motion: SkeletonModifier3D
var _clip: AnimationPlayer
var _material: ShaderMaterial
var _dt: float
var _elbow: int
var _foot: int
var _protected: int
var _original: Quaternion
var _planted: Transform3D
var _anchor: Transform3D
var _elbow_pose: Quaternion
var _samples: int
var _delta: float
var _gestures: Array[StringName]
var _changes: Array[float]
var _max_drift: float


func _initialize() -> void:
	call_deferred(&"_run")


func _run() -> void:
	_u = Util.new(self)
	if _u.out_dir.is_empty():
		_u.out_dir = ProjectSettings.globalize_path("res://tmp/answer/acting/motion")
	DirAccess.make_dir_recursive_absolute(_u.out_dir)
	# Resolve game dependencies after autoloads. No level, menu or SDK entry.
	var player_script: Script = load("res://game/player/fps_player.gd") as Script
	_player = (load("res://game/player/Player.tscn") as PackedScene).instantiate()
	_player.process_mode = Node.PROCESS_MODE_DISABLED
	_player.hide()
	root.add_child(_player)
	_u.check(_player.get_script() == player_script, "real player target")
	var fixture: PackedScene = load("res://tests/induction/field_visual.tscn")
	var stage: Node3D = fixture.instantiate()
	stage.position = Vector3.ZERO
	root.add_child(stage)
	stage.get_node("PortraitLights").show()
	_lens = stage.get_node("Camera")
	_lens.make_current()
	var fps: int = OS.get_environment("MOTION_FPS").to_int()
	_dt = 1.0 / float(fps if fps > 0 else 60)
	_u.data["step"] = _dt
	for i in TYPES.size():
		_kind = i
		await _place()
		await _locomotion()
		await _reaction()
		await _attack()
		_actor._set_state(&"dead")
		await _tick(0.0)
		_check(_motion.gesture_state() == &"dead" and _hinge().is_zero_approx(), "dead shell reset")
		_check(_actor.health == _actor.data.max_health, "presentation cannot change health")
		_check(_actor.position.is_zero_approx(), "root stayed on mark")
		_u.data[TYPES[i]] = {
			"gestures": _gestures.duplicate(),
			"samples": _samples,
			"peak_elbow_deg": _changes.max(),
		}
		if _kind < 2:
			_check(_max_drift < 0.0001, "protected socket stable")
			_u.data[TYPES[i]]["max_drift_m"] = _max_drift
		_actor.queue_free()
		await process_frame
	_player.queue_free()
	stage.queue_free()
	await process_frame
	await process_frame
	_u.finish(MARKER)


func _place() -> void:
	var scene: PackedScene = load("res://game/induction/creatures/Field%s.tscn" % TYPES[_kind])
	_actor = scene.instantiate()
	_actor.rotation.y = PI
	root.add_child(_actor)
	_actor.set_physics_process(false)
	_actor.target = _player
	_skin = _actor.get_node("Model/Model/Armature/Skeleton3D")
	_motion = _skin.get_node("FieldMotion")
	_material = _motion.shell.material_override
	_clip = _actor.get_node("Model/AnimationPlayer")
	_clip.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	_skin.modifier_callback_mode_process = Skeleton3D.MODIFIER_CALLBACK_MODE_PROCESS_MANUAL
	_elbow = _skin.find_bone("LeftForeArm")
	_foot = _skin.find_bone("LeftFoot")
	_protected = _skin.find_bone("RightHand" if _kind == 0 else "Head")
	_player.position = Vector3(0, 0, 5)
	var height: float = HEIGHTS[_kind]
	var aim: Vector3 = Vector3.UP * height * 0.54
	_mark = aim + Vector3(0.37, 0.12, 0.93) * height * 2.14
	_lens.position = _mark
	_lens.look_at(aim)
	_changes.clear()
	_gestures.clear()
	_max_drift = 0.0
	_samples = 0
	await process_frame
	await process_frame
	_motion.modification_processed.connect(_measure)
	_check(_motion.rig_valid(), "all joints present")


func _check(ok: bool, label: String) -> void:
	_u.check(ok, TYPES[_kind] + " " + label)


func _hinge() -> Vector4:
	return _material.get_shader_parameter(&"hinge") as Vector4


func _capture(tag: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var path: String = _u.out_dir.path_join("%s_%s.png" % [TYPES[_kind], tag])
	var shot: Image = root.get_texture().get_image()
	_check(shot != null and not shot.is_empty() and shot.save_png(path) == OK, tag + " still")


func _measure() -> void:
	# Godot restores the unmodified poses after this signal.
	_samples += 1
	var action: StringName = _motion.gesture_state()
	if not _gestures.has(action):
		_gestures.append(action)
	_elbow_pose = _skin.get_bone_pose_rotation(_elbow)
	_delta = rad_to_deg(_elbow_pose.angle_to(_original))
	_changes.append(_delta)
	_check(_elbow_pose.is_finite() and _elbow_pose.is_normalized(), "valid elbow")
	_check(_delta < 63.0, "bounded secondary rotation")
	_check(_skin.get_bone_global_pose(_foot).is_equal_approx(_planted), "planted foot")
	if _kind == 1:
		var head: Transform3D = _skin.get_bone_global_pose(_protected)
		_check(_anchor.is_equal_approx(head), "mouth parent unchanged")
		var displacement: Vector3 = _skin.global_basis * (head.origin - _anchor.origin)
		_max_drift = maxf(_max_drift, displacement.length())
	elif _kind == 0 and action in [&"hook", &"counter_swing", &"retract", &"overreach"]:
		var raw: Vector3 = _skin.get_node("StrikePose").hand_in_body
		var posed: Vector3 = _skin.get_bone_global_pose(_protected).origin
		_max_drift = maxf(_max_drift, raw.distance_to(_actor.to_local(_skin.to_global(posed))))


func _tick(t: float, count: int = 1) -> void:
	for frame in count:
		_actor._state_time = t
		var signal_before: StringName = _actor.telegraph_kind()
		var state: StringName = _actor.state
		var before: int = _samples
		_clip.advance(_dt)
		_original = _skin.get_bone_pose_rotation(_elbow)
		_planted = _skin.get_bone_global_pose(_foot)
		_anchor = _skin.get_bone_global_pose(_protected)
		_skin.advance(_dt)
		await process_frame
		_check(_samples == before + 1, "one modifier update")
		_check(_actor.state == state and _actor._state_time == t, "actor clock unchanged")
		_check(_actor.telegraph_kind() == signal_before, "warning unchanged")


func _locomotion() -> void:
	await _tick(0.21, 6)
	_check(_motion.gesture_state() == &"listen", "listen")
	_capture("idle")
	_actor._set_state(&"chase")
	var steering: Array[float] = []
	for side: float in [-1.0, 1.0]:
		_player.position = _actor.global_basis * Vector3(-4.0 * side, 0, -4)
		await _tick(0.12, ceili(0.24 / _dt))
		steering.append(_hinge().y if _kind == 1 else _motion._gaze.y)
	_check(steering[0] < 0.0 and steering[1] > 0.0, "tracks opposite bearings")
	if _kind == 1:
		_actor._set_move_mode(&"retreat")
	_actor.velocity = _actor.global_basis * Vector3(2, 0, 2 if _kind == 1 else -2)
	await _tick(0.46, 8)
	_check(_changes.max() > 3.0, "bone moves with motion")
	_capture("move")
	_actor.velocity = Vector3.ZERO
	_actor._set_state(&"idle")
	_clip.pause()
	await _tick(0.5, ceili(0.42 / _dt))


func _reaction() -> void:
	var hit: RefCounted = (load("res://game/core/hit_info.gd") as Script).new()
	hit.target = _actor
	hit.damage = 1.0
	for reaction: StringName in [&"flinch", &"fold", &"rattle"]:
		hit.is_weakpoint = reaction == &"rattle"
		hit.is_melee = reaction == &"fold"
		hit.direction = _actor.global_basis.x * (-1.0 if hit.is_melee else 1.0)
		_motion._on_hit(hit)
		await _tick(0.5)
		_check(_motion.reaction_state() == reaction, "distinct hit response")
		if hit.is_weakpoint:
			_capture("contact")
		await _tick(0.5, 2)
		if hit.is_weakpoint:
			_capture("contact_2")
		await _tick(0.5, maxi(1, roundi(0.25 / _dt) - 3))
		_check(_motion.reaction_state() == &"rebound", "secondary rebound")
		if hit.is_weakpoint:
			_capture("contact_250ms")
		await _tick(0.5, ceili(0.18 / _dt))
		_check(_motion.reaction_state() == &"", "recoil settles")
	# Compare the same reaction at the same clip time on both sides.
	var bends: Array[Quaternion] = []
	for side: float in [-1.0, 1.0]:
		hit.direction = _actor.global_basis.x * side
		_motion._on_hit(hit)
		await _tick(0.5, ceili(0.05 / _dt))
		bends.append(_elbow_pose)
		await _tick(0.5, ceili(0.48 / _dt))
	_check(rad_to_deg(bends[0].angle_to(bends[1])) > 4.0, "elbow follows side of impact")
	_actor._set_state(&"stagger")
	_actor.open_finisher_window(1.0)
	await _tick(0.4, 10)
	_check(_actor.is_executable() and _motion.gesture_state() == WILTS[_kind], "distinct opening")
	_capture("spent")
	_actor._set_state(&"chase")
	_actor._update_defence_timers(1.1)
	_check(not _actor.is_executable(), "opening closed before next attack")


func _attack() -> void:
	if _kind == 2:
		_actor.start_swell()
	else:
		_actor._set_state(&"sweep" if _kind == 3 else &"windup")
	var span: float = _actor.windup_time
	if span <= 0.0:
		span = _actor.data.attack_windup
	var frames: int = ceili(0.92 * span / _dt)
	for i in frames:
		var t: float = (i + 1) * _dt
		if _kind == 0:
			_actor.strike_phase = &"windup"
			_actor.strike_progress = t / span
		await _tick(t)
	_check(_motion.gesture_state() == TELLS[_kind] and _hinge().w > 0.8, "aligned tell")
	_check(not _material.get_shader_parameter(&"finishable"), "no stale finisher rim")
	_capture("tell")
	var early: Quaternion = _elbow_pose
	var held: Vector4 = _hinge()
	paused = true
	_actor._state_time = 0.0
	_skin.advance(_dt)
	await process_frame
	_check(_elbow_pose.is_equal_approx(early) and held.is_equal_approx(_hinge()), "pause holds")
	paused = false
	_actor.hit_freeze(0.15)
	_lens.position = Vector3(0, 0, 40)
	await _tick(0.18 * span, 3)
	_check(_elbow_pose.is_equal_approx(early) and held.is_equal_approx(_hinge()), "freeze incl LOD")
	_actor._update_presentation_timers(0.2)
	await _tick(0.93 * span)
	_check(_delta < 0.1 and _hinge().w > 0.8, "far LOD drops elbows and keeps warning")
	_lens.position = _mark
	await _tick(0.95 * span, 5)
	if _kind == 0:
		_actor._set_state(&"attack")
		await _tick(0.0)
		_check(_motion.gesture_state() == &"hook", "hold coil until first swing tick")
		_actor.strike_phase = &"strike"
		_actor.strike_progress = 0.78
		await _tick(_actor.strike_window_end * 0.78, 3)
		_check(_motion.gesture_state() == &"counter_swing", "free hand counters")
		_capture("strike")
		_actor.strike_phase = &"recover"
		_actor.strike_progress = 0.15
		await _tick(0.15, 3)
		_check(_motion.gesture_state() == &"retract", "arm follows through")
		_actor._whiffed = true
		_actor.strike_progress = 0.36
		await _tick(0.29, 5)
		_check(_motion.gesture_state() == &"overreach", "catch a miss")
		_capture("miss")
	elif _kind == 1:
		_actor._set_state(&"attack")
		await _tick(0.0)
		_check(_motion.gesture_state() == &"splay", "arms open until first projectile")
		await _tick(0.02, 3)
		_check(_motion.gesture_state() == &"cough", "fold after spit")
		_capture("strike")
		await _tick(_actor.data.attack_recover * 0.72, 3)
		_check(_motion.gesture_state() == &"refill", "reset after spit")
	elif _kind == 2:
		_actor._set_state(&"stagger")
		await _tick(0.99 * span)
		_check(not _actor.is_executable() and _motion.gesture_state() == &"flare", "swell lock")
		_capture("strike")
	else:
		_actor.end_telegraph()
		await _tick(span + 0.06, 3)
		_check(_motion.gesture_state() == &"follow_through", "sweep lands")
		_capture("strike")
		_actor._set_state(&"charge_windup")
		await _tick(_actor.red_windup * 0.88, 6)
		_check(_motion.gesture_state() == &"tuck", "brace for charge")
		_actor._set_state(&"charge")
		await _tick(0.08)
		_check(_motion.gesture_state() == &"drive", "charge narrows arms")
		_actor._set_state(&"combo")
		var actions: Array[StringName] = [&"left_hook", &"right_hook", &"double_drop"]
		for i in 3:
			_actor.combo_index = i
			await _tick(_actor.combo_hit_time(i) - 0.11, 5)
			_check(_motion.gesture_state() == actions[i], "timed combo %s" % i)
			_capture("combo%d" % i)
	_actor._set_state(&"executed")
	await _tick(0.05, 4)
	_check(_motion.gesture_state() == &"execution" and _hinge().w == 0.0, "execution cancels tell")
