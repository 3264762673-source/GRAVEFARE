extends "res://tests/d54/m2_check.gd"
## Entry through the Grey Line route, movement and combat through player intent.
## order=high_low|low_high, cuts=watch|skip, seed=<pilot>, --v2-seed=<encounters>.
## guide=on follows each marker from the initial fork instead of routing
## directly to the first valve. The initial choice remains with the player.
## No teleport, invulnerability, direct damage, completion call or save override.

var orders: Node
var seen: Array[int] = []
var legs: Array = [[], [], []]
var checkpoints: Array[StringName] = []
var shots: Dictionary = {}
var enemies_seen: Dictionary = {}
var victories: int = 0
var _cinema_clock: float = 0.0
var _film: bool = false
var _guide: bool = false
var _turns: Array[Dictionary] = []


func _run() -> void:
	u = Util.new(self)
	if u.out_dir.is_empty():
		u.out_dir = ProjectSettings.globalize_path("res://tmp/answer/route/last")
	DirAccess.make_dir_recursive_absolute(u.out_dir)
	await preload("res://tests/induction/film_audio.gd").enter(self, u)
	game = u.game_root()
	menus = game.get_node("MenuLayer/Menus")
	objective = game.get_node("ObjectiveState")
	if DisplayServer.get_name() == "headless":
		game.open_main_menu()
	for i in 800:
		if DisplayServer.get_name() == "headless" or not game.boot_loading():
			break
		await process_frame
	order.assign(
			[&"low", &"high"] if _arg("order", "high_low") == "low_high" else [&"high", &"low"]
	)
	rng.seed = int(_arg("seed", "5402"))
	_film = _arg("cuts", "watch") == "watch"
	_guide = _arg("guide", "off") == "on"
	var before: Array = _progress()
	# The separate ThroughTicket suite covers denied and pending access.
	# This pilot needs the admitted route through both cooling sequences.
	await load("res://tests/seven/night_ticket.gd").open(game)
	await _enter(true)
	await _journey()
	u.check(before == _progress(), "campaign progression unchanged")
	if OS.get_cmdline_user_args().has("film_hold=on"):
		await u.frames(172)
	elif DisplayServer.get_name() == "headless":
		# Retire the paused level, including a still-ringing door or water valve.
		game.queue_free()
		await preload("res://tests/induction/film_audio.gd").release_mix(self)
	u.finish(_result_marker())


func _result_marker() -> String:
	return "FIELD_FOUNDRY_RUN_RESULT"


func _progress() -> Array:
	var s: Node = game.settings
	return [s.training_done, s.campaign_unlocked, s.armor_tier, s.campaign_best.duplicate(true)]


func _from_menu() -> void:
	# The recovery fixture can end before leaving the foundry. Re-running
	# against its isolated profile must use the real "Restart" choice.
	if game.settings.furnace_first != &"":
		_restart_foundry.call_deferred()
	await game.start_induction(2)


func _restart_foundry() -> void:
	for frame in 240:
		await process_frame
		if game.ticket.visible and game.ticket.restart.is_visible_in_tree() and game.ticket._guard <= 0.0:
			game.ticket.restart.pressed.emit()
			return
	u.check(false, "the saved foundry offered a restart")


func _enter(_timed: bool) -> void:
	await _from_menu()
	level = game.level
	mission = level.get_node("Mission")
	orders = level.get_node("Orders")
	player = game.player
	intent = player.intent
	player.set_input_owner(&"script")
	mission.completed.connect(_won)
	mission.checkpoint_reached.connect(_saved)
	var combat: Node = root.get_node("CombatEvents")
	combat.hit_landed.connect(_on_pilot_hit_landed)
	combat.enemy_killed.connect(_on_pilot_enemy_killed)
	u.check(game.campaign_index == -1 and level.level_id == &"field_foundry", "independent level")
	u.check(mission.stats.mission_id == &"field_foundry" and mission.step == 20, "arrival story")
	u.check(
			not orders.active and not paused and player.field_mode and not game.desktop_input.blocked,
			"field controls and input from arrival"
	)
	u.check(not mission.has_checkpoint() and mission.steam_on, "fresh mission starts hot")


func _won(_stats: Dictionary) -> void:
	victories += 1


func _saved(id: StringName) -> void:
	checkpoints.append(id)


func _shot(label: String) -> void:
	if shots.has(label) or DisplayServer.get_name() == "headless" or _arg("shots", "on") == "off":
		return
	shots[label] = Engine.get_physics_frames()
	u.call(&"screenshot", label)


func _watch() -> void:
	var shot: int = orders.index
	if not seen.has(shot):
		seen.append(shot)
		_cinema_clock = mission.stats.time
		print("ROUTE cut ", shot, " at ", snappedf(_game_t, 0.1), " position ", player.position)
		u.check(
				paused and not intent.fire and game.desktop_input.blocked,
				"input suspended %d" % shot
		)
		u.check(root.get_camera_3d() == orders.get_node("Camera"), "story camera %d" % shot)
	if not _film and orders.elapsed > 0.23:
		orders.skip()
		return
	if not is_equal_approx(_cinema_clock, mission.stats.time):
		u.check(false, "game clock advanced during film %d" % shot)
		_cinema_clock = mission.stats.time
	for t: float in [0.35, 2.2, 4.8, 6.4, 9.4, 13.6, 18.0]:
		if orders.elapsed > t:
			_shot("cut_%d_%03d" % [shot, roundi(t * 10.0)])


