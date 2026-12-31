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
const _SdkLog := preload("res://addons/gamewave_sdk/monitoring/sdk_log.gd")
const _EntryProbe := preload("../platform/diagnostics/entry_phase_probe.gd")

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
## Emitted when a [method prepare_shaders] request completes successfully ([member PrepareResult.ok] is true).
## Prefer connecting to this signal (or [signal PrepareTask.completed]) instead of polling [method is_shaders_ready].
signal shaders_ready(scope: String, result: PrepareResult)

## Default proxies rendered per frame on RenderingDevice backends (Vulkan, Metal, D3D12).
const DEFAULT_RD_BATCH_SIZE := 24
## Default cold-compile proxies rendered per frame on RenderingDevice ARM Mali GPUs
## before warm-start cache hits accelerate batching back to [constant DEFAULT_WARM_BATCH_SIZE].
const DEFAULT_RD_MALI_COLD_BATCH_SIZE := 4
## Default cold-compile proxies rendered per frame on RenderingDevice Metal backends
## before warm-start cache hits accelerate batching back to [constant DEFAULT_WARM_BATCH_SIZE].
const DEFAULT_RD_METAL_COLD_BATCH_SIZE := 6
## Default proxies submitted per frame on RenderingDevice backends when engine async shader prewarm is supported.
const DEFAULT_RD_ASYNC_BATCH_SIZE := 12
## Default proxies submitted per frame on desktop RenderingDevice backends when engine async shader prewarm is supported.
const DEFAULT_RD_DESKTOP_ASYNC_BATCH_SIZE := 24
## Default pending async RenderingDevice shader/pipeline compilation watermark before pausing submission frames.
const DEFAULT_RD_ASYNC_MAX_PENDING := 32
## Default pending async RenderingDevice shader/pipeline compilation watermark on desktop platforms before pausing submission frames.
const DEFAULT_RD_DESKTOP_ASYNC_MAX_PENDING := 64
## Default conservative proxies rendered per frame on GLES3 and WebGL2 backends.
const DEFAULT_GLES3_BATCH_SIZE := 2
## Default proxies submitted per frame on GLES3 backends when engine async shader prewarm is supported.
const DEFAULT_GLES3_ASYNC_BATCH_SIZE := 8
## Default proxies submitted per frame on desktop GLES3 backends when engine async shader prewarm is supported.
const DEFAULT_GLES3_DESKTOP_ASYNC_BATCH_SIZE := 16
## Default pending async GLES3 shader compilation watermark before pausing submission frames.
const DEFAULT_GLES3_ASYNC_MAX_PENDING := 16
## Default pending async GLES3 shader compilation watermark on desktop platforms before pausing submission frames.
const DEFAULT_GLES3_DESKTOP_ASYNC_MAX_PENDING := 32
const _DEFAULT_GLES3_ASYNC_BACKPRESSURE_TIMEOUT_SECONDS := 15.0
## Default batch time threshold (milliseconds) below which warm-start acceleration activates.
const DEFAULT_WARM_HIT_THRESHOLD_MS := 25.0
## Default accelerated batch size after a warm-start cache hit is observed.
const DEFAULT_WARM_BATCH_SIZE := 24
## Default slow-batch threshold (milliseconds) that steps GLES3, ARM Mali RD, or Metal RD batches back to conservative sizing.
const DEFAULT_WARM_SLOW_BACKOFF_MS := 40.0
## Default maximum seconds to wait for a real rendered frame during [member Options.yield_first_frame]
## before timing out warmup so a paused render loop cannot block entry indefinitely.
const DEFAULT_FIRST_FRAME_YIELD_TIMEOUT_SECONDS := 2.0
## Default directory under [code]user://[/code] used to store cached warmup plans.
const DEFAULT_CACHE_DIR := "user://gamewave_shader_warmup"
## Maximum lightweight texture-free template materials pinned per process.
const MAX_PINNED_MATERIALS := 256
## Maximum standalone shader resources pinned per process.
const MAX_PINNED_SHADERS := 256
## Minimum process frames yielded between concurrent RenderingDevice warmup batches.
const MIN_CONCURRENT_YIELD_FRAMES := 2
## Default single-stage or entry frame-gap stall warning threshold in milliseconds.
const DEFAULT_STALL_WARNING_MS := 1000.0

const _GRID_COLS := 6
const _GRID_SPACING := 1.1
const _MAX_CACHED_FORMAT_MESHES := 64
const _BG_EXTRACT_SLICE_ITEMS := 16
const _BG_EXTRACT_SLICE_USEC := 4000
const _LIGHT_NONE := 0
const _LIGHT_OMNI := 1
const _LIGHT_SPOT := 2
const _LIGHT_OMNI_SPOT := 3
const _PASS_BOTH := 0
const _PASS_COLOR_ONLY := 1
const _PASS_DEPTH_ONLY := 2
const _VERTEX_FORMAT_RELEVANT_MASK := (
	Mesh.ARRAY_FORMAT_NORMAL
	| Mesh.ARRAY_FORMAT_TANGENT
	| Mesh.ARRAY_FORMAT_COLOR
	| Mesh.ARRAY_FORMAT_TEX_UV
	| Mesh.ARRAY_FORMAT_TEX_UV2
	| Mesh.ARRAY_FORMAT_BONES
	| Mesh.ARRAY_FORMAT_WEIGHTS
)
const _SKINNED_SURFACE_FORMAT_MASK := Mesh.ARRAY_FORMAT_BONES | Mesh.ARRAY_FORMAT_WEIGHTS
const _BS_FLAG_NORMAL := 1 << 0
const _BS_FLAG_TANGENT := 1 << 1
const _BS_FLAG_SKELETON := 1 << 2
const _BS_FLAG_EIGHT_WEIGHTS := 1 << 3
const _RD_COLD_WARM_STREAK_REQUIRED := 2
const _RD_HEAVY_SYNC_BATCH_CAP := 4
const _RD_SYNC_COLD_SESSION_DEFER_MS := 300.0
const _RD_SYNC_CONVERGED_STREAK_REQUIRED := 2
const _RD_SYNC_STALL_YIELD_FRAMES := 3

## Execution pacing mode used by [method prepare_shaders].
enum PrepareMode {
	## Full-speed warmup suited for opening or room-transition loading screens.
	FOREGROUND = 0,
	## Low-priority frame-budgeted background warmup during live gameplay that yields on frame spikes and [member PrepareRequest.pause_when].
	BACKGROUND = 1,
}


## Internal per-request diagnostics. Capture only scalar labels and the original
## launch, never scene resources, callbacks or a strong reference to Platform.
class _WarmupLog extends RefCounted:
	var _started_us := Time.get_ticks_usec()
	var _fields: Dictionary
	var _platform: WeakRef
	var _sink: WeakRef
	var _send_events := false
	var _generation := Vector2i.ZERO

	func _init(owner: Node, api: String, backend: String, scope := "", plan := "", mode := PrepareMode.FOREGROUND) -> void:
		_fields = {
			"request_id": "%d_%d_%d" % [int(Time.get_unix_time_from_system() * 1000), OS.get_process_id(), get_instance_id()],
			"api": api, "backend": backend, "log_level": "INFO",
			"mode": "background" if mode == PrepareMode.BACKGROUND else "foreground",
			"scope": scope if _EntryProbe.safe_id(scope) else "",
			"plan_id": plan if _EntryProbe.safe_id(plan) else "",
		}
		# Detached requests still report a stage summary to the original client.
		var platform := _current_platform()
		if platform != null:
			_platform = weakref(platform)
		var sink: Variant = platform.get("telemetry") if platform != null else null
		if sink is Object and is_instance_valid(sink):
			_sink = weakref(sink)
			_send_events = owner.is_inside_tree() and sink.has_method("record_event")
			if sink.has_method("_entry_observation_generation"):
				_generation = sink.call("_entry_observation_generation")
			if sink.has_method("_entry_observation_ids"):
				var ids: Dictionary = sink.call("_entry_observation_ids")
				for key: String in ["launch_id", "play_attempt_id"]:
					if _EntryProbe.safe_id(ids.get(key)):
						_fields[key] = ids[key]
		_write("shader_warmup_start", {})

	static func _current_platform() -> Node:
		var tree := Engine.get_main_loop() as SceneTree
		return tree.root.get_node_or_null(^"Platform") if tree != null and tree.root != null else null

	func _original_platform() -> Node:
		var platform: Node = _platform.get_ref() if _platform != null else null
		if not is_instance_valid(platform) or platform != _current_platform():
			return null
		var sink: Object = _sink.get_ref() if _sink != null else null
		if _sink != null and not is_instance_valid(sink):
			return null
		return platform if platform.get("telemetry") == sink else null

	func report_summary(record: Dictionary) -> void:
		var platform := _original_platform()
		if platform == null or not platform.has_method("_report_shader_warmup"):
			return
		if _sink != null and not _EntryProbe._matches_attribution(_sink.get_ref(), _fields, _generation):
			return
		platform.call("_report_shader_warmup", record)

	static func _upload_event(request: _WarmupLog, payload: Dictionary, event: String) -> void:
		if request._original_platform() != null:
			_EntryProbe._upload(request._sink, payload, request._generation, event)

	func _write(event: String, result: Dictionary) -> void:
		var record := _fields.duplicate()
		record.merge(result)
		record["event"] = event
		record["monotonic_us"] = Time.get_ticks_usec()
		record["wall_time_unix_ms"] = int(Time.get_unix_time_from_system() * 1000)
		_SdkLog.event(_SdkLog.Level.INFO, "assets", record)
		if _send_events:
			# A cached request can start and finish in one frame. Leave room
			# for both handoff clocks in the ordinary 16-field capture budget.
			# The envelope carries the name and the start carries the labels.
			var payload := _fields.duplicate() if result.is_empty() else result.duplicate()
			for key: String in ["request_id", "log_level", "launch_id", "play_attempt_id", "wall_time_unix_ms"]:
				if record.has(key):
					payload[key] = record[key]
			_upload_event.call_deferred(self, payload, event)

	func finish(result: Dictionary) -> void:
		# Include waiting for deferred settlement. The stage summary keeps
		# the original PrepareResult timing.
		result["elapsed_ms"] = float(Time.get_ticks_usec() - _started_us) / 1000.0
		_write("shader_warmup_end", result)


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
	## Cold-compile proxies per frame on RenderingDevice Metal backends before warm-start acceleration engages.
	var rd_metal_cold_batch_size := DEFAULT_RD_METAL_COLD_BATCH_SIZE
	## Proxies submitted per frame on RenderingDevice backends when engine async shader prewarm is available.
	## Defaults to [constant DEFAULT_RD_DESKTOP_ASYNC_BATCH_SIZE] on desktop platforms and [constant DEFAULT_RD_ASYNC_BATCH_SIZE] on mobile.
	var rd_async_batch_size := DEFAULT_RD_ASYNC_BATCH_SIZE
	## Maximum pending async RenderingDevice shader/pipeline compilations before yielding submission frames.
	## Defaults to [constant DEFAULT_RD_DESKTOP_ASYNC_MAX_PENDING] on desktop platforms and [constant DEFAULT_RD_ASYNC_MAX_PENDING] on mobile.
	var rd_async_max_pending := DEFAULT_RD_ASYNC_MAX_PENDING
	## Enables non-blocking RenderingDevice async shader prewarm when the engine supports it.
	var allow_rd_async_prewarm := true
	## Conservative proxies per frame on GLES3 and WebGL2 backends.
	var gles3_batch_size := DEFAULT_GLES3_BATCH_SIZE
	## Proxies submitted per frame on GLES3 backends when engine async shader prewarm is available.
	## Defaults to [constant DEFAULT_GLES3_DESKTOP_ASYNC_BATCH_SIZE] on desktop platforms and [constant DEFAULT_GLES3_ASYNC_BATCH_SIZE] on mobile/web.
	var gles3_async_batch_size := DEFAULT_GLES3_ASYNC_BATCH_SIZE
	## Maximum pending async GLES3 shader compilations before yielding submission frames.
	## Defaults to [constant DEFAULT_GLES3_DESKTOP_ASYNC_MAX_PENDING] on desktop platforms and [constant DEFAULT_GLES3_ASYNC_MAX_PENDING] on mobile/web.
	var gles3_async_max_pending := DEFAULT_GLES3_ASYNC_MAX_PENDING
	## Enables non-blocking GLES3 async shader prewarm and parallel session entry when the engine supports it.
	var allow_gles3_async_prewarm := true
	## Batch duration threshold in milliseconds below which warm-start cache-hit acceleration engages.
	var warm_hit_threshold_ms := DEFAULT_WARM_HIT_THRESHOLD_MS
	## Accelerated proxies per frame once warm-start cache-hit speed is detected.
	var warm_batch_size := DEFAULT_WARM_BATCH_SIZE
	## Batch duration threshold in milliseconds above which accelerated GLES3, ARM Mali RD, or Metal RD batches revert to conservative cold sizing.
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

	## Initializes warmup options with platform-appropriate async RenderingDevice and GLES3 defaults.
	func _init() -> void:
		rd_async_batch_size = GameWaveShaderWarmup.default_rd_async_batch_size()
		rd_async_max_pending = GameWaveShaderWarmup.default_rd_async_max_pending()
		gles3_async_batch_size = GameWaveShaderWarmup.default_gles3_async_batch_size()
		gles3_async_max_pending = GameWaveShaderWarmup.default_gles3_async_max_pending()


## Detached diagnostic summary returned by [method run], [method coordinate_entry] and [method summary].
class Summary extends RefCounted:
	# Only the live attempt owns the log. Detached summaries never copy it.
	var _entry_log: _WarmupLog
	var _max_batch_ms := 0.0
	var _compile_ms := 0.0
	var _drain_ms := 0.0
	var _batch_stall_count := 0

	func _record_batch_timing(batch_ms: float) -> void:
		var clamped := maxf(0.0, batch_ms)
		_compile_ms += clamped
		if clamped > _max_batch_ms:
			_max_batch_ms = clamped
		if clamped >= GameWaveShaderWarmup.DEFAULT_STALL_WARNING_MS:
			_batch_stall_count += 1

	func _end_entry_log(aborted := false, background_pending := false) -> void:
		if _entry_log == null:
			return
		var log_request := _entry_log
		_entry_log = null
		var ok := not (cancelled or aborted or timed_out)
		var is_cancelled := cancelled or aborted
		log_request.finish({
			"ok": ok, "cancelled": is_cancelled,
			"timed_out": timed_out, "plan_cache_hit": plan_cache_hit,
			"total_items": must_warm_total, "warmed_items": must_warm_completed,
			"deferred_total": deferred_total, "background_pending": background_pending,
		})
		var eff_backend := backend if not backend.is_empty() else str(log_request._fields.get("backend", ""))
		var driver := rendering_driver.strip_edges().to_lower().left(32)
		if eff_backend == "headless" or driver.is_empty():
			driver = GameWaveShaderWarmup._telemetry_driver_name()
		var elapsed := total_entry_ms
		if elapsed <= 0.0:
			elapsed = float(maxi(0, Time.get_ticks_usec() - log_request._started_us)) / 1000.0
		var compile_ms := _compile_ms if _compile_ms > 0.0 else maxf(0.0, must_warm_ms - _drain_ms)
		var max_batch_ms := _max_batch_ms if _max_batch_ms > 0.0 else first_batch_ms
		log_request.report_summary({
			"scope": str(log_request._fields.get("api", "run")),
			"mode": "foreground",
			"backend": eff_backend,
			"driver": driver,
			"ok": ok,
			"cancelled": is_cancelled,
			"timed_out": timed_out,
			"total_items": must_warm_total,
			"warmed_items": must_warm_completed,
			"skipped_warmed": 0,
			"used_host_plan": false,
			"used_async_prewarm": rd_async_prewarm or gles3_async_prewarm,
			"elapsed_ms": snappedf(maxf(0.0, elapsed), 0.1),
			"scan_ms": snappedf(maxf(0.0, plan_build_ms), 0.1),
			"compile_ms": snappedf(maxf(0.0, compile_ms), 0.1),
			"drain_ms": snappedf(maxf(0.0, _drain_ms), 0.1),
			"max_batch_ms": snappedf(maxf(0.0, max_batch_ms), 0.1),
			"batches": maxi(0, must_warm_batches),
			"stall_count": maxi(0, _batch_stall_count),
		})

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
	## True when RenderingDevice detected the Metal driver and engaged small cold-compile batching.
	var rd_metal_adaptive := false
	## True when RenderingDevice engaged engine-level non-blocking async shader prewarm.
	var rd_async_prewarm := false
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
		out.rd_metal_adaptive = rd_metal_adaptive
		out.rd_async_prewarm = rd_async_prewarm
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
			"rd_metal_adaptive": rd_metal_adaptive,
			"rd_async_prewarm": rd_async_prewarm,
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


## Declarative warmup request passed to [method prepare_shaders].
## Callers declare only the content and pacing they need; the SDK handles backend selection,
## offscreen rendering, scaling normalization, GLES3 async prewarm, pass splitting, deduplication and pinning internally.
class PrepareRequest extends RefCounted:
	## Optional HostCore plan identifier (for example [code]"entry"[/code] or [code]"zone.forest"[/code]).
	## When non-empty and the active host exposes [code]prepare_shaders[/code], the SDK coordinates with the host plan automatically.
	var plan_id := ""
	## Optional logical scope tag (such as a room or feature name) queried via [method GameWaveShaderWarmup.is_shaders_ready].
	## Defaults to [member plan_id] when empty.
	var scope := ""
	## Packed scenes inspected statically (without instantiation or script execution) for materials, shaders, overlays, particles and local lights.
	var scenes: Array[PackedScene] = []
	## Existing scene or template node subtrees inspected for 3D geometry materials, particles, overlays, [member Material.next_pass] chains and 2D [ShaderMaterial]s.
	var nodes: Array[Node] = []
	## Optional standalone dynamic materials to warm.
	var materials: Array[Material] = []
	## Optional standalone shaders to warm.
	var shaders: Array[Shader] = []
	## Optional [Environment] for this scope (for example an indoor room environment). Inherits the active viewport environment when null.
	var environment: Environment = null
	## When true and an [Environment] is active, also warms sky, fog, glow and tonemap post-processing shaders.
	var include_environment := true
	## Execution pacing mode: [code]PrepareMode.FOREGROUND[/code] for loading screens or [code]PrepareMode.BACKGROUND[/code] for live gameplay.
	var mode: GameWaveShaderWarmup.PrepareMode = PrepareMode.FOREGROUND
	## Optional zero-argument predicate checked before each background step; returning true pauses warmup until it returns false.
	var pause_when: Callable = Callable()
	## Maximum wall-clock seconds before settling with [member PrepareResult.timed_out] set so callers never block indefinitely.
	var timeout_seconds := 30.0


## Detached completion record returned by [method PrepareTask.wait] and [method PrepareTask.result].
class PrepareResult extends RefCounted:
	## True when warmup completed without cancellation or timeout (including headless no-ops and full cache hits).
	var ok := true
	## True when cancelled via [method PrepareTask.cancel], [method GameWaveShaderWarmup.cancel], or tree exit.
	var cancelled := false
	## True when [member PrepareRequest.timeout_seconds] elapsed before completion or async drain finished.
	var timed_out := false
	## Total deduplicated shader/material variants (plus environment pass, if scheduled) targeted by this request.
	var total_items := 0
	## Number of items compiled or submitted during this request.
	var warmed_items := 0
	## Number of items skipped because they were already confirmed warm for the active rendering context.
	var skipped_warmed := 0
	## True when a HostCore [code]prepare_shaders[/code] plan completed with [code]READY[/code] during this request.
	var used_host_plan := false
	## True when engine-level non-blocking GLES3 async prewarm handled at least one batch during this request.
	var used_async_prewarm := false
	## Total wall-clock duration of the request in milliseconds.
	var elapsed_ms := 0.0
	## Wall-clock duration in milliseconds spent extracting and deduplicating shader and material items.
	var scan_ms := 0.0
	## Wall-clock duration in milliseconds spent submitting and rendering warmup batches.
	var compile_ms := 0.0
	## Wall-clock duration in milliseconds spent draining pending asynchronous shader compilations.
	var drain_ms := 0.0
	## Longest single warmup batch duration in milliseconds observed during this request.
	var max_batch_ms := 0.0
	## Total number of confirmed warmup batches completed during this request (in-flight batches interrupted by timeout or cancellation are excluded, while their elapsed wall time is included in [member compile_ms]).
	var batches := 0
	## Number of warmup batches during this request whose duration reached [constant DEFAULT_STALL_WARNING_MS] (1000.0 ms).
	var stall_count := 0
	## Active rendering driver name reported by [RenderingServer] (for example [code]vulkan[/code], [code]metal[/code], [code]opengl3_es[/code], or [code]headless[/code]).
	var driver := ""

	## Returns a detached copy of this result.
	func copy() -> PrepareResult:
		var out := PrepareResult.new()
		out.ok = ok
		out.cancelled = cancelled
		out.timed_out = timed_out
		out.total_items = total_items
		out.warmed_items = warmed_items
		out.skipped_warmed = skipped_warmed
		out.used_host_plan = used_host_plan
		out.used_async_prewarm = used_async_prewarm
		out.elapsed_ms = elapsed_ms
		out.scan_ms = scan_ms
		out.compile_ms = compile_ms
		out.drain_ms = drain_ms
		out.max_batch_ms = max_batch_ms
		out.batches = batches
		out.stall_count = stall_count
		out.driver = driver
		return out

	## Returns a plain Dictionary view suitable for structured diagnostics.
	func to_dict() -> Dictionary:
		return {
			"ok": ok,
			"cancelled": cancelled,
			"timed_out": timed_out,
			"total_items": total_items,
			"warmed_items": warmed_items,
			"skipped_warmed": skipped_warmed,
			"used_host_plan": used_host_plan,
			"used_async_prewarm": used_async_prewarm,
			"elapsed_ms": elapsed_ms,
			"scan_ms": scan_ms,
			"compile_ms": compile_ms,
			"drain_ms": drain_ms,
			"max_batch_ms": max_batch_ms,
			"batches": batches,
			"stall_count": stall_count,
			"driver": driver,
		}


## Asynchronous handle returned by [method GameWaveShaderWarmup.prepare_shaders].
class PrepareTask extends RefCounted:
	## Emitted as items complete so loading UI can update progress.
	signal progress_changed(completed_items: int, total_items: int)
	## Emitted once when foreground warmup reaches a safe point to start an online
	## session without risking anti-409 stalls (after the first RenderingDevice or
	## confirmed GLES3 async batch, or once serial warmup settles without cancellation).
	signal session_start_ready
	## Emitted once when this warmup task reaches a terminal state (completed, cancelled or timed out).
	signal completed(result: PrepareResult)

	var _done := false
	var _cancelled := false
	var _session_start_ready := false
	var _defer_finish := false
	var _completed_items := 0
	var _total_items := 0
	var _started_us := 0
	var _live_result: PrepareResult = null
	var _active_stage := ""
	var _active_stage_started_us := 0
	var _result: PrepareResult = null
	var _cancel_hook: Callable = Callable()
	var _report_hook: Callable = Callable()

	## Returns true once this task has finished, timed out or been cancelled.
	func is_done() -> bool:
		return _done

	## Returns true if this task was cancelled.
	func is_cancelled() -> bool:
		return _cancelled

	## Returns true once [signal session_start_ready] has been emitted for this task.
	func is_session_start_ready() -> bool:
		return _session_start_ready

	## Returns normalized progress in the range [code]0.0[/code] to [code]1.0[/code].
	func progress() -> float:
		if _done:
			return 1.0 if (_result != null and _result.ok) else (float(_completed_items) / float(_total_items) if _total_items > 0 else 0.0)
		if _total_items <= 0:
			return 0.0
		return clampf(float(_completed_items) / float(_total_items), 0.0, 1.0)

	## Returns a detached copy of the final [PrepareResult], or null while still running.
	func result() -> PrepareResult:
		return _result.copy() if _result != null else null

	## Awaits completion of this task and returns a detached [PrepareResult].
	## Returns immediately when already completed.
	func wait() -> PrepareResult:
		if _done:
			return _result.copy()
		var res: PrepareResult = await completed
		return res.copy()

	## Cancels this warmup task, releasing its internal offscreen resources and settling with [member PrepareResult.cancelled] set.
	func cancel() -> void:
		if _done or _cancelled:
			return
		_cancelled = true
		var hook := _cancel_hook
		_cancel_hook = Callable()
		if hook.is_valid():
			hook.call()
		var now_us := Time.get_ticks_usec()
		var cancelled_res := _snapshot_live_result(now_us)
		_active_stage = ""
		_active_stage_started_us = 0
		cancelled_res.ok = false
		cancelled_res.cancelled = true
		if _started_us > 0:
			cancelled_res.elapsed_ms = float(maxi(0, now_us - _started_us)) / 1000.0
		_finish(cancelled_res)

	func _begin_stage(stage: String, started_us: int) -> void:
		if _done or _cancelled:
			return
		_active_stage = stage
		_active_stage_started_us = started_us

	func _end_stage(stage: String, ended_us: int = -1) -> void:
		if _done or _cancelled or _active_stage != stage:
			return
		var now_us := ended_us if ended_us >= 0 else Time.get_ticks_usec()
		if _live_result != null and _active_stage_started_us > 0:
			var stage_ms := float(maxi(0, now_us - _active_stage_started_us)) / 1000.0
			match stage:
				"scan":
					_live_result.scan_ms += stage_ms
				"compile":
					_live_result.compile_ms += stage_ms
				"drain":
					_live_result.drain_ms += stage_ms
		_active_stage = ""
		_active_stage_started_us = 0

	func _snapshot_live_result(now_us: int) -> PrepareResult:
		var out := _live_result.copy() if _live_result != null else PrepareResult.new()
		if not _active_stage.is_empty() and _active_stage_started_us > 0:
			var stage_ms := float(maxi(0, now_us - _active_stage_started_us)) / 1000.0
			match _active_stage:
				"scan":
					out.scan_ms += stage_ms
				"compile":
					out.compile_ms += stage_ms
				"drain":
					out.drain_ms += stage_ms
		return out

	func _set_progress(done_count: int, total_count: int) -> void:
		if _done:
			return
		_completed_items = maxi(0, done_count)
		_total_items = maxi(0, total_count)
		progress_changed.emit(_completed_items, _total_items)

	func _mark_session_start_ready() -> void:
		if _done or _cancelled or _session_start_ready:
			return
		_session_start_ready = true
		session_start_ready.emit()

	func _finish(res: PrepareResult) -> void:
		if _done:
			return
		if not res.cancelled and not _cancelled:
			_mark_session_start_ready()
			if _done:
				return
		_done = true
		_cancelled = res.cancelled
		_active_stage = ""
		_active_stage_started_us = 0
		_live_result = null
		_result = res.copy()
		_cancel_hook = Callable()
		var report_hook := _report_hook
		_report_hook = Callable()
		if report_hook.is_valid():
			report_hook.call(_result.copy())
		completed.emit(_result.copy())
		for conn: Dictionary in progress_changed.get_connections():
			var cb: Callable = conn["callable"]
			if progress_changed.is_connected(cb):
				progress_changed.disconnect(cb)
		for conn: Dictionary in session_start_ready.get_connections():
			var cb: Callable = conn["callable"]
			if session_start_ready.is_connected(cb):
				session_start_ready.disconnect(cb)
		for conn: Dictionary in completed.get_connections():
			var cb: Callable = conn["callable"]
			if completed.is_connected(cb):
				completed.disconnect(cb)


## Internal descriptor for a single shader or material variant rendered inside an internal offscreen rig.
class _WarmItem extends RefCounted:
	var key := ""
	var material: Material = null
	var shader: Shader = null
	var source_mesh: Mesh = null
	var kind: StringName = &"mesh"
	var cast_shadow: int = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	var pass_mode: int = _PASS_BOTH
	var light_combo: int = _LIGHT_NONE
	var vertex_format_mask: int = 0
	var skel_eight_weights := false
	var blend_shape_mask: int = 0
	var strip_textures := true
	var use_colors := false
	var use_custom_data := false


## Internal rendering context used to configure an internal offscreen warmup rig.
class _RenderContext extends RefCounted:
	var environment: Environment = null
	var msaa_3d: int = -1
	var msaa_2d: int = -1
	var use_hdr_2d: int = -1
	var screen_space_aa: int = -1
	var scaling_3d_mode: int = -1
	var use_debanding: int = -1
	var scaling_3d_scale: float = -1.0
	var viewport_size: Vector2i = Vector2i(16, 16)
	var directional_light := true
	var shadows_enabled := false
	var include_omni := false
	var include_spot := false
	var prefer_async_prewarm := true
	var foreground_prewarm := false
	var async_max_pending: int = DEFAULT_GLES3_ASYNC_MAX_PENDING
	var async_backpressure_timeout_seconds := _DEFAULT_GLES3_ASYNC_BACKPRESSURE_TIMEOUT_SECONDS


## Internal result record returned by internal offscreen rig steps.
class _DrawResult extends RefCounted:
	var submitted := 0
	var skipped_warmed := 0
	var elapsed_ms := 0.0
	var max_batch_ms := 0.0
	var batches := 0
	var stall_count := 0
	var used_async_prewarm := false
	var pending_compilations := 0
	var cancelled := false
	var timed_out := false
	var downgraded := false
	var unconfirmed_items: Array[_WarmItem] = []


