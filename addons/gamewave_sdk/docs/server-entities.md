# Server-owned entities

Use a server entity for a moving NPC, monster, bot or drop. It has no player
account, input stream or predicted movement. The server runs its behavior;
clients receive map-scoped snapshots and interpolate its pose. Games retain AI,
combat, health, rewards and persistence rules.

This page describes the `entity_scenes` registry for a Player that uses legacy
`_move_*` callbacks. A session uses one synchronization model. If the Player
scene has an EntitySync binding, a non-empty `entity_scenes` makes MoveSync
refuse to start on that endpoint (`ERR_INVALID_PARAMETER`, with a `sync` error in
the log), and the session does not become ready. Give each server entity its
own EntitySync binding, generate the simulation catalog and create it with
`SessionServer.spawn`, as in
[a bot without a fake Player](simulation-recipes.md#a-bot-without-a-fake-player).
Typed `spawn` requires an EntitySync Player, so legacy server entities cannot
precede or follow the Player migration: migrate them in the same change. See
[migrating a legacy Character game](character.md#migrate-a-legacy-character-game).

## Declare a scene on both ends

In the entity scene's root script (2D and 3D are supported):

```gdscript
extends Node3D

var velocity := Vector3.ZERO

func _move_state() -> Array[String]:
    return ["position", "velocity"]

func _server_tick(delta: float) -> void:
    # Server only. AI and world queries are allowed here.
    position += velocity * delta
```

`_move_state` declares finite transform properties. Optional `_move_data` declares
movement inputs owned by the server, such as an animation phase used by movement;
it uses the same typed declaration rules as Character movement data and is not
interpolated. Health, score and inventory stay in game messages/Storage. A body
must not declare `_move_input` or `_move_tick`. A Character must not declare
`_server_tick`. Share ordinary movement functions when a bot and player need the
same motor.

Legacy Rollback players can share a session with these server entities. The
player's `_move_tick`, accepted `SessionServer.set_movement_data` writes and
respawn initial data remain SDK-owned simulation writes; they must not trigger
an outside-write warning. Direct assignments to a player's declared movement
data outside simulation still warn in debug builds. No game-side baseline reset
or private SDK call is needed.

In the project's server bootstrap (`SessionServer.start`, loaded dynamically in
a shared entry per [session.md](session.md#keep-client-startup-independent-of-server-implementations))
and client session entry, pass the same kind registry together with the existing
player scene:

```gdscript
const KINDS := {&"slime": preload("res://game/slime.tscn")}

# Server bootstrap (in a server-only script or the dedicated-server branch; see session.md)
var server: Node = load("res://addons/gamewave_sdk/session/session_server.gd").start(self, {
    "player_scene": PLAYER_SCENE,
    "entity_scenes": KINDS,
})
server.listening.connect(func() -> void:
    var id: int = server.spawn_entity("main", &"slime", {"position": Vector3(4, 0, 9)})
    if id == 0:
        push_error("Slime spawn was rejected"))

# Client entry
var session := GameSession.start(self, {
    "player_scene": PLAYER_SCENE,
    "entity_scenes": KINDS,
})
session.entity_added.connect(func(id: int, node: Node, kind: StringName) -> void:
    if kind == &"slime":
        # Bind game presentation here. The pose is already current.
        print("Slime entered view: ", id))
session.entity_removed.connect(func(id: int, kind: StringName) -> void:
    if kind == &"slime": print("Slime left view: ", id))
```

Assigned Match games cannot use server entities: `Match` starts its own `GameSession`
without `entity_scenes`, so the client cannot declare the kinds. Use game messages
([MoveSync guide](../move_sync/README.md#server-entities-and-game-messages)) there.

Maps opened by the game must exist before spawning. `character` is a reserved
kind. A non-empty registry participates in the synchronized-object fingerprint;
client and server must declare matching kinds, movement fields and input schemas.
A game with no kinds and no Character movement data retains its original spawn
wire format. This is a protocol capability check, not a release equality check.

Entity decisions such as target selection and pathfinding run on the server and
grow with the number of entities; keep them out of the per-tick callbacks and
bound the work of each callback as described in [Server work budget](server-work.md).
Also measure the cumulative work of all callbacks in one host frame: a
per-callback limit alone does not establish a frame budget.

## Lifetime and failures

- `spawn_entity(map, kind, initial_state) -> int` returns a runtime-local ID, or
  `0` for a stopped server, closing/unknown map, unknown kind or invalid state.
  It reserves an ID immediately. Inside a simulation tick the node is created at
  the lifecycle boundary; `server.entity(id)` is null until then. A map closing
  before that boundary cancels the queued spawn.
- `server.entity(id)` / `session.entity(id)` returns the currently announced body
  or null. Never retain the node across removal, transfer, stop or reconnect.
- `server.despawn_entity(id) -> Error` also cancels a pending spawn. It retires the
  lookup at the boundary; clients receive removal through normal replication.
  Use this method rather than freeing an SDK-owned body yourself.
- A body belongs to one map for its lifetime. Closing that map removes its bodies.
  Cross-map movement is a despawn plus a new spawn. IDs are never reused within
  a process; save game identity separately rather than persisting this ID.
- `entity_added` and `entity_removed` report Characters too, using kind
  `character`. Existing player/Character signals and `MoveSync.all()` continue
  to report players only. `MoveSync.is_server_entity(id)` classifies IDs from this
  legacy path. For opt-in EntitySync scenes, use the shared signal's kind and
  the binding's scoped reference, as described in [typed simulation](simulation-api.md).
- `_server_tick` runs once per fresh network tick after Character simulation.
  Rollback replays never repeat server AI. Clients do not simulate these bodies.
  Both legacy movement modes (`snapshot` and `rollback`) use the snapshot
  interpolation path for these bodies.

## Visibility and one-off events

Use the existing `server.map_aoi(map)` for radius visibility, ALWAYS/NEVER
interest overrides and `publish(id, event, payload)`. Observers are players;
server bodies do not consume the map's 64 player slots. Finite-radius body
queries use a horizontal spatial grid. A new view starts with current state;
late state and events are fenced by body generation and view period.

Clients receive only bodies in their current map and AOI. An event is transient:
use an ordinary game snapshot for lasting values a late joiner must see. In a
rollback game the predicted player and interpolated body represent different
times, so combat/contact decisions belong to the authoritative server.

Bodies currently send full declared state at the network tick rate. There is no
per-kind rate control or changed-only encoding. Measure actual server tick time
and bandwidth before selecting a production population. AOI correctness tests
with 128 bodies are not a production capacity claim.
