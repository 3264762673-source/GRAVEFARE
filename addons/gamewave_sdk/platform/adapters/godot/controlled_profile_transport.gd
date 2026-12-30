extends Node

## Internal Player 2 byte adapter for the existing published-profile client.
## Only the host performs HTTP. This adapter has no HTTPRequest or token path.
const DataTransport := preload("res://addons/gamewave_sdk/platform/transport/http/controlled_http_transport.gd")
const HostBinding := preload("res://addons/gamewave_sdk/platform/contracts/common/controlled_host_binding.gd")
const CommerceHttp := preload("res://addons/gamewave_sdk/platform/contracts/common/controlled_commerce_http.gd")
const Fields := preload("res://addons/gamewave_sdk/platform/contracts/common/wire_fields.gd")
const _RandomBytes := preload("res://addons/gamewave_sdk/platform/contracts/common/random_bytes.gd")
signal closed

const BASE_URL := "gw-player2://host"
const MAX_QUEUED_REQUESTS := 16

class Pending extends RefCounted:
	signal finished
	var id: String
	var deadline_msec: int
	var action: String
	var transfer_id := ""
	var world_operation := ""
	var include_http_credential := false
	var payload: Dictionary = {}
	var cancelled: Callable
	var selection_generation := 0
	var local_departure := false
	var result: Dictionary = {}
	func complete(value: Dictionary) -> void:
		if not result.is_empty(): return
		result = value.duplicate(true)
		finished.emit()

var _data_transport: Node
var _commerce_http: RefCounted
var _host: Object
var _snapshot: Dictionary = {}
var _url := ""
var _session := ""
var _attempt := ""
var _world_epoch := 0
var _data_pending: Dictionary[String, Pending] = {}
var _client_only := false
var _checkpoint_supported := false
var _checkpoint: Pending
var _reported_entry := false
var _pending: Pending
var _queued: Array[Pending] = []
var _pumping := false
var _selection_generation := 0
var _closed := true
var _close_reason := "HOST_UNAVAILABLE"
var _local_departure := false
var _preview: Node

func _init(host: Object, preview: Node = null) -> void:
	_preview = preview
	process_mode = Node.PROCESS_MODE_ALWAYS
	_host = host
	if not is_instance_valid(host): return
	if not host.has_method("get_protocol") or host.get_protocol() != 2:
		_close_reason = "HOST_PROTOCOL_UNSUPPORTED"
		return
	if not host.has_method("get_launch_context"):
		_close_reason = "LAUNCH_CONTEXT_UNAVAILABLE"
		return
	_snapshot = HostBinding.read(host)
	if _snapshot.is_empty():
		_close_reason = "INVALID_LAUNCH_CONTEXT"
		return
	_url = BASE_URL + "/v1/games/%s/multiplayer-profile?release_id=%s" % [_snapshot.game_id.uri_encode(), _snapshot.client_release_id.uri_encode()]
	_closed = false
	_close_reason = ""
	if host.has_signal("message_received"): host.message_received.connect(_on_message)
	if DataTransport.supported(host):
		_data_transport = DataTransport.new()
		_data_transport.configure(host, BASE_URL)
		add_child(_data_transport)
	_client_only = host.get_launch_context().get("runtime_kind") == "client_only" and (_data_transport != null or (host.has_method("player_data") and host.has_signal("player_data_received")))
	if _client_only and host.has_signal("player_data_received"): host.player_data_received.connect(_on_data_reply)
	_checkpoint_supported = host.get_launch_context().get("runtime_kind") == "client_only" and host.has_method("play_checkpoint") and host.has_signal("play_checkpoint_received")
	if _checkpoint_supported: host.play_checkpoint_received.connect(_on_checkpoint_reply)

func is_active() -> bool:
	return not _closed and not _local_departure and _same_binding()

func has_player_data() -> bool:
	return _client_only and is_active()

func begin_play_checkpoint(next_stage_label: String, request_id: String) -> bool:
	if not _checkpoint_supported or not is_active() or _checkpoint != null: return false
	var operation := Pending.new()
	operation.id = request_id
	_checkpoint = operation
	if _host.play_checkpoint(next_stage_label, request_id) == OK and is_active(): return true
	_checkpoint = null
	return false

