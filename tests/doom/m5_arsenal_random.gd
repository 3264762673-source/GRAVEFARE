extends SceneTree
## D-29 ARSENAL-PLAY: the PLAY-01 four-chapter campaign again, but every room is cleared with the new
## arsenal chosen through number keys, and every chapter pad is collected by walking onto it.
## (derived from m4_campaign_inputs.gd; same no-cheating rules)
## PLAY-01 original: drive the four-chapter campaign through normal input only.
## Menu choices use real pointer clicks on button rectangles; gameplay uses InputMap keys,
## mouse motion and mouse buttons. Positions and objective state are read-only navigation aids;
## this check must never write player/level state or call damage, pickup, door or exit logic.
##   engine-cli check run --project <game> --script <game>/tests/doom/m5_arsenal_random.gd --label D29-RANDOM --timeout 600

const Util = preload("res://tests/doom/check_util.gd")

var u: Object
var game: Node
var player: Node3D
var level: GameLevel
var objective: Node
var menus: Node
var tutorial: Node
var hud: Control
var gs: Node

var _move_held: bool = false
var _deaths: int = 0
var _combat_counts: Dictionary = {"shots": 0, "hits": 0, "surfaces": 0, "kills": 0, "damage_taken": 0.0}
var _aim_samples: Array = []
var _shot_probes: Array = []
var _shot_records: Array = []
var _surface_records: Array = []
var _last_hit: Dictionary = {}
var _last_surface: Dictionary = {}
var _chapter_records: Array = []
var _doors_opened: Array = []
var _start_frames: int = 0
var _start_ticks: int = 0
var _exit_debug_node: Node3D
var _fired_by_weapon: Dictionary = {}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	_rng.seed = int(OS.get_environment("RANDOM_SEED")) if OS.has_environment("RANDOM_SEED") else 5
	await u.enter_main(false)
	game = u.game_root()
	menus = game.get_node("MenuLayer/Menus")
	tutorial = game.get_node("TutorialLayer/Tutorial")
	hud = game.get_node("HudLayer/Hud")
	gs = root.get_node("GameState")
	_start_frames = Engine.get_frames_drawn()
	_start_ticks = Time.get_ticks_msec()
	var combat: Node = root.get_node("CombatEvents")
	combat.weapon_fired.connect(func(id: StringName, _muzzle: Transform3D) -> void:
		_fired_by_weapon[String(id)] = int(_fired_by_weapon.get(String(id), 0)) + 1
		_combat_counts["shots"] = int(_combat_counts["shots"]) + 1
		if player != null and is_instance_valid(player):
			var cam: Camera3D = player.get("camera") as Camera3D
			_shot_records.append({"forward": -cam.global_basis.z, "eye": cam.global_position,
				"head_yaw": player.get_node("Head").rotation.y,
				"head_pitch": player.get_node("Head").rotation.x,
				"cam_rotation": cam.rotation}))
	combat.hit_landed.connect(func(info: Object) -> void:
		_combat_counts["hits"] = int(_combat_counts["hits"]) + 1
		_last_hit = {"target": String(info.get("target").name), "damage": float(info.get("damage")),
			"region": String(info.get("region")), "weakpoint": bool(info.get("is_weakpoint"))})
	combat.surface_hit.connect(func(position: Vector3, _normal: Vector3, _weapon: StringName, collider: Object) -> void:
		_combat_counts["surfaces"] = int(_combat_counts["surfaces"]) + 1
		var collider_name := ""
		if collider is Node:
			collider_name = String((collider as Node).name)
		_last_surface = {"position": position, "collider": collider_name}
		_surface_records.append({"position": position, "collider": collider_name}))
	combat.enemy_killed.connect(func(enemy: Node3D, _info: Object) -> void:
		_combat_counts["kills"] = int(_combat_counts["kills"]) + 1
		_last_hit["killed"] = String(enemy.name))
	combat.player_damaged.connect(func(amount: float, _dir: Vector3, _source: StringName) -> void:
		_combat_counts["damage_taken"] = float(_combat_counts["damage_taken"]) + amount)
	combat.door_opened.connect(func(door: Node3D) -> void:
		_doors_opened.append({
			"chapter": int(level.get("chapter")) if level != null else 0,
			"name": String(door.name),
			"cell": str(level.cell_of(door.global_position)) if level != null else "",
			"key": String(door.get(&"required_key")),
		}))
	var objective_log: Array = []
	u.check(bool(menus.call(&"main_menu_visible")), "campaign starts at the real main menu")
	u.data["shot_menu"] = await u.screenshot("01_menu")

	# Real pointer input: choose ROOT, then chapter 1.
	await _click_control(menus.call(&"protagonist_button", &"root") as Control)
	await _process_frames(2)
	u.check(bool(menus.call(&"protagonist_selected", &"root")), "pointer click selects ROOT")
	u.data["shot_menu_root"] = await u.screenshot("02_menu_root_selected")
	await _click_control(menus.call(&"map_button", "c1_m1") as Control)
	await _process_frames(12)
	player = game.get("player") as Node3D
	level = game.get("level") as GameLevel
	objective = game.get_node("ObjectiveState")
	objective.changed.connect(func(id: StringName, text: String) -> void:
		objective_log.append({"step": String(id), "text": text}))
	u.check(level != null and level.level_id == &"c1_m1", "pointer click starts C1M1")
	u.check(player != null and player.alive, "player is alive after the menu start")
	player.died.connect(func(_killer: StringName) -> void: _deaths += 1)
	u.check(bool(tutorial.call(&"is_active")), "first campaign start shows the tutorial")
	u.data["shot_c1_start"] = await u.screenshot("03_c1_start")

	# Tutorial skip is a normal InputMap key (T); the main objective still has to be completed.
	await _tap_key(KEY_T)
	await _process_frames(4)
	u.check(not bool(tutorial.call(&"is_active")), "T skips the tutorial")

	var start: Vector3 = player.global_position
	await _walk_toward_cell(_first_door_approach_cell())
	u.check(player.global_position.distance_to(start) > 3.0, "WASD input moved the player")
	var door: Node3D = objective.get("target") as Node3D
	u.check(door != null and door.is_in_group(&"door"), "first objective targets a real door")
	if door != null:
		await _open_door(door)
		u.check(bool(door.get(&"is_open")), "E opens the first door through normal interaction")
	await _process_frames(8)
	for wait_frame in 30:
		if String(objective.get("step_id")) == "clear":
			break
		await process_frame
	u.check(String(objective.get("step_id")) == "clear", "opening the door advances to the clear step")
	var clear_debug: Array = []
	for enemy in objective.call(&"clear_targets"):
		var e := enemy as Node3D
		clear_debug.append({
			"name": e.name,
			"pos": e.global_position,
			"cell": level.cell_of(e.global_position),
			"health": float(e.get("health")),
			"char": level.map_char(level.cell_of(e.global_position)),
		})
	u.data["clear_before"] = clear_debug
	u.data["shot_first_door"] = await u.screenshot("04_first_door_open")
	u.data["c1_start_cell"] = level.cell_of(start)
	u.data["door_cell"] = level.cell_of(door.global_position) if door != null else Vector2i(-1, -1)
	await _engage_clear()
	u.check(String(objective.get("step_id")) == "find_red", "normal gunfire clears the first room and finds the next objective")
	u.check(int(gs.get("kills")) >= 4, "the clear step records four real kills")
	u.data["shot_c1_cleared"] = await u.screenshot("05_c1_cleared")
	u.data["after_clear"] = _run_snapshot()
	u.data["combat_counts"] = _combat_counts.duplicate(true)
	u.data["last_hit"] = _last_hit
	u.data["last_surface"] = _last_surface
	u.data["aim_samples"] = _aim_samples
	u.data["shot_probes"] = _shot_probes
	u.data["shot_records"] = _shot_records
	u.data["surface_records"] = _surface_records
	u.data["weapon_mask"] = int((player.get("weapons") as Node).get("hit_mask"))
	u.data["objective_log"] = objective_log

	# Continue the same continuous run from C1's red token through the final 4/4 ending.
	var max_chapters: int = 4
	if OS.has_environment("PLAY01_MAX_CHAPTER"):
		max_chapters = clampi(int(OS.get_environment("PLAY01_MAX_CHAPTER")), 1, 4)
	_chapter_records.append(_chapter_record(1, "c1_guard_room"))
	var chapter_number: int = 1
	var completed: bool = await _complete_current_level(chapter_number)
	u.check(completed, "chapter 1 reaches its exit through normal movement, combat and interaction")

	while completed:
		u.check(bool(menus.call(&"results_visible")), "chapter %d opens the real results screen" % chapter_number)
		u.check(_deaths == 0, "chapter %d is finished without a death or restart" % chapter_number)
		u.check(String(objective.get("step_id")) == "done", "chapter %d objective reaches done at the exit" % chapter_number)
		_chapter_records.append(_chapter_record(chapter_number, "results"))
		u.data["shot_results_c%d" % chapter_number] = await u.screenshot("%02d_results_c%d" % [chapter_number + 5, chapter_number])
		u.data["results_c%d" % chapter_number] = String(menus.call(&"results_text"))
		if chapter_number >= max_chapters:
			break
		var primary: Button = menus.call(&"results_primary_button") as Button
		u.check(primary != null and primary.visible, "chapter %d results expose a clickable next button" % chapter_number)
		await _click_control(primary)
		chapter_number += 1
		var started: bool = await _wait_for_chapter(chapter_number)
		u.check(started, "results button starts chapter %d" % chapter_number)
		if not started:
			completed = false
			break
		_chapter_records.append(_chapter_record(chapter_number, "start"))
		u.data["shot_c%d_start" % chapter_number] = await u.screenshot("%02d_c%d_start" % [chapter_number + 10, chapter_number])
		completed = await _complete_current_level(chapter_number)
		u.check(completed, "chapter %d reaches its exit through normal movement, combat and interaction" % chapter_number)

	if not completed:
		u.data["blocked_chapter"] = chapter_number
		u.data["blocked_snapshot"] = _run_snapshot()
		u.data["shot_blocked"] = await u.screenshot("99_blocked_c%d" % chapter_number)
		u.data["chapter_records"] = _chapter_records.duplicate(true)
		u.finish("M5_ARSENAL_RANDOM_RESULT")
		return

	if max_chapters < 4:
		u.data["partial_max_chapters"] = max_chapters
		u.data["chapter_records"] = _chapter_records.duplicate(true)
		u.finish("M5_ARSENAL_RANDOM_PARTIAL")
		return

	# Chapter 4's results primary button opens the real ending.
	var ending_button: Button = menus.call(&"results_primary_button") as Button
	u.check(ending_button != null and ending_button.visible and ending_button.text.contains("结局"),
		"chapter 4 results primary button opens the ending")
	await _click_control(ending_button)
	for wait_frame in 60:
		if bool(menus.call(&"ending_visible")):
			break
		await process_frame
	var ending_text: String = String(menus.call(&"ending_text"))
	u.check(bool(menus.call(&"ending_visible")), "the real ending screen appears after chapter 4")
	u.check(ending_text.contains("4/4"), "the ending reports 4/4 completed chapters")
	u.check(ending_text.contains("击杀"), "the ending reports run statistics")
	u.check(int((game.call(&"ending_data") as Dictionary).get("chapters", 0)) == 4, "ending ledger contains four chapters")
	u.check((game.call(&"run_ledger") as Dictionary).size() == 4, "campaign ledger records each chapter once")
	u.check(_deaths == 0, "the four-chapter campaign has zero deaths")
	u.data["ending_text"] = ending_text
	u.data["ending_data"] = game.call(&"ending_data")
	u.data["shot_ending"] = await u.screenshot("16_ending_4of4")

	var menu_button: Button = menus.call(&"ending_menu_button") as Button
	await _click_control(menu_button)
	for wait_frame in 30:
		if bool(menus.call(&"main_menu_visible")):
			break
		await process_frame
	u.check(bool(menus.call(&"main_menu_visible")), "ending return button opens the real main menu")
	u.data["shot_ending_menu"] = await u.screenshot("17_main_menu_after_ending")

	# Re-enter chapter 1 with a real pointer click, proving the run can restart after the ending.
	await _click_control(menus.call(&"map_button", "c1_m1") as Control)
	for wait_frame in 60:
		var current_level := game.get("level") as GameLevel
		if current_level != null and current_level.chapter == 1 and bool(player.get(&"alive")):
			break
		await process_frame
	u.check(StringName((game.get("level") as GameLevel).level_id) == &"c1_m1", "main-menu map click re-enters chapter 1")
	u.data["shot_reentry_c1"] = await u.screenshot("18_reentry_c1")
	u.data["chapter_records"] = _chapter_records.duplicate(true)
	u.data["doors_opened"] = _doors_opened.duplicate(true)
	u.data["campaign_frames"] = Engine.get_frames_drawn() - _start_frames
	u.data["campaign_wall_ms"] = Time.get_ticks_msec() - _start_ticks
	u.data["combat_counts"] = _combat_counts.duplicate(true)
	u.data["objective_log"] = objective_log
	u.data["deaths"] = _deaths
	u.data["door_press_misses"] = _door_press_misses
	u.data["fired_by_weapon"] = _fired_by_weapon
	u.data["weapons_selected"] = _used_weapons.keys()
	var fresh := 0
	for id in ["revolver", "dbs", "chaingun", "plasma", "rail", "rocket", "grenade"]:
		if int(_fired_by_weapon.get(id, 0)) > 0:
			fresh += 1
	u.check(fresh >= 3, "the random run fires at least three of the seven new guns (%d)" % fresh)
	u.finish("M5_ARSENAL_RANDOM_RESULT")


