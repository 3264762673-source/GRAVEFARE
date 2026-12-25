extends Node

# Internal server-only adapter. Storage owns credentials, Visit scope and replay;
# the bounded native pool owns only per-authority sockets and response bytes.
const RuntimeHTTP := preload("res://addons/gamewave_sdk/platform/transport/http/runtime_http_transport.gd")

class Pending extends RefCounted:
	signal finished
	var cancelled := false
	var result: Dictionary = {}
	func complete(value: Dictionary) -> void:
		if not result.is_empty(): return
		result = value
		finished.emit()

var _pool: RefCounted
var _requests: Dictionary[String, Pending] = {}
var _max_connections := RuntimeHTTP.MAX_CONNECTIONS
var _closed := false

func adopt_idle_connection(source: RuntimeHTTP, url: String) -> bool:
	return not _closed and _pool != null and _pool.adopt_idle_connection(source, url)

func max_connections() -> int:
	return _pool.max_connections() if _pool != null else _max_connections

func set_max_connections(limit: int) -> void:
	_max_connections = clampi(limit, RuntimeHTTP.MAX_CONNECTIONS, RuntimeHTTP.MAX_DYNAMIC_CONNECTIONS)
	if _pool != null:
		_pool.set_max_connections(_max_connections)

func _ready() -> void:
	_pool = RuntimeHTTP.new(get_tree(), RuntimeHTTP.IDLE_LIFETIME_MS)
	_pool.set_max_connections(_max_connections)

func request(method: int, url: String, headers: PackedStringArray, body: PackedByteArray, timeout: float, request_id: String, _max_redirects: int = 0, may_dispatch := Callable()) -> Dictionary:
	if _closed or _pool == null:
		return {"ok": false, "error": "TRANSPORT_CLOSED", "status_code": 0}
	var pending := Pending.new()
	_requests[request_id] = pending
	_perform(method, url, headers, body, timeout, request_id, pending, may_dispatch)
	if pending.result.is_empty(): await pending.finished
	return pending.result

func _perform(method: int, url: String, headers: PackedStringArray, body: PackedByteArray, timeout: float, request_id: String, pending: Pending, may_dispatch: Callable) -> void:
	var started := Time.get_ticks_msec()
	var cancelled := func() -> bool: return pending.cancelled
	var response: RuntimeHTTP.Response = await _pool.request(url, headers, body.get_string_from_utf8(), timeout, Callable(), method, cancelled, false, may_dispatch)
	if pending.cancelled: return
	_requests.erase(request_id)
	var result := {"ok": response.result == HTTPRequest.RESULT_SUCCESS, "error": "" if response.result == HTTPRequest.RESULT_SUCCESS else "HTTP_REQUEST_FAILED",
		"dispatch_denied": response.dispatch_denied, "status_code": response.status, "headers": response.headers, "body": response.body, "transport_result": response.result}
	# Framing diagnostics are allowlisted; response headers, URL, credentials
	# and bodies never enter this event. Request IDs are caller-owned handles.
	if bool(ProjectSettings.get_setting("platform_sdk/http_diagnostics", false)):
		var diagnostic := response.diagnostics()
		diagnostic.merge({"event": "storage_http_timing", "request_id": request_id, "method": method, "http_status": response.status, "transport_result": response.result, "elapsed_ms": Time.get_ticks_msec()-started})
		print("[GameWave Storage HTTP] " + JSON.stringify(diagnostic))
	pending.complete(result)

func cancel_request(request_id: String) -> void:
	if not _requests.has(request_id): return
	var pending := _requests[request_id]
	_requests.erase(request_id)
	pending.cancelled = true
	pending.complete({"ok": false, "error": "REQUEST_CANCELLED", "status_code": 0})

func close() -> void:
	if _closed: return
	_closed = true
	for request_id: String in _requests.keys(): cancel_request(request_id)
	if _pool != null: _pool.close()

func _exit_tree() -> void:
	close()
