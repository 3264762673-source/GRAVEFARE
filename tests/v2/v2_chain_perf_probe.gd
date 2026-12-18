extends SceneTree
## D40-CHAIN slow-frame probe: M4 lift hold (mixed xeno / winged / spitter / bloater spawns) run
## with --realtime and NO screenshots, so every frame interval is real. Logs every frame over
## 40 ms with what spawned in that frame (kind, spawn call ms) and the alive count.
## Run: engine-cli check run --project <game> --script <game>/tests/v2/v2_chain_perf_probe.gd --realtime
## Prints V2_CHAIN_PERF slow=N worst_ms=X ... and a JSON summary in result.json.

const Util = preload("res://tests/doom/check_util.gd")
const M4_PATH := "res://game/v2/foundry/V2Foundry.tscn"

var u: Util
var game: Node
var level: Node3D
var mission: Node
var player: Node3D
var spawned_this_frame: Array = []
var added_this_frame: Array = []
var events_this_frame: Array = []
## Rolling history: [frame, added scene files, events] for the last few frames.
var history: Array = []
## User arg `hold`: keep every monster PackedScene referenced (experiment: is it a reload?).
var held: Array = []
const WATCH := [
	"res://game/v2/enemies/XenoSpitter.tscn", "res://game/v2/enemies/XenoBloater.tscn",
	"res://game/v2/enemies/XenoWinged.tscn", "res://game/v2/enemies/XenoAcid.tscn",
	"res://game/v2/enemies/XenoAcidPuddle.tscn", "res://game/v2/enemies/XenoBruteWarning.tscn",
	"res://game/v2/combat/TelegraphGlow.tscn", "res://game/v2/enemies/XenoSpitterCorpse.tscn",
	"res://game/v2/enemies/XenoWingedCorpse.tscn",
]


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	await u.enter_main(false)
	game = u.game_root()
	game.set("v2_intro_enabled", false)
	game.get_node("MenuLayer/Menus").call(&"hide_all")
	paused = false
	game.call(&"_set_gameplay_blocked", false)
	game.call(&"_set_gameplay_hud_visible", true)
	game.call(&"start_level", load(M4_PATH), false)
	level = game.get("level")
	mission = level.get_node("Mission")
	player = game.get("player")
	player.set(&"invulnerable", true)
	var enc: Node = mission.get("encounters")
	node_added.connect(
			func(n: Node) -> void:
				if n.scene_file_path != "":
					added_this_frame.append(n.scene_file_path.get_file())
	)
	var bus: Node = root.get_node("/root/CombatEvents")
	for sig: StringName in [&"enemy_cue", &"enemy_attack", &"enemy_killed", &"explosion"]:
		bus.connect(
				sig,
				func(a: Variant = null, b: Variant = null) -> void:
					var who := ""
					if a is Node and is_instance_valid(a):
						who = String((a as Node).get_meta(&"kind", (a as Node).name))
					events_this_frame.append("%s:%s:%s" % [sig, str(b) if b is StringName else "", who])
		)
	enc.child_entered_tree.connect(
			func(n: Node) -> void: spawned_this_frame.append([String(n.get_meta(&"kind", n.name)), Time.get_ticks_usec()])
	)
	# Let the load stager and the monster prewarm finish (both run in the first seconds).
	var prewarm: Node = level.get_node_or_null("MonsterPrewarm")
	var waited := 0
	while waited < 600 and (prewarm == null or not bool(prewarm.get("done"))):
		await process_frame
		waited += 1
	await _frames(30)
	u.data["prewarm_done_frames"] = waited
	u.data["cached_after_prewarm"] = WATCH.filter(func(p: String) -> bool: return ResourceLoader.has_cached(p)).map(func(p: String) -> String: return p.get_file())
	if OS.get_cmdline_user_args().has("hold"):
		for p: String in WATCH:
			held.append(load(p))
	u.data["mode"] = "hold" if not held.is_empty() else "baseline"
	# Jump straight to the lift hold: three valves done, the lift parked, the marine on it.
	for e in enc.get_children():
		e.queue_free()
	mission.call(&"_start_lift")
	var lift: Node3D = mission.get("lift")
	mission.set(&"_lift_t", 999.0)
	await _frames(5)
	player.global_position = lift.global_position + Vector3(0, 0.3, 0)
	await _frames(5)
	var frames: Array[float] = []
	var slow: Array = []
	var last := Time.get_ticks_usec()
	var guard := 0
	# User arg `shot`: one screenshot at hold frame 900 (same as v2_foundry_check) to time it.
	var shot_frame := 900 if OS.get_cmdline_user_args().has("shot") else -1
	spawned_this_frame.clear()
	while mission.get("lift_state") != &"top" and guard < 60 * 60:
		await process_frame
		var now := Time.get_ticks_usec()
		var ms := float(now - last) / 1000.0
		last = now
		frames.append(ms)
		if ms > 40.0:
			slow.append({
				"frame": guard,
				"ms": snappedf(ms, 0.1),
				"spawned": spawned_this_frame.map(func(s: Array) -> String: return String(s[0])),
				"added": added_this_frame.duplicate(),
				"events": events_this_frame.duplicate(),
				"before": history.duplicate(),
				"alive": int(mission.call(&"alive_count")),
				"state": String(mission.get("lift_state")),
				"process_ms": snappedf(Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0, 0.1),
				"physics_ms": snappedf(Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0, 0.1),
				"draw_calls": int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
				"shot": guard == shot_frame,
			})
		history.append([guard, added_this_frame.duplicate(), events_this_frame.duplicate()])
		if history.size() > 4:
			history.pop_front()
		spawned_this_frame.clear()
		added_this_frame.clear()
		events_this_frame.clear()
		if guard == shot_frame:
			await u.screenshot("probe_hold")
		if guard % 90 == 0 and int(mission.call(&"alive_count")) > 10:
			_kill_some(enc, 4)
		guard += 1
	var sorted := frames.duplicate()
	sorted.sort()
	u.data["frames"] = frames.size()
	u.data["p50_ms"] = snappedf(sorted[sorted.size() / 2], 0.1)
	u.data["p95_ms"] = snappedf(sorted[int(sorted.size() * 0.95)], 0.1)
	u.data["worst_ms"] = snappedf(sorted[sorted.size() - 1], 0.1)
	u.data["slow"] = slow
	u.data["over_50"] = frames.filter(func(f: float) -> bool: return f > 50.0).size()
	print("V2_CHAIN_PERF frames=%d p50=%.1f p95=%.1f worst=%.1f over50=%d" % [frames.size(), u.data["p50_ms"], u.data["p95_ms"], u.data["worst_ms"], u.data["over_50"]])
	for s: Dictionary in slow:
		print("V2_CHAIN_SLOW %s" % str(s))
	u.check(mission.get("lift_state") == &"top", "hold finished")
	u.finish("V2_CHAIN_PERF_RESULT")
	quit()


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _kill_some(enc: Node, n: int) -> void:
	var done := 0
	for e in enc.get_children():
		if done >= n:
			return
		if e.has_method(&"is_alive") and bool(e.call(&"is_alive")):
			var info: Object = (load("res://game/core/hit_info.gd") as Script).new()
			info.set(&"attacker", player)
			info.set(&"target", e)
			info.set(&"damage", 99999.0)
			info.set(&"weapon_id", &"bolter")
			info.set(&"direction", Vector3.FORWARD)
			(load("res://game/core/combat_rules.gd") as Script).call(&"resolve", info)
			done += 1