func play_checkpoint_result(request_id: String) -> Variant:
	if not is_active() or _checkpoint == null or _checkpoint.id != request_id: return false
	return _checkpoint.result.get("allowed")

func end_play_checkpoint(request_id: String) -> void:
	if _checkpoint == null or _checkpoint.id != request_id: return
	var pending := _checkpoint.result.is_empty()
	_checkpoint = null
	if pending and is_active() and _host.has_method("cancel_play_checkpoint"):
		_host.cancel_play_checkpoint(request_id)

func _on_checkpoint_reply(message: Dictionary) -> void:
	if not is_active() or _checkpoint == null or message.get("request_id") != _checkpoint.id: return
	var allowed: Variant = message.get("allowed")
	_checkpoint.complete({"allowed": allowed is bool and allowed})

func binding() -> Dictionary:
	return _snapshot.duplicate(true) if is_active() else {}

func request(method: int, url: String, headers: PackedStringArray, body: PackedByteArray, timeout: float, request_id: String, _max_redirects: int = 0) -> Dictionary:
	if _closed or _local_departure or not is_inside_tree(): return _error("TRANSPORT_CLOSED")
	# Exact canonical spelling rejects added queries, encodings, URL userinfo,
	# other games/releases, and every caller-supplied authentication header.
	var action := ""
	var payload := {}
	var base_headers := PackedStringArray(["Content-Type: application/json"])
	if headers != base_headers:
		if headers.size() != 2 or headers[0] != base_headers[0] or not headers[1].begins_with("Idempotency-Key: ") or headers[1].length() > 256:
			return _error("HOST_OPERATION_NOT_ALLOWED")
	if has_player_data() and url.begins_with(BASE_URL + "/v1/me/") and headers == base_headers and (url.begins_with(BASE_URL + "/v1/me/storage/stores/") or url.begins_with(BASE_URL + "/v1/me/leaderboards/boards/")):
		if _data_transport != null and _data_transport.can_request(method, url, body): return await _data_transport.request(method, url, headers, body, timeout, request_id)
		return await _player_data(method, url.trim_prefix(BASE_URL), body, request_id, timeout)
	var session_url := BASE_URL + "/v1/game-sessions/" + _session.uri_encode()
	var transfer_route := RegEx.create_from_string("^gw-player2://host/v1/world-transfers/([A-Za-z0-9_-]{1,128})(/(grant|cancel))?$").search(url)
	if transfer_route != null and _supports_transfer():
		var transfer_id := transfer_route.get_string(1)
		var operation := transfer_route.get_string(3)
		if method == HTTPClient.METHOD_GET and operation.is_empty() and body.is_empty() and headers == base_headers:
			action = "world_transfer_status"
			payload = {"transfer_id": transfer_id}
		elif method == HTTPClient.METHOD_POST:
			var raw: Variant = JSON.parse_string(body.get_string_from_utf8())
			if operation == "grant" and _valid_grant_payload(raw) and raw.get("capabilities") == ["world_transfer_v1", "world_map_routing_v1"]:
				action = "create_transfer_grant"
				payload = {"transfer_id": transfer_id}
			elif operation == "cancel" and headers == base_headers and raw is Dictionary and raw.size() == 1 and Fields.unsigned(raw.get("expected_revision"), 1):
				action = "cancel_world_transfer"
				payload = {"transfer_id": transfer_id, "expected_revision": int(raw.expected_revision)}
	if method == HTTPClient.METHOD_GET and body.is_empty() and headers == base_headers:
		if url == _url: action = "get_multiplayer_profile"
		elif url == BASE_URL + "/v1/me/profile": action = "get_own_profile"
		elif not _session.is_empty() and url == session_url: action = "get_runtime_status"
		elif not _attempt.is_empty() and url == session_url + "/connection-attempts/" + _attempt.uri_encode(): action = "get_connection_status"
	elif method == HTTPClient.METHOD_POST and url == BASE_URL + "/v1/games/" + str(_snapshot.game_id).uri_encode() + "/player-world-upgrade" and headers == base_headers:
		var raw: Variant = JSON.parse_string(body.get_string_from_utf8())
		if not raw is Dictionary or raw.size() != 1 or raw.get("release_id") != _snapshot.client_release_id: return _error("HOST_OPERATION_NOT_ALLOWED")
		var profile := await _rpc("get_multiplayer_profile", {}, timeout, request_id)
		if not profile.get("ok", false): return profile
		var data: Dictionary = profile.data
		var receipt: Variant = data.get("player_upgrade")
		if receipt == null and data.get("player_upgrade_required", false) == false:
			receipt = {"protocol_version": 1, "state": "READY", "game_id": _snapshot.game_id, "release_id": _snapshot.client_release_id, "world_shard_id": data.get("default_world_shard_id", "")}
		if not receipt is Dictionary: return _error("HOST_OPERATION_NOT_ALLOWED")
		return {"ok": true, "status_code": 200, "body": JSON.stringify({"code": 0, "data": receipt}).to_utf8_buffer()}
	elif method == HTTPClient.METHOD_POST and not _session.is_empty() and url == session_url + "/connection-grants":
		var raw: Variant = JSON.parse_string(body.get_string_from_utf8())
		if not _valid_grant_payload(raw): return _error("HOST_OPERATION_NOT_ALLOWED")
		action = "create_connection"
		payload = {"game_session_id": _session, "world_transfer": _supports_transfer() and "world_transfer_v1" in raw.get("capabilities", [])}
	if action.is_empty(): return _error("HOST_OPERATION_NOT_ALLOWED")
	if action == "get_own_profile" and _data_transport != null:
		return await _data_transport.request(method, url, headers, body, timeout, request_id)
	if action == "get_own_profile" and _client_only:
		# Legacy solo Hosts reject this RPC lane. Keep supported data usable.
		return _error("HOST_OPERATION_NOT_ALLOWED")
	var result := await _rpc(action, payload, timeout, request_id)
	if not result.get("ok", false) and result.get("status_code") == 409 and result.get("error") == "RUNTIME_NOT_READY":
		# A completed, authenticated pre-issuance refusal is an API response,
		# not an uncertain transport failure. Never forward host diagnostics.
		return {"ok": true, "status_code": 409, "body": JSON.stringify({"code": 24040900, "data": {"reason": "RUNTIME_NOT_READY"}}).to_utf8_buffer()}
	if not result.get("ok", false) and result.get("status_code") == 409 and result.get("error") == "WORLD_TRANSFER_CONFLICT":
		return {"ok": true, "status_code": 409, "body": JSON.stringify({"code": 24040900, "data": {"reason": "WORLD_TRANSFER_CONFLICT"}}).to_utf8_buffer()}
	if not result.get("ok", false): return result
	return {"ok": true, "status_code": 200, "body": JSON.stringify({"code": 0, "data": result.data}).to_utf8_buffer()}

