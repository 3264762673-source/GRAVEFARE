extends SceneTree
## D54-INT continuous campaign run (docs/execution/D54-INT.md 要做 5). Rendered, from the real entry
## scene, isolated settings (user://d54_int_run/run.cfg; the real settings file is never written).
## Chain, all through real input: main menu 开始任务 (fresh progress) or 任务选择 + row <from> (a later
## segment) -> the mission (intro skipped with a real key) -> the level's own pilot drives it ->
## interstage results -> real click on 下一关 -> next mission ... -> M5 战役完成.
## The pilots are the levels' existing drivers: tests/d54/m<N>_check.gd is instantiated as a plain
## object (it is never run as a tree) and its `_pilot(dt)` is called once per physics frame with the
## live player / intent / level / mission; it writes only player.intent. This script only owns the
## chain: menu entry, deaths (real 从检查点继续 / 重新开始 click), results and 下一关.
## Segments (engine-cli caps a run at 600 s): `from=<n>` starts at mission n through 任务选择 using
## the unlock / armour / best times the previous segment left in docs/execution/D54-INT/run/state.json
## (user:// is per run). A segment also ends on its own at a mission boundary once `budget=<s>` wall
## seconds are spent (default 300), or after mission `to=<n>`; the next segment continues from there.
## M5 diagnostics accept `m5_route=auto|yard|wing` and `m5_seed=<n>`; result data records both
## segment seed and the actual M5 pilot seed, route source, waypoint, position, and move input.
## Use `state_dir=<res://dir> state=<input> state_out=<output> result_file=<evidence>` to isolate probes.
## Missions whose scene is not in this build (M4 / M5 before their merge) end the chain normally.
##   engine-cli check run --project <wt> --script <wt>/tests/d54/int_campaign_run.gd --label D54-INT-RUN \
##       --resolution 1280x720 --timeout 600 -- from=1 [to=5] [budget=300] [seed=5400] [state=state.json]
## Prints D54_INT_RUN_RESULT from=A to=B checks=C failures=F; result.json + state.json hold the
## per-mission rows and the totals of every mission completed so far (all segments).

const Util = preload("res://tests/doom/check_util.gd")
const PILOTS: Array[String] = [
	"res://tests/d54/m1_check.gd",
	"res://tests/d54/m2_check.gd",
	"res://tests/d54/m3_check.gd",
	"res://tests/d54/m4_check.gd",
	"res://tests/d54/m5_check.gd",
]
const LEVEL_IDS: Array[String] = ["d54_belfry", "d54_foundry", "d54_railyard", "d54_reliquary", "d54_dawn"]
const NAMES: Array[String] = ["钟楼断讯", "炉心截流", "运棺铁轨", "逆取圣芯", "黎明撤离"]
const STATE_DIR := "res://docs/execution/D54-INT/run"
const FIXTURE_DIR := "user://d54_int_run"
const MAX_DEATHS := 5
const MISSION_GAME_CAP := 540.0
## Default wall-clock stop (s) before engine-cli's 600 s run limit; `wall_cap=<s>` overrides it.
const WALL_HARD_CAP := 588.0

var u: Util
var game: Node
var menus: Node
var settings: Node
var campaign: Resource
var from_n: int = 1
var to_n: int = 5
var budget_s: float = 300.0
var pilot_seed: int = 5400
var m5_route: String = "auto"
var m5_route_arg_supplied: bool = false
var m5_pilot_seed_override: int = -1
var m5_seed_arg_supplied: bool = false
var state_dir: String = STATE_DIR
## Later segments read this state and rewrite it unless state_out is supplied.
var state_file: String = "state.json"
var state_out: String = "state.json"
var result_file: String = ""
var wall_cap: float = WALL_HARD_CAP
var state: Dictionary = {}
var _wall0: int = 0
var _done: bool = false


func _initialize() -> void:
	_run.call_deferred()


func _arg(key: String, fallback: String) -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with(key + "="):
			return a.trim_prefix(key + "=")
	return fallback


