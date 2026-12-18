# Runtime and logical text chat

For the session template, customize the panel in `client/session_hud.gd`;
`client/session_root.gd` owns its binding and input gating.
For an existing game, first complete [Session integration](session.md).
Use `GameSession.chat`, `SessionServer.chat` and `ChatScope` on both endpoints.
The SDK installs the connection, subscriptions and routing. Games supply UI;
they never maintain channel IDs, account lists, credentials or cross-Pod routes.

| Scope | Audience |
| --- | --- |
| `WORLD` | Admitted players in the same logical World, across map shards and its private RoomRuns |
| `MAP` | Players in the same logical World and map; a private RoomRun arena has its own map namespace |
| `ROOM` | Current Room members, including participants transferred to that Room's dedicated runtime |
| `RUN` | Current participants of one active RoomRun; closes when the run ends |

A map is not a shard: several maps in one process remain separate MAP audiences.
WORLD follows the logical world identity rather than the Pod or runtime epoch.
ROOM/RUN follow their source RoomService incarnation and frozen dedicated-run
provenance; matching room/run strings from another server do not join them.
ROOM ends when RoomService removes that player, including its existing individual
return policy. Entering a private RoomRun retains the source World audience.
A game may hide World messages in its UI without changing server authorization.

Managed Worlds use one SDK-owned WebSocket from each game server to MPS for
WORLD/MAP/ROOM/RUN; MPS fans live events out across nodes through Redis Pub/Sub.
The SDK then pushes directed reliable RPCs over the admitted ENet/WebRTC game
connection. Local/unmanaged sessions and Match runtimes retain local ROOM/RUN
and local MAP; WORLD is unavailable there. Managed logical channels share recent
history in Redis, independently of which MPS node or map shard serves the player.
`Platform.chat` retains its independent legacy MPS/Lobby protocol.

`SERVER` remains a low-level process-local compatibility scope with its existing
numeric value. It is absent from the default player UI and has no history API.
Choose WORLD, MAP, ROOM or RUN by game meaning rather than Pod placement.

## Use the SDK panel