func _player_data(method: int, path: String, body: PackedByteArray, request_id: String, timeout: float) -> Dictionary:
	if not _host.has_method("player_data") or not _host.has_signal("player_data_received"): return _error("HOST_OPERATION_NOT_ALLOWED")
	if request_id.is_empty() or _data_pending.size() >= 16 or not is_finite(timeout) or timeout <= 0 or method not in [HTTPClient.METHOD_GET, HTTPClient.METHOD_POST]:
		return _error("HOST_OPERATION_NOT_ALLOWED")
	for current: Pending in _data_pending.values():
		if current.id == request_id: return _error("HOST_BUSY")
	var payload: Variant = JSON.parse_string(body.get_string_from_utf8()) if not body.is_empty() else {}
	if not payload is Dictionary: return _error("HOST_REQUEST_INVALID")
	var pending := Pending.new()
	pending.id = request_id
	pending.deadline_msec = Time.get_ticks_msec() + int(minf(timeout, 15.0) * 1000)
	var wire_id := _RandomBytes.hex(16)
	if wire_id.length() != 32 or _data_pending.has(wire_id): return _error("HOST_OPERATION_NOT_ALLOWED")
	_data_pending[wire_id] = pending
	if _host.player_data(path, method == HTTPClient.METHOD_POST, payload, wire_id) != OK:
		_data_pending.erase(wire_id)
		return _error("HOST_OPERATION_NOT_ALLOWED")
	if pending.result.is_empty(): await pending.finished
	return pending.result

