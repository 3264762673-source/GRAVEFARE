extends SceneTree
## Real level, movement intent, interaction ray, death, checkpoints and cart.
## Use route=wing for the optional counterweight. Test hits are deterministic
## so the route and recovery assertions do not depend on combat skill.

const Util = preload("res://tests/doom/check_util.gd")
var u: Util
var game: Node
var level: Node3D
var mission: Node
var player: CharacterBody3D
var film: Node
var intent: Object
var wing: bool
var saves: Array[StringName] = []
var completions: int = 0
var visits: Array[int] = []
var _frames: int = 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	wing = OS.get_cmdline_user_args().has("route=wing")
	u = Util.new(self)
	if u.out_dir.is_empty():
		u.out_dir = ProjectSettings.globalize_path("res://tmp/seven/dawn/" + ("wing" if wing else "yard"))
	DirAccess.make_dir_recursive_absolute(u.out_dir)
	await preload("res://tests/induction/film_audio.gd").enter(self, u)
	game = u.game_root()
	game.settings.can_save = false
	if DisplayServer.get_name() == "headless":
		game.open_main_menu()
	else:
		for frame in 900:
			if not game.boot_loading():
				break
			await process_frame
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	root.size = Vector2i(844, 390)
	game.touch.force_visible = true
	game.touch.safe_insets_override = Vector4(68, 0, 68, 24)
	await load("res://tests/seven/night_ticket.gd").open(game)
	await game.start_induction(5)
	level = game.level
	u.check(level != null and level.level_id == &"field_dawn" and level.chapter == 5, "First Light in slot five")
	if not u.failures.is_empty():
		await _end()
		return
	mission = level.get_node("Mission")
	film = level.get_node("Orders")
	player = game.player
	intent = player.intent
	mission.checkpoint_reached.connect(func(mark: StringName) -> void: saves.append(mark))
	mission.completed.connect(_completed)
	u.check(mission.stats["mission_id"] == &"field_dawn", "field stats")
	for item: String in ["FieldHit", "FieldDash", "GreyBlast", "FieldSound", "FieldScore",
			"FieldWarning", "FieldQuality", "FieldShards", "RuntimeMonsterPrewarm", "LoadStager"]:
		u.check(level.has_node(item), "field node " + item)
	await _order(50)
	if u.failures.is_empty():
		await _cross()
	if u.failures.is_empty():
		await _operate()
	if u.failures.is_empty():
		await _leave()
	await _end()


func _completed(report: Dictionary) -> void:
	completions += 1
	u.data["ending"] = report


func _end() -> void:
	u.data["route"] = "wing" if wing else "yard"
	u.data["walk_frames"] = _frames
	u.data["saves"] = saves
	u.data["orders"] = visits
	game.open_main_menu()
	for frame in 8:
		await process_frame
	if AudioServer.get_driver_name() == "Dummy" and not OS.get_cmdline_user_args().has("film_audio=on"):
		game.queue_free()
		await preload("res://tests/induction/film_audio.gd").release_mix(self)
	u.finish("DAWN_ROUTE_RESULT")


func _order(number: int) -> void:
	if number == 53:
		await _last_seat()
		return
	for tick in 120:
		if mission.step == number and film.index == number:
			break
		await physics_frame
	u.check(mission.step == number and film.index == number, "field order %d" % number)
	visits.append(number)
	var clock: float = mission.stats.time
	var opening: float = mission.bridge.progress()
	var control := true
	player.set_input_owner(&"script")
	player.invulnerable = true
	intent.clear()
	for tick in 10:
		await physics_frame
		if film.active or paused or root.get_camera_3d() != player.camera:
			control = false
	u.check(control and game.touch.field_mode and game.touch.visible, "live control %d" % number)
	u.check(not film.transmission.current_key().is_empty() and mission.stats.time > clock,
			"radio and gameplay run together %d" % number)
	if number == 51:
		u.check(level.get_node("DepartureClock/Windows").multimesh.visible_instance_count > 1,
				"the register turns on the driver's cue")
	if number == 52:
		u.check(mission.bridge.progress() > opening, "bridge moves during the tower call")
	u.check(completions == 0 and not mission.finished_run, "no credit before the final cut")
	await _shot("order_%d" % number)


