extends RefCounted

## Native runtime requests share a small set of HTTP/1.1 connections.
## This byte transport never retries a dispatched request or owns credentials.
const MAX_CONNECTIONS := 4
const MAX_DYNAMIC_CONNECTIONS := 32
const IDLE_LIFETIME_MS := 30000
const WARM_CHECK_MS := 250
const WARM_RETRY_MS := 1000
signal _advanced

class Response extends RefCounted:
	var result := HTTPRequest.RESULT_CONNECTION_ERROR
	var status := 0
	var body := PackedByteArray()
	var headers := PackedStringArray()
	var phase := "queue"
	var reused := false
	var connect_ms := 0
	var queue_ms := 0
	# Wire bytes before decompression; -1 means no declared/observed length.
	var expected_body_bytes := -1
	var received_body_bytes := 0
	var content_length := -1
	var transfer_encoding := ""
	var content_encoding := ""
	var connection_header := ""
	var http_client_state := -1
	var max_frame_wait_ms := 0
	var connect_phase := ""
	var connect_attempts := 0
	var tcp_state := -1
	var tls_state := -1
	var request_dispatched := false
	var dispatch_denied := false

	func diagnostics() -> Dictionary:
		return {"phase": phase, "connection_reused": reused, "connect_ms": connect_ms, "queue_ms": queue_ms,
			"expected_body_bytes": expected_body_bytes, "received_body_bytes": received_body_bytes,
			"content_length": content_length, "transfer_encoding": transfer_encoding,
			"content_encoding": content_encoding, "connection_header": connection_header,
			"http_client_state": http_client_state, "max_frame_wait_ms": max_frame_wait_ms,
			"connect_phase": connect_phase, "connect_attempts": connect_attempts,
			"tcp_state": tcp_state, "tls_state": tls_state, "request_dispatched": request_dispatched}

class Connection extends RefCounted:
	var client := HTTPClient.new()
	var pending_client: HTTPClient
	var origin := ""
	var busy := false
	var idle_since := 0
	var spare_deadline_ms := 0

## Permit an unsent request to take a same-origin socket released during connect.
var reuse_while_connecting := false

var _tree: SceneTree
var _connections: Array[Connection] = []
var _max_connections := MAX_CONNECTIONS
var _closed := false
var _idle_lifetime_ms := 0
var _url := RegEx.new()
var _warm_url := ""
var _warm_timeout := 0.0
var _warm_pending := false
var _warm_next_ms := 0

func _init(tree: SceneTree, idle_lifetime_ms: int = 0) -> void:
	_tree = tree
	_idle_lifetime_ms = idle_lifetime_ms
	_url.compile("^(https?)://(\\[[^\\]]+\\]|[^/:?#]+)(?::([0-9]+))?(/[^#]*)?$")
	if _tree != null: _tree.process_frame.connect(_advance)

func _advance() -> void:
	for connection: Connection in _connections:
		if connection.busy: continue
		if connection.spare_deadline_ms > 0:
			_advance_spare(connection)
		elif _idle_lifetime_ms > 0 and connection.client.get_status() != HTTPClient.STATUS_DISCONNECTED and Time.get_ticks_msec() - connection.idle_since >= _idle_lifetime_ms:
			connection.client.close()
	_prune_excess_connections()
	_advanced.emit()
	if not _closed and not _warm_url.is_empty() and not _warm_pending and Time.get_ticks_msec() >= _warm_next_ms:
		_refresh_preconnect()

func _prune_excess_connections() -> void:
	if _connections.size() <= _max_connections:
		return
	var idx := _connections.size() - 1
	while idx >= 0 and _connections.size() > _max_connections:
		var connection: Connection = _connections[idx]
		if not connection.busy and connection.spare_deadline_ms == 0 and connection.client.get_status() == HTTPClient.STATUS_DISCONNECTED:
			_connections.remove_at(idx)
		idx -= 1
	while _connections.size() > _max_connections:
		var oldest_idx := -1
		var oldest_idle := 0
		for i: int in range(_connections.size()):
			var connection: Connection = _connections[i]
			if connection.busy or connection.spare_deadline_ms != 0:
				continue
			if oldest_idx < 0 or connection.idle_since < oldest_idle:
				oldest_idx = i
				oldest_idle = connection.idle_since
		if oldest_idx < 0:
			break
		_connections[oldest_idx].client.close()
		_connections.remove_at(oldest_idx)

