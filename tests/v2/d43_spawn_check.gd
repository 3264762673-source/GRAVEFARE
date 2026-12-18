extends SceneTree
## D43-SPAWN: M1 (v2_hall) spawn pressure + notice probe, rendered at 1280x720.
##   engine-cli check run --project <game> --script <game>/tests/v2/d43_spawn_check.gd \
##       --resolution 1280x720 --timeout 300 --label D43-SPAWN
## What it measures (docs/execution/D43-SPAWN.md):
##   - opening pack read: 6 feeding, time until visible, time/distance of the first shot and hit;
##   - gate three-beat: stage 1/2/3 at 1.5/4.0/6.5 s of defence, and that no side-corridor spawn
##     exists before stage 3;
##   - relay hold: 20 s progress while the player stays inside the 6 m circle (one short step out
##     exercises the "back to the relay" notice, then the hold resumes);
##   - D-47 peak pressure under a 0.5 kills/s clear rate (D47-DESIGN §4): peak alive and inside
##     30 m reach 19, never above the 19 ceiling, and 19 alive still holds for a sustained span;
##   - notices: the D-43 short keys, <= 18 characters, every key at most once, no two mission keys
##     in the same frame, plus short objective defaults;
##   - evac: door opens, objective switches, the trickle still spawns threats, the player can walk
##     through the door; fresh state on the second entry.
## Fixtures, clearly not human evidence: the player is invulnerable, holds the relay by standing on
## it, and a scripted CombatRules kill removes one xeno every 1/0.5 s through `_kill_one()`. Movement
## into the evac door is real intent input. The 3.2 s intro is disabled in memory so the timing
## starts at the mission's first physics frame.

const Util = preload("res://tests/doom/check_util.gd")
const KILL_RATE := 0.5
const PEAK_MIN := 19
const PEAK_MAX := 19

var u: Util
var game: Node
var menus: Node
var player: Node3D
var intent: RefCounted
var mission: Node
var level: Node
var enemies: Node
var relay: Node3D
var evac: Node3D
var gate_left: Node
var gate_right: Node
var objective: Node
var _hit_info: Script
var _combat_rules: Script

var _last_us: int = 0
var _tracking: bool = false
var _combat_frames: PackedFloat32Array = PackedFloat32Array()

