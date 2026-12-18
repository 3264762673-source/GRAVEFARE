extends SceneTree
## D40-FULLRUN: first real-input play of the V2 missions (docs/execution/D40-FULLRUN.md).
## Rendered, one mission per run (each can take up to ~10 min; engine-cli caps a run at 600 s):
##   engine-cli check run --project <wt> --script <wt>/tests/v2/v2_fullrun_check.gd --label FR-M<n>
##       --resolution 1280x720 --timeout 600 -- mission=<n> [seed=<pilot seed>] [max_game=<s>]
## Entry: isolated settings (user://d40_fullrun_fixture/play.cfg) with campaign_unlocked=5 and
## armor_tier=<n> written before the menu opens (the stage the campaign would have reached); real
## mouse clicks on 任务选择 and the mission row (with progress unlocked, 开始任务 continues the
## campaign at M5, so M1 also comes from the list; its intro is skipped by a real key press).
## After entry a pilot writes only player.intent (move, look, fire, reload, melee,
## block, dodge, interact, weapon slot). No teleports, no health/armour/ammo edits, no mission
## completion calls, no emitted events. Deaths: the real 从检查点继续 / 重新开始 button, at most
## 3 deaths per mission; a mission still not done is recorded as not normally completed.
## Pilot limits (functional reachability, NOT normal-player difficulty): reaction delay
## REACTION_S before reacting to a new target or telegraph, aim error up to AIM_ERR_DEG, turn rate
## TURN_DEG_S, parry/dodge success chance DEFENCE_P (seeded), knows the objective target position.
## Prints V2_FULLRUN_RESULT mission=N checks=C failures=F and writes result.json (+ screenshots).

const Util = preload("res://tests/doom/check_util.gd")
const FIXTURE_DIR := "user://d40_fullrun_fixture"
## D-54: the campaign table is the five D-54 missions (docs/design_d54.md §3); the old V2 five are
## no longer reachable from 任务选择. The level-specific pilots live in tests/d54/m<N>_check.gd and the
## continuous chain in tests/d54/int_campaign_run.gd; this generic pilot is kept as a second driver.
const NAMES := ["钟楼断讯", "炉心截流", "运棺铁轨", "逆取圣芯", "黎明撤离"]
const LEVEL_IDS := ["d54_belfry", "d54_foundry", "d54_railyard", "d54_reliquary", "d54_dawn"]
const REACTION_S := 0.25
const AIM_ERR_DEG := 1.5
const TURN_DEG_S := 540.0
const DEFENCE_P := 0.75
const FIRE_RANGE := 40.0
const MELEE_RANGE := 2.4
const MAX_DEATHS := 3
const STALL_S := 90.0

var u: Util
var game: Node
var menus: Node
var settings: Node
var player: Node3D
var intent: RefCounted
var objective: Node
var level: Node
var mission_index: int = 0
var rng := RandomNumberGenerator.new()
var pilot_seed: int = 4021
var max_game_s: float = 560.0
var _wall0: int = 0

# Pilot state
var _target: Node3D
var _target_seen_at: float = -1.0
var _aim_offset := Vector2.ZERO
var _path := PackedVector3Array()
var _path_i: int = 0
var _path_goal := Vector3.INF
var _path_age: float = 0.0
var _tele_seen: Dictionary = {}
var _tele_done: Dictionary = {}
var _stuck_pos := Vector3.ZERO
var _stuck_t: float = 0.0
var _unstick_left: float = 0.0
var _unstick_dir := Vector2.ZERO
var _interact_cd: float = 0.0
var _game_t: float = 0.0
## Closed doors the pilot found it cannot open (locked / sealed): routes avoid them.
var _blocked_doors: Array[Node3D] = []
var detours: int = 0

# Records
var frames := PackedFloat32Array()
var _frame_last_us: int = 0
var deaths: Array[Dictionary] = []
var steps: Array[Dictionary] = []
var _step_id: StringName = &""
var _step_t0: float = 0.0
var peak_enemies: int = 0
var _peak_shot_done: bool = false
var stalls: Array[Dictionary] = []
var defence := {"parry_tries": 0, "dodge_tries": 0, "parry_skipped": 0, "dodge_skipped": 0, "executions": 0, "events": {}}
var _exec_was: StringName = &"none"
var _progress_t: float = 0.0
var _progress_key: String = ""
var trace: Array = []
var _trace_t: float = 0.0


