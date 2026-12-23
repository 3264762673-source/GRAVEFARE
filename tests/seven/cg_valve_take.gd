extends "res://tests/seven/mercer_surge.gd"
## Controlled local stations only. No host, entitlement or payment evidence.
## Count actual presentation draws from startup. Only game time drives the cue.
## Capture all frames via the movie writer, never wait for screenshots mid-cue.

const PROFILES: Array[String] = ["standard", "lowflash", "still", "low", "quiet"]
const VOICES: Array[String] = ["Detent", "Anvil", "Bleed", "Scale"]
const STAMPS: Array[float] = [0.0, 0.12, 0.31, 0.74]

var _profile: String
var _movie: bool
var _source_index: int = -1
var _monitor: bool
var _observations: Array[Dictionary] = []
var _states: Array[Dictionary] = []
var _issues: Array[String] = []
var _voices: Array[AudioStreamPlayer] = []
var _starts: Dictionary = {}
var _sounding: Array[bool] = []
var _controls: Dictionary = {}
var _finished: int
var _rounds: int
var _origin: Vector2
var _camera: Camera3D
var _frozen: float
var _first_x: float
var _peak_y: float
var _peak_x: float
var _max_spill: float
var _finished_at: int = -1
var _first_ticket: int = -1
var _stamp: int
var _pending: RefCounted
var _fx: Node


func _initialize() -> void:
	_profile = _arg("profile", "standard")
	_movie = OS.get_cmdline_user_args().has("movie")
	if OS.get_environment("CHECK_OUT").is_empty() or DisplayServer.get_name() == "headless":
		push_error("CG valve takes require an isolated CHECK_OUT and a renderer.")
		quit(1)
		return
	if not PROFILES.has(_profile) or _arg("order", "") not in ["high_low", "low_high"]:
		push_error("Choose a supported profile and an explicit wheel order.")
		quit(1)
		return
	RenderingServer.frame_post_draw.connect(_draw)
	super._initialize()


func _result_marker() -> String:
	return "CG_VALVE_TAKE_RESULT"


func _expect(test: bool, issue: String) -> void:
	if not test and not _issues.has(issue):
		_issues.append(issue)


func _profile_setup() -> void:
	# Pin the normal game setting to avoid unrelated adaptive changes in an
	# offline render. The low graphics setting uses its own render scale.
	var settings: Node = game.settings
	settings.set_value(&"quality", &"low" if _profile == "low" else &"high")
	settings.set_value(&"flash_strength", 0.25 if _profile == "lowflash" else 1.0)
	settings.set_value(&"camera_strength", 0.0 if _profile == "still" else 1.0)
	settings.set_value(&"vibration", _profile != "still")
	settings.set_value(&"impact_detail", true)
	settings.set_volume(&"Master", 0.0 if _profile == "quiet" else 1.0)
	_fx = get_first_node_in_group(&"effects_director")
	_controls = {
		"profile": _profile,
		"quality": game.graphics.tier,
		"render_scale": root.scaling_3d_scale,
		"fx_budget": _fx.budget_scale,
		"camera": settings.camera_strength,
		"vibration": settings.vibration,
		"flash": settings.flash_strength,
		"master_muted": AudioServer.is_bus_mute(AudioServer.get_bus_index(&"Master")),
		"size": [root.size.x, root.size.y],
		"driver": AudioServer.get_driver_name(),
	}
	u.check(_controls.master_muted == (_profile == "quiet"), "master bus follows setting")
	u.check(
			_controls.quality == settings.quality and _fx.quality_level == settings.quality,
			"shared graphics tier"
	)
	u.check(_profile != "low" or _controls.render_scale <= 0.75, "low tier scale disclosed")
	u.check(_profile != "still" or not settings.vibration, "vibration disabled")


func _on_shot(_id: StringName, _muzzle: Transform3D) -> void:
	if mission.gate_held:
		_rounds += 1


