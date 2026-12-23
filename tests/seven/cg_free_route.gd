extends "res://tests/induction/field_through.gd"
## Isolated real-play reference. Use a fresh engine-cli check or CHECK_OUT/home.
## Only the menu clicks, prologue skip and ordinary player intent drive the game.
## Stops at the Mercer fork before either valve. Never enter a paid flow.
## -- --language=en --v2-seed=54 station_seed=5401 seed=5402 route=through exit=listen post=bridge
## Optional quality=high uses Settings. Omit it to observe normal Auto.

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
var _ranges: Array[Dictionary] = []
var _voice_bus: int
var _look_targets: Array[StringName] = []
var _observed_bell: Dictionary = {}
var _in_draw: bool
var _tier: StringName
var _scale: float
var _quality: Dictionary = {
	"samples": 0,
	"min_scale": 0.0,
	"max_scale": 0.0,
	"changes": [],
	"native": false,
}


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
	_quality["request"] = _arg("quality", "auto")
	_listen = _arg("exit", "listen") == "listen"
	_mouse = true
	_screens = _rendered and _arg("shots", "off") == "on"
	rng.seed = int(_arg("seed", "5402"))
	u.data = {
		"route": _route,
		"post": _arg("post", "pursuit"),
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
		"ranges": _ranges,
		"quality": _quality,
		"look_targets": _look_targets,
		"bell": _observed_bell,
		"sample_rate": int(AudioServer.get_mix_rate()),
	}
	if (
			_route not in ["through", "direct"]
			or _arg("exit", "listen") not in ["listen", "early"]
			or u.data.post not in ["bridge", "pursuit"]
			or _quality.request not in ["auto", "high"]
	):
		u.check(
				false,
				"route=through|direct, exit=listen|early, post=bridge|pursuit, quality=auto|high"
		)
	else:
		await _play()
		_check_quality()
	_observing = false
	_end_line("capture_end")
	u.data["wall_ms"] = Time.get_ticks_msec() - _began_ms
	u.data["draws"] = _draw_index + 1
	u.data["weapon_events"] = _shots_fired
	if is_instance_valid(game):
		game.queue_free()
		await MIX.release_mix(self)
	u.finish(_result_marker())


func _result_marker() -> String:
	return MARKER


func _card_id(key: String) -> String:
	return CARDS.get(key, "?")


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
	if _quality.request == "high":
		game.settings.set_value(&"quality", &"high")
		u.check(game.settings.quality == &"high" and game.graphics.tier == &"high", "High selected")
	if not u.failures.is_empty():
		return
	var bus: Node = root.get_node("CombatEvents")
	bus.level_started.connect(_started_level)
	bus.weapon_fired.connect(_shot_fired)
	game.level_loaded.connect(_watch_level)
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
	first.guard_bridge = u.data.post == "bridge"
	mission.completed.connect(first._on_pilot_completed)
	mission.phase_changed.connect(first._on_pilot_phase)
	mission.checkpoint_reached.connect(_belfry_save)
	player.set_input_owner(&"script")
	mission.bell.tolled.connect(_observe_bell)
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
	u.check(_observed_bell.get("swinging", false), "relay started the bell motion")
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
		var side: StringName = &""
		var remaining: float = orders.transmission._remaining
		if (key == "dark" and remaining < 0.60) or key == "heat":
			var low: bool = key == "dark" or remaining > 1.85
			var target: Node3D = exits[0 if low else 1]
			side = target.name
			aim = target.global_position + Vector3.UP
		var aligned: bool = _aim_at(aim, dt, false)
		# Ease the operator's turn across both pipe entrances. The live
		# first-person camera retains its own head motion and projection.
		intent.look = intent.look.limit_length(deg_to_rad(108.0) * dt)
		if aligned and not side.is_empty() and not _look_targets.has(side):
			_look_targets.append(side)
			_mark("look " + String(side))
		if (
				(key == "dark" and player.position.z > 45.9)
				or (key == "two" and aligned and player.position.z > 44.3)
		):
			intent.move = Vector2(0, 0.5)
	intent.clear()
	u.data["foundry"] = { "stats": mission.stats.duplicate(), "wheels": mission.shut_order.size() }
	u.check(_look_targets == [&"TunnelSouth", &"GalleryRamp"], "looked left then right")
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


