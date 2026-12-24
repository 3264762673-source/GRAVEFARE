extends "res://tests/induction/field_actions.gd"
## Test gaps between the last-round trigger, a finisher and the first
## playable frame. Drive real touch events against actual level geometry.

var _weapons: Node
var _optic: CanvasLayer
var _overlaps: int = 0
var _finishes: int = 0
var _refills: int = 0
var _dry: int = 0


func _run() -> void:
	u = Util.new(self)
	var tag: String = _arg("tag", "edges").validate_filename()
	if u.out_dir.is_empty():
		u.out_dir = ProjectSettings.globalize_path("res://tmp/dusk/edges").path_join(tag)
	DirAccess.make_dir_recursive_absolute(u.out_dir)
	await u.enter_main(false)
	game = u.game_root()
	game.settings.can_save = false
	game.settings.set_value(&"aim_toggle", false)
	menus = game.menus
	if DisplayServer.get_name() == "headless":
		game.open_main_menu()
	else:
		for frame in 900:
			if not game.boot_loading():
				break
			await process_frame
	root.size = Vector2i(844, 390)
	pad = game.touch
	pad.force_visible = true
	pad.easy_fire = false
	game.start_induction()
	level = game.level
	mission = level.get_node("Mission")
	player = game.player
	intent = player.intent
	film = level.get_node("Orders")
	_optic = film.get_node("HudLayer/FieldOptic")
	_weapons = player.weapons
	var events: Node = root.get_node("CombatEvents")
	events.weapon_fired.connect(func(_id: StringName, _at: Transform3D) -> void: _shots += 1)
	events.dry_fire.connect(func(_id: StringName) -> void: _dry += 1)
	events.reload_started.connect(_on_reload_start)
	events.reload_finished.connect(func(_id: StringName) -> void: _refills += 1)
	events.execution_started.connect(func(_enemy: Node3D) -> void: _executions += 1)
	events.execution_finished.connect(func(_enemy: Node3D) -> void: _finishes += 1)
	await _portrait_skip()
	await _cancel_before_tick()
	await _switch_at_expiry()
	await _last_round(2, 48)
	await _last_round(7, 48)
	await _last_round(18, 48)
	await _last_round(18, 0)
	await _cover()
	await _old_lift(2)
	await _old_lift(1)
	await _scope_return()
	await _checkpoint()
	game.open_main_menu()
	await u.frames(5)
	u.data["reload_starts_inside_finishers"] = _overlaps
	u.data["finishers"] = _finishes
	u.data["reload_finishes"] = _refills
	if AudioServer.get_driver_name() == "Dummy":
		game.queue_free()
		await preload("res://tests/induction/film_audio.gd").release_mix(self)
	u.finish("FIELD_EDGES_DUSK_RESULT")


func _on_reload_start(id: StringName, _empty: bool) -> void:
	_reloads.append(id)
	if player.locked:
		_overlaps += 1


func _portrait_skip() -> void:
	for i in 60:
		await process_frame
		if not film.preparing and film.elapsed > 0.22:
			break
	var landscape: Vector2i = root.size
	var skip: Control = film.get_node("HudLayer/Film/Skip")
	var radio: Control = film.get_node("HudLayer/Film/Radio")
	var line_time: float = film.elapsed
	root.size = Vector2i(390, 844)
	# A resize and a touch may be delivered before the next process tick.
	u.check(pad.is_portrait() and not film._rotation_hold, "portrait before the curtain")
	var next_at: Vector2 = radio.get_global_rect().get_center()
	_tap(0, next_at, true)
	_tap(0, next_at, false)
	u.check(film.active and film.elapsed == line_time, "rotation cannot advance the line")
	var skip_at: Vector2 = skip.get_global_rect().get_center()
	_tap(0, skip_at, true)
	_tap(0, skip_at, false)
	u.check(film.active and paused, "rotation cannot skip the scene")
	await u.frames(7)
	var elapsed: float = film.elapsed
	var at: Vector2 = skip.get_global_rect().get_center()
	_tap(1, at, true)
	_tap(1, at, false)
	await u.frames(5)
	u.check(
			film.active and paused and film.elapsed == elapsed,
			"no portrait skip behind rotation curtain"
	)
	root.size = landscape
	await u.frames(6)
	at = skip.get_global_rect().get_center()
	_tap(1, at, true)
	await u.frames(3)
	# Continue dragging the skip finger over Fire before lifting it.
	var fire: Vector2 = _center(&"fire")
	_drag(1, fire, fire - at)
	_tap(1, fire, false)
	await u.frames(5)
	u.check(not film.active and pad.visible and not paused, "skip after returning to landscape")
	u.check(
			_shots == 0 and pad._fingers.is_empty() and not intent.fire,
			"skip drag is not a fresh trigger"
	)


