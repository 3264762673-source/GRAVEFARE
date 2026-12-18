extends "res://tests/seven/day_suspend.gd"
## Hold a real touch through a six-target cut. Inspect the winning request
## on the presentation of that cut and exercise cancellation before dispatch.

var _confirmed: Dictionary = {}
var _began: int
var _cut_update: int = -1
var _gates: Array[int] = []
var _stop_cases: Array[Dictionary] = []


func _run() -> void:
	var out: String = OS.get_environment("CHECK_OUT")
	var home: String = OS.get_environment("HOME")
	if (
			DisplayServer.get_name() == "headless"
			or not out.is_absolute_path()
			or home != out.path_join("home")
			or not OS.get_user_data_dir().begins_with(home + "/")
	):
		push_error("Use a rendered isolated profile.")
		quit(2)
		return
	await _enter_phone()
	game.settings.can_save = false
	game.settings.set_value(&"vibration", true)
	mission.set_physics_process(false)
	mission.set_process(false)
	player.invulnerable = true
	u.data["tier"] = game.graphics.tier
	u.check(game.graphics.tier == StringName(_arg("tier", "")), "correct profile")
	await _crowd()
	for reason: int in CASES:
		await _interrupt_pulse(reason)
	await _flip_insets()
	await _change_option()
	await _change_chapter()
	u.data["interruptions"] = _stop_cases
	game.open_main_menu()
	await u.frames(6)
	u.finish("DAY_PALM_RESULT")


func _count_cut(id: StringName) -> void:
	if id == &"chainsword":
		_began += 1


func _confirmed_cut(info: RefCounted) -> void:
	if info.attacker != player or not info.is_melee or info.damage <= 0.0:
		return
	if _cut_update < 0:
		_cut_update = Engine.get_process_frames()
	u.check(_cut_update == Engine.get_process_frames(), "all six contacts on one presentation")
	u.check(pad._pulse_priority == 4 and pad._next_pulse == 0, "only one pending cut")
	_confirmed[info.target.get_instance_id()] = true


func _crowd() -> void:
	player.weapons.select_weapon_id(&"chainsword")
	await u.frames(35)
	for i: int in 6:
		var angle: float = deg_to_rad(-44.0 + float(i) * 17.6)
		var offset: Vector3 = Vector3(sin(angle), 0.0, -cos(angle)) * (1.88 + 0.09 * i)
		var at: Vector3 = player.global_position + offset
		var target: Node3D = mission._spawn_enemy(at, &"xeno", &"test", false)
		target.set_physics_process(false)
	_face(player.global_position + Vector3(0, 1, -1.9))
	await u.frames(6)
	var events: Node = root.get_node("CombatEvents")
	events.hit_landed.connect(_confirmed_cut)
	events.melee_swung.connect(_count_cut)
	var stick: Vector2 = pad._resting_stick_center()
	var fire: Vector2 = _point(&"fire")
	pad._next_pulse = 0
	_tap(0, stick, true)
	_tap(1, fire, true)
	u.check(pad._pulse_enabled() and pad._stick_index == 0, "real touch enabled")
	var start: int = Engine.get_physics_frames()
	var first: int = -1
	for i: int in 180:
		await RenderingServer.frame_post_draw
		if i == 0:
			_tap(1, fire, false)
		if pad._next_pulse > 0 and (_gates.is_empty() or _gates.back() != pad._next_pulse):
			_gates.append(pad._next_pulse)
			if first < 0:
				first = Engine.get_process_frames()
				u.check(pad._pulse_length == 32 and pad._pulse_amplitude == 0.61, "one medium cut")
				u.check(pad._pulse_priority == -1 and pad._swing_contact, "spent at first draw")
		if Engine.get_physics_frames() - start > 50:
			break
	_tap(0, stick, false)
	events.hit_landed.disconnect(_confirmed_cut)
	events.melee_swung.disconnect(_count_cut)
	u.data["sweep"] = [_began, _confirmed.size(), _cut_update, first, _gates]
	print("SIX ", u.data.sweep)
	u.check(_began == 1 and _confirmed.size() == 6, "six victims of one sweep")
	u.check(_gates.size() == 1 and first == _cut_update, "one delivery on contact")


