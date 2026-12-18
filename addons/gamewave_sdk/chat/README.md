# Runtime chat API

Start with the [chat usage guide](../docs/runtime-chat.md). `GameSession.chat`
and `SessionServer.chat` are installed automatically. They deliver live text
through the existing admitted game connection; no polling or channel management
is required in game code.

Scopes retain their numeric values SERVER=0, ROOM=1, RUN=2 and append WORLD=3,
MAP=4. SERVER is process-local. WORLD/MAP are logical world/map audiences;
ROOM/RUN preserve source incarnation identity across dedicated RoomRuns. Managed
World logical scopes use the MPS relay and fail closed when it is unavailable.
Local/Match ROOM/RUN and local MAP continue to use the game runtime only.

## Client

- `await send(scope, text) -> ChatResult`: acceptance receipt or explicit error.
- `message_received(ChatMessage)`: pushed event; never call a history fetch loop.
- `available(scope) -> bool`: current negotiated audience.
- `changed()`: availability/history binding changed.
- `failed(ChatResult)`: capability failure, independent of gameplay.
- `history(scope) -> Array[ChatMessage]`: detached presentation cache of up to 100
  messages per current audience. SDK automatically loads retained recent history.
- `await load_history(scope, before = "", limit = 100) -> ChatHistoryResult`:
  one byte-bounded retained page; `has_more` and `next_before` support older pages.
- `history_loaded(scope, result)`: a completed page or an explicit history error.
  Historical rows update `changed`, without replaying `message_received`.

`ChatMessage` has id, sequence, scope, target_id, sender, text, sent_at_unix_ms and
cursor. Cursor orders messages within one logical channel; it is not an account
handle or a cross-channel clock.
A null sender means a server announcement. sequence is the receiving runtime's
observed order, not a global cross-Pod sequence. target_id is an opaque audience,
not a channel to join. sender is a public SessionMember; its peer_id is local to
the sending runtime and must never be used as a global player identity.

## Server

`await announce(scope, text, member = null) -> ChatResult` uses the same
routing and authorization. SERVER needs no player. Other scopes require a current
GamePlayer resolved by SessionServer to select its current audience. The await
requirement is a source API change; migrate existing announcements even when
using SERVER. Games do not supply destination IDs or account lists.

Runtime/RoomService membership owns recipient selection. MPS verifies assignment
and ACTIVE Visit state, derives stable World identity and source RoomRun bindings,
and revalidates recipients before pushing. SDK local audience generations and
client context epochs fence delayed events and replies. ROOM/RUN membership
removal never falls back to another channel. Ending revokes RUN; removing a Room
member revokes ROOM. A child arena cannot join its parent's MAP by reusing a name.

## Limits and delivery

The default GameChatPanel exposes WORLD/MAP/ROOM/RUN. SERVER=0 is retained for
low-level source compatibility, is never an automatic fallback, and has no
history API. Default templates do not offer it as a player channel.

Text must be nonblank and at most 1024 UTF-8 bytes (`text.to_utf8_buffer().size()`;
a Chinese character is usually 3 bytes). Longer text is rejected with `CHAT_INVALID`,
never truncated; GameChatPanel trims its input to the limit. Each admitted connection can
send five new messages/second, with a separate 32-request/second RPC budget.
There are at most eight pending client sends and 32 server receipts per player.
The relay has bounded frames, queues and deadlines. It shares network resources
with gameplay; it has no independent bandwidth reservation.

Duplicate client commands do not publish again; relay event IDs are deduplicated
within a bounded live window. A successful result means authority acceptance,
not receipt by every player. A lost receipt or binding change can produce
CHAT_OUTCOME_UNKNOWN even after a message was sent. There are no automatic
message retries after connection loss. New bindings automatically load retained
history. Managed logical channels use Redis Streams capped at 100 rows/24 hours,
then Pub/Sub for live fan-out. Append/cursor assignment/expiry/publication share
one script. History is authorized before and after Redis I/O; SDK binds each
reply to its current activation, audience and epoch. SDK merges ID-deduplicated
history/live rows in channel cursor order and keeps the newest 100.

MPS history pages have a 12 KiB JSON event budget; SDK additionally bounds the
actual encoded RPC arguments to 12 KiB, preserving the older-page cursor when
trimming for transport. Local MAP/ROOM/RUN use a bounded
GameServer-memory cache (100 messages/24 hours, at most 256 channels). Memory
and Redis eviction/expiry/loss are not durable-archive guarantees. An unavailable
history page does not fall back to another channel or replay an uncertain send.
There is no TEAM scope, offline inbox or moderation service in this contract.

Both game endpoints must install the compatible SDK. `/root/GameWaveChat`
retains schema 1 with additive context/message fields and a new reliable history
RPC; rebuild both game endpoints together. Numeric scope values are unchanged.
MPS's runtime chat WebSocket is separate from the retained lobby
protocol. Upgrade MPS first, then rebuild both game endpoints. No silent fallback
to Platform.chat occurs.