func _journey() -> void:
	for tick in 18800:
		await physics_frame
		if victories > 0:
			break
		if not seen.has(orders.index):
			u.check(not orders.active, "foundry stays in first person")
			if not orders.active:
				seen.append(orders.index)
				u.check(not paused and root.get_camera_3d() == player.camera, "live valve feedback")
		if orders.active:
			_watch()
			continue
		if not player.alive:
			if not mission.has_checkpoint() or not await _on_death():
				break
			continue
		if tick % 600 == 0:
			print(
					"ROUTE trace ",
					snappedf(_game_t, 0.1),
					" ",
					player.position.snappedf(0.1),
					" ",
					mission.phase,
					" ",
					objective.text,
					" hp=",
					player.health,
					" foes=",
					mission.alive_count()
			)
		var leg: int = mission.shut_order.size()
		var zone: StringName = mission.zone_of(player.global_position)
		if zone != &"" and not legs[leg].has(zone):
			legs[leg].append(zone)
			_shot("leg_%d_%s" % [leg, zone])
		for foe: Node3D in _alive_enemies():
			var kind: StringName = foe.get_meta(&"kind", &"")
			if not enemies_seen.has(kind):
				enemies_seen[kind] = foe.scene_file_path
				u.check(
						foe.scene_file_path.begins_with("res://game/induction/creatures/"),
						"field model %s" % kind
				)
		peak_alive = maxi(peak_alive, mission.alive_count())
		if NavigationServer3D.map_get_iteration_id(player.get_world_3d().navigation_map) == 0:
			continue
		var dt: float = 1.0 / float(Engine.physics_ticks_per_second)
		_game_t += dt
		_pilot(dt)
		_track_pilot_metrics(dt)
	intent.clear()
	await u.frames(6)
	_shot("ending")
	await u.frames(2)
	u.check(
			victories == 1 and game.last_results.get("won", false) and orders.index == 24 and not orders.active,
			"walk through the door to complete exactly once"
	)
	u.check(
			seen == [20, 21 if order[0] == &"high" else 22, 23],
			"one branch then shared finale"
	)
	u.check(
			mission.shut_order == order and pilot_valve_records.size() >= 2,
			"both valves held in order"
	)
	u.check(
			checkpoints
			== [StringName("m2_valve_%s" % order[0]), StringName("m2_valve_%s" % order[1])],
			"two unique checkpoints"
	)
	var route: StringName = &"low_pass" if order[0] == &"high" else &"deck"
	u.check(legs[1].has(route), "second leg crosses %s" % route)
	if _guide:
		var targets: Array[StringName] = []
		for turn: Dictionary in _turns:
			targets.append(turn.target)
		var crossing: StringName = &"SteamPass" if order[0] == &"high" else &"DeckHead"
		u.check(targets.has(crossing), "HUD led through %s" % crossing)
		u.check(not targets.is_empty() and targets.back() == &"Exit", "last marker leads inside")
	u.check(peak_alive <= mission.alive_cap and peak_alive > 0, "live cap")
	u.check(
			mission.core_door.is_open() and mission.deck.is_open() and not mission.steam_on,
			"machines reach open pose"
	)
	u.check(pilot_guard_visible and pilot_guard_hits > 0, "engaged actual second-valve guards")
	u.data.merge(
			{
				"legs": legs,
				"orders": seen,
				"checkpoints": checkpoints,
				"deaths": deaths,
				"creatures": enemies_seen,
				"stats": mission.stats.duplicate(),
				"guard_hits": pilot_guard_hits,
				"valves": pilot_valve_records,
				"screens": shots,
				"guidance": _turns,
			}
	)
	print("ROUTE stats ", mission.stats, " legs=", legs, " deaths=", deaths)


func _goal_node() -> Node3D:
	if not _guide:
		return super._goal_node()
	var goal: Node3D = objective.target
	if goal == null and mission.current_step() == &"d54_m2_valves":
		var entrance: String = "GalleryRamp" if order[0] == &"high" else "TunnelSouth"
		goal = level.get_node("Waypoints/" + entrance)
	if goal != null and (_turns.is_empty() or _turns.back().target != goal.name):
		_turns.append(
				{
					"target": goal.name,
					"message": objective.text,
					"at": snappedf(_game_t, 0.1),
					"position": player.position.snappedf(0.1),
				}
		)
	return goal


func _pilot(dt: float) -> void:
	super._pilot(dt)
	# The lesson uses the primary button for finishers and only a dash for defense.
	intent.block = false
	if intent.melee and player.weapons.fire_execution_target() != null:
		intent.melee = false
		intent.fire = true
		intent.fire_pressed = true


func _walk_to_goal(goal: Vector3, dt: float, face_path: bool) -> void:
	super._walk_to_goal(goal, dt, face_path)
	# The campaign pilot retains a blocked corner until 30 cm but stops
	# walking at 40 cm. Close that dead zone with the same movement input.
	if not intent.move.is_zero_approx() or _path_i + 1 >= _path.size():
		return
	var delta: Vector3 = _path[_path_i] - player.global_position
	var local: Vector3 = Basis(Vector3.UP, player.rotation.y).inverse() * delta
	var step: Vector2 = Vector2(local.x, -local.z)
	if step.length() >= 0.3 and step.length() < 0.4:
		intent.move = step.normalized()


func _maybe_interact(valve: Node3D) -> void:
	# The inherited pilot may try to aim at an enemy and a valve on the same
	# tick. Opposing turns cancel, so pick a single aim goal in reach.
	if not valve.is_in_group(&"v2f_valve") or _interact_cd > 0.0:
		return
	if player.global_position.distance_to(valve.global_position) > 2.65:
		return
	intent.look = Vector2.ZERO
	intent.move = Vector2.ZERO
	intent.fire = false
	super._maybe_interact(valve)
