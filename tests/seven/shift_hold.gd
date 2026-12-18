extends "res://tests/induction/field_phone.gd"
## One uninterrupted touch across the last report, an automatic refill and
## two new reports. Use a rendered window or real time for the wall-clock
## touch gate. A fixed, headless run can finish the refill in under 100 ms.

var _indices: Array[int] = []
var _continuations: Array[bool] = []
var _accents: Array[int] = []
var _tails: Array[int] = []
var _pulses: Array[int] = []
var _refill_steps: Array[StringName] = []
var _latch_rounds: Array[int] = []
var _dry: int
var _filled: int
var _arm: SkeletonModifier3D


func _run() -> void:
	if DisplayServer.get_name() == "headless" and "--fixed-fps" in OS.get_cmdline_args():
		push_error("Use real time or a rendered window for the haptic gate.")
		quit(2)
		return
	await _enter_phone()
	mission.set_physics_process(false)
	mission.set_process(false)
	for actor: Node in get_nodes_in_group(&"enemy"):
		actor.queue_free()
	game.settings.can_save = false
	game.settings.set_value(&"vibration", true)
	player.invulnerable = true
	await u.frames(5)
	_arm = player.view_model.hands.get_node("Model/Skeleton3D/Performance")
	var events: Node = root.get_node("CombatEvents")
	events.weapon_fired.connect(_observe)
	events.dry_fire.connect(func(_id: StringName) -> void: _dry += 1)
	events.reload_started.connect(func(id: StringName, _empty: bool) -> void: _reloads.append(id))
	events.reload_step.connect(func(_id: StringName, step: StringName) -> void: _refill_steps.append(step))
	events.reload_finished.connect(func(_id: StringName) -> void: _filled += 1)
	get_first_node_in_group(&"audio_director").cue_played.connect(_cue)
	level.get_node("FieldSound/Handwork").accent.connect(_accent)
	var kit: Node = player.weapons
	var current: Resource = kit.current
	u.check(current.automatic and current.id == &"bolter", "automatic primary available")
	kit.magazine[current.id] = 1
	kit.reserve[current.caliber] = 48
	var primary: Vector2 = _point(&"fire")
	_tap(1, primary, true)
	for tick: int in 240:
		if _indices.size() >= 3:
			break
		await physics_frame
	_tap(1, primary, false)
	await u.frames(3)
	print("HELD_REFILL indices=", _indices, " arms=", _continuations, " accents=", _accents,
			" tails=", _tails, " pulse_priorities=", _pulses)
	u.check(_reloads == [&"bolter"] and _filled == 1, "one completed automatic refill")
	u.check(_refill_steps == [&"mag_out", &"mag_in", &"bolt"], "one timed latch before completion")
	u.check(_latch_rounds == [0], "the latch sounds before the new burst, never over its onset")
	u.check(_dry == 0 and kit.rounds() + kit.reserve_for(current.caliber) == 46, "three paid shots")
	u.check(_indices == [0, 0, 1], "refill begins a new burst on the same touch")
	u.check(_continuations == [false, false, true], "two full hand accents then a repeat")
	u.check(_accents == [0, 1], "two mechanical attacks")
	u.check(_tails == [0, 1], "two full tails")
	u.check(_pulses == [2, 2, -1], "a touch pulse only at each fresh onset")
	u.check(kit.burst_shots == 0 and not intent.fire, "lift retires the burst")
	await _cancel_before_latch(kit, current)
	game.open_main_menu()
	await u.frames(3)
	u.finish("SHIFT_HOLD_RESULT")


func _cancel_before_latch(kit: Node, current: Resource) -> void:
	_refill_steps.clear()
	_latch_rounds.clear()
	kit.magazine[current.id] = 0
	var reserve: int = kit.reserve_for(current.caliber)
	for tick: int in 120:
		if &"mag_in" in _refill_steps:
			break
		await physics_frame
	u.check(kit.reloading and _refill_steps == [&"mag_out", &"mag_in"], "before the timed latch")
	_press(&"swap")
	await u.frames(60)
	u.check(kit.current != current and not kit.reloading and _filled == 1, "swap cancels refill")
	u.check(_latch_rounds.is_empty() and &"bolt" not in _refill_steps, "no late latch after swap")
	u.check(kit.magazine[current.id] == 0 and kit.reserve_for(current.caliber) == reserve, "no credit")


func _observe(_id: StringName, _at: Transform3D) -> void:
	_indices.append(player.weapons.burst_shots)
	_continuations.append(_arm._continuing)
	_pulses.append(pad._pulse_priority)


func _cue(id: StringName, _at: Vector3, _spatial: bool) -> void:
	if id == &"ak_tail":
		_tails.append(_indices.size())
	elif id == &"ak_bolt":
		_latch_rounds.append(player.weapons.rounds())


func _accent(kind: StringName, _at: Vector3) -> void:
	if kind == &"first":
		_accents.append(_indices.size())
