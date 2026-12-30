extends Node
## Host-owned purchase; scoped HTTP reads, delivery reports and bounded pending scans.

const ClientHttp := preload("res://addons/gamewave_sdk/commerce/client_http.gd")
const Contract := preload("res://addons/gamewave_sdk/commerce/client_contract.gd")
const _RandomBytes := preload("res://addons/gamewave_sdk/platform/contracts/common/random_bytes.gd")
const PAGE_SIZE := 20
const PRODUCT_TEXT_PAGE_SIZE := 12
const PAGE_INTERVAL_MS := 250
const SCAN_INTERVAL_MS := 10000
const REPORT_FIELDS := ["platform_order_id", "order_delivery_state", "delivery_status", "refund_status", "refund_operation_id", "cp_process_status", "cp_processed_at", "refunded_at", "refunded_diamonds", "entitlement_action", "idempotent", "reason"]

class Refresh extends RefCounted:
	signal completed
	var result: Dictionary

class PurchaseRun extends RefCounted:
	var active := true
	var submitted := false
	var observer: ClientHttp.ObservationOwner
	var sku := ""
	var request_id: String
	var result: Dictionary = {}

class Scan extends RefCounted:
	var topic: String
	var operation: String
	var cursor := ""
	var due := 0
	var listening := false
	func _init(name: String, path: String) -> void:
		topic = name
		operation = path

var _owner: WeakRef
var _server_id: String
var _http: Node
var _binding: ClientHttp.Binding
class Context extends RefCounted:
	var id: String
	var expires: float

var _purchase_context: Context
var _delivery_context: Context
var _delivery_mode := ""
var _refresh: Refresh
var _purchase: PurchaseRun
var _host: GameWaveHostBridge
var _opening := false
var _closed := false
var _scan_busy := false
var _next_stream := 0
var _next_tick := 0
var _scans: Array[Scan] = [Scan.new("delivery_pending", "orders/pending"), Scan.new("refund_pending", "refunds/pending")]
signal _opened

func configure(owner: GameCommerce, server_id: String) -> void:
	_owner = weakref(owner)
	_server_id = server_id
	_http = ClientHttp.new()
	_http.configure(self)
	add_child(_http)

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS

func _valid() -> bool:
	return not _closed and is_instance_valid(_http) and _http.current(_binding)

func _alive(run: PurchaseRun) -> bool:
	return _valid() and (run == null or (run.active and _purchase == run))

func _open() -> Dictionary:
	if _closed: return _failure(-6, "CLIENT_CLOSED")
	var resolved: Dictionary = await _http.resolve()
	if resolved.code != 0: return resolved
	if _binding == null:
		_binding = _http.binding()
		if _binding == null: return _failure(-6, "NOT_SUPPORTED")
	return {"code": 0} if _valid() else _failure(-5, "SESSION_RETIRED")

func _bridge() -> GameWaveHostBridge:
	if _closed: return null
	if _opening:
		await _opened
		return _host if not _closed else null
	if is_instance_valid(_host): return _host if not _host._closed else null
	_opening = true
	var host := await GameWave.host_bridge()
	if not _closed: _host = host
	_opening = false
	_opened.emit()
	return _host if not _closed else null

func _ensure_context(run: PurchaseRun = null) -> Dictionary:
	var opened := await _open()
	if opened.code != 0: return opened
	if not _alive(run): return _failure(-2, "PURCHASE_OUTCOME_UNKNOWN")
	if _purchase_context != null and Time.get_unix_time_from_system() + 5 < _purchase_context.expires and (_delivery_mode == "server" or (_delivery_context != null and Time.get_unix_time_from_system() + 5 < _delivery_context.expires)): return {"code": 0}
	if _refresh != null:
		var waiting := _refresh
		await waiting.completed
		return waiting.result if _alive(run) else _failure(-5, "SESSION_RETIRED")
	var operation := Refresh.new()
	_refresh = operation
	var body := {} if _server_id.is_empty() else {"server_id": _server_id}
	var result: Dictionary = await _http.request("init", body, _binding, "")
	if _alive(run) and result.code == 0:
		var data: Dictionary = result.data
		var purchase := _decode_context(data.get("purchase"))
		var delivery := _decode_context(data.get("delivery"))
		if not Contract.only(data, ["purchase", "delivery", "delivery_mode"]) or purchase == null or data.get("delivery_mode") not in ["client", "server"] or (data.delivery_mode == "client" and delivery == null) or (data.delivery_mode == "server" and data.has("delivery")):
			result = _invalid_reply(result, "init_context")
		else:
			_purchase_context = purchase
			_delivery_context = delivery
			_delivery_mode = data.delivery_mode
	elif not _alive(run): result = _price_failure(_failure(-5, "SESSION_RETIRED"), "binding", result)
	operation.result = result
	_refresh = null
	operation.completed.emit()
	return result