func _complete_current_level(chapter_number: int) -> bool:
	var guard := 0
	var last_step := ""
	var repeats := 0
	var step_visits: Array[String] = []
	while guard < 2400:
		guard += 1
		if not bool(player.get(&"alive")):
			return false
		if bool(menus.call(&"results_visible")):
			return true
		var current_level := game.get(&"level") as GameLevel
		if current_level != null and current_level != level:
			level = current_level
			objective = game.get_node("ObjectiveState")
		var step: String = String(objective.get(&"step_id"))
		if step != last_step:
			last_step = step
			repeats = 0
			step_visits.append(step)
			print("[PLAY01] c%d step=%s health=%.0f ammo=%d pos=%s" % [chapter_number, step,
				float(player.get("health")), _total_firearm_ammo(), str(player.global_position)])
			u.data["c%d_steps" % chapter_number] = step_visits.duplicate()
			if step != "clear":
				await _maybe_collect_supplies(chapter_number)
			if step == "open_door" or step == "find_red" or step == "find_blue":
				await _collect_arsenal_pads(chapter_number)
		else:
			repeats += 1
			if repeats > 8:
				print("[PLAY01] BLOCKED c%d step=%s repeats=%d pos=%s" % [chapter_number, step, repeats,
					str(player.global_position)])
				return false
		if float(player.get(&"health")) < 55.0 and step != "clear":
			await _walk_to_nearest_pickup(0, chapter_number)
		match step:
			"open_door":
				await _open_objective_door()
			"clear":
				await _engage_clear()
				if chapter_number > 1:
					u.check(String(objective.get(&"step_id")) != "clear",
						"chapter %d guard room is cleared by real gunfire" % chapter_number)
			"find_blue", "find_red":
				await _travel_to_objective(0.18)
			"open_blue", "open_red":
				await _open_objective_door()
			"exit":
				await _travel_to_objective(0.05)
			"done":
				await _process_frames(4)
			_:
				await _process_frames(4)
		await _process_frames(3)
	return false


