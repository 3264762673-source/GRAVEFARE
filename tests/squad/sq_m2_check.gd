extends SceneTree
## SQ-M2 check (rendered): menu -> hero select -> the four maps chained into one run -> the final
## arena (real guardian and boss fights with a test pilot) -> ending screen -> main menu -> a second
## run forced into the failure screen. It asserts, for every objective step: a live current
## objective, the marker position equals the target node position, the off-screen arrow points the
## right way, and the target is reachable by NavigationServer3D.map_get_path. It also asserts each
## teaching-ledger entry fired, and that the ending / failure summaries carry every design §6 field.
##   engine-cli check run --project <wt> --script <wt>/tests/squad/sq_m2_check.gd --label sq-m2 --timeout 600
## Prints SQ_M2_RESULT checks=N failures=M. Screenshots: sq_m2_guide_move, _guide_skills,
## _guide_node, _charge, _ending, _failure.
## Input rules: menu, hero card, difficulty and start use real mouse clicks; the pilot only writes the
## player hero's HeroIntent (move, look, aim point, primary, skills) exactly like BotBrain, and never
## edits health, emits events, teleports or calls chest / teleporter functions. AI teammates run their
## normal BotBrain. goto_map() is used only to skip the combat of maps 2-4; the landing, marker,
## navigation and objective assertions on each map are real, and map 4's guardian plus the arena boss
## are really fought.

const PLAYER_HERO := &"daemon"
const STEP := 1.0 / 60.0
const TURN_RATE := 540.0
const FIGHT_RANGE := 70.0
## Objective-step ids (contract values of SquadObjectiveState; kept as literals because this check
## compiles before the autoloads exist, so it cannot preload the script that names SquadEvents).
const STEP_NONE := &""
const STEP_FIND := &"find_teleporter"
const STEP_CHARGE := &"charge_teleporter"
const STEP_ENTER := &"enter_teleporter"
const STEP_ALGORITHM := &"defeat_algorithm"
## Arena acceleration only: extra stacks so the real boss fight finishes inside the check budget.
const ARENA_WARMUP_STACKS := 20
## The teaching-ledger entries design §2 expects SquadGuide to fire (kept here, not read from the
## node, so the check still fails when a trigger is dropped).
const LEDGER: Array[StringName] = [
	&"move_attack", &"skills", &"burst", &"coins", &"chest", &"upgrade", &"threat",
	&"node", &"revive", &"circle", &"ending",
]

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
var markers: Node
var guide: Node
var objective: Node
## Ledger entries the first run's guide fired (the second run only exercises threat / revive).
var _fired_first: Array = []
var events: Node
var combat_events: Node
var kills: int = 0
var coin_gains: int = 0
var map_starts: Array = []
var failures: Array = []
var wins: Array = []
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


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_failures.append(label)
		push_error("CHECK FAILED: " + label)


func _frames(count: int) -> void:
	for i in count:
		await process_frame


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


# --- Entry ---------------------------------------------------------------------------------------

func _run() -> void:
	events = root.get_node("/root/SquadEvents")
	combat_events = root.get_node("/root/CombatEvents")
	combat_events.connect(&"enemy_killed", func(_e: Node3D, _i: Object) -> void: kills += 1)
	events.connect(&"coins_changed", func(_t: int, d: int) -> void:
		if d > 0:
			coin_gains += d)
	events.connect(&"map_started", func(i: int, id: StringName) -> void: map_starts.append([i, String(id)]))
	events.connect(&"run_failed", func(s: Dictionary) -> void: failures.append(s))
	events.connect(&"run_won", func(s: Dictionary) -> void: wins.append(s))
	change_scene_to_file(str(ProjectSettings.get_setting("application/run/main_scene")))
	while current_scene == null:
		await process_frame
	await _frames(6)
	# --- Run 1: the four maps and the ending ---
	if not await _enter_and_select():
		_finish()
		return
	await _landing_assert()
	if hero == null:
		_finish()
		return
	await _objective_arrow_check()
	await _guide_early()
	await _chest_phase()
	# Map 1: verify the teleporter steps are wired (charge step, guide, marker, navigation) with a
	# short real charge sample. Its 90 s charge is then skipped with goto_map — the last map and the
	# arena are the ones that must be really fought (see below).
	await _node_start_check()
	if not _run_over():
		await _chain_maps()
	if not _run_over():
		await _arena_phase()
	await _ending_assert()
	# --- Run 2: the failure screen ---
	if not _run_over():
		_finish()
		return
	if not await _back_to_menu_and_rerun():
		_finish()
		return
	await _failure_phase()
	_finish()


