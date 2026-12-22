extends "res://tests/d54/m3_check.gd"
## Real traversal companion to yard_route.gd. Reuse the campaign navigation
## and steering driver with the mobile kit. No fixture positions, forced
## kills, injected supplies, health changes or clock shortcuts.

var _film: Node
var _seen: Array[int] = []
var _skip: bool = false
var _frames: bool = false
var _saved: Dictionary = {}
var _intercepts: Array[float] = []
var _rear: Array[float] = []


func _run() -> void:
	u = Util.new(self)
	if u.out_dir.is_empty():
		u.out_dir = ProjectSettings.globalize_path("res://tmp/seven/yard/pilot")
	DirAccess.make_dir_recursive_absolute(u.out_dir)
	await preload("res://tests/induction/film_audio.gd").enter(self, u)
	game = u.game_root()
	menus = game.menus
	if DisplayServer.get_name() == "headless":
		game.open_main_menu()
	else:
		for i in 1500:
			if not game.boot_loading():
				break
			await process_frame
		u.check(not game.boot_loading(), "menu ready")
	# Exercise the full phone frame on a desktop host, including the edges.
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	root.size = Vector2i(_arg("width", "844").to_int(), _arg("height", "390").to_int())
	var touch: Control = game.touch
	touch.force_visible = true
	touch.easy_fire = false
	objective = game.get_node("ObjectiveState")
	_skip = not OS.get_cmdline_user_args().has("full")
	_frames = OS.get_cmdline_user_args().has("record") and DisplayServer.get_name() != "headless"
	route = _arg("route", "follow")
	rng.seed = _arg("seed", "5403").to_int()
	var unlock: int = game.settings.campaign_unlocked
	var stamps: int = game.settings.route_stamps
	await load("res://tests/seven/night_ticket.gd").open(game)
	await game.start_induction(3)
	level = game.level
	u.check(level != null and level.level_id == &"field_railyard", "night ticket entry")
	if level != null and level.level_id == &"field_railyard":
		await _travel()
		var mark: int = 3 if mission.stats.cart_disables == 0 else 1
		u.check(game.settings.route_stamps == (stamps | (mark << 4)), "escort stamp reflects cart breakdowns")
		u.check(game.settings.campaign_unlocked == unlock, "campaign progress untouched")
	game.open_main_menu()
	await u.frames(5)
	await preload("res://tests/induction/film_audio.gd").release_mix(self)
	u.finish("YARD_PILOT_RESULT")


func _travel() -> void:
	mission = level.get_node("Mission")
	cart = level.get_node("Track/Cart")
	player = game.player
	intent = player.intent
	player.set_input_owner(&"script")
	_film = level.get_node("Orders")
	mission.completed.connect(func(result: Dictionary) -> void: done_stats = result)
	mission.encounters.child_entered_tree.connect(_reinforcement)
	_check_depot()
	var dt: float = 1.0 / float(Engine.physics_ticks_per_second)
	for tick in 26100:
		await physics_frame
		if not done_stats.is_empty() or _game_t > 265.0:
			break
		if not _seen.has(_film.index):
			u.check(not _film.active, "cart remains in the player's view")
			if not _film.active:
				_seen.append(_film.index)
				u.check(not paused and root.get_camera_3d() == player.camera, "live switch feedback")
		if _film.active:
			var beat: int = _film.index
			if not _seen.has(beat):
				_seen.append(beat)
				u.check(paused and not game.touch.visible, "film owns view %d" % beat)
				print("YARD_ORDER ", beat, " frame=", Engine.get_process_frames())
			if _skip:
				_film.skip()
			elif _frames and _film.elapsed >= 1.2:
				await _still("order_%d" % beat)
			continue
		if not player.alive:
			if not mission.has_checkpoint():
				break
			if not await _on_death():
				break
			continue
		if NavigationServer3D.map_get_iteration_id(player.get_world_3d().navigation_map) == 0:
			continue
		_game_t += dt
		peak_alive = maxi(peak_alive, mission.alive_count())
		var id: StringName = mission.current_step()
		if not step_times.has(id):
			step_times[id] = snappedf(_game_t, 0.1)
			if _frames:
				await _still(String(id))
		if tick % 900 == 0:
			print("YARD_TRACE ", id, " pos=", player.position, " cart=", cart.progress_m,
					" state=", cart.state, " alive=", mission.alive_count())
		_pilot(dt)
	intent.clear()
	u.data["orders"] = _seen
	u.data["deaths"] = deaths
	u.data["route"] = route
	u.data["steps"] = step_times
	u.data["peak"] = peak_alive
	u.data["stats"] = mission.stats
	u.data["position"] = str(player.global_position)
	u.data["cart_m"] = cart.progress_m
	u.data["intercept_m"] = _intercepts
	u.data["rear_m"] = _rear
	u.check(not done_stats.is_empty() and game.last_results.get("won", false), "actual escort complete")
	u.check(_seen == [30, 31, 32] and _film.index == 33 and not _film.active, "escort ends on delivery")
	u.check(peak_alive > 0 and peak_alive <= mission.alive_cap, "encounter cap")
	if route == "follow" and deaths.is_empty():
		u.check(_intercepts.size() == 2 and _rear.size() == 3, "both intercepts reached the yard")
		if not _intercepts.is_empty() and not _rear.is_empty():
			u.check(_rear.front() > _intercepts.back(), "rail distance separates the two patrols")
	if _frames:
		await _still("result")


func _check_depot() -> void:
	var distances: Array[float] = []
	var eye: Vector3 = player.eye_position()
	var space: PhysicsDirectSpaceState3D = player.get_world_3d().direct_space_state
	for order: Dictionary in mission._queue:
		if order["segment"] != &"depot":
			continue
		var target: Vector3 = order["pos"] + Vector3.UP
		var distance: float = eye.distance_to(target)
		distances.append(distance)
		var ray := PhysicsRayQueryParameters3D.create(eye, target, 1)
		ray.exclude = [player.get_rid()]
		u.check(distance >= 12.0 and distance <= 17.0, "opening sight distance")
		u.check(space.intersect_ray(ray).is_empty(), "clear view beside the wagon")
	u.check(distances.size() == 2, "two depot scouts outside the switch guard")
	u.data["depot_m"] = distances


func _reinforcement(actor: Node) -> void:
	match actor.get_meta(&"segment", &""):
		&"intercept":
			_intercepts.append(cart.progress_m)
		&"rear":
			_rear.append(cart.progress_m)


func _still(label: String) -> void:
	if not _saved.has(label):
		_saved[label] = true
		await u.screenshot(label)


func _defend(enemies: Array[Node3D]) -> void:
	# The field response is a dash, including for a telegraph that the
	# inherited campaign pilot would have met with a held guard.
	super._defend(enemies)
	if intent.block:
		intent.block = false
		intent.dodge = true


func _maybe_interact(lever: Node3D) -> void:
	if not lever.enabled or lever.used or intent.melee or intent.dodge:
		return
	# The navigation pilot accumulates both turns. Opposite full-rate
	# requests leave it facing neither the attacker nor the switch.
	# Give a reachable switch one turn and keep fighting outside reach.
	var prior_look: Vector2 = intent.look
	intent.look = Vector2.ZERO
	super._maybe_interact(lever)
	if not intent.interact and intent.look.is_zero_approx():
		intent.look = prior_look
	else:
		intent.fire = false