static func _decode_context(value: Variant) -> Context:
	if not value is Dictionary or not Contract.only(value, ["context_id", "expires_at"]) or not Contract.identifier(value.get("context_id"), 4096): return null
	var expiry := Contract.expiry(value.get("expires_at"))
	if expiry <= Time.get_unix_time_from_system(): return null
	var result := Context.new()
	result.id = value.context_id
	result.expires = expiry
	return result

func _call(operation: String, body: Dictionary, read := false, run: PurchaseRun = null) -> Dictionary:
	var ready := await _ensure_context(run)
	if ready.code != 0:
		if operation == "products": return _price_failure(ready, "binding" if _symbol(ready) == "SESSION_RETIRED" else "init")
		return ready
	if not _alive(run): return _retired_call(operation)
	var reporting := operation in ["orders/delivery-report", "refunds/report"]
	var used := _delivery_context if reporting else _purchase_context
	if used == null: return _failure(-5, "SCOPE_DENIED")
	var result: Dictionary = await _http.request(operation, body.duplicate(true), _binding, used.id)
	if not _alive(run): return _retired_call(operation, result)
	if _symbol(result) == "SESSION_INVALID":
		if _purchase_context == used or _delivery_context == used:
			_purchase_context = null
			_delivery_context = null
		if read: return await _call(operation, body, false, run)
	return result

static func _retired_call(operation: String, reply: Dictionary = {}) -> Dictionary:
	if operation == "products":
		return _price_failure(_failure(-5, "SESSION_RETIRED"), "binding", reply)
	return _failure(-2, "PURCHASE_OUTCOME_UNKNOWN")

func request(operation: String, body: Dictionary) -> Dictionary:
	if operation == "commerce.get_products":
		var owner: ClientHttp.ObservationOwner = _http.observation_owner(_binding) if is_instance_valid(_http) else null
		var result := await _request_products(body)
		if result.code == 0: return result
		var safe := _safe(result)
		if is_instance_valid(_http):
			_http.report_price_failure.call_deferred(
				owner, safe.code, safe.error, result.get("stage", "input"),
				result.get("response_status", 0), result.get("response_trace_id", ""))
		return safe
	if not ClientHttp.CanonicalJson.encode(body, ClientHttp.MAX_REQUEST).ok: return _failure(-4, "INVALID_INPUT")
	var frozen := body.duplicate(true)
	match operation:
		"commerce.purchase":
			if not Contract.only(frozen, ["product"]) or not Contract.quote(frozen.get("product")) or not frozen.product.purchasable: return _failure(-4, "INVALID_INPUT")
			return await _purchase_product(frozen.product)
		"commerce.get_order":
			if not Contract.query(frozen): return _failure(-4, "INVALID_INPUT")
			var reply := await _call("orders/query", frozen, true)
			if reply.code != 0: return _safe(reply)
			var order := Contract.order(reply.data)
			if order.is_empty() or (frozen.has("platform_order_id") and order.platform_order_id != frozen.platform_order_id) or (frozen.has("purchase_attempt_id") and order.get("purchase_attempt_id") != frozen.purchase_attempt_id): return _failure(-7, "INVALID_COMMERCE_REPLY")
			return {"code": 0, "data": order}
		"commerce.confirm_order_delivery":
			if not Contract.delivery(frozen): return _failure(-4, "INVALID_INPUT")
			var observer := _observation_owner()
			var reply := await _report("orders/delivery-report", frozen)
			var data: Variant = reply.get("data")
			if frozen.delivery_result != "already_delivered" and not (data is Dictionary and data.get("idempotent") == true):
				var confirmed: bool = reply.get("code") == 0 and data is Dictionary and data.get("delivery_status") == "DELIVERED" and frozen.delivery_result == "delivered"
				_observe(observer, "commerce_delivery_result", frozen.product_id, "ok" if confirmed else "error")
			return reply
		"commerce.confirm_refund_processing":
			return await _report("refunds/report", frozen) if Contract.refund(frozen) else _failure(-4, "INVALID_INPUT")
	return _failure(-6, "NOT_SUPPORTED")

