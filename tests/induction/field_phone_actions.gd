extends "res://tests/induction/field_phone.gd"
## Hold the mission at its starting point to isolate input timing from AI.
## The actual player, action buffers, collision, cutscene and touchpad run.

var _kit: Node


func _run() -> void:
	await _enter_phone()
	mission.set_physics_process(false)
	for foe: Node in get_nodes_in_group(&"enemy"):
		foe.queue_free()
	await u.frames(4)
	_kit = player.weapons
	var events: Node = root.get_node("CombatEvents")
	events.weapon_fired.connect(func(_id: StringName, _at: Transform3D) -> void: _shots += 1)
	events.execution_started.connect(func(_foe: Node3D) -> void: _executions += 1)
	for gate: StringName in [&"continuous", &"pause", &"focus", &"portrait", &"owner"]:
		await _buffered_press(gate)
	await _automatic_resume()
	await _swing_swap(true)
	await _swing_swap(false)
	await _swing_swap(false)
	_kit.select_weapon_id(&"bolter")
	await u.frames(22)
	for mode_name: StringName in [&"fire_drag", &"free_drag", &"step_back", &"swap"]:
		await _commit_prompt(mode_name)
	game.open_main_menu()
	await u.frames(4)
	u.finish("FIELD_PHONE_ACTIONS_RESULT")


func _interrupt(gate: StringName) -> void:
	match gate:
		&"pause":
			_tap(0, pad.pause_button().get_global_rect().get_center(), true)
			await u.frames(3)
			u.check(game.is_paused(), "pause opened")
			game.resume()
		&"focus":
			pad.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
		&"portrait":
			var landscape: Vector2i = root.size
			root.size = Vector2i(landscape.y, landscape.x)
			await u.frames(5)
			u.check(paused and pad.is_portrait(), "portrait curtain opened")
			root.size = landscape
		&"owner":
			player.set_input_owner(&"script")
	await u.frames(18)


func _buffered_press(gate: StringName) -> void:
	var before: int = _shots
	_press(&"fire")
	await u.frames(1)
	_press(&"fire")
	await u.frames(1)
	u.check(_shots == before + 1 and _kit._fire_buffer > 0.0, "second tap queued before " + gate)
	await _interrupt(gate)
	var expected: int = 2 if gate == &"continuous" else 1
	u.check(_shots == before + expected, "queued tap respects " + gate)
	var resumed: int = _shots
	_press(&"fire")
	await u.frames(18)
	u.check(_shots == resumed + 1, "fresh tap works after " + gate)


func _automatic_resume() -> void:
	var item: Resource = _kit.current
	_kit.magazine[item.id] = 1
	_kit.reserve[item.caliber] = 48
	var before: int = _shots
	_press(&"fire")
	await u.frames(1)
	u.check(_kit.rounds() == 0 and _kit._auto_reload_left > 0.0, "empty refill scheduled")
	await _interrupt(&"pause")
	u.check(_kit.reloading, "empty refill resumes after pause")
	await _interrupt(&"focus")
	await u.frames(160)
	u.check(_kit.rounds() == item.magazine_size and _shots == before + 1, "one automatic refill")


func _swing_swap(interrupt: bool) -> void:
	var original: Resource = _kit.current
	var expected: Resource = _kit.cycle_target()
	_press(&"melee")
	await u.frames(3)
	u.check(_kit.swinging and _kit.current != original, "temporary melee tool")
	u.check(_kit.cycle_target(0) == original, "temporary melee preserves the selected item")
	for frame in 90:
		if _kit.swing_left < 0.10:
			break
		await u.frames(1)
	var shown: StringName = pad._preview
	u.check(shown == expected.id, "preview uses return item during swing from " + original.id)
	_press(&"swap")
	await u.frames(1)
	u.check(_kit.swinging and _kit._slot_buffer_left > 0.0, "swap queued in swing recovery")
	if interrupt:
		await _interrupt(&"pause")
		u.check(_kit.current == original, "pause drops queued swap without cancelling swing")
		_kit.select_weapon_id(original.id)
	else:
		await u.frames(16)
		u.check(_kit.current.id == shown, "selected item matches the tapped preview")
		u.check(_kit.current == expected, "one cycle from the original item")
	await u.frames(20)


func _commit_prompt(mode_name: StringName) -> void:
	var reach: float = player.balance.execution_range - 0.001 if mode_name == &"step_back" else 1.9
	var at: Vector3 = player.global_position + Vector3.FORWARD * reach
	var foe: Node3D = mission._spawn_enemy(at, &"xeno", &"gallery", false)
	_face(foe.aim_point())
	foe.stagger_for(6.0)
	await u.frames(5)
	u.check(pad._execute and _kit.fire_execution_target() == foe, "offered before " + mode_name)
	var before: int = _shots
	var count: int = _executions
	var original: Resource = _kit.current
	var fire: Vector2 = _point(&"fire")
	var motion := Vector2(-165, 0)
	var stick := Vector2(180, 380)
	_tap(1, fire, true)
	match mode_name:
		&"fire_drag":
			_swipe_at(1, fire, 3, motion)
		&"free_drag":
			_tap(2, _free, true)
			_swipe_at(2, _free, 3, motion)
		&"step_back":
			_tap(0, stick, true)
			_drag(0, stick + Vector2.DOWN * 105, Vector2.DOWN * 105)
		&"swap":
			_press_with(3, &"swap")
	await u.frames(2)
	u.check(
			player.locked and player.execution_target == foe,
			"finisher commits before " + mode_name
	)
	u.check(_kit.current == original, "finisher keeps item through " + mode_name)
	for frame in 120:
		if not player.locked:
			break
		await u.frames(1)
	await u.frames(2)
	if mode_name == &"step_back":
		u.check(intent.move.y < -0.5, "retained thumb resumes movement")
		_tap(0, stick + Vector2.DOWN * 105, false)
	if mode_name == &"free_drag":
		_tap(2, _free + motion, false)
	_tap(1, fire, false)
	await u.frames(15)
	u.check(_executions == count + 1 and _shots == before, "no stray action from " + mode_name)
	if is_instance_valid(foe):
		foe.queue_free()
	await u.frames(4)
