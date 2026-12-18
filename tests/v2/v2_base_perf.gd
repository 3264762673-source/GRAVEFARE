extends SceneTree
## V2-BASE performance before/after (docs/design_v2.md §8, V2-AC-07). Self-contained: runs on main
## (V2 hall defence peak) and on the frozen v0.1.1 copy (C1M1 densest fights: red-key closet +
## three-wave rift arena). Real time, rendered, 1280x720, default quality. Two passes per run:
## "cold" (first entry from the main menu in a fresh process) and "hot" (restart / play again).
## A scripted marine fights (auto-aim fire + melee, invulnerable); frame times, CPU process /
## physics times, draw calls and gameplay events go to one CSV per pass in $CHECK_OUT.
## Fixtures: V2 intro shot disabled; relay started by E; v0.1.1 gets the AK-74N (map pickup) and
## enters the rift through its portal's interact().
##   engine-cli check run --project <game> --script <game>/tests/v2/v2_base_perf.gd --label V2-BASE-PERF --realtime --resolution 1280x720 --timeout 600
##   engine-cli check run --project <game>/tmp/v011_base --script <game>/tests/v2/v2_base_perf.gd --label V2-BASE-PERF-V011 --realtime --resolution 1280x720 --timeout 600
## User args (after --): prewarm  -> instantiate one enemy of the wave type in view before the run.
##                        intro    -> (main) keep the V2 intro shot: it plays to the end (and runs its
##                                    first-use prewarm) before the fight; cold pass only.

const Util = preload("res://tests/doom/check_util.gd")
const SPIKE_MS: float = 50.0

var u: Object
var game: Node
var menus: Node
var player: CharacterBody3D
var level: Node3D
var weapons: Node
var camera: Camera3D
var is_v2: bool = false
var tag: String = ""
var rows: Array = []
var marks: Dictionary = {}
var phase_label: String = ""
var _t0: int = 0
var _last: int = 0
var _ev: Dictionary = {}
var _nodes_added: int = 0
var _enemies_added: int = 0
var _melee_cd: float = 0.0
var _fire_only_after_peak: bool = false
var _peak_alive: int = 0
var _passes: Dictionary = {}
## Frame split: physics_frame / process_frame / frame_pre_draw / frame_post_draw timestamps.
var _t_phys: int = 0
var _t_proc: int = 0
var _t_pre: int = 0
var _t_post: int = 0
var _phys_first: int = 0
var _scenes: PackedStringArray = PackedStringArray()


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	is_v2 = ResourceLoader.exists("res://game/v2/level/V2Hall.tscn")
	tag = "v2" if is_v2 else "v011"
	u.data["version"] = "main_v2" if is_v2 else "v0.1.1"
	u.data["prewarm"] = OS.get_cmdline_user_args().has("prewarm")
	u.data["intro"] = OS.get_cmdline_user_args().has("intro")
	u.data["window"] = str(root.size)
	u.data["vsync"] = DisplayServer.window_get_vsync_mode()
	u.data["max_fps"] = Engine.max_fps
	u.data["renderer"] = str(ProjectSettings.get_setting("rendering/renderer/rendering_method"))
	await u.enter_main(false)
	game = u.game_root()
	menus = game.get_node("MenuLayer/Menus")
	if is_v2 and game.get("v2_intro_enabled") != null and not bool(u.data["intro"]):
		game.set("v2_intro_enabled", false)
	var bus: Node = root.get_node("/root/CombatEvents")
	bus.connect(&"weapon_fired", func(_id: StringName, _m: Transform3D) -> void: _event("fire"))
	bus.connect(&"melee_swung", func(_id: StringName) -> void: _event("melee"))
	bus.connect(&"enemy_killed", func(_e: Node3D, _i: Object) -> void: _event("kill"))
	node_added.connect(_on_node_added)
	physics_frame.connect(func() -> void:
		if _phys_first == 0:
			_phys_first = Time.get_ticks_usec())
	process_frame.connect(func() -> void: _t_proc = Time.get_ticks_usec())
	RenderingServer.frame_pre_draw.connect(func() -> void: _t_pre = Time.get_ticks_usec())
	RenderingServer.frame_post_draw.connect(func() -> void:
		_t_post = Time.get_ticks_usec())
	for pass_name in ["cold", "hot"]:
		await _pass(pass_name)
	u.data["passes"] = _passes
	current_scene.queue_free()
	await process_frame
	await process_frame
	u.finish("V2_BASE_PERF_RESULT")