func _report(operation: String, frozen: Dictionary) -> Dictionary:
	var ready := await _ensure_context()
	if ready.code != 0: return _safe(ready)
	if _delivery_mode != "client": return _failure(-5, "SCOPE_DENIED")
	var reply := await _call(operation, frozen)
	if reply.code == 0: return {"code": 0, "data": Contract.fields(reply.data, REPORT_FIELDS)}
	if _definitive(reply) and _symbol(reply) != "SESSION_INVALID": return _safe(reply)
	var queried := await _call("orders/query", {"platform_order_id": frozen.platform_order_id}, true)
	if queried.code != 0: return _safe(reply)
	var order := Contract.order(queried.data)
	if order.is_empty() or order.platform_order_id != frozen.platform_order_id or (frozen.has("product_id") and order.product_id != frozen.product_id): return _failure(-7, "INVALID_COMMERCE_REPLY")
	if operation == "orders/delivery-report":
		if frozen.delivery_result != "failed" and order.delivery_status == "DELIVERED":
			return {"code": 0, "data": {"platform_order_id": frozen.platform_order_id, "order_delivery_state": "confirmed", "delivery_status": "DELIVERED", "idempotent": true}}
		if order.delivery_status != "PENDING" or order.payment_status != "PAID" or order.get("refund_status") != "NONE" or order.get("deliverable") != true: return _safe(reply)
	else:
		if order.get("refund_status") != "REFUNDED" or not Contract.identifier(order.get("refund_operation_id")) or (frozen.has("refund_operation_id") and order.refund_operation_id != frozen.refund_operation_id): return _safe(reply)
		if order.get("cp_process_status") == "PROCESSED":
			var confirmed := Contract.fields(order, REPORT_FIELDS)
			confirmed.idempotent = true
			return {"code": 0, "data": confirmed}
	var replayed := await _call(operation, frozen)
	return {"code": 0, "data": Contract.fields(replayed.data, REPORT_FIELDS)} if replayed.code == 0 else _safe(replayed)

func _observation_owner() -> ClientHttp.ObservationOwner:
	return _http.observation_owner(_binding, false) if is_instance_valid(_http) else null

# Use only the frozen catalog ID and a closed outcome. Never queue an order,
# request ID, error text or financial payload. Analytics failure is non-fatal.
func _observe(owner: ClientHttp.ObservationOwner, event: String, sku: String, outcome: String) -> void:
	if _closed or sku.is_empty() or not is_instance_valid(_http) or not _http.owns_observation(owner): return
	GameWave.record_biz_event(event, {"sku": sku}, {"category": "commerce", "result": outcome})

func _purchase_product(product: Dictionary) -> Dictionary:
	if _closed: return _failure(-6, "CLIENT_CLOSED")
	if _purchase != null: return _failure(-3, "COMMERCE_BUSY")
	var run := PurchaseRun.new()
	run.request_id = _RandomBytes.hex_or_fallback(16)
	run.observer = _observation_owner()
	if product.get("product_id") is String: run.sku = product.product_id
	_purchase = run
	_purchase_async(run, product.duplicate(true))
	while run.result.is_empty() and not _closed and run.active:
		await get_tree().process_frame
	var result := run.result if not _closed else {}
	var refused: bool = (result.get("code") == -6 and _symbol(result) == "NOT_SUPPORTED") or (result.get("code") == -3 and _symbol(result) == "COMMERCE_BUSY")
	if not refused and (result.is_empty() or result.get("code", -1) != 0) and is_instance_valid(_host): _host._cancel_purchase(run.request_id)
	if run.submitted and not _closed:
		var outcome := "error"
		if result.get("code") == 0 and result.get("data") is Dictionary:
			match result.data.get("purchase_result"):
				"success": outcome = "ok"
				"cancelled": outcome = "cancel"
		_observe(run.observer, "commerce_purchase_result", run.sku, outcome)
	run.active = false
	if _purchase == run: _purchase = null
	return result if not result.is_empty() else _failure(-2, "PURCHASE_OUTCOME_UNKNOWN", {"purchase_attempt_id": run.request_id} if run.submitted else {})