func _has_arg(key: String) -> bool:
	for a in OS.get_cmdline_user_args():
		if a.begins_with(key + "="):
			return true
	return false


func _wall() -> float:
	return float(Time.get_ticks_msec() - _wall0) / 1000.0


func _run() -> void:
	u = Util.new(self)
	_wall0 = Time.get_ticks_msec()
	from_n = clampi(int(_arg("from", "1")), 1, 5)
	to_n = clampi(int(_arg("to", "5")), from_n, 5)
	budget_s = float(_arg("budget", "300"))
	pilot_seed = int(_arg("seed", "5400"))
	m5_route_arg_supplied = _has_arg("m5_route")
	m5_route = _arg("m5_route", "auto")
	m5_seed_arg_supplied = _has_arg("m5_seed")
	m5_pilot_seed_override = int(_arg("m5_seed", "-1"))
	state_dir = _arg("state_dir", STATE_DIR)
	state_file = _arg("state", "state.json")
	state_out = _arg("state_out", state_file)
	result_file = _arg("result_file", "")
	wall_cap = float(_arg("wall_cap", str(WALL_HARD_CAP)))
	u.data["segment"] = {
		"from": from_n,
		"to": to_n,
		"budget_s": budget_s,
		"seed": pilot_seed,
		"campaign_seed": pilot_seed,
		"m5_pilot_seed_expected": m5_pilot_seed_override if m5_seed_arg_supplied else pilot_seed + 5,
		"m5_pilot_seed_argument_supplied": m5_seed_arg_supplied,
		"m5_route_requested": m5_route,
		"m5_route_argument_supplied": m5_route_arg_supplied,
	}
	await u.enter_main(false)
	game = u.game_root()
	menus = game.get_node("MenuLayer/Menus")
	settings = game.get_node("GameSettings")
	campaign = game.get("campaign")
	await _frames(30)
	var real_path := String(settings.get("path"))
	if not _prepare_settings():
		_finish(real_path)
		return
	game.call(&"open_main_menu")
	await _frames(10)
	var index := from_n - 1
	if await _enter_first(index):
		while true:
			var outcome := await _play_mission(index)
			if outcome != "next":
				u.data["segment_end"] = outcome
				break
			index += 1
	_finish(real_path)


# ---------------------------------------------------------------- settings fixture


func _state_path(filename: String) -> String:
	return ProjectSettings.globalize_path(state_dir.path_join(filename))


func _prepare_settings() -> bool:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(state_dir))
	DirAccess.make_dir_recursive_absolute(FIXTURE_DIR)
	var cfg := ConfigFile.new()
	cfg.set_value("meta", "version", 1)
	cfg.set_value("progress", "training_done", true)
	if from_n == 1:
		state = {"missions": {}, "unlocked": 1, "armor_tier": 1, "armor_tier_seen": 1, "best": {}}
	else:
		if not FileAccess.file_exists(_state_path(state_file)):
			u.check(false, "from=%d needs the previous segment's state.json" % from_n)
			return false
		state = JSON.parse_string(FileAccess.get_file_as_string(_state_path(state_file)))
		u.check(
				int(state.get("unlocked", 1)) >= from_n,
				"previous segments unlocked mission %d (unlocked %d)" % [from_n, int(state.get("unlocked", 1))]
		)
		cfg.set_value("progress", "campaign_unlocked", int(state.get("unlocked", 1)))
		cfg.set_value("progress", "armor_tier", int(state.get("armor_tier", 1)))
		cfg.set_value("progress", "armor_tier_seen", int(state.get("armor_tier_seen", 1)))
		cfg.set_value("progress", "campaign_best", state.get("best", {}))
	var path := FIXTURE_DIR.path_join("run.cfg")
	cfg.save(path)
	settings.set("path", path)
	settings.call(&"load_settings")
	u.data["fixture"] = {"unlocked": int(settings.get("campaign_unlocked")), "armor_tier": int(settings.get("armor_tier"))}
	return true


# ---------------------------------------------------------------- menu entry (real input)


