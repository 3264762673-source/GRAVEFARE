## Unified 3D shader warmup and anti-409 session entry coordinator.
## Client side, opt-in and independent of Platform and GameSession startup.
## Automatically adapts to RenderingDevice (Vulkan, Metal, D3D12), Compatibility
## (GLES3, WebGL2) and headless runtimes, splits visible first-frame materials
## from deferred background materials using spawn camera frustums, caches
## per-version plans under [code]user://[/code], and coordinates warmup with
## multiplayer session startup so long shader compiles do not starve ENet
## polling or trigger 30-second Visit lease 409 conflicts.
class_name GameWaveShaderWarmup
extends Node

const _Plan := preload("./shader_warmup_plan.gd")

## Emitted as entry Must-Warm batches complete so loading UI can update progress.
signal progress_changed(completed_proxies: int, total_proxies: int)
## Emitted once blocking entry Must-Warm finishes and deferred materials hand off to background trickle.
signal must_warm_completed(summary: Summary)
## Emitted by [method coordinate_entry] right after [member Options.start_session] is invoked at the safe point.
signal session_start_triggered(session: Variant)
## Emitted when deferred background warmup finishes draining all queued out-of-frustum materials.
signal background_completed(summary: Summary)
## Emitted when [method run] or [method coordinate_entry] reaches completion or cancellation.
signal completed(summary: Summary)
## Emitted when an entry or background warmup stage or yielded frame gap meets or exceeds [member Options.stall_warning_ms].
signal stall_detected(stage: StringName, elapsed_ms: float, threshold_ms: float)

## Default proxies rendered per frame on RenderingDevice backends (Vulkan, Metal, D3D12).
const DEFAULT_RD_BATCH_SIZE := 24
## Default cold-compile proxies rendered per frame on RenderingDevice ARM Mali GPUs
## before warm-start cache hits accelerate batching back to [constant DEFAULT_WARM_BATCH_SIZE].
const DEFAULT_RD_MALI_COLD_BATCH_SIZE := 4
## Default conservative proxies rendered per frame on GLES3 and WebGL2 backends.
const DEFAULT_GLES3_BATCH_SIZE := 2
## Default proxies submitted per frame on GLES3 backends when engine async shader prewarm is supported.
const DEFAULT_GLES3_ASYNC_BATCH_SIZE := 8
## Default pending async GLES3 shader compilation watermark before pausing submission frames.
const DEFAULT_GLES3_ASYNC_MAX_PENDING := 16
## Default batch time threshold (milliseconds) below which warm-start acceleration activates.
const DEFAULT_WARM_HIT_THRESHOLD_MS := 25.0
## Default accelerated batch size after a warm-start cache hit is observed.
const DEFAULT_WARM_BATCH_SIZE := 24
## Default slow-batch threshold (milliseconds) that steps GLES3 or ARM Mali RD batches back to conservative sizing.
const DEFAULT_WARM_SLOW_BACKOFF_MS := 40.0
## Default maximum seconds to wait for a real rendered frame during [member Options.yield_first_frame]
## before timing out warmup so a paused render loop cannot block entry indefinitely.
const DEFAULT_FIRST_FRAME_YIELD_TIMEOUT_SECONDS := 2.0
## Default directory under [code]user://[/code] used to store cached warmup plans.
const DEFAULT_CACHE_DIR := "user://gamewave_shader_warmup"
## Maximum lightweight texture-free template materials pinned per process.
const MAX_PINNED_MATERIALS := 128
## Minimum process frames yielded between concurrent RenderingDevice warmup batches.
const MIN_CONCURRENT_YIELD_FRAMES := 2
## Default single-stage or entry frame-gap stall warning threshold in milliseconds.
const DEFAULT_STALL_WARNING_MS := 1000.0

const _GRID_COLS := 6
const _GRID_SPACING := 1.1


## Configuration for [method run] and [method coordinate_entry].
class Options extends RefCounted:
	## Primary 3D scene root whose visible geometry is scanned and frustum-split.
	var scene_root: Node = null
	## Optional additional 3D scene roots scanned alongside [member scene_root].
	var scene_roots: Array[Node] = []
	## Spawn or opening cameras whose frustums classify Must-Warm versus Deferred geometry.
	var cameras: Array[Camera3D] = []
	## Optional whitelist of dynamic materials not visible on frame one that should warm during entry.
	var extra_materials: Array[Material] = []
	## Optional whitelist of dynamic shaders not visible on frame one that should warm during entry.
	var extra_shaders: Array[Shader] = []
	## Optional whitelist of dynamic scenes inspected without instantiation for entry Must-Warm materials.
	var extra_scenes: Array[PackedScene] = []
	## Optional version fingerprint for plan caching; when empty, resolves from host release metadata or project settings.
	var version_key := ""
	## Optional caller scope key (such as map or mode identifier) included in the plan cache fingerprint.
	var cache_key := ""
	## Optional graphics tier identifier included in the plan cache fingerprint.
	var quality_tier := ""
	## Whether to load and store per-version warmup plans under [member cache_dir].
	var enable_plan_cache := true
	## Storage directory under [code]user://[/code] for serialized warmup plans.
	var cache_dir := DEFAULT_CACHE_DIR
	## Shadow pass policy: -1 auto-detects from scene directional lights, 0 forces off, 1 forces on.
	var shadows_enabled := -1
	## GLES3 omni-light variant policy: -1 auto-detects from scene omni lights, 0 forces off, 1 forces on. Always skipped on RenderingDevice backends.
	var include_omni_on_gles3 := -1
	## Proxies per frame on RenderingDevice backends (Vulkan, Metal, D3D12).
	var rd_batch_size := DEFAULT_RD_BATCH_SIZE
	## Cold-compile proxies per frame on RenderingDevice ARM Mali GPUs before warm-start acceleration engages.
	var rd_mali_cold_batch_size := DEFAULT_RD_MALI_COLD_BATCH_SIZE
	## Conservative proxies per frame on GLES3 and WebGL2 backends.
	var gles3_batch_size := DEFAULT_GLES3_BATCH_SIZE
	## Proxies submitted per frame on GLES3 backends when engine async shader prewarm is available.
	var gles3_async_batch_size := DEFAULT_GLES3_ASYNC_BATCH_SIZE
	## Maximum pending async GLES3 shader compilations before yielding submission frames.
	var gles3_async_max_pending := DEFAULT_GLES3_ASYNC_MAX_PENDING
	## Enables non-blocking GLES3 async shader prewarm and parallel session entry when the engine supports it.
	var allow_gles3_async_prewarm := true
	## Batch duration threshold in milliseconds below which warm-start cache-hit acceleration engages.
	var warm_hit_threshold_ms := DEFAULT_WARM_HIT_THRESHOLD_MS
	## Accelerated proxies per frame once warm-start cache-hit speed is detected.
	var warm_batch_size := DEFAULT_WARM_BATCH_SIZE
	## Batch duration threshold in milliseconds above which accelerated GLES3 or ARM Mali RD batches revert to conservative cold sizing.
	var warm_slow_backoff_ms := DEFAULT_WARM_SLOW_BACKOFF_MS
	## When true, yields one rendered frame before compiling the first Must-Warm batch so opening loading UI can present cleanly.
	var yield_first_frame := true
	## Maximum seconds to wait for a real frame draw callback during [member yield_first_frame] before timing out warmup and continuing entry.
	var first_frame_yield_timeout_seconds := DEFAULT_FIRST_FRAME_YIELD_TIMEOUT_SECONDS
	## Maximum wall-clock seconds for blocking entry Must-Warm before remaining items hand off to background warmup.
	var entry_failsafe_seconds := 45.0
	## Whether out-of-frustum Deferred materials hand off to low-budget background trickle after Must-Warm.
	var enable_background_deferred := true
	## Seconds to wait after Must-Warm before starting background deferred warmup.
	var background_grace_seconds := 1.5
	## Minimum seconds between background deferred warmup steps when frame pacing is healthy.
	var background_interval_seconds := 0.25
	## Consecutive healthy frames required before issuing each background deferred proxy.
	var background_min_clean_frames := 4
	## Frame delta ceiling in seconds above which background warmup yields to gameplay.
	var background_max_frame_delta_seconds := 0.05
	## Background compile duration in milliseconds that triggers cold-compile cooldown backoff.
	var background_cold_compile_ms := 120.0
	## Cooldown in seconds applied after a slow background compile.
	var background_cold_cooldown_seconds := 1.2
	## Whether to pin bounded lightweight texture-free material templates so GLES3 programs survive scene retirement.
	var pin_materials := true
	## Optional stateless read-only preparation callback (synchronous or awaitable) started immediately in parallel during [method coordinate_entry].
	var prefetch: Callable = Callable()
	## When true, [method coordinate_entry] waits up to [member prefetch_timeout_seconds] for [member prefetch] before invoking [member start_session].
	var await_prefetch_before_session := false
	## Maximum seconds to wait for [member prefetch] when [member await_prefetch_before_session] is true.
	var prefetch_timeout_seconds := 0.5
	## Session startup callback invoked at the anti-409 safe point by [method coordinate_entry] (for example, calling [code]GameSession.start[/code]).
	var start_session: Callable = Callable()
	## Minimum [code]process_frame[/code] yields inserted between warmup batches while [member start_session] runs concurrently on RenderingDevice backends (enforced floor of [constant MIN_CONCURRENT_YIELD_FRAMES]).
	var concurrent_yield_frames := MIN_CONCURRENT_YIELD_FRAMES
	## Target per-batch duration budget in milliseconds during concurrent RenderingDevice warmup; overruns reduce the next batch size.
	var concurrent_batch_budget_ms := 80.0
	## Conservative default keeps GLES3 and WebGL2 entry warmup strictly ahead of [member start_session] to avoid synchronous link stalls during ENet handshakes.
	var allow_parallel_on_gles3 := false
	## Optional minimum delay in milliseconds from entry start before invoking [member start_session].
	var min_session_start_delay_ms := 0
	## Single-stage or entry frame-gap duration threshold in milliseconds above which [signal stall_detected]
	## fires and a warning is logged. Set to 0.0 or less to disable stall warnings.
	var stall_warning_ms := DEFAULT_STALL_WARNING_MS