func _purchase_async(run: PurchaseRun, product: Dictionary) -> void:
	var host := await _bridge()
	if _closed or not run.active or _purchase != run: return
	if host == null:
		run.result = _failure(-6, "NOT_SUPPORTED")
		return
	_host = host
	run.submitted = true
	_observe(run.observer, "commerce_purchase_started", run.sku, "ok")
	var reply := await host.purchase({"request_id": run.request_id, "product": product, "server_id": _server_id})
	if _closed or not run.active or _purchase != run: return
	if reply.get("status") == "unavailable" and reply.get("reason") == "UNSUPPORTED":
		run.result = _failure(-6, "NOT_SUPPORTED")
		return
	if reply.get("status") in ["failed", "unavailable"] and reply.get("reason") == "HOST_BUSY":
		run.result = _failure(-3, "COMMERCE_BUSY")
		return
	if reply.get("status") != "ok" or not reply.get("data") is Dictionary:
		run.result = _failure(-2, "PURCHASE_OUTCOME_UNKNOWN", {"purchase_attempt_id": run.request_id})
		return
	var business: Dictionary = reply.data
	if not Contract.integer(business.get("code"), -2147483648):
		run.result = _failure(-7, "INVALID_COMMERCE_REPLY", {"purchase_attempt_id": run.request_id})
		return
	if business.code != 0:
		var details := {}
		var data: Variant = business.get("data")
		if _symbol(business) == "PURCHASE_OUTCOME_UNKNOWN":
			details.purchase_attempt_id = run.request_id
			if data is Dictionary and data.get("purchase_attempt_id") == run.request_id and Contract.identifier(data.get("platform_order_id")):
				details.platform_order_id = data.platform_order_id
		elif data is Dictionary:
			# A recovery fence may refer to an older attempt. Expose only query IDs.
			for key: String in ["purchase_attempt_id", "platform_order_id"]:
				if Contract.identifier(data.get(key)): details[key] = data[key]
		run.result = _failure(int(business.code), _symbol(business), details)
		return
	var data: Variant = business.get("data")
	if not data is Dictionary or data.get("product_id") != product.product_id or data.get("purchase_result") not in ["success", "cancelled", "failed"]:
		run.result = _failure(-7, "INVALID_COMMERCE_REPLY", {"purchase_attempt_id": run.request_id})
		return
	var before_order: bool = data.purchase_result == "cancelled" and not data.has("platform_order_id") and not data.has("purchase_attempt_id")
	if not before_order and (data.get("purchase_attempt_id") != run.request_id or not Contract.identifier(data.get("platform_order_id"))):
		run.result = _failure(-7, "INVALID_COMMERCE_REPLY", {"purchase_attempt_id": run.request_id})
		return
	var safe := Contract.fields(data, ["purchase_result", "purchase_attempt_id", "platform_order_id", "product_id"])
	if data.has("order"):
		var order := Contract.order(data.order)
		if order.is_empty() or order.get("purchase_attempt_id") != run.request_id or order.product_id != product.product_id or order.product_version != product.product_version or order.platform_order_id != data.get("platform_order_id") or order.get("diamond_amount") != product.current_price_diamonds:
			run.result = _failure(-7, "INVALID_COMMERCE_REPLY", {"purchase_attempt_id": run.request_id})
			return
		safe.order = order
	run.result = {"code": 0, "data": safe}

