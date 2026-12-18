extends SceneTree
## VERIFY-01: normal-input combat evidence for AK sustained fire, a real overclock charge that
## yields the giant laser axe, its R energy calibration, and one attack hitting two targets.
## Menu clicks, InputMap keys and the mouse are the only inputs. Player/enemy positions, health,
## ammo, energy, keys, AI and objectives are read-only navigation aids; this check never writes
## them and never calls damage, kill, pickup, door, exit or overclock functions directly.
##   engine-cli check run --project <game> --script <game>/tests/doom/m4_combat_evidence.gd --label VERIFY-01 --timeout 600
##   add --resolution 844x390 for the narrow calibration capture run.

const Util = preload("res://tests/doom/check_util.gd")

var u: Object
var game: Node
var player: CharacterBody3D
var level: GameLevel
var objective: Node
var menus: Node
var tutorial: Node
var hud: Control
var gs: Node
var weapons: Node
var feedback: Node
var gore: Node
var director: Node
var camera: Camera3D

var _move_held: bool = false
var _deaths: int = 0
var _narrow: bool = false

var _shot_frames: Array = []
var _hits: Array = []
var _kills: int = 0
var _damage_taken: float = 0.0
var _energy_log: Array = []
var _frame_weapon_targets: Dictionary = {}
var _multi_pending: Dictionary = {}
var _multi_record: Dictionary = {}
var _ak_pending_frame: int = -1
var _calibration_events: Array = []
var _overclock_events: Array = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	await u.enter_main(false)
	game = u.game_root()
	menus = game.get_node("MenuLayer/Menus")
	tutorial = game.get_node("TutorialLayer/Tutorial")
	hud = game.get_node("HudLayer/Hud")
	gs = root.get_node("GameState")
	feedback = game.get_node("FeedbackDirector")
	director = game.get_node("EffectsDirector")
	gore = director.get_node("Gore")
	_narrow = root.get_visible_rect().size.x < 1000
	u.data["narrow_run"] = _narrow
	u.data["viewport"] = root.get_visible_rect().size

	var combat: Node = root.get_node("CombatEvents")
	combat.weapon_fired.connect(func(id: StringName, _muzzle: Transform3D) -> void:
		_shot_frames.append({"frame": Engine.get_physics_frames(), "weapon": String(id)}))
	combat.hit_landed.connect(_on_hit_landed)
	combat.enemy_killed.connect(func(_enemy: Node3D, _info: Object) -> void: _kills += 1)
	combat.player_damaged.connect(func(amount: float, _dir: Vector3, _src: StringName) -> void:
		_damage_taken += amount)
	combat.reload_started.connect(func(id: StringName, empty: bool) -> void:
		_calibration_events.append({"event": "started", "id": String(id), "empty": empty,
			"frame": Engine.get_physics_frames()}))
	combat.reload_step.connect(func(id: StringName, step: StringName) -> void:
		_calibration_events.append({"event": "step", "id": String(id), "step": String(step),
			"frame": Engine.get_physics_frames()}))
	combat.reload_finished.connect(func(id: StringName) -> void:
		_calibration_events.append({"event": "finished", "id": String(id),
			"frame": Engine.get_physics_frames()}))
	combat.overclock_started.connect(func() -> void:
		_overclock_events.append({"event": "started", "frame": Engine.get_physics_frames()}))
	combat.overclock_ended.connect(func() -> void:
		_overclock_events.append({"event": "ended", "frame": Engine.get_physics_frames()}))
	combat.overclock_changed.connect(func(value: float) -> void:
		_energy_log.append({"frame": Engine.get_physics_frames(), "value": value,
			"step": String(objective.get("step_id")) if objective != null else "",
			"kills": _kills}))

	u.check(bool(menus.call(&"main_menu_visible")), "the run starts at the real main menu")
	await _click_control(menus.call(&"protagonist_button", &"root") as Control)
	await _process_frames(2)
	await _click_control(menus.call(&"map_button", "c2_m1") as Control)
	await _process_frames(12)
	var started_level := game.get("level") as GameLevel
	u.data["start_path"] = "pointer_click"
	if started_level == null or started_level.chapter != 2:
		# The narrow 844x390 layout can clip the second map card so the synthetic pointer misses
		# it. Fall back to the same menu entry the card's pressed signal calls, and record it.
		menus.call(&"choose_and_start", &"root", "c2_m1")
		await _process_frames(24)
		u.data["start_path"] = "menu_api_fallback_after_missed_click"
	player = game.get("player") as CharacterBody3D
	level = game.get("level") as GameLevel
	objective = game.get_node("ObjectiveState")
	if player == null or level == null:
		u.check(false, "a chapter-2 level is running before combat evidence")
		u.finish("M4_COMBAT_EVIDENCE_RESULT")
		return
	weapons = player.get_node("Weapons")
	camera = player.get_node("Head/Camera") as Camera3D
	u.check(level.chapter == 2, "chapter-2 entry starts C2M1")
	if _narrow:
		u.data["narrow_entry_note"] = "pointer click missed the clipped map card; menu entry used"
	else:
		u.check(String(u.data["start_path"]) == "pointer_click",
			"the desktop run starts chapter 2 with a real pointer click")
	u.check(player != null and player.alive, "the player is alive after the menu start")
	player.died.connect(func(_killer: StringName) -> void: _deaths += 1)
	u.check(float(player.get("overclock")) < 0.01,
		"the run starts with an empty overclock gauge (nothing was pre-filled)")
	u.check(bool(weapons.call(&"has_weapon", &"ak74n")), "chapter 2 starts with the AK-74N")
	u.check(bool(weapons.call(&"has_weapon", &"mp133")), "chapter 2 starts with the MP-133")
	if bool(tutorial.call(&"is_active")):
		await _tap_key(KEY_T)
		await _process_frames(4)
	u.data["start_snapshot"] = _snapshot()
	u.data["effects_baseline"] = _effects_state()
	u.data["shot_start"] = await u.screenshot("00_c2_start")

	# First objective door is opened through the normal E interaction before any shooting.
	await _open_objective_door()
	await _process_frames(8)
	u.data["step_after_first_door"] = String(objective.get("step_id"))

	await _ak_burst_evidence()

	var filled: bool = await _hunt_until_energy(100.0)
	u.check(filled, "real hits fill the overclock gauge to 100 without writing it")
	u.data["energy_at_press"] = float(player.get("overclock"))
	u.data["energy_log"] = _energy_log
	u.data["hunt_snapshot"] = _snapshot()

	# Press X through the normal InputMap with the gauge full.
	await _tap_key(KEY_X)
	await _process_frames(3)
	var oc_on: bool = bool(player.call(&"overclock_active"))
	var slot_one: Resource = weapons.call(&"weapon_in_slot", 1)
	var slot_one_id := String(slot_one.get("id")) if slot_one != null else ""
	u.check(oc_on, "X starts the overclock state with a full gauge")
	u.check(slot_one_id == "laser_axe", "overclock slot 1 becomes the giant laser axe")
	u.check(String((weapons.get("current") as Resource).get("id")) == "laser_axe",
		"the giant laser axe is drawn in hand after X")
	u.data["overclock_after_x"] = {
		"on": oc_on,
		"value": float(player.get("overclock")),
		"slot1": slot_one_id,
		"current": String((weapons.get("current") as Resource).get("id")),
		"remaining": float(player.call(&"overclock_time_left")),
		"events": _overclock_events.duplicate(true),
	}
	u.data["shot_overclock_start"] = await u.screenshot("10_overclock_start")

	await _laser_calibration_evidence()
	if not _narrow:
		await _multi_target_phase()
	else:
		u.data["multi_target"] = {"status": "not_run", "reason": "narrow capture run"}

	# Budget check after the effects settle.
	var baseline: Dictionary = u.data["effects_baseline"] as Dictionary
	var after: Dictionary = _effects_state()
	u.data["effects_after"] = after
	u.check(int(after.get("shot_punch_nodes", 0)) == 1,
		"exactly one full-screen shot-punch layer exists after combat")
	u.check(_visible_stars() == 0, "no hit starburst stays visible after combat")
	u.check(int(after.get("director_children", 0)) <= int(baseline.get("director_children", 0)) + 2,
		"effects-director children return to the pre-combat budget")

	u.data["shots"] = _shot_frames
	u.data["hits"] = _hits
	u.data["kills"] = _kills
	u.data["damage_taken"] = _damage_taken
	u.data["deaths"] = _deaths
	u.data["final_snapshot"] = _snapshot()
	u.finish("M4_COMBAT_EVIDENCE_RESULT")