func _enter_first(index: int) -> bool:
	var start: Button = menus.call(&"start_mission_button")
	if index == 0:
		u.check(start.text == "开始任务", "fresh progress: the main menu reads 开始任务 (%s)" % start.text)
		await _click(start)
	else:
		await _click(menus.call(&"select_button"))
		await _frames(10)
		var page: Control = menus.call(&"mission_select")
		var row: Button = page.call(&"mission_button", index)
		u.check(page.is_visible_in_tree() and row != null and not row.disabled,
				"任务选择: mission %d is enterable with the carried unlock" % (index + 1))
		var locked_after := true
		for j in range(index + 1, 5):
			var later: Button = page.call(&"mission_button", j)
			if later != null and j >= int(settings.get("campaign_unlocked")):
				locked_after = locked_after and later.disabled
		u.check(locked_after, "任务选择: missions after the carried unlock stay locked")
		if row == null or row.disabled:
			return false
		await _click(row)
	return await _wait_level(index)


func _wait_level(index: int) -> bool:
	var level: Node = null
	for i in 900:
		await process_frame
		level = game.get("level")
		if level != null and String(level.get("level_id")) == LEVEL_IDS[index] and not bool(menus.call(&"v2_menu_visible")):
			break
	var ok := level != null and String(level.get("level_id")) == LEVEL_IDS[index]
	u.check(ok and int(game.get("campaign_index")) == index,
			"mission %d (%s) loaded as campaign mission %d" % [index + 1, LEVEL_IDS[index], index + 1])
	if not ok:
		return false
	await _frames(20)
	var intro: Node = level.get_node_or_null("IntroShot")
	if intro != null and bool(intro.get(&"active")):
		await _key(KEY_SPACE)
		await _frames(20)
	var card: Control = game.call(&"mission_title_card")
	u.check(String(card.call(&"card_text")) == "任务 %d · %s" % [index + 1, NAMES[index]],
			"title card 任务 %d · %s (%s)" % [index + 1, NAMES[index], String(card.call(&"card_text"))])
	u.data["shot_m%d_entry" % (index + 1)] = await u.screenshot("int_m%d_entry" % (index + 1))
	return true


# ---------------------------------------------------------------- one mission


