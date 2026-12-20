extends "res://tests/induction/field_phone.gd"
## Press through the real viewport. Compare identical camera strokes from
## the playfield, unavailable controls, and transparent utility margins.


func _run() -> void:
	await _enter_phone()
	mission.set_physics_process(false)
	for enemy in get_nodes_in_group(&"enemy"):
		enemy.queue_free()
	await u.frames(6)
	var rifle: Resource = player.weapons.current
	player.weapons.magazine[rifle.id] = rifle.magazine_size + int(rifle.chamber)
	await u.frames(3)
	var reference := _swipe(_free, 1)
	u.check(reference.length() > 0.05, "free camera stroke")
	await u.frames(2)
	u.check(pad.button(&"reload")._field_status == &"idle", "unavailable reload")
	u.check(_swipe(_point(&"reload"), 16).is_equal_approx(reference), "idle reload allows a turn")
	u.check(not intent.reload, "idle reload remains inactive")
	await u.frames(2)
	var scan: Button = pad.button(&"throw")
	scan.disabled = true
	u.check(_swipe(_point(&"throw"), 8).is_equal_approx(reference), "disabled scan allows a turn")
	u.check(not pad._overlay.active, "no preview on disabled scan")
	await u.frames(2)
	player.weapons.magazine[rifle.id] = 8
	await u.frames(2)
	for action: StringName in [&"reload", &"swap"]:
		var at := _rim(action)
		for packets: int in [1, 16]:
			u.check(_swipe(at, packets).is_equal_approx(reference), "utility pan " + action)
			u.check(not intent.reload and intent.weapon_cycle == 0, "no accidental press " + action)
			await u.frames(2)
		_tap(3, at, true)
		_tap(3, at, false, true)
		u.check(not intent.reload and intent.weapon_cycle == 0, "cancel margin " + action)
		_tap(3, at, true)
		_tap(3, at + Vector2.LEFT * 32, false)
		u.check(not intent.reload and intent.weapon_cycle == 0, "coalesced lift " + action)
		_tap(3, at, true)
		pad.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
		_tap(3, at, false)
		u.check(not intent.reload and intent.weapon_cycle == 0, "focus loss " + action)
		u.check(pad._contacts.is_empty() and pad._rim_taps.is_empty()
				and pad._utility_down.is_empty(), "no stale touch " + action)
	var blade := _point(&"melee")
	_tap(3, _free, true)
	_drag(3, blade, blade - _free)
	u.check(not intent.melee and not intent.fire, "free drag crossing buttons")
	_tap(3, blade, false, true)
	u.check(intent.look.is_zero_approx(), "cancel withdraws pending look")
	var stick: Vector2 = pad._resting_stick_center()
	var at := _rim(&"swap")
	_tap(0, stick, true)
	_drag(0, stick + Vector2.UP * 83, Vector2.UP * 83)
	_tap(3, at, true)
	_drag(3, at + SWIPE, SWIPE)
	u.check(intent.look.is_equal_approx(reference) and pad._stick_index == 0, "dual thumb motion")
	_tap(3, at + SWIPE, false)
	await u.frames(2)
	u.check(player.weapons.current == rifle and intent.move.length() > 0.5, "no swap during tracking")
	_tap(0, stick, false)
	await u.frames(3)
	at = _rim(&"reload")
	_tap(3, at, true)
	_drag(3, at + Vector2.ONE * 3, Vector2.ONE * 3)
	u.check(intent.look.is_zero_approx(), "tap jitter stays still")
	_tap(3, at + Vector2.ONE * 3, false)
	u.check(intent.reload, "reload on rim tap")
	await u.frames(3)
	u.check(player.weapons.reloading, "real reload from margin")
	_swipe(_point(&"reload"), 4)
	u.check(not intent.reload and player.weapons.reloading, "loading allows pan without restart")
	await u.frames(3)
	at = _rim(&"swap")
	_tap(3, at, true)
	_tap(3, at, false)
	u.check(intent.weapon_cycle == 1, "swap on rim tap")
	await u.frames(25)
	u.check(player.weapons.current != rifle, "real weapon swap")
	_tap(1, _point(&"swap"), true)
	u.check(intent.weapon_cycle == 1, "centre press still immediate")
	_tap(1, _point(&"swap"), false, true)
	u.check(intent.weapon_cycle == 0, "cancelled centre press")
	_lesson_visibility()
	await _through_calls()
	game.open_main_menu()
	await u.frames(4)
	u.finish("VISOR_CONTROLS_RESULT")


func _through_calls() -> void:
	# A call can start or carry across a checkpoint while a trigger and a
	# camera contact are live. Keep the same trigger across all three.
	player.weapons.select_weapon_id(&"bolter")
	await u.frames(36)
	var gun: Resource = player.weapons.current
	player.weapons.magazine[gun.id] = gun.magazine_size
	var fire := _point(&"fire")
	var radio: Label = film.transmission
	_tap(2, fire, true)
	for stage: int in [mission.Step.RELAY, mission.Step.HOLD, mission.Step.END]:
		var start: int = player.weapons.rounds()
		mission.call(&"_begin", stage)
		await u.frames(15)
		var tag := " during radio step %d" % stage
		u.check(not paused and not film.active and not player.locked and radio.is_visible_in_tree()
				and radio.modulate.a > 0.25 and not radio.text.is_empty(), "live caption" + tag)
		u.check(radio.get_theme_stylebox("normal") is StyleBoxEmpty and radio.mouse_filter ==
				Control.MOUSE_FILTER_IGNORE, "clear caption" + tag)
		u.check(intent.fire and player.weapons.rounds() < start, "rifle holds" + tag)
		var from_caption := _swipe(radio.get_global_rect().get_center(), 8)
		u.check(intent.fire and from_caption.length() > 0.05, "pan through caption" + tag)
		await u.frames(2)
	_tap(2, fire, false)
	await u.frames(3)
	u.check(not intent.fire and not paused and pad._fingers.is_empty(), "clean release under a call")


func _lesson_visibility() -> void:
	# Exercise both meanings of the same icon before the next mission tick.
	var guide: Control = film.get_node("HudLayer/Guidance")
	var bar: Control = guide.get_node("Bar")
	var previous: int = film.index
	guide.show()
	for step: int in [0, 4, 20]:
		film.index = step
		guide.point_to(&"move")
		guide._close_movement_lesson()
		guide._process(0.016)
		u.check(bar.visible == (step != 0), "only dismiss opening movement %d" % step)
	film.index = previous


func _rim(action: StringName) -> Vector2:
	var b: Button = pad.button(action)
	return _point(action) + Vector2.LEFT * b.circle_radius() * 0.89


func _swipe(origin: Vector2, count: int) -> Vector2:
	_tap(4, origin, true)
	_swipe_at(4, origin, count)
	_tap(4, origin + SWIPE, false)
	return intent.look