## Detached diagnostic summary returned by [method run], [method coordinate_entry] and [method summary].
class Summary extends RefCounted:
	## Selected backend classification: [code]rd[/code], [code]gles3[/code] or [code]headless[/code].
	var backend := ""
	## Engine rendering driver name reported by [RenderingServer].
	var rendering_driver := ""
	## Engine rendering method name reported by [RenderingServer].
	var rendering_method := ""
	## True when warmup ran as a headless no-op without GPU rendering.
	var skipped_headless := false
	## True when this attempt was cancelled or exited the tree before completion.
	var cancelled := false
	## True when entry Must-Warm hit [member Options.entry_failsafe_seconds] and moved remaining work to background.
	var timed_out := false
	## True when the warmup plan loaded from the [code]user://[/code] version cache.
	var plan_cache_hit := false
	## True when warm-start batch speed triggered adaptive batch acceleration.
	var warm_cache_hit := false
	## True when entry warmup yielded one frame before Batch 1 so opening UI could present.
	var first_frame_yielded := false
	## True when RenderingDevice detected an ARM Mali GPU and engaged small cold-compile batching.
	var rd_mali_adaptive := false
	## True when GLES3 engaged engine-level non-blocking async shader prewarm.
	var gles3_async_prewarm := false
	## Coordination policy executed by [method coordinate_entry]: [code]none[/code], [code]rd_after_first_batch[/code], [code]rd_immediate_empty[/code], [code]rd_first_frame_timeout[/code], [code]rd_entry_timeout[/code], [code]gles3_async_prewarm[/code], [code]gles3_serial[/code] or [code]headless_immediate[/code].
	var parallel_session_mode := "none"
	## Total deduplicated Must-Warm proxy variants scheduled for entry.
	var must_warm_total := 0
	## Number of Must-Warm proxy variants completed during entry.
	var must_warm_completed := 0
	## Number of entry Must-Warm render batches executed.
	var must_warm_batches := 0
	## Total deduplicated out-of-frustum Deferred proxy variants handed off to background warmup.
	var deferred_total := 0
	## Number of Deferred proxy variants completed in background warmup so far.
	var deferred_completed := 0
	## Duration in milliseconds of the first Must-Warm batch.
	var first_batch_ms := 0.0
	## Duration in milliseconds spent loading or building the warmup plan.
	var plan_build_ms := 0.0
	## Total duration in milliseconds spent rendering entry Must-Warm batches.
	var must_warm_ms := 0.0
	## Total entry wall-clock duration in milliseconds from start through Must-Warm completion.
	var total_entry_ms := 0.0
	## True once [member Options.start_session] was invoked by [method coordinate_entry].
	var session_started := false
	## Entry batch index after which [member Options.start_session] was invoked (-1 if not started, 0 if started before batches).
	var session_started_after_batch := -1
	## Return value produced by [member Options.start_session], if any.
	var session_result: Variant = null
	## True when [member Options.prefetch] was launched during [method coordinate_entry].
	var prefetch_started := false
	## True when [member Options.prefetch] completed before entry finished.
	var prefetch_completed := false
	## Number of warmup stages or entry frame gaps that met or exceeded [member Options.stall_warning_ms].
	var stall_warning_count := 0
	## Longest single-stage or entry frame-gap duration in milliseconds that triggered a stall warning.
	var max_stall_ms := 0.0

	## Returns a detached copy of this summary.
	func copy() -> Summary:
		var out := Summary.new()
		out.backend = backend
		out.rendering_driver = rendering_driver
		out.rendering_method = rendering_method
		out.skipped_headless = skipped_headless
		out.cancelled = cancelled
		out.timed_out = timed_out
		out.plan_cache_hit = plan_cache_hit
		out.warm_cache_hit = warm_cache_hit
		out.first_frame_yielded = first_frame_yielded
		out.rd_mali_adaptive = rd_mali_adaptive
		out.gles3_async_prewarm = gles3_async_prewarm
		out.parallel_session_mode = parallel_session_mode
		out.must_warm_total = must_warm_total
		out.must_warm_completed = must_warm_completed
		out.must_warm_batches = must_warm_batches
		out.deferred_total = deferred_total
		out.deferred_completed = deferred_completed
		out.first_batch_ms = first_batch_ms
		out.plan_build_ms = plan_build_ms
		out.must_warm_ms = must_warm_ms
		out.total_entry_ms = total_entry_ms
		out.session_started = session_started
		out.session_started_after_batch = session_started_after_batch
		out.session_result = session_result
		out.prefetch_started = prefetch_started
		out.prefetch_completed = prefetch_completed
		out.stall_warning_count = stall_warning_count
		out.max_stall_ms = max_stall_ms
		return out

	## Returns a plain Dictionary view suitable for structured diagnostics.
	func to_dict() -> Dictionary:
		return {
			"backend": backend,
			"rendering_driver": rendering_driver,
			"rendering_method": rendering_method,
			"skipped_headless": skipped_headless,
			"cancelled": cancelled,
			"timed_out": timed_out,
			"plan_cache_hit": plan_cache_hit,
			"warm_cache_hit": warm_cache_hit,
			"first_frame_yielded": first_frame_yielded,
			"rd_mali_adaptive": rd_mali_adaptive,
			"gles3_async_prewarm": gles3_async_prewarm,
			"parallel_session_mode": parallel_session_mode,
			"must_warm_total": must_warm_total,
			"must_warm_completed": must_warm_completed,
			"must_warm_batches": must_warm_batches,
			"deferred_total": deferred_total,
			"deferred_completed": deferred_completed,
			"first_batch_ms": first_batch_ms,
			"plan_build_ms": plan_build_ms,
			"must_warm_ms": must_warm_ms,
			"total_entry_ms": total_entry_ms,
			"session_started": session_started,
			"session_started_after_batch": session_started_after_batch,
			"prefetch_started": prefetch_started,
			"prefetch_completed": prefetch_completed,
			"stall_warning_count": stall_warning_count,
			"max_stall_ms": max_stall_ms,
		}


## Internal prefetch completion gate for bounded awaiting.
class _PrefetchGate extends RefCounted:
	signal finished
	var done := false

	func complete() -> void:
		if done:
			return
		done = true
		finished.emit()


## Internal per-generation SubViewport rig so a cancelled run can never free a newer run's viewport.
class _ViewportRig extends RefCounted:
	var generation := 0
	var viewport: SubViewport = null
	var sun: DirectionalLight3D = null
	var omni: OmniLight3D = null

	func dispose() -> void:
		if is_instance_valid(viewport):
			viewport.queue_free()
		viewport = null
		sun = null
		omni = null


static var _pinned_materials: Dictionary = {}
static var _test_backend_override := ""
static var _test_video_adapter_override_active := false
static var _test_video_adapter_vendor_override := ""
static var _test_video_adapter_name_override := ""
static var _test_gles3_async_override_active := false
static var _test_gles3_async_supported := false
static var _test_pending_compilations_provider: Callable = Callable()

var _generation := 0
var _running := false
var _last_summary: Summary = Summary.new()
var _entry_rig: _ViewportRig = null
var _unit_mesh: ArrayMesh = null
var _skinned_mesh: ArrayMesh = null