## Plays mission `index` with its level pilot. Returns "next" after a real 下一关 click, or the
## reason the segment ends: "budget", "to", "no_next_in_build", "campaign_complete", "failed".
func _play_mission(index: int) -> String:
	var n := index + 1
	if not ResourceLoader.exists(PILOTS[index]):
		u.check(false, "M%d pilot %s exists" % [n, PILOTS[index]])
		return "failed"
	var drv: Object = (load(PILOTS[index]) as GDScript).new()
	var level: Node = game.get("level")
	var mission: Node = level.get_node("Mission")
	_done = false
	mission.connect(&"completed", _on_completed)
	_bind(drv, index)
	var entry: Dictionary = {}
	if index == 4:
		var entry_player: Node3D = game.get("player")
		entry = {
			"position": str(entry_player.global_position.snappedf(0.1)),
			"step": String(mission.call(&"current_step")),
			"health": entry_player.get("health"),
			"armor": entry_player.get("armor"),
			"armor_tier": int(settings.get("armor_tier")),
		}
	var game_t := 0.0
	var wall_start := _wall()
	var deaths: Array = []
	var peak := 0
	var stopped := ""
	var trail: Array = []
	var trail_t := 0.0
	var board_step_started_s := -1.0
	var board_nav_sample_t := -1.0
	var board_nav_trace: Array = []
	while true:
		await physics_frame
		var dt := 1.0 / float(Engine.physics_ticks_per_second)
		game_t += dt
		drv.set(&"_game_t", game_t)
		if _done:
			break
		var player: Node = game.get("player")
		if not bool(player.get("alive")) or bool(menus.call(&"v2_end_visible")):
			if bool(menus.call(&"v2_end_visible")) and _done:
				break
			deaths.append({"t": snappedf(game_t, 0.1), "killer": str(game.get("last_killer"))})
			if deaths.size() > MAX_DEATHS or not await _resume_after_death(deaths):
				stopped = "%d deaths" % deaths.size()
				break
			level = game.get("level")
			mission = level.get_node("Mission")
			if not mission.is_connected(&"completed", _on_completed):
				mission.connect(&"completed", _on_completed)
			_bind(drv, index)
			continue
		if game_t > MISSION_GAME_CAP or _wall() > wall_cap:
			stopped = "time cap (game %.0f s, wall %.0f s)" % [game_t, _wall()]
			break
		if mission.has_method(&"alive_count"):
			peak = maxi(peak, int(mission.call(&"alive_count")))
		var step: StringName = mission.call(&"current_step") if mission.has_method(&"current_step") else &""
		if index == 4 and step == &"m5_board" and board_step_started_s < 0.0:
			board_step_started_s = game_t
		trail_t += dt
		if trail_t >= 5.0:
			trail_t = 0.0
			trail.append(_trail_row(game_t, mission, drv, index))
		drv.call(&"_pilot", dt)
		if index == 4 and step == &"m5_board" and game_t - board_nav_sample_t >= 1.0:
			board_nav_sample_t = game_t
			var active_intent: Object = player.get("intent")
			var waypoint_value: Variant = drv.get("_last_board_waypoint") if "_last_board_waypoint" in drv else Vector3.INF
			board_nav_trace.append({
				"game_time": snappedf(game_t, 0.1),
				"route": String(drv.get("route")) if "route" in drv else "",
				"board_stage": int(drv.get("_board_stage")) if "_board_stage" in drv else -1,
				"approach_leg": int(drv.get("_board_approach_leg")) if "_board_approach_leg" in drv else -1,
				"position": str((player as Node3D).global_position.snappedf(0.1)),
				"waypoint": str(waypoint_value),
				"move_input": str(active_intent.get("move")),
				"is_aboard": bool(mission.call(&"is_aboard")),
			})
	var pilot_route := ""
	var pilot_board_stage := -1
	var pilot_board_trace: Array = []
	var pilot_seed_actual := -1
	if index == 4:
		if "route" in drv:
			pilot_route = String(drv.get("route"))
		var rng_value: Variant = drv.get("rng") if "rng" in drv else null
		if rng_value is RandomNumberGenerator:
			pilot_seed_actual = (rng_value as RandomNumberGenerator).seed
		if "_board_stage" in drv:
			pilot_board_stage = int(drv.get("_board_stage"))
		var trace_value: Variant = drv.get("_board_trace") if "_board_trace" in drv else null
		if trace_value is Array:
			pilot_board_trace = trace_value.duplicate(true)
	var intent: Object = (game.get("player") as Node).get("intent")
	intent.set(&"move", Vector2.ZERO)
	drv.free()
	var row := {"mission": n, "id": LEVEL_IDS[index], "completed": _done, "game_time": snappedf(game_t, 0.1),
		"wall_s": snappedf(_wall() - wall_start, 0.1), "deaths": deaths, "peak_alive": peak}
	if index == 4:
		row["entry"] = entry
		row["pilot_route"] = pilot_route
		row["pilot_route_requested"] = m5_route
		row["pilot_route_argument_supplied"] = m5_route_arg_supplied
		row["pilot_route_control"] = "seed_auto" if m5_route == "auto" else "explicit_cli"
		row["pilot_seed_actual"] = pilot_seed_actual
		row["pilot_seed_control"] = "explicit_m5_seed" if m5_seed_arg_supplied else "derived_from_segment"
		row["board_stage_final"] = pilot_board_stage
		row["board_step_started_s"] = snappedf(board_step_started_s, 0.1)
		row["board_trace"] = pilot_board_trace
		row["board_nav_trace"] = board_nav_trace
	u.check(_done, "M%d completed by its pilot through the campaign entry%s" % [n, "" if stopped.is_empty() else " (%s)" % stopped])
	if not _done:
		row["stopped"] = stopped
		row["trail"] = trail
		_record(row)
		return "failed"
	for i in 240:
		if bool(menus.call(&"v2_end_visible")):
			break
		await process_frame
	await _frames(10)
	var data: Dictionary = menus.call(&"v2_end_data")
	var text := String(menus.call(&"v2_end_text"))
	var stats: Dictionary = data.get("stats", {})
	row["time"] = float(stats.get("time", 0.0))
	row["kills"] = int(stats.get("kills", 0))
	row["rating"] = String(data.get("rating", ""))
	row["end_kind"] = String(data.get("kind", ""))
	u.check(bool(menus.call(&"v2_end_visible")), "M%d win shows the results screen" % n)
	var best := float(settings.call(&"campaign_best_time", StringName(LEVEL_IDS[index])))
	u.check(best > 0.0 and best <= float(row["time"]) + 0.01, "M%d best time %.1f s stored under %s" % [n, best, LEVEL_IDS[index]])
	var next_index := int(campaign.call(&"next_available", index))
	if index < 4:
		u.check(int(settings.get("campaign_unlocked")) >= n + 1, "M%d win unlocks mission %d" % [n, n + 1])
	u.data["shot_m%d_end" % n] = await u.screenshot("int_m%d_end" % n)
	var next_btn: Button = menus.call(&"v2_end_button", &"next")
	if index == int(campaign.call(&"count")) - 1:
		row["campaign_text"] = text
		u.check(StringName(data.get("kind", &"")) == &"campaign" and text.contains("战役完成"), "M5 win shows 战役完成")
		var summary: Dictionary = data.get("campaign", {})
		var rows: Array = summary.get("rows", [])
		u.check(rows.size() == 5 and bool((rows[4] as Dictionary).get("played", false)), "campaign table has five rows, M5 played")
		u.check(not next_btn.is_visible_in_tree(), "no 下一关 after the campaign")
		row["session_summary"] = summary
		_record(row)
		return "campaign_complete"
	_record(row)
	if next_index < 0:
		u.check(not next_btn.is_visible_in_tree(), "M%d: no 下一关 while mission %d is not in this build" % [n, n + 1])
		return "no_next_in_build"
	u.check(next_btn.is_visible_in_tree() and next_btn.text == "下一关", "M%d results offer 下一关" % n)
	if n >= to_n:
		return "to"
	if _wall() > budget_s:
		return "budget"
	await _click(next_btn)
	if not await _wait_level(next_index):
		return "failed"
	return "next" if next_index == index + 1 else "failed"


