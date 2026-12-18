extends Node
## Internal admission-bound S context and bounded authoritative recovery scans.

const PAGE_SIZE := 20
const SCAN_INTERVAL_MS := 10000
const PAGE_INTERVAL_MS := 250

class Admission extends RefCounted:
	var reference: String
	var epoch: int
	var binding: Dictionary
	var version: String
	static func decode(raw: Dictionary) -> Admission:
		if not raw.get("admission_ref") is String or raw.admission_ref.is_empty() or not raw.get("connection_epoch") is int or not raw.get("runtime_binding") is Dictionary or not raw.get("game_version") is String: return null
		var result := Admission.new()
		result.reference = raw.admission_ref
		result.epoch = raw.connection_epoch
		result.binding = raw.runtime_binding.duplicate(true)
		result.version = raw.game_version
		return result
	func wire() -> Dictionary:
		return {"admission_ref": reference, "connection_epoch": epoch, "runtime_binding": binding.duplicate(true), "game_version": version}

class Refresh extends RefCounted:
	signal completed
	var result: Dictionary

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
var _player: GamePlayer
var _runtime: WeakRef
var _admission: Admission
var _server_id: String
var _context := ""
var _expires := 0.0
var _refresh: Refresh
var _closed := false
var _scan_busy := false
var _next_stream := 0
var _next_tick := 0
var _scans: Array[Scan] = [Scan.new("delivery_pending", "orders/pending"), Scan.new("refund_pending", "refunds/pending")]

func configure(owner: GameCommerce, player: RefCounted, server_id: String) -> Node:
	if not player is GamePlayer: return null
	var host: Node = player._host.get_ref() if player._host != null else null
	if not is_instance_valid(host) or not host.is_inside_tree(): return null
	_owner = weakref(owner)
	_player = player
	_server_id = server_id
	_runtime = player._runtime
	_admission = _current()
	var runtime: Node = _runtime.get_ref() if _runtime != null else null
	if is_instance_valid(runtime): runtime.tree_exiting.connect(_retire)
	return host

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS

func _current() -> Admission:
	if _closed or _player == null or not _player.online or not _player._check().ok or _runtime == null: return null
	var runtime: Node = _runtime.get_ref()
	if not is_instance_valid(runtime) or not runtime.has_method("_commerce_admission"): return null
	return Admission.decode(runtime._commerce_admission(_player.id, _player._connection_id))

func _valid() -> bool:
	var current := _current()
	return _admission != null and current != null and current.wire() == _admission.wire()

func _call(operation: String, body: Dictionary, context: String) -> Dictionary:
	if not _valid(): return _error(-5, "ADMISSION_RETIRED")
	var runtime: Node = _runtime.get_ref()
	var result: Dictionary = await runtime._commerce_request(operation, body.duplicate(true), context)
	if not _valid(): return _error(-5, "ADMISSION_RETIRED")
	if not result.get("code") is int and not result.get("code") is float: return _error(-7, "PARSE_ERROR")
	if result.code == 0 and not result.get("data") is Dictionary: return _error(-7, "PARSE_ERROR")
	result.code = int(result.code)
	return result

func _ensure_context() -> Dictionary:
	if not _valid(): return _error(-5, "ADMISSION_RETIRED")
	if not _context.is_empty() and Time.get_unix_time_from_system() + 5 < _expires: return {"code": 0}
	if _refresh != null:
		var waiting := _refresh
		await waiting.completed
		return waiting.result.duplicate(true) if _valid() else _error(-5, "ADMISSION_RETIRED")
	var attempt := Refresh.new()
	_refresh = attempt
	var body := _admission.wire()
	body.server_id = _server_id
	_refresh_async(weakref(self), _runtime.get_ref(), attempt, body)
	if attempt.result.is_empty(): await attempt.completed
	return attempt.result.duplicate(true)