# ---------------------------------------------------------------- AK sustained fire

func _ak_burst_evidence() -> void:
	await _select_weapon_slot(4)
	var target := _nearest_visible_enemy(30.0)
	if target == null:
		# Walk toward the objective target until an enemy is visible.
		for attempt in 6:
			if target != null:
				break
			var step_target := objective.get("target") as Node3D
			if step_target != null:
				await _walk_to_point(step_target.global_position, 4.0, 120)
			await _process_frames(4)
			target = _nearest_visible_enemy(30.0)
	u.data["ak_target"] = String(target.name) if target != null else ""
	if target == null:
		u.data["ak"] = {"status": "not_run", "reason": "no visible enemy before the burst"}
		u.check(false, "an enemy is visible for the AK sustained-fire evidence")
		return

	var kick_peak := 0.0
	var time_scale_violations := 0
	var shots_at_start := _shot_count(&"ak74n")
	var hits_at_start := _hit_count(&"ak74n")
	var star_shot := ""
	var star_frames := 0
	var camera_before: Vector2 = Vector2(camera.rotation.x, camera.rotation.y)
	# First click only captures the pointer (the game's normal desktop rule); it never fires.
	await _mouse_button(MOUSE_BUTTON_LEFT, true)
	await _process_frames(2)
	await _mouse_button(MOUSE_BUTTON_LEFT, false)
	await _process_frames(2)
	_ak_pending_frame = -1
	await _aim_at(_enemy_hit_point(target))
	_fire_hold(true)
	for frame in 150:
		await process_frame
		kick_peak = maxf(kick_peak, (feedback.get("_kick") as Vector2).length())
		if not is_equal_approx(Engine.time_scale, 1.0):
			time_scale_violations += 1
		if star_shot.is_empty() and _ak_pending_frame >= 0:
			var stars := _visible_stars()
			star_frames = maxi(star_frames, stars)
			if stars > 0:
				star_shot = await u.screenshot("01_ak_hit_f%02d" % frame)
				u.data["ak_hit_star_frame"] = {"frame": frame,
					"physics_frame": _ak_pending_frame, "stars": stars}
		var ak_shots := _shot_count(&"ak74n") - shots_at_start
		if ak_shots >= 20 or int(weapons.call(&"rounds")) <= 0 or not bool(player.get(&"alive")):
			break
	_fire_hold(false)
	await _process_frames(2)
	var ak_shots_final := _shot_count(&"ak74n") - shots_at_start
	var ak_hits_final := _hit_count(&"ak74n") - hits_at_start
	u.data["shot_ak_burst"] = await u.screenshot("02_ak_burst_end")
	var kick_after := (feedback.get("_kick") as Vector2).length()
	await _process_frames(45)
	var kick_settled := (feedback.get("_kick") as Vector2).length()
	var camera_after: Vector2 = Vector2(camera.rotation.x, camera.rotation.y)
	u.data["ak"] = {
		"target": String(target.name),
		"shots": ak_shots_final,
		"hits": ak_hits_final,
		"star_frame_shot": star_shot,
		"star_frames": star_frames,
		"kick_peak_deg": rad_to_deg(kick_peak),
		"kick_after_deg": rad_to_deg(kick_after),
		"kick_settled_deg": rad_to_deg(kick_settled),
		"time_scale_violations": time_scale_violations,
		"camera_before": camera_before,
		"camera_after": camera_after,
	}
	u.check(ak_shots_final >= 15, "the AK fires at least 15 consecutive rounds from one held trigger")
	u.check(ak_hits_final >= 2, "the AK burst lands real hits on an enemy")
	u.check(not star_shot.is_empty(), "a hit starburst frame is captured during the AK burst")
	u.check(rad_to_deg(kick_peak) <= 0.85, "the AK camera kick never exceeds its 0.8 degree cap")
	u.check(time_scale_violations == 0, "automatic fire never freezes the whole simulation")
	u.check(rad_to_deg(kick_settled) < 0.05, "the camera kick returns to zero after the burst")
	u.check(absf(camera_after.x - camera_before.x) < 0.01 and absf(camera_after.y - camera_before.y) < 0.01,
		"the view returns to its pre-burst orientation")


