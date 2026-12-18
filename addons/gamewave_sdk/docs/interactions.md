# Optional 3D interactions

Use this capability for a primary action on a nearby server entity: a chest,
resource, door, NPC or switch. The server chooses one nearest eligible target;
the client displays that offer and requests that exact target. A change in
proximity never silently redirects an in-flight request.

Requires a Node3D Character and the same SDK with `"interactions": true` on
**both** `GameSession.start` and `SessionServer.start`. The default is disabled.
It supports Typed EntitySync and legacy server entities; rooms and Storage are
optional. Typed subjects use their canonical map, generation and AOI view,
independently of connection IDs. Do not mix typed Players with legacy entity_scenes.
Rebuild both endpoints when enabling it. `GameSession` can reach `READY` while
interaction negotiation is pending. If negotiation fails, interaction requests
return `INTERACTION_PROTOCOL_MISMATCH` and the session stays playable. A disabled
client remains compatible and sends no interaction messages. In a managed World,
scene readiness and confirmed arrival still gate gameplay readiness.

## Smallest integration

1. Add EntitySync to the object scene and spawn it with `SessionServer.spawn`
   using a typed State. Generate the simulation catalog for both endpoints as
   described in [typed simulation](simulation.md). Legacy-only games may
   still register `entity_scenes` and use `spawn_entity`.
2. Add exactly one direct `InteractionTarget3D` child to the server entity scene.
   Set `max_distance` in scene units (default 2). Its transform is the interaction
   anchor. `enabled = false` disables the target for everyone.
3. Extend that child script. `_get_offer(player, character)` is a **pure server
   query**, called periodically and again before execution. Return null to hide,
   `InteractionOffer.available(action, key, fallback, params)` to allow, or
   `InteractionOffer.blocked(action, key, fallback, reason, params)` to display a
   disabled prompt. Callbacks receive the verified `GamePlayer` and current
   Character; a peer ID is never an account identity.
4. Implement synchronous `_interact(player, character, action) -> SessionResult`.
   Check game rules, update game state once, then return the result. Do not await,
   perform network I/O or mutate state in `_get_offer`.

The shipped [shared pickup](examples/interactions/main.gd),
[target](examples/interactions/pickup_target.gd) and
[scene](examples/interactions/pickup.tscn) are a complete minimal caller. The
pickup's server-owned `claims` belongs to the game. Two players may see its offer;
only the first valid callback consumes it. This example has no persistence or UI.

Client input and UI stay in the game. Register an InputMap action in
`project.godot`, apply menu/chat/focus gates, and call from a fresh press:

```gdscript
# Client game script; session is the ready GameSession started with interactions.
func interact() -> void:
    var offer := session.interactions.current_offer
    if offer == null or not offer.enabled: return
    var result := await session.interactions.request(offer).wait_for_result()
    if result == null: return # Local waiter cancelled / session retired.
    if not result.ok:
        show_game_error(result.code) # Game-owned localization/presentation.
```

Connect `session.interactions.offer_changed` to update a prompt; null clears it.
Gameplay can enter `READY` while the optional interaction lease is pending.
Wait for an offer before responding to input. An unavailable or incompatible
interaction channel leaves movement and the rest of the session available.
Use `i18n.text(offer.label_key, offer.fallback_text, offer.params)` and the current
InputMap binding. Offers are detached views. Treat their SDK identity as opaque;
never construct a client-side offer or infer authority from a label. Public offer
fields are `action`, `label_key`, `fallback_text`, `enabled`, `reason`, `params`.
Payloads accept bounded plain values, never Nodes, Resources or credentials.

## Ownership and extension

| SDK owns | Game owns |
| --- | --- |
| Current Player/Character binding, map epoch, target generation and AOI view | Health, inventory, region, quest and cooldown rules |
| Nearest eligible target and authoritative 3D range at execution | Offer text, localization, input action, highlight, animation and sound |
| Reliable request/result routing, one in-flight operation and bounded receipts | Personal or shared consumption, reward amounts and atomic state changes |
| Cancellation, timeout, stale-reply rejection and transfer/leave cleanup | Versioned save schema and WorldPersistence capture/restore |