func _last_seat() -> void:
	for frame in 220:
		if film.active and not film.preparing and film.elapsed > 0.34:
			break
		await process_frame
	u.check(film.active and film.index == 53 and paused, "final roll call holds play")
	if not film.active:
		return
	visits.append(53)
	var clock: float = mission.stats.time
	var at: float = mission.cart.progress_m
	var opening: float = mission.bridge.progress()
	u.check(not game.touch.visible and root.get_camera_3d() != player.camera, "coach owns the view")
	u.check(completions == 0 and not mission.finished_run, "credit held until the reply")
	await _shot("order_53")
	if wing:
		film.skip()
	else:
		# The last seat is a continuous take. Follow the actual clock so a
		# revised line length cannot cause a false early or late light.
		var road: Node3D = level.get_node("DepartureRoad")
		var south: MultiMesh = road.get_node("Passage/SouthGlass").multimesh
		var window: ShaderMaterial = road.get_node("Passage/SouthGlass").material_override
		var light: OmniLight3D = road.get_node("LastPane")
		var lit_at := -1.0
		var bright_at := -1.0
		var rising := false
		var waiting := true
		var response := false
		for tick in 2400:
			await process_frame
			if not film.active:
				break
			var amount: float = window.get_shader_parameter(&"answer")
			if film.elapsed < road.answer_seconds:
				waiting = waiting and south.visible_instance_count == 23
				waiting = waiting and is_zero_approx(light.light_energy) and is_zero_approx(amount)
			elif south.visible_instance_count == 24:
				if lit_at < 0.0:
					lit_at = film.elapsed
					response = film._beat != null and film._beat.id == "fortyeight"
				if amount > 0.0 and amount < 1.0:
					rising = rising or is_equal_approx(amount * 1.5, light.light_energy)
				if is_equal_approx(amount, 1.0) and bright_at < 0.0:
					bright_at = film.elapsed
					u.check(completions == 0 and is_equal_approx(light.light_energy, 1.5), "reply before report")
					await _shot("present")
		u.check(waiting and response and rising, "last pane and light rise on the reply")
		u.check(absf(lit_at - road.answer_seconds) < .1
				and absf(bright_at - road.answer_seconds - road.light_seconds) < .1, "pane timing")
		u.data["pane_light"] = [lit_at, bright_at]
	await u.frames(5)
	u.check(clock == mission.stats.time and at == mission.cart.progress_m
			and opening == mission.bridge.progress(), "simulation held through final handoff")
	u.check(not film.active and root.get_camera_3d() == player.camera, "last seat releases its camera")


