extends SceneTree
## D42-PERF: locate the 3 frames >50 ms (max 323.75 ms) in the D41 M1 defence segment.
## Reproduces the D41 fixture exactly (fixed M1 seed 37, intro disabled, invulnerable marine
## holding the relay, 1.5 scripted kills/s) and records, for EVERY combat frame, the frame time
## plus what the frame was doing: enemies spawned, kills, audio cues/voices, first-time scene
## paths, pipeline compiles, draw calls, process/physics/render split. Frames >50 ms are printed
## and written to result.json with a +/-0.5 s context window.
##   engine-cli check run --project <game> --script res://tests/v2/d42_perf_check.gd \
##       --resolution 1280x720 --realtime --timeout 300 --label D42-PERF
## D42-PERF2 additions (read-only probe): per-frame VRAM/texture-memory deltas, visible light
## counts and GameState notices, plus fixture switches for bisecting the two remaining render
## spikes without touching the game: `-- quick=22` (stop at 22 s of defence), `-- no-hud`
## (hide HudLayer), `-- no-flare` (DefenceFx.max_flares=0, no telegraph flares), `-- no-fx`
## (hide the EffectsDirector presentation root). None of these change gameplay.
## D44-PERF3 additions (read-only probe): `-- no-telegraph-light` forces every enemy
## TelegraphGlow/GlowLight off (tests the "telegraph light enters view" hypothesis),
## `-- no-level-lights` hides V2Lights + Generated/Lights chapter glows (tests the level light
## budget), and every frame records the ambient "gap" = dt - process - physics - render plus the
## number of lights whose range sphere touches the camera frustum (lights_view).
## D50-PERF additions (read-only bisects, no threshold changes): `-- no-postfx` hides the V2 post
## stack canvases and stops its process, `-- no-gore` hides EffectsDirector/Gore, `-- no-powerbox`
## hides/parks the arena PowerBox props (no explosion can draw), and `-- no-finisher` preloads
## nothing extra (the stage is not spawned by this fixture anyway). These only cut presentation
## draws/dynamics; gameplay numbers, waves and judgement are unchanged.
## Presentation-only probe: no gameplay numbers, waves or judgement are changed.

const Util = preload("res://tests/doom/check_util.gd")
const KILL_RATE: float = 1.5
const SPIKE_MS: float = 50.0

var u: Util
var game: Node
var menus: Node
var player: Node3D
var intent: Object
var mission: Node
var level: Node
var enemies: Node
var relay: Node3D
var evac: Node3D
var gate_left: Node
var gate_right: Node
var camera: Camera3D
var _hit_info: Script
var _combat_rules: Script