var _bg_active := false
var _bg_generation := 0
var _bg_queue: Array = []
var _bg_rd_backend := false
var _bg_gles3_async := false
var _bg_shadows_enabled := false
var _bg_msaa_3d := 0
var _bg_pin_materials := true
var _bg_grace_left := 0.0
var _bg_cooldown := 0.0
var _bg_clean_frames := 0
var _bg_interval_s := 0.25
var _bg_min_clean_frames := 4
var _bg_max_delta_s := 0.05
var _bg_cold_ms := 120.0
var _bg_cold_cooldown_s := 1.2
var _bg_stall_warning_ms := DEFAULT_STALL_WARNING_MS
var _bg_step_in_flight := false
var _bg_draining := false
var _bg_unconfirmed_submitted := 0
var _bg_drain_started_us := 0
var _bg_drain_timeout_s := 30.0
var _bg_rig: _ViewportRig = null

## Internal deterministic driver hook for headless unit tests.
var _test_batch_driver: Callable = Callable()
## Internal test hook forcing first-frame yield to wait for a draw callback even when headless.
var _test_require_draw_signal := false
## Internal test hook notified with the draw completion callback when real-draw waiting starts.
var _test_on_draw_wait_registered: Callable = Callable()


## Returns true when running without a graphics display server.
static func is_headless() -> bool:
	if _test_backend_override == "headless":
		return true
	if _test_backend_override == "rd" or _test_backend_override == "gles3":
		return false
	return DisplayServer.get_name() == "headless"


## Returns true on RenderingDevice backends (Vulkan, Metal, D3D12) and false on
## GLES3, WebGL2 or headless runtimes.
static func is_rd_backend() -> bool:
	if _test_backend_override == "rd":
		return true
	if _test_backend_override == "gles3" or _test_backend_override == "headless":
		return false
	if DisplayServer.get_name() == "headless":
		return false
	var driver := RenderingServer.get_current_rendering_driver_name().to_lower()
	if driver == "vulkan" or driver == "metal" or driver == "d3d12":
		return true
	if driver.begins_with("opengl") or driver.begins_with("gles"):
		return false
	var method := RenderingServer.get_current_rendering_method().to_lower()
	return method == "mobile" or method == "forward_plus"


## Returns the detected rendering backend classification: [code]headless[/code],
## [code]rd[/code] or [code]gles3[/code].
static func detect_backend() -> String:
	if is_headless():
		return "headless"
	return "rd" if is_rd_backend() else "gles3"


## Returns the active video adapter vendor reported by [RenderingServer].
static func video_adapter_vendor() -> String:
	if _test_video_adapter_override_active:
		return _test_video_adapter_vendor_override
	return RenderingServer.get_video_adapter_vendor()


## Returns the active video adapter name reported by [RenderingServer].
static func video_adapter_name() -> String:
	if _test_video_adapter_override_active:
		return _test_video_adapter_name_override
	return RenderingServer.get_video_adapter_name()


static func _matches_arm_mali_adapter(vendor: String, adapter_name: String) -> bool:
	var name_lower := adapter_name.strip_edges().to_lower()
	if name_lower.contains("mali") or name_lower.contains("immortalis"):
		return true
	var vendor_lower := vendor.strip_edges().to_lower()
	if vendor_lower == "arm":
		return true
	for prefix: String in ["arm ", "arm,", "arm.", "arm_", "arm-"]:
		if vendor_lower.begins_with(prefix):
			return true
	return vendor_lower.contains("arm ltd") or vendor_lower.contains("arm holdings") or vendor_lower.contains("arm mali")


## Returns true on RenderingDevice backends when the active GPU is an ARM Mali
## (or Immortalis) adapter whose driver serializes shader pipeline compilation.
static func is_rd_mali_gpu() -> bool:
	if not is_rd_backend():
		return false
	return _matches_arm_mali_adapter(video_adapter_vendor(), video_adapter_name())


## Returns true on GLES3/WebGL2 backends when the active engine exposes
## non-blocking async shader prewarm (prewarm-only viewport and pending queue).
static func is_gles3_async_prewarm_supported() -> bool:
	if _test_gles3_async_override_active:
		return _test_gles3_async_supported and not is_rd_backend() and not is_headless()
	if is_headless() or is_rd_backend():
		return false
	return (
		RenderingServer.has_method(&"is_shader_async_prewarm_supported")
		and RenderingServer.has_method(&"viewport_set_shader_prewarm_only")
		and RenderingServer.has_method(&"get_pending_shader_compilations")
		and bool(RenderingServer.call(&"is_shader_async_prewarm_supported"))
	)


## Returns the number of pending engine shader compilations when supported, or 0 otherwise.
static func get_pending_shader_compilations() -> int:
	if _test_pending_compilations_provider.is_valid():
		return maxi(0, int(_test_pending_compilations_provider.call()))
	if RenderingServer.has_method(&"get_pending_shader_compilations"):
		return maxi(0, int(RenderingServer.call(&"get_pending_shader_compilations")))
	return 0


static func _set_test_gles3_async_prewarm(supported: bool, pending_provider: Callable = Callable()) -> void:
	_test_gles3_async_override_active = true
	_test_gles3_async_supported = supported
	_test_pending_compilations_provider = pending_provider


static func _set_test_video_adapter(vendor: String, adapter_name: String) -> void:
	_test_video_adapter_override_active = true
	_test_video_adapter_vendor_override = vendor
	_test_video_adapter_name_override = adapter_name


## Removes cached warmup plan files under [param cache_dir].
static func clear_plan_cache(cache_dir: String = DEFAULT_CACHE_DIR) -> void:
	_Plan.clear_cache_dir(cache_dir)


## Returns the number of lightweight texture-free material templates currently pinned in memory.
static func pinned_material_count() -> int:
	return _pinned_materials.size()


static func _reset_for_tests() -> void:
	_test_backend_override = ""
	_test_video_adapter_override_active = false
	_test_video_adapter_vendor_override = ""
	_test_video_adapter_name_override = ""
	_test_gles3_async_override_active = false
	_test_gles3_async_supported = false
	_test_pending_compilations_provider = Callable()
	_pinned_materials.clear()
	_Plan._reset_test_counters()


## Runs entry Must-Warm shader compilation for the configured scene and cameras,
## then hands off out-of-frustum Deferred variants to low-budget background warmup.
## Awaitable. Returns a detached [Summary].
func run(options: Options) -> Summary:
	return await _execute(options, false)


## Coordinates stateless read-only prefetch, adaptive Must-Warm shader compilation,
## anti-409 multiplayer session startup and background Deferred warmup.
## On RenderingDevice backends, invokes [member Options.start_session] after the
## first heavy uber-shader batch and yields process frames between remaining
## concurrent batches. On GLES3 and WebGL2 backends, completes Must-Warm first
## before invoking [member Options.start_session]. Awaitable. Returns a detached [Summary].
func coordinate_entry(options: Options) -> Summary:
	return await _execute(options, true)


## Cancels any active entry warmup or background deferred warmup, retires temporary
## warmup viewports and fences pending callbacks from starting a session late.
func cancel() -> void:
	_generation += 1
	_running = false
	_stop_background()
	_cleanup_entry_viewport()


## Returns true while entry Must-Warm warmup is running.
func is_running() -> bool:
	return _running


## Returns true while out-of-frustum Deferred warmup is running in the background.
func is_background_running() -> bool:
	return _bg_active


## Returns a detached copy of the most recent [Summary].
func summary() -> Summary:
	return _last_summary.copy()


func _exit_tree() -> void:
	cancel()


func _is_current(attempt_gen: int) -> bool:
	return is_inside_tree() and not is_queued_for_deletion() and attempt_gen == _generation


func _report_stall_if_needed(
		attempt_gen: int,
		summary_obj: Summary,
		stage: StringName,
		elapsed_ms: float,
		threshold_ms: float,
		detail: String = "",
) -> void:
	if summary_obj == null or attempt_gen != _generation:
		return
	if not is_finite(threshold_ms) or threshold_ms <= 0.0:
		return
	if not is_finite(elapsed_ms) or elapsed_ms < threshold_ms:
		return
	summary_obj.stall_warning_count += 1
	summary_obj.max_stall_ms = maxf(summary_obj.max_stall_ms, elapsed_ms)
	var suffix := (", " + detail) if not detail.is_empty() else ""
	push_warning("GameWaveShaderWarmup: main-thread stall of %.1f ms during '%s' (threshold %.1f ms, backend=%s%s)" % [
		elapsed_ms,
		str(stage),
		threshold_ms,
		summary_obj.backend,
		suffix,
	])
	stall_detected.emit(stage, elapsed_ms, threshold_ms)