func _busy_connection_count() -> int:
	var busy := 0
	for connection: Connection in _connections:
		if connection.busy:
			busy += 1
	return busy

# Let an already-started handshake supply the next overlap. It carries no
# HTTP bytes, owns no request and never reserves capacity against a caller.
func _advance_spare(connection: Connection) -> void:
	if Time.get_ticks_msec() < connection.spare_deadline_ms:
		_poll_connect(connection.client)
		if _connecting(connection.client): return
	var now := Time.get_ticks_msec()
	if now < connection.spare_deadline_ms and connection.client.get_status() == HTTPClient.STATUS_CONNECTED:
		connection.idle_since = now
	else:
		connection.client.close()
	connection.spare_deadline_ms = 0

## Scales connection pool ceiling smoothly with server player count while keeping
## small rooms at MAX_CONNECTIONS and bounding large worlds at MAX_DYNAMIC_CONNECTIONS.
static func recommended_connections_for_players(player_count: int) -> int:
	var count := maxi(player_count, 0)
	if count <= MAX_CONNECTIONS:
		return MAX_CONNECTIONS
	return clampi(MAX_CONNECTIONS + ceili(float(count) / 3.0), MAX_CONNECTIONS, MAX_DYNAMIC_CONNECTIONS)

func max_connections() -> int:
	return _max_connections

func set_max_connections(limit: int) -> void:
	_max_connections = clampi(limit, MAX_CONNECTIONS, MAX_DYNAMIC_CONNECTIONS)
	_prune_excess_connections()

## Admission falls back to its existing per-request path at capacity instead
## of adding a queue to the previously unbounded admission concurrency.
func has_available_lane() -> bool:
	if _closed or _tree == null: return false
	return _busy_connection_count() < _max_connections

## Select only an idle, live socket to the same authority. A speculative
## caller must not create a connection or queue behind another request.
func has_reusable_connection(url: String) -> bool:
	if _closed or _tree == null: return false
	var parsed := _url.search(url)
	if parsed == null: return false
	var origin := parsed.get_string(1) + "://" + parsed.get_string(2) + ":" + parsed.get_string(3)
	return _idle_connection(origin) != null

func _idle_connection(origin: String) -> Connection:
	for connection: Connection in _connections:
		if connection.busy or connection.origin != origin or connection.client.get_status() != HTTPClient.STATUS_CONNECTED: continue
		connection.client.poll()
		if connection.client.get_status() == HTTPClient.STATUS_CONNECTED: return connection
	return null

## Move an idle, verified connection between native pools for the same
## authority. Each request still provides its own headers and payload.
func adopt_idle_connection(source: RefCounted, url: String) -> bool:
	if source == null or source == self or _closed or _tree == null or source._closed or source._tree != _tree:
		return false
	var parsed := _url.search(url)
	if parsed == null or has_reusable_connection(url): return false
	var replace := -1
	if _connections.size() >= _max_connections:
		for index: int in range(_connections.size()):
			var candidate := _connections[index]
			if not candidate.busy and candidate.client.get_status() == HTTPClient.STATUS_DISCONNECTED:
				replace = index
				break
		if replace < 0: return false
	var origin := parsed.get_string(1) + "://" + parsed.get_string(2) + ":" + parsed.get_string(3)
	for connection: Connection in source._connections:
		if connection.busy or connection.origin != origin or connection.client.get_status() != HTTPClient.STATUS_CONNECTED: continue
		if source._idle_lifetime_ms > 0 and Time.get_ticks_msec() - connection.idle_since >= source._idle_lifetime_ms: continue
		connection.client.poll()
		if connection.client.get_status() != HTTPClient.STATUS_CONNECTED: continue
		source._connections.erase(connection)
		if replace >= 0:
			_connections[replace] = connection
		else:
			_connections.append(connection)
		return true
	return false