var _t0: int = 0
var _last: int = 0
var _t_phys: int = 0
var _t_proc: int = 0
var _t_pre: int = 0
var _t_post: int = 0
var _phys_first: int = 0
var _frame_no: int = 0
var _tracking: bool = false
var _started: bool = false
var _kill_acc: float = 0.0
var _rows: Array[Dictionary] = []
var _spikes: Array[Dictionary] = []
var _ev: Array[String] = []
var _scenes_seen: Dictionary = {}
var _cues_seen: Dictionary = {}
var _audio_log: Array[Dictionary] = []
var _firsts: Array[Dictionary] = []
var _markers: Dictionary = {}
var _alive: int = 0
var _peak_alive: int = 0
var _first_shot_t: float = -1.0
var _last_vram: int = 0
var _last_tex: int = 0
var _hud_layer: CanvasLayer
var _defence_fx: Node
var _notices: Array[Dictionary] = []
var _lights: Array[Node] = []
var _suppress_telegraph: bool = false
var _glow_lights: Array[Node] = []
var _lights_view: int = 0
var _view_tick: int = 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	_hit_info = load("res://game/core/hit_info.gd") as Script
	_combat_rules = load("res://game/core/combat_rules.gd") as Script
	await u.enter_main(false)
	game = u.game_root()
	menus = game.get_node("MenuLayer/Menus")
	# Real-play path: the intro shot runs its offscreen first-use prewarm, then hands control to
	# the mission (3.2 s of presentation, not sampled). `-- no-intro` reproduces the D41 fixture
	# that disables the intro and therefore also skips the prewarm (kept for comparison).
	var skip_intro: bool = OS.get_cmdline_user_args().has("no-intro")
	if skip_intro:
		game.set(&"v2_intro_enabled", false)
	game.call(&"start_v2_mission")
	var ok := await _wait_until_plain(func() -> bool:
		var l: Node = game.get(&"level")
		if l == null or l.get_node_or_null("Mission") == null \
				or String(l.get(&"level_id")) != "v2_hall":
			return false
		if game.get(&"player") == null:
			return false
		return String(l.get_node("Mission").get("phase")) == "approach"
		, 900)
	u.check(ok, "M1 v2_hall loaded through start_v2_mission")
	if not ok:
		_finish()
		return
	level = game.get(&"level")
	mission = level.get_node("Mission")
	enemies = level.get_node("Enemies")
	player = game.get(&"player") as Node3D
	relay = mission.get("relay") as Node3D
	evac = mission.get("evac") as Node3D
	gate_left = mission.get("gate_left")
	gate_right = mission.get("gate_right")
	camera = player.get(&"camera") as Camera3D
	player.call(&"set_input_owner", &"script")
	intent = player.get(&"intent") as Object
	player.set(&"invulnerable", true)
	player.set(&"health", 100.0)
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var quick_s: float = 0.0
	for a in args:
		if String(a).begins_with("quick="):
			quick_s = float(String(a).trim_prefix("quick="))
	_hud_layer = level.get_node_or_null("HudLayer") as CanvasLayer
	if _hud_layer == null:
		var host: Node = player.get_parent() if player != null else null
		_hud_layer = host.get_node_or_null("HudLayer") as CanvasLayer if host != null else null
	_defence_fx = get_first_node_in_group(&"v2_defence_fx")
	# Fixtures: read-only visibility switches for bisecting the render spikes (no gameplay).
	if args.has("no-hud") and _hud_layer != null:
		_hud_layer.visible = false
	if args.has("no-flare") and _defence_fx != null:
		_defence_fx.set(&"max_flares", 0)
	if args.has("no-fx"):
		for node in get_nodes_in_group(&"effects_director"):
			if node is Node3D:
				(node as Node3D).visible = false
			elif node is CanvasItem:
				(node as CanvasItem).visible = false
	# D44-PERF3 bisect: enemy telegraph omni lights (gl_compatibility light list) vs
	# the level's own light budget (V2Lights + generated chapter glows). Probe-only.
	_suppress_telegraph = args.has("no-telegraph-light")
	if args.has("no-level-lights"):
		_hide_level_lights()
	# D50-PERF bisects: which first-use system owns the spike (post stack / gore / arena barrels).
	if args.has("no-postfx"):
		for node in get_nodes_in_group(&"v2_post_fx"):
			if node is Node:
				(node as Node).set_process(false)
				_hide_canvas_items(node)
	if args.has("no-gore"):
		var director: Node = get_first_node_in_group(&"effects_director")
		var gore: Node = director.get_node_or_null("Gore") if director != null else null
		if gore != null:
			_hide_canvas_items(gore)
			_hide_3d(gore)
	if args.has("no-powerbox"):
		for node in get_nodes_in_group(&"power_box"):
			if node is Node3D:
				(node as Node3D).set_process(false)
				_hide_3d(node)
	var bus: Node = root.get_node("/root/CombatEvents")
	bus.connect(&"enemy_killed", _on_enemy_killed)
	bus.connect(&"weapon_fired", _on_weapon_fired)
	var director: Node = get_first_node_in_group(&"audio_director")
	if director != null and director.has_signal(&"cue_played"):
		director.connect(&"cue_played", _on_cue_played)
	var voices: Node = get_first_node_in_group(&"enemy_voices")
	if voices != null and voices.has_signal(&"voice_played"):
		voices.connect(&"voice_played", _on_voice_played)
	var state: Node = root.get_node_or_null("/root/GameState")
	if state != null and state.has_signal(&"notice"):
		state.connect(&"notice", _on_notice)
	node_added.connect(_on_node_added)
	physics_frame.connect(_on_physics_frame)
	process_frame.connect(_on_process_frame)
	RenderingServer.frame_pre_draw.connect(_on_pre_draw)
	RenderingServer.frame_post_draw.connect(_on_post_draw)

	u.data["seed"] = int(mission.get("seed_value"))
	u.data["window"] = str(root.size)
	u.data["vsync"] = DisplayServer.window_get_vsync_mode()
	u.data["max_fps"] = Engine.max_fps
	u.data["renderer"] = str(ProjectSettings.get_setting("rendering/renderer/rendering_method"))
	u.data["fixture_args"] = Array(args)
	u.data["quick_defend_s"] = quick_s

	# --- Reproduce D41: one shot at the opening pack, then hold the relay. ---
	await _wait_plain(30)
	var target := _nearest_alive()
	if target != null:
		_aim_at(target.global_position + Vector3(0, 0.9, 0))
		await _wait_plain(2)
		_first_shot_t = _mission_time()
		intent.set(&"fire", true)
		await _wait_plain(20)
		intent.set(&"fire", false)
		await _wait_plain(10)
	player.global_position = relay.global_position + Vector3(0.6, 0.05, 2.6)
	player.rotation.y = 0.0
	player.set(&"pitch", -0.25)
	await _wait_plain(4)
	intent.set(&"interact", true)
	await _wait_plain(5)
	intent.set(&"interact", false)
	ok = mission.get("phase") == &"defend"
	u.check(ok, "E on the relay starts the defence phase")
	if not ok:
		_finish()
		return
	_started = true
	_tracking = true
	_t0 = Time.get_ticks_usec()
	_last = _t0
	_rows.clear()
	_spikes.clear()

	# --- Defence until evac, same 1.5 kills/s scripted fixture as D41. ---
	var stop_defend: float = quick_s
	ok = await _wait_until_tracked(func() -> bool:
		if stop_defend > 0.0 and float(mission.get("_defend_time")) >= stop_defend:
			return true
		return mission.get("phase") == &"evac", 60 * 150)
	_mark("evac_phase" if stop_defend <= 0.0 else "quick_stop")
	# Keep 2 s after the door opens: the unlock animation / cue is part of the combat segment.
	await _wait_plain(120 if stop_defend <= 0.0 else 20)
	_tracking = false
	u.check(ok, "evac phase reached inside 90 s of defence")
	u.check(_rows.size() >= 1200, "combat frame sample is long enough (%d frames)" % _rows.size())
	u.check(int(mission.call(&"alive_count")) >= 0, "mission still responsive at the end")

	_finish()