func _initialize() -> void:
	_run.call_deferred()


func _arg(key: String, fallback: String) -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with(key + "="):
			return a.trim_prefix(key + "=")
	return fallback


func _run() -> void:
	u = Util.new(self)
	_wall0 = Time.get_ticks_msec()
	mission_index = clampi(int(_arg("mission", "1")), 1, 5) - 1
	pilot_seed = int(_arg("seed", "4021"))
	max_game_s = float(_arg("max_game", "560"))
	rng.seed = pilot_seed
	u.data["mission"] = mission_index + 1
	u.data["pilot"] = {"seed": pilot_seed, "reaction_s": REACTION_S, "aim_err_deg": AIM_ERR_DEG,
		"turn_deg_s": TURN_DEG_S, "defence_p": DEFENCE_P, "fire_range": FIRE_RANGE, "melee_range": MELEE_RANGE,
		"max_deaths": MAX_DEATHS, "max_game_s": max_game_s}
	await u.enter_main(false)
	game = u.game_root()
	menus = game.get_node("MenuLayer/Menus")
	settings = game.get_node("GameSettings")
	_isolate_progress()
	game.call(&"open_main_menu")
	await _frames(8)
	var entered := await _enter_mission()
	u.check(entered, "M%d entered through the real menu" % (mission_index + 1))
	if entered:
		await _play()
	_report()
	settings.set("path", "user://brainrot_settings.cfg")
	u.finish("V2_FULLRUN_RESULT mission=%d" % (mission_index + 1))


func _isolate_progress() -> void:
	DirAccess.make_dir_recursive_absolute(FIXTURE_DIR)
	var path := FIXTURE_DIR.path_join("play_m%d.cfg" % (mission_index + 1))
	var cfg := ConfigFile.new()
	cfg.set_value("meta", "version", 1)
	cfg.set_value("progress", "training_done", true)
	cfg.set_value("progress", "campaign_unlocked", 5)
	cfg.set_value("progress", "armor_tier", mission_index + 1)
	cfg.set_value("progress", "armor_tier_seen", mission_index + 1)
	cfg.save(path)
	settings.set("path", path)
	settings.call(&"load_settings")
	u.data["fixture"] = {"path": path, "campaign_unlocked": int(settings.get("campaign_unlocked")), "armor_tier": int(settings.get("armor_tier"))}


# ---------------------------------------------------------------- real menu input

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


func _key(code: Key) -> void:
	for pressed in [true, false]:
		var e := InputEventKey.new()
		e.physical_keycode = code
		e.keycode = code
		e.pressed = pressed
		Input.parse_input_event(e)
		await _frames(2)


func _enter_mission() -> bool:
	var v2_menu: Node = menus.get("_v2_menu_node")
	await _click(v2_menu.get("select_button"))
	await _frames(10)
	var page: Node = menus.call(&"mission_select")
	var row: Button = page.call(&"mission_button", mission_index)
	if row == null or not row.is_visible_in_tree():
		u.data["entry_error"] = "mission row %d not visible" % mission_index
		return false
	var t0 := Time.get_ticks_usec()
	await _click(row)
	# Fade + level load.
	for i in 600:
		await process_frame
		level = game.get("level")
		if level != null and String(level.get("level_id")) == LEVEL_IDS[mission_index]:
			break
	u.data["entry_ms"] = snappedf(float(Time.get_ticks_usec() - t0) / 1000.0, 1.0)
	if level == null or String(level.get("level_id")) != LEVEL_IDS[mission_index]:
		return false
	await _frames(20)
	var intro: Node = level.get_node_or_null("IntroShot")
	if intro != null and bool(intro.get(&"active")):
		await _key(KEY_SPACE)
		await _frames(10)
	player = game.get("player")
	intent = player.get("intent")
	objective = game.get_node("ObjectiveState")
	u.data["shot_entry"] = await u.screenshot("fr_m%d_entry" % (mission_index + 1))
	return true


func _frames(n: int) -> void:
	for i in n:
		await process_frame


# ---------------------------------------------------------------- play loop

func _mission_node() -> Node:
	level = game.get("level")
	return level.get_node_or_null("Mission") if level != null else null