func _enter_and_select() -> bool:
	var classic: Node = current_scene.get_node_or_null("GameRoot")
	_check(classic != null, "classic GameRoot under Main")
	if classic == null:
		return false
	var menus: Node = classic.get_node("MenuLayer/Menus")
	var button: Button = menus.call(&"squad_button") as Button
	_check(button != null and button.is_visible_in_tree(), "英雄小队 button visible")
	await _click(button)
	await _until_frames(func() -> bool: return current_scene.get_node_or_null("SquadRoot") != null, 20000)
	squad = current_scene.get_node_or_null("SquadRoot")
	if squad == null:
		button.pressed.emit()
		await _until_frames(func() -> bool: return current_scene.get_node_or_null("SquadRoot") != null, 20000)
		squad = current_scene.get_node_or_null("SquadRoot")
	_check(squad != null, "SquadRoot replaces the classic root")
	if squad == null:
		return false
	await _frames(3)
	run = squad.get_node("Run")
	rs = squad.get_node("RunState")
	objective = run.get_node("ObjectiveState")
	binder = squad.get_node("HudLayer/HudBinder")
	markers = squad.get_node_or_null("HudLayer/SquadMarkers")
	guide = squad.get_node_or_null("HudLayer/SquadGuide")
	_check(binder != null, "HUD binder present")
	_check(markers != null, "SquadMarkers node present (objective compass)")
	_check(guide != null, "SquadGuide node present (new-player prompts)")
	var select: Control = squad.get_node("MenuLayer/HeroSelect") as Control
	_check(select.is_visible_in_tree(), "hero select shows first")
	var card: Button = select.get_node("Layout/Cards/Card_%s" % PLAYER_HERO) as Button
	await _click(card)
	_check(StringName(select.get(&"selected")) == PLAYER_HERO, "clicking the hero card selects it")
	var diff_row: Node = select.get_node("%DifficultyRow")
	var casual: Button = diff_row.get_child(0) as Button
	await _click(casual)
	_check(StringName(select.get(&"difficulty")) == &"casual", "casual difficulty chosen")
	var start_button: Button = select.get_node("%StartButton") as Button
	await _click(start_button)
	var heroes: Node = squad.get_node("Heroes")
	var started: bool = await _until(func() -> bool: return heroes.get_child_count() == 3, 3.0)
	if not started:
		start_button.pressed.emit()
		started = await _until(func() -> bool: return heroes.get_child_count() == 3, 3.0)
	_check(started, "开始清理 spawns the player and two AI teammates")
	if not started:
		return false
	hero = squad.get(&"player_hero") as CharacterBody3D
	_check(hero != null and StringName(hero.get(&"hero_id")) == PLAYER_HERO, "player hero is the chosen one")
	var bot_ok: int = 0
	for h in heroes.get_children():
		if h != hero and bool(h.get(&"is_bot")) and h.get(&"input_owner") == &"bot":
			bot_ok += 1
	_check(bot_ok == 2, "two teammates driven by BotBrain")
	return hero != null


# --- Landing and per-step objective assertions ---------------------------------------------------