# ---------- frame sampling ----------

func _on_physics_frame() -> void:
	if _tracking and _phys_first == 0:
		_phys_first = Time.get_ticks_usec()


func _on_process_frame() -> void:
	_t_proc = Time.get_ticks_usec()
	if _suppress_telegraph:
		for node in _glow_lights:
			if is_instance_valid(node) and (node as Node3D).visible:
				(node as Node3D).visible = false


func _on_pre_draw() -> void:
	_t_pre = Time.get_ticks_usec()


func _on_post_draw() -> void:
	_t_post = Time.get_ticks_usec()


## One sampled frame, measured from the previous post-draw to this post-draw (true frame time
## including render), with process/physics/render split and the frame's event list.
func _frame() -> void:
	_phys_first = 0
	await process_frame
	await RenderingServer.frame_post_draw
	var now := Time.get_ticks_usec()
	var dt_ms := float(now - _last) / 1000.0
	_last = now
	_frame_no += 1
	if not _tracking:
		_ev.clear()
		return
	# Keep the marine on the relay dais; the scripted hold must not drift out of the circle.
	if mission != null and is_instance_valid(mission) and player.global_position.distance_to(relay.global_position) > 4.5:
		player.global_position = relay.global_position + Vector3(0.6, 0.05, 2.6)
	var phase: StringName = mission.get("phase") if mission != null else &"?"
	if phase == &"defend" and dt_ms > 0.0:
		_kill_acc += dt_ms / 1000.0
		while _kill_acc >= 1.0 / KILL_RATE:
			_kill_acc -= 1.0 / KILL_RATE
			_kill_one()
	_alive = _alive_count()
	_peak_alive = maxi(_peak_alive, _alive)
	var pipeline := _pipeline_total()
	var vram := int(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED))
	var tex := int(Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED))
	var lights := _light_counts()
	if _frame_no % 15 == 0 or dt_ms > SPIKE_MS:
		_lights_view = _lights_in_view()
	var row := {
		"frame": _frame_no,
		"draw_frame": Engine.get_frames_drawn(),
		"t": snappedf(float(now - _t0) / 1000000.0, 0.001),
		"dt": snappedf(dt_ms, 0.001),
		"proc": snappedf(float(_t_pre - _t_proc) / 1000.0, 0.001) if _t_pre > _t_proc else 0.0,
		"phys": snappedf(float(_t_proc - _phys_first) / 1000.0, 0.001) if _phys_first > 0 and _t_proc > _phys_first else 0.0,
		"render": snappedf(float(_t_post - _t_pre) / 1000.0, 0.001) if _t_post > _t_pre else 0.0,
		"gap": snappedf(dt_ms - _span_ms(), 0.001),
		"mission": snappedf(_mission_time(), 0.01),
		"defend": snappedf(float(mission.get("_defend_time")), 0.01),
		"phase": String(phase),
		"alive": _alive,
		"spawned": int((mission.get("stats") as Dictionary).get("spawned", 0)),
		"kills": int((mission.get("stats") as Dictionary).get("kills", 0)),
		"queue": (mission.get("_queue") as Array).size(),
		"draws": int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
		"objects": int(Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)),
		"nodes": int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)),
		"mem_mb": snappedf(float(Performance.get_monitor(Performance.MEMORY_STATIC)) / 1048576.0, 0.1),
		"vram_mb": snappedf(float(vram) / 1048576.0, 0.1),
		"vram_d_kb": snappedf(float(vram - _last_vram) / 1024.0, 0.1),
		"tex_mb": snappedf(float(tex) / 1048576.0, 0.1),
		"tex_d_kb": snappedf(float(tex - _last_tex) / 1024.0, 0.1),
		"lights": int(lights[0]),
		"lights_on": int(lights[1]),
		"lights_view": _lights_view,
		"pipe": pipeline,
		"audio": _ev_audio_count,
		"events": "|".join(_ev),
	}
	_rows.append(row)
	_last_vram = vram
	_last_tex = tex
	_ev.clear()
	_ev_audio_count = 0
	if dt_ms > SPIKE_MS:
		_spikes.append(row.duplicate())
		print("D42_SPIKE frame=%d draw_frame=%d t=%.3f dt=%.1f proc=%.1f phys=%.1f render=%.1f gap=%.1f pipe=%d draws=%d vram=%.1fMB(%+.1fKB) tex=%.1fMB(%+.1fKB) lights=%d/%d view=%d hud=%s alive=%d spawned=%d kills=%d defend=%.2f events=%s" % [
			int(row["frame"]), int(row["draw_frame"]), float(row["t"]), float(row["dt"]), float(row["proc"]),
			float(row["phys"]), float(row["render"]), float(row["gap"]), int(row["pipe"]), int(row["draws"]),
			float(row["vram_mb"]), float(row["vram_d_kb"]), float(row["tex_mb"]), float(row["tex_d_kb"]),
			int(row["lights_on"]), int(row["lights"]), int(row["lights_view"]),
			("on" if _hud_layer != null and _hud_layer.visible else "off"),
			int(row["alive"]), int(row["spawned"]), int(row["kills"]), float(row["defend"]), String(row["events"])])


