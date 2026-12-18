extends SceneTree
## Four uninterrupted tracking shots for the field guide. Real collision
## roots stay planted. The operator samples existing game poses on a slower
## display clock to show the interval between anticipation and follow-through.

const Util = preload("res://tests/doom/check_util.gd")
const CAST: Array[StringName] = [&"xeno", &"spitter", &"bloater", &"elite"]
const TELLS: Array[StringName] = [&"hook", &"splay", &"flare", &"wind_across"]
const STAGGER: Array[StringName] = [&"droop", &"close_fans", &"cradle", &"drop_guard"]
const HEIGHT: Array[float] = [1.86, 1.76, 1.86, 2.83]
const PLACE = preload("res://tests/induction/field_visual.tscn")
const RESULT: String = "FIELD_CAST_RESULT"

var u: RefCounted
var game: Node
var rig: Node3D
var camera: Camera3D
var company: Array[CharacterBody3D] = []
var fps: int = 30


func _initialize() -> void:
	_screen.call_deferred()


func _screen() -> void:
	u = Util.new(self)
	if DisplayServer.get_name() == "headless" or u.out_dir.is_empty():
		u.check(false, "a rendered view and CHECK_OUT are required")
		u.finish(RESULT)
		return
	if OS.has_environment("MOTION_FPS"):
		fps = clampi(OS.get_environment("MOTION_FPS").to_int(), 20, 90)
	await preload("res://tests/induction/film_audio.gd").enter(self, u)
	game = u.game_root()
	for frame: int in 900:
		if not game.boot_loading():
			break
		await process_frame
	game.graphics.apply(&"high")
	game.start_induction(1)
	var orders: Node = game.level.get_node("Orders")
	for i: int in 300:
		await process_frame
		if not orders.preparing and orders.elapsed > 0.44:
			break
	orders.skip()
	await u.frames(5)
	u.check(not paused and not orders.active, "released camera")
	game._set_gameplay_hud_visible(false)
	game._set_gameplay_blocked(true)
	var mission: Node = game.level.get_node("Mission")
	mission.set_physics_process(false)
	game.player.set_physics_process(false)
	game.player.view_model.hide()
	for old: Node in get_nodes_in_group(&"enemy"):
		old.queue_free()
	rig = PLACE.instantiate()
	game.level.add_child(rig)
	camera = rig.get_node("Camera")
	rig.get_node("PortraitLights").show()
	camera.make_current()
	game.player.global_position = rig.global_position + Vector3.BACK * 5.0
	for name: StringName in CAST:
		var actor: CharacterBody3D = mission._spawn_enemy(
				rig.global_position,
				name,
				&"inspection",
				false
		)
		actor.set_physics_process(false)
		actor.target = game.player
		actor.rotation.y = PI
		actor.hide()
		company.append(actor)
	await u.frames(7)
	u.data["takes"] = []
	u.data["fps"] = fps
	for index: int in company.size():
		await _portrait(index)
	game.open_main_menu()
	await u.frames(6)
	u.finish(RESULT)


func _portrait(index: int) -> void:
	var subject: CharacterBody3D = company[index]
	subject.show()
	var skin: Skeleton3D = subject.get_node("Model/Model/Armature/Skeleton3D")
	var motion: Node = skin.get_node("FieldMotion")
	var clip: AnimationPlayer = subject.get_node("Model/AnimationPlayer")
	clip.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	skin.modifier_callback_mode_process = Skeleton3D.MODIFIER_CALLBACK_MODE_PROCESS_MANUAL
	var history: Array[StringName] = []
	var head: int = skin.find_bone("Head")
	var start: int = Engine.get_frames_drawn()
	var span: float = 1.0
	var height: float = HEIGHT[index]
	var dt: float = 1.0 / fps
	var intro: int = roundi(1.72 * fps)
	var wind: int = roundi(3.1 * fps)
	var follow: int = roundi(5.35 * fps)
	var total: int = roundi(6.25 * fps)
	var pose_t: float = 0.0
	for frame: int in total:
		var rate: float = 0.8
		var progress: float = float(frame) / total
		if frame == intro:
			subject.stagger_for(1.1)
			subject.open_finisher_window(1.1)
			pose_t = 0.0
		if frame == wind:
			subject._update_defence_timers(1.6)
			if index == 2:
				subject.start_swell()
			else:
				subject._set_state(&"sweep" if index == 3 else &"windup")
			# AI is off for this pose study, so refresh the opening after
			# the state transition just as the next simulation tick would.
			subject._refresh_finisher_marker()
			u.check(not subject.is_executable(), "opening ended before anticipation")
			if subject._glow_node != null:
				u.check(not subject._glow_node.marker_visible(), "marker follows the pose")
			span = subject.windup_time if subject.windup_time > 0.0 else subject.data.attack_windup
			pose_t = 0.0
		if frame == follow:
			if index == 3:
				subject.end_telegraph()
			elif index != 2:
				subject._set_state(&"attack")
				pose_t = 0.0
		if frame >= wind and frame < follow:
			var extent: float = float(frame - wind + 1) / (follow - wind)
			rate = span / ((follow - wind) * dt)
			if index == 0:
				subject.strike_phase = &"windup"
				subject.strike_progress = extent
			elif index == 2:
				subject._show_swell(extent)
		elif frame >= follow:
			rate = 0.28
			if index == 0:
				subject.strike_phase = &"strike"
				subject.strike_progress = float(frame - follow) / (total - follow)
			elif index == 2:
				subject._show_swell(1.0)
				rate = 0.0
		pose_t += rate * dt
		subject._state_time = pose_t
		clip.advance(dt * rate)
		skin.advance(dt * rate)
		_frame(index, progress, height)
		await process_frame
		var gesture: StringName = motion.gesture_state()
		if not history.has(gesture):
			history.append(gesture)
		u.check(not paused and camera.current, "tracking camera")
		u.check(subject.global_position.is_equal_approx(rig.global_position), "feet on mark")
		var location: Vector3 = skin.to_global(skin.get_bone_global_pose(head).origin)
		u.check(camera.is_position_in_frustum(location), "head in frame")
		if frame == intro - 3:
			await u.screenshot("%s_watch" % CAST[index])
		if frame == wind - 5:
			await u.screenshot("%s_open" % CAST[index])
		if frame == follow - 5:
			await u.screenshot("%s_warn" % CAST[index])
	var end: int = Engine.get_frames_drawn()
	u.check(history.has(TELLS[index]), "characteristic anticipation")
	u.check(history.has(STAGGER[index]), "characteristic vulnerable pose")
	u.check(subject.health == subject.data.max_health, "no damage applied")
	u.data["takes"].append({ "clip": CAST[index], "in": start, "out": end, "states": history })
	subject.hide()


func _frame(index: int, progress: float, height: float) -> void:
	var side: float = -1.0 if index % 2 else 1.0
	var yaw: float = side * lerpf(-0.62, 0.72, smoothstep(0.0, 1.0, progress))
	var close: float = 1.0 - smoothstep(0.06, 0.47, progress)
	var distance: float = height * (2.0 - 0.56 * close)
	var target: Vector3 = rig.global_position + Vector3.UP * height * (0.54 + 0.15 * close)
	(
			camera.global_position
	) = target + Vector3(sin(yaw) * distance, -0.11 * height, cos(yaw) * distance)
	camera.look_at(target)
