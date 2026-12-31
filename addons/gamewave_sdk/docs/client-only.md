# Client-only games

Select `"runtime_kind": "client_only"` in the release's manifest. An authenticated
GameWave launch of that release grants access to the current account's personal cloud
data and leaderboards. The game loads without a gameplay server or prewarm.
Cloud operations require network access. The platform checks the published
release and account for each request. A game cannot choose a player ID, a shared
World store, or a server-authoritative leaderboard.

The same scene and data API run in the Web host and the desktop GameWave
Player. The desktop release needs a controlled native pack for the player's
platform. After the main scene is ready in a signed-in public launch, the SDK
signals entry to the host for the player's play history. Saving and submitting
a score are independent of this signal.

For tutorial, level or order funnels, follow the
[client business event guide](custom-metrics.md#record-a-client-observation).
A supported Host can collect these without a gameplay server.

## First playable frame

In the client scene root, call `GameWave.set_play_state(GameWave.PlayState.WAITING)`
in `_enter_tree()` before the first draw or any `await`. Platform retains a
cold-launch state reported before `Platform._ready()` creates its observer;
repeating the call at the start of `_ready()` remains safe for compatibility
with older SDK versions. Keep it through the
opening screen, required warmup or save restore, failures and retries. Call
`GameWave.set_play_state(GameWave.PlayState.PLAYING)` when the game is visible
and accepts gameplay input. A game that starts immediately can do both in the
same frame. No multiplayer session is needed.

In `godot-client-only`, see `scenes/main.gd`. The title and leaderboard can draw
while waiting. `_start()` starts the run and hides the cover before reporting
`PLAYING`. Optional cloud reads do not block play. The SDK can then observe
[`first_playable_frame` on the next eligible draw](playtime.md#first-playable-frame).

## Performance monitoring

The SDK starts frame monitoring for a `client_only` or legacy `local` launch.
For direct local runs, the template sets `platform_sdk/mode="single"` in
`project.godot`. No session or monitoring calls are required in the scene.
A frozen preview starts sampling only after a successful reveal.

Expect a `gamewave.monitoring_snapshot` every ten seconds and a best-effort
final report on exit. Uploads require a configured telemetry route. Snapshots
and client errors use the launch release without a multiplayer connection.
Set `gamewave_sdk/monitoring=false` in the project settings to disable automatic
snapshots. This leaves client error reporting enabled.

## Host upgrades

Upgrade the SDK and rebuild the release using the normal platform tooling; game
scripts keep the same session, commerce, Storage and save calls. Compatible Hosts
retain deprecated interfaces while adding the capability ABI. This SDK selects
the advertised ABI first even when old methods still exist, and keeps legacy
adapters for older Hosts. Missing or invalid required capabilities remain explicit
failures; a failed write is never retried through a different transport.

The platform retires old interfaces only after every launchable release and
active session has migrated. SDK version alone does not establish acceptance:
test the actual exported game on the supported Native and Web runtimes.

## Add an in-app shop

Read [Commerce](commerce.md) before adding a shop. Use
`GameCommerce.for_client(self)` and keep calling `await commerce.purchase(product)`
(`GameCommerce.purchase(product)`) on Web and Native. The trusted Host
coordinates the complete financial purchase flow (`commerce.purchase` v1 on Web,
`GameWaveHost.commerce_purchase` on Native): wallet precheck, purchase
confirmation or coin recharge, verified credit, order creation, payment,
reconciliation and success feedback. The SDK delegates checkout to the Host
without SDK HTTP create/pay fallback, and owns private initialization, context
renewal, scoped product/order queries (`getProducts`, `getOrder`),
delivery/refund reports (`confirmOrderDelivery`, `confirmRefundProcessing`),
and independent pending/refund scans (`delivery_pending`, `refund_pending`).
The game sends only product, query and report business fields.

Handle purchase outcomes distinctly without automatic repurchase:

- Missing Host purchase capability fails explicitly with `NOT_SUPPORTED` (never
  falling back to SDK HTTP order creation or a simulated mock paid order); a
  concurrent checkout fails with `COMMERCE_BUSY` without transaction references.
- Confirmed cancellation before order creation returns
  `{code: 0, data: {purchase_result: "cancelled", product_id: ...}}` without
  invented attempt or order IDs. When the Host confirms cancellation after
  order creation with a matching `purchase_attempt_id` and valid
  `platform_order_id`, the SDK preserves `code: 0`,
  `purchase_result: "cancelled"`, and both IDs.
- Unresolved outcomes after submission—such as disconnect, timeout, caller
  retirement, cancellation whose final state cannot be confirmed, or an
  ambiguous Host reply—may already have paid and return
  `PURCHASE_OUTCOME_UNKNOWN`, retaining the invocation's `purchase_attempt_id`
  (and a correlated `platform_order_id` only when confirmed on that attempt).
- Malformed Host business replies after submission (such as invalid fields or a
  mismatched `purchase_attempt_id`) return `INVALID_COMMERCE_REPLY` and retain
  only the local `purchase_attempt_id` without untrusted order references.

Each fresh explicit `purchase(product)` starts a new attempt rather than
resuming an earlier SDK journal. Never repeat `purchase` automatically after an
error, unknown outcome, or malformed reply: query the original attempt with
`getOrder` and rely on `delivery_pending` and `platform_order_id` deduplication
to prevent duplicate charges or grants.

For client-only fulfillment, keep one `GameStorage.for_client()` personal
store for the inventory. In one pure `update()` transform, change assets and save the order ID
plus its original delivery report. Confirm the save before reporting delivery.
On a repeated event or relogin, reuse that saved report and skip the asset grant.
Refund handlers apply and save the game's idempotent reconciliation before
calling `confirmRefundProcessing`.

Put a release's publication catalog at `commerce/catalog.json` and reference it
from `manifest.commerce.catalog_path`. The live shop reads platform products;
only explicit `GameCommerce.for_mock()` rehearsal reads the bundled catalog.
A missing Host returns an error (such as `NOT_SUPPORTED` for `purchase`) and
never a simulated paid order.

## Check play access at a checkpoint

Call `GameWave.reach_checkpoint()` and gate the transition:

```gdscript
func on_stage_complete() -> void:
    if await GameWave.reach_checkpoint():
        enter_next_stage()
```

The game supplies `enter_next_stage()`. The SDK sends only
`{trigger: "checkpoint"}` through the Host's `play.check_access` operation, which
queries the current platform play policy without opening UI. Only an eligible
Host result permits progression. A missing Host (including local editor `F5`),
denial, pending result, closed runtime or replaced `auth.generation` returns
`false`. The optional label remains source compatible and is never sent. Runtime
and auth generation are rechecked after every wait. This policy is independent
of purchase funds and never opens a cashier or makes membership a game-purchase
prerequisite.

> **Legacy compatibility**: The legacy client-only session wrapper has been
> removed from new SDK source packages in favor of `GameStorage.for_client()`,
> `GameLeaderboards.for_client()`, and `GameWave.reach_checkpoint()`. Backend
> HTTP endpoints (`/v1/me/storage/*` and `/v1/me/leaderboards/*`) remain
> permanently wire-compatible so already published releases keep running
> without republishing (pre-cutover `:client_only` isolated-namespace HMAC
> records/receipts are intentionally not migrated across the unified
> `user_<player_id>` cutover).

## Save progress

In a client scene, open `GameStorage.for_client()` (no `self` argument and no
`storage` section in `manifest.json` are needed for `client_only` releases) and
keep the store handle for your save slot. Guard reads with
`if loaded.ok and loaded.record.found:` so pressing `F5` locally in the Godot
editor without a Host session safely receives `SCOPE_DENIED` on the same frame
and falls back to your local default:

```gdscript
var level := 1
var storage := GameStorage.for_client()
var levels := storage.get_store("highest_level")
var loaded := await levels.get_entry()
if loaded.ok and loaded.record.found:
    level = int(loaded.record.value)

var saved := await levels.update(func(current: SdkStorageRecord) -> Variant:
    return maxi(int(current.value), 9) if current.found else 9)
if not saved.ok and saved.error.code == "OUTCOME_UNKNOWN":
    saved = await levels.resolve_write()
if not saved.ok:
    push_warning(saved.error.code)
```

An update can call its pure transform up to three times after confirmed
revision conflicts. Return null to keep the current value. A write is saved
only after a successful receipt. If its outcome is uncertain, call
`resolve_write()` on the same store in this session before submitting another
update. For a pending or unknown receipt, resolution resends the original attempt and its value. It can remain uncertain while offline. A host-owned game
session handles renewal; returning from a suspended tab may briefly delay an
operation. `PREVIOUS_WRITE_UNCONFIRMED` means the pending write belongs to an
earlier update. The new transform has not run. If an exact replay is rate-limited
or refused, its original receipt can still arrive. Keep the handle and call
`resolve_write()` again. `OPERATION_EXPIRED` means the receipt window closed
with the outcome unknown. Read the current record and reconcile the game action
before starting a new write. An unavailable host returns `AUTH_HOST_RENEWAL_REQUIRED`; waiting
past the request deadline returns `AUTH_HOST_RENEWAL_TIMEOUT`. Invalid host
metadata returns `AUTH_SESSION_INVALID`, and an inconsistent renewal returns
`SESSION_BINDING_MISMATCH`. Verify a new in-game request after the host
restores the same login. Account changes retire old handles. The editor and multiplayer
releases have no client-only cloud grant.

## Update a score and display the leaderboard

Each named board stores one signed integer per player. Games choose how to
update it. For example, keep the highest points total and show the top ten:

```gdscript
var board := GameLeaderboards.for_client().get_board("points")
var saved := await board.update(func(current: SdkLeaderboardRecord) -> Variant:
    return null if current.found and current.value >= points else points,
    {"metadata": {"stage": 3, "items": ["sword", "shield"]}})
if not saved.ok and saved.error.code == "OUTCOME_UNKNOWN":
    saved = await board.resolve_write()
if saved.ok:
    var ranking := await board.get_sorted(false, 10)
    if ranking.ok:
        for entry in ranking.entries:
            print(entry.display_name, " ", entry.value, " ", entry.metadata)
```

Optional `{"metadata": value}` attaches non-indexed display JSON (canonical UTF-8
≤ 2048 bytes) to the score record. Omit `metadata` to preserve the existing
payload, pass `{"metadata": null}` to clear it. `metadata` is never sorted or
filtered on the backend.

Use `await board.get_entry()` to read the current player's record. A missing
record has `found == false`; zero is a valid score. Values range from
-9007199254740991 to 9007199254740991. Returning null skips a write.
The store's conflict and uncertain-write recovery rules also apply to boards.

`get_sorted(ascending := false, page_size := 20, cursor := "")` defaults to
highest score first. Keep the direction and page size (1–100) when passing back
`ranking.next_cursor`. An empty cursor marks the end. For a time trial, keep
the lower time in the transform and read `get_sorted(true, 10)` to show the
fastest players first. Players submit their own values. MPS supplies the
display name from the verified identity and isolates each game and channel.

Player identity follows [the game-scoped contract](storage.md#game-scoped-player-identity).
The trusted host supplies a scoped self identity and renews it without changing
its mode or player ID. No account token fallback is permitted for opaque players.

## Best practices for client-only saves and commerce

- **Keep atomic state in one primary Store (256 KiB limit):** Store currencies,
  consumable inventory, and commerce order IDs/delivery reports together in a
  single Store so each `update()` commits them atomically. Keep hot saves under
  **128 KiB** (`SdkStorageSize.SOFT_WARN_BYTES`) to avoid soft-size warnings and
  slow weak-network writes; split large static or non-transactional data (codex,
  lifetime stats) into secondary Stores.
- **Flush critical mutations immediately and on focus loss:** Do not debounce
  commerce fulfillment, gacha rolls, or stage-clear rewards—call `update()`
  immediately. To reduce the browser tab-close window without relying on
  `pagehide`, also flush pending non-critical state on
  `NOTIFICATION_APPLICATION_FOCUS_OUT` / `NOTIFICATION_WM_WINDOW_FOCUS_OUT`.
- **Handle multi-device takeover and transient errors explicitly:** The Host
  enforces single-active-client ownership across Web and Desktop (`client_only`
  included), and stale writes fail with `PLAYER_OWNER_FENCED` (409). On any
  write failure, never overwrite newer cloud data blindly: call `resolve_write()`
  for `OUTCOME_UNKNOWN`, retry with bounded backoff on
  `AUTH_HOST_RENEWAL_TIMEOUT`, and prompt the player to refresh if `revision`
  changed on another device.
- **Understand the client-only security boundary:** In `client_only` mode,
  gameplay logic, RNG, and storage payloads run on the player's machine (and on
  Web can be inspected or modified in browser DevTools). Client-side encryption
  or obfuscation cannot prevent offline save-scumming, memory editing, or
  leaderboard spoofing; competitive or high-value authoritative economies require
  server-backed execution.