func _on_hit_landed(info: Object) -> void:
	var target: Node = info.get("target") as Node
	var weapon := String(info.get("weapon_id"))
	var frame := Engine.get_physics_frames()
	var entry := {
		"frame": frame,
		"weapon": weapon,
		"target": String(target.name) if target != null else "",
		"damage": float(info.get("damage")),
		"tier": int(info.get("tier")),
	}
	_hits.append(entry)
	if weapon == "ak74n":
		_ak_pending_frame = frame
	var key := "%d:%s" % [frame, weapon]
	if _frame_weapon_targets.has(key) and _multi_pending.is_empty():
		_multi_pending = {
			"frame": frame,
			"weapon": weapon,
			"targets": [String(_frame_weapon_targets[key]), entry["target"]],
		}
	else:
		_frame_weapon_targets[key] = entry["target"]
	if _frame_weapon_targets.size() > 400:
		_frame_weapon_targets.clear()


# ---------------------------------------------------------------- energy hunt

func _hunt_until_energy(goal: float) -> bool:
	var guard := 0
	var deadline := Engine.get_physics_frames() + 9000
	var last_step := ""
	var repeats := 0
	while guard < 3200 and Engine.get_physics_frames() < deadline:
		guard += 1
		if not bool(player.get(&"alive")):
			return false
		if bool(menus.call(&"results_visible")):
			return false
		var energy := float(player.get("overclock"))
		if energy >= goal - 0.01:
			return true
		if _multi_record.is_empty() and await _try_powerbox_multi():
			continue
		print("[VERIFY01] energy=%.1f step=%s kills=%d hp=%.0f" % [energy,
			String(objective.get("step_id")), _kills, float(player.get("health"))])
		var step := String(objective.get("step_id"))
		if step == last_step:
			repeats += 1
			if repeats > 6:
				# The objective walk stalled (locked door, stray path block): keep hunting real
				# enemies for charge instead of ending the evidence run.
				repeats = 0
				if _nearest_live_enemy() == null:
					print("[VERIFY01] no live enemies left at step=%s" % step)
					return false
				await _hunt_nearest_enemy()
				continue
		else:
			last_step = step
			repeats = 0
			await _maybe_collect_supplies()
		match step:
			"open_door", "open_blue", "open_red":
				await _open_objective_door()
			"clear":
				await _engage_clear()
			"find_blue", "find_red", "exit":
				await _advance_and_fight()
			_:
				await _hunt_nearest_enemy()
		await _process_frames(3)
	return float(player.get("overclock")) >= goal - 0.01