## Speculative DNS/TCP/TLS only: no HTTP bytes, credentials or business action.
## A live request may use a different lane while this one is still connecting.
func preconnect(url: String, timeout_seconds: float) -> Response:
	var response := Response.new()
	var parsed := _url.search(url)
	if parsed == null or _closed or _tree == null or not _connections.is_empty(): return response
	var connection := Connection.new()
	_connections.append(connection)
	return await _connect(connection, parsed, timeout_seconds)

## Keep one credential-free connection available until the first real request.
## Replace aging sockets before local expiry; poll idle sockets for peer closes.
## A live request never waits for this work or automatically replays a POST.
func preconnect_until_request(url: String, timeout_seconds: float) -> void:
	if _closed or _tree == null or _url.search(url) == null or timeout_seconds <= 0 or not _warm_url.is_empty(): return
	_warm_url = url
	_warm_timeout = timeout_seconds
	_refresh_preconnect()

func _refresh_preconnect() -> void:
	_warm_pending = true
	var parsed := _url.search(_warm_url)
	var origin := parsed.get_string(1) + "://" + parsed.get_string(2) + ":" + parsed.get_string(3)
	var now := Time.get_ticks_msec()
	# Renewal leaves the old usable socket available while its replacement connects.
	var refresh_ms := maxi(1, int(_idle_lifetime_ms * 2 / 3)) if _idle_lifetime_ms > 0 else 20000
	var available: Connection
	for candidate: Connection in _connections:
		if candidate.busy: continue
		if candidate.origin == origin and candidate.client.get_status() == HTTPClient.STATUS_CONNECTED:
			candidate.client.poll()
			if candidate.client.get_status() == HTTPClient.STATUS_CONNECTED and now - candidate.idle_since < refresh_ms:
				_warm_next_ms = now + WARM_CHECK_MS
				_warm_pending = false
				return
		if candidate.client.get_status() != HTTPClient.STATUS_CONNECTED: available = candidate
	if available == null and _connections.size() < _max_connections:
		available = Connection.new()
		_connections.append(available)
	if available == null:
		_warm_next_ms = now + WARM_CHECK_MS
		_warm_pending = false
		return
	var response := await _connect(available, parsed, _warm_timeout)
	if response.result == HTTPRequest.RESULT_SUCCESS and not _closed:
		for candidate: Connection in _connections:
			if candidate != available and not candidate.busy and candidate.origin == origin:
				candidate.client.close()
	_warm_next_ms = Time.get_ticks_msec() + (WARM_CHECK_MS if response.result == HTTPRequest.RESULT_SUCCESS else WARM_RETRY_MS)
	_warm_pending = false

func _connect(connection: Connection, parsed: RegExMatch, timeout_seconds: float) -> Response:
	var response := Response.new()
	connection.busy = true
	connection.origin = parsed.get_string(1) + "://" + parsed.get_string(2) + ":" + parsed.get_string(3)
	var started := Time.get_ticks_msec()
	var deadline := started + maxi(1, int(timeout_seconds * 1000.0))
	var host := parsed.get_string(2).trim_prefix("[").trim_suffix("]")
	var port := int(parsed.get_string(3)) if not parsed.get_string(3).is_empty() else -1
	response.phase = "connect"
	if connection.client.connect_to_host(parsed.get_string(1) + "://" + host, port) != OK:
		return _finish(connection, response)
	while not _closed and Time.get_ticks_msec() < deadline and connection.client.get_status() in [HTTPClient.STATUS_RESOLVING, HTTPClient.STATUS_CONNECTING]:
		_poll_connect(connection.client)
		if connection.client.get_status() in [HTTPClient.STATUS_RESOLVING, HTTPClient.STATUS_CONNECTING]: await _advanced
	response.connect_ms = Time.get_ticks_msec() - started
	if _closed: response.result = HTTPRequest.RESULT_NO_RESPONSE
	elif Time.get_ticks_msec() >= deadline: response.result = HTTPRequest.RESULT_TIMEOUT
	elif connection.client.get_status() == HTTPClient.STATUS_CONNECTED: response.result = HTTPRequest.RESULT_SUCCESS
	else: response.result = _failure(connection.client.get_status())
	return _finish(connection, response)