func _cross() -> void:
	await u.frames(90)
	u.check(level.get_node("LoadStager").is_done(), "load stager drained")
	u.check(mission.current_step() == &"m5_core" and not mission.has_checkpoint(), "cradle first")
	u.check(level.get_node("DepartureClock/PassengerGlass").multimesh.visible_instance_count == 47,
			"one unlit window on the dial")
	u.check(mission.objective_info()["target"] == level.get_node("DawnMarks/Yard"), "visible ramp at fork")
	await _shot("overlook")
	_clear()
	if wing:
		await _walk(-18, 26)
		await _walk(-18, 17)
		u.check(mission.objective_info()["target"] == mission.brake, "optional route stays on the gallery")
		await _shot("gallery")
		_clear()
		await _walk(-18, -16.1)
		await _use(mission.brake)
		u.check(mission.brake_used and mission.stats["counterweight"], "optional brake")
		await _walk(-19.8, -16.1)
		await _walk(-19.8, -21.1)
		await _walk(-12, -21.1)
		await _walk(-12, -3.65)
		await _walk(-8.3, -3.65)
	else:
		await _walk(3, 25)
		await _walk(3, 9)
		u.check(mission.objective_info()["target"] == level.get_node("DawnMarks/CurveRight"), "turn before fountain")
		await _shot("yard")
		await _walk(-2.6, 8.7)
		u.check(mission.objective_info()["target"] == level.get_node("DawnMarks/FountainLeft"), "opposite rim works")
		await _walk(-2.6, 0.1)
	await _walk(-1.48, -4.63)
	if not u.failures.is_empty():
		return
	_look(mission.socket.aim_point())
	await _shot("cradle")
	await _use(mission.socket)
	await _order(51)
	u.check(mission.socket.used and mission.core_loaded and mission.headlights.visible, "voices aboard")
	u.check(mission.stats["core_route"] == ("wing" if wing else "yard"), "route recorded")
	u.check(not mission.lever.enabled and not mission.brake.enabled, "locks during east alert")
	u.check(saves == [&"core"], "one cradle checkpoint")
	await _respawn()
	u.check(not mission.lever.enabled and mission.socket.used and mission.brake_used == wing, "cradle recovery")
	u.check(mission.segment_alive(&"yard") + mission.segment_alive(&"wing") == 0, "spent opening stays spent")
	await u.frames(250)
	u.check(mission.segment_alive(&"lever") == 4 and mission.queued_count() == 0, "one real guard squad")
	u.check(not mission.lever.interact(player), "locked lever refuses")
	await _shot("guard")
	_clear()
	await u.frames(14)
	u.check(mission.lever.enabled, "real guard defeat unlocks lever")


func _operate() -> void:
	await _walk(-1.4, -3.57)
	await _walk(9.4, -3.57)
	await _walk(10.5, -9.2)
	await _walk(11, -18.76)
	if not u.failures.is_empty():
		return
	_look(mission.lever.aim_point())
	await _shot("lever")
	await _use(mission.lever)
	await _order(52)
	u.check(saves == [&"core", &"bridge"], "only two checkpoints")
	var start: float = mission.stats["lever_at"]
	for tick in 540:
		if mission.bridge_down:
			break
		await physics_frame
	var duration: float = float(mission.stats["time"]) - start
	u.data["lower_seconds"] = duration
	u.check(absf(duration - (4.6 if wing else 7.8)) < 0.22, "bridge uses route time")
	u.check(mission.bridge_down and mission.bridge.is_open(), "lowering finished")
	var ray := PhysicsRayQueryParameters3D.create(Vector3(0, 3, -29), Vector3(0, -3, -29), 1)
	var contact: Dictionary = player.get_world_3d().direct_space_state.intersect_ray(ray)
	u.check(not contact.is_empty() and absf(contact["position"].y) < 0.32, "bridge supports a crossing")
	await _respawn()
	u.check(mission.bridge_down and mission.lever.used and mission.brake_used == wing, "bridge recovery")
	u.check(not mission.departed and mission.cart.progress_m == mission.cart.start_progress_m, "train resets")
	u.check(mission._fired.has(&"flank") == wing, "counterweight catches the flank shutter")
	await u.frames(76)
	u.check(mission.segment_alive(&"lever") == 0 and mission.segment_alive(&"horde") >= 4, "arrival across the bridge")


