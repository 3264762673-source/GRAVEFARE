extends "res://tests/induction/field_through.gd"
## Isolated real-play reference. Use a fresh engine-cli check or CHECK_OUT/home.
## Only the menu clicks, prologue skip and ordinary player intent drive the game.
## Stops at the Mercer fork before either valve. Never enter a paid flow.
## -- --language=en --v2-seed=54 station_seed=5401 seed=5402 route=through exit=listen

const MARKER := "CG_FREE_ROUTE_RESULT"
const MIX = preload("res://tests/induction/film_audio.gd")
const CARDS := {
	"howmany": "B01",
	"alone": "B02",
	"field.winch": "B03",
	"winch": "B04",
	"arrival": "B05",
	"field.signal_lost": "B06",
	"rear": "B07",
	"count": "B08",
	"correction": "B09",
	"terminus": "B10",
	"dark": "F01",
	"heat": "F02",
	"two": "F03",
}


var _route: String
var _listen: bool
var _draw_index: int = -1
var _stage := ""
var _cue := ""
var _last_order: int = -1
var _current_line: Dictionary = {}
var _lines: Array[Dictionary] = []
var _stream: AudioStream
var _channel: AudioStreamPlayer
var _remaining := 0.0
var _observing := false
var _live := false
var _shots_fired: int = 0
var _illustrated: Dictionary = {}
var _began_ms: int


class BelfryPilot extends "res://tests/induction/field_run.gd":
	## The operator can let a situational request finish by waiting to pull
	## the lever. To hear a fading signal, step out while covering the bank.
	var listen: bool
	var lever_at := -1.0
	var defence_at := -1.0

	func _maybe_interact(node: Node3D) -> void:
		if listen and node == mission.lever and node.enabled:
			if lever_at < 0.0:
				lever_at = _game_t
			if _game_t - lever_at < 3.8:
				if player.global_position.distance_to(node.global_position) < 3.0:
					intent.look = Vector2.ZERO
					intent.move = Vector2.ZERO
					_aim_at(node.call(&"aim_point"), 1.0 / 60.0, false)
				return
		super._maybe_interact(node)

	func _goal() -> Vector3:
		if listen and mission.phase == &"hold":
			if defence_at < 0.0:
				defence_at = _game_t
			if _game_t - defence_at < 6.2:
				return RELAY_STAND + Vector3(0, 0, 10)
		return super._goal()

	func _pilot(dt: float) -> void:
		if listen and mission.phase == &"exit" and mission.orders.transmission.current_key() != "":
			intent.clear()
			_aim_at(mission.back_door.global_position + Vector3.UP, dt, false)
			return
		super._pilot(dt)
		intent.block = false
		if intent.melee and player.weapons.fire_execution_target() != null:
			intent.melee = false
			intent.fire = true
			intent.fire_pressed = true
		if mission.step == 3 and not mission.spawned_segments.has(&"gallery3"):
			intent.reload = true


func _initialize() -> void:
	_rendered = DisplayServer.get_name() != "headless"
	_began_ms = Time.get_ticks_msec()
	if _rendered:
		RenderingServer.frame_post_draw.connect(_draw)
	else:
		process_frame.connect(_observe)
	super._initialize()


func _fresh_destination() -> bool:
	var out: String = u.out_dir.simplify_path()
	var home: String = OS.get_environment("HOME").simplify_path()
	if not out.is_absolute_path() or not home.is_absolute_path():
		return false
	var base: String = ProjectSettings.globalize_path("res://.godot/checks/")
	var cli: bool = out.begins_with(base) and home == out.get_base_dir().path_join("home")
	if not cli and home != out.path_join("home"):
		return false
	if not OS.get_user_data_dir().simplify_path().begins_with(home + "/"):
		return false
	return (
			DirAccess.dir_exists_absolute(out)
			and not FileAccess.file_exists(out.path_join("result.json"))
			and not FileAccess.file_exists(SAVE)
			and not FileAccess.file_exists("user://game_language.cfg")
	)


