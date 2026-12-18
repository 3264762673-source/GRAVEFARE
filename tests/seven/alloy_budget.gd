extends "res://tests/seven/alloy_route.gd"
## Uncaptured real-clock pairs. Freeze the same pose and level before
## measuring the stock finish, then active twice and finally stock again.

const SAMPLES: int = 120
const WARM: int = 18

var _viewport: RID
var _budget: Dictionary = {}


func _run() -> void:
	var args: PackedStringArray = OS.get_cmdline_args()
	if (
			DisplayServer.get_name() == "headless"
			or args.has("--fixed-fps")
			or args.has("--write-movie")
	):
		push_error("Use an uncaptured, rendered process without fixed FPS")
		quit(2)
		return
	_viewport = root.get_viewport_rid()
	await super._run()


func _nave() -> void:
	RenderingServer.viewport_set_measure_render_time(_viewport, true)
	await _pose(FRONT, 0.0)
	await _record("centre", [_hands])
	await _actors()


func _mill() -> void:
	await _pose(Vector3(23.18, 0.0, 30.24), 0.0)
	await _record("strip", [_hands])
	RenderingServer.viewport_set_measure_render_time(_viewport, false)
	u.data["budget"] = _budget
	u.data["sample_count"] = SAMPLES
	u.data["max_fps"] = Engine.max_fps
	u.data["vsync"] = DisplayServer.window_get_vsync_mode()
	u.check(_budget.size() == 3, "all room timing pairs")


func _record(label: String, binders: Array[Node], _detailed: bool = false) -> void:
	paused = true
	var camera: Transform3D = _lens.global_transform
	var active: Array[Node] = binders.duplicate()
	if not active.has(_hands):
		active.append(_hands)
	var readings: Array[Dictionary] = []
	for on: bool in [false, true, true, false]:
		for binder in active:
			binder.set_enabled(on)
		readings.append(await _batch(on))
	for binder in active:
		binder.set_enabled(true)
	_budget[label] = readings
	u.check(camera.is_equal_approx(_lens.global_transform), label + " constant camera")
	for block: Dictionary in readings:
		u.check(block.wall_ms.median > 0 and block.calls > 0, label + " elapsed samples")
		u.check(block.calls == readings[0].calls, label + " same visible draws")
		u.check(block.faces == readings[0].faces, label + " same visible primitives")
	paused = false


func _batch(on: bool) -> Dictionary:
	for i in WARM:
		await RenderingServer.frame_post_draw
	var wall: Array[float] = []
	var cpu: Array[float] = []
	var gpu: Array[float] = []
	var last: int = Time.get_ticks_usec()
	for i in SAMPLES:
		await RenderingServer.frame_post_draw
		var now: int = Time.get_ticks_usec()
		wall.append((now - last) * 0.001)
		last = now
		cpu.append(RenderingServer.viewport_get_measured_render_time_cpu(_viewport))
		gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(_viewport))
	var visible: int = Viewport.RENDER_INFO_TYPE_VISIBLE
	return {
		"active": on,
		"calls": root.get_render_info(visible, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME),
		"faces": root.get_render_info(visible, Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME),
		"wall_ms": _summary(wall),
		"cpu_ms": _summary(cpu),
		"gpu_ms": _summary(gpu) if gpu.max() > 0 else null,
	}


func _summary(numbers: Array[float]) -> Dictionary:
	numbers.sort()
	return {
		"median": numbers[roundi((SAMPLES - 1) * 0.50)],
		"p95": numbers[roundi((SAMPLES - 1) * 0.95)],
		"p99": numbers[roundi((SAMPLES - 1) * 0.99)],
		"worst": numbers.back(),
	}
