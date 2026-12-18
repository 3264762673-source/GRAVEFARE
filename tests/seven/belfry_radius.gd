extends "res://tests/induction/field_phone.gd"
## Start from the real bridge checkpoint. Move across the relay radius,
## then interrupt the same hold and verify the two distinct recovery paths.


func _run() -> void:
	await _enter_phone()
	player.invulnerable = true
	game.settings.can_save = false
	mission._on_lever_pulled()
	await _wait_for(&"relay")
	u.check(mission.checkpoint_id == &"bridge" and mission.bridge_link.enabled, "bridge saved")
	await _start_hold()
	var station: Node3D = mission.relay
	var away: Vector3 = RELAY_STAND + Vector3.BACK * 5.4
	await u.frames(65)
	await _teleport(away, station.aim_point())
	var held: float = mission.relay_progress
	var elapsed: float = mission._relay_time
	u.check(station.paused and held > 0.0 and held < 1.0, "hold interrupted by distance")
	await u.frames(45)
	u.check(station.progress == held and mission.relay_progress == held, "charge stays fixed")
	u.check(mission._relay_time > elapsed and mission.phase == &"hold", "encounter clock continues")
	await _teleport(RELAY_STAND, station.aim_point())
	await u.frames(24)
	var resumed: float = mission.relay_progress
	u.check(station.started and not station.paused and resumed > held, "return resumes without a tap")
	u.check(station.progress == resumed and resumed < 1.0, "console mirrors partial progress")
	await _teleport(away, station.aim_point())
	u.check(station.paused and mission.checkpoint_id == &"bridge", "no premature checkpoint")
	await _die_and_continue()
	player.set_input_owner(&"touch")
	u.check(player.alive and mission.phase == &"relay" and mission.bridge_link.enabled, "bridge restored")
	u.check(not station.started and not station.paused and station.progress == 0.0, "console reset")
	u.check(mission.relay_progress == 0.0 and mission._wave_index == 0, "progress and waves reset")
	u.check(mission._left(&"hold") == 0 and mission._north_left() > 0, "only bridgehead rearmed")
	await _start_hold()
	await u.frames(16)
	var fresh: float = mission.relay_progress
	u.check(fresh > 0.0 and fresh < held and station.progress == fresh, "fresh turn after death")
	u.data["charge"] = [held, resumed, fresh]
	game.open_main_menu()
	await u.frames(4)
	u.finish("BELFRY_RADIUS_RESULT")


func _start_hold() -> void:
	await _clear_north()
	await _wait_for(&"relay")
	await _teleport(RELAY_STAND, mission.relay.aim_point())
	u.check(mission._north_clear() and pad.button(&"interact").is_visible_in_tree(), "ready to tap")
	_press(&"interact")
	# The phase changes on the press. The order starts on the next physics tick.
	for tick: int in 360:
		await physics_frame
		if film.active:
			film.skip()
		elif mission.step == mission.Step.HOLD and not paused:
			break
	u.check(
			mission.phase == &"hold" and mission.relay.started and not paused
			and mission.step == mission.Step.HOLD and not film.active,
			"touch starts hold and the order returns control"
	)