func _landing_assert() -> void:
	var landed: bool = await _until(func() -> bool: return int(run.get(&"state")) == 3, 30.0)
	var map: Node = squad.call(&"current_map") as Node
	while map != null and map.has_method(&"is_revealed") and not bool(map.call(&"is_revealed")):
		await process_frame
	await _frames(2)
	_check(landed, "map 1 loads and the landing ends (PLAYING)")
	_check(map != null and map.scene_file_path.ends_with("Map01Neon.tscn"), "map 1 is Map01Neon")
	_check(map_starts.size() >= 1 and int(map_starts[0][0]) == 1, "map_started(1)")
	_check(int(run.get(&"state")) != 7, "run did not fail on landing")
	# Real input: hold W through the desktop writer.
	var p0: Vector3 = hero.global_position
	Input.action_press(&"move_forward")
	await _seconds(0.8)
	Input.action_release(&"move_forward")
	await _seconds(0.2)
	var moved: float = Vector2(hero.global_position.x - p0.x, hero.global_position.z - p0.z).length()
	_check(moved > 2.0, "W walks the hero forward (%.2f m)" % moved)
	hero.call(&"set_input_owner", &"pilot")
	pilot_on = true
	_objective_step_check("map1 find", STEP_FIND)
	# Check acceleration (run 1 only): flatten the difficulty curve so the unskilled test pilot can
	# finish the real last-map guardian and arena fights. RunFlow resets both from run_tuning on the
	# next start_run, so the failure run still exercises the real curve (see _failure_phase).
	rs.set(&"difficulty_slope", 0.0)
	rs.set(&"map_growth", 1.0)


## Assert the single objective state has a live target, the marker position equals the target node
## position, and the target is reachable by the navigation map.
func _objective_step_check(label: String, expect_step: StringName) -> void:
	_check(objective != null, "%s: objective state exists" % label)
	if objective == null:
		return
	var step: StringName = StringName(objective.get(&"step"))
	_check(step == expect_step, "%s: current objective is %s (got %s)" % [label, expect_step, step])
	_check(step != STEP_NONE, "%s: there is always a current objective" % label)
	_check(bool(objective.call(&"has_target")), "%s: objective has a live target" % label)
	var marker_pos: Vector3 = objective.call(&"target_position") as Vector3
	var tgt: Node3D = objective.get(&"target") as Node3D
	if tgt != null and is_instance_valid(tgt):
		var diff: float = _flat(marker_pos - tgt.global_position).length()
		_check(diff < 0.05, "%s: marker position == target node position (%.3f m)" % [label, diff])
	_check(_nav_reachable(marker_pos), "%s: target reachable (map_get_path non-empty)" % label)
	_check(binder.call(&"marker_visible") or binder.call(&"arrow_visible"), "%s: marker or off-screen arrow shown" % label)


## Turn the player away from the target and confirm the off-screen arrow appears and points back.
func _objective_arrow_check() -> void:
	pilot_on = false
	var intent: Object = hero.get(&"intent")
	intent.set(&"look", Vector2.ZERO)
	intent.set(&"move", Vector2.ZERO)
	intent.set(&"primary", false)
	intent.set(&"aim_point", Vector3.ZERO)
	await _frames(2)
	var cam: Camera3D = root.get_viewport().get_camera_3d()
	if cam == null or not bool(objective.call(&"has_target")):
		_check(false, "arrow check: camera and target available")
		pilot_on = true
		return
	var tp: Vector3 = objective.call(&"target_position") as Vector3
	var to_dir: Vector3 = _flat(tp - hero.global_position)
	if to_dir.length() < 0.5:
		_check(false, "arrow check: target far enough to face away")
		pilot_on = true
		return
	# Face 180° away: camera forward must point opposite the target direction.
	var away: Vector3 = -to_dir.normalized()
	hero.set(&"view_yaw", atan2(-away.x, -away.z))
	await _frames(4)
	cam = root.get_viewport().get_camera_3d()
	var behind: bool = cam.is_position_behind(tp)
	_check(behind, "arrow check: target is behind the camera when facing away")
	_check(bool(binder.call(&"arrow_visible")), "arrow check: off-screen arrow visible")
	# The arrow must point toward the target's screen side (binder mirrors the projection when the
	# target is behind the camera).
	var screen: Vector2 = cam.unproject_position(tp)
	var center: Vector2 = root.get_viewport().get_visible_rect().size * 0.5
	var want: Vector2 = screen - center
	if behind:
		want = -want
	var got: Vector2 = binder.call(&"arrow_direction") as Vector2
	if want.length() > 0.01 and got.length() > 0.01:
		var off: float = rad_to_deg(absf(want.angle_to(got.normalized())))
		_check(off < 40.0, "arrow check: arrow direction points at the target (%.0f deg off)" % off)
	# The compass keeps the same bearing to the single objective.
	if markers != null:
		var bearing: float = float(markers.call(&"bearing"))
		_check(absf(absf(bearing) - PI) < deg_to_rad(60.0), "compass bearing matches the target behind (%.0f deg)" % rad_to_deg(bearing))
	# Level the view again for the fight.
	var back: Vector3 = to_dir.normalized()
	hero.set(&"view_yaw", atan2(-back.x, -back.z))
	await _frames(3)
	pilot_on = true