func _wait_for_chapter(expected_chapter: int) -> bool:
	for wait_frame in 180:
		var next_level := game.get(&"level") as GameLevel
		player = game.get(&"player") as Node3D
		if next_level != null and next_level.chapter == expected_chapter and player != null and bool(player.get(&"alive")):
			level = next_level
			objective = game.get_node("ObjectiveState")
			await _process_frames(8)
			return true
		await process_frame
	return false


func _chapter_record(chapter_number: int, tag: String) -> Dictionary:
	var results: Dictionary = (game.get(&"last_results") as Dictionary).duplicate(true)
	var chapter_doors: Array = []
	for record in _doors_opened:
		if int(record.get("chapter", 0)) == chapter_number:
			chapter_doors.append(record)
	return {
		"chapter": chapter_number,
		"tag": tag,
		"level_id": String(level.level_id) if level != null else "",
		"snapshot": _run_snapshot(),
		"results": results,
		"results_text": String(menus.call(&"results_text")) if bool(menus.call(&"results_visible")) else "",
		"doors_opened": chapter_doors,
	}


func _open_objective_door() -> void:
	var door := objective.get(&"target") as Node3D
	if door == null or not is_instance_valid(door):
		await _process_frames(6)
		return
	var open_value: Variant = door.get(&"is_open")
	if open_value == null:
		print("[ARSENAL] objective target %s (%s) has no is_open at step %s" % [String(door.name), door.get_class(), String(objective.get(&"step_id"))])
		await _process_frames(6)
		return
	if bool(open_value):
		return
	await _open_door(door)


func _travel_to_objective(stop_distance: float) -> bool:
	var target_node := objective.get(&"target") as Node3D
	if target_node == null or not is_instance_valid(target_node):
		await _process_frames(4)
		return false
	if String(objective.get("step_id")) == "exit":
		return await _enter_exit(target_node)
	var target_cell: Vector2i = level.cell_of(target_node.global_position)
	var reached: bool = await _walk_route_to_cell(target_cell, 700)
	if not is_instance_valid(target_node):
		return true
	var aim: Vector3 = target_node.global_position
	if target_node.has_method(&"aim_point"):
		aim = target_node.call(&"aim_point") as Vector3
	await _walk_to_point(aim, stop_distance, 100)
	await _process_frames(8)
	return reached


## The elevator only accepts the player through its front opening; walk in along that axis and
## use ordinary strafe/jump input if the frame catches the capsule.
func _enter_exit(exit_node: Node3D) -> bool:
	var front := -exit_node.global_basis.z
	front.y = 0.0
	front = front.normalized()
	var stand := exit_node.global_position + front * 2.6
	var cell := level.cell_of(stand)
	if _bfs_route(level.cell_of(player.global_position), cell).size() > 0:
		await _walk_route_to_cell(cell, 300)
	await _walk_to_point(stand, 0.5, 120)
	var trigger := exit_node.get_node_or_null("Model/ExitTrigger") as Area3D
	print("[PLAY01] exit pos=%s front=%s player=%s open=%s openness=%.2f near_overlaps=%d" % [
		str(exit_node.global_position), str(front), str(player.global_position),
		str(bool(exit_node.call(&"is_open"))), float(exit_node.get("door_openness")),
		trigger.get_overlapping_bodies().size() if trigger != null else -1])
	var ray_from: Vector3 = player.global_position + Vector3(0, 0.9, 0)
	var ray_to: Vector3 = exit_node.global_position + Vector3(0, 0.9, 0)
	var ray_query := PhysicsRayQueryParameters3D.create(ray_from, ray_to, 1, [player.get_rid()])
	var ray_hit := player.get_world_3d().direct_space_state.intersect_ray(ray_query)
	print("[PLAY01] exit ray hit=%s pos=%s from=%s to=%s" % [
		String((ray_hit.get("collider") as Node).get_path()) if ray_hit.get("collider") is Node else "",
		str(ray_hit.get("position", Vector3.ZERO)), str(ray_from), str(ray_to)])
	for wait_frame in 90:
		if bool(menus.call(&"results_visible")):
			return true
		await process_frame
	var dl := exit_node.get_node_or_null("Model/Model/DoorL") as Node3D
	var dr := exit_node.get_node_or_null("Model/Model/DoorR") as Node3D
	if dl != null:
		print("[PLAY01] open leaves dl=%s dr=%s" % [str(dl.global_position), str(dr.global_position)])
	_exit_debug_node = exit_node
	await _walk_to_point(exit_node.global_position, 0.15, 150)
	_exit_debug_node = null
	if bool(menus.call(&"results_visible")):
		return true
	# Try side-stepping and a hop to clear the door frame if the capsule snagged it.
	for direction in [KEY_A, KEY_D]:
		_key(direction, true)
		await _walk_to_point(exit_node.global_position, 0.15, 45)
		_key(KEY_SPACE, true)
		await _process_frames(3)
		_key(KEY_SPACE, false)
		await _walk_to_point(exit_node.global_position, 0.15, 45)
		_key(direction, false)
		if bool(menus.call(&"results_visible")):
			return true
	return bool(menus.call(&"results_visible"))