## Internal isolated offscreen SubViewport warmup rig supporting GLES3 async prewarm, blind-spot sync routing,
## two-phase drain confirmation, small-canvas scaling normalization, and environment/sky warmup.
class _OffscreenRig extends RefCounted:
	var _owner: GameWaveShaderWarmup = null
	var _rig: _ViewportRig = null
	var _ctx: _RenderContext = null
	var _rd_backend := false
	var _async_prewarm := false
	var _has_environment := false
	var _ctx_sig := ""
	var _pending_warmed_keys: Dictionary = {}
	var _pending_warmed_entries: Dictionary = {}
	var _confirmed_async_count := 0
	var _disposed := false

	func _init(
			owner: GameWaveShaderWarmup = null,
			ctx: _RenderContext = null,
			rig: _ViewportRig = null,
			rd_backend: bool = false,
			async_prewarm: bool = false,
			ctx_sig: String = "",
			has_environment: bool = false,
	) -> void:
		_owner = owner
		_ctx = ctx if ctx != null else _RenderContext.new()
		_rig = rig
		_rd_backend = rd_backend
		_async_prewarm = async_prewarm
		_ctx_sig = ctx_sig
		_has_environment = has_environment

	func _promote_pending_warmed() -> void:
		if _pending_warmed_keys.is_empty():
			_pending_warmed_entries.clear()
			return
		_confirmed_async_count += maxi(1, _pending_warmed_entries.size())
		if is_instance_valid(_owner):
			for k: Variant in _pending_warmed_keys.keys():
				_owner._mark_warmed(str(k))
		_pending_warmed_keys.clear()
		_pending_warmed_entries.clear()

	func _take_unconfirmed_items() -> Array[_WarmItem]:
		var out: Array[_WarmItem] = []
		for k: Variant in _pending_warmed_entries.keys():
			var entry: Variant = _pending_warmed_entries[k]
			if entry is Dictionary and (entry as Dictionary).get("item") is _WarmItem:
				out.append((entry as Dictionary)["item"] as _WarmItem)
		_pending_warmed_keys.clear()
		_pending_warmed_entries.clear()
		return out

	func _downgrade_async_in_submit(
			entries: Array[Dictionary],
			cursor: int,
			call_pending_keys: Array[String],
			call_pending_entries: Array[Dictionary],
			replay_current_count: int,
			res: _DrawResult,
	) -> int:
		_async_prewarm = false
		if is_instance_valid(_owner):
			_owner._set_rig_prewarm_only(_rig, false)
		var next_cursor := maxi(0, cursor - replay_current_count)
		if not call_pending_entries.is_empty():
			for k: String in call_pending_keys:
				_pending_warmed_keys.erase(k)
				_pending_warmed_entries.erase(k)
			var replay_count := call_pending_entries.size()
			for i: int in range(replay_count - 1, -1, -1):
				entries.insert(next_cursor, call_pending_entries[i])
			res.submitted = maxi(0, res.submitted - replay_count)
			call_pending_keys.clear()
			call_pending_entries.clear()
		return next_cursor

	func submit(
			items: Array[_WarmItem],
			batch_size: int = 0,
			can_draw: Callable = Callable(),
			skip_warmed: bool = true,
			pin_materials: bool = true,
			on_batch_done: Callable = Callable(),
			deadline_us: int = 0,
			on_first_batch_safe: Callable = Callable(),
			on_live_update: Callable = Callable(),
			preprepared_entries: Array[Dictionary] = [],
	) -> _DrawResult:
		var began_us := Time.get_ticks_usec()
		var res := _DrawResult.new()
		if _disposed or not is_instance_valid(_owner) or not _owner.is_inside_tree():
			res.cancelled = true
			res.pending_compilations = GameWaveShaderWarmup.get_pending_shader_compilations()
			res.elapsed_ms = float(maxi(0, Time.get_ticks_usec() - began_us)) / 1000.0
			return res
		if GameWaveShaderWarmup.detect_backend() == "headless":
			res.pending_compilations = GameWaveShaderWarmup.get_pending_shader_compilations()
			res.elapsed_ms = float(maxi(0, Time.get_ticks_usec() - began_us)) / 1000.0
			return res
		if _rig == null or not is_instance_valid(_rig.viewport):
			res.cancelled = true
			res.pending_compilations = GameWaveShaderWarmup.get_pending_shader_compilations()
			res.elapsed_ms = float(maxi(0, Time.get_ticks_usec() - began_us)) / 1000.0
			return res

		var prepared: Dictionary = (
			_owner._filter_prepared_entries(preprepared_entries, skip_warmed, _pending_warmed_keys)
			if not preprepared_entries.is_empty()
			else _owner._prepare_warm_entries(items, _rd_backend, _ctx.shadows_enabled, skip_warmed, _ctx_sig, _pending_warmed_keys)
		)
		var entries: Array[Dictionary] = prepared["entries"]
		res.skipped_warmed = int(prepared["skipped"])
		if entries.is_empty():
			res.pending_compilations = GameWaveShaderWarmup.get_pending_shader_compilations()
			res.elapsed_ms = float(maxi(0, Time.get_ticks_usec() - began_us)) / 1000.0
			return res
		if on_live_update.is_valid():
			on_live_update.call(res, began_us)

		var caller_specified_batch := batch_size > 0
		var async_batch_cap := clampi(batch_size, 1, 64) if caller_specified_batch else maxi(1, _owner._recommended_rig_batch_size(_rd_backend, _async_prewarm))
		var current_async_cap := async_batch_cap
		var sync_batch_cap := clampi(batch_size, 1, 64) if caller_specified_batch else maxi(1, _owner._recommended_rig_batch_size(_rd_backend, false))
		var current_sync_cap := sync_batch_cap
		var warm_batch_cap := DEFAULT_WARM_BATCH_SIZE
		var rd_cold_adaptive := _rd_backend and (GameWaveShaderWarmup.is_rd_mali_gpu() or GameWaveShaderWarmup.is_rd_metal_driver())
		var warm_hit_streak := 0
		var concurrent_budget_ms := 80.0
		var is_concurrent := false
		var first_safe_emitted := false
		var rd_sync_cold_deferred := false
		var rd_sync_converged_streak := 0
		var confirmed_batches := 0
		var max_pending := maxi(1, _ctx.async_max_pending)
		var cursor := 0
		var async_batches_submitted := 0
		var any_async_submitted := false
		var call_pending_keys: Array[String] = []
		var call_pending_entries: Array[Dictionary] = []
		var keep_waiting := func() -> bool:
			return not _disposed and is_instance_valid(_owner) and _owner.is_inside_tree() and not _owner.is_queued_for_deletion() and _rig != null and is_instance_valid(_rig.viewport) and (not can_draw.is_valid() or bool(can_draw.call()))

		while cursor < entries.size():
			if not bool(keep_waiting.call()):
				res.cancelled = true
				break
			if deadline_us > 0 and Time.get_ticks_usec() >= deadline_us:
				res.timed_out = true
				break

			if _async_prewarm and not GameWaveShaderWarmup._is_async_prewarm_supported_for_backend(_rd_backend):
				cursor = _downgrade_async_in_submit(entries, cursor, call_pending_keys, call_pending_entries, 0, res)
				current_sync_cap = sync_batch_cap
				warm_hit_streak = 0
				if on_live_update.is_valid():
					on_live_update.call(res, 0)

			var next_can_async := _async_prewarm and bool(entries[cursor]["supports_prewarm_only"])
			var wait_pending_watermark := max_pending if (next_can_async and async_batches_submitted > 0) else (0 if (_async_prewarm and _rd_backend and not next_can_async and (any_async_submitted or GameWaveShaderWarmup.get_pending_shader_compilations() > 0)) else -1)
			if wait_pending_watermark >= 0:
				var paused_abort := false
				var paused_timeout := false
				var paused_downgraded := false
				var bp_deadline_us := Time.get_ticks_usec() + int(maxf(0.01, _ctx.async_backpressure_timeout_seconds) * 1_000_000.0)
				if deadline_us > 0:
					bp_deadline_us = mini(bp_deadline_us, deadline_us)
				while GameWaveShaderWarmup.get_pending_shader_compilations() > wait_pending_watermark:
					if not bool(keep_waiting.call()):
						res.cancelled = true
						paused_abort = true
						break
					if not GameWaveShaderWarmup._is_async_prewarm_supported_for_backend(_rd_backend):
						next_can_async = false
						cursor = _downgrade_async_in_submit(entries, cursor, call_pending_keys, call_pending_entries, 0, res)
						current_sync_cap = sync_batch_cap
						warm_hit_streak = 0
						paused_downgraded = true
						if on_live_update.is_valid():
							on_live_update.call(res, 0)
						break
					if Time.get_ticks_usec() >= bp_deadline_us:
						res.timed_out = true
						paused_timeout = true
						break
					var tree := _owner.get_tree()
					if tree == null:
						res.cancelled = true
						paused_abort = true
						break
					await tree.process_frame
				if paused_abort or not bool(keep_waiting.call()):
					res.cancelled = true
					break
				if paused_timeout:
					break
				if paused_downgraded:
					continue
				if _async_prewarm and not GameWaveShaderWarmup._is_async_prewarm_supported_for_backend(_rd_backend):
					cursor = _downgrade_async_in_submit(entries, cursor, call_pending_keys, call_pending_entries, 0, res)
					current_sync_cap = sync_batch_cap
					warm_hit_streak = 0
					if on_live_update.is_valid():
						on_live_update.call(res, 0)
					continue
				if deadline_us > 0 and Time.get_ticks_usec() >= deadline_us:
					res.timed_out = true
					break
				if wait_pending_watermark == 0:
					if GameWaveShaderWarmup.get_pending_shader_compilations() > 0:
						continue
					if _async_prewarm and GameWaveShaderWarmup._is_async_prewarm_supported_for_backend(_rd_backend):
						_promote_pending_warmed()
						call_pending_keys.clear()
						call_pending_entries.clear()

			if _async_prewarm and not GameWaveShaderWarmup._is_async_prewarm_supported_for_backend(_rd_backend):
				cursor = _downgrade_async_in_submit(entries, cursor, call_pending_keys, call_pending_entries, 0, res)
				current_sync_cap = sync_batch_cap
				current_async_cap = async_batch_cap
				warm_hit_streak = 0
				if on_live_update.is_valid():
					on_live_update.call(res, 0)
				continue

			var batch_was_async := _async_prewarm and bool(entries[cursor]["supports_prewarm_only"])
			var heavy_sync_cap := 0
			if not batch_was_async and _rd_backend and not caller_specified_batch:
				heavy_sync_cap = mini(sync_batch_cap, _RD_HEAVY_SYNC_BATCH_CAP)
			var eff_cap := current_async_cap if batch_was_async else current_sync_cap
			var batch := GameWaveShaderWarmup._take_entry_batch(entries, cursor, eff_cap, _rd_backend, _async_prewarm, heavy_sync_cap)
			var batch_is_heavy_sync := false
			if not batch_was_async and _rd_backend:
				for be: Dictionary in batch:
					if GameWaveShaderWarmup._is_heavy_sync_item(be["item"] as _WarmItem):
						batch_is_heavy_sync = true
						break
				if batch_is_heavy_sync and heavy_sync_cap > 0:
					eff_cap = mini(eff_cap, heavy_sync_cap)
			cursor += batch.size()
			var batch_combo := 0 if _rd_backend else int(batch[0]["light_combo"])
			_owner._configure_rig_lights(_rig, _rd_backend, batch_combo)
			_owner._set_rig_prewarm_only(_rig, batch_was_async)

			var spawned_nodes: Array = []
			var drawn_keys: Array[String] = []
			var drawn_entries: Array[Dictionary] = []
			var spatial_count := 0
			for e: Dictionary in batch:
				var wi := e["item"] as _WarmItem
				if wi.kind != &"canvas_2d":
					spatial_count += 1
			var spatial_idx := 0
			for e: Dictionary in batch:
				var wi := e["item"] as _WarmItem
				var mat := e["mat"] as Material
				if pin_materials and mat != null:
					var already_tf := wi.strip_textures and wi.material is BaseMaterial3D and mat is BaseMaterial3D and mat != wi.material
					GameWaveShaderWarmup._pin_material(mat, already_tf)
				var offset := Vector3.ZERO
				if wi.kind != &"canvas_2d":
					offset = GameWaveShaderWarmup._grid_offset(spatial_idx, spatial_count)
					spatial_idx += 1
				var node := _owner._spawn_warm_item_node(wi, mat, offset, _rd_backend)
				if node == null:
					continue
				_rig.viewport.add_child(node)
				spawned_nodes.append(node)
				drawn_keys.append(str(e["key"]))
				drawn_entries.append(e)

			var draw_status := "drawn"
			var batch_ms := 0.0
			if not spawned_nodes.is_empty():
				var batch_t0_us := Time.get_ticks_usec()
				if _owner._test_batch_driver.is_valid():
					var sim_ms: Variant = await _owner._test_batch_driver.call(drawn_entries, confirmed_batches + 1, is_concurrent)
					batch_ms = maxf(0.0, float(sim_ms))
				else:
					var draw_timeout_s := 15.0
					if deadline_us > 0:
						draw_timeout_s = maxf(0.01, float(maxi(0, deadline_us - Time.get_ticks_usec())) / 1_000_000.0)
					_rig.viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
					var wait_draw := DisplayServer.get_name() != "headless" or _owner._test_require_draw_signal
					var draw_res := await _owner._await_condition_frame_draw(keep_waiting, draw_timeout_s, wait_draw)
					draw_status = str(draw_res["status"])
					batch_ms = float(maxi(0, Time.get_ticks_usec() - batch_t0_us)) / 1000.0
			for raw_node: Variant in spawned_nodes:
				if is_instance_valid(raw_node) and raw_node is Node:
					(raw_node as Node).queue_free()
			if not batch_was_async and _async_prewarm:
				if GameWaveShaderWarmup._is_async_prewarm_supported_for_backend(_rd_backend):
					if is_instance_valid(_owner) and _rig != null and is_instance_valid(_rig.viewport):
						_owner._set_rig_prewarm_only(_rig, true)
				else:
					# Async capability was lost while executing this sync batch: do NOT re-enable
					# prewarm_only; downgrade and replay any previously unconfirmed async batches.
					cursor = _downgrade_async_in_submit(entries, cursor, call_pending_keys, call_pending_entries, 0, res)
					current_sync_cap = sync_batch_cap
					current_async_cap = async_batch_cap
					warm_hit_streak = 0

			if draw_status == "cancelled" or not bool(keep_waiting.call()):
				res.cancelled = true
				break
			if draw_status == "timed_out":
				if not spawned_nodes.is_empty():
					res.max_batch_ms = maxf(res.max_batch_ms, batch_ms)
					if batch_ms >= DEFAULT_STALL_WARNING_MS:
						res.stall_count += 1
				res.timed_out = true
				if on_live_update.is_valid():
					on_live_update.call(res, 0)
				break

			if batch_was_async and not GameWaveShaderWarmup._is_async_prewarm_supported_for_backend(_rd_backend):
				cursor = _downgrade_async_in_submit(entries, cursor, call_pending_keys, call_pending_entries, batch.size(), res)
				current_sync_cap = sync_batch_cap
				warm_hit_streak = 0
				if on_live_update.is_valid():
					on_live_update.call(res, 0)
				continue

			confirmed_batches += 1
			if not spawned_nodes.is_empty():
				res.batches += 1
				res.max_batch_ms = maxf(res.max_batch_ms, batch_ms)
				if batch_ms >= DEFAULT_STALL_WARNING_MS:
					res.stall_count += 1
			res.submitted += spawned_nodes.size()
			if batch_was_async:
				any_async_submitted = true
				res.used_async_prewarm = true
				async_batches_submitted += 1
				for di: int in range(drawn_keys.size()):
					var k := drawn_keys[di]
					if not _pending_warmed_keys.has(k):
						_pending_warmed_keys[k] = true
						_pending_warmed_entries[k] = drawn_entries[di]
						call_pending_keys.append(k)
						call_pending_entries.append(drawn_entries[di])
					var also_k := str(drawn_entries[di].get("also_warm_key", ""))
					if not also_k.is_empty() and not _pending_warmed_keys.has(also_k):
						_pending_warmed_keys[also_k] = true
						call_pending_keys.append(also_k)
				var post_pending := GameWaveShaderWarmup.get_pending_shader_compilations()
				var async_still_supported := GameWaveShaderWarmup._is_async_prewarm_supported_for_backend(_rd_backend)
				if post_pending <= 0 and async_still_supported:
					_promote_pending_warmed()
					call_pending_keys.clear()
					call_pending_entries.clear()
			else:
				for di: int in range(drawn_keys.size()):
					_owner._mark_warmed(drawn_keys[di])
					var also_k := str(drawn_entries[di].get("also_warm_key", ""))
					if not also_k.is_empty():
						_owner._mark_warmed(also_k)

			var warm_hit_no_yield := false
			if not caller_specified_batch and batch_was_async and not _rd_backend:
				var post_pending := GameWaveShaderWarmup.get_pending_shader_compilations()
				if not GameWaveShaderWarmup._is_async_prewarm_supported_for_backend(_rd_backend):
					current_async_cap = async_batch_cap
				elif post_pending <= 0 and batch_ms < DEFAULT_WARM_HIT_THRESHOLD_MS:
					current_async_cap = mini(warm_batch_cap, maxi(current_async_cap * 2, async_batch_cap))
					warm_hit_no_yield = true
				elif batch_ms >= DEFAULT_WARM_SLOW_BACKOFF_MS or post_pending >= max_pending:
					current_async_cap = async_batch_cap
			elif not caller_specified_batch and not batch_was_async:
				var concurrent_over_budget := _rd_backend and is_concurrent and batch_ms > concurrent_budget_ms
				var concurrent_cap := mini(current_sync_cap, maxi(2, eff_cap / 2)) if concurrent_over_budget else current_sync_cap
				if rd_cold_adaptive:
					if batch_ms < DEFAULT_WARM_HIT_THRESHOLD_MS and not concurrent_over_budget:
						if not batch_is_heavy_sync:
							warm_hit_streak += 1
							if warm_hit_streak >= _RD_COLD_WARM_STREAK_REQUIRED:
								current_sync_cap = mini(warm_batch_cap, maxi(current_sync_cap * 2, sync_batch_cap))
								warm_hit_streak = 0
					else:
						warm_hit_streak = 0
						var next_cap := current_sync_cap
						if current_sync_cap > sync_batch_cap and batch_ms >= DEFAULT_WARM_SLOW_BACKOFF_MS:
							next_cap = mini(next_cap, sync_batch_cap)
						if concurrent_over_budget:
							next_cap = mini(next_cap, concurrent_cap)
						current_sync_cap = next_cap
				elif batch_ms < DEFAULT_WARM_HIT_THRESHOLD_MS and not concurrent_over_budget and (_rd_backend or not is_concurrent):
					current_sync_cap = maxi(current_sync_cap, warm_batch_cap)
				else:
					var next_cap := current_sync_cap
					if not _rd_backend and is_concurrent:
						next_cap = mini(next_cap, sync_batch_cap)
					elif not _rd_backend and batch_ms >= DEFAULT_WARM_SLOW_BACKOFF_MS:
						next_cap = mini(next_cap, sync_batch_cap)
					if concurrent_over_budget:
						next_cap = mini(next_cap, concurrent_cap)
					current_sync_cap = next_cap

			if on_live_update.is_valid():
				on_live_update.call(res, 0)

			if on_batch_done.is_valid():
				on_batch_done.call(spawned_nodes.size())
			if not bool(keep_waiting.call()):
				res.cancelled = true
				break

			if not first_safe_emitted and on_first_batch_safe.is_valid():
				var emit_safe_now := false
				if batch_was_async:
					emit_safe_now = true
				elif _rd_backend:
					# Avoid treating an undersized light batch (cut short before remaining heavy sync items)
					# as a representative cold-compile probe or convergence confirmation.
					var small_light_before_heavy := (
						not batch_is_heavy_sync
						and batch.size() < eff_cap
						and GameWaveShaderWarmup._has_remaining_heavy_sync_item(entries, cursor)
					)
					if not rd_sync_cold_deferred:
						if batch_ms >= _RD_SYNC_COLD_SESSION_DEFER_MS:
							rd_sync_cold_deferred = true
							rd_sync_converged_streak = 0
						elif not small_light_before_heavy:
							emit_safe_now = true
					else:
						if batch_ms <= concurrent_budget_ms:
							if not small_light_before_heavy:
								rd_sync_converged_streak += 1
								if rd_sync_converged_streak >= _RD_SYNC_CONVERGED_STREAK_REQUIRED:
									emit_safe_now = true
						else:
							rd_sync_converged_streak = 0
				if emit_safe_now:
					first_safe_emitted = true
					is_concurrent = true
					on_first_batch_safe.call()
					if not bool(keep_waiting.call()):
						res.cancelled = true
						break

			if cursor < entries.size():
				var yields := 0 if (warm_hit_no_yield and _async_prewarm and bool(entries[cursor]["supports_prewarm_only"])) else 1
				if not batch_was_async and _rd_backend:
					if is_concurrent or rd_sync_cold_deferred:
						yields = _RD_SYNC_STALL_YIELD_FRAMES if batch_ms >= _RD_SYNC_COLD_SESSION_DEFER_MS else MIN_CONCURRENT_YIELD_FRAMES
				for _y: int in range(yields):
					var tree := _owner.get_tree()
					if tree == null or not bool(keep_waiting.call()):
						res.cancelled = true
						break
					await tree.process_frame
				if res.cancelled:
					break

		if res.cancelled or res.timed_out:
			for k: String in call_pending_keys:
				_pending_warmed_keys.erase(k)
				_pending_warmed_entries.erase(k)
		res.used_async_prewarm = any_async_submitted
		res.pending_compilations = GameWaveShaderWarmup.get_pending_shader_compilations()
		res.elapsed_ms = float(maxi(0, Time.get_ticks_usec() - began_us)) / 1000.0
		return res

	func drain(timeout_seconds: float = 15.0, can_wait: Callable = Callable()) -> _DrawResult:
		var began_us := Time.get_ticks_usec()
		var res := _DrawResult.new()
		res.used_async_prewarm = _async_prewarm
		if _disposed or not is_instance_valid(_owner) or not _owner.is_inside_tree():
			_pending_warmed_keys.clear()
			_pending_warmed_entries.clear()
			res.cancelled = true
			res.pending_compilations = GameWaveShaderWarmup.get_pending_shader_compilations()
			res.elapsed_ms = float(maxi(0, Time.get_ticks_usec() - began_us)) / 1000.0
			return res
		var deadline_us := began_us + int(maxf(0.0, timeout_seconds) * 1_000_000.0)
		var capability_lost := false
		while GameWaveShaderWarmup.get_pending_shader_compilations() > 0:
			if _disposed or not is_instance_valid(_owner) or not _owner.is_inside_tree() or (can_wait.is_valid() and not bool(can_wait.call())):
				res.cancelled = true
				break
			if (_async_prewarm or not _pending_warmed_keys.is_empty()) and not GameWaveShaderWarmup._is_async_prewarm_supported_for_backend(_rd_backend):
				capability_lost = true
				break
			if Time.get_ticks_usec() >= deadline_us:
				res.timed_out = true
				break
			var tree := _owner.get_tree()
			if tree == null:
				res.cancelled = true
				break
			await tree.process_frame
		if not res.cancelled and not res.timed_out and not capability_lost:
			if (_async_prewarm or not _pending_warmed_keys.is_empty()) and not GameWaveShaderWarmup._is_async_prewarm_supported_for_backend(_rd_backend):
				capability_lost = true
		res.pending_compilations = GameWaveShaderWarmup.get_pending_shader_compilations()
		if capability_lost:
			_async_prewarm = false
			if is_instance_valid(_owner):
				_owner._set_rig_prewarm_only(_rig, false)
			res.downgraded = true
			res.unconfirmed_items = _take_unconfirmed_items()
		elif not res.cancelled and not res.timed_out and res.pending_compilations <= 0:
			_promote_pending_warmed()
		else:
			_pending_warmed_keys.clear()
			_pending_warmed_entries.clear()
		res.elapsed_ms = float(maxi(0, Time.get_ticks_usec() - began_us)) / 1000.0
		return res

	func warm_environment(can_draw: Callable = Callable(), skip_warmed: bool = true, timeout_seconds: float = 15.0, on_compile_start: Callable = Callable()) -> _DrawResult:
		var began_us := Time.get_ticks_usec()
		var res := _DrawResult.new()
		res.used_async_prewarm = false
		if _disposed or not is_instance_valid(_owner) or not _owner.is_inside_tree():
			res.cancelled = true
			res.pending_compilations = GameWaveShaderWarmup.get_pending_shader_compilations()
			res.elapsed_ms = float(maxi(0, Time.get_ticks_usec() - began_us)) / 1000.0
			return res
		if GameWaveShaderWarmup.detect_backend() == "headless":
			res.pending_compilations = GameWaveShaderWarmup.get_pending_shader_compilations()
			res.elapsed_ms = float(maxi(0, Time.get_ticks_usec() - began_us)) / 1000.0
			return res
		if _rig == null or not is_instance_valid(_rig.viewport):
			res.cancelled = true
			res.pending_compilations = GameWaveShaderWarmup.get_pending_shader_compilations()
			res.elapsed_ms = float(maxi(0, Time.get_ticks_usec() - began_us)) / 1000.0
			return res
		var env_key := "ENV|" + _ctx_sig
		if skip_warmed and _owner._is_warmed(env_key):
			res.skipped_warmed = 1
			res.pending_compilations = GameWaveShaderWarmup.get_pending_shader_compilations()
			res.elapsed_ms = float(maxi(0, Time.get_ticks_usec() - began_us)) / 1000.0
			return res
		var keep_waiting := func() -> bool:
			return not _disposed and is_instance_valid(_owner) and _owner.is_inside_tree() and not _owner.is_queued_for_deletion() and _rig != null and is_instance_valid(_rig.viewport) and (not can_draw.is_valid() or bool(can_draw.call()))
		if not bool(keep_waiting.call()):
			res.cancelled = true
			res.pending_compilations = GameWaveShaderWarmup.get_pending_shader_compilations()
			res.elapsed_ms = float(maxi(0, Time.get_ticks_usec() - began_us)) / 1000.0
			return res

		if _async_prewarm and not GameWaveShaderWarmup._is_async_prewarm_supported_for_backend(_rd_backend):
			_async_prewarm = false
		_owner._set_rig_prewarm_only(_rig, false)
		if _owner._test_on_warm_environment.is_valid():
			_owner._test_on_warm_environment.call(_rig.viewport, GameWaveShaderWarmup.get_pending_shader_compilations())
		_owner._configure_rig_lights(_rig, _rd_backend, _LIGHT_NONE)
		_owner._ensure_unit_meshes()
		var proxy := MeshInstance3D.new()
		proxy.mesh = _owner._unit_mesh
		proxy.material_override = StandardMaterial3D.new()
		proxy.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_rig.viewport.add_child(proxy)
		_rig.viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
		var wait_draw := DisplayServer.get_name() != "headless" or _owner._test_require_draw_signal
		if on_compile_start.is_valid():
			on_compile_start.call(began_us)
		var draw_res := await _owner._await_condition_frame_draw(keep_waiting, maxf(0.01, timeout_seconds), wait_draw)
		if is_instance_valid(proxy):
			proxy.queue_free()
		if _async_prewarm and is_instance_valid(_owner) and _rig != null and is_instance_valid(_rig.viewport):
			if GameWaveShaderWarmup._is_async_prewarm_supported_for_backend(_rd_backend):
				_owner._set_rig_prewarm_only(_rig, true)
			else:
				_async_prewarm = false
				_owner._set_rig_prewarm_only(_rig, false)

		var status := str(draw_res["status"])
		if status == "cancelled" or not bool(keep_waiting.call()):
			res.cancelled = true
		elif status == "timed_out":
			res.timed_out = true
		else:
			res.submitted = 1
			res.batches = 1
			_owner._mark_warmed(env_key)
		res.pending_compilations = GameWaveShaderWarmup.get_pending_shader_compilations()
		res.elapsed_ms = float(maxi(0, Time.get_ticks_usec() - began_us)) / 1000.0
		if res.batches > 0 or res.timed_out:
			res.max_batch_ms = res.elapsed_ms
			if res.elapsed_ms >= DEFAULT_STALL_WARNING_MS:
				res.stall_count += 1
		return res

	func is_disposed() -> bool:
		return _disposed

	func dispose() -> void:
		if _disposed:
			return
		_disposed = true
		_pending_warmed_keys.clear()
		_pending_warmed_entries.clear()
		if _rig != null:
			_rig.dispose()
			_rig = null
		if is_instance_valid(_owner):
			_owner._unregister_rig(self)
		_owner = null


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
	var spot: SpotLight3D = null
	var camera: Camera3D = null
	var ctx_sig := ""

	func dispose() -> void:
		if is_instance_valid(viewport):
			viewport.queue_free()
		viewport = null
		sun = null
		omni = null
		spot = null
		camera = null


static var _pinned_materials: Dictionary = {}
static var _pinned_shaders: Dictionary = {}
static var _pin_epoch := 0
static var _test_backend_override := ""
static var _test_video_adapter_override_active := false
static var _test_video_adapter_vendor_override := ""
static var _test_video_adapter_name_override := ""
static var _test_rendering_driver_override_active := false
static var _test_rendering_driver_override := ""
static var _test_gles3_async_override_active := false
static var _test_gles3_async_supported := false
static var _test_gles3_canvas_async_override: int = -1
static var _test_rd_async_override_active := false
static var _test_rd_async_supported := false
static var _test_desktop_platform_override_active := false
static var _test_desktop_platform_override := false
static var _test_pending_compilations_provider: Callable = Callable()
static var _test_surface_arrays_readback_count := 0
static var _test_packed_scene_state_visits := 0
static var _test_node_light_rescan_count := 0

const _GLES3_SKEL_TF_FORMAT_MASK := Mesh.ARRAY_FORMAT_NORMAL | Mesh.ARRAY_FORMAT_TANGENT | Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS

var _generation := 0
var _running := false
var _last_summary: Summary = Summary.new()
var _entry_rig: _ViewportRig = null
var _unit_mesh: ArrayMesh = null
var _skinned_mesh: ArrayMesh = null
var _shared_skel_tf_material: StandardMaterial3D = null
var _format_meshes: Dictionary = {}
var _blend_shape_meshes: Dictionary = {}
var _warmed_keys: Dictionary = {}
var _ready_scopes: Dictionary = {}
var _observed_pin_epoch := _pin_epoch
var _active_tasks: Array[PrepareTask] = []
var _active_rigs: Array[_OffscreenRig] = []
var _test_host_bridge: Object = null

var _bg_active := false
var _bg_generation := 0
var _bg_queue: Array = []
var _bg_rd_backend := false
var _bg_async_prewarm := false
var _bg_gles3_async: bool:
	get:
		return _bg_async_prewarm and not _bg_rd_backend
	set(value):
		_bg_async_prewarm = value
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
var _bg_cap_lost := false
var _bg_unconfirmed_submitted := 0
var _bg_unconfirmed_keys: Array[String] = []
var _bg_drain_started_us := 0
var _bg_drain_timeout_s := 30.0
var _bg_rig: _ViewportRig = null

## Internal deterministic driver hook for headless unit tests.
var _test_batch_driver: Callable = Callable()
## Internal test hook forcing first-frame yield to wait for a draw callback even when headless.
var _test_require_draw_signal := false
## Internal test hook notified with the draw completion callback when real-draw waiting starts.
var _test_on_draw_wait_registered: Callable = Callable()
## Internal test hook notified when an offscreen rig executes [method _OffscreenRig.warm_environment].
var _test_on_warm_environment: Callable = Callable()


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
	var driver := rendering_driver_name().strip_edges().to_lower()
	if driver == "vulkan" or driver == "metal" or driver.begins_with("metal_") or driver.begins_with("metal-") or driver == "d3d12":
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


## Returns the active rendering driver name reported by [RenderingServer].
static func rendering_driver_name() -> String:
	if _test_rendering_driver_override_active:
		return _test_rendering_driver_override
	return RenderingServer.get_current_rendering_driver_name()


## Returns true on RenderingDevice backends when the active rendering driver is
## Metal, where lazy library compilation and uncached cold PSO creation benefit
## from smaller initial batches before warm-start acceleration engages.
static func is_rd_metal_driver() -> bool:
	if not is_rd_backend():
		return false
	var driver := rendering_driver_name().strip_edges().to_lower()
	return driver == "metal" or driver.begins_with("metal_") or driver.begins_with("metal-")