# DNS resolution can create the socket during poll(). Configure each TCP
# candidate before TLS wrapping, including address retries. Restore batching
# once connected so large HTTP saves keep their existing packet behavior.
static func _poll_connect(client: HTTPClient) -> void:
	var stream := client.get_connection()
	if stream is StreamPeerTCP and stream.get_status() in [StreamPeerTCP.STATUS_CONNECTING, StreamPeerTCP.STATUS_CONNECTED]:
		stream.set_no_delay(true)
	client.poll()
	if client.get_status() == HTTPClient.STATUS_CONNECTED:
		stream = client.get_connection()
		if stream is StreamPeerTLS: stream = stream.get_stream()
		if stream is StreamPeerTCP: stream.set_no_delay(false)

func request(url: String, headers: PackedStringArray, payload: String, timeout_seconds: float, observer: Callable = Callable(), method: HTTPClient.Method = HTTPClient.METHOD_POST, cancelled: Callable = Callable(), race_connect: bool = false, may_dispatch := Callable()) -> Response:
	var response := Response.new()
	# Permission may tighten while waiting for a lane or connecting. After the
	# first send, only normal cancellation applies so its receipt can arrive.
	if not may_dispatch.is_null():
		var cancel_request := cancelled
		cancelled = func() -> bool:
			if not response.request_dispatched and not response.dispatch_denied:
				response.dispatch_denied = not may_dispatch.is_valid() or not may_dispatch.call()
			return response.dispatch_denied or _cancelled(cancel_request)
	var started := Time.get_ticks_msec()
	var deadline := started + maxi(1, int(timeout_seconds * 1000.0))
	_observe(observer, "pool_wait_started")
	var parsed := _url.search(url)
	if parsed == null or _tree == null or _closed: return response
	_warm_url = ""
	var origin := parsed.get_string(1) + "://" + parsed.get_string(2) + ":" + parsed.get_string(3)
	var connection: Connection
	while connection == null and not _closed and not _cancelled(cancelled) and Time.get_ticks_msec() < deadline:
		if _busy_connection_count() < _max_connections:
			# Prefer a ready socket, then a continuing handshake, then a free lane.
			for candidate: Connection in _connections:
				if candidate.busy or candidate.origin != origin: continue
				if candidate.client.get_status() == HTTPClient.STATUS_CONNECTED:
					connection = candidate
					break
				if connection == null and candidate.spare_deadline_ms > Time.get_ticks_msec():
					connection = candidate
			for candidate: Connection in _connections:
				if connection != null: break
				if not candidate.busy:
					connection = candidate
					break
			if connection == null and _connections.size() < _max_connections:
				connection = Connection.new()
				_connections.append(connection)
		if connection == null: await _frame_wait(response)
	response.queue_ms = Time.get_ticks_msec() - started
	_observe(observer, "pool_acquired", {"queue_ms": response.queue_ms})
	if connection == null:
		response.result = HTTPRequest.RESULT_NO_RESPONSE if _closed or _cancelled(cancelled) else HTTPRequest.RESULT_TIMEOUT
		return response
	connection.busy = true
	var client := connection.client
	# Detect an idle peer close before dispatch. A failure after request() is
	# returned to the operation owner as unknown, never automatically replayed.
	if connection.origin == origin and client.get_status() == HTTPClient.STATUS_CONNECTED:
		client.poll()
	response.reused = connection.origin == origin and client.get_status() == HTTPClient.STATUS_CONNECTED
	if connection.origin != origin:
		connection.spare_deadline_ms = 0
		connection.origin = origin
	response.phase = "connect"
	if not response.reused:
		await _connect_request(connection, parsed, deadline, response, observer, cancelled, race_connect)
		client = connection.client
	else:
		_capture_connect(client, response)
	response.connect_ms = Time.get_ticks_msec() - started - response.queue_ms
	_observe(observer, "connection_finished", response.diagnostics())
	_observe(observer, "connection_ready", {"connection_reused": response.reused, "connect_ms": response.connect_ms, "http_client_id": client.get_instance_id()})
	if _closed or _cancelled(cancelled) or Time.get_ticks_msec() >= deadline:
		response.result = HTTPRequest.RESULT_NO_RESPONSE if _closed or _cancelled(cancelled) else HTTPRequest.RESULT_TIMEOUT
		return _finish(connection, response)
	if client.get_status() != HTTPClient.STATUS_CONNECTED:
		return _finish(connection, response)
	var path := parsed.get_string(4)
	if path.is_empty(): path = "/"
	var request_headers := headers.duplicate()
	request_headers.append("Accept-Encoding: gzip, deflate")
	_observe(observer, "request_called")
	# An observer can synchronously retire this owner. No HTTP bytes may follow.
	if _closed or _cancelled(cancelled) or Time.get_ticks_msec() >= deadline:
		response.result = HTTPRequest.RESULT_NO_RESPONSE if _closed or _cancelled(cancelled) else HTTPRequest.RESULT_TIMEOUT
		return _finish(connection, response)
	var diagnostic_request_started := Time.get_ticks_usec()
	response.phase = "dispatch"
	response.request_dispatched = true
	var request_error := client.request(method, path, request_headers, payload)
	_observe(observer, "request_returned", {"result": request_error, "request_call_us": Time.get_ticks_usec()-diagnostic_request_started})
	if request_error != OK:
		response.result = HTTPRequest.RESULT_CONNECTION_ERROR
		return _finish(connection, response)
	response.phase = "response"
	var diagnostic_poll_count := 0
	var diagnostic_poll_cpu := 0
	var diagnostic_poll_max := 0
	var diagnostic_gap_max := 0
	var diagnostic_last_poll := Time.get_ticks_usec()
	while not _closed and not _cancelled(cancelled) and Time.get_ticks_msec() < deadline and client.get_status() == HTTPClient.STATUS_REQUESTING:
		var diagnostic_poll_started := Time.get_ticks_usec()
		diagnostic_gap_max = maxi(diagnostic_gap_max, diagnostic_poll_started-diagnostic_last_poll)
		client.poll()
		var diagnostic_poll_elapsed := Time.get_ticks_usec()-diagnostic_poll_started
		diagnostic_last_poll = diagnostic_poll_started
		diagnostic_poll_count += 1
		diagnostic_poll_cpu += diagnostic_poll_elapsed
		diagnostic_poll_max = maxi(diagnostic_poll_max, diagnostic_poll_elapsed)
		# poll() may have delivered the headers/body now. Waiting another frame
		# would add one render interval to every sequential Storage request.
		if client.get_status() == HTTPClient.STATUS_REQUESTING: await _frame_wait(response)
	_observe(observer, "response_poll_finished", {"poll_count": diagnostic_poll_count, "poll_cpu_us": diagnostic_poll_cpu,
		"max_poll_call_us": diagnostic_poll_max, "max_poll_gap_us": diagnostic_gap_max, "state": client.get_status()})
	if _closed or _cancelled(cancelled) or Time.get_ticks_msec() >= deadline:
		response.result = HTTPRequest.RESULT_NO_RESPONSE if _closed or _cancelled(cancelled) else HTTPRequest.RESULT_TIMEOUT
		return _finish(connection, response)
	if not client.has_response():
		response.result = _failure(client.get_status())
		return _finish(connection, response)
	response.status = client.get_response_code()
	_observe(observer, "response_headers_available", {"http_status": response.status})
	var encoding := ""
	response.headers = client.get_response_headers()
	for header: String in response.headers:
		var diagnostic_split := header.find(":")
		if diagnostic_split >= 0:
			var name := header.substr(0, diagnostic_split).strip_edges().to_lower()
			var value := header.substr(diagnostic_split + 1).strip_edges().to_lower()
			# Keep only numeric length and known framing tokens, never raw headers.
			match name:
				"content-length": response.content_length = value.to_int() if value.is_valid_int() and value.to_int() >= 0 else -1
				"transfer-encoding": response.transfer_encoding = _framing_token(value, ["chunked", "identity"])
				"content-encoding": response.content_encoding = _framing_token(value, ["identity", "gzip", "deflate"])
				"connection": response.connection_header = _connection_token(value, response.connection_header)
		if diagnostic_split >= 0 and header.substr(0, diagnostic_split).to_lower() in ["x-request-id", "x-trace-id"]:
			_observe(observer, "response_trace", {"response_trace_id": header.substr(diagnostic_split+1).strip_edges()})
		if header.to_lower().begins_with("content-encoding:"):
			encoding = header.get_slice(":", 1).strip_edges().to_lower()
	var expected := client.get_response_body_length()
	response.expected_body_bytes = expected
	response.phase = "body"
	_observe(observer, "body_read_started")
	while not _closed and not _cancelled(cancelled) and Time.get_ticks_msec() < deadline and client.get_status() == HTTPClient.STATUS_BODY:
		# TLS may already hold the complete response followed by close_notify.
		# Polling first can retire that connection before its buffered body is
		# consumed. Drain available bytes before observing another socket event.
		var chunk := client.read_response_body_chunk()
		response.body.append_array(chunk)
		if client.get_status() != HTTPClient.STATUS_BODY: break
		var conn := client.get_connection()
		if not chunk.is_empty() or (conn != null and conn.get_available_bytes() > 0): continue
		client.poll()
		await _frame_wait(response)
	response.received_body_bytes = response.body.size()
	if _closed or _cancelled(cancelled) or Time.get_ticks_msec() >= deadline:
		response.result = HTTPRequest.RESULT_NO_RESPONSE if _closed or _cancelled(cancelled) else HTTPRequest.RESULT_TIMEOUT
	elif expected >= 0 and response.body.size() != expected:
		response.result = HTTPRequest.RESULT_CHUNKED_BODY_SIZE_MISMATCH
	elif client.is_response_chunked() and client.get_status() != HTTPClient.STATUS_CONNECTED:
		# EOF alone cannot prove the zero chunk and trailers were received.
		response.result = HTTPRequest.RESULT_CHUNKED_BODY_SIZE_MISMATCH
	elif client.get_status() not in [HTTPClient.STATUS_CONNECTED, HTTPClient.STATUS_DISCONNECTED]:
		response.result = _failure(client.get_status())
	else:
		response.result = HTTPRequest.RESULT_SUCCESS
		if not response.body.is_empty() and encoding in ["gzip", "deflate"]:
			response.body = response.body.decompress_dynamic(-1, FileAccess.COMPRESSION_GZIP if encoding == "gzip" else FileAccess.COMPRESSION_DEFLATE)
			if response.body.is_empty(): response.result = HTTPRequest.RESULT_BODY_DECOMPRESS_FAILED
		elif not encoding.is_empty() and encoding not in ["identity", "gzip", "deflate"]:
			response.result = HTTPRequest.RESULT_BODY_DECOMPRESS_FAILED
	_observe(observer, "body_read_finished", {"result": response.result, "http_status": response.status})
	return _finish(connection, response)