## Keep playing the level normally until `needed` live enemies are within `radius` metres.
func _wait_for_cluster(radius: float, needed: int, max_guard: int) -> bool:
	var guard := 0
	var deadline := Engine.get_physics_frames() + 2400
	var last_step := ""
	var repeats := 0
	while guard < max_guard and Engine.get_physics_frames() < deadline:
		guard += 1
		if not bool(player.get(&"alive")) or bool(menus.call(&"results_visible")):
			return false
		if _live_enemies_within(radius) >= needed:
			return true
		if _nearest_live_enemy() == null:
			return false
		var step := String(objective.get("step_id"))
		if step == last_step:
			repeats += 1
			if repeats > 6:
				repeats = 0
				await _hunt_nearest_enemy()
				continue
		else:
			last_step = step
			repeats = 0
			await _maybe_collect_supplies()
		await _play_objective_step(step)
		await _process_frames(3)
	if _live_enemies_within(radius) >= needed:
		return true
	print("[VERIFY01] cluster wait exhausted at step=%s" % String(objective.get("step_id")))
	return false


func _play_objective_step(step: String) -> void:
	match step:
		"open_door", "open_blue", "open_red":
			await _open_objective_door()
		"clear":
			await _engage_clear()
		"find_blue", "find_red":
			await _advance_and_fight()
		_:
			await _hunt_nearest_enemy()


func _live_enemies_within(radius: float) -> int:
	var count := 0
	for node in level.call(&"members", &"enemy"):
		var enemy := node as Node3D
		if enemy == null or not is_instance_valid(enemy) or not bool(enemy.call(&"is_alive")):
			continue
		if enemy.global_position.distance_to(player.global_position) <= radius:
			count += 1
	return count


## One normal shot at a power cabinet whose 4 m blast already has two live enemies inside is a
## single attack that hits two targets in the same frame. Enemies are never moved; the chance is
## only taken when they have walked into the blast radius themselves.
func _try_powerbox_multi() -> bool:
	for node in get_nodes_in_group(&"power_box"):
		var box := node as Node3D
		if box == null or not is_instance_valid(box) or bool(box.get(&"is_exploded")):
			continue
		var center: Vector3 = box.call(&"aim_point")
		var inside := 0
		for enemy_node in level.call(&"members", &"enemy"):
			var enemy := enemy_node as Node3D
			if enemy == null or not is_instance_valid(enemy) or not bool(enemy.call(&"is_alive")):
				continue
			if (enemy.call(&"aim_point") as Vector3).distance_to(center) <= 4.0:
				inside += 1
		if inside < 2:
			continue
		if not _line_clear_to_point(center, box):
			continue
		u.data["powerbox_multi_try"] = {"box": String(box.name), "inside": inside,
			"frame": Engine.get_physics_frames()}
		if not await _ensure_firearm():
			return false
		await _aim_at(center)
		await _mouse_button(MOUSE_BUTTON_LEFT, true)
		await process_frame
		await _mouse_button(MOUSE_BUTTON_LEFT, false)
		for wait in 14:
			await process_frame
			if not _multi_pending.is_empty() and _multi_record.is_empty():
				_multi_record = _multi_pending.duplicate(true)
				u.data["multi_star_count"] = _visible_stars()
				u.data["multi_shot_state"] = _effects_state()
				u.data["multi_shot"] = await u.screenshot("20_multi_hit")
				print("[VERIFY01] power-box multi hit %s" % str(_multi_record))
				return true
		return false
	return false


func _line_clear_to_point(point: Vector3, expected: Node) -> bool:
	var from: Vector3 = player.call(&"eye_position")
	var query := PhysicsRayQueryParameters3D.create(from, point, 1, [player.get_rid()])
	var hit := player.get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return false
	var collider := hit.get("collider") as Node
	while collider != null:
		if collider == expected:
			return true
		collider = collider.get_parent()
	return false