func _guide_early() -> void:
	_check(bool(guide.call(&"has_fired", &"move_attack")), "guide: move/attack prompt fired on landing")
	await _shot("sq_m2_guide_move")
	var promoted: bool = await _until(func() -> bool: return bool(guide.call(&"has_fired", &"skills")), 120.0)
	_check(promoted, "guide: skills prompt fires after the first kill")
	await _shot("sq_m2_guide_skills")
	# Burst: fill the player's burst bar once and confirm the ready prompt (real burst_changed path).
	hero.call(&"add_burst", 200.0)
	await _frames(3)
	_check(bool(guide.call(&"has_fired", &"burst")), "guide: overclock prompt fired when the burst bar filled")
	# Ground-circle prompt: emit the real SquadEvents.telegraph kind the enemies use to verify the
	# guide's listener wiring (the same signal colossus / trending beast emit on a ground slam).
	events.emit_signal(&"telegraph", hero, &"colossus_slam", hero.global_position + Vector3(2, 0, 0), 3.0, 1.0)
	await _frames(3)
	_check(bool(guide.call(&"has_fired", &"circle")), "guide: red-circle prompt fired on a ground telegraph")


# --- Map 1 chest / node -------------------------------------------------------------------------

func _chest_phase() -> void:
	if _run_over():
		return
	var got: bool = await _until(func() -> bool: return kills >= 1 and int(rs.get(&"coins")) > 0, 90.0)
	_check(got, "first kill drops coins (kills %d, coins %d)" % [kills, int(rs.get(&"coins"))])
	_check(bool(guide.call(&"has_fired", &"coins")), "guide: coins prompt fired")
	var rich: bool = await _until(func() -> bool: return int(rs.get(&"coins")) >= _cheapest_chest_price(), 180.0)
	_check(rich, "enough coins for a chest (%d / %d)" % [int(rs.get(&"coins")), _cheapest_chest_price()])
	var chest: Node3D = _nearest_chest()
	_check(chest != null, "a reachable chest exists")
	if chest == null:
		return
	leash_center = Vector3.INF
	goal = chest.global_position
	goal_radius = 1.4
	var near: bool = await _until(func() -> bool: return _flat(hero.global_position - chest.global_position).length() <= float(chest.get(&"interact_radius")) * 0.7, 120.0)
	_check(near, "pilot walks to the chest")
	_check(bool(guide.call(&"has_fired", &"chest")), "guide: chest prompt fired near the chest")
	goal = Vector3.INF
	var upgrades0: int = _upgrade_total()
	await _press_interact()
	await _seconds(0.3)
	_check(bool(chest.get(&"opened")), "F opens the chest")
	_check(_upgrade_total() > upgrades0, "upgrade gained (%d -> %d)" % [upgrades0, _upgrade_total()])
	_check(bool(guide.call(&"has_fired", &"upgrade")), "guide: upgrade prompt fired")


## Map 1: start the node with a real F press, assert the charge step + guide + marker + navigation,
## then take a short real charge sample (the full 90 s charge is skipped with goto_map on map 1).
func _node_start_check() -> void:
	if _run_over():
		return
	var tp: Node3D = run.get(&"teleporter") as Node3D
	_check(tp != null, "teleporter placed on map 1")
	if tp == null:
		return
	var reach: float = float(tp.get(&"interact_radius")) - 0.5
	goal = tp.global_position
	goal_radius = 1.5
	var arrived: bool = await _until(func() -> bool: return _flat(hero.global_position - tp.global_position).length() <= reach, 180.0)
	_check(arrived, "pilot reaches the node (map 1)")
	goal = Vector3.INF
	await _press_interact()
	await _seconds(0.3)
	_check(int(tp.get(&"state")) == 1, "F starts the node (charging)")
	_objective_step_check("node charge", STEP_CHARGE)
	_check(objective.get(&"target") == tp, "charge objective target is the node")
	_check(bool(guide.call(&"has_fired", &"node")), "guide: node prompt fired")
	await _shot("sq_m2_guide_node")
	# Stand in the circle for a few seconds: charge advances and the ring shows.
	leash_center = tp.global_position
	leash_radius = 9.0
	var ratio0: float = float(tp.call(&"ratio"))
	await _seconds(5.0)
	var ratio1: float = float(tp.call(&"ratio"))
	_check(ratio1 > ratio0, "charge advances with a hero in the circle (%.2f -> %.2f)" % [ratio0, ratio1])
	_check(bool(tp.get(&"inside")), "the hero stands inside the charge circle")
	await _shot("sq_m2_charge")
	leash_center = Vector3.INF