func _play() -> void:
	player.call(&"set_input_owner", &"script")
	_bind_player_signals()
	var mission := _mission_node()
	var done := [false]
	mission.connect(&"completed", func(_s: Dictionary) -> void: done[0] = true)
	_step_t0 = 0.0
	_frame_last_us = Time.get_ticks_usec()
	while true:
		await physics_frame
		var dt := 1.0 / float(Engine.physics_ticks_per_second)
		_game_t += dt
		_sample_frame()
		if done[0] or bool(menus.call(&"v2_end_visible")) and String((menus.call(&"v2_end_data") as Dictionary).get("kind", "")) in ["won", "campaign"]:
			_close_step()
			u.data["completed"] = true
			await _frames(30)
			u.data["shot_end"] = await u.screenshot("fr_m%d_end" % (mission_index + 1))
			u.data["end_text"] = String(menus.call(&"v2_end_text")).left(400)
			return
		if not bool(player.get("alive")) or (bool(menus.call(&"v2_end_visible")) and String((menus.call(&"v2_end_data") as Dictionary).get("kind", "")) in ["dead", "failed"]):
			if not await _on_death():
				u.data["completed"] = false
				return
			mission = _mission_node()
			mission.connect(&"completed", func(_s: Dictionary) -> void: done[0] = true)
			continue
		if _game_t > max_game_s or float(Time.get_ticks_msec() - _wall0) / 1000.0 > 570.0:
			u.data["completed"] = false
			u.data["stopped"] = "time cap (game %.0f s, wall %.0f s)" % [_game_t, float(Time.get_ticks_msec() - _wall0) / 1000.0]
			_close_step()
			u.data["shot_cap"] = await u.screenshot("fr_m%d_cap" % (mission_index + 1))
			return
		_track_step()
		_track_enemies()
		var ek: StringName = player.get("execution_kind")
		if ek != &"none" and _exec_was == &"none":
			defence["executions"] += 1
		_exec_was = ek
		_pilot(dt)
		_trace_t += dt
		if _trace_t >= 2.0:
			_trace_t = 0.0
			trace.append([snappedf(_game_t, 0.1), player.global_position.snappedf(0.1), intent.move.snappedf(0.01),
				_goal_point().snappedf(0.1) if _goal_point() != Vector3.INF else null, _target != null, _unstick_left > 0.0])
			if trace.size() > 400:
				trace.pop_front()
		if _stalled():
			u.data["completed"] = false
			u.data["stopped"] = "stall: no objective progress for %.0f s at step %s" % [STALL_S, _step_id]
			_close_step()
			return


func _bind_player_signals() -> void:
	if not player.is_connected(&"defence_event", _on_defence_event):
		player.connect(&"defence_event", _on_defence_event)


func _on_defence_event(result: StringName, _attacker: Node3D) -> void:
	var ev: Dictionary = defence["events"]
	ev[String(result)] = int(ev.get(String(result), 0)) + 1


func _sample_frame() -> void:
	var now := Time.get_ticks_usec()
	frames.append(float(now - _frame_last_us) / 1000.0)
	_frame_last_us = now


func _track_step() -> void:
	var id: StringName = objective.get("step_id")
	if id != _step_id:
		_close_step()
		_step_id = id
		_step_t0 = _game_t
		print("V2_FULLRUN_STEP t=%.1f %s %s" % [_game_t, id, String(objective.get("text")).left(60)])


func _close_step() -> void:
	if _step_id != &"":
		steps.append({"id": String(_step_id), "t0": snappedf(_step_t0, 0.1), "seconds": snappedf(_game_t - _step_t0, 0.1)})
	_step_id = &""


func _alive_enemies() -> Array[Node3D]:
	var out: Array[Node3D] = []
	for n in get_nodes_in_group(&"enemy"):
		var e := n as Node3D
		if e != null and e.is_inside_tree() and e.can_process() and bool(e.call(&"is_alive")):
			out.append(e)
	return out


func _track_enemies() -> void:
	var near := 0
	for e in _alive_enemies():
		if e.global_position.distance_to(player.global_position) < 30.0:
			near += 1
	if near > peak_enemies:
		peak_enemies = near
		u.data["peak_at_s"] = snappedf(_game_t, 0.1)
	if near >= 6 and not _peak_shot_done and near >= peak_enemies:
		_peak_shot_done = true
		u.screenshot("fr_m%d_peak" % (mission_index + 1))