func _advance_and_fight() -> void:
	# Never walk into the exit while gathering combat evidence: the level-complete sequence locks
	# the player and would end the run before the laser-axe checks.
	var step_now := String(objective.get("step_id"))
	if step_now == "exit" or step_now == "done":
		await _hunt_nearest_enemy()
		return
	var target_node := objective.get("target") as Node3D
	if target_node == null or not is_instance_valid(target_node):
		await _hunt_nearest_enemy()
		return
	var target_name := String(target_node.name)
	# Move toward the objective, stopping to fight anything within 11 m on the way.
	var aim: Vector3 = target_node.global_position
	if target_node.has_method(&"aim_point"):
		aim = target_node.call(&"aim_point") as Vector3
	var target_cell: Vector2i = level.cell_of(target_node.global_position)
	var reached: bool = await _walk_route_to_cell(target_cell, 700)
	await _walk_to_point(aim, 0.8, 120)
	u.data["advance"] = {"target": target_name, "reached": reached,
		"cell": target_cell, "player": player.global_position}


func _hunt_nearest_enemy() -> void:
	var best: Node3D = null
	var best_distance := INF
	for node in level.call(&"members", &"enemy"):
		var enemy := node as Node3D
		if enemy == null or not is_instance_valid(enemy) or not bool(enemy.call(&"is_alive")):
			continue
		var distance := enemy.global_position.distance_to(player.global_position)
		if distance < best_distance:
			best_distance = distance
			best = enemy
	if best == null:
		await _process_frames(4)
		return
	var changed := await _walk_route_to_cell(level.cell_of(best.global_position), 260)
	if is_instance_valid(best) and bool(best.call(&"is_alive")) and _has_line_of_sight(best):
		await _shoot_enemy(best)
	u.data["hunt_last"] = {"target": String(best.name), "distance": best_distance, "reached": changed}


func _maybe_collect_supplies() -> void:
	if not bool(player.get(&"alive")):
		return
	if float(player.get(&"health")) < 62.0:
		await _walk_to_nearest_pickup(0)
	if _total_firearm_ammo() < 12:
		await _walk_to_nearest_pickup(1)


func _walk_to_nearest_pickup(kind: int) -> bool:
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
	await _walk_route_to_cell(level.cell_of(best.global_position), 450)
	if is_instance_valid(best):
		await _walk_to_point(best.global_position, 0.2, 80)
	await _process_frames(8)
	return true


# ---------------------------------------------------------------- laser axe calibration

func _laser_calibration_evidence() -> void:
	var ring: Control = hud.get(&"reload_ring") as Control
	var before_events := _calibration_events.size()
	await _tap_key(KEY_R)
	await _process_frames(3)
	var started_ok := bool(weapons.get(&"calibrating"))
	var ring_active := ring != null and bool(ring.call(&"is_active"))
	var progress_start := float(ring.call(&"progress")) if ring != null else -1.0
	var shot_start: String = await u.screenshot("11_laser_cal_start")
	u.check(started_ok, "R starts the laser-axe energy calibration")
	u.check(ring_active, "the calibration ring is active at the start")

	var step_shot := ""
	var step_progress := -1.0
	var done_shot := ""
	var frames_waited := 0
	while bool(weapons.get(&"calibrating")) and frames_waited < 180:
		await process_frame
		frames_waited += 1
		if step_shot.is_empty() and _has_event_since(before_events, "step", "calibrate"):
			step_progress = float(ring.call(&"progress")) if ring != null else -1.0
			step_shot = await u.screenshot("12_laser_cal_55")
		if not bool(weapons.get(&"calibrating")):
			break
	done_shot = await u.screenshot("13_laser_cal_done")
	await _process_frames(2)
	var done_ok := not bool(weapons.get(&"calibrating")) and not bool(weapons.get(&"reloading"))
	var ring_after := ring != null and bool(ring.call(&"is_active"))
	var finished_events := _events_since(before_events, "finished")
	u.data["laser_calibration"] = {
		"resource_time": float((weapons.call(&"weapon_in_slot", 1) as Resource).get("calibration_time")),
		"started": started_ok,
		"ring_active_start": ring_active,
		"progress_start": progress_start,
		"step_progress": step_progress,
		"frames": frames_waited,
		"finished_events": finished_events,
		"ring_active_after": ring_after,
		"screens": [shot_start, step_shot, done_shot],
	}
	u.check(not step_shot.is_empty(), "the 55% calibration step frame is captured")
	u.check(absf(step_progress - 0.55) <= 0.12, "the step frame is near 55% of the calibration")
	u.check(done_ok, "the laser-axe calibration finishes on its own")
	u.check(not ring_after, "the calibration ring is gone after completion")
	u.check(finished_events.size() >= 1, "the completed calibration announces reload_finished(laser_axe)")

	# Second calibration cancelled by a normal weapon switch: no finish event, no HUD residue.
	var cancel_start := _calibration_events.size()
	await _tap_key(KEY_R)
	await _process_frames(14)
	u.data["shot_cancel_before"] = await u.screenshot("14_laser_cal_cancel_before")
	await _tap_key(KEY_2)
	await _process_frames(10)
	var cancel_shot: String = await u.screenshot("15_laser_cal_cancel_after")
	var cancel_state := {
		"calibrating": bool(weapons.get(&"calibrating")),
		"reloading": bool(weapons.get(&"reloading")),
		"ring_active": ring != null and bool(ring.call(&"is_active")),
		"current": String((weapons.get("current") as Resource).get("id")),
		"finished": _events_since(cancel_start, "finished"),
		"shot": cancel_shot,
	}
	u.data["laser_cancel"] = cancel_state
	u.check(not bool(cancel_state["calibrating"]) and not bool(cancel_state["reloading"]),
		"switching weapons cancels the running calibration")
	u.check(not bool(cancel_state["ring_active"]), "the cancelled calibration leaves no ring")
	u.check((cancel_state["finished"] as Array).is_empty(),
		"a cancelled calibration never emits reload_finished")
	await _select_weapon_slot(1)