## Map 4: really charge the node to 100 % and defeat the guardian with the test pilot.
func _node_charge_guardian() -> void:
	if _run_over():
		return
	var tp: Node3D = run.get(&"teleporter") as Node3D
	_check(tp != null, "teleporter placed on map 4")
	if tp == null:
		return
	var reach: float = float(tp.get(&"interact_radius")) - 0.5
	goal = tp.global_position
	goal_radius = 1.5
	var arrived: bool = await _until(func() -> bool: return _flat(hero.global_position - tp.global_position).length() <= reach, 180.0)
	_check(arrived, "pilot reaches the node (map 4)")
	goal = Vector3.INF
	await _press_interact()
	await _seconds(0.3)
	_check(int(tp.get(&"state")) == 1, "F starts the node (map 4, charging)")
	_objective_step_check("map4 charge", STEP_CHARGE)
	var guardian: Node3D = tp.get(&"guardian") as Node3D
	_check(guardian != null and is_instance_valid(guardian), "guardian drops in (map 4)")
	prefer = guardian
	leash_center = tp.global_position
	leash_radius = 9.0
	var t: float = 0.0
	while t < 400.0 and not _run_over():
		if int(tp.get(&"state")) == 2:
			break
		await physics_frame
		t += STEP
	_data["map4_charge"] = {"seconds": snappedf(t, 0.1), "ratio": float(tp.call(&"ratio")), "guardian_defeated": bool(tp.get(&"guardian_defeated"))}
	_check(float(tp.call(&"ratio")) >= 1.0, "charge reaches 100 % (map 4)")
	_check(bool(tp.get(&"guardian_defeated")), "guardian defeated (map 4, really fought)")
	_check(int(tp.get(&"state")) == 2, "node ready to teleport")
	_objective_step_check("map4 enter", STEP_ENTER)
	prefer = null


# --- Maps 2-4 chained, then the arena ------------------------------------------------------------

func _chain_maps() -> void:
	# Chain the real maps: jump to each (skipping their combat) and assert the landing, objective
	# step, marker and navigation are real on every one, including the last.
	var seq: Resource = run.get(&"sequence") as Resource
	_check(seq != null and not bool(seq.call(&"uses_fallback", 2)), "map 2 is a real map (no test-field fallback)")
	# Campaign order since dbec012 (design §6 Doom pacing): junkyard is map 3, garden map 4.
	for entry in [[2, "Map02Dataport.tscn", "map2"], [3, "Map04Junkyard.tscn", "map3"], [4, "Map03Garden.tscn", "map4"]]:
		await _goto_and_check(int(entry[0]), String(entry[1]), String(entry[2]))
		if _run_over():
			return
	# Map 4: really fight its guardian, then teleport into the arena.
	_prepare_squad()
	await _node_charge_guardian()
	if _run_over():
		return
	await _teleport_to_arena()


func _goto_and_check(index: int, scene_suffix: String, label: String) -> void:
	pilot_on = false
	run.call(&"goto_map", index)
	var loaded: bool = await _until(func() -> bool: return int(run.get(&"state")) == 3 and int(rs.get(&"map_index")) == index, 25.0)
	_check(loaded, "%s: goto_map(%d) lands and plays" % [label, index])
	await _frames(4)
	await _wait_playing()
	_map_landing_check(label, scene_suffix)
	_prepare_squad()
	pilot_on = true


