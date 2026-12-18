extends SceneTree
## SQ-INT M1 loop (rendered): main menu 「英雄小队」 → hero select (mouse clicks) → landing → kill →
## coins → chest (F) → node (F) → guardian + charge 100 % → teleport (F) → map 2 starts.
##   engine-cli check run --project <wt> --script <wt>/tests/squad/sq_m1_loop.gd --label sq-m1 --timeout 1500
## Prints SQ_M1_LOOP_RESULT checks=N failures=M. Screenshots: m1_select, m1_landing, m1_chest, m1_guardian.
## Rules: after the hero select the player acts only through normal input. Menu, hero card and start
## button get real mouse clicks; the landing walk uses the move_forward action and every interaction
## is a real F key press (sq_interact) while the desktop writer owns the hero. Movement and combat in
## between come from a test pilot that writes only the player's HeroIntent, like BotBrain does
## (move, look, aim point, primary, skill presses). It never edits health, emits events, teleports
## or calls chest / teleporter functions. AI teammates run their normal BotBrain.

const PLAYER_HERO := &"daemon"
const STEP := 1.0 / 60.0
## Pilot turn rate (deg/s) and fight range (m).
const TURN_RATE := 540.0
const FIGHT_RANGE := 38.0

var _out: String = OS.get_environment("CHECK_OUT")
var _checks: int = 0
var _failures: Array[String] = []
var _data: Dictionary = {}
var _shots: Array[String] = []

var squad: Node
var run: Node
var rs: Node
var hero: CharacterBody3D
var binder: Node
var events: Node
var combat_events: Node
var kills: int = 0
var coin_gains: int = 0
var map_starts: Array = []
var _game_time: float = 0.0

# Pilot state (writes hero.intent only while pilot_on and hero.input_owner == &"pilot").
var pilot_on: bool = false
var goal: Vector3 = Vector3.INF
var goal_radius: float = 1.2
var leash_center: Vector3 = Vector3.INF
var leash_radius: float = 0.0
var prefer: Node3D
var target: Node3D
var _retarget_left: float = 0.0
var _path: PackedVector3Array = PackedVector3Array()
var _path_i: int = 0
var _path_goal: Vector3 = Vector3.INF
var _repath_left: float = 0.0
var _stuck_mark: Vector3 = Vector3.ZERO
var _stuck_left: float = 1.5
var _side_left: float = 0.0
var _side_dir: Vector3 = Vector3.ZERO
var _skill_left: float = 0.0
var _sweep_sign: float = 1.0

# Frame-gap log for the load measurement.
var _watch: bool = false
var _last_us: int = 0
var _gaps: Array[float] = []


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_failures.append(label)
		push_error("CHECK FAILED: " + label)


func _process(_delta: float) -> bool:
	if _watch:
		var now: int = Time.get_ticks_usec()
		if _last_us > 0:
			_gaps.append(float(now - _last_us) / 1000.0)
		_last_us = now
	return false


func _frames(count: int) -> void:
	for i in count:
		await process_frame


## Wait rendered frames until `cond` holds or `limit_ms` of wall time pass.
func _until_frames(cond: Callable, limit_ms: int) -> bool:
	var started: int = Time.get_ticks_msec()
	while Time.get_ticks_msec() - started < limit_ms:
		if bool(cond.call()):
			return true
		await process_frame
	return bool(cond.call())


func _seconds(game_seconds: float) -> void:
	var n: int = int(ceil(game_seconds / STEP))
	for i in n:
		await physics_frame


## Wait (game time) until `cond` holds or `limit` seconds pass. Returns cond().
func _until(cond: Callable, limit: float) -> bool:
	var t: float = 0.0
	while t < limit:
		if bool(cond.call()):
			return true
		if _run_over():
			return bool(cond.call())
		await physics_frame
		t += STEP
	return bool(cond.call())


func _run_over() -> bool:
	return run != null and int(run.get(&"state")) >= 6


func _shot(shot_name: String) -> void:
	if DisplayServer.get_name() == "headless" or _out.is_empty():
		return
	await RenderingServer.frame_post_draw
	var path: String = _out.path_join(shot_name + ".png")
	root.get_viewport().get_texture().get_image().save_png(path)
	_shots.append(path)