## Objective progress = step id, text, progress bar, keys and kills; no change for STALL_S = stall.
func _stalled() -> bool:
	var key := "%s|%s|%.2f|%d" % [_step_id, String(objective.get("text")).left(80), float(objective.get("progress")), _alive_enemies().size()]
	if key != _progress_key:
		_progress_key = key
		_progress_t = _game_t
		return false
	if _game_t - _progress_t > STALL_S:
		stalls.append({"t": snappedf(_game_t, 0.1), "step": String(_step_id), "pos": player.global_position.snappedf(0.1), "text": String(objective.get("text")).left(80)})
		u.screenshot("fr_m%d_stall" % (mission_index + 1))
		return true
	return false


func _on_death() -> bool:
	deaths.append({"t": snappedf(_game_t, 0.1), "pos": player.global_position.snappedf(0.1), "step": String(_step_id), "killer": String(game.get("last_killer"))})
	print("V2_FULLRUN_DEATH %s" % str(deaths[-1]))
	for i in 240:
		await process_frame
		if bool(menus.call(&"v2_end_visible")):
			break
	await _frames(30)
	if deaths.size() >= MAX_DEATHS:
		u.data["stopped"] = "%d deaths" % deaths.size()
		u.data["shot_last_death"] = await u.screenshot("fr_m%d_death" % (mission_index + 1))
		_close_step()
		return false
	var btn: Button = menus.call(&"v2_end_button", &"checkpoint")
	if btn == null or not btn.is_visible_in_tree():
		btn = menus.call(&"v2_end_button", &"retry")
	deaths[-1]["resume"] = String(btn.name) if btn != null else "none"
	if btn == null or not btn.is_visible_in_tree():
		return false
	await _click(btn)
	for i in 600:
		await process_frame
		player = game.get("player")
		if player != null and bool(player.get("alive")) and not bool(menus.call(&"v2_end_visible")):
			break
	await _frames(30)
	player = game.get("player")
	intent = player.get("intent")
	objective = game.get_node("ObjectiveState")
	player.call(&"set_input_owner", &"script")
	_bind_player_signals()
	_path = PackedVector3Array()
	_target = null
	return true


# ---------------------------------------------------------------- pilot (intent only)

func _pilot(dt: float) -> void:
	intent.move = Vector2.ZERO
	intent.fire = false
	intent.block = false
	intent.sprint = false
	_interact_cd = maxf(0.0, _interact_cd - dt)
	if bool(player.get("locked")):
		return
	var enemies := _alive_enemies()
	var threat := _nearest_visible(enemies)
	_defend(enemies, dt)
	# Executions first (F), then fight, else follow the objective.
	var exe: Node3D = player.call(&"find_execution_target")
	if exe != null:
		_aim_at(exe.global_position + Vector3(0, 1.0, 0), dt, false)
		intent.melee = true
		return
	var goal := _goal_point()
	if threat != null:
		if threat != _target:
			_target = threat
			_target_seen_at = _game_t
			_aim_offset = Vector2(rng.randf_range(-1, 1), rng.randf_range(-1, 1)) * deg_to_rad(AIM_ERR_DEG)
		var aim_p: Vector3 = threat.call(&"aim_point")
		var d := player.global_position.distance_to(threat.global_position)
		var on := _aim_at(aim_p, dt, true)
		if _game_t - _target_seen_at >= REACTION_S:
			if d <= MELEE_RANGE:
				intent.melee = true
			elif on and d <= FIRE_RANGE:
				intent.fire = true
		# Keep moving toward the objective while fighting (strafe-walk); close in on lone melee range.
		if goal != Vector3.INF:
			_walk_to(goal, dt, false)
		elif d > 6.0:
			intent.move = Vector2(0, 0.6)
	else:
		_target = null
		var hunt := _hunt_target(enemies, goal)
		if hunt != null:
			_walk_to(hunt.global_position, dt, true)
		elif goal != Vector3.INF:
			_walk_to(goal, dt, true)
	_weapons_upkeep()
	_maybe_interact(goal)
	_unstick(dt)


