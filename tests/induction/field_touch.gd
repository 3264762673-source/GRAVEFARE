extends "res://tests/d54/m1_check.gd"
## Viewport events exercise the two-thumb path independently of the pilot.

var pad: Control
var film: Node


func _run() -> void:
	u = Util.new(self)
	if u.out_dir.is_empty():
		u.out_dir = ProjectSettings.globalize_path("res://tmp/oath/touch")
		DirAccess.make_dir_recursive_absolute(u.out_dir)
	await u.enter_main(false)
	game = u.game_root()
	menus = game.menus
	if DisplayServer.get_name() == "headless":
		game.open_main_menu()
	else:
		for frame in 800:
			if not game.boot_loading():
				break
			await process_frame
	pad = game.touch
	pad.force_visible = true
	pad.safe_insets_override = Vector4(68, 0, 68, 24)
	game.start_induction()
	level = game.level
	mission = level.get_node("Mission")
	player = game.player
	intent = player.get("intent")
	film = level.get_node("Orders")
	var score: AudioStreamPlayer = level.get_node("FieldScore")
	u.check(score.stream == score.get("opening") and score.stream_paused == film.preparing, "opening score follows title")
	film.skip()
	u.check(film.active and paused and not intent.fire, "opening ignores accidental tap")
	await u.frames(20)
	u.check(not film.preparing and score.playing and not score.stream_paused, "opening score plays with performer")
	var before: int = game.player.weapons.rounds()
	u.check(film.active and paused, "order active")
	_tap(1, Vector2(180, 450), true)
	_drag(1, Vector2(180, 340), Vector2(0, -110))
	_tap(1, Vector2(180, 340), false)
	await u.frames(3)
	u.check(intent.move == Vector2.ZERO and game.player.weapons.rounds() == before, "input ignored during shot")
	var skip := InputEventAction.new()
	skip.action = &"tutorial_skip"
	skip.pressed = true
	root.push_input(skip, true)
	await u.frames(5)
	u.check(not film.active and not paused and pad.visible, "skip hands back controls")
	u.check(not score.playing, "opening score stops on skip")
	u.check(not pad.button(&"interact").visible, "no inactive interaction at spawn")
	await u.screenshot("touch")
	var seen: Array[Rect2] = []
	for action: StringName in pad.SLOTS:
		var b: Button = pad.button(action)
		var rect: Rect2 = b.get_global_rect()
		u.check(rect.end.x <= pad.size.x - 68 and rect.position.y > 0 and rect.size.y >= 90.0, "safe target %s" % action)
		for other: Rect2 in seen:
			var d: float = rect.get_center().distance_to(other.get_center())
			u.check(d >= (rect.size.x + other.size.x) * 0.5, "separate circles %s" % action)
		seen.append(rect)
	_check_arrow(seen)
	var at: Vector2 = pad.button(&"fire").get_global_rect().get_center()
	var initial: Vector3 = player.position
	var first_yaw: float = player.rotation.y
	_tap(0, Vector2(220, 420), true)
	_drag(0, Vector2(220, 315), Vector2(0, -105))
	_tap(1, at, true)
	for i in 5:
		_drag(1, at + Vector2(23 * (i + 1), 0), Vector2(23, 0))
		await u.frames(2)
	u.check(player.position.distance_to(initial) > 0.2, "move while firing")
	u.check(absf(player.rotation.y - first_yaw) > 0.18, "fire drag turns view")
	u.check(intent.fire and game.player.weapons.rounds() < before, "pressed outside original radius")
	_tap(1, at + Vector2(115, 0), false)
	await u.frames(2)
	u.check(not intent.fire and intent.move.length() > 0.5, "only released finger stops")
	_tap(0, Vector2(220, 315), false)
	await u.frames(2)
	u.check(intent.move.is_zero_approx(), "stop on lift")
	_tap(0, Vector2(220, 420), true)
	_drag(0, Vector2(220, 315), Vector2(0, -105))
	_tap(1, at, true)
	await u.frames(2)
	u.check(intent.fire and intent.move.length() > 0.5, "two contacts before cancellation")
	_tap(1, at, false, true)
	await u.frames(2)
	u.check(not intent.fire and intent.move.length() > 0.5, "cancel fire preserves joystick")
	_tap(0, Vector2(220, 315), false, true)
	await u.frames(2)
	u.check(intent.move.is_zero_approx() and pad._stick_index < 0 and pad._fingers.is_empty(), "cancel releases joystick")
	_tap(2, at, true)
	_tap(3, pad.pause_button().get_global_rect().get_center(), true)
	await u.frames(3)
	u.check(game.is_paused() and not intent.fire and pad._fingers.is_empty(), "pause releases fire")
	game.resume()
	await u.frames(3)
	u.check(not intent.fire and not intent.block, "no stuck action after pause")
	_tap(4, at, true)
	pad.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	u.check(not intent.fire and pad._fingers.is_empty(), "focus loss cancels touch")
	# Isolate the two later score variations before reloading the actual encounter.
	for step: int in [8, 12]:
		mission.call(&"_begin", step)
		var cue: StringName = &"relay" if step == 8 else &"ending"
		u.check(score.stream == score.get(cue) and score.playing, "score started %s" % cue)
		await u.frames(18)
		var skip_center: Vector2 = film.get_node("HudLayer/Film/Skip").get_global_rect().get_center()
		_tap(0, skip_center, true)
		_tap(0, skip_center, false)
		u.check(not film.active and not score.playing and not score.stream_paused, "skip silences %s" % cue)
	game.restart_level()
	await u.frames(18)
	level = game.level
	mission = level.get_node("Mission")
	film = level.get_node("Orders")
	u.check(film.active and film.index == 0 and paused, "restart begins at entry")
	await _rotate(true)
	var skip_at: Vector2 = film.get_node("HudLayer/Film/Skip").get_global_rect().get_center()
	_tap(0, skip_at, true)
	_tap(0, skip_at, false)
	await u.frames(4)
	u.check(not film.active and not paused and not intent.fire, "touch skip without firing")
	await _rotate(false)
	# Reuse real mission checkpoint saves and the controller's resume flow.
	mission.call(&"_on_lever_pulled")
	await _wait_for(&"relay")
	u.check(mission.checkpoint_id == &"bridge", "bridge checkpoint")
	await _die_and_continue()
	u.check(mission.phase == &"relay" and mission.bridge_down and mission.step == 6, "bridge stays up")
	_check_dials(false)
	u.check(not film.active and not paused and pad.visible, "no repeated cinematic on checkpoint")
	mission.call(&"_ring_bell")
	await u.frames(3)
	film.skip()
	await u.frames(14)
	if film.active:
		film.skip()
	await _die_and_continue()
	u.check(mission.phase == &"bell" and mission.bell_rung and mission.step == 9, "relay checkpoint")
	_check_dials(true)
	game.open_main_menu()
	await u.frames(3)
	u.check(not film.get_node("HudLayer/Guidance").visible, "menu hides orders")
	u.finish("FIELD_TOUCH_RESULT")