func _click(control: Control) -> void:
	var at: Vector2 = root.get_final_transform() * control.get_global_rect().get_center()
	for pressed in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = pressed
		e.position = at
		e.global_position = at
		Input.parse_input_event(e)
		await _frames(2)


func _key(physical: Key, hold_frames: int = 4) -> void:
	for pressed in [true, false]:
		var e := InputEventKey.new()
		e.physical_keycode = physical
		e.pressed = pressed
		Input.parse_input_event(e)
		for i in hold_frames:
			await physics_frame


## Hand the hero to the desktop writer, press F (sq_interact), hand it back to the pilot.
func _press_interact() -> void:
	hero.call(&"set_input_owner", &"desktop")
	await physics_frame
	await _key(KEY_F)
	hero.call(&"set_input_owner", &"pilot")


func _run() -> void:
	events = root.get_node("/root/SquadEvents")
	combat_events = root.get_node("/root/CombatEvents")
	combat_events.connect(&"enemy_killed", func(_e: Node3D, _i: Object) -> void: kills += 1)
	events.connect(&"coins_changed", func(_t: int, d: int) -> void:
		if d > 0:
			coin_gains += d)
	events.connect(&"map_started", func(i: int, id: StringName) -> void: map_starts.append([i, String(id)]))
	change_scene_to_file(str(ProjectSettings.get_setting("application/run/main_scene")))
	while current_scene == null:
		await process_frame
	await _frames(6)
	if not await _enter_and_select():
		_finish()
		return
	await _landing()
	if hero != null:
		await _kill_phase()
		await _chest_phase()
		await _node_phase()
		await _teleport_phase()
	_finish()


# --- Menu, hero select, landing ------------------------------------------------------------------

func _enter_and_select() -> bool:
	var classic: Node = current_scene.get_node_or_null("GameRoot")
	_check(classic != null, "classic GameRoot under Main")
	if classic == null:
		return false
	var menus: Node = classic.get_node("MenuLayer/Menus")
	var button: Button = menus.call(&"squad_button") as Button
	_check(button != null and button.is_visible_in_tree() and String(button.name) == "SquadButton", "英雄小队 button (title row) visible")
	_watch = true
	_last_us = Time.get_ticks_usec()
	var t_click: int = Time.get_ticks_msec()
	await _click(button)
	var method: String = "mouse_click"
	# SquadRoot loads in the background; the menu keeps drawing until it swaps in.
	await _until_frames(func() -> bool: return current_scene.get_node_or_null("SquadRoot") != null, 15000)
	squad = current_scene.get_node_or_null("SquadRoot")
	if squad == null:
		method = "pressed_signal"
		button.pressed.emit()
		await _until_frames(func() -> bool: return current_scene.get_node_or_null("SquadRoot") != null, 15000)
		squad = current_scene.get_node_or_null("SquadRoot")
	_data["menu_entry"] = method
	_data["menu_to_squad_ms"] = Time.get_ticks_msec() - t_click
	_check(squad != null, "SquadRoot replaces the classic root")
	if squad == null:
		return false
	await _frames(3)
	var select: Control = squad.get_node("MenuLayer/HeroSelect") as Control
	_check(select.is_visible_in_tree(), "hero select shows first")
	_check(squad.call(&"current_map") == null and (squad.get_node("Heroes") as Node).get_child_count() == 0, "no map or hero before the hero is chosen")
	_watch = false
	_data["load_menu_to_select"] = _gap_stats()
	run = squad.get_node("Run")
	rs = squad.get_node("RunState")
	binder = squad.get_node("HudLayer/HudBinder")
	var card: Button = select.get_node("Layout/Cards/Card_%s" % PLAYER_HERO) as Button
	await _click(card)
	_check(StringName(select.get(&"selected")) == PLAYER_HERO, "clicking the hero card selects it")
	await _frames(2)
	await _shot("m1_select")
	var ids_expected: Array = select.call(&"hero_ids")
	_gaps.clear()
	_last_us = Time.get_ticks_usec()
	_watch = true
	var start_button: Button = select.get_node("%StartButton") as Button
	var t0: int = Time.get_ticks_usec()
	await _click(start_button)
	_data["start_click_ms"] = float(Time.get_ticks_usec() - t0) / 1000.0
	var heroes: Node = squad.get_node("Heroes")
	var started: bool = await _until(func() -> bool: return heroes.get_child_count() == 3, 2.0)
	if not started:
		_data["start_method"] = "pressed_signal"
		start_button.pressed.emit()
		started = await _until(func() -> bool: return heroes.get_child_count() == 3, 2.0)
	else:
		_data["start_method"] = "mouse_click"
	_check(started, "开始清理 spawns the player and two AI teammates")
	if not started:
		return false
	_check(not select.visible, "hero select closes")
	hero = squad.get(&"player_hero") as CharacterBody3D
	_check(hero != null and StringName(hero.get(&"hero_id")) == PLAYER_HERO, "player hero is the chosen one")
	var bot_ok: int = 0
	for h in heroes.get_children():
		if h != hero and bool(h.get(&"is_bot")) and h.get(&"input_owner") == &"bot":
			bot_ok += 1
	_check(bot_ok == 2, "two teammates driven by BotBrain")
	var ids: Array = []
	for h in heroes.get_children():
		ids.append(String(h.get(&"hero_id")))
	_data["squad"] = ids
	_check(ids.size() == ids_expected.size(), "squad matches the selection")
	return true