## Race only credential-free connection establishment, under the original
## absolute deadline. The first candidate keeps its full remaining budget;
## a stalled candidate cannot consume the sole chance to reach the authority.
## Only the selected, verified socket may receive one HTTP request.
func _connect_request(connection: Connection, parsed: RegExMatch, deadline: int, response: Response, observer: Callable, cancelled: Callable, race_connect: bool) -> void:
	var primary := connection.client
	var host := parsed.get_string(1) + "://" + parsed.get_string(2).trim_prefix("[").trim_suffix("]")
	var port := int(parsed.get_string(3)) if not parsed.get_string(3).is_empty() else -1
	var fallback_at := Time.get_ticks_msec() + maxi(1, (deadline - Time.get_ticks_msec()) / 2)
	# A new overlap can arrive before setup finishes. Continue the same
	# handshake without extending its idle lifetime on repeated handoffs.
	var setup_deadline := mini(connection.spare_deadline_ms, deadline)
	connection.spare_deadline_ms = 0
	if race_connect or setup_deadline <= Time.get_ticks_msec() or not _connecting(primary):
		primary.close()
		primary.connect_to_host(host, port)
		setup_deadline = deadline
	response.connect_attempts = 1
	var alternate: HTTPClient
	var selected: HTTPClient
	var previous_primary := ""
	var previous_alternate := ""
	while not _closed and not _cancelled(cancelled) and Time.get_ticks_msec() < deadline:
		# Only an inherited handshake can expire before this request. Replace
		# it once, in place, without restarting the request's remaining budget.
		if setup_deadline < deadline and Time.get_ticks_msec() >= setup_deadline:
			primary.close()
			primary.connect_to_host(host, port)
			setup_deadline = deadline
			response.connect_attempts = 2
			previous_primary = ""
		if _connecting(primary): _poll_connect(primary)
		if alternate != null and _connecting(alternate): _poll_connect(alternate)
		var phase := _connect_phase(primary)
		if phase != previous_primary:
			previous_primary = phase
			_observe(observer, "connection_candidate", {"connect_attempt": 1 if race_connect else response.connect_attempts, "connect_phase": phase, "http_client_state": primary.get_status()})
		if alternate != null:
			phase = _connect_phase(alternate)
			if phase != previous_alternate:
				previous_alternate = phase
				_observe(observer, "connection_candidate", {"connect_attempt": 2, "connect_phase": phase, "http_client_state": alternate.get_status()})
		if _closed or _cancelled(cancelled): break
		var now := Time.get_ticks_msec()
		if now >= deadline: break
		# A poll or its observer can outlast the inherited handshake. Re-enter
		# the one replacement path above before selecting even a ready socket.
		# Leave definitive connection errors on their normal failure path.
		if now >= setup_deadline and (_connecting(primary) or primary.get_status() == HTTPClient.STATUS_CONNECTED):
			continue
		if primary.get_status() == HTTPClient.STATUS_CONNECTED:
			selected = primary
			break
		if alternate != null and alternate.get_status() == HTTPClient.STATUS_CONNECTED:
			selected = alternate
			break
		if reuse_while_connecting and not race_connect and _connections.size() > 1 and _connecting(primary):
			var idle := _idle_connection(connection.origin)
			if idle != null:
				# Swap without yielding. The busy lane keeps its request and the
				# idle lane may finish connecting under the original deadline.
				selected = idle.client
				idle.client = primary
				idle.spare_deadline_ms = setup_deadline
				response.reused = true
				break
		# Definitive TLS/certificate errors do not initiate another attempt.
		var transient := primary.get_status() in [HTTPClient.STATUS_CANT_RESOLVE, HTTPClient.STATUS_CANT_CONNECT, HTTPClient.STATUS_CONNECTION_ERROR, HTTPClient.STATUS_DISCONNECTED]
		if race_connect and alternate == null and (transient or (_connecting(primary) and Time.get_ticks_msec() >= fallback_at)):
			alternate = HTTPClient.new()
			connection.pending_client = alternate
			alternate.connect_to_host(host, port)
			response.connect_attempts = 2
		elif not _connecting(primary) and (alternate == null or not _connecting(alternate)):
			break
		await _frame_wait(response)
	if selected == null:
		selected = alternate if alternate != null and _connecting(alternate) and not _connecting(primary) else primary
	# Finish the transfer and retire losers before any cancellation callback
	# can re-enter the pool or close the owner.
	connection.client = selected
	connection.pending_client = null
	if primary != selected and not response.reused: primary.close()
	if alternate != null and alternate != selected: alternate.close()
	_capture_connect(selected, response)
	if _closed or _cancelled(cancelled): response.result = HTTPRequest.RESULT_NO_RESPONSE
	elif Time.get_ticks_msec() >= deadline: response.result = HTTPRequest.RESULT_TIMEOUT
	elif selected.get_status() == HTTPClient.STATUS_CONNECTED: response.result = HTTPRequest.RESULT_SUCCESS
	else: response.result = _failure(selected.get_status())