var _started: bool = false
var _mission_clock: float = 0.0
var _defend_time: float = 0.0
var _seen_nodes: Dictionary = {}
var _spawns: Array[Dictionary] = []
var _gate_beats: Array[float] = [0.0, 0.0, 0.0]
var _gate_stage: int = 0
var _feeding_start: int = 0
var _feeding_idle: int = 0
var _first_visible_t: float = -1.0
var _first_visible_dist: float = 0.0
var _wake_t: float = -1.0
var _wake_dist: float = 0.0
var _fired_t: float = -1.0
var _fired_dist: float = 0.0
var _hit_t: float = -1.0
var _hit_dist: float = 0.0
var _shot_hits: int = 0
var _relay_activate_clock: float = 0.0
var _relay_full_defend: float = -1.0
var _evac_open_defend: float = -1.0
var _peak_alive: int = 0
var _peak_near: int = 0
var _sustain_start: float = -1.0
var _sustain_longest: float = 0.0
var _over_ceiling: int = 0
var _peak_shot_done: bool = false
var _want_peak_shot: bool = false
## D-43 notices: every `v2.d43.*` GameState.notice, in emission order.
var _notices: Array[Dictionary] = []
var _last_notice_ms: int = -1
var _notice_same_frame: int = 0
var _long_objective: String = ""
var _hold_fixture: bool = true
var _kill_mode: bool = false
var _kill_acc: float = 0.0
var _cleared_after_evac: int = 0
var _evac_trickle: int = 0
var _end_visible: bool = false
var _restart_at: float = -1.0
var _sample_paused: bool = false


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	_hit_info = load("res://game/core/hit_info.gd") as Script
	_combat_rules = load("res://game/core/combat_rules.gd") as Script
	await u.enter_main(false)
	game = u.game_root()
	menus = game.get_node("MenuLayer/Menus")
	objective = game.get_node("ObjectiveState")
	# Connect before start_v2_mission: the opening notice fires from Mission.start_mission().
	var state: Node = root.get_node("/root/GameState")
	state.connect(&"notice", _on_notice)
	# Fixture: the intro shot would otherwise hide the mission's first 3.2 s.
	game.set(&"v2_intro_enabled", false)
	game.call(&"start_v2_mission")
	var ok := await _wait_until(func() -> bool:
		return game.get(&"level") != null and game.get(&"level").get_node_or_null("Mission") != null \
			and String(game.get(&"level").get(&"level_id")) == "v2_hall"
		, 300)
	u.check(ok, "M1 v2_hall loaded through start_v2_mission")
	if not ok:
		u.finish("D43_SPAWN_RESULT")
		return
	level = game.get(&"level")
	mission = level.get_node("Mission")
	enemies = level.get_node("Enemies")
	player = game.get(&"player") as Node3D
	relay = mission.get("relay") as Node3D
	evac = mission.get("evac") as Node3D
	gate_left = mission.get("gate_left")
	gate_right = mission.get("gate_right")
	player.call(&"set_input_owner", &"script")
	intent = player.get(&"intent") as RefCounted
	player.set(&"invulnerable", true)
	var bus: Node = root.get_node("/root/CombatEvents")
	bus.connect(&"weapon_fired", _on_weapon_fired)
	bus.connect(&"hit_landed", _on_hit_landed)

	# --- Opening read: 6 feeding xenos in the far nave, visible from the spawn. ---
	await _wait_until(func() -> bool: return mission.get("phase") == &"approach", 120)
	_started = true
	_mission_clock = 0.0
	_defend_time = 0.0
	await _wait(2)
	var alive0: int = int(mission.call(&"alive_count"))
	u.check(alive0 == 6, "opening pack is 6 xenos (got %d)" % alive0)
	u.check(String(objective.get("text")).contains("中继台在祭坛上"), "opening objective is the short altar line: %s" % String(objective.get("text")))
	u.check(_notice_seen(&"v2.d43.opening"), "opening notice fired once")
	u.check(_notice_text(&"v2.d43.opening") == "前方有动静。", "opening notice is the short line")
	_feeding_start = get_nodes_in_group(&"xeno_feeding").size()
	u.check(_feeding_start == 6, "all 6 opening xenos start feeding (got %d)" % _feeding_start)
	await _wait(72)  # 1.2 s standing still: the pack must not wake on its own.
	_feeding_idle = get_nodes_in_group(&"xeno_feeding").size()
	u.check(_feeding_idle == 6, "opening pack stays feeding while the marine is 20+ m away")
	u.check(_first_visible_t >= 0.0 and _first_visible_t <= 1.0,
		"opening pack is on screen within 1.0 s (got %.2f s)" % _first_visible_t)
	u.check(_first_visible_dist >= 14.0, "the pack is seen down the shooting lane (%.1f m)" % _first_visible_dist)

	# First shot at the pack: record the distance and whether the shot lands.
	var target := _nearest_alive()
	if target != null:
		_aim_at(target.global_position + Vector3(0, 0.9, 0))
		await _wait(2)
		_fired_t = _mission_clock
		_fired_dist = player.global_position.distance_to(target.global_position)
		intent.set(&"fire", true)
		await _wait(20)
		intent.set(&"fire", false)
		await _wait(10)
	u.check(_fired_t >= 0.0 and _fired_t <= 10.0, "first shot fires within 10 s (%.2f s)" % _fired_t)
	u.check(_fired_dist >= 14.0 and _fired_dist <= 30.0,
		"first engagement is a long-lane shot (%.1f m)" % _fired_dist)
	u.check(_wake_t >= 0.0 and _wake_t <= 6.0, "the feeding pack wakes at %.2f s" % _wake_t)
	# Close some distance so the defend phase is not a static long-range fight.
	intent.set(&"move", Vector2(0, 1))
	await _wait(80)
	intent.set(&"move", Vector2.ZERO)
	await _wait(10)

	# --- Relay: hold it inside the 6 m circle. ---
	player.global_position = relay.global_position + Vector3(0.6, 0.05, 2.6)
	player.rotation.y = 0.0
	player.set(&"pitch", -0.25)
	await _wait(4)
	intent.set(&"interact", true)
	await _wait(5)
	intent.set(&"interact", false)
	var defend_ok: bool = mission.get("phase") == &"defend"
	u.check(defend_ok, "E on the relay starts the defence phase")
	if not defend_ok:
		u.finish("D43_SPAWN_RESULT")
		return
	_relay_activate_clock = _mission_clock
	u.check(objective.get("step_id") == &"v2_hold", "objective switches to hold the relay")
	# D-43: one short step out of the 6 m circle proves the pause notice/objective, then the hold
	# fixture resumes. ~0.5 s of pause keeps the 20 s fill inside the 19.5-21.0 s window.
	_hold_fixture = false
	player.global_position = relay.global_position + Vector3(0.0, 0.05, 11.0)
	await _wait(30)
	u.check(objective.get("step_id") == &"v2_return", "objective switches back to the relay when paused")
	u.check(String(objective.get("text")) == "回到中继台。", "pause objective is the short line: %s" % String(objective.get("text")))
	u.check(_notice_seen(&"v2.d43.relay_paused"), "pause notice fired once")
	u.check(_notice_text(&"v2.d43.relay_paused") == "回到中继台。", "pause notice is the short line")
	player.global_position = relay.global_position + Vector3(0.6, 0.05, 2.6)
	_hold_fixture = true
	await _wait(6)
	_kill_mode = true
	_tracking = true
	_combat_frames.clear()
	_last_us = 0

	# --- Defence: gates, waves, peak, relay full, evac. ---
	ok = await _wait_until(func() -> bool: return mission.get("phase") == &"evac", 60 * 75)
	u.check(ok, "evac phase reached inside 75 s of defence")
	_tracking = false
	_kill_mode = false
	_evac_open_defend = _defend_time
	# ObjectiveState refreshes on its own tick: give it two frames before reading step_id/target.
	await _wait(2)
	u.check(mission.get("phase") == &"evac", "mission is in the evac phase")
	u.check(objective.get("step_id") == &"v2_evac", "objective switches to evacuate")
	u.check(objective.get("target") == evac, "the world marker moves to the evac door")
	u.check(_relay_full_defend >= 19.5 and _relay_full_defend <= 21.0,
		"relay fills after ~20 s of holding (%.2f s)" % _relay_full_defend)

	u.check(_gate_beats[0] >= 1.3 and _gate_beats[0] <= 1.8, "gate stage 1 (rattle) at 1.5 s (%.2f s)" % _gate_beats[0])
	u.check(_gate_beats[1] >= 3.8 and _gate_beats[1] <= 4.3, "gate stage 2 (deform) at 4.0 s (%.2f s)" % _gate_beats[1])
	u.check(_gate_beats[2] >= 6.3 and _gate_beats[2] <= 6.8, "gate stage 3 (burst) at 6.5 s (%.2f s)" % _gate_beats[2])
	var early_side := 0
	var first_gate := 999.0
	var gate_left_spawns := 0
	var gate_right_spawns := 0
	for s in _spawns:
		var p: Vector3 = s["pos"]
		if absf(p.x - 30.0) > 9.0:
			first_gate = minf(first_gate, float(s["d"]))
			if float(s["d"]) < _gate_beats[2] - 0.02:
				early_side += 1
			if float(s["d"]) <= _gate_beats[2] + 2.5:
				if p.x < 30.0:
					gate_left_spawns += 1
				else:
					gate_right_spawns += 1
	u.check(early_side == 0, "no side-corridor spawn before the gates burst (%d)" % early_side)
	u.check(first_gate <= _gate_beats[2] + 0.6,
		"first gate spawn follows the burst within 0.6 s (%.2f s)" % (first_gate - _gate_beats[2]))
	u.check(gate_left_spawns > 0 and gate_right_spawns > 0,
		"both side corridors feed the swarm (L=%d R=%d)" % [gate_left_spawns, gate_right_spawns])
	u.check(_peak_alive >= PEAK_MIN and _peak_alive <= PEAK_MAX,
		"peak same-screen pressure is %d-%d (%d)" % [PEAK_MIN, PEAK_MAX, _peak_alive])
	u.check(_peak_near >= PEAK_MIN and _peak_near <= PEAK_MAX,
		"peak inside 30 m is %d-%d (%d)" % [PEAK_MIN, PEAK_MAX, _peak_near])
	u.check(_over_ceiling == 0, "alive never exceeded the 19 ceiling (%d samples over)" % _over_ceiling)
	u.check(_sustain_longest >= 1.0,
		"19 alive still holds >= 1 s (longest run %.2f s)" % _sustain_longest)
	u.check(_long_objective.is_empty(), "objective text stays <= 18 chars: %s" % _long_objective)

	# --- D-43 notices: short, one per key, one at a time. ---
	u.check(_notice_seen(&"v2.d43.gate_left") and _notice_text(&"v2.d43.gate_left") == "左侧栅门在变形。",
		"gate left deform notice")
	u.check(_notice_seen(&"v2.d43.gate_right") and _notice_text(&"v2.d43.gate_right") == "右侧栅门破了！",
		"gate right burst notice")
	u.check(_notice_seen(&"v2.d43.relay_done") and _notice_text(&"v2.d43.relay_done") == "中继已重启。",
		"relay-full notice")
	u.check(_notice_seen(&"v2.d43.evac") and _notice_text(&"v2.d43.evac") == "撤离门开了。走。",
		"evac notice")
	u.check(_notice_same_frame == 0, "no two mission notices in the same frame (%d)" % _notice_same_frame)
	u.check(_notice_max_length() <= 18, "every notice is <= 18 chars (max %d)" % _notice_max_length())
	u.check(_duplicate_notice_keys() == 0, "no mission notice key repeats (%d)" % _duplicate_notice_keys())

	# --- Evac: clear the leftovers so the trickle can spawn, then watch it. ---
	_clear_all_alive()
	_cleared_after_evac = int(mission.get("stats").get("kills", 0))
	var spawned_before: int = int(mission.get("stats").get("spawned", 0))
	await _wait(60 * 7)
	_evac_trickle = int(mission.get("stats").get("spawned", 0)) - spawned_before
	u.check(_evac_trickle >= 2, "evac keeps a trickle of threats (%d spawned in 7 s)" % _evac_trickle)
	u.check(int(mission.call(&"alive_count")) <= 10, "evac trickle stays capped (<= 10 alive)")
	await u.screenshot("d43_spawn_evac")

	# Walk into the door with real intent input (the door is a few metres from the relay).
	_clear_all_alive()
	player.global_position = evac.global_position + Vector3(0, 0.05, 3.0)
	player.rotation.y = 0.0
	intent.set(&"move", Vector2(0, 1))
	ok = await _wait_until(func() -> bool: return bool(menus.call(&"v2_end_visible")), 240)
	intent.set(&"move", Vector2.ZERO)
	_end_visible = ok
	u.check(ok, "walking into the open evac door completes the mission")
	u.check(String(menus.call(&"v2_end_text")).contains("撤离"), "end screen says evacuated")
	u.check(_mission_clock >= 45.0 and _mission_clock <= 150.0,
		"mission length sane (%.1f s mission clock)" % _mission_clock)

	var fs := _frame_stats(_combat_frames)
	u.data["combat_frames"] = fs
	u.check(int(fs.get("frames", 0)) >= 600, "combat frame sample is long enough (%d frames)" % int(fs.get("frames", 0)))
	u.check(float(fs.get("p95", 99.0)) <= 18.5, "combat P95 <= 18.5 ms (%.2f)" % float(fs.get("p95", 99.0)))
	u.check(float(fs.get("p99", 99.0)) <= 20.0, "combat P99 <= 20.0 ms (%.2f)" % float(fs.get("p99", 99.0)))
	u.check(int(fs.get("over_50ms", 99)) == 0, "no >50 ms frame in the combat sample (%d)" % int(fs.get("over_50ms", 99)))

	u.data["timeline"] = {
		"first_visible_s": snappedf(_first_visible_t, 0.01),
		"first_visible_m": snappedf(_first_visible_dist, 0.1),
		"wake_s": snappedf(_wake_t, 0.01),
		"first_shot_s": snappedf(_fired_t, 0.01),
		"first_shot_m": snappedf(_fired_dist, 0.1),
		"first_hit_s": snappedf(_hit_t, 0.01),
		"first_hit_m": snappedf(_hit_dist, 0.1),
		"relay_activate_s": snappedf(_relay_activate_clock, 0.01),
		"relay_full_defend_s": snappedf(_relay_full_defend, 0.01),
		"evac_open_defend_s": snappedf(_evac_open_defend, 0.01),
		"total_s": snappedf(_mission_clock, 0.01),
		"peak_alive": _peak_alive,
		"peak_near30": _peak_near,
		"over_ceiling_samples": _over_ceiling,
		"sustain20_s": snappedf(_sustain_longest, 0.01),
		"gate_beats_s": [_gate_beats[0], _gate_beats[1], _gate_beats[2]],
		"spawned": int(mission.get("stats").get("spawned", 0)),
		"kills": int(mission.get("stats").get("kills", 0)),
		"notices": _notices.duplicate(),
	}

	# --- Second entry: a fresh mission node and clean spawner state. ---
	_restart_at = _mission_clock
	_seen_nodes.clear()
	_sample_paused = true
	menus.emit_signal(&"restart_requested")
	ok = await _wait_until(func() -> bool:
		var l: Node = game.get(&"level")
		return l != null and l != level and l.get_node_or_null("Mission") != null \
			and l.get_node("Mission").get("phase") == &"approach"
		, 300)
	_sample_paused = false
	u.check(ok, "play again builds a fresh M1 and starts at approach")
	if ok:
		level = game.get(&"level")
		mission = level.get_node("Mission")
		enemies = level.get_node("Enemies")
		relay = mission.get("relay") as Node3D
		evac = mission.get("evac") as Node3D
		gate_left = mission.get("gate_left")
		gate_right = mission.get("gate_right")
		await _wait(3)
		u.check(int(mission.get("stats").get("kills", -1)) == 0, "second entry resets stats")
		u.check(int(mission.get("stats").get("spawned", -1)) == 6, "second entry spawns only the opening pack")
		u.check(int(mission.call(&"alive_count")) == 6, "second entry has exactly 6 alive")
		u.check(get_nodes_in_group(&"xeno_feeding").size() == 6, "second entry opening pack is feeding again")
		u.check(float(mission.get("relay_progress")) == 0.0, "second entry relay progress is 0")
		u.check(int(gate_left.get("stage")) == 0, "second entry gates are closed")
		u.check((mission.get("elite_debut") as Dictionary).is_empty(), "second entry has no elite debut record")
		u.check((mission.get("_queue") as Array).is_empty(), "second entry spawner queue is empty")
		u.check(not bool(evac.get("unlocked")), "second entry evac door is locked again")
		u.check(_notice_count(&"v2.d43.opening") == 2, "second entry shows the opening notice again (fresh run)")

	current_scene.queue_free()
	await process_frame
	await process_frame
	u.finish("D43_SPAWN_RESULT")