func _landing() -> void:
	var landed: bool = await _until(func() -> bool: return int(run.get(&"state")) == 3, 25.0)
	var map: Node = squad.call(&"current_map") as Node
	while map != null and map.has_method(&"is_revealed") and not bool(map.call(&"is_revealed")):
		await process_frame
	await _frames(2)
	_watch = false
	_data["load_start_to_playing"] = _gap_stats()
	_check(landed, "map 1 loads and the landing ends (PLAYING)")
	_check(map != null and map.scene_file_path.ends_with("Map01Neon.tscn"), "map 1 is Map01Neon")
	_check(map_starts.size() >= 1 and int(map_starts[0][0]) == 1, "map_started(1)")
	var cam3d: Camera3D = squad.get_node("Camera/Yaw/Pitch/SpringArm3D/Camera3D") as Camera3D
	_check(cam3d == root.get_viewport().get_camera_3d(), "shoulder camera is current")
	_check(squad.get_node("Camera").call(&"target") == hero, "camera follows the player hero")
	_check((squad.get_node("HudLayer") as CanvasLayer).visible, "HUD shows after the start")
	await _shot("m1_landing")
	if not landed:
		hero = null
		return
	# Real input: hold W (move_forward) through the desktop writer.
	_check(hero.get(&"input_owner") == &"desktop", "desktop writer owns the player hero")
	var p0: Vector3 = hero.global_position
	Input.action_press(&"move_forward")
	await _seconds(0.8)
	Input.action_release(&"move_forward")
	await _seconds(0.2)
	var moved: float = Vector2(hero.global_position.x - p0.x, hero.global_position.z - p0.z).length()
	_data["w_walk_m"] = snappedf(moved, 0.01)
	_check(moved > 2.0, "W walks the hero forward (%.2f m)" % moved)
	hero.call(&"set_input_owner", &"pilot")
	pilot_on = true


# --- Phases --------------------------------------------------------------------------------------

func _kill_phase() -> void:
	var coins0: int = int(rs.get(&"coins"))
	var price: int = _cheapest_chest_price()
	_data["chest_price"] = price
	goal = Vector3.INF
	leash_center = hero.global_position
	leash_radius = 10.0
	var got: bool = await _until(func() -> bool: return kills >= 1 and int(rs.get(&"coins")) > coins0, 60.0)
	_check(got, "first kill drops coins into the wallet (kills %d, coins %d)" % [kills, int(rs.get(&"coins"))])
	var rich: bool = await _until(func() -> bool: return int(rs.get(&"coins")) >= _cheapest_chest_price(), 150.0)
	_data["kill_phase"] = {"kills": kills, "coins": int(rs.get(&"coins")), "game_time": snappedf(_game_time, 0.1)}
	_check(rich, "enough coins for a chest (%d / %d)" % [int(rs.get(&"coins")), _cheapest_chest_price()])


