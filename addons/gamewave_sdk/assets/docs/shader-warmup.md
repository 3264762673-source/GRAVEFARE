# Warm up 3D shaders and coordinate session entry

`GameWaveShaderWarmup` is an optional client-side Node in `addons/gamewave_sdk/assets/`.
The `godot-session` template's `client/session_root.gd` wires it lazily on the client
branch whenever 3D geometry is present; it is not an Autoload and adds zero startup
overhead for 2D scenes, unused callers, or dedicated servers. Server builds and
headless runs treat it as a safe no-op. Keep using the SDK's `GameWaveShaderWarmup`
instead of copying a private `shader_warmup.gd` into a game so `gamewave sdk upgrade`
delivers warmup orchestration improvements uniformly.

It replaces custom per-game warmup scripts with five built-in behaviors:

1. **First-frame UI presentation yield:** when `must_warm` is non-empty, `yield_first_frame`
   (enabled by default) yields one rendered frame before compiling Batch 1 so the
   opening UI or loading curtain presents immediately and avoids host visible-frame
   timeouts. Draw-callback waits for both the first-frame yield (bounded by
   `first_frame_yield_timeout_seconds`, default `2.0`, capped by `entry_failsafe_seconds`)
   and blocking entry batches (bounded by remaining `entry_failsafe_seconds`) exit
   immediately on `cancel()` so a paused render loop never stalls entry; on timeout,
   remaining Must-Warm items hand off to background warmup and entry continues. In
   `godot-session`, `client/session_root.gd` also temporarily disables 3D rendering on
   the host viewport (`Viewport.disable_3d`), blocks gameplay input, and reports
   `GameWave.set_play_state(GameWave.PlayState.WAITING)` while Must-Warm runs,
   restoring `GameWave.PlayState.PLAYING` on completion, leave, failure or tree exit.
   This keeps active 3D cameras from compiling unthrottled cold materials on the
   opening UI frame, leaves all scene geometry visible to plan discovery, and holds
   back `first_playable_frame` until the loading curtain lifts and 3D gameplay is
   actually revealed. Empty 2D/0-material scenes and headless runs skip the yield
   with zero extra delay.
2. **Backend- and GPU-aware adaptive batching:** detects RenderingDevice (`vulkan`,
   `metal`, `d3d12`), Compatibility (`gl_compatibility` / GLES3 / WebGL2) and `headless`.
   Non-Mali RenderingDevice GPUs batch 24 proxies per frame (configurable via
   `rd_batch_size`) and skip GLES3-only `omni=1` and 26-field `BaseMaterial3D` variants.
   On RenderingDevice ARM Mali / Immortalis GPUs (detected via `is_rd_mali_gpu()`),
   whose driver serializes pipeline compilation behind a global mutex, cold compilation
   starts at `rd_mali_cold_batch_size` (default `4` proxies per frame) to keep loading
   UI responsive and prevent multi-second frame stalls. Compatibility (GLES3 / WebGL2)
   starts at `2` proxies per frame (`gles3_batch_size`) to prevent synchronous
   `glLinkProgram` freezes and ANRs. On both GLES3 and ARM Mali RenderingDevice, once
   a batch completes in under `warm_hit_threshold_ms` (`25 ms`, driver cache hit),
   batch size automatically accelerates to `warm_batch_size` (default `24`) and steps
   back down if a later cold batch exceeds `warm_slow_backoff_ms` (`40 ms`).
3. **First-frame camera frustum filtering:** scans `scene_root` (or `scene_roots`)
   against one or more spawn `cameras`, warming only in-frustum geometry during the
   blocking entry phase (`Must-Warm`) and handing out-of-frustum geometry (`Deferred`)
   to low-budget background warmup. Optional `extra_materials`, `extra_shaders` and
   `extra_scenes` cover dynamic effects not visible on frame one.
4. **Version and tier plan caching:** stores the deduplicated scene plan as JSON
   under `user://gamewave_shader_warmup/` keyed by release/version fingerprint,
   rendering backend and shadow/lighting/MSAA/quality tier, skipping scene tree walks
   and `ResourceLoader.get_dependencies()` on warm restarts. Restricted `user://`
   sandboxes degrade gracefully without failing warmup.