## Returns true on RenderingDevice backends when the active GPU is an ARM Mali
## (or Immortalis) adapter whose driver serializes shader pipeline compilation.
static func is_rd_mali_gpu() -> bool:
	if not is_rd_backend():
		return false
	return _matches_arm_mali_adapter(video_adapter_vendor(), video_adapter_name())


static func _engine_exposes_shader_async_prewarm() -> bool:
	return (
		RenderingServer.has_method(&"is_shader_async_prewarm_supported")
		and RenderingServer.has_method(&"viewport_set_shader_prewarm_only")
		and RenderingServer.has_method(&"get_pending_shader_compilations")
		and bool(RenderingServer.call(&"is_shader_async_prewarm_supported"))
	)


## Returns true on GLES3/WebGL2 backends when the active engine exposes
## non-blocking async shader prewarm (prewarm-only viewport and pending queue).
static func is_gles3_async_prewarm_supported() -> bool:
	if _test_gles3_async_override_active:
		return _test_gles3_async_supported and not is_rd_backend() and not is_headless()
	if is_headless() or is_rd_backend():
		return false
	return _engine_exposes_shader_async_prewarm()


## Returns true on GLES3 backends when the active engine also supports non-blocking
## async prewarm for 2D [code]CanvasShaderGLES3[/code] items on a prewarm-only viewport.
## Older Phase 1 GLES3 engines without this method return false so [code]canvas_2d[/code]
## items remain on the conservative synchronous batching path.
static func is_gles3_canvas_async_prewarm_supported() -> bool:
	if not is_gles3_async_prewarm_supported():
		return false
	if _test_gles3_canvas_async_override >= 0:
		return _test_gles3_canvas_async_override == 1
	if _test_gles3_async_override_active:
		return false
	if not RenderingServer.has_method(&"is_canvas_shader_async_prewarm_supported"):
		return false
	return bool(RenderingServer.call(&"is_canvas_shader_async_prewarm_supported"))


## Returns true on RenderingDevice backends (such as Forward Mobile on Metal or Vulkan)
## when the active engine exposes non-blocking async shader prewarm.
static func is_rd_async_prewarm_supported() -> bool:
	if _test_rd_async_override_active:
		return _test_rd_async_supported and is_rd_backend() and not is_headless()
	if is_headless() or not is_rd_backend():
		return false
	return _engine_exposes_shader_async_prewarm()


## Returns true when the active rendering backend exposes non-blocking async shader prewarm.
static func is_shader_async_prewarm_supported() -> bool:
	if is_headless():
		return false
	return is_rd_async_prewarm_supported() if is_rd_backend() else is_gles3_async_prewarm_supported()


static func _is_async_prewarm_supported_for_backend(rd_backend: bool) -> bool:
	return is_rd_async_prewarm_supported() if rd_backend else is_gles3_async_prewarm_supported()


## Returns the number of pending engine shader compilations when supported, or 0 otherwise.
static func get_pending_shader_compilations() -> int:
	if _test_pending_compilations_provider.is_valid():
		return maxi(0, int(_test_pending_compilations_provider.call()))
	if RenderingServer.has_method(&"get_pending_shader_compilations"):
		return maxi(0, int(RenderingServer.call(&"get_pending_shader_compilations")))
	return 0


## Returns true when running on a desktop operating system (macOS, Windows, or Linux)
## where dedicated multi-core shader compilation pools can absorb larger async batches.
static func is_desktop_platform() -> bool:
	if _test_desktop_platform_override_active:
		return _test_desktop_platform_override
	if OS.has_feature("mobile") or OS.has_feature("web"):
		return false
	return OS.has_feature("macos") or OS.has_feature("windows") or OS.has_feature("linuxbsd")


## Returns the default per-frame proxy batch size for async RenderingDevice shader prewarm
## on the active platform ([constant DEFAULT_RD_DESKTOP_ASYNC_BATCH_SIZE] on desktop,
## [constant DEFAULT_RD_ASYNC_BATCH_SIZE] on mobile).
static func default_rd_async_batch_size() -> int:
	return DEFAULT_RD_DESKTOP_ASYNC_BATCH_SIZE if is_desktop_platform() else DEFAULT_RD_ASYNC_BATCH_SIZE


## Returns the default pending compilation watermark for async RenderingDevice shader prewarm
## on the active platform ([constant DEFAULT_RD_DESKTOP_ASYNC_MAX_PENDING] on desktop,
## [constant DEFAULT_RD_ASYNC_MAX_PENDING] on mobile).
static func default_rd_async_max_pending() -> int:
	return DEFAULT_RD_DESKTOP_ASYNC_MAX_PENDING if is_desktop_platform() else DEFAULT_RD_ASYNC_MAX_PENDING


## Returns the default per-frame proxy batch size for async GLES3 shader prewarm
## on the active platform ([constant DEFAULT_GLES3_DESKTOP_ASYNC_BATCH_SIZE] on desktop,
## [constant DEFAULT_GLES3_ASYNC_BATCH_SIZE] on mobile/web).
static func default_gles3_async_batch_size() -> int:
	return DEFAULT_GLES3_DESKTOP_ASYNC_BATCH_SIZE if is_desktop_platform() else DEFAULT_GLES3_ASYNC_BATCH_SIZE


## Returns the default pending compilation watermark for async GLES3 shader prewarm
## on the active platform ([constant DEFAULT_GLES3_DESKTOP_ASYNC_MAX_PENDING] on desktop,
## [constant DEFAULT_GLES3_ASYNC_MAX_PENDING] on mobile/web).
static func default_gles3_async_max_pending() -> int:
	return DEFAULT_GLES3_DESKTOP_ASYNC_MAX_PENDING if is_desktop_platform() else DEFAULT_GLES3_ASYNC_MAX_PENDING


static func _set_test_gles3_async_prewarm(supported: bool, pending_provider: Callable = Callable()) -> void:
	_test_gles3_async_override_active = true
	_test_gles3_async_supported = supported
	_test_pending_compilations_provider = pending_provider


static func _set_test_gles3_canvas_async_prewarm(supported: bool) -> void:
	_test_gles3_canvas_async_override = 1 if supported else 0


static func _set_test_rd_async_prewarm(supported: bool, pending_provider: Callable = Callable()) -> void:
	_test_rd_async_override_active = true
	_test_rd_async_supported = supported
	_test_pending_compilations_provider = pending_provider


static func _set_test_video_adapter(vendor: String, adapter_name: String) -> void:
	_test_video_adapter_override_active = true
	_test_video_adapter_vendor_override = vendor
	_test_video_adapter_name_override = adapter_name


static func _set_test_rendering_driver(driver_name: String) -> void:
	_test_rendering_driver_override_active = true
	_test_rendering_driver_override = driver_name


static func _set_test_desktop_platform(is_desktop: bool) -> void:
	_test_desktop_platform_override_active = true
	_test_desktop_platform_override = is_desktop


## Removes cached warmup plan files under [param cache_dir].
static func clear_plan_cache(cache_dir: String = DEFAULT_CACHE_DIR) -> void:
	_Plan.clear_cache_dir(cache_dir)


## Returns the number of lightweight texture-free material templates currently pinned in memory.
static func pinned_material_count() -> int:
	return _pinned_materials.size()


## Returns the number of standalone [Shader] resources currently pinned in memory.
static func pinned_shader_count() -> int:
	return _pinned_shaders.size()


## Releases all pinned lightweight material templates and standalone shaders held in process memory.
## Call when resetting or switching games within a single host process.
static func clear_pinned() -> void:
	_pinned_materials.clear()
	_pinned_shaders.clear()
	_pin_epoch += 1


static func _recommended_batch_size(offscreen: bool = true) -> int:
	if is_headless():
		return 0
	if is_rd_backend():
		if offscreen and is_rd_async_prewarm_supported():
			return default_rd_async_batch_size()
		if is_rd_mali_gpu():
			return DEFAULT_RD_MALI_COLD_BATCH_SIZE
		if is_rd_metal_driver():
			return DEFAULT_RD_METAL_COLD_BATCH_SIZE
		return DEFAULT_RD_BATCH_SIZE
	if offscreen and is_gles3_async_prewarm_supported():
		return default_gles3_async_batch_size()
	return DEFAULT_GLES3_BATCH_SIZE


static func _pin_shader(shader: Shader) -> bool:
	if shader == null:
		return false
	var rid := shader.get_rid()
	var path := shader.resource_path
	var key := path if path.begins_with("res://") else ("SH_RID:%d" % rid.get_id())
	if _pinned_shaders.has(key):
		return true
	if _pinned_shaders.size() >= MAX_PINNED_SHADERS:
		return false
	_pinned_shaders[key] = shader
	return true


static func _pin_material(mat: Material, already_texture_free: bool = false) -> bool:
	if mat == null:
		return false
	if mat is ShaderMaterial:
		var sm := mat as ShaderMaterial
		if sm.shader == null:
			return false
		var _mat_rid := sm.get_rid()
		return _pin_shader(sm.shader)
	if mat is BaseMaterial3D:
		var rd := is_rd_backend()
		var sig := _Plan.material_signature(mat, rd)
		if _pinned_materials.has(sig):
			return true
		if _pinned_materials.size() >= MAX_PINNED_MATERIALS:
			return false
		var clone: BaseMaterial3D = (mat as BaseMaterial3D) if already_texture_free else _Plan.clone_texture_free_base_material(mat as BaseMaterial3D, rd)
		if clone == null:
			return false
		var _clone_rid := clone.get_rid()
		_pinned_materials[sig] = clone
		return true
	var mat_rid := mat.get_rid()
	var fallback_key := "MAT_RID:%d" % mat_rid.get_id()
	if _pinned_materials.has(fallback_key):
		return true
	if _pinned_materials.size() >= MAX_PINNED_MATERIALS:
		return false
	_pinned_materials[fallback_key] = mat
	return true


static func _context_from_viewport(vp: Viewport, env_override: Environment = null) -> _RenderContext:
	var ctx := _RenderContext.new()
	if vp != null and is_instance_valid(vp):
		ctx.msaa_3d = int(vp.msaa_3d)
		ctx.msaa_2d = int(vp.msaa_2d)
		ctx.use_hdr_2d = 1 if vp.use_hdr_2d else 0
		ctx.screen_space_aa = int(vp.screen_space_aa)
		ctx.scaling_3d_mode = int(vp.scaling_3d_mode)
		ctx.use_debanding = 1 if vp.use_debanding else 0
		ctx.scaling_3d_scale = vp.scaling_3d_scale
		if env_override != null:
			ctx.environment = env_override
		elif vp.world_3d != null and vp.world_3d.environment != null:
			ctx.environment = vp.world_3d.environment
	elif env_override != null:
		ctx.environment = env_override
	return ctx


static func _item_from_material(mat: Material, kind: StringName = &"mesh", light_combo: int = _LIGHT_NONE) -> _WarmItem:
	var eff_kind := kind
	var eff_combo := light_combo
	if eff_kind == &"mesh" and mat is ShaderMaterial:
		var sh := (mat as ShaderMaterial).shader
		if sh != null and sh.code.contains("shader_type canvas_item"):
			eff_kind = &"canvas_2d"
			eff_combo = _LIGHT_NONE
	var item := _WarmItem.new()
	item.material = mat
	item.kind = eff_kind
	item.light_combo = eff_combo
	if eff_kind == &"canvas_2d":
		item.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return item


static func _item_from_shader(shader: Shader, kind: StringName = &"mesh") -> _WarmItem:
	var item := _WarmItem.new()
	item.shader = shader
	if shader != null and shader.code.contains("shader_type canvas_item"):
		item.kind = &"canvas_2d"
		item.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	else:
		item.kind = kind
	return item


static func _extract_items_from_node(root: Node, strip_textures: bool = true, include_lights: bool = true, light_box: Variant = null) -> Array[_WarmItem]:
	var out: Array[_WarmItem] = []
	if root == null or not is_instance_valid(root):
		return out
	var rd := is_rd_backend()
	var has_dir_shadow := false
	var has_omni := false
	var has_spot := false
	var geometries: Array[GeometryInstance3D] = []
	var canvas_items: Array[CanvasItem] = []
	var stack: Array = [[root, true]]
	while not stack.is_empty():
		var frame: Array = stack.pop_back()
		var node: Node = frame[0] as Node
		var parent_vis: bool = bool(frame[1])
		if not is_instance_valid(node) or node.has_meta("_gw_warmup_internal"):
			continue
		var node_vis := parent_vis and (node == root or not (node is Node3D) or (node as Node3D).visible)
		if node is DirectionalLight3D:
			var dl := node as DirectionalLight3D
			if node_vis and dl.visible and dl.shadow_enabled:
				has_dir_shadow = true
		elif node is OmniLight3D:
			if node_vis and (node as OmniLight3D).visible:
				has_omni = true
		elif node is SpotLight3D:
			if node_vis and (node as SpotLight3D).visible:
				has_spot = true
		elif node is GeometryInstance3D:
			geometries.append(node as GeometryInstance3D)
		elif node is CanvasItem:
			var ci := node as CanvasItem
			if ci.material is ShaderMaterial and (ci.material as ShaderMaterial).shader != null:
				canvas_items.append(ci)
		for child: Node in node.get_children():
			stack.append([child, node_vis])

	if light_box is Dictionary:
		var box := light_box as Dictionary
		if has_dir_shadow:
			box["dir_shadow"] = true
		if has_omni:
			box["omni"] = true
		if has_spot:
			box["spot"] = true

	var combos: Array[int] = [_LIGHT_NONE]
	if include_lights and not rd:
		if has_omni:
			combos.append(_LIGHT_OMNI)
		if has_spot:
			combos.append(_LIGHT_SPOT)
		if has_omni and has_spot:
			combos.append(_LIGHT_OMNI_SPOT)

	var seen: Dictionary = {}
	for geo: GeometryInstance3D in geometries:
		_extract_geometry_warm_items(geo, out, seen, rd, combos, strip_textures)
	for ci: CanvasItem in canvas_items:
		var sm := ci.material as ShaderMaterial
		var sig := _Plan.material_signature(sm, rd)
		if sig == "SM_EMPTY":
			continue
		var item_key := _Plan.build_item_key(sig, rd, &"canvas_2d", GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, false, false, _LIGHT_NONE)
		if seen.has(item_key):
			continue
		seen[item_key] = true
		var wi := _WarmItem.new()
		wi.material = sm
		wi.kind = &"canvas_2d"
		wi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		wi.light_combo = _LIGHT_NONE
		wi.strip_textures = strip_textures
		out.append(wi)
	return out


static func _packed_scene_node_is_visible(state: SceneState, node_idx: int) -> bool:
	for p: int in range(state.get_node_property_count(node_idx)):
		if str(state.get_node_property_name(node_idx, p)) == "visible":
			var val: Variant = state.get_node_property_value(node_idx, p)
			if val is bool and not bool(val):
				return false
	return true


static func _record_packed_scene_node_light(state: SceneState, node_idx: int, flags: Variant) -> void:
	if not (flags is Dictionary):
		return
	var out_flags := flags as Dictionary
	var node_type: String = str(state.get_node_type(node_idx))
	if node_type == "OmniLight3D":
		if _packed_scene_node_is_visible(state, node_idx):
			out_flags["omni"] = true
	elif node_type == "SpotLight3D":
		if _packed_scene_node_is_visible(state, node_idx):
			out_flags["spot"] = true
	elif node_type == "DirectionalLight3D":
		if _packed_scene_node_is_visible(state, node_idx):
			for p: int in range(state.get_node_property_count(node_idx)):
				if str(state.get_node_property_name(node_idx, p)) == "shadow_enabled":
					if bool(state.get_node_property_value(node_idx, p)):
						out_flags["dir_shadow"] = true


static func _packed_scene_visit_key(scene: PackedScene) -> String:
	if scene == null:
		return ""
	if scene.resource_path.begins_with("res://"):
		return scene.resource_path
	return "PS:%d" % scene.get_instance_id()


static func _collect_packed_scene_lights(scene: PackedScene, flags: Dictionary, visited: Dictionary, depth: int) -> void:
	if scene == null or depth > _Plan.MAX_DEPENDENCY_DEPTH:
		return
	var vkey := _packed_scene_visit_key(scene)
	if vkey.is_empty() or visited.has(vkey):
		return
	visited[vkey] = true
	var state := scene.get_state()
	if state != null:
		_test_packed_scene_state_visits += 1
		for node_idx: int in range(state.get_node_count()):
			_record_packed_scene_node_light(state, node_idx, flags)
			var sub_ps := state.get_node_instance(node_idx)
			if sub_ps != null:
				_collect_packed_scene_lights(sub_ps, flags, visited, depth + 1)
	var scene_path := scene.resource_path
	if scene_path.begins_with("res://"):
		var deps := ResourceLoader.get_dependencies(scene_path)
		for raw_dep: String in deps:
			var dep_path := _Plan.extract_dependency_path(raw_dep)
			if not dep_path.begins_with("res://") or visited.has(dep_path):
				continue
			var lower := dep_path.to_lower()
			if (lower.ends_with(".tscn") or lower.ends_with(".scn")) and ResourceLoader.exists(dep_path):
				var sub_loaded := load(dep_path) as PackedScene
				if sub_loaded != null:
					_collect_packed_scene_lights(sub_loaded, flags, visited, depth + 1)


static func _extract_items_from_packed_scene(scene: PackedScene, strip_textures: bool = true, include_lights: bool = true, light_box: Variant = null) -> Array[_WarmItem]:
	var out: Array[_WarmItem] = []
	if scene == null:
		return out
	var rd := is_rd_backend()
	var light_flags := {"omni": false, "spot": false, "dir_shadow": false}
	var seen: Dictionary = {}
	_extract_packed_scene_state(scene, out, seen, rd, [_LIGHT_NONE], strip_textures, {}, 0, light_flags)
	if light_box is Dictionary:
		var box := light_box as Dictionary
		if bool(light_flags["dir_shadow"]):
			box["dir_shadow"] = true
		if bool(light_flags["omni"]):
			box["omni"] = true
		if bool(light_flags["spot"]):
			box["spot"] = true
	if include_lights and not rd:
		_propagate_gles3_light_combos(out, bool(light_flags["omni"]), bool(light_flags["spot"]))
	return out


static func _normalize_scene_node_path(raw: NodePath) -> String:
	var s := str(raw).strip_edges()
	while s.begins_with("./"):
		s = s.substr(2)
	if s.is_empty() or s == ".":
		return "."
	return s


static func _build_state_instanced_map(state: SceneState) -> Dictionary:
	var inst_map: Dictionary = {}
	if state == null:
		return inst_map
	for i: int in range(state.get_node_count()):
		var sub_ps := state.get_node_instance(i)
		if sub_ps != null:
			inst_map[_normalize_scene_node_path(state.get_node_path(i))] = sub_ps
	return inst_map


static func _build_state_node_type_map(state: SceneState) -> Dictionary:
	var type_map: Dictionary = {}
	if state == null:
		return type_map
	for i: int in range(state.get_node_count()):
		var ntype := str(state.get_node_type(i))
		if not ntype.is_empty():
			type_map[_normalize_scene_node_path(state.get_node_path(i))] = ntype
	return type_map


static func _kind_from_node_type(node_type: String) -> Dictionary:
	var kind: StringName = &"mesh"
	var use_colors := false
	var is_canvas := false
	if node_type == "MultiMeshInstance3D":
		kind = &"multimesh"
	elif node_type == "CPUParticles3D":
		kind = &"cpu_particles"
		use_colors = true
	elif node_type == "GPUParticles3D":
		kind = &"gpu_particles"
	elif node_type == "Label3D":
		kind = &"label3d"
	elif node_type == "Sprite3D" or node_type == "AnimatedSprite3D":
		kind = &"sprite3d"
	elif not node_type.is_empty() and ClassDB.is_parent_class(node_type, "CanvasItem"):
		kind = &"canvas_2d"
		is_canvas = true
	return {"kind": kind, "use_colors": use_colors, "is_canvas": is_canvas}


static func _find_instanced_source_for_path(cur_path: String, instanced_map: Dictionary) -> Dictionary:
	if instanced_map.is_empty():
		return {}
	if instanced_map.has(cur_path):
		return {"scene": instanced_map[cur_path], "rel_path": "."}
	var best_prefix := ""
	var best_len := -1
	for raw_prefix: Variant in instanced_map.keys():
		var prefix := str(raw_prefix)
		if prefix == ".":
			if best_len < 0:
				best_prefix = prefix
				best_len = 0
		elif cur_path.begins_with(prefix + "/"):
			if prefix.length() > best_len:
				best_prefix = prefix
				best_len = prefix.length()
	if best_len < 0:
		return {}
	var rel_path := cur_path if best_prefix == "." else cur_path.substr(best_prefix.length() + 1)
	return {"scene": instanced_map[best_prefix], "rel_path": rel_path}


static func _resolve_packed_scene_node_info(scene: PackedScene, rel_path: String, depth: int = 0) -> Dictionary:
	if scene == null or depth > _Plan.MAX_DEPENDENCY_DEPTH:
		return {}
	var state := scene.get_state()
	if state == null:
		return {}
	var inst_map := _build_state_instanced_map(state)
	var info: Dictionary = {}
	var nested := _find_instanced_source_for_path(rel_path, inst_map)
	if not nested.is_empty():
		info = _resolve_packed_scene_node_info(nested["scene"] as PackedScene, str(nested["rel_path"]), depth + 1)

	var target_idx := -1
	var parent_type_by_path: Dictionary = {}
	for i: int in range(state.get_node_count()):
		var npath := _normalize_scene_node_path(state.get_node_path(i))
		var ntype := str(state.get_node_type(i))
		if not ntype.is_empty():
			parent_type_by_path[npath] = ntype
		if npath == rel_path:
			target_idx = i
			break
	if target_idx < 0:
		return info

	var node_type := str(state.get_node_type(target_idx))
	if node_type.is_empty():
		node_type = str(info.get("node_type", ""))
	var kind_info := _kind_from_node_type(node_type) if not node_type.is_empty() else {
		"kind": info.get("kind", &"mesh"),
		"use_colors": bool(info.get("use_colors", false)),
		"is_canvas": bool(info.get("is_canvas", false)),
	}
	var kind: StringName = kind_info["kind"] as StringName
	var use_colors: bool = bool(kind_info["use_colors"])
	var use_custom_data: bool = bool(info.get("use_custom_data", false))
	var is_canvas: bool = bool(kind_info["is_canvas"])
	var cast_shadow: int = int(info.get("cast_shadow", GeometryInstance3D.SHADOW_CASTING_SETTING_ON))
	var is_skinned: bool = bool(info.get("is_skinned", false))
	var node_mesh: Mesh = info.get("mesh", null) as Mesh

	var prop_count := state.get_node_property_count(target_idx)
	for p: int in range(prop_count):
		var pname: String = str(state.get_node_property_name(target_idx, p))
		var pval: Variant = state.get_node_property_value(target_idx, p)
		if pname == "cast_shadow" and pval is int:
			cast_shadow = int(pval)
		elif pname == "skin" and pval is Skin:
			is_skinned = true
		elif pname == "skeleton" and pval is NodePath and not (pval as NodePath).is_empty():
			is_skinned = true
		elif pname == "mesh" and pval is Mesh:
			node_mesh = pval as Mesh
		elif pname == "multimesh" and pval is MultiMesh:
			var mm := pval as MultiMesh
			use_colors = mm.use_colors
			use_custom_data = mm.use_custom_data
			if mm.mesh != null:
				node_mesh = mm.mesh

	if not is_skinned and node_type == "MeshInstance3D" and node_mesh != null and node_mesh.get_surface_count() > 0:
		var parent_path := _normalize_scene_node_path(state.get_node_path(target_idx, true))
		if str(parent_type_by_path.get(parent_path, "")) == "Skeleton3D":
			var vf0 := _surface_vertex_format_mask(node_mesh, 0)
			if (vf0 & Mesh.ARRAY_FORMAT_BONES) != 0 and (vf0 & Mesh.ARRAY_FORMAT_WEIGHTS) != 0:
				is_skinned = true

	if is_skinned and (node_type == "MeshInstance3D" or (node_type.is_empty() and node_mesh != null)):
		kind = &"skinned"

	return {
		"found": true,
		"node_type": node_type,
		"kind": kind,
		"use_colors": use_colors,
		"use_custom_data": use_custom_data,
		"is_canvas": is_canvas,
		"cast_shadow": cast_shadow,
		"is_skinned": is_skinned,
		"mesh": node_mesh,
	}


static func _extract_packed_scene_node(
		state: SceneState,
		node_idx: int,
		out: Array[_WarmItem],
		seen: Dictionary,
		rd: bool,
		combos: Array[int],
		strip_textures: bool,
		instanced_map: Dictionary = {},
		node_type_map: Dictionary = {},
) -> void:
	var node_type: String = str(state.get_node_type(node_idx))
	var inherited: Dictionary = {}
	if node_type.is_empty() and not instanced_map.is_empty():
		var cur_path := _normalize_scene_node_path(state.get_node_path(node_idx))
		var src := _find_instanced_source_for_path(cur_path, instanced_map)
		if not src.is_empty():
			inherited = _resolve_packed_scene_node_info(src["scene"] as PackedScene, str(src["rel_path"]), 0)
	if node_type.is_empty() and not inherited.is_empty():
		node_type = str(inherited.get("node_type", ""))

	var kind_info := _kind_from_node_type(node_type) if not node_type.is_empty() else {
		"kind": inherited.get("kind", &"mesh"),
		"use_colors": bool(inherited.get("use_colors", false)),
		"is_canvas": bool(inherited.get("is_canvas", false)),
	}
	var kind: StringName = kind_info["kind"] as StringName
	var use_colors: bool = bool(kind_info["use_colors"])
	var use_custom_data: bool = bool(inherited.get("use_custom_data", false))
	var is_canvas: bool = bool(kind_info["is_canvas"])
	var cast_shadow: int = int(inherited.get("cast_shadow", GeometryInstance3D.SHADOW_CASTING_SETTING_ON))
	var is_skinned: bool = bool(inherited.get("is_skinned", false))
	var skeleton_cleared := false
	var node_mesh: Mesh = inherited.get("mesh", null) as Mesh
	var has_mesh_prop := node_mesh != null
	var has_override_prop := false
	var surface_overrides: Dictionary = {}
	var prop_count := state.get_node_property_count(node_idx)
	for p: int in range(prop_count):
		var pname_pre: String = str(state.get_node_property_name(node_idx, p))
		var pval_pre: Variant = state.get_node_property_value(node_idx, p)
		if pname_pre == "cast_shadow" and pval_pre is int:
			cast_shadow = int(pval_pre)
		elif pname_pre == "skin" and pval_pre is Skin:
			is_skinned = true
		elif pname_pre == "skeleton" and pval_pre is NodePath:
			if (pval_pre as NodePath).is_empty():
				skeleton_cleared = true
			else:
				skeleton_cleared = false
				is_skinned = true
		elif pname_pre == "mesh" and pval_pre is Mesh:
			node_mesh = pval_pre as Mesh
			has_mesh_prop = true
		elif pname_pre == "multimesh" and pval_pre is MultiMesh:
			var mm_pre := pval_pre as MultiMesh
			use_colors = mm_pre.use_colors
			use_custom_data = mm_pre.use_custom_data
			if mm_pre.mesh != null:
				node_mesh = mm_pre.mesh
				has_mesh_prop = true
		elif pname_pre == "material_override" and pval_pre is Material:
			has_override_prop = true
		elif pname_pre.begins_with("surface_material_override/") and pval_pre is Material:
			var s_str := pname_pre.get_slice("/", 1)
			if s_str.is_valid_int():
				surface_overrides[int(s_str)] = true
	if is_skinned and (node_type == "MeshInstance3D" or (node_type.is_empty() and (has_mesh_prop or has_override_prop or not surface_overrides.is_empty()))):
		kind = &"skinned"

	var need_vf := rd or kind == &"skinned"
	var default_raw_vf := _surface_format_flags(node_mesh, 0) if need_vf and node_mesh != null and node_mesh.get_surface_count() > 0 else 0
	var default_vf := default_raw_vf & _VERTEX_FORMAT_RELEVANT_MASK
	var default_8w := (default_raw_vf & Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS) != 0
	var allow_blend_shape := not rd and not is_canvas and kind != &"multimesh" and kind != &"cpu_particles" and kind != &"gpu_particles"
	var bs_skinned := false if skeleton_cleared else is_skinned
	if not bs_skinned and not skeleton_cleared and node_type == "MeshInstance3D" and node_mesh != null:
		var bs_parent_path := _normalize_scene_node_path(state.get_node_path(node_idx, true))
		if str(node_type_map.get(bs_parent_path, "")) == "Skeleton3D":
			bs_skinned = true

	for p: int in range(prop_count):
		var pname: String = str(state.get_node_property_name(node_idx, p))
		var val: Variant = state.get_node_property_value(node_idx, p)
		if val is Material:
			var mat_is_canvas := is_canvas
			if not mat_is_canvas and val is ShaderMaterial:
				var sm_check := val as ShaderMaterial
				if sm_check.shader != null and sm_check.shader.code.contains("shader_type canvas_item"):
					mat_is_canvas = true
			if mat_is_canvas:
				if val is ShaderMaterial and (val as ShaderMaterial).shader != null:
					_append_extracted_canvas_item(val as ShaderMaterial, out, seen, rd, strip_textures)
			else:
				var eff_cs := GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if pname == "material_overlay" else cast_shadow
				if not rd and kind == &"skinned" and (pname == "material_override" or pname == "material_overlay") and node_mesh != null and node_mesh.get_surface_count() > 1:
					for s: int in range(node_mesh.get_surface_count()):
						var surf_raw_vf := _surface_format_flags(node_mesh, s)
						var surf_vf := surf_raw_vf & _VERTEX_FORMAT_RELEVANT_MASK
						var surf_8w := (surf_raw_vf & Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS) != 0
						_append_extracted_material_chain(val as Material, kind, eff_cs, use_colors, use_custom_data, out, seen, rd, combos, strip_textures, surf_vf, surf_8w)
				else:
					var mat_vf := default_vf
					var mat_8w := default_8w
					if need_vf and pname.begins_with("surface_material_override/"):
						var surf_str := pname.get_slice("/", 1)
						if surf_str.is_valid_int() and node_mesh != null:
							var surf_idx := int(surf_str)
							if surf_idx >= 0 and surf_idx < node_mesh.get_surface_count():
								var surf_raw_vf := _surface_format_flags(node_mesh, surf_idx)
								mat_vf = surf_raw_vf & _VERTEX_FORMAT_RELEVANT_MASK
								mat_8w = (surf_raw_vf & Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS) != 0
					_append_extracted_material_chain(val as Material, kind, eff_cs, use_colors, use_custom_data, out, seen, rd, combos, strip_textures, mat_vf, mat_8w)
		elif val is Shader:
			var sm := ShaderMaterial.new()
			sm.shader = val as Shader
			if is_canvas or (val as Shader).code.contains("shader_type canvas_item"):
				_append_extracted_canvas_item(sm, out, seen, rd, strip_textures)
			else:
				_append_extracted_material_chain(sm, kind, cast_shadow, use_colors, use_custom_data, out, seen, rd, combos, strip_textures, default_vf, default_8w)
		elif val is Mesh:
			var mesh := val as Mesh
			for s: int in range(mesh.get_surface_count()):
				var smat := mesh.surface_get_material(s)
				var raw_vf := _surface_format_flags(mesh, s) if need_vf else 0
				var vf := raw_vf & _VERTEX_FORMAT_RELEVANT_MASK
				var is_8w := (raw_vf & Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS) != 0
				if smat != null:
					_append_extracted_material_chain(smat, kind, cast_shadow, use_colors, use_custom_data, out, seen, rd, combos, strip_textures, vf, is_8w)
				elif not has_override_prop and not surface_overrides.has(s):
					_append_extracted_material_chain(null, kind, cast_shadow, use_colors, use_custom_data, out, seen, rd, combos, strip_textures, vf, is_8w)
			if allow_blend_shape and mesh != node_mesh and _mesh_blend_shape_count(mesh) > 0:
				for s: int in range(mesh.get_surface_count()):
					_append_extracted_blend_shape_item(_surface_format_flags(mesh, s), bs_skinned, out, seen, rd)
		elif val is MultiMesh:
			var mm := val as MultiMesh
			if mm.mesh != null:
				for s: int in range(mm.mesh.get_surface_count()):
					var mmat := mm.mesh.surface_get_material(s)
					var vf := _surface_vertex_format_mask(mm.mesh, s) if rd else 0
					_append_extracted_material_chain(mmat, &"multimesh", cast_shadow, mm.use_colors, mm.use_custom_data, out, seen, rd, combos, strip_textures, vf)

	if allow_blend_shape and node_mesh != null and _mesh_blend_shape_count(node_mesh) > 0:
		for s: int in range(node_mesh.get_surface_count()):
			_append_extracted_blend_shape_item(_surface_format_flags(node_mesh, s), bs_skinned, out, seen, rd)