func _queue() -> void:
	pad._next_pulse = 0
	_tap(3, _free, true)
	pad.pulse_feedback(66, 1.0, 10)
	u.check(pad._pulse_priority == 10 and pad._look_index == 3, "pending during turn")


func _interrupt_pulse(reason: int) -> void:
	await physics_frame
	_queue()
	if reason == MENU:
		game.pause()
		u.check(paused and game.is_paused(), "actual pause")
	else:
		pad.notification(reason)
	u.check(pad._pulse_priority == -1 and pad._look_index < 0, "pending request dropped")
	pad.pulse_feedback(32, 0.61, 4)
	var pending: int = pad._pulse_priority
	await RenderingServer.frame_post_draw
	_stop_cases.append({ "code": reason, "pending": pending, "sent": pad._next_pulse })
	if reason == MENU:
		game.resume()
	else:
		pad.notification(_resume_code(reason))
	_drag(3, _free + SWIPE, SWIPE)
	_tap(3, _free, false)
	u.check(not pad._pulse_enabled(), "a stale drag or lift cannot restore vibration")
	pad.pulse_feedback(42, 0.68, 6)
	await RenderingServer.frame_post_draw
	u.check(pending == -1 and pad._next_pulse == 0, "silent interruption and return")
	print("INTERRUPT ", _stop_cases.back())


func _flip_insets() -> void:
	await physics_frame
	_queue()
	var original: Vector4 = pad.safe_insets_override
	pad.safe_insets_override = Vector4(0, 0, 80, 26)
	_drag(3, _free + SWIPE, SWIPE)
	_tap(3, _free, false)
	pad.pulse_feedback(42, 0.68, 6)
	await RenderingServer.frame_post_draw
	u.check(pad._look_index < 0 and pad._next_pulse == 0, "no old pulse after layout change")
	pad.safe_insets_override = original
	pad.refresh_layout()


func _change_option() -> void:
	await physics_frame
	_queue()
	game.settings.set_value(&"vibration", false)
	pad.pulse_feedback(42, 0.68, 6)
	game.settings.set_value(&"vibration", true)
	await RenderingServer.frame_post_draw
	u.check(pad._pulse_priority == -1 and pad._next_pulse == 0, "no replay on enable")
	_tap(3, _free, false)


func _change_chapter() -> void:
	await process_frame
	_queue()
	var chapter: int = 3 - int(u.data.chapter)
	game.start_induction(chapter)
	level = game.level
	film = level.get_node("Orders")
	for i: int in 120:
		await process_frame
		if not film.preparing and film.elapsed > 0.22:
			break
	film.skip()
	await u.frames(5)
	_tap(3, _free, false)
	u.check(not paused and pad.field_mode and pad.visible, "entered other chapter")
	u.check(pad._next_pulse == 0 and pad._pulse_priority == -1, "no pulse across the load")
	u.check(not pad._pulse_enabled(), "the new chapter waits for a fresh touch")
	_tap(3, _free, true)
	pad.pulse_feedback(14, 0.25, 1)
	await RenderingServer.frame_post_draw
	var until: int = pad._next_pulse
	u.check(until > Time.get_ticks_msec() and pad._pulse_length == 14, "new touch accepted")
	pad.pulse_feedback(66, 1.0, 10)
	u.check(pad._pulse_priority == -1, "rate gate")
	_tap(3, _free, false)
	for i: int in 80:
		await RenderingServer.frame_post_draw
		if Time.get_ticks_msec() >= until + 30:
			break
	u.check(pad._next_pulse == until and Time.get_ticks_msec() > until, "no delayed pulse")