## Diagnostics row every 5 s of game time (kept only when the mission is not completed).
func _trail_row(game_t: float, mission: Node, drv: Object, index: int) -> Array:
	var player: Node3D = game.get("player")
	var tgt := game.get_node("ObjectiveState").get("target") as Node3D
	var step: String = String(mission.call(&"current_step")) if mission.has_method(&"current_step") else String(mission.get("phase"))
	var row: Array = [snappedf(game_t, 0.1), step, str(player.global_position.snappedf(0.1)),
		str(tgt.global_position.snappedf(0.1)) if tgt != null and is_instance_valid(tgt) else "",
		int(mission.call(&"alive_count")) if mission.has_method(&"alive_count") else -1, int(float(player.get("health")))]
	if index == 4:
		row.append(String(drv.get("route")) if "route" in drv else "")
		row.append(int(drv.get("_board_stage")) if "_board_stage" in drv else -1)
	return row


func _on_completed(_stats: Dictionary) -> void:
	_done = true


## Hands the live game objects to the level pilot (its own `_enter` does the same in a level check).
func _bind(drv: Object, index: int) -> void:
	var level: Node = game.get("level")
	var player: Node = game.get("player")
	player.call(&"set_input_owner", &"script")
	drv.set(&"u", u)
	drv.set(&"game", game)
	drv.set(&"menus", menus)
	drv.set(&"objective", game.get_node("ObjectiveState"))
	drv.set(&"player", player)
	drv.set(&"intent", player.get("intent"))
	drv.set(&"level", level)
	drv.set(&"mission", level.get_node("Mission"))
	drv.set(&"mode", "pilot")
	drv.set(&"_path", PackedVector3Array())
	drv.set(&"_target", null)
	if "hud" in drv:
		drv.set(&"hud", game.get_node("HudLayer/Hud"))
	if "cart" in drv and level.get_node_or_null("Track/Cart") != null:
		drv.set(&"cart", level.get_node("Track/Cart"))
	if index == 1 and "order" in drv:
		var order: Array[StringName] = [&"high", &"low"]
		drv.set(&"order", order)
	if index == 2 and "route" in drv:
		drv.set(&"route", "follow")
	if index == 4 and "route" in drv:
		# Auto leaves the route unset so the M5 pilot selects it from its seed.
		drv.set(&"route", "" if m5_route == "auto" else m5_route)
	var rng: Variant = drv.get(&"rng")
	if rng is RandomNumberGenerator and not drv.has_meta(&"seeded"):
		# Each level pilot keeps its own default seed (m<N>_check.gd: 5401 + index with seed=5400).
		var effective_seed := pilot_seed + 1 + index
		if index == 4 and m5_seed_arg_supplied:
			effective_seed = m5_pilot_seed_override
		(rng as RandomNumberGenerator).seed = effective_seed
		drv.set_meta(&"seeded", true)


