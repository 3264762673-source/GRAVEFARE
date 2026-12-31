# Warm up 3D shaders and coordinate session entry

`GameWaveShaderWarmup` is an optional client-side Node in `addons/gamewave_sdk/assets/`.
The `godot-session` template's `client/session_root.gd` wires it lazily on the client
branch whenever 3D geometry is present; it is not an Autoload and adds zero startup
overhead for 2D scenes, unused callers, or dedicated servers. Server builds and
headless runs treat it as a safe no-op. Keep using the SDK's `GameWaveShaderWarmup`
instead of copying a private `shader_warmup.gd` into a game so `gamewave sdk upgrade`
delivers warmup orchestration improvements uniformly.

## Choosing an entry point

- **New integrations (recommended):** use [`prepare_shaders(PrepareRequest)`](#declarative-warmup-api-prepare_shaders)
  and subscribe to `shaders_ready(scope, result)` (or `GameWaveShaderWarmup.PrepareTask` `completed` / `wait()`).
  All new capabilities—zero-instantiation `PackedScene` inspection, `Environment` and 2D
  `canvas_item` coverage, HostCore `plan_id` coordination with automatic SDK fallback,
  live-gameplay `BACKGROUND` pacing (`pause_when`, frame-sliced extraction, Color/Depth pass
  splitting), and context-aware `is_shaders_ready()`—target `prepare_shaders()`.
- **Legacy whole-scene entry APIs (`run()` / `coordinate_entry()`):** retained for 100%
  backward compatibility with existing games and maintained in compatibility-only mode (no
  new features will be added). Use them only when you specifically rely on mounted-scene
  camera-frustum `Must-Warm` vs. `Deferred` auto-splitting with `user://` plan caching, or
  `coordinate_entry()`'s anti-409 `start_session` orchestration.

## Legacy whole-scene entry (`run` / `coordinate_entry`)

`run(options)` and `coordinate_entry(options)` replace custom per-game entry scripts with five built-in behaviors:

1. **First-frame UI presentation yield:** when `must_warm` is non-empty, `yield_first_frame`
   (enabled by default) yields one rendered frame before compiling Batch 1 so the
   opening UI or loading curtain presents immediately and avoids host visible-frame
   timeouts. Draw-callback waits for both the first-frame yield (bounded by
   `first_frame_yield_timeout_seconds`, default `2.0`, capped by `entry_failsafe_seconds`)
   and blocking entry batches (bounded by remaining `entry_failsafe_seconds`) exit
   immediately on `cancel()` so a paused render loop never stalls entry; on timeout,
   remaining Must-Warm items hand off to background warmup and entry continues. In
   `godot-session`, `client/session_root.gd` also temporarily disables 3D rendering on
   the host viewport (`Viewport.disable_3d`) and blocks gameplay input during Must-Warm.
   This keeps active 3D cameras from compiling unthrottled cold materials on the
   opening UI frame and leaves all scene geometry visible to plan discovery.
   Empty 2D/0-material scenes and headless runs skip the yield with zero extra delay.
2. **Backend- and GPU-aware adaptive batching:** detects RenderingDevice (`vulkan`,
   `metal`, `d3d12`), Compatibility (`gl_compatibility` / GLES3 / WebGL2) and `headless`.
   Non-Mali, non-Metal RenderingDevice GPUs batch 24 proxies per frame (configurable via
   `rd_batch_size`) and skip GLES3-only `omni=1` and 26-field `BaseMaterial3D` variants.
   On RenderingDevice ARM Mali / Immortalis GPUs (detected via `is_rd_mali_gpu()`),
   whose driver serializes pipeline compilation behind a global mutex, cold compilation
   starts at `rd_mali_cold_batch_size` (default `4` proxies per frame) to keep loading
   UI responsive and prevent multi-second frame stalls. On RenderingDevice Metal
   backends (detected via `GameWaveShaderWarmup.is_rd_metal_driver()`), where lazy library compilation and
   uncached cold PSO creation can stall large initial batches, synchronous cold compilation starts
   at `rd_metal_cold_batch_size` (default `6` proxies per frame) and sets
   `summary.rd_metal_adaptive = true`. When a RenderingDevice runtime (such as Forward Mobile on Metal
   or Vulkan) exposes non-blocking async shader prewarm (`GameWaveShaderWarmup.is_rd_async_prewarm_supported()`),
   both `prepare_shaders()` and `run()` / `coordinate_entry()` automatically enable prewarm-only
   submission (`rd_async_batch_size`, default `24` on desktop / `12` on mobile via
   `GameWaveShaderWarmup.default_rd_async_batch_size()`, throttled by `rd_async_max_pending`,
   default `64` on desktop / `32` on mobile via `GameWaveShaderWarmup.default_rd_async_max_pending()`,
   setting `summary.rd_async_prewarm = true`) with two-phase drain confirmation and transparent fallback
   on older engines. Compatibility (GLES3 / WebGL2)
   starts at `2` proxies per frame (`gles3_batch_size`) to prevent synchronous
   `glLinkProgram` freezes and ANRs; when non-blocking async GLES3 prewarm is
   supported, submission defaults to `gles3_async_batch_size` (`16` on desktop /
   `8` on mobile and Web via `GameWaveShaderWarmup.default_gles3_async_batch_size()`),
   throttled by `gles3_async_max_pending` (`32` on desktop / `16` on mobile and Web
   via `GameWaveShaderWarmup.default_gles3_async_max_pending()`). On GLES3, ARM Mali RD, and Metal RD, once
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

## First playable frame

In the client root's `_enter_tree()`, call
`GameWave.set_play_state(GameWave.PlayState.WAITING)` before the first draw or
any `await`, even without warmup. Platform retains a cold-launch state set
before `Platform._ready()` creates its observer; repeating it at the start of
`_ready()` remains safe for older SDK versions. The opening UI can now draw
without counting as [`first_playable_frame`](../../docs/playtime.md#first-playable-frame).

In `godot-session`, keep the existing owner in `client/session_root.gd`.
Restoring the viewport clears only the warmup block. The session can become
ready before or after Must-Warm finishes. Include your curtain or required
save restore in `gameplay_input_blocked()`. Only call
`GameWave.set_play_state(GameWave.PlayState.PLAYING)` once the current
session and local player are ready, gameplay is visible and input is enabled.
A [Player3D](../../docs/character.md#loading-and-scene-changes) can still be
waiting for server activation after both warmup and session READY.

On cancellation or failure restore the viewport and **keep `WAITING`** during
the error screen, retry prompt and retry. Ignore stale warmup completions.
For voluntary departure, start `session.leave()` before setting `WAITING` so
an active interval ends as `stopped`. Restore the default `PLAYING` during
scene exit cleanup.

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

In the template, customize `_configure_shader_warmup()` instead of starting a
second coordinator. For a custom client, the following shows the warmup
portion of a join attempt. Supply your world root, camera, effects, graphics
tier and callbacks. The entry root has already set `WAITING` in `_enter_tree()`.

```gdscript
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
if result.cancelled or result.session_result == null:
    return # Keep WAITING. The entry owner handles cleanup and retry.
# Only the warmup block is clear. The session may still be connecting.
```

For single-player (`client_only`) scenes or callers that manage `GameSession.start()`
separately, call `await warmup.run(options)` without setting `start_session` or
`prefetch`. Apply the same [single-player input checks](../../docs/client-only.md#first-playable-frame)
after warmup.

## Coordination lifecycle and signals

| Backend | Order executed by `coordinate_entry(options)` |
| --- | --- |
| RenderingDevice (`vulkan`, `metal`, `d3d12`) | Start `prefetch` -> build/load plan -> yield 1 rendered frame (`yield_first_frame = true`) -> run Batch 1 (`24` on desktop / `12` on mobile non-blocking prewarm-only proxies when `GameWaveShaderWarmup.is_rd_async_prewarm_supported()`, or synchronous `4` on ARM Mali cold start, `6` on Metal cold start, `24` on other RD backends) -> call `start_session` (`rd_after_first_batch`) -> run remaining Must-Warm batches (draining pending async compilations when `rd_async_prewarm = true`, or auto-accelerating Mali/Metal to `24` on `< 25 ms` warm hits with `MIN_CONCURRENT_YIELD_FRAMES` yields and `concurrent_batch_budget_ms` throttling in sync mode) -> hand Deferred to background |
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

## Declarative warmup API (`prepare_shaders`)

`prepare_shaders(PrepareRequest)` is the **recommended unified entry point** for all new
shader warmup integrations—covering opening loading screens, room/map streaming, and
dynamic skill/VFX prewarming—while `run()` and `coordinate_entry()` remain legacy
compatibility APIs for existing whole-scene frustum-split callers.

Callers declare only **what** to warm and **how fast** to pace it (`GameWaveShaderWarmup.PrepareMode.FOREGROUND`
for loading screens, `GameWaveShaderWarmup.PrepareMode.BACKGROUND` for live gameplay). The SDK handles all
low-level rendering details internally:

- **Automatic HostCore coordination:** when `GameWaveShaderWarmup.PrepareRequest.plan_id` is set and the active
  host exposes `prepare_shaders`, the SDK checks live readiness and probes the host plan
  first (`GameWaveShaderWarmup.PrepareResult.used_host_plan` set to `true` when live-ready at completion). When SDK
  fallback content (`scenes`, `nodes`, `materials`, `shaders`, or `environment`) is also
  supplied in `GameWaveShaderWarmup.PrepareMode.FOREGROUND`, the host wait is bounded so a host plan that depends
  on the target scene drawing never blocks fallback warmup. On older hosts, unmanaged runs,
  Web, or when the host reports `UNAVAILABLE` / `FAILED` / revoked readiness, the SDK
  transparently falls back to warming the declared content (requests with only `plan_id`
  and no fallback content return `ok = false` without marking ready). Note that a live
  `READY` host plan short-circuits the same request's fallback list; if using a partial host
  plan such as `"scene"`, warm extra dynamic materials/shaders outside that plan in a
  separate request without `plan_id`.
- **Static scene inspection:** `GameWaveShaderWarmup.PrepareRequest.scenes` is inspected via `PackedScene.get_state()`
  and `ResourceLoader.get_dependencies()` without instantiating nodes or executing any
  scene scripts, covering meshes (`material_override`, surfaces, `material_overlay` with
  shadow casting forced off, `next_pass` chains, and RD vertex attribute layouts),
  `MultiMeshInstance3D`, skinned meshes, `CPUParticles3D`, `GPUParticles3D`, `Label3D`,
  `SpriteBase3D`, 2D `CanvasItem` `ShaderMaterial`s, and GLES3 local-light variants.
- **Isolated offscreen rendering & backend safeguards:** all compilation runs inside a
  lightweight offscreen `SubViewport` (`positional_shadow_atlas_size = 0`, reusing the
  caller's `Environment` reference without `duplicate(true)` and aligning pipeline-affecting
  viewport settings—`msaa_3d`, `msaa_2d`, `use_hdr_2d`, `screen_space_aa`, `scaling_3d_mode`,
  `scaling_3d_scale`, and `use_debanding`—with the host viewport so RD backends do not trigger
  global pipeline rescans). When viewport `scaling_3d_scale`
  differs from `1.0`, the offscreen canvas automatically normalizes its size (`>= 8x8`)
  and scale (`0.5` / `1.5`) so GLES3 preserves `scaling_3d_mode` and matches the host
  tonemapping variant. On GLES3 and RenderingDevice (Forward Mobile) runtimes supporting async prewarm
  (`GameWaveShaderWarmup.is_shader_async_prewarm_supported()`), eligible 3D batches (including
  `skinned` meshes on RenderingDevice) run non-blocking with backpressure and two-phase drain
  confirmation, and synchronous `include_environment` warming is automatically deferred until
  after async batches submit and drain so a full `prewarm_only = false` render never flushes
  the engine's global dirty pipeline list ahead of async prewarm. Items outside `prewarm_only`
  coverage (`canvas_2d`, `gpu_particles`, environment sky/glow/fog/tonemap passes, and
  `skinned` / `blend_shape` items on GLES3) drain pending async compilations first and execute
  synchronous frames. On Metal and ARM Mali RD synchronous fallback, batch sizing ramps up
  gradually (`2` consecutive `< 25 ms` hits per doubling step such as `6 -> 12 -> 24` or
  `4 -> 8 -> 16 -> 24`), backs off immediately on `>= 40 ms` batches, and caps heavy sync
  tail items (`skinned`, `gpu_particles`, `blend_shape`) at `4` proxies/frame (GLES3 sync
  uses `2` proxies/frame).
- **Background frame pacing & pass splitting:** in `GameWaveShaderWarmup.PrepareMode.BACKGROUND`, warmup yields
  whenever `GameWaveShaderWarmup.PrepareRequest.pause_when` returns `true` or frame deltas spike, applies cold-compile
  cooldown backoff, and automatically splits shadow-casting Color and Depth compilation across
  separate frames on synchronous GLES3/WebGL2 backends.
- **Event-driven readiness, anti-409 session start & pinning:** connect to the node-level
  `shaders_ready(scope, result)` signal (for decoupled listeners across UI/room controllers),
  `GameWaveShaderWarmup.PrepareTask` `session_start_ready` (emitted once at the confirmed
  anti-409 safe point to start `GameSession.start`: immediately after Batch 1 on healthy
  async prewarm or fast RD batches, deferred until cold compilation converges or settles
  when synchronous-fallback RD Batch 1 stalls for `>= 300 ms` with extra inter-batch
  `process_frame` yields, and after serial completion on synchronous GLES3), or
  `GameWaveShaderWarmup.PrepareTask` `completed(result)` instead of polling. When game code
  needs to check whether warmup runs non-blockingly, always query
  `GameWaveShaderWarmup.is_shader_async_prewarm_supported()` rather than assuming
  `is_rd_backend()` implies non-blocking compilation. `is_shaders_ready(scope_or_plan)`
  provides instant checks for late subscribers and tracks live HostCore readiness plus the
  active rendering context (`Environment`, `msaa_3d`, `msaa_2d`, `use_hdr_2d`,
  `screen_space_aa`, `scaling_3d_mode`, resolution scaling state, `use_debanding`, and live
  directional shadows), automatically invalidating when graphics tiers change and reusing
  prior tiers on return. Compiled shaders and texture-free material templates are pinned in
  memory with `get_rid()` so programs survive scene transitions; call
  `GameWaveShaderWarmup.clear_pinned()` when resetting or switching games inside a single
  host process.

### Foreground loading or room transition

```gdscript
var warmup := GameWaveShaderWarmup.new()
add_child(warmup)

var req := GameWaveShaderWarmup.PrepareRequest.new()
req.plan_id = "entry" # Uses HostCore plan when enabled; falls back to SDK below otherwise.
req.scenes = [preload("res://scenes/main_world.tscn")]
req.environment = room_environment
req.mode = GameWaveShaderWarmup.PrepareMode.FOREGROUND

var task := warmup.prepare_shaders(req)
task.progress_changed.connect(_on_warmup_progress)
var result := await task.wait()
# result.ok, result.used_host_plan, result.used_async_prewarm, result.warmed_items
```

### Background warmup during live gameplay

```gdscript
# Connect once on decoupled UI or room controllers instead of polling:
warmup.shaders_ready.connect(func(scope: String, _res: GameWaveShaderWarmup.PrepareResult) -> void:
    if scope == "next_room":
        _unlock_next_room_portal()
)

var req := GameWaveShaderWarmup.PrepareRequest.new()
req.scope = "next_room"
req.scenes = [preload("res://scenes/next_room.tscn")]
req.environment = next_room_environment
req.mode = GameWaveShaderWarmup.PrepareMode.BACKGROUND
req.pause_when = func() -> bool: return _is_in_combat or _is_camera_moving

var bg_task := warmup.prepare_shaders(req)
# Or await bg_task.wait() / connect bg_task.completed directly when holding the task handle.
# Late subscribers can call warmup.is_shaders_ready("next_room") for an instant check.
```

### Timing breakdown and telemetry

Every `prepare_shaders()` call settles with stage timings on
`GameWaveShaderWarmup.PrepareResult` (`driver`, `elapsed_ms`, `scan_ms`,
`compile_ms`, `drain_ms`, `max_batch_ms`, `batches`, and `stall_count`) and
automatically emits:

- **Stage semantics**: `driver` records the active rendering driver name
  (for example `vulkan`, `metal`, `d3d12`, `opengl3_es`, or `headless`).
  `batches` counts confirmed completed warmup batches (an in-flight batch
  interrupted by timeout or cancellation is not counted as completed, while its
  elapsed wall time is included in `compile_ms`). `stall_count` counts warmup
  batches whose duration reached `DEFAULT_STALL_WARNING_MS` (`1000.0 ms`).
  Cancelling an active task preserves already-completed batches, `stall_count`,
  and elapsed stage timings.
- **Local structured log**: one `GAMEWAVE_SHADER_WARMUP ` JSON record under the
  `assets` log component (`INFO` on completion, `WARN` on timeout, `DEBUG` on
  cancellation) across all public exit paths, including invalid requests and
  early cancellations.
- **Online client telemetry**: when `Platform` is active on a client, completed
  summaries are buffered (bounded to 8 pending entries) and attached to the next
  admitted `gamewave.monitoring_snapshot` payload under `shader_warmup`. Only
  records actually admitted into the telemetry queue are committed from the
  buffer; filtered, rejected, or budget-trimmed records remain queued for later
  snapshots. Timed-out requests (`result.timed_out == true`) also report a
  `WARN` `gamewave.client_error` diagnostic (`origin: "sdk"`,
  `kind: "shader_warmup"`, `component: "assets"`). No game-side wiring or extra
  collector allowlist entry is required.

## Verify locally

Headless tests verify frustum classification, backend selection, warm-start batch
acceleration, `user://` plan caching, cancellation fencing and anti-409 ordering,
while real GPU compilation timing must be measured on target Vulkan and GLES3
devices. Keep shader warmup strictly on the client branch so dedicated servers
never load client presentation scenes.
