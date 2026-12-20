extends "res://tests/d54/m4_check.gd"
## Unassisted Registry traversal alongside archive_route.gd. Use route=reserve
## for the shutter brake and the long descent, route=express for the breach.
## The old pilot retreats under pressure. That retreat used to put the player
## under the descending car and push them through the pit.

var route: String
var _low_y: float = INF
var _landing_hits: int = 0
var _rode_lift: bool = false
var _rim_arrivals: Array[float] = []


func _run() -> void:
	u = Util.new(self)
	route = _arg("route", "reserve")
	await FieldRun.new().run(self, 4, ["reserve", "express"], "ARCHIVE_PILOT_RESULT")


func _prepare_route() -> void:
	hud = game.get_node("HudLayer/V2Hud")
	mission.encounters.child_entered_tree.connect(_rim_watch)


func _rim_watch(actor: Node) -> void:
	if actor.get_meta(&"segment", &"") == &"rim":
		_rim_arrivals.append(mission.lift.progress())
		u.check(mission.stage == &"lift_up", "upper landing patrol arrives during the ascent")


func _goal_node() -> Node3D:
	if mission.current_step() == &"d54_m4_core":
		if route == "reserve" and mission.route_branch() != null:
			return mission.route_branch()
		return mission.core
	return super._goal_node()


func _pilot(dt: float) -> void:
	super._pilot(dt)
	_low_y = minf(_low_y, player.global_position.y)
	if mission.stage == &"lift_up":
		_rode_lift = true
	elif mission.stage == &"lift_down":
		for i in player.get_slide_collision_count():
			if player.get_slide_collision(i).get_collider() == level.get_node("LandingGate"):
				_landing_hits += 1
				break


func _verify_route() -> void:
	u.data["lowest_y"] = _low_y
	u.data["landing_contacts"] = _landing_hits
	u.data["dock_recoveries"] = mission.dock_recoveries
	u.check(mission.brake.used == (route == "reserve"), "selected shutter route")
	u.check(_low_y >= -5.5 and mission.dock_recoveries == 0, "stayed above the pit without rescue")
	u.check(_rode_lift, "rode the freight lift")
	u.data["rim_arrivals"] = _rim_arrivals
	u.check(_rim_arrivals.size() == 2, "both landing guards appeared")


