extends "res://tests/induction/field_phone.gd"
## Keep the real touch, finisher stage and FieldSound listeners active. Only
## a confirmed return to the player should punch the objective tab.

var _tab: Button
var _contact: AudioStreamPlayer
var _subject: Node3D
var _hits: int
var _confirmed: int
var _finished: int
var _releases: int
var _hit_frame: int = -1
var _release_frame: int = -1


func _run() -> void:
	await _enter_phone()
	mission.set_physics_process(false)
	mission.set_process(false)
	for foe: Node in get_nodes_in_group(&"enemy"):
		foe.queue_free()
	game.settings.can_save = false
	game.settings.set_volume(&"Master", 1.0)
	game.settings.set_volume(&"SFX", 1.0)
	game.settings.set_value(&"vibration", false)
	game.settings.set_value(&"camera_strength", 1.0)
	game.settings.set_value(&"flash_strength", 1.0)
	game.settings.set_value(&"impact_detail", true)
	_tab = game.get_node("HudLayer/QuestTab")
	_contact = level.get_node("FieldSound/Contact")
	var events: Node = root.get_node("CombatEvents")
	events.weapon_fired.connect(func(_id: StringName, _at: Transform3D) -> void: _shots += 1)
	events.execution_started.connect(func(_foe: Node3D) -> void: _executions += 1)
	events.hit_landed.connect(_landed)
	events.execution_finished.connect(func(_foe: Node3D) -> void: _finished += 1)
	level.get_node("FieldSound").accent.connect(_accent)
	await u.frames(5)
	u.check(_tab.is_visible_in_tree() and not _tab._quiet_register(), "normal field display")
	_press(&"fire")
	await u.frames(14)
	u.check(_shots == 1 and _hits == 0 and _releases == 0 and _tab._register_age < 0.0, "miss")
	await _trial(&"xeno")
	await u.frames(ceili((_tab.receipt_seconds + 0.3) * Engine.physics_ticks_per_second))
	u.check(_tab._register_age < 0.0 and _releases == 1, "receipt expires once")
	for key: StringName in [&"camera_strength", &"flash_strength"]:
		game.settings.set_value(key, 0.0)
		u.check(_tab._quiet_register(), "quiet when zero " + key)
		game.settings.set_value(key, 1.0)
	game.settings.set_value(&"impact_detail", false)
	game.settings.set_volume(&"SFX", 0.0)
	u.check(_tab._quiet_register(), "quiet with simple effects")
	await _trial(&"elite")
	# Focus loss interrupts a field cue even when the tab itself stays visible.
	game.hud.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	u.check(_tab.is_visible_in_tree() and _tab._register_age < 0.0, "immediate interruption")
	game.hud.notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	await u.frames(6)
	u.check(
			not paused and _tab._register_age < 0.0 and _releases == 1 and not _contact.playing,
			"no replay on resume"
	)
	await _trial(&"elite", true)
	await u.frames(4)
	u.finish("SHIFT_REGISTER_RESULT")


func _landed(info: RefCounted) -> void:
	if info.attacker != player:
		return
	_hits += 1
	if info.target == _subject and not info.is_melee:
		_first_offer()
	if info.target == _subject and info.is_melee and info.killed and info.tier == 4:
		_confirmed += 1
		_hit_frame = Engine.get_process_frames()


func _first_offer() -> void:
	# Wait for this draw's HUD update, without waiting for a second input tick.
	await create_timer(0.0, true, false, true).timeout
	var offered: bool = player.weapons.fire_execution_target() == _subject
	var labelled: bool = pad.button(&"fire")._field_status == &"execute"
	u.check(offered and game.hud.prompt_label.visible and labelled, "first prompt and face agree")


func _accent(cue: StringName, _pitch: float, _at: Vector3) -> void:
	if cue == &"release":
		_releases += 1
		_release_frame = Engine.get_process_frames()
		# Observe the voice synchronously. A later tick may already be past
		# the short sample, especially with the real-time Dummy audio clock.
		var audible: bool = game.settings.volume[&"SFX"] > 0.0
		u.data["contact_on" if audible else "contact_muted"] = _contact.playing
		u.check(
				_contact.playing == audible
				and (not audible or _contact.stream == level.get_node("FieldSound").release),
				"release follows SFX volume"
		)


func _trial(kind: StringName, abandon: bool = false) -> void:
	_shots = 0
	_hits = 0
	_executions = 0
	_confirmed = 0
	_finished = 0
	_releases = 0
	var label: String = "abandoned" if abandon else String(kind)
	var at: Vector3 = player.global_position + Vector3.FORWARD * 1.7
	_subject = mission._spawn_enemy(at, kind, &"test", false)
	if kind == &"elite":
		_subject.health = _subject.data.max_health * _subject.low_health_fraction + 20.0
	_face(_subject.aim_point() - Vector3.UP * 0.25)
	await u.frames(4)
	var fire: Vector2 = _point(&"fire")
	_tap(1, fire, true)
	await u.frames(12)
	u.check(
			pad._execute
			and pad.execution_needs_lift()
			and player.weapons.fire_execution_target() == _subject,
			label + " held offer"
	)
	u.check(
			_shots == 1
			and _hits == 1
			and _executions == 0
			and _releases == 0
			and _tab._register_age < 0.0,
			label + " one hit while held"
	)
	_tap(1, fire, false)
	await u.frames(2)
	_press(&"fire")
	await u.frames(3)
	u.check(player.locked and player.execution_target == _subject, label + " fresh press")
	_press(&"fire")
	if kind == &"elite" and not abandon:
		game.pause()
		await u.frames(6)
		u.check(game.is_paused() and player.locked and _releases == 0, "pause holds stage")
		game.resume()
	var contacts: int = 0
	var early: bool = false
	for frame: int in 360:
		if not player.locked:
			break
		early = early or _tab._register_age >= 0.0 or _releases > 0
		if is_instance_valid(player._execution_stage):
			contacts = player._execution_stage.contacts
			if abandon and contacts > 0:
				game.open_main_menu()
				break
		await process_frame
	u.check(_shots == 1 and _executions == 1 and not early, label + " no repeat or early cue")
	u.data[label] = {
		"contacts": contacts,
		"confirmed": _confirmed,
		"releases": _releases,
		"age": _tab._register_age,
	}
	if abandon:
		await u.frames(4)
		u.check(contacts == 1 and paused and not player.locked, "left after first stage contact")
		u.check(
				_confirmed == 0 and _finished == 0 and _releases == 0 and _tab._register_age < 0.0,
				"abandoned contact never registers"
		)
		return
	u.check(contacts == (2 if kind == &"elite" else 0), label + " stage contacts")
	u.check(
			_confirmed == 1 and _finished == 1 and _releases == 1 and _hit_frame == _release_frame,
			label + " one release on confirmation"
	)
	u.check(
			not player.locked
			and player.camera.current
			and _tab.is_visible_in_tree()
			and _tab._register_age >= 0.0,
			label + " receipt on return"
	)