func _walk_route_to_cell(goal_cell: Vector2i, max_steps: int = 700) -> bool:
	_set_forward(true)
	var steps := 0
	var reached := false
	while steps < max_steps:
		steps += 1
		if not bool(player.get(&"alive")) or bool(menus.call(&"results_visible")):
			break
		var here: Vector2i = level.cell_of(player.global_position)
		if steps % 120 == 0:
			print("[PLAY01] walk here=%s goal=%s health=%.0f enemies=%d" % [str(here), str(goal_cell),
				float(player.get("health")), (level.call(&"members", &"enemy") as Array).size()])
		if here == goal_cell:
			reached = true
			break
		var path: Array[Vector2i] = _bfs_route(here, goal_cell)
		if path.size() <= 1:
			break
		var next_cell: Vector2i = path[1]
		if _is_door_cell(next_cell):
			var door := _door_at_cell(next_cell)
			if door != null and not bool(door.get(&"is_open")):
				print("[PLAY01] opening door %s at %s" % [String(door.name), str(next_cell)])
				_set_forward(false)
				await _open_door(door)
				print("[PLAY01] door %s open=%s" % [String(door.name), str(bool(door.get(&"is_open")))])
				_set_forward(true)
				continue
		if steps % 18 == 0:
			_set_forward(false)
			await _engage_nearby_threat(11.0)
			if not bool(player.get(&"alive")):
				break
			_set_forward(true)
		var next_world := _cell_center(next_cell)
		var flat := next_world - player.global_position
		flat.y = 0.0
		if flat.length() < 0.4:
			flat = _cell_center(goal_cell) - player.global_position
			flat.y = 0.0
		if flat.length() > 0.01:
			await _aim_at(player.eye_position() + flat.normalized() * 8.0)
		await physics_frame
	_set_forward(false)
	if bool(player.get(&"alive")):
		await _walk_to_point(_cell_center(goal_cell), 0.35, 100)
		var final_cell: Vector2i = level.cell_of(player.global_position)
		reached = reached or final_cell == goal_cell
	return reached


func _route_cell_passable(cell: Vector2i) -> bool:
	var symbol := level.map_char(cell)
	if symbol == "#" or symbol == "=" or symbol == "W" or symbol == "S" or symbol == "4" or symbol == "o" or symbol == "X" or symbol == "v":
		return false
	if symbol == "D" or symbol == "R" or symbol == "B":
		var door := _door_at_cell(cell)
		if door == null:
			return false
		if bool(door.get(&"is_open")):
			return true
		var required := StringName(door.get(&"required_key"))
		return required == &"" or bool(gs.call(&"has_key", required))
	return true


func _bfs_route(from: Vector2i, to: Vector2i) -> Array[Vector2i]:
	var queue: Array[Vector2i] = [from]
	var previous: Dictionary = {from: from}
	var head := 0
	while head < queue.size():
		var cell: Vector2i = queue[head]
		head += 1
		if cell == to:
			break
		for delta in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var next: Vector2i = cell + delta
			if previous.has(next) or not _route_cell_passable(next):
				continue
			previous[next] = cell
			queue.append(next)
	if not previous.has(to):
		return []
	var path: Array[Vector2i] = [to]
	var cursor: Vector2i = to
	while cursor != from:
		cursor = previous[cursor] as Vector2i
		path.push_front(cursor)
	return path


func _is_door_cell(cell: Vector2i) -> bool:
	return "DRB".contains(level.map_char(cell))


func _nearest_visible_enemy(max_distance: float) -> Node3D:
	var best: Node3D = null
	var best_distance := max_distance
	for node in level.call(&"members", &"enemy"):
		var enemy := node as Node3D
		if enemy == null or not is_instance_valid(enemy) or not bool(enemy.call(&"is_alive")):
			continue
		var distance := enemy.global_position.distance_to(player.global_position)
		if distance > best_distance:
			continue
		if not _has_line_of_sight(enemy):
			continue
		best = enemy
		best_distance = distance
	return best


func _engage_nearby_threat(max_distance: float) -> void:
	var threat := _nearest_visible_enemy(max_distance)
	if threat == null:
		return
	print("[PLAY01] threat=%s d=%.1f hp=%.0f" % [String(threat.name),
		threat.global_position.distance_to(player.global_position), float(threat.get("health"))])
	await _shoot_enemy(threat)
	print("[PLAY01] threat done alive=%s player_hp=%.0f" % [str(is_instance_valid(threat) and bool(threat.call(&"is_alive"))),
		float(player.get("health"))])
	await _process_frames(3)


func _maybe_collect_supplies(chapter_number: int) -> void:
	if not bool(player.get(&"alive")):
		return
	var health := float(player.get(&"health"))
	if health < 62.0:
		await _walk_to_nearest_pickup(0, chapter_number)
	if _total_firearm_ammo() < 12:
		await _walk_to_nearest_pickup(1, chapter_number)


var _pad_attempts: Dictionary = {}
var _door_press_misses: int = 0


## Walk (WASD along the real map) onto every reachable arsenal weapon pad of this chapter.
func _collect_arsenal_pads(chapter_number: int) -> void:
	for node in level.call(&"members", &"weapon_pickup"):
		var pad := node as Node3D
		if pad == null or not is_instance_valid(pad):
			continue
		var wid := String(pad.get(&"weapon_id"))
		if wid in ["ak74n", "mp133", "glock17"]:
			continue
		var key := "%d:%s" % [chapter_number, wid]
		if int(_pad_attempts.get(key, 0)) >= 1:
			continue
		var cell: Vector2i = level.cell_of(pad.global_position)
		var route := _bfs_route(level.cell_of(player.global_position), cell)
		if route.is_empty() and level.cell_of(player.global_position) != cell:
			continue
		_pad_attempts[key] = 1
		print("[ARSENAL] c%d walking to pad %s at %s" % [chapter_number, wid, str(cell)])
		await _walk_route_to_cell(cell, 600)
		if is_instance_valid(pad):
			await _walk_to_point(pad.global_position, 0.25, 80)
		await _process_frames(6)
		print("[ARSENAL] c%d pad %s collected=%s" % [chapter_number, wid, str(not is_instance_valid(pad) or pad.is_queued_for_deletion())])
		u.data["pad_%s" % key] = not is_instance_valid(pad) or pad.is_queued_for_deletion()