func _pass(pass_name: String) -> void:
	rows = []
	marks = {}
	_ev = {}
	_peak_alive = 0
	phase_label = "load"
	_t0 = Time.get_ticks_usec()
	_last = _t0
	var sync_start := Time.get_ticks_usec()
	if pass_name == "cold":
		if is_v2:
			menus.call(&"start_mission")
		else:
			menus.call(&"choose_and_start", &"root", "c1_m1")
	else:
		menus.emit_signal(&"restart_requested")
	var load_sync_ms := float(Time.get_ticks_usec() - sync_start) / 1000.0
	_mark("load_start")
	for i in 60:
		await _frame()
	if is_v2 and bool(u.data["intro"]) and game.has_method(&"v2_intro_playing"):
		var waited := 0
		while bool(game.call(&"v2_intro_playing")) and waited < 600:
			await _frame()
			waited += 1
		_mark("intro_done")
	var load_rows := rows.duplicate()
	var tutorial: Node = game.get_node_or_null("TutorialLayer/Tutorial")
	if tutorial != null and tutorial.has_method(&"stop"):
		tutorial.call(&"stop")
	player = game.get("player")
	level = game.get("level")
	weapons = player.get("weapons")
	camera = player.get("camera")
	player.set(&"invulnerable", true)
	player.call(&"set_input_owner", &"script")
	var diag := {"tree_paused": paused, "time_scale": Engine.time_scale, "player_alive": bool(player.get("alive")),
		"player_locked": bool(player.get("locked")), "menus_open": bool(menus.call(&"is_open")) if menus.has_method(&"is_open") else false}
	u.data["diag_" + pass_name] = diag
	if paused:
		# Fixture: some restart paths leave the tree paused in the old build; record and resume.
		paused = false
		_mark("fixture_unpaused")
	if u.data["prewarm"]:
		await _prewarm()
	if is_v2:
		await _v2_fight()
	else:
		await _v011_fight()
	(player.get("intent") as Object).call(&"clear")
	var result := _summarise(pass_name, load_sync_ms, load_rows)
	_passes[pass_name] = result
	u.check(int(result["frames"]) > 600, "%s: sampled frames" % pass_name)
	u.check(bool(result["settled"]), "%s: reached the end screen" % pass_name)


# ---------- V2: relay defence peak ----------

func _v2_fight() -> void:
	var mission: Node = level.get_node("Mission")
	var relay: Node3D = mission.get("relay")
	var gate_left: Node = mission.get("gate_left")
	var opening: int = int((mission.get("stats") as Dictionary).get("spawned", 0))
	player.global_position = relay.global_position + Vector3(0, 0.05, 2.6)
	player.rotation.y = 0.0
	player.set(&"pitch", -0.2)
	await _frames(3)
	(player.get("intent") as Object).set(&"interact", true)
	await _frames(3)
	if mission.get("phase") != &"defend":
		relay.call(&"interact", player)
	_mark("relay_started")
	phase_label = "defend"
	# Hold until the swarm peaks (alive cap) so the 30-xeno peak is reached, then melee + fire.
	_fire_only_after_peak = true
	var cap: int = int(mission.get("alive_cap"))
	var start := Time.get_ticks_usec()
	while mission.get("phase") == &"defend" and _elapsed(start) < 75.0:
		var stats: Dictionary = mission.get("stats")
		if not marks.has("first_wave_spawn") and int(stats.get("spawned", 0)) > opening:
			_mark("first_wave_spawn")
		if not marks.has("gates_burst") and int(gate_left.get("stage")) >= 3:
			_mark("gates_burst")
		var alive: int = int(mission.call(&"alive_count"))
		if _fire_only_after_peak and (alive >= cap or _elapsed(start) > 24.0):
			_fire_only_after_peak = false
			_mark("peak_open_fire")
		if not marks.has("relay_full") and float(mission.get("relay_progress")) >= 1.0:
			_mark("relay_full")
		if _fire_only_after_peak:
			# Hold position and watch the gates (turn slowly) without attacking.
			player.global_position = relay.global_position + Vector3(0, 0.05, 2.6)
			player.rotation.y += 0.01
			(player.get("intent") as Object).set(&"fire", false)
		else:
			_bot(relay.global_position, 6.0)
		await _frame()
	_mark("evac_open")
	phase_label = "settle"
	var evac: Node3D = mission.get("evac")
	var intent: Object = player.get("intent")
	intent.call(&"clear")
	player.global_position = evac.global_position + Vector3(0, 0.05, 3.0)
	player.rotation.y = 0.0
	player.set(&"pitch", 0.0)
	var n := 0
	while not bool(menus.call(&"v2_end_visible")) and n < 400:
		intent.set(&"move", Vector2(0, 1))
		await _frame()
		n += 1
	intent.set(&"move", Vector2.ZERO)
	if bool(menus.call(&"v2_end_visible")):
		_mark("settlement")
	for i in 90:
		await _frame()