func _on_end() -> void:
	_finished += 1
	_finished_at = Engine.get_process_frames()
	_expect(_pending.calls.is_empty(), "policy started before release return")
	_expect(_camera_offset().length() < 0.00001, "camera did not restore before ticket")
	for node: AudioStreamPlayer in _voices:
		_expect(not node.playing, "sound still active at return " + node.name)


func _camera_offset() -> Vector2:
	return Vector2(_camera.h_offset, _camera.v_offset) - _origin


func _held() -> bool:
	return (
			mission.gate_held
			and paused
			and mission.core_state == &"hot"
			and not mission.core_door.is_open()
			and not mission.fired.has(&"core_wave")
			and not orders.active
			and orders.index == (21 if order[0] == &"high" else 22)
			and game.desktop_input.blocked
			and not intent.fire
			and not intent.fire_pressed
			and is_equal_approx(mission.stats.time, _frozen)
	)


func _state(tag: String) -> void:
	_mark(tag)
	_states.append(
			{
				"event": tag,
				"draw": _source_index,
				"process": Engine.get_process_frames(),
				"clock_s": mission.stats.time,
				"cue_s": _blast.jets.elapsed,
				"paused": paused,
				"blocked": game.desktop_input.blocked,
				"fire": intent.fire,
				"rounds": _rounds,
				"radio": orders.index,
				"wave": mission.fired.has(&"core_wave"),
				"core": mission.core_state,
				"door_open": mission.core_door.is_open(),
				"waiting": game.ticket.waiting,
				"modal": game.ticket.visible,
				"fixture_requests": _pending.calls.size(),
				"subscriptions": _pending.dialogs,
				"strike_count": _impact_count,
				"release_count": _finished,
				"shut_order": mission.shut_order.duplicate(),
				"bookmark": game.settings.furnace_first,
			}
	)


func _sample_audio(t: float) -> int:
	var mask: int = 0
	for i: int in _voices.size():
		var active: bool = _voices[i].playing
		if active:
			mask |= 1 << i
			if not _sounding[i]:
				_starts[VOICES[i]].append(t)
		_sounding[i] = active
	return mask


func _draw() -> void:
	_source_index += 1
	if not _monitor or not mission.gate_held:
		return
	if game.ticket.visible:
		if _first_ticket < 0:
			_first_ticket = _source_index
		return
	var jets: Node = _blast.jets
	if not jets.visible:
		return
	var t: float = jets.elapsed
	var offset: Vector2 = _camera_offset()
	var spill: Light3D = jets.get_node("Bounce")
	var vapour: MultiMeshInstance3D = jets.get_node("Wake")
	var chips: MultiMeshInstance3D = jets.get_node("Scale")
	var shader: ShaderMaterial = vapour.material_override
	var gain: float = shader.get_shader_parameter(&"strength")
	_expect(_held(), "simulation advanced during pressure")
	_expect(_pending.calls.is_empty() and not game.gameplay_hud_visible(), "early request or HUD")
	_expect(root.get_camera_3d() == _camera, "camera replaced")
	_expect(vapour.is_visible_in_tree(), "wake disappeared early")
	_expect(is_equal_approx(gain, _controls.flash), "flash gain not applied")
	if _first_x == 0.0 and absf(offset.x) > 0.000001:
		_first_x = offset.x
	_peak_x = maxf(absf(offset.x), _peak_x)
	_peak_y = maxf(absf(offset.y), _peak_y)
	_max_spill = maxf(spill.light_energy, _max_spill)
	_observations.append(
			{
				"draw": _source_index,
				"process": Engine.get_process_frames(),
				"t": t,
				"h": offset.x,
				"v": offset.y,
				"flash": gain,
				"light": spill.light_energy,
				"mist": vapour.multimesh.instance_count,
				"chips": chips.multimesh.instance_count,
				"audio_mask": _sample_audio(t),
				"strikes": _impact_count,
			}
	)
	if _stamp < STAMPS.size() and t >= STAMPS[_stamp]:
		if not _movie or _stamp == 0:
			var path: String = u.out_dir.path_join("cue_%d_%06d.png" % [_stamp, _source_index])
			_expect(root.get_texture().get_image().save_png(path) == OK, "saving cue draw failed")
		_stamp += 1