static func _extract_packed_scene_state(
		scene: PackedScene,
		out: Array[_WarmItem],
		seen: Dictionary,
		rd: bool,
		combos: Array[int],
		strip_textures: bool,
		visited: Dictionary,
		depth: int,
		light_flags: Variant = null,
) -> void:
	if scene == null or depth > _Plan.MAX_DEPENDENCY_DEPTH:
		return
	var vkey := _packed_scene_visit_key(scene)
	if vkey.is_empty() or visited.has(vkey):
		return
	visited[vkey] = true
	var state := scene.get_state()
	if state != null:
		_test_packed_scene_state_visits += 1
		var instanced_map := _build_state_instanced_map(state)
		var node_type_map := _build_state_node_type_map(state)
		for node_idx: int in range(state.get_node_count()):
			_record_packed_scene_node_light(state, node_idx, light_flags)
			var sub_ps := state.get_node_instance(node_idx)
			if sub_ps != null:
				_extract_packed_scene_state(sub_ps, out, seen, rd, combos, strip_textures, visited, depth + 1, light_flags)
			_extract_packed_scene_node(state, node_idx, out, seen, rd, combos, strip_textures, instanced_map, node_type_map)

	var scene_path := scene.resource_path
	if scene_path.begins_with("res://"):
		_collect_packed_scene_dep_items(scene_path, out, seen, rd, combos, strip_textures, visited, depth, light_flags)


static func _append_extracted_canvas_item(
		sm: ShaderMaterial,
		out: Array[_WarmItem],
		seen: Dictionary,
		rd: bool,
		strip_textures: bool,
) -> void:
	if sm == null or sm.shader == null:
		return
	var sig := _Plan.material_signature(sm, rd)
	if sig == "SM_EMPTY":
		return
	var item_key := _Plan.build_item_key(sig, rd, &"canvas_2d", GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, false, false, _LIGHT_NONE)
	if seen.has(item_key):
		return
	seen[item_key] = true
	var wi := _WarmItem.new()
	wi.material = sm
	wi.kind = &"canvas_2d"
	wi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	wi.light_combo = _LIGHT_NONE
	wi.strip_textures = strip_textures
	out.append(wi)


static func _collect_packed_scene_dep_items(
		res_path: String,
		out: Array[_WarmItem],
		seen: Dictionary,
		rd: bool,
		combos: Array[int],
		strip_textures: bool,
		visited: Dictionary,
		depth: int,
		light_flags: Variant = null,
) -> void:
	if depth > _Plan.MAX_DEPENDENCY_DEPTH:
		return
	var deps := ResourceLoader.get_dependencies(res_path)
	for raw_dep: String in deps:
		var dep_path := _Plan.extract_dependency_path(raw_dep)
		if not dep_path.begins_with("res://") or visited.has(dep_path):
			continue
		var lower := dep_path.to_lower()
		if lower.ends_with(".gdshader"):
			visited[dep_path] = true
			if ResourceLoader.exists(dep_path):
				var sh := load(dep_path) as Shader
				if sh != null:
					var sm := ShaderMaterial.new()
					sm.shader = sh
					if sh.code.contains("shader_type canvas_item"):
						_append_extracted_canvas_item(sm, out, seen, rd, strip_textures)
					else:
						_append_extracted_material_chain(sm, &"mesh", GeometryInstance3D.SHADOW_CASTING_SETTING_ON, false, false, out, seen, rd, combos, strip_textures, 0)
		elif lower.ends_with(".tres") or lower.ends_with(".material"):
			visited[dep_path] = true
			if ResourceLoader.exists(dep_path):
				var loaded := load(dep_path)
				if loaded is Material:
					if loaded is ShaderMaterial and (loaded as ShaderMaterial).shader != null and (loaded as ShaderMaterial).shader.code.contains("shader_type canvas_item"):
						_append_extracted_canvas_item(loaded as ShaderMaterial, out, seen, rd, strip_textures)
					else:
						_append_extracted_material_chain(loaded as Material, &"mesh", GeometryInstance3D.SHADOW_CASTING_SETTING_ON, false, false, out, seen, rd, combos, strip_textures, 0)
		elif lower.ends_with(".tscn") or lower.ends_with(".scn"):
			if ResourceLoader.exists(dep_path):
				var sub_ps := load(dep_path) as PackedScene
				if sub_ps != null:
					_extract_packed_scene_state(sub_ps, out, seen, rd, combos, strip_textures, visited, depth + 1, light_flags)
				else:
					visited[dep_path] = true
					_collect_packed_scene_dep_items(dep_path, out, seen, rd, combos, strip_textures, visited, depth + 1, light_flags)


static func _surface_format_flags(mesh: Mesh, surface_idx: int) -> int:
	if mesh == null or surface_idx < 0 or surface_idx >= mesh.get_surface_count():
		return 0
	if mesh is ArrayMesh:
		return (mesh as ArrayMesh).surface_get_format(surface_idx)
	_test_surface_arrays_readback_count += 1
	var arrays := mesh.surface_get_arrays(surface_idx)
	if arrays.size() < Mesh.ARRAY_MAX:
		return 0
	var mask := 0
	if arrays[Mesh.ARRAY_NORMAL] != null:
		mask |= Mesh.ARRAY_FORMAT_NORMAL
	if arrays[Mesh.ARRAY_TANGENT] != null:
		mask |= Mesh.ARRAY_FORMAT_TANGENT
	if arrays[Mesh.ARRAY_COLOR] != null:
		mask |= Mesh.ARRAY_FORMAT_COLOR
	if arrays[Mesh.ARRAY_TEX_UV] != null:
		mask |= Mesh.ARRAY_FORMAT_TEX_UV
	if arrays[Mesh.ARRAY_TEX_UV2] != null:
		mask |= Mesh.ARRAY_FORMAT_TEX_UV2
	if arrays[Mesh.ARRAY_BONES] != null:
		mask |= Mesh.ARRAY_FORMAT_BONES
		var verts: Variant = arrays[Mesh.ARRAY_VERTEX]
		var bones: Variant = arrays[Mesh.ARRAY_BONES]
		var vert_count := 0
		if verts is PackedVector3Array:
			vert_count = (verts as PackedVector3Array).size()
		elif verts is PackedVector2Array:
			vert_count = (verts as PackedVector2Array).size()
			mask |= Mesh.ARRAY_FLAG_USE_2D_VERTICES
		if vert_count > 0 and bones is PackedInt32Array and (bones as PackedInt32Array).size() >= vert_count * 8:
			mask |= Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS
	if arrays[Mesh.ARRAY_WEIGHTS] != null:
		mask |= Mesh.ARRAY_FORMAT_WEIGHTS
	return mask


static func _surface_vertex_format_mask(mesh: Mesh, surface_idx: int) -> int:
	return _surface_format_flags(mesh, surface_idx) & _VERTEX_FORMAT_RELEVANT_MASK


static func _mesh_blend_shape_count(mesh: Mesh) -> int:
	if mesh is ArrayMesh:
		return (mesh as ArrayMesh).get_blend_shape_count()
	return 0


static func _blend_shape_mask_for_surface(surface_format: int, is_skinned: bool) -> int:
	var mask := 0
	if (surface_format & Mesh.ARRAY_FORMAT_NORMAL) != 0:
		mask |= _BS_FLAG_NORMAL
	if (surface_format & Mesh.ARRAY_FORMAT_TANGENT) != 0:
		mask |= _BS_FLAG_TANGENT
	if is_skinned and (surface_format & Mesh.ARRAY_FORMAT_BONES) != 0:
		mask |= _BS_FLAG_SKELETON
		if (surface_format & Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS) != 0:
			mask |= _BS_FLAG_EIGHT_WEIGHTS
	return mask


static func _blend_shape_item_key(bs_mask: int) -> String:
	return "GL|BS|m=%d" % bs_mask


static func _make_blend_shape_proxy_material() -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.disable_fog = true
	mat.disable_ambient_light = true
	return mat


static func _append_extracted_blend_shape_item(
		surface_format: int,
		is_skinned: bool,
		out: Array[_WarmItem],
		seen: Dictionary,
		rd: bool,
) -> void:
	if rd or (surface_format & Mesh.ARRAY_FLAG_USE_2D_VERTICES) != 0:
		return
	var bs_mask := _blend_shape_mask_for_surface(surface_format, is_skinned)
	var item_key := _blend_shape_item_key(bs_mask)
	if seen.has(item_key):
		return
	seen[item_key] = true
	var wi := _WarmItem.new()
	wi.key = item_key
	wi.material = _make_blend_shape_proxy_material()
	wi.kind = &"blend_shape"
	wi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	wi.light_combo = _LIGHT_NONE
	wi.blend_shape_mask = bs_mask
	wi.strip_textures = false
	out.append(wi)


static func _extract_shader_deps(scene_or_res_path: String) -> Array[Shader]:
	return _Plan.extract_shader_deps(scene_or_res_path)


static func _material_uses_lighting(mat: Material) -> bool:
	if mat == null:
		return true
	if mat is BaseMaterial3D:
		return (mat as BaseMaterial3D).shading_mode != BaseMaterial3D.SHADING_MODE_UNSHADED
	if mat is ShaderMaterial:
		var sh := (mat as ShaderMaterial).shader
		if sh == null:
			return false
		return not sh.code.contains("unshaded")
	return true


static func _append_extracted_material_chain(
		mat: Material,
		kind: StringName,
		cast_shadow: int,
		use_colors: bool,
		use_custom_data: bool,
		out: Array[_WarmItem],
		seen: Dictionary,
		rd: bool,
		combos: Array[int],
		strip_textures: bool,
		vertex_format_mask: int = 0,
		skel_eight_weights: bool = false,
) -> void:
	var cur: Material = mat
	var depth := 0
	var visited: Dictionary = {}
	while depth < _Plan.MAX_NEXT_PASS_DEPTH:
		if cur != null:
			var mid := cur.get_instance_id()
			if visited.has(mid):
				break
			visited[mid] = true
		var eff: Material = cur
		if eff == null and depth == 0:
			eff = StandardMaterial3D.new()
		if eff == null:
			break
		var sig := _Plan.material_signature(eff, rd)
		if sig != "SM_EMPTY":
			var shadow_sensitive := _Plan.material_is_shadow_sensitive(eff)
			var uses_lights := _material_uses_lighting(eff) and cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
			var item_combos: Array[int] = combos if uses_lights else ([_LIGHT_NONE] as Array[int])
			var vf := (vertex_format_mask & _VERTEX_FORMAT_RELEVANT_MASK) if (rd or kind == &"skinned") else 0
			var eff_8w := skel_eight_weights or (vertex_format_mask & Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS) != 0
			for combo: int in item_combos:
				var item_key := _Plan.build_item_key(sig, rd, kind, cast_shadow, shadow_sensitive, false, combo, "", "", "", vf, use_colors, use_custom_data)
				if not rd and kind == &"skinned":
					var raw_tf := vf | (Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS if eff_8w else 0)
					var stf_tag := str(raw_tf & _GLES3_SKEL_TF_FORMAT_MASK) if raw_tf != 0 else "unk"
					item_key += "|stf=" + stf_tag
				if seen.has(item_key):
					continue
				seen[item_key] = true
				var wi := _WarmItem.new()
				wi.material = eff
				wi.kind = kind
				wi.cast_shadow = cast_shadow
				wi.light_combo = 0 if rd else combo
				wi.vertex_format_mask = vf
				wi.skel_eight_weights = eff_8w
				wi.strip_textures = strip_textures
				wi.use_colors = use_colors
				wi.use_custom_data = use_custom_data
				out.append(wi)
		if cur == null:
			break
		cur = cur.next_pass
		depth += 1


static func _extract_geometry_warm_items(
		geo: GeometryInstance3D,
		out: Array[_WarmItem],
		seen: Dictionary,
		rd: bool,
		combos: Array[int],
		strip_textures: bool,
) -> void:
	var cast_shadow := geo.cast_shadow
	var overlay := geo.material_overlay
	if geo is MeshInstance3D:
		var mi := geo as MeshInstance3D
		if mi.mesh == null:
			return
		var explicit_skinned := not mi.skeleton.is_empty() and mi.skin != null
		var surface_count := mi.mesh.get_surface_count()
		var surface_vfs: Array[int] = []
		var surface_8ws: Array[bool] = []
		var any_boned_surface := false
		var read_vf := rd or explicit_skinned
		if read_vf:
			for s: int in range(surface_count):
				var raw_vf := _surface_format_flags(mi.mesh, s)
				var vf := raw_vf & _VERTEX_FORMAT_RELEVANT_MASK
				surface_vfs.append(vf)
				surface_8ws.append((raw_vf & Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS) != 0)
				if (vf & _SKINNED_SURFACE_FORMAT_MASK) == _SKINNED_SURFACE_FORMAT_MASK:
					any_boned_surface = true
		# On RD, any boned mesh under a Skeleton3D (even with skin == null) gets an implicit rest-pose
		# SkinReference via _resolve_skeleton_path() and creates a MeshInstance with uncompressed vertex
		# formats; GLES3 intentionally keeps implicit-skin base materials as &"mesh" (async-eligible)
		# while scoping implicit skeleton detection to bs_skinned below.
		var implicit_rd_skinned := (
			not explicit_skinned
			and rd
			and any_boned_surface
			and not mi.skeleton.is_empty()
			and (mi.get_skin_reference() != null or mi.get_node_or_null(mi.skeleton) is Skeleton3D)
		)
		var skinned := explicit_skinned or implicit_rd_skinned
		var kind: StringName = &"skinned" if skinned else &"mesh"
		var first_vf := surface_vfs[0] if not surface_vfs.is_empty() else 0
		var first_8w := surface_8ws[0] if not surface_8ws.is_empty() else false
		if mi.material_override != null:
			if implicit_rd_skinned:
				for s: int in range(surface_count):
					var vf := surface_vfs[s]
					var surf_kind: StringName = &"skinned" if (vf & _SKINNED_SURFACE_FORMAT_MASK) == _SKINNED_SURFACE_FORMAT_MASK else &"mesh"
					_append_extracted_material_chain(mi.material_override, surf_kind, cast_shadow, false, false, out, seen, rd, combos, strip_textures, vf, surface_8ws[s])
			elif not rd and explicit_skinned and surface_count > 1:
				for s: int in range(surface_count):
					_append_extracted_material_chain(mi.material_override, &"skinned", cast_shadow, false, false, out, seen, rd, combos, strip_textures, surface_vfs[s], surface_8ws[s])
			else:
				_append_extracted_material_chain(mi.material_override, kind, cast_shadow, false, false, out, seen, rd, combos, strip_textures, first_vf, first_8w)
		else:
			for s: int in range(surface_count):
				var vf := surface_vfs[s] if read_vf else 0
				var is_8w := surface_8ws[s] if read_vf else false
				var surf_kind: StringName = &"skinned" if (explicit_skinned or (implicit_rd_skinned and (vf & _SKINNED_SURFACE_FORMAT_MASK) == _SKINNED_SURFACE_FORMAT_MASK)) else &"mesh"
				_append_extracted_material_chain(mi.get_active_material(s), surf_kind, cast_shadow, false, false, out, seen, rd, combos, strip_textures, vf, is_8w)
		if overlay != null:
			if implicit_rd_skinned:
				for s: int in range(surface_count):
					var vf := surface_vfs[s]
					var surf_kind: StringName = &"skinned" if (vf & _SKINNED_SURFACE_FORMAT_MASK) == _SKINNED_SURFACE_FORMAT_MASK else &"mesh"
					_append_extracted_material_chain(overlay, surf_kind, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, false, false, out, seen, rd, combos, strip_textures, vf, surface_8ws[s])
			elif not rd and explicit_skinned and surface_count > 1:
				for s: int in range(surface_count):
					_append_extracted_material_chain(overlay, &"skinned", GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, false, false, out, seen, rd, combos, strip_textures, surface_vfs[s], surface_8ws[s])
			else:
				_append_extracted_material_chain(overlay, kind, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, false, false, out, seen, rd, combos, strip_textures, first_vf, first_8w)
		if not rd and _mesh_blend_shape_count(mi.mesh) > 0:
			var bs_skinned := skinned or (not mi.skeleton.is_empty() and (mi.get_skin_reference() != null or mi.get_node_or_null(mi.skeleton) is Skeleton3D))
			for s: int in range(surface_count):
				_append_extracted_blend_shape_item(_surface_format_flags(mi.mesh, s), bs_skinned, out, seen, rd)
		return
	if geo is MultiMeshInstance3D:
		var mmi := geo as MultiMeshInstance3D
		if mmi.multimesh == null or mmi.multimesh.mesh == null:
			return
		var use_colors := mmi.multimesh.use_colors
		var use_custom := mmi.multimesh.use_custom_data
		var first_vf := _surface_vertex_format_mask(mmi.multimesh.mesh, 0) if rd else 0
		if mmi.material_override != null:
			_append_extracted_material_chain(mmi.material_override, &"multimesh", cast_shadow, use_colors, use_custom, out, seen, rd, combos, strip_textures, first_vf)
		else:
			for s: int in range(mmi.multimesh.mesh.get_surface_count()):
				var vf := _surface_vertex_format_mask(mmi.multimesh.mesh, s) if rd else 0
				_append_extracted_material_chain(mmi.multimesh.mesh.surface_get_material(s), &"multimesh", cast_shadow, use_colors, use_custom, out, seen, rd, combos, strip_textures, vf)
		if overlay != null:
			_append_extracted_material_chain(overlay, &"multimesh", GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, use_colors, use_custom, out, seen, rd, combos, strip_textures, first_vf)
		return
	if geo is CPUParticles3D:
		var cpu := geo as CPUParticles3D
		if cpu.material_override != null:
			_append_extracted_material_chain(cpu.material_override, &"cpu_particles", cast_shadow, true, false, out, seen, rd, combos, strip_textures, 0)
		elif cpu.mesh != null:
			for s: int in range(cpu.mesh.get_surface_count()):
				_append_extracted_material_chain(cpu.mesh.surface_get_material(s), &"cpu_particles", cast_shadow, true, false, out, seen, rd, combos, strip_textures, 0)
		if overlay != null:
			_append_extracted_material_chain(overlay, &"cpu_particles", GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, true, false, out, seen, rd, combos, strip_textures, 0)
		return
	if geo is GPUParticles3D:
		var gpu := geo as GPUParticles3D
		if gpu.material_override != null:
			_append_extracted_material_chain(gpu.material_override, &"gpu_particles", cast_shadow, false, false, out, seen, rd, combos, strip_textures, 0)
		else:
			for p: int in range(gpu.draw_passes):
				var pass_mesh := gpu.get_draw_pass_mesh(p)
				if pass_mesh != null:
					for s: int in range(pass_mesh.get_surface_count()):
						_append_extracted_material_chain(pass_mesh.surface_get_material(s), &"gpu_particles", cast_shadow, false, false, out, seen, rd, combos, strip_textures, 0)
		if overlay != null:
			_append_extracted_material_chain(overlay, &"gpu_particles", GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, false, false, out, seen, rd, combos, strip_textures, 0)
		return
	if geo is Label3D:
		var lbl_mat := _Plan._make_label3d_material(geo as Label3D)
		_append_extracted_material_chain(lbl_mat, &"label3d", cast_shadow, false, false, out, seen, rd, combos, strip_textures, 0)
		if geo.material_override != null:
			_append_extracted_material_chain(geo.material_override, &"label3d", cast_shadow, false, false, out, seen, rd, combos, strip_textures, 0)
		if overlay != null:
			_append_extracted_material_chain(overlay, &"label3d", GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, false, false, out, seen, rd, combos, strip_textures, 0)
		return
	if geo is SpriteBase3D:
		var sp_mat := _Plan._make_sprite3d_material(geo as SpriteBase3D)
		_append_extracted_material_chain(sp_mat, &"sprite3d", cast_shadow, false, false, out, seen, rd, combos, strip_textures, 0)
		if geo.material_override != null:
			_append_extracted_material_chain(geo.material_override, &"sprite3d", cast_shadow, false, false, out, seen, rd, combos, strip_textures, 0)
		if overlay != null:
			_append_extracted_material_chain(overlay, &"sprite3d", GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, false, false, out, seen, rd, combos, strip_textures, 0)
		return
	if geo.material_override != null:
		_append_extracted_material_chain(geo.material_override, &"mesh", cast_shadow, false, false, out, seen, rd, combos, strip_textures, 0)
	if overlay != null:
		_append_extracted_material_chain(overlay, &"mesh", GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, false, false, out, seen, rd, combos, strip_textures, 0)


static func _reset_for_tests() -> void:
	_test_backend_override = ""
	_test_video_adapter_override_active = false
	_test_video_adapter_vendor_override = ""
	_test_video_adapter_name_override = ""
	_test_rendering_driver_override_active = false
	_test_rendering_driver_override = ""
	_test_gles3_async_override_active = false
	_test_gles3_async_supported = false
	_test_gles3_canvas_async_override = -1
	_test_rd_async_override_active = false
	_test_rd_async_supported = false
	_test_desktop_platform_override_active = false
	_test_desktop_platform_override = false
	_test_pending_compilations_provider = Callable()
	_test_surface_arrays_readback_count = 0
	_test_packed_scene_state_visits = 0
	_test_node_light_rescan_count = 0
	_pinned_materials.clear()
	_pinned_shaders.clear()
	_Plan._reset_test_counters()


## Legacy whole-scene entry API retained for backward compatibility; prefer [method prepare_shaders] for new integrations.
## Runs entry Must-Warm shader compilation for the configured scene and cameras,
## then hands off out-of-frustum Deferred variants to low-budget background warmup.
## Awaitable. Returns a detached [Summary].
func run(options: Options) -> Summary:
	return await _execute(options, false)


## Legacy whole-scene entry API retained for backward compatibility; prefer [method prepare_shaders] for new integrations
## unless anti-409 [member Options.start_session] orchestration and camera-frustum splitting are specifically required.
## Coordinates stateless read-only prefetch, adaptive Must-Warm shader compilation,
## anti-409 multiplayer session startup and background Deferred warmup.
## On RenderingDevice backends, invokes [member Options.start_session] after the
## first heavy uber-shader batch and yields process frames between remaining
## concurrent batches. On GLES3 and WebGL2 backends, completes Must-Warm first
## before invoking [member Options.start_session]. Awaitable. Returns a detached [Summary].
func coordinate_entry(options: Options) -> Summary:
	return await _execute(options, true)


## Cancels any active entry warmup, background deferred warmup or [method prepare_shaders] tasks,
## retires temporary warmup viewports and fences pending callbacks from starting a session late.
func cancel() -> void:
	_generation += 1
	_running = false
	_last_summary._end_entry_log(true)
	_stop_background()
	_cleanup_entry_viewport()
	var tasks_copy := _active_tasks.duplicate()
	_active_tasks.clear()
	for task: PrepareTask in tasks_copy:
		if task != null:
			task.cancel()


## Returns true while entry Must-Warm warmup is running.
func is_running() -> bool:
	return _running


## Returns true while out-of-frustum Deferred warmup is running in the background.
func is_background_running() -> bool:
	return _bg_active


## Returns a detached copy of the most recent [Summary].
func summary() -> Summary:
	return _last_summary.copy()


func _sync_pin_epoch() -> void:
	if _observed_pin_epoch != _pin_epoch:
		_observed_pin_epoch = _pin_epoch
		_warmed_keys.clear()
		_ready_scopes.clear()


## Starts a declarative shader warmup request and returns an asynchronous [PrepareTask] handle.
## Callers declare only the scenes, nodes, materials, shaders, optional [Environment], optional
## HostCore [member PrepareRequest.plan_id], and pacing ([code]PrepareMode[/code]); the SDK handles
## HostCore coordination, isolated offscreen rendering, GLES3 async prewarm with blind-spot sync
## routing, small-canvas scaling normalization, background pass splitting, deduplication and pinning.
## Safe no-op on headless runtimes.
func prepare_shaders(request: PrepareRequest) -> PrepareTask:
	_sync_pin_epoch()
	var task := PrepareTask.new()
	var began_us := Time.get_ticks_usec()
	task._started_us = began_us
	var plan := request.plan_id.strip_edges() if request != null else ""
	var req_scope := request.scope.strip_edges() if request != null else ""
	if req_scope.is_empty():
		req_scope = plan
	var req_mode := request.mode if request != null else PrepareMode.FOREGROUND
	var request_log := _WarmupLog.new(self, "prepare_shaders", detect_backend(), req_scope, plan, req_mode)
	task._report_hook = _report_prepare_telemetry.bind(req_scope, req_mode, request_log)
	if request == null or not is_inside_tree():
		var failed := PrepareResult.new()
		failed.ok = false
		failed.cancelled = true
		failed.driver = _telemetry_driver_name()
		failed.elapsed_ms = float(maxi(0, Time.get_ticks_usec() - began_us)) / 1000.0
		# The deferred callable does not retain its target. Keep the task
		# alive as an argument even if the caller drops it or frees this node.
		_finish_invalid_task.call_deferred(task, failed)
		return task
	task._defer_finish = true
	_active_tasks.append(task)
	_run_prepare_task(task, request)
	task._defer_finish = false
	return task


static func _finish_invalid_task(task: PrepareTask, failed: PrepareResult) -> void:
	task._finish(failed)


## Returns true when [param scope_or_plan] has been confirmed warm for the active rendering context
## (matching viewport [Environment], [member Viewport.msaa_3d], resolution scaling state and live
## directional shadow state) or when the active HostCore bridge reports the named plan ready.
func is_shaders_ready(scope_or_plan: String = "entry") -> bool:
	_sync_pin_epoch()
	var key := scope_or_plan.strip_edges()
	if key.is_empty():
		return false
	if _ready_scopes.has(key):
		var rec: Dictionary = _ready_scopes[key]
		if bool(rec.get("headless", false)):
			return is_headless()
		if bool(rec.get("host", false)):
			var bridge := _get_ready_host_bridge_sync()
			if bridge != null and bridge.has_method("is_shaders_ready"):
				return bool(bridge.call("is_shaders_ready", str(rec.get("plan_id", key))))
			return false
		var custom_env: Environment = rec.get("env", null) as Environment
		var live_nodes: Array[Node] = []
		var raw_refs: Variant = rec.get("node_refs", [])
		if raw_refs is Array:
			for wr_v: Variant in raw_refs:
				if wr_v is WeakRef:
					var obj: Variant = (wr_v as WeakRef).get_ref()
					if obj is Node and is_instance_valid(obj):
						live_nodes.append(obj as Node)
		var live_shadows := false
		if rec.has("static_scenes_dir_shadow"):
			var static_paths: Array = rec.get("static_scene_paths", [])
			var static_scenes: Array = rec.get("static_scenes", [])
			var static_valid := static_scenes.size() == static_paths.size()
			if static_valid:
				for si: int in range(static_scenes.size()):
					var sc_v: Variant = static_scenes[si]
					if not (sc_v is PackedScene) or (sc_v as PackedScene).resource_path != str(static_paths[si]):
						static_valid = false
						break
			if static_valid:
				live_shadows = bool(rec["static_scenes_dir_shadow"])
				if not live_shadows:
					var dyn_flags := {"dir_shadow": false, "omni": false, "spot": false}
					var dyn_visited: Dictionary = {}
					var raw_dyn: Variant = rec.get("dynamic_scenes", [])
					if raw_dyn is Array:
						for ds_v: Variant in raw_dyn:
							if ds_v is PackedScene:
								_collect_packed_scene_lights(ds_v as PackedScene, dyn_flags, dyn_visited, 0)
								if bool(dyn_flags["dir_shadow"]):
									live_shadows = true
									break
				if not live_shadows:
					live_shadows = _detect_live_shadows_enabled(live_nodes)
			else:
				var all_scenes: Array[PackedScene] = []
				var raw_scenes: Variant = rec.get("scenes", [])
				if raw_scenes is Array:
					for sc_v: Variant in raw_scenes:
						if sc_v is PackedScene:
							all_scenes.append(sc_v as PackedScene)
				live_shadows = _detect_shadows_enabled(live_nodes, all_scenes)
		else:
			var stored_scenes: Array[PackedScene] = []
			var raw_scenes: Variant = rec.get("scenes", [])
			if raw_scenes is Array:
				for sc_v: Variant in raw_scenes:
					if sc_v is PackedScene:
						stored_scenes.append(sc_v as PackedScene)
			live_shadows = _detect_shadows_enabled(live_nodes, stored_scenes)
		var live_sig := _live_context_signature(custom_env, live_shadows)
		if live_sig == str(rec.get("ctx_sig", "")):
			return true
	var host_bridge := _get_ready_host_bridge_sync()
	if host_bridge != null and host_bridge.has_method("is_shaders_ready"):
		return bool(host_bridge.call("is_shaders_ready", key))
	return false


func _is_warmed(key: String) -> bool:
	_sync_pin_epoch()
	return not key.is_empty() and _warmed_keys.has(key)


func _mark_warmed(key: String) -> void:
	_sync_pin_epoch()
	if not key.is_empty():
		_warmed_keys[key] = true


