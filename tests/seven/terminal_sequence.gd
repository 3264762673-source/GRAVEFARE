extends "res://tests/seven/terminal_relay.gd"
## A silent six-second desktop study. Resolve the bridge encounter before
## the first recorded frame, then walk up and press the real touch control.

const FRAMES: int = 360


func _run() -> void:
	if DisplayServer.get_name() == "headless" or OS.get_environment("CHECK_OUT").is_empty():
		push_error("Use a rendered client and an empty CHECK_OUT")
		quit(2)
		return
	await _enter_phone()
	Meter.configure(game, u, &"low")
	_bind()
	player.invulnerable = true
	mission.call(&"_on_lever_pulled")
	await _wait_for(&"relay")
	await _clear_north()
	await _wait_for(&"relay")
	await _teleport(Vector3(30, 0, 15.9), _aim)
	await u.frames(40)
	if film.active:
		await _wait_for(&"relay")
	u.check(mission._north_clear() and not _station.started, "north bank clear before take")
	var canvas: int = root.canvas_cull_mask
	root.canvas_cull_mask = 0
	var stick: Vector2 = pad._resting_stick_center()
	var pull: Vector2 = Vector2.UP * pad.stick_radius * 0.64
	var moving: bool = false
	var states: Array[int] = []
	var marks: Array[Dictionary] = []
	for frame: int in FRAMES:
		if frame == 32:
			_tap(0, stick, true)
			_drag(0, stick + pull, pull)
			moving = true
		if moving and (player.global_position.z < 13.45 or frame == 168):
			_tap(0, stick + pull, false)
			moving = false
		if frame == 150:
			u.check(player.interact_target() == _station, "relay under the thumb")
			_press(&"interact")
		if film.active and film.elapsed >= 1.10:
			film.skip()
		await RenderingServer.frame_post_draw
		var state: int = _dial.get_shader_parameter(&"indicator")
		if states.is_empty() or state != states.back():
			states.append(state)
			marks.append({ "frame": frame, "state": state, "position": player.global_position })
		var path: String = u.out_dir.path_join("terminal_%03d.jpg" % frame)
		if root.get_texture().get_image().save_jpg(path, 0.93) != OK:
			push_error("Cannot write frame %d" % frame)
			quit(2)
			return
	root.canvas_cull_mask = canvas
	u.check(states == [0, 1, 2], "one continuous signal transition")
	u.check(not film.active and _station.progress > 0.0, "mission turn continues")
	u.check(_dial.get_shader_parameter(&"progress") == _station.progress, "last reading exact")
	u.data["marks"] = marks
	u.data["frames"] = FRAMES
	u.data["progress"] = _station.progress
	game.open_main_menu()
	await u.frames(3)
	u.finish("TERMINAL_SEQUENCE_RESULT")
