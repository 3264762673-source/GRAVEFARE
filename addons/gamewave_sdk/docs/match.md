# Join and finish an assigned Match

This advanced integration is for existing games where one platform-assigned group starts and finishes a
whole match together. Use [Session](session.md) for an ongoing World, including
a persistent lobby with [local or dedicated rounds](rooms-matchmaking.md).
Assigned Match entry does not provide a global matchmaking queue.

With the updated SDK, an explicitly solo entry (`entry.max_players = 1`)
automatically uses the combined start when the lobby connection advertises it.
Keep calling `entry.play()`.
The control service can validate the release, create the room, mark the caller
ready and commit one allocation in a single request. This removes serial
requests whose latency compounds on weak networks. The assignment still waits
for a connectable runtime. A pending request keeps its original identity
during reconnect. `MATCH_PLAY_RECOVERY_UNAVAILABLE` requests a compatible
control connection. `MATCH_ALLOCATION_FAILED` reports that an accepted Match
ended before it became connectable. Existing rooms, older servers, and servers
that have disabled the capability use the established flow.

## Existing Match configuration

New projects start with the World scaffold. For an existing Match integration, preserve its autoloads,
transport settings and `match/player_scene` project setting. The latter names
the same synchronized player scene used by the server. Preserve the existing game layout when applying this configuration.

| Project file | What the game owns |
| --- | --- |
| `client/match_root.gd` | Play, input, status, results and Leave UI |
| `server/match_root.gd` | SessionServer assembly and process exit after `closed` |
| `game/cooperative_goal.gd` | MatchGame rules, objective and optional save hook |
| `game/Player.tscn` and `game/player.gd` | Synchronized body and deterministic movement |

Keep one client entry and one server assembly. Do not also start a World
GameSession or add low-level Platform admission calls. Use the generated README
for import, local process commands, manifest and build configuration.

## Client: Play, readiness and return

The following is a complete minimal client entry for an initialized Match
project. Attach it instead of the template's client entry, and connect the game's
Play and Leave buttons to `play()` and `leave_match()`. It logs status; a real
game should render it and neutralize input while menus or text controls have focus.

```gdscript
# client/match_root.gd
extends Node

var entry: MatchEntry
var current_match: Match

func _ready() -> void:
    entry = MatchEntry.new()
    entry.match_created.connect(_bind_match)
    entry.failed.connect(_show_failure)
    entry.return_completed.connect(_returned)
    add_child(entry)

func play() -> void:
    entry.play()

func _bind_match(handle: Match) -> void:
    current_match = handle
    handle.changed.connect(_show_state)
    handle.started.connect(func() -> void: print("Match started"))
    handle.finished.connect(func(outcome: MatchOutcome) -> void:
        print(outcome.reason + ": " + outcome.message))

func _show_state() -> void:
    if is_instance_valid(current_match):
        print(Match.State.keys()[current_match.state])

func _show_failure(error: SdkError) -> void:
    push_error(error.code + ": " + error.message)

# Fields must match the player scene's input schema.
func submit_input(values: Dictionary) -> Error:
    if not is_instance_valid(current_match) or current_match.state != Match.State.PLAYING:
        return ERR_UNAVAILABLE
    return current_match.set_input(values)

func leave_match() -> void:
    await entry.leave() # Inspect its result once, in return_completed below.

func _returned(result: SdkResult) -> void:
    current_match = null
    if result.ok:
        print("Returned; Play is available again")
    else:
        _show_failure(result.error)
```

`match_created` gives a handle early enough to subscribe; it does not mean the
player is admitted or gameplay has started. Enable input only while
`current_match.state == Match.State.PLAYING`. On reconnect, keep that handle and
observe its state; do not start a second entry or assume `started` fires again.