func _observe_bell() -> void:
	var toll: AudioStreamPlayer3D = mission.bell.get_node("Toll")
	_observed_bell.merge(
			{
				"stream": toll.stream.resource_path if toll.stream else "",
				"playing": toll.playing,
				"swinging": mission.bell.is_swinging(),
				"relay": mission.relay_progress,
				"physics": Engine.get_physics_frames(),
			}
	)
	_mark("bell_motion")


func _watch_level(loaded: Node) -> void:
	# GameRoot emits this after mission start and before the first draw.
	# Attach here so even an instant direct arrival includes the first call.
	level = loaded
	mission = level.get_node("Mission")
	player = game.player
	intent = player.intent
	orders = level.get_node("Orders")
	_stage = "mercer" if level.level_id == &"field_foundry" else "belfry"
	_observing = true
	_live = false
	_last_order = -1
	_channel = orders.get_node("Dialogue")
	_voice_bus = AudioServer.get_bus_index(_channel.bus)
	_channel.finished.connect(_voice_finished)
	_stream = null
	_mark("bound")


func _detach(tag: String) -> void:
	if _live:
		_close_range(_draw_index + 1)
	_end_line(tag)
	_observing = false
	_stage = tag
	_mark(tag)


func _draw() -> void:
	_draw_index += 1
	if _observing:
		_in_draw = true
		_observe()
		_in_draw = false


func _close_range(exclusive: int) -> void:
	if _rendered:
		_ranges.back()["draw_out"] = exclusive


func _sample_quality() -> void:
	var scale: float = root.scaling_3d_scale
	var tier: StringName = game.graphics.tier
	if _quality.samples == 0 or _tier != tier or _scale != scale:
		_quality.changes.append({ "draw": _draw_index, "tier": tier, "scale": scale })
		_tier = tier
		_scale = scale
	_quality.min_scale = minf(_quality.min_scale, scale) if _quality.samples else scale
	_quality.max_scale = maxf(_quality.max_scale, scale)
	_quality.samples += 1


func _check_quality() -> void:
	var expected: int = 0
	for span: Dictionary in _ranges:
		expected += span.get("draw_out", span.draw_in) - span.draw_in
	_quality.native = (
			expected > 0
			and _quality.samples == expected
			and _quality.min_scale == 1.0
			and _quality.max_scale == 1.0
	)
	if _rendered:
		u.check(_quality.samples == expected and expected > 0, "sampled every live draw")
		if _quality.request == "high":
			u.check(
					_quality.native and _tier == &"high" and _quality.changes.size() == 1,
					"native High throughout"
			)


func _voice_finished() -> void:
	if _cue != "" and _current_line.voice == _channel.stream.resource_path:
		_current_line["finished_process"] = Engine.get_process_frames()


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
		if not now:
			_close_range(_draw_index)
		elif _rendered:
			_ranges.append({ "stage": _stage, "draw_in": _draw_index })
		if now:
			u.check(
					root.get_camera_3d() == player.camera and not game.desktop_input.blocked,
					"live camera and input"
			)
	if now and _in_draw:
		_sample_quality()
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
	if (
			_cue in ["count", "correction", "terminus"]
			and not _current_line.has("mid")
			and _remaining <= card._duration * 0.5
	):
		_current_line["mid"] = _draw_index
		_mark("mid")
		if _screens and u.data.post == "bridge":
			_save_image(_cue + "_mid")
	if _voice_bus >= 0:
		var peak: float = AudioServer.get_bus_peak_volume_left_db(_voice_bus, 0)
		if peak > _current_line.voice_bus_peak_db:
			_current_line["voice_bus_peak_db"] = snappedf(peak, 0.01)
	var playing: AudioStream = (
			_channel.stream if _channel.playing and not _channel.stream_paused
			else null
	)
	if _stream != playing:
		_stream = playing
		if playing != null:
			_current_line["voice"] = playing.resource_path
			_current_line["voice_draw"] = _draw_index
			_current_line["voice_process"] = Engine.get_process_frames()
			_current_line["voice_clock"] = snappedf(card._duration - _remaining, 0.001)
			_mark("voice")
	if card.is_visible_in_tree() and card.modulate.a >= 0.9 and not _current_line.has("visible"):
		_current_line["visible"] = _draw_index
		_current_line["text"] = card.text
		if _cue in ["field.winch", "winch", "arrival", "field.signal_lost", "rear"]:
			_current_line["fixtures"] = _belfry_fixtures()
		_mark("visible")
		if _screens:
			_save_image(_cue)


