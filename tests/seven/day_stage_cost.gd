extends "res://tests/seven/grade_check.gd"
## Warm the six existing camera poses, then measure real draws without pixel readback.
const BUDGET: int = 120
const WARMUP: int = 24


func _take(shot: Node, id: StringName, start: float, duration: float) -> void:
	if not TAKES.has(id):
		return
	if OS.get_cmdline_args().has("--fixed-fps"):
		u.check(false, "use a real clock")
		return
	shot.elapsed = start + duration * TAKES[id]
	shot._sample_timeline(shot.elapsed, false)
	var intervals: Array[int] = []
	var calls: Array[int] = []
	var primitives: Array[int] = []
	var actor: Node3D = shot.get_node("Stage/Marine")
	var lens: Camera3D = shot.get_node("Camera")
	var pose: Transform3D = lens.global_transform
	var transform: Transform3D = actor.global_transform
	var last: int = 0
	var previous_frame: int = 0
	var dropped: int = 0
	for n: int in WARMUP + BUDGET:
		await RenderingServer.frame_post_draw
		var now: int = Time.get_ticks_usec()
		var drawn: int = Engine.get_frames_drawn()
		if n >= WARMUP:
			intervals.append(now - last)
			calls.append(
					root.get_render_info(
							Viewport.RENDER_INFO_TYPE_VISIBLE,
							Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME
					)
			)
			primitives.append(
					root.get_render_info(
							Viewport.RENDER_INFO_TYPE_VISIBLE,
							Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME
					)
			)
			if drawn != previous_frame + 1:
				dropped += 1
		previous_frame = drawn
		last = now
	u.check(
			actor.visible
			and pose.is_equal_approx(lens.global_transform)
			and transform.is_equal_approx(actor.global_transform),
			"static view " + id
	)
	u.check(
			intervals.size() == BUDGET and dropped == 0 and intervals.min() > 0,
			"continuous intervals " + id
	)
	u.check(calls.min() > 0 and primitives.min() > 0, "real geometry " + id)
	(
			u.data[id]
	) = {
		"lens": str(pose),
		"actor": str(transform),
		"calls": calls,
		"primitives": primitives,
		"us": intervals,
	}
	pairs += 1