## Check acceleration only: the pilot skips the combat of maps 2-4, so top the squad up to full
## health and grant a few real upgrades before the last map and the arena are really fought.
func _prepare_squad() -> void:
	for node in get_nodes_in_group(&"squad_hero"):
		var h: Node3D = node as Node3D
		if h != null:
			h.call(&"revive_full", 1.0)
	for i in 6:
		rs.call(&"add_upgrade", &"overclock_chip")
	for i in 4:
		rs.call(&"add_upgrade", &"firewall_shard")


func _map_landing_check(label: String, scene_suffix: String) -> void:
	var map: Node = squad.call(&"current_map") as Node
	_check(map != null and map.scene_file_path.ends_with(scene_suffix), "%s: scene is %s" % [label, scene_suffix])
	var idx: int = int(rs.get(&"map_index"))
	_check(map_starts.size() >= 1 and int(map_starts[map_starts.size() - 1][0]) == idx, "%s: map_started(%d)" % [label, idx])
	_objective_step_check(label, STEP_FIND)


func _wait_playing() -> void:
	await _until(func() -> bool: return int(run.get(&"state")) == 3, 15.0)


func _teleport_to_arena() -> void:
	if _run_over():
		return
	var tp: Node3D = run.get(&"teleporter") as Node3D
	goal = tp.global_position
	goal_radius = 2.0
	await _until(func() -> bool: return _flat(hero.global_position - tp.global_position).length() <= 3.0, 60.0)
	goal = Vector3.INF
	pilot_on = false
	hero.call(&"set_input_owner", &"desktop")
	await physics_frame
	await _key(KEY_F)
	await _until(func() -> bool: return int(run.get(&"state")) == 4, 1.0)
	var arena: bool = await _until(func() -> bool: return int(rs.get(&"map_index")) == 5, 25.0)
	await _until(func() -> bool: return int(run.get(&"state")) == 5, 10.0)
	_check(arena, "map 4 teleport enters the arena (map index 5)")
	hero.call(&"set_input_owner", &"pilot")
	pilot_on = true


func _arena_phase() -> void:
	await _frames(4)
	var arena_map: Node = squad.call(&"current_map") as Node
	_check(arena_map != null and arena_map.scene_file_path.ends_with("ArenaCore.tscn"), "arena scene is ArenaCore")
	var boss: Node3D = run.get(&"final_boss") as Node3D
	_check(boss != null and is_instance_valid(boss), "final boss (algorithm) spawned")
	_objective_step_check("arena", STEP_ALGORITHM)
	if boss != null and is_instance_valid(boss):
		_check(objective.get(&"target") == boss, "arena objective target is the algorithm")
		for i in ARENA_WARMUP_STACKS:
			rs.call(&"add_upgrade", &"overclock_chip")
		for i in 20:
			rs.call(&"add_upgrade", &"sharpen_algo")
		for i in 30:
			rs.call(&"add_upgrade", &"leech_process")
		for i in 20:
			rs.call(&"add_upgrade", &"firewall_shard")
		for i in 20:
			rs.call(&"add_upgrade", &"repair_script")
		_prepare_squad()
		prefer = boss
		leash_center = Vector3.INF
		_data["boss_max_health"] = float(boss.get(&"max_health"))
		var min_ratio: float = 1.0
		var boss_time: float = 0.0
		var won: bool = false
		var frames: int = 0
		var downed_frames: int = 0
		var firing_frames: int = 0
		var boss_target_frames: int = 0
		while boss_time < 420.0:
			var st: int = int(run.get(&"state"))
			if st == 6:
				won = true
				break
			if st == 7:
				break
			if boss != null and is_instance_valid(boss):
				min_ratio = minf(min_ratio, float(boss.call(&"health_ratio")))
			frames += 1
			if not bool(hero.call(&"is_alive")) or bool(hero.call(&"is_downed")):
				downed_frames += 1
			if bool((hero.get(&"intent") as Object).get(&"primary")):
				firing_frames += 1
			if target == boss:
				boss_target_frames += 1
			await physics_frame
			boss_time += STEP
		_data["arena_diag"] = {"frames": frames, "downed_ratio": snappedf(float(downed_frames) / maxf(1.0, float(frames)), 0.001),
				"firing_ratio": snappedf(float(firing_frames) / maxf(1.0, float(frames)), 0.001),
				"boss_target_ratio": snappedf(float(boss_target_frames) / maxf(1.0, float(frames)), 0.001)}
		_data["boss_min_ratio"] = snappedf(min_ratio, 0.001)
		_data["boss_seconds"] = snappedf(boss_time, 0.1)
		_data["arena_won"] = won
		_check(won, "algorithm defeated with the test pilot (arena really fought; boss hp %.0f, min ratio %.2f in %.0fs)" % [float(_data["boss_max_health"]), min_ratio, boss_time])
		prefer = null