## No enemy in sight: at (or without) the objective point, go after the nearest live enemy within
## 40 m (a player hears them and the clear-objectives count them). Not while something at the
## objective point offers an interaction.
func _hunt_target(enemies: Array[Node3D], goal: Vector3) -> Node3D:
	if goal != Vector3.INF and Vector2(goal.x - player.global_position.x, goal.z - player.global_position.z).length() > 2.5:
		return null
	if player.call(&"interact_target") != null:
		return null
	# Standing at the objective already advances it (hold / ride / upload steps): stay there.
	if goal != Vector3.INF and _game_t - _progress_t < 6.0:
		return null
	var best: Node3D = null
	var best_d := 40.0
	for e in enemies:
		var d := e.global_position.distance_to(player.global_position)
		if d < best_d:
			best = e
			best_d = d
	return best


func _nearest_visible(enemies: Array[Node3D]) -> Node3D:
	var best: Node3D = null
	var best_d := FIRE_RANGE + 5.0
	var space := player.get_world_3d().direct_space_state
	var eye: Vector3 = player.call(&"eye_position")
	for e in enemies:
		var d := e.global_position.distance_to(player.global_position)
		if d >= best_d:
			continue
		var q := PhysicsRayQueryParameters3D.create(eye, e.call(&"aim_point"), 1, [player.get_rid()])
		if not space.intersect_ray(q).is_empty():
			continue
		best = e
		best_d = d
	return best


## Turns the view toward `p` at TURN_DEG_S (plus the per-target aim error). True when on target.
func _aim_at(p: Vector3, dt: float, with_error: bool) -> bool:
	var eye: Vector3 = player.call(&"eye_position")
	var to := p - eye
	if to.length() < 0.05:
		return true
	var want_yaw := atan2(-to.x, -to.z) + (_aim_offset.x if with_error else 0.0)
	var want_pitch := atan2(to.y, Vector2(to.x, to.z).length()) + (_aim_offset.y if with_error else 0.0)
	var yaw: float = player.rotation.y
	var pitch: float = float(player.get("pitch"))
	var dy := wrapf(want_yaw - yaw, -PI, PI)
	var dp := want_pitch - pitch
	var step := deg_to_rad(TURN_DEG_S) * dt
	# intent.look: +x turns right (yaw decreases), +y looks down (pitch decreases).
	intent.look += Vector2(-clampf(dy, -step, step), -clampf(dp, -step, step))
	return absf(dy) < deg_to_rad(4.0) and absf(dp) < deg_to_rad(5.0)


func _goal_point() -> Vector3:
	var t: Node3D = objective.get("target") as Node3D
	if t == null or not is_instance_valid(t):
		return Vector3.INF
	return t.global_position


func _walk_to(goal: Vector3, dt: float, face_path: bool) -> void:
	_path_age += dt
	if _path.is_empty() or _path_goal.distance_to(goal) > 1.5 or _path_age > 2.0:
		_path = _route(player.global_position, goal)
		_path_i = 1
		_path_goal = goal
		_path_age = 0.0
	var next := goal
	# A waypoint counts as reached only at its height too (standing under a walkway is not on it),
	# and only within 0.4 m where the route changes height next (ramp feet: no corner cutting).
	while _path_i < _path.size():
		var wp := _path[_path_i]
		var reach := 0.9
		if _path_i + 1 < _path.size() and absf(_path[_path_i + 1].y - wp.y) > 0.3:
			reach = 0.4
		if Vector2(wp.x - player.global_position.x, wp.z - player.global_position.z).length() >= reach \
				or absf(wp.y - player.global_position.y) >= 0.8:
			break
		_path_i += 1
	if _path_i < _path.size():
		next = _path[_path_i]
	var flat := Vector3(next.x - player.global_position.x, 0, next.z - player.global_position.z)
	if flat.length() < 0.4:
		# At the marker but the step has not advanced: keep going through it (evac triggers sit
		# behind the door, ramp landings advance a little above the marker height).
		if _game_t - _progress_t < 3.0:
			return
		var through: Vector3 = -(_objective_node_basis().z) if _objective_node_basis() != Basis() else Vector3.FORWARD
		flat = Vector3(through.x, 0, through.z)
		if _game_t - _progress_t > 8.0:
			flat = flat.rotated(Vector3.UP, PI * floorf(fmod(_game_t - _progress_t, 16.0) / 4.0) * 0.5)
	var local := Basis(Vector3.UP, player.rotation.y).inverse() * flat.normalized()
	intent.move = Vector2(local.x, -local.z).limit_length(1.0)
	if face_path:
		_aim_at(Vector3(next.x, player.call(&"eye_position").y, next.z), dt, false)
		intent.sprint = intent.move.y > 0.7