For personal loot, `_get_offer` checks that player's game-owned claim flag.
`_interact` checks it again, updates the flag and reward together synchronously,
and returns success. Keep the shared entity alive for other players. For shared
loot, use one server-owned consumed field as in the example. For a portal, reserve
one game-owned travel operation synchronously, defer the existing asynchronous
travel flow, and return `{"effect": "travel_requested"}`. Report arrival and save
confirmation through their owning APIs; interaction success does not establish them.

All accepted callbacks run serially on the server main thread, outside RPC
handlers and rollback replay. The SDK verifies live identity, target generation,
map/view, finite distance strictly below `max_distance`, and a current matching
action. A hidden/disabled/out-of-range target rejects; another target is never
substituted. Equal-distance ties use the stable entity ID. Disabled offers take
part in selection; hidden offers do not. There is no line-of-sight or facing
requirement unless the game's query implements it.

## Results, retries and lifetime

`request(offer)` returns the existing `SessionOperation`; inspect its result.
`is_busy()` remains true during uncertain recovery, including after cancelling a
local waiter. Cancellation cannot undo a server effect.

- A request ID is allocated once in the current verified binding. Retries send
  the same frozen target and ID. The server retains the last 64 receipts and a
  monotone sequence high-water mark; evicting a receipt cannot re-execute it.
- Five seconds without a result completes the waiter with
  `INTERACTION_OUTCOME_UNKNOWN`. Same-ID recovery continues for up to fifteen
  seconds total. Late success retires the in-flight request but never changes
  the already returned UNKNOWN result. Reconcile from authoritative game state.
- If recovery remains uncertain, `INTERACTION_RECOVERY_REQUIRED` blocks new
  intents until re-entry. Do not automatically create new IDs on errors.
- Target disappearance, AOI exit, Character replacement, transfer, leave and
  close invalidate the old view. Old replies cannot affect a new activation.
  Closing releases the client endpoint immediately; a new session does not need
  to wait for the old node's deferred deletion.
- Deduplication is in-memory and binding-scoped, not durable exactly-once across
  server restart or re-entry. Persisted game flags still prevent duplicate loot.
- Success means the synchronous game action was applied. It is **not** a Storage
  receipt, completed travel, or completed external transaction. Use
  [WorldPersistence](world-persistence.md) for durable progress.

Common SDK codes: `INTERACTION_NOT_READY`, `INTERACTION_PROTOCOL_MISMATCH`, `INTERACTION_BUSY`,
`INTERACTION_TARGET_STALE`, `INTERACTION_OUT_OF_RANGE`,
`INTERACTION_TARGET_UNAVAILABLE`, `INTERACTION_RATE_LIMITED`,
`INTERACTION_OUTCOME_UNKNOWN`, `INTERACTION_RECOVERY_REQUIRED`. Invalid sequence,
changed duplicate payload and expired receipts force conservative recovery. Game
rejections use game-owned codes, for example `GAME_ALREADY_COLLECTED`.

With Player3D, interactions additionally wait for the local appearance view
or a real fallback. The loading placeholder does not qualify. This gate covers
interactions only; it is not a general movement/damage readiness policy.

## Verify a game integration

Test personal and shared consumption, simultaneous players, repeated intent,
dropped replies, cancellation, stale target/generation, range, cooldown, death,
map transfer, leave/rejoin and saved flag restoration. Keep game business tests
separate from SDK protocol tests. The repository's `run_interaction_test.py`
runs the shared example over real local ENet or mixed ENet/native WebRTC with a
dropped receipt, in Snapshot or Rollback mode (`--mode`); signaling is a loopback fixture. Neither those tests nor formal
models establish hosted admission, public TURN, browser behavior or durable saves.
