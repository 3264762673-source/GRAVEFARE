extends Node
## Internal HTTP adapter for a controlled Host's fixed upstream exit.
## Negotiated Native and Web ports accept structured requests; older Native
## Hosts retain HTTPClient over a controlled stream.
## HTTP_REQUEST_UNAVAILABLE rejects a missing structured request/task interface;
## HTTP_RESPONSE_INVALID rejects a malformed structured result.

const Launch := preload("res://addons/gamewave_sdk/platform/contracts/common/capability_launch.gd")
const Binding := preload("res://addons/gamewave_sdk/platform/contracts/common/controlled_host_binding.gd")
const PLATFORM_BASE := "gw-player2://host"
const PLATFORM_LIMIT := 524288
const MAX_PENDING := 2
const MAX_BODY := 65536
const MAX_RESPONSE_HEADERS := 16384
const MAX_REQUEST_HEADERS := 65536
const MAX_REQUEST_BODY := 16384
const MAX_PRODUCTS_REQUEST_BODY := 32768
const READ_CHUNK_SIZE := 32768
const MAX_CHUNKS_PER_FRAME := 16

class Pending extends RefCounted:
	signal finished
	var id: String
	var stream: Variant
	var http: HTTPClient
	var request_task: Variant
	var structured := false
	var deadline: int
	var method: int
	var path: String
	var headers: PackedStringArray
	var body: PackedByteArray
	var received := PackedByteArray()
	var response_headers := PackedStringArray()
	var status_code := 0
	var dispatched := false
	var result: Dictionary = {}

var _host: Variant
var _base := ""
var _authority := ""
var _pending: Dictionary[String, Pending] = {}
var _closed := false
var _platform := false
var _binding: Dictionary = {}
var _scope := ""
var _managed := false
var _generation: Variant

static func supported(host: Variant) -> bool:
	return is_instance_valid(host) and ((Launch.is_configured() and host == Launch.host() and host.has_method("create_https_stream")) or _legacy_supported(host))

static func _legacy_supported(host: Object) -> bool:
	return is_instance_valid(host) and host.has_method("supports_platform_http_stream") and host.supports_platform_http_stream() == true and host.has_method("create_https_stream")

func _uses_structured_requests() -> bool:
	return OS.has_feature("web")

func can_request(method: int, url: String, body: PackedByteArray) -> bool:
	if (_scope == "commerce" or (not _platform and _scope.is_empty())) and method == HTTPClient.METHOD_POST and url == _base + "/v1/commerce/products":
		return body.size() <= MAX_PRODUCTS_REQUEST_BODY
	return body.size() <= _request_limit()

func _request_limit() -> int:
	if _managed and _scope == "telemetry": return 1048576
	if _managed and _scope == "commerce": return MAX_REQUEST_BODY
	if not _managed and _scope == "player_data": return PLATFORM_LIMIT
	if _platform and _uses_structured_requests(): return 524288
	return PLATFORM_LIMIT if _platform else MAX_REQUEST_BODY

func _response_limit() -> int:
	if _managed and _scope in ["commerce", "telemetry"]: return MAX_BODY
	if not _managed and _scope == "player_data": return PLATFORM_LIMIT
	if _platform and _uses_structured_requests(): return 524288
	return PLATFORM_LIMIT if _platform else MAX_BODY

func configure(host: Variant, base_url: String, scope := "") -> void:
	_host = host
	_scope = scope
	_base = base_url.trim_suffix("/")
	_managed = Launch.is_configured() and host == Launch.host()
	_generation = Launch.context().get("generation")
	_platform = _managed or _base == PLATFORM_BASE
	if _platform and not _managed:
		_binding = Binding.read(host)
		_closed = _binding.is_empty() or not supported(host)
		_authority = "host"
		return
	var found := RegEx.create_from_string("^https?://([^/?#]+)(/[^?#]*)?$").search(_base)
	if found == null:
		_closed = true
		return
	_authority = found.get_string(1)

func _current() -> bool:
	return Launch.matches(_host, _generation) if _managed else (not _platform or Binding.matches(_host, _binding))

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_process(not _pending.is_empty())