func _run() -> void:
	u = Util.new(self)
	if not _fresh_destination():
		push_error("A fresh private check HOME and CHECK_OUT are required before loading Main.")
		quit(2)
		return
	_route = _arg("route", "through")
	_listen = _arg("exit", "listen") == "listen"
	_mouse = true
	_screens = _rendered and _arg("shots", "off") == "on"
	rng.seed = int(_arg("seed", "5402"))
	u.data = {
		"route": _route,
		"exit": _arg("exit", "listen"),
		"rendered": _rendered,
		"physics_hz": Engine.physics_ticks_per_second,
		"driver": AudioServer.get_driver_name(),
		"station_seed": int(_arg("station_seed", "5401")),
		"seed": rng.seed,
		"timeline": _timeline,
		"lines": _lines,
		"levels": _started,
		"images": _illustrated,
	}
	if _route not in ["through", "direct"] or _arg("exit", "listen") not in ["listen", "early"]:
		u.check(false, "route=through|direct and exit=listen|early")
	else:
		await _play()
	_observing = false
	_end_line("capture_end")
	u.data["wall_ms"] = Time.get_ticks_msec() - _began_ms
	u.data["draws"] = _draw_index + 1
	u.data["weapon_events"] = _shots_fired
	if is_instance_valid(game):
		game.queue_free()
		await MIX.release_mix(self)
	u.finish(MARKER)


func _play() -> void:
	await MIX.enter(self, u)
	game = u.game_root()
	menus = game.menus
	objective = game.objective
	if not _rendered:
		game.open_main_menu()
	for tick: int in 1800:
		if not _rendered or not game.boot_loading():
			break
		await process_frame
	await u.frames(36)
	u.data["size"] = [root.size.x, root.size.y]
	u.data["language"] = load("res://localization/game_text.gd").language()
	u.check(u.data.language == "en", "English captions")
	u.check(menus.v2_menu_visible() and paused, "paused main menu")
	u.check(game.settings.route_stamps == 0 and game.settings.furnace_first == &"", "fresh profile")
	if not u.failures.is_empty():
		return
	var bus: Node = root.get_node("CombatEvents")
	bus.level_started.connect(_started_level)
	bus.weapon_fired.connect(_shot_fired)
	var menu: Control = menus.v2_main_menu()
	_stage = "menu"
	_mark("ready")
	if _route == "through":
		_tap(menu.induction_button)
		if not await _wait_level(game.induction_path) or not await _station():
			return
		await u.frames(22)
		u.check(menus.v2_end_visible() and paused, "won and reached the actual report")
		u.check(game.settings.route_stamps == 1 and FileAccess.file_exists(SAVE), "saved Belfry")
		if not menus.v2_end_visible():
			return
		_tap(menus.v2_end_button(&"next"))
	else:
		_tap(menu.foundry_button)
	if not await _wait_level(game.foundry_path):
		return
	await _enter(true)
	_attach("mercer")
	await _fork()
	_detach("fork_stop")
	var expected: Array = (
			["field_belfry", "field_foundry"] if _route == "through"
			else ["field_foundry"]
	)
	u.check(_started == expected and not menus.v2_end_visible(), "only selected chapters")
	u.check(game.settings.furnace_first == &"" and not game.ticket.visible, "ticket untouched")
	_audit()


func _station() -> bool:
	level = game.level
	mission = level.get_node("Mission")
	player = game.player
	intent = player.intent
	orders = level.get_node("Orders")
	u.check(orders.active and orders.index == 0 and paused, "prologue")
	var first: BelfryPilot = BelfryPilot.new()
	first.u = u
	first.game = game
	first.level = level
	first.player = player
	first.intent = intent
	first.mission = mission
	first.menus = menus
	first.objective = objective
	first.rng.seed = u.data.station_seed
	first.listen = _listen
	mission.completed.connect(first._on_pilot_completed)
	mission.phase_changed.connect(first._on_pilot_phase)
	mission.checkpoint_reached.connect(_belfry_save)
	player.set_input_owner(&"script")
	_attach("belfry")
	var skipped := false
	for tick: int in 18000:
		await physics_frame
		if first._pilot_done or not player.alive:
			break
		if orders.active:
			if not skipped and not orders.preparing and orders.elapsed > 0.34:
				_tap(orders.get_node("HudLayer/Film/Skip"))
				skipped = true
			continue
		var dt: float = 1.0 / float(Engine.physics_ticks_per_second)
		first._game_t += dt
		first._pilot(dt)
	intent.clear()
	var won: bool = first._pilot_done and game.last_results.get("won", false)
	u.data["station"] = {
		"phases": first.phase_times,
		"stats": mission.stats.duplicate(),
		"alive": player.alive,
		"checkpoints": _belfry_checkpoints,
	}
	mission.completed.disconnect(first._on_pilot_completed)
	mission.phase_changed.disconnect(first._on_pilot_phase)
	first.free()
	await process_frame
	_detach("report")
	u.check(skipped and won, "skip then survive and evacuate")
	u.check(_shots_fired > 0 and mission.stats.kills > 0, "real combat")
	u.check(_belfry_checkpoints == [&"bridge", &"relay"], "actual Belfry checkpoints")
	return won