func _review_release() -> void:
	u.check(_finished == 1 and _impact_count == 1, "single stop before entry")
	u.check(_strike_time >= 0.119 and _strike_time < 0.16, "impact after 120 ms")
	u.check(
			is_equal_approx(_blast.jets.elapsed, 1.36) and not _blast.jets.visible,
			"release finished"
	)
	u.check(_stamp == STAMPS.size() and not _observations.is_empty(), "all phases sampled")
	if _observations.is_empty():
		return
	var a: Dictionary = _observations.front()
	var b: Dictionary = _observations.back()
	var count: int = _observations.size()
	u.check(
			b.draw + 1 == _first_ticket and _first_ticket - a.draw == count,
			"consecutive pre-ticket draws"
	)
	u.check(a.t < 0.05 and b.t > 1.28 and b.t < 1.36, "visible cue boundaries")
	u.check(
			_finished_at <= _request_frame and _finished_at > _markers.impact,
			"release before access"
	)
	u.check(
			_controls.flash * 0.75 < _max_spill and _max_spill <= 1.46 * _controls.flash,
			"bounce follows flash"
	)
	if _profile == "low":
		u.check(
				a.mist < _blast.jets.vapour_count and a.chips < _blast.jets.filing_count,
				"reduced actual batches"
		)
	else:
		u.check(
				a.mist == _blast.jets.vapour_count and a.chips == _blast.jets.filing_count,
				"full batches"
		)
	if _profile == "still":
		u.check(_peak_x <= 0.000001 and _peak_y <= 0.000001, "no impulse offset")
	else:
		u.check(
				_first_x * (-1 if order[1] == &"high" else 1) > 0.000001,
				"wheel-specific horizontal sign"
		)
		u.check(_peak_y > 0.002 and _peak_y <= 0.023, "vertical kick observed")
	u.check(_camera_offset().length() < 0.00001, "restored at access")
	for voice: String in VOICES:
		u.check(_starts[voice].size() == 1, "one observed start " + voice)
	if _movie:
		u.check(
				count >= 81 and count <= 82 and b.draw >= a.draw + 80,
				"41 real samples at stride two"
		)
	u.data["first_cue_draw"] = a.draw
	u.data["last_cue_draw"] = b.draw
	u.data["cue_draws"] = count
	u.data["first_ticket_draw"] = _first_ticket
	u.data["camera_first_x_m"] = _first_x
	u.data["camera_peak_x_m"] = _peak_x
	u.data["camera_vertical_peak_m"] = _peak_y
	u.data["spill_peak"] = _max_spill
	u.data["mist"] = a.mist
	u.data["chips"] = a.chips
	u.data["voice_starts_s"] = _starts


func _press(control: Button) -> void:
	for down: bool in [true, false]:
		var tap := InputEventScreenTouch.new()
		tap.index = 0
		tap.pressed = down
		tap.position = control.get_global_rect().get_center()
		root.push_input(tap, true)


func _fire(down: bool) -> void:
	var event := InputEventAction.new()
	event.action = &"fire"
	event.pressed = down
	root.push_input(event, true)