# ---------- sampling ----------

func _sample() -> void:
	var now := Time.get_ticks_usec()
	var ms := 0.0
	if _last_us > 0:
		ms = float(now - _last_us) / 1000.0
	_last_us = now
	if _tracking and ms > 0.0:
		_combat_frames.append(ms)
	if _sample_paused or mission == null or not is_instance_valid(mission) \
			or not is_instance_valid(gate_left):
		return
	var phase: StringName = mission.get("phase")
	if phase == &"idle" or not _started:
		return
	_mission_clock = float(mission.get("_clock"))
	_defend_time = float(mission.get("_defend_time"))
	var objective_text := String(objective.get("text"))
	if objective_text.length() > 18 and _long_objective.is_empty():
		_long_objective = objective_text
	# Keep the marine on the relay dais; xenos shove and a fixture hold should not drift out.
	if _hold_fixture and phase == &"defend" and player.global_position.distance_to(relay.global_position) > 4.5:
		player.global_position = relay.global_position + Vector3(0.6, 0.05, 2.6)
	if _kill_mode and phase == &"defend" and ms > 0.0:
		_kill_acc += ms / 1000.0
		while _kill_acc >= 1.0 / KILL_RATE:
			_kill_acc -= 1.0 / KILL_RATE
			_kill_one()

	var alive := 0
	var near := 0
	var cam: Camera3D = player.get(&"camera") as Camera3D
	for node in enemies.get_children():
		var enemy: Node = node
		if not enemy.has_method(&"is_alive") or not bool(enemy.call(&"is_alive")):
			continue
		alive += 1
		var at := (enemy as Node3D).global_position
		var dist := player.global_position.distance_to(at)
		if dist <= 30.0:
			near += 1
		if not _seen_nodes.has(enemy.get_instance_id()):
			_seen_nodes[enemy.get_instance_id()] = true
			_spawns.append({"t": _mission_clock, "d": _defend_time, "pos": at})
		if _first_visible_t < 0.0 and phase == &"approach" and cam != null:
			if cam.is_position_in_frustum(at + Vector3(0, 1.0, 0)) and dist <= 40.0:
				_first_visible_t = _mission_clock
				_first_visible_dist = dist
	# Opening-pack wake: the feeding group is empty once any packmate is alerted.
	if _wake_t < 0.0 and phase == &"approach" and _feeding_start == 6 \
			and get_nodes_in_group(&"xeno_feeding").is_empty():
		_wake_t = _mission_clock
		_wake_dist = player.global_position.distance_to((mission.get("opening_area") as Node3D).global_position)
	# Gate beats: sample the driven stage; defend_time is within one frame of gate_times.
	var stage: int = int(gate_left.get("stage"))
	while _gate_stage < stage:
		_gate_beats[_gate_stage] = _defend_time
		_gate_stage += 1
	if _relay_full_defend < 0.0 and float(mission.get("relay_progress")) >= 1.0:
		_relay_full_defend = _defend_time
	if phase == &"defend" or phase == &"evac":
		_peak_alive = maxi(_peak_alive, alive)
		_peak_near = maxi(_peak_near, near)
		if alive > PEAK_MAX:
			_over_ceiling += 1
		if alive >= PEAK_MIN:
			if _sustain_start < 0.0:
				_sustain_start = _defend_time
			_sustain_longest = maxf(_sustain_longest, _defend_time - _sustain_start)
		else:
			_sustain_start = -1.0
		if alive >= PEAK_MIN and not _peak_shot_done:
			_peak_shot_done = true
			_want_peak_shot = true