func _await_process_frame_checked(
		attempt_gen: int,
		summary_obj: Summary,
		threshold_ms: float,
		stage: StringName,
) -> bool:
	var tree := get_tree()
	if tree == null or not _is_current(attempt_gen):
		return false
	var began_us := Time.get_ticks_usec()
	await tree.process_frame
	if not _is_current(attempt_gen):
		return false
	var frame_ms := float(maxi(0, Time.get_ticks_usec() - began_us)) / 1000.0
	_report_stall_if_needed(attempt_gen, summary_obj, stage, frame_ms, threshold_ms)
	return _is_current(attempt_gen)


func _await_frame_draw(
		attempt_gen: int,
		timeout_seconds: float,
		require_draw_signal: bool,
		summary_obj: Summary = null,
		stall_threshold_ms: float = 0.0,
		stall_stage: StringName = &"",
) -> Dictionary:
	var tree := get_tree()
	if tree == null or not _is_current(attempt_gen):
		return {"status": "cancelled", "drawn_us": 0}
	if not require_draw_signal:
		var frame_began_us := Time.get_ticks_usec()
		await tree.process_frame
		var now_us := Time.get_ticks_usec()
		if _is_current(attempt_gen) and not stall_stage.is_empty():
			_report_stall_if_needed(attempt_gen, summary_obj, stall_stage, float(maxi(0, now_us - frame_began_us)) / 1000.0, stall_threshold_ms)
		return {
			"status": "drawn" if _is_current(attempt_gen) else "cancelled",
			"drawn_us": now_us,
		}

	var draw_state := {"drawn": false, "drawn_us": 0}
	var on_draw := func() -> void:
		draw_state["drawn"] = true
		draw_state["drawn_us"] = Time.get_ticks_usec()
	var use_real_signal := not _test_require_draw_signal
	if use_real_signal:
		RenderingServer.frame_post_draw.connect(on_draw, CONNECT_ONE_SHOT)
	elif _test_on_draw_wait_registered.is_valid():
		_test_on_draw_wait_registered.call(on_draw)

	var deadline_us := Time.get_ticks_usec() + int(maxf(0.0, timeout_seconds) * 1_000_000.0)
	while not bool(draw_state["drawn"]) and _is_current(attempt_gen) and Time.get_ticks_usec() < deadline_us:
		tree = get_tree()
		if tree == null:
			break
		var step_began_us := Time.get_ticks_usec()
		await tree.process_frame
		if _is_current(attempt_gen) and not stall_stage.is_empty():
			var step_ms := float(maxi(0, Time.get_ticks_usec() - step_began_us)) / 1000.0
			_report_stall_if_needed(attempt_gen, summary_obj, stall_stage, step_ms, stall_threshold_ms)

	if use_real_signal and RenderingServer.frame_post_draw.is_connected(on_draw):
		RenderingServer.frame_post_draw.disconnect(on_draw)
	if not _is_current(attempt_gen):
		return {"status": "cancelled", "drawn_us": 0}
	return {
		"status": "drawn" if bool(draw_state["drawn"]) else "timed_out",
		"drawn_us": int(draw_state["drawn_us"]),
	}


func _yield_first_frame(
		attempt_gen: int,
		use_real_viewport: bool,
		timeout_seconds: float,
		summary_obj: Summary,
		stall_threshold_ms: float,
) -> String:
	var wait_for_draw := (use_real_viewport and DisplayServer.get_name() != "headless") or _test_require_draw_signal
	var result := await _await_frame_draw(attempt_gen, timeout_seconds, wait_for_draw, summary_obj, stall_threshold_ms, &"first_frame_yield")
	return str(result["status"])