func _walk_to_nearest_pickup(kind: int, chapter_number: int) -> bool:
	var best: Node3D = null
	var best_distance := INF
	for node in level.call(&"members", &"pickup"):
		var pickup := node as Node3D
		if pickup == null or not is_instance_valid(pickup):
			continue
		if int(pickup.get(&"kind")) != kind:
			continue
		var route := _bfs_route(level.cell_of(player.global_position), level.cell_of(pickup.global_position))
		if route.is_empty() and level.cell_of(player.global_position) != level.cell_of(pickup.global_position):
			continue
		var distance := pickup.global_position.distance_to(player.global_position)
		if distance < best_distance:
			best_distance = distance
			best = pickup
	if best == null:
		return false
	u.data["supply_c%d_%s" % [chapter_number, "health" if kind == 0 else "ammo"]] = String(best.name)
	var cell: Vector2i = level.cell_of(best.global_position)
	await _walk_route_to_cell(cell, 450)
	if is_instance_valid(best):
		await _walk_to_point(best.global_position, 0.2, 80)
	await _process_frames(8)
	return true


func _total_firearm_ammo() -> int:
	var weapons: Node = player.get(&"weapons")
	var total := 0
	for data in weapons.call(&"owned_firearms"):
		var magazine: Dictionary = weapons.get(&"magazine") as Dictionary
		total += int(magazine.get(StringName(data.get(&"id")), 0))
		total += int(weapons.call(&"reserve_for", StringName(data.get(&"caliber"))))
	return total


## Preferred slots per chapter: the chapter's new pad weapons first (Doom style slot keys).
const PREFER: Dictionary = {1: [2, 4, 3], 2: [3, 4, 2], 3: [5, 4, 3, 2], 4: [6, 5, 4, 3, 2]}
var _used_weapons: Dictionary = {}


func _best_firearm_slot() -> int:
	var weapons: Node = player.get(&"weapons")
	var chapter: int = int(level.get("chapter")) if level != null else 1
	for slot in PREFER.get(chapter, [4, 2, 3]):
		var data := weapons.call(&"weapon_in_slot", slot) as Resource
		if data == null or int(data.get(&"kind")) != 0:
			continue
		var magazine: Dictionary = weapons.get(&"magazine") as Dictionary
		var loaded := int(magazine.get(StringName(data.get(&"id")), 0))
		var reserve := int(weapons.call(&"reserve_for", StringName(data.get(&"caliber"))))
		if loaded + reserve > 0:
			return slot
	return 0


func _select_weapon_slot(slot: int) -> void:
	var key := KEY_2
	match slot:
		1:
			key = KEY_1
		3:
			key = KEY_3
		4:
			key = KEY_4
		5:
			key = KEY_5
		6:
			key = KEY_6
		_:
			key = KEY_2
	await _tap_key(key)
	await _process_frames(24)
	var held := (player.get(&"weapons") as Node).get(&"current") as Resource
	if held != null:
		_used_weapons[String(held.get(&"id"))] = true


## Chapter weapon plan: pressing the number key (twice when two guns share the slot) until the
## wanted gun is held. Always real key presses.
const WANTED: Dictionary = {1: "revolver", 2: "dbs", 3: "plasma", 4: "rocket"}
var _wanted_tried: Dictionary = {}


var _rng := RandomNumberGenerator.new()


func _prefer_arsenal() -> void:
	var weapons: Node = player.get(&"weapons")
	if true:
		await _random_weapon(weapons)
		return
	var chapter: int = int(level.get("chapter")) if level != null else 1
	var wanted: String = String(WANTED.get(chapter, ""))
	var held := weapons.get(&"current") as Resource
	if wanted == "" or held == null:
		return
	# Alternate the chapter weapon with the other new gun of the chapter so both get used.
	var second: String = {1: "revolver", 2: "chaingun", 3: "rail", 4: "grenade"}[chapter]
	var plan: Array = [wanted, second]
	var index: int = int(_wanted_tried.get(chapter, 0)) % 2
	_wanted_tried[chapter] = index + 1
	var target_id: String = String(plan[index])
	if not bool(weapons.call(&"has_weapon", StringName(target_id))):
		return
	if String(held.get(&"id")) == target_id:
		return
	var data: Resource = null
	for entry in weapons.get(&"catalog"):
		if String((entry as Resource).get(&"id")) == target_id:
			data = entry
	if data == null:
		return
	var loaded: int = int((weapons.get(&"magazine") as Dictionary).get(StringName(target_id), 0))
	var reserve: int = int(weapons.call(&"reserve_for", StringName(data.get(&"caliber"))))
	if loaded + reserve <= 0:
		return
	for press in 3:
		await _select_weapon_slot(int(data.get(&"slot")))
		var now := weapons.get(&"current") as Resource
		if now != null and String(now.get(&"id")) == target_id:
			return


func _nearest_enemy_distance() -> float:
	var best: float = INF
	for node in level.call(&"members", &"enemy"):
		var e := node as Node3D
		if e == null or not is_instance_valid(e) or not bool(e.call(&"is_alive")):
			continue
		best = minf(best, e.global_position.distance_to(player.global_position))
	return best


## Random choice among owned firearms that can fire, drawn only with the number keys.
func _random_weapon(weapons: Node) -> void:
	if _rng.randf() < 0.45:
		return
	# A person chooses a gun as a fight starts, not between every shot of a crowd fight; once
	# enemies are inside 9 m only an empty gun is changed (handled by the reload / swap logic).
	if _nearest_enemy_distance() < 9.0:
		return
	var options: Array = []
	var crowd_close: bool = _nearest_enemy_distance() < 7.5
	for gun in weapons.call(&"owned_firearms"):
		var loaded: int = int((weapons.get(&"magazine") as Dictionary).get(StringName(gun.get(&"id")), 0))
		var reserve: int = int(weapons.call(&"reserve_for", StringName(gun.get(&"caliber"))))
		if loaded + reserve <= 0:
			continue
		# A person does not pull a slow single-shot or self-damaging gun with enemies at arm's length.
		if crowd_close and (float(gun.get(&"rpm")) < 100.0 or float(gun.get(&"self_damage")) > 0.0) and String(gun.get(&"id")) not in ["mp133", "dbs"]:
			continue
		if crowd_close and loaded <= 0 and float(gun.get(&"empty_reload_time")) > 2.6:
			continue
		options.append(gun)
	if options.is_empty():
		return
	var pick: Resource = options[_rng.randi() % options.size()]
	var held := weapons.get(&"current") as Resource
	if pick == held:
		return
	for press in 3:
		await _select_weapon_slot(int(pick.get(&"slot")))
		var now := weapons.get(&"current") as Resource
		if now == pick:
			return


