# Commerce

`GameCommerce` exposes five asynchronous business calls: `getProducts(options)`,
`purchase(product)`, `getOrder(query)`, `confirmOrderDelivery(report)` and
`confirmRefundProcessing(report)`. Each returns `{code, data}` on success (`code`
is zero), or a nonzero code with error information. Optional `delivery_pending`
and `refund_pending` signals carry order IDs and refund operation IDs.

The trusted application Host owns the complete financial purchase flow on Web
and Native: wallet precheck, purchase confirmation or recharge, verified credit,
game-order creation, payment, reconciliation and success feedback. The SDK calls
`commerce.purchase` v1 internally (Native `GameWaveHost.commerce_purchase`) while
games keep the same `await commerce.purchase(product)` call. The SDK owns scoped
product/order reads, delivery/refund reports and pending scans. MPS and Marketing
remain authoritative for atomic quote, balance and debit validation. Checkpoint
policy uses the separate `play.check_access` operation. Games do not handle
credentials, context IDs, Host catalogs, wallet data or platform toast methods.

Generic `GameWaveHostBridge.subscribe()` discovers optional event support
internally. A positive subscription ID may await discovery; unsubscribing or
closing the Host fences callbacks even while discovery or polling is in flight.
Capability-based Host sequence gaps immediately revoke the old native ID while
retaining the game subscription ID. If the shared startup queue exceeds 32
events, the bridge discards the incomplete batch and revokes all active native
IDs before returning to the caller. Recovery attempts run on process callbacks,
one per callback across the bounded registration set, with exponential backoff
and a limit of six attempts. Overflow during replacement consumes an attempt.
A successful replacement delivers its current
snapshot once before queued events. After exhaustion, recovery stops and emits
a `gamewave.host_subscription_recovery` warning with `retry_exhausted`; the
logical ID remains cancellable. Unsubscribe, Host closure and launch replacement
cancel pending recovery. Once recovery settles, managed Web polling continues
only for pending requests. Recovery restores the current state on a best-effort
basis and cannot replay missing events.
This generic mechanism remains available for other Host capabilities; commerce
recovery uses SDK HTTP exclusively, including when an older Host advertises commerce
events. Connecting commerce signals does not discover or poll Host events.

On Native, the SDK serializes background credential acquisition with game-entry
control requests. Games can subscribe during initialization without implementing
their own queue or delaying subscription until the game is ready. Queueing counts
against the operation's existing deadline, and retiring the owner cancels unsent
work. A full internal queue can report `HOST_BUSY`; a failed host dispatch reports
`HOST_CHANNEL_UNAVAILABLE`. Neither response confirms a purchase. Existing host
protocols and optional credential responses retain their compatibility behavior.

## Client: browse and open checkout

In the client scene, retain a handle for its lifetime:

```gdscript
var commerce: GameCommerce

func _ready() -> void:
    commerce = GameCommerce.for_client(self)
    commerce.delivery_pending.connect(_delivery_pending)
    commerce.refund_pending.connect(_refund_pending)

func browse() -> Array:
    var products: Array = []
    var options := {"page_size": 20}
    while true:
        var page := await commerce.getProducts(options)
        if page.code != 0:
            return []
        products.append_array(page.data.products)
        var cursor: Variant = page.data.next_cursor
        if cursor == null or cursor == "":
            return products
        options = {"page_size": 20, "cursor": cursor}
    return products

func buy(quote: Dictionary) -> Dictionary:
    return await commerce.purchase(quote)

func _delivery_pending(order_id: String) -> void:
    # Multiplayer UI can show pending fulfillment. The server recovers independently.
    print("Delivery pending: ", order_id)

func _refund_pending(order_id: String, refund_operation_id: String) -> void:
    print("Refund pending: ", order_id, " ", refund_operation_id)
```