func _invalidate_warmed(scope: String = "") -> void:
	_sync_pin_epoch()
	if scope.is_empty():
		_warmed_keys.clear()
		_ready_scopes.clear()
		return
	var to_remove: Array[String] = []
	for k: Variant in _warmed_keys.keys():
		var ks := str(k)
		if ks.begins_with(scope):
			to_remove.append(ks)
	for k: String in to_remove:
		_warmed_keys.erase(k)
	_ready_scopes.erase(scope)


func _create_offscreen_rig(ctx: _RenderContext = null) -> _OffscreenRig:
	var eff_ctx := ctx if ctx != null else _context_from_viewport(get_viewport())
	var backend := detect_backend()
	var host_vp := get_viewport()
	var msaa_3d := eff_ctx.msaa_3d if eff_ctx.msaa_3d >= 0 else _detect_msaa_3d()
	var msaa_2d := eff_ctx.msaa_2d if eff_ctx.msaa_2d >= 0 else (int(host_vp.msaa_2d) if host_vp != null else int(Viewport.MSAA_DISABLED))
	var use_hdr_2d := (eff_ctx.use_hdr_2d > 0) if eff_ctx.use_hdr_2d >= 0 else (host_vp.use_hdr_2d if host_vp != null else false)
	var screen_space_aa := eff_ctx.screen_space_aa if eff_ctx.screen_space_aa >= 0 else (int(host_vp.screen_space_aa) if host_vp != null else int(Viewport.SCREEN_SPACE_AA_DISABLED))
	var scaling_3d_mode := eff_ctx.scaling_3d_mode if eff_ctx.scaling_3d_mode >= 0 else (int(host_vp.scaling_3d_mode) if host_vp != null else int(Viewport.SCALING_3D_MODE_BILINEAR))
	var use_debanding := (eff_ctx.use_debanding > 0) if eff_ctx.use_debanding >= 0 else (host_vp.use_debanding if host_vp != null else false)
	var raw_scale := eff_ctx.scaling_3d_scale if eff_ctx.scaling_3d_scale > 0.0 else (host_vp.scaling_3d_scale if host_vp != null else 1.0)
	var scaled_cfg := _resolve_offscreen_viewport_scaling(eff_ctx.viewport_size, raw_scale)
	var target_env: Environment = eff_ctx.environment
	if target_env == null and host_vp != null and host_vp.world_3d != null and host_vp.world_3d.environment != null:
		target_env = host_vp.world_3d.environment
	var ctx_sig := _Plan.render_context_signature(
			target_env,
			msaa_3d,
			bool(scaled_cfg["is_scaled"]),
			eff_ctx.shadows_enabled,
			msaa_2d,
			use_hdr_2d,
			screen_space_aa,
			scaling_3d_mode,
			use_debanding,
	)
	if backend == "headless" or not is_inside_tree():
		var noop_rig := _OffscreenRig.new(self, eff_ctx, null, false, false, ctx_sig, target_env != null)
		_active_rigs.append(noop_rig)
		return noop_rig
	var rd_backend := backend == "rd"
	var async_prewarm := eff_ctx.prefer_async_prewarm and _is_async_prewarm_supported_for_backend(rd_backend)
	var vp_rig := _create_warmup_viewport(
			_generation,
			"ShaderWarmupRigViewport",
			scaled_cfg["size"] as Vector2i,
			eff_ctx.shadows_enabled,
			msaa_3d,
			async_prewarm,
			target_env,
			raw_scale,
			eff_ctx.directional_light,
			eff_ctx.include_spot,
			msaa_2d,
			1 if use_hdr_2d else 0,
			screen_space_aa,
			scaling_3d_mode,
			1 if use_debanding else 0,
			eff_ctx.foreground_prewarm,
	)
	var rig := _OffscreenRig.new(self, eff_ctx, vp_rig, rd_backend, async_prewarm, ctx_sig, target_env != null)
	_active_rigs.append(rig)
	return rig


func _live_context_signature(env_override: Environment, shadows_enabled: bool) -> String:
	var host_vp := get_viewport()
	var env: Environment = env_override
	if env == null and host_vp != null and host_vp.world_3d != null:
		env = host_vp.world_3d.environment
	var msaa_3d := int(host_vp.msaa_3d) if host_vp != null else int(Viewport.MSAA_DISABLED)
	var msaa_2d := int(host_vp.msaa_2d) if host_vp != null else int(Viewport.MSAA_DISABLED)
	var use_hdr_2d := host_vp.use_hdr_2d if host_vp != null else false
	var screen_space_aa := int(host_vp.screen_space_aa) if host_vp != null else int(Viewport.SCREEN_SPACE_AA_DISABLED)
	var scaling_3d_mode := int(host_vp.scaling_3d_mode) if host_vp != null else int(Viewport.SCALING_3D_MODE_BILINEAR)
	var use_debanding := host_vp.use_debanding if host_vp != null else false
	var is_scaled := host_vp != null and host_vp.scaling_3d_scale > 0.0 and not is_equal_approx(host_vp.scaling_3d_scale, 1.0)
	return _Plan.render_context_signature(
			env,
			msaa_3d,
			is_scaled,
			shadows_enabled,
			msaa_2d,
			use_hdr_2d,
			screen_space_aa,
			scaling_3d_mode,
			use_debanding,
	)


func _get_ready_host_bridge_sync() -> Object:
	if _test_host_bridge != null and is_instance_valid(_test_host_bridge):
		return _test_host_bridge
	var gw_script := load("res://addons/gamewave_sdk/gamewave.gd") as GDScript
	if gw_script == null:
		return null
	var bridge: Variant = gw_script.get("_bridge")
	if bridge is Object and is_instance_valid(bridge) and bridge is Node and (bridge as Node).is_node_ready():
		return bridge as Object
	return null


func _resolve_host_bridge() -> Object:
	var ready_bridge := _get_ready_host_bridge_sync()
	if ready_bridge != null:
		return ready_bridge
	var launch_script := load("res://addons/gamewave_sdk/platform/contracts/common/capability_launch.gd") as GDScript
	if launch_script == null or launch_script.call("view") == null:
		return null
	var gw_script := load("res://addons/gamewave_sdk/gamewave.gd") as GDScript
	if gw_script == null:
		return null
	var bridge: Variant = await gw_script.call("host_bridge")
	if bridge is Object and is_instance_valid(bridge):
		return bridge as Object
	return null


func _collect_host_task_result(host_task: Object, box: Dictionary) -> void:
	if not is_instance_valid(host_task) or not host_task.has_method("wait_result"):
		box["done"] = true
		return
	box["result"] = await host_task.call("wait_result")
	box["done"] = true


func _await_host_shader_task(host_task: Object, task: PrepareTask, deadline_us: int) -> Dictionary:
	var box := {"done": false, "result": null}
	_collect_host_task_result(host_task, box)
	while not bool(box["done"]):
		if task.is_cancelled() or not is_inside_tree() or is_queued_for_deletion():
			if is_instance_valid(host_task) and host_task.has_method("cancel"):
				host_task.call("cancel")
			return {"status": "CANCELLED"}
		if Time.get_ticks_usec() >= deadline_us:
			if is_instance_valid(host_task) and host_task.has_method("cancel"):
				host_task.call("cancel")
			return {"status": "TIMED_OUT"}
		var tree := get_tree()
		if tree == null:
			if is_instance_valid(host_task) and host_task.has_method("cancel"):
				host_task.call("cancel")
			return {"status": "CANCELLED"}
		await tree.process_frame
	var res_obj: Variant = box["result"]
	if res_obj is Object and is_instance_valid(res_obj):
		return {"status": str(res_obj.get("status"))}
	if res_obj is Dictionary:
		return {"status": str((res_obj as Dictionary).get("status", "FAILED"))}
	return {"status": "FAILED"}


static func _scan_subtree_lights(root: Node, require_root_visible: bool, out_flags: Dictionary) -> void:
	if not is_instance_valid(root) or root.has_meta("_gw_warmup_internal"):
		return
	var root_vis := true
	if require_root_visible and root is Node3D:
		root_vis = (root as Node3D).is_visible_in_tree() if root.is_inside_tree() else (root as Node3D).visible
	if not root_vis:
		return
	var stack: Array = [[root, true]]
	while not stack.is_empty():
		var frame: Array = stack.pop_back()
		var raw_cur: Variant = frame[0]
		var parent_vis: bool = bool(frame[1])
		if not is_instance_valid(raw_cur) or not (raw_cur is Node):
			continue
		var cur := raw_cur as Node
		if cur.has_meta("_gw_warmup_internal"):
			continue
		var node_vis := parent_vis and (cur == root or not (cur is Node3D) or (cur as Node3D).visible)
		if not node_vis:
			continue
		if cur is DirectionalLight3D:
			var dl := cur as DirectionalLight3D
			if dl.visible and dl.shadow_enabled:
				out_flags["dir_shadow"] = true
		elif cur is OmniLight3D:
			if (cur as OmniLight3D).visible:
				out_flags["omni"] = true
		elif cur is SpotLight3D:
			if (cur as SpotLight3D).visible:
				out_flags["spot"] = true
		for child: Node in cur.get_children():
			stack.append([child, node_vis])


func _detect_tree_lights() -> Dictionary:
	var flags := {"dir_shadow": false, "omni": false, "spot": false}
	var tree := get_tree()
	if tree != null and is_instance_valid(tree.current_scene):
		_scan_subtree_lights(tree.current_scene, true, flags)
	return flags


func _detect_request_lights(nodes: Array, scenes: Array[PackedScene]) -> Dictionary:
	_test_node_light_rescan_count += 1
	var flags := {"dir_shadow": false, "omni": false, "spot": false}
	for raw_root: Variant in nodes:
		if is_instance_valid(raw_root) and raw_root is Node:
			_scan_subtree_lights(raw_root as Node, false, flags)
	var ps_visited: Dictionary = {}
	for scene: PackedScene in scenes:
		if scene != null:
			_collect_packed_scene_lights(scene, flags, ps_visited, 0)
	var tree := get_tree()
	if tree != null and is_instance_valid(tree.current_scene):
		_scan_subtree_lights(tree.current_scene, true, flags)
	return flags


func _detect_live_shadows_enabled(nodes: Array) -> bool:
	var flags := {"dir_shadow": false, "omni": false, "spot": false}
	for raw_root: Variant in nodes:
		if is_instance_valid(raw_root) and raw_root is Node:
			_scan_subtree_lights(raw_root as Node, false, flags)
			if bool(flags["dir_shadow"]):
				return true
	var tree := get_tree()
	if tree != null and is_instance_valid(tree.current_scene):
		_scan_subtree_lights(tree.current_scene, true, flags)
	return bool(flags["dir_shadow"])


func _detect_shadows_enabled(nodes: Array, scenes: Array[PackedScene]) -> bool:
	return bool(_detect_request_lights(nodes, scenes)["dir_shadow"])


static func _item_uses_lighting(item: _WarmItem) -> bool:
	if item == null or item.kind == &"canvas_2d" or item.kind == &"blend_shape":
		return false
	if item.pass_mode == _PASS_DEPTH_ONLY or item.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY:
		return false
	if item.material != null:
		return _material_uses_lighting(item.material)
	if item.shader != null:
		return not item.shader.code.contains("unshaded")
	return true


static func _clone_warm_item_with_light_combo(item: _WarmItem, light_combo: int) -> _WarmItem:
	var copy := _clone_warm_item(item, item.pass_mode)
	copy.light_combo = light_combo
	return copy


static func _propagate_gles3_light_combos(raw_items: Array[_WarmItem], has_omni: bool, has_spot: bool, start_idx: int = 0) -> void:
	if not has_omni and not has_spot:
		return
	var target_combos: Array[int] = []
	if has_omni:
		target_combos.append(_LIGHT_OMNI)
	if has_spot:
		target_combos.append(_LIGHT_SPOT)
	if has_omni and has_spot:
		target_combos.append(_LIGHT_OMNI_SPOT)
	var base_count := raw_items.size()
	for i: int in range(maxi(0, start_idx), base_count):
		var item := raw_items[i]
		if item == null or item.light_combo != _LIGHT_NONE or not _item_uses_lighting(item):
			continue
		for combo: int in target_combos:
			raw_items.append(_clone_warm_item_with_light_combo(item, combo))


static func _expand_background_passes(items: Array[_WarmItem]) -> Array[_WarmItem]:
	var expanded: Array[_WarmItem] = []
	for item: _WarmItem in items:
		if item == null:
			continue
		var can_split := (
			item.kind != &"canvas_2d"
			and item.pass_mode == _PASS_BOTH
			and (
				item.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_ON
				or item.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED
			)
		)
		if not can_split:
			expanded.append(item)
			continue
		var color_item := _clone_warm_item(item, _PASS_COLOR_ONLY)
		var depth_item := _clone_warm_item(item, _PASS_DEPTH_ONLY)
		expanded.append(color_item)
		expanded.append(depth_item)
	return expanded


static func _clone_warm_item(item: _WarmItem, pass_mode: int) -> _WarmItem:
	var copy := _WarmItem.new()
	copy.key = item.key
	copy.material = item.material
	copy.shader = item.shader
	copy.source_mesh = item.source_mesh
	copy.kind = item.kind
	copy.cast_shadow = item.cast_shadow
	copy.pass_mode = pass_mode
	copy.light_combo = _LIGHT_NONE if pass_mode == _PASS_DEPTH_ONLY else item.light_combo
	copy.vertex_format_mask = item.vertex_format_mask
	copy.skel_eight_weights = item.skel_eight_weights
	copy.blend_shape_mask = item.blend_shape_mask
	copy.strip_textures = item.strip_textures
	copy.use_colors = item.use_colors
	copy.use_custom_data = item.use_custom_data
	return copy


func _await_background_slot(
		task: PrepareTask,
		pause_when: Callable,
		deadline_us: int,
		cooldown_s: float,
		min_clean_frames: int,
) -> String:
	var cooldown_until_us := Time.get_ticks_usec() + int(maxf(0.0, cooldown_s) * 1_000_000.0)
	var clean_frames := 0
	var last_frame_us := Time.get_ticks_usec()
	while true:
		if task.is_cancelled() or not is_inside_tree() or is_queued_for_deletion():
			return "cancelled"
		var now_us := Time.get_ticks_usec()
		if now_us >= deadline_us:
			return "timed_out"
		var paused := pause_when.is_valid() and bool(pause_when.call())
		if not paused and now_us >= cooldown_until_us and clean_frames >= min_clean_frames:
			return "ready"
		var tree := get_tree()
		if tree == null:
			return "cancelled"
		await tree.process_frame
		var after_us := Time.get_ticks_usec()
		var delta_s := float(maxi(0, after_us - last_frame_us)) / 1_000_000.0
		last_frame_us = after_us
		if paused or delta_s > 0.05:
			clean_frames = 0
		elif after_us >= cooldown_until_us:
			clean_frames += 1
	return "cancelled"


func _await_bg_extract_slice(task: PrepareTask, pause_when: Callable, deadline_us: int) -> String:
	if task.is_cancelled() or task.is_done() or not is_inside_tree() or is_queued_for_deletion():
		return "cancelled"
	if Time.get_ticks_usec() >= deadline_us:
		return "timed_out"
	var tree := get_tree()
	if tree == null:
		return "cancelled"
	await tree.process_frame
	return await _await_background_slot(task, pause_when, deadline_us, 0.0, 0)


func _detect_tree_shadows_enabled() -> bool:
	return bool(_detect_tree_lights()["dir_shadow"])


func _extract_packed_scene_background(
		scene: PackedScene,
		task: PrepareTask,
		pause_when: Callable,
		deadline_us: int,
		out: Array[_WarmItem],
		rd: bool,
		strip_textures: bool,
		include_lights: bool,
		light_box: Dictionary,
		slice_budget: Dictionary,
) -> String:
	if scene == null:
		return "ok"
	var start_idx := out.size()
	var light_flags := {"omni": false, "spot": false, "dir_shadow": false}
	var combos: Array[int] = [_LIGHT_NONE]
	var seen: Dictionary = {}
	var visited: Dictionary = {}
	var ps_stack: Array = [[scene, 0]]
	while not ps_stack.is_empty():
		var frame: Array = ps_stack.pop_back()
		var cur_ps := frame[0] as PackedScene
		var depth := int(frame[1])
		if cur_ps == null or depth > _Plan.MAX_DEPENDENCY_DEPTH:
			continue
		var vkey := _packed_scene_visit_key(cur_ps)
		if vkey.is_empty() or visited.has(vkey):
			continue
		visited[vkey] = true
		var state := cur_ps.get_state()
		if state != null:
			_test_packed_scene_state_visits += 1
			var instanced_map := _build_state_instanced_map(state)
			var node_type_map := _build_state_node_type_map(state)
			for node_idx: int in range(state.get_node_count()):
				if int(slice_budget["items"]) >= _BG_EXTRACT_SLICE_ITEMS or (Time.get_ticks_usec() - int(slice_budget["started_us"])) >= _BG_EXTRACT_SLICE_USEC:
					var st := await _await_bg_extract_slice(task, pause_when, deadline_us)
					if st != "ready":
						return st
					slice_budget["items"] = 0
					slice_budget["started_us"] = Time.get_ticks_usec()
				slice_budget["items"] = int(slice_budget["items"]) + 1
				_record_packed_scene_node_light(state, node_idx, light_flags)
				var sub_ps := state.get_node_instance(node_idx)
				if sub_ps != null:
					ps_stack.append([sub_ps, depth + 1])
				_extract_packed_scene_node(state, node_idx, out, seen, rd, combos, strip_textures, instanced_map, node_type_map)
		var scene_path := cur_ps.resource_path
		if scene_path.begins_with("res://"):
			var deps := ResourceLoader.get_dependencies(scene_path)
			for raw_dep: String in deps:
				if int(slice_budget["items"]) >= _BG_EXTRACT_SLICE_ITEMS or (Time.get_ticks_usec() - int(slice_budget["started_us"])) >= _BG_EXTRACT_SLICE_USEC:
					var st := await _await_bg_extract_slice(task, pause_when, deadline_us)
					if st != "ready":
						return st
					slice_budget["items"] = 0
					slice_budget["started_us"] = Time.get_ticks_usec()
				slice_budget["items"] = int(slice_budget["items"]) + 1
				var dep_path := _Plan.extract_dependency_path(raw_dep)
				if not dep_path.begins_with("res://") or visited.has(dep_path):
					continue
				var lower := dep_path.to_lower()
				if lower.ends_with(".gdshader"):
					visited[dep_path] = true
					if ResourceLoader.exists(dep_path):
						var sh := load(dep_path) as Shader
						if sh != null:
							var sm := ShaderMaterial.new()
							sm.shader = sh
							if sh.code.contains("shader_type canvas_item"):
								_append_extracted_canvas_item(sm, out, seen, rd, strip_textures)
							else:
								_append_extracted_material_chain(sm, &"mesh", GeometryInstance3D.SHADOW_CASTING_SETTING_ON, false, false, out, seen, rd, combos, strip_textures, 0)
				elif lower.ends_with(".tres") or lower.ends_with(".material"):
					visited[dep_path] = true
					if ResourceLoader.exists(dep_path):
						var loaded := load(dep_path)
						if loaded is Material:
							if loaded is ShaderMaterial and (loaded as ShaderMaterial).shader != null and (loaded as ShaderMaterial).shader.code.contains("shader_type canvas_item"):
								_append_extracted_canvas_item(loaded as ShaderMaterial, out, seen, rd, strip_textures)
							else:
								_append_extracted_material_chain(loaded as Material, &"mesh", GeometryInstance3D.SHADOW_CASTING_SETTING_ON, false, false, out, seen, rd, combos, strip_textures, 0)
				elif lower.ends_with(".tscn") or lower.ends_with(".scn"):
					if ResourceLoader.exists(dep_path):
						var sub_ps := load(dep_path) as PackedScene
						if sub_ps != null:
							ps_stack.append([sub_ps, depth + 1])

	if bool(light_flags["dir_shadow"]):
		light_box["dir_shadow"] = true
	if bool(light_flags["omni"]):
		light_box["omni"] = true
	if bool(light_flags["spot"]):
		light_box["spot"] = true
	if include_lights and not rd:
		_propagate_gles3_light_combos(out, bool(light_flags["omni"]), bool(light_flags["spot"]), start_idx)
	return "ok"


func _extract_node_background(
		root: Node,
		task: PrepareTask,
		pause_when: Callable,
		deadline_us: int,
		out: Array[_WarmItem],
		rd: bool,
		strip_textures: bool,
		include_lights: bool,
		light_box: Dictionary,
		slice_budget: Dictionary,
) -> String:
	if root == null or not is_instance_valid(root):
		return "ok"
	var root_id := root.get_instance_id()
	var has_omni := false
	var has_spot := false
	# Keep untyped arrays across frame awaits so freed nodes can be checked via Variant without GDScript type errors.
	var geometries: Array = []
	var canvas_items: Array = []
	var stack: Array = [[root, true]]
	while not stack.is_empty():
		if int(slice_budget["items"]) >= _BG_EXTRACT_SLICE_ITEMS or (Time.get_ticks_usec() - int(slice_budget["started_us"])) >= _BG_EXTRACT_SLICE_USEC:
			var st := await _await_bg_extract_slice(task, pause_when, deadline_us)
			if st != "ready":
				return st
			slice_budget["items"] = 0
			slice_budget["started_us"] = Time.get_ticks_usec()
		slice_budget["items"] = int(slice_budget["items"]) + 1
		var frame: Array = stack.pop_back()
		var raw_node: Variant = frame[0]
		var parent_vis: bool = bool(frame[1])
		if not is_instance_valid(raw_node) or not (raw_node is Node):
			continue
		var node := raw_node as Node
		if node.has_meta("_gw_warmup_internal"):
			continue
		var node_vis := parent_vis and (node.get_instance_id() == root_id or not (node is Node3D) or (node as Node3D).visible)
		if node is DirectionalLight3D:
			var dl := node as DirectionalLight3D
			if node_vis and dl.visible and dl.shadow_enabled:
				light_box["dir_shadow"] = true
		elif node is OmniLight3D:
			if node_vis and (node as OmniLight3D).visible:
				has_omni = true
				light_box["omni"] = true
		elif node is SpotLight3D:
			if node_vis and (node as SpotLight3D).visible:
				has_spot = true
				light_box["spot"] = true
		elif node is GeometryInstance3D:
			geometries.append(node)
		elif node is CanvasItem:
			var ci := node as CanvasItem
			if ci.material is ShaderMaterial and (ci.material as ShaderMaterial).shader != null:
				canvas_items.append(ci)
		for child: Node in node.get_children():
			stack.append([child, node_vis])

	var combos: Array[int] = [_LIGHT_NONE]
	if include_lights and not rd:
		if has_omni:
			combos.append(_LIGHT_OMNI)
		if has_spot:
			combos.append(_LIGHT_SPOT)
		if has_omni and has_spot:
			combos.append(_LIGHT_OMNI_SPOT)

	var seen: Dictionary = {}
	for raw_geo: Variant in geometries:
		if int(slice_budget["items"]) >= _BG_EXTRACT_SLICE_ITEMS or (Time.get_ticks_usec() - int(slice_budget["started_us"])) >= _BG_EXTRACT_SLICE_USEC:
			var st := await _await_bg_extract_slice(task, pause_when, deadline_us)
			if st != "ready":
				return st
			slice_budget["items"] = 0
			slice_budget["started_us"] = Time.get_ticks_usec()
		slice_budget["items"] = int(slice_budget["items"]) + 1
		if is_instance_valid(raw_geo) and raw_geo is GeometryInstance3D:
			_extract_geometry_warm_items(raw_geo as GeometryInstance3D, out, seen, rd, combos, strip_textures)
	for raw_ci: Variant in canvas_items:
		if int(slice_budget["items"]) >= _BG_EXTRACT_SLICE_ITEMS or (Time.get_ticks_usec() - int(slice_budget["started_us"])) >= _BG_EXTRACT_SLICE_USEC:
			var st := await _await_bg_extract_slice(task, pause_when, deadline_us)
			if st != "ready":
				return st
			slice_budget["items"] = 0
			slice_budget["started_us"] = Time.get_ticks_usec()
		slice_budget["items"] = int(slice_budget["items"]) + 1
		if is_instance_valid(raw_ci) and raw_ci is CanvasItem:
			var ci := raw_ci as CanvasItem
			if ci.material is ShaderMaterial:
				_append_extracted_canvas_item(ci.material as ShaderMaterial, out, seen, rd, strip_textures)
	return "ok"


func _settle_prepare_task(
		task: PrepareTask,
		scope: String,
		res: PrepareResult,
		ready_record: Dictionary = {},
		emit_ready: bool = false,
		emit_full_progress: bool = false,
) -> void:
	if task._defer_finish:
		call_deferred("_complete_deferred_prepare_task", task, scope, res.copy(), ready_record, emit_ready, emit_full_progress)
		return
	_complete_prepare_task_now(task, scope, res, ready_record, emit_ready, emit_full_progress)


func _complete_deferred_prepare_task(
		task: PrepareTask,
		scope: String,
		res: PrepareResult,
		ready_record: Dictionary,
		emit_ready: bool,
		emit_full_progress: bool,
) -> void:
	if task == null or task.is_done() or task.is_cancelled():
		_active_tasks.erase(task)
		return
	if not is_inside_tree() or is_queued_for_deletion():
		_active_tasks.erase(task)
		var cancelled_res := res.copy() if res != null else PrepareResult.new()
		cancelled_res.ok = false
		cancelled_res.cancelled = true
		if task._started_us > 0:
			cancelled_res.elapsed_ms = float(maxi(0, Time.get_ticks_usec() - task._started_us)) / 1000.0
		task._finish(cancelled_res)
		return
	_complete_prepare_task_now(task, scope, res, ready_record, emit_ready, emit_full_progress)


func _complete_prepare_task_now(
		task: PrepareTask,
		scope: String,
		res: PrepareResult,
		ready_record: Dictionary,
		emit_ready: bool,
		emit_full_progress: bool,
) -> void:
	_active_tasks.erase(task)
	if task.is_cancelled() or task.is_done():
		return
	if emit_full_progress and res.ok and res.total_items > 0:
		task._set_progress(res.total_items, res.total_items)
		if task.is_cancelled() or task.is_done():
			return
	if res.ok and not scope.is_empty() and not ready_record.is_empty():
		_ready_scopes[scope] = ready_record
	if emit_ready and res.ok:
		_emit_shaders_ready_if_valid(scope, res)
		if task.is_cancelled() or task.is_done():
			return
	task._finish(res)