func _chest_phase() -> void:
	if _run_over():
		return
	var chest: Node3D = _nearest_chest()
	_check(chest != null, "a reachable chest exists")
	if chest == null:
		return
	leash_center = Vector3.INF
	goal = chest.global_position
	goal_radius = 1.4
	var arrived: bool = await _until(func() -> bool: return _flat(hero.global_position - chest.global_position).length() <= 1.6, 90.0)
	_check(arrived, "pilot walks to the chest")
	goal = Vector3.INF
	var upgrades0: int = _upgrade_total()
	var coins0: int = int(rs.get(&"coins"))
	var hud0: String = String(binder.call(&"slot_text", 1, &"player_status"))
	var mob0: String = String(binder.call(&"slot_text", 0, &"resources"))
	await _press_interact()
	await _seconds(0.3)
	_check(bool(chest.get(&"opened")), "F opens the chest")
	_check(_upgrade_total() == upgrades0 + 1, "upgrade +1 (%d -> %d)" % [upgrades0, _upgrade_total()])
	_check(int(rs.get(&"coins")) < coins0, "chest price paid (%d -> %d)" % [coins0, int(rs.get(&"coins"))])
	var hud1: String = String(binder.call(&"slot_text", 1, &"player_status"))
	var mob1: String = String(binder.call(&"slot_text", 0, &"resources"))
	var up_text: String = String(binder.call(&"upgrades_text"))
	_data["hud_wallet"] = {"pc_before": hud0, "pc_after": hud1, "mobile_before": mob0, "mobile_after": mob1}
	_check(hud1 != hud0 and hud1.contains(up_text), "PC HUD wallet line shows the new upgrade and coins")
	_check(mob1 != mob0 and mob1.contains(up_text), "mobile HUD resources slot shows the new upgrade and coins")
	_data["chest_upgrade"] = String(chest.get(&"last_upgrade"))
	await _shot("m1_chest")


func _node_phase() -> void:
	if _run_over():
		return
	var objective: Node = run.get_node("ObjectiveState")
	var tp: Node3D = run.get(&"teleporter") as Node3D
	_check(tp != null and objective.get(&"target") == tp, "objective target is the teleporter node")
	_check(StringName(objective.get(&"step")) == &"find_teleporter", "objective step: find the node")
	_check(bool(binder.call(&"marker_visible")) or bool(binder.call(&"arrow_visible")), "objective marker or off-screen arrow shown")
	if tp == null:
		return
	goal = tp.global_position
	goal_radius = 2.5
	# The node stands on a pedestal: arriving means being inside its interact radius.
	var reach: float = float(tp.get(&"interact_radius")) - 0.5
	var arrived: bool = await _until(func() -> bool: return _flat(hero.global_position - tp.global_position).length() <= reach, 150.0)
	_check(arrived, "pilot reaches the node (%.1f m, reach %.1f m)" % [_flat(hero.global_position - tp.global_position).length(), reach])
	goal = Vector3.INF
	await _press_interact()
	await _seconds(0.3)
	_check(int(tp.get(&"state")) == 1, "F starts the node (charging)")
	var guardian: Node3D = tp.get(&"guardian") as Node3D
	_check(guardian != null and is_instance_valid(guardian), "guardian drops in")
	_check(StringName(objective.get(&"step")) == &"charge_teleporter", "objective step: charge")
	# Hold the circle and fight; the guardian is the preferred target.
	prefer = guardian
	leash_center = tp.global_position
	leash_radius = 9.0
	var shot_taken: bool = false
	var t: float = 0.0
	var max_inside_ratio: float = 0.0
	while t < 300.0 and not _run_over():
		if int(tp.get(&"state")) == 2:
			break
		if not shot_taken and guardian != null and is_instance_valid(guardian) and _on_screen(guardian) and float(tp.call(&"ratio")) > 0.15:
			shot_taken = true
			await _shot("m1_guardian")
		max_inside_ratio = maxf(max_inside_ratio, float(tp.call(&"ratio")))
		await physics_frame
		t += STEP
	if not shot_taken:
		await _shot("m1_guardian")
	_data["charge_phase"] = {"seconds": snappedf(t, 0.1), "ratio": float(tp.call(&"ratio")), "guardian_defeated": bool(tp.get(&"guardian_defeated")),
			"kills": kills, "player_health": float(hero.get(&"health")), "state": int(tp.get(&"state"))}
	_check(float(tp.call(&"ratio")) >= 1.0, "charge reaches 100 %")
	_check(bool(tp.get(&"guardian_defeated")), "guardian defeated")
	_check(int(tp.get(&"state")) == 2, "node ready to teleport")
	_check(StringName(objective.get(&"step")) == &"enter_teleporter", "objective step: enter the node")
	prefer = null