func _center(action: StringName) -> Vector2:
	return pad.button(action).get_global_rect().get_center()


func _cancel_before_tick() -> void:
	var baseline: int = _shots
	var at: Vector2 = _center(&"fire")
	_tap(2, Vector2(180, 435), true)
	_drag(2, Vector2(180, 402), Vector2(0, -33))
	_tap(1, at, true)
	_tap(1, at, false, true)
	await u.frames(3)
	u.check(
			_shots == baseline and not intent.fire,
			"os cancel before simulation discards unconsumed fire"
	)
	u.check(pad._stick_index == 2 and intent.move.y > 0.0, "cancel only affects its own finger")
	_tap(2, Vector2(180, 402), false)
	await u.frames(20)
	# The first complete tap has a pending shot when a second contact
	# arrives and is cancelled in the same input bundle.
	for finger in [5, 1]:
		baseline = _shots
		_press(&"fire")
		_tap(finger, at, true)
		_tap(finger, at, false, true)
		await u.frames(15)
		u.check(_shots == baseline + 1, "a real short tap survives cancelling contact %d" % finger)
	for action: StringName in [&"swap", &"reload", &"melee", &"dodge"]:
		var point: Vector2 = _center(action)
		_tap(1, point, true)
		u.check(pad._fingers.get(1) == action, "real contact on " + action)
		_tap(1, point, false, true)
		await u.frames(2)
		u.check(
				_weapons.current.id == &"bolter"
				and not _weapons.reloading
				and not _weapons.swinging
				and not player.is_dodging()
				and pad._fingers.is_empty(),
				"discard uncommitted " + action
		)


func _switch_at_expiry() -> void:
	var gun: Resource = _weapons.current
	_weapons.magazine[gun.id] = 1
	_weapons.reserve[gun.caliber] = 48
	var fills: int = _refills
	_reloads.clear()
	_press(&"fire")
	await u.frames(8)
	var left: float = _weapons._auto_reload_left
	u.check(left > 0.0 and left < 1.0 / Engine.physics_ticks_per_second, "automatic refill is due")
	_press(&"swap")
	await u.frames(15)
	u.check(
			_weapons.current.id == &"rail" and _reloads.is_empty(),
			"expiry tick swap wins without a reload cue"
	)
	_press(&"swap")
	await u.frames(15)
	_press(&"swap")
	await u.frames(3)
	u.check(
			_weapons.current == gun and _weapons.reloading and _reloads == [gun.id],
			"empty rifle reloads when reselected"
	)
	await u.frames(150)
	u.check(
			_weapons.rounds() == gun.magazine_size and _refills == fills + 1,
			"one refill after return"
	)


func _target_at(point: Vector3) -> Node3D:
	var foe: Node3D = mission._spawn_enemy(point, &"xeno", &"gallery", false)
	_face(foe.aim_point())
	foe.stagger_for(6.0)
	return foe


