extends "res://tests/induction/field_phone.gd"
## Two fingers release a charge and open the objective log in one input batch.
## Then follow a quiet automatic refill with vibration disabled halfway through.
## Use --fixed-fps 60 on desktop to inspect the haptic request before dispatch.

var _sent: int
var _scanned: int
var _pulses: Array[int] = []
var _filled: int


func _run() -> void:
	await _enter_phone()
	mission.set_physics_process(false)
	mission.set_process(false)
	for enemy: Node in get_nodes_in_group(&"enemy"):
		enemy.queue_free()
	player.invulnerable = true
	game.settings.can_save = false
	game.settings.set_volume(&"Master", 1.0)
	game.settings.set_volume(&"Voice", 0.0)
	game.settings.set_volume(&"SFX", 1.0)
	game.settings.set_value(&"vibration", true)
	game.settings.set_value(&"impact_detail", true)
	game.settings.set_value(&"camera_strength", 0.0)
	game.settings.set_value(&"flash_strength", 0.0)
	await u.frames(5)
	await _log_on_release()
	await _quiet_refill()
	game.open_main_menu()
	await u.frames(4)
	u.finish("QUIET_HANDOFF_RESULT")


func _log_on_release() -> void:
	var cast: Node = game.get_node("RelayCast")
	var sound: Node = cast.get_node("ImpactSound")
	var tab: Button = game.get_node("HudLayer/QuestTab")
	var logbook: Control = game.pause_menu._pause.root.get_node("QuestLog/Sheet")
	var resume_button: Button = game.pause_menu._pause.body.get_child(1)
	cast.released.connect(func(_at: Vector3) -> void: _sent += 1)
	cast.scanned.connect(func(_at: Vector3, _hits: Array[Node3D]) -> void: _scanned += 1)
	_face(player.global_position - player.global_basis.z * 4.2)
	var charge: Vector2 = _point(&"throw")
	var deadline: int = pad._next_pulse
	_tap(1, charge, true)
	await u.frames(12)
	var page: Vector2 = tab.get_global_rect().get_center()
	_tap(0, page, true)
	u.check(not paused and cast.hand.holding, "second finger leaves preview intact")
	_tap(1, charge, false)
	var left: float = cast.cooldown
	u.check(_sent == 1 and cast.lamp.airborne and left > 0, "one committed release")
	u.check(
			sound.launch.playing and pad._pulse_priority == 1,
			"voice off retains release and touch"
	)
	u.data["release"] = [sound.launch.playing, pad._pulse_priority, deadline]
	_tap(0, page, false)
	await u.frames(4)
	u.check(
			paused and logbook.is_visible_in_tree() and sound.launch.stream_paused,
			"log holds launch"
	)
	u.check(cast.cooldown == left and _scanned == 0, "log holds the charge clock")
	u.check(pad._pulse_priority == -1 and pad._next_pulse == deadline, "no late release pulse")
	game.settings.set_volume(&"SFX", 0.0)
	game.settings.set_volume(&"SFX", 1.0)
	var back: Vector2 = resume_button.get_global_rect().get_center()
	_tap(0, back, true)
	_tap(0, back, false)
	await u.frames(3)
	u.check(not paused and pad.visible and not logbook.is_visible_in_tree(), "resume from the log")
	if paused:
		game.resume()
	u.check(not sound.launch.playing and not sound.launch.stream_paused, "old launch retired")
	u.data["resume"] = [sound.launch.playing, sound.launch.stream_paused, pad._next_pulse]
	u.check(AudioServer.is_bus_mute(AudioServer.get_bus_index(&"Voice")), "voice remains muted")
	for tick: int in 180:
		if _scanned > 0:
			break
		await physics_frame
	u.check(_sent == 1 and _scanned == 1 and sound.answer.playing, "one fresh scan after unmute")
	u.check(not pad._pulse_enabled() and pad._next_pulse == deadline, "resume cannot arm a scan")
	var face: Button = pad.button(&"throw")
	u.check(
			face.disabled and face.cooldown_ratio > 0 and face.cooldown_ratio < 1,
			"charge shown once"
	)


func _quiet_refill() -> void:
	game.settings.set_volume(&"SFX", 0.0)
	game.settings.set_value(&"impact_detail", false)
	u.check(AudioServer.is_bus_mute(AudioServer.get_bus_index(&"SFX")), "quiet effects bus")
	var events: Node = root.get_node("CombatEvents")
	events.weapon_fired.connect(_report)
	events.reload_finished.connect(func(_id: StringName) -> void: _filled += 1)
	var kit: Node = player.weapons
	var ring: Control = game.hud.reload_ring
	var face: Button = pad.button(&"reload")
	kit.magazine[kit.current.id] = 1
	kit.reserve[kit.current.caliber] = 48
	var primary: Vector2 = _point(&"fire")
	var start: int = pad._next_pulse
	var first: int = -1
	var samples: int = 0
	var reduced: bool = true
	var drift: float = 0.0
	var visible_pair: bool = true
	_tap(1, primary, true)
	for tick: int in 240:
		await physics_frame
		if _pulses.size() >= 2:
			break
		if not kit.reloading:
			continue
		var fraction: float = 1.0 - kit.reload_left / kit._reload_total
		if fraction < 0.1 or fraction > 0.9:
			continue
		samples += 1
		reduced = reduced and is_zero_approx(ring._motion_strength)
		visible_pair = visible_pair and ring.is_visible_in_tree() and ring.is_active()
		(
				visible_pair
		) = visible_pair and face.is_visible_in_tree() and face._field_status == &"loading"
		(
				drift
		) = maxf(drift, maxf(absf(fraction - ring.progress()), absf(fraction - face._field_fill)))
		if first < 0 and fraction >= 0.5:
			first = pad._next_pulse
			game.settings.set_value(&"vibration", false)
	_tap(1, primary, false)
	await u.frames(4)
	u.check(samples > 12 and visible_pair and drift < 0.05, "both quiet displays follow the refill")
	u.check(reduced and first >= 0, "zero motion throughout the vibration change")
	u.check(
			_pulses == [2, -1] and first > start and pad._next_pulse == first,
			"one opted-in pulse only"
	)
	u.check(
			_filled == 1 and kit.rounds() + kit.reserve_for(kit.current.caliber) == 47,
			"two reports"
	)
	u.check(
			not ring.visible and face._field_status != &"loading" and not intent.fire,
			"clean return"
	)
	u.data["quiet"] = { "samples": samples, "drift": drift, "pulses": _pulses, "scans": _scanned }
	print("QUIET_HANDOFF ", JSON.stringify(u.data))


func _report(_id: StringName, _at: Transform3D) -> void:
	_pulses.append(pad._pulse_priority)