func _check_arrow(targets: Array[Rect2]) -> void:
	var buttons: Array[Rect2] = targets.duplicate()
	buttons.append(pad.pause_button().get_global_rect())
	# The right-edge bearing in the gallery used to intersect Dodge.
	for y: float in [pad.button(&"dodge").get_global_rect().get_center().y, pad.size.y * 0.5, pad.size.y - 72.0]:
		var point: Vector2 = game.hud.call(&"_field_arrow_position", Vector2(pad.size.x - 72.0, y), pad.size)
		var clear: bool = point.x >= 100 and point.x <= pad.size.x - 100 and point.y >= 32
		for box: Rect2 in buttons:
			clear = clear and point.distance_to(box.get_center()) >= box.size.x * 0.5 + 32.0
		u.check(clear, "arrow clear of actions and cutout at %s" % point)


func _check_dials(relay_on: bool) -> void:
	for path: String in ["Gallery/CrankRing", "Gallery/Hall/Dial", "Gallery/Corner/Dial", "Sanctum/Altar/Dial", "Sanctum/Gate/Seal"]:
		var dial: Node = level.get_node(path)
		var on: bool = path.begins_with("Gallery/") or (path == "Sanctum/Altar/Dial" and relay_on)
		u.check(dial.get_node("Joined").visible == on and dial.get_node("Split").visible != on,
				"checkpoint %s restores %s" % [mission.checkpoint_id, path])


func _rotate(in_film: bool) -> void:
	var landscape: Vector2i = root.size
	var score: AudioStreamPlayer = level.get_node("FieldScore")
	if not in_film:
		_tap(1, pad.button(&"fire").get_global_rect().get_center(), true)
	root.size = Vector2i(390, 844)
	await u.frames(5)
	var held: float = film.elapsed
	await u.frames(4)
	u.check(paused and not pad.visible and film.get_node("HudLayer/Turn").visible, "portrait hold")
	u.check(film.elapsed == held and film.active == in_film, "rotation preserves progress")
	u.check(pad.is_portrait() and not intent.fire and pad._fingers.is_empty(), "portrait clears touch")
	if in_film:
		u.check(score.stream_paused, "portrait suspends score")
		await u.screenshot("portrait")
	root.size = landscape
	await u.frames(5)
	u.check(paused == in_film and pad.visible != in_film and not film.get_node("HudLayer/Turn").visible, "landscape restored")
	u.check(not pad.is_portrait() and not intent.fire and not score.stream_paused, "landscape restores audio and clears fire")


func _wait_for(target: StringName) -> void:
	for frame in 520:
		await physics_frame
		if film.active:
			film.skip()
		elif mission.phase == target:
			return


func _tap(id: int, point: Vector2, down: bool, canceled: bool = false) -> void:
	var event := InputEventScreenTouch.new()
	event.index = id
	event.position = point
	event.pressed = down
	event.canceled = canceled
	root.push_input(event, true)


func _drag(id: int, point: Vector2, shift: Vector2) -> void:
	var event := InputEventScreenDrag.new()
	event.index = id
	event.position = point
	event.relative = shift
	event.screen_relative = shift
	root.push_input(event, true)