static func _connecting(client: HTTPClient) -> bool:
	return client.get_status() in [HTTPClient.STATUS_RESOLVING, HTTPClient.STATUS_CONNECTING]

static func _connect_phase(client: HTTPClient) -> String:
	if client.get_status() in [HTTPClient.STATUS_RESOLVING, HTTPClient.STATUS_CANT_RESOLVE]: return "dns"
	if client.get_status() == HTTPClient.STATUS_CONNECTED: return "ready"
	if client.get_status() == HTTPClient.STATUS_TLS_HANDSHAKE_ERROR or client.get_connection() is StreamPeerTLS: return "tls"
	return "tcp"

static func _capture_connect(client: HTTPClient, response: Response) -> void:
	response.connect_phase = _connect_phase(client)
	response.http_client_state = client.get_status()
	var stream := client.get_connection()
	if stream is StreamPeerTLS:
		response.tls_state = stream.get_status()
		stream = stream.get_stream()
	if stream is StreamPeerTCP: response.tcp_state = stream.get_status()

func _cancelled(cancelled: Callable) -> bool:
	return cancelled.is_valid() and bool(cancelled.call())

func _observe(observer: Callable, stage: String, values: Dictionary = {}) -> void:
	if observer.is_valid():
		var record := values.duplicate()
		record["stage"] = stage
		observer.call(record)