Client and bundled products from `getProducts().data.products` include `name`,
`description` and `icon_url` strings. Server quotes include the original quote
fields and `icon_url`. The client uses the current `i18n.language()` for the
catalog request. MPS looks up that language in the catalog and falls back per
field to English and then the default catalog text. Earlier
gateways remain usable and missing display fields are empty strings. A page
may contain fewer products than requested, so keep following `next_cursor`.
For a selected lookup, pass up to 100 IDs in `product_ids`. The SDK collects
the pages of one batch and returns the matching products in one result.
Pass the complete returned item to `purchase`; no game-side adaptation is needed.
The SDK freezes that item before awaiting the Host. Hosts advertising additive
product-item support receive every current item field, including `name`,
`description` and `icon_url`, for their confirmation and funding UI. Hosts without
that support continue receiving exactly `product_id`, `product_version`,
`current_price_diamonds` and `purchasable`. The public call, operation version and
business result are unchanged. Display fields never authorize payment or enter
financial persistence or service write requests.

The SDK derives player and role from the trusted launch. For a game with partitioned orders, use
`GameCommerce.for_client(self, "s1")`, where `s1` is the game's business server ID.
Use the same ID in `GameCommerce.for_player(player, "s1")` on the server.
Omitting the ID keeps the default partition, including orders created there
before partitioning was enabled. On a server switch, release the old
handle and create and connect a new one for the selected partition. The SDK keeps
each partition's paid-order scans separate; the Host separately scopes purchase records by server ID. Returning to a
partition does not resume a previous purchase call. Product batch requests are
bounded to 32 KiB UTF-8; other HTTP requests remain bounded to 16 KiB and responses
to 64 KiB. Use bounded product pages.

A visible product list does not prove that trusted project/supplier ownership is
configured. `PROJECT_IDENTITY_UNAVAILABLE` from creation requires the platform
operator to check commercial project settings, the author binding and its active
supplier. It occurs before the balance decision; missing coins instead produce
`INSUFFICIENT_FUNDS` during payment. The game must show the failure. After configuration is repaired, the player may
explicitly start a new purchase with a current quote; this creates a new attempt.

Before any order creation or payment, the Host privately checks the wallet. A
sufficient balance with no debt requires explicit purchase confirmation, including
zero-price purchases. Cancelling before order creation returns
`{code: 0, data: {purchase_result: "cancelled", product_id: ...}}`, without invented
order or attempt IDs. The dialog shows the exact selected product and price and
a predicted post-purchase balance. The current catalog supplies product IDs and
quotes, so an unavailable display name is shown as its product ID.

Insufficient funds or debt opens the existing Host cashier. A submitted card
payment is not coin credit: the Host waits for the service-confirmed recharge
outcome and rechecks the wallet. When coins arrive, this invocation automatically
continues only while its caller and launch remain valid. It does
not require another game call or another confirmation after a completed recharge.
If an external credit makes the wallet sufficient before checkout consent, the
Host requests ordinary purchase confirmation instead. Closing/cancelling the
purchase or cashier, account or launch replacement stops later financial dispatch.
Got it only hides the recharge progress card; it does not cancel the purchase.
Late credit stays in the wallet and cannot restart an expired purchase.

The Host persists the immutable quote and purchase attempt before creation, and
the order ID and decimal payment sequence before payment. Its durable record is
separate from recharge recovery and contains no credentials or delivery reports.
The scope includes API/account/game/release/channel/server. Cross-window checkout
requires an exclusive browser lock; unavailable persistence or locking fails
closed. Each fresh explicit checkout is independent of an earlier persisted Host
intent, matching the previous SDK behavior. The Host does not query, resume,
cancel or repay the earlier order before opening fresh consent. It replaces its
local journal only after that consent and before the new invocation writes.
Legacy SDK `user://` journal files are no longer read or replayed.

Earlier unpaid orders retain service expiry and reservation rules. An earlier
paid but undelivered order remains discoverable through `delivery_pending`, using
its original platform_order_id and the game's durable grant receipt to prevent
double delivery. This recovery does not depend on the Host checkout journal.
It resumes when the player/service and its pending subscription are active.
Service refusals such as PURCHASE_IN_PROGRESS or ALREADY_OWNED still apply.

