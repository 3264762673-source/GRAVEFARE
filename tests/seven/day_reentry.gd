extends "res://tests/induction/field_phone.gd"
## Replay real contact packets immediately before and after the camera returns.
## A turn during the locked shot cannot pre-accelerate the next small correction.

const NUDGE := Vector2(2.0, 0.0)
const STEP := Vector2(4.0, 0.0)
var _start_point: Vector3
var _fresh: float
var _ends: int
var _swings: int
var _swaps: int
var _stages: Array[Dictionary] = []
var _replay: StringName
var _batch: int
var _follow: StringName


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
	mission.set_process(false)
	mission.set_physics_process(false)
	for actor: Node in get_nodes_in_group(&"enemy"):
		actor.queue_free()
	_start_point = player.global_position
	var events: Node = root.get_node("CombatEvents")
	events.execution_started.connect(func(_who: Node3D) -> void: _executions += 1)
	events.execution_finished.connect(func(_who: Node3D) -> void: _ends += 1)
	events.weapon_fired.connect(func(_id: StringName, _m: Transform3D) -> void: _shots += 1)
	events.melee_swung.connect(func(_id: StringName) -> void: _swings += 1)
	player.weapons.weapon_changed.connect(func(_gun: Resource) -> void: _swaps += 1)
	_replay = StringName(_arg("repeat", "fire"))
	_batch = _arg("packets", "1").to_int()
	_follow = StringName(_arg("next", "none"))
	u.data["tier"] = game.graphics.tier
	u.data["repeat"] = _replay
	u.data["packets"] = _batch
	u.data["next"] = _follow
	u.check(game.graphics.tier == StringName(_arg("tier", "")), "profile matches")
	u.check(_batch in [1, 4, 8], "known packet split")
	u.check(_replay in [&"fire", &"swap", &"melee", &"dodge", &"none"], "known repeat")
	if _follow != &"none":
		u.check(_follow in [&"fire", &"swap", &"dodge", &"cancel"], "known return action")
	await u.frames(6)
	await _measure_fresh()
	for route: StringName in [&"free", &"melee", &"pass", &"still", &"elite"]:
		if "elite_only" in OS.get_cmdline_user_args() and route != &"elite":
			continue
		await _trial(route)
		if player.locked or _shots + _swings + _swaps != 0 or player.is_dodging():
			break
	u.data["stages"] = _stages
	game.open_main_menu()
	await u.frames(8)
	u.finish("DAY_REENTRY_RESULT")


func _measure_fresh() -> void:
	var yaw: float = player.rotation.y
	_tap(2, _free, true)
	_swipe_at(2, _free, _batch, NUDGE)
	_tap(2, _free + NUDGE, false)
	await u.frames(3)
	_fresh = angle_difference(player.rotation.y, yaw)
	u.check(_fresh > 0.001 and _fresh < 0.1, "fresh correction measured")
	u.data["fresh_degrees"] = rad_to_deg(_fresh)