## Shared runner for the two late chapters. Each entry point inherits its
## own D54 navigation and combat pilot. Fail on death or a stalled objective
## so an extra life, a retry, or a fixture kill cannot mask a broken route.
class FieldRun:
	var _orders: Array[int] = []
	var _wins: int = 0
	var _shots: int = 0
	var _hits: int = 0
	var _executions: int = 0
	var _player: CharacterBody3D

	func run(tree: SceneTree, chapter: int, routes: Array[String], result: String) -> void:
		var check: RefCounted = tree.u
		if not check.out_dir.is_absolute_path():
			push_error("Provide an absolute CHECK_OUT directory")
			tree.quit(2)
			return
		DirAccess.make_dir_recursive_absolute(check.out_dir)
		check.data["route"] = tree.route
		check.check(tree.route in routes, "route in " + str(routes))
		if tree.route not in routes:
			check.finish(result)
			return
		await preload("res://tests/induction/film_audio.gd").enter(tree, check)
		var game: Node = check.game_root()
		tree.game = game
		tree.menus = game.menus
		game.settings.can_save = false
		if DisplayServer.get_name() == "headless":
			game.open_main_menu()
		else:
			for frame in 1500:
				if not game.boot_loading():
					break
				await tree.process_frame
			check.check(not game.boot_loading(), "menu ready")
		tree.root.size = Vector2i(844, 390)
		game.touch.force_visible = true
		game.touch.easy_fire = false
		game.touch.safe_insets_override = Vector4(68, 0, 68, 24)
		tree.objective = game.get_node("ObjectiveState")
		var unlock: int = game.settings.campaign_unlocked
		var stamps: int = game.settings.route_stamps
		var policy: RefCounted = await load("res://tests/seven/night_ticket.gd").open(game)
		await game.start_induction(chapter)
		tree.level = game.level
		var entered: bool = game.level != null and game.field_chapter() == chapter
		check.check(entered, "field chapter loaded")
		if entered:
			tree.rng.seed = int(tree._arg("seed", str(5400 + chapter)))
			tree.mission = game.level.get_node("Mission")
			tree.player = game.player
			tree.intent = game.player.intent
			_player = game.player
			_player.set_input_owner(&"script")
			tree._prepare_route()
			await _travel(tree, chapter)
			tree._verify_route()
			var mark: int = 1 if tree.route == "reserve" else 2
			if chapter == 5:
				var rescues: int = tree.mission.stats.get("rail_catches", 0)
				mark = 3 if tree.route == "wing" and rescues == 0 else 1
			var earned: int = mark << (2 * (chapter - 1))
			check.check(game.settings.route_stamps == (stamps | earned), "earned route stamp only")
		var preview := OS.has_feature("editor") and OS.is_debug_build()
		check.check(policy.calls.size() == (0 if preview else 1), "preview vs isolated chapter admission")
		check.check(game.settings.campaign_unlocked == unlock, "campaign progression unchanged")
		game.open_main_menu()
		await check.frames(5)
		# The offscreen renderer also uses Dummy. Its last mechanical hit
		# may still be paused on the level behind the menu.
		if AudioServer.get_driver_name() == "Dummy" and not OS.get_cmdline_user_args().has("film_audio=on"):
			game.queue_free()
			await preload("res://tests/induction/film_audio.gd").release_mix(tree)
		check.finish(result)

	func _travel(tree: SceneTree, chapter: int) -> void:
		var check: RefCounted = tree.u
		var mission: Node = tree.mission
		var film: Node = tree.level.get_node("Orders")
		var bus: Node = tree.root.get_node("CombatEvents")
		mission.completed.connect(func(_stats: Dictionary) -> void: _wins += 1)
		bus.weapon_fired.connect(func(_id: StringName, _at: Transform3D) -> void: _shots += 1)
		bus.execution_finished.connect(func(_enemy: Node3D) -> void: _executions += 1)
		bus.hit_landed.connect(_count_hit)
		var dt: float = 1.0 / float(Engine.physics_ticks_per_second)
		var full: bool = OS.get_cmdline_user_args().has("full")
		var steps: Dictionary = {}
		var step_started: float = 0.0
		var step: StringName = &""
		for tick in 26100:
			await tree.physics_frame
			if _wins > 0 or not _player.alive or tree._game_t > 250.0:
				break
			if not _orders.has(film.index):
				check.check(film.active == (film.index == 53), "only the roll call takes the camera")
				if not film.active:
					_orders.append(film.index)
					check.check(not tree.paused and tree.root.get_camera_3d() == _player.camera, "live order")
			if film.active:
				var beat: int = film.index
				if not _orders.has(beat):
					_orders.append(beat)
					check.check(tree.paused and not tree.game.touch.visible, "scene owns view %d" % beat)
				if not full and not film.preparing and film.elapsed > 0.4:
					film.skip()
				continue
			if NavigationServer3D.map_get_iteration_id(_player.get_world_3d().navigation_map) == 0:
				continue
			tree._game_t += dt
			tree.peak_alive = maxi(tree.peak_alive, mission.alive_count())
			var current: StringName = mission.current_step()
			if current != step:
				step = current
				step_started = tree._game_t
				steps[step] = snappedf(step_started, 0.1)
			if tick % 600 == 0:
				print("FIELD_PILOT ", step, " at=", _player.global_position, " shots=", _shots)
			if tree._game_t - step_started > 90.0:
				break
			tree._pilot(dt)
			# The field kit uses a dash in place of the campaign guard.
			if tree.intent.block:
				tree.intent.block = false
				tree.intent.dodge = true
		tree.intent.clear()
		var first: int = chapter * 10
		check.data["orders"] = _orders
		check.data["steps"] = steps
		check.data["shots"] = _shots
		check.data["hits"] = _hits
		check.data["executions"] = _executions
		check.data["stats"] = mission.stats
		check.data["peak"] = tree.peak_alive
		check.check(tree.peak_alive <= mission.alive_cap, "field encounter budget")
		check.data["position"] = str(_player.global_position)
		check.data["last_step"] = step
		check.check(_orders == [first, first + 1, first + 2, first + 3], "all four milestones in order")
		check.check(_shots > 0 and _hits > 0, "combat attributable to player input")
		check.check(_player.alive and _wins == 1 and tree.game.last_results.get("won", false),
				"one uninterrupted victory")

	func _count_hit(info: RefCounted) -> void:
		if info.attacker == _player:
			_hits += 1