func _last_round(delay: int, reserve: int) -> void:
	var gun: Resource = _weapons.current
	var label: String = "delay %d reserve %d " % [delay, reserve]
	_weapons.magazine[gun.id] = 1
	_weapons.reserve[gun.caliber] = reserve
	var baseline: int = _shots
	var executed: int = _executions
	var refill: int = _refills
	var overlaps: int = _overlaps
	_reloads.clear()
	_press(&"fire")
	await u.frames(1)
	u.check(_weapons.rounds() == 0 and _shots == baseline + 1, label + "last shot")
	var point: Vector3 = player.global_position + Vector3.FORWARD * 1.90
	var foe: Node3D = _target_at(point)
	await u.frames(delay)
	u.check(_weapons.fire_execution_target() == foe and pad._execute, label + "finisher is offered")
	var active_refill: bool = delay > 8 and reserve > 0
	u.check(_weapons.reloading == active_refill, label + "correct initial reload phase")
	if delay < 8:
		u.check(_weapons._auto_reload_left > 0.0, label + "pending empty reload")
	if delay == 7:
		u.check(
				_weapons._auto_reload_left < 1.0 / Engine.physics_ticks_per_second,
				"next tick expires delay"
		)
	_press(&"melee")
	await u.frames(2)
	u.check(
			_executions == executed + 1 and player.execution_target == foe,
			label + "one manual confirmation"
	)
	u.check(
			_reloads.size() == int(active_refill),
			label + "no competing empty reload on trigger tick"
	)
	var locked_reload: bool = false
	for i in 120:
		if not player.locked:
			break
		locked_reload = locked_reload or _weapons.reloading
		await u.frames(1)
	u.check(not locked_reload and _overlaps == overlaps, label + "no reload inside finisher")
	u.check(not player.locked and _finishes == executed + 1, label + "clean handoff")
	await u.frames(170)
	u.check(
			_shots == baseline + 1 and _dry == 0 and _executions == executed + 1,
			label + "no buffered fire"
	)
	if reserve == 0:
		u.check(
				_refills == refill and _reloads.is_empty() and _weapons.rounds() == 0,
				label + "no invented ammo"
		)
	else:
		u.check(
				_refills == refill + 1 and _weapons.rounds() == gun.magazine_size,
				label + "refill finishes once"
		)
		u.check(
				_reloads.size() == 1 + int(active_refill),
				label + "only active reload is restarted"
		)
		u.check(
				_weapons.reserve_for(gun.caliber) + _weapons.rounds() == reserve,
				label + "no lost reserve"
		)


func _cover() -> void:
	# Real corner of the nave pier at x=21, z=33. Both feet are on walkable tiles.
	var point := Vector3(22.08, 0.0, 32.38)
	await _teleport(Vector3(20.38, 0.0, 34.08), point)
	var foe: Node3D = _target_at(point)
	var gun: Resource = _weapons.current
	_weapons.magazine[gun.id] = 4
	var executed: int = _executions
	var baseline: int = _shots
	await u.frames(6)
	var ray := PhysicsRayQueryParameters3D.create(
			player.eye_position(),
			foe.aim_point(),
			1,
			[player.get_rid()]
	)
	var hit: Dictionary = player.get_world_3d().direct_space_state.intersect_ray(ray)
	u.check(
			foe.is_executable()
			and player.global_position.distance_to(foe.global_position)
			< player.balance.execution_range,
			"wounded target is close"
	)
	u.check(not hit.is_empty() and hit.collider is StaticBody3D, "pier interrupts the eye ray")
	u.check(not mission.close_attacker(2.5), "no melee lesson through the pier")
	u.check(
			not pad._execute and _weapons.fire_execution_target() == null,
			"no offer through the wall"
	)
	_press(&"fire")
	await u.frames(15)
	u.check(_shots == baseline + 1 and _executions == executed, "wall tap fires without a finisher")
	await _teleport(Vector3(20.38, 0.0, 32.38), foe.aim_point())
	u.check(
			_weapons.fire_execution_target() == foe and pad._execute,
			"same target offered after clearing the pier"
	)
	var at: Vector2 = _center(&"melee")
	_tap(1, at, true)
	_tap(1, at, false, true)
	await u.frames(5)
	u.check(
			not player.locked and _executions == executed and _shots == baseline + 1,
			"cancelled finisher tap is inert"
	)
	if not player.locked:
		_press(&"melee")
	await u.frames(115)
	u.check(
			_finishes == executed + 1 and _shots == baseline + 1,
			"fresh confirmation after cover clears"
	)


