extends "res://tests/induction/field_phone.gd"
## Fixed phone view. Fixture travel and crowd clearing use existing checks.
## All console presses go through the touch button. The live mission owns q.

const Meter = preload("res://tests/seven/terminal_check.gd")

var _reader: MeshInstance3D
var _station: Node3D
var _dial: ShaderMaterial
var _aim: Vector3


func _run() -> void:
	await _enter_phone()
	Meter.configure(game, u, StringName(_arg("tier", "low")))
	_bind()
	player.invulnerable = true
	mission.call(&"_on_lever_pulled")
	await _wait_for(&"relay")
	u.check(mission.checkpoint_id == &"bridge", "actual bridge checkpoint")
	await _teleport(RELAY_STAND, _aim)
	await _sample(Meter.State.STANDBY, "01_standby")
	_reader.show_mask(2)
	_reader.set_enabled(false)
	u.check(not _reader.visible and _station.get_node("Symbol").visible, "original face restored")
	u.check(_dial.get_shader_parameter(&"alloy_preview") == 0, "rollback closes mask")
	await Meter.clean_photo(game, u, "00_legacy")
	_reader.set_enabled(true)
	await _sample(Meter.State.STANDBY, "02_return")
	await _touch_console()
	u.check(not _station.started and not mission._north_clear(), "guarded terminal rejects use")
	await _start()
	await _until(0.21)
	await _sample(Meter.State.STARTED, "05_first_turn")
	await _teleport(RELAY_STAND + Vector3(0, 0, 5.4), _aim)
	await _sample(Meter.State.STARTED, "06_range_exit")
	var hold: float = _station.progress
	u.check(_station.paused and hold > 0 and hold < 1.0, "paused on range exit")
	await u.frames(35)
	await _sample(Meter.State.STARTED, "07_paused")
	u.check(_station.progress == hold, "no inferred advance")
	await _die_and_continue()
	player.set_input_owner(&"touch")
	await _sample(Meter.State.STANDBY, "08_bridge_restore")
	u.check(_station.progress == 0 and not _station.started, "reset interrupted turn")
	await _teleport(RELAY_STAND, _aim)
	await _start(false)
	await _until(0.51)
	await _sample(Meter.State.STARTED, "09_running")
	await _live_masks()
	await _until(1.0)
	await _wait_for(&"bell")
	u.check(mission.checkpoint_id == &"relay" and mission.bell_rung, "earned relay checkpoint")
	await _sample(Meter.State.STARTED, "10_full")
	await _die_and_continue()
	await _teleport(RELAY_STAND, _aim)
	await _sample(Meter.State.STARTED, "11_relay_restore")
	u.check(_station.progress == 1.0 and _station.started, "completed turn restored")
	game.restart_level()
	level = game.level
	mission = level.get_node("Mission")
	film = level.get_node("Orders")
	# The title advances on rendered frames, independently of the physics rate.
	for frame in 120:
		await process_frame
		if not film.preparing and film.elapsed > 0.22:
			break
	film.skip()
	await u.frames(6)
	_bind()
	await _sample(Meter.State.STANDBY, "12_new_entry")
	u.check(
			not paused and not film.active and pad.visible and not _station.started,
			"fresh entry after skip"
	)
	game.open_main_menu()
	await u.frames(4)
	u.finish("TERMINAL_RELAY_RESULT")


func _bind() -> void:
	_station = mission.relay
	_reader = Meter.acquire(_station, u)
	_dial = _reader.material_override
	_aim = _reader.global_position


func _live_masks() -> void:
	if DisplayServer.get_name() == "headless":
		return
	for view: int in [2, 3]:
		_reader.show_mask(view)
		var label: String = "09_mask_%d" % view
		await Meter.clean_photo(game, u, label)
		var q: float = _dial.get_shader_parameter(&"progress")
		u.data[label] = q
		u.check(is_equal_approx(q, mission.relay_progress), label + " reads live mission")
		Meter.verify_slot(_reader, u, view, q)
	_reader.show_mask(0)


func _touch_console() -> void:
	_face(_aim)
	await u.frames(3)
	u.check(pad.button(&"interact").is_visible_in_tree(), "actual touch target")
	_press(&"interact")
	await u.frames(5)


func _start(photos: bool = true) -> void:
	await _clear_north()
	await _wait_for(&"relay")
	await u.frames(3)
	if film.active:
		await _wait_for(&"relay")
	_face(_aim)
	# Wait for the last defender's contact fragments to clear the lens.
	await u.frames(38)
	await _sample(Meter.State.AVAILABLE, "03_ready" if photos else "08_rearm", photos)
	var before: float = _dial.get_shader_parameter(&"convergence")
	await u.frames(17)
	var moved: float = _dial.get_shader_parameter(&"convergence")
	u.check(before != moved, "inward motion only while available")
	if photos:
		await Meter.clean_photo(game, u, "03_inward")
		var original: Vector2i = root.size
		root.size = Vector2i(original.y, original.x)
		await u.frames(6)
		var stopped: float = _dial.get_shader_parameter(&"convergence")
		await u.frames(5)
		u.check(paused and stopped == _dial.get_shader_parameter(&"convergence"), "rotation freeze")
		root.size = original
		await u.frames(7)
		u.check(not paused and pad.visible, "landscape returned")
	await _touch_console()
	await _wait_for(&"hold")
	u.check(_station.started and mission.phase == &"hold", "actual relay activation")
	await _sample(Meter.State.STARTED, "04_start" if photos else "08_restart", photos)


func _until(target: float) -> void:
	for tick: int in 1320:
		if _station.progress >= target:
			break
		if film.active:
			film.skip()
		if tick % 16 == 0:
			_kill_segment(&"hold")
		await physics_frame
	u.check(_station.progress >= target, "earned progress %s" % target)


func _sample(expected: Meter.State, label: String, photo: bool = true) -> void:
	await create_timer(0.0, true).timeout
	Meter.state(_reader, expected, u, label)
	u.check(is_equal_approx(_station.progress, mission.relay_progress), label + " mission value")
	if photo:
		await Meter.clean_photo(game, u, label)
		if (
				label in ["01_standby", "03_ready", "09_running"]
				and DisplayServer.get_name() != "headless"
		):
			Meter.verify_shape(_reader, u, expected)