var _ev_audio_count: int = 0


func _pipeline_total() -> int:
	return int(Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_CANVAS) \
		+ Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_MESH) \
		+ Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_SURFACE) \
		+ Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_DRAW) \
		+ Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_SPECIALIZATION))


func _mission_time() -> float:
	if mission == null or not is_instance_valid(mission):
		return 0.0
	return float(mission.get("_clock"))


func _alive_count() -> int:
	var count := 0
	for node in enemies.get_children():
		if node.has_method(&"is_alive") and bool(node.call(&"is_alive")):
			count += 1
	return count


# ---------- event hooks ----------

func _on_node_added(node: Node) -> void:
	if _suppress_telegraph and node is OmniLight3D and String(node.name) == "GlowLight":
		_glow_lights.append(node)
	if not _tracking or node == null:
		return
	var path := String(node.scene_file_path)
	if path.is_empty():
		return
	if node.has_method(&"is_alive") and path.contains("Xeno"):
		_ev.append("spawn:%s" % path.get_file().get_basename())
	if not _scenes_seen.has(path):
		_scenes_seen[path] = true
		var first := {"t": snappedf(_mission_time(), 0.01), "kind": "scene", "id": path}
		_firsts.append(first)
		_ev.append("first_scene:%s" % path.get_file())
		if path.contains("Brute"):
			_mark("first_brute_scene")


