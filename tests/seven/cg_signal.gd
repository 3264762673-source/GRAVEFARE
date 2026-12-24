extends "res://tests/seven/cg_free_route.gd"
## The stock route drives play. Auxiliary views share its World3D and never
## become the player's camera. Use one fresh check HOME per run.
## -- --language=en --v2-seed=54 station_seed=5401 seed=5402 post=bridge shots=on
## Additional labels: flash=off, restore=on, mix=on, restart=on.

const Contact = preload("res://tests/seven/cg_bell_contact.gd")
const WAVE := "res://effects/cg_belfry/first_strike.wav"

var _fx: Node3D
var _glass: ShaderMaterial
var _puddle: ShaderMaterial
var _contact := Contact.new()
var _spatial: AudioStreamPlayer3D
var _captured: Dictionary = {}
var _angles: Array[Dictionary] = []
var _views: Dictionary = {}
var _release_frame: int = -1
var _touching := false
var _sound_edges: int = 0
var _playing := false
var _strikes: int = 0
var _bridge_resume := false
var _resumed := false
var _quiet := false
var _lit_early: int = 0
var _warm_peak := 0.0
var _guide_seen := false
var _return_seen := false
var _leak := false
var _next_level := false
var _longest_angle := 0.0
var _largest_error := 0.0
var _frames_observed: int = 0
var _sfx_peak := -200.0
var _mixed: AudioEffectCapture
var _old_id: int = 0


func _station() -> bool:
	var won: bool = await super._station()
	if not won or _arg("restart", "off") != "on":
		return won
	var former: int = _old_id
	var lamp: ShaderMaterial = _glass
	game.restart_level()
	await u.frames(6)
	u.check(not is_instance_id_valid(former) and _old_id != former, "restart replaces effect")
	u.check(_glass != lamp and lamp.get_shader_parameter(&"clearance"), "instance isolation")
	u.check(not _green() and not _fx.is_processing(), "restart red and stationary")
	u.check(_spatial.stream == null and not _spatial.playing, "silent new game")
	u.check(_sound_edges == 1 and _strikes == 1, "no replay on restart")
	u.check(_bridge_resume and _resumed, "both real checkpoints restored")
	_still("restart")
	_detach("restart")
	print("CG_SIGNAL_RESULT restart=1 strikes=", _strikes, " failures=", u.failures.size())
	return false


func _watch_level(loaded: Node) -> void:
	super._watch_level(loaded)
	if _stage != "belfry":
		_next_level = loaded.get_node_or_null("Departure") == null
		return
	_fx = loaded.get_node("Departure")
	_old_id = _fx.get_instance_id()
	_glass = _fx.get_node("Signal").material_override
	_puddle = _fx.get_node("Wash").material_override
	_spatial = mission.bell.get_node("Toll")
	_contact.bind(mission.bell)
	_quiet = _arg("flash", "on") == "off"
	if _quiet:
		game.settings.set_value(&"flash_strength", 0.0)
		game.settings.set_value(&"quality", &"low")
	u.data["beacon"] = _captured
	u.data["swing"] = _angles
	u.check(not _green() and not _fx.is_processing(), "steady stop aspect on load")
	u.check(_contact.gap() > 1.40, "clapper clear at rest")
	u.check(_fx.find_children("*", "Light3D", true, false).is_empty(), "no positional lights")
	u.check(_fx.find_children("*", "CollisionObject3D", true, false).is_empty(), "no obstructions")
	u.check(_glass.resource_local_to_scene and _puddle.resource_local_to_scene, "local materials")
	var top: Node3D = loaded.get_node("Generated/Navigation/Props/Rims/AbutmentSouth_318/Mesh")
	var post: AABB = top.global_transform * top.get_aabb()
	var foot: Vector3 = _fx.get_node("Signal").global_position
	u.check(
			absf(foot.y - post.end.y) < 0.001
			and Vector2(
					foot.x,
					foot.z
			).distance_to(Vector2(post.get_center().x, post.get_center().z))
			< 0.001,
			"post carries lamp"
	)
	if _screens and not _quiet:
		_aux("lens", Vector3(29.5, 2.42, 23.6), Vector3(31.8, 2.44, 27.2), 38)
		_aux("swing", Vector3(27.7, 2.74, 9.4), Vector3(30, 5.76, 8.45), 57)
		_aux("deck", Vector3(30, 1.52, 22.6), Vector3(30.42, 0, 25.4), 41)
		process_frame.connect(_request_aux)


func _aux(id: String, at: Vector3, target: Vector3, fov: float) -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(640, 360)
	viewport.world_3d = root.world_3d
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	root.add_child(viewport)
	var camera := Camera3D.new()
	camera.fov = fov
	viewport.add_child(camera)
	camera.look_at_from_position(at, target)
	camera.current = true
	_views[id] = viewport


func _request_aux() -> void:
	if not _observing or _stage != "belfry":
		return
	if (
			(mission.phase == &"hold" and mission.relay_progress > 0.98)
			or (mission.bell_rung and _fx.is_processing())
	):
		for view: SubViewport in _views.values():
			view.render_target_update_mode = SubViewport.UPDATE_ONCE