func _on_data_reply(message: Dictionary) -> void:
	var request_id: String = message.get("request_id", "")
	var pending: Pending = _data_pending.get(request_id)
	if pending == null: return
	_data_pending.erase(request_id)
	if Time.get_ticks_msec() >= pending.deadline_msec:
		pending.complete(_error("HTTP_TIMEOUT"))
		return
	var result: Variant = message.get("result")
	if not has_player_data() or not result is Dictionary or not result.get("body") is Dictionary:
		pending.complete(_error("HOST_RESPONSE_INVALID"))
		return
	pending.complete({"ok": true, "status_code": int(result.get("status", 0)), "body": JSON.stringify(result.body).to_utf8_buffer()})

func _supports_transfer() -> bool:
	return is_instance_valid(_host) and _host.has_method("world_transfer_status") and _host.has_method("create_transfer_grant") and _host.has_method("cancel_world_transfer")

func _valid_grant_payload(raw: Variant) -> bool:
	if not raw is Dictionary or raw.get("client_instance_id") != _snapshot.client_instance_id or raw.get("supported_transports") != ["udp"] or raw.get("supported_protocol_versions") != ["1"]: return false
	for key: Variant in raw:
		if key not in ["client_instance_id", "supported_transports", "supported_protocol_versions", "capabilities", "expected_game_id", "expected_client_release_id", "expected_runtime_epoch"]: return false
	if raw.get("expected_game_id", _snapshot.game_id) != _snapshot.game_id or raw.get("expected_client_release_id", _snapshot.client_release_id) != _snapshot.client_release_id: return false
	if raw.has("expected_runtime_epoch") and (not Fields.unsigned(raw.expected_runtime_epoch, 1) or raw.expected_runtime_epoch != _world_epoch): return false
	if raw.has("capabilities"):
		if not raw.capabilities is Array or raw.capabilities.size() > 2: return false
		var seen: Array[String] = []
		for capability: Variant in raw.capabilities:
			if not capability is String or capability not in ["world_map_routing_v1", "world_transfer_v1"] or capability in seen: return false
			seen.append(capability)
	return true

func open_control(include_http_credential := false, options: Dictionary = {}) -> SdkDataResult:
	if include_http_credential and (not is_instance_valid(_host) or not _host.has_method("create_https_stream")):
		return SdkDataResult.failure("NATIVE_COMMERCE_HTTP_UNAVAILABLE", "The current Player has no controlled HTTP byte stream", 503)
	return _result(await _rpc("open_control", {"include_http_credential": include_http_credential}, 15.0, "control-open", false, options))

func _commerce_http_capability() -> RefCounted:
	return _commerce_http if is_active() else null

func world_command(action: String, payload: Dictionary) -> SdkDataResult:
	if action not in ["world_enter", "world_resume", "world_join", "world_refresh", "world_leave"]:
		return SdkDataResult.failure("HOST_OPERATION_NOT_ALLOWED", "Unsupported World operation", 400)
	for key: Variant in payload:
		if not key is String or key not in ["game_id", "release_id", "world_shard_id", "expected_runtime_epoch", "wake_if_dormant"]:
			return SdkDataResult.failure("HOST_OPERATION_NOT_ALLOWED", "Unsupported World field", 400)
	if payload.get("game_id", _snapshot.get("game_id")) != _snapshot.get("game_id") or payload.get("release_id", _snapshot.get("client_release_id")) != _snapshot.get("client_release_id"):
		return SdkDataResult.failure("HOST_BINDING_CHANGED", "World request changed the launch scope", 403)
	var shard: Variant = payload.get("world_shard_id")
	var epoch: Variant = payload.get("expected_runtime_epoch", 0)
	var wake: Variant = payload.get("wake_if_dormant", false)
	if not shard is String or RegEx.create_from_string("^[A-Za-z0-9_:-]{1,128}$").search(shard) == null or not (epoch is int or epoch is float) or not is_finite(float(epoch)) or epoch < 0 or epoch > 9007199254740991 or float(epoch) != floor(float(epoch)) or not wake is bool:
		return SdkDataResult.failure("HOST_REQUEST_INVALID", "Invalid World selection", 400)
	if action == "world_leave" and (_local_departure or _pending != null or not _queued.is_empty()):
		if not _local_departure:
			_local_departure = true
			if _data_transport != null: _data_transport.close()
			_finish_local_departure.call_deferred(shard, int(epoch), wake, Time.get_ticks_msec() + 15000)
			_cancel_queued()
		return _result({"ok": false, "error": "WORLD_LEAVE_UNCONFIRMED"})
	if action == "world_leave" and _pending == null and _data_transport != null: _data_transport.close()
	return _result(await _rpc("world_command", {"operation": action, "world_shard_id": shard, "expected_runtime_epoch": int(epoch), "wake_if_dormant": wake}, 15.0, "world-command"))