func _execute(options: Options, coordinate_session: bool) -> Summary:
	cancel()
	var attempt_gen := _generation
	var summary_obj := Summary.new()
	summary_obj.backend = detect_backend()
	summary_obj.rendering_driver = RenderingServer.get_current_rendering_driver_name()
	summary_obj.rendering_method = RenderingServer.get_current_rendering_method()
	_last_summary = summary_obj

	if options == null or not is_inside_tree():
		summary_obj.cancelled = true
		_last_summary = summary_obj
		completed.emit(summary_obj.copy())
		return summary_obj.copy()

	var entry_started_us := Time.get_ticks_usec()
	_running = true

	var prefetch_gate: _PrefetchGate = null
	if coordinate_session and options.prefetch.is_valid():
		summary_obj.prefetch_started = true
		prefetch_gate = _PrefetchGate.new()
		_launch_prefetch(attempt_gen, options.prefetch, prefetch_gate, summary_obj)

	if summary_obj.backend == "headless":
		summary_obj.skipped_headless = true
		if coordinate_session and options.start_session.is_valid():
			summary_obj.parallel_session_mode = "headless_immediate"
			await _await_prefetch_if_needed(attempt_gen, options, prefetch_gate, summary_obj)
			await _await_min_session_delay(attempt_gen, entry_started_us, options.min_session_start_delay_ms, summary_obj, options.stall_warning_ms)
			if not _is_current(attempt_gen):
				return _finish_cancelled(attempt_gen, summary_obj, entry_started_us, null)
			_trigger_session_start(attempt_gen, options.start_session, summary_obj, 0, options.stall_warning_ms)
			if not _is_current(attempt_gen):
				return _finish_cancelled(attempt_gen, summary_obj, entry_started_us, null)
		summary_obj.total_entry_ms = float(Time.get_ticks_usec() - entry_started_us) / 1000.0
		_running = false
		_last_summary = summary_obj
		must_warm_completed.emit(summary_obj.copy())
		if _is_current(attempt_gen):
			completed.emit(summary_obj.copy())
		return summary_obj.copy()

	var rd_backend := summary_obj.backend == "rd"
	var rd_mali := rd_backend and is_rd_mali_gpu()
	var gles3_async := (not rd_backend) and options.allow_gles3_async_prewarm and is_gles3_async_prewarm_supported()
	summary_obj.rd_mali_adaptive = rd_mali
	summary_obj.gles3_async_prewarm = gles3_async
	var roots := _collect_roots(options)
	var cameras := _collect_cameras(options)
	var msaa_3d := _detect_msaa_3d()

	var is_current_cb := func() -> bool: return _is_current(attempt_gen)
	var plan: _Plan.Plan = await _Plan.build_plan(
			self,
			roots,
			cameras,
			options.extra_materials,
			options.extra_shaders,
			options.extra_scenes,
			summary_obj.backend,
			summary_obj.rendering_method,
			options.shadows_enabled,
			options.include_omni_on_gles3,
			msaa_3d,
			options.version_key,
			options.cache_key,
			options.quality_tier,
			options.enable_plan_cache,
			options.cache_dir,
			is_current_cb,
	)
	if not _is_current(attempt_gen) or plan == null:
		return _finish_cancelled(attempt_gen, summary_obj, entry_started_us, null)

	var shadows_enabled := plan.shadows_enabled
	summary_obj.plan_cache_hit = plan.cache_hit
	summary_obj.plan_build_ms = plan.plan_build_ms
	summary_obj.must_warm_total = plan.must_warm.size()
	summary_obj.deferred_total = plan.deferred.size()
	_report_stall_if_needed(attempt_gen, summary_obj, &"plan_build", plan.max_slice_ms, options.stall_warning_ms, "cache_hit=%s" % str(plan.cache_hit))
	if not _is_current(attempt_gen):
		return _finish_cancelled(attempt_gen, summary_obj, entry_started_us, null)

	var deferred_handoff: Array = plan.deferred.duplicate()
	var can_parallel_after_first := coordinate_session and options.start_session.is_valid() and (rd_backend or gles3_async or options.allow_parallel_on_gles3)
	var must_started_us := Time.get_ticks_usec()
	var run_rig: _ViewportRig = null
	var skip_must_warm_batches := false

	if plan.must_warm.is_empty():
		if coordinate_session and options.start_session.is_valid():
			summary_obj.parallel_session_mode = "rd_immediate_empty" if rd_backend else ("gles3_async_prewarm" if gles3_async else "gles3_serial")
			await _await_prefetch_if_needed(attempt_gen, options, prefetch_gate, summary_obj)
			await _await_min_session_delay(attempt_gen, entry_started_us, options.min_session_start_delay_ms, summary_obj, options.stall_warning_ms)
			if not _is_current(attempt_gen):
				return _finish_cancelled(attempt_gen, summary_obj, entry_started_us, run_rig)
			_trigger_session_start(attempt_gen, options.start_session, summary_obj, 0, options.stall_warning_ms)
			if not _is_current(attempt_gen):
				return _finish_cancelled(attempt_gen, summary_obj, entry_started_us, run_rig)
		if gles3_async:
			var empty_failsafe_ms := maxf(0.01, options.entry_failsafe_seconds) * 1000.0
			while get_pending_shader_compilations() > 0:
				if not _is_current(attempt_gen):
					return _finish_cancelled(attempt_gen, summary_obj, entry_started_us, run_rig)
				if float(Time.get_ticks_usec() - entry_started_us) / 1000.0 >= empty_failsafe_ms:
					summary_obj.timed_out = true
					break
				if not await _await_process_frame_checked(attempt_gen, summary_obj, options.stall_warning_ms, &"entry_frame_gap"):
					return _finish_cancelled(attempt_gen, summary_obj, entry_started_us, run_rig)
	else:
		var use_real_viewport := not _test_batch_driver.is_valid()
		if options.yield_first_frame:
			var yield_timeout_s := minf(maxf(0.01, options.first_frame_yield_timeout_seconds), maxf(0.01, options.entry_failsafe_seconds))
			var yield_status := await _yield_first_frame(attempt_gen, use_real_viewport, yield_timeout_s, summary_obj, options.stall_warning_ms)
			if yield_status == "cancelled" or not _is_current(attempt_gen):
				return _finish_cancelled(attempt_gen, summary_obj, entry_started_us, run_rig)
			if yield_status == "timed_out":
				summary_obj.timed_out = true
				var remaining_all: Array = plan.must_warm.duplicate()
				remaining_all.append_array(deferred_handoff)
				deferred_handoff = remaining_all
				summary_obj.deferred_total = deferred_handoff.size()
				skip_must_warm_batches = true
			else:
				summary_obj.first_frame_yielded = true
		must_started_us = Time.get_ticks_usec()
		if not skip_must_warm_batches:
			if use_real_viewport:
				run_rig = _setup_entry_viewport(attempt_gen, shadows_enabled, msaa_3d, gles3_async)
			var rd_base_batch := clampi(options.rd_batch_size, 1, 64)
			var mali_cold_batch := mini(rd_base_batch, clampi(options.rd_mali_cold_batch_size, 1, 64))
			var serial_base_batch := clampi(options.gles3_batch_size, 1, 64)
			var gles3_base_batch := clampi(options.gles3_async_batch_size, 1, 64) if gles3_async else serial_base_batch
			var base_batch := mali_cold_batch if rd_mali else (rd_base_batch if rd_backend else gles3_base_batch)
			var warm_batch := clampi(options.warm_batch_size, 1, 64)
			var async_max_pending := maxi(1, options.gles3_async_max_pending)
			var current_batch_size := base_batch
			var cursor := 0
			var batch_index := 0
			var failsafe_ms := maxf(0.01, options.entry_failsafe_seconds) * 1000.0
			var concurrent_yields := maxi(MIN_CONCURRENT_YIELD_FRAMES, options.concurrent_yield_frames)

			while cursor < plan.must_warm.size():
				if not _is_current(attempt_gen):
					return _finish_cancelled(attempt_gen, summary_obj, entry_started_us, run_rig)
				var elapsed_entry_ms := float(Time.get_ticks_usec() - entry_started_us) / 1000.0
				if batch_index > 0 and elapsed_entry_ms >= failsafe_ms:
					summary_obj.timed_out = true
					var remaining: Array = []
					for rem_i: int in range(cursor, plan.must_warm.size()):
						remaining.append(plan.must_warm[rem_i])
					remaining.append_array(deferred_handoff)
					deferred_handoff = remaining
					summary_obj.deferred_total = deferred_handoff.size()
					break

				if gles3_async and not is_gles3_async_prewarm_supported():
					gles3_async = false
					summary_obj.gles3_async_prewarm = false
					can_parallel_after_first = coordinate_session and options.start_session.is_valid() and options.allow_parallel_on_gles3
					base_batch = serial_base_batch
					current_batch_size = serial_base_batch
					_set_rig_prewarm_only(run_rig, false)

				if gles3_async and batch_index > 0 and get_pending_shader_compilations() > async_max_pending:
					if not await _await_process_frame_checked(attempt_gen, summary_obj, options.stall_warning_ms, &"entry_frame_gap"):
						return _finish_cancelled(attempt_gen, summary_obj, entry_started_us, run_rig)
					continue

				var batch_specs := _take_batch(plan.must_warm, cursor, current_batch_size, rd_backend)
				cursor += batch_specs.size()
				batch_index += 1
				var is_concurrent := summary_obj.session_started
				var remaining_budget_s := maxf(0.01, (failsafe_ms - elapsed_entry_ms) / 1000.0)
				var batch_result := await _render_entry_batch(attempt_gen, run_rig, batch_specs, batch_index, rd_backend, options.pin_materials, is_concurrent, remaining_budget_s)
				if not _is_current(attempt_gen):
					return _finish_cancelled(attempt_gen, summary_obj, entry_started_us, run_rig)
				if bool(batch_result.get("timed_out", false)):
					summary_obj.timed_out = true
					var timed_out_remaining: Array = batch_specs.duplicate()
					for rem_i: int in range(cursor, plan.must_warm.size()):
						timed_out_remaining.append(plan.must_warm[rem_i])
					timed_out_remaining.append_array(deferred_handoff)
					deferred_handoff = timed_out_remaining
					summary_obj.deferred_total = deferred_handoff.size()
					break

				if gles3_async and not is_gles3_async_prewarm_supported():
					gles3_async = false
					summary_obj.gles3_async_prewarm = false
					can_parallel_after_first = coordinate_session and options.start_session.is_valid() and options.allow_parallel_on_gles3
					base_batch = serial_base_batch
					current_batch_size = serial_base_batch
					_set_rig_prewarm_only(run_rig, false)
					if not summary_obj.session_started:
						# Worker startup failed on the first prewarm-only batch: rewind and compile serially before start_session.
						cursor -= batch_specs.size()
						batch_index -= 1
						continue

				var batch_ms: float = float(batch_result["elapsed_ms"])
				var rendered_count: int = int(batch_result["rendered"])
				if batch_index == 1:
					summary_obj.first_batch_ms = batch_ms
				summary_obj.must_warm_batches = batch_index
				summary_obj.must_warm_completed += rendered_count
				_report_stall_if_needed(attempt_gen, summary_obj, &"entry_batch", batch_ms, options.stall_warning_ms, "batch=%d, proxies=%d, concurrent=%s" % [batch_index, rendered_count, str(is_concurrent)])
				if not _is_current(attempt_gen):
					return _finish_cancelled(attempt_gen, summary_obj, entry_started_us, run_rig)
				progress_changed.emit(summary_obj.must_warm_completed, summary_obj.must_warm_total)
				if not _is_current(attempt_gen):
					return _finish_cancelled(attempt_gen, summary_obj, entry_started_us, run_rig)

				# Adaptive batch sizing: evaluate concurrent budget cap independently so a
				# warm-cache hit can never exceed a stricter caller concurrent_batch_budget_ms.
				if gles3_async:
					current_batch_size = base_batch
				else:
					var concurrent_over_budget := rd_backend and is_concurrent and batch_ms > options.concurrent_batch_budget_ms
					var concurrent_cap := mini(current_batch_size, maxi(2, current_batch_size / 2)) if concurrent_over_budget else current_batch_size
					if batch_ms < options.warm_hit_threshold_ms and not concurrent_over_budget and (rd_backend or not is_concurrent):
						summary_obj.warm_cache_hit = true
						current_batch_size = maxi(current_batch_size, warm_batch)
					else:
						var next_batch := current_batch_size
						if not rd_backend and is_concurrent:
							next_batch = mini(next_batch, serial_base_batch)
						elif not rd_backend and batch_ms >= options.warm_slow_backoff_ms:
							next_batch = mini(next_batch, base_batch)
						elif rd_mali and current_batch_size > base_batch and batch_ms >= options.warm_slow_backoff_ms:
							next_batch = mini(next_batch, base_batch)
						if concurrent_over_budget:
							next_batch = mini(next_batch, concurrent_cap)
						current_batch_size = next_batch

				if can_parallel_after_first and not summary_obj.session_started and batch_index == 1:
					summary_obj.parallel_session_mode = "rd_after_first_batch" if rd_backend else ("gles3_async_prewarm" if gles3_async else "gles3_parallel_after_first_batch")
					await _await_prefetch_if_needed(attempt_gen, options, prefetch_gate, summary_obj)
					await _await_min_session_delay(attempt_gen, entry_started_us, options.min_session_start_delay_ms, summary_obj, options.stall_warning_ms)
					if not _is_current(attempt_gen):
						return _finish_cancelled(attempt_gen, summary_obj, entry_started_us, run_rig)
					_trigger_session_start(attempt_gen, options.start_session, summary_obj, batch_index, options.stall_warning_ms)
					if not _is_current(attempt_gen):
						return _finish_cancelled(attempt_gen, summary_obj, entry_started_us, run_rig)

				if cursor < plan.must_warm.size():
					var yields := 1 if gles3_async else (concurrent_yields if summary_obj.session_started else 1)
					for _y: int in range(yields):
						if not await _await_process_frame_checked(attempt_gen, summary_obj, options.stall_warning_ms, &"entry_frame_gap"):
							break
					if not _is_current(attempt_gen):
						return _finish_cancelled(attempt_gen, summary_obj, entry_started_us, run_rig)

			if gles3_async and not summary_obj.timed_out:
				while get_pending_shader_compilations() > 0:
					if not _is_current(attempt_gen):
						return _finish_cancelled(attempt_gen, summary_obj, entry_started_us, run_rig)
					if float(Time.get_ticks_usec() - entry_started_us) / 1000.0 >= failsafe_ms:
						summary_obj.timed_out = true
						break
					if not await _await_process_frame_checked(attempt_gen, summary_obj, options.stall_warning_ms, &"entry_frame_gap"):
						return _finish_cancelled(attempt_gen, summary_obj, entry_started_us, run_rig)

			_dispose_entry_rig(run_rig)
			run_rig = null

	summary_obj.must_warm_ms = float(Time.get_ticks_usec() - must_started_us) / 1000.0

	if coordinate_session and options.start_session.is_valid() and not summary_obj.session_started:
		if rd_backend and summary_obj.timed_out:
			summary_obj.parallel_session_mode = "rd_first_frame_timeout" if skip_must_warm_batches else "rd_entry_timeout"
		else:
			summary_obj.parallel_session_mode = "gles3_serial"
		await _await_prefetch_if_needed(attempt_gen, options, prefetch_gate, summary_obj)
		await _await_min_session_delay(attempt_gen, entry_started_us, options.min_session_start_delay_ms, summary_obj, options.stall_warning_ms)
		if not _is_current(attempt_gen):
			return _finish_cancelled(attempt_gen, summary_obj, entry_started_us, run_rig)
		_trigger_session_start(attempt_gen, options.start_session, summary_obj, summary_obj.must_warm_batches, options.stall_warning_ms)
		if not _is_current(attempt_gen):
			return _finish_cancelled(attempt_gen, summary_obj, entry_started_us, run_rig)

	summary_obj.total_entry_ms = float(Time.get_ticks_usec() - entry_started_us) / 1000.0
	_running = false
	_last_summary = summary_obj

	if options.enable_background_deferred and not deferred_handoff.is_empty():
		var bg_async := gles3_async and is_gles3_async_prewarm_supported()
		_start_background_deferred(attempt_gen, deferred_handoff, rd_backend, bg_async, shadows_enabled, msaa_3d, options)

	must_warm_completed.emit(summary_obj.copy())
	if _is_current(attempt_gen):
		completed.emit(summary_obj.copy())
	return summary_obj.copy()