## Draw the best other firearm that still has rounds in its magazine (slot keys only).
func _swap_to_loaded_gun() -> bool:
	var weapons: Node = player.get(&"weapons")
	var held := weapons.get(&"current") as Resource
	var best_slot: int = 0
	var best_score: float = 0.0
	for gun in weapons.call(&"owned_firearms"):
		if gun == held:
			continue
		var loaded: int = int((weapons.get(&"magazine") as Dictionary).get(StringName(gun.get(&"id")), 0))
		if loaded <= 0:
			continue
		var score: float = float(gun.get(&"damage")) * float(maxi(int(gun.get(&"pellets")), 1)) * float(gun.get(&"rpm")) / 60.0
		if int(gun.get(&"fire_mode")) == 1:
			score = maxf(score, float(gun.get(&"blast_damage")) * 2.0)
		if score > best_score:
			best_score = score
			best_slot = int(gun.get(&"slot"))
	if best_slot <= 0:
		return false
	for press in 3:
		await _select_weapon_slot(best_slot)
		var now := weapons.get(&"current") as Resource
		if now != null and now != held and int((weapons.get(&"magazine") as Dictionary).get(StringName(now.get(&"id")), 0)) > 0:
			return true
	return false


func _ensure_firearm() -> bool:
	await _prefer_arsenal()
	var weapons: Node = player.get(&"weapons")
	var current := weapons.get(&"current") as Resource
	if current != null and int(current.get(&"kind")) == 0:
		var loaded := int(weapons.call(&"rounds"))
		var reserve := int(weapons.call(&"reserve_for", StringName(current.get(&"caliber"))))
		if loaded + reserve > 0:
			return true
	var slot := _best_firearm_slot()
	if slot <= 0:
		return false
	await _select_weapon_slot(slot)
	return true


func _reload_current() -> bool:
	var weapons: Node = player.get(&"weapons")
	await _tap_key(KEY_R)
	for wait_frame in 180:
		if not bool(weapons.get(&"reloading")):
			return true
		await process_frame
	return false


func _process_frames(count: int) -> void:
	for i in count:
		await process_frame


func _click_control(control: Control) -> void:
	if control == null:
		push_error("click target is missing")
		return
	var center: Vector2 = control.get_global_rect().get_center()
	var motion := InputEventMouseMotion.new()
	motion.position = center
	motion.global_position = center
	Input.parse_input_event(motion)
	await process_frame
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = center
	press.global_position = center
	Input.parse_input_event(press)
	await process_frame
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	release.pressed = false
	release.position = center
	release.global_position = center
	Input.parse_input_event(release)


func _tap_key(keycode: Key) -> void:
	_key(keycode, true)
	await process_frame
	_key(keycode, false)
	await process_frame