func _green() -> bool:
	return _glass.get_shader_parameter(&"clearance")


func _observe_bell() -> void:
	super._observe_bell()
	u.check(
			not _green() and not _spatial.playing and _spatial.stream == null,
			"tolled starts silently before new phase"
	)
	if _screens:
		_save_frame("before", root)
	if _arg("mix", "off") == "on":
		_mixed = AudioEffectCapture.new()
		_mixed.buffer_length = 12.0
		AudioServer.add_bus_effect(0, _mixed)


func _save_frame(label: String, view: Viewport) -> void:
	var picture: Image = view.get_texture().get_image()
	u.check(picture.save_png(u.out_dir.path_join(label + ".png")) == OK, "save " + label)


func _still(label: String, auxiliary: bool = false) -> void:
	if _captured.has(label):
		return
	var cam: Camera3D = root.get_camera_3d()
	var pos: Vector3 = (
			_fx.get_node("Signal").global_position
			+ Vector3.UP * (1.22 if _green() else 1.63)
	)
	var pixel: Vector2 = cam.unproject_position(pos)
	var wet: Vector2 = _puddle.get_shader_parameter(&"passage")
	_captured[label] = {
		"draw": _draw_index,
		"process": Engine.get_process_frames(),
		"camera": str(cam.global_position),
		"logical_pixel": [pixel.x, pixel.y],
		"frame_pixel": [
			pixel.x * root.size.x / root.get_visible_rect().size.x,
			pixel.y * root.size.y / root.get_visible_rect().size.y,
		],
		"visible": cam.is_position_in_frustum(pos),
		"cue": _cue,
		"green": _green(),
		"bridge": mission.bridge.is_open(),
		"age": wet.x,
		"gain": wet.y,
		"tier": _fx._quality.quality_level if _fx._quality else "unset",
		"flash": game.settings.flash_strength,
		"player_camera": cam == player.camera,
		"controls": not player.locked and not game.desktop_input.blocked,
		"angle": _contact.angle(),
		"casting": mission.bell.swing_angle(),
		"gap": _contact.gap(),
		"voice": _channel.stream.resource_path if _channel.stream else "",
		"toll": _spatial.stream.resource_path if _spatial.stream else "",
		"playing": _spatial.playing,
		"objects": Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME),
		"draws": Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
	}
	if _screens:
		_save_frame(label, root)
		if auxiliary:
			for id: String in _views:
				_save_frame(label + "_" + id, _views[id])


func _observe() -> void:
	super._observe()
	if not _observing or _stage != "belfry" or not _live:
		return
	_frames_observed += 1
	var wet: Vector2 = _puddle.get_shader_parameter(&"passage")
	if _green() != mission.bell_rung or _green() != _puddle.get_shader_parameter(&"clearance"):
		_leak = true
	if not mission.bell_rung:
		if _green() or _spatial.playing or not wet.is_zero_approx():
			_lit_early += 1
		if _cue == "winch" and _current_line.has("visible"):
			_guide_seen = mission.lever.used and not mission.bridge.is_open()
			_still("winch_red")
		if (
				mission.phase == &"relay"
				and player.global_position.z > 26
				and player.global_position.z < 32
		):
			if player.global_position.x > 26.5 and player.global_position.z > 29:
				var point: Vector3 = _fx.get_node("Signal").global_position + 1.63 * Vector3.UP
				if player.camera.is_position_in_frustum(point):
					_return_seen = true
					_still("approach_red")
			if not _bridge_resume and _arg("restore", "off") == "on":
				_bridge_resume = true
				_check_bridge.call_deferred()
		if mission.phase == &"hold" and mission.relay_progress > 0.995:
			_still("held_red", true)
		return
	if _release_frame < 0:
		_release_frame = Engine.get_process_frames()
		u.check(
				mission.relay_progress == 1.0 and mission.bridge.is_open() and _green(),
				"cleared with relay"
		)
		_still("green", true)
	var angle: float = _contact.angle()
	_longest_angle = maxf(_longest_angle, absf(angle))
	_largest_error = maxf(_largest_error, _contact.pin_error())
	_warm_peak = maxf(_warm_peak, wet.y)
	if _spatial.playing and not _playing:
		_sound_edges += 1
	_playing = _spatial.playing
	if _spatial.playing:
		var bus: int = AudioServer.get_bus_index("SFX")
		_sfx_peak = maxf(_sfx_peak, AudioServer.get_bus_peak_volume_left_db(bus, 0))
	if wet.x > 0.0:
		_angles.append(
				{
					"age": wet.x,
					"clapper": angle,
					"shell": mission.bell.swing_angle(),
					"player": _spatial.playing,
					"gain": wet.y,
				}
		)
		if wet.x >= 0.26:
			_still("lead", true)
		if absf(angle) > 26.57 and not _touching:
			_strikes += 1
			_still("contact", true)
			if not _resumed and _arg("restore", "off") == "on":
				_resumed = true
				_check_relay.call_deferred()
			u.check(absf(_contact.gap()) < 0.000002, "actual sphere-shell contact")
			u.check(
					_spatial.playing
					and _spatial.stream.resource_path == WAVE
					and _spatial.bus == &"SFX",
					"one spatial WAV at contact"
			)
		_touching = absf(angle) > 26.57
		if wet.x >= 0.46:
			_still("recoil", true)
		if wet.x >= 1.27:
			_still("cross", true)
		if wet.x >= 2.8:
			_still("tail", true)
	else:
		if _strikes > 0:
			_still("settled")
	if _cue == "count":
		_still("gone")