func _run_prepare_task(task: PrepareTask, request: PrepareRequest) -> void:
	var began_us := task._started_us if task._started_us > 0 else Time.get_ticks_usec()
	task._started_us = began_us
	var plan_id := request.plan_id.strip_edges()
	var scope := request.scope.strip_edges()
	if scope.is_empty():
		scope = plan_id
	var scenes := request.scenes.duplicate()
	# Keep nodes in an untyped Array so nodes freed across frame awaits can be skipped via Variant safely.
	var nodes: Array = []
	for raw_n: Variant in request.nodes:
		if is_instance_valid(raw_n) and raw_n is Node:
			nodes.append(raw_n)
	var materials := request.materials.duplicate()
	var shaders := request.shaders.duplicate()
	var env_override := request.environment
	var include_env := request.include_environment
	var mode := request.mode
	var pause_when := request.pause_when
	var timeout_s := maxf(0.01, request.timeout_seconds)
	var deadline_us := began_us + int(timeout_s * 1_000_000.0)
	var has_sdk_content := (not scenes.is_empty()) or (not nodes.is_empty()) or (not materials.is_empty()) or (not shaders.is_empty()) or (env_override != null)

	var res := PrepareResult.new()
	res.driver = _telemetry_driver_name()
	task._live_result = res
	var host_task_box := {"task": null}
	var rig_box := {"rig": null}
	task._cancel_hook = func() -> void:
		var ht: Variant = host_task_box["task"]
		host_task_box["task"] = null
		if ht is Object and is_instance_valid(ht) and (ht as Object).has_method("cancel"):
			(ht as Object).call("cancel")
		var active_rig := rig_box["rig"] as _OffscreenRig
		rig_box["rig"] = null
		if active_rig != null:
			active_rig.dispose()
		_active_tasks.erase(task)

	if detect_backend() == "headless":
		res.ok = true
		res.elapsed_ms = float(maxi(0, Time.get_ticks_usec() - began_us)) / 1000.0
		var hl_rec: Dictionary = {"headless": true} if not scope.is_empty() else {}
		_settle_prepare_task(task, scope, res, hl_rec, true, false)
		return

	if not plan_id.is_empty():
		var bridge := await _resolve_host_bridge()
		if task.is_cancelled() or task.is_done() or not is_inside_tree() or is_queued_for_deletion():
			res.ok = false
			res.cancelled = true
			res.elapsed_ms = float(maxi(0, Time.get_ticks_usec() - began_us)) / 1000.0
			_settle_prepare_task(task, scope, res)
			return
		if bridge != null and bridge.has_method("prepare_shaders"):
			var host_ready := bridge.has_method("is_shaders_ready") and bool(bridge.call("is_shaders_ready", plan_id))
			if not host_ready:
				var caps: Variant = bridge.get("capabilities")
				if caps is Dictionary and (caps as Dictionary).has("prepare_shaders"):
					var host_task: Variant = bridge.call("prepare_shaders", plan_id)
					if host_task is Object and is_instance_valid(host_task):
						host_task_box["task"] = host_task
						var host_deadline_us := deadline_us
						if has_sdk_content and mode == PrepareMode.FOREGROUND:
							# Keep foreground host wait bounded so a host plan waiting on target scene draw never starves SDK fallback.
							var probe_s := minf(timeout_s * 0.25, 0.25)
							host_deadline_us = mini(deadline_us, Time.get_ticks_usec() + int(maxf(0.01, probe_s) * 1_000_000.0))
						var host_outcome := await _await_host_shader_task(host_task as Object, task, host_deadline_us)
						host_task_box["task"] = null
						var status := str(host_outcome.get("status", "FAILED"))
						if status == "CANCELLED" or task.is_cancelled() or task.is_done():
							res.ok = false
							res.cancelled = true
							res.elapsed_ms = float(maxi(0, Time.get_ticks_usec() - began_us)) / 1000.0
							_settle_prepare_task(task, scope, res)
							return
						if status == "TIMED_OUT":
							if not has_sdk_content or Time.get_ticks_usec() >= deadline_us:
								res.ok = false
								res.timed_out = true
								res.elapsed_ms = float(maxi(0, Time.get_ticks_usec() - began_us)) / 1000.0
								_settle_prepare_task(task, scope, res)
								return
						elif status == "READY":
							# Re-verify live host readiness at consumption time (completed result may be historical after device loss).
							host_ready = bridge.has_method("is_shaders_ready") and bool(bridge.call("is_shaders_ready", plan_id))
			if host_ready and not task.is_cancelled() and not task.is_done():
				res.used_host_plan = true
				res.ok = true
				res.elapsed_ms = float(maxi(0, Time.get_ticks_usec() - began_us)) / 1000.0
				var host_rec: Dictionary = {"host": true, "plan_id": plan_id} if not scope.is_empty() else {}
				_settle_prepare_task(task, scope, res, host_rec, true, false)
				return

	if not plan_id.is_empty() and not has_sdk_content:
		# Host plan was unavailable or revoked and caller declared no SDK fallback content.
		res.ok = false
		res.elapsed_ms = float(maxi(0, Time.get_ticks_usec() - began_us)) / 1000.0
		_settle_prepare_task(task, scope, res)
		return

	if mode == PrepareMode.BACKGROUND:
		var pre_slot := await _await_background_slot(task, pause_when, deadline_us, 0.0, 0)
		if pre_slot == "cancelled" or task.is_cancelled() or task.is_done():
			res.ok = false
			res.cancelled = true
			res.elapsed_ms = float(maxi(0, Time.get_ticks_usec() - began_us)) / 1000.0
			_settle_prepare_task(task, scope, res)
			return
		if pre_slot == "timed_out":
			res.ok = false
			res.timed_out = true
			res.elapsed_ms = float(maxi(0, Time.get_ticks_usec() - began_us)) / 1000.0
			_settle_prepare_task(task, scope, res)
			return

	var scan_began_us := Time.get_ticks_usec()
	task._begin_stage("scan", scan_began_us)
	var raw_items: Array[_WarmItem] = []
	var req_light_box := {"dir_shadow": false, "omni": false, "spot": false}
	var static_scenes: Array[PackedScene] = []
	var static_scene_paths: Array[String] = []
	var dynamic_scenes: Array[PackedScene] = []
	var static_scenes_dir_shadow := false
	var bg_slice_budget := {"items": 0, "started_us": Time.get_ticks_usec()}
	var extract_rd := is_rd_backend()
	for scene: PackedScene in scenes:
		var scene_light_box := {"dir_shadow": false, "omni": false, "spot": false}
		if mode == PrepareMode.BACKGROUND:
			if task.is_cancelled() or task.is_done() or not is_inside_tree():
				res.cancelled = true
				break
			if Time.get_ticks_usec() >= deadline_us:
				res.timed_out = true
				break
			var sc_slot := await _await_background_slot(task, pause_when, deadline_us, 0.0, 0)
			if sc_slot != "ready":
				res.cancelled = sc_slot == "cancelled"
				res.timed_out = sc_slot == "timed_out"
				break
			if scene != null:
				var sc_res := await _extract_packed_scene_background(scene, task, pause_when, deadline_us, raw_items, extract_rd, true, false, scene_light_box, bg_slice_budget)
				if sc_res != "ok":
					res.cancelled = sc_res == "cancelled"
					res.timed_out = sc_res == "timed_out"
					break
		else:
			if scene != null:
				raw_items.append_array(_extract_items_from_packed_scene(scene, true, false, scene_light_box))
		if scene != null:
			if bool(scene_light_box["dir_shadow"]):
				req_light_box["dir_shadow"] = true
			if bool(scene_light_box["omni"]):
				req_light_box["omni"] = true
			if bool(scene_light_box["spot"]):
				req_light_box["spot"] = true
			if scene.resource_path.begins_with("res://"):
				static_scenes.append(scene)
				static_scene_paths.append(scene.resource_path)
				if bool(scene_light_box["dir_shadow"]):
					static_scenes_dir_shadow = true
			else:
				dynamic_scenes.append(scene)

	if not res.cancelled and not res.timed_out:
		for raw_node: Variant in nodes:
			if mode == PrepareMode.BACKGROUND:
				if task.is_cancelled() or task.is_done() or not is_inside_tree():
					res.cancelled = true
					break
				if Time.get_ticks_usec() >= deadline_us:
					res.timed_out = true
					break
				var nd_slot := await _await_background_slot(task, pause_when, deadline_us, 0.0, 0)
				if nd_slot != "ready":
					res.cancelled = nd_slot == "cancelled"
					res.timed_out = nd_slot == "timed_out"
					break
				if is_instance_valid(raw_node) and raw_node is Node:
					var nd_res := await _extract_node_background(raw_node as Node, task, pause_when, deadline_us, raw_items, extract_rd, true, false, req_light_box, bg_slice_budget)
					if nd_res != "ok":
						res.cancelled = nd_res == "cancelled"
						res.timed_out = nd_res == "timed_out"
						break
			else:
				if is_instance_valid(raw_node) and raw_node is Node:
					raw_items.append_array(_extract_items_from_node(raw_node as Node, true, false, req_light_box))

	if res.cancelled or res.timed_out or task.is_cancelled() or task.is_done() or not is_inside_tree():
		res.cancelled = res.cancelled or task.is_cancelled() or not is_inside_tree()
		res.ok = false
		task._end_stage("scan")
		res.elapsed_ms = float(maxi(0, Time.get_ticks_usec() - began_us)) / 1000.0
		_settle_prepare_task(task, scope, res)
		return

	for mat: Material in materials:
		if mat != null:
			raw_items.append(_item_from_material(mat))
	for sh: Shader in shaders:
		if sh != null:
			raw_items.append(_item_from_shader(sh))

	var tree_lights := _detect_tree_lights()
	var req_lights := {
		"dir_shadow": bool(req_light_box["dir_shadow"]) or bool(tree_lights["dir_shadow"]),
		"omni": bool(req_light_box["omni"]) or bool(tree_lights["omni"]),
		"spot": bool(req_light_box["spot"]) or bool(tree_lights["spot"]),
	}
	if not extract_rd:
		_propagate_gles3_light_combos(raw_items, bool(req_lights["omni"]), bool(req_lights["spot"]))
	var shadows_enabled := bool(req_lights["dir_shadow"])
	var ctx := _context_from_viewport(get_viewport(), env_override)
	ctx.shadows_enabled = shadows_enabled
	ctx.prefer_async_prewarm = true
	ctx.foreground_prewarm = (mode == PrepareMode.FOREGROUND)
	ctx.async_max_pending = default_rd_async_max_pending() if is_rd_backend() else default_gles3_async_max_pending()
	for item: _WarmItem in raw_items:
		if (item.light_combo & _LIGHT_SPOT) != 0:
			ctx.include_spot = true
			break

	var rig := _create_offscreen_rig(ctx)
	rig_box["rig"] = rig
	var rd_backend := rig._rd_backend
	var want_env_warm := include_env and rig._has_environment

	var work_items: Array[_WarmItem] = raw_items
	if not rd_backend and rig._async_prewarm:
		work_items = _split_gles3_skinned_items(work_items)
	if mode == PrepareMode.BACKGROUND and not rd_backend and not rig._async_prewarm and shadows_enabled:
		work_items = _expand_background_passes(raw_items)

	var req_tf_clones: Dictionary = {}
	var unique_preview := _prepare_warm_entries(work_items, rd_backend, shadows_enabled, false, rig._ctx_sig, {}, req_tf_clones)
	var unique_entries: Array[Dictionary] = unique_preview["entries"]
	var dedup_items: Array[_WarmItem] = []
	for e: Dictionary in unique_entries:
		dedup_items.append(e["item"] as _WarmItem)
	# When async prewarm is active and async-eligible items exist, defer synchronous warm_environment()
	# until after async submission and drain so a prewarm_only=false frame never flushes the engine's
	# global dirty pipeline list ahead of non-blocking warmup.
	var defer_env_warm := want_env_warm and rig._async_prewarm and _has_async_eligible_item(dedup_items, rd_backend)

	res.total_items = dedup_items.size() + (1 if want_env_warm else 0)
	task._end_stage("scan")
	var done_count := 0
	var can_draw := func() -> bool:
		return not task.is_cancelled() and not task.is_done() and is_inside_tree() and not is_queued_for_deletion() and not rig.is_disposed()

	if mode == PrepareMode.FOREGROUND and res.total_items > 0 and (DisplayServer.get_name() != "headless" or _test_require_draw_signal):
		var has_uncached_work := false
		if want_env_warm and not _is_warmed("ENV|" + rig._ctx_sig):
			has_uncached_work = true
		elif not unique_entries.is_empty():
			for e: Dictionary in unique_entries:
				var ek: String = str(e["key"])
				if not _is_warmed(ek) and not rig._pending_warmed_keys.has(ek):
					has_uncached_work = true
					break
		if has_uncached_work:
			var ff_rem_s := maxf(0.01, float(maxi(0, deadline_us - Time.get_ticks_usec())) / 1_000_000.0)
			var ff_timeout_s := minf(DEFAULT_FIRST_FRAME_YIELD_TIMEOUT_SECONDS, ff_rem_s)
			var ff_res := await _await_condition_frame_draw(can_draw, ff_timeout_s, true)
			var ff_status := str(ff_res["status"])
			if ff_status == "cancelled" or task.is_cancelled() or task.is_done():
				res.cancelled = true
			elif ff_status == "timed_out":
				res.timed_out = true

	if want_env_warm and not defer_env_warm and not res.cancelled and not res.timed_out:
		if mode == PrepareMode.BACKGROUND:
			var env_slot := await _await_background_slot(task, pause_when, deadline_us, 0.0, 0)
			if env_slot == "cancelled":
				res.cancelled = true
			elif env_slot == "timed_out":
				res.timed_out = true
		if not res.cancelled and not res.timed_out:
			if Time.get_ticks_usec() >= deadline_us:
				res.timed_out = true
			else:
				var rem_s := maxf(0.01, float(maxi(0, deadline_us - Time.get_ticks_usec())) / 1_000_000.0)
				var on_env_compile_start := func(started_us: int) -> void:
					task._begin_stage("compile", started_us)
				var env_res := await rig.warm_environment(can_draw, true, rem_s, on_env_compile_start)
				task._end_stage("compile")
				res.warmed_items += env_res.submitted
				res.skipped_warmed += env_res.skipped_warmed
				if env_res.batches > 0 or env_res.timed_out:
					res.batches += env_res.batches
					res.stall_count += env_res.stall_count
					res.max_batch_ms = maxf(res.max_batch_ms, env_res.max_batch_ms)
				if env_res.cancelled or task.is_cancelled() or task.is_done():
					res.cancelled = true
				elif env_res.timed_out:
					res.timed_out = true
				else:
					done_count += env_res.submitted + env_res.skipped_warmed
					if not task._defer_finish:
						task._set_progress(done_count, res.total_items)

	if not res.cancelled and not res.timed_out and not task.is_cancelled() and not task.is_done() and not dedup_items.is_empty():
		if mode == PrepareMode.FOREGROUND:
			var on_batch_done := func(batch_count: int) -> void:
				done_count = mini(res.total_items, done_count + batch_count)
				task._set_progress(done_count, res.total_items)
			var on_first_batch_safe := func() -> void:
				task._mark_session_start_ready()
			var fg_base_warmed := res.warmed_items
			var fg_base_skipped := res.skipped_warmed
			var fg_base_batches := res.batches
			var fg_base_stalls := res.stall_count
			var fg_base_max_batch := res.max_batch_ms
			var fg_base_async := res.used_async_prewarm
			var sync_fg_sub := func(sub: _DrawResult, started_us: int = 0) -> void:
				if started_us > 0:
					task._begin_stage("compile", started_us)
				res.warmed_items = fg_base_warmed + sub.submitted
				res.skipped_warmed = fg_base_skipped + sub.skipped_warmed
				if sub.batches > 0 or sub.timed_out:
					res.batches = fg_base_batches + sub.batches
					res.stall_count = fg_base_stalls + sub.stall_count
					res.max_batch_ms = maxf(fg_base_max_batch, sub.max_batch_ms)
				res.used_async_prewarm = fg_base_async or sub.used_async_prewarm
			var sub_res := await rig.submit(dedup_items, 0, can_draw, true, true, on_batch_done, deadline_us, on_first_batch_safe, sync_fg_sub, unique_entries)
			task._end_stage("compile")
			sync_fg_sub.call(sub_res, 0)
			if sub_res.skipped_warmed > 0 and not task.is_cancelled() and not task.is_done():
				done_count += sub_res.skipped_warmed
				if not task._defer_finish:
					task._set_progress(done_count, res.total_items)
			if sub_res.cancelled or task.is_cancelled() or task.is_done():
				res.cancelled = true
			elif sub_res.timed_out:
				res.timed_out = true
		else:
			var next_cooldown_s := 0.0
			var first_step := true
			var bg_async_submitted := 0
			var max_pending := maxi(1, ctx.async_max_pending)
			var bg_queue: Array[_WarmItem] = dedup_items.duplicate()
			var bg_preprepared_by_item: Dictionary = {}
			for ue: Dictionary in unique_entries:
				bg_preprepared_by_item[ue["item"]] = ue
			while not bg_queue.is_empty():
				if task.is_cancelled() or task.is_done() or not is_inside_tree():
					res.cancelled = true
					break
				if Time.get_ticks_usec() >= deadline_us:
					res.timed_out = true
					break
				if rig._async_prewarm and not _is_async_prewarm_supported_for_backend(rd_backend):
					rig._async_prewarm = false
					_set_rig_prewarm_only(rig._rig, false)
					var replay_items := rig._take_unconfirmed_items()
					for ri: int in range(replay_items.size() - 1, -1, -1):
						bg_queue.push_front(replay_items[ri])
					res.warmed_items = maxi(0, res.warmed_items - replay_items.size())
					done_count = maxi(0, done_count - replay_items.size())
					if rig._confirmed_async_count <= 0:
						res.used_async_prewarm = false

				var peek_item := bg_queue[0]
				var peek_can_async := rig._async_prewarm and _item_supports_async_prewarm_only(peek_item, rd_backend)
				var bg_pending_watermark := max_pending if (peek_can_async and bg_async_submitted > 0) else (0 if (rig._async_prewarm and rd_backend and not peek_can_async and (bg_async_submitted > 0 or get_pending_shader_compilations() > 0)) else -1)
				if bg_pending_watermark >= 0:
					var bp_deadline_us := mini(deadline_us, Time.get_ticks_usec() + int(maxf(0.01, ctx.async_backpressure_timeout_seconds) * 1_000_000.0))
					var bp_aborted := false
					var bp_timed_out := false
					var bp_downgraded := false
					while get_pending_shader_compilations() > bg_pending_watermark:
						if task.is_cancelled() or task.is_done() or not is_inside_tree():
							res.cancelled = true
							bp_aborted = true
							break
						if not _is_async_prewarm_supported_for_backend(rd_backend):
							rig._async_prewarm = false
							_set_rig_prewarm_only(rig._rig, false)
							var replay_bp := rig._take_unconfirmed_items()
							for ri: int in range(replay_bp.size() - 1, -1, -1):
								bg_queue.push_front(replay_bp[ri])
							res.warmed_items = maxi(0, res.warmed_items - replay_bp.size())
							done_count = maxi(0, done_count - replay_bp.size())
							if rig._confirmed_async_count <= 0:
								res.used_async_prewarm = false
							bp_downgraded = true
							break
						if Time.get_ticks_usec() >= bp_deadline_us:
							res.timed_out = true
							bp_timed_out = true
							break
						var tree := get_tree()
						if tree == null:
							res.cancelled = true
							bp_aborted = true
							break
						await tree.process_frame
					if bp_aborted or bp_timed_out:
						break
					if bp_downgraded:
						continue
					if task.is_cancelled() or task.is_done() or not is_inside_tree():
						res.cancelled = true
						break
					if rig._async_prewarm and not _is_async_prewarm_supported_for_backend(rd_backend):
						rig._async_prewarm = false
						_set_rig_prewarm_only(rig._rig, false)
						var replay_post := rig._take_unconfirmed_items()
						for ri: int in range(replay_post.size() - 1, -1, -1):
							bg_queue.push_front(replay_post[ri])
						res.warmed_items = maxi(0, res.warmed_items - replay_post.size())
						done_count = maxi(0, done_count - replay_post.size())
						if rig._confirmed_async_count <= 0:
							res.used_async_prewarm = false
						continue
					if Time.get_ticks_usec() >= deadline_us:
						res.timed_out = true
						break
					if bg_pending_watermark == 0:
						if get_pending_shader_compilations() > 0:
							continue
						if rig._async_prewarm and _is_async_prewarm_supported_for_backend(rd_backend):
							rig._promote_pending_warmed()

				var item: _WarmItem = bg_queue.pop_front()
				if not rd_backend and not rig._async_prewarm and shadows_enabled and item.kind != &"canvas_2d" and item.pass_mode == _PASS_BOTH and (item.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_ON or item.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED):
					var color_item := _clone_warm_item(item, _PASS_COLOR_ONLY)
					var depth_item := _clone_warm_item(item, _PASS_DEPTH_ONLY)
					bg_queue.push_front(depth_item)
					item = color_item
					res.total_items += 1

				var single_arr: Array[_WarmItem] = [item]
				var check_entries: Array[Dictionary] = []
				var check_skipped := 0
				if bg_preprepared_by_item.has(item):
					var cached_entry: Dictionary = bg_preprepared_by_item[item]
					var cached_key: String = str(cached_entry["key"])
					if _is_warmed(cached_key) or rig._pending_warmed_keys.has(cached_key):
						check_skipped = 1
					else:
						check_entries = [cached_entry]
				else:
					var check_prep := _prepare_warm_entries(single_arr, rd_backend, shadows_enabled, true, rig._ctx_sig, rig._pending_warmed_keys, req_tf_clones)
					check_entries = check_prep["entries"]
					check_skipped = int(check_prep["skipped"])
				if check_entries.is_empty():
					res.skipped_warmed += check_skipped
					done_count += 1
					if not task._defer_finish:
						task._set_progress(done_count, res.total_items)
					continue
				var min_clean := 0 if first_step else 1
				var slot_status := await _await_background_slot(task, pause_when, deadline_us, next_cooldown_s, min_clean)
				if slot_status == "cancelled" or task.is_cancelled() or task.is_done():
					res.cancelled = true
					break
				if slot_status == "timed_out":
					res.timed_out = true
					break
				if Time.get_ticks_usec() >= deadline_us:
					res.timed_out = true
					break
				if rig._async_prewarm and not _is_async_prewarm_supported_for_backend(rd_backend):
					bg_queue.push_front(item)
					rig._async_prewarm = false
					_set_rig_prewarm_only(rig._rig, false)
					var replay_slot := rig._take_unconfirmed_items()
					for ri: int in range(replay_slot.size() - 1, -1, -1):
						bg_queue.push_front(replay_slot[ri])
					res.warmed_items = maxi(0, res.warmed_items - replay_slot.size())
					done_count = maxi(0, done_count - replay_slot.size())
					if rig._confirmed_async_count <= 0:
						res.used_async_prewarm = false
					continue
				if rig._async_prewarm and rd_backend and not _item_supports_async_prewarm_only(item, rd_backend) and get_pending_shader_compilations() > 0:
					bg_queue.push_front(item)
					continue
				first_step = false
				var step_was_async_before := rig._async_prewarm
				var bg_base_warmed := res.warmed_items
				var bg_base_skipped := res.skipped_warmed
				var bg_base_batches := res.batches
				var bg_base_stalls := res.stall_count
				var bg_base_max_batch := res.max_batch_ms
				var bg_base_async := res.used_async_prewarm
				var sync_bg_step := func(sub: _DrawResult, started_us: int = 0) -> void:
					if started_us > 0:
						task._begin_stage("compile", started_us)
					res.warmed_items = bg_base_warmed + sub.submitted
					res.skipped_warmed = bg_base_skipped + sub.skipped_warmed
					if sub.batches > 0 or sub.timed_out:
						res.batches = bg_base_batches + sub.batches
						res.stall_count = bg_base_stalls + sub.stall_count
						res.max_batch_ms = maxf(bg_base_max_batch, sub.max_batch_ms)
					res.used_async_prewarm = bg_base_async or sub.used_async_prewarm
				var step_res := await rig.submit(single_arr, 1, can_draw, true, true, Callable(), deadline_us, Callable(), sync_bg_step, check_entries)
				task._end_stage("compile")
				sync_bg_step.call(step_res, 0)
				if step_res.used_async_prewarm:
					bg_async_submitted += 1
				if step_res.cancelled or task.is_cancelled() or task.is_done():
					res.cancelled = true
					break
				if step_res.timed_out:
					res.timed_out = true
					break
				if step_was_async_before and not rig._async_prewarm and not rig._pending_warmed_keys.is_empty():
					var replay_after := rig._take_unconfirmed_items()
					for ri: int in range(replay_after.size() - 1, -1, -1):
						bg_queue.push_front(replay_after[ri])
					res.warmed_items = maxi(0, res.warmed_items - replay_after.size())
					done_count = maxi(0, done_count - replay_after.size())
					if rig._confirmed_async_count <= 0:
						res.used_async_prewarm = false
				done_count += 1
				task._set_progress(done_count, res.total_items)
				if step_res.submitted > 0:
					next_cooldown_s = 0.5 if step_res.elapsed_ms >= 80.0 else 0.0
				else:
					next_cooldown_s = 0.0

	if not res.cancelled and not res.timed_out and not task.is_cancelled() and not task.is_done() and (rig._async_prewarm or not rig._pending_warmed_keys.is_empty() or (not rd_backend and get_pending_shader_compilations() > 0)):
		var drain_rem_s := maxf(0.01, float(maxi(0, deadline_us - Time.get_ticks_usec())) / 1_000_000.0)
		task._begin_stage("drain", Time.get_ticks_usec())
		var drain_res := await rig.drain(drain_rem_s, can_draw)
		task._end_stage("drain")
		if drain_res.cancelled or task.is_cancelled() or task.is_done():
			res.cancelled = true
		elif drain_res.timed_out:
			res.timed_out = true
		elif drain_res.downgraded and not drain_res.unconfirmed_items.is_empty():
			var replay_items: Array[_WarmItem] = drain_res.unconfirmed_items
			res.warmed_items = maxi(0, res.warmed_items - replay_items.size())
			done_count = maxi(0, done_count - replay_items.size())
			if rig._confirmed_async_count <= 0:
				res.used_async_prewarm = false
			if Time.get_ticks_usec() >= deadline_us:
				res.timed_out = true
			elif mode == PrepareMode.FOREGROUND:
				var replay_progress := {"done": done_count}
				var on_replay_batch_done := func(batch_count: int) -> void:
					replay_progress["done"] = mini(res.total_items, int(replay_progress["done"]) + batch_count)
					task._set_progress(int(replay_progress["done"]), res.total_items)
				var rfg_base_warmed := res.warmed_items
				var rfg_base_skipped := res.skipped_warmed
				var rfg_base_batches := res.batches
				var rfg_base_stalls := res.stall_count
				var rfg_base_max_batch := res.max_batch_ms
				var sync_fg_replay := func(sub: _DrawResult, started_us: int = 0) -> void:
					if started_us > 0:
						task._begin_stage("compile", started_us)
					res.warmed_items = rfg_base_warmed + sub.submitted
					res.skipped_warmed = rfg_base_skipped + sub.skipped_warmed
					if sub.batches > 0 or sub.timed_out:
						res.batches = rfg_base_batches + sub.batches
						res.stall_count = rfg_base_stalls + sub.stall_count
						res.max_batch_ms = maxf(rfg_base_max_batch, sub.max_batch_ms)
				var replay_fg_prep := _prepare_warm_entries(replay_items, rd_backend, shadows_enabled, true, rig._ctx_sig, rig._pending_warmed_keys, req_tf_clones)
				var replay_fg_entries: Array[Dictionary] = replay_fg_prep["entries"]
				var replay_res := await rig.submit(replay_items, 0, can_draw, true, true, on_replay_batch_done, deadline_us, Callable(), sync_fg_replay, replay_fg_entries)
				task._end_stage("compile")
				sync_fg_replay.call(replay_res, 0)
				done_count = int(replay_progress["done"])
				if replay_res.skipped_warmed > 0 and not task.is_cancelled() and not task.is_done():
					done_count = mini(res.total_items, done_count + replay_res.skipped_warmed)
					if not task._defer_finish:
						task._set_progress(done_count, res.total_items)
				if replay_res.cancelled or task.is_cancelled() or task.is_done():
					res.cancelled = true
				elif replay_res.timed_out:
					res.timed_out = true
			else:
				var replay_queue: Array[_WarmItem] = replay_items.duplicate()
				var replay_cooldown_s := 0.0
				while not replay_queue.is_empty():
					if task.is_cancelled() or task.is_done() or not is_inside_tree():
						res.cancelled = true
						break
					if Time.get_ticks_usec() >= deadline_us:
						res.timed_out = true
						break
					var r_item: _WarmItem = replay_queue.pop_front()
					if not rd_backend and shadows_enabled and r_item.kind != &"canvas_2d" and r_item.pass_mode == _PASS_BOTH and (r_item.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_ON or r_item.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED):
						var color_item := _clone_warm_item(r_item, _PASS_COLOR_ONLY)
						var depth_item := _clone_warm_item(r_item, _PASS_DEPTH_ONLY)
						replay_queue.push_front(depth_item)
						r_item = color_item
						res.total_items += 1
					var single_replay: Array[_WarmItem] = [r_item]
					var replay_prep := _prepare_warm_entries(single_replay, rd_backend, shadows_enabled, true, rig._ctx_sig, rig._pending_warmed_keys, req_tf_clones)
					var replay_entries: Array[Dictionary] = replay_prep["entries"]
					if replay_entries.is_empty():
						res.skipped_warmed += int(replay_prep["skipped"])
						done_count += 1
						if not task._defer_finish:
							task._set_progress(done_count, res.total_items)
						continue
					var slot_status := await _await_background_slot(task, pause_when, deadline_us, replay_cooldown_s, 1)
					if slot_status == "cancelled" or task.is_cancelled() or task.is_done():
						res.cancelled = true
						break
					if slot_status == "timed_out" or Time.get_ticks_usec() >= deadline_us:
						res.timed_out = true
						break
					var rbg_base_warmed := res.warmed_items
					var rbg_base_skipped := res.skipped_warmed
					var rbg_base_batches := res.batches
					var rbg_base_stalls := res.stall_count
					var rbg_base_max_batch := res.max_batch_ms
					var sync_bg_replay := func(sub: _DrawResult, started_us: int = 0) -> void:
						if started_us > 0:
							task._begin_stage("compile", started_us)
						res.warmed_items = rbg_base_warmed + sub.submitted
						res.skipped_warmed = rbg_base_skipped + sub.skipped_warmed
						if sub.batches > 0 or sub.timed_out:
							res.batches = rbg_base_batches + sub.batches
							res.stall_count = rbg_base_stalls + sub.stall_count
							res.max_batch_ms = maxf(rbg_base_max_batch, sub.max_batch_ms)
					var r_step := await rig.submit(single_replay, 1, can_draw, true, true, Callable(), deadline_us, Callable(), sync_bg_replay, replay_entries)
					task._end_stage("compile")
					sync_bg_replay.call(r_step, 0)
					if r_step.cancelled or task.is_cancelled() or task.is_done():
						res.cancelled = true
						break
					if r_step.timed_out:
						res.timed_out = true
						break
					done_count += 1
					task._set_progress(done_count, res.total_items)
					replay_cooldown_s = 0.5 if (r_step.submitted > 0 and r_step.elapsed_ms >= 80.0) else 0.0

	if want_env_warm and defer_env_warm and not res.cancelled and not res.timed_out and not task.is_cancelled() and not task.is_done():
		while not res.cancelled and not res.timed_out and not task.is_cancelled() and not task.is_done():
			if mode == PrepareMode.BACKGROUND:
				var deferred_env_slot := await _await_background_slot(task, pause_when, deadline_us, 0.0, 0)
				if deferred_env_slot == "cancelled" or task.is_cancelled() or task.is_done():
					res.cancelled = true
					break
				if deferred_env_slot == "timed_out":
					res.timed_out = true
					break
			if Time.get_ticks_usec() >= deadline_us:
				res.timed_out = true
				break
			if rd_backend and rig._async_prewarm:
				if not _is_async_prewarm_supported_for_backend(rd_backend):
					rig._async_prewarm = false
					_set_rig_prewarm_only(rig._rig, false)
				elif get_pending_shader_compilations() > 0:
					var env_drain_rem_s := maxf(0.01, float(maxi(0, deadline_us - Time.get_ticks_usec())) / 1_000_000.0)
					task._begin_stage("drain", Time.get_ticks_usec())
					var env_drain_res := await rig.drain(env_drain_rem_s, can_draw)
					task._end_stage("drain")
					if env_drain_res.cancelled or task.is_cancelled() or task.is_done():
						res.cancelled = true
						break
					if env_drain_res.timed_out:
						res.timed_out = true
						break
					continue
			break
		if not res.cancelled and not res.timed_out and not task.is_cancelled() and not task.is_done():
			if Time.get_ticks_usec() >= deadline_us:
				res.timed_out = true
			else:
				var deferred_env_rem_s := maxf(0.01, float(maxi(0, deadline_us - Time.get_ticks_usec())) / 1_000_000.0)
				var on_deferred_env_compile_start := func(started_us: int) -> void:
					task._begin_stage("compile", started_us)
				var deferred_env_res := await rig.warm_environment(can_draw, true, deferred_env_rem_s, on_deferred_env_compile_start)
				task._end_stage("compile")
				res.warmed_items += deferred_env_res.submitted
				res.skipped_warmed += deferred_env_res.skipped_warmed
				if deferred_env_res.batches > 0 or deferred_env_res.timed_out:
					res.batches += deferred_env_res.batches
					res.stall_count += deferred_env_res.stall_count
					res.max_batch_ms = maxf(res.max_batch_ms, deferred_env_res.max_batch_ms)
				if deferred_env_res.cancelled or task.is_cancelled() or task.is_done():
					res.cancelled = true
				elif deferred_env_res.timed_out:
					res.timed_out = true
				else:
					done_count = mini(res.total_items, done_count + deferred_env_res.submitted + deferred_env_res.skipped_warmed)
					if not task._defer_finish:
						task._set_progress(done_count, res.total_items)

	var rig_ctx_sig := rig._ctx_sig
	rig.dispose()
	rig_box["rig"] = null

	if task.is_cancelled() or task.is_done():
		res.cancelled = true
	res.ok = (not res.cancelled) and (not res.timed_out)
	res.elapsed_ms = float(maxi(0, Time.get_ticks_usec() - began_us)) / 1000.0
	var ready_record: Dictionary = {}
	if res.ok and not scope.is_empty():
		var node_refs: Array[WeakRef] = []
		for raw_n: Variant in nodes:
			if is_instance_valid(raw_n) and raw_n is Node:
				node_refs.append(weakref(raw_n as Node))
		ready_record = {
			"ctx_sig": rig_ctx_sig,
			"env": env_override,
			"node_refs": node_refs,
			"scenes": scenes,
			"static_scenes": static_scenes,
			"static_scene_paths": static_scene_paths,
			"static_scenes_dir_shadow": static_scenes_dir_shadow,
			"dynamic_scenes": dynamic_scenes,
		}
	var emit_full_progress := res.ok and res.total_items > 0 and (done_count < res.total_items or task._defer_finish)
	_settle_prepare_task(task, scope, res, ready_record, res.ok, emit_full_progress)