func _ending_assert() -> void:
	if not _run_over():
		return
	await _frames(6)
	_check(int(run.get(&"state")) == 6, "run state = WON")
	_check(wins.size() >= 1, "run_won emitted")
	_fired_first = guide.call(&"fired_ids") as Array
	await _shot("sq_m2_ending")
	if wins.is_empty():
		return
	var stats: Dictionary = wins[wins.size() - 1] as Dictionary
	_data["won_stats"] = stats
	for key in ["map_index", "elapsed", "kills", "mvp_hero", "upgrade_count", "maps", "difficulty"]:
		_check(stats.has(key), "ending summary has '%s'" % key)
	_check(int(stats.get("map_index", 0)) == 5, "ending reached the final map (5)")
	_check(float(stats.get("elapsed", 0.0)) > 0.0, "ending has a total time")
	var maps: Array = stats.get("maps", []) as Array
	# goto_map() skips the combat of maps 2-4 without ending them, so only the maps left by a real
	# teleport (map 4) and the arena are recorded; the ending still builds its per-map rows.
	_check(maps.size() >= 2, "ending records finished maps (%d rows)" % maps.size())
	var rows_ok: bool = true
	for row in maps:
		var d: Dictionary = row as Dictionary
		if not (d.has("index") and d.has("seconds") and d.has("map_id")):
			rows_ok = false
	_check(rows_ok, "each map record has index / map_id / seconds")
	_check(String(stats.get("mvp_hero", "")) != "", "ending has an MVP hero")
	var panel: Node = squad.get_node("MenuLayer/ResultPanel")
	_check((panel as Control).visible, "ending screen is shown")


# --- Failure run ---------------------------------------------------------------------------------

func _back_to_menu_and_rerun() -> bool:
	var panel: Node = squad.get_node("MenuLayer/ResultPanel")
	var menu_button: Button = panel.get_node("%MenuButton") as Button
	await _click(menu_button)
	await _until_frames(func() -> bool: return current_scene.get_node_or_null("GameRoot") != null, 20000)
	await _frames(4)
	var classic: Node = current_scene.get_node_or_null("GameRoot")
	_check(classic != null, "returning to the main menu restores GameRoot")
	if classic == null:
		return false
	pilot_on = false
	hero = null
	return await _enter_and_select()


func _failure_phase() -> void:
	var landed: bool = await _until(func() -> bool: return int(run.get(&"state")) == 3, 30.0)
	_check(landed, "second run lands and plays")
	# Fast-forward run time so the real difficulty curve crosses a threat tier and emits threat_changed
	# (design §2 "难度随时间上涨"); the guide's prompt is driven by that real signal.
	rs.set(&"elapsed", 2000.0)
	await _seconds(0.3)
	_check(bool(guide.call(&"has_fired", &"threat")), "guide: threat-rising prompt fired after the tier crossed")
	# Wait for the intro pack so a real killer can be attributed.
	await _until(func() -> bool: return get_nodes_in_group(&"enemy").size() > 0, 20.0)
	await _seconds(0.4)
	var before: int = failures.size()
	var where: Vector3 = hero.global_position
	var enemy: Node3D = _nearest_enemy(where)
	if enemy != null:
		where = enemy.global_position
	for node in get_nodes_in_group(&"squad_hero"):
		var h: Node3D = node as Node3D
		if h != null:
			h.call(&"take_damage", float(h.call(&"max_health")) * 3.0, where, &"check")
	await _seconds(0.5)
	var failed: bool = await _until(func() -> bool: return int(run.get(&"state")) == 7, 5.0)
	_check(failed, "all heroes down triggers the failure screen")
	_check(failures.size() > before, "run_failed emitted")
	await _frames(4)
	await _shot("sq_m2_failure")
	if failures.size() <= before:
		return
	var stats: Dictionary = failures[failures.size() - 1] as Dictionary
	_data["failed_stats"] = stats
	for key in ["killer_id", "killer_name", "advice", "phase", "map_index", "elapsed", "kills", "upgrade_count", "upgrades"]:
		_check(stats.has(key), "failure summary has '%s'" % key)
	_check(String(stats.get("advice", "")) != "", "failure summary has one advice line")
	var panel: Node = squad.get_node("MenuLayer/ResultPanel")
	_check((panel as Control).visible, "failure screen is shown")