func _fork() -> void:
	var exits: Array = mission.fork_exits()
	u.check(
			exits[0].global_position.x < player.position.x
			and exits[1].global_position.x > player.position.x,
			"pumps left and gallery right"
	)
	var arrival: Vector3 = player.global_position
	var tail: int = 0
	for tick: int in 1800:
		await physics_frame
		if (
				not player.alive
				or mission.gate_held
				or game.ticket.visible
				or not mission.shut_order.is_empty()
		):
			break
		var key: String = orders.transmission.current_key()
		if key.is_empty() and _game_t > 1.0:
			tail += 1
			if tail > 20:
				break
		var dt: float = 1.0 / float(Engine.physics_ticks_per_second)
		_game_t += dt
		intent.clear()
		if player.locked:
			continue
		var aim := Vector3(20, 5, 23)
		if key == "heat":
			var low: bool = orders.transmission._remaining > 1.5
			aim = exits[0 if low else 1].global_position + Vector3.UP
		_aim_at(aim, dt, false)
		if (
				(key == "dark" and player.position.z > 45.9)
				or (key == "two" and player.position.z > 44.3)
		):
			intent.move = Vector2(0, 0.5)
	intent.clear()
	u.data["foundry"] = { "stats": mission.stats.duplicate(), "wheels": mission.shut_order.size() }
	u.check(
			tail > 20 and player.alive and arrival.distance_to(player.position) > 0.5,
			"live walk through Mercer intro"
	)
	u.check(
			not mission.has_checkpoint()
			and mission.shut_order.is_empty()
			and mission.active_valve == &""
			and not mission.gate_held
			and mission.core_state == &"hot"
			and not mission.core_door.is_open(),
			"both valves untouched and furnace hot"
	)


func _attach(place: String) -> void:
	_stage = place
	_observing = true
	_live = false
	_last_order = -1
	_channel = orders.get_node("Dialogue")
	_stream = null
	_mark("bound")


func _detach(tag: String) -> void:
	_end_line(tag)
	_observing = false
	_stage = tag
	_mark(tag)


func _draw() -> void:
	_draw_index += 1
	if _observing:
		_observe()


func _observe() -> void:
	if not _observing:
		return
	var now: bool = (
			not orders.active
			and not paused
			and game.gameplay_hud_visible()
			and player.alive
	)
	if _live != now:
		_live = now
		_mark("live" if now else "suspended")
		if now:
			u.check(
					root.get_camera_3d() == player.camera and not game.desktop_input.blocked,
					"live camera and input"
			)
	if orders.index != _last_order:
		_last_order = orders.index
		_mark("order")
	var card: Label = orders.transmission
	var key: String = card.current_key()
	if key != _cue:
		_end_line("next" if key != "" else "close")
		if not key.is_empty():
			_start_line(key, card)
	if _cue.is_empty():
		return
	_remaining = card._remaining
	var playing: AudioStream = (
			_channel.stream if _channel.playing and not _channel.stream_paused
			else null
	)
	if _stream != playing:
		_stream = playing
		if playing != null:
			_current_line["voice"] = playing.resource_path
			_current_line["voice_draw"] = _draw_index
			_current_line["voice_clock"] = snappedf(card._duration - _remaining, 0.001)
			_mark("voice")
	if card.is_visible_in_tree() and card.modulate.a >= 0.9 and not _current_line.has("visible"):
		_current_line["visible"] = _draw_index
		_current_line["text"] = card.text
		_mark("visible")
		if _screens:
			var filename: String = "%s_%s.png" % [CARDS[_cue], _cue]
			var frame: Image = root.get_texture().get_image()
			u.check(frame.save_png(u.out_dir.path_join(filename)) == OK, "save " + filename)
			_illustrated[_cue] = filename