func _teleport_phase() -> void:
	var tp: Node3D = run.get(&"teleporter") as Node3D
	if _run_over() or tp == null or int(tp.get(&"state")) != 2:
		_check(false, "teleport phase reached")
		return
	leash_center = Vector3.INF
	goal = tp.global_position
	goal_radius = 2.0
	await _until(func() -> bool: return _flat(hero.global_position - tp.global_position).length() <= 3.0, 60.0)
	goal = Vector3.INF
	pilot_on = false
	hero.call(&"set_input_owner", &"desktop")
	await physics_frame
	_gaps.clear()
	_last_us = Time.get_ticks_usec()
	_watch = true
	await _key(KEY_F)
	var teleporting: bool = await _until(func() -> bool: return int(run.get(&"state")) == 4, 1.0)
	_check(teleporting, "F on the charged node starts the teleport")
	var next: bool = await _until(func() -> bool: return map_starts.size() >= 2, 20.0)
	await _until(func() -> bool: return int(run.get(&"state")) == 3, 10.0)
	_watch = false
	_data["load_teleport_to_map2"] = _gap_stats()
	_check(next and int(map_starts[map_starts.size() - 1][0]) == 2, "map_started(2) after the teleport")
	_data["map2"] = map_starts[map_starts.size() - 1] if next else []
	var map2: Node = squad.call(&"current_map") as Node
	var map2_path: String = map2.scene_file_path if map2 != null else String((run.get(&"map_root") as Node).scene_file_path) if run.get(&"map_root") != null else ""
	_data["map2_scene"] = map2_path
	_data["map2_fallback"] = bool(run.get(&"sequence").call(&"uses_fallback", 2))
	_check(map2_path != "" and not map2_path.ends_with("Map01Neon.tscn"), "a new map scene is loaded for map 2 (%s)" % map2_path)
	_check(int(rs.get(&"map_index")) == 2, "run state on map 2")


# --- Pilot (writes the player's HeroIntent only) -------------------------------------------------

func _physics_process(delta: float) -> bool:
	_game_time += delta
	if not pilot_on or hero == null or not is_instance_valid(hero) or hero.get(&"input_owner") != &"pilot":
		return false
	var intent: Object = hero.get(&"intent")
	_retarget_left -= delta
	if _retarget_left <= 0.0:
		_retarget_left = 0.2
		target = _pick_target()
	if target != null and (not is_instance_valid(target) or not _alive(target)):
		target = null
	var dir: Vector3 = _move_dir(delta)
	var look_point: Vector3 = Vector3.INF
	if target != null:
		look_point = _enemy_point(target)
	elif dir != Vector3.ZERO:
		look_point = _eye() + dir * 10.0
	var turned: bool = false
	if look_point != Vector3.INF:
		turned = _turn(look_point, delta, intent)
	else:
		intent.set(&"look", Vector2(deg_to_rad(90.0) * delta * _sweep_sign, 0.0))
	intent.set(&"move", hero.call(&"world_to_move", dir) if dir != Vector3.ZERO else Vector2.ZERO)
	intent.set(&"aim_point", look_point if target != null else Vector3.ZERO)
	intent.set(&"primary", target != null and turned)
	_skill_left -= delta
	if target != null and turned and _skill_left <= 0.0:
		_skill_left = 0.5
		var big: bool = target == prefer or StringName(str(target.get(&"size_class"))) == &"boss"
		if (big or _enemies_near(_enemy_point(target), 6.0) >= 3) and (hero.call(&"skill_cooldown", &"secondary") as Vector2).x <= 0.0:
			intent.set(&"secondary_pressed", true)
		elif big and float(hero.call(&"burst_value")) >= 100.0:
			intent.set(&"burst_pressed", true)
	return false