# A user exit owns one bounded handoff after the existing request. No other
# request may enter this launch while that local departure is being retired.
func _finish_local_departure(world: String, epoch: int, wake: bool, deadline: int) -> void:
	while not _closed and _same_binding() and _pending != null and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	if _closed: return
	if not _same_binding() or Time.get_ticks_msec() >= deadline or (not _session.is_empty() and _session != "world:" + world):
		_close("LOCAL_DEPARTURE")
		return
	await _rpc("world_command", {"operation": "world_leave", "world_shard_id": world, "expected_runtime_epoch": epoch, "wake_if_dormant": wake}, 15.0, "local-world-leave", true, {"deadline_msec": deadline})
	_close("LOCAL_DEPARTURE")

func _rpc(action: String, payload: Dictionary, timeout: float, request_id: String, local_departure := false, options: Dictionary = {}) -> Dictionary:
	if _closed or not is_inside_tree(): return _error("TRANSPORT_CLOSED")
	if _local_departure and not local_departure: return _error("TRANSPORT_CLOSED")
	if _pending != null and _pending.action == "world_command" and _pending.world_operation == "world_leave":
		return _error("TRANSPORT_CLOSED")
	if not is_finite(timeout) or timeout <= 0 or request_id.is_empty(): return _error("HOST_REQUEST_INVALID")
	if not _same_binding():
		_close("HOST_BINDING_CHANGED")
		return _error("HOST_BINDING_CHANGED")
	if _queued.size() >= MAX_QUEUED_REQUESTS: return _error("HOST_BUSY")
	var operation := Pending.new()
	operation.id = request_id
	operation.action = action
	operation.include_http_credential = payload.get("include_http_credential", false) == true
	operation.world_operation = str(payload.get("operation", "")) if action == "world_command" else ""
	operation.transfer_id = payload.get("transfer_id", "")
	operation.payload = payload.duplicate(true)
	operation.cancelled = options.get("cancelled", Callable())
	operation.selection_generation = _selection_generation
	operation.local_departure = local_departure
	operation.deadline_msec = Time.get_ticks_msec() + int(minf(timeout, 15.0) * 1000.0)
	var deadline := int(options.get("deadline_msec", 0))
	if deadline > 0: operation.deadline_msec = mini(operation.deadline_msec, deadline)
	_queued.append(operation)
	_drain_queue()
	if operation.result.is_empty(): await operation.finished
	return operation.result.duplicate(true)

func _queued_error(operation: Pending) -> String:
	if _closed or (_local_departure and not operation.local_departure): return "TRANSPORT_CLOSED"
	if not _same_binding(): return "HOST_BINDING_CHANGED"
	if Time.get_ticks_msec() >= operation.deadline_msec: return "REQUEST_CANCELLED"
	if operation.cancelled.is_valid() and operation.cancelled.call(): return "REQUEST_CANCELLED"
	if _closed or not _same_binding(): return "HOST_BINDING_CHANGED"
	if _local_departure and not operation.local_departure: return "TRANSPORT_CLOSED"
	if operation.action not in ["open_control", "get_multiplayer_profile", "get_own_profile"] and operation.selection_generation != _selection_generation:
		return "HOST_BINDING_CHANGED"
	return ""

