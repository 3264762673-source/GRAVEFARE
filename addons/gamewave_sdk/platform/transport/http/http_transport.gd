extends Node

const Trace := preload("res://addons/gamewave_sdk/platform/transport/http/http_request_trace.gd")

# This internal transport packet carries bytes, not an SDK service result.
class Pending extends RefCounted:
	signal finished(value: Dictionary)
	var result: Dictionary = {}
	var http: HTTPRequest
	var trace: Trace
	var started_frame: int
	var deadline_msec: int
	func complete(value: Dictionary) -> void:
		if not result.is_empty(): return
		result = value.duplicate(true)
		finished.emit(result.duplicate(true))

var _requests: Dictionary[String, Pending] = {}
var _closed := false
var entry_observer: Callable
# Optional byte cap owned by an isolated protocol client; preserve the engine default.
var response_body_limit := -1

func _init() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS

func _ready() -> void:
	# Godot enables script _process on tree entry, after _init has run.
	set_process(not _requests.is_empty())

func request(method: int, url: String, headers: PackedStringArray, body: PackedByteArray, timeout: float, request_id: String, max_redirects: int = 8) -> Dictionary:
	var trace := Trace.new(method, url, timeout, request_id)
	if _closed or not is_inside_tree():
		trace.write("transport_unavailable", {}, true)
		return {"ok": false, "error": "TRANSPORT_CLOSED", "status_code": 0}
	var operation := Pending.new()
	var http := HTTPRequest.new()
	# Threaded HTTPRequest cancellation joins a worker before closing its socket.
	# A partial response can block that join (including queue_free/tree exit).
	# Nonblocking engine polling keeps retirement on the SceneTree bounded by
	# local cleanup instead of waiting for the peer to finish sending its body.
	http.use_threads = false
	http.max_redirects = max_redirects
	http.body_size_limit = response_body_limit
	# HTTPRequest's Timer debits the whole engine frame, including startup work
	# before this request existed. Own the byte-transport budget in wall time.
	http.timeout = 0.0
	add_child(http)
	operation.http = http
	operation.trace = trace
	operation.started_frame = Engine.get_process_frames()
	operation.deadline_msec = Time.get_ticks_msec() + int(maxf(timeout, 0.1) * 1000.0)
	_requests[request_id] = operation
	set_process(true)
	if entry_observer.is_valid(): entry_observer.call(request_id, http)
	http.request_completed.connect(_on_completed.bind(request_id))
	var error := http.request_raw(url, headers, method, body)
	trace.sample(http)
	trace.write("engine_start", {"engine_error": error}, error != OK)
	if error != OK:
		_finish(request_id, {"ok": false, "error": "REQUEST_START_FAILED", "status_code": 0})
	if operation.result.is_empty():
		await operation.finished
	return operation.result

## Conservative proof for the Web engine's frame-driven initial connection.
## No frame advanced and the live client is still in an initial RESOLVING/CONNECTING state:
## it cannot have reached fetch(), including a later redirect. Never infer this
## from sampled diagnostics, missing responses, or native DNS resolution.
func is_web_request_undispatched(request_id: String) -> bool:
	if not OS.has_feature("web") or not _requests.has(request_id):
		return false
	var request := _requests[request_id]
	return Engine.get_process_frames() == request.started_frame and request.http.get_http_client_status() in [HTTPClient.STATUS_RESOLVING, HTTPClient.STATUS_CONNECTING]

## Optional hook for protocol cancellation diagnostics.
func set_cancel_reason(request_id: String, reason: String) -> void:
	if _requests.has(request_id) and reason in ["deadline_exceeded", "caller_cancelled", "client_cancelled"]:
		_requests[request_id].trace.cancel_reason = reason

func cancel_request(request_id: String) -> void:
	_finish(request_id, {"ok": false, "error": "REQUEST_CANCELLED", "status_code": 0})

func close() -> void:
	_closed = true
	for request_id in _requests.keys():
		cancel_request(request_id)

func _on_completed(result: int, response_code: int, headers: PackedStringArray, body: PackedByteArray, request_id: String) -> void:
	if not _requests.has(request_id):
		return
	# Deferred completion may arrive before the next poll after a stalled frame.
	if Time.get_ticks_msec() >= _requests[request_id].deadline_msec:
		_timeout(request_id)
		return
	_finish(request_id, {"ok": result == HTTPRequest.RESULT_SUCCESS,
		"error": "HTTP_REQUEST_FAILED" if result != HTTPRequest.RESULT_SUCCESS else "",
		"status_code": response_code, "headers": headers, "body": body, "transport_result": result})

func _process(_delta: float) -> void:
	var now := Time.get_ticks_msec()
	for request_id in _requests.keys():
		if not _requests.has(request_id):
			continue
		_requests[request_id].trace.sample(_requests[request_id].http)
		if now >= _requests[request_id].deadline_msec:
			_timeout(request_id)

func _timeout(request_id: String) -> void:
	_finish(request_id, {"ok": false, "error": "HTTP_REQUEST_FAILED", "status_code": 0,
		"transport_result": HTTPRequest.RESULT_TIMEOUT})

func _finish(request_id: String, result: Dictionary) -> void:
	if not _requests.has(request_id):
		return
	var request := _requests[request_id]
	_requests.erase(request_id)
	if _requests.is_empty():
		set_process(false)
	var trace: Trace = request.trace
	trace.sample(request.http)
	var cancelled := str(result.get("error", "")) == "REQUEST_CANCELLED"
	var downloaded_bytes := request.http.get_downloaded_bytes()
	trace.write("cancel_started")
	var cancel_started := Time.get_ticks_usec()
	request.http.cancel_request()
	var cancel_usec := Time.get_ticks_usec() - cancel_started
	trace.write("finished", {
		"outcome": trace.cancel_reason if cancelled else ("response" if result.get("ok", false) else "transport_error"),
		"engine_result": int(result.get("transport_result", -1)), "http_status": int(result.get("status_code", 0)),
		"downloaded_bytes": downloaded_bytes, "cancel_usec": cancel_usec,
	}, not result.get("ok", false) or int(result.get("status_code", 0)) >= 400)
	request.http.queue_free()
	request.complete(result)

func _exit_tree() -> void:
	close()