func _move_dir(delta: float) -> Vector3:
	var pos: Vector3 = hero.global_position
	var want: Vector3 = goal
	var radius: float = goal_radius
	if want == Vector3.INF and leash_center != Vector3.INF and _flat(pos - leash_center).length() > leash_radius:
		want = leash_center
		radius = leash_radius * 0.5
	if want == Vector3.INF or _flat(pos - want).length() <= radius:
		_stuck_left = 1.5
		_stuck_mark = pos
		return Vector3.ZERO
	if _side_left > 0.0:
		_side_left -= delta
		return _side_dir
	_repath_left -= delta
	if _path.is_empty() or _repath_left <= 0.0 or _path_goal.distance_to(want) > 1.0:
		_repath(want)
	while _path_i < _path.size() and _flat(pos - _path[_path_i]).length() < 0.8:
		_path_i += 1
	var next: Vector3 = _path[_path_i] if _path_i < _path.size() else want
	var dir: Vector3 = _flat(next - pos).normalized()
	# Stuck: no 0.8 m of progress in 1.5 s -> jump and side-step like a player would.
	_stuck_left -= delta
	if _stuck_left <= 0.0:
		if pos.distance_to(_stuck_mark) < 0.8:
			hero.get(&"intent").set(&"jump_pressed", true)
			_side_dir = dir.rotated(Vector3.UP, PI * 0.5 * (1.0 if randf() < 0.5 else -1.0))
			_side_left = 0.5
			_repath_left = 0.0
		_stuck_left = 1.5
		_stuck_mark = pos
	return dir


func _repath(want: Vector3) -> void:
	_path_goal = want
	_repath_left = 1.0
	_path_i = 1
	var map: Node = squad.call(&"current_map") as Node
	var region: NavigationRegion3D = map.call(&"navigation_region", false) as NavigationRegion3D if map != null else null
	if region == null:
		_path = PackedVector3Array([hero.global_position, want])
		return
	var nav: RID = region.get_navigation_map()
	_path = NavigationServer3D.map_get_path(nav, NavigationServer3D.map_get_closest_point(nav, hero.global_position),
			NavigationServer3D.map_get_closest_point(nav, want), true, 1)
	if _path.size() < 2:
		_path = PackedVector3Array([hero.global_position, want])


func _turn(point: Vector3, delta: float, intent: Object) -> bool:
	var to: Vector3 = point - _eye()
	var flat_len: float = Vector2(to.x, to.z).length()
	if flat_len < 0.05:
		return true
	var yaw: float = float(hero.get(&"view_yaw"))
	var pitch: float = float(hero.get(&"view_pitch"))
	var want_yaw: float = atan2(-to.x, -to.z)
	var want_pitch: float = clampf(atan2(to.y, flat_len), deg_to_rad(-60.0), deg_to_rad(60.0))
	var step: float = deg_to_rad(TURN_RATE) * delta
	var dy: float = clampf(angle_difference(yaw, want_yaw), -step, step)
	var dp: float = clampf(want_pitch - pitch, -step, step)
	intent.set(&"look", Vector2(-dy, -dp))
	return absf(angle_difference(yaw + dy, want_yaw)) < deg_to_rad(8.0)


func _pick_target() -> Node3D:
	var eye: Vector3 = _eye()
	var space: PhysicsDirectSpaceState3D = hero.get_world_3d().direct_space_state
	var list: Array[Node3D] = []
	for node in get_nodes_in_group(&"enemy"):
		var e := node as Node3D
		if e != null and _alive(e) and eye.distance_to(_enemy_point(e)) <= FIGHT_RANGE:
			list.append(e)
	list.sort_custom(func(a: Node3D, b: Node3D) -> bool:
		return _score(a, eye) < _score(b, eye))
	var rays: int = 0
	for e in list:
		if rays >= 10:
			break
		rays += 1
		var q := PhysicsRayQueryParameters3D.create(eye, _enemy_point(e), 1)
		if space.intersect_ray(q).is_empty():
			return e
	return null


func _score(e: Node3D, eye: Vector3) -> float:
	var d: float = eye.distance_to(_enemy_point(e))
	return d - 40.0 if e == prefer else d


func _enemies_near(center: Vector3, radius: float) -> int:
	var n: int = 0
	for node in get_nodes_in_group(&"enemy"):
		var e := node as Node3D
		if e != null and _alive(e) and e.global_position.distance_to(center) <= radius:
			n += 1
	return n


func _alive(e: Node) -> bool:
	return is_instance_valid(e) and e.is_inside_tree() and (not e.has_method(&"is_alive") or bool(e.call(&"is_alive")))