func _process(_delta: float) -> void:
	if _closed or Time.get_ticks_msec() < _next_tick: return
	_next_tick = Time.get_ticks_msec() + PAGE_INTERVAL_MS
	var owner: GameCommerce = _owner.get_ref()
	if owner == null:
		queue_free()
		return
	for scan: Scan in _scans:
		var listening := not owner.get_signal_connection_list(scan.topic).is_empty()
		if listening and not scan.listening:
			scan.due = 0
			scan.cursor = ""
		scan.listening = listening
	if _scan_busy: return
	for offset in _scans.size():
		var scan := _scans[(_next_stream + offset) % _scans.size()]
		if scan.listening and scan.due <= Time.get_ticks_msec():
			_next_stream = (_next_stream + offset + 1) % _scans.size()
			_scan(scan)
			return

func _scan(scan: Scan) -> void:
	_scan_busy = true
	scan.due = Time.get_ticks_msec() + SCAN_INTERVAL_MS
	var body := {"page_size": PAGE_SIZE}
	if not scan.cursor.is_empty(): body.cursor = scan.cursor
	var reply := await _call(scan.operation, body, true)
	if _valid() and reply.code == 0:
		var items: Variant = reply.data.get("orders")
		var cursor: Variant = reply.data.get("next_cursor")
		if items is Array and items.size() <= PAGE_SIZE and (cursor == null or cursor is String):
			var owner: GameCommerce = _owner.get_ref()
			for item: Variant in items:
				if not _valid() or owner == null or owner.get_signal_connection_list(scan.topic).is_empty(): break
				if item is Dictionary: owner._notify(scan.topic, item)
			if _valid():
				scan.cursor = "" if cursor == null or cursor == scan.cursor else cursor
				if not scan.cursor.is_empty(): scan.due = Time.get_ticks_msec() + PAGE_INTERVAL_MS
	if reply.code != 0: scan.cursor = ""
	_scan_busy = false

func _exit_tree() -> void:
	_closed = true
	_purchase_context = null
	_delivery_context = null
	if _purchase != null:
		_purchase.active = false
		if is_instance_valid(_host): _host._cancel_purchase(_purchase.request_id)

func _request_products(body: Dictionary) -> Dictionary:
	if not ClientHttp.CanonicalJson.encode(body, ClientHttp.MAX_PRODUCTS_REQUEST).ok: return _failure(-4, "INVALID_INPUT")
	var frozen := body.duplicate(true)
	if not Contract.only(frozen, ["page_size", "cursor", "product_ids"]) or (frozen.has("page_size") and (not Contract.integer(frozen.page_size, 1) or frozen.page_size > 100)) or (frozen.has("cursor") and not frozen.cursor is String): return _failure(-4, "INVALID_INPUT")
	if frozen.has("product_ids"):
		if not frozen.product_ids is Array or frozen.product_ids.size() > 100 or (not frozen.product_ids.is_empty() and not str(frozen.get("cursor", "")).is_empty()): return _failure(-4, "INVALID_INPUT")
		for id: Variant in frozen.product_ids:
			if not Contract.identifier(id, 128): return _failure(-4, "INVALID_INPUT")
	return await _get_products(frozen)

func _get_products(options: Dictionary) -> Dictionary:
	var language := i18n.language()
	if language.is_empty():
		language = "en"
	var selected: Array = options.get("product_ids", [])
	if not selected.is_empty():
		var batch := await _get_products_batch(selected, language)
		if _symbol(batch) == "INVALID_CURSOR":
			batch = await _get_products_batch(selected, language)
		if batch.get("legacy_batch") != true:
			return batch
	return await _get_products_legacy(options, selected, language)

