extends RefCounted

const ConnectionCodec := preload("res://addons/gamewave_sdk/platform/protocol/codec/connection_codec.gd")
var _http: PlatformClient

func _init(http: PlatformClient) -> void:
	_http = http

func exchange_identity(token: String, client_instance_id: String, options: Dictionary) -> SdkDataResult:
	# Account-token exchange retains the legacy wire contract. Trusted hosts own
	# game-bound identity negotiation and deliver scoped credentials separately.
	var grant_type := "test_account_token" if str(options.get("grant_type", "")) == "test_account_token" or token.begins_with("mps_test.") else "heimdall_access_token"
	var payload := {"grant_type": grant_type, "client": {"client_instance_id": client_instance_id}}
	if options.get("local_development", false) == true and not str(options.get("game_id", "")).strip_edges().is_empty():
		payload["game_id"] = str(options.game_id).strip_edges()
		payload["release_id"] = str(options.get("release_id", "local")).strip_edges()
		payload["local_development"] = true
	var scopes: Variant = options.get("requested_scopes", [])
	if scopes is Array and not scopes.is_empty():
		payload["requested_scopes"] = scopes
	if options.get("include_socket_ticket", false) == true:
		payload["include_socket_ticket"] = true
	if options.get("_initial_lobby_profile") is Dictionary:
		payload["initial_lobby_profile"] = options._initial_lobby_profile.duplicate(true)
	if options.get("_initial_world_region_profile") is Dictionary:
		payload["initial_world_region_profile"] = options._initial_world_region_profile.duplicate(true)
		payload["max_network_regions"] = PlatformClient.ALL_NETWORK_REGIONS
		payload["include_network_region_directory"] = true
	var request_options := {"auth_token": token, "use_realtime_auth": false}
	if not OS.has_feature("web"):
		request_options["timeout_seconds"] = maxf(_http.request_timeout_seconds, 12.0)
	var deadline_msec: Variant = options.get("deadline_msec", 0)
	if deadline_msec is int and int(deadline_msec) > 0:
		request_options["deadline_msec"] = int(deadline_msec)
	if options.get("cancelled") is Callable:
		request_options["cancelled"] = options.get("cancelled")
	return await _http.request(HTTPClient.METHOD_POST, "/v1/realtime/sessions", payload, request_options)

func renew_identity(token: String, session_id: String, client_instance_id: String, previous: String, options: Dictionary = {}) -> SdkDataResult:
	var request_options := options.duplicate(true)
	request_options.auth_token = token
	request_options.use_realtime_auth = false
	return await _http.request(HTTPClient.METHOD_POST, "/v1/realtime/sessions/%s/renew" % session_id.uri_encode(), {"previous_access_token": previous, "client": {"client_instance_id": client_instance_id}}, request_options)

func own_profile() -> UserProfileResult:
	var result: SdkDataResult = await _http.request(HTTPClient.METHOD_GET, "/v1/me/profile")
	return UserProfileResult.new(UserProfile.from_wire(result.data), result.status_code, result.error)

func game_session(session_id: String, options: Dictionary = {}) -> SdkDataResult:
	return await _http.request(HTTPClient.METHOD_GET, "/v1/game-sessions/%s" % session_id.uri_encode(), null, options)

func create_grant(session_id: String, client_instance_id: String, key: String, options: Dictionary) -> SdkDataResult:
	var started := Time.get_ticks_msec()
	var payload := {
		"client_instance_id": client_instance_id,
		"supported_transports": _string_array(options.get("supported_transports", ["ws", "wss"])),
		"supported_protocol_versions": _string_array(options.get("supported_protocol_versions", ["1"])),
	}
	var capabilities := _grant_capabilities(options)
	if not capabilities.is_empty(): payload["capabilities"] = capabilities
	for field: String in ["expected_game_id", "expected_client_release_id"]:
		if options.has(field): payload[field] = options[field]
	if session_id.begins_with("world:") and options.has("expected_runtime_epoch"):
		payload["expected_runtime_epoch"] = options.expected_runtime_epoch
		if options.has("_world_udp_resume"): payload["world_udp_resume"] = options._world_udp_resume
	var require_sig: Variant = options.get("require_signaling_capability", false)
	if require_sig is bool and require_sig:
		payload["include_signaling_capability"] = true
	var request_options := {"idempotency_key": key}
	if options.has("timeout_seconds"): request_options["timeout_seconds"] = options.timeout_seconds
	if options.has("cancelled"): request_options["cancelled"] = options.cancelled
	if options.has("_wait_until_connectable_ms"):
		payload["wait_until_connectable_ms"] = options._wait_until_connectable_ms
		# Waiting must not consume the ordinary HTTP response budget. Respect
		# the original transport timeout while retaining the total entry bound.
		request_options["timeout_seconds"] = minf(float(options.timeout_seconds),
			float(options._wait_until_connectable_ms) / 1000.0 + _http.request_timeout_seconds)
		if options.has("cancelled"): request_options["cancelled"] = options.cancelled
	var result := _connection_result(await _http.request(HTTPClient.METHOD_POST, _grant_view_path("/v1/game-sessions/%s/connection-grants" % session_id.uri_encode()), payload, request_options))
	var include_sig: Variant = payload.get("include_signaling_capability", false)
	if include_sig is bool and include_sig and result.ok and result.data is Dictionary and result.data.has("signaling_expires_in_ms"):
		var lifetime: Variant = result.data.signaling_expires_in_ms
		var numeric := lifetime is int or lifetime is float
		if not numeric or not is_finite(float(lifetime)) or float(lifetime) <= Time.get_ticks_msec() - started + 1000:
			# A slow response or suspended browser must retain fresh standalone issuance.
			for field: String in ["signaling_token", "signaling_version", "signaling_expires_in_ms"]:
				result.data.erase(field)
	return result