func request(method: int, url: String, headers: PackedStringArray, body: PackedByteArray, timeout: float, request_id: String, _max_redirects := 0) -> Dictionary:
	if not _current(): close()
	if _closed or not is_inside_tree() or not is_instance_valid(_host) or not _host.has_method("create_https_stream"): return _error("NATIVE_COMMERCE_HTTP_UNAVAILABLE")
	if _pending.size() >= (16 if _platform else MAX_PENDING): return _error("HOST_BUSY")
	if request_id.is_empty() or _pending.has(request_id) or not url.begins_with(_base + "/") or "\r" in url or "\n" in url or "#" in url or not can_request(method, url, body) or timeout <= 0 or not is_finite(timeout): return _error("HTTP_REQUEST_INVALID")
	if _platform and not _managed and (method not in [HTTPClient.METHOD_GET, HTTPClient.METHOD_POST] or headers != PackedStringArray(["Content-Type: application/json"]) or body.get_string_from_utf8().to_utf8_buffer() != body): return _error("HOST_OPERATION_NOT_ALLOWED")
	var framed_headers := PackedStringArray()
	for header: String in headers:
		if _managed and (header.to_lower().begins_with("authorization:") or header.to_lower().begins_with("cookie:")):
			continue
		framed_headers.append(header)
	for header: String in framed_headers:
		var lower := header.to_lower()
		if "\r" in header or "\n" in header or lower.begins_with("host:") or lower.begins_with("connection:") or lower.begins_with("transfer-encoding:") or lower.begins_with("content-length:") or lower.begins_with("upgrade:"): return _error("HTTP_REQUEST_INVALID")
	if ("\r\n".join(framed_headers)).to_utf8_buffer().size() + 128 > MAX_REQUEST_HEADERS: return _error("HTTP_REQUEST_TOO_LARGE")
	var stream: Variant = _host.create_https_stream(_scope) if _managed and not _scope.is_empty() else (_host.create_https_stream("platform") if _platform else _host.create_https_stream())
	if not stream is Object or not is_instance_valid(stream): return _error("NATIVE_COMMERCE_HTTP_UNAVAILABLE")
	var structured := _uses_structured_requests()
	if not structured and stream.has_method("supports_structured_requests"):
		var offered: Variant = stream.call("supports_structured_requests")
		structured = offered is bool and offered
	if not structured and not stream is StreamPeer:
		if stream.has_method("close"): stream.call("close")
		return _error("NATIVE_COMMERCE_HTTP_UNAVAILABLE")
	if not structured:
		if _platform:
			framed_headers.append("User-Agent: GameWaveSDK")
			framed_headers.append("Accept: application/json")
		framed_headers.append("Host: " + _authority)
		framed_headers.append("Connection: close")
		if ("\r\n".join(framed_headers)).to_utf8_buffer().size() + 128 > MAX_REQUEST_HEADERS:
			_close_stream(stream)
			return _error("HTTP_REQUEST_TOO_LARGE")
	var operation := Pending.new()
	operation.structured = structured
	operation.id = request_id
	operation.stream = stream
	if not structured:
		operation.http = HTTPClient.new()
		operation.http.read_chunk_size = READ_CHUNK_SIZE
	operation.deadline = Time.get_ticks_msec() + int(minf(timeout, 15.0) * 1000)
	operation.method = method
	operation.path = url.substr(url.find("://") + 3 + _authority.length())
	operation.headers = framed_headers
	if not structured: operation.body = body.duplicate()
	_pending[request_id] = operation
	if structured:
		if not stream.has_method("request") or not stream.has_method("close"):
			_finish(operation, _error("HTTP_REQUEST_UNAVAILABLE"))
		else:
			operation.request_task = stream.call("request", method, operation.path, operation.headers, body, minf(timeout, 15.0), request_id)
			if not _valid_task(operation.request_task):
				_finish(operation, _error("HTTP_REQUEST_UNAVAILABLE"))
			elif _pending.get(request_id) != operation:
				operation.request_task.call("cancel")
	set_process(true)
	_step(operation)
	if operation.result.is_empty(): await operation.finished
	return _error("HOST_CLOSED") if _platform and (_closed or not _current()) else operation.result