# ---------- v0.1.1: C1 red-key closet + rift arena ----------

func _v011_fight() -> void:
	weapons.call(&"give_weapon", &"ak74n", true)
	weapons.call(&"add_reserve", &"5.45x39", 400)
	var key: Node3D = null
	for node in get_nodes_in_group(&"key_token"):
		if level.is_ancestor_of(node):
			key = node
	player.global_position = level.to_global(Vector3(58.5, 0.05, 40.5))
	player.rotation.y = -PI / 2.0
	await _frames(20)
	phase_label = "closet"
	if key != null:
		player.global_position = key.global_position + Vector3(0, 0.05, 0)
	_mark("key_taken")
	var start := Time.get_ticks_usec()
	var calm := 0
	while _elapsed(start) < 30.0 and calm < 120:
		var busy := _bot(Vector3.INF, 0.0)
		calm = 0 if busy or _elapsed(start) < 3.0 else calm + 1
		await _frame()
	phase_label = "arena"
	var portal: Node = level.get_node_or_null("ChallengeEntrance")
	var arena: Node = level.get_node_or_null("ChallengeArena")
	if portal != null:
		portal.call(&"interact", player)
	_mark("arena_enter")
	if arena != null:
		arena.connect(&"wave_started", func(w: int) -> void: _mark("arena_wave_%d" % w))
	start = Time.get_ticks_usec()
	while arena != null and not bool(arena.get("finished")) and _elapsed(start) < 60.0:
		_bot(Vector3.INF, 0.0)
		await _frame()
	if arena != null and bool(arena.get("finished")):
		_mark("arena_clear")
	await _frames(30)
	if arena != null and bool(arena.get("inside")):
		arena.call(&"leave", player)
	phase_label = "settle"
	(player.get("intent") as Object).call(&"clear")
	var exits: Array = level.call(&"anchors", "E")
	if not exits.is_empty():
		player.global_position = (exits[0] as Node3D).global_position + Vector3(0, 0.05, 0)
	var n := 0
	while not bool(menus.call(&"results_visible")) and n < 400:
		await _frame()
		n += 1
	if bool(menus.call(&"results_visible")):
		_mark("settlement")
	for i in 90:
		await _frame()


# ---------- scripted marine ----------

## Aim at the nearest visible live enemy and fight. `anchor`/`radius` keep V2 near the relay.
## Returns true when a target was engaged.
func _bot(anchor: Vector3, radius: float) -> bool:
	var intent: Object = player.get("intent")
	_melee_cd = maxf(0.0, _melee_cd - 1.0 / 60.0)
	if radius > 0.0 and player.global_position.distance_to(anchor) > radius - 1.5:
		player.global_position = anchor + Vector3(0, 0.05, 2.6)
	var eye: Vector3 = camera.global_position
	var best: Node3D = null
	var best_d := 40.0
	var space := player.get_world_3d().direct_space_state
	for node in get_nodes_in_group(&"enemy"):
		var e := node as Node3D
		if e == null or not e.has_method(&"is_alive") or not bool(e.call(&"is_alive")):
			continue
		var p: Vector3 = e.call(&"aim_point")
		var d := eye.distance_to(p)
		if d >= best_d:
			continue
		var q := PhysicsRayQueryParameters3D.create(eye, p, 0xFFFFFFFF, [player.get_rid()])
		var hit := space.intersect_ray(q)
		if not hit.is_empty():
			var c: Node = hit.collider as Node
			if c != e and not e.is_ancestor_of(c) and hit.position.distance_to(p) > 1.0:
				continue
		best = e
		best_d = d
	if best == null:
		intent.set(&"fire", false)
		player.rotation.y += 0.01
		return false
	var dir: Vector3 = ((best.call(&"aim_point") as Vector3) - eye).normalized()
	player.rotation.y = atan2(-dir.x, -dir.z)
	var pitch := clampf(asin(clampf(dir.y, -1.0, 1.0)), -1.4, 1.4)
	player.set(&"pitch", pitch)
	(player.get("head") as Node3D).rotation.x = pitch
	var melee: Resource = weapons.call(&"weapon_in_slot", 1)
	var reach: float = float(melee.get("melee_range")) if melee != null else 2.4
	var flat := Vector2(best.global_position.x - player.global_position.x, best.global_position.z - player.global_position.z).length()
	if flat < reach and _melee_cd <= 0.0:
		intent.set(&"melee", true)
		_melee_cd = 0.6
	intent.set(&"fire", not _fire_only_after_peak)
	return true


