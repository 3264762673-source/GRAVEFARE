# MoveSync

MoveSync provides movement synchronization through client prediction/server
rollback or authoritative snapshot interpolation. A Character may also declare
movement data (stamina, cooldowns, press cursors) that rolls back with it.
Health, ammunition and score belong to game-specific messages. It is disabled by
default; all three templates enable it in rollback mode in `project.godot`
(`move_sync/enabled=true`, `move_sync/mode="rollback"`). Section "Synchronized objects" says where each kind of object belongs.

## Usage

The character defines state, input and deterministic movement:

```gdscript
extends Node3D
const SPEED := 4.2

func _move_state() -> Array[String]:
    return ["position"]

func _move_input() -> Dictionary:
    return {"move": Vector2.ZERO}

func _move_input_constraints() -> Dictionary:
    return {"move": {"max_length": 1.0}}

func _move_tick(delta: float, input: Dictionary) -> void:
    # Both sides execute and may replay this callback. Use deterministic state/input.
    position += Vector3(input.move.x, 0.0, input.move.y) * SPEED * delta
```

Initialize from `multiplayer_peer_installed` (Platform integration) or
`peer_installed` (direct transport), subscribing before connection starts:

```gdscript
func _on_peer_installed(_peer: MultiplayerPeer) -> void:
    var sync := MoveSync.start(self, preload("res://player.tscn"))
    if sync == null:
        return # Disabled or rejected; inspect configuration/startup diagnostics.
    sync.character_added.connect(_on_character_added)

# Each frame, after gameplay is enabled by authoritative game messages:
MoveSync.set_input({"move": stick})
```