For GameSession multiplayer, follow [widget selection and styling](integration.md#optional-sdk-widgets).
The session template already owns one panel. In another game's client entry,
after `GameSession.start` returns a non-null `session`, create the panel and
store it as a field:

```gdscript
var panel := GameChatPanel.new()
panel.scopes = [ChatScope.WORLD, ChatScope.MAP]
add_child(panel)
panel.bind(session.chat)
```

Place and size the panel in the game's HUD. Configure scopes before adding it
to the tree; offer ROOM/RUN only when those audiences are intended and supported.
The panel defaults to WORLD/MAP/ROOM/RUN, chooses an available initial channel,
renders loaded history and live messages, and keeps an unavailable user selection
explicit. Call `panel.bind(null)` when retiring the session and bind the new
`session.chat` after replacement.

Gate gameplay callbacks and input polling while the chat UI has focus, and
submit complete neutral input; consuming GUI events alone does not stop `Input`
polling. For a game whose movement input contract contains `move`, use the
following in its client input sampler. `panel` and `session` are stored fields;
replace the action names with the game's registered actions:

```gdscript
func chat_has_focus() -> bool:
    var focus := get_viewport().gui_get_focus_owner()
    return focus != null and (focus == panel or panel.is_ancestor_of(focus))

func _physics_process(_delta: float) -> void:
    if session == null or not session.is_ready(): return
    session.set_input({
        "move": Vector2.ZERO if chat_has_focus() else Input.get_vector("left", "right", "up", "down"),
    })
```

Extend the neutral payload for the game's movement fields, keeping one-shot
cursors unchanged. Gate attacks/interactions sent as game messages with the
same focus check before dispatch. Combine it with
`SettingsPanel.blocks_gameplay_input` when settings are present. Verify typing,
sending and changing focus do not move or attack.

## Connect your own UI

Supply `show_error(text)` in the custom UI and use the existing `session`:

```gdscript
var result: ChatResult = await session.chat.send(ChatScope.WORLD, "Hello world!")
if not result.ok:
    show_error(result.error.message)
```

A custom UI redraws `session.chat.history(scope)` on `changed`; it can additionally
show immediate notifications from `message_received`. Historical rows arrive
through cache changes, not replayed `message_received` notifications. Rendering
only appended live signals would hide history. Render display names and text as
plain text and verify fonts with dynamic names/messages.

`available(scope)` reports negotiated availability; `changed` refreshes the UI,
and `failed(ChatResult)` reports capability failures. An unavailable selection
never falls back to SERVER, a public World or legacy MPS chat. On a managed
World, losing the MPS chat connection disables all four logical scopes while
gameplay can continue. The SDK reconnects the stream and refreshes authorization;
it never retries an unconfirmed message.

Server rules may announce to a verified member's current logical audience.
Announcements require `await`:

```gdscript
var player := server.player_for_peer(verified_peer)
if player != null:
    var result := await server.chat.announce(ChatScope.WORLD, "A world event began", player)
    if not result.ok:
        report_chat_error(result.error.message)
```

## History, failures and rollout

The SDK automatically loads up to the last **100 messages per current channel**
when a player joins, rejoins or changes a chat binding. It subscribes to live
messages first, fetches bounded pages, and merges by message ID and channel
cursor without replacing newer live text. No polling or game-owned lifecycle
code is needed. Short pages are also bounded in bytes for game transport.

Managed WORLD/MAP/ROOM/RUN history is shared through Redis. WORLD follows the
logical World across map shards and its private runs. MAP history is separate
for each logical map and private arena. ROOM/RUN history follows the existing
source identity; a newly created room/run or source incarnation is a different
channel. Current members may read retained messages from before their arrival.
Leaving a channel revokes querying it, and late replies from the old binding are
discarded. Rejoining that same still-existing channel loads its retained history.

`history(scope)` remains a synchronous, detached read of the local presentation
cache. It performs no network request. Use
`await session.chat.load_history(scope, before_cursor, limit)` to explicitly
refresh or page backwards. The default cursor is empty and the default limit is
100. `ChatHistoryResult` provides `ok`, `error`, `messages` (oldest first),
`next_before` and `has_more`; another page uses `next_before`. Pages are byte
bounded, so fewer than `limit` rows does not imply the end. Use `has_more`.
`history_loaded(scope, result)` reports each completed page, including failures.
The presentation cache keeps its newest 100 rows even when older pages are read.

Redis retains at most 100 messages and at most 24 hours per logical channel.
GameServer/MPS restarts and a new shard can reload retained history while the
shared Redis cache survives. This is a recent-message cache, not a permanent
archive or offline inbox; expiry, eviction and Redis data loss remove history.
Local/unmanaged MAP/ROOM/RUN use GameServer memory with the same message/time
limits and a 256-channel cap; process restart/recycling removes that history.
SERVER has no history loading and remains outside the player panel.

Messages carry a stable ID and `cursor` ordered within their logical channel;
there is no order across different channels or an all-recipient delivery ACK.
A successful `ChatResult` means acceptance by the sending authority. A lost
receipt may return `CHAT_OUTCOME_UNKNOWN` after acceptance; show the uncertainty
and do not resubmit automatically with a new command.

The server verifies its assignment, runtime incarnation and each player's ACTIVE
Visit before cross-runtime delivery. MoveSync/RoomService attest local map/room
membership; MPS derives world and dedicated-run provenance. SDK generations and
client epochs reject delayed replies after map/room changes, reuse or reconnect.
Public messages expose display names and connection-local SessionMember data,
not account IDs or credentials. Read [protocol limits and API](../chat/README.md).

Deploy the paired MPS chat endpoint before upgrading managed game clients and
servers together. No new database migration, Runtime Host change or CLI option is
required. Keep the same Redis namespace/configuration on all MPS nodes. The
runtime Redis identity needs Streams (`XADD`, `XRANGE`, `XREVRANGE`, `XDEL`),
expiry, scripting and Pub/Sub access. Existing published packages retain their
previous chat behavior; rebuild both endpoints together for the added history
RPC. An older relay without the history capability keeps live chat but reports
history unavailable. Upgrade every MPS publisher before relying on full recent
history; messages accepted by an older node were never cached.

Validate cross-world isolation, multiple maps per shard, parent/child ROOM/RUN,
ending and early return, old Visit rejection, late shard startup, physical
disconnect/rejoin, history/live overlap and mixed game transports.
Local integration uses seeded allocation/admission and is not hosted acceptance.