func _on_enemy_killed(enemy: Node3D, info: Object) -> void:
	if not _tracking:
		return
	var label := String(enemy.name) if enemy != null else "?"
	_ev.append("kill:%s" % label)
	var script: Script = enemy.get_script() as Script if enemy != null else null
	if script != null and String(script.resource_path).contains("brute"):
		_mark("first_brute_kill")
	if info != null and bool(info.get("is_melee")):
		_ev.append("melee_kill")


func _on_weapon_fired(weapon_id: StringName, _muzzle: Transform3D) -> void:
	if _tracking:
		_ev.append("fire:%s" % String(weapon_id))


func _on_cue_played(cue_id: StringName, _pos: Vector3, positional: bool) -> void:
	_audio_log.append({"t": snappedf(_mission_time(), 0.01), "cue": String(cue_id), "pos": positional})
	if _tracking:
		_ev_audio_count += 1
		_ev.append("cue:%s" % String(cue_id))
		if not _cues_seen.has(cue_id):
			_cues_seen[cue_id] = true
			_firsts.append({"t": snappedf(_mission_time(), 0.01), "kind": "cue", "id": String(cue_id)})


func _on_voice_played(enemy_kind: StringName, family: StringName, _pos: Vector3) -> void:
	_audio_log.append({"t": snappedf(_mission_time(), 0.01), "cue": "voice:%s:%s" % [String(enemy_kind), String(family)], "pos": true})
	if _tracking:
		_ev_audio_count += 1
		_ev.append("voice:%s:%s" % [String(enemy_kind), String(family)])
		var key := StringName("voice:%s:%s" % [String(enemy_kind), String(family)])
		if not _cues_seen.has(key):
			_cues_seen[key] = true
			_firsts.append({"t": snappedf(_mission_time(), 0.01), "kind": "voice", "id": String(key)})


func _on_notice(key: StringName, text: String) -> void:
	var entry := {"t": snappedf(_mission_time(), 0.01), "key": String(key), "text": text}
	_notices.append(entry)
	if _tracking:
		_ev.append("notice:%s" % String(key))


## [total, visible] Omni/Spot lights under the game root (the compatibility renderer caps drawn
## positional lights at 32 per view, so a spike can be a light-array rebuild, not a new node).
func _light_counts() -> Array:
	var total := 0
	var on := 0
	var root_node: Node = game
	if root_node == null:
		return [0, 0]
	for node in root_node.find_children("*", "OmniLight3D", true, false):
		total += 1
		if (node as Node3D).is_visible_in_tree():
			on += 1
	for node in root_node.find_children("*", "SpotLight3D", true, false):
		total += 1
		if (node as Node3D).is_visible_in_tree():
			on += 1
	return [total, on]


## Sum of the measured spans on the sampled frame; dt - span is time outside process/physics/
## render (present/swap stall, the D42-PERF2 "environment" suspect).
func _span_ms() -> float:
	var span := 0.0
	if _t_pre > _t_proc:
		span += float(_t_pre - _t_proc) / 1000.0
	if _phys_first > 0 and _t_proc > _phys_first:
		span += float(_t_proc - _phys_first) / 1000.0
	if _t_post > _t_pre:
		span += float(_t_post - _t_pre) / 1000.0
	return span


## [omni+spot lights whose range sphere touches the main camera frustum], skipping distance-faded
## lights past their fade end and zero-energy/hidden lights. Compatibility draws at most 32.
func _lights_in_view() -> int:
	if camera == null or game == null or not is_instance_valid(camera):
		return 0
	var planes: Array = camera.get_frustum()
	var count := 0
	for node in game.find_children("*", "OmniLight3D", true, false):
		var light := node as OmniLight3D
		if not light.is_visible_in_tree() or light.light_energy <= 0.0:
			continue
		if light.distance_fade_enabled and camera.global_position.distance_to(light.global_position) \
				> light.distance_fade_begin + light.distance_fade_length:
			continue
		var inside := true
		for plane in planes:
			if plane.distance_to(light.global_position) > light.omni_range:
				inside = false
				break
		if inside:
			count += 1
	return count