func _finish_cancelled(attempt_gen: int, summary_obj: Summary, entry_started_us: int, run_rig: _ViewportRig) -> Summary:
	summary_obj.cancelled = true
	summary_obj.total_entry_ms = float(Time.get_ticks_usec() - entry_started_us) / 1000.0
	_dispose_entry_rig(run_rig)
	# Never overwrite shared state belonging to a newer generation started via restart.
	if attempt_gen == _generation:
		_running = false
		_cleanup_entry_viewport()
		_last_summary = summary_obj
	elif _last_summary == summary_obj:
		_running = false
	if _last_summary == summary_obj:
		completed.emit(summary_obj.copy())
	return summary_obj.copy()


func _launch_prefetch(attempt_gen: int, callback: Callable, gate: _PrefetchGate, summary_obj: Summary) -> void:
	await callback.call()
	if attempt_gen == _generation:
		summary_obj.prefetch_completed = true
	gate.complete()


func _await_prefetch_if_needed(attempt_gen: int, options: Options, gate: _PrefetchGate, summary_obj: Summary) -> void:
	if gate == null or gate.done or not options.await_prefetch_before_session:
		return
	var timeout_s := maxf(0.0, options.prefetch_timeout_seconds)
	if timeout_s <= 0.0:
		return
	var deadline_us := Time.get_ticks_usec() + int(timeout_s * 1_000_000.0)
	while not gate.done and _is_current(attempt_gen) and Time.get_ticks_usec() < deadline_us:
		if not await _await_process_frame_checked(attempt_gen, summary_obj, options.stall_warning_ms, &"entry_frame_gap"):
			break


func _await_min_session_delay(attempt_gen: int, entry_started_us: int, min_delay_ms: int, summary_obj: Summary, stall_threshold_ms: float) -> void:
	if min_delay_ms <= 0:
		return
	var target_us := entry_started_us + min_delay_ms * 1000
	while _is_current(attempt_gen) and Time.get_ticks_usec() < target_us:
		if not await _await_process_frame_checked(attempt_gen, summary_obj, stall_threshold_ms, &"entry_frame_gap"):
			break


func _trigger_session_start(attempt_gen: int, start_session: Callable, summary_obj: Summary, after_batch: int, stall_threshold_ms: float) -> void:
	if summary_obj.session_started or not start_session.is_valid():
		return
	var began_us := Time.get_ticks_usec()
	var result: Variant = start_session.call()
	var elapsed_ms := float(maxi(0, Time.get_ticks_usec() - began_us)) / 1000.0
	summary_obj.session_started = true
	summary_obj.session_started_after_batch = after_batch
	summary_obj.session_result = result
	_report_stall_if_needed(attempt_gen, summary_obj, &"start_session", elapsed_ms, stall_threshold_ms, "after_batch=%d" % after_batch)
	if not _is_current(attempt_gen):
		return
	session_start_triggered.emit(result)


func _collect_roots(options: Options) -> Array[Node]:
	var roots: Array[Node] = []
	var seen: Dictionary = {}
	if is_instance_valid(options.scene_root):
		seen[options.scene_root.get_instance_id()] = true
		roots.append(options.scene_root)
	for root: Node in options.scene_roots:
		if is_instance_valid(root):
			var rid := root.get_instance_id()
			if not seen.has(rid):
				seen[rid] = true
				roots.append(root)
	return roots


func _collect_cameras(options: Options) -> Array[Camera3D]:
	var cams: Array[Camera3D] = []
	for cam: Camera3D in options.cameras:
		if is_instance_valid(cam):
			cams.append(cam)
	if cams.is_empty():
		var vp := get_viewport()
		if vp != null:
			var active_cam := vp.get_camera_3d()
			if is_instance_valid(active_cam):
				cams.append(active_cam)
	return cams


func _detect_msaa_3d() -> int:
	var vp := get_viewport()
	if vp != null:
		return int(vp.msaa_3d)
	return int(Viewport.MSAA_DISABLED)


static func _take_batch(items: Array, start_idx: int, max_count: int, rd_backend: bool) -> Array:
	var batch: Array = []
	if start_idx >= items.size():
		return batch
	var first: _Plan.ProxySpec = items[start_idx]
	var want_omni := first.with_omni
	var end_idx := mini(items.size(), start_idx + maxi(1, max_count))
	for i: int in range(start_idx, end_idx):
		var spec: _Plan.ProxySpec = items[i]
		if not rd_backend and spec.with_omni != want_omni:
			break
		batch.append(spec)
	return batch


static func _grid_offset(index: int, total: int) -> Vector3:
	if total <= 1:
		return Vector3.ZERO
	var cols := mini(total, _GRID_COLS)
	var rows := (total + cols - 1) / cols
	var col := index % cols
	var row := index / cols
	var ox := (float(col) - float(cols - 1) * 0.5) * _GRID_SPACING
	var oy := (float(rows - 1) * 0.5 - float(row)) * _GRID_SPACING
	return Vector3(ox, oy, 0.0)