func _old_lift(finger: int) -> void:
	# A long hold whose down edge was already consumed is not the same as
	# a completed short tap waiting for the next physics tick.
	var at: Vector2 = _center(&"fire")
	var baseline: int = _shots
	var executed: int = _executions
	_tap(1, at, true)
	await u.frames(3)
	var foe: Node3D = _target_at(player.global_position + Vector3.RIGHT * 1.90)
	await u.frames(3)
	u.check(
			intent.fire and _weapons.fire_execution_target() == foe,
			"held trigger at a new target"
	)
	u.check(_shots == baseline + 1 and not intent.fire_pressed, "old press already consumed")
	_tap(1, at, false)
	_tap(finger, at, true)
	_tap(finger, at, false, true)
	await u.frames(4)
	u.check(
			not player.locked and _executions == executed and pad._execute,
			"late lift and cancel on index %d" % finger
	)
	if not player.locked:
		_press(&"melee")
	await u.frames(115)
	u.check(
			_finishes == executed + 1 and _shots == baseline + 1,
			"old contact cannot double trigger"
	)


func _scope_return() -> void:
	_press(&"swap")
	await u.frames(25)
	var at: Vector2 = _center(&"aim")
	_tap(3, at, true)
	await u.frames(22)
	u.check(_optic.visible and intent.aim, "scope held before a complete cycle")
	for id: StringName in [&"chainsword", &"bolter", &"rail"]:
		_press(&"swap")
		await u.frames(22)
		u.check(
				_weapons.current.id == id and not intent.aim and not _optic.visible,
				"held aim cannot return on " + id
		)
	u.check(not pad._fingers.has(3), "previous scope contact disowned")
	_tap(4, at, true)
	_tap(3, at, false)
	await u.frames(18)
	u.check(_optic.visible and intent.aim, "old lift cannot release a new scope contact")
	_tap(4, at, false)
	await u.frames(18)


func _checkpoint() -> void:
	mission.call(&"_on_lever_pulled")
	await _wait_for(&"relay")
	u.check(mission.has_checkpoint() and not paused, "checkpoint available")
	var gun: Resource = _weapons.current
	u.check(gun.id == &"rail", "sniper carried through bridge")
	_weapons.magazine[gun.id] = 2
	_press(&"reload")
	var old_aim: Vector2 = _center(&"aim")
	_tap(3, old_aim, true)
	await u.frames(20)
	u.check(intent.aim and _weapons.reloading, "aim and reload before death")
	var baseline: int = _shots
	player.invulnerable = false
	player.take_damage(9999.0, player.global_position + Vector3.FORWARD, &"test")
	await u.frames(10)
	u.check(not player.alive, "real death before continue")
	game.continue_from_checkpoint()
	await u.frames(6)
	u.check(player.alive and pad.visible and not film.active, "controls after continue")
	u.check(
			not _optic.visible and not intent.aim and not _weapons.reloading,
			"no inherited zoom or pending reload"
	)
	u.check(
			pad._fingers.is_empty() and pad._preview == _weapons.cycle_target().id,
			"no stale finger or preview"
	)
	_tap(3, old_aim, false)
	await u.frames(8)
	u.check(_shots == baseline and not intent.fire, "late lift after death is inert")
	_press(&"fire")
	await u.frames(5)
	u.check(_shots == baseline + 1, "first manual input works after continue")