# ---------- notices ----------

func _on_notice(key: StringName, text: String) -> void:
	if not String(key).begins_with("v2.d43."):
		return
	var now := Time.get_ticks_msec()
	if _last_notice_ms >= 0 and now - _last_notice_ms < 1:
		_notice_same_frame += 1
	_last_notice_ms = now
	_notices.append({"key": String(key), "text": text, "clock": _mission_clock, "defend": _defend_time})


func _notice_count(key: StringName) -> int:
	var count := 0
	for entry: Dictionary in _notices:
		if StringName(String(entry["key"])) == key:
			count += 1
	return count


func _notice_seen(key: StringName) -> bool:
	return _notice_count(key) > 0


func _notice_text(key: StringName) -> String:
	for entry: Dictionary in _notices:
		if StringName(String(entry["key"])) == key:
			return String(entry["text"])
	return ""


func _notice_max_length() -> int:
	var longest := 0
	for entry: Dictionary in _notices:
		longest = maxi(longest, String(entry["text"]).length())
	return longest


func _duplicate_notice_keys() -> int:
	var counts: Dictionary = {}
	for entry: Dictionary in _notices:
		var key := String(entry["key"])
		counts[key] = int(counts.get(key, 0)) + 1
	var duplicates := 0
	for key: String in counts:
		if int(counts[key]) > 1:
			duplicates += 1
	return duplicates


