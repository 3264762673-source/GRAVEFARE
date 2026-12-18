# Optional 5v5 team-matching example

This example uses configurable RoomMatchRules, not a game-owned matcher. The
neutral template's default main scene is unchanged. Use Main.tscn here as the
project's Run/Main Scene to export it, or select it explicitly for native play.
This example selects server-authoritative snapshot movement at entry; it does
not change the neutral scaffold's project settings on disk.

```bash
gamewave init --template godot-session --local /absolute/path/to/godot-sdk /absolute/path/to/team-demo
gamewave sdk check --project /absolute/path/to/team-demo
godot --headless --path /absolute/path/to/team-demo --editor --import --quit
godot --headless --path /absolute/path/to/team-demo res://examples/team_match/Main.tscn -- --server --local-direct --port=7654
godot --path /absolute/path/to/team-demo res://examples/team_match/Main.tscn -- --local-direct --port=7654 --local-user-id=101 --local-name=Alice
```

Launch ten independent clients with distinct local user IDs. Quick match queues
a solo. To premake a party, Create, refresh/join its listed room, Ready every
member, then let its host press Quick match. A party can contain one to five
players. Start does not bypass incomplete teams. Cancel queue cancels the whole
originating party. The blue entrance demonstrates the same authoritative join
API as the list. No MPS Lobby is involved in this debug fixture.

rules.gd configures RoomMatchRules(2, 5). match_rules.gd additionally requires
the number of originating tickets on the two teams to differ by at most one.
Thus a three-player and a two-player premade with five solos must be distributed
across the two sides. The SDK searches, checks the condition, consumes accepted
tickets and creates the run. The demo presentation stays specific to two
teams of five; other games supply their own presentation. Change dimensions in the server configuration for
other games; the SDK does not special-case 5v5. Game-owned conditions can
instead consult cached ratings, roles or Party.waiting_seconds.

Blue/red positions and colors are game presentation. The RoomGame gets verified
players with run.players(team) and uses server.character to spawn them. A small
game-owned reliable RPC publishes team presentation, scoped to current run
participants and checked against the client's run ID. Discrete team IDs are
not movement properties. New actors after reconnect receive their current side;
the match does not start again. Binding/presentation refresh runs at 10Hz, and the round deadline uses the
server monotonic clock rather than accumulating physics steps. Movement proof
counts actual nonzero server input, not external spawn-position changes. The
default round lasts 30 seconds and then
everyone returns to the lobby. The combined room stays intact for Ready/Start
replay. Leave and reform parties before queueing it as new premades.

The UI uses the template's existing English locale and bundled licensed Noto
font/theme. No fonts or remote art are added. WASD/arrows move characters.

## Automated local acceptance

Run serially from the SDK root, after SDK/template imports:

```bash
godot --headless --path . --script res://examples/godot/tests/rooms/room_team_match_test.gd
python3 templates/godot-session/tests/team_match_smoke.py --godot "$GODOT_BIN" --mode snapshot --out /absolute/task-temp/native-snapshot
```

The real-process fixture checks nine-player waiting, full-plan veto without
consumption, whole-party cancellation/requeue, two full teams, intact premades,
the game condition, current-connection restoration, movement and lobby return.
The deterministic fixture also checks 3x2 and 1x3 dimensions, impossible packing,
later compatible solos, start veto, reentrant cancellation, detached plans and
work budgets. Browser acceptance initializes an independent project and mixes
nine ENet clients with one browser WebRTC client. These loopback/debug checks
do not establish hosted MPS/Fleet, real Pod reclaim, public TURN, cross-Pod
matching or load acceptance. See the SDK's formal/TEAM_MATCHING.md for limits.

The SDK's explicit `--move-sync-mode=rollback` override is available for separate
experiments. Initial ten-native-peer rollback attempts did not pass: a first attempt
rejected history older than 64 frames before matching; a second formed teams,
rejoined and moved but produced repeated history-window warnings and timed out
before return. The root cause is not established. This example's accepted path
is snapshot; those failures are retained in the dated validation record. The
integrated-main rerun completed ten-peer rollback matching, reconnect, movement
and return, with 175 existing netfox history-window warnings. This does not
establish a warning-free runtime, performance limit or a root-cause repair for
the earlier failures. The four-peer rooms rollback regressions also passed.
No history limit is increased and no transport errors are filtered to make
this example pass. The SDK repository records the current integration evidence.

For that browser acceptance, provide a pinned webrtc-native addon and a Python
environment with websockets installed:

```bash
python3 templates/godot-session/tests/team_match_browser.py --godot "$GODOT_BIN" --cli gamewave --native-addon /absolute/path/to/addons/webrtc_native --signaling-python /absolute/path/to/venv/bin/python --out /absolute/task-temp/browser
```

Open the printed loopback URL in an actual browser within 180 seconds. The
debug export queues the tenth player automatically. Move with arrows during
the 30-second round, inspect the console and playing/returned screens, then
write browser-result.json in the output directory with started, returned and
screenshots_viewed set to true and errors set to the observed error list. The
runner independently requires authoritative movement, exact teams, return and
resource reclamation; the observation file cannot replace those assertions.