func _ensure_unit_meshes() -> void:
	if _unit_mesh == null:
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([
			Vector3(-0.3, -0.3, 0.0),
			Vector3(0.3, -0.3, 0.0),
			Vector3(0.3, 0.3, 0.0),
			Vector3(-0.3, -0.3, 0.0),
			Vector3(0.3, 0.3, 0.0),
			Vector3(-0.3, 0.3, 0.0),
		])
		arrays[Mesh.ARRAY_NORMAL] = PackedVector3Array([
			Vector3.BACK, Vector3.BACK, Vector3.BACK,
			Vector3.BACK, Vector3.BACK, Vector3.BACK,
		])
		arrays[Mesh.ARRAY_TANGENT] = PackedFloat32Array([
			1.0, 0.0, 0.0, 1.0,
			1.0, 0.0, 0.0, 1.0,
			1.0, 0.0, 0.0, 1.0,
			1.0, 0.0, 0.0, 1.0,
			1.0, 0.0, 0.0, 1.0,
			1.0, 0.0, 0.0, 1.0,
		])
		arrays[Mesh.ARRAY_COLOR] = PackedColorArray([
			Color.WHITE, Color.WHITE, Color.WHITE,
			Color.WHITE, Color.WHITE, Color.WHITE,
		])
		arrays[Mesh.ARRAY_TEX_UV] = PackedVector2Array([
			Vector2(0.0, 0.0), Vector2(1.0, 0.0), Vector2(1.0, 1.0),
			Vector2(0.0, 0.0), Vector2(1.0, 1.0), Vector2(0.0, 1.0),
		])
		arrays[Mesh.ARRAY_TEX_UV2] = PackedVector2Array([
			Vector2(0.0, 0.0), Vector2(1.0, 0.0), Vector2(1.0, 1.0),
			Vector2(0.0, 0.0), Vector2(1.0, 1.0), Vector2(0.0, 1.0),
		])
		_unit_mesh = ArrayMesh.new()
		_unit_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)

	if _skinned_mesh == null:
		var sarrays := []
		sarrays.resize(Mesh.ARRAY_MAX)
		sarrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([
			Vector3(-0.3, -0.3, 0.0),
			Vector3(0.3, -0.3, 0.0),
			Vector3(0.3, 0.3, 0.0),
		])
		sarrays[Mesh.ARRAY_NORMAL] = PackedVector3Array([Vector3.BACK, Vector3.BACK, Vector3.BACK])
		sarrays[Mesh.ARRAY_TANGENT] = PackedFloat32Array([
			1.0, 0.0, 0.0, 1.0,
			1.0, 0.0, 0.0, 1.0,
			1.0, 0.0, 0.0, 1.0,
		])
		sarrays[Mesh.ARRAY_TEX_UV] = PackedVector2Array([Vector2(0.0, 0.0), Vector2(1.0, 0.0), Vector2(1.0, 1.0)])
		sarrays[Mesh.ARRAY_BONES] = PackedInt32Array([0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0])
		sarrays[Mesh.ARRAY_WEIGHTS] = PackedFloat32Array([1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0])
		_skinned_mesh = ArrayMesh.new()
		_skinned_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, sarrays)


func _create_warmup_viewport(attempt_gen: int, vp_name: String, vp_size: Vector2i, shadows_enabled: bool, msaa_3d: int, prewarm_only: bool = false) -> _ViewportRig:
	var vp := SubViewport.new()
	vp.name = vp_name
	vp.gui_disable_input = true
	vp.size = vp_size
	vp.world_3d = World3D.new()
	vp.msaa_3d = msaa_3d as Viewport.MSAA
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(vp)
	if prewarm_only and RenderingServer.has_method(&"viewport_set_shader_prewarm_only"):
		RenderingServer.call(&"viewport_set_shader_prewarm_only", vp.get_viewport_rid(), true)

	var host_vp := get_viewport()
	if host_vp != null and host_vp.world_3d != null and host_vp.world_3d.environment != null:
		var env := WorldEnvironment.new()
		env.environment = host_vp.world_3d.environment
		vp.add_child(env)

	var sun := DirectionalLight3D.new()
	sun.set_meta("_gw_warmup_internal", true)
	sun.rotation_degrees = Vector3(-38.0, -35.0, 0.0)
	sun.shadow_enabled = shadows_enabled
	sun.directional_shadow_max_distance = 30.0
	vp.add_child(sun)

	var omni := OmniLight3D.new()
	omni.set_meta("_gw_warmup_internal", true)
	omni.position = Vector3(0.0, 0.0, 3.0)
	omni.omni_range = 20.0
	omni.visible = false
	vp.add_child(omni)

	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = 10.0
	cam.near = 0.05
	cam.far = 30.0
	vp.add_child(cam)
	cam.position = Vector3(0.0, 0.0, 8.0)
	cam.look_at(Vector3.ZERO, Vector3.UP)
	cam.current = true
	var rig := _ViewportRig.new()
	rig.generation = attempt_gen
	rig.viewport = vp
	rig.sun = sun
	rig.omni = omni
	return rig


func _set_rig_prewarm_only(rig: _ViewportRig, enabled: bool) -> void:
	if rig != null and is_instance_valid(rig.viewport) and RenderingServer.has_method(&"viewport_set_shader_prewarm_only"):
		RenderingServer.call(&"viewport_set_shader_prewarm_only", rig.viewport.get_viewport_rid(), enabled)


func _setup_entry_viewport(attempt_gen: int, shadows_enabled: bool, msaa_3d: int, prewarm_only: bool = false) -> _ViewportRig:
	_cleanup_entry_viewport()
	var rig := _create_warmup_viewport(attempt_gen, "ShaderWarmupViewport", Vector2i(256, 256), shadows_enabled, msaa_3d, prewarm_only)
	_entry_rig = rig
	return rig


func _dispose_entry_rig(rig: _ViewportRig) -> void:
	if rig == null:
		return
	if _entry_rig == rig:
		_entry_rig = null
	rig.dispose()


func _cleanup_entry_viewport() -> void:
	if _entry_rig != null:
		_entry_rig.dispose()
		_entry_rig = null


func _pin_proxy_material(spec: _Plan.ProxySpec, mat: Material) -> void:
	if mat == null or spec == null:
		return
	if _pinned_materials.has(spec.key) or _pinned_materials.size() >= MAX_PINNED_MATERIALS:
		return
	_pinned_materials[spec.key] = mat


func _spawn_proxy_node(spec: _Plan.ProxySpec, mat: Material, offset: Vector3) -> Node3D:
	_ensure_unit_meshes()
	if spec.instanced:
		var mmi := MultiMeshInstance3D.new()
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = spec.use_colors
		mm.use_custom_data = spec.use_custom_data
		mm.mesh = _unit_mesh
		mm.instance_count = 1
		mm.set_instance_transform(0, Transform3D.IDENTITY)
		if mm.use_colors:
			mm.set_instance_color(0, Color.WHITE)
		if mm.use_custom_data:
			mm.set_instance_custom_data(0, Color.WHITE)
		mmi.multimesh = mm
		mmi.material_override = mat
		mmi.cast_shadow = spec.cast_shadow as GeometryInstance3D.ShadowCastingSetting
		mmi.position = offset
		return mmi

	if spec.skinned:
		var skel := Skeleton3D.new()
		skel.add_bone("root")
		skel.position = offset
		var smi := MeshInstance3D.new()
		smi.mesh = _skinned_mesh
		smi.material_override = mat
		smi.cast_shadow = spec.cast_shadow as GeometryInstance3D.ShadowCastingSetting
		skel.add_child(smi)
		smi.skeleton = NodePath("..")
		return skel

	var mi := MeshInstance3D.new()
	mi.mesh = _unit_mesh
	mi.material_override = mat
	mi.cast_shadow = spec.cast_shadow as GeometryInstance3D.ShadowCastingSetting
	mi.position = offset
	return mi


func _render_entry_batch(
		attempt_gen: int,
		rig: _ViewportRig,
		batch_specs: Array,
		batch_index: int,
		rd_backend: bool,
		pin_materials: bool,
		is_concurrent: bool,
		draw_timeout_seconds: float = 45.0,
) -> Dictionary:
	if _test_batch_driver.is_valid():
		var valid_specs: Array = []
		for spec_v: Variant in batch_specs:
			var spec := spec_v as _Plan.ProxySpec
			var mat := _Plan.materialize_proxy_material(spec, rd_backend)
			if mat == null:
				continue
			if pin_materials:
				_pin_proxy_material(spec, mat)
			valid_specs.append(spec)
		if valid_specs.is_empty():
			return {"elapsed_ms": 0.0, "rendered": 0, "timed_out": false}
		var simulated_ms: float = float(await _test_batch_driver.call(valid_specs, batch_index, is_concurrent))
		return {"elapsed_ms": maxf(0.0, simulated_ms), "rendered": valid_specs.size(), "timed_out": false}

	if rig == null or not is_instance_valid(rig.viewport):
		return {"elapsed_ms": 0.0, "rendered": 0, "timed_out": false}
	var spawned: Array[Node3D] = []
	var want_omni := false
	for idx: int in range(batch_specs.size()):
		var spec := batch_specs[idx] as _Plan.ProxySpec
		var mat := _Plan.materialize_proxy_material(spec, rd_backend)
		if mat == null:
			continue
		if pin_materials:
			_pin_proxy_material(spec, mat)
		if spec.with_omni:
			want_omni = true
		var node := _spawn_proxy_node(spec, mat, _grid_offset(idx, batch_specs.size()))
		rig.viewport.add_child(node)
		spawned.append(node)

	if is_instance_valid(rig.omni):
		rig.omni.visible = want_omni and not rd_backend
	var began_us := Time.get_ticks_usec()
	var draw_status := "drawn"
	var drawn_us := began_us
	if not spawned.is_empty():
		rig.viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
		var wait_draw := DisplayServer.get_name() != "headless" or _test_require_draw_signal
		var draw_res := await _await_frame_draw(attempt_gen, draw_timeout_seconds, wait_draw)
		draw_status = str(draw_res["status"])
		drawn_us = int(draw_res["drawn_us"]) if int(draw_res["drawn_us"]) > 0 else Time.get_ticks_usec()
	var elapsed_ms := float(maxi(0, drawn_us - began_us)) / 1000.0
	for node: Node3D in spawned:
		if is_instance_valid(node):
			node.queue_free()
	if draw_status == "cancelled" or not _is_current(attempt_gen):
		return {"elapsed_ms": elapsed_ms, "rendered": 0, "timed_out": false}
	if draw_status == "timed_out":
		return {"elapsed_ms": elapsed_ms, "rendered": 0, "timed_out": true}
	return {"elapsed_ms": elapsed_ms, "rendered": spawned.size(), "timed_out": false}


