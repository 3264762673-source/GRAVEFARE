# Bound client objects and presentation work

Use this guide when game-owned effects, chunks, UI or resources grow during play
or cause long frames. The SDK retains connection, state application and entity
identity ownership. Fixed scenes can keep ordinary scene ownership.

Measure the expensive path with [client diagnostics](console.md#performance-timing-scope)
and [lag diagnostics](lag-diagnostics.md). Callback gaps include frame pacing
and scheduling, not just work. Compare equivalent scenes and completed work.

## Assign ownership and admission limits

Give each dynamic object one owner, such as the current map's effects node or a
window's list controller. Route creation and retirement through that owner.
Define the following limits before adding a pool or another scheduler:

| Budget | What to count | When the budget is full |
| --- | --- | --- |
| Retained objects | Active, hidden, idle and retiring objects whose deletion has not finished | Reject optional new visuals, or retire an eligible visual according to an explicit policy |
| Creation and retirement work | Number and measured cost of indivisible operations, plus their total per frame | Split large scenes and spread deferrable work; a count limit alone is not a time guarantee |
| Pending work | Entries, owned payload bytes and oldest waiting age | Bound admission; coalesce replaceable visual updates or discard stale work |
| Cached resources | Owned decoded bytes, image dimensions, mesh data and retained references | Evict unused entries within an explicit budget, preserving assets still in use |

Set limits per type and review their combined cost: independently bounded
managers can still exhaust the client's budget. If needed, coordinate budgets
globally while object-specific owners decide what can be discarded.

Hiding a node does not free it or its resources. Removing it from the tree does
not destroy it. Calling `queue_free()` schedules deletion for the end of the
frame: keep that object's slot charged until the node is actually removed.
Otherwise a clear-and-create loop can temporarily retain many times the limit.
Also count objects kept by references outside the scene's normal ownership.

## Run the bounded local-effects example

Open [Demo.tscn](examples/client_work/Demo.tscn) in an imported project with the
SDK installed, then run the scene. It repeatedly requests twelve expanding
rings. The [manager scene](examples/client_work/Effects.tscn) owns its Effects
child container; its [script](examples/client_work/effects.gd) captures the
Inspector limits when it first becomes ready. The defaults retain at most 24
effect nodes and allow at most four instantiation attempts per process frame.
An effect lives for 0.75 seconds. These are illustrative limits for tiny rings,
not recommended budgets for a game's particles, meshes or characters.

For code-configured limits, set both properties before `add_child()` triggers
the first ready callback. For example (`host` owns this local scene):

```gdscript
var local_effects = preload("res://addons/gamewave_sdk/docs/examples/client_work/Effects.tscn").instantiate()
local_effects.max_effects = 12
local_effects.max_creates_per_frame = 2
host.add_child(local_effects)
```

Changing these exported values after the first ready callback does not change
the captured limits. Create a new manager when a different budget is needed.

Instance Effects.tscn once under the current scene, keep its child container
under the manager's ownership, and replace direct creation with this call
(`local_effects` is that scene node):

```gdscript
# Client presentation only. The position is in the manager's local coordinates.
# Before: every request instantiates and attaches another visual node.
# After: one owner makes the admission decision before instantiation.
var shown: bool = local_effects.try_emit(hit_position)
# A false result drops only this optional ring. Do not queue a retry or alter damage.
```

Admission returns false at capacity, after exhausting this frame's allowance,
outside the tree or after stop. There is no pending queue or idle pool;
`accepted_count` and `rejected_count` count decisions. Budget-refused requests
do not instantiate nodes. The caller still pays for producing those requests:
avoid scanning or constructing a large request list merely to have it rejected.

`clear()` hides and schedules all owned effects for deletion. It does not reset
the current frame's creation allowance or reclaim deferred-deletion slots.
Requests can succeed again after actual removal, within a later frame's budget.
`stop()` permanently closes admission and clears the effects. Tree exit also
stops the manager; returning that same node to the tree does not reactivate it.
On map replacement or re-entry, create a fresh manager and release the previous
scene. Its children are freed with it. The example retains no asynchronous work.

The [effect scene](examples/client_work/Effect.tscn) and
[effect script](examples/client_work/effect.gd) are presentation only. Changing
their visual appearance must preserve bounded lifetime and small per-instance
work. A failed or wrong-type instantiation is refused and its node is freed.
Measure aggregate retirement cost too: several effects expiring in one frame
still do work, even though their total count is bounded.

## Keep pools and caches bounded

Start with straightforward creation and destruction. Add pooling only after
repeatable spawn/despawn measurements show that reuse improves the relevant
long-frame distribution without an unacceptable retained-memory cost. A pool
keeps memory alive; it is an allocation strategy, not a memory-saving guarantee.

If a type benefits from reuse, set separate active and idle limits and a combined
retained limit. Overflow must have an explicit policy, such as dropping an
optional flash and freeing an excess idle node. Do not leave an unbounded free
list, history list or retry queue behind a bounded active count. Bound the total
retained resource bytes as well when object sizes differ.

Before returning a visual to a pool, disconnect its external subscriptions,
stop tweens and timers, remove it from physics participation as appropriate for
that visual, and reset animation, particles, transforms and instance-specific
materials. Tag asynchronous work with an owner/reuse generation. After every
await or external callback, require both a live owner and the same generation
before writing; `is_instance_valid()` alone does not distinguish two uses of
the same pooled node. Releasing a slot twice must not make it available twice.
Clear old target and account/entity references before reuse.

A node count does not bound a texture cache or process memory: two effect nodes
can retain differently sized images, meshes and audio. Use asset dimensions and
format-aware estimates together with available engine and process measurements.
Mark unavailable memory observations as unknown, rather than zero. Shared
resources should not be charged once per reference when estimating unique bytes;
per-instance copies must be included. Removing a reference need not immediately
return memory to the OS or GPU driver, so distinguish a stable high-water mark
from memory that grows on every identical scene cycle.

Use the existing [resource-pack cache](../assets/docs/resource-packs.md) for
downloaded packs and its reported runtime/persistent-cache scopes. Clearing that
cache does not unload mounted packs. Do not add a second cache or infer that
disk eviction has released scene, decoded-image or GPU memory.

## Spread work without retaining an unbounded backlog

Before spreading work, remove repeated scans, material duplication, string
building and UI updates whose values did not change. Use shared immutable
resources where appropriate, and preserve instance isolation when one object
needs a different material or animation state.

For scene preparation, use the existing [shared preparation queue](../assets/docs/startup.md).
Split resource loading, scene instantiation, attachment/ready callbacks and
first drawing into measured stages. A large indivisible instantiation or GPU
upload can exceed the budget even when only one is admitted in that frame.
`call_deferred()` changes when work runs; it does not distribute a burst across
frames. `queue_free()` has the same need for aggregate retirement measurement.

Bound worker inputs, results and pending bytes. Workers operate on independently
owned data; apply results in bounded work on the main thread. Do not mutate the
active SceneTree or shared resources from workers, or immediately block waiting
for a submitted task. Single-thread Web does not promise background execution.
Reject stale results and release admission on cancellation. Threaded loading
does not finish attachment or drawing.

## Preserve multiplayer behavior

Only discard effects whose absence changes presentation alone. The following
limits belong to their authoritative owners instead:

- [Server entities](server-entities.md), NPCs, moving drops and collision:
  authoritative spawn/despawn and scope rules decide lifetime. A hidden or
  distant visual does not authorize deleting its synchronized entity.
- Damage, rewards, inventory and [Storage](storage.md): an effect refusal must
  not reject or repeat a gameplay operation, and memory pressure must not discard
  an unconfirmed write.
- State, Controls and [simulation](simulation.md): continue receiving/applying
  authorized state and preserving input, prediction and rollback semantics.
  Do not change tick rate, clock/history limits or transport policy to disguise
  visual overload.

Distance, visibility and lower quality may reduce pure presentation work. Keep
root motion, collision, animation method tracks with gameplay effects and SDK
lifecycle processing under their existing contracts. A low background frame cap
can delay network polling as well as rendering; validate snapshot/input progress
and recovery before choosing it. Browser hidden/frozen tabs need separate tests.

## Verify bounded behavior and actual memory

Use a fixed scene and request schedule. Cover burst admission, sustained load,
expiry, same-frame clear/recreate, stop, map replacement and departure/re-entry.
Assert that retained children, pending entries and idle nodes never exceed their
declared limits, including nodes waiting for deferred deletion. Repeat complete
scene cycles and verify old owners, subscriptions and pending results retire.

Then measure Release frame gaps, creation/retirement stages, available object
and resource counts, process memory and applicable graphics-memory observations.
Test cold and warm assets, the first skill, mass creation/removal and scene
changes separately from steady play. Repeat comparable runs and retain raw
samples; do not average independent P99 values. A headless test can establish
admission and cleanup behavior, but cannot certify drawing cost or GPU memory.
Do not claim a performance gain from an object-count assertion alone.

Under real multiplayer load, also verify authority-state age, input feedback,
recovery, gameplay results and visual correctness. Linux, Windows and Web
renderer/browser combinations need their own evidence. Choose numeric object,
byte and frame-time budgets from the target game and hardware, not this example.