# Legacy Native uses StreamPeerExtension; negotiated ports return request tasks.
# Loopback TCP tests specialize this seam without proving Player acceptance.
func _poll_stream(stream: Object) -> Error:
	return stream.call("poll")

func _stream_status(stream: Object) -> int:
	return stream.call("get_status")

func _close_stream(stream: Object) -> void:
	stream.call("close")

func _process(_delta: float) -> void:
	if not _current():
		close()
		return
	for operation: Pending in _pending.values(): _step(operation)

func _step(operation: Pending) -> void:
	if _pending.get(operation.id) != operation: return
	# A controlled structured request may already have its response completed
	# by the host across a main-thread stall. Consume the finished receipt
	# before declaring HTTP_TIMEOUT; incomplete tasks still expire strictly.
	if operation.structured and is_instance_valid(operation.request_task) and operation.request_task.call("is_completed"):
		_step_structured(operation)
		return
	if Time.get_ticks_msec() >= operation.deadline:
		_finish(operation, _error("HTTP_TIMEOUT"))
		return
	if operation.structured:
		if not is_instance_valid(operation.request_task):
			_finish(operation, _error("HTTP_STREAM_CLOSED"))
			return
		_step_structured(operation)
		return
	if not is_instance_valid(operation.stream):
		_finish(operation, _error("HTTP_STREAM_CLOSED"))
		return
	var stream_error := _poll_stream(operation.stream)
	var stream_status := _stream_status(operation.stream)
	# A normal EOF may coexist with buffered response bytes. HTTPClient owns
	# message completion and must drain them before the stream is retired.
	if stream_status == 2 or (stream_error != OK and stream_status != 3) or (stream_status == 3 and not operation.dispatched):
		_finish(operation, _error("HTTP_STREAM_CLOSED"))
		return
	if not operation.dispatched:
		if _stream_status(operation.stream) != 1: return
		operation.http.connection = operation.stream as StreamPeer
		if operation.http.request_raw(operation.method, operation.path, operation.headers, operation.body) != OK:
			_finish(operation, _error("HTTP_REQUEST_FAILED"))
			return
		operation.dispatched = true
	# Stream polling above owns transport progress. HTTPClient.poll() checks its
	# private TCP connection in BODY even when a custom stream was installed.
	if operation.http.get_status() == HTTPClient.STATUS_BODY:
		_drain_body(operation)
		return
	if operation.http.poll() != OK:
		_finish(operation, _error("HTTP_REQUEST_FAILED"))
		return
	if operation.status_code == 0 and operation.http.has_response():
		operation.status_code = operation.http.get_response_code()
		operation.response_headers = operation.http.get_response_headers()
		if ("\r\n".join(operation.response_headers)).to_utf8_buffer().size() > MAX_RESPONSE_HEADERS or operation.http.get_response_body_length() > (_response_limit()):
			_finish(operation, _error("HTTP_RESPONSE_TOO_LARGE"))
			return
		if operation.status_code >= 300 and operation.status_code < 400:
			_finish(operation, _error("HTTP_REDIRECT_REJECTED"))
			return
	if operation.http.get_status() == HTTPClient.STATUS_BODY:
		_drain_body(operation)
		return
	var status := operation.http.get_status()
	if operation.status_code > 0 and status == HTTPClient.STATUS_CONNECTED:
		_success(operation)
	elif status in [HTTPClient.STATUS_CANT_RESOLVE, HTTPClient.STATUS_CANT_CONNECT, HTTPClient.STATUS_CONNECTION_ERROR, HTTPClient.STATUS_TLS_HANDSHAKE_ERROR, HTTPClient.STATUS_DISCONNECTED]:
		_finish(operation, _error("HTTP_REQUEST_FAILED"))

