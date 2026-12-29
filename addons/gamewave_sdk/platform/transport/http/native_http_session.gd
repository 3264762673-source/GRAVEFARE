# One worker owns this connection for its entire lifetime. No SceneTree access,
# blocking reads, redirects or implicit retries after request_raw.
extends RefCounted

const MAX_RESPONSE_BYTES := 64 * 1024
const IDLE_LIMIT_MS := 15000
static var _url := RegEx.create_from_string(
	r"^(https?)://([a-zA-Z0-9._-]+|\[[0-9a-fA-F:]+\])(?::([0-9]{1,5}))?(/[^\x00-\x20#\\]*)\z")

var _client: HTTPClient
var _origin := ""
var _idle_since_ms := 0


# Check compatibility before handing off. Other URL forms stay on HTTPRequest.
static func target(url: String) -> Dictionary:
	var parts := _url.search(url)
	if parts == null: return {}
	var secure := parts.get_string(1) == "https"
	var host := parts.get_string(2)
	var port := 443 if secure else 80
	if not parts.get_string(3).is_empty():
		port = int(parts.get_string(3))
		if port < 1 or port > 65535: return {}
	return {"host": host.trim_prefix("[").trim_suffix("]"), "port": port, "secure": secure,
		"origin": parts.get_string(1) + "://" + host + ":" + str(port), "path": parts.get_string(4)}


func close() -> void:
	if _client != null: _client.close()
	_client = null
	_origin = ""


func _failed(code: int, status := 0, headers := PackedStringArray()) -> Dictionary:
	close()
	return {"ok": false, "error": "HTTP_REQUEST_FAILED", "status_code": status,
		"headers": headers, "transport_result": code}


func post(destination: Dictionary, headers: PackedStringArray, body: PackedByteArray,
		deadline_ms: int, cancelled: Semaphore) -> Dictionary:
	if cancelled.try_wait() or Time.get_ticks_msec() >= deadline_ms:
		return _failed(HTTPRequest.RESULT_TIMEOUT)
	if _client != null and (_origin != destination.origin or Time.get_ticks_msec() - _idle_since_ms >= IDLE_LIMIT_MS \
			or _client.poll() != OK or _client.get_status() != HTTPClient.STATUS_CONNECTED):
		close()
	if _client == null:
		_client = HTTPClient.new()
		_client.blocking_mode_enabled = false
		var tls := TLSOptions.client() if destination.secure else null
		if _client.connect_to_host(destination.host, destination.port, tls) != OK:
			return _failed(HTTPRequest.RESULT_CANT_CONNECT)
		_origin = destination.origin
	var sent := false
	var status := 0
	var response_headers := PackedStringArray()
	var bytes := PackedByteArray()
	var length := -1
	var chunked := false
	var retire := false
	while true:
		if cancelled.try_wait() or Time.get_ticks_msec() >= deadline_ms:
			return _failed(HTTPRequest.RESULT_TIMEOUT)
		if _client.poll() != OK:
			return _failed(HTTPRequest.RESULT_CONNECTION_ERROR, status, response_headers)
		var state := _client.get_status()
		if not sent and state == HTTPClient.STATUS_CONNECTED:
			headers.append("Accept-Encoding: identity")
			if _client.request_raw(HTTPClient.METHOD_POST, destination.path, headers, body) != OK:
				return _failed(HTTPRequest.RESULT_CONNECTION_ERROR)
			sent = true
			continue
		if sent and status == 0 and _client.has_response():
			status = _client.get_response_code()
			length = _client.get_response_body_length()
			chunked = _client.is_response_chunked()
			response_headers = _client.get_response_headers()
			for line in response_headers:
				if line.get_slice(":", 0).strip_edges().to_lower() == "connection" and "close" in line.to_lower():
					retire = true
			if length > MAX_RESPONSE_BYTES:
				return _failed(HTTPRequest.RESULT_BODY_SIZE_LIMIT_EXCEEDED, status, response_headers)
		if state == HTTPClient.STATUS_BODY:
			var chunk := _client.read_response_body_chunk()
			if bytes.size() + chunk.size() > MAX_RESPONSE_BYTES:
				return _failed(HTTPRequest.RESULT_BODY_SIZE_LIMIT_EXCEEDED, status, response_headers)
			bytes.append_array(chunk)
			state = _client.get_status()
			if state == HTTPClient.STATUS_BODY and not chunk.is_empty(): continue
		if sent and state in [HTTPClient.STATUS_CONNECTED, HTTPClient.STATUS_DISCONNECTED]:
			var eof := state == HTTPClient.STATUS_DISCONNECTED
			if status == 0 or (length >= 0 and bytes.size() != length) or (eof and (chunked or not retire)):
				return _failed(HTTPRequest.RESULT_CONNECTION_ERROR, status, response_headers)
			if retire or eof: close()
			else: _idle_since_ms = Time.get_ticks_msec()
			return {"ok": true, "status_code": status, "headers": response_headers, "body": bytes}
		if state not in [HTTPClient.STATUS_RESOLVING, HTTPClient.STATUS_CONNECTING,
				HTTPClient.STATUS_REQUESTING, HTTPClient.STATUS_BODY]:
			return _failed(HTTPRequest.RESULT_CONNECTION_ERROR, status, response_headers)
		# Only an active request wakes to poll. The idle worker sleeps on a semaphore.
		OS.delay_msec(2)
	return _failed(HTTPRequest.RESULT_CONNECTION_ERROR)