`MatchEntry.failed` includes entry and owned-Match failures. Its default
`MatchWaitingScreen` shows the waiting/countdown flow; set
`show_waiting_screen=false` only when replacing it with UI driven by `status`
and `changed`. Subscribe to `return_completed`, rather than also subscribing to
the retained `returned` alias. Completion reports a return attempt: check
`result.ok` before presenting a successful return. When an automatic solo start
has been acknowledged and the player leaves before admission, the SDK cancels
that exact match and leaves its room before completing the return, even if
allocation has already failed. If cleanup
fails, the return reports that failure. The next `play()` retries cleanup for
the same match before starting another one. If the start
is still awaiting its server receipt when you leave, the SDK settles the original
request on reconnect and cleans up an unadmitted match without reopening it.
The game can keep using the same `play()` and `leave()` calls. After a confirmed
solo departure, a new `play()` can wait for the previous Match's server scope.
The SDK retries that entry until the server accepts it or the bounded wait ends.
The default screen explains the wait. Custom screens can render
`MatchEntryStatus.Phase.CLEANING_UP` from `status`. Calling `leave()` during
this wait cancels the queued entry. An exhausted cleanup wait reports
`MATCH_CLEANUP_TIMEOUT` via `failed`.

For an already assigned advanced caller, `Match.join(self)` skips the one-button
entry. That caller owns its Match failure and leave handling. Do not combine it
with a MatchEntry that already owns the same match.

### Entry preparation

The SDK can load its synchronization scripts while the group waits. This creates
no Character or gameplay connection. After assignment, the stock browser WebRTC
entry uses the existing lobby socket to combine connection authorization and
signaling setup when the platform advertises support. Older platforms retain
their existing HTTP path. Games keep the same calls and failure/leave handlers;
the countdown, authoritative admission and `started` boundary are unchanged.
Receive the optimization by updating and rebuilding the client SDK package.

Existing hosted WebRTC Matches can renew their server
connection credentials and reattach while established gameplay connections
stay open during a signaling service restart. Players who need a new connection
must wait for signaling recovery.

## Server: rules and whole-match completion

The server entry is required as well as the rules node. The template's
`shared/boot.gd` adds `server/match_root.gd` beside the `Game` node when launched
as a server. Keep that boot script and the configured `game/Player.tscn`.
The following complete entry passes both the player scene and rules to the SDK,
retains the server handle, and exits only after checking its terminal result:

```gdscript
# server/match_root.gd
extends Node

const Player := preload("res://game/Player.tscn")
const Rules := preload("res://game/cooperative_goal.gd")
var server: SessionServer

func _ready() -> void:
    get_tree().auto_accept_quit = false
    var game := get_node_or_null("../Game") as Rules
    if game == null:
        push_error("Add the game rules as the server's sibling named Game")
        get_tree().quit(1)
        return
    server = SessionServer.start(self, {"player_scene": Player, "match_game": game})
    if server == null:
        push_error("Match server could not start")
        get_tree().quit(1)
        return
    game.server = server
    server.listening.connect(func() -> void: print("Match server listening"))
    server.closed.connect(_closed)

func _closed(result: SessionResult) -> void:
    print("Match server closed: ok=%s code=%s" % [result.ok, result.code])
    if not result.ok:
        push_error(result.code + ": " + result.message())
    get_tree().quit(0 if result.ok else 1)

func _notification(what: int) -> void:
    if what == NOTIFICATION_WM_CLOSE_REQUEST:
        if is_instance_valid(server):
            server.stop() # Explicit process cancellation, not a game victory.
        else:
            get_tree().quit()
```

The `Game` node must use `game/cooperative_goal.gd`, or a subclass of it, and
exist before the server entry starts. The entry above works with the template's
existing cooperative rules. For a custom game, the minimal rules below replace
those rules; provide the corresponding player behavior and presentation too.
The `server` field lets game-owned rules resolve verified players for data access.
`SessionServer.start()` defers startup, so connect `closed` immediately after it
returns. This covers asynchronous preparation failures as well as normal closure;
the earlier null check covers a startup request the SDK cannot accept.

Managed native servers maintain a credential-free admission connection during
the initial wait, including a platform group countdown. This is SDK-owned; the
game supplies no countdown callback or keepalive request. Rebuild the hosted
server with this SDK to receive the change. It does not change the group wait,
admission deadline, roster rules or the meaning of gameplay readiness.