func _get_products_batch(selected: Array, language: String) -> Dictionary:
	var remaining := {}
	for id: String in selected:
		remaining[id] = true
	var ids := remaining.keys()
	ids.sort()
	var reply := await _call("products", {"batch_page": true, "language": language, "product_ids": ids}, true)
	if reply.get("http_status") == 400 and _symbol(reply) == "INVALID_ARGUMENT":
		return {"legacy_batch": true}
	var products: Array[Dictionary] = []
	var seen_cursors := {}
	for _index in range(ids.size()):
		var page := _product_page(reply)
		if page.code != 0: return page
		for product: Dictionary in page.data.products:
			if not remaining.erase(product.product_id):
				return _invalid_reply(reply, "unexpected_or_duplicate_id")
			products.append(product)
		var cursor: Variant = page.data.next_cursor
		if cursor == null or cursor == "":
			return {"code": 0, "data": {"products": products, "next_cursor": null}}
		if page.data.products.is_empty() or seen_cursors.has(cursor) or remaining.is_empty():
			return _invalid_reply(reply, "cursor")
		seen_cursors[cursor] = true
		reply = await _call("products", {"batch_page": true, "cursor": cursor}, true)
	return _invalid_reply(reply, "cursor_limit")

func _get_products_legacy(options: Dictionary, selected: Array, language: String) -> Dictionary:
	var batches: Array[Dictionary] = [options]
	if selected.size() > PRODUCT_TEXT_PAGE_SIZE:
		# Preserve the catalog's ID ordering and deduplication across bounded reads.
		var unique := {}
		for id: String in selected:
			unique[id] = true
		var ordered := unique.keys()
		ordered.sort()
		batches.clear()
		for offset in range(0, ordered.size(), PRODUCT_TEXT_PAGE_SIZE):
			batches.append({"product_ids": ordered.slice(offset, offset + PRODUCT_TEXT_PAGE_SIZE)})
	var products: Array[Dictionary] = []
	var next_cursor: Variant = null
	var localized := true
	for batch in batches:
		var body := batch.duplicate()
		if localized:
			body["language"] = language
		var reply := await _call("products", body, true)
		if localized and reply.get("http_status") == 400 and _symbol(reply) == "INVALID_ARGUMENT":
			# Older gateways reject unknown arguments. Retry this read without the locale.
			localized = false
			reply = await _call("products", batch, true)
		var page := _product_page(reply)
		if page.code != 0: return page
		products.append_array(page.data.products)
		next_cursor = page.data.next_cursor
	return {"code": 0, "data": {"products": products, "next_cursor": next_cursor}}

func _product_page(reply: Dictionary) -> Dictionary:
	if reply.code != 0: return _price_failure(reply, "products")
	if not reply.data.get("products") is Array or reply.data.products.size() > 100 or (reply.data.get("next_cursor") != null and not reply.data.next_cursor is String): return _invalid_reply(reply, "page")
	var products: Array[Dictionary] = []
	for item: Variant in reply.data.products:
		if not Contract.quote(item): return _invalid_reply(reply, "quote")
		var product := Contract.product(item)
		for field: String in ["icon_url", "name", "description"]:
			product[field] = item.get(field)
		products.append(product)
	return {"code": 0, "data": {"products": products, "next_cursor": reply.data.get("next_cursor")}}

static func _invalid_reply(reply: Dictionary, stage: String) -> Dictionary:
	return _price_failure(_failure(-7, "INVALID_COMMERCE_REPLY"), stage, reply)

static func _price_failure(error: Dictionary, stage: String, response: Dictionary = {}) -> Dictionary:
	if error.has("stage"): return error
	var result := _safe(error)
	var source := error if response.is_empty() else response
	result.stage = stage
	result.response_trace_id = source.get("response_trace_id", "")
	result.response_status = source.get("response_status", 0)
	return result

static func _symbol(reply: Dictionary) -> String:
	var data: Variant = reply.get("data")
	return str(data.get("error_code", reply.get("error", "COMMERCE_FAILED"))) if data is Dictionary else str(reply.get("error", "COMMERCE_FAILED"))

static func _definitive(reply: Dictionary) -> bool:
	return int(reply.get("http_status", 0)) >= 400 and int(reply.get("http_status", 0)) < 500

static func _safe(reply: Dictionary) -> Dictionary:
	return _failure(int(reply.get("code", -1)), _symbol(reply))

static func _failure(code: int, symbol: String, data: Dictionary = {}) -> Dictionary:
	if RegEx.create_from_string("^[A-Z0-9_]{1,96}$").search(symbol) == null: symbol = "COMMERCE_FAILED"
	return ClientHttp.failure(code, symbol, data)
