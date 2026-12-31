# Prepare content without blocking other loaders

The assets module is included in `gamewave_sdk`. Instantiate its loading queue
and readiness tracker only when your game needs them; neither is an Autoload.
Small ready-made scenes can keep their existing startup flow.

## Share a preparation queue

Create one `GameWaveLoadQueue` Node for the scene's loading producers. Call
`enqueue(owner, priority, callback)` with a callback accepting
`GameWaveLoadQueue.TaskContext`. Lower priorities run first; one continuation per
owner may wait in the queue. Road, scenery and other producers use the same queue.

The defaults allow 8 ms while `loading` is true and 3 ms after it becomes false.
The budget is cooperative: split large inputs and check `exhausted()` between
small units. A single resource read, scene instantiation or collision submission
cannot be interrupted. Use `observe_step(elapsed_usec)` for indivisible steps;
`longest_step_usec` and `over_budget_steps` expose observed overruns. When any
observed step meets or exceeds `stall_warning_usec` (default `1_000_000` us / 1000 ms;
set to `0` to disable), the queue logs a warning, increments `stall_warnings` and
emits `step_stalled(elapsed_ms, budget_ms, loading_phase)`.

After every await and before submitting nodes, check `context.is_current()`.
`invalidate(owner)` cancels its queued and active generation. Owner or queue exit
also cancels it, including exit/reentry. A destroyed async callback owner cannot
block other owners or retirement. Late completion cannot release another job's
slot. Cancellation does not force a suspended callback to finish or preempt
synchronous engine work.

## Retire scene nodes and evict cached nodes

Call `retire(node)` when removing its collision is safe. Keep the node in the
SceneTree until the queue frees it. The queue hides a Node3D immediately and
frees one leaf per job. The node owns these jobs, so detaching it cancels the
remaining work. A cached node that is already detached fails the owner check
and stays allocated.

For detached spares, keep a RefCounted cache owner alive and call
`enqueue(owner, priority, callback)` with that owner. In each callback, check
`context.is_current()`, remove one still-detached spare from the cache, call
`free()` on its root and release the slot's PackedScene reference. If more
spares need eviction, enqueue the next callback from the current one. Freeing
a root also frees its children in one synchronous step, so measure the cost.

## Run a visual loading example

In the Godot editor, open
`res://addons/gamewave_sdk/assets/docs/examples/loading/prepare_chunks.tscn`
and run the current scene. Its sibling script, `prepare_chunks.gd`, loads a small local scene once,
then prepares and attaches eight visual chunks through one shared queue. It
checks the frame budget between chunks and yields after each batch of four.
It finishes the visual gate after a draw in a windowed client. If the scene
cannot be loaded, the attempt fails with `CHUNK_LOAD_FAILED`. If instantiation
does not produce a Node3D, it frees the unexpected node and fails with
`CHUNK_INSTANCE_INVALID`, keeping the visual gate closed.

Look for `GAMEWAVE_STARTUP` records for `load`, `instantiate`, `attach` and
`draw_after_attach`. The first three are synchronous elapsed times.
`draw_after_attach` is elapsed time from the final attachment until the render
callback. Headless runs omit this measurement. `CHUNK_PREPARATION_COMPLETE`
reports the longest observed step and how many steps exceeded the queue budget.

Use small independent chunks from your own scene. Keep authority state and
collision readiness under the existing session and simulation rules. The
example supplies only the visual gate.

## Declare actual playable content

Create a `GameWaveStartup` Node and call `begin(required_gates)` for each attempt.
For example, a game may require `visuals`, `collision` and `admission`; an offline
game omits admission. Complete each gate with `set_gate(name, ready, attempt)`
using that attempt token. Only the actual spawn's collision readiness satisfies
the collision gate. Set admission after GameSession readiness and spawn placement;
do not make GameSession wait for content which itself needs its spawn assignment.

`is_playable()` becomes true only when all declared gates are ready. Closing any
gate disables readiness again. `fail(code, attempt)` keeps that attempt closed;
a retry starts a new `begin`. Old callbacks cannot open the new attempt.
GameSession's `on_ready` and `is_ready()` retain their existing meaning.

For a fatal initialization error, call `startup.fail("SCENE_INIT_FAILED", attempt)`
on the client. Pass a stable error identifier of up to 128 characters without
user data, paths or messages. Invalid identifiers appear as `STARTUP_FAILED`
in load telemetry. The local failure code is unchanged. Start a retry with
`begin` on the same node. On supported hosts, leaving after `started` and
before the first playable frame reports the unresolved error once. You can
begin during scene setup. Only failures after the start of the matching
launch count. A playable frame clears the failure. See [required downloads](resource-packs.md#failure-telemetry)
for content packs that block startup.

Use `record_stage(name, elapsed_ms, attempt)` for measured phases and `records()`
for at most 64 detached typed records. `log_enabled` enables structured
`GAMEWAVE_STARTUP` messages. While an attempt is active and not yet playable,
`GameWaveStartup` also watches main-thread frame gaps: if a single frame meets or
exceeds `stall_warning_ms` (default `1000.0` ms; set to `0.0` to disable), it logs
a warning naming the pending gates, increments `stall_warnings` (bounded by
`MAX_STALL_WARNINGS`), updates `max_frame_stall_ms`, and emits
`frame_stalled(elapsed_ms, threshold_ms, pending_gates)`. No HTTP reporting channel
is added. Browser navigation
timing includes engine download; SDK phases start after the engine. Parallel
phases must not be added together as elapsed startup time.

For deferred downloads, use the existing [resource-pack loader](resource-packs.md).
Its result already includes network, decode, file-write and mount phase timings.
For 3D shader compilation and anti-409 session entry coordination, use
[shader warmup](shader-warmup.md) (`GameWaveShaderWarmup`).
