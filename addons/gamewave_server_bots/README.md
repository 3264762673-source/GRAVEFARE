# Server Bots

After the Bot is admitted and its controls stream has started,
`bot.queue_action(my_action)` queues a typed `SimAction` through the same
authoritative validation and action-history path used by human players. Set the
game's action fields (round, weapon, aim, etc.) from server observations.
`OK` confirms queuing, not a hit or committed result; observe the game's normal
committed events. No replica, game-authored prediction clock or direct damage
shortcut is needed. Controls remain `bot.set_controls(my_controls)`.
Action submission returns `ERR_UNAVAILABLE` before entry/controls or after
retirement/lease expiry, `ERR_INVALID_DATA` for an unsupported action, and
`ERR_BUSY` after 16 submissions in one network tick. Retry only according to the
game's action cadence while the same Bot is active.

Give a game-controlled character a player identity and a seat in your World. Your server decides when to add a Bot and supplies its movement or actions. The add-on handles admission, expiry and departure.

With Bot borrowing enabled on your developer account, use the usual `gamewave init` or `gamewave sdk update gamewave_sdk`. Updating an existing project also installs the add-on after permission is granted. Select the same SDK channel as your project, or use `--local /path/to/godot-sdk` during SDK development.

## Reserve seats before the server starts

For a World game, set `match.bot_reserved_seats` next to `match.max_players` in
the project's `manifest.json`, then publish the release. For example, add
`"bot_reserved_seats": 2` to the existing `"match"` object of an eight-player
World. The optional integer defaults to zero. Its maximum is `max_players - 1`
so one human can enter and start the game.

MPS counts incoming players and holds these seats from the first placement.
The game still chooses when to borrow. A single confirmed party larger than
`max_players - bot_reserved_seats` may use enough empty Bot seats to enter
together. With eight seats and two reserved, seven friends can occupy seven
seats and eight friends can occupy all eight. An already claimed Bot (including
one that is joining) keeps its seat. Independent arrivals each count as one.
The reduction applies to this runtime generation.

## Choose a lifetime on the game server

```gdscript
var bots := ServerBots.attach(server)
var bot := await bots.borrow_bot("main", Player, initial_state, ServerBots.WORLD_SESSION)
if bot != null:
    bot.set_controls(controls)
```

The existing three-argument call uses `ServerBots.LEASED`. Its platform lease
defaults to 20 minutes. To keep the same account, character and state, call
`await bots.extend_lease(bot)` before expiry. It returns a boolean. On failure
the current deadline still applies. Read `bot.expires_at` or observe `bot.expired`.

Choose `ServerBots.WORLD_SESSION` to have the SDK renew while a human remains
in this runtime. The last human leaving triggers the existing empty-World grace
(default three seconds), followed by ordinary Bot departure. Closing the server
also returns its Bots. A replacement runtime borrows fresh accounts. Finite
platform leases reclaim accounts after crashes or loss of connectivity. The SDK
starts renewal halfway through the playable lease. Transient connection errors,
timeouts, rate limits and server errors trigger retries after 5, 10, 20, 40 and
then 60 seconds while the lease is valid and a human is present. A rejected
permission or an ended lease stops automatic retries. Once MPS observes an
empty World, its worker can close remaining World-session Bot visits after the
World close grace period (60 seconds by default), even if the SDK return is lost.
`bots.return_bot(bot)` releases either kind early.
If a managed borrow reply is lost, the SDK retries with the original request
ID and lifetime. Switching lifetimes first recovers and returns the old
reservation, or waits for MPS to confirm it ended.

If hosted Bot admission loses its reply, the SDK confirms the original operation
through the matching MPS confirmation endpoint; it does not resend admission.
A confirmed late admission follows normal Visit closure if the Bot has already
left. Failed account returns remain tracked with backoff capped at 30 seconds
until the playable lease deadline. No game-side retry or save-state handling is
needed. An older MPS without confirmation support, an unavailable service or an
expired lease can still leave the outcome unconfirmed. Existing published server
packages and historical failed World upgrades are not repaired by this update.

Custom account adapters use the same zero-argument `claim()` in both modes.
The SDK drives the chosen lifetime. To support `WORLD_SESSION`, implement
`renew(identity, generation)` and return `remaining_ms` and `expires_unix`.
Return `{"retryable": true}` for a transient renewal failure.

Update MPS (schema 105) before publishing this option with the matching CLI and
server add-on. Existing manifests can omit the field. A local direct preview
uses mock accounts; platform placement is exercised on MPS.

## Run the walking Bot example

Follow [Set up and tune walking Bots](docs/configurable-population.md) to run one server and one client. With the defaults, once one human is present, up to two Bots join and walk. A second human joining makes the Bots leave.

Use **Game configuration** to change the Bot limit, human threshold or join delay, or to turn automatic Bots off. To give the Bots your own behavior, edit `_walk()` in the same controller.

Local direct servers use mock Bot accounts automatically. Hosted servers borrow platform accounts with their runtime assignment.