func _prewarm() -> void:
	var path := "res://game/v2/enemies/Xeno.tscn" if is_v2 else "res://game/enemies/Scroller.tscn"
	var scene := load(path) as PackedScene
	if scene == null:
		return
	var warm := scene.instantiate() as Node3D
	warm.process_mode = Node.PROCESS_MODE_DISABLED
	level.add_child(warm)
	warm.global_position = camera.global_position - camera.global_basis.z * 4.0 + Vector3(0, -1.6, 0)
	_mark("prewarm")
	await _frames(10)
	warm.queue_free()
	await _frames(2)


# ---------- sampling ----------

func _event(kind: String) -> void:
	_ev[kind] = int(_ev.get(kind, 0)) + 1
	var first := "first_" + kind
	if not marks.has(first) and phase_label != "load":
		_mark(first)


func _on_node_added(node: Node) -> void:
	_nodes_added += 1
	if not node.scene_file_path.is_empty() and _scenes.size() < 6:
		var short := node.scene_file_path.get_file().get_basename()
		if not _scenes.has(short):
			_scenes.append(short)
	if node is CharacterBody3D and node.has_method(&"is_alive") and node != player:
		_enemies_added += 1


func _mark(label: String) -> void:
	if not marks.has(label):
		marks[label] = snappedf(float(Time.get_ticks_usec() - _t0) / 1000000.0, 0.001)
		_ev["mark:" + label] = 1


func _elapsed(start: int) -> float:
	return float(Time.get_ticks_usec() - start) / 1000000.0


func _frames(count: int) -> void:
	for i in count:
		await _frame()


func _frame() -> void:
	_phys_first = 0
	await process_frame
	# Wait for this frame's draw so the split covers physics -> process -> render of one frame.
	await RenderingServer.frame_post_draw
	var now := Time.get_ticks_usec()
	var alive := 0
	for node in get_nodes_in_group(&"enemy"):
		if node.has_method(&"is_alive") and bool(node.call(&"is_alive")):
			alive += 1
	_peak_alive = maxi(_peak_alive, alive)
	var events := PackedStringArray()
	for k in _ev.keys():
		events.append("%s=%d" % [k, int(_ev[k])] if not String(k).begins_with("mark:") else String(k))
	var phys_ms := float(_t_proc - _phys_first) / 1000.0 if _phys_first > 0 and _t_proc > _phys_first else 0.0
	rows.append({
		"t": float(now - _t0) / 1000000.0,
		"dt": float(now - _last) / 1000.0,
		"proc": float(_t_pre - _t_proc) / 1000.0 if _t_pre > _t_proc else 0.0,
		"phys": phys_ms,
		"render": float(_t_post - _t_pre) / 1000.0 if _t_post > _t_pre else 0.0,
		"draws": int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
		"pipe": int(Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_CANVAS) + Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_MESH)
			+ Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_SURFACE) + Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_DRAW)
			+ Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_SPECIALIZATION)),
		"objs": int(Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)),
		"nodes": int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)),
		"alive": alive,
		"added": _nodes_added,
		"enemies_added": _enemies_added,
		"phase": phase_label,
		"paused": 1 if paused else 0,
		"scenes": "|".join(_scenes),
		"events": ";".join(events),
	})
	_last = now
	_ev = {}
	_nodes_added = 0
	_enemies_added = 0
	_scenes = PackedStringArray()


