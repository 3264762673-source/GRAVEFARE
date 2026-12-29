extends Node
## Internal admission-bound S context and bounded authoritative recovery scans.

const PAGE_SIZE := 20
const SCAN_INTERVAL_MS := 10000
const Log := preload("res://addons/gamewave_sdk/monitoring/sdk_log.gd")
const Version := preload("res://addons/gamewave_sdk/platform/contracts/common/sdk_version.gd")
static var _sdk_version := ""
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
	var failures := 0
	var denials := 0
	var stopped := false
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
var _changed_logged := false
var _scan_busy := false
var _initialization := Scan.new("shared", "init")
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

func _valid(diagnostic: Dictionary = {}) -> bool:
	var current := _current()
	if not diagnostic.is_empty():
		diagnostic.response_player_online = _player != null and _player.online
		if current != null: diagnostic.response_connection_epoch = current.epoch
	if _admission == null or current == null: return false
	if current.wire() == _admission.wire(): return true
	if not _changed_logged:
		_changed_logged = true
		var record := _record("commerce_admission_changed", "admission", "lifecycle")
		record.new_connection_epoch = current.epoch
		record.new_admission_ref_hash = current.reference.sha256_text()
		Log.event(Log.Level.INFO, "commerce", record)
	return false

# No credentials, order data, cursor contents or arbitrary backend text.
func _record(event: String, operation: String, trigger: String) -> Dictionary:
	var runtime: Node = _runtime.get_ref() if _runtime != null else null
	var binding := _admission.binding if _admission != null else {}
	var record := {"event": event, "role": "server", "operation": operation, "trigger": trigger,
		"game_id": runtime.game_id() if is_instance_valid(runtime) and runtime.has_method("game_id") else "",
		"release_id": binding.get("release_id", ""), "runtime_epoch": binding.get("runtime_epoch", 0),
		"player_online": _player != null and _player.online, "is_bot": _player != null and _player.is_bot,
		"connection_epoch": _admission.epoch if _admission != null else 0,
		"context_cached": not _context.is_empty(), "refreshing": _refresh != null,
		"context_ttl_s": maxi(0, int(_expires - Time.get_unix_time_from_system())) if not _context.is_empty() else 0}
	if _sdk_version.is_empty(): _sdk_version = Version.installed()
	record.sdk_version = _sdk_version
	if _admission != null: record.admission_ref_hash = _admission.reference.sha256_text()
	if _player != null: record.player_id_hash = _player.id.sha256_text()
	for key: String in ["runtime_id", "game_session_id"]:
		if binding.has(key): record[key + "_hash"] = str(binding[key]).sha256_text()
	return record

static func _failure_log(record: Dictionary, reply: Dictionary, started: int, body: Dictionary) -> void:
	var status: Variant = reply.get("_commerce_http_status", 0)
	var trace: Variant = reply.get("trace_id", reply.get("_commerce_trace"))
	reply.erase("_commerce_trace")
	reply.erase("_commerce_http_status")
	if not Log.is_enabled(Log.Level.WARN, "commerce"): return
	record.event = "commerce_request_failed"
	record.http_status = status if status is int else 0
	record.method = "POST"
	record.code = reply.code
	record.duration_ms = Time.get_ticks_msec() - started
	record.page_size = PAGE_SIZE if body.has("page_size") else 0
	record.has_cursor = body.has("cursor")
	var reason := _business_error(reply)
	if reason.is_empty(): reason = str(reply.get("error", ""))
	record.error_code = reason if reason in ["SCOPE_DENIED", "SESSION_INVALID", "PERMISSION_DENIED",
		"NETWORK_ERROR", "TIMEOUT", "INVALID_CURSOR", "INVALID_ARGUMENT", "DEPENDENCY_UNAVAILABLE",
		"LOCAL_BUSY", "PARSE_ERROR", "ADMISSION_RETIRED", "HTTP_ERROR", "COMMERCE_UNAVAILABLE"] else "OTHER"
	if SdkError._valid_response_trace(trace):
		record.trace_id = trace
	Log.event(Log.Level.WARN, "commerce", record)

func _poll_event(event: String, scan: Scan, delay: int = 0) -> void:
	var record := _record(event, scan.operation, scan.topic)
	record.consecutive_failures = scan.failures
	record.consecutive_denials = scan.denials
	record.next_retry_seconds = delay
	record.polling_stopped = scan.stopped
	Log.event(Log.Level.WARN if scan.failures > 0 else Log.Level.INFO, "commerce", record)

func _failed(scan: Scan, reply: Dictionary) -> void:
	scan.cursor = ""
	scan.failures += 1
	scan.denials = scan.denials + 1 if reply.code == -5 and reply.get("error") == "PERMISSION_DENIED" else 0
	scan.stopped = scan.denials >= 10
	var delay := 0 if scan.stopped else mini(scan.failures * 20, 60)
	scan.due = Time.get_ticks_msec() + delay * 1000
	if scan.stopped or scan.failures <= 3:
		_poll_event("commerce_polling_stopped" if scan.stopped else "commerce_polling_backoff", scan, delay)

func _recover(scan: Scan) -> void:
	if scan.failures == 0: return
	scan.stopped = false
	scan.failures = 0
	scan.denials = 0
	scan.due = 0
	_poll_event("commerce_polling_recovered", scan)

