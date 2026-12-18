# Optional room and matchmaking demo

This example runs inside the continuous session template. Its lobby remains
available while separate groups play in isolated maps. It demonstrates list
joining, a server-authoritative physical entrance, Ready/start, Pod-local FIFO
matchmaking, and returning to the same lobby/group for another game.

The default `scenes/Main.tscn` remains gameplay-neutral. Run this scene explicitly.
Install/import the initialized project's SDK first, then start one native server:

```bash
GODOT_BIN=/Applications/Godot.app/Contents/MacOS/Godot
"$GODOT_BIN" --headless --path . res://examples/rooms/Main.tscn -- --server --local-direct --port=7654
```

Start two or more separate native clients:

```bash
"$GODOT_BIN" --path . res://examples/rooms/Main.tscn -- --local-direct --port=7654 --local-user-id=1001 --local-name=Alice
"$GODOT_BIN" --path . res://examples/rooms/Main.tscn -- --local-direct --port=7654 --local-user-id=1002 --local-name=Bob
```

Use unique debug account IDs for distinct users. Local direct mode is an explicit
debug fixture; it does not prove hosted authentication, Runtime Host or public TURN.
For managed play, select this scene in the game's startup configuration and use
normal host identity delivery and the World release. No game-facing Platform calls
or MPS Lobby commands are required.

1. Alice creates a group. Bob refreshes the list, selects it and joins.
2. Both press Ready; Alice presses Start. Only that group enters its arena.
3. Move with WASD or arrow keys. The game ends after thirty seconds.
4. The SDK returns each player to the lobby, keeps the group and clears Ready.
5. Ready and start again. The same GameSession/SessionServer serve the new run.

Alternatively, walk into the blue rectangle. The server checks the current
GamePlayer's actual actor and map, and uses the same room join API. Leaving the
rectangle does not remove the group. Empty portal rooms are recreated on the next
entry. Quick match queues a solo player or the host's ready group. It only sees
players in this process; it does not search all deployed Pods.

`main.gd` contains presentation, buttons and the game-owned entrance geometry.
`coop_game.gd` is only a server timer/outcome. `player.gd` supplies the shared
MoveSync movement contract. Arena resources are content; the SDK owns map IDs,
loading, actor generations, readiness barriers and cleanup.

Automated process acceptance from the template root:

```bash
python3 tests/rooms_smoke.py --godot "$GODOT_BIN" --mode rollback
python3 tests/rooms_smoke.py --godot "$GODOT_BIN" --mode snapshot
python3 tests/rooms_smoke.py --godot "$GODOT_BIN" --mode rollback --boundaries
python3 tests/rooms_smoke.py --godot "$GODOT_BIN" --mode snapshot --boundaries
```

It uses four real clients and checks room capacity/host authority, concurrent
isolated runs, repeated Start, return/readiness, another run on the same session,
queue cancellation, solo/whole-group matchmaking, live reconnect and cancellation
during async preparation. `tests/rooms_browser_smoke.py --help` describes the
CLI initialization + WebRTC browser/ENet test requirements. Browser/WebRTC and hosted acceptance
are separate evidence; see the SDK validation record for the exact tested scope.

The boundary scenario sets max_rooms=1, matches a ready group while reclaiming
its source room, retains unrelated solo reservations until capacity is feasible,
and reconnects a client during a deliberately asynchronous prepare. No participant
transfers before prepare succeeds; each arrives once. Deterministic reused-peer
and stale arrival/return callbacks are tested from the SDK root with
`godot --headless --path . --script res://examples/godot/tests/rooms/room_lifecycle_test.gd`.

## Chat

The panel selects SERVER (everyone in this runtime), ROOM (current group), or RUN
(current run, including preparation). Unavailable scopes remain explicit and do
not fall back to public chat. RUN history clears at the end; a retained ROOM
continues chatting after return. Typing in the input suppresses character movement.
The SDK owns membership, directed delivery and lifecycle; this demo only binds
GameChatPanel to session.chat. Received-only history is limited to 100 messages
per scope and is not restored after reconnect.
