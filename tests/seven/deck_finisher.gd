extends "res://tests/seven/keeper.gd"
## Exercise the field melee button on the stationary rear deck. Boarding
## must require the full vulnerable hold, even when a takedown spans it.


func _run() -> void:
	await _enter_phone()
	game.settings.can_save = false
	await load("res://tests/seven/night_ticket.gd").open(game)
	if await _arrive(5):
		u.data["chapter"] = game.field_chapter()
		await _boarding()
	game.open_main_menu()
	await u.frames(5)
	u.finish("DECK_FINISHER_RESULT")


func _boarding() -> void:
	# Open the real bridge and isolate one horde actor. Advance the mission
	# manually to sample the precise physics ticks where control changes.
	mission.core_loaded = true
	mission.lever_pulled = true
	mission.bridge.snap_open()
	mission._on_bridge_finished()
	mission._queue.clear()
	mission._fired[&"flank"] = true
	var dt: float = 1.0 / Engine.physics_ticks_per_second
	var required: float = mission.board_hold
	u.check(is_equal_approx(required, 2.35), "unchanged boarding requirement")
	var pins: MultiMesh = level.get_node("Track/Cart/SeatRail/Pins").multimesh
	player.global_position = mission.cart.to_global(Vector3(0, 1.1, 1.05))
	player.velocity = Vector3.ZERO
	await u.frames(8)
	u.check(mission.is_aboard() and mission.current_step() == &"m5_board", "on the deck")
	var at: Vector3 = player.global_position + Vector3.BACK * 1.72
	var foe: Node3D = mission._spawn_enemy(at, &"xeno", &"horde", false)
	foe.set_physics_process(false)
	foe.stagger_for(8.0)
	foe.open_finisher_window(8.0)
	_face(foe.aim_point())
	await u.frames(5)
	u.check(player.weapons.fire_execution_target() == foe, "touch target available")
	for tick in ceili(required / dt):
		if mission.board_time >= required - 0.21 or not mission.is_aboard():
			break
		mission._physics_process(dt)
		await physics_frame
	var before: float = mission.board_time
	var armed: int = pins.visible_instance_count
	u.check(armed == 5 and not mission.departed, "one catch left")
	var rounds: int = player.weapons.rounds()
	_press(&"melee")
	for tick in 8:
		if player.locked:
			break
		await physics_frame
	u.check(player.locked and player.execution_target == foe, "real close execution")
	var clock: float = mission._clock
	var frozen: bool = true
	var active: int = 0
	for tick in 300:
		if not player.locked:
			break
		mission._physics_process(dt)
		frozen = frozen and not mission.departed and mission.is_aboard()
		frozen = frozen and is_equal_approx(mission.board_time, before)
		frozen = frozen and pins.visible_instance_count == armed
		active += 1
		await physics_frame
	var retained: float = mission.board_time
	u.check(active * dt > required - before and not player.locked, "action spans remainder")
	u.check(is_equal_approx(mission._clock - clock, active * dt), "horde clock still advances")
	u.check(frozen and not mission.departed, "no free time and no lost catches")
	u.check(player.weapons.rounds() >= rounds, "no shot spent")
	var remaining: int = 0
	for tick in ceili(required / dt) + 2:
		if mission.departed:
			break
		mission._physics_process(dt)
		remaining += 1
		await physics_frame
	var exposed: float = before + dt * remaining
	u.check(mission.departed and pins.visible_instance_count == 6, "all catches before ride")
	u.check(exposed >= required - 0.0001 and exposed <= required + dt + 0.0001, "full exposed hold")
	u.data["seconds"] = {
		"required": required,
		"before": before,
		"locked": active * dt,
		"retained": retained,
		"remaining": remaining * dt,
		"exposed": exposed,
	}