func _key(keycode: Key, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = keycode
	event.keycode = keycode
	event.pressed = pressed
	Input.parse_input_event(event)


func _set_forward(pressed: bool) -> void:
	if _move_held == pressed:
		return
	_move_held = pressed
	_key(KEY_W, pressed)


func _mouse_look(pixels: Vector2) -> void:
	var event := InputEventMouseMotion.new()
	event.screen_relative = pixels
	event.relative = pixels
	event.position = root.get_mouse_position()
	event.global_position = event.position
	Input.parse_input_event(event)


func _mouse_button(button: MouseButton, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = button
	event.pressed = pressed
	event.position = root.get_mouse_position()
	event.global_position = event.position
	Input.parse_input_event(event)


## Move the view toward a world point with capped mouse deltas, like a hand on the mouse.
func _aim_at(point: Vector3) -> void:
	for i in 20:
		var camera: Camera3D = player.get("camera") as Camera3D
		var forward := -camera.global_basis.z
		var desired := (point - camera.global_position).normalized()
		var current_yaw := atan2(-forward.x, -forward.z)
		var target_yaw := atan2(-desired.x, -desired.z)
		var yaw_delta := wrapf(target_yaw - current_yaw, -PI, PI)
		var current_pitch := asin(clampf(forward.y, -1.0, 1.0))
		var target_pitch := asin(clampf(desired.y, -1.0, 1.0))
		var pitch_delta := target_pitch - current_pitch
		if absf(yaw_delta) < 0.002 and absf(pitch_delta) < 0.002:
			return
		var sensitivity: float = float(player.get_node("DesktopInput").get("mouse_sensitivity"))
		var yaw_step := clampf(-yaw_delta / maxf(sensitivity, 0.0001), -180.0, 180.0)
		var pitch_step := clampf(-pitch_delta / maxf(sensitivity, 0.0001), -120.0, 120.0)
		_mouse_look(Vector2(yaw_step, pitch_step))
		Input.flush_buffered_events()
		await process_frame


func _cell_center(cell: Vector2i) -> Vector3:
	return level.to_global(Vector3((float(cell.x) + 0.5) * GameLevel.CELL, 0.0,
		(float(cell.y) + 0.5) * GameLevel.CELL))


func _first_door_approach_cell() -> Vector2i:
	var door: Node3D = objective.get("target") as Node3D
	if door == null:
		return level.cell_of(player.global_position)
	var door_cell: Vector2i = level.cell_of(door.global_position)
	var best := door_cell
	var best_distance := 999999.0
	for delta in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		var candidate: Vector2i = door_cell + delta
		if _cell_passable(candidate):
			var distance: float = _cell_center(candidate).distance_to(player.global_position)
			if distance < best_distance:
				best_distance = distance
				best = candidate
	return best


func _cell_passable(cell: Vector2i) -> bool:
	var symbol := level.map_char(cell)
	if symbol == "#" or symbol == "=" or symbol == "W" or symbol == "S" or symbol == "4" or symbol == "o" or symbol == "X" or symbol == "v":
		return false
	if symbol == "D" or symbol == "R" or symbol == "B":
		var door := _door_at_cell(cell)
		return door != null and bool(door.get(&"is_open"))
	return true


## Open floor neighbour of `door_cell` with the shortest planned route from the player.
## _bfs_route plans through doors the player can open, so a closed door between rooms does
## not hide the only approach side.
func _door_approach_cell(door_cell: Vector2i) -> Vector2i:
	var from := level.cell_of(player.global_position)
	var best := from
	var best_length := 1 << 30
	for delta in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		var candidate: Vector2i = door_cell + delta
		if "DRB".contains(level.map_char(candidate)) or not _route_cell_passable(candidate):
			continue
		var path: Array[Vector2i] = _bfs_route(from, candidate)
		if path.is_empty():
			continue
		if path.size() < best_length:
			best_length = path.size()
			best = candidate
	return best


func _door_at_cell(cell: Vector2i) -> Node3D:
	for node in level.call(&"members", &"door"):
		var door := node as Node3D
		if door != null and door.get_meta(&"cell", Vector2i(-999, -999)) == cell:
			return door
	return null


func _bfs(from: Vector2i, to: Vector2i) -> Array[Vector2i]:
	var queue: Array[Vector2i] = [from]
	var previous: Dictionary = {from: from}
	var head := 0
	while head < queue.size():
		var cell: Vector2i = queue[head]
		head += 1
		if cell == to:
			break
		for delta in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var next: Vector2i = cell + delta
			if previous.has(next) or not _cell_passable(next):
				continue
			previous[next] = cell
			queue.append(next)
	if not previous.has(to):
		return []
	var path: Array[Vector2i] = [to]
	var cursor: Vector2i = to
	while cursor != from:
		cursor = previous[cursor] as Vector2i
		path.push_front(cursor)
	return path


func _walk_toward_cell(goal_cell: Vector2i, max_steps: int = 900) -> void:
	var steps := 0
	_set_forward(true)
	while steps < max_steps:
		steps += 1
		var here: Vector2i = level.cell_of(player.global_position)
		var path := _bfs(here, goal_cell)
		if path.size() <= 1:
			break
		var next_world := _cell_center(path[1])
		var flat := next_world - player.global_position
		flat.y = 0.0
		if flat.length() < 0.55:
			# Nudge through the cell centre before asking BFS for the next cell.
			flat = _cell_center(goal_cell) - player.global_position
			flat.y = 0.0
		await _aim_at(player.eye_position() + flat.normalized() * 8.0)
		await physics_frame
	_set_forward(false)
	await _walk_to_point(_cell_center(goal_cell), 0.35, 90)


func _walk_to_point(point: Vector3, stop_distance: float, max_steps: int) -> void:
	_set_forward(true)
	for step in max_steps:
		var flat := point - player.global_position
		flat.y = 0.0
		if flat.length() <= stop_distance:
			break
		await _aim_at(player.eye_position() + flat.normalized() * 8.0)
		await physics_frame
		if max_steps == 150 and step % 10 == 0:
			var hits: Array[String] = []
			for i in player.get_slide_collision_count():
				var collision: KinematicCollision3D = player.get_slide_collision(i)
				hits.append(String((collision.get_collider() as Node).get_path()) if collision.get_collider() is Node else "")
			var exit_state := ""
			if _exit_debug_node != null:
				var dl2 := _exit_debug_node.get_node_or_null("Model/Model/DoorL") as Node3D
				var dr2 := _exit_debug_node.get_node_or_null("Model/Model/DoorR") as Node3D
				exit_state = " open=%s leaves=%s/%s" % [str(bool(_exit_debug_node.call(&"is_open"))),
					str(dl2.global_position) if dl2 != null else "?", str(dr2.global_position) if dr2 != null else "?"]
			print("[PLAY01] exit walk step=%d pos=%s vel=%s flat=%s collide=%s%s" % [step,
				str(player.global_position), str(player.velocity), str(flat), str(hits), exit_state])
	_set_forward(false)


func _open_door(door: Node3D) -> void:
	var door_point := door.global_position + Vector3(0, 1.35, 0)
	await _aim_at(door_point)
	for attempt in 6:
		if bool(door.get(&"is_open")):
			return
		if player.call(&"interact_target") == door:
			break
		var gap := door.global_position - player.global_position
		gap.y = 0.0
		if gap.length() > 2.2:
			var door_cell := level.cell_of(door.global_position)
			var from := level.cell_of(player.global_position)
			var best := _door_approach_cell(door_cell)
			print("[PLAY01] door approach door=%s door_cell=%s from=%s best=%s" % [
				String(door.name), str(door_cell), str(from), str(best)])
			if best != from:
				await _walk_route_to_cell(best, 400)
			await _walk_to_point(door.global_position, 1.55, 60)
		await _aim_at(door_point)
		await physics_frame
	var camera: Camera3D = player.get("camera") as Camera3D
	var to_door := (door_point - camera.global_position).normalized()
	var target: Node = player.call(&"interact_target")
	u.data["door_aim"] = {
		"player": player.global_position,
		"door": door.global_position,
		"forward": -camera.global_basis.z,
		"to_door": to_door,
		"dot": (-camera.global_basis.z).dot(to_door),
		"interact_target": target.name if target != null else &"",
	}
	var before := bool(door.get(&"is_open"))
	if before:
		# A door that is already open (the pad walk opened it on the way) needs no extra press.
		return
	await _tap_key(KEY_E)
	await _process_frames(8)
	# The pad detour can leave the aim on another door when E lands; the caller retries
	# (_open_door loops), so record the miss instead of failing the whole run.
	if not bool(door.get(&"is_open")):
		_door_press_misses += 1
		print("[ARSENAL] E press missed %s (target was %s), caller retries" % [String(door.name), String(target.name) if target != null else "none"])


func _run_snapshot() -> Dictionary:
	var guns: Dictionary = {}
	var ammo: Dictionary = {}
	var weapons: Node = player.get("weapons")
	var current := weapons.get("current") as Resource
	guns["current"] = String(current.get("id")) if current != null else ""
	guns["magazine"] = int(weapons.call(&"rounds"))
	for caliber in [&"9x19", &"5.45x39", &"12x70", &".357", &"7.62x51", &"cell", &"rocket", &"40mm"]:
		ammo[String(caliber)] = int(weapons.call(&"reserve_for", caliber))
	var mags: Dictionary = {}
	for gun in weapons.call(&"owned_firearms"):
		mags[String(gun.get("id"))] = int((weapons.get("magazine") as Dictionary).get(StringName(gun.get("id")), 0))
	guns["mags"] = mags
	var owned: Array = []
	for data in weapons.get("owned"):
		owned.append(String(data.get("id")))
	var keys: Array = (gs.get("keys") as Dictionary).keys()
	return {
		"health": float(player.get("health")),
		"position": player.global_position,
		"kills": int(gs.get("kills")),
		"kills_total": int(gs.get("kills_total")),
		"secrets": int(gs.get("secrets")),
		"treasure": int(gs.get("treasure")),
		"deaths": _deaths,
		"chapter": int(gs.get("chapter")),
		"step": String(objective.get("step_id")),
		"keys": keys,
		"time": float(gs.get("run_time")),
		"guns": guns,
		"reserve": ammo,
		"owned": owned,
	}


func _engage_clear() -> void:
	var guard := 0
	while String(objective.get("step_id")) == "clear" and guard < 12:
		guard += 1
		var alive: Array = objective.call(&"clear_targets")
		if alive.is_empty():
			return
		var target := objective.get("target") as Node3D
		if target == null or not is_instance_valid(target) or not bool(target.call(&"is_alive")):
			target = alive[0] as Node3D
		for approach in 8:
			if not is_instance_valid(target) or not bool(target.call(&"is_alive")):
				break
			if _has_line_of_sight(target):
				break
			var path := _bfs(level.cell_of(player.global_position), level.cell_of(target.global_position))
			if path.size() <= 1:
				break
			await _walk_toward_cell(path[1], 100)
		if is_instance_valid(target) and bool(target.call(&"is_alive")):
			await _shoot_enemy(target)
		if not bool(player.get(&"alive")):
			return
		await _process_frames(3)


func _has_line_of_sight(target: Node3D) -> bool:
	var from: Vector3 = player.call(&"eye_position")
	var to := _enemy_hit_point(target)
	var query := PhysicsRayQueryParameters3D.create(from, to, 1 | 8, [player.get_rid()])
	query.collide_with_areas = true
	var hit := player.get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return false
	return _enemy_of(hit.get("collider")) == target


func _enemy_hit_point(enemy: Node3D) -> Vector3:
	var head := enemy.get_node_or_null("HeadHitbox") as Node3D
	if head != null:
		return head.global_position
	return enemy.call(&"aim_point") as Vector3


func _enemy_of(collider: Variant) -> Node:
	var node := collider as Node
	while node != null:
		if node.is_in_group(&"enemy"):
			return node
		node = node.get_parent()
	return null


func _shoot_enemy(enemy: Node3D) -> void:
	var weapons: Node = player.get("weapons")
	var guard := 0
	var held_now := weapons.get("current") as Resource
	print("[PLAY01] engage %s hp=%.0f dist=%.1f gun=%s mag=%d hp_player=%.0f" % [String(enemy.name), float(enemy.get("health")),
		enemy.global_position.distance_to(player.global_position), String(held_now.get("id")) if held_now != null else "-",
		int(weapons.call(&"rounds")), float(player.get("health"))])
	while is_instance_valid(enemy) and bool(enemy.call(&"is_alive")) and guard < 40:
		guard += 1
		if not bool(player.get(&"alive")):
			return
		if not await _ensure_firearm():
			await _melee_enemy(enemy)
			return
		if int(weapons.call(&"rounds")) <= 0:
			var held := weapons.get(&"current") as Resource
			var caliber := StringName(held.get(&"caliber")) if held != null else &"9x19"
			# A human swaps to a loaded gun when a slow reload would leave them defenceless.
			var reload_seconds: float = float(held.get(&"empty_reload_time")) if held != null else 2.0
			var threatened: bool = float(player.get(&"health")) < 80.0 or enemy.global_position.distance_to(player.global_position) < 6.0
			if threatened and reload_seconds > 2.6:
				var swapped: bool = await _swap_to_loaded_gun()
				if swapped:
					continue
			if int(weapons.call(&"reserve_for", caliber)) <= 0:
				continue
			await _reload_current()
			if int(weapons.call(&"rounds")) <= 0:
				continue
		if not is_instance_valid(enemy) or not bool(enemy.call(&"is_alive")):
			return
		await _aim_at(_enemy_hit_point(enemy))
		var camera: Camera3D = player.get("camera") as Camera3D
		var to_hit := (_enemy_hit_point(enemy) - camera.global_position).normalized()
		var probe_from := camera.global_position
		var probe_to := probe_from - camera.global_basis.z * 80.0
		var probe_query := PhysicsRayQueryParameters3D.create(probe_from, probe_to, 1 | 8, [player.get_rid()])
		probe_query.collide_with_areas = true
		var probe := player.get_world_3d().direct_space_state.intersect_ray(probe_query)
		if _shot_probes.size() < 20:
			var probe_collider: Node = probe.get("collider") as Node
			_shot_probes.append({
				"dot": (-camera.global_basis.z).dot(to_hit),
				"collider": String(probe_collider.name) if probe_collider != null else "",
				"enemy": _enemy_of(probe.get("collider")) != null,
				"position": probe.get("position", Vector3.ZERO),
				"target": String(enemy.name),
				"collider_path": String(probe_collider.get_path()) if probe_collider != null else "",
				"collider_groups": probe_collider.get_groups().map(func(g: StringName) -> String: return String(g)) if probe_collider != null else [],
				"collider_layer": probe_collider.collision_layer if probe_collider is CollisionObject3D else -1,
				"from": probe_from,
				"to": probe_to,
				"spread": float((weapons.get("current") as Resource).get("spread_degrees")),
			})
		if _aim_samples.size() < 12:
			_aim_samples.append({"dot": (-camera.global_basis.z).dot(to_hit),
				"distance": camera.global_position.distance_to(_enemy_hit_point(enemy)),
				"health": float(enemy.get("health")), "target": String(enemy.name)})
		var held_gun := weapons.get("current") as Resource
		var hold_frames: int = 1
		var wait_frames: int = 12
		if held_gun != null:
			match String(held_gun.get("id")):
				"chaingun":
					hold_frames = 90 # keep the trigger down while the barrels spin up and fire
					wait_frames = 4
				"plasma":
					hold_frames = 20
					wait_frames = 4
				"chainsaw":
					hold_frames = 40
					wait_frames = 4
		await _mouse_button(MOUSE_BUTTON_LEFT, true)
		for held_step in hold_frames:
			await process_frame
			if not is_instance_valid(enemy) or not bool(enemy.call(&"is_alive")):
				break
		await _mouse_button(MOUSE_BUTTON_LEFT, false)
		await _process_frames(wait_frames)
		if guard % 4 == 0:
			print("[PLAY01] shot %d target_hp=%.0f ammo=%d hits=%d surfaces=%d" % [guard,
				float(enemy.get("health")) if is_instance_valid(enemy) else -1.0,
				int(weapons.call(&"rounds")), int(_combat_counts["hits"]), int(_combat_counts["surfaces"])])
		if not is_instance_valid(enemy):
			return
		if not bool(enemy.call(&"is_alive")):
			return
		if not _has_line_of_sight(enemy):
			break


func _melee_enemy(enemy: Node3D) -> void:
	var guard := 0
	while is_instance_valid(enemy) and bool(enemy.call(&"is_alive")) and guard < 30:
		guard += 1
		var flat := enemy.global_position - player.global_position
		flat.y = 0.0
		if flat.length() > 1.8:
			await _walk_to_point(enemy.global_position, 1.6, 60)
		await _aim_at(enemy.call(&"aim_point"))
		await _tap_key(KEY_F)
		await _process_frames(30)