func _wait(count: int) -> void:
	for i in count:
		await process_frame
		_sample()
		if _want_peak_shot:
			_want_peak_shot = false
			_last_us = 0
			await u.screenshot("d43_spawn_peak")
			_last_us = 0


func _wait_until(condition: Callable, max_frames: int) -> bool:
	for i in max_frames:
		await process_frame
		_sample()
		if _want_peak_shot:
			_want_peak_shot = false
			_last_us = 0
			await u.screenshot("d43_spawn_peak")
			_last_us = 0
		if bool(condition.call()):
			return true
	return false


# ---------- drivers / fixtures ----------

func _on_weapon_fired(_weapon_id: StringName, _muzzle: Transform3D) -> void:
	pass


func _on_hit_landed(info: Object) -> void:
	if info == null or info.get("attacker") != player:
		return
	var target: Node3D = info.get("target") as Node3D
	if target == null:
		return
	_shot_hits += 1
	if _hit_t < 0.0:
		_hit_t = _mission_clock
		_hit_dist = player.global_position.distance_to(target.global_position)


func _nearest_alive() -> Node3D:
	var best: Node3D = null
	var best_d := INF
	for node in enemies.get_children():
		var enemy: Node = node
		if not enemy.has_method(&"is_alive") or not bool(enemy.call(&"is_alive")):
			continue
		var d: float = player.global_position.distance_to((enemy as Node3D).global_position)
		if d < best_d:
			best_d = d
			best = enemy as Node3D
	return best


