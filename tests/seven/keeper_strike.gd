extends "res://tests/seven/keeper.gd"
## Combine real low-health stagger, touch arbitration, foreground locomotion,
## two different enemies in reach, action interruption and a live execution.
## Run the charge states at a fixed eye to catch a shifted or masked band.

var _guard: Node3D
var _brand: Control
var _aim: Vector3
var _band: Rect2
var _button: Button
var _record: bool
var _finish_count: int
var _return_count: int
var _fired: int
var _view_before: Image


func _run() -> void:
	await _enter_phone()
	game.settings.can_save = false
	await load("res://tests/seven/night_ticket.gd").open(game)
	game.graphics.apply(StringName(_arg("tier", "medium")))
	_record = OS.get_cmdline_user_args().has("eyes") and DisplayServer.get_name() != "headless"
	_button = pad.button(&"fire")
	var events: Node = root.get_node("CombatEvents")
	events.execution_started.connect(func(_unit: Node3D) -> void: _finish_count += 1)
	events.execution_finished.connect(func(_unit: Node3D) -> void: _return_count += 1)
	events.weapon_fired.connect(func(_id: StringName, _at: Transform3D) -> void: _fired += 1)
	for station in range(1, 6):
		if not await _arrive(station):
			break
		_brand = _bar.get_node("Confirmation")
		await _judge(station - 1)
		if station == 5:
			await _judge(5)
	u.check(_finish_count == 1 and _return_count == 1, "single accepted action")
	game.open_main_menu()
	await u.frames(4)
	u.check(not _bar.visible and not _brand.visible, "no stamp in menu")
	u.finish("KEEPER_STRIKE_RESULT")


func _hurt() -> void:
	# Use real combat rules to enter the low-health reaction. Further hits
	# can only refresh the gauge, never reopen a stagger window.
	var impact: Object = load("res://game/core/hit_info.gd").new()
	impact.attacker = player
	impact.target = _guard
	var final_hp: float = _guard.data.max_health * 0.088
	impact.damage = maxf(0.1, _guard.health - final_hp) / _guard.damage_taken_multiplier()
	impact.weapon_id = &"bolter"
	impact.direction = _aim
	load("res://game/core/combat_rules.gd").call(&"resolve", impact)


func _range_to_actor(distance: float) -> void:
	_guard.global_position = player.global_position + _aim * distance
	_guard.look_at(player.global_position)
	_face(_guard.aim_point())


func _judge(index: int) -> void:
	var tag: String = TITLES[index]
	var quiet: bool = index in [1, 2]
	game.settings.set_value(&"flash_strength", 0.0 if index == 1 else 1.0)
	game.settings.set_value(&"impact_detail", index != 2)
	_aim = Vector3.FORWARD
	if index == 3:
		_aim = Vector3(3.6, 0, 3.0).normalized()
	elif index >= 4:
		_aim = Vector3(4.4 if index == 4 else -4.4, 0, -1.8).normalized()
	(
			_guard
	) = mission._spawn_enemy(player.global_position + _aim * 4.7, &"elite", SEGMENTS[index], false)
	_guard.set_physics_process(false)
	var objective: Node = game.objective
	objective.set_process(false)
	objective.target = _guard
	_range_to_actor(4.7)
	await u.frames(4)
	_hurt()
	await u.frames(8)
	_band = _bar.get_global_rect()
	u.check(
			_guard.is_executable() and _meter.ratio > 0.07 and _meter.ratio < 0.10,
			tag + " low stagger"
	)
	u.check(_band.size.is_equal_approx(Vector2(580, 62)), tag + " unchanged footprint")
	u.check(_brand.mouse_filter == Control.MOUSE_FILTER_IGNORE, tag + " transparent to touches")
	u.check(
			_bar.ticket_seal(_guard) == Rect2(31, SEAL_ROWS[index] + 11, 66, 66),
			tag + " owns destination"
	)
	_view_before = await _read_band(tag + "_out", false, false)
	if index == 0:
		var trigger: Vector2 = _point(&"fire")
		_face(player.global_position - _aim * 4.0 + Vector3.UP * 1.6)
		_tap(3, trigger, true)
		await u.frames(3)
		_range_to_actor(2.1)
		await u.frames(3)
		u.check(pad.execution_needs_lift() and _fired >= 1, "held trigger")
		await _read_band("lift_first", false, true)
		_tap(3, trigger, false)
		await u.frames(2)
	else:
		_range_to_actor(2.1)
		await u.frames(2)
	u.check(player.weapons.fire_execution_target() == _guard, tag + " active target")
	u.check(not quiet or _bar._strike == 0.0, tag + " reduced flash stays still")
	await u.frames(10)
	var after: Image = await _read_band(tag + "_ready", true, true)
	var directions: Dictionary = game.hud.objective_screen_state()
	u.check(Route.ticket_metres(game.hud, directions, &"threat") == 2, tag + " physical reach")
	if _view_before != null and after != null:
		_read_discs(tag, _view_before, after)
	if index in [0, 2, 4]:
		await _other(tag, objective)
	match index:
		0:
			var rounds: int = player.weapons.rounds()
			var before: int = _fired
			_press(&"fire")
			await u.frames(5)
			u.check(
					_finish_count == 1 and not _brand.is_visible_in_tree(),
					"cinematic owns the screen"
			)
			for frame in 450:
				if _return_count > 0:
					break
				await process_frame
			await u.frames(6)
			u.check(not _bar.visible and not _brand.visible, "action leaves no stale mark")
			u.check(
					_fired == before and player.weapons.rounds() >= rounds,
					"finisher spends no round"
			)
		1:
			game.pause()
			await u.frames(3)
			u.check(paused and not _brand.is_visible_in_tree(), "pause hides mark")
			game.resume()
			await u.frames(3)
			u.check(not paused and not _brand.visible, "resume has no stale mark")
		2:
			_guard.queue_free()
			await u.frames(4)
			u.check(not _bar.visible and not _brand.visible, "despawn clears mark")
		3:
			_range_to_actor(4.7)
			await u.frames(3)
			await _read_band("leave", false, false)
		4:
			_kill(_guard)
			u.check(
					_bar.visible and not _brand.visible and _meter.ratio == 0.0,
					"zero hold clears mark"
			)
			u.check(_meter.tail == 0.0 and _meter._pulse == 0.0, "no residual life on the hold")
			u.check(_bar.get_node("Seals").self_modulate.r < 0.65, "dead relief goes cold")
			u.check(not _bar.ticket_seal(_guard).has_area(), "ticket released on defeat")
			u.check(not game.hud.objective_screen_state().has_target, "no dead actor ticket")
			await _read_band("spent", false, false)
			await create_timer(_bar.empty_seconds + 0.3, true, false, true).timeout
			u.check(not _bar.visible, "hold expires")
	if is_instance_valid(_guard):
		_guard.queue_free()
	await u.frames(4)