5. **Anti-409 entry coordination:** `coordinate_entry(options)` overlaps stateless
   read-only `prefetch` work with warmup, waits for the first heavy uber-shader
   batch on RenderingDevice before calling `start_session`, yields `process_frame`s
   and bounds batch cost while the session connects so ENet `poll()` never starves.
   On Compatibility (GLES3 / WebGL2), when the runtime supports non-blocking
   shader prewarm (`GameWaveShaderWarmup.is_gles3_async_prewarm_supported()`),
   `coordinate_entry(options)` enables prewarm-only submission on the offscreen
   warmup viewport, starts `start_session` immediately after Batch 1, and lets
   remaining batches and background compilations drain in parallel with network
   connect (`gles3_async_prewarm`); on older runtimes without async prewarm
   support it preserves strict serial ordering (`Must-Warm` before `start_session`,
   `gles3_serial`) to avoid 30-second Visit lease 409 conflicts.

## Optional Host compilation on the client

Use the existing GameWave host bridge from your loading scene. The launcher
must enable the feature for this launch and install the requested plan.
The default is off. Games cannot enable the renderer or submit shader code.

```gdscript
var sdk: GameWaveHostBridge
var warmup: ShaderWarmupTask

func _ready() -> void:
    sdk = await GameWave.host_bridge()
    sdk.shaders_ready.connect(_on_shaders_ready)
    warmup = sdk.prepare_shaders("scene")
    var result := await warmup.wait_result()
    if result.status != "READY":
        print("Continuing normal startup ", result.error)

func _on_shaders_ready(plan_id: String, snapshot: Dictionary) -> void:
    if plan_id == "scene":
        print("Scene draws completed ", snapshot.drawn)

func _exit_tree() -> void:
    if is_instance_valid(sdk) and sdk.shaders_ready.is_connected(_on_shaders_ready):
        sdk.shaders_ready.disconnect(_on_shaders_ready)
    if warmup != null:
        warmup.cancel()
```

Start ordinary scene loading independently and keep rendering. A plan may
require a draw from that very scene. Use the task result for completion,
including immediate replies. A successful launch plan emits
`shaders_ready(plan_id, snapshot)` once per run. Late callers can read
`sdk.is_shaders_ready("scene")` or join the same run for a detached result.
The signal describes the plan at emission. Its triggering task stays pending
while synchronous signal handlers run. Cancelling it during a handler ends
only that subscription. Before delivering READY the SDK rechecks the launch
and live run. A retired launch returns UNAVAILABLE and a revoked run returns
FAILED. A completed result remains historical. Query current readiness again
after a device or launch change.

The default plan is `entry`. A partial `scene` plan covers its listed 3D
variants only. Neither success grants Play or replaces normal session checks.
The snapshot contains the run ID, required and compiled counts, draw_required
and drawn counts, and per-stage reports. UNAVAILABLE covers old hosts, missing
plans and disabled support. FAILED includes timeout or device loss. CANCELLED
ends this subscription. These outcomes do not fire a success signal. Keep the
normal warmup and fallback below in all cases.

## Smallest client caller

Add `GameWaveShaderWarmup` in your client entry scene (for example `client/session_root.gd`)
and pass your 3D world root, opening camera and `GameSession.start` callback:

```gdscript
# Client branch only.
GameWave.set_play_state(GameWave.PlayState.WAITING)
var warmup := GameWaveShaderWarmup.new()
add_child(warmup)
warmup.progress_changed.connect(_on_warmup_progress)
warmup.session_start_triggered.connect(_on_session_started)
warmup.stall_detected.connect(_on_warmup_stall)

var options := GameWaveShaderWarmup.Options.new()
options.scene_root = $World
options.cameras = [$World/OverviewCamera]
options.extra_materials = [hit_flash_material]
options.extra_shaders = [trail_shader]
options.extra_scenes = [burst_fx_scene]
options.quality_tier = current_graphics_tier
options.prefetch = _prime_client_metadata
options.start_session = func() -> GameSession:
    return GameSession.start(self, {"player_scene": player_scene})

var result := await warmup.coordinate_entry(options)
# Blocking Must-Warm is done; dismiss your entry curtain and restore PLAYING once revealed
# (also restore PLAYING on cancel, leave or error so playtime never stays in WAITING).
GameWave.set_play_state(GameWave.PlayState.PLAYING)
# Out-of-frustum Deferred variants continue trickling in the background.
```

For single-player (`client_only`) scenes or callers that manage `GameSession.start()`
separately, call `await warmup.run(options)` without setting `start_session` or
`prefetch`. Existing `GameSession.start()` callers require no changes.

## Coordination lifecycle and signals