func _objective_node_basis() -> Basis:
	var t: Node3D = objective.get("target") as Node3D
	return t.global_basis.orthonormalized() if t != null and is_instance_valid(t) else Basis()


func _nav_path(a: Vector3, b: Vector3) -> PackedVector3Array:
	var nav: RID = player.get_world_3d().navigation_map
	return NavigationServer3D.map_get_path(nav, NavigationServer3D.map_get_closest_point(nav, a),
			NavigationServer3D.map_get_closest_point(nav, b), true)


func _path_blocked(p: PackedVector3Array) -> bool:
	for door in _blocked_doors:
		if not is_instance_valid(door) or bool(door.get(&"is_open")):
			continue
		var c := door.global_position
		for i in range(1, p.size()):
			var a2 := Vector2(p[i - 1].x, p[i - 1].z)
			var b2 := Vector2(p[i].x, p[i].z)
			var q := Geometry2D.get_closest_point_to_segment(Vector2(c.x, c.z), a2, b2)
			if q.distance_to(Vector2(c.x, c.z)) < 1.3:
				return true
	return false


## Navmesh route that avoids doors found locked: when the direct path crosses one, try detours
## through navmesh points in rings around the goal and the player (a player looking for another way).
func _route(from: Vector3, goal: Vector3) -> PackedVector3Array:
	var direct := _nav_path(from, goal)
	if _blocked_doors.is_empty() or not _path_blocked(direct):
		return direct
	var best := PackedVector3Array()
	var best_len := INF
	for centre in [goal, from]:
		for r in [8.0, 16.0, 26.0, 38.0]:
			for k in 12:
				var a := TAU * float(k) / 12.0
				var via: Vector3 = centre + Vector3(cos(a) * r, 0, sin(a) * r)
				var p1 := _nav_path(from, via)
				var p2 := _nav_path(via, goal)
				if p1.is_empty() or p2.is_empty() or p2[p2.size() - 1].distance_to(goal) > 3.0:
					continue
				var p := p1.duplicate()
				p.append_array(p2)
				if _path_blocked(p):
					continue
				var length := 0.0
				for i in range(1, p.size()):
					length += p[i - 1].distance_to(p[i])
				if length < best_len:
					best_len = length
					best = p
	if best.is_empty():
		return direct
	detours += 1
	return best


## A closed door within reach ahead that will not open for us (locked without the key, sealed).
func _note_blocking_door() -> void:
	for n in get_nodes_in_group(&"door"):
		var door := n as Node3D
		if door == null or bool(door.get(&"is_open")) or _blocked_doors.has(door):
			continue
		if door.global_position.distance_to(player.global_position) > 2.6:
			continue
		var key: StringName = door.get(&"required_key")
		var held: Dictionary = root.get_node(^"/root/GameState").get(&"keys")
		if key != &"" and not bool(held.get(key, false)):
			_blocked_doors.append(door)
			_path = PackedVector3Array()
			print("V2_FULLRUN_BLOCKED_DOOR t=%.1f %s key=%s" % [_game_t, door.name, key])


func _defend(enemies: Array[Node3D], _dt: float) -> void:
	for e in enemies:
		var kind: StringName = e.get(&"_telegraph_kind")
		var id := e.get_instance_id()
		if kind == &"":
			_tele_seen.erase(id)
			_tele_done.erase(id)
			continue
		if e.global_position.distance_to(player.global_position) > 9.0:
			continue
		if not _tele_seen.has(id):
			_tele_seen[id] = _game_t
			_tele_done[id] = rng.randf() < DEFENCE_P
			if not bool(_tele_done[id]):
				defence["parry_skipped" if kind == &"parry" else "dodge_skipped"] += 1
			continue
		if not bool(_tele_done[id]) or _game_t - float(_tele_seen[id]) < REACTION_S:
			continue
		if kind == &"parry":
			intent.block = true
			if float(_tele_seen[id]) >= 0.0:
				defence["parry_tries"] += 1
				_tele_seen[id] = -1000.0  # count once; keep holding while the telegraph lasts
		elif kind == &"unblockable":
			intent.dodge = true
			var away := (player.global_position - e.global_position)
			var local := Basis(Vector3.UP, player.rotation.y).inverse() * Vector3(away.x, 0, away.z).normalized()
			intent.move = Vector2(local.x, -local.z)
			defence["dodge_tries"] += 1
			_tele_done[id] = false