func _call(operation: String, body: Dictionary, context: String, trigger: String) -> Dictionary:
	if not _valid(): return _error(-5, "ADMISSION_RETIRED")
	return await _exchange(weakref(self), _runtime.get_ref(), operation, body.duplicate(true), context, trigger)

# Retain only the original diagnostic identity while waiting. A late response
# can explain a denial but must never revive a retired handle or its scans.
static func _exchange(source: WeakRef, runtime: Node, operation: String, body: Dictionary, context: String, trigger: String) -> Dictionary:
	var record: Dictionary = source.get_ref()._record("commerce_request_failed", operation, trigger)
	var started := Time.get_ticks_msec()
	var result: Dictionary = await runtime._commerce_request(operation, body, context)
	var owner: Node = source.get_ref()
	var current: bool = owner != null and owner._valid(record)
	record.admission_current = current
	if not result.get("code") is int and not result.get("code") is float:
		result = _error(-7, "PARSE_ERROR")
	elif result.code == 0 and not result.get("data") is Dictionary:
		result = _error(-7, "PARSE_ERROR")
	result.code = int(result.code)
	if result.code != 0: _failure_log(record, result, started, body)
	if not current: return _error(-5, "ADMISSION_RETIRED")
	return result

func _ensure_context(trigger: String) -> Dictionary:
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
	_refresh_async(weakref(self), _runtime.get_ref(), attempt, body, trigger)
	if attempt.result.is_empty(): await attempt.completed
	return attempt.result.duplicate(true)

static func _refresh_async(source: WeakRef, runtime: Node, attempt: Refresh, body: Dictionary, trigger: String) -> void:
	var started := Time.get_ticks_msec()
	var reply := await _exchange(source, runtime, "init", body, "", trigger)
	var owner: Node = source.get_ref()
	if owner == null or not attempt.result.is_empty(): return
	var transport_ok := int(reply.code) == 0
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
	if reply.code == 0:
		owner._recover(owner._initialization)
	elif transport_ok:
		_failure_log(owner._record("commerce_request_failed", "init", trigger), reply, started, body)
	owner._finish_refresh(attempt, reply)

func _finish_refresh(attempt: Refresh, reply: Dictionary) -> void:
	if not attempt.result.is_empty(): return
	attempt.result = reply
	if _refresh == attempt: _refresh = null
	attempt.completed.emit()

# Only guard new background dispatches. Direct reports and in-flight responses
# keep their existing admission checks, including after a context refresh.
func _polling_closed() -> bool:
	var runtime: Node = _runtime.get_ref() if _runtime != null else null
	return _admission == null or not is_instance_valid(runtime) or runtime._commerce_polling_closed(_admission.reference)

func request(operation: String, body: Dictionary, scan: Scan = null) -> Dictionary:
	var trigger := scan.topic if scan != null else operation
	var frozen := body.duplicate(true)
	if scan != null and _polling_closed(): return _error(-5, "ADMISSION_RETIRED")
	var ready := await _ensure_context(trigger)
	if ready.code != 0:
		if scan != null and _valid(): _failed(_initialization, ready)
		return ready
	if scan != null and _polling_closed(): return _error(-5, "ADMISSION_RETIRED")
	var sent := _context
	var reply := await _call(operation, frozen, sent, trigger)
	if _business_error(reply) == "SESSION_INVALID":
		if _context == sent: _context = ""
		if scan != null and _polling_closed(): return reply
		ready = await _ensure_context(trigger)
		if ready.code != 0:
			if scan != null and _valid(): _failed(_initialization, ready)
			return ready
		if scan != null and _polling_closed(): return reply
		reply = await _call(operation, frozen, _context, trigger)
	if scan != null and reply.code != 0 and _valid(): _failed(scan, reply)
	if scan == null and reply.code == 0:
		for stream: Scan in _scans:
			if stream.stopped: _recover(stream)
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
		if listening and not scan.listening and scan.failures == 0:
			scan.due = 0
			scan.cursor = ""
		scan.listening = listening
	if _closed or _scan_busy or _initialization.stopped or now < _initialization.due: return
	for offset in _scans.size():
		var index := (_next_stream + offset) % _scans.size()
		var scan := _scans[index]
		if scan.listening and not scan.stopped and now >= scan.due:
			if _polling_closed() or not _valid(): return
			_next_stream = (index + 1) % _scans.size()
			_scan(scan)
			return

func _scan(scan: Scan) -> void:
	_scan_busy = true
	var body := {"page_size": PAGE_SIZE}
	if not scan.cursor.is_empty(): body.cursor = scan.cursor
	var reply := await request(scan.operation, body, scan)
	if _valid() and reply.code == 0:
		_recover(scan)
		scan.due = Time.get_ticks_msec() + SCAN_INTERVAL_MS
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
	if _closed: return
	if _admission != null and (_changed_logged or _initialization.failures > 0 or _scans[0].failures > 0 or _scans[1].failures > 0):
		Log.event(Log.Level.INFO, "commerce", _record("commerce_handle_retired", "retire", "lifecycle"))
	_closed = true
	_context = ""
	if _refresh != null: _finish_refresh(_refresh, _error(-5, "ADMISSION_RETIRED"))

static func _business_error(reply: Dictionary) -> String:
	var data: Variant = reply.get("data")
	return str(data.get("error_code", "")) if data is Dictionary else ""

static func _error(code: int, symbol: String) -> Dictionary:
	return {"code": code, "error": symbol, "message": symbol}