func _drain_queue() -> void:
	if _pumping: return
	_pumping = true
	for dispatch: int in MAX_QUEUED_REQUESTS:
		if _closed or _pending != null or _queued.is_empty(): break
		var operation: Pending = _queued.pop_front()
		var error := _queued_error(operation)
		if not error.is_empty():
			operation.complete(_error(error))
			continue
		_dispatch(operation)
	_pumping = false

func _dispatch(operation: Pending) -> void:
	var action := operation.action
	var payload := operation.payload
	_pending = operation
	var started: int = ERR_UNAVAILABLE
	if action == "get_multiplayer_profile" and _host.has_method(action): started = _host.get_multiplayer_profile()
	elif action in ["get_own_profile", "get_runtime_status", "get_connection_status"] and _host.has_method(action): started = _host.call(action)
	elif action == "create_connection" and _host.has_method(action): started = _host.create_connection(payload.game_session_id, payload.world_transfer) if _supports_transfer() else _host.create_connection(payload.game_session_id)
	elif action in ["world_transfer_status", "create_transfer_grant"] and _supports_transfer(): started = _host.call(action, payload.transfer_id)
	elif action == "cancel_world_transfer" and _supports_transfer(): started = _host.cancel_world_transfer(payload.transfer_id, payload.expected_revision)
	elif action == "open_control" and _host.has_method("open_control"):
		started = _host.open_control(true) if operation.include_http_credential else _host.open_control()
	elif action == "world_command" and _host.has_method("world_command"):
		started = _host.world_command(payload.operation, payload.world_shard_id, payload.expected_runtime_epoch, payload.wake_if_dormant)
	if started != OK:
		# Completion can synchronously resume a waiter that calls close().
		if _close_reason.is_empty(): _close_reason = "HOST_CHANNEL_UNAVAILABLE"
		operation.complete(_error("HOST_CHANNEL_UNAVAILABLE"))
		_close("HOST_CHANNEL_UNAVAILABLE")

func _cancel_queued() -> void:
	var queued := _queued
	_queued = []
	var was_pumping := _pumping
	_pumping = true
	for operation: Pending in queued: operation.complete(_error("REQUEST_CANCELLED"))
	_pumping = was_pumping

func _expire_queued() -> void:
	var was_pumping := _pumping
	_pumping = true
	for operation: Pending in _queued.duplicate():
		if not _queued.has(operation): continue
		var error := _queued_error(operation)
		if error.is_empty(): continue
		_queued.erase(operation)
		operation.complete(_error(error))
	_pumping = was_pumping

static func _result(value: Dictionary) -> SdkDataResult:
	if value.get("error") == "WORLD_LEAVE_UNCONFIRMED":
		return SdkDataResult.failure("WORLD_LEAVE_UNCONFIRMED", "The host left locally without confirming server departure", 409,
			{"local_left": true, "departure_confirmed": false, "outcome": "NOT_SENT"})
	if value.get("ok", false): return SdkDataResult.success(value.data)
	var message := "Controlled host request failed"
	if value.get("error") == "TRANSPORT_CLOSED": message += ": " + value.reason
	return SdkDataResult.failure(str(value.get("error", "HOST_UNAVAILABLE")), message, 503 if value.get("error") == "CONTROL_RECOVERING" else 409)

func _process(_delta: float) -> void:
	if not _closed and not _same_binding(): _close("HOST_BINDING_CHANGED")
	for wire_id: String in _data_pending.keys():
		var data_request: Pending = _data_pending.get(wire_id)
		if data_request != null and Time.get_ticks_msec() >= data_request.deadline_msec:
			_data_pending.erase(wire_id)
			data_request.complete(_error("HTTP_TIMEOUT"))
	if _client_only and not _reported_entry and (_preview == null or not _preview.blocks_observation()) and is_active():
		var scene := get_tree().current_scene
		if scene != null and scene.is_node_ready() and _host.has_method("report_gameplay_entered"):
			_reported_entry = true
			_host.report_gameplay_entered()
	_expire_queued()
	var operation := _pending
	if operation != null and operation.result.is_empty():
		var cancelled: bool = Time.get_ticks_msec() >= operation.deadline_msec or (operation.cancelled.is_valid() and operation.cancelled.call())
		if cancelled and _pending == operation: _cancel_pending()
	_drain_queue()