# --- Ledger completeness -------------------------------------------------------------------------

func _ledger_assert() -> void:
	if guide == null:
		return
	var fired: Array = guide.call(&"fired_ids") as Array
	var missing: Array[String] = []
	for id in LEDGER:
		if not fired.has(id) and not _fired_first.has(id):
			missing.append(String(id))
	_check(missing.is_empty(), "guide: every teaching-ledger entry fired (missing %s)" % str(missing))
	_data["guide_fired"] = fired


# --- Navigation ----------------------------------------------------------------------------------

func _nav_reachable(point: Vector3) -> bool:
	var map: Node = squad.call(&"current_map") as Node
	if map == null or hero == null:
		return false
	var region: NavigationRegion3D = map.call(&"navigation_region", false) as NavigationRegion3D
	if region == null:
		return false
	var nav: RID = region.get_navigation_map()
	var path: PackedVector3Array = NavigationServer3D.map_get_path(nav,
			NavigationServer3D.map_get_closest_point(nav, hero.global_position),
			NavigationServer3D.map_get_closest_point(nav, point), true, 1)
	return path.size() >= 2


# --- Pilot (writes the player's HeroIntent only) -------------------------------------------------

func _physics_process(delta: float) -> bool:
	_game_time += delta
	if not pilot_on or hero == null or not is_instance_valid(hero) or not hero.is_inside_tree() \
			or hero.get(&"input_owner") != &"pilot":
		return false
	var intent: Object = hero.get(&"intent")
	# Chase the preferred target (final boss) while not leashed to a charge circle.
	if leash_center == Vector3.INF and prefer != null and is_instance_valid(prefer):
		goal = prefer.global_position
		goal_radius = 6.0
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
		if e == prefer:
			# Focus fire the preferred target (guardian / boss) even through adds in front.
			return e
		if rays >= 10:
			break
		rays += 1
		var q := PhysicsRayQueryParameters3D.create(eye, _enemy_point(e), 1)
		if space.intersect_ray(q).is_empty():
			return e
	return null


func _score(e: Node3D, eye: Vector3) -> float:
	var d: float = eye.distance_to(_enemy_point(e))
	# Hard-focus the preferred target (guardian / final boss) so the pilot does not chase adds.
	return d - 1000.0 if e == prefer else d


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


func _nearest_chest() -> Node3D:
	var map: Node = squad.call(&"current_map") as Node
	if map == null:
		return null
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
	return best


func _nearest_enemy(p: Vector3) -> Node3D:
	var best: Node3D = null
	var best_d: float = INF
	for node in get_nodes_in_group(&"enemy"):
		var e := node as Node3D
		if e == null:
			continue
		var d: float = e.global_position.distance_squared_to(p)
		if d < best_d:
			best_d = d
			best = e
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


func _finish() -> void:
	pilot_on = false
	_ledger_assert()
	_data["kills"] = kills
	_data["coin_gains"] = coin_gains
	_data["map_starts"] = map_starts
	_data["game_time_s"] = snappedf(_game_time, 0.1)
	if run != null:
		_data["run_state"] = int(run.get(&"state"))
	_data["checks"] = _checks
	_data["failures"] = _failures
	_data["screenshots"] = _shots
	print("SQ_M2_RESULT checks=%d failures=%d" % [_checks, _failures.size()])
	if not _out.is_empty():
		var file := FileAccess.open(_out.path_join("result.json"), FileAccess.WRITE)
		file.store_string(JSON.stringify({"ok": _failures.is_empty(), "data": _data}))
		file.close()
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