func _emit_shaders_ready_if_valid(scope: String, res: PrepareResult) -> void:
	if res == null or not res.ok or not is_inside_tree() or is_queued_for_deletion():
		return
	if not scope.is_empty() and not is_shaders_ready(scope):
		return
	shaders_ready.emit(scope, res.copy())


static func _sanitize_telemetry_scope(raw: String) -> String:
	var trimmed := raw.strip_edges()
	# Replacing punctuation in a URL would still expose the query values.
	if trimmed.is_empty() or "://" in trimmed or "?" in trimmed:
		return ""
	var out := ""
	for ch: String in trimmed:
		if out.length() >= 64:
			break
		if ch.to_lower() in "abcdefghijklmnopqrstuvwxyz0123456789_.:-":
			out += ch
		else:
			out += "_"
	return out


static func _telemetry_driver_name() -> String:
	if is_headless() and not _test_rendering_driver_override_active:
		return "headless"
	var drv := rendering_driver_name().strip_edges().to_lower()
	if drv.is_empty():
		return detect_backend()
	return drv.left(32)


static func _report_prepare_telemetry(res: PrepareResult, scope: String, mode: PrepareMode, request_log: _WarmupLog) -> void:
	if res == null:
		return
	# Keep detailed stage timings in the monitoring snapshot. A full
	# PrepareResult exceeds the same-frame event capture budget.
	request_log.finish({
		"ok": res.ok, "cancelled": res.cancelled, "timed_out": res.timed_out,
		"total_items": res.total_items, "warmed_items": res.warmed_items,
		"skipped_warmed": res.skipped_warmed, "used_host_plan": res.used_host_plan,
		"used_async_prewarm": res.used_async_prewarm,
	})
	var safe_scope := _sanitize_telemetry_scope(scope)
	var mode_name := "background" if mode == PrepareMode.BACKGROUND else "foreground"
	var backend := detect_backend()
	var driver := res.driver.strip_edges().to_lower().left(32)
	if driver.is_empty():
		driver = _telemetry_driver_name()
	var record := {
		"scope": safe_scope,
		"mode": mode_name,
		"backend": backend,
		"driver": driver,
		"ok": res.ok,
		"cancelled": res.cancelled,
		"timed_out": res.timed_out,
		"total_items": res.total_items,
		"warmed_items": res.warmed_items,
		"skipped_warmed": res.skipped_warmed,
		"used_host_plan": res.used_host_plan,
		"used_async_prewarm": res.used_async_prewarm,
		"elapsed_ms": snappedf(maxf(0.0, res.elapsed_ms), 0.1),
		"scan_ms": snappedf(maxf(0.0, res.scan_ms), 0.1),
		"compile_ms": snappedf(maxf(0.0, res.compile_ms), 0.1),
		"drain_ms": snappedf(maxf(0.0, res.drain_ms), 0.1),
		"max_batch_ms": snappedf(maxf(0.0, res.max_batch_ms), 0.1),
		"batches": maxi(0, res.batches),
		"stall_count": maxi(0, res.stall_count),
	}
	var level := _SdkLog.Level.WARN if res.timed_out else (_SdkLog.Level.DEBUG if res.cancelled else _SdkLog.Level.INFO)
	_SdkLog.event(level, "assets", record, "GAMEWAVE_SHADER_WARMUP ")
	request_log.report_summary(record)


func _exit_tree() -> void:
	cancel()
	var rigs_copy := _active_rigs.duplicate()
	_active_rigs.clear()
	for rig: _OffscreenRig in rigs_copy:
		if rig != null:
			rig.dispose()


func _unregister_rig(rig: _OffscreenRig) -> void:
	_active_rigs.erase(rig)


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


func _await_condition_frame_draw(
		keep_waiting: Callable,
		timeout_seconds: float,
		require_draw_signal: bool,
) -> Dictionary:
	var tree := get_tree()
	if tree == null or not bool(keep_waiting.call()):
		return {"status": "cancelled", "drawn_us": 0}
	if not require_draw_signal:
		await tree.process_frame
		var now_us := Time.get_ticks_usec()
		return {
			"status": "drawn" if bool(keep_waiting.call()) else "cancelled",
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
	while not bool(draw_state["drawn"]) and bool(keep_waiting.call()) and Time.get_ticks_usec() < deadline_us:
		tree = get_tree()
		if tree == null:
			break
		await tree.process_frame

	if use_real_signal and RenderingServer.frame_post_draw.is_connected(on_draw):
		RenderingServer.frame_post_draw.disconnect(on_draw)
	if not bool(keep_waiting.call()):
		return {"status": "cancelled", "drawn_us": 0}
	return {
		"status": "drawn" if bool(draw_state["drawn"]) else "timed_out",
		"drawn_us": int(draw_state["drawn_us"]),
	}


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
	# Cancelling an older task can run game callbacks synchronously. Capture
	# this request first, but keep the old summary installed until cancelled.
	var summary_obj := Summary.new()
	summary_obj.backend = detect_backend()
	summary_obj._entry_log = _WarmupLog.new(self, "coordinate_entry" if coordinate_session else "run", summary_obj.backend)
	cancel()
	var attempt_gen := _generation
	summary_obj.rendering_driver = rendering_driver_name()
	summary_obj.rendering_method = RenderingServer.get_current_rendering_method()
	_last_summary = summary_obj

	if options == null or not is_inside_tree():
		summary_obj.cancelled = true
		_last_summary = summary_obj
		summary_obj._end_entry_log()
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
		summary_obj._end_entry_log()
		must_warm_completed.emit(summary_obj.copy())
		if _is_current(attempt_gen):
			completed.emit(summary_obj.copy())
		return summary_obj.copy()

	var rd_backend := summary_obj.backend == "rd"
	var rd_mali := rd_backend and is_rd_mali_gpu()
	var rd_metal := rd_backend and not rd_mali and is_rd_metal_driver()
	var rd_cold_adaptive := rd_mali or rd_metal
	var rd_async := rd_backend and options.allow_rd_async_prewarm and is_rd_async_prewarm_supported()
	var gles3_async := (not rd_backend) and options.allow_gles3_async_prewarm and is_gles3_async_prewarm_supported()
	var async_prewarm := rd_async or gles3_async
	summary_obj.rd_mali_adaptive = rd_mali and not rd_async
	summary_obj.rd_metal_adaptive = rd_metal and not rd_async
	summary_obj.rd_async_prewarm = rd_async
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
		if async_prewarm:
			var empty_failsafe_ms := maxf(0.01, options.entry_failsafe_seconds) * 1000.0
			var empty_drain_t0_us := Time.get_ticks_usec()
			var empty_drained_any := false
			while get_pending_shader_compilations() > 0:
				empty_drained_any = true
				if not _is_current(attempt_gen):
					summary_obj._drain_ms += float(maxi(0, Time.get_ticks_usec() - empty_drain_t0_us)) / 1000.0
					return _finish_cancelled(attempt_gen, summary_obj, entry_started_us, run_rig)
				if float(Time.get_ticks_usec() - entry_started_us) / 1000.0 >= empty_failsafe_ms:
					summary_obj.timed_out = true
					break
				if not await _await_process_frame_checked(attempt_gen, summary_obj, options.stall_warning_ms, &"entry_frame_gap"):
					summary_obj._drain_ms += float(maxi(0, Time.get_ticks_usec() - empty_drain_t0_us)) / 1000.0
					return _finish_cancelled(attempt_gen, summary_obj, entry_started_us, run_rig)
			if empty_drained_any:
				summary_obj._drain_ms += float(maxi(0, Time.get_ticks_usec() - empty_drain_t0_us)) / 1000.0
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
				run_rig = _setup_entry_viewport(attempt_gen, shadows_enabled, msaa_3d, async_prewarm)
			var entry_ctx_sig := run_rig.ctx_sig if run_rig != null else _host_context_signature(shadows_enabled)
			var rd_base_batch := clampi(options.rd_batch_size, 1, 64)
			var mali_cold_batch := mini(rd_base_batch, clampi(options.rd_mali_cold_batch_size, 1, 64))
			var metal_cold_batch := mini(rd_base_batch, clampi(options.rd_metal_cold_batch_size, 1, 64))
			var rd_sync_base_batch := mali_cold_batch if rd_mali else (metal_cold_batch if rd_metal else rd_base_batch)
			var rd_async_batch := clampi(options.rd_async_batch_size, 1, 64)
			var serial_base_batch := clampi(options.gles3_batch_size, 1, 64)
			var gles3_base_batch := clampi(options.gles3_async_batch_size, 1, 64) if gles3_async else serial_base_batch
			var base_batch := (rd_async_batch if rd_async else rd_sync_base_batch) if rd_backend else gles3_base_batch
			var warm_batch := clampi(options.warm_batch_size, 1, 64)
			var async_max_pending := maxi(1, options.rd_async_max_pending if rd_backend else options.gles3_async_max_pending)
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

				if async_prewarm and not _is_async_prewarm_supported_for_backend(rd_backend):
					async_prewarm = false
					rd_async = false
					gles3_async = false
					summary_obj.rd_async_prewarm = false
					summary_obj.gles3_async_prewarm = false
					summary_obj.rd_mali_adaptive = rd_mali
					summary_obj.rd_metal_adaptive = rd_metal
					if not rd_backend:
						can_parallel_after_first = coordinate_session and options.start_session.is_valid() and options.allow_parallel_on_gles3
					base_batch = rd_sync_base_batch if rd_backend else serial_base_batch
					current_batch_size = base_batch
					_set_rig_prewarm_only(run_rig, false)

				if async_prewarm and batch_index > 0 and get_pending_shader_compilations() > async_max_pending:
					if not await _await_process_frame_checked(attempt_gen, summary_obj, options.stall_warning_ms, &"entry_frame_gap"):
						return _finish_cancelled(attempt_gen, summary_obj, entry_started_us, run_rig)
					continue

				var batch_specs := _take_batch(plan.must_warm, cursor, current_batch_size, rd_backend)
				cursor += batch_specs.size()
				batch_index += 1
				var is_concurrent := summary_obj.session_started
				var remaining_budget_s := maxf(0.01, (failsafe_ms - elapsed_entry_ms) / 1000.0)
				var batch_result := await _render_entry_batch(attempt_gen, run_rig, batch_specs, batch_index, rd_backend, options.pin_materials, is_concurrent, remaining_budget_s, "" if async_prewarm else entry_ctx_sig)
				if not _is_current(attempt_gen):
					return _finish_cancelled(attempt_gen, summary_obj, entry_started_us, run_rig)
				if bool(batch_result.get("timed_out", false)):
					var timed_out_batch_ms: float = float(batch_result.get("elapsed_ms", 0.0))
					if timed_out_batch_ms > 0.0:
						summary_obj._record_batch_timing(timed_out_batch_ms)
					summary_obj.timed_out = true
					var timed_out_remaining: Array = batch_specs.duplicate()
					for rem_i: int in range(cursor, plan.must_warm.size()):
						timed_out_remaining.append(plan.must_warm[rem_i])
					timed_out_remaining.append_array(deferred_handoff)
					deferred_handoff = timed_out_remaining
					summary_obj.deferred_total = deferred_handoff.size()
					break

				if async_prewarm and not _is_async_prewarm_supported_for_backend(rd_backend):
					async_prewarm = false
					rd_async = false
					gles3_async = false
					summary_obj.rd_async_prewarm = false
					summary_obj.gles3_async_prewarm = false
					summary_obj.rd_mali_adaptive = rd_mali
					summary_obj.rd_metal_adaptive = rd_metal
					if not rd_backend:
						can_parallel_after_first = coordinate_session and options.start_session.is_valid() and options.allow_parallel_on_gles3
					base_batch = rd_sync_base_batch if rd_backend else serial_base_batch
					current_batch_size = base_batch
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
				summary_obj._record_batch_timing(batch_ms)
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
				if async_prewarm:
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
						elif rd_cold_adaptive and current_batch_size > base_batch and batch_ms >= options.warm_slow_backoff_ms:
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
					var yields := 1 if async_prewarm else (concurrent_yields if summary_obj.session_started else 1)
					for _y: int in range(yields):
						if not await _await_process_frame_checked(attempt_gen, summary_obj, options.stall_warning_ms, &"entry_frame_gap"):
							break
					if not _is_current(attempt_gen):
						return _finish_cancelled(attempt_gen, summary_obj, entry_started_us, run_rig)

			if async_prewarm and not summary_obj.timed_out:
				var drain_cap_lost := false
				var drain_t0_us := Time.get_ticks_usec()
				var drained_any := false
				while get_pending_shader_compilations() > 0:
					drained_any = true
					if not _is_current(attempt_gen):
						summary_obj._drain_ms += float(maxi(0, Time.get_ticks_usec() - drain_t0_us)) / 1000.0
						return _finish_cancelled(attempt_gen, summary_obj, entry_started_us, run_rig)
					if not _is_async_prewarm_supported_for_backend(rd_backend):
						drain_cap_lost = true
						break
					if float(Time.get_ticks_usec() - entry_started_us) / 1000.0 >= failsafe_ms:
						summary_obj.timed_out = true
						break
					if not await _await_process_frame_checked(attempt_gen, summary_obj, options.stall_warning_ms, &"entry_frame_gap"):
						summary_obj._drain_ms += float(maxi(0, Time.get_ticks_usec() - drain_t0_us)) / 1000.0
						return _finish_cancelled(attempt_gen, summary_obj, entry_started_us, run_rig)
				if drained_any:
					summary_obj._drain_ms += float(maxi(0, Time.get_ticks_usec() - drain_t0_us)) / 1000.0
				if not drain_cap_lost and not summary_obj.timed_out and not _is_async_prewarm_supported_for_backend(rd_backend):
					drain_cap_lost = true
				if drain_cap_lost:
					async_prewarm = false
					rd_async = false
					gles3_async = false
					summary_obj.rd_async_prewarm = false
					summary_obj.gles3_async_prewarm = false
					_set_rig_prewarm_only(run_rig, false)
					# Replay unconfirmed async must_warm specs synchronously while within failsafe_ms.
					var replay_count := mini(cursor, plan.must_warm.size())
					summary_obj.must_warm_completed = maxi(0, summary_obj.must_warm_completed - replay_count)
					var replay_cursor := 0
					var replay_batch_cap := rd_sync_base_batch if rd_backend else serial_base_batch
					while replay_cursor < replay_count:
						if not _is_current(attempt_gen):
							return _finish_cancelled(attempt_gen, summary_obj, entry_started_us, run_rig)
						var elapsed_replay_ms := float(Time.get_ticks_usec() - entry_started_us) / 1000.0
						if elapsed_replay_ms >= failsafe_ms:
							summary_obj.timed_out = true
							break
						var replay_specs := _take_batch(plan.must_warm.slice(0, replay_count), replay_cursor, replay_batch_cap, rd_backend)
						replay_cursor += replay_specs.size()
						batch_index += 1
						var replay_rem_s := maxf(0.01, (failsafe_ms - elapsed_replay_ms) / 1000.0)
						var replay_res := await _render_entry_batch(attempt_gen, run_rig, replay_specs, batch_index, rd_backend, options.pin_materials, summary_obj.session_started, replay_rem_s, entry_ctx_sig)
						if not _is_current(attempt_gen):
							return _finish_cancelled(attempt_gen, summary_obj, entry_started_us, run_rig)
						if bool(replay_res.get("timed_out", false)):
							var replay_to_ms: float = float(replay_res.get("elapsed_ms", 0.0))
							if replay_to_ms > 0.0:
								summary_obj._record_batch_timing(replay_to_ms)
							summary_obj.timed_out = true
							break
						summary_obj._record_batch_timing(float(replay_res.get("elapsed_ms", 0.0)))
						summary_obj.must_warm_batches = batch_index
						summary_obj.must_warm_completed += int(replay_res.get("rendered", 0))
				elif not summary_obj.timed_out and get_pending_shader_compilations() <= 0:
					for wi_idx: int in range(mini(cursor, plan.must_warm.size())):
						var sp := plan.must_warm[wi_idx] as _Plan.ProxySpec
						if sp != null:
							_mark_proxy_spec_warmed(sp, entry_ctx_sig)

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
		var bg_async := async_prewarm and _is_async_prewarm_supported_for_backend(rd_backend)
		_start_background_deferred(attempt_gen, deferred_handoff, rd_backend, bg_async, shadows_enabled, msaa_3d, options)

	summary_obj._end_entry_log(false, _bg_active)
	must_warm_completed.emit(summary_obj.copy())
	if _is_current(attempt_gen):
		completed.emit(summary_obj.copy())
	return summary_obj.copy()


func _finish_cancelled(attempt_gen: int, summary_obj: Summary, entry_started_us: int, run_rig: _ViewportRig) -> Summary:
	summary_obj.cancelled = true
	summary_obj.total_entry_ms = float(Time.get_ticks_usec() - entry_started_us) / 1000.0
	summary_obj._end_entry_log()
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


static func _make_double_sided_mesh(half_size: float, skinned: bool, format_mask: int = 0) -> ArrayMesh:
	var s := half_size
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	# Two triangles with opposite winding (CW front + CCW back) so CULL_BACK, CULL_FRONT and CULL_DISABLED all rasterize.
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([
		Vector3(-s, -s, 0.0),
		Vector3(s, s, 0.0),
		Vector3(s, -s, 0.0),
		Vector3(-s, -s, 0.0),
		Vector3(s, -s, 0.0),
		Vector3(s, s, 0.0),
	])
	var use_all := format_mask == 0
	if use_all or (format_mask & Mesh.ARRAY_FORMAT_NORMAL) != 0:
		arrays[Mesh.ARRAY_NORMAL] = PackedVector3Array([
			Vector3.BACK, Vector3.BACK, Vector3.BACK,
			Vector3.FORWARD, Vector3.FORWARD, Vector3.FORWARD,
		])
	if use_all or (format_mask & Mesh.ARRAY_FORMAT_TANGENT) != 0:
		arrays[Mesh.ARRAY_TANGENT] = PackedFloat32Array([
			1.0, 0.0, 0.0, 1.0,
			1.0, 0.0, 0.0, 1.0,
			1.0, 0.0, 0.0, 1.0,
			1.0, 0.0, 0.0, -1.0,
			1.0, 0.0, 0.0, -1.0,
			1.0, 0.0, 0.0, -1.0,
		])
	if use_all or (format_mask & Mesh.ARRAY_FORMAT_COLOR) != 0:
		arrays[Mesh.ARRAY_COLOR] = PackedColorArray([
			Color.WHITE, Color.WHITE, Color.WHITE,
			Color.WHITE, Color.WHITE, Color.WHITE,
		])
	if use_all or (format_mask & Mesh.ARRAY_FORMAT_TEX_UV) != 0:
		arrays[Mesh.ARRAY_TEX_UV] = PackedVector2Array([
			Vector2(0.0, 0.0), Vector2(1.0, 1.0), Vector2(1.0, 0.0),
			Vector2(0.0, 0.0), Vector2(1.0, 0.0), Vector2(1.0, 1.0),
		])
	if use_all or (format_mask & Mesh.ARRAY_FORMAT_TEX_UV2) != 0:
		arrays[Mesh.ARRAY_TEX_UV2] = PackedVector2Array([
			Vector2(0.0, 0.0), Vector2(1.0, 1.0), Vector2(1.0, 0.0),
			Vector2(0.0, 0.0), Vector2(1.0, 0.0), Vector2(1.0, 1.0),
		])
	var flags := 0
	if skinned or (not use_all and ((format_mask & Mesh.ARRAY_FORMAT_BONES) != 0 or (format_mask & Mesh.ARRAY_FORMAT_WEIGHTS) != 0)):
		if not use_all and (format_mask & Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS) != 0:
			flags |= Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS
			var bones8 := PackedInt32Array()
			bones8.resize(48)
			var weights8 := PackedFloat32Array()
			weights8.resize(48)
			for vi: int in range(6):
				weights8[vi * 8] = 1.0
			arrays[Mesh.ARRAY_BONES] = bones8
			arrays[Mesh.ARRAY_WEIGHTS] = weights8
		else:
			arrays[Mesh.ARRAY_BONES] = PackedInt32Array([
				0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
				0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
			])
			arrays[Mesh.ARRAY_WEIGHTS] = PackedFloat32Array([
				1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0,
				1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0,
			])
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, flags)
	return mesh


func _ensure_unit_meshes() -> void:
	if _unit_mesh == null:
		_unit_mesh = _make_double_sided_mesh(0.3, false)
	if _skinned_mesh == null:
		_skinned_mesh = _make_double_sided_mesh(0.3, true)


func _get_proxy_mesh_for_mask(format_mask: int, skinned: bool, rd_backend: bool) -> ArrayMesh:
	_ensure_unit_meshes()
	var masked := format_mask & _VERTEX_FORMAT_RELEVANT_MASK
	if not rd_backend or masked == 0:
		return _skinned_mesh if skinned else _unit_mesh
	var cache_key := "%d|%d" % [masked, 1 if skinned else 0]
	if _format_meshes.has(cache_key):
		return _format_meshes[cache_key] as ArrayMesh
	var mesh := _make_double_sided_mesh(0.3, skinned, masked)
	if _format_meshes.size() < _MAX_CACHED_FORMAT_MESHES:
		_format_meshes[cache_key] = mesh
	return mesh


static func _make_blend_shape_proxy_mesh(bs_mask: int) -> ArrayMesh:
	var s := 0.3
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	var base_verts := PackedVector3Array([
		Vector3(-s, -s, 0.0),
		Vector3(s, s, 0.0),
		Vector3(s, -s, 0.0),
		Vector3(-s, -s, 0.0),
		Vector3(s, -s, 0.0),
		Vector3(s, s, 0.0),
	])
	arrays[Mesh.ARRAY_VERTEX] = base_verts
	var has_normal := (bs_mask & _BS_FLAG_NORMAL) != 0
	var has_tangent := (bs_mask & _BS_FLAG_TANGENT) != 0
	var use_skeleton := (bs_mask & _BS_FLAG_SKELETON) != 0
	var use_8_weights := use_skeleton and (bs_mask & _BS_FLAG_EIGHT_WEIGHTS) != 0
	var normals := PackedVector3Array([
		Vector3.BACK, Vector3.BACK, Vector3.BACK,
		Vector3.FORWARD, Vector3.FORWARD, Vector3.FORWARD,
	])
	var tangents := PackedFloat32Array([
		1.0, 0.0, 0.0, 1.0,
		1.0, 0.0, 0.0, 1.0,
		1.0, 0.0, 0.0, 1.0,
		1.0, 0.0, 0.0, -1.0,
		1.0, 0.0, 0.0, -1.0,
		1.0, 0.0, 0.0, -1.0,
	])
	if has_normal:
		arrays[Mesh.ARRAY_NORMAL] = normals
	if has_tangent:
		arrays[Mesh.ARRAY_TANGENT] = tangents
	arrays[Mesh.ARRAY_COLOR] = PackedColorArray([
		Color.WHITE, Color.WHITE, Color.WHITE,
		Color.WHITE, Color.WHITE, Color.WHITE,
	])
	arrays[Mesh.ARRAY_TEX_UV] = PackedVector2Array([
		Vector2(0.0, 0.0), Vector2(1.0, 1.0), Vector2(1.0, 0.0),
		Vector2(0.0, 0.0), Vector2(1.0, 0.0), Vector2(1.0, 1.0),
	])
	arrays[Mesh.ARRAY_TEX_UV2] = PackedVector2Array([
		Vector2(0.0, 0.0), Vector2(1.0, 1.0), Vector2(1.0, 0.0),
		Vector2(0.0, 0.0), Vector2(1.0, 0.0), Vector2(1.0, 1.0),
	])
	var flags := 0
	if use_skeleton:
		if use_8_weights:
			flags |= Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS
			var bones8 := PackedInt32Array()
			bones8.resize(48)
			var weights8 := PackedFloat32Array()
			weights8.resize(48)
			for vi: int in range(6):
				weights8[vi * 8] = 1.0
			arrays[Mesh.ARRAY_BONES] = bones8
			arrays[Mesh.ARRAY_WEIGHTS] = weights8
		else:
			arrays[Mesh.ARRAY_BONES] = PackedInt32Array([
				0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
				0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
			])
			arrays[Mesh.ARRAY_WEIGHTS] = PackedFloat32Array([
				1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0,
				1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0,
			])
	var bs_arrays: Array[Array] = []
	for dz: float in [0.01, -0.01]:
		var bs := []
		bs.resize(Mesh.ARRAY_MAX)
		var bs_verts := PackedVector3Array()
		bs_verts.resize(base_verts.size())
		for vi: int in range(base_verts.size()):
			bs_verts[vi] = base_verts[vi] + Vector3(0.0, 0.0, dz)
		bs[Mesh.ARRAY_VERTEX] = bs_verts
		if has_normal:
			bs[Mesh.ARRAY_NORMAL] = normals
		if has_tangent:
			bs[Mesh.ARRAY_TANGENT] = tangents
		bs_arrays.append(bs)
	var mesh := ArrayMesh.new()
	mesh.add_blend_shape(&"bs0")
	mesh.add_blend_shape(&"bs1")
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, bs_arrays, {}, flags)
	return mesh


func _get_blend_shape_proxy_mesh(bs_mask: int) -> ArrayMesh:
	if _blend_shape_meshes.has(bs_mask):
		return _blend_shape_meshes[bs_mask] as ArrayMesh
	var mesh := _make_blend_shape_proxy_mesh(bs_mask)
	_blend_shape_meshes[bs_mask] = mesh
	return mesh


static func _resolve_offscreen_viewport_scaling(requested_size: Vector2i, raw_scale: float) -> Dictionary:
	# GLES3 disables scaling_3d_mode (flipping APPLY_TONEMAPPING) whenever round(size * scale) == size.
	# Whenever the caller runs with a non-1.0 scale, clamp size >= 8x8 and normalize offscreen scale
	# to 0.5 (downscale) or 1.5 (upscale) so internal_size != target_size is guaranteed.
	var is_scaled := raw_scale > 0.0 and not is_equal_approx(raw_scale, 1.0)
	if not is_scaled:
		return {
			"size": Vector2i(maxi(4, requested_size.x), maxi(4, requested_size.y)),
			"scale": 1.0,
			"is_scaled": false,
		}
	var eff_size := Vector2i(maxi(8, requested_size.x), maxi(8, requested_size.y))
	var eff_scale := 0.5 if raw_scale < 1.0 else 1.5
	return {
		"size": eff_size,
		"scale": eff_scale,
		"is_scaled": true,
	}


func _create_warmup_viewport(
		attempt_gen: int,
		vp_name: String,
		vp_size: Vector2i,
		shadows_enabled: bool,
		msaa_3d: int,
		prewarm_only: bool = false,
		env_override: Environment = null,
		scaling_3d_scale: float = -1.0,
		directional_light: bool = true,
		include_spot: bool = false,
		msaa_2d_override: int = -1,
		use_hdr_2d_override: int = -1,
		screen_space_aa_override: int = -1,
		scaling_3d_mode_override: int = -1,
		use_debanding_override: int = -1,
		prewarm_foreground: bool = false,
) -> _ViewportRig:
	var host_vp := get_viewport()
	var raw_scale := scaling_3d_scale if scaling_3d_scale > 0.0 else (host_vp.scaling_3d_scale if host_vp != null else 1.0)
	var scaled_cfg := _resolve_offscreen_viewport_scaling(vp_size, raw_scale)
	var eff_msaa_2d := msaa_2d_override if msaa_2d_override >= 0 else (int(host_vp.msaa_2d) if host_vp != null else int(Viewport.MSAA_DISABLED))
	var eff_use_hdr_2d := (use_hdr_2d_override > 0) if use_hdr_2d_override >= 0 else (host_vp.use_hdr_2d if host_vp != null else false)
	var eff_screen_space_aa := screen_space_aa_override if screen_space_aa_override >= 0 else (int(host_vp.screen_space_aa) if host_vp != null else int(Viewport.SCREEN_SPACE_AA_DISABLED))
	var eff_scaling_3d_mode := scaling_3d_mode_override if scaling_3d_mode_override >= 0 else (int(host_vp.scaling_3d_mode) if host_vp != null else int(Viewport.SCALING_3D_MODE_BILINEAR))
	var eff_use_debanding := (use_debanding_override > 0) if use_debanding_override >= 0 else (host_vp.use_debanding if host_vp != null else false)

	var vp := SubViewport.new()
	vp.name = vp_name
	vp.set_meta("_gw_warmup_internal", true)
	vp.gui_disable_input = true
	vp.transparent_bg = false
	vp.use_occlusion_culling = false
	vp.audio_listener_enable_2d = false
	vp.audio_listener_enable_3d = false
	vp.positional_shadow_atlas_size = 0
	vp.size = scaled_cfg["size"] as Vector2i
	vp.world_3d = World3D.new()
	vp.msaa_3d = msaa_3d as Viewport.MSAA
	if int(vp.msaa_2d) != eff_msaa_2d:
		vp.msaa_2d = eff_msaa_2d as Viewport.MSAA
	if vp.use_hdr_2d != eff_use_hdr_2d:
		vp.use_hdr_2d = eff_use_hdr_2d
	if int(vp.screen_space_aa) != eff_screen_space_aa:
		vp.screen_space_aa = eff_screen_space_aa as Viewport.ScreenSpaceAA
	if int(vp.scaling_3d_mode) != eff_scaling_3d_mode:
		vp.scaling_3d_mode = eff_scaling_3d_mode as Viewport.Scaling3DMode
	if vp.use_debanding != eff_use_debanding:
		vp.use_debanding = eff_use_debanding
	vp.scaling_3d_scale = float(scaled_cfg["scale"])
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(vp)
	vp.set_meta("_gw_prewarm_foreground", prewarm_foreground)
	if RenderingServer.has_method(&"viewport_set_shader_prewarm_foreground"):
		RenderingServer.call(&"viewport_set_shader_prewarm_foreground", vp.get_viewport_rid(), prewarm_foreground)
	if prewarm_only and RenderingServer.has_method(&"viewport_set_shader_prewarm_only"):
		RenderingServer.call(&"viewport_set_shader_prewarm_only", vp.get_viewport_rid(), true)

	# Always reuse the original Environment reference (never duplicate(true)) to avoid GLES3 sky radiance leaks.
	var target_env: Environment = env_override
	if target_env == null and host_vp != null and host_vp.world_3d != null and host_vp.world_3d.environment != null:
		target_env = host_vp.world_3d.environment
	if target_env != null:
		var env := WorldEnvironment.new()
		env.environment = target_env
		vp.add_child(env)

	var sun: DirectionalLight3D = null
	if directional_light:
		sun = DirectionalLight3D.new()
		sun.set_meta("_gw_warmup_internal", true)
		sun.rotation_degrees = Vector3(-38.0, -35.0, 0.0)
		sun.shadow_enabled = shadows_enabled
		sun.directional_shadow_max_distance = 30.0
		vp.add_child(sun)

	var omni := OmniLight3D.new()
	omni.set_meta("_gw_warmup_internal", true)
	omni.position = Vector3(0.0, 0.0, 3.0)
	omni.omni_range = 20.0
	omni.light_energy = 1.0
	omni.shadow_enabled = false
	omni.visible = false
	vp.add_child(omni)

	var spot: SpotLight3D = null
	if include_spot:
		spot = _make_rig_spot_light()
		vp.add_child(spot)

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
	rig.spot = spot
	rig.camera = cam
	rig.ctx_sig = _Plan.render_context_signature(
			target_env,
			msaa_3d,
			bool(scaled_cfg["is_scaled"]),
			shadows_enabled,
			eff_msaa_2d,
			eff_use_hdr_2d,
			eff_screen_space_aa,
			eff_scaling_3d_mode,
			eff_use_debanding,
	)
	return rig