SDK prepares the game before admission and starts it once the frozen roster is
admitted. `players_changed` can repeat; `completed` is emitted by the game. The
SDK coordinates completion, stopping, optional saving and final retirement:

| Hook/event | Meaning |
| --- | --- |
| `prepare(info) -> SessionResult` | Prepare required content before admission; return explicit failure |
| `start(info)` | Start once, after initialization and the frozen roster's admission |
| `players_changed(info)` | Update game policy when participants disconnect/rejoin |
| `completed(MatchOutcome)` | The game has decided its outcome; SDK begins closing |
| `stop()` then optional `save(info, outcome)` | Freeze gameplay, then confirm game-owned persistence |
| `server.closed(SessionResult)` | Local retirement finished; inspect success before process exit |

`match/reconnect_grace_seconds` is the client's resume window (`GameSession`
`grace_seconds`), not a server setting. `0` removes the client's deadline instead of
disabling resume. On the server a dropped participant stays in the frozen roster with
`MatchPlayer.peer_id == 0`, and `players_changed` runs; "a disconnected player is out"
is a game rule applied there.

For example, a game-owned rule node can finish once its **server-verified**
objective succeeds:

```gdscript
# game/cooperative_goal.gd
extends MatchGame

var server: SessionServer
var running := false

func prepare(_info: MatchInfo) -> SessionResult:
    running = false
    return SessionResult.success()

func start(_info: MatchInfo) -> void:
    running = true

func complete_objective() -> void:
    if not multiplayer.is_server() or not running:
        return
    running = false
    completed.emit(MatchOutcome.new("completed", "Objective complete"))

func stop() -> void:
    running = false
    super.stop()
```

Call `complete_objective()` from authoritative rules after validating the actual
objective. Do not expose it as a client-declared win. SDK already connects
`completed` to its `finish_match()` flow, which stops the rules, performs optional
saves and emits `server.closed`. Do not connect it a second time. Use
`server.stop()` for explicit process cancellation, as in the shutdown handler
above; a normal victory emits `completed` and lets SDK finish the round.
Process shutdown waits for `server.closed`;
listening, a result file or `Match.finished` alone does not confirm durable saves.

Use `server.match_player(member.id)` for a frozen Match participant's verified
data handle, including saves after disconnection. Inside action RPCs, resolve
the current sender with `server.player_for_peer(...)` and validate its game
permissions. Participant IDs, account identity and reusable peer IDs are distinct.
See [Storage](storage.md) and [results](results.md) for failure/unknown-write handling.

`MatchInfo` reports save and receipt state separately from the outcome:

| Field | Meaning |
| --- | --- |
| `persistence_requested` | `true` when `save()` returned anything other than status 204 (the default, "no save") |
| `persistence_status` | `pending` until known, then `confirmed`, `failed` or `unknown` (an unknown write, or a close summary the runtime could not read); show `unknown` as unconfirmed, not as failed or saved |
| `result_confirmed` | `true` only after the platform's durable receipt confirms the result, and only in `FINISHED`; local success, a result file or `finished` never sets it |

`MatchOutcome` accepts the reasons `completed`, `lost`, `abandoned` and
`cancelled`. The SDK does not decide `abandoned`: ending a match with
`MatchOutcome.new("abandoned", ...)` after a participant stays missing is your
game's rule.

## Verify the game

Run the generated README's local server and two-client check. Confirm waiting,
PLAYING, authoritative input/results, disconnect/rejoin, completion and Leave.
The assigned roster is frozen; losing a participant does not reduce the required
start count. Reconnection must not restart game rules or grant rewards twice.

The repository's installed-guide check also extracts all three complete scripts
above and runs their actual assembly with an ENet server and two clients. It
checks the roster barrier, input, departure/rejoin, one rules start, completion,
stop/save/closed ordering, return and process exit. It separately checks refused
startup, failed preparation and explicit shutdown. Parsing alone does not prove
this lifecycle works.

Then test the published release through an authenticated host with distinct
players. Check that a return failure remains visible and the next Play does not
reuse a retired Match. Verify saves and durable result confirmation separately
from the win screen. Local direct mode does not prove allocation, hosted
admission, WebRTC/TURN or backend persistence.