func _start_line(key: String, card: Label) -> void:
	_cue = key
	_current_line = {
		"key": key,
		"shot": CARDS.get(key, "?"),
		"draw_in": _draw_index,
		"process_in": Engine.get_process_frames(),
		"window_s": card._duration,
		"voice": "",
		"speaker": String(card._lines.front().role) if not card._lines.is_empty() else "NAT SHAW",
	}
	_lines.append(_current_line)
	_mark("start")


func _end_line(reason: String) -> void:
	if _cue == "":
		return
	_current_line["draw_out"] = _draw_index
	_current_line["process_out"] = Engine.get_process_frames()
	_current_line["remaining_s"] = snappedf(_remaining, 0.001)
	_current_line["end"] = reason
	_current_line["interrupted"] = _remaining > 0.076
	_mark("end")
	_cue = ""


func _shot_fired(_weapon: StringName, _pose: Transform3D) -> void:
	_shots_fired += 1
	if _shots_fired == 1:
		_mark("first_fire")


func _mark(event: String) -> void:
	var row: Dictionary = {
		"event": event,
		"stage": _stage,
		"draw": _draw_index,
		"process": Engine.get_process_frames(),
		"physics": Engine.get_physics_frames(),
		"wall_ms": Time.get_ticks_msec() - _began_ms,
	}
	if _observing:
		var camera: Camera3D = root.get_camera_3d()
		var p: Vector3 = player.global_position
		row.merge(
				{
					"cue": _cue,
					"order": orders.index,
					"mission": mission.phase,
					"clock_s": snappedf(mission.stats.time, 0.001),
					"objective": objective.step_id,
					"firing": intent.fire,
					"wielding": player.weapons.current.id if player.weapons.current else "",
					"input": not (paused or player.locked or game.desktop_input.blocked),
					"hud": game.gameplay_hud_visible(),
					"x": snappedf(p.x, 0.01),
					"y": snappedf(p.y, 0.01),
					"z": snappedf(p.z, 0.01),
					"yaw": snappedf(rad_to_deg(player.rotation.y), 0.1),
				}
		)
		if camera != null:
			row.merge(
					{
						"player_camera": camera == player.camera,
						"fov": camera.fov,
						"projection": camera.projection,
						"scale": root.scaling_3d_scale,
						"camera_deg": str(camera.global_rotation_degrees.snappedf(0.1)),
					}
			)
	_timeline.append(row)


func _audit() -> void:
	var observed: Array[String] = []
	for line: Dictionary in _lines:
		var key: String = line.key
		u.check(CARDS.has(key) and not observed.has(key), "single known cue " + key)
		observed.append(key)
		if key in ["dark", "heat"]:
			u.check(line.voice == "", "candidate remains silent " + key)
		elif not line.interrupted:
			u.check(
					line.voice == "res://audio/rail_english/" + key + ".wav",
					"matching voice " + key
			)
		if not line.interrupted:
			u.check(line.has("visible"), "visible caption " + key)
	var missing: Array[String] = []
	for key: String in CARDS:
		if _route == "direct" and CARDS[key].begins_with("B"):
			continue
		if not observed.has(key):
			missing.append(key)
			if (
					key not in ["field.winch", "field.signal_lost"]
					and (_listen or CARDS[key].begins_with("F"))
			):
				u.check(false, "missing cue " + key)
	u.data["missing"] = missing
	u.check(observed.slice(-3) == ["dark", "heat", "two"], "Mercer intro in order")
	if _listen and _route == "through":
		u.check(
				observed.slice(-6, -3) == ["count", "correction", "terminus"],
				"headcount to next stop"
		)