func _other(tag: String, task: Node) -> void:
	var point: Vector3 = player.global_position + _aim * 1.44 + _aim.cross(Vector3.UP) * 0.54
	var lesser: Node3D = mission._spawn_enemy(point, &"xeno", &"inspection", false)
	lesser.set_physics_process(false)
	lesser.stagger_for(8.0)
	lesser.open_finisher_window(8.0)
	task.target = lesser
	await u.frames(4)
	u.check(player.weapons.fire_execution_target() == lesser, tag + " nearer target wins")
	u.check(not _bar.ticket_seal(lesser).has_area(), tag + " no borrowed seal")
	await _read_band(tag + "_other", false, true)
	task.target = _guard
	lesser.queue_free()
	await u.frames(5)
	await _read_band(tag + "_back", true, true)


func _read_band(tag: String, branded: bool, button_offer: bool) -> Image:
	# Two or three physics ticks can precede one 24 Hz draw. Inspect the
	# *first* presentation after input, including the instant of defeat.
	if DisplayServer.get_name() == "headless":
		await process_frame
		await process_frame
	else:
		await RenderingServer.frame_post_draw
	u.check(_bar.is_visible_in_tree() and _bar.get_global_rect() == _band, tag + " stable")
	u.check(_brand.is_visible_in_tree() == branded, tag + " confirmation")
	u.check((_button._field_status == &"execute") == button_offer, tag + " action")
	if not _record:
		return null
	var picture: Image = root.get_texture().get_image()
	u.check(picture.save_png(u.out_dir.path_join(tag + ".png")) == OK, tag + " recorded")
	return picture


func _read_discs(tag: String, before: Image, after: Image) -> void:
	var scale: Vector2 = Vector2(after.get_size()) / pad.size
	var edges: Array = []
	for x: float in [_band.position.x + 34, _band.end.x - 34]:
		var mid: Vector2 = Vector2(x, _band.get_center().y) * scale
		var span: int = floori(19.0 * scale.x)
		var changed: int = 0
		var ivory: int = 0
		for px in range(roundi(mid.x) - span, roundi(mid.x) + span):
			for py in range(roundi(mid.y) - span, roundi(mid.y) + span):
				var ink: Color = after.get_pixel(px, py)
				var delta: Color = ink - before.get_pixel(px, py)
				if ink.r > 0.78 and ink.g > 0.65 and ink.b > 0.38:
					ivory += 1
				if absf(delta.r) + absf(delta.g) + absf(delta.b) > 0.3:
					changed += 1
		var pixels: int = 4 * span * span
		edges.append([pixels, changed, ivory])
		u.check(changed > pixels * 0.29 and ivory >= pixels * 0.08, tag + " ivory print")
	u.data[tag] = edges