func _exercise_ticket() -> void:
	await u.frames(8)
	_state("waiting")
	u.check(_held() and game.ticket.waiting and _pending.calls.size() == 1, "one pending check")
	u.check(game.ticket.proceed.disabled and game.ticket.leave.disabled, "locked during wait")
	await u.screenshot("waiting")
	_fire(true)
	_press(game.ticket.proceed)
	_press(game.ticket.proceed)
	await u.frames(4)
	_fire(false)
	u.check(
			_held() and _pending.calls.size() == 1 and _pending.dialogs == 0,
			"pending input has no effect"
	)
	_pending.answered.emit(false)
	await process_frame
	u.check(
			_held() and not game.ticket.waiting and game.ticket.proceed.disabled,
			"guard after denial"
	)
	_press(game.ticket.proceed)
	await u.frames(22)
	_state("denied")
	u.check(
			_held() and _pending.calls.size() == 1 and game.ticket.plus.visible,
			"denied stays held"
	)
	u.check(not game.ticket.proceed.disabled and _pending.dialogs == 0, "no automatic purchase")
	await u.screenshot("denied")
	_press(game.ticket.proceed)
	await u.frames(5)
	_state("retry")
	u.check(_held() and game.ticket.waiting and _pending.calls.size() == 2, "explicit retry only")
	_pending.answered.emit(true)
	await u.frames(5)
	_state("resume")
	u.check(
			not paused and not mission.gate_held and not game.ticket.visible,
			"local answer returns controls"
	)
	u.check(
			not game.desktop_input.blocked and not intent.fire and _rounds == 0,
			"no shots or held fire"
	)
	u.check(
			mission.core_state == &"cooling" and mission.fired.has(&"core_wave"),
			"local resume starts cooling and wave"
	)
	u.check(
			orders.index == 23 and not orders.active and game.gameplay_hud_visible(),
			"live radio after resume"
	)
	u.check(not mission.core_door.is_open(), "mechanical door still closed at resume")
	u.check(
			_impact_count == 1 and _finished == 1 and _pending.dialogs == 0,
			"no replay or purchase"
	)
	await u.screenshot("fixture_resume")


func _journey() -> void:
	_pending = game.ticket.policy
	_pending.approved = false
	_pending.plus_enabled = true
	_pending.pending = true
	player.invulnerable = true
	_blast = level.get_node("PressureRelease")
	_blast.strike.connect(_impact)
	_blast.finished.connect(_on_end)
	for voice: String in VOICES:
		_voices.append(_blast.get_node(voice))
		_starts[voice] = []
		_sounding.append(false)
	_profile_setup()
	await _skip_cut(20)
	game.touch.force_visible = true
	await u.frames(35)
	await _turn(order[0], false)
	await _check_first_call(21 if order[0] == &"high" else 22)
	u.check(_pending.calls.is_empty() and _impact_count == 0, "no charge on first valve")
	await _cross()
	await _at_valve(order[1])
	await u.frames(12)
	root.get_node("CombatEvents").weapon_fired.connect(_on_shot)
	_camera = root.get_camera_3d()
	_origin = Vector2(_camera.h_offset, _camera.v_offset)
	_state("hands")
	_monitor = true
	intent.interact = true
	for n: int in 490:
		await process_frame
		if mission.gate_held:
			break
	_frozen = mission.stats.time
	_state("lock")
	u.check(
			_held() and mission.shut_order == order and game.settings.furnace_first == order[0],
			"both valves recorded"
	)
	for frame: int in 180:
		await process_frame
		if game.ticket.visible:
			_request_frame = Engine.get_process_frames()
			break
	_monitor = false
	_state("gate")
	_review_release()
	if _request_frame > 0:
		await _exercise_ticket()
	else:
		u.check(false, "missing ticket")
	RenderingServer.frame_post_draw.disconnect(_draw)
	var trace: FileAccess = FileAccess.open(u.out_dir.path_join("trace.json"), FileAccess.WRITE)
	u.check(trace != null, "draw trace writable")
	if trace != null:
		trace.store_string(
				JSON.stringify(
						{
							"scope": "controlled local station, scripted answers, no entitlement evidence",
							"profile": _controls,
							"audio_mask_order": VOICES,
							"draws": _observations,
							"states": _states,
							"issues": _issues,
						},
						"  "
				)
		)
		trace.close()
	for issue: String in _issues:
		u.check(false, issue)
	u.data["controls"] = _controls
	u.data["order"] = order
	u.data["markers"] = _markers
	u.data["impact_seconds"] = _strike_time
	u.data["admissions"] = _pending.calls.size()
	u.data["fixture_only"] = true