func _start_background_deferred(
		attempt_gen: int,
		deferred_specs: Array,
		rd_backend: bool,
		gles3_async: bool,
		shadows_enabled: bool,
		msaa_3d: int,
		options: Options,
) -> void:
	_bg_active = true
	_bg_generation = attempt_gen
	_bg_queue = deferred_specs.duplicate()
	_bg_rd_backend = rd_backend
	_bg_gles3_async = gles3_async and is_gles3_async_prewarm_supported()
	_bg_shadows_enabled = shadows_enabled
	_bg_msaa_3d = msaa_3d
	_bg_pin_materials = options.pin_materials
	_bg_grace_left = maxf(0.0, options.background_grace_seconds)
	_bg_cooldown = 0.0
	_bg_clean_frames = 0
	_bg_interval_s = maxf(0.01, options.background_interval_seconds)
	_bg_min_clean_frames = maxi(1, options.background_min_clean_frames)
	_bg_max_delta_s = maxf(0.016, options.background_max_frame_delta_seconds)
	_bg_cold_ms = maxf(1.0, options.background_cold_compile_ms)
	_bg_cold_cooldown_s = maxf(_bg_interval_s, options.background_cold_cooldown_seconds)
	_bg_stall_warning_ms = options.stall_warning_ms
	_bg_step_in_flight = false
	_bg_draining = false
	_bg_unconfirmed_submitted = 0
	_bg_drain_started_us = 0
	_bg_drain_timeout_s = maxf(5.0, options.entry_failsafe_seconds)


func _stop_background() -> void:
	_bg_active = false
	_bg_queue.clear()
	_bg_step_in_flight = false
	_bg_draining = false
	_bg_unconfirmed_submitted = 0
	_bg_drain_started_us = 0
	if _bg_rig != null:
		_bg_rig.dispose()
		_bg_rig = null


func _process(delta: float) -> void:
	if not _bg_active or _bg_step_in_flight:
		return
	if _bg_generation != _generation:
		_stop_background()
		return
	if _bg_draining:
		var pending := get_pending_shader_compilations()
		if pending <= 0:
			_last_summary.deferred_completed += _bg_unconfirmed_submitted
			_bg_unconfirmed_submitted = 0
			_finish_background()
			return
		var drain_elapsed_s := float(maxi(0, Time.get_ticks_usec() - _bg_drain_started_us)) / 1_000_000.0
		if drain_elapsed_s >= _bg_drain_timeout_s:
			_last_summary.timed_out = true
			_stop_background()
		return
	if _bg_queue.is_empty():
		if (_bg_gles3_async or _bg_unconfirmed_submitted > 0) and get_pending_shader_compilations() > 0:
			_bg_draining = true
			_bg_drain_started_us = Time.get_ticks_usec()
			return
		if get_pending_shader_compilations() <= 0:
			_last_summary.deferred_completed += _bg_unconfirmed_submitted
		_bg_unconfirmed_submitted = 0
		_finish_background()
		return
	if _bg_gles3_async and not is_gles3_async_prewarm_supported():
		_bg_gles3_async = false
		_set_rig_prewarm_only(_bg_rig, false)
	if _bg_grace_left > 0.0:
		_bg_grace_left -= delta
		return
	if _bg_cooldown > 0.0:
		_bg_cooldown -= delta
		return
	if delta > _bg_max_delta_s:
		_bg_clean_frames = 0
		return
	_bg_clean_frames += 1
	if _bg_clean_frames < _bg_min_clean_frames:
		return
	_bg_clean_frames = 0
	_bg_step_in_flight = true
	var spec := _bg_queue.pop_front() as _Plan.ProxySpec
	_run_background_step(_bg_generation, spec)


func _run_background_step(attempt_gen: int, spec: _Plan.ProxySpec) -> void:
	if _bg_gles3_async and not is_gles3_async_prewarm_supported():
		_bg_gles3_async = false
		_set_rig_prewarm_only(_bg_rig, false)
	var step_was_async := _bg_gles3_async
	var compile_ms := 0.0
	var rendered := false
	var mat := _Plan.materialize_proxy_material(spec, _bg_rd_backend)
	if mat != null:
		if _bg_pin_materials:
			_pin_proxy_material(spec, mat)
		if _test_batch_driver.is_valid():
			compile_ms = maxf(0.0, float(await _test_batch_driver.call([spec], -1, false)))
			rendered = true
		else:
			if _bg_rig == null or not is_instance_valid(_bg_rig.viewport) or _bg_rig.generation != attempt_gen:
				if _bg_rig != null:
					_bg_rig.dispose()
				_bg_rig = _create_warmup_viewport(attempt_gen, "ShaderWarmupBgViewport", Vector2i(64, 64), _bg_shadows_enabled, _bg_msaa_3d, _bg_gles3_async)
			var step_rig := _bg_rig
			if step_rig != null and is_instance_valid(step_rig.viewport):
				if is_instance_valid(step_rig.omni):
					step_rig.omni.visible = spec.with_omni and not _bg_rd_backend
				var node := _spawn_proxy_node(spec, mat, Vector3.ZERO)
				step_rig.viewport.add_child(node)
				var began_us := Time.get_ticks_usec()
				step_rig.viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
				var wait_draw := DisplayServer.get_name() != "headless" or _test_require_draw_signal
				var bg_draw := await _await_frame_draw(attempt_gen, maxf(2.0, _bg_cold_cooldown_s + 2.0), wait_draw)
				var bg_drawn_us := int(bg_draw["drawn_us"]) if int(bg_draw["drawn_us"]) > 0 else Time.get_ticks_usec()
				compile_ms = float(maxi(0, bg_drawn_us - began_us)) / 1000.0
				if is_instance_valid(node):
					node.queue_free()
				rendered = str(bg_draw["status"]) == "drawn"

	if not _is_current(attempt_gen) or not _bg_active or _bg_generation != attempt_gen:
		return

	if _bg_gles3_async and not is_gles3_async_prewarm_supported():
		_bg_gles3_async = false
		_set_rig_prewarm_only(_bg_rig, false)

	if rendered:
		if step_was_async:
			_bg_unconfirmed_submitted += 1
			if get_pending_shader_compilations() <= 0:
				_last_summary.deferred_completed += _bg_unconfirmed_submitted
				_bg_unconfirmed_submitted = 0
		else:
			_last_summary.deferred_completed += 1
		_report_stall_if_needed(attempt_gen, _last_summary, &"background_batch", compile_ms, _bg_stall_warning_ms)
		if not _is_current(attempt_gen) or not _bg_active or _bg_generation != attempt_gen:
			return
	_bg_step_in_flight = false
	_bg_cooldown = _bg_cold_cooldown_s if compile_ms >= _bg_cold_ms else _bg_interval_s
	if _bg_queue.is_empty():
		if (_bg_gles3_async or _bg_unconfirmed_submitted > 0) and get_pending_shader_compilations() > 0:
			_bg_draining = true
			_bg_drain_started_us = Time.get_ticks_usec()
		else:
			if get_pending_shader_compilations() <= 0:
				_last_summary.deferred_completed += _bg_unconfirmed_submitted
			_bg_unconfirmed_submitted = 0
			_finish_background()


func _finish_background() -> void:
	_stop_background()
	background_completed.emit(_last_summary.copy())