func _resume_after_death(deaths: Array) -> bool:
	for i in 240:
		await process_frame
		if bool(menus.call(&"v2_end_visible")):
			break
	await _frames(30)
	var btn: Button = menus.call(&"v2_end_button", &"checkpoint")
	if btn == null or not btn.is_visible_in_tree():
		btn = menus.call(&"v2_end_button", &"retry")
	if btn == null or not btn.is_visible_in_tree():
		return false
	(deaths[-1] as Dictionary)["resume"] = String(btn.name)
	await _click(btn)
	for i in 600:
		await process_frame
		var player: Node = game.get("player")
		if player != null and bool(player.get("alive")) and not bool(menus.call(&"v2_end_visible")):
			break
	await _frames(30)
	return true


# ---------------------------------------------------------------- records


func _record(row: Dictionary) -> void:
	var missions: Dictionary = state.get("missions", {})
	missions[str(row["mission"])] = row
	state["missions"] = missions
	state["unlocked"] = int(settings.get("campaign_unlocked"))
	state["armor_tier"] = int(settings.get("armor_tier"))
	state["armor_tier_seen"] = int(settings.get("armor_tier_seen"))
	state["best"] = (settings.get("campaign_best") as Dictionary).duplicate()
	if not state_out.is_empty():
		var f := FileAccess.open(_state_path(state_out), FileAccess.WRITE)
		f.store_string(JSON.stringify(state, " "))
		f.close()


func _finish(real_path: String) -> void:
	var missions: Dictionary = state.get("missions", {})
	var total_time := 0.0
	var total_kills := 0
	var total_deaths := 0
	var done: Array[int] = []
	for k in 5:
		var row: Dictionary = missions.get(str(k + 1), {})
		if bool(row.get("completed", false)):
			done.append(k + 1)
			total_time += float(row.get("time", 0.0))
			total_kills += int(row.get("kills", 0))
			total_deaths += (row.get("deaths", []) as Array).size()
	u.data["missions"] = missions
	u.data["completed_missions"] = done
	u.data["totals"] = {"time": snappedf(total_time, 0.1), "kills": total_kills, "deaths": total_deaths}
	u.data["wall_s"] = snappedf(_wall(), 0.1)
	settings.set("path", real_path)
	u.check(String(settings.get("path")) == "user://brainrot_settings.cfg", "game settings path restored")
	if not result_file.is_empty():
		var evidence := FileAccess.open(_state_path(result_file), FileAccess.WRITE)
		if evidence != null:
			evidence.store_string(JSON.stringify(u.data, " "))
			evidence.close()
	u.finish("D54_INT_RUN_RESULT from=%d to=%d" % [from_n, to_n])


# ---------------------------------------------------------------- input helpers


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


func _frames(n: int) -> void:
	for i in n:
		await process_frame