A new explicit `purchase(quote)` gets a new opaque invocation/attempt ID.
Retransmission of the same invocation reuses its ID and immutable arguments, so
it cannot create a second purchase. A changed quote under the same ID is rejected.
Do not automatically repeat purchase after an error. Disable Buy while its call
is active; `COMMERCE_BUSY` also rejects concurrent calls. After verified payment
returns, the Host keeps checkout busy until the previous order's delivery is
complete. Hiding its progress does not release that purchase slot. The game must
perform fulfillment after `await purchase(...)` and enable another purchase only
after delivery completes. A busy refusal has no new attempt or order references.
Use `getOrder` with known references or pending-delivery scans for uncertain results.

Within an active call, an ambiguous creation is queried by the same attempt.
Authoritative `not_found` permits one create retry with that same ID. An ambiguous
payment only queries its original result and never permits another payment
sequence. A strictly correlated `PENDING_PAYMENT`/`INSUFFICIENT_FUNDS` response can
open the cashier and allow one new persisted sequence after verified funding.
The second insufficiency returns an error rather than looping. A quote conflict
requests cancellation of the actual order and reconciles its original attempt;
a concurrent authoritative paid result wins. Only an initial definitive create
refusal proves no order was created and allows its record to be cleared directly.

After payment, the Host verifies `purchase-result` is finished and successful
before returning success to the game. The returned `purchase_attempt_id`,
`platform_order_id` and `product_id` remain the same transaction identifiers.
The game then performs authoritative delivery as usual; waiting for delivery
before returning purchase would block games that start fulfillment after await.

The confirmation keeps its button loading while the Host observes that same order.
Only PAID plus DELIVERED with no refund automatically closes the confirmation and
shows localized **Purchase successful** for three seconds. It does not claim that
the item is ready to use. Recharge-success and purchase-success feedback are
separate. Delivery failure or refund ends the presentation without a success
toast and never changes the already paid result. Closing submitted presentation
only hides it; delivery observation continues while the launch remains active.
Games enable assets only after their own authoritative delivery confirmation.

A timeout, cancellation or disconnected checkout may already have paid. Unknown
outcomes return a nonzero code such as `PURCHASE_OUTCOME_UNKNOWN`; they are not
proof of no debit. Once the SDK hands the invocation to the Host, bridge timeout,
disconnect or caller retirement retains that invocation's `purchase_attempt_id`.
Query the original attempt with
`await commerce.getOrder({"purchase_attempt_id": result.data.purchase_attempt_id})`
when a current commerce handle is available. The attempt ID does not prove an
order exists or payment succeeded. The SDK includes `platform_order_id` only
when a Host unknown reply correlates it to the same attempt; it never invents an
order ID or adopts another attempt from that reply. An explicit `NOT_SUPPORTED`
capability refusal and a `COMMERCE_BUSY` capacity refusal have no transaction
references and do not cancel unsubmitted work. A malformed Host business reply
retains `INVALID_COMMERCE_REPLY` and the local `purchase_attempt_id`, with no
untrusted order reference; use the same original-attempt query to inspect it. Keep
`delivery_pending` connected and deduplicate grants atomically by platform order
ID. Paid orders are discoverable independently of the original quote or Host
journal. `getOrder` inspects state without granting anything. An unavailable real
service never becomes a mock paid order.

Host account wallet/recharge calls keep the application credential and `app_id`
inside the trusted application. Host game-order calls use a separate current
game-scoped credential and private H context. MPS resolves the authenticated
release to its trusted project/version. The SDK separately initializes read
authority and, for `client_only`, private delivery authority; server-backed clients
cannot report delivery. No account token is exported to games.

### Host upgrade requirements