func _weapons_upkeep() -> void:
	var weapons: Node = player.get("weapons")
	var cur: Resource = weapons.get("current")
	if cur != null and int(cur.get("kind")) == 0:  # FIREARM
		var mag: int = int((weapons.get("magazine") as Dictionary).get(cur.get("id"), 0))
		if mag == 0 and not bool(weapons.get("reloading")):
			intent.reload = true
	elif cur != null and _target == null:
		intent.weapon_slot = 2


func _maybe_interact(goal: Vector3) -> void:
	if _interact_cd > 0.0:
		return
	# Anything interactable in front (doors on the way, consoles): press E, as a player would.
	var ahead: Node = player.call(&"interact_target")
	if ahead != null and (goal == Vector3.INF or player.global_position.distance_to(goal) > 3.2):
		intent.interact = true
		_interact_cd = 0.8
		return
	if goal == Vector3.INF:
		return
	if player.global_position.distance_to(goal) > 3.2:
		return
	var t: Node = player.call(&"interact_target")
	if t != null:
		_aim_at(goal + Vector3(0, 1.0, 0), 1.0 / 60.0, false)
		intent.interact = true
		_interact_cd = 0.8


func _unstick(dt: float) -> void:
	if _unstick_left > 0.0:
		_unstick_left -= dt
		intent.move = _unstick_dir
		intent.jump = rng.randf() < 0.05
		return
	if intent.move.length() < 0.3:
		_stuck_t = 0.0
		_stuck_pos = player.global_position
		return
	_stuck_t += dt
	if _stuck_t > 1.5:
		if player.global_position.distance_to(_stuck_pos) < 0.6:
			_note_blocking_door()
			_unstick_left = 0.8
			_unstick_dir = Vector2(rng.randf_range(-1, 1), -0.6).normalized()
			_path = PackedVector3Array()
		_stuck_t = 0.0
		_stuck_pos = player.global_position


# ---------------------------------------------------------------- report

func _report() -> void:
	var sorted := frames.duplicate()
	sorted.sort()
	var n := sorted.size()
	var stats := {}
	if n > 0:
		stats = {"frames": n, "p50": snappedf(sorted[int(n * 0.5)], 0.01), "p95": snappedf(sorted[mini(n - 1, int(n * 0.95))], 0.01),
			"p99": snappedf(sorted[mini(n - 1, int(n * 0.99))], 0.01), "worst": snappedf(sorted[n - 1], 0.01),
			"over_50ms": Array(sorted).filter(func(f: float) -> bool: return f > 50.0).size()}
	u.data["frame_ms"] = stats
	u.data["game_s"] = snappedf(_game_t, 0.1)
	u.data["wall_s"] = snappedf(float(Time.get_ticks_msec() - _wall0) / 1000.0, 0.1)
	u.data["deaths"] = deaths
	u.data["steps"] = steps
	u.data["peak_enemies_30m"] = peak_enemies
	u.data["stalls"] = stalls
	u.data["defence"] = defence
	u.data["detours"] = detours
	u.data["blocked_doors"] = _blocked_doors.map(func(d: Node3D) -> String: return String(d.name) if is_instance_valid(d) else "?")
	u.data["trace_tail"] = trace.slice(-25)
	var mission := _mission_node()
	if mission != null and mission.get("stats") is Dictionary:
		var s: Dictionary = mission.get("stats")
		u.data["mission_stats"] = {"time": s.get("time"), "kills": s.get("kills"), "melee_kills": s.get("melee_kills"), "damage_taken": s.get("damage_taken")}
	print("V2_FULLRUN %s" % JSON.stringify(u.data))
	u.check(bool(u.data.get("completed", false)), "M%d normally completed (%s)" % [mission_index + 1, u.data.get("stopped", "")])
	u.check(n > 0, "frame times recorded (%d frames)" % n)