## D44-PERF3 bisect: hide the level's own lights (V2Lights pools/windows/corridor + the generated
## chapter glows) without touching instanced props or spawned enemies.
func _hide_level_lights() -> void:
	if level == null:
		return
	for path in ["V2Lights", "Generated/Lights"]:
		var host := level.get_node_or_null(NodePath(path))
		if host == null:
			continue
		for node in host.find_children("*", "Light3D", true, false):
			(node as Node3D).visible = false


func _mark(label: String) -> void:
	if not _markers.has(label):
		_markers[label] = snappedf(_mission_time(), 0.01)


## D50-PERF probe helper: hide every CanvasItem in a subtree (the V2 post stack is a plain Node
## whose two CanvasLayers own the full-screen quads).
func _hide_canvas_items(node: Node) -> void:
	for child in node.get_children():
		if child is CanvasItem:
			(child as CanvasItem).visible = false
		_hide_canvas_items(child)


## D50-PERF probe helper: hide a Node3D subtree (gore spray / a PowerBox prop).
func _hide_3d(node: Node) -> void:
	if node is Node3D:
		(node as Node3D).visible = false
	for child in node.get_children():
		_hide_3d(child)


# ---------- flows / fixtures ----------

func _wait_plain(count: int) -> void:
	for i in count:
		await process_frame


func _wait_until_plain(condition: Callable, max_frames: int) -> bool:
	for i in max_frames:
		await process_frame
		if bool(condition.call()):
			return true
	return false


func _wait_until_tracked(condition: Callable, max_frames: int) -> bool:
	for i in max_frames:
		await _frame()
		if bool(condition.call()):
			return true
	return false


func _aim_at(point: Vector3) -> void:
	var to: Vector3 = point - camera.global_position
	player.rotation.y = atan2(-to.x, -to.z)
	player.set(&"pitch", 0.0)


func _nearest_alive() -> Node3D:
	var best: Node3D = null
	var best_d := INF
	for node in enemies.get_children():
		if not node.has_method(&"is_alive") or not bool(node.call(&"is_alive")):
			continue
		var d: float = player.global_position.distance_to((node as Node3D).global_position)
		if d < best_d:
			best_d = d
			best = node as Node3D
	return best


## D41 fixture: settle one kill through CombatRules (not a gameplay change).
func _kill_one() -> void:
	if enemies == null or player == null:
		return
	var best: Node3D = null
	var best_d := INF
	var elite_hit: Node3D = null
	for node in enemies.get_children():
		if not node.has_method(&"is_alive") or not bool(node.call(&"is_alive")):
			continue
		var d: float = player.global_position.distance_to((node as Node3D).global_position)
		if node.has_meta(&"elite"):
			if elite_hit == null:
				elite_hit = node as Node3D
			continue
		if d < best_d:
			best_d = d
			best = node as Node3D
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


# ---------- result ----------

