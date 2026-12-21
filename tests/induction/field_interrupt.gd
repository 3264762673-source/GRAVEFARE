extends "res://tests/induction/field_phone.gd"
## The first-person rig persists across chapter changes. Interrupt the actual
## elite camera while it owns that rig, then enter the next playable frame.

var _finishes: int = 0
var _kills: int = 0


func _run() -> void:
	await _enter_phone()
	var events: Node = root.get_node("CombatEvents")
	events.execution_finished.connect(func(_foe: Node3D) -> void: _finishes += 1)
	events.enemy_killed.connect(func(_foe: Node3D, _info: RefCounted) -> void: _kills += 1)
	await _stage()
	await _height_test()
	for via: StringName in [&"resume", &"restart", &"menu", &"first"]:
		await _interrupt_shot(via)
	await _interrupt_lunge()
	await _retire_target()
	game.open_main_menu()
	await u.frames(5)
	u.finish("FIELD_INTERRUPT_RESULT")


func _stage() -> void:
	level = game.level
	mission = level.get_node("Mission")
	mission.set_physics_process(false)
	for foe: Node in get_nodes_in_group(&"enemy"):
		foe.queue_free()
	await u.frames(5)


func _place(height: float = 0.0) -> Node3D:
	var pos: Vector3 = player.global_position + Vector3(0.0, height, -1.92)
	var foe: Node3D = mission._spawn_enemy(pos, &"elite", &"gallery", false)
	foe.set_physics_process(false)
	foe.global_position = pos
	_face(foe.aim_point())
	foe.on_perfect_dodged(player)
	return foe


func _height_test() -> void:
	for height: float in [0.36, 4.5]:
		var foe: Node3D = _place(height)
		await u.frames(5)
		u.check(foe.is_executable(), "unobstructed test subject")
		u.check(
				player.weapons._line_clear(player.eye_position(), foe.aim_point(), foe),
				"clear height ray"
		)
		var offered: bool = height < 1.0
		u.check(
				(player.weapons.fire_execution_target() == foe) == offered,
				"height filter %s" % height
		)
		u.check(pad._execute == offered, "same height rule on thumb %s" % height)
		foe.queue_free()
		u.check(player.weapons.fire_execution_target() == null, "cannot commit to retired target")
		await u.frames(5)
		u.check(
				not pad._execute and player.weapons.fire_execution_target() == null,
				"lost target clears the action"
		)


func _interrupt_shot(via: StringName) -> void:
	var before: int = _finishes
	var kills: int = _kills
	u.check(player.view_model.is_visible_in_tree(), "visible at rest " + via)
	var subject: Node3D = _place()
	await u.frames(5)
	u.check(pad._execute and player.weapons.fire_execution_target() == subject, "offered " + via)
	_press(&"melee")
	await u.frames(2)
	var stage: Node3D = player._execution_stage
	u.check(is_instance_valid(stage), "shot started " + via)
	if not is_instance_valid(stage):
		return
	_verify_execution_dimming(true, via)
	if via == &"first":
		game.pause()
	else:
		for tick: int in 240:
			if stage.elapsed >= 0.59:
				break
			await process_frame
		game.pause()
	u.check(game.is_paused() and stage.active and stage.camera.current, "paused in shot " + via)
	u.check(not player.view_model.visible, "helmet hidden " + via)
	var held: float = stage.elapsed
	for tick: int in 5:
		await process_frame
	u.check(is_equal_approx(stage.elapsed, held), "held while paused " + via)
	match via:
		&"resume":
			game.resume()
			for tick: int in 300:
				if not player.locked:
					break
				await process_frame
			await u.frames(10)
		&"restart", &"first":
			game.restart_level()
			await _next_play()
		&"menu":
			game.open_main_menu()
			for tick: int in 6:
				await process_frame
			u.check(not is_instance_valid(stage) or not stage.active, "letterbox retired on quay")
			u.check(is_equal_approx(Engine.time_scale, 1.0), "no slow menu")
			game.start_induction(1 if int(u.data["chapter"]) == 2 else 2)
			await _next_play()
	var expected: int = 1 if via == &"resume" else 0
	u.check(
			_finishes == before + expected and _kills == kills + expected,
			"only normal finish settles " + via
	)
	u.check(not is_instance_valid(stage), "old shot disposed " + via)
	u.check(not paused and player.camera.current and not player.locked, "play restored " + via)
	u.check(player.view_model.is_visible_in_tree(), "hands restored " + via)
	u.check(is_equal_approx(Engine.time_scale, 1.0), "normal clock " + via)
	u.check(not game.tokens.paused and not game.graphics._executing, "action gates restored " + via)
	_verify_execution_dimming(false, via)
	await _stage()


func _verify_execution_dimming(active: bool, route: StringName) -> void:
	for id: StringName in [&"fire", &"melee", &"swap", &"dodge", &"aim"]:
		u.check(pad.button(id).is_dimmed() == active, "%s dimmed %s on %s" % [id, active, route])


func _interrupt_lunge() -> void:
	var foe: Node3D = mission._spawn_enemy(
			player.global_position + Vector3.FORWARD * 1.92,
			&"xeno",
			&"gallery",
			false
	)
	_face(foe.aim_point())
	foe.stagger_for(6.0)
	await u.frames(5)
	var before: int = _finishes
	var kills: int = _kills
	u.check(player.weapons.fire_execution_target() == foe, "nearby light creature")
	_press(&"melee")
	for tick: int in 100:
		await process_frame
		if player.head.position.z < -0.22:
			break
	u.check(player.locked and player.head.position.z < -0.22, "first-person shot is lunging")
	_verify_execution_dimming(true, &"lunge")
	game.pause()
	game.restart_level()
	await _next_play()
	u.check(_finishes == before and _kills == kills, "abandoned lunge did not settle")
	u.check(is_zero_approx(player.head.position.z), "abandoned lunge releases eye offset")
	u.check(is_zero_approx(player._execution_head_offset), "no leftover offset")
	u.check(player.view_model.is_visible_in_tree() and not player.locked, "ready after lunge")
	_verify_execution_dimming(false, &"lunge")


func _retire_target() -> void:
	await _stage()
	var foe: Node3D = mission._spawn_enemy(player.global_position + Vector3.FORWARD * 1.9, &"xeno", &"gallery", false)
	_face(foe.aim_point())
	foe.stagger_for(6.0)
	player.armor = 40.0
	await u.frames(5)
	var kills := _kills
	var finishes := _finishes
	_press(&"melee")
	await u.frames(4)
	u.check(player.locked and player.execution_target == foe, "lock before target retirement")
	foe.queue_free()
	await u.frames(60)
	u.check(not player.locked and not player.invulnerable and _finishes == finishes + 1, "retired target releases lock once")
	u.check(_kills == kills and player.armor == 40.0, "missing target grants no kill or armour")
	u.check(is_zero_approx(player.head.position.z), "retired target restores the lens")


func _next_play() -> void:
	film = game.level.get_node("Orders")
	for i: int in 210:
		await process_frame
		if not film.preparing and film.elapsed >= 0.36:
			break
	film.skip()
	await u.frames(12)