func _same_binding() -> bool:
	return HostBinding.matches(_host, _snapshot)

func _on_message(message: Dictionary) -> void:
	if _closed: return
	if _pending == null:
		_close("UNEXPECTED_RESPONSE")
		return
	if not _same_binding():
		_close("HOST_BINDING_CHANGED")
		return
	if message.get("protocol") != 2 or message.get("type") != "response" or not message.get("ok") is bool:
		_close("INVALID_RESPONSE")
		return
	var operation := _pending
	if operation.result.is_empty() and operation.cancelled.is_valid() and operation.cancelled.call():
		if _pending == operation: _cancel_pending()
	if _closed or _pending != operation: return
	var expired := Time.get_ticks_msec() >= _pending.deadline_msec
	if expired and _pending.action != "world_transfer_status":
		_close("REQUEST_TIMEOUT")
		return
	if message.ok != true:
		if message.size() == 4 and message.get("error") == "transfer_conflict" and (_pending.action in ["world_transfer_status", "create_transfer_grant", "cancel_world_transfer"] or (_pending.action == "create_connection" and _supports_transfer())):
			_complete_reply({"ok": false, "status_code": 409, "error": "WORLD_TRANSFER_CONFLICT"}, expired)
			return
		if message.size() == 4 and message.get("error") == "unavailable" and _pending.action == "world_transfer_status":
			_complete_reply({"ok": false, "status_code": 503, "error": "HOST_UNAVAILABLE"}, expired)
			return
		if message.size() == 4 and message.get("error") == "runtime_not_ready" and _pending.action in ["create_connection", "get_runtime_status"] and _attempt.is_empty() and _session.begins_with("world:"):
			_complete_reply({"ok": false, "status_code": 409, "error": "RUNTIME_NOT_READY"}, false)
			return
		if message.size() == 4 and message.get("error") == "world_leave_unconfirmed" and _pending.action == "world_command" and _pending.world_operation == "world_leave":
			_complete_reply({"ok": false, "status_code": 409, "error": "WORLD_LEAVE_UNCONFIRMED"}, false)
			return
		if message.size() == 4 and message.get("error") == "control_recovering" and _pending.action in ["open_control", "world_command"]:
			_complete_reply({"ok": false, "status_code": 503, "error": "CONTROL_RECOVERING"}, false)
			return
		_close("HOST_REFUSED")
		return
	var data: Variant = message.get("data")
	if not data is Dictionary or message.has("error"):
		_close("INVALID_RESPONSE_DATA")
		return
	var valid := false
	match _pending.action:
		"get_multiplayer_profile": valid = data.get("game_id") == _snapshot.game_id and data.get("release_id") == _snapshot.client_release_id
		"open_control":
			valid = data.get("realtime_session_id") is String and RegEx.create_from_string("^[A-Za-z0-9_:-]{1,128}$").search(data.realtime_session_id) != null
			if valid and _pending.include_http_credential and data.size() == 2 and data.has("commerce_http"):
				var capability := CommerceHttp.decode(data.commerce_http, _snapshot, data.realtime_session_id)
				valid = capability != null and (_commerce_http == null or _commerce_http.session_id == capability.session_id)
				if valid: _commerce_http = capability
			else:
				valid = valid and data.size() == 1
				if _pending.include_http_credential: _commerce_http = null
		"get_own_profile": valid = UserProfile.from_wire(data) != null
		"get_runtime_status": valid = data.get("id") == _session and data.get("state") is String
		"create_connection", "get_connection_status": valid = data.get("game_session_id") == _session and data.get("connection_attempt_id") is String
		"world_transfer_status", "cancel_world_transfer":
			var transfer := WorldTransferSnapshot.from_wire(data)
			valid = transfer != null and transfer.transfer_id == _pending.transfer_id
		"create_transfer_grant": valid = data.get("transfer_id") == _pending.transfer_id and data.get("transfer_role") in ["source", "target"] and data.get("game_session_id") == _session and data.get("connection_attempt_id") is String
		"world_command":
			var world := WorldSnapshot.from_wire(data.get("world_snapshot"))
			valid = data.size() == 1 and world != null and world.game_id == _snapshot.game_id and world.accepts_client(_snapshot.client_release_id)
	if not valid:
		_close("INVALID_RESPONSE_DATA")
		return
	if _pending.action == "world_command":
		if _pending.world_operation != "world_refresh" or _session != "world:" + str(data.world_snapshot.get("world_shard_id", "")) or _world_epoch != int(data.world_snapshot.get("runtime_epoch", 0)):
			_selection_generation += 1
		_session = "world:" + str(data.world_snapshot.get("world_shard_id", ""))
		_world_epoch = int(data.world_snapshot.get("runtime_epoch", 0))
	if _pending.action in ["create_connection", "create_transfer_grant"]:
		if _attempt != data.connection_attempt_id: _selection_generation += 1
		_attempt = data.connection_attempt_id
	if _pending.action == "open_control": data = {"realtime_session_id": data.realtime_session_id}
	_complete_reply({"ok": true, "data": data}, expired)