func _leave() -> void:
	await _walk(10, -8.5)
	await _walk(9.3, -3.5)
	await _walk(0, -3.7)
	await _walk(0, -7.02)
	if not u.failures.is_empty():
		return
	await u.frames(24)
	u.check(mission.is_aboard() and mission.board_time > 0.0, "rear deck hold begins")
	await _shot("boarding")
	await _walk(0, -5.88)
	u.check(not mission.departed and mission.board_time == 0, "leaving cancels the hold")
	await _walk(0, -7.02)
	for tick in 200:
		if mission.departed:
			break
		await physics_frame
	u.check(mission.departed and player.invulnerable and mission.alive_at_departure > 0, "escape with pursuers")
	if not mission.departed:
		return
	u.check(level.get_node("DepartureClock/Windows").multimesh.visible_instance_count == 48, "last light belongs to Seven")
	var south: MultiMesh = level.get_node("DepartureRoad/Passage/SouthGlass").multimesh
	u.check(south.visible_instance_count == 23, "the last gallery window waits for Seven")
	await u.frames(90)
	player.global_position += Vector3(3.0, 0.6, 0)
	await u.frames(58)
	u.check(mission.is_aboard() and mission.cart.is_running(), "safety catch resumes the same train")
	var collapse: bool = false
	for tick in 1360:
		if film.active:
			break
		if not collapse and mission.bridge_fallen and mission.leaf.progress() > 0.63:
			collapse = true
			_look(Vector3(0, 0.2, -28))
			await _shot("bridge_fall")
		await physics_frame
	u.check(collapse and mission.bridge_fallen and mission.leaf.collision_layer == 0, "bridge falls behind Seven")
	await _order(53)
	u.check(south.visible_instance_count == 24, "reply lights the last window even on skip")
	u.check(completions == 1 and mission.finished_run and game.last_results.get("won", false), "final completion once")
	u.check(visits == [50, 51, 52, 53] and saves == [&"core", &"bridge"], "no repeated orders or checkpoints")


func _walk(x: float, z: float) -> void:
	if not u.failures.is_empty():
		return
	for tick in 540:
		var offset := Vector3(x - player.global_position.x, 0, z - player.global_position.z)
		if offset.length() < 0.075:
			break
		if tick % 12 == 0:
			_clear(2.1)
		player.rotation.y = atan2(-offset.x, -offset.z)
		intent.move = Vector2(0, clampf(offset.length() * 1.35, 0.22, 1.0))
		_frames += 1
		await physics_frame
	intent.move = Vector2.ZERO
	await u.frames(4)
	var distance: float = Vector2(x - player.global_position.x, z - player.global_position.z).length()
	u.check(distance < 0.28, "walk to %.2f, %.2f reached %s" % [x, z, str(player.global_position)])


func _look(point: Vector3) -> void:
	var dir: Vector3 = point - player.eye_position()
	player.rotation.y = atan2(-dir.x, -dir.z)
	player.pitch = atan2(dir.y, Vector2(dir.x, dir.z).length())
	player.head.rotation.x = player.pitch


func _use(target: Node3D) -> void:
	_look(target.aim_point())
	await u.frames(3)
	u.check(player.interact_target() == target, "live interaction ray " + target.name)
	intent.interact = true
	await u.frames(4)


func _respawn() -> void:
	player.invulnerable = false
	player.take_damage(9999.0, player.global_position + Vector3.FORWARD, &"test")
	await u.frames(10)
	u.check(not player.alive, "death at checkpoint")
	game.continue_from_checkpoint()
	await u.frames(8)
	player = game.player
	intent = player.intent
	player.invulnerable = true
	player.set_input_owner(&"script")
	u.check(player.alive and not paused and not film.active, "checkpoint returns control")


func _clear(radius: float = INF) -> void:
	for actor: Node3D in mission.encounters.get_children():
		if not actor.has_method(&"is_alive") or not actor.is_alive():
			continue
		if actor.global_position.distance_to(player.global_position) > radius:
			continue
		var hit: Object = (load("res://game/core/hit_info.gd") as Script).new()
		hit.attacker = player
		hit.target = actor
		hit.damage = 99999.0
		hit.weapon_id = &"bolter"
		hit.direction = Vector3.FORWARD
		(load("res://game/core/combat_rules.gd") as Script).call(&"resolve", hit)


func _shot(label: String) -> void:
	if OS.get_cmdline_user_args().has("dawn_shots=1"):
		await u.screenshot(label)