func _aim_at(point: Vector3) -> void:
	var to: Vector3 = point - (player.get(&"camera") as Node3D).global_position
	player.rotation.y = atan2(-to.x, -to.z)
	player.set(&"pitch", 0.0)


func _kill_one() -> void:
	if enemies == null or player == null:
		return
	var best: Node3D = null
	var best_d := INF
	var elite_hit: Node3D = null
	for node in enemies.get_children():
		var enemy: Node = node
		if not enemy.has_method(&"is_alive") or not bool(enemy.call(&"is_alive")):
			continue
		var d: float = player.global_position.distance_to((enemy as Node3D).global_position)
		if enemy.has_meta(&"elite"):
			if elite_hit == null or d < best_d:
				elite_hit = enemy as Node3D
			continue
		if d < best_d:
			best_d = d
			best = enemy as Node3D
	if best == null:
		best = elite_hit
	if best == null:
		return
	var info: Object = _hit_info.new()
	info.set(&"attacker", player)
	info.set(&"target", best)
	info.set(&"damage", 999.0)
	info.set(&"weapon_id", &"bolter")
	info.set(&"direction", Vector3.FORWARD)
	_combat_rules.call(&"resolve", info)


func _clear_all_alive() -> void:
	for node in enemies.get_children():
		var enemy: Node = node
		if not enemy.has_method(&"is_alive") or not bool(enemy.call(&"is_alive")):
			continue
		var info: Object = _hit_info.new()
		info.set(&"attacker", player)
		info.set(&"target", enemy)
		info.set(&"damage", 999.0)
		info.set(&"weapon_id", &"bolter")
		info.set(&"direction", Vector3.FORWARD)
		_combat_rules.call(&"resolve", info)


func _frame_stats(source: PackedFloat32Array) -> Dictionary:
	var n := source.size()
	if n == 0:
		return {}
	var sorted := source.duplicate()
	sorted.sort()
	var over50 := 0
	for v in sorted:
		if v > 50.0:
			over50 += 1
	return {
		"frames": n,
		"p50": snappedf(sorted[int(n * 0.5)], 0.01),
		"p95": snappedf(sorted[mini(n - 1, int(n * 0.95))], 0.01),
		"p99": snappedf(sorted[mini(n - 1, int(n * 0.99))], 0.01),
		"max": snappedf(sorted[n - 1], 0.01),
		"over_50ms": over50,
	}