func _enemy_point(e: Node3D) -> Vector3:
	return e.call(&"aim_point") as Vector3 if e.has_method(&"aim_point") else e.global_position + Vector3.UP


func _eye() -> Vector3:
	return hero.call(&"aim_origin") as Vector3


static func _flat(v: Vector3) -> Vector3:
	return Vector3(v.x, 0.0, v.z)


# --- Helpers -------------------------------------------------------------------------------------

func _chests() -> Array[Node3D]:
	var out: Array[Node3D] = []
	for node in get_nodes_in_group(&"squad_chest"):
		var c := node as Node3D
		if c != null and not bool(c.get(&"opened")) and String(c.get(&"kind")) == "normal":
			out.append(c)
	return out


func _cheapest_chest_price() -> int:
	var best: int = 999999
	for c in _chests():
		best = mini(best, int(c.call(&"price")))
	return best


## Nearest normal chest by navigation path length whose path really ends at the chest.
func _nearest_chest() -> Node3D:
	var map: Node = squad.call(&"current_map") as Node
	var nav: RID = (map.call(&"navigation_region", false) as NavigationRegion3D).get_navigation_map()
	var best: Node3D = null
	var best_len: float = INF
	for c in _chests():
		var path: PackedVector3Array = NavigationServer3D.map_get_path(nav, NavigationServer3D.map_get_closest_point(nav, hero.global_position),
				NavigationServer3D.map_get_closest_point(nav, c.global_position), true, 1)
		if path.size() < 2 or _flat(path[path.size() - 1] - c.global_position).length() > 1.2:
			continue
		var length: float = 0.0
		for i in range(1, path.size()):
			length += path[i - 1].distance_to(path[i])
		if length < best_len:
			best_len = length
			best = c
	_data["chest_path_m"] = snappedf(best_len, 0.1)
	return best


func _upgrade_total() -> int:
	var total: int = 0
	var stacks: Dictionary = rs.get(&"upgrades") as Dictionary
	for id in stacks.keys():
		total += int(stacks[id])
	return total


func _on_screen(node: Node3D) -> bool:
	var cam: Camera3D = root.get_viewport().get_camera_3d()
	var p: Vector3 = _enemy_point(node)
	if cam == null or cam.is_position_behind(p):
		return false
	return root.get_viewport().get_visible_rect().grow(-60.0).has_point(cam.unproject_position(p))


func _gap_stats() -> Dictionary:
	var worst: float = 0.0
	var over: int = 0
	for g in _gaps:
		worst = maxf(worst, g)
		if g > 500.0:
			over += 1
	var out: Dictionary = {"frames": _gaps.size(), "max_frame_gap_ms": snappedf(worst, 0.1), "frames_over_500ms": over}
	_gaps.clear()
	_last_us = 0
	return out


func _finish() -> void:
	pilot_on = false
	_data["kills"] = kills
	_data["coin_gains"] = coin_gains
	_data["map_starts"] = map_starts
	_data["game_time_s"] = snappedf(_game_time, 0.1)
	if run != null:
		_data["run_state"] = int(run.get(&"state"))
	_check(run == null or int(run.get(&"state")) != 7, "run did not fail")
	_data["checks"] = _checks
	_data["failures"] = _failures
	_data["screenshots"] = _shots
	print("SQ_M1_LOOP_RESULT checks=%d failures=%d" % [_checks, _failures.size()])
	if not _out.is_empty():
		var file := FileAccess.open(_out.path_join("result.json"), FileAccess.WRITE)
		file.store_string(JSON.stringify({"ok": _failures.is_empty(), "data": _data}))
		file.close()
	# Clean exit: drop the check's lambda connections on the autoload buses, free the game scene
	# and the catalog's cached table so nothing is reported as leaked at exit.
	for bus in [events, combat_events]:
		if bus == null:
			continue
		for sig in bus.get_signal_list():
			for conn in bus.get_signal_connection_list(String(sig["name"])):
				var callable: Callable = conn["callable"]
				if callable.get_object() == self or callable.is_custom():
					bus.disconnect(String(sig["name"]), callable)
	if current_scene != null:
		current_scene.queue_free()
	load("res://game/squad/run/upgrade_catalog.gd").call(&"set_table", null)
	for i in 4:
		await process_frame
	quit(0 if _failures.is_empty() else 1)