func _summarise(pass_name: String, load_sync_ms: float, load_rows: Array) -> Dictionary:
	var out_dir: String = String(u.get("out_dir"))
	var csv_path: String = out_dir.path_join("perf_%s_%s.csv" % [tag, pass_name])
	var f := FileAccess.open(csv_path, FileAccess.WRITE)
	f.store_line("frame,t_s,dt_ms,process_ms,physics_ms,render_ms,draw_calls,pipeline_compiles,objects,nodes,alive,nodes_added,enemies_added,phase,paused,scenes,events")
	for i in rows.size():
		var r: Dictionary = rows[i]
		f.store_line("%d,%.4f,%.3f,%.3f,%.3f,%.3f,%d,%d,%d,%d,%d,%d,%d,%s,%d,%s,%s" % [i, r["t"], r["dt"], r["proc"], r["phys"],
			r["render"], r["draws"], r["pipe"], r["objs"], r["nodes"], r["alive"], r["added"], r["enemies_added"], r["phase"],
			r["paused"], r["scenes"], r["events"]])
	f.close()
	var load_max := 0.0
	var load_over := 0
	for r in load_rows:
		load_max = maxf(load_max, float(r["dt"]))
		if float(r["dt"]) > 500.0:
			load_over += 1
	# Gameplay stats exclude the 60 load frames.
	var play: Array = rows.slice(60)
	var dts: Array[float] = []
	for r in play:
		dts.append(float(r["dt"]))
	dts.sort()
	var n := dts.size()
	var sum := 0.0
	for d in dts:
		sum += d
	var spikes: Array = []
	for i in range(60, rows.size()):
		var r: Dictionary = rows[i]
		if float(r["dt"]) <= SPIKE_MS:
			continue
		var ctx := {}
		var t: float = float(r["t"])
		for j in range(maxi(0, i - 90), mini(rows.size(), i + 90)):
			var o: Dictionary = rows[j]
			if absf(float(o["t"]) - t) > 1.0:
				continue
			for item in String(o["events"]).split(";", false):
				var key := item.split("=")[0]
				var val := int(item.split("=")[1]) if item.contains("=") else 1
				ctx[key] = int(ctx.get(key, 0)) + val
			ctx["enemies_added"] = int(ctx.get("enemies_added", 0)) + int(o["enemies_added"])
		spikes.append({"frame": i, "t": snappedf(t, 0.001), "dt_ms": snappedf(float(r["dt"]), 0.1),
			"process_ms": snappedf(float(r["proc"]), 0.1), "physics_ms": snappedf(float(r["phys"]), 0.1),
			"render_ms": snappedf(float(r["render"]), 0.1), "scenes": r["scenes"],
			"pipeline_compiles": r["pipe"], "draw_calls": r["draws"],
			"phase": r["phase"], "same_frame": r["events"], "nodes_added": r["added"],
			"enemies_added": r["enemies_added"], "alive": r["alive"], "window_1s": ctx})
	var res := {
		"csv": csv_path,
		"frames": n,
		"load_sync_ms": snappedf(load_sync_ms, 0.1),
		"load_max_gap_ms": snappedf(load_max, 0.1),
		"load_frames_over_500ms": load_over,
		"avg_ms": snappedf(sum / maxf(float(n), 1.0), 0.01),
		"p50_ms": snappedf(dts[int(n * 0.50)], 0.01) if n > 0 else 0.0,
		"p95_ms": snappedf(dts[int(n * 0.95)], 0.01) if n > 0 else 0.0,
		"p99_ms": snappedf(dts[int(n * 0.99)], 0.01) if n > 0 else 0.0,
		"max_ms": snappedf(dts[n - 1], 0.1) if n > 0 else 0.0,
		"over_33ms": dts.filter(func(d: float) -> bool: return d > 33.4).size(),
		"over_50ms": dts.filter(func(d: float) -> bool: return d > SPIKE_MS).size(),
		"peak_alive": _peak_alive,
		"marks": marks.duplicate(),
		"spikes": spikes,
		"settled": marks.has("settlement"),
	}
	print("V2_BASE_PERF_PASS %s %s" % [pass_name, JSON.stringify(res)])
	return res
