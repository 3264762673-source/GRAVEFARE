# Simulation recipes

> **Experimental:** the Typed API requires explicit setup. New composed 3D Players
> use Typed simulation with rollback prediction; the neutral 2D World template
> retains its minimal MoveSync callbacks. SDK upgrades do not migrate existing
> scenes or models. See [synchronization choices](character.md#choose-synchronization)
> and the [Typed setup](simulation.md).

Start with the runnable [typed simulation example](simulation.md). These recipes
modify its game files; session entry, lifecycle, networking and catalog assembly
remain SDK-owned.

## A jump or ability

Declare an inner `Jump extends SimAction` in the player model. Handle it in
`apply_command(state, command, step) -> Error`. Check grounded/cooldown State,
return a normal rejection when illegal, otherwise change State. The same handler
runs for authoritative application and owner replay. In the client binding,
queue one action on the press edge and inspect the enqueue result.

For a dash or stun, put remaining time and direction in State. The next
`simulate()` call must reproduce the same movement after a restore. A mutable
Node property that is not captured in State cannot be replayed correctly.

## A bot without a fake Player

The [Bot scene](examples/simulation/Bot.tscn) uses the same model and Controls as
the Character, with the Server movement preset. The authoritative
[world rules](examples/simulation/world_rules.gd) create it through
`server.spawn("main", scene, state)`. Await the operation, inspect `ok`,
and retain its `EntityRef`. Feed semantic Controls with
`server.set_controls(reference, controls)`. AI does not need InputMap or an RPC.

`server.entity_state(reference)` gives a detached view for decisions; null means
the current entity is unavailable. Never infer permission from a retained ID.

To make another NPC kind, duplicate the standalone Bot scene, change its model
or appearance, and let normal import validate it. See the quickstart's
[authoring repairs](simulation.md#repair-an-authoring-error) if copied metadata
is ambiguous.

## A projectile and confirmed hit

The player model's Fire action captures a world-space aim direction on the press
edge. Its handler checks cooldown and derives the muzzle from canonical State.
Only the server calls `step.spawn(PROJECTILE_SCENE, initial_state)`.

The [projectile model](examples/simulation/projectile_model.gd) sweeps from its
current position to its next position. No hit advances it. A hit stages a shared
typed [Damage command](examples/simulation/damage.gd), an optional Impact event,
and despawn. Every enqueue result is checked. Scenery has `hit == true` and
`entity == null`; a null query result means failure, not empty space.

The target decides whether Damage is supported and allowed. An invulnerable,
already dead or nondamageable target can reject it without undoing contact or
projectile cleanup. The target emits Damaged only after changing health. Impact
means contact, not a successful reward or kill. Durable rewards belong in server
game rules and Storage, not transient visual effects.

## A door with no simulation loop

The [door model](examples/simulation/door_model.gd) has State.open, a SetOpen
command and `collision_enabled(state) -> bool`. It needs no empty `simulate()`.
The authoritative world rules submit `server.command(reference, command)` and
inspect its result. SetOpen is a SimCommand, so clients cannot queue it as a
SimAction to bypass permission checks.

The example uses a package-prefixed model alias so a game's global Door class
does not change the type resolved by its State cast.

The SDK changes query collision from canonical State. The
[door view](examples/simulation/door_view.gd) reads `presented_state()` to move the
mesh; it never toggles the query collider. Commands accepted before simulation
affect that tick's frozen query world. Commands derived during simulation affect
the next tick's queries.

A command that changes staged State and then returns an error publishes neither
that change nor a successful result. For example, a refused Close must leave an
already open door traversable. Late joiners receive its committed State; the game
does not send a second collision flag or a special late-join RPC.

## A map with a view radius

On the server, add the two optional settings to your existing startup call.
For a typed companion spawned by the server, pass the current Character's
EntityRef as the fourth argument. No distance loop or client-side hide list is needed.

```gdscript
@export var player_scene: PackedScene
var server: SessionServer

func _ready() -> void:
    server = SessionServer.start(self, {
        "player_scene": player_scene, "main_view_radius": 60.0, "main_view_margin": 5.0
    })

func spawn_pet(pet_scene: PackedScene, initial: SimState, character: EntityRef) -> EntityResult:
    return await server.spawn("main", pet_scene, initial, character).wait_for_result()
```

Without a radius, the whole map stays visible. Use a positive radius and a
finite margin from zero (default) to strictly below that radius. In this
example a new pair enters at 55 units and stays visible through 60. Include
camera reach and collision distances inside the entry range. Explicit
interest overrides still take precedence. Map queries and Character replication
use the same decision for each direction. Changing interest inside an entry
or exit callback takes effect at the next map boundary. Invalid options or a finite radius
without a declared Character position fail startup with `SESSION_SERVER_CONFIG_INVALID`.
Keep the SDK-owned main map. Do not reopen it with `open_map()`.

The optional anchor must identify a live Character on this map at commit.
Check the returned result (a stale or non-Character anchor gives `SYNC_ENTITY_STALE`).
Followers have separate view periods, remain server-controlled and share
their Character's audience at the next visibility boundary. They stay hidden
after its retirement. Despawn them and spawn replacements for a new Character.
Omit the argument for independently visible entities. Visibility changes
do not remove session members. Client nodes can arrive on different frames.

For a separate map opened by the existing SessionServer, in server-side
`examples/simulation/world_rules.gd`, retain the existing `server` field and add:

```gdscript
const FIELD := preload("Map.tscn")

func open_field() -> Error:
    var content := FIELD.instantiate()
    var error := server.open_map("field", content, {"view_radius": 12.0})
    if error != OK:
        content.free()
    return error

func enter_field(peer_id: int) -> void:
    var result := await server.transfer(peer_id, "field", {
        "position": Vector3(0.0, 1.0, 3.0),
    }).wait_for_result()
    if not result.ok:
        push_warning(result.code + ": " + result.message())
```

Call `open_field()` once from `start()` and check its Error before using the map.
Call `enter_field()` from an authoritative game rule, such as a portal accepting
an admitted player's peer ID. Spawn field Bots/projectiles with `"field"` instead
of `"main"`; scene kinds, Controls and model callbacks do not change.

In the continuous example's client-side `examples/simulation/main.gd`, connect
`session.transfer_started.connect(_load_field)` in `join()` after `super.join()`
succeeds. The match example uses its existing `GameSession.instance()` handle
when the Match starts. Both use the same loader:

```gdscript
const FIELD := preload("Map.tscn")

func _load_field(transfer: MapTransfer) -> void:
    if not transfer.scene_required:
        return
    if transfer.map_name == "field":
        transfer.ready(FIELD.instantiate())
    else:
        transfer.fail("unknown_map")
```

The SDK owns movement into the map and retires the old Character binding.
Observe two players moving apart: remote entities leave the view and return with
a new baseline when nearby again; membership does not change. In 3D, distance
uses canonical State.position on XZ, never the camera or interpolated mesh.
A visible projectile can produce an Impact even if its shooter is outside view.
If necessary collision dependencies are outside the authorized view, owner
query-dependent prediction pauses while controls and authoritative display continue; the SDK
does not reveal hidden colliders to preserve prediction. Read
[map routing](map-shards.md) only when also adding persistent or cross-runtime maps.

## Await typed work or cancel its observation

Use the existing server handle and the example's typed model:

```gdscript
const Model := preload("player_model.gd")
const BOT := preload("Bot.tscn")

func create_bot(server: SessionServer) -> EntityRef:
    var result := await server.spawn("main", BOT, Model.State.new()).wait_for_result()
    if not result.ok:
        push_warning(result.code + ": " + result.message())
        return null
    print("Committed at tick ", result.applied_tick)
    return result.entity
```

The inferred result is `EntityResult`; no cast or envelope parsing is needed.
`server.command()` and `server.despawn()` return the same typed operation.
Retain the operation only if the caller needs to cancel waiting:

```gdscript
var observation := server.command(door_reference, open_command)
observation.cancel()
var result := await observation.wait_for_result()
assert(not result.ok and result.code == "SYNC_OBSERVATION_CANCELLED")
```

Cancellation ends this local observation, not accepted authority work. The door
may still open. Do not infer rollback from a canceled UI task; read current
replicated State. Runtime retirement or a stale target also yields an explicit
failure with no applied tick.

## UI, effects and retained targets

Optional `GameSession.event_received` can play an impact effect from the event's
position even when the projectile has already disappeared. `event_committed` on
SessionServer observes committed authority facts. Neither callback should be
required to apply damage or destroy entities.

The runnable [impact effect](examples/simulation/impact_effects.gd) binds a
GameSession and turns each received Impact into a short-lived mesh. The match
example obtains that public session with `GameSession.instance()` when its Match
starts. The helper owns only the visual animation: no network clock, event queue,
duplicate cache or source-Node lookup is needed. `--zero-business-signals` disables
the subscription while retaining the same simulation and recovery paths.

Read detached `EntitySync.presented_state()` for health bars and animation.
Keep animation-only values outside the model. If State or UI retains an
EntityRef, compare it with `reference.equals(other)`: equality includes runtime,
map and incarnation. Native `==` compares objects. Value equality does not mean
an entity is still alive, visible or writable.

## Persistence and map changes

### Confirm a one-time achievement

This optional server rule records the first hit a player survives. It is separate
from damage: the model has already committed health before the handler runs.
Complete the [Storage prerequisites](storage.md) before enabling it.
In `examples/simulation/world_rules.gd`, connect
`server.event_committed.connect(_on_committed)` in `start()` and add:

```gdscript
func _on_committed(event: SimEvent) -> void:
    if not _running or not event is Model.Damaged or event.remaining_health <= 0:
        return
    for peer_id: int in MoveSync.all():
        var binding := EntitySync.find_on(MoveSync.of(peer_id))
        if binding != null and binding.reference != null and binding.reference.equals(event.source):
            var player := server.player_for_peer(peer_id)
            if player != null:
                _save_first_hit(player, event.event_id)
            return

func _save_first_hit(player: GamePlayer, event_id: String) -> void:
    var store := player.get_store("first_survived_hit")
    var result: SdkStorageResult = await store.update(func(record: SdkStorageRecord) -> Variant:
        # A single permanent achievement is bounded and never awarded twice.
        # Preserve existing records, including unsupported schemas.
        if record.found:
            return null
        return {"schema": 1, "event_id": event_id}
    )
    if not _running:
        return # Accepted writes remain owned by the SDK's save-aware shutdown.
    if not result.ok and result.error.code == "OUTCOME_UNKNOWN":
        result = await store.resolve_write()
        if not _running:
            return
    if not result.ok:
        push_warning(result.error.code + ": achievement save is unconfirmed")
        return
    if result.cancelled:
        return # No new award or write; existing data was preserved.
    print("First survived hit saved for ", player.display_name)
```

The Player Store uses the verified server account, not the client-supplied name
or a peer ID as a save key. Duplicate callbacks and later hits find the persisted
record and cannot award again. This game deliberately grants one achievement per
account in the game; it does not automatically isolate Worlds/maps. For repeated
rewards, define a bounded business ledger and retention policy instead of deleting
old event IDs from an unbounded deduplication map.

Only report success after the typed save result confirms it. An unresolved write
stays pending; do not create another reward to compensate. A committed SimEvent
is transient and is not a durable outbox: a crash before its Storage write can
lose this optional achievement. Games needing crash-recoverable rewards require
an explicit persistent business protocol. Keep the existing save-aware shutdown
and [Storage result handling](storage.md#confirm-the-result); never await Storage
inside `simulate()` or `apply_command()`.

### Restore the Character's game data

The experimental test fixture disables only the continuous template's optional 2D placeholder
save adapter, because it is not a schema for this 3D game. The default template's
save behavior is unchanged. Add a game-owned typed WorldPersistence adapter when
the game needs account progress, following [World persistence](world-persistence.md)
and [Storage](storage.md). Keep storage requests out of model callbacks. Never
copy backend Visit or keepalive handling into gameplay.

Map transfer and reconnect retire old entity/controller bindings. The SDK owns
their queues, baselines and recovery; games do not resubmit old action presses.
Use the existing [map entry](map-shards.md) contract for map routing, and include
every simulation-dependent field when defining a persistent checkpoint schema.