The purchase signature is unchanged, but its financial owner is now the Host.
Updated Native Players expose `commerce_purchase(request) -> Task`. Web uses the
same `commerce.purchase` v1 business operation over the existing private Host
adapter; it does not require an engine patch or a new arbitrary game dispatcher.
Missing purchase capability fails explicitly, with no SDK HTTP create/pay fallback.
The local mock API stays local and does not add real cashier funding.

The registered World and client-only templates have no purchase implementation
to migrate: their public commerce calls and fulfillment APIs remain unchanged.
Games that already call purchase once per Buy action need no new Host or toast
calls. Remove automatic retry loops; retain order queries and pending handlers.

## Client-only delivery and reconnect recovery

After restoring durable game state, attach `delivery_pending` / `refund_pending`
handlers. The client SDK alternates independent pending HTTP pages while those
listeners are present. Each page has at most 20
orders, only one scan is in flight, continuation pages wait at least 250 ms, and
completed or failed streams wait 10 seconds before restarting. Repeat pages may
produce duplicate callbacks; a callback is not permission to grant twice.

For `client_only` releases, retain one `GameStorage.for_client()` personal store and atomically
save assets, the processed order marker and the original report before calling
`confirmOrderDelivery`. Reuse the persisted original report after process restart.
The SDK freezes and reconciles a report during a call; it does not persist a
second game-delivery ledger. See [client-only game data](client-only.md#add-an-in-app-shop)
and the persistence rules below. Missing optional refund notifications do not
block browsing or purchasing.

Web uses its existing scoped launch credential. Native requires the updated
controlled Player and Client: SDK HTTP uses a restricted commerce credential and
a bounded raw byte stream; it never receives the account token or a general Host
context. Older Players fail explicitly. Games do not configure that stream,
authorization, an endpoint override or a new commerce initialization API.

## Server: recover without a client forwarding an order ID

Resolve the current verified player through `SessionServer.player_for_peer()`
or the server's player lifecycle callback. After restoring game state, create
and retain one commerce handle for that admission and attach game handlers:

```gdscript
extends Node

const Fulfillment := preload("res://addons/gamewave_sdk/docs/examples/commerce/fulfillment.gd")
var _commerce: GameCommerce
var _store: GamePlayer.Store

func attach_commerce(player: GamePlayer) -> void:
    _commerce = GameCommerce.for_player(player)
    _store = player.get_store("commerce_progress")
    _commerce.delivery_pending.connect(_deliver_pending)
    _commerce.refund_pending.connect(_refund_pending)

func _deliver_pending(order_id: String) -> void:
    await Fulfillment.deliver(_commerce, _store, order_id)

func _refund_pending(order_id: String, operation_id: String) -> void:
    # Apply your game's idempotent refund policy and persist its original report.
    print("Refund requires reconciliation: ", order_id, " ", operation_id)
```

The SDK internally opens and renews the server's S context from its verified
admission. Concurrent refreshes share one request. Every HTTP call checks the
same account/admission/runtime binding before dispatch and after completion.
Retired handles fail with `ADMISSION_RETIRED`. Owner or runtime teardown settles
all concurrent initialization callers immediately; a late response cannot reopen
the retired context. Resolve a new player and create a
new handle after admission changes; a peer ID alone is not stable authority.
The `for_player` parameter is declared `RefCounted` to keep cold client loading
independent of server classes, but only an actual server-owned `GamePlayer` is
accepted. Arbitrary dictionaries/records are not identity or admission.
The optional `server_id` argument to `for_player` selects the game's
business partition. Use the same ID for client purchase and server fulfillment.

Recovery starts when the relevant game signal has a listener. Connect after
restoring persistent state; remove listeners while that gameplay owner cannot
process work. The SDK scans pending delivery and refunds directly using server
authority, even if the client disconnected immediately after payment. Each page
has at most 20 orders, only one scan request is in flight, and the two lists take
turns. Further pages wait at least 250 ms. Each completed list waits 10 seconds.
Failed scans restart at the first page after 20, 40 and then 60 seconds.
Both lists share initialization backoff. After initialization, each list backs
off independently. Ten consecutive permission denials pause that background
work for the current handle. Transient failures continue at the capped delay.
Once the server starts closing a World Visit or learns it is closing or
terminal, it starts no new background scans for that Visit. In-flight
responses, direct queries and reports keep their existing admission checks.
A successful direct request
resumes paused work. Attach a fresh handle after a new admission as usual.
The cursors are independent. Game callbacks can
repeat until the platform confirms processing; notifications are hints, not
permission to apply a grant twice. No permanent in-memory deduplication hides
an unconfirmed order.

## Persist before reporting

Games own assets, schemas and fulfillment policy. The
[executable game-owned example](examples/commerce/fulfillment.gd) puts asset
changes, the processed order ID and the original report in **one** player Store
record. Its pure CAS transform cancels if that order was already processed.
The saved original `delivered_at`, `granted_items` and optional `cp_grant_id`
are reused after reconnect or restart. The SDK restores integer wire forms for
integral quantities read back from JSON saves; games do not rebuild retained
reports to work around numeric decoding. Separate Store writes do not provide an
atomic transaction. Keep or compact long-lived receipts according to a durable
game policy; deleting them while the platform can still replay an order can
permit duplicate fulfillment. Storage values have their own documented bounds.

An unknown save must be confirmed before sending a delivery report. Use
`resolve_write()` for the current process, or read the durable business receipt
on a fresh admission/process. See [Storage write recovery](storage.md#after-an-unknown-write-outcome).
A transport failure during reporting triggers an authoritative order query. If
delivery is already `DELIVERED`, the SDK returns confirmed success. If the order
remains `PAID`/`PENDING`, unrefunded and deliverable, it replays the frozen original
report once. Other or still-unknown states remain failures and a later recovery
notification can retry. Games must reuse the persisted report on that retry.

A delivery report includes `platform_order_id`, `product_id` and
`delivery_result` (`delivered`, `already_delivered` or `failed`). Successful
fulfillment includes RFC3339 `delivered_at` and nonempty `granted_items`, each
with `asset_id` and a positive integer `quantity`. `cp_grant_id` is optional.
Failed delivery includes a nonempty `delivery_error_code` and optional
`delivery_error_detail`. Never change a saved grant timestamp/items on a retry.

A refund report includes `platform_order_id`, `result` (`processed` or `failed`),
optional `refund_operation_id`, and optional `reason` (required for failure).
The reason has at most 512 UTF-8 bytes, no surrounding whitespace, CR/LF or NUL.
Persist the event's refund operation ID with its report to fence replacement
refund operations. Unknown refund reports are queried before replay, and only
a matching refunded operation is eligible; an already processed refund returns
confirmed success. Game-specific asset reconciliation must also be idempotent.

## Explicit local rehearsal

Only tests or deliberate editor rehearsal use `GameCommerce.for_mock()`.
That isolated in-memory ledger reads `res://commerce/catalog.json` and never
contacts the Host or MPS. It does not establish real payment, persistence,
relogin or multiplayer acceptance. Production callers use `for_client` or
`for_player`; `GameCommerce.new()` alone has no payment backend.

## Transport and failure boundaries

Purchase confirmation, coin selection, checkpoint access checks and an initialized
checkout have no fixed user-wait timeout. The SDK and Host keep the invocation pending until the user
acts, the service reports a terminal outcome, or its owner retires. Got it only
hides recharge progress; verified credit can still continue the live purchase.
For `play.check_access`, await the same invocation while its purchase or voucher
redemption is pending. The Client retains an uncertain voucher request by account
and game and reconciles that original request before enabling another payment.
A paid checkout alone never grants access: the Host rechecks MPS before returning
`eligible`. Existing games must update their SDK copy for the extended SDK wait;
Native also requires a rebuilt external Player and the matching Client.

Discovery, credential acquisition and individual HTTP requests retain their
own network deadlines. Owner retirement sends cancellation for this invocation to the Host.
The Host closes its purchase UI and fences later financial dispatch. Cancellation
does not undo a request already submitted: a late payment may still require
reconciliation under its original order or attempt. Late credit cannot restart
a retired invocation.

`PURCHASE_OUTCOME_UNKNOWN` reports an unresolved outcome; it never authorizes
automatic repurchase. Keep pending-delivery handlers attached, and use returned
`purchase_attempt_id` or `platform_order_id` with `getOrder` when displaying the
original outcome. A new explicit Buy action gets a fresh attempt without querying,
resuming or cancelling the old checkout. The local journal does not fence that
new call on the old payment outcome. Internal retries and same-ID retransmission
keep their original identity and never dispatch another payment after ambiguity.
`INSUFFICIENT_FUNDS` ends this call when its one funding opportunity is exhausted.
Sequences are decimal int63 strings; exhaustion returns
`PAYMENT_SEQUENCE_EXHAUSTED`. `COMMERCE_BUSY` rejects a concurrent checkout.
`PURCHASE_STATE_UNCONFIRMED` blocks financial dispatch until Host persistence is
confirmed. `SESSION_RETIRED` rejects a changed client identity. A product read
that loses its session also returns `SESSION_RETIRED`, including while waiting
for a response. Discard the stale quotes. Once the new game session is ready,
create a fresh client handle and request prices again. Never replay a purchase
as part of a price refresh.

`NOT_SUPPORTED` means the Host does not provide the purchase capability, including
an older Web operation catalog or Native factory. No purchase was submitted;
upgrade the Host/Player before retrying. There is no SDK create/pay or mock
fallback. Other transport failures remain uncertain and require original queries.
SDK HTTP is separate: it owns scoped product/order reads, delivery/refund reports
and pending scans. Each HTTP request has a 15-second bound. Native HTTP needs a
Player with the private fixed-origin stream and dedicated commerce credential;
`NATIVE_COMMERCE_HTTP_UNAVAILABLE` or `NOT_SUPPORTED` means that HTTP path is
unavailable. These HTTP errors do not describe the Host's own financial requests.
Request JSON bodies are at most 16384 bytes; response bodies are at most 65536.
Native additionally bounds request headers to 65536 bytes, response headers to
16384, each complete message to 81920, and each launch to two streams. Each stream
handles one request with `Connection: close`. `HTTP_REQUEST_INVALID` and
`HTTP_REQUEST_TOO_LARGE` reject malformed/oversized requests before dispatch;
`HTTP_RESPONSE_TOO_LARGE` rejects oversized responses; `HTTP_REDIRECT_REJECTED`
never follows another authority. `HTTP_STREAM_CLOSED`, `HTTP_REQUEST_FAILED` and
`HTTP_TIMEOUT` do not confirm the requested read or report; query the original
order to reconcile an uncertain delivery/refund report.
The application owns upstream TLS and fixed-origin validation; SDK HTTPClient
owns HTTP serialization/parsing. A byte-stream fixture establishes transport
behavior, not hosted payment or game fulfillment acceptance.

Checkpoint policy uses the independent
[Host play-access helper](integration.md#host-capabilities). It never gates a game
purchase or opens coin funding. An explicitly configured TEST funding simulation
does not establish real wallet credit; production does not enable it.

## Client business events

On a [supported Host](custom-metrics.md), a real client purchase records
`commerce_purchase_started` when the SDK calls the Host and
`commerce_purchase_result` with `ok`, `cancel` or `error` when it returns.
The first event measures a request to the Host. It does not prove that the
cashier became visible. Client delivery reports record
`commerce_delivery_result` on confirmation or error, skipping known
idempotent replies and already-delivered reports. Mock commerce emits none.

Use the client source, category `commerce` and property `sku` to group by
catalog product ID. Order IDs and payment payloads are excluded. These events
share the asynchronous client budget and can be dropped. They do not authorize
grants, establish payment or change the purchase result. Keep authoritative
server fulfillment separate and record it only after applying the grant.
