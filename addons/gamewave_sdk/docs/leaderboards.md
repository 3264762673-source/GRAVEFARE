# Optional persistent leaderboards

Use `GameLeaderboards` across `client_only`, `match` and `world` releases:

| Entry point | Execution side | Key binding | Typical usage |
| --- | --- | --- | --- |
| `GameLeaderboards.for_client().get_board(name)` | Client (`client_only`, main menu, or `GameRoomService` before joining a server) | Implied current account (`user_<player_id>`) | Browse rankings (`get_sorted`) with pagination and own score (`get_entry`) at 0 server occupancy; submit self scores in `client_only` or explicit `"write"` casual boards |
| `GameLeaderboards.for_player(player).get_board(name)` / `player.get_board(name)` | Authoritative `SessionServer` | Implied verified `GamePlayer` (`user_<player_id>`) with verified display name | Authoritative match/course score and time settlement |
| `GameLeaderboards.for_server(server).get_board(name)` / `server.leaderboards().get_board(name)` | Authoritative `SessionServer` | Explicit server-chosen key | Guild rankings, seasonal brackets, value-range queries |

`GameLeaderboards.for_client()` needs no `self` argument (optional `host` node
remains accepted). `player.get_board(name)` and
`server.leaderboards().get_board(name)` remain permanent server shorthands and
are **not** deprecated.

## Client access permissions (`manifest.json`) and pre-room rankings

- **`client_only` releases**: Omit `leaderboards` in `manifest.json`. All boards
  default to `"write"` (read + update) in the standard runtime namespace.
- **`match` and `world` releases**: All boards default to **`none`
  (server-only; client calls receive HTTP `403`)**. Declare
  `leaderboards.client_access` (`"read"` or `"write"`, up to 64 total entries
  and at most 16 `"write"` entries) in `manifest.json` to let clients read
  rankings before joining any gameplay server:

```json
{
  "runtime_kind": "match",
  "leaderboards": {
    "client_access": {
      "season_rank": "read"
    }
  }
}
```

Client pre-room example (supports full cursor pagination without a `public.`
prefix or gameplay server connection, and safely returns `SCOPE_DENIED` on the
same frame when pressing `F5` locally in the Godot editor without a Host
session):

```gdscript
var board := GameLeaderboards.for_client().get_board("season_rank")
var mine := await board.get_entry()
if mine.ok and mine.record.found:
    show_own_score(mine.record.value)
var page: SdkLeaderboardResult = await board.get_sorted(false, 20)
if not page.ok:
    show_ranking_error(page.error.code)
    return
for entry: SdkLeaderboardRecord in page.entries:
    show_ranking_row(entry.display_name, entry.value)
```

In multiplayer games, keep competitive rankings at `"read"` so only
`SessionServer` (`player.get_board("season_rank")` or
`GameLeaderboards.for_player(player).get_board("season_rank")`) can write
authoritative scores. Inside `MatchGame.save(info, outcome)`, resolve each
player with `server.match_player(member.id)` (rather than `player_for_peer`,
so disconnected players with `peer_id == 0` are still settled). Returned
`entries[].key` values and `next_cursor` tokens
are cryptographically aliased/sealed per game and channel so raw account keys
are never exposed to clients.

## Deprecated ranking APIs (`2026-12-22` SDK removal schedule)

`GameRoomService.get_leaderboard` (together with
`features.public_runtime_leaderboards` and mandatory `public.` board prefixes)
and `GameClientSession.get_player_board` are **deprecated** in favor of
`GameLeaderboards.for_client()` + `leaderboards.client_access`. Both
deprecated classes/methods remain functional during a **10-day transition
window** and will be removed from new SDK source packages after
**`2026-12-22`**. Backend routes (`/v1/games/:game_id/public-leaderboards/:store`
and `/v1/me/leaderboards/boards/*`) remain permanently wire-compatible so
already published games continue working without republishing (pre-cutover
`:client_only` isolated-namespace HMAC records/receipts are intentionally not
migrated across the unified `user_<player_id>` cutover).