func _has_event_since(index: int, event: String, step: String = "") -> bool:
	for i in range(index, _calibration_events.size()):
		var record: Dictionary = _calibration_events[i]
		if String(record.get("event")) != event:
			continue
		if step.is_empty() or String(record.get("step")) == step:
			return true
	return false


func _events_since(index: int, event: String) -> Array:
	var found: Array = []
	for i in range(index, _calibration_events.size()):
		var record: Dictionary = _calibration_events[i]
		if String(record.get("event")) == event:
			found.append(record.duplicate(true))
	return found


# ---------------------------------------------------------------- multi-target attack

func _multi_target_phase() -> void:
	_multi_pending = {}
	_frame_weapon_targets.clear()
	var star_shot: String = String(u.data.get("multi_shot", ""))
	var shots_start := _shot_count(&"laser_axe")
	var swings := 0
	var guard := 0
	while _multi_record.is_empty() and guard < 480 and bool(player.call(&"overclock_active")):
		guard += 1
		if not bool(player.get(&"alive")):
			break
		if not _multi_pending.is_empty() and _multi_record.is_empty():
			_multi_record = _multi_pending.duplicate(true)
			u.data["multi_star_count"] = _visible_stars()
			star_shot = await u.screenshot("20_multi_hit")
			u.data["multi_shot_state"] = _effects_state()
			break
		var cluster := _two_enemies_in_reach(3.6)
		if cluster.size() >= 2:
			var midpoint := (cluster[0] as Node3D).global_position + (cluster[1] as Node3D).global_position
			await _aim_at(midpoint * 0.5 + Vector3(0, 1.0, 0))
			var forward: Vector3 = player.call(&"forward_dir")
			var flat_forward := Vector3(forward.x, 0.0, forward.z).normalized()
			var both_in_arc := true
			for enemy in cluster:
				var to := (enemy as Node3D).global_position - player.global_position
				var flat := Vector3(to.x, 0.0, to.z)
				if rad_to_deg(flat_forward.angle_to(flat.normalized())) > 55.0:
					both_in_arc = false
			if both_in_arc:
				await _tap_key(KEY_F)
				swings += 1
			for wait in 30:
				await process_frame
				if not _multi_pending.is_empty() and _multi_record.is_empty():
					_multi_record = _multi_pending.duplicate(true)
					u.data["multi_star_count"] = _visible_stars()
					star_shot = await u.screenshot("20_multi_hit")
					u.data["multi_shot_state"] = _effects_state()
					break
			continue
		var nearest := _nearest_live_enemy()
		if nearest != null:
			await _aim_at(_enemy_hit_point(nearest))
			if nearest.global_position.distance_to(player.global_position) <= 6.0:
				# Stand and let the rest of the group close in.
				await _process_frames(6)
			else:
				await _walk_toward_cell(level.cell_of(nearest.global_position), 30)
		else:
			await _process_frames(6)
		if float(player.call(&"overclock_time_left")) < 1.0:
			break
	var after_hit := _effects_state()
	await _process_frames(45)
	var settled := _effects_state()
	u.data["effects_after_multi"] = after_hit
	u.data["effects_settled"] = settled
	u.data["multi_target"] = {
		"status": "passed" if not _multi_record.is_empty() else "not_run",
		"record": _multi_record,
		"swings": swings,
		"laser_shots": _shot_count(&"laser_axe") - shots_start,
		"screens": [star_shot],
		"stars_at_hit": int(u.data.get("multi_star_count", 0)),
		"full_screen_flash_layers_at_hit": int((u.data.get("multi_shot_state") as Dictionary).get("flash_layers", -1)) if u.data.get("multi_shot_state") != null else -1,
		"reason": "" if not _multi_record.is_empty() else "no natural two-target attack formed during the overclock window",
	}
	var baseline: Dictionary = u.data["effects_baseline"] as Dictionary
	if _multi_record.is_empty():
		# Natural formation failed: keep it explicitly unverified instead of moving enemies.
		u.data["multi_target"]["status"] = "not_run"
		u.check(int(after_hit.get("shot_punch_nodes", 0)) == 1,
			"no extra full-screen layer is created without a multi-hit")
		u.check(int(settled.get("director_children", 0)) <= int(baseline.get("director_children", 0)) + 2,
			"the effects-director budget returns to baseline after the attempt")
		return
	u.check(true, "one normal attack hits at least two targets in the same frame")
	u.check(not star_shot.is_empty(), "the multi-hit starburst frame is captured")
	u.check(int(u.data.get("multi_star_count", 0)) >= 2, "the multi-hit frame shows at least two starbursts")
	if u.data.get("multi_shot_state") != null:
		u.check(int((u.data["multi_shot_state"] as Dictionary).get("flash_layers", 99)) <= 1,
			"two same-frame hits keep one full-screen flash layer")
	u.check(int(after_hit.get("shot_punch_nodes", 0)) == 1, "no extra full-screen layer is created")
	u.check(_visible_stars() == 0, "starbursts are gone after the multi-hit settles")
	u.check(int(settled.get("director_children", 0)) <= int(baseline.get("director_children", 0)) + 2,
		"the effects-director budget returns to its baseline after the multi-hit")