static func _make_rig_spot_light() -> SpotLight3D:
	var spot := SpotLight3D.new()
	spot.set_meta("_gw_warmup_internal", true)
	spot.position = Vector3(0.0, 0.0, 4.0)
	spot.spot_range = 20.0
	spot.spot_angle = 60.0
	spot.light_energy = 1.0
	spot.shadow_enabled = false
	spot.visible = false
	return spot


func _configure_rig_lights(rig: _ViewportRig, rd_backend: bool, light_combo: int) -> void:
	if rig == null or not is_instance_valid(rig.viewport):
		return
	var want_omni := (not rd_backend) and ((light_combo & _LIGHT_OMNI) != 0)
	var want_spot := (not rd_backend) and ((light_combo & _LIGHT_SPOT) != 0)
	if is_instance_valid(rig.omni):
		rig.omni.visible = want_omni
	if want_spot and not is_instance_valid(rig.spot):
		rig.spot = _make_rig_spot_light()
		rig.viewport.add_child(rig.spot)
	if is_instance_valid(rig.spot):
		rig.spot.visible = want_spot


func _recommended_rig_batch_size(rd_backend: bool, async_prewarm: bool) -> int:
	if rd_backend:
		if async_prewarm:
			return default_rd_async_batch_size()
		if is_rd_mali_gpu():
			return DEFAULT_RD_MALI_COLD_BATCH_SIZE
		if is_rd_metal_driver():
			return DEFAULT_RD_METAL_COLD_BATCH_SIZE
		return DEFAULT_RD_BATCH_SIZE
	if async_prewarm:
		return default_gles3_async_batch_size()
	return DEFAULT_GLES3_BATCH_SIZE


static func _resolve_effective_cast_shadow(item: _WarmItem) -> int:
	if item == null:
		return GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if item.pass_mode == _PASS_COLOR_ONLY:
		return GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if item.pass_mode == _PASS_DEPTH_ONLY:
		return GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	return item.cast_shadow


static func _item_supports_async_prewarm_only(item: _WarmItem, rd_backend: bool = false) -> bool:
	if item == null:
		return false
	if item.kind == &"gpu_particles" or item.kind == &"blend_shape":
		return false
	if item.kind == &"canvas_2d":
		return not rd_backend and is_gles3_canvas_async_prewarm_supported()
	if item.kind == &"skinned":
		return rd_backend
	return true


static func _is_heavy_sync_item(item: _WarmItem) -> bool:
	if item == null:
		return false
	return item.kind == &"skinned" or item.kind == &"gpu_particles" or item.kind == &"blend_shape"


static func _has_remaining_heavy_sync_item(entries: Array[Dictionary], start_idx: int) -> bool:
	for i: int in range(maxi(0, start_idx), entries.size()):
		if _is_heavy_sync_item(entries[i]["item"] as _WarmItem):
			return true
	return false


static func _has_async_eligible_item(items: Array[_WarmItem], rd_backend: bool = false) -> bool:
	for item: _WarmItem in items:
		if _item_supports_async_prewarm_only(item, rd_backend):
			return true
	return false


static func _item_supports_gles3_prewarm_only(item: _WarmItem) -> bool:
	return _item_supports_async_prewarm_only(item, false)


func _materialize_warm_item_material(item: _WarmItem, rd_backend: bool) -> Material:
	if item == null:
		return null
	if item.material != null:
		if item.strip_textures and item.material is BaseMaterial3D:
			return _Plan.clone_texture_free_base_material(item.material as BaseMaterial3D, rd_backend)
		return item.material
	if item.shader != null:
		var sm := ShaderMaterial.new()
		sm.shader = item.shader
		return sm
	return null


func _resolve_item_key(item: _WarmItem, mat: Material, rd_backend: bool, shadows_enabled: bool, ctx_sig: String = "") -> String:
	if not item.key.is_empty():
		return item.key
	var sig := _Plan.material_signature(mat, rd_backend) if mat != null else "EMPTY"
	var shadow_sensitive := _Plan.material_is_shadow_sensitive(mat) if mat != null else true
	var mesh_tag := ""
	if item.source_mesh != null:
		mesh_tag = item.source_mesh.resource_path if item.source_mesh.resource_path.begins_with("res://") else ("M:%d" % item.source_mesh.get_instance_id())
	var eff_cs := _resolve_effective_cast_shadow(item)
	var vf := item.vertex_format_mask & _VERTEX_FORMAT_RELEVANT_MASK
	return _Plan.build_item_key(sig, rd_backend, item.kind, eff_cs, shadow_sensitive, shadows_enabled, item.light_combo, mesh_tag, "", ctx_sig, vf, item.use_colors, item.use_custom_data)


func _resolve_color_only_key(item: _WarmItem, mat: Material, rd_backend: bool, shadows_enabled: bool, ctx_sig: String = "") -> String:
	if item == null or not item.key.is_empty() or item.kind == &"canvas_2d":
		return ""
	if item.pass_mode != _PASS_BOTH:
		return ""
	if item.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_ON and item.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED:
		return ""
	var sig := _Plan.material_signature(mat, rd_backend) if mat != null else "EMPTY"
	var shadow_sensitive := _Plan.material_is_shadow_sensitive(mat) if mat != null else true
	var mesh_tag := ""
	if item.source_mesh != null:
		mesh_tag = item.source_mesh.resource_path if item.source_mesh.resource_path.begins_with("res://") else ("M:%d" % item.source_mesh.get_instance_id())
	var vf := item.vertex_format_mask & _VERTEX_FORMAT_RELEVANT_MASK
	return _Plan.build_item_key(sig, rd_backend, item.kind, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, shadow_sensitive, shadows_enabled, item.light_combo, mesh_tag, "", ctx_sig, vf, item.use_colors, item.use_custom_data)


static func _proxy_spec_warmed_keys(spec: _Plan.ProxySpec, ctx_sig: String) -> Array[String]:
	var keys: Array[String] = []
	if spec == null or ctx_sig.is_empty():
		return keys
	keys.append(spec.key + "|ctx=" + ctx_sig)
	if (spec.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_ON or spec.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED) and spec.key.contains("|cs=1|"):
		keys.append(spec.key.replace("|cs=1|", "|cs=0|") + "|ctx=" + ctx_sig)
	return keys


func _mark_proxy_spec_warmed(spec: _Plan.ProxySpec, ctx_sig: String) -> void:
	for k: String in _proxy_spec_warmed_keys(spec, ctx_sig):
		_mark_warmed(k)


func _filter_prepared_entries(
		prepared_entries: Array[Dictionary],
		skip_warmed: bool,
		pending_keys: Dictionary = {},
) -> Dictionary:
	var entries: Array[Dictionary] = []
	var skipped := 0
	var local_seen: Dictionary = {}
	for e: Dictionary in prepared_entries:
		var key: String = str(e["key"])
		if skip_warmed and (_is_warmed(key) or pending_keys.has(key)):
			skipped += 1
			continue
		if local_seen.has(key):
			continue
		local_seen[key] = true
		entries.append(e)
	return {"entries": entries, "skipped": skipped}


func _get_shared_skeleton_tf_material() -> StandardMaterial3D:
	if _shared_skel_tf_material == null:
		_shared_skel_tf_material = StandardMaterial3D.new()
		_shared_skel_tf_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_shared_skel_tf_material.disable_fog = true
		_shared_skel_tf_material.disable_ambient_light = true
	return _shared_skel_tf_material


func _get_gles3_skel_tf_proxy_mesh(tf_mask: int) -> ArrayMesh:
	_ensure_unit_meshes()
	if tf_mask == (Mesh.ARRAY_FORMAT_NORMAL | Mesh.ARRAY_FORMAT_TANGENT):
		return _skinned_mesh
	var cache_key := "gles3_skel|%d" % tf_mask
	if _format_meshes.has(cache_key):
		return _format_meshes[cache_key] as ArrayMesh
	var mesh := _make_double_sided_mesh(0.3, true, tf_mask | Mesh.ARRAY_FORMAT_VERTEX)
	if _format_meshes.size() < _MAX_CACHED_FORMAT_MESHES:
		_format_meshes[cache_key] = mesh
	return mesh


func _split_gles3_skinned_items(items: Array[_WarmItem]) -> Array[_WarmItem]:
	var has_skinned := false
	for item: _WarmItem in items:
		if item != null and item.kind == &"skinned":
			has_skinned = true
			break
	if not has_skinned:
		return items
	var out: Array[_WarmItem] = []
	var seen_skel_tf: Dictionary = {}
	for item: _WarmItem in items:
		if item == null or item.kind != &"skinned":
			out.append(item)
			continue
		# Split the skinned mesh's surface material (SceneShaderGLES3) into the async mesh bucket
		# and deduplicate SkeletonShaderGLES3 (Transform Feedback) by vertex format into minimal sync proxies.
		var surface_item := _WarmItem.new()
		surface_item.material = item.material
		surface_item.shader = item.shader
		surface_item.strip_textures = item.strip_textures
		surface_item.kind = &"mesh"
		surface_item.cast_shadow = item.cast_shadow
		surface_item.light_combo = item.light_combo
		surface_item.pass_mode = item.pass_mode
		surface_item.vertex_format_mask = item.vertex_format_mask
		surface_item.use_colors = item.use_colors
		surface_item.use_custom_data = item.use_custom_data
		out.append(surface_item)

		var raw_flags := item.vertex_format_mask
		if item.skel_eight_weights:
			raw_flags |= Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS
		if item.source_mesh != null and item.source_mesh.get_surface_count() > 0:
			raw_flags |= _surface_format_flags(item.source_mesh, 0)
		var format_known := raw_flags != 0
		var tf_mask := (raw_flags & _GLES3_SKEL_TF_FORMAT_MASK) if format_known else (Mesh.ARRAY_FORMAT_NORMAL | Mesh.ARRAY_FORMAT_TANGENT)
		if not seen_skel_tf.has(tf_mask):
			seen_skel_tf[tf_mask] = true
			var skel_item := _WarmItem.new()
			skel_item.material = _get_shared_skeleton_tf_material()
			skel_item.strip_textures = false
			skel_item.kind = &"skinned"
			skel_item.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			skel_item.light_combo = _LIGHT_NONE
			skel_item.vertex_format_mask = tf_mask
			skel_item.source_mesh = _get_gles3_skel_tf_proxy_mesh(tf_mask)
			skel_item.key = "SKEL_TF|vf=%d" % tf_mask
			out.append(skel_item)
	return out


func _prepare_warm_entries(
		items: Array[_WarmItem],
		rd_backend: bool,
		shadows_enabled: bool,
		skip_warmed: bool,
		ctx_sig: String = "",
		pending_keys: Dictionary = {},
		tf_clones: Dictionary = {},
) -> Dictionary:
	var entries: Array[Dictionary] = []
	var skipped := 0
	var local_seen: Dictionary = {}
	for item: _WarmItem in items:
		if item == null:
			continue
		var mat: Material = null
		if item.material != null and item.strip_textures and item.material is BaseMaterial3D:
			var mid := item.material.get_instance_id()
			if tf_clones.has(mid):
				mat = tf_clones[mid] as Material
			else:
				mat = _Plan.clone_texture_free_base_material(item.material as BaseMaterial3D, rd_backend)
				tf_clones[mid] = mat
		else:
			mat = _materialize_warm_item_material(item, rd_backend)
		if mat == null:
			continue
		var key := _resolve_item_key(item, mat, rd_backend, shadows_enabled, ctx_sig)
		if skip_warmed and (_is_warmed(key) or pending_keys.has(key)):
			skipped += 1
			continue
		if local_seen.has(key):
			continue
		local_seen[key] = true
		var also_warm_key := _resolve_color_only_key(item, mat, rd_backend, shadows_enabled, ctx_sig)
		if also_warm_key == key:
			also_warm_key = ""
		var combo := 0 if rd_backend else (item.light_combo & 3)
		if item.kind == &"canvas_2d":
			combo = _LIGHT_NONE
		entries.append({
			"item": item,
			"mat": mat,
			"key": key,
			"also_warm_key": also_warm_key,
			"light_combo": combo,
			"supports_prewarm_only": _item_supports_async_prewarm_only(item, rd_backend),
		})
	if entries.size() > 1:
		if not rd_backend:
			# Group GLES3 items into async-eligible buckets (0..3) first, then sync-only buckets (0..3),
			# so batches never mix light combos or prewarm-only compatibility.
			var async_buckets: Array[Array] = [[], [], [], []]
			var sync_buckets: Array[Array] = [[], [], [], []]
			for e: Dictionary in entries:
				var idx := int(e["light_combo"]) & 3
				if bool(e["supports_prewarm_only"]):
					async_buckets[idx].append(e)
				else:
					sync_buckets[idx].append(e)
			var grouped: Array[Dictionary] = []
			for b: Array in async_buckets:
				for e: Dictionary in b:
					grouped.append(e)
			for b: Array in sync_buckets:
				for e: Dictionary in b:
					grouped.append(e)
			entries = grouped
		else:
			# Group RD items into three ordered buckets:
			# 1) async-eligible light items (mesh/multimesh/cpu_particles/etc.)
			# 2) async-eligible heavy items (skinned)
			# 3) sync-only items (canvas_2d/gpu_particles/blend_shape)
			# Async-prewarm RD hosts run buckets 1 and 2 continuously without toggling prewarm_only;
			# sync-fallback RD hosts (heavy_sync_cap > 0) keep light meshes and skinned meshes coalesced
			# into full batches instead of fragmenting interleaved sequences into 1-item batches.
			var async_light_rd: Array[Dictionary] = []
			var async_skinned_rd: Array[Dictionary] = []
			var sync_rd: Array[Dictionary] = []
			for e: Dictionary in entries:
				if bool(e["supports_prewarm_only"]):
					if _is_heavy_sync_item(e["item"] as _WarmItem):
						async_skinned_rd.append(e)
					else:
						async_light_rd.append(e)
				else:
					sync_rd.append(e)
			async_light_rd.append_array(async_skinned_rd)
			async_light_rd.append_array(sync_rd)
			entries = async_light_rd
	return {"entries": entries, "skipped": skipped}


static func _take_entry_batch(
		entries: Array[Dictionary],
		start_idx: int,
		max_count: int,
		rd_backend: bool,
		split_prewarm_only: bool = false,
		heavy_sync_cap: int = 0,
) -> Array[Dictionary]:
	var batch: Array[Dictionary] = []
	if start_idx >= entries.size():
		return batch
	var first_combo := int(entries[start_idx]["light_combo"])
	var first_prewarm := bool(entries[start_idx]["supports_prewarm_only"])
	var first_item := entries[start_idx]["item"] as _WarmItem
	var first_heavy := rd_backend and heavy_sync_cap > 0 and _is_heavy_sync_item(first_item)
	var first_is_canvas := first_item != null and first_item.kind == &"canvas_2d"
	var end_idx := mini(entries.size(), start_idx + maxi(1, max_count))
	if first_heavy:
		end_idx = mini(end_idx, start_idx + heavy_sync_cap)
	for i: int in range(start_idx, end_idx):
		var e: Dictionary = entries[i]
		if not rd_backend and int(e["light_combo"]) != first_combo:
			break
		if split_prewarm_only and bool(e["supports_prewarm_only"]) != first_prewarm:
			break
		if rd_backend and heavy_sync_cap > 0:
			var wi := e["item"] as _WarmItem
			var e_heavy := _is_heavy_sync_item(wi)
			var e_is_canvas := wi != null and wi.kind == &"canvas_2d"
			if not first_heavy and not first_is_canvas and e_heavy:
				break
			if first_heavy and not e_heavy and not e_is_canvas:
				break
			if e_heavy:
				if batch.size() >= heavy_sync_cap:
					break
				end_idx = mini(end_idx, start_idx + heavy_sync_cap)
		batch.append(e)
	return batch


func _spawn_warm_item_node(item: _WarmItem, mat: Material, offset: Vector3, rd_backend: bool = false) -> Node:
	_ensure_unit_meshes()
	if item.kind == &"canvas_2d":
		var rect := ColorRect.new()
		rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		rect.size = Vector2(4.0, 4.0)
		rect.material = mat
		return rect

	var base_mesh: Mesh = item.source_mesh if item.source_mesh != null else _get_proxy_mesh_for_mask(item.vertex_format_mask, false, rd_backend)
	var cast_setting := _resolve_effective_cast_shadow(item) as GeometryInstance3D.ShadowCastingSetting

	if item.kind == &"multimesh":
		var mmi := MultiMeshInstance3D.new()
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = item.use_colors
		mm.use_custom_data = item.use_custom_data
		mm.mesh = base_mesh
		mm.instance_count = 1
		mm.set_instance_transform(0, Transform3D.IDENTITY)
		if mm.use_colors:
			mm.set_instance_color(0, Color.WHITE)
		if mm.use_custom_data:
			mm.set_instance_custom_data(0, Color.WHITE)
		mmi.multimesh = mm
		mmi.material_override = mat
		mmi.cast_shadow = cast_setting
		mmi.extra_cull_margin = 16.0
		mmi.position = offset
		return mmi

	if item.kind == &"blend_shape":
		var bs_mesh := _get_blend_shape_proxy_mesh(item.blend_shape_mask)
		var use_skeleton := (item.blend_shape_mask & _BS_FLAG_SKELETON) != 0
		var bs_mi := MeshInstance3D.new()
		bs_mi.mesh = bs_mesh
		bs_mi.material_override = mat
		bs_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		bs_mi.extra_cull_margin = 16.0
		# Non-zero weights ensure GLES3 executes Base, intermediate Blend, and Final Transform Feedback passes.
		if bs_mesh.get_blend_shape_count() >= 1:
			bs_mi.set_blend_shape_value(0, 0.5)
		if bs_mesh.get_blend_shape_count() >= 2:
			bs_mi.set_blend_shape_value(1, 0.25)
		if use_skeleton:
			var bs_skel := Skeleton3D.new()
			bs_skel.add_bone("root")
			bs_skel.position = offset
			bs_skel.add_child(bs_mi)
			bs_mi.skeleton = NodePath("..")
			return bs_skel
		bs_mi.position = offset
		return bs_mi

	if item.kind == &"skinned":
		var skel := Skeleton3D.new()
		skel.add_bone("root")
		skel.position = offset
		var smi := MeshInstance3D.new()
		smi.mesh = item.source_mesh if item.source_mesh != null else _get_proxy_mesh_for_mask(item.vertex_format_mask, true, rd_backend)
		smi.material_override = mat
		smi.cast_shadow = cast_setting
		smi.extra_cull_margin = 16.0
		skel.add_child(smi)
		smi.skeleton = NodePath("..")
		return skel

	if item.kind == &"cpu_particles":
		var cpu := CPUParticles3D.new()
		cpu.amount = 1
		cpu.lifetime = 0.1
		cpu.one_shot = true
		cpu.emitting = true
		cpu.gravity = Vector3.ZERO
		cpu.mesh = base_mesh
		cpu.material_override = mat
		cpu.cast_shadow = cast_setting
		cpu.extra_cull_margin = 16.0
		cpu.position = offset
		return cpu

	if item.kind == &"gpu_particles":
		var gpu := GPUParticles3D.new()
		gpu.amount = 1
		gpu.lifetime = 0.1
		gpu.one_shot = true
		gpu.emitting = true
		var pm := ParticleProcessMaterial.new()
		pm.gravity = Vector3.ZERO
		pm.initial_velocity_min = 0.0
		pm.initial_velocity_max = 0.0
		gpu.process_material = pm
		gpu.draw_passes = 1
		gpu.draw_pass_1 = base_mesh
		gpu.material_override = mat
		gpu.cast_shadow = cast_setting
		gpu.extra_cull_margin = 16.0
		gpu.position = offset
		return gpu

	var mi := MeshInstance3D.new()
	mi.mesh = base_mesh
	mi.material_override = mat
	mi.cast_shadow = cast_setting
	mi.extra_cull_margin = 16.0
	mi.position = offset
	return mi


func _host_context_signature(shadows_enabled: bool) -> String:
	var host_vp := get_viewport()
	var env: Environment = host_vp.world_3d.environment if host_vp != null and host_vp.world_3d != null else null
	var msaa_3d := int(host_vp.msaa_3d) if host_vp != null else int(Viewport.MSAA_DISABLED)
	var msaa_2d := int(host_vp.msaa_2d) if host_vp != null else int(Viewport.MSAA_DISABLED)
	var use_hdr_2d := host_vp.use_hdr_2d if host_vp != null else false
	var screen_space_aa := int(host_vp.screen_space_aa) if host_vp != null else int(Viewport.SCREEN_SPACE_AA_DISABLED)
	var scaling_3d_mode := int(host_vp.scaling_3d_mode) if host_vp != null else int(Viewport.SCALING_3D_MODE_BILINEAR)
	var use_debanding := host_vp.use_debanding if host_vp != null else false
	var is_scaled := host_vp != null and host_vp.scaling_3d_scale > 0.0 and not is_equal_approx(host_vp.scaling_3d_scale, 1.0)
	return _Plan.render_context_signature(
			env,
			msaa_3d,
			is_scaled,
			shadows_enabled,
			msaa_2d,
			use_hdr_2d,
			screen_space_aa,
			scaling_3d_mode,
			use_debanding,
	)


func _set_rig_prewarm_only(rig: _ViewportRig, enabled: bool) -> void:
	if rig != null and is_instance_valid(rig.viewport) and RenderingServer.has_method(&"viewport_set_shader_prewarm_only"):
		RenderingServer.call(&"viewport_set_shader_prewarm_only", rig.viewport.get_viewport_rid(), enabled)


func _setup_entry_viewport(attempt_gen: int, shadows_enabled: bool, msaa_3d: int, prewarm_only: bool = false) -> _ViewportRig:
	_cleanup_entry_viewport()
	var rig := _create_warmup_viewport(attempt_gen, "ShaderWarmupViewport", Vector2i(256, 256), shadows_enabled, msaa_3d, prewarm_only, null, -1.0, true, false, -1, -1, -1, -1, -1, true)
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
	_pin_material(mat)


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
		ctx_sig: String = "",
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
		if not ctx_sig.is_empty():
			for s: Variant in valid_specs:
				_mark_proxy_spec_warmed(s as _Plan.ProxySpec, ctx_sig)
		return {"elapsed_ms": maxf(0.0, simulated_ms), "rendered": valid_specs.size(), "timed_out": false}

	if rig == null or not is_instance_valid(rig.viewport):
		return {"elapsed_ms": 0.0, "rendered": 0, "timed_out": false}
	var spawned: Array = []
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
	for raw_node: Variant in spawned:
		if is_instance_valid(raw_node) and raw_node is Node:
			(raw_node as Node).queue_free()
	if draw_status == "cancelled" or not _is_current(attempt_gen):
		return {"elapsed_ms": elapsed_ms, "rendered": 0, "timed_out": false}
	if draw_status == "timed_out":
		return {"elapsed_ms": elapsed_ms, "rendered": 0, "timed_out": true}
	if not ctx_sig.is_empty():
		for spec_v: Variant in batch_specs:
			var sp := spec_v as _Plan.ProxySpec
			if sp != null:
				_mark_proxy_spec_warmed(sp, ctx_sig)
	return {"elapsed_ms": elapsed_ms, "rendered": spawned.size(), "timed_out": false}


func _start_background_deferred(
		attempt_gen: int,
		deferred_specs: Array,
		rd_backend: bool,
		async_prewarm: bool,
		shadows_enabled: bool,
		msaa_3d: int,
		options: Options,
) -> void:
	_bg_active = true
	_bg_generation = attempt_gen
	_bg_queue = deferred_specs.duplicate()
	_bg_rd_backend = rd_backend
	_bg_async_prewarm = async_prewarm and _is_async_prewarm_supported_for_backend(rd_backend)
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
	_bg_cap_lost = false
	_bg_unconfirmed_submitted = 0
	_bg_unconfirmed_keys.clear()
	_bg_drain_started_us = 0
	_bg_drain_timeout_s = maxf(5.0, options.entry_failsafe_seconds)


func _stop_background() -> void:
	_bg_active = false
	_bg_queue.clear()
	_bg_step_in_flight = false
	_bg_draining = false
	_bg_cap_lost = false
	_bg_unconfirmed_submitted = 0
	_bg_unconfirmed_keys.clear()
	_bg_drain_started_us = 0
	if _bg_rig != null:
		_bg_rig.dispose()
		_bg_rig = null


func _promote_bg_unconfirmed_keys() -> void:
	for k: String in _bg_unconfirmed_keys:
		_mark_warmed(k)
	_bg_unconfirmed_keys.clear()


func _process(delta: float) -> void:
	if not _bg_active or _bg_step_in_flight:
		return
	if _bg_generation != _generation:
		_stop_background()
		return
	if _bg_draining:
		if not _is_async_prewarm_supported_for_backend(_bg_rd_backend):
			_bg_cap_lost = true
		var pending := get_pending_shader_compilations()
		if pending <= 0:
			var cap_ok := not _bg_cap_lost and _is_async_prewarm_supported_for_backend(_bg_rd_backend)
			if _bg_unconfirmed_submitted > 0 and cap_ok:
				_last_summary.deferred_completed += _bg_unconfirmed_submitted
				_promote_bg_unconfirmed_keys()
			else:
				_bg_async_prewarm = false
				_set_rig_prewarm_only(_bg_rig, false)
				_bg_unconfirmed_keys.clear()
			_bg_unconfirmed_submitted = 0
			_finish_background()
			return
		var drain_elapsed_s := float(maxi(0, Time.get_ticks_usec() - _bg_drain_started_us)) / 1_000_000.0
		if drain_elapsed_s >= _bg_drain_timeout_s:
			_last_summary.timed_out = true
			_stop_background()
		return
	if _bg_queue.is_empty():
		if (_bg_async_prewarm or _bg_unconfirmed_submitted > 0) and not _is_async_prewarm_supported_for_backend(_bg_rd_backend):
			_bg_cap_lost = true
		if (_bg_async_prewarm or _bg_unconfirmed_submitted > 0) and get_pending_shader_compilations() > 0:
			_bg_draining = true
			_bg_drain_started_us = Time.get_ticks_usec()
			return
		var bg_cap_ok := not _bg_cap_lost and _is_async_prewarm_supported_for_backend(_bg_rd_backend)
		if get_pending_shader_compilations() <= 0 and _bg_unconfirmed_submitted > 0 and bg_cap_ok:
			_last_summary.deferred_completed += _bg_unconfirmed_submitted
			_promote_bg_unconfirmed_keys()
		else:
			if _bg_async_prewarm or _bg_cap_lost:
				_bg_async_prewarm = false
				_set_rig_prewarm_only(_bg_rig, false)
			_bg_unconfirmed_keys.clear()
		_bg_unconfirmed_submitted = 0
		_finish_background()
		return
	if _bg_async_prewarm and not _is_async_prewarm_supported_for_backend(_bg_rd_backend):
		_bg_async_prewarm = false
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
	if _bg_async_prewarm and not _is_async_prewarm_supported_for_backend(_bg_rd_backend):
		_bg_async_prewarm = false
		_set_rig_prewarm_only(_bg_rig, false)
	var step_was_async := _bg_async_prewarm
	var compile_ms := 0.0
	var rendered := false
	var step_ctx_sig := _host_context_signature(_bg_shadows_enabled)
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
				_bg_rig = _create_warmup_viewport(attempt_gen, "ShaderWarmupBgViewport", Vector2i(64, 64), _bg_shadows_enabled, _bg_msaa_3d, _bg_async_prewarm, null, -1.0, true, false, -1, -1, -1, -1, -1, false)
			var step_rig := _bg_rig
			if step_rig != null and is_instance_valid(step_rig.viewport):
				step_ctx_sig = step_rig.ctx_sig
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

	if (_bg_async_prewarm or step_was_async) and not _is_async_prewarm_supported_for_backend(_bg_rd_backend):
		_bg_cap_lost = true
		_bg_async_prewarm = false
		_set_rig_prewarm_only(_bg_rig, false)
		_bg_unconfirmed_submitted = 0
		_bg_unconfirmed_keys.clear()

	if rendered:
		if step_was_async:
			if not _bg_cap_lost:
				_bg_unconfirmed_submitted += 1
				if spec != null:
					for k: String in _proxy_spec_warmed_keys(spec, step_ctx_sig):
						_bg_unconfirmed_keys.append(k)
				if get_pending_shader_compilations() <= 0:
					if _is_async_prewarm_supported_for_backend(_bg_rd_backend):
						_last_summary.deferred_completed += _bg_unconfirmed_submitted
						_bg_unconfirmed_submitted = 0
						_promote_bg_unconfirmed_keys()
					else:
						_bg_cap_lost = true
						_bg_async_prewarm = false
						_set_rig_prewarm_only(_bg_rig, false)
						_bg_unconfirmed_submitted = 0
						_bg_unconfirmed_keys.clear()
		else:
			_last_summary.deferred_completed += 1
			if spec != null:
				_mark_proxy_spec_warmed(spec, step_ctx_sig)
		_report_stall_if_needed(attempt_gen, _last_summary, &"background_batch", compile_ms, _bg_stall_warning_ms)
		if not _is_current(attempt_gen) or not _bg_active or _bg_generation != attempt_gen:
			return
	_bg_step_in_flight = false
	_bg_cooldown = _bg_cold_cooldown_s if compile_ms >= _bg_cold_ms else _bg_interval_s
	if _bg_queue.is_empty():
		var pending_end := get_pending_shader_compilations()
		if (step_was_async or _bg_async_prewarm or _bg_unconfirmed_submitted > 0) and pending_end > 0:
			if not _is_async_prewarm_supported_for_backend(_bg_rd_backend):
				_bg_cap_lost = true
			_bg_draining = true
			_bg_drain_started_us = Time.get_ticks_usec()
		else:
			var bg_end_cap_ok := not _bg_cap_lost and _is_async_prewarm_supported_for_backend(_bg_rd_backend)
			if pending_end <= 0 and _bg_unconfirmed_submitted > 0 and bg_end_cap_ok:
				_last_summary.deferred_completed += _bg_unconfirmed_submitted
				_promote_bg_unconfirmed_keys()
			else:
				if _bg_async_prewarm or _bg_cap_lost:
					_bg_async_prewarm = false
					_set_rig_prewarm_only(_bg_rig, false)
				_bg_unconfirmed_keys.clear()
			_bg_unconfirmed_submitted = 0
			_finish_background()


func _finish_background() -> void:
	_stop_background()
	background_completed.emit(_last_summary.copy())