func _finish(connection: Connection, response: Response) -> Response:
	# Capture the terminal state before failure cleanup closes the socket.
	response.http_client_state = connection.client.get_status()
	# Let the operation owner's next attempt reach a healthy backend after an
	# overload/draining response. Closing a socket does not replay its request.
	if response.result != HTTPRequest.RESULT_SUCCESS or response.connection_header == "close" or response.status in [429, 500, 502, 503, 504]: connection.client.close()
	connection.busy = false
	connection.idle_since = Time.get_ticks_msec()
	return response

func _frame_wait(response: Response) -> void:
	var started := Time.get_ticks_msec()
	await _advanced
	response.max_frame_wait_ms = maxi(response.max_frame_wait_ms, Time.get_ticks_msec() - started)

static func _framing_token(value: String, known: Array) -> String:
	return value if value in known else "other"

static func _connection_token(value: String, previous: String) -> String:
	# Connection is a token list; close wins across lists and repeated fields.
	# Keep diagnostics allowlisted instead of exposing arbitrary header values.
	if previous == "close": return "close"
	var result := previous if previous == "keep-alive" else "other"
	for part: String in value.split(","):
		var token := part.strip_edges().to_lower()
		if token == "close": return "close"
		if token == "keep-alive": result = "keep-alive"
	return result

func _failure(status: int) -> int:
	match status:
		HTTPClient.STATUS_CANT_RESOLVE: return HTTPRequest.RESULT_CANT_RESOLVE
		HTTPClient.STATUS_CANT_CONNECT: return HTTPRequest.RESULT_CANT_CONNECT
		HTTPClient.STATUS_TLS_HANDSHAKE_ERROR: return HTTPRequest.RESULT_TLS_HANDSHAKE_ERROR
	return HTTPRequest.RESULT_CONNECTION_ERROR

func close() -> void:
	if _closed: return
	_closed = true
	_warm_url = ""
	if _tree != null and _tree.process_frame.is_connected(_advance): _tree.process_frame.disconnect(_advance)
	for connection: Connection in _connections:
		connection.client.close()
		if connection.pending_client != null: connection.pending_client.close()
	# Resolve callers while their runtime owner still exists, including callers
	# waiting for a lane. No coroutine is stranded on a future engine frame.
	_advanced.emit()
