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
   the host viewport (`Viewport.disable_3d`) while Must-Warm runs so active 3D cameras
   do not compile unthrottled cold materials on the opening UI frame while keeping all
   scene geometry visible to plan discovery. Empty 2D/0-material scenes and headless
   runs skip the yield with zero extra delay.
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
   and bounds batch cost while the session connects so ENet `poll()` never starves,
   and falls back to strict serial ordering (`Must-Warm` before `start_session`) on
   GLES3/WebGL2 to avoid 30-second Visit lease 409 conflicts.

## Smallest client caller

Add `GameWaveShaderWarmup` in your client entry scene (for example `client/session_root.gd`)
and pass your 3D world root, opening camera and `GameSession.start` callback:

```gdscript
# Client branch only.
var warmup := GameWaveShaderWarmup.new()
add_child(warmup)
warmup.progress_changed.connect(_on_warmup_progress)
warmup.session_start_triggered.connect(_on_session_started)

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
# Blocking Must-Warm is done; dismiss your entry curtain once the session is ready.
# Out-of-frustum Deferred variants continue trickling in the background.
```

For single-player (`client_only`) scenes or callers that manage `GameSession.start()`
separately, call `await warmup.run(options)` without setting `start_session` or
`prefetch`. Existing `GameSession.start()` callers require no changes.

## Coordination lifecycle and signals

| Backend | Order executed by `coordinate_entry(options)` |
| --- | --- |
| RenderingDevice (`vulkan`, `metal`, `d3d12`) | Start `prefetch` -> build/load plan -> yield 1 rendered frame (`yield_first_frame = true`) -> run Batch 1 (`4` proxies on ARM Mali cold start, `24` on non-Mali RD) -> call `start_session` -> run remaining Must-Warm batches (auto-accelerating Mali to `24` on `< 25 ms` warm hits and backing off on slow cold batches) with at least `MIN_CONCURRENT_YIELD_FRAMES` (`2`) `process_frame` yields and `concurrent_batch_budget_ms` throttling -> hand Deferred to background |
| Compatibility (GLES3 / WebGL2) | Start `prefetch` -> build/load plan -> yield 1 rendered frame (`yield_first_frame = true`) -> complete all Must-Warm batches (2/frame cold, auto-accelerated on `< 25 ms` warm hits) -> call `start_session` -> hand Deferred to background |
| Headless | Skip GPU warmup (`skipped_headless = true`) -> run `prefetch` -> call `start_session` |

Connect these signals before calling `run()` or `coordinate_entry()`:

- `progress_changed(completed_proxies, total_proxies)`: drives loading UI during Must-Warm.
- `session_start_triggered(session)`: fires immediately after `start_session` returns (for example, to connect `session.on_ready` and `session.on_failed`).
- `must_warm_completed(summary)`: fires when blocking entry warmup finishes.
- `background_completed(summary)`: fires when all out-of-frustum Deferred proxies finish background warmup.
- `completed(summary)`: fires when `run()` or `coordinate_entry()` settles (including cancellation).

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