| Backend | Order executed by `coordinate_entry(options)` |
| --- | --- |
| RenderingDevice (`vulkan`, `metal`, `d3d12`) | Start `prefetch` -> build/load plan -> yield 1 rendered frame (`yield_first_frame = true`) -> run Batch 1 (`4` proxies on ARM Mali cold start, `24` on non-Mali RD) -> call `start_session` -> run remaining Must-Warm batches (auto-accelerating Mali to `24` on `< 25 ms` warm hits and backing off on slow cold batches) with at least `MIN_CONCURRENT_YIELD_FRAMES` (`2`) `process_frame` yields and `concurrent_batch_budget_ms` throttling -> hand Deferred to background |
| Compatibility (GLES3 / WebGL2) with async prewarm | Start `prefetch` -> build/load plan -> yield 1 rendered frame (`yield_first_frame = true`) -> mark offscreen warmup viewport prewarm-only -> submit Batch 1 (up to `gles3_async_batch_size`, default `8`, non-blocking) -> re-verify async capability and call `start_session` (`gles3_async_prewarm`; falls back to serial if worker startup fails) -> submit remaining Must-Warm batches (throttled by `gles3_async_max_pending`) and drain pending shader compilations in parallel with network connect -> hand Deferred to background and wait for background compilations to drain before emitting `background_completed` |
| Compatibility (GLES3 / WebGL2) legacy serial | Start `prefetch` -> build/load plan -> yield 1 rendered frame (`yield_first_frame = true`) -> complete all Must-Warm batches (2/frame cold, auto-accelerated on `< 25 ms` warm hits) -> call `start_session` (`gles3_serial`) -> hand Deferred to background |
| Headless | Skip GPU warmup (`skipped_headless = true`) -> run `prefetch` -> call `start_session` |

Connect these signals before calling `run()` or `coordinate_entry()`:

- `progress_changed(completed_proxies, total_proxies)`: drives loading UI during Must-Warm.
- `session_start_triggered(session)`: fires immediately after `start_session` returns (for example, to connect `session.on_ready` and `session.on_failed`).
- `must_warm_completed(summary)`: fires when blocking entry warmup finishes.
- `background_completed(summary)`: fires when all out-of-frustum Deferred proxies finish background warmup.
- `completed(summary)`: fires when `run()` or `coordinate_entry()` settles (including cancellation).
- `stall_detected(stage, elapsed_ms, threshold_ms)`: fires and logs a warning whenever a single warmup stage or yielded entry frame gap (`plan_build`, `first_frame_yield`, `entry_batch`, `start_session`, `entry_frame_gap`, or `background_batch`) meets or exceeds `options.stall_warning_ms` (default `1000.0` ms; set to `0.0` or less to disable). Totals are recorded on `summary.stall_warning_count` and `summary.max_stall_ms`.

## Plan caching and invalidation

Plan caching is enabled by default (`enable_plan_cache = true`) whenever a non-empty
version fingerprint is available from `options.version_key`, the host launch context
(`release_id`), `platform_sdk/release_id`, or `application/config/version`. Unversioned
local editor runs skip disk caching automatically so scene edits are never masked by
stale plans.

Set `options.quality_tier` when your game toggles shadow/graphics tiers at runtime,
and set `options.cache_key` when one release has multiple distinct maps or entry
cameras. In automatic lighting mode (`shadows_enabled = -1` / `include_omni_on_gles3 = -1`),
the cached plan records tracked scene lights and root topology so stable warm starts
perform zero full-tree scans while newly added or toggled lights automatically
invalidate and rebuild the plan. Call `GameWaveShaderWarmup.clear_plan_cache()` to
remove cached JSON files. Cached files store only validated material metadata and
`res://` shader paths; inline runtime-created shaders and pathless `PackedScene`
entries are always merged live on every run.

## Cancellation and cleanup

Calling `cancel()`, freeing the node, or removing it from the SceneTree stops entry
and background warmup immediately, frees temporary warmup `SubViewport` nodes, and
advances the internal generation so late awaits never invoke `start_session`.
Calling `run()` or `coordinate_entry()` again cancels any previous in-flight run first.

If `entry_failsafe_seconds` (default `45.0`) elapses during entry warmup, remaining
Must-Warm items move to the front of the background Deferred queue and `summary.timed_out`
is set to `true` so startup never deadlocks.

## Verify locally

Headless tests verify frustum classification, backend selection, warm-start batch
acceleration, `user://` plan caching, cancellation fencing and anti-409 ordering,
while real GPU compilation timing must be measured on target Vulkan and GLES3
devices. Keep shader warmup strictly on the client branch so dedicated servers
never load client presentation scenes.