func _detach(tag: String) -> void:
	if _stage == "belfry":
		if process_frame.is_connected(_request_aux):
			process_frame.disconnect(_request_aux)
		for view: SubViewport in _views.values():
			view.queue_free()
		_views.clear()
		if _mixed:
			_write_mix()
		u.check(
				_green() == (tag == "report") and not _fx.is_processing() and not _spatial.playing,
				"steady indication and silent at " + tag
		)
	super._detach(tag)


func _write_mix() -> void:
	var frames: int = _mixed.get_frames_available()
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = int(AudioServer.get_mix_rate())
	stream.stereo = true
	var pcm := PackedInt32Array()
	pcm.resize(frames)
	var index: int = 0
	var peak := 0.0
	for sample: Vector2 in _mixed.get_buffer(frames):
		peak = maxf(peak, maxf(absf(sample.x), absf(sample.y)))
		var left: int = roundi(clampf(sample.x, -1.0, 1.0) * 32767.0)
		var right: int = roundi(clampf(sample.y, -1.0, 1.0) * 32767.0)
		pcm[index] = (left & 65535) | (right << 16)
		index += 1
	stream.data = pcm.to_byte_array()
	u.data["mix_frames"] = frames
	u.data["master_peak_db"] = linear_to_db(peak)
	u.check(peak > 0.001 and peak < 1.0, "audible Master buffer within full scale")
	u.check(
			frames > 0 and stream.save_to_wav(u.out_dir.path_join("live.wav")) == OK,
			"Master capture"
	)
	AudioServer.remove_bus_effect(0, AudioServer.get_bus_effect_count(0) - 1)


func _audit() -> void:
	super._audit()
	u.check(not _leak and _lit_early == 0, "no false greens or premature cue")
	u.check(_guide_seen and _return_seen, "B04 and return to bridge observed")
	u.check(_sound_edges == 1, "one playback onset")
	u.check(_captured.has("contact") and _captured.contact.age >= 0.299, "strike follows swing")
	u.check(_strikes == 1 and _longest_angle < 26.581, "single contact without penetration")
	u.check(_largest_error < 0.00001, "fixed hinge")
	u.check(_captured.has("gone") and _captured.has("settled"), "B08 tail ends")
	u.check(_next_level and not is_instance_id_valid(_old_id), "level cleanup on Mercer")
	u.check(_warm_peak == 0.0 if _quiet else _warm_peak > 0.01, "quality and flash policy")
	(
			u.data["summary"]
	) = {
		"samples": _frames_observed,
		"contacts": _strikes,
		"sound_onsets": _sound_edges,
		"max_deg": _longest_angle,
		"pin_error": _largest_error,
		"passage": _warm_peak,
		"SFX_dB": _sfx_peak,
	}
	print(
			"CG_SIGNAL_RESULT contacts=",
			_strikes,
			" samples=",
			_frames_observed,
			" failures=",
			u.failures.size()
	)


func _check_bridge() -> void:
	u.check(game.last_checkpoint == &"bridge", "bridge really saved")
	game.continue_from_checkpoint()
	u.check(
			mission.phase == &"relay" and not _green() and not _spatial.playing,
			"bridge returns red"
	)
	player.set_input_owner(&"script")
	_still("bridge_respawn")


func _check_relay() -> void:
	u.check(game.last_checkpoint == &"relay", "relay really saved")
	var held: float = _contact.angle()
	paused = true
	await u.frames(4)
	u.check(
			is_equal_approx(_contact.angle(), held) and _spatial.stream_paused,
			"pause holds strike"
	)
	paused = false
	await u.frames(3)
	u.check(_contact.angle() > held and not _spatial.stream_paused, "resume reaches recoil")
	_fx.hide()
	_fx.show()
	u.check(
			_green() and not _fx.is_processing() and not _spatial.playing,
			"visibility recovers steady green"
	)
	game.continue_from_checkpoint()
	var wet: Vector2 = _puddle.get_shader_parameter(&"passage")
	u.check(
			_green() and mission.phase == &"bell" and wet == Vector2.ZERO,
			"relay returns green without wash"
	)
	u.check(
			not _spatial.playing and _spatial.stream == null and is_zero_approx(_contact.angle()),
			"no repeat on resume"
	)
	player.set_input_owner(&"script")
	_still("relay_respawn")
