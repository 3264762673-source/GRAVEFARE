extends "res://tests/induction/field_pressure_signs.gd"
## Separate the synchronous cue, glow attachment, first light and real frame
## intervals from player movement. The live play pilot is the final check.

var _actor: Node3D
var _kind: StringName
var _round: int
var _mode: String
var _view: RID


func _run() -> void:
	u = Util.new(self)
	if DisplayServer.get_name() == "headless" or OS.get_cmdline_args().has("--fixed-fps"):
		u.check(false, "real render clock required")
		u.finish("FIELD_HEAT_RESULT")
		return
	await u.enter_main(false)
	game = u.game_root()
	while game.boot_loading():
		await process_frame
	_view = root.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(_view, true)
	game.graphics.apply(StringName(_arg("tier", "medium")))
	game.touch.force_visible = true
	for chapter: int in [1, 2]:
		_chapter = chapter
		game.start_induction(chapter)
		level = game.level
		player = game.player
		mission = level.get_node("Mission")
		lens = player.camera
		_pool = level.get_node("FieldWarning")
		var orders: Node = level.get_node("Orders")
		for i: int in 140:
			await process_frame
			orders.skip()
			if not orders.active:
				break
		mission.set_physics_process(false)
		player.set_input_owner(&"script")
		var at: Vector3 = Vector3(30, 0, 39) if chapter == 1 else Vector3(10, 0, 40)
		await _teleport(at, at + Vector3(0, 1.4, -3))
		u.check(not paused and player.camera.is_current(), "player camera")
		for i: int in 4:
			_round = i
			for kind: StringName in [&"xeno", &"bloater"]:
				_kind = kind
				for mode: String in ["plain", "split"]:
					_mode = mode
					await _trial()
		game.open_main_menu()
		await u.frames(10)
	RenderingServer.viewport_set_measure_render_time(_view, false)
	u.data["stages"] = _samples
	u.data["size"] = str(root.size)
	u.data["tier"] = game.graphics.setting
	u.finish("FIELD_HEAT_RESULT")


func _trial() -> void:
	await _stage(&"birth", _birth)
	if _mode == "split":
		await _stage(&"attach", _actor._glow)
		await _stage(&"light", _actor._glow().show_telegraph.bind(&"parry"))
		_actor._glow().hide_telegraph()
		await u.frames(4)
	await _stage(&"signal", _windup)
	u.check(_actor.telegraph_kind() != &"", "attack signalled")
	u.check(_actor.get_node("TelegraphGlow/Ring").is_visible_in_tree(), "warning live")
	await _stage(&"release", _actor.end_telegraph)
	await _clear_subjects()
	await u.frames(18)


func _birth() -> void:
	var at: Vector3 = player.global_position + Vector3(0, 0, -2.4)
	at.y = 0.0
	_actor = mission._spawn_enemy(at, _kind, &"inspection", false)
	_actor.set_physics_process(false)
	_actors.append(_actor)
	if _kind == &"xeno":
		_actor.set_charger(true)


func _windup() -> void:
	if _kind == &"bloater":
		_actor.start_swell()
	else:
		_actor._set_state(&"windup")


func _stage(label: StringName, action: Callable) -> void:
	await RenderingServer.frame_post_draw
	var prev: int = Time.get_ticks_usec()
	await process_frame
	var start: int = Time.get_ticks_usec()
	action.call()
	var cpu: float = snappedf((Time.get_ticks_usec() - start) * 0.001, 0.01)
	var intervals: Array[float] = []
	var renderer: Array[float] = []
	for i in 3:
		await RenderingServer.frame_post_draw
		var now: int = Time.get_ticks_usec()
		intervals.append(snappedf((now - prev) * 0.001, 0.01))
		renderer.append(
				snappedf(RenderingServer.viewport_get_measured_render_time_cpu(_view), 0.01)
		)
		prev = now
	var row: Dictionary = {
		"chapter": _chapter,
		"kind": _kind,
		"step": label,
		"round": _round,
		"mode": _mode,
		"display": intervals,
		"cost_ms": cpu,
		"renderer": renderer,
	}
	_samples.append(row)
	if intervals.max() > 70.0:
		print("LATE_CUE ", JSON.stringify(row))