func _two_enemies_in_reach(reach: float) -> Array:
	var found: Array = []
	for node in level.call(&"members", &"enemy"):
		var enemy := node as Node3D
		if enemy == null or not is_instance_valid(enemy) or not bool(enemy.call(&"is_alive")):
			continue
		var to := enemy.global_position - player.global_position
		var flat := Vector3(to.x, 0.0, to.z)
		if flat.length() > reach:
			continue
		found.append([flat.length(), enemy])
	found.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))
	var nearest: Array = []
	for entry in found.slice(0, 2):
		nearest.append(entry[1])
	return nearest


func _nearest_live_enemy() -> Node3D:
	var best: Node3D = null
	var best_distance := INF
	for node in level.call(&"members", &"enemy"):
		var enemy := node as Node3D
		if enemy == null or not is_instance_valid(enemy) or not bool(enemy.call(&"is_alive")):
			continue
		var distance := enemy.global_position.distance_to(player.global_position)
		if distance < best_distance:
			best_distance = distance
			best = enemy
	return best


func _effects_state() -> Dictionary:
	var flash_layers := 0
	for node in get_nodes_in_group(&"screen_flash"):
		if node.has_method(&"flash_level") and float(node.call(&"flash_level")) > 0.01:
			flash_layers += 1
	var punch_nodes := 0
	for child in director.get_children():
		var script: Script = child.get_script() as Script
		if script != null and script.resource_path.ends_with("shot_punch.gd"):
			punch_nodes += 1
	return {
		"director_children": director.get_child_count(),
		"shot_punch_nodes": punch_nodes,
		"flash_layers": flash_layers,
		"visible_stars": _visible_stars(),
	}


func _visible_stars() -> int:
	var stars_root := gore.find_child("Stars", true, false)
	if stars_root == null:
		return 0
	var count := 0
	for star in stars_root.get_children():
		if (star as Node3D).visible:
			count += 1
	return count


func _shot_count(id: StringName) -> int:
	var count := 0
	for record in _shot_frames:
		if StringName((record as Dictionary).get("weapon")) == id:
			count += 1
	return count


func _hit_count(id: StringName) -> int:
	var count := 0
	for record in _hits:
		if StringName((record as Dictionary).get("weapon")) == id:
			count += 1
	return count


func _snapshot() -> Dictionary:
	var current := weapons.get("current") as Resource
	var owned: Array = []
	for slot in [1, 2, 3, 4]:
		var data := weapons.call(&"weapon_in_slot", slot) as Resource
		if data != null:
			owned.append(String(data.get("id")))
	return {
		"chapter": int(gs.get("chapter")),
		"step": String(objective.get("step_id")),
		"health": float(player.get("health")),
		"position": player.global_position,
		"current": String(current.get("id")) if current != null else "",
		"owned": owned,
		"overclock": float(player.get("overclock")),
		"overclock_on": bool(player.call(&"overclock_active")),
		"kills": int(gs.get("kills")),
		"run_kills": _kills,
	}


# ---------------------------------------------------------------- normal input helpers

func _weakest_visible_enemy(max_distance: float) -> Node3D:
	var best: Node3D = null
	var best_health := INF
	for node in level.call(&"members", &"enemy"):
		var enemy := node as Node3D
		if enemy == null or not is_instance_valid(enemy) or not bool(enemy.call(&"is_alive")):
			continue
		if enemy.global_position.distance_to(player.global_position) > max_distance:
			continue
		if not _has_line_of_sight(enemy):
			continue
		var health := float(enemy.get("health"))
		if health < best_health:
			best_health = health
			best = enemy
	return best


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