func _drain_body(operation: Pending) -> void:
	for _i: int in range(MAX_CHUNKS_PER_FRAME):
		if _pending.get(operation.id) != operation:
			return
		if Time.get_ticks_msec() >= operation.deadline:
			_finish(operation, _error("HTTP_TIMEOUT"))
			return
		if not _read_chunk(operation):
			return

func _read_chunk(operation: Pending) -> bool:
	var chunk := operation.http.read_response_body_chunk()
	if operation.received.size() + chunk.size() > (_response_limit()):
		_finish(operation, _error("HTTP_RESPONSE_TOO_LARGE"))
		return false
	operation.received.append_array(chunk)
	if operation.http.get_status() == HTTPClient.STATUS_CONNECTED:
		_success(operation)
		return false
	if operation.http.get_status() != HTTPClient.STATUS_BODY:
		_finish(operation, _error("HTTP_REQUEST_FAILED"))
		return false
	return not chunk.is_empty() or (is_instance_valid(operation.stream) and operation.stream.get_available_bytes() > 0)

func _success(operation: Pending) -> void:
	_finish(operation, {"ok": true, "status_code": operation.status_code, "headers": operation.response_headers, "body": operation.received})

func _finish(operation: Pending, result: Dictionary) -> void:
	if _pending.get(operation.id) != operation: return
	_pending.erase(operation.id)
	operation.result = result
	if operation.http != null: operation.http.close()
	if is_instance_valid(operation.request_task) and operation.request_task.has_method("cancel") \
			and (not operation.request_task.has_method("is_completed") or not operation.request_task.call("is_completed")):
		operation.request_task.call("cancel")
	if is_instance_valid(operation.stream) and (not operation.structured or operation.stream.has_method("close")):
		_close_stream(operation.stream)
	operation.body.clear()
	if _pending.is_empty(): set_process(false)
	operation.finished.emit()

func cancel_request(request_id: String) -> void:
	var operation: Pending = _pending.get(request_id)
	if operation != null: _finish(operation, _error("REQUEST_CANCELLED"))

func close() -> void:
	_closed = true
	for request_id: String in _pending.keys(): cancel_request(request_id)

func _exit_tree() -> void: close()

static func _error(symbol: String) -> Dictionary:
	return {"ok": false, "status_code": 0, "error": symbol}

static func _valid_task(task: Variant) -> bool:
	return is_instance_valid(task) and task.has_method("is_completed") and task.has_method("get_result") and task.has_method("cancel")

func _step_structured(operation: Pending) -> void:
	if not operation.request_task.call("is_completed"): return
	var result: Variant = operation.request_task.call("get_result")
	if not result is Dictionary or not result.get("ok") is bool:
		_finish(operation, _error("HTTP_RESPONSE_INVALID"))
		return
	if not result.ok:
		var error: Variant = result.get("error")
		var symbol: String = error if error is String and not error.is_empty() and error.length() <= 128 else "HTTP_REQUEST_FAILED"
		match symbol:
			"HTTP_SCOPE_DENIED": symbol = "HOST_OPERATION_NOT_ALLOWED"
			"INSTANCE_RETIRED": symbol = "HOST_CLOSED"
			"HTTP_RESPONSE_LIMIT": symbol = "HTTP_RESPONSE_TOO_LARGE"
		_finish(operation, _error(symbol))
		return
	var status: Variant = result.get("status_code")
	var headers: Variant = result.get("headers")
	var bytes: Variant = result.get("body")
	if not status is int or status < 200 or status > 599 or not headers is PackedStringArray or not bytes is PackedByteArray:
		_finish(operation, _error("HTTP_RESPONSE_INVALID"))
	elif status >= 300 and status < 400:
		_finish(operation, _error("HTTP_REDIRECT_REJECTED"))
	elif bytes.size() > _response_limit() or ("\r\n".join(headers)).to_utf8_buffer().size() > MAX_RESPONSE_HEADERS:
		_finish(operation, _error("HTTP_RESPONSE_TOO_LARGE"))
	else:
		_finish(operation, {"ok": true, "status_code": status, "headers": headers.duplicate(), "body": bytes.duplicate()})