static func _grant_capabilities(options: Dictionary) -> Array[String]:
	var capabilities: Array[String] = []
	var raw_transfer: Variant = options.get("world_transfer", false)
	var raw_routing: Variant = options.get("map_routing", false)
	var world_transfer: bool = raw_transfer is bool and raw_transfer
	var map_routing: bool = raw_routing is bool and raw_routing
	if world_transfer: capabilities.append("world_transfer_v1")
	if world_transfer or map_routing or not str(options.get("shard_policy", "")).is_empty(): capabilities.append("world_map_routing_v1")
	return capabilities

func world_transfer_status(transfer_id: String, options: Dictionary = {}) -> SdkDataResult:
	return await _http.request(HTTPClient.METHOD_GET, "/v1/world-transfers/%s" % transfer_id.uri_encode(), null, options)

func cancel_world_transfer(transfer_id: String, revision: int, options: Dictionary = {}) -> SdkDataResult:
	return await _http.request(HTTPClient.METHOD_POST, "/v1/world-transfers/%s/cancel" % transfer_id.uri_encode(), {"expected_revision": revision}, options)

static func _transfer_grant_options(options: Dictionary) -> Dictionary:
	return {"supported_transports": _string_array(options.get("supported_transports", ["ws", "wss"])),
		"supported_protocol_versions": _string_array(options.get("supported_protocol_versions", ["1"])),
		"capabilities": ["world_transfer_v1", "world_map_routing_v1"]}

func create_transfer_grant(transfer_id: String, client_instance_id: String, key: String, options: Dictionary) -> SdkDataResult:
	var payload := _transfer_grant_options(options)
	payload["client_instance_id"] = client_instance_id
	return _connection_result(await _http.request(HTTPClient.METHOD_POST, _grant_view_path("/v1/world-transfers/%s/grant" % transfer_id.uri_encode()), payload, {"idempotency_key": key, "timeout_seconds": options.get("timeout_seconds", 5.0)}))

func create_signaling_capability(session_id: String, attempt_id: String, grant_id: String) -> SdkDataResult:
	return await _http.request(HTTPClient.METHOD_POST,
		"/v1/game-sessions/%s/signaling-capabilities" % session_id.uri_encode(),
		{"connection_attempt_id": attempt_id, "connection_grant_id": grant_id})

func connection_attempt(session_id: String, attempt_id: String) -> SdkDataResult:
	return _connection_result(await _http.request(HTTPClient.METHOD_GET, _grant_view_path(_attempt_path(session_id, attempt_id))))

func refresh_ticket(session_id: String, attempt_id: String, key: String) -> SdkDataResult:
	return _connection_result(await _http.request(HTTPClient.METHOD_POST, _grant_view_path(_attempt_path(session_id, attempt_id) + "/join-ticket"), {}, {"idempotency_key": key}))

func _attempt_path(session_id: String, attempt_id: String) -> String:
	return "/v1/game-sessions/%s/connection-attempts/%s" % [session_id.uri_encode(), attempt_id.uri_encode()]

func _grant_view_path(path: String) -> String:
	# The controlled bridge owns exact routes and its own grants.
	return path if _http.base_url.begins_with("gw-player2://") else path + "?grant_view_version=1"

func _connection_result(result: SdkDataResult) -> SdkDataResult:
	if not result.ok:
		return result
	var updated := result.copy()
	updated.data = ConnectionCodec.normalize(result.data)
	return updated

static func _string_array(value: Variant) -> Array:
	var output: Array = []
	if value is Array:
		for item in value:
			if str(item) != "":
				output.append(str(item))
	return output

func match_result(session_id: String) -> SdkMatchResult:
	var response: SdkDataResult = await game_session(session_id)
	if not response.ok: return SdkMatchResult.new(null, response.status_code, response.error)
	return preload("res://addons/gamewave_sdk/platform/protocol/codec/match_codec.gd").terminal(response.data, session_id)

func account_info() -> SdkDataResult:
	return await _http.request(HTTPClient.METHOD_GET, "/v1/me/account-info", null, {"max_redirects": 0})