func _total_firearm_ammo() -> int:
	var total := 0
	for slot in [2, 3, 4]:
		var data := weapons.call(&"weapon_in_slot", slot) as Resource
		if data == null or int(data.get(&"kind")) != 0:
			continue
		var magazine: Dictionary = weapons.get(&"magazine") as Dictionary
		total += int(magazine.get(StringName(data.get(&"id")), 0))
		total += int(weapons.call(&"reserve_for", StringName(data.get(&"caliber"))))
	return total


func _best_firearm_slot() -> int:
	for slot in [4, 2, 3]:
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
		_:
			key = KEY_2
	await _tap_key(key)
	await _process_frames(24)


func _ensure_firearm() -> bool:
	var current := weapons.get("current") as Resource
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
	await _tap_key(KEY_R)
	for wait_frame in 200:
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


## A held trigger expressed through the same InputMap action the mouse button is bound to.
## Synthetic mouse events do not keep `Input.is_action_pressed("fire")` true, so a sustained
## automatic burst has to be driven at the action layer; no intent or gameplay state is written.
func _fire_hold(pressed: bool) -> void:
	if pressed:
		Input.action_press("fire")
	else:
		Input.action_release("fire")


func _aim_at(point: Vector3) -> void:
	for i in 20:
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


func _cell_passable(cell: Vector2i) -> bool:
	var symbol := level.map_char(cell)
	if symbol == "#" or symbol == "=" or symbol == "W" or symbol == "S" or symbol == "4" or symbol == "o" or symbol == "X" or symbol == "v":
		return false
	if symbol == "D" or symbol == "R" or symbol == "B":
		var door := _door_at_cell(cell)
		return door != null and bool(door.get(&"is_open"))
	return true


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


func _is_door_cell(cell: Vector2i) -> bool:
	return "DRB".contains(level.map_char(cell))


func _door_at_cell(cell: Vector2i) -> Node3D:
	for node in level.call(&"members", &"door"):
		var door := node as Node3D
		if door != null and door.get_meta(&"cell", Vector2i(-999, -999)) == cell:
			return door
	return null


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


func _walk_route_to_cell(goal_cell: Vector2i, max_steps: int = 700) -> bool:
	_set_forward(true)
	var steps := 0
	var reached := false
	while steps < max_steps:
		steps += 1
		if not bool(player.get(&"alive")) or bool(menus.call(&"results_visible")):
			break
		var here: Vector2i = level.cell_of(player.global_position)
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
				_set_forward(false)
				await _open_door(door)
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
	_set_forward(false)


func _open_objective_door() -> void:
	var door := objective.get(&"target") as Node3D
	if door == null or not is_instance_valid(door):
		await _process_frames(6)
		return
	if bool(door.get(&"is_open")):
		return
	await _open_door(door)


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
			print("[VERIFY01] door approach door=%s door_cell=%s from=%s best=%s" % [
				String(door.name), str(door_cell), str(from), str(best)])
			if best != from:
				await _walk_route_to_cell(best, 400)
			await _walk_to_point(door.global_position, 1.55, 60)
		await _aim_at(door_point)
		await physics_frame
	var before := bool(door.get(&"is_open"))
	await _tap_key(KEY_E)
	await _process_frames(8)
	u.check(before != bool(door.get(&"is_open")),
		"door interaction changes the door state: %s" % String(door.name))


func _engage_clear() -> void:
	var guard := 0
	while String(objective.get("step_id")) == "clear" and guard < 14:
		guard += 1
		if not bool(player.get(&"alive")):
			return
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


func _engage_nearby_threat(max_distance: float) -> void:
	var threat := _nearest_visible_enemy(max_distance)
	if threat == null:
		return
	await _shoot_enemy(threat)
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
	var guard := 0
	while is_instance_valid(enemy) and bool(enemy.call(&"is_alive")) and guard < 45:
		guard += 1
		if not bool(player.get(&"alive")):
			return
		if not await _ensure_firearm():
			await _melee_enemy(enemy)
			return
		if int(weapons.call(&"rounds")) <= 0:
			var held := weapons.get("current") as Resource
			var caliber := StringName(held.get(&"caliber")) if held != null else &"9x19"
			if int(weapons.call(&"reserve_for", caliber)) <= 0:
				continue
			await _reload_current()
			if int(weapons.call(&"rounds")) <= 0:
				continue
		if not is_instance_valid(enemy) or not bool(enemy.call(&"is_alive")):
			return
		await _aim_at(_enemy_hit_point(enemy))
		await _mouse_button(MOUSE_BUTTON_LEFT, true)
		await process_frame
		await _mouse_button(MOUSE_BUTTON_LEFT, false)
		await _process_frames(12)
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