func _trial(route: StringName) -> void:
	var elite: bool = route == &"elite"
	var label: String = String(route) + " "
	await _teleport(_start_point, _start_point + Vector3.FORWARD * 8.0)
	var pos: Vector3 = player.global_position + Vector3.FORWARD * 1.9
	var actor: Node3D = mission._spawn_enemy(pos, &"elite" if elite else &"xeno", &"gallery", false)
	actor.set_physics_process(false)
	actor.global_position = pos
	_face(actor.aim_point())
	if elite:
		actor.on_perfect_dodged(player)
	else:
		actor.stagger_for(6.0)
	await u.frames(5)
	u.check(pad._execute and player.weapons.fire_execution_target() == actor, label + "offered")
	var count: int = _executions
	var gun: Resource = player.weapons.current
	var magazine: int = player.weapons.rounds()
	var supply: int = player.weapons.reserve_for(gun.caliber)
	var anchor: Vector2 = pad._resting_stick_center()
	_tap(0, anchor, true)
	_drag(0, anchor + Vector2.LEFT * 28.0, Vector2.LEFT * 28.0)
	_press(&"fire")
	await u.frames(2)
	u.check(player.locked and _executions == count + 1, label + "accepted once")
	u.check((player._execution_stage != null) == elite, label + "correct camera")
	if not player.locked:
		return
	var origin: Vector2 = _point(&"melee") if route == &"melee" else _free
	var finger: int = 2
	_tap(finger, origin, true)
	var follow: bool = elite and _follow != &"none"
	var key: StringName = &"fire" if _follow == &"cancel" else _follow
	var button_point: Vector2
	if follow:
		button_point = _point(key)
		_tap(5, button_point, true)
	var draws: int = 0
	var repeated: int = 0
	var last_tick: int = 0
	var last_draw: int = 0
	var last_time: int = 0
	var pending: float = 0.0
	for frame: int in 720:
		await RenderingServer.frame_post_draw
		if not player.locked:
			break
		draws += 1
		var stage: Node = player._execution_stage
		var left: float = stage.duration - stage.elapsed if elite else player._execution_left
		if left > 0.185:
			continue
		last_tick = Engine.get_physics_frames()
		last_draw = Engine.get_process_frames()
		last_time = Time.get_ticks_usec()
		if route != &"still":
			_swipe_at(finger, origin, _batch, STEP)
			origin += STEP
		if _replay != &"none" and not (route == &"melee" and _replay == &"melee"):
			_press_with(4, _replay)
		pending = maxf(pending, intent.look.length())
		repeated += 1
	var tick_gap: int = Engine.get_physics_frames() - last_tick
	var draw_gap: int = Engine.get_process_frames() - last_draw
	var elapsed: float = (Time.get_ticks_usec() - last_time) / 1000.0
	u.check(draws > 0 and repeated > 0 and draw_gap == 1, label + "covered last locked draw")
	u.check(not player.locked and _ends == count + 1, label + "resolved once")
	u.check(pad._stick_index == 0 and pad._contacts.has(finger), label + "both thumbs remain")
	if route == &"pass":
		_tap(3, _free, true)
		_swipe_at(3, _free, _batch, STEP)
		_tap(finger, origin, false)
		finger = 3
		origin = _free + STEP
		u.check(pad._look_index == finger, label + "new turn owner")
	var yaw: float = player.rotation.y
	var t0: int = Time.get_ticks_usec()
	var tick: int = Engine.get_physics_frames()
	if follow:
		# The old contact stays down until after the new thumb lands on
		# the same button. Its late drag and release must not own the action.
		_tap(6, button_point, true)
		_drag(5, button_point + SWIPE, SWIPE)
		_tap(5, button_point + SWIPE, false, true)
		_tap(6, button_point, false, _follow == &"cancel")
	_swipe_at(finger, origin, _batch, NUDGE)
	var requested: float = intent.look.x
	_tap(finger, origin + NUDGE, false)
	await RenderingServer.frame_post_draw
	var draw_delay: float = (Time.get_ticks_usec() - t0) / 1000.0
	if follow:
		for i: int in 16:
			if Engine.get_physics_frames() != tick:
				break
			await RenderingServer.frame_post_draw
		u.data["sample_ms"] = (Time.get_ticks_usec() - t0) / 1000.0
		u.data["sample_draws"] = Engine.get_process_frames() - last_draw - 1
		u.check(Engine.get_physics_frames() != tick, "observed next input sample")
		u.check(
				_shots == int(_follow == &"fire")
				and _swaps == int(_follow == &"swap")
				and player.is_dodging() == (_follow == &"dodge"),
				"fresh action visible on the first sampled draw"
		)
		u.check(
				absf(angle_difference(player.rotation.y, yaw) - _fresh) < 0.00001,
				"first sampled draw includes the new turn"
		)
	await u.frames(3)
	var actual: float = angle_difference(player.rotation.y, yaw)
	u.check(absf(actual - _fresh) < 0.00001, label + "first turn retains fine control")
	u.check(
			pad._stick_index == 0 and intent.move.x < 0.0,
			label + "left stick survives partial lift"
	)
	_tap(0, anchor, false)
	await u.frames(12)
	u.check(pad._contacts.is_empty() and intent.move.is_zero_approx(), label + "all released")
	if follow:
		await _check_return(gun, magazine, supply)
	else:
		u.check(
				_shots == 0 and _swaps == 0 and _swings == 0 and not player.is_dodging(),
				label + "no late action"
		)
		u.check(
				player.weapons.current == gun
				and player.weapons.rounds() == magazine
				and player.weapons.reserve_for(gun.caliber) == supply,
				label + "same inventory"
		)
	_stages.append(
			{
				"route": route,
				"locked_draws": draws,
				"repeated": repeated,
				"tick_gap": tick_gap,
				"draw_gap": draw_gap,
				"last_draw_ms": elapsed,
				"next_draw_ms": draw_delay,
				"locked_pending": rad_to_deg(pending),
				"requested_degrees": rad_to_deg(requested),
				"turn_degrees": rad_to_deg(actual),
				"rounds": player.weapons.rounds(),
				"supply": player.weapons.reserve_for(gun.caliber),
				"shots": _shots,
				"swaps": _swaps,
				"sweeps": _swings,
				"dash": player.is_dodging(),
			}
	)


func _check_return(gun: Resource, magazine: int, supply: int) -> void:
	await u.frames(20)
	var swapped: bool = _follow == &"swap"
	var shots: int = 1 if _follow == &"fire" else 0
	u.check(_shots == shots and _swaps == int(swapped) and _swings == 0, "no repeated input")
	u.check(not player.is_dodging() and not intent.aim and not intent.fire, "no residual hold")
	u.check(
			player.weapons.magazine[gun.id] == magazine - shots
			and player.weapons.reserve_for(gun.caliber) == supply,
			"original inventory settles once"
	)
	var equipped: StringName = &"rail" if swapped else gun.id
	u.check(
			player.weapons.current.id == equipped
			and pad._preview == player.weapons.cycle_target().id,
			"equipment matches preview"
	)
	u.check(pad.button(&"aim").visible and player.can_use_scope() == swapped, "only the sniper adds an optic")
	var yaw: float = player.rotation.y
	_tap(5, _free, true)
	_swipe_at(5, _free, _batch, NUDGE)
	_tap(5, _free + NUDGE, false)
	await u.frames(3)
	u.check(
			absf(angle_difference(player.rotation.y, yaw) - _fresh) < 0.00001,
			"recycled contact starts with fine control"
	)
