# Optional collision queries and map-owned backends

Native 3D movement checks that its accepted endpoint is free. If a native sweep
misses a contact but the endpoint overlaps, the SDK refines the endpoint and
queries its contact before sliding. For a rigid capsule approaching a rigid box,
the recovery can instead verify an actual box supporting plane. Face witnesses
use the box axes. Rounded edge/corner witnesses use the closest capsule-axis
segment/box feature and independently check the full capsule and box support
extents: the capsule is outside the plane, within 0.008 map units, and the rejected
native endpoint approaches it. A conservative native occupancy result need not
cross the exact geometric plane. This avoids choosing a later unsafe-endpoint face.

For float skin disagreement, recovery tries at most four free witness positions:
the refined pose and points 0.002, 0.004 and 0.008 units earlier along its checked
travel prefix. It never pushes outside that prefix. After choosing a witness it
reserves up to 0.002 units of **normal** clearance and rechecks occupancy; the
corresponding distance along the path can be longer at a glancing angle. The
remaining tangent continues through the ordinary slide loop, with no stationary
success fallback or invented grounding.

Each witness examines at most 256 candidates. A box has six face tests and at most
seven segment-distance intervals (six slab crossings plus the segment ends).
If conservative native occupancy precedes closest-feature contact, at most three
16-step searches within that real feature's support-normal cone retain the same
0.008 gap and approach checks; the allowed clearance is never enlarged.
The existing slide limit bounds follow-up queries.
When rest data is empty and no support plane can be verified, a clear upright
capsule can [retry the whole move in local coordinates](#native-capsule-movement-at-distant-coordinates).
If that check also fails, the query reports `SYNC_PHYSICS_CONTACT_INVALID` with a
rate-limited structured warning log. Inside Typed simulation callbacks, an
unrecovered `SYNC_PHYSICS_CONTACT_INVALID` is contained to that single entity for
that tick (holding its pre-tick state on `simulate`, or rejecting only that command
on `apply_command`) so other entities and players continue without retiring the
session. Deep initial penetration, query budget exhaustion, and other contract
failures keep their existing failure paths. Use matching rebuilt client and server
SDK versions.

For moving 3D entities sharing one simulation projection, the SDK reserves
approach clearance without dropping tangential sliding. The reservation persists
within the movement callback, including floor slides; preserved tangents still
sweep against other entities and map geometry. No game-side input or timing
change is required.

The optional local-coordinate retry also discovers the moving entities needed
by each slide's double-length reservation query. Its wider discovery region does
not increase the allowed movement distance or the 256-shape copy limit. If a
query would leave the copied region, the SDK discards that retry and preserves
the original outcome, including any contact failure.

> **Experimental:** the Typed API requires explicit setup. New composed 3D Players
> use Typed simulation with rollback prediction; the neutral 2D World template
> retains its minimal MoveSync callbacks. SDK upgrades do not migrate existing
> scenes or models. See [synchronization choices](character.md#choose-synchronization)
> and the [Typed setup](simulation.md).

Use these capabilities for occupancy checks or your own step/slide, crouch,
surface flags and moving-platform rules. Ordinary games keep
`step.physics.move_2d()` or `move_3d()`; they do
not need profiles, custom traces, a history option or additional signals.
`simulate(State, Controls, SimulationStep)` and the existing MoveSync APIs remain
unchanged. All calls below run inside that callback or `apply_command`.

## Collision declarations and automatic prediction optimization

Configure `EntitySync.collision_layer` and `EntitySync.collision_mask` in the game's
Player scene. The layer declares which layers the entity belongs to; the mask
declares which layers its SDK queries detect. Changing only presentation nodes or
native physics nodes cannot replace this declaration. Layer numbers have no
predefined gameplay meaning. The same rules apply to the respective 2D and 3D layers.

For example, place the static map on layer 1 and players on layer 2:

| Required behavior | Player layer | Player mask | Client prediction dependencies |
| --- | --- | --- | --- |
| Players query only the map | `2` | `1` | Excluding all dynamic entity layers automatically reduces state preparation for other entities |
| Players also query other players | `2` | `3` (layers 1 and 2) | Retain dynamic entity projection; configure historical queries below when historical contacts are needed |

If players jitter or get pulled back when brushing past moving characters under latency, try excluding the character layer from client movement prediction and replay. Keep the default (`0`) if players need to feel blocked immediately, for example when an opponent guards a doorway.

In the example above, keep `collision_mask = 3` and set `client_prediction_excluded_layers = 2`. Walls still block movement locally. The server can still stop or correct the player, and weapon traces keep their usual mask.

- **Typed:** Set `EntitySync.client_prediction_excluded_layers` on the Player scene.
- **Rollback:** Set `platform_sdk/move_sync/client_prediction_excluded_layers` in Project Settings, or override it on the CharacterBody root with an integer property named `client_prediction_excluded_layers`.

Use the same saved scene on the client and server, then reimport, regenerate the
catalog and rebuild both. The SDK determines dependencies from the layers of all
declared entity kinds, including dynamic kinds that have not spawned yet. This
optimization adds no game setting and does not change collision masks, simulation
frequency or server decisions. The fast path requires proof that queries cannot
involve dynamic entities. Custom backends, unknown kinds, missing declarations or
runtime layers that disagree with the catalog retain the full path; unknown state
cannot be treated as a static map. New external dependencies during prediction
also stop frontier reuse and trigger recomputation.

Compare the bundled [static map query scene](examples/simulation/Player.tscn) with
the [dynamic historical query scene](examples/simulation/HistoryShooter.tscn).
These are explicitly selected Typed examples and do not replace an existing
game's synchronization mode. Preserve collisions with players, NPCs, moving
platforms and doors that gameplay requires. Define the correct gameplay rules
first, then let the SDK choose the execution path.

The neutral `godot-session` template's placeholder has no EntitySync or collision
queries, so it needs no collision configuration for this optimization. After
adopting a game-owned Typed Player, declare the actual collision rules on that
scene's EntitySync and build both roles from it. The optimization applies to
Typed prediction; it does not migrate legacy `_move_*` movement.

## Optional 2D occupancy

Use `step.physics.overlap_2d(position, profile = -1)` to test the EntitySync's configured
`collision_shape_2d` at a position. The query includes its local
`shape_transform_2d` and the rotation captured at callback entry. For a temporary
rectangle, use `overlap_box_2d(position, minimum, maximum)`; minimum/maximum are
world-axis-aligned bounds relative to position, independent of entity rotation.
That call does not require a configured source shape.

Both return a detached `PhysicsOverlap2D`: `contacts`, `contents`, `blocked`,
and `is_empty()`. A clear query returns a non-null empty result. A query failure
returns null and aborts the current simulation tick through the existing failure
path; never interpret null as clear. Queries test occupancy only. They do not
sweep a path, move a body, calculate a separating plane or choose damage rules.
Use `move_2d` for the existing native movement response.

The complete [clearance_2d_model.gd](examples/simulation/clearance_2d_model.gd)
is an experimental game model shipped with the SDK examples. Copy it explicitly
into the game before use. On **both client and
server**, in your Character scene, assign that script to EntitySync's `model`
and configure `collision_shape_2d` (or let EntitySync capture its single child
CollisionShape2D). Supply its horizontal/vertical Controls through the explicitly adapted client's
existing `set_controls` path. The model moves the Character and stores a typed
`placement_available` flag for a 16-by-16 preview 32 map units to its right.
No business signal subscriptions or extra lifecycle wiring are needed. This
flag is a preview, not authorization to spawn: an actual placement command must
recheck occupancy on the authority when it commits. The ordinary physics-free
TopDown example remains unchanged.

Contacts have a nullable `entity`, `surface_id`, `shape_index`, `surface_flags`,
`contents`, `is_volume`, `transform`, `linear_velocity` and `angular_velocity`.
They expose no Godot Nodes or RIDs. `velocity_at(point)` includes angular motion;
positions/velocities use map units and seconds, angular velocity radians per
second. Overlap observations may have zero `position`/`normal`; traces supply
the contact plane. No separating plane is promised by an overlap alone.

SDK entity contacts use the current canonical collision projection, exclude the
source and visual colliders, and obey map-visit scope and the collision mask.
Results are sorted by complete entity/scene identity and shape index. Scenery
uses its scene path by default. Optional `PhysicsSurface2D` metadata at
`metadata/gamewave_surface` supplies a stable `id`, `flags` and `contents` on
a CollisionObject2D or an SDK entity root. Area2D contacts contribute contents
but do not set `blocked`; a body does. Contacts are detached observations, so
mutating or retaining them cannot change the SDK owner. A retained Step closes
at callback return; removal/reentry cannot revive its original query.

For **2D player_motion prediction against moving SDK entities**, set
EntitySync's `historical_collision = true` on the predicting Character on both
roles. This reuses the existing snapshot history and replay projection, including
shortest-arc rotation, preceding-frame discrete rules, a 120-tick retention bound
and at most 12 ticks of constant-motion extrapolation. Missing or stale
dependencies pause replay instead of using latest poses. Static scenery and
Area2D geometry must remain immutable during replay; arbitrary animated Godot
bodies/areas are not historical SDK entities. Keep game-owned grid collision
in the game when that is the appropriate geometry.

The defaults are unchanged: no new history requirement for ordinary `move_2d`,
no collision requirement for snapshot-only data. Profiles, traces and map-owned
backends below are additional opt-ins. Each query accepts at most 256 contacts; the callback caches at
most 16 distinct temporary rectangle sizes. Exceeding either bound is an explicit
`SYNC_PHYSICS_QUERY_BUDGET` failure, never a partial successful result. Invalid
positions/bounds, metadata and retired frames fail explicitly. Unused queries do
not create native query parameters, rectangle caches or scan foreign-map bodies.

## 2D traces, profiles and moving platforms

The 2D and 3D capabilities use the same State/Controls/Step model:

| Purpose | 2D | 3D |
| --- | --- | --- |
| Default native motor | `move_2d` | `move_3d` |
| Shape/box trace | `trace_2d`, `trace_box_2d` | `trace_3d`, `trace_box_3d` |
| Projectile query | `sweep_2d` (ray/circle) | `sweep_3d` (ray/sphere) |
| Occupancy | `overlap_2d`, `overlap_box_2d` | `overlap_3d`, `overlap_box_3d` |
| Point contents | `contents_2d` | `contents_3d` |
| Projected carrier motion | `carrier_2d` | Existing `carrier` |
| Authored shape selection | `collision_profiles_2d: Array[CollisionProfile2D]` | `collision_profiles: Array[CollisionProfile3D]` |
| Optional game geometry | `CollisionBackend2D` / `CollisionFrame2D` | `CollisionBackend3D` / `CollisionFrame3D` |

`trace_2d(from, to, profile = -1)` and `trace_box_2d(from, to, minimum, maximum)`
return `PhysicsTrace2D`: `hit`, `fraction`, `end_position`, `start_solid`,
`all_solid` and nullable `contact`. They apply no gravity, sliding, stepping or
penetration recovery. A starting solid is a fraction-zero hit; only the same
convex blocker covering both endpoints can establish `all_solid`. False does
not establish an escape from several blockers. Native safe fractions are
conservative engine results, not exact analytic intersections. Empty native
manifolds use the same bounded isolated-recast witness as 3D: three skins,
256 candidates per attempt, matching fractions within 1e-6, no advanced endpoint
or invented plane, and private scratch resources released with the Step.

`sweep_2d` uses a native ray when radius is zero, including starting containment.
Positive radius traces a circle and reports its center at the safe endpoint;
`normal` and nullable `entity` identify the hit. `contents_2d` unions authored
body/Area contents and returns -1 on failure. `carrier_2d` resolves a retained
EntityRef against this Step's filtered projection; absence returns null.
Its float angular velocity and `velocity_at(point)` use the same projection
as trace/overlap, including historical moving platforms.

Author at most sixteen finite convex `CollisionProfile2D` resources in
EntitySync's `collision_profiles_2d`. Supported shapes are RectangleShape2D,
CircleShape2D, CapsuleShape2D and finite nondegenerate ConvexPolygonShape2D.
Implement the same pure `collision_profile(state) -> int` selector as in 3D.
An explicit profile argument tests another shape without changing the frozen
query world. Empty profiles preserve `collision_shape_2d` and its existing
automatic shape discovery; do not author both or mix 2D/3D profiles.

The complete [arena_2d_model.gd](examples/simulation/arena_2d_model.gd) and
[ArenaPlayer2D.tscn](examples/simulation/ArenaPlayer2D.tscn) demonstrate crouch,
stand-up clearance, four-plane sliding, typed Jump and scoped platform carry.
The game owns these movement rules. Native mode uses your ordinary static Godot
map; the custom mode below uses exactly the same model and query calls.
These are optional authoring components, not a separate template startup flow.

For a two-dimensional game entry scene, set its root `player_scene` property
to `ArenaPlayer2D.tscn` in the editor on both roles, and keep the template's
GameSession/SessionServer startup. In the **client entry script's existing ready
input loop**, use the following controls instead of the 3D model bindings.
Declare `move_left`, `move_right`, `crouch` and `jump` in the project's Input Map
before preferences initialize. Here `session` is the template's ready GameSession
and `blocked` is its existing UI input-block flag; preserve that gate and the
game's typed neutral-input and normal leave handling. An assigned-Match entry uses its public
Match's identical `set_controls`/`queue_action` methods while PLAYING.

```gdscript
const Model2D := preload("res://examples/simulation/arena_2d_model.gd")

# Inside the existing ready input loop, outside simulate().
var controls := Model2D.Controls.new()
controls.horizontal = 0.0 if blocked else Input.get_axis("move_left", "move_right")
controls.crouch = not blocked and Input.is_action_pressed("crouch")
var status := session.set_controls(controls)
if status != OK and status != ERR_UNAVAILABLE:
    push_warning("Controls refused: %d" % status)
if not blocked and Input.is_action_just_pressed("jump"):
    status = session.queue_action(Model2D.Jump.new())
    if status != OK:
        push_warning("Jump enqueue refused: %d" % status)
```

## Optional map-owned 2D backend

Add one standalone scene extending `CollisionBackend2D` under the map on
**both roles before the first typed entity**, with immutable configuration in
its inherited `geometry: Resource`. The marker is a Node; geometry and query
coordinates use the map's physics world. Keep the SDK's inherited tree
registration. Code/data changes require matching rebuilt client/server catalogs.

The shipped [RectCollision.tscn](examples/simulation/RectCollision.tscn) uses
[rect_backend.gd](examples/simulation/rect_backend.gd) and
[rect_geometry.gd](examples/simulation/rect_geometry.gd). Copy them into the
game's map directory, edit the geometry in that standalone scene, and instance
it under your map. Assign ArenaPlayer2D as the Character scene on both roles
using the existing template configuration. Feed its semantic horizontal/crouch
Controls and queue its Jump action in the existing ready input loop. No manual
history, backend registration or business signal subscription is required.

The backend implements only the queries its game needs:

```gdscript
func trace(profile: CollisionProfile2D, from: Transform2D, motion: Vector2,
        frame: CollisionFrame2D) -> PhysicsTrace2D
func overlap(profile: CollisionProfile2D, pose: Transform2D,
        frame: CollisionFrame2D) -> PhysicsOverlap2D
func contents(point: Vector2, frame: CollisionFrame2D) -> int
```

Use `frame.tick`, `frame.delta`, `frame.source` and `frame.colliders()`.
Each detached `CollisionCollider2D` contains a `profile` with a local shape
offset and a `contact` with the canonical body transform, identity and motion.
The SDK filters full session/runtime/map scope, native space, collision mask,
enabled state and self, in stable identity order. The frame samples its frozen
projection lazily, closes with the callback and cannot be revived by backend
or source removal/reentry. The backend never reads live displayed Nodes/RIDs.

Selecting a custom 2D backend automatically uses the existing visible snapshot
history for local prediction/replay, including discrete shape selection. There
is no second history store or game-owned rewind. Missing dependencies pause
prediction and request the existing baseline. The SDK validates nominal result
types, finite fractions/planes, solid flags and scoped dynamic identities, then
derives endpoints and overlap flags/order. It refuses duplicate or mismatched
providers/configuration and does not switch to native physics after a failure.

Custom `move_2d` and zero-radius sweep are unsupported, as with custom 3D;
implement slide/step with traces. Positive-radius sweep requires circle support
in the game backend. The example supports axis-aligned rectangles only and
fails other shapes/orientations explicitly. It is a small slab algorithm, not
a general physics engine. Game geometry and numeric accuracy remain game-owned;
SDK lifetime/identity proofs cannot establish geometric correctness.

## Trace without surrendering your movement rules

```gdscript
static func simulate(state: State, controls: Controls, step: SimulationStep) -> void:
    # The game computes acceleration, friction and desired velocity.
    var trace := step.physics.trace_box_3d(
        state.position, state.position + state.velocity * step.delta,
        Vector3(-0.4, 0.0, -0.4), Vector3(0.4, 1.8, 0.4))
    if trace == null:
        return  # SDK aborts this tick; never treat failure as a clear path.
    if trace.start_solid:
        state.velocity = Vector3.ZERO
        return
    state.position = trace.end_position
    if trace.hit:
        state.velocity = state.velocity.slide(trace.contact.normal)
```

`trace_box_3d` uses axis-aligned minimum/maximum bounds relative to your position,
including asymmetric bounds. `trace_3d(from, to, profile = -1)` instead uses the
registered shape, transform and callback-entry orientation. Neither operation
slides, climbs stairs, applies gravity or recovers penetration. The game can
combine traces to implement those algorithms; it must check each result.

Registered profiles follow the game's typed State `orientation` field; `trace_box_3d` is always world
axis-aligned. For an OpenArena-style AABB, keep the body's orientation at identity
and store look yaw/pitch in separate typed State fields for the camera/mesh.
This keeps the self trace and the collider queried by other entities consistent.

A `PhysicsTrace3D` has `hit`, `fraction`, `end_position`, `start_solid`, `all_solid`
and nullable `contact`. A clear path has fraction 1, the requested endpoint and
no contact. A starting overlap is a fraction-zero hit at the starting position,
with zero normal when no separating plane is available. `all_solid` is a
**conservative convex-blocker test**: the same convex shape overlaps both
endpoints, proving occupancy throughout the linear sweep. False does not prove
an escape from a union of blockers or a concave mesh. Do not implement escape or
unsticking solely from this flag. This is not the numerical BSP trace contract
of Quake III/OpenArena; original-game differential acceptance is still required.
Native sweeps include the SDK's 0.001 query margin and authored shape margins.

A native sweep can report an impact without a static contact manifold at its
unsafe endpoint, including a near miss around a convex corner. The SDK then
tries contact skins of 0.002, 0.004 and 0.008 map units at that same endpoint,
with at most 256 candidate shapes per attempt. Each candidate must reproduce
both original sweep fractions within 1e-6 when recast in an isolated native
query space, and provide a finite point and normalized plane. A nearby floor
that did not produce that sweep is not a valid replacement contact. Recovery
preserves the selected shape identity and never advances past the original safe
fraction. Native box traces additionally use the clearance checks below, so
their returned fraction may be smaller. Recovery does not depenetrate or rewind
the displayed world. The isolated space is allocated only for contact recovery
and released when the Step closes. A box can continue into the bounded stage
below when this recast has no witness. Other shapes still report a query error
when recovery cannot find a contact.
This bounded native witness remains a conservative engine result, not an exact
BSP intersection or a proof of numerical parity with OpenArena.

`PhysicsContact3D` contains `entity` (null for scenery), `surface_id`,
`shape_index`, `surface_flags`, `contents`, `is_volume`, `position`, `normal`,
`transform`, `linear_velocity` and `angular_velocity`.
`velocity_at(point)` includes angular motion about the collider origin. Trace
contacts supply a point and plane; overlap/contents contacts may have a zero
point/normal because those queries only establish occupancy. Results are detached
and remain readable after later queries; they are observations, never authority
handles. A retained Step/query itself closes at callback return.

Points and transforms use the owning map's physics world. `transform` is the
body pose, excluding the shape's local offset. Linear velocity uses map units
per second; angular velocity is a world-space axis vector in radians per second.

## Optional map-owned collision backend

Use this extension for an original BSP/grid collision algorithm whose numerical
behavior must be owned by the game. It is **opt-in per map**, not a replacement
for default Godot physics. A map without a backend keeps the existing native
queries. The SDK does not implement OpenArena's BSP trace or movement rules.

1. Add a standalone scene whose root script extends `CollisionBackend3D` (a
   `Node`). Set its exported `geometry` Resource in that scene. Put the scene
   under the game's normal simulation source roots, outside `addons/`.
2. Instance exactly one such scene under each map that uses it, on both roles,
   before spawning its typed entities. With no map registry, place it under the
   main game's scene. Do not hot-add, replace or remove it during that map visit.
3. Keep using `step.physics.trace_box_3d`, `trace_3d`, `overlap_box_3d`,
   `overlap_3d`, `contents_3d` and `carrier`. The model, controls, session startup,
   prediction and correction calls do not change. No signal wiring is required.

The shipped [BoxCollision scene](examples/simulation/BoxCollision.tscn),
[box backend](examples/simulation/box_backend.gd) and
[geometry Resource](examples/simulation/box_geometry.gd) form a complete small
example in the SDK package. Copy it explicitly into the game. Instance the example scene under your
map; edit its `walls` in the standalone backend scene to describe that map.
It supports axis-aligned boxes only and blocks the recorded one-wall near-contact
case without native queries. It is an educational slab algorithm, not a BSP port,
rotation-capable physics engine or acceptance of an entire OpenArena map.

A backend overrides only the operations it needs:

```gdscript
# res://collision/map_collision.gd -- game-owned query implementation
extends CollisionBackend3D

func trace(profile: CollisionProfile3D, from: Transform3D, motion: Vector3,
        frame: CollisionFrame3D) -> PhysicsTrace3D:
    # Implement clipping against geometry and frame.colliders().
    # See box_backend.gd for a complete implementation.
    return null  # Explicit failure until implemented; never a clear path.
```

`CollisionFrame3D` supplies read-only `tick`, `delta`, detached `source: EntityRef`
and `colliders() -> Array[CollisionCollider3D]`. The SDK selects the exact
callback's Q0/Q1 or historical projection before invoking the backend; no game
history, rewind loop or clock is required. On the predicting owner, selecting a
backend automatically uses the existing optional collision-history projection,
including its visibility, discontinuity, 120-tick retention and twelve-tick
extrapolation limits. `historical_collision` need not also be enabled.

`colliders()` lazily samples the frozen projection once per Step query and
returns detached copies in stable full-identity order. It contains enabled 3D
SDK bodies in the same map visit/physics space that match the source's mask,
excluding self. Each record has `profile` and `contact`; `contact.transform` is
the model pose and `profile.transform` the local shape offset. Metadata includes
scoped identity and motion. A native animated body outside typed synchronization
is not automatically recorded. Candidate count follows the visible typed entity
set; the SDK does not silently truncate it. Overlap results are limited to 256 contacts.

For dense 3D maps, use `frame.query_colliders(bounds: AABB)` instead of
`frame.colliders()`. For example, a backend sweeping a world-space sphere with
radius `radius` can collect candidates before its existing exact circle/shape test:

```gdscript
# This backend supports sphere profiles with unscaled transforms.
var radius: float = profile.shape.radius
var start := (from * profile.transform).origin
var finish := start + motion
var extent := Vector3.ONE * radius
var low := start.min(finish) - extent
var high := start.max(finish) + extent
for collider in frame.query_colliders(AABB(low, high - low)):
    # Apply the backend's existing exact intersection and tie-breaking rules.
    pass
```

The bounds must contain the complete swept query shape, including offsets and
rotation. If custom geometry extends beyond a target's authored SDK shape,
expand the query by that additional extent. This is a conservative candidate
query, not an exact intersection result; candidates still need clipping.
Non-finite or negative-size bounds fail the enclosing physics query.

The SDK lazily enables a spatial hash for projected 3D bodies and maintains it
through ordinary, historical and abort-restoration projections, enable/profile
changes, attachment and retirement. Sphere, box, capsule and cylinder shape
bounds include their local transform and canonical body pose. Other shapes or
excessively large bounds conservatively use the complete candidate path.
Results retain the full-frame scope/mask/self filters, stable ordering and
mutation isolation. Contacts resolve against private canonical metadata rather
than re-copying all candidates. Existing `colliders()` and 2D backends keep
their contracts; neither path introduces a wire-format or lifecycle change.

The backend and movement model use the same map physics-world coordinates;
the marker Node has no spatial transform. Keep immutable static geometry in
`geometry`, and all replayable dynamic geometry in typed EntitySync bodies.
Queries must be synchronous and deterministic: no `await`, scene traversal,
rendered transforms, live native queries, file reads, current wall-clock time,
mutation of geometry or retained frames. A frame closes when its Step closes;
retaining it cannot obtain a later world. Returned observations remain readable.
The game owns static geometry validity, query bounds, static broad phase, clipping, tie-breaking,
material semantics and numerical tolerances, and must test its algorithm.

The SDK validates typed result shape, finite bounded fractions, solid flags,
contact identity and planes, and rechecks backend/source lifetime after each
callback. For a hit, return a contact with a normalized normal (zero is allowed
for start-solid) and either a dynamic `entity` from this frame or a nonempty
static `surface_id` plus nonnegative `shape_index`. Dynamic identity is resolved
back to canonical frame metadata. Return a clear trace with fraction 1 and no
contact. The SDK derives `end_position` from the original sweep; for overlap it
derives `blocked`, union `contents` and stable contact order. It cannot prove a
backend's claim that a path is geometrically clear.

Unimplemented operations fail as `SYNC_COLLISION_UNSUPPORTED`; invalid records
fail as `SYNC_COLLISION_RESULT_INVALID`. Duplicate/unpackaged/configuration
mismatches fail as `SYNC_COLLISION_BACKEND_INVALID`; removed/replaced owners fail
as `SYNC_COLLISION_FRAME_RETIRED`. A failure aborts the current staged tick or
existing owner prediction path. It never switches to Godot or becomes clear.
`move_3d`/`move_2d` and zero-radius `sweep_3d` are unsupported on a custom map;
implement slide/step response with traces. Positive-radius `sweep_3d` requires
that backend to support a sphere profile (the box example deliberately does not).

The existing import/export catalog discovers standalone backend scenes, includes
their script dependency closure and exact serialized geometry in compatibility
identity, and exports their Resources. Configure only the `geometry` property,
not additional exported backend fields or per-instance overrides. Do not override
SDK tree-registration callbacks. Export geometry as acyclic Resource/array/map
values (maximum nesting 16, at most 65,536 entries per Array/Dictionary); packed
geometry buffers are supported. Runtime file paths are not serialized geometry.
Changing backend code/data requires rebuilding both roles. This extends only the
unpublished typed catalog identity; no legacy `_move_*` source or wire change.

## Crouch and safe stand-up

See the complete [arena model](examples/simulation/arena_model.gd) and
[authored scene](examples/simulation/ArenaPlayer.tscn), also shipped as optional
files in `addons/gamewave_sdk/docs/examples/simulation/`. Copy them explicitly
into the game to experiment. They are a small low-level motor
example, not a full OpenArena port or the default template player.

To adopt this model, keep the template's existing client/server entry, readiness
and leave handling. Select `ArenaPlayer.tscn` as `player_scene` on both roles.
In the game's input bindings, construct `arena_model.gd`'s `Controls`, fill its
named `forward`, `strafe` and `crouch` fields, and submit it with the existing
`set_controls()` call; a jump press queues this model's `Jump`. Controls from a
different model are not interchangeable. Add the game's mesh/camera to the scene;
this optional scene contains the canonical binding/profiles, not a finished HUD
or OpenArena visual asset. No new SDK lifecycle or signal wiring is required.

On `EntitySync`, author `collision_profiles: Array[CollisionProfile3D]`, with
at most sixteen finite convex shapes/transforms: box, sphere, capsule, cylinder
or convex polygon. Heightmaps, concave meshes, planes and separation rays cannot
be moving query profiles. Static targets may still use concave/heightmap shapes.
Use profiles instead of
`collision_shape`. Add a pure selector reading only restorable State:

```gdscript
enum Collider { STANDING, CROUCHED }

static func collision_profile(state: State) -> int:
    return Collider.CROUCHED if state.crouched else Collider.STANDING
```

To stand, call `step.physics.overlap_3d(state.position, Collider.STANDING)` and
change `state.crouched` only when the result is non-null and `blocked == false`.
Use the explicit profile index in subsequent `trace_3d` calls if the model changes
its selection during the callback. The implicit profile remains the one selected
for the frozen query phase. Invalid/mutating selectors abort the staged tick;
there is no silent index clamping. SDK proxies own detached profile resources;
changing a rendered Node or editor resource does not change canonical collision.
Leaving profiles empty preserves the original single-shape configuration.

## Surfaces, triggers and contents

Author a `PhysicsSurface3D` Resource in a collider's `metadata/gamewave_surface`.
Its `id`, unsigned 32-bit `flags` and `contents` have game-defined meanings: SDK
has no built-in water, lava, slick or damage rules. Without an id, scenery uses
its full scene path plus native shape index; entity contacts carry a complete
`EntityRef` independently of the surface label. A collider-wide surface applies
to every shape, distinguished by `shape_index`. Give different BSP brushes their
own authored collider/surface when their meanings differ. Keep static geometry
and metadata identical on both game roles.

`overlap_3d(position, profile = -1)` and
`overlap_box_3d(position, minimum, maximum)` return `PhysicsOverlap3D`: sorted
`contacts`, union `contents`, and `blocked`. They include bodies and Area3D
volumes; only bodies set `blocked`. Use authored **convex Area3D volumes** for
thin triggers and water. `contents_3d(position)` returns the union mask at a
point, or -1 on failure. Triangle surfaces alone do not define a BSP interior.
All queries use the binding's mask and exclude its own/visual colliders. Traces
ignore Area3D volumes. Use overlap for a player's volume touching a thin trigger;
a feet/eye point can miss that contact.

Candidates are bounded to 256 bodies. Across bodies, equal trace fractions
within 1e-6 use complete entity identity or scene path, then shape index. Within
one multi-shape body the native engine chooses its contact plane; split brushes
into authored colliders when exact per-brush tie/material decisions matter. Box shapes and query parameters
are reused within a callback (at most sixteen distinct box sizes). A budget,
metadata or native-query failure is explicit and aborts the tick.

## Optional dynamic collision history

This section covers client prediction replay. Server weapon queries use the
independent, disabled-by-default [authority hit history](simulation-hit-history.md).
Enabling one does not enable or allocate the other.

Set `EntitySync.historical_collision = true` **only on the player scene that
needs it**. It is false by default. Static traces/profiles do not require it.
The optional arena scene enables it to demonstrate the complete contract.

Normal authority simulation keeps its existing frozen Q0/Q1 projection. On the owning client,
MoveSync prepares one complete visible collider projection per replay tick,
shared by every query in that tick. It reads the existing authoritative snapshot
buffers; it does not add another State history, clock, registry, rewind of
presentation, or a second rollback engine. Static map geometry is shared.

For a historical tick, continuous motion position/orientation interpolate
between confirmed samples. `server_state` remains discrete even if its State
class inherits motion-shaped fields. Enabled/profile and other discrete fields remain at the preceding
confirmed frame. For a tick after the latest sample, constant linear/angular
motion extrapolates for **at most twelve ticks**; enabled/profile remain last
confirmed. This is explicit bounded prediction, not knowledge of future door
commands or an exact reconstruction of unobserved server ingress/Q1. Authority
checkpoints still correct prediction. Keep all dynamic query colliders in typed
EntitySync scenes; native RigidBody animation outside the SDK is not recorded.
Optional model `angular_velocity: Vector3` supplies current authority contact
motion even when history is disabled;
client history otherwise derives angular velocity from confirmed orientations.

Samples must match complete entity incarnation and current visibility period;
normal map/runtime/view fences still apply. Client replay uses at most 120 ticks of
retained confirmed collider history. Missing/expired samples, a discontinuity, incomplete
visibility or exceeding the forward bound pauses prediction and requests the
existing complete baseline. The SDK does not silently use a collider's latest
pose or send hidden entities to keep prediction alive. Inputs and normal session
lifecycle continue; no game retry loop or signal subscription is required.
Current proxies are restored after the existing netfox replay loop.

Store a platform reference in State. `step.physics.carrier(reference)` returns
that Step's detached transform/motion, or null when unavailable/retired, in another
query space, masked out or self-excluded; apply
your riding/jumping rules using it or a trace contact's `velocity_at(position)`.
Use `EntityRef.equals()` for identity comparisons. The example stores the previous carrier pose in State and applies its relative
pose change; crush handling, velocity transfer on jump and original OpenArena
platform behavior remain game algorithms.

## Compatibility and acceptance

Old `_move_*` methods, RPC/wire records, generic motor defaults and signals are
unchanged. New collision profiles/history participate in the typed scene
compatibility descriptor only when enabled. Rebuild both client and server with
matching typed catalogs when opting in; this is not mixed-version negotiation.
No additional collision history is allocated on the default path.

SDK tests exercise actual Godot 4.7 traces, overlap/contents, restored crouch,
carrier identity and historical projection, plus real ENet prediction. These
checks do not establish original BSP numerical parity, full OpenArena gameplay,
browser/managed-host readiness or TURN acceptance. Validate those on the game's
actual maps and movement implementation separately.


## Native upright capsule traces

`trace_3d` can recover a native capsule cast that reports a hit without a
recoverable contact near a box floor. Recovery requires an upright capsule,
finite transforms and strict geometric separation from every supported shape of a candidate body throughout
the requested motion. It then retries the complete original sweep, so a later
ceiling, wall or floor still blocks movement. An isolated matching cast with
confirmed occupancy can also recover a missing contact from a finite box-surface
witness. If the native safe position is already occupied, a supporting plane
that separates the starting capsule may shorten the returned fraction while
retaining the existing contact skin; it never increases allowed travel.
If an unresolved cast starts
within the existing 0.001-unit contact skin, native occupancy and a finite
contact witness can conservatively retain the start position with a fraction-zero hit. This
does not label the skin as `start_solid` or permit extra movement.
No caller change or opt-in is required.
Tilted capsules and unsupported geometry cannot use the separation certificate.
Unresolved contacts without a valid witness still fail explicitly with
`SYNC_PHYSICS_CONTACT_INVALID`. Initial overlap still
returns `start_solid`; recovery does not turn penetration into a clear trace.

For upright capsules next to an upright cylinder or a convex polygon, the SDK can
also certify full-sweep separation (vertical slab or horizontal segment-to-axis
clearance for upright cylinders) and recover missing surface contacts from an
actual supporting plane. On convex polygons, it checks the supporting edge
and the height of the actual feature before returning a contact. On uneven
walls, an intermediate peak or dip counts only at the height reached by the
side at the probe position, within the existing collision margin. A body can
only be skipped if **every** attached shape (box, upright cylinder, or supported
convex hull) stays separated for the entire sweep. A missed movement contact can
use the same side normal at a checked free pose to slide along the wall. This
fallback handles hulls of up to 128 vertices within a shared 4096-vertex budget
per trace or motion pass.

Positive-radius `sweep_3d` shares isolated contact recovery and separation
verification when a swept sphere reports an impact with empty static rest data.
If an actual overlapping collider at the unsafe sweep pose still lacks a static
rest manifold, `sweep_3d` reports that hit with a zero normal, matching its
existing starting-containment convention.

When a query still cannot verify a contact and raises
`SYNC_PHYSICS_CONTACT_INVALID`, the SDK emits a rate-limited structured `WARN`
diagnostic event (site, source shape, query path, fractions, and nearby candidate
shape types). Within Typed simulation, both server transactions and client owner
prediction contain `SYNC_PHYSICS_CONTACT_INVALID` to the affected entity for that
single tick—rolling back its partial outputs and events and holding its pre-tick
state, or rejecting only that command—while keeping all other entities active and
preserving fail-closed handling for every other error code.

During a vertical sweep the rounded end of the capsule can reach a horizontal
rim before the capsule axis reaches the wall. Recovery requires an actual
edge or vertex at the top or bottom of the hull, a verified crossing and a
supporting plane. A nearby peak or the projected outline alone cannot establish
contact. The trace can shorten a late native fraction. Movement slides on the
rim normal, so grazing a wall does not grant floor support.
Use matching rebuilt client and server packages. Existing calls stay the same.

## Native capsule movement at distant coordinates

Games using `PlayerMotion3D` keep the same caller and settings. A native capsule
sweep can repeatedly report a zero-travel contact at a distant concave ledge,
even when the starting pose is clear and movement is tangent to or away from the
reported wall. The SDK retries that stalled move in a temporary, local-coordinate
copy of nearby collision shapes. It keeps the original bodies, world coordinates
and saved positions unchanged. This restores ordinary walking, jumping and
retreat in the covered cases.

A capsule moving along a distant ramp can also receive a clear sweep followed
by a blocked endpoint with no rest data. If the SDK verifies the obstruction
and a free point on the path, it checks for a supporting plane using
coordinates relative to the box. This preserves small changes of distance
on inclines far from the origin. A recovered plane can still interrupt motion
along the slope. If the whole move makes at most 5% of the requested progress,
the same bounded retry can resolve that stall.

If no plane can be verified, the SDK discards the partial slide and retries
from the original position and velocity. Both `move_3d` and `move_character_3d`
require the retry to advance along the request or establish ground contact.
Games using `PlayerAimMotion` need no special handling for a dash or a change
of speed.

The optional retry runs at most once per move, never recursively. Discovery and
shape copying are capped at 256 results/shapes. The query covers the complete
bounded slide region, including later walls and ceilings. Only enabled shapes
reported in that region are copied; disabled and distant siblings stay absent.
Existing exclusions and moving-entity reservations still apply. Upright capsule peers derive their shared separating plane directly
from their current axial segments; a large native recovery margin must not rotate
that plane through nearby terrain. The original world checks the committed
endpoint. A retracted endpoint must revalidate its ground contact in the local
copy. An unsuccessful retry preserves a checked stall or reports the original
missing-contact error. Deep initial overlap
retains its existing strict/character behavior. Successful native zero-motion
separation also requires the existing recovery budget and a checked free pose.

Ordinary progressing movement does not create a temporary collision space. A
repeated native stall can invoke this bounded work on subsequent ticks; this is
not a general floating-origin system or a guarantee for arbitrary float32 world
coordinates. Rebuild client and server with the same SDK revision to use the
correction. No game integration, save migration or wire schema change is needed.

## Native 3D box clearance

`trace_box_3d` and `trace_3d` with a BoxShape3D profile check more than the native
cast's clear flag. A conservative local bounding box covers the whole path;
empty bounds and endpoint can return clear without building a convex hull.
A farther native hit also requires checking its preceding path. Without a
validated native contact, clearance checks extend to the requested destination,
even if the cast reported an earlier impact. When the bounds contain candidates,
the SDK checks the full convex hull of the endpoint boxes and the destination.
This includes thin obstacles whose far-side endpoint is clear. Before bracketing, the SDK can exclude a hull-only candidate when a strict
separating axis certifies that the original shape stays outside the entire
translated box. This addresses hull rounding during motion along a wall; an
empty destination alone is insufficient. Only an empty filtered sweep and
endpoint can return clear. Occupied sweeps use at most 16 prefix
refinements, 256 candidate shapes and four plane-witness skins. A witnessed hit
keeps the original world surface identity and uses the same model-origin/offset
calculation as overlap. Candidate overflow or an occupied sweep without a valid
contact fails explicitly.

If native resting-contact recovery is missing or unusable for a convex polygon,
the SDK may
recover a contact from its actual supporting triangles. This last recovery path
is limited to 32 source vertices. It checks the free/occupied bracket and
movement direction, then clips a supporting triangle at the occupied or actual
plane-crossing pose to obtain a point on the finite face. If only the original
sweep supplies a verified near-start corner contact, the trace returns a
conservative hit at fraction zero and rechecks the original start. It cannot
advance to a native prefix that missed that corner. It preserves the original collider,
shape index and vertices. An unverified plane, larger convex input or unresolved
contact retains the existing failure; source geometry is never rounded.

For two axis-aligned boxes with an identity source shape transform, the SDK
checks the gap on the original world axes over the entire sweep. This keeps a
downward floor probe beside a separated vertical wall from treating that wall
as the floor. Convex polygon certification accepts at most eight source vertices
with identity source body and shape transforms and an axis-aligned query basis.
Unsupported frames retain their native candidates. Scalar float64 projections include an
outward arithmetic allowance and mixed-axis float32 path enclosure. A primitive
endpoint observation is always retained and cached as uncertified for that
whole trace. The endpoint check does not replace a full-path certificate.

Supplementary geometry work shares 4096 source/projection/support/clipping-point
units across the entire trace, including every candidate and refinement.
Separation spends at most 1024 units; the rest remains available for contact
recovery. Exhaustion never authorizes a clear answer. If ordinary native
contact recovery also fails after work is exhausted, the trace reports the
existing query-budget error. Refinements use bounded occupancy queries when the first native source is
already retained. An unknown or certified source triggers full collection and
validation before changing the bracket; a source may first appear at a shorter
prefix. This avoids collecting/sorting every source on ordinary steps without
ignoring late observations.

The returned hit leaves the existing 0.001 contact skin along the approach
direction and rechecks its endpoint. Fractions can be smaller than the raw engine
fraction when the engine provided a validated contact. This
avoids immediately entering the same slanted wall on the next tangential float
step. It performs no sliding, stepping or recovery from an initially solid pose.
No extra game code, flag or signal is required. Other profile shapes, custom
backends, 2D queries and existing motor/projectile implementations are unchanged.

The focused wall, ramp and nonpenetration fixtures run with Godot 4.7.2.
These checks do not prove arbitrary native geometry or hosted gameplay;
validate each game's actual movement and maps separately. Scratch resources
and query caches close with the Step.


## Packed round candidates for a custom 3D backend

A backend that treats spheres/capsules as vertical circles can opt into
`CollisionFrame3D.query_round_colliders(bounds)`. It returns a
`CollisionRoundBatch3D` with packed world centers, authored radii and scoped
entity references. It avoids constructing Shape/Profile/Collider Resources for
each candidate. The ordinary collider API and all other backends keep their
existing callback and ownership contracts. This is not a different clock or
collision index.

Edit the game's existing backend script. Use the same complete swept bounds as
its ordinary candidate query. A null result is unavailable/refused; a result with
`complete == false` requires the existing generic query path. Unsupported shapes,
scripted primitives and custom surface metadata take that path; there is no
partial fast result. Do not interpret unsupported geometry as an empty world.
Native spheres/capsules with ordinary SDK surface metadata are the closed path.
Centers equal `(contact.transform * profile.transform).origin`; radii are authored
shape parameters, without scale. This footprint projection does not replace full
3D capsule geometry or the backend's exact sweep/overlap mathematics.

For example, this is a complete contents callback for a backend that defines
each actor's captured contents mask for vertical circles of half-height0.8. Keep the backend's
existing wall tests and its trace/overlap callbacks alongside this actor test:

```gdscript
func contents(point: Vector3, frame: CollisionFrame3D) -> int:
    var margin := Vector3(0.0, 1.6, 0.0)
    var bounds := AABB(point - margin, margin * 2.0)
    var batch := frame.query_round_colliders(bounds)
    if batch != null and batch.complete:
        var centers := batch.centers
        var radii := batch.radii
        var packed_contents := 0
        for index in range(batch.count):
            var center: Vector3 = centers[index]
            if absf(point.y - center.y) <= 0.8 and Vector2(point.x - center.x, point.z - center.z).length() < radii[index]:
                packed_contents |= batch.contents_mask(index)
        return packed_contents
    var contents_mask := 0
    for collider: CollisionCollider3D in frame.query_colliders(bounds):
        var shape := collider.profile.shape
        if not (shape is SphereShape3D or shape is CapsuleShape3D):
            return -1
        var center := (collider.contact.transform * collider.profile.transform).origin
        if absf(point.y - center.y) <= 0.8 and Vector2(point.x - center.x, point.z - center.z).length() < shape.radius:
            contents_mask |= collider.contact.contents
    return contents_mask
```

The result buffers are detached backend-owned data, not engine geometry. Editing
or retaining them cannot change a later query or private contact-validation
metadata. Keep arrays aligned with `count` if editing. `entity_id(index)` avoids a
reference allocation for numeric tie-breaking; use `entity(index)` for a detached
full scoped reference on an actual hit. `contents_mask(index)` preserves the captured integer bits. Contact resolution still uses the SDK's
private snapshot. Closing or retiring the frame refuses new queries; already
returned detached values carry no authority and may remain readable.

No scene/model/Control/State field or wire format changes. Both endpoints must
have the SDK that provides this optional API when a shared backend calls it.
Older games that keep the generic API need no migration. Local CPU qualification
and full multiplayer capacity checks are separate requirements.


## Optional whole movement for round sources

An advanced game with a registered custom3D backend can evaluate its existing
movement rule once through `SimulationPhysics.move_custom_3d(position, velocity,
grounded)`. The rule still belongs to the game. Native `move_3d`, individual
trace/overlap calls, and backends that do not opt in keep their old behavior.

The provider implements a synchronous, exactly typed instance callback:

```gdscript
func move_round(source: CollisionMotionSource3D, from: Transform3D,
        velocity: Vector3, grounded: bool,
        frame: CollisionFrame3D) -> MotionResult3D:
    var result := MotionResult3D.new()
    # Replace this simple rule with the game's existing terrain/slide rules.
    # frame queries retain canonical scope/mask/generation filtering.
    result.position = from.origin + velocity * frame.delta
    result.velocity = velocity
    result.grounded = grounded
    return result
```

For example, the client/server shared movement adapter may call:

```gdscript
var motion := step.physics.move_custom_3d(state.position, state.velocity,
        state.grounded)
if motion == null:
    return # The SDK records the query failure; do not apply a partial result.
state.position = motion.position
state.velocity = motion.velocity
state.grounded = motion.grounded
```

The callback receives a detached `CollisionMotionSource3D` value record containing
native sphere/capsule dimensions, margin, solver bias, local transform, and a
scalar source id for deterministic ties. The full scoped identity remains
`frame.source`. There is no Shape Resource, native RID, Node, State or Controls
in the source record. It may be changed or retained without changing canonical
shapes or later calls. The SDK returns a detached `MotionResult3D` too.

This initial capability requires an exact native SphereShape3D or CapsuleShape3D
source without a script or metadata. Unsupported sources/providers fail with
`SYNC_COLLISION_UNSUPPORTED`; they never fall back to native motion. An unrelated
method with a different name/signature is not a movement capability. The existing
catalog-owned backend binding discovers the exact compiled callback once. Loaded
catalog scripts must remain unchanged during a World, as for existing backends.

SDK-owned input checks and full frame/lifecycle checks run before entry and after
return. Position, velocity and recovery must be finite. A sticky frame error or
source/provider retirement rejects publication, even if the game catches a query
failure and returns finite values. Same-query reentry fails with
`SYNC_COLLISION_QUERY_REENTRANT`. Frames remain borrowed until the enclosing
simulation callback closes. This whole movement is one game callback; its internal
math is not a sequence of separate public SDK trace results. Existing public
trace result validation and arbitrary scripted-target query behavior are unchanged.

The SDK uses `frame.delta` and prepares the full prediction collision projection.
A game with an existing lazy wall-only dash path can keep that path and opt in for
ordinary movement. Do not move synchronization, recovery or tick scheduling into
the backend. This API adds no packets and no default callback to the base backend.
Changing a game's backend code still changes its catalog compatibility identity;
update both game ends together before using the new callback.

Nonfinite or malformed movement inputs fail with `SYNC_PHYSICS_QUERY_FAILED`.
Malformed or nonfinite callback results fail with `SYNC_COLLISION_RESULT_INVALID`.

### Standard walking characters in a deep overlap

If bounded separation cannot clear a walking character's starting collider,
`PlayerMotion3D` holds that character at its input position with zero velocity
for the tick. It tries movement again on the next tick. Calling `step.physics.move_3d(...)` directly still reports the overlap error.