func _save_image(label: String) -> void:
	_save_card(_card_id(_cue) if not _cue.is_empty() else "unknown", label)


func _save_card(shot: String, label: String) -> void:
	var filename: String = "%s_%s.png" % [shot, label]
	var frame: Image = root.get_texture().get_image()
	u.check(frame.save_png(u.out_dir.path_join(filename)) == OK, "save " + filename)
	_illustrated[label] = filename


func _belfry_fixtures() -> Dictionary:
	# Keep the lever status, returning direction sign, relay and tower
	# separate. A lamp changing colour does not establish train clearance.
	var lamp: OmniLight3D = mission.lever.get_node("LampLight")
	var bell: OmniLight3D = mission.bell.get_node("BellLight")
	var reader: MeshInstance3D = mission.relay.get_node("PressureReader")
	var sign: ShaderMaterial = level.get_node("ReactiveYard/RouteFlip").material_override
	var choir: ShaderMaterial = level.get_node("Sanctum/Choir").material_override
	return {
		"lever_used": mission.lever.used,
		"lever_lamp": lamp.light_color.to_html(false),
		"bridge_up": mission.bridge_down,
		"route_reversed": sign.get_shader_parameter(&"reverse_signal"),
		"relay": mission.relay.display_state(),
		"reader_visible": reader.is_visible_in_tree(),
		"relay_glow_visible": mission.relay.get_node("Glow").is_visible_in_tree(),
		"bell_rung": mission.bell_rung,
		"bell_lamp": bell.light_color.to_html(false),
		"bell_lit": bell.is_visible_in_tree() and bell.light_energy > 0.0,
		"choir": choir.get_shader_parameter(&"charge"),
		"crown_visible": level.get_node("Sanctum/Crown").is_visible_in_tree(),
	}


func _start_line(key: String, card: Label) -> void:
	_cue = key
	_current_line = {
		"key": key,
		"shot": _card_id(key),
		"draw_in": _draw_index,
		"process_in": Engine.get_process_frames(),
		"window_s": card._duration,
		"voice": "",
		"voice_bus_peak_db": -200.0,
		"voice_bus": _channel.bus,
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
		"post_draw": _in_draw,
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
		if (
				(_listen and key in ["count", "correction", "terminus"])
				or key in ["dark", "heat", "two"]
		):
			u.check(not line.interrupted, "uninterrupted " + key)
		if key in ["dark", "heat"]:
			u.check(line.voice == "", "candidate remains silent " + key)
		elif not line.interrupted or not line.voice.is_empty():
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


class BelfryPilot extends "res://tests/induction/field_run.gd":
	## The operator can let a situational request finish by waiting to pull
	## the lever. To hear a fading signal, step out while covering the bank.
	var listen: bool
	var guard_bridge: bool
	var lever_at := -1.0
	var defence_at := -1.0

	func _maybe_interact(node: Node3D) -> void:
		if node == mission.lever and node.enabled:
			if lever_at < 0.0:
				lever_at = _game_t
			if _game_t - lever_at < (3.8 if listen else 1.45):
				if player.global_position.distance_to(node.global_position) < 3.0:
					intent.look = Vector2.ZERO
					intent.move = Vector2.ZERO
					_aim_at(node.call(&"aim_point"), 1.0 / Engine.physics_ticks_per_second, false)
				return
		super._maybe_interact(node)

	func _goal() -> Vector3:
		# Cover the south bank from the bridge until the radio goes quiet.
		# Targeting, threat response and weapon maintenance stay with the pilot.
		if (
				guard_bridge
				and mission.phase == &"clear"
				and mission.orders.transmission.current_key() != ""
		):
			return mission.bridge.global_position + Vector3(0, 0, -1.4)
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
