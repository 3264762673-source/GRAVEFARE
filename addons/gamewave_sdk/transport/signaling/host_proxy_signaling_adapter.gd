extends "./websocket_signaling_adapter.gd"

var _options: Dictionary
var _generation := 0
var _routes: Dictionary[int, String] = {}
var _reconnect_at := 0
var _retry_ms := 200


func validate_options(role: StringName, options: Dictionary) -> Error:
	var url := str(options.get("signaling_url", ""))
	var prefix := "ws://127.0.0.1:"
	var path := "/local/v1/signaling"
	var port := url.trim_prefix(prefix).trim_suffix(path)
	if (role != &"server" or url != prefix + port + path or not port.is_valid_int()
			or int(port) <= 0 or int(port) > 65535 or port != str(int(port))
			or str(options.get("proxy_bearer", "")).is_empty()):
		last_error_code = &"LOCAL_CONTROL_SIGNALING_CONFIG"
		return ERR_INVALID_PARAMETER
	return OK


func start(role: StringName, options: Dictionary) -> Error:
	stop()
	var error := validate_options(role, options)
	if error != OK:
		return error
	_options = options.duplicate()
	return _connect_proxy()


func _connect_proxy() -> Error:
	var headers := PackedStringArray(["Authorization: Bearer " + str(_options.proxy_bearer)])
	return _start_websocket(_options.signaling_url, _options, headers)


func poll(delta: float) -> void:
	if _reconnect_at > 0 and Time.get_ticks_msec() >= _reconnect_at:
		_reconnect_at = 0
		if _connect_proxy() != OK:
			_on_websocket_closed(-1)
	_poll_websocket(delta)


func stop() -> void:
	_reconnect_at = 0
	_retry_ms = 200
	_routes.clear()
	_generation = 0
	_options.clear()
	_stop_websocket()


func _on_websocket_closed(_close_code: int) -> bool:
	_routes.clear()
	_generation = 0
	if not _options.is_empty():
		_reconnect_at = Time.get_ticks_msec() + _retry_ms
		_retry_ms = mini(2 * _retry_ms, 2000)
		return true
	return false


static func _wire_int(value: Variant, fallback: int = 0) -> int:
	if value is int:
		return int(value)
	if value is float and is_finite(value) and value == floor(value):
		return int(value)
	if value is String and value.is_valid_int():
		return int(value)
	return fallback


func _on_websocket_message(message: Dictionary) -> Error:
	var generation := _wire_int(message.get("generation", 0), 0)
	if message.get("type") == "rtc_state":
		_routes.clear()
		_generation = generation if message.get("ready") == true else 0
		if _generation > 0:
			_retry_ms = 200
			var ice: Variant = message.get("ice_servers", [])
			if not ice is Array: return ERR_INVALID_DATA
			session_ready.emit(1, ice)
		return OK
	if message.get("type") != "rtc_event" or generation == 0 or generation != _generation:
		return OK
	var peer := _wire_int(message.get("peer_id", 0), 0)
	var negotiation := str(message.get("negotiation", ""))
	if peer < 2 or negotiation.is_empty(): return ERR_INVALID_DATA
	if message.get("event") == "rtc_peer_available":
		_routes[peer] = negotiation
		peer_available.emit(peer, false)
	elif _routes.get(peer) == negotiation:
		match message.get("event"):
			"rtc_peer_removed":
				_routes.erase(peer)
				peer_removed.emit(peer)
			"rtc_description":
				description_received.emit(peer, str(message.get("description_type", "")), str(message.get("sdp", "")))
			"rtc_candidate":
				candidate_received.emit(peer, str(message.get("media", "")), _wire_int(message.get("index", 0), 0), str(message.get("candidate", "")))
	return OK


func send_description(peer_id: int, description_type: String, sdp: String) -> Error:
	return _signal(peer_id, "rtc_description", {"description_type": description_type, "sdp": sdp})


func send_candidate(peer_id: int, media: String, index: int, candidate: String) -> Error:
	return _signal(peer_id, "rtc_candidate", {"media": media, "index": index, "candidate": candidate})


func _signal(peer_id: int, kind: String, fields: Dictionary) -> Error:
	if not _routes.has(peer_id) or _generation == 0:
		return ERR_UNAVAILABLE
	fields.merge({"type": "rtc_send", "event": kind, "generation": _generation, "negotiation": _routes[peer_id]})
	return _send_websocket_json(fields)
