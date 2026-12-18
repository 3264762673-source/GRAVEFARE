extends SceneTree
## D-36 push-core frame cost (rendered, use --realtime): map 1 with the SQ-LOOK 30-enemy crowd and
## 4 heroes, same camera, sampled with 0 cores and then with 24 PushCore instances (18 repair,
## 6 burst) bobbing on the ground in view. Same process, vsync off. Desktop only.
##   engine-cli check run --project <root> --script <root>/tests/squad/sq_push_perf.gd \
##       --label sq-push-perf --realtime --resolution 1280x720
## Prints SQ_PUSH_PERF_RESULT checks=N failures=M and the samples. The check fails only if the
## samples are missing or the added average cost exceeds BUDGET_MS.

const LookShots = preload("res://tests/squad/sq_look_shots.gd")
const MAP := "res://game/squad/maps/map01_neon/Map01Neon.tscn"
const CORE := "res://game/squad/run/PushCore.tscn"
const HEROES: Array[String] = ["HERO-ROOT", "HERO-SUDO", "HERO-DAEMON", "HERO-PATCH"]
const CORES: int = 24
## Allowed average frame-time increase with 24 cores in view (ms).
const BUDGET_MS: float = 1.0

var _out: String = OS.get_environment("CHECK_OUT")
var _checks: int = 0
var _failures: Array[String] = []
var _data: Dictionary = {}


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_failures.append(label)
		printerr("FAIL: " + label)


func _frames(count: int) -> void:
	for i in count:
		await process_frame


func _wrapper(id: String) -> Node3D:
	return (load("res://assets/models/%s/%s.tscn" % [id, id]) as PackedScene).instantiate() as Node3D


func _run() -> void:
	_check(DisplayServer.get_name() != "headless", "rendered run (not --headless)")
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var map: Node3D = (load(MAP) as PackedScene).instantiate() as Node3D
	root.add_child(map)
	await _frames(4)
	var start: Node3D = (map.call(&"squad_starts") as Array)[0] as Node3D
	var base: Vector3 = start.global_position
	var poses: Array[PackedVector3Array] = LookShots.views(map, false)
	var fwd: Vector3 = poses[0][1] - poses[0][0]
	fwd.y = 0.0
	fwd = fwd.normalized()
	var side: Vector3 = fwd.cross(Vector3.UP)
	var crowd: Node3D = Node3D.new()
	map.add_child(crowd)
	var kinds: Array[String] = ["ENM-SQ-IMP", "ENM-SQ-IMP", "ENM-SQ-KEYBOARD", "ENM-SQ-FLY", "ENM-SQ-ADMIN"]
	for i in 30:
		var node: Node3D = _wrapper(kinds[i % kinds.size()])
		crowd.add_child(node)
		node.global_position = base + fwd * (6.0 + float(i / 6) * 3.0) + side * (-7.5 + float(i % 6) * 3.0) \
				+ (Vector3.UP * 2.0 if kinds[i % kinds.size()] == "ENM-SQ-FLY" else Vector3.ZERO)
	for id: String in HEROES:
		var hero: Node3D = _wrapper(id)
		crowd.add_child(hero)
		hero.global_position = base + side * (float(HEROES.find(id)) - 1.5) * 1.5
	var cam := Camera3D.new()
	cam.fov = 60.0
	cam.far = 3000.0
	map.add_child(cam)
	cam.make_current()
	cam.global_position = poses[0][0]
	cam.look_at(poses[0][1], Vector3.UP)
	await _frames(30)
	var without: Dictionary = await _sample_frames(300)
	# 24 cores between the camera and the crowd; long lifetime so none blinks or expires mid-sample.
	# Position before add_child: PushCore._ready() takes its landing spot from where it enters.
	var scene: PackedScene = load(CORE) as PackedScene
	var cores: Node3D = Node3D.new()
	map.add_child(cores)
	for i in CORES:
		var core: Node3D = scene.instantiate() as Node3D
		core.set(&"kind", "burst" if i % 4 == 3 else "health")
		core.set(&"lifetime", 600.0)
		core.position = base + fwd * (2.5 + float(i / 6) * 1.6) + side * (-4.0 + float(i % 6) * 1.6)
		cores.add_child(core)
	await _frames(30)
	var visible_cores: int = 0
	for c: Node in cores.get_children():
		var n3: Node3D = c as Node3D
		var at: Vector3 = n3.global_position + Vector3.UP * 0.55 if n3 != null else Vector3.ZERO
		if n3 != null and n3.global_position.distance_to(base) < 15.0 and not cam.is_position_behind(at) \
				and root.get_viewport().get_visible_rect().has_point(cam.unproject_position(at)):
			visible_cores += 1
	await RenderingServer.frame_post_draw
	if not _out.is_empty():
		root.get_viewport().get_texture().get_image().save_png(_out.path_join("push_perf_cores.png"))
	var with_cores: Dictionary = await _sample_frames(300)
	var added: float = float(with_cores["avg_ms"]) - float(without["avg_ms"])
	_data["perf"] = {"enemies": 30, "heroes": 4, "cores": CORES, "cores_on_screen": visible_cores,
		"without": without, "with": with_cores, "added_avg_ms": snappedf(added, 0.01),
		"note": "macOS M2 Compatibility, vsync off, 1280x720; desktop only, not a phone measurement"}
	print("SQ_PUSH_PERF without=%s with=%s" % [JSON.stringify(without), JSON.stringify(with_cores)])
	_check(float(without["avg_ms"]) > 0.0 and float(with_cores["avg_ms"]) > 0.0, "samples taken")
	_check(visible_cores >= CORES / 2, "at least half of the cores are on screen (%d)" % visible_cores)
	_check(added <= BUDGET_MS, "24 cores add <= %.1f ms average (%.2f ms)" % [BUDGET_MS, added])
	map.queue_free()
	await _frames(2)
	_data["checks"] = _checks
	_data["failures"] = _failures
	print("SQ_PUSH_PERF_RESULT checks=%d failures=%d" % [_checks, _failures.size()])
	if not _out.is_empty():
		var file := FileAccess.open(_out.path_join("result.json"), FileAccess.WRITE)
		file.store_string(JSON.stringify({"ok": _failures.is_empty(), "data": _data}, "  "))
		file.close()
	quit(0 if _failures.is_empty() else 1)


func _sample_frames(count: int) -> Dictionary:
	var vp: RID = root.get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp, true)
	var times: Array[float] = []
	var gpu: float = 0.0
	var last: int = Time.get_ticks_usec()
	for i in count:
		await RenderingServer.frame_post_draw
		var now: int = Time.get_ticks_usec()
		times.append(float(now - last) / 1000.0)
		last = now
		gpu += RenderingServer.viewport_get_measured_render_time_gpu(vp)
	times.sort()
	var sum: float = 0.0
	for t: float in times:
		sum += t
	return {"avg_ms": snappedf(sum / float(times.size()), 0.01),
		"p95_ms": snappedf(times[int(float(times.size()) * 0.95)], 0.01),
		"max_ms": snappedf(times[times.size() - 1], 0.01),
		"gpu_avg_ms": snappedf(gpu / float(count), 0.01),
		"draw_calls": RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)}