static func _refresh_async(source: WeakRef, runtime: Node, attempt: Refresh, body: Dictionary) -> void:
	var reply: Dictionary = await runtime._commerce_request("init", body, "")
	var owner: Node = source.get_ref()
	if owner == null or not attempt.result.is_empty(): return
	if not owner._valid(): reply = _error(-5, "ADMISSION_RETIRED")
	elif not reply.get("code") is int and not reply.get("code") is float: reply = _error(-7, "PARSE_ERROR")
	elif reply.code == 0 and not reply.get("data") is Dictionary: reply = _error(-7, "PARSE_ERROR")
	reply.code = int(reply.code)
	if reply.code == 0:
		var id: Variant = reply.data.get("context_id")
		var expiration: Variant = reply.data.get("expires_at")
		if not id is String or id.is_empty() or not expiration is String or not expiration.ends_with("Z"):
			reply = _error(-7, "PARSE_ERROR")
		else:
			var expires := Time.get_unix_time_from_datetime_string(expiration.trim_suffix("Z"))
			if expires <= Time.get_unix_time_from_system(): reply = _error(-7, "PARSE_ERROR")
			else:
				owner._context = id
				owner._expires = expires
	owner._finish_refresh(attempt, reply)

func _finish_refresh(attempt: Refresh, reply: Dictionary) -> void:
	if not attempt.result.is_empty(): return
	attempt.result = reply
	if _refresh == attempt: _refresh = null
	attempt.completed.emit()

func request(operation: String, body: Dictionary) -> Dictionary:
	var frozen := body.duplicate(true)
	var ready := await _ensure_context()
	if ready.code != 0: return ready
	var sent := _context
	var reply := await _call(operation, frozen, sent)
	if _business_error(reply) == "SESSION_INVALID":
		if _context == sent: _context = ""
		ready = await _ensure_context()
		if ready.code != 0: return ready
		reply = await _call(operation, frozen, _context)
	return reply

func report(operation: String, body: Dictionary) -> Dictionary:
	var frozen := body.duplicate(true)
	var reply := await request(operation, frozen)
	if reply.get("code") not in [-1, -2]: return reply
	var queried := await request("orders/query", {"platform_order_id": frozen.platform_order_id})
	if queried.code != 0 or queried.data.get("platform_order_id") != frozen.platform_order_id: return reply
	var order: Dictionary = queried.data
	if operation == "orders/delivery-report":
		if order.get("delivery_status") == "DELIVERED":
			return {"code": 0, "data": {"platform_order_id": frozen.platform_order_id, "delivery_status": "DELIVERED", "order_delivery_state": "confirmed", "idempotent": true}}
		if order.get("delivery_status") != "PENDING" or order.get("payment_status") != "PAID" or order.get("refund_status") != "NONE" or order.get("deliverable") != true: return reply
	else:
		if order.get("refund_status") != "REFUNDED" or not order.get("refund_operation_id") is String or order.refund_operation_id.is_empty(): return reply
		if frozen.has("refund_operation_id") and order.refund_operation_id != frozen.refund_operation_id: return reply
		if order.get("cp_process_status") == "PROCESSED":
			var confirmed := order.duplicate(true)
			confirmed.idempotent = true
			return {"code": 0, "data": confirmed}
	return await request(operation, frozen)

func _process(_delta: float) -> void:
	var now := Time.get_ticks_msec()
	if now < _next_tick: return
	_next_tick = now + PAGE_INTERVAL_MS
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
		var index := (_next_stream + offset) % _scans.size()
		var scan := _scans[index]
		if scan.listening and now >= scan.due and _valid():
			_next_stream = (index + 1) % _scans.size()
			_scan(scan)
			return

func _scan(scan: Scan) -> void:
	_scan_busy = true
	scan.due = Time.get_ticks_msec() + SCAN_INTERVAL_MS
	var body := {"page_size": PAGE_SIZE}
	if not scan.cursor.is_empty(): body.cursor = scan.cursor
	var reply := await request(scan.operation, body)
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
	_retire()

func _retire() -> void:
	_closed = true
	_context = ""
	if _refresh != null: _finish_refresh(_refresh, _error(-5, "ADMISSION_RETIRED"))

static func _business_error(reply: Dictionary) -> String:
	var data: Variant = reply.get("data")
	return str(data.get("error_code", "")) if data is Dictionary else ""

static func _error(code: int, symbol: String) -> Dictionary:
	return {"code": code, "error": symbol, "message": symbol}