func _finish() -> void:
	var dts: Array[float] = []
	for row in _rows:
		dts.append(float(row["dt"]))
	dts.sort()
	var n := dts.size()
	var over50 := 0
	var over33 := 0
	for d in dts:
		if d > SPIKE_MS:
			over50 += 1
		if d > 33.4:
			over33 += 1
	var spikes: Array = []
	for s in _spikes:
		var t: float = float(s["t"])
		var ctx: Array = []
		for j in range(maxi(0, int(s["frame"]) - 8), mini(_rows.size(), int(s["frame"]) + 8)):
			var o: Dictionary = _rows[j]
			ctx.append({"dt": o["dt"], "proc": o["proc"], "render": o["render"], "gap": o["gap"], "events": o["events"],
				"spawned": o["spawned"], "kills": o["kills"], "alive": o["alive"], "pipe": o["pipe"],
				"vram_d_kb": o["vram_d_kb"], "tex_d_kb": o["tex_d_kb"],
				"lights": o["lights"], "lights_on": o["lights_on"], "lights_view": o["lights_view"], "draws": o["draws"]})
		var audio: Array = []
		for a in _audio_log:
			if absf(float(a["t"]) - t) <= 0.5:
				audio.append(a)
		spikes.append({"frame": s["frame"], "draw_frame": s["draw_frame"], "t": t, "dt": s["dt"],
			"proc": s["proc"], "phys": s["phys"], "render": s["render"], "gap": s["gap"], "pipe": s["pipe"],
			"draws": s["draws"], "vram_mb": s["vram_mb"], "vram_d_kb": s["vram_d_kb"],
			"tex_mb": s["tex_mb"], "tex_d_kb": s["tex_d_kb"],
			"lights": s["lights"], "lights_on": s["lights_on"], "lights_view": s["lights_view"],
			"alive": s["alive"], "spawned": s["spawned"], "kills": s["kills"],
			"defend": s["defend"], "events": s["events"], "window": ctx, "audio_0p5s": audio})
	var summary := {
		"frames": n,
		"p50": snappedf(dts[int(n * 0.50)], 0.01) if n > 0 else 0.0,
		"p95": snappedf(dts[mini(n - 1, int(n * 0.95))], 0.01) if n > 0 else 0.0,
		"p99": snappedf(dts[mini(n - 1, int(n * 0.99))], 0.01) if n > 0 else 0.0,
		"max": snappedf(dts[n - 1], 0.01) if n > 0 else 0.0,
		"over_33ms": over33,
		"over_50ms": over50,
		"spikes": spikes,
		"peak_alive": _peak_alive,
		"markers": _markers,
		"firsts": _firsts,
		"notices": _notices,
		"fixture_args": Array(OS.get_cmdline_user_args()),
	}
	u.data["combat_frames"] = summary
	u.data["first_shot_t"] = _first_shot_t
	# Full per-frame CSV for offline reading (CHECK_OUT is set by engine-cli check run).
	var out_dir: String = String(u.out_dir)
	if not out_dir.is_empty():
		var f := FileAccess.open(out_dir.path_join("d42_perf_frames.csv"), FileAccess.WRITE)
		if f != null:
			f.store_line("frame,draw_frame,t_s,dt_ms,process_ms,physics_ms,render_ms,gap_ms,mission_s,defend_s,phase,alive,spawned,kills,queue,draw_calls,objects,nodes,mem_mb,vram_mb,vram_d_kb,tex_mb,tex_d_kb,lights,lights_on,lights_view,pipeline_compiles,audio_events,events")
			for row in _rows:
				f.store_line("%d,%d,%.4f,%.3f,%.3f,%.3f,%.3f,%.3f,%.2f,%.2f,%s,%d,%d,%d,%d,%d,%d,%d,%.1f,%.1f,%.1f,%.1f,%.1f,%d,%d,%d,%d,%d,%s" % [
					int(row["frame"]), int(row["draw_frame"]), float(row["t"]), float(row["dt"]),
					float(row["proc"]), float(row["phys"]), float(row["render"]), float(row["gap"]), float(row["mission"]),
					float(row["defend"]), String(row["phase"]), int(row["alive"]), int(row["spawned"]),
					int(row["kills"]), int(row["queue"]), int(row["draws"]), int(row["objects"]),
					int(row["nodes"]), float(row["mem_mb"]), float(row["vram_mb"]), float(row["vram_d_kb"]),
					float(row["tex_mb"]), float(row["tex_d_kb"]), int(row["lights"]), int(row["lights_on"]),
					int(row["lights_view"]), int(row["pipe"]), int(row["audio"]), String(row["events"])])
			f.close()
	print("D42_COMBAT ", JSON.stringify(summary))
	u.check(n > 0, "sampled combat frames (%d)" % n)
	# Reproduce the D41 failure explicitly: before a fix this check fails with the spike count.
	u.check(over50 == 0, "no >50 ms frame in the combat sample (%d, max %.1f ms)" % [over50, dts[n - 1] if n > 0 else 0.0])
	current_scene.queue_free()
	await process_frame
	await process_frame
	u.finish("D42_PERF_RESULT")