func _complete_reply(result: Dictionary, expired: bool) -> void:
	var operation := _pending
	_pending = null
	var was_pumping := _pumping
	_pumping = true
	operation.complete(_error("REQUEST_CANCELLED") if expired else result)
	_pumping = was_pumping
	_drain_queue()

func cancel_request(request_id: String) -> void:
	var active := _pending
	var was_pumping := _pumping
	_pumping = true
	if _data_transport != null: _data_transport.cancel_request(request_id)
	for wire_id: String in _data_pending.keys():
		var pending: Pending = _data_pending.get(wire_id)
		if pending != null and pending.id == request_id:
			_data_pending.erase(wire_id)
			pending.complete(_error("REQUEST_CANCELLED"))
			break
	for operation: Pending in _queued.duplicate():
		if operation.id != request_id or not _queued.has(operation): continue
		_queued.erase(operation)
		operation.complete(_error("REQUEST_CANCELLED"))
	if active != null and _pending == active and active.id == request_id: _cancel_pending()
	_pumping = was_pumping
	_drain_queue()

func _cancel_pending() -> void:
	if _pending.action != "world_transfer_status":
		_close("REQUEST_TIMEOUT" if Time.get_ticks_msec() >= _pending.deadline_msec else "REQUEST_CANCELLED")
		return
	if not _same_binding():
		_close("HOST_BINDING_CHANGED")
		return
	# The host protocol has no response ID. Complete the caller's read and keep
	# its serial slot until the host replies. Pending.complete ignores that reply.
	_pending.complete(_error("REQUEST_CANCELLED"))

func close() -> void:
	_close("EXPLICIT_CLOSE")

func _close(reason: String) -> void:
	if _close_reason.is_empty(): _close_reason = reason
	var was_closed := _closed
	_closed = true
	if _data_transport != null: _data_transport.close()
	_commerce_http = null
	_cancel_queued()
	if _client_only and is_instance_valid(_host) and _host.has_signal("player_data_received") and _host.player_data_received.is_connected(_on_data_reply):
		_host.player_data_received.disconnect(_on_data_reply)
	if _checkpoint_supported and is_instance_valid(_host) and _host.play_checkpoint_received.is_connected(_on_checkpoint_reply):
		_host.play_checkpoint_received.disconnect(_on_checkpoint_reply)
	_checkpoint = null
	var data_requests := _data_pending.values()
	_data_pending.clear()
	for pending: Pending in data_requests: pending.complete(_error("REQUEST_CANCELLED"))
	if is_instance_valid(_host) and _host.has_signal("message_received") and _host.message_received.is_connected(_on_message):
		_host.message_received.disconnect(_on_message)
	var operation := _pending
	_pending = null
	if operation != null: operation.complete(_error("REQUEST_CANCELLED"))
	if not was_closed: closed.emit()

func _error(code: String) -> Dictionary:
	var result := {"ok": false, "status_code": 0, "error": code}
	if code == "TRANSPORT_CLOSED":
		if _closed: result.reason = _close_reason
		elif not is_inside_tree(): result.reason = "OUTSIDE_TREE"
		elif _local_departure: result.reason = "LOCAL_DEPARTURE"
		else: result.reason = "WORLD_LEAVE_PENDING"
	return result

func _exit_tree() -> void: _close("TREE_EXIT")