### Legacy public runtime rankings (`@deprecated`)

Historical projects using `GameRoomService.get_leaderboard("public.kills", false, 50)`
with `features.public_runtime_leaderboards: true` remain supported on existing
SDK builds until `2026-12-22`, and permanently on the backend:

```gdscript
var rooms := GameRoomService.open(self, {"player_scene": PLAYER_SCENE})
var page: SdkLeaderboardResult = await rooms.get_leaderboard("public.kills", false, 50)
if not page.ok:
    show_ranking_error(page.error.code)
    return
for entry: SdkLeaderboardRecord in page.entries:
    show_ranking_row(entry.display_name, entry.value)
```

`PLAYER_SCENE` and the two display functions belong to the game. This call
authenticates game control but creates no room, Visit, transport or gameplay
session. Reuse the same service while playing. The backend selects the bound
release's runtime Storage namespace and public/testing channel; clients cannot
override either. Results contain opaque game/channel aliases rather than account
keys. Top pages are limited to 1-100 entries and expose no continuation cursor or
global-rank guarantee. Refresh from the top for new results.

Requires the backend public-ranking route; an older service returns
`GAME_RANKINGS_UNSUPPORTED`, not a successful empty page. Identity replacement,
service retirement or control-scope replacement rejects late completions. Reads
never grant write access. Submit authoritative game results through the normal
server APIs below. Period names and scoring rules belong to the game.
`MULTIPLAYER_CLIENT_NOT_CONFIGURED` reports an unavailable control HTTP client;
keep that error visible and let control initialization complete before retrying.

## Submit results from the server

Read only when the game needs score/time ranking. Use verified
`GamePlayer.get_board("fastest_finish")` for account-bound scores, or
`server.leaderboards().get_board(name)` for shared game-owned keys. Reuse normal
runtime setup and Storage authentication. Gameplay needs no administration CLI
call; clients request permitted results from the game server.

## Submit a server-verified time

Put this in the server's finish handler after verifying the sender completed the
course. `server` is the running SessionServer; `elapsed_ms` is the time measured
by the server, not a value supplied by the client.

```gdscript
var player := server.player_for_peer(multiplayer.get_remote_sender_id())
if player == null:
    return
var board := player.get_board("fastest_finish")
var saved: SdkLeaderboardResult = await board.update(
    func(record: SdkLeaderboardRecord):
        return elapsed_ms if not record.found or elapsed_ms < record.value else null)
if not saved.ok:
    return # Confirm OUTCOME_UNKNOWN before another score update.
var page: SdkLeaderboardResult = await board.get_sorted(true, 20)
if not page.ok:
    push_error(page.error.code)
    return
```

Expected result: a faster time replaces the player's previous best, a slower
time leaves it unchanged, and the ascending page lists the lowest times first.
Send only the permitted ranking view to clients for display.

## Handle results and shared rankings

Times are authoritative server milliseconds. Scores are safe integers;
Player Board binds the account key and display name automatically. Null from
transform cancels the entire update.
The synchronous callback may rerun when concurrent writes conflict; never await or grant rewards
inside it. Player Board exposes get_entry/update/resolve_write without a key and
get_sorted for ranking. Explicit-key set_entry/delete belong to shared Board,
not the Player wrapper. Never accept client-selected account keys.

For shared Board, display name is optional and returned when stored. Omission preserves an existing
name; explicit null clears it. Frontends may display the snapshot or independently
resolve the key; the platform does not infer user IDs. Check result.ok and
record.found; missing is not a zero score. Sorted pages are not snapshots and have
no global rank guarantee. Player Board confirms unknown writes with
`resolve_write()`; shared Board needs the original key/operation/attempt IDs in
the same process, not a new update. No publication is required for local server
testing. See [results and failures](results.md) for result handling.

For owner-side inspection, imports/exports or repairs, use the CLI's separate
`gamewave storage --help`, `gamewave leaderboard --help` and `gamewave data --help`.