`set_input()` keeps the value you last set; the SDK samples it once per network
tick (30 Hz by default), not once per frame. The sample is taken when
`NetworkTime` starts a tick loop in its own `_process` (`_physics_process` with
netfox's `sync_to_physics`); as an autoload it runs before the game's nodes in
that frame, so a value set in `_process` is sampled on a later frame and a key
held for one frame can be overwritten before any sample.
Do not depend on frame timing: send held keys as booleans and one-shot movement
actions with the counter pattern of "Movement data and one-shot inputs".

Early initialization does not permit early RPCs. Snapshot input and RTT pings
wait for a connected peer and the client's server route; neither an offline
placeholder nor a connecting peer can send them. Server admission remains a
separate authoritative gate.

Inputs support bool/int/float/Vector2/Vector3/Vector4, with matching declared types
and finite float components. Optional constraints add scalar `min/max` or vector
`max_length`. Snapshot mode rejects incomplete, extra or invalid fields as one
packet. Rollback dynamic property writes share value validation.
Snapshot input sequence must strictly increase per connection; invalid input does
not consume it, and leaving clears ownership. Rollback uses netfox tick/history
ordering instead of that additional sequence.

Snapshot state identifies entities by `(peer_id, entity_generation)`; the client
checks the live generation before writing sampled state. Rollback input/state/ack
RPCs also carry generation through the fixed `/root/MoveSync/RollbackRPC` endpoint.
Late packets after despawn/reuse cannot target a replacement entity. The server
authenticates input ownership before relaying it across clients. These internal
wire contracts require coordinated client/server SDK updates and the matching
SDK rollback transmitter and stable router; the public MoveSync methods remain unchanged.

MoveSync installs SDK-owned indexed property histories and a rollback transmitter
before the netfox synchronizer enters the tree. Standalone netfox retains its
original dictionary history and immediate publication. Games need no factory,
new setting or replacement node.
The SDK subclass directly overrides the existing send and full/diff receive
entries while reusing netfox's encoders and configuration. No publication or
recovery extension hooks are added to the vendored transmitter.
Before decoding state, the SDK checks that the remote peer owns configured
state properties. Rejected peers cannot alter decoder versions, confirmation or
acknowledgements. An accepted unchanged delta retains its own snapshot before
its tick can be acknowledged and used as a later exact delta baseline.

On a native ENet client the first accepted full state for each Character
is acknowledged immediately. Successive reliable full-state acknowledgements
can advance by four state ticks at a time. One pending baseline may be
acknowledged after four local ticks even if updates stop. A new link or
view starts fresh. On the authority, a full or delta acknowledgement can
advance the observer's baseline only to a newer retained snapshot for that
Character and view. Input acknowledgements and transport ACKs are unchanged.

After three consecutive local ENet drops the next four ordinary packets
can also cover the preceding sample in case it was lost in transit.
Overlapping bursts retain the earlier start. When confirmed state trails
the simulation by eight ticks or more, input history can extend back to
that state without shortening a local repair. Each Character starts a
playable run with 800 bytes and earns 24 per subsequent input tick.
Only extra field values selected because of state lag spend this credit.
The ordinary pool holds 800 bytes. Up to eight unused refills (192 bytes)
can carry over for recent actions costing at least 24 bytes per sample.
Such inputs defer repeated held prefixes during lag. A new run clears
the carry. Neither the initial credit nor the per-packet limit increases.

When changes compete, the sender prefers the oldest affordable change
within the latest ten ticks and includes all newer samples. A single
change can still reach farther back. A funded overlapping local repair
can include the full history. The sender remembers omitted samples for
a bounded retry after catch-up. A short gap can still exceed the available
credit, packet size or replay horizon, particularly with wide inputs.
An existing
recovery request can reuse that tick's reservation. The sender reads only
consecutive recorded inputs for this Character and link. Each extension
is limited to 40 ticks and 800 bytes of encoded field values. Wide schemas
keep at least their normal redundancy. Tick jumps, a new link, a closed
local gameplay gate or a reset discard the window. The RPC format, targets
and delivery modes stay the same. The hint does not acknowledge receipt or prove network delivery.
WebRTC and opaque peers retain the ordinary window.

In rollback mode, MoveSync records every re-simulated tick but sends only the
latest confirmed Character state at the end of each network tick loop. This
prevents replay work from flooding observers with superseded states. No additional
game setup is needed; retained history and generation/AOI checks remain active.
If ordinary rollback state stops advancing for half the configured history
window, the SDK requests a reliable full baseline. Requests include only the
client's owned redundant input, so the authority can resume confirmation even
when unreliable input is stalled. Requests are limited to one per Character per
250 ms; the next confirmed state answers each requester once. Expired packets
are discarded before decoding, and a missing diff baseline also requests a full
state. These recovery RPCs require matching client/server SDK revisions. They
do not extend history or guarantee recovery during a stalled process or broken
reliable connection; application readiness and connection errors remain visible.
A late-joining Character establishes its baseline from the first accepted
authoritative state, including one behind its local clock. Subsequent reordered
updates cannot move that confirmed cursor backwards; a reset starts a new baseline.

| Client rollback input target | Server receives input | Other clients receive input |
| --- | --- | --- |
| `0` | Yes | All other clients |
| `1` | Yes, direct RPC | None |
| `-1` | No | All other clients |
| `-peer_id` | Yes, except `-1` | Exclude the named client and original sender |
| Online other client ID | No | Named client only |
| Own/offline positive ID | No | None |
| Offline negative ID | Yes | Same as broadcast |

`rollback_relay_targets_test.gd` exercises the matrix with real ENet and rejects
forged owners. The mixed runner's `--mode rollback --kick --browser --input-target server`
exercises direct server input with real netfox/Chrome/ENet. That test configuration
disables input broadcast; production defaults keep prediction/broadcast enabled.

## Synchronized objects

Use these names with exactly these meanings:

| Name | What it is | Where it lives |
| --- | --- | --- |
| Player | Game-owned player entity/model; `GamePlayer` separately denotes the verified server identity handle | `player_scene` / platform admission |
| Character | Optional visual avatar attached to a game Player | Player3D and Character; movement belongs to the Player model and EntitySync |
| Server entity | NPC, monster, bot, moving drop: moves, no player controls it | `SessionServer.spawn_entity/entity/despawn_entity`; server-only behavior, snapshots and map/AOI visibility |
| World state | Lasting, server-held, not saved per account: door, chest, block; match phase and score; a player's health, ammunition or team in this match | Game messages |
| Event | Hit, explosion, sound cue: happens once | `MapAoi.publish()` when about an entity, else game messages |
| Player data | Saved per account: inventory, level, save | `GamePlayer` data, Storage |
| Not synchronized | Data both builds ship (configuration, a fixed map), local presentation | Nothing to send |

The same value can fall in two categories in two games: health saved with the
player's record is player data, health that resets every match is world state.
Each category can go to everyone, to players near the object (AOI) or to one
player only; MoveSync state and data go to every observer, so a value only its
owner may see (ammunition) is a game message.

For legacy game-owned `_move_*` scenes, values are placed by whether movement reads them: position,
rotation and velocity go in `_move_state()`; other values movement reads go in
`_move_data()`, whether movement rules change them (stamina, a dash cooldown, a
press cursor) or the server decides them from other rules and writes them with
`set_movement_data()` ("movement locked", dead, match ended); health,
ammunition, items and score are not read by movement and go through game
messages. The optional Player3D replicates life, visual actions and appearance;
CharacterEquipment follows that appearance. On the lifecycle component use use `die()`, `respawn()`, `play_action()` and `set_appearance()` for
those, not `_move_data()`.

"Actor" in World persistence and the character module means a Character
instance; never call a server entity an actor or a player. Existing public names
(`player_added`, `character_added`, `entity_event`, ...) map to these terms.

Games initialized before this SDK version keep their old copy of the template
`AGENTS.md`; `gamewave sdk update` does not change it. Copy the
"Synchronized objects" rule from the current template into the game's
`AGENTS.md`.

## Where a Character's values go, and what `_move_tick` may do

`_move_tick(delta, input)` is a step function the SDK re-runs: rollback replays
past ticks when a server state or a late input arrives, and the deprecated snapshot
prediction replays inputs newer than the server's `input_ack`. In rollback mode it runs on the
server, the owning client and every client that currently sees the Character, and
any of them may re-run a tick. In snapshot mode only the server runs it, plus the
owner while the deprecated `snapshot_prediction` is on; remote Characters are interpolated. The same state, data and
input must always produce the same result. Ask three questions of every value a
Character has (client and server share the Character root script, for example
`game/player.gd`):

1. **Does `_move_tick` read it?** If not, it is not MoveSync's. Health,
   ammunition, score and lap count are game messages; wheel spin or an engine
   sound is presentation computed from synchronized values.
2. **Where does its value come from?**
3. **Must other players see it change smoothly?** Only `_move_state()` is
   interpolated; `_move_data()` changes in whole ticks. Show a smooth value from
   interpolated state, for example orient a visual child from `velocity`.

| Source of the value | Put it in |
| --- | --- |
| The player's intent at this tick | `_move_input()`: held key = bool, stick = Vector2, one-shot press = counter |
| `_move_tick` computes it; position, rotation, velocity | `_move_state()` |
| `_move_tick` computes it; anything else (timer, charge, phase, anchor point, press cursor) | `_move_data()` |
| A rule outside this Character decides it (contact, death, match phase, teleport) | `_move_data()`, written by the server with `set_movement_data()` |
| Both builds ship it identically (tuning constant, fixed map) | Nothing; read it directly |

A body that turns past half a circle (flip, roll, loop) declares `quaternion`,
not `rotation`. Rollback interpolates `rotation` component by component with
`lerpf` (`third_party/netfox/interpolators.gd`), so a step from 3.1 to -3.1
swings the long way; snapshot mode takes the shortest path per Euler component
(`interpolation/snapshot_interpolation/snapshot_buffer.gd`), which still
depends on how the angles are written. `quaternion` uses `slerp()` in both modes.

Constraints inside `_move_tick`:

- Read `input` as a complete dictionary: the SDK passes every field declared by
  `_move_input()` on every call, in both modes. The input node starts from the declared
  defaults and a snapshot or rollback packet that lacks a declared field, or has an
  undeclared one, is rejected whole (`move_sync_input.gd` `setup`, `apply`,
  `packet_error`); `set_input()` merges into a pending dictionary that starts from the
  defaults (`move_sync_runtime.gd`). So `input.dash_presses` needs no `.get()`. A test
  that calls `_move_tick` directly must pass the same shape, for example
  `character._move_tick(delta, character._move_input())`, not `{}`.
- Count time in ticks (`int` fields in `_move_data()`), as the dash cooldown
  below does. Do not drive movement with `Timer`, `Tween`, `AnimationPlayer`,
  `await` or wall-clock time, and do not call unseeded `randf()`.
- Do not move a `RigidBody2D`, `RigidBody3D` or `VehicleBody3D` from it. A replay restores
  only the declared state and data, not the engine's body state. Use a
  `CharacterBody2D/3D` or a plain node.
- `move_and_slide()` is fine when velocity is scaled by
  `NetworkTime.physics_factor` around the call, because it integrates with the
  engine frame delta. A legacy game-owned motor must multiply velocity by the
  factor before the call and divide it afterward. Typed PlayerMotion3D instead
  passes the simulation delta to its physics query.
- Read only the Character's own state, data and input, and world data both ends
  hold the same way. Contact with other entities is decided by the server.
- Start no sound, particles or message from it: a replay would start them again.
  Presentation reacts when it sees state or data change.

Self-check: replaying one tick from the same saved state, data and input must
give an identical result, and running it twice must not change anything outside
the Character.

### Replay checks

Run the static replay check from the project root after changing a Character
script:

```bash
godot --headless --path . --script res://addons/gamewave_sdk/tools/check_replay.gd
```

It reads the project's scripts as text (no import, no autoload). Every script
outside `res://addons/` that declares `_move_tick` is checked, together with the
methods `_move_tick` calls by name in the same script and its game-owned base
scripts. Each finding is a `REPLAY_CHECK <severity> <path>:<line> <api> - <reason>`
line, followed by one `REPLAY_CHECK_RESULT` summary; add `-- --json` for a
`REPLAY_CHECK_JSON` line. The mode is MoveSync's: `-- --move-sync-mode=` takes
precedence over `platform_sdk/move_sync/mode`.

| Finding | APIs | Severity |
| --- | --- | --- |
| Hard-forbidden | `Time`, `OS` ticks, unseeded `randf()`/`randi()`/`randomize()`, `add_child()`/`remove_child()`/`queue_free()`, signal `emit()`, `rpc()`, `play()` | Error (exit code 1) in rollback mode with `platform_sdk/move_sync/strict_replay_checks=true`, otherwise a warning |
| Replace | `move_and_slide()`, `CharacterBody` caches, frame delta and frame counts, `physics_factor` | Warning |
| One-end branch | `is_server()`, `is_multiplayer_authority()`, `get_unique_id()` | Hint: valid only to apply server state at a deterministic tick, as the template's restore does |
| Uncovered | `call()`, `callv()`, `call_deferred()`, `Callable()` | Not followed; check the target by hand |

New projects (the `godot-session` template and `setup_first_3d.py`) enable strict
checks; a project without the setting keeps warnings only. The check cannot see
state that exists only on the server or unsynchronized singletons, and does not
replace a test that replays ticks. At run time, calling
`network_physics_factor()` during a rollback re-simulation logs one warning.

## Movement data and one-shot inputs

`_move_data()` lists script variables of the Character root. They are replicated
and rolled back with `_move_state()` but never interpolated. Each must have a
static type (`var dash_cooldown := 0`, `var charge := 0.0`): bool, int, float, Vector2/3/4
with finite values; at most 16 fields; no transform property; `generation` and `period` are
reserved.

A one-shot action that moves the Character (dash, jump that must not be lost) is
an increasing counter input consumed against a `_move_data()` cursor:

```gdscript
const DASH_BACKLOG := 4                  # K: most presses kept pending
const DASH_COOLDOWN_TICKS := 30          # 1 s at 30 Hz; count ticks, not float seconds
const DASH_DISTANCE := 128.0
var dash_seen := 0                       # cursor: presses consumed so far
var dash_cooldown := 0                   # ticks left

func _move_input() -> Dictionary:
    return {"move": Vector2.ZERO, "dash_presses": 0}

func _move_data() -> Array[String]:
    return ["dash_seen", "dash_cooldown"]

func _move_tick(_delta: float, input: Dictionary) -> void:
    dash_cooldown = maxi(dash_cooldown - 1, 0)
    var presses: int = input.dash_presses
    if presses > dash_seen:                                      # only a larger count
        dash_seen = maxi(dash_seen, presses - DASH_BACKLOG) + 1  # one per tick; merge beyond K
        var direction: Vector2 = input.move
        # Design choice of this example: the press is consumed even when the
        # dash cannot run (cooldown, no direction); the player must press again.
        if dash_cooldown == 0 and direction != Vector2.ZERO:
            position += direction.normalized() * DASH_DISTANCE   # your movement rule
            dash_cooldown = DASH_COOLDOWN_TICKS

# Client
func _on_character_added(peer_id: int, character: Node) -> void:
    if peer_id == multiplayer.get_unique_id():
        _dash_presses = character.dash_seen  # start from the new Character's cursor

func _unhandled_input(event: InputEvent) -> void:
    if event.is_action_pressed("dash") and not event.is_echo():
        _dash_presses += 1

func _process(_delta: float) -> void:
    MoveSync.set_input({"move": stick(), "dash_presses": _dash_presses})
```

This dash moves `position` in a single tick, and every end interpolates
`_move_state()`, so remote and local bodies show it as a fast slide over about one
tick, like the teleport below. For a dash that is visible for several ticks, store
the remaining dash ticks in `_move_data()` and move a fixed step per tick.

To keep a press pending until the dash can run, advance the cursor only inside the
`if` that runs it. A pending press then never expires by itself: one pressed with no
direction runs when the player later gives one (only the backlog limit K drops old
presses). Choose the behavior the game wants; the counter and the cursor work for both.

Rules:

- Only one-shot actions that move the Character use counters. An action that
  does not move it (attack, use an item, take damage) is a game message to the
  server (see "Server entities and game messages today").
- The SDK guarantees that the latest counter reaches the server; it does not
  deliver every intermediate value. Consuming once per tick with a backlog of
  K = 4 (about 133 ms at 30 Hz) executes every press while at most K are pending.
  Presses beyond K merge and do not execute; a press consumed during a cooldown
  does not execute either.
- Test only `presses > cursor`; never loop over the difference within one tick.
- Count cooldowns in ticks (int). A float cooldown decremented by `delta` leaves
  rounding residue, and an exact `== 0.0` test then waits one tick too long.
- While gameplay input is blocked (settings panel, chat), a neutral input keeps
  each counter at its current value: "no new press". It never decreases it.
- Start the client counter from the new Character's cursor in `character_added`
  (or `GameSession.player_added`). The SDK resets pending input to its declared
  defaults whenever the local Character generation changes.
- Held actions (run, crouch, a jump that repeats while held) stay booleans.
- Change data only inside `_move_tick`, or on the server with
  `SessionServer.set_movement_data(player, values)` (`MoveSync.set_data(peer_id,
  values)` without a session), called outside the rollback loop, for example from
  an `after_tick_loop` handler; inside it the call returns `ERR_UNAVAILABLE`.
  Values must have the declared type (`100.0`, not `100`, for a float). Rollback
  overwrites other writes; debug builds report them, and report a bool that
  became true and false again before the sample.
- `_move_tick` reads only its own state, input and world data both ends hold the
  same way: a map both builds ship, data the server generates once per match
  and delivers before the Character moves, or world state the server changes
  by confirmed edits (blocks); after an edit the next server state corrects a
  client that predicted with its old copy. Contact with other entities is
  decided by the server and applied with `set_movement_data()`, entity events
  or game messages.
- Data is not written to map checkpoints. `transfer(initial_state)` may set it.
- A game that declares data sends spawn data version 2 with a schema fingerprint
  of its state, data, input and input constraints. Clients and servers must run
  the same build and an SDK with this feature; a mismatch yields an inert node
  and an error naming the first differing entry. A game without data keeps the
  previous wire format.
- New composed Players use EntitySync and a game-owned Typed model with rollback
  prediction. Optional Character presentation contains no movement callback.
  See [Character](../docs/character.md#choose-synchronization) for setup and replay limits.

### Per-second rates with integer ticks

`_move_tick` runs once per network tick, `NetworkTime.tickrate` per second (a
whole number, project setting `netfox/time/tickrate`, default 30; both ends use the
same value). Keep timers and pools in integers so a threshold test is exact. A pool
that regenerates `R` points per second is stored in units of `1/tickrate` point, so
regeneration is exactly `R` units per tick for any integer tickrate:

```gdscript
const STAMINA_MAX := 100                 # points
const DASH_COST := 25                    # points
const REGEN_PER_SECOND := 10             # points per second -> 10 units per tick
var stamina_used := 0                    # units of 1/tickrate point spent; 0 is full

func _move_data() -> Array[String]:
    return ["stamina_used"]

func _move_tick(_delta: float, input: Dictionary) -> void:
    var rate := NetworkTime.tickrate
    stamina_used = maxi(stamina_used - REGEN_PER_SECOND, 0)
    var can_pay := stamina_used + DASH_COST * rate <= STAMINA_MAX * rate
    # ... spend with: stamina_used += DASH_COST * rate

# HUD (presentation only, float is fine here)
# points = float(STAMINA_MAX * NetworkTime.tickrate - character.stamina_used) / NetworkTime.tickrate
```

Store `stamina_used` (default `0`) rather than the remaining amount so the initial
value does not depend on the tickrate. For a fractional rate such as 2.5 points per
second, use units of `1/(10 * tickrate)` point: regeneration is then 25 units per
tick and the other constants are multiplied by `10 * tickrate`. A rate whose
per-tick amount is not a whole number in the chosen unit needs a finer unit; do not
fall back to `delta` accumulation.

### When a server data write takes effect

Server side, `SessionServer.set_movement_data(player, values)` (`MoveSync.set_data`)
does not change the Character at once. It records the write with the tick current at
the call (`NetworkTime.tick`) and returns `OK`. The return value covers only the call:

| Return | When |
| --- | --- |
| `OK` | The write is queued; also for an empty `values`, which queues nothing |
| `ERR_UNAVAILABLE` | Called on a client, before MoveSync starts or while it stops; called inside the rollback loop (logged as an error); no live Character for the player: offline, in a map transfer, or a `GamePlayer` handle from an earlier visit |
| `ERR_INVALID_PARAMETER` | A key that `_move_data()` does not declare, or a value of the wrong type (logged; nothing in the call is queued) |

A queued write belongs to the Character it was made for. If that Character is replaced
before the write is applied (respawn, `transfer()`, a rejoin), the write is discarded,
not carried over to the new Character: write again once the new Character exists
(`character_added` of the MoveSync runtime fires on the server too).

- **Rollback mode (default).** The write is stamped at the first tick the Character
  is simulated at or after the call, as long as netfox has recorded state for that
  tick. It sets the fields right before `_move_tick` of that tick, and it is applied
  again whenever that tick is re-simulated, so a rollback does not lose it. Called
  from an `after_tick_loop` handler, this is usually the next tick the server
  simulates; in the first ticks after a spawn it waits until netfox has recorded a
  state for the Character. The stamped write is forgotten once its tick leaves
  netfox's history.
- **Snapshot mode.** The server sets the fields before the Character's next
  `_move_tick`.
- **What a client sees.** Data fields are replicated with the Character's state, so a
  client receives the written values with the server state of the stamped tick (after
  network latency) and re-simulates from there. Client ticks predicted before that
  state arrives ran without the write; the correction can show as a small jump.
- Several writes to the same field before the stamped tick apply in call order. Send
  discrete changes (teleport, knockback) as a serial the Character consumes once, as in
  the teleport example below, not as a repeated value.

#### Knowing that a write has landed

`set_movement_data()` returns `OK` once the write is queued; there is no completion
signal, callback or query for it, and `OK` does not mean the Character has the values.
Observe it in game data: give the write a serial the server increments, and have the
Character copy the serial it has consumed into its own `_move_data()` cursor inside
`_move_tick`. The server reads the cursor from the live Character after a tick loop
(the teleport test in `examples/godot/tests/move_sync/move_sync_teleport_peer.gd` reads
`teleport_seen` this way):

```gdscript
# Character (client and server share it)
var lock_serial := 0   # written by the server
var lock_seen := 0     # set by _move_tick; proves the write was simulated
var locked := false

func _move_data() -> Array[String]:
    return ["lock_serial", "lock_seen", "locked"]

func _move_tick(delta: float, input: Dictionary) -> void:
    lock_seen = lock_serial   # the write is applied right before this call
    # ... if locked: ignore input

# Server, outside the rollback loop
_lock_serial += 1
server.set_movement_data(player, {"locked": true, "lock_serial": _lock_serial})

func _after_tick_loop() -> void:     # connected before Characters spawn
    var character: Node = server.character(player)
    if character != null and character.lock_seen >= _lock_serial:
        pass   # landed; stop waiting
```

A write that never lands leaves `lock_seen` behind the serial: the Character was
respawned (a new generation drops the pending record, and `server.character(player)`
is a new node whose data starts at its defaults) or `set_movement_data()` returned
`ERR_UNAVAILABLE`. Check its return value, and when the Character changes write again
with a new serial. A discrete effect that must happen exactly once (teleport,
knockback) is consumed against a cursor like this anyway. A client can read the same
cursor to show that the server-decided state has arrived.

### Server teleport within a map

A teleport the server decides (spawn, respawn, a trap) is movement data: a
target and a serial the server writes, and a cursor the Character advances.
Never set plain fields on the Character from outside the simulation.

```gdscript
var teleport_to := Vector3.ZERO
var teleport_serial := 0
var teleport_seen := 0

func _move_data() -> Array[String]:
    return ["teleport_to", "teleport_serial", "teleport_seen"]

func _move_tick(delta: float, input: Dictionary) -> void:
    if teleport_serial > teleport_seen:
        teleport_seen = teleport_serial
        position = teleport_to
        return
    # ... normal movement

# Server, outside the rollback loop (an after_tick_loop handler)
_serial += 1
server.set_movement_data(player, {"teleport_to": spawn, "teleport_serial": _serial})
```

The teleport happens once, at one tick, on every end, including re-simulation.
The server knows it landed when `teleport_seen` reaches the serial. Every end
interpolates `_move_state()`, so the displayed body slides across the jump for
about one tick; a same-map `transfer()` shows no slide but respawns the
Character with a new generation. In rollback mode `position` between ticks is
a display value, on the server too: read positions for rules in a
`NetworkTime.after_tick_loop` handler connected before Characters spawn, not in
`_process` (how to iterate players and Characters:
[Server rules over live Characters](../session/README.md#server-rules-over-live-characters)).

## Server entities and game messages

Use [server entities](../docs/server-entities.md) for new NPC, monster and bot
replication. Their movement, lifecycle and visibility are SDK-owned; game code
retains behavior and lasting state.

"Game messages" are ordinary Godot RPCs on a node the game owns, at the same path
on both ends. Existing custom replication remains a compatibility option; its
caller must own the following boundaries:

- **Server owns behavior.** Run the AI on the server only, for example in a
  `NetworkTime.on_tick` handler guarded by `multiplayer.is_server()`.
- **Audience.** Send to admitted players of the map: for each peer,
  `server.player_for_peer(peer)` is not null and `server.map_of(player)` is the
  entity's map. Never count raw peers.
- **Continuous state** (positions): send the full state every tick, or every few
  ticks, with `@rpc("authority", "call_remote", "unreliable_ordered")`. A late
  joiner then has everything at the next send.
- **Lasting discrete state** (an NPC's health, a door): send it reliably on
  change, and send a full copy when a client asks after `on_ready`.
- **One-off events** (a hit): a reliable RPC to the same audience, or
  `MapAoi.publish()` when the event concerns a Character.
- **Projectiles with a fixed path** (a thrown ball, no homing): a reliable start
  event with origin, direction, speed and server tick, and an end event;
  clients compute the path. A projectile that changes course is a server
  entity.
- **Owner-only state** (ammunition, an inventory): send it to that player's peer
  only.
- **Client presentation.** Push each received state into a
  `GameWaveSnapshotInterpolationBuffer` (`interpolation/snapshot_interpolation`)
  keyed by the server tick. Each frame, sample it at
  `target_tick(NetworkTime.tick, NetworkTime.tick_factor, rtt_ms)` with the RTT
  of `NetworkTimeSynchronizer`; for a smooth cursor that never moves backwards,
  advance a `presentation_clock.gd` instance towards that target, as
  `move_sync_snapshot.gd` does. Clear the buffer when the session leaves or the
  local player changes map.

## Modes and engine ownership

| Setting | Project key | Command line |
| --- | --- | --- |
| Enable | `platform_sdk/move_sync/enabled` | `--move-sync=on` |
| Mode | `platform_sdk/move_sync/mode` | `--move-sync-mode=rollback` or `snapshot` |
| Adaptive input lead (experimental, Typed clients only; default `false`) | `platform_sdk/move_sync/adaptive_input_lead` | None; read at Typed startup |
| Snapshot prediction (deprecated) | `platform_sdk/move_sync/snapshot_prediction` | `--move-sync-prediction=on/off` |

Adaptive input lead schedules inputs earlier to aim for execution at their
predicted tick, while remote presentation uses lead-free time. It is capped at
0.25 s or tighter admission/history/collision budgets and is not yet default-on.
See [Typed input lead](../docs/simulation-advanced.md#typed-input-lead) for opt-in
setup, diagnostics and limitations.

**Snapshot prediction is deprecated and will be removed.** When the local player
needs immediate response, use rollback mode instead. While either the setting or
the command line enables it, MoveSync logs one warning at start that says whether
the player script defines its own `_move_tick` (which will then stop running on
the client), and tags the session's monitoring snapshots with
`deprecated_setting` and `player_move_tick`. Prediction keeps working until the
removal.

Rollback (default) uses netfox prediction/replay. Snapshot uses authoritative
server simulation and RTT-adaptive interpolation. With
`platform_sdk/move_sync/snapshot_prediction=true`, the local Character also
predicts movement on the client: it keeps a bounded input history, restores the
newest authoritative frame at or before the received tick, and replays only
inputs newer than the server's `input_ack`. The server includes `input_ack` only
in the recipient's own entity entry. It is the last input sequence received for
that entity, not a strict per-tick consumption cursor: a server tick may apply
one of several received inputs and may reuse the last input when none arrives.
Under jitter this can still produce a one-step correction. Removing that
correction requires a per-peer input queue on the server, which would also
change input latency for clients without prediction; it is not part of this
protocol. Remote Characters still use interpolation. The option is off by
default and only affects Snapshot clients; the server remains authoritative.
The bounded prediction history is retained across tick gaps and backward clock
corrections, and is cleared on entity generation/map change or session stop. A
client talking to a server without `input_ack` logs one warning and fails closed
to authoritative Snapshot rendering instead of drifting without reconciliation.
Each reconciliation records its non-zero post-replay position delta through the
existing session correction metrics, so prediction quality can be measured
without adding a movement API.
The game's `_move_tick` must be deterministic and must not perform discrete
gameplay settlement (damage, pickups, score). Snapshot RTT replies must match
the server and current nonce, once. Updating those RPCs requires matching SDKs.

State fields and Godot types are checked before startup. Node2D supports Vector2
position/scale/velocity, float rotation and Transform2D; Node3D supports Vector3
position/scale/velocity/rotation, Quaternion, Basis and Transform3D. Continuous
fields interpolate. Type changes snap only that field; NaN/Inf and unusable
quaternions are removed. Finite singular/reflected/sheared transforms snap rather
than undergoing unsafe decomposition interpolation.

MoveSync requires an installed engine peer. Disabling MoveSync does not itself
select a raw-byte protocol or disable unrelated Godot RPCs. The RPC template
retains hosted transport ownership independently of its movement mode.
`examples/move_sync/main.gd` is a separate dual-path sample: it chooses raw packets
when MoveSync is disabled and therefore uses
`attach_to_engine=MoveSync.is_enabled()`. That conditional is specific to the
sample's raw/engine protocol choice, not a rule for every RPC game.

## Dependencies

- netfox and netfox.internals are vendored under `third_party/` (MIT); see
  [third-party provenance](../third_party/README.md) for the embedded version. Enable their editor plugins;
  netfox registers five required Autoloads. The game template already configures them.
- Use hosted ENet/WebRTC or a compatible engine peer. Mixed servers use
  `MultiTransportServer` with `attach_to_engine=true` and initialize from its
  `peer_installed` signal. No transport-specific netfox subclass is needed.
- Managed WebRTC uses `PlatformGameIntegration.multiplayer_peer_installed`;
  Platform SDK owns lobby-provider and grant-capability handoff.
- Native WebRTC requires `webrtc-native`; browsers use the engine's WebRTC.
  Production Host/admission/TURN acceptance is separate.

## Admission boundary on a managed server

With `/root/Platform.runtime_server` present, MoveSync does not treat
`multiplayer.peer_connected` as a player entering the game. The server starts an
entry only for the authoritative roster's `player_joined`, removes the entity on
`player_left` / `player_rejected`, and backfills `joined_players()` when it starts
after admission. Snapshot input is checked against `is_peer_admitted(peer_id)` and
the sender's live entity generation before it is applied.

An entry is a transfer: the server sends
`transfer_begin`, the client mounts the map and answers `transfer_ready`, and only
then is the entity spawned. A connection, a pending credential or a reused peer ID
therefore never creates a gameplay entity on its own. The server is standalone
only when `/root/Platform` is absent; once Platform exists, a missing
`runtime_server`, an incomplete contract (including `remove_player`) or a runtime
that is not ready fails startup instead of falling back to `peer_connected`. A
ready Platform runtime reporting `is_managed() == false` is a local server.

## Bounded legacy Snapshot messages

Legacy Snapshot automatically bounds movement RPCs and publishes only complete
frames. Games retain their existing callbacks; update client/server SDKs together.
For Typed payload limits and reduction options, see
[simulation transport limits](../docs/simulation-advanced.md).

## Area of interest

A map opened with a `view_radius` (`SessionServer.open_map()` options) narrows
delivery from the map's members to the members that see each entity.
The relation lives on the map host
(`move_sync_aoi_relation.gd`: slot bitmaps and an orthogonal list) and changes only
at tick boundaries, after the lifecycle changes of that boundary. Spawn visibility
(the same membership filter), rollback targets and snapshot batches follow it.

Every rollback RPC carries the receiver's view period after the generation; the
authority drops an acknowledgement whose period is not the pair's current one
before netfox sees it, and leaving a view clears that observer's acknowledgement
in the transmitter (`forget_peer_ack`, added to the vendored netfox). A client
receives `view_begin(id, generation, period, tick, state)` on `/root/MoveSync/Aoi`
when a remote entity enters its view. Leaving a view despawns the entity on that
client (its node is freed); re-entering spawns a new node, which stays hidden, not
announced and applies nothing until its current state arrives (`view_begin` for
`_move_state` Characters, the typed baseline for Simulation entities). Entity events (`MapAoi.publish()`) go through the
same endpoint. Without a view radius the relation is the membership and nothing
else changes, apart from `view_begin` and periods on the wire.

## Why the module decides these details instead of the documentation

Four constraints; **violating the last two raises no error at all**:

| Constraint | Consequence of violating it | Where it lives |
| --- | --- | --- |
| Same node names on both ends | sync fails (`Node not found`) | the module names entities `<peer_id>_<generation>` |
| Same container path on both ends | **no entity ever spawns** | entities spawn under `/root/Maps/<map>/Characters` |
| Set authority after entering the tree and rerun `process_settings()` | Silently ineffective | Done inside the module |
| Enable `enable_prediction` on remote peers too | Remote characters move in stops and starts | Done inside the module |

`move_sync_check.gd` is a runtime validator. The runtime attaches it as
`/root/MoveSync/Check` in `start()`. It changes no behavior and only calls `push_error`
when the configuration contradicts the runtime state.

## Lifecycle

`start(host, character)` checks the switch, netfox dependencies, character schema
and live engine peer synchronously. Disabled or rejected startup returns `null`.
It loads the runtime only after dependency checks, so an unconfigured project
can use the disabled facade without a netfox parse-time dependency.

Subscribe before connecting the transport and call from `peer_installed`.
The engine must already own a real peer, but connection need not have completed.
Waiting for `transport_connected`/`game_started` can miss initial Spawner replay.
Do not use `has_multiplayer_peer()` as readiness: an offline placeholder is not
usable, while a connecting real peer is valid for pre-handshake initialization.

A non-null return means startup was accepted; mounting and startup are deferred.
The runtime can be canceled/freed before that continuation. Connect signals on
the returned object immediately, but check `is_instance_valid()` before later
use, or obtain `MoveSync.instance()` again. `character_added` observes an actual
spawn; the return alone is not gameplay readiness. `stop()` cancels pending
ownership, and same-frame restart creates a new runtime after the old path exits.

On transport teardown, the GameWave bridge detaches its peer, and MoveSync stops
characters, Spawner and drivers when no live peer remains. Use
`MoveSync.has_live_peer(multiplayer)`; the required argument is a MultiplayerAPI.
It unwraps supported peer decorators, so an impairment wrapper around an offline
placeholder does not keep sync running. This does not make a live peer's
connection status an admission decision.

Relevant repository tests include `transport_engine_host_test.gd`,
`run_move_sync_admission_gate_test.py`, `move_sync_admission_gate_test.gd`,
`move_sync_lifecycle_test.gd` and the mixed transport runner. They exercise
ownership, generation, wrapper, admission and real ENet/WebRTC boundaries;
recorded results remain tied to their tested revision.

## Remaining acceptance boundaries

| Boundary | Status |
| --- | --- |
| Managed WebRTC handoff | Implemented; local native and Chrome mixed fixtures cover peer installation and gameplay. Production Runtime Host/admission and public TURN need release-specific evidence. |
| Network impairment | Install the separate optional `gamewave_test_tools` package through the SDK CLI. Its driver wraps the engine peer before startup; raw transport hooks cannot see engine RPCs. Exclude the QA package from release exports. |
| Large rooms | Area of interest is available per map through `view_radius` (see "Area of interest"). Without it every member sees every entity, which targets small rooms; the current 64-player World limit still applies. |

Formal projections kept in the SDK repository do
not prove the engine, filesystem or deployed network, and are not bundled in the
standalone addon archive.


### Movement data validation cost

Snapshot presentation validates each declared movement field before applying it.
The internal validator checks numeric components directly, avoiding temporary
component arrays and one-field dictionaries. Type, finite-value and applicable
coordinate/transform checks remain enabled; games do not need a new option or call.

### Typed public State sets

The negotiated `state-set1` profile prepares each public entity record once per
publication: `[key, fields, controls_ack, actions_ack, discontinuity]`. Immutable
batch arrays can be reused for observers with identical sorted visible-key sets.
The recipient header carries tick, map epoch, visit, reliable lifecycle revision,
one recovery nonce and the baseline flag. The existing channel independently
fences connection/run identity. Native Variant/FastLZ and packet fragmentation are
unchanged; prepared arrays are shared, not pre-encoded envelopes.

Reliable lifecycle manifests remain the permission source. Per-entity periods
remain in those infrequent manifests/local presentation state, not each State
packet. Only a complete current manifest can authorize its matching batch; an
incomplete newer manifest fences older sets. A reliable baseline establishes each
new view before ordinary unreliable updates. Missing baselines after manifest
assembly trigger one coalesced whole-set recovery request. Recovery replaces the
observer nonce and invalidates old in-flight sets, without changing entity keys.

Sending may invoke callbacks. Each batch rechecks its observer object, connection,
map visit, host epoch and relation token; receiving rechecks its manifest/recovery
identity between entries. A complete newer manifest supersedes obsolete pending
membership snapshots, while ordered event-retirement delivery remains mandatory.
Legacy negotiated peers retain the previous nine-field entry protocol.

Collision-readiness publication reads the canonical body index for each observer,
then filters current entities by map and AOI. Shape-less entities do not require
an all-entity scan; disabled bodies retain the same visibility requirement. Index
membership is refreshed by normal attachment/removal, including changes made by
callbacks between recipient sends. This does not alter prediction dependency
semantics, reliable lifecycle progress, packet formats or game integration.

### Typed negotiation waiting

The typed receiver installs before transport connection. The client's ten-second
wait starts on the first successful connection, or at setup if the same peer is
already connected. This includes post-connect preparation. The server starts at
`wait_for_peer`. Each side allows one more ten-second interval only if shared
Delivery confirmed the current link before its initial deadline and negotiation
has not been refused by then. A later refusal blocks entry immediately and
retains the existing deadline for sending the error. The client keeps sending
HELLO until WELCOME. During recovery the server can queue one repeat of
a validated WELCOME to recover READY. If staging is busy it can try again
after 500 ms. Duplicate HELLOs cannot bypass that delay.
Retries never renew the deadline or grant entry. Expiry reports
`SYNC_NEGOTIATION_TIMEOUT`. Transport timeouts, explicit incompatibility errors,
message schemas and admission gates are unchanged. Published packages retain
their embedded SDK behavior.


### Clock probes during connection departure

Clock sampling ends when its connection starts closing, including the native ENet
handshake interval before the engine publishes disconnection. A suspended probe
cannot send on released channels or sample a replacement peer. Keep normal session
leave and shutdown calls in place so the SDK can retire the remaining sync work.
