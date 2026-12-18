extends "res://tests/seven/impact_ride.gd"
## An uncaptured, real-time copy of the touch rehearsal. Keep the release
## build free of profiling nodes, query only aggregate viewport counters.

var _view_id: RID
var _display_file: FileAccess
var _cpu: Array[float] = []
var _gpu: Array[float] = []
var _draws: Array[int] = []
var _triangles: Array[int] = []
var _snapshot: Dictionary = {}
var _wall: Array[float] = []
var _markers: Dictionary = {}
var _surface_samples: Array[Dictionary] = []
var _clock_zero: int
var _last_draw: int
var _hits_before: int
var _mode: String
var _first_process: int
var _presentations: int
var _longest_run: int
var _last_process: int
var _longest_at: int


func _run() -> void:
	if (
			DisplayServer.get_name() == "headless"
			or OS.get_cmdline_args().has("--fixed-fps")
			or OS.get_cmdline_args().has("--write-movie")
	):
		push_error("Use an uncaptured, rendered process with a real clock")
		quit(2)
		return
	_mode = _arg("isolate", "full")
	_clock_zero = Time.get_ticks_usec()
	_view_id = root.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(_view_id, true)
	await super._run()
	var events: Node = root.get_node("CombatEvents")
	if events.surface_hit.is_connected(_record_surface):
		events.surface_hit.disconnect(_record_surface)
	RenderingServer.viewport_set_measure_render_time(_view_id, false)
	if _display_file != null:
		_display_file.close()


func _setup_take() -> void:
	if _take_no == 1:
		root.get_node("CombatEvents").surface_hit.connect(_record_surface)
		_display_file = FileAccess.open(u.out_dir.path_join("displays.jsonl"), FileAccess.WRITE)
		var post: Node = game._v2_post_fx
		var air: Environment = post._env
		var blast: Node = level.get_node("GreyBlast")
		match _mode:
			"lighting":
				for jet: Node3D in blast.slots:
					jet._energy = 0.0
			"finish":
				post.intensity = 0.0
				post.grade_enabled = false
				post._apply_grade()
				air.glow_enabled = false
			"surface":
				game.get_node("StrikeRack").enabled = false
			"sheet":
				for jet: Node3D in blast.slots:
					jet.get_node("Sheet").layers = 0
			"full":
				pass
			_:
				u.check(false, "unknown isolation mode")
		_snapshot = {
			"tier": game.graphics.setting,
			"backend": RenderingServer.get_current_rendering_method(),
			"gpu": RenderingServer.get_video_adapter_name(),
			"limit": Engine.max_fps,
			"scale": root.scaling_3d_scale,
			"canvas": root.size,
			"viewport": root.get_visible_rect().size,
			"msaa": root.msaa_3d,
			"hdr2d": root.use_hdr_2d,
			"glow": air.glow_enabled,
			"tone": air.tonemap_mode,
			"exposure": air.tonemap_exposure,
			"off": "" if _mode == "full" else _mode,
			"entry_s": _elapsed(),
			"primed": game.get_node("StrikeRack").primed,
		}
		print("STEADY_SETUP ", JSON.stringify(_snapshot))
		u.check(_snapshot.primed == 3, "all three strike surfaces drawn before control")
		u.check(not game.get_node("StrikeRack/Primer").visible, "prewarm has ended")
		var sample: MeshInstance3D = blast.get_node("ProofCinder")
		u.check(
				blast._thin_ready and not sample.visible,
				"low cloud available after a post-title tier change"
		)
		u.check(
				sample.material_override == blast.slots[0].cloud
				and sample.mesh == blast.slots[0].get_node("Sheet").mesh,
				"proof returned to the live tier"
		)
		u.data["profile"] = _snapshot
	await super._setup_take()
	_cpu.clear()
	_gpu.clear()
	_draws.clear()
	_triangles.clear()
	_wall.clear()
	_markers.clear()
	_surface_samples.clear()
	_last_draw = 0
	_presentations = 0
	_longest_run = 0
	_longest_at = -1
	_hits_before = game.get_node("StrikeRack").placements


func _elapsed() -> float:
	return (Time.get_ticks_usec() - _clock_zero) * 0.000001


func _record_surface(at: Vector3, _normal: Vector3, _id: StringName, _collider: Object) -> void:
	if not _recording:
		return
	# A matching input can hit an actor in one round and the far wall in another.
	var distance: float = player.camera.global_position.distance_to(at)
	if _surface_samples.is_empty():
		_mark("surface")
	_surface_samples.append(
			{ "tick": _tick, "sample": _wall.size(), "distance_m": snappedf(distance, 0.001) }
	)


func _mark(key: String) -> void:
	super._mark(key)
	if key == "in":
		_first_process = Engine.get_process_frames()
		_last_process = _first_process
	if not _markers.has(key):
		_markers[key] = _wall.size()


func _track_presentation() -> void:
	var current: int = Engine.get_process_frames()
	var gap: int = current - _last_process
	if gap > _longest_run:
		_longest_run = gap
		_longest_at = _last_process - _first_process
	_last_process = current


func _present() -> void:
	super._present()
	if not _recording:
		return
	_track_presentation()
	_presentations += 1
	var now: int = Time.get_ticks_usec()
	if _last_draw != 0:
		_wall.append(snappedf(_elapsed(), 0.001))
		_cpu.append(
				snappedf(RenderingServer.viewport_get_measured_render_time_cpu(_view_id), 0.001)
		)
		_gpu.append(
				snappedf(RenderingServer.viewport_get_measured_render_time_gpu(_view_id), 0.001)
		)
		_draws.append(int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)))
		_triangles.append(
				int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
		)
	_last_draw = now


func _finish_take() -> void:
	# A hidden window may keep running physics while drawing no frames.
	# Include the trailing gap even when there is no subsequent post_draw.
	_track_presentation()
	var steps: int = maxi(1, _last_process - _first_process)
	var covered: float = float(_presentations) / steps
	var sample: Dictionary = {
		"round": _take_no,
		"updates": steps,
		"draws": _presentations,
		"ratio": covered,
		"max_gap": _longest_run,
		"at_update": _longest_at,
		"focused_at_end": root.has_focus(),
		"can_draw_at_end": DisplayServer.window_can_draw(),
	}
	print("STEADY_COVERAGE ", JSON.stringify(sample))
	u.check(covered >= 0.9, "draws cover at least 90% of live updates")
	for cue: String in ["burst", "retap", "sweep", "preview", "dial", "fracture", "pulse", "heavy"]:
		var start: int = _markers.get(cue, -1)
		u.check(start >= 0 and start + 3 <= _wall.size(), "three draws after " + cue)
	var count: int = _draw_samples.size()
	u.check(count > 0 and count == _cpu.size() and count == _wall.size(), "paired frame counters")
	var post: Node = game._v2_post_fx
	var air: Environment = post._env
	u.check(is_equal_approx(air.tonemap_exposure, _snapshot.exposure), "locked exposure")
	u.check(is_equal_approx(_snapshot.scale, root.scaling_3d_scale), "fixed scale")
	u.check(game.graphics.setting == _snapshot.tier, "fixed selection")
	var row: Dictionary = {
		"round": _take_no,
		"coverage": sample,
		"elapsed_s": _wall,
		"cpu": _cpu,
		"gpu": _gpu,
		"calls": _draws,
		"primitives": _triangles,
		"markers": _markers,
		"surface_samples": _surface_samples,
		"receivers": game.get_node("StrikeRack").placements - _hits_before,
	}
	_display_file.store_line(JSON.stringify(row))
	_display_file.flush()
	super._finish_take()
