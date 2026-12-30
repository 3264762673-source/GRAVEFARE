extends RefCounted

const OperationId := preload("../../contracts/storage/operation_id.gd")
const RetryAfter := preload("../../contracts/common/retry_after.gd")
const StorageJSON := preload("../../contracts/storage/storage_json.gd")
const CapabilityLaunch := preload("../../contracts/common/capability_launch.gd")
const CapabilityHttpTransport := preload("../../transport/http/capability_http_transport.gd")
const ControlledHttp := preload("../../transport/http/controlled_http_transport.gd")
const LegacyControlledProfile := preload("../../adapters/godot/controlled_profile_transport.gd")
const CAPABILITY := "player_storage:self"
const MULTIPLAYER_CAPABILITY := "lobby"
const _CACHE_KEY := &"gamewave_player_data_entries"
const _CONTROLLED_HTTP_KEY := &"gamewave_player_data_controlled_http"
const _HEADER_REPRESENTATION := "X-GameWave-Storage-Representation"
const _HEADER_KNOWN_REVISION := "X-GameWave-Storage-Known-Revision"
const _HEADER_ACCEPT_ENCODING := "X-GameWave-Storage-Accept-Encoding"
const _METADATA_REPRESENTATION := "record-metadata.v1"
const _GZIP_MIN_BYTES := 4096
const _SOFT_SIZE_WARN_WINDOW_MS := 60000
const _MAX_QUEUED_UPDATES := 8
const _UPDATE_QUEUE_TIMEOUT_MS := 30000
const _MAX_RATE_LIMIT_RETRIES := 2
const _RETRY_BUDGET_MS := 30000

var _platform: WeakRef
var _auth: WeakRef
var _generation := -1
const Protocol := preload("../../protocol/clients/player_data_client.gd")
var _protocol: Protocol
var _name := ""
var _valid_name: bool
var _board: bool
var _busy := false
var _update_queue: Array[int] = []
var _next_ticket := 0
var _cas_dispatched := false
var _pending: Dictionary = {}
var _pending_force_plain_attempt := ""
var _cached_record: Dictionary = {}
var _cache_epoch := 0
var _high_water_revision := ""
var _size_warned_at := -1
var _accepts_gzip := false
var _web_cors_mode := OS.has_feature("web")

static func for_runtime(runtime: Node, name: String, board: bool) -> RefCounted:
	if not is_instance_valid(runtime) or not runtime.is_inside_tree() or runtime.get_node_or_null("/root/Platform") != runtime or runtime.auth == null:
		return new(null, name, board)
	var cache: Dictionary = runtime.get_meta(_CACHE_KEY) if runtime.has_meta(_CACHE_KEY) and runtime.get_meta(_CACHE_KEY) is Dictionary else {}
	var cached_auth: Object = cache.get("auth").get_ref() if cache.get("auth") is WeakRef else null
	var cached_gen: Variant = cache.get("generation", -2)
	if cached_auth != runtime.auth or not (cached_gen is int) or int(cached_gen) != runtime.auth.generation:
		cache = {
			"auth": weakref(runtime.auth),
			"generation": runtime.auth.generation,
			"stores": {},
			"boards": {},
			"accepts_gzip": false,
		}
		runtime.set_meta(_CACHE_KEY, cache)
	var bucket: Dictionary = cache.boards if board else cache.stores
	var existing: Variant = bucket.get(name)
	if existing == null or existing._owner() == null:
		existing = new(runtime, name, board)
		bucket[name] = existing
	return existing

func _init(platform: Node, name: String, board: bool) -> void:
	_platform = weakref(platform) if platform != null else null
	_auth = weakref(platform.auth) if platform != null and platform.auth != null else null
	_generation = platform.auth.generation if _auth != null else -1
	_name = name
	_valid_name = RegEx.create_from_string("^[A-Za-z0-9_.-]{1,64}$").search(name) != null and name not in [".", ".."] and not name.begins_with("world.")
	_board = board
	_protocol = Protocol.new(name, board, _request)

func _owner() -> Node:
	var runtime: Node = _platform.get_ref() if _platform != null else null
	if runtime == null or not runtime.is_inside_tree() or _auth == null or _auth.get_ref() == null:
		return null
	if runtime.auth != _auth.get_ref() or runtime.auth.generation != _generation or runtime._shutdown_started:
		return null
	return runtime

func _is_controlled_multiplayer(runtime: Node) -> bool:
	return runtime.auth.has_controlled_host() and (not is_instance_valid(runtime.application.controlled_host) or not runtime.application.controlled_host.has_player_data())

func _is_legacy_controlled_player_data(runtime: Node) -> bool:
	return runtime.auth.has_controlled_host() and is_instance_valid(runtime.application.controlled_host) and runtime.application.controlled_host.has_player_data()

func _runtime_cache(runtime: Node) -> Dictionary:
	if runtime == null or not runtime.has_meta(_CACHE_KEY):
		return {}
	var cache: Variant = runtime.get_meta(_CACHE_KEY)
	if not cache is Dictionary:
		return {}
	var cached_auth: Object = cache.get("auth").get_ref() if cache.get("auth") is WeakRef else null
	var cached_gen: Variant = cache.get("generation", -2)
	if cached_auth != runtime.auth or not (cached_gen is int) or int(cached_gen) != runtime.auth.generation:
		return {}
	return cache

func _server_accepts_gzip(runtime: Node) -> bool:
	var cache := _runtime_cache(runtime)
	if not cache.is_empty():
		var accepts: Variant = cache.get("accepts_gzip", false)
		return accepts is bool and accepts
	return _accepts_gzip

func _mark_server_accepts_gzip(runtime: Node) -> void:
	var cache := _runtime_cache(runtime)
	if not cache.is_empty():
		cache["accepts_gzip"] = true
		return
	_accepts_gzip = true

func _clear_server_accepts_gzip(runtime: Node) -> void:
	_accepts_gzip = false
	var cache := _runtime_cache(runtime)
	if not cache.is_empty():
		cache["accepts_gzip"] = false

func _can_send_custom_storage_headers(runtime: Node, client: Object) -> bool:
	# Native managed/controlled hosts (Android/iOS/Desktop Player2 proxies) enforce
	# a strict request-header allowlist, parse plaintext JSON request bodies, and do
	# not forward custom storage response headers. Keep them on plain storage.v1 JSON.
	if CapabilityLaunch.view() != null:
		return false
	if runtime != null and runtime.auth != null and runtime.auth.has_controlled_host():
		return false
	if client is PlatformClient:
		var transport: Variant = client.get("_transport")
		if transport != null and is_instance_valid(transport):
			if transport.get_script() == LegacyControlledProfile:
				return false
			if transport is CapabilityHttpTransport or transport is ControlledHttp:
				return false
	return true

func _can_send_metadata_headers(runtime: Node, client: Object) -> bool:
	if not _can_send_custom_storage_headers(runtime, client):
		return false
	# On Web, wait until MPS exposes X-GameWave-Storage-Accept-Encoding so we
	# never trigger CORS preflight failures against an older MPS deployment.
	if _web_cors_mode:
		return _server_accepts_gzip(runtime)
	return true

func _can_send_gzip_body(runtime: Node, client: Object) -> bool:
	return _server_accepts_gzip(runtime) and client is PlatformClient and _can_send_custom_storage_headers(runtime, client)

static func _clone_value(value: Variant) -> Variant:
	return value.duplicate(true) if value is Dictionary or value is Array else value

func _has_valid_cached_value() -> bool:
	if _cached_record.is_empty():
		return false
	if _cached_record.get("found") != true or _cached_record.get("deleted") != false:
		return false
	if not _cached_record.has("value") or _cached_record.get("value") == null:
		return false
	var rev: Variant = _cached_record.get("revision")
	if not rev is String or rev.is_empty() or rev == "0":
		return false
	return RegEx.create_from_string("^[1-9][0-9]{0,18}$").search(rev) != null

func _prepare_storage_options(runtime: Node, client: Object, method: HTTPClient.Method, payload: Variant, encoded_text: String, options: Dictionary, request_meta: Dictionary) -> Dictionary:
	var header_state := {
		"representation_count": 0,
		"representation_value": "",
		"accepts_gzip": false,
	}
	var runtime_ref := weakref(runtime)
	options["on_response_headers"] = func(headers: Variant) -> void:
		header_state.representation_count = 0
		header_state.representation_value = ""
		header_state.accepts_gzip = false
		if not headers is Array and not headers is PackedStringArray:
			return
		for entry: Variant in headers:
			var text := str(entry)
			var colon := text.find(":")
			if colon < 0:
				continue
			var key := text.left(colon).strip_edges().to_lower()
			var val := text.substr(colon + 1).strip_edges()
			if key == _HEADER_REPRESENTATION.to_lower():
				header_state.representation_count += 1
				header_state.representation_value = val
			elif key == _HEADER_ACCEPT_ENCODING.to_lower():
				for token: String in val.split(","):
					if token.strip_edges().to_lower() == "gzip":
						header_state.accepts_gzip = true
						var current_runtime: Node = runtime_ref.get_ref()
						if current_runtime != null:
							_mark_server_accepts_gzip(current_runtime)
						break
	var req_headers := PackedStringArray()
	var existing_headers: Variant = options.get("headers", [])
	if existing_headers is Array or existing_headers is PackedStringArray:
		for existing: Variant in existing_headers:
			req_headers.append(str(existing))
	var force_plain := bool(request_meta.get("force_plain", false))
	request_meta["metadata_requested"] = false
	if not _board and not force_plain and _can_send_metadata_headers(runtime, client):
		var known_rev := str(request_meta.get("metadata_known_revision", ""))
		if method == HTTPClient.METHOD_GET and not known_rev.is_empty():
			req_headers.append("%s: %s" % [_HEADER_REPRESENTATION, _METADATA_REPRESENTATION])
			req_headers.append("%s: %s" % [_HEADER_KNOWN_REVISION, known_rev])
			request_meta["metadata_requested"] = true
		elif method == HTTPClient.METHOD_POST and bool(request_meta.get("request_metadata", false)):
			req_headers.append("%s: %s" % [_HEADER_REPRESENTATION, _METADATA_REPRESENTATION])
			request_meta["metadata_requested"] = true
	var sent_gzip := false
	if payload != null:
		options["encoded_json"] = encoded_text
		if not force_plain and _can_send_gzip_body(runtime, client):
			var raw_bytes := encoded_text.to_utf8_buffer()
			if raw_bytes.size() >= _GZIP_MIN_BYTES:
				var compressed := raw_bytes.compress(FileAccess.COMPRESSION_GZIP)
				if not compressed.is_empty() and compressed.size() < raw_bytes.size():
					options["encoded_body"] = compressed
					req_headers.append("Content-Encoding: gzip")
					sent_gzip = true
	if not req_headers.is_empty():
		options["headers"] = req_headers
	return {
		"header_state": header_state,
		"sent_gzip": sent_gzip,
		"sent_metadata_headers": bool(request_meta.get("metadata_requested", false)),
	}

static func _finalize_request_meta(request_meta: Dictionary, header_state: Dictionary) -> void:
	var count := int(header_state.get("representation_count", 0))
	request_meta["representation_count"] = count
	request_meta["representation_matched"] = count == 1 and str(header_state.get("representation_value", "")) == _METADATA_REPRESENTATION

func _strip_custom_storage_headers(options: Dictionary, prep: Dictionary, request_meta: Dictionary) -> void:
	prep["sent_gzip"] = false
	prep["sent_metadata_headers"] = false
	request_meta["metadata_requested"] = false
	options.erase("encoded_body")
	var current_headers: Variant = options.get("headers", [])
	if current_headers is Array or current_headers is PackedStringArray:
		var filtered := PackedStringArray()
		for entry: Variant in current_headers:
			var lower := str(entry).to_lower()
			if lower.begins_with("content-encoding:") \
					or lower.begins_with(_HEADER_REPRESENTATION.to_lower() + ":") \
					or lower.begins_with(_HEADER_KNOWN_REVISION.to_lower() + ":"):
				continue
			filtered.append(str(entry))
		if filtered.is_empty():
			options.erase("headers")
		else:
			options["headers"] = filtered

func _execute_with_gzip_fallback(runtime: Node, client: Object, method: HTTPClient.Method, path: String, payload: Variant, options: Dictionary, prep: Dictionary, request_meta: Dictionary, deadline: int) -> SdkDataResult:
	var result: SdkDataResult = await client.request(method, path, payload, options)
	if _owner() == null:
		return SdkDataResult.failure("AUTH_CANCELLED", "Player session changed", 409)
	if bool(prep.get("sent_gzip", false)) and not result.ok and result.status_code in [400, 413] and not bool(prep.header_state.get("accepts_gzip", false)):
		_clear_server_accepts_gzip(runtime)
		if payload != null and not _pending.is_empty():
			_pending_force_plain_attempt = str(_pending.get("attempt_id", ""))
		_strip_custom_storage_headers(options, prep, request_meta)
		if client.get("_closed") == true or Time.get_ticks_msec() >= deadline:
			return result
		if payload != null:
			_arm_cas_dispatch(client, options)
		result = await client.request(method, path, payload, options)
		if _owner() == null:
			return SdkDataResult.failure("AUTH_CANCELLED", "Player session changed", 409)
		return result
	# On Web, if an already-negotiated session hits an older rolled-back MPS pod,
	# CORS preflight blocks the request as a status_code==0 network error. Clear
	# the shared capability immediately so GET retries cleanly without new headers
	# and POST pins this exact frozen attempt_id to plaintext until settled.
	if _web_cors_mode and (bool(prep.get("sent_gzip", false)) or bool(prep.get("sent_metadata_headers", false))) \
			and not result.ok and result.status_code == 0:
		_clear_server_accepts_gzip(runtime)
		if payload != null and not _pending.is_empty():
			_pending_force_plain_attempt = str(_pending.get("attempt_id", ""))
		_strip_custom_storage_headers(options, prep, request_meta)
		if method == HTTPClient.METHOD_GET and payload == null and client.get("_closed") != true and Time.get_ticks_msec() < deadline:
			result = await client.request(method, path, payload, options)
			if _owner() == null:
				return SdkDataResult.failure("AUTH_CANCELLED", "Player session changed", 409)
	return result

static func _bound_client_deadline(client: Object, deadline: int) -> int:
	if client == null:
		return deadline
	var timeout: Variant = client.get("request_timeout_seconds")
	if (timeout is float or timeout is int) and is_finite(float(timeout)):
		return mini(deadline, Time.get_ticks_msec() + int(float(timeout) * 1000.0))
	return deadline

func _arm_cas_dispatch(client: Object, options: Dictionary) -> void:
	if client is PlatformClient:
		_cas_dispatched = false
		options["on_dispatch"] = func() -> void: _cas_dispatched = true
	else:
		_cas_dispatched = true

func _request(method: HTTPClient.Method, path: String, payload: Variant = null, retry_deadline := 0, request_meta: Dictionary = {}) -> SdkDataResult:
	var runtime := _owner()
	if runtime == null: return SdkDataResult.failure("AUTH_CANCELLED", "Player session is unavailable", 401)
	if not _valid_name: return SdkDataResult.failure("INVALID_ARGUMENT", "Invalid player store or board name")
	var now := Time.get_ticks_msec()
	var deadline := mini(now + 15000, retry_deadline) if retry_deadline > 0 else now + 15000
	if deadline <= now:
		return SdkDataResult.failure("RECOVERY_DEADLINE_MISSED", "HTTP request budget expired", 504)
	if _is_controlled_multiplayer(runtime):
		return await _request_controlled_multiplayer(runtime, method, path, payload, deadline, request_meta)
	if runtime.has_method("has_local_dev_data_identity") and runtime.has_local_dev_data_identity():
		return await _request_local_dev_data(runtime, method, path, payload, deadline, request_meta)
	var scope := CAPABILITY
	if not _is_legacy_controlled_player_data(runtime):
		if not runtime.auth.has_game_scope(CAPABILITY) and runtime.auth.has_game_scope(MULTIPLAYER_CAPABILITY):
			scope = MULTIPLAYER_CAPABILITY
	var ready: SdkDataResult = await runtime._ensure_game_scope(scope, deadline)
	if not ready.ok: return ready
	if _owner() == null: return SdkDataResult.failure("AUTH_CANCELLED", "Player session changed", 409)
	deadline = _bound_client_deadline(runtime.client, deadline)
	if Time.get_ticks_msec() >= deadline:
		return SdkDataResult.failure("RECOVERY_DEADLINE_MISSED", "HTTP request budget expired", 504)
	var encoded_text := ""
	if payload != null:
		var encoded := StorageJSON.encode(payload, StorageJSON.REQUEST_ENVELOPE_LIMIT_BYTES)
		if not encoded.ok: return encoded
		encoded_text = encoded.data.text
		if runtime.client.get("_closed") == true:
			return SdkDataResult.failure("CLIENT_CLOSED", "HTTP protocol client is closed", 409)
	var options := {"deadline_msec": deadline, "max_redirects": 0, "cancelled": func() -> bool: return _owner() == null}
	var prep := _prepare_storage_options(runtime, runtime.client, method, payload, encoded_text, options, request_meta)
	if payload != null:
		options.retry_realtime_auth = false
		_arm_cas_dispatch(runtime.client, options)
	var sent_token := str(runtime.client.get("realtime_access_token")) if payload != null else ""
	var result: SdkDataResult = await _execute_with_gzip_fallback(runtime, runtime.client, method, path, payload, options, prep, request_meta, deadline)
	if _owner() == null: return SdkDataResult.failure("AUTH_CANCELLED", "Player session changed", 409)
	if payload != null and result.status_code == 401 and result.error != null and result.error.code == "AUTH_INVALID":
		var recovery: Variant = runtime.client.get("realtime_auth_recovery")
		if recovery is Callable and recovery.is_valid():
			_cas_dispatched = false
			if Time.get_ticks_msec() >= deadline:
				_finalize_request_meta(request_meta, prep.header_state)
				return SdkDataResult.failure("RECOVERY_DEADLINE_MISSED", "Authentication recovery exhausted request budget", 504)
			var renewed: SdkDataResult = await recovery.call(sent_token, {
				"deadline_msec": deadline,
				"cancelled": options.cancelled,
				"source": "http_auth",
			})
			if _owner() == null: return SdkDataResult.failure("AUTH_CANCELLED", "Player session changed", 409)
			if not renewed.ok:
				_finalize_request_meta(request_meta, prep.header_state)
				return renewed
			if runtime.client.get("_closed") == true:
				_finalize_request_meta(request_meta, prep.header_state)
				return SdkDataResult.failure("CLIENT_CLOSED", "HTTP protocol client is closed", 409)
			if Time.get_ticks_msec() >= deadline:
				_finalize_request_meta(request_meta, prep.header_state)
				return SdkDataResult.failure("RECOVERY_DEADLINE_MISSED", "Authentication recovery exhausted request budget", 504)
			_arm_cas_dispatch(runtime.client, options)
			result = await _execute_with_gzip_fallback(runtime, runtime.client, method, path, payload, options, prep, request_meta, deadline)
			if _owner() == null: return SdkDataResult.failure("AUTH_CANCELLED", "Player session changed", 409)
	_finalize_request_meta(request_meta, prep.header_state)
	return result

func _request_local_dev_data(runtime: Node, method: HTTPClient.Method, path: String, payload: Variant, deadline: int, request_meta: Dictionary = {}) -> SdkDataResult:
	var encoded_text := ""
	if payload != null:
		var encoded := StorageJSON.encode(payload, StorageJSON.REQUEST_ENVELOPE_LIMIT_BYTES)
		if not encoded.ok: return encoded
		encoded_text = encoded.data.text
	var tok_res: SdkDataResult = await runtime._ensure_local_dev_data_token(deadline, false)
	if not tok_res.ok: return tok_res
	if _owner() == null: return SdkDataResult.failure("AUTH_CANCELLED", "Player session changed", 409)
	deadline = _bound_client_deadline(runtime.client, deadline)
	if Time.get_ticks_msec() >= deadline:
		return SdkDataResult.failure("RECOVERY_DEADLINE_MISSED", "HTTP request budget expired", 504)
	var options := {
		"auth_token": str(tok_res.data.access_token),
		"use_realtime_auth": false,
		"retry_realtime_auth": false,
		"deadline_msec": deadline,
		"max_redirects": 0,
		"cancelled": func() -> bool: return _owner() == null,
	}
	var prep := _prepare_storage_options(runtime, runtime.client, method, payload, encoded_text, options, request_meta)
	if payload != null:
		_arm_cas_dispatch(runtime.client, options)
	var result: SdkDataResult = await _execute_with_gzip_fallback(runtime, runtime.client, method, path, payload, options, prep, request_meta, deadline)
	if _owner() == null: return SdkDataResult.failure("AUTH_CANCELLED", "Player session changed", 409)
	if result.status_code == 401 and result.error != null and result.error.code == "AUTH_INVALID":
		if payload != null: _cas_dispatched = false
		if Time.get_ticks_msec() >= deadline:
			_finalize_request_meta(request_meta, prep.header_state)
			return SdkDataResult.failure("RECOVERY_DEADLINE_MISSED", "HTTP request budget expired", 504)
		var renewed: SdkDataResult = await runtime._ensure_local_dev_data_token(deadline, true)
		if _owner() == null: return SdkDataResult.failure("AUTH_CANCELLED", "Player session changed", 409)
		if not renewed.ok:
			_finalize_request_meta(request_meta, prep.header_state)
			return renewed
		if Time.get_ticks_msec() >= deadline:
			_finalize_request_meta(request_meta, prep.header_state)
			return SdkDataResult.failure("RECOVERY_DEADLINE_MISSED", "HTTP request budget expired", 504)
		options.auth_token = str(renewed.data.access_token)
		if payload != null: _arm_cas_dispatch(runtime.client, options)
		result = await _execute_with_gzip_fallback(runtime, runtime.client, method, path, payload, options, prep, request_meta, deadline)
		if _owner() == null: return SdkDataResult.failure("AUTH_CANCELLED", "Player session changed", 409)
	_finalize_request_meta(request_meta, prep.header_state)
	return result

func _request_controlled_multiplayer(runtime: Node, method: HTTPClient.Method, path: String, payload: Variant, deadline: int, request_meta: Dictionary = {}) -> SdkDataResult:
	var controlled: Node = runtime.auth._controlled_host
	if not is_instance_valid(controlled) or not is_instance_valid(controlled._host) or not controlled._host.has_method("create_https_stream"):
		return SdkDataResult.failure("NATIVE_PLAYER_DATA_HTTP_UNAVAILABLE", "The current Player has no controlled HTTP byte stream", 503)
	var encoded_text := ""
	if payload != null:
		var encoded := StorageJSON.encode(payload, StorageJSON.REQUEST_ENVELOPE_LIMIT_BYTES)
		if not encoded.ok: return encoded
		encoded_text = encoded.data.text
	var ensured := await _ensure_controlled_http_capability(runtime, controlled, deadline, false)
	if not ensured.ok: return ensured
	if _owner() == null: return SdkDataResult.failure("AUTH_CANCELLED", "Player session changed", 409)
	var cap: RefCounted = controlled._commerce_http_capability()
	if cap == null: return SdkDataResult.failure("AUTH_CANCELLED", "Controlled HTTP credential is unavailable", 401)
	if Time.get_ticks_msec() >= deadline:
		return SdkDataResult.failure("RECOVERY_DEADLINE_MISSED", "HTTP request budget expired", 504)
	var client := _controlled_http_client(runtime, controlled._host, cap.base_url)
	var options := {
		"base_url": cap.base_url,
		"auth_token": cap.access_token,
		"use_realtime_auth": false,
		"retry_realtime_auth": false,
		"deadline_msec": deadline,
		"max_redirects": 0,
		"cancelled": func() -> bool: return _owner() == null,
	}
	var prep := _prepare_storage_options(runtime, client, method, payload, encoded_text, options, request_meta)
	if payload != null:
		_arm_cas_dispatch(client, options)
	var result: SdkDataResult = await _execute_with_gzip_fallback(runtime, client, method, path, payload, options, prep, request_meta, deadline)
	if _owner() == null: return SdkDataResult.failure("AUTH_CANCELLED", "Player session changed", 409)
	if result.status_code == 401 and result.error != null and result.error.code == "AUTH_INVALID":
		if payload != null: _cas_dispatched = false
		if Time.get_ticks_msec() >= deadline:
			_finalize_request_meta(request_meta, prep.header_state)
			return SdkDataResult.failure("RECOVERY_DEADLINE_MISSED", "HTTP request budget expired", 504)
		var renewed := await _ensure_controlled_http_capability(runtime, controlled, deadline, true)
		if _owner() == null: return SdkDataResult.failure("AUTH_CANCELLED", "Player session changed", 409)
		if not renewed.ok:
			_finalize_request_meta(request_meta, prep.header_state)
			return renewed
		cap = controlled._commerce_http_capability()
		if cap == null:
			_finalize_request_meta(request_meta, prep.header_state)
			return SdkDataResult.failure("AUTH_CANCELLED", "Controlled HTTP credential is unavailable", 401)
		if Time.get_ticks_msec() >= deadline:
			_finalize_request_meta(request_meta, prep.header_state)
			return SdkDataResult.failure("RECOVERY_DEADLINE_MISSED", "HTTP request budget expired", 504)
		options.auth_token = cap.access_token
		if payload != null: _arm_cas_dispatch(client, options)
		result = await _execute_with_gzip_fallback(runtime, client, method, path, payload, options, prep, request_meta, deadline)
		if _owner() == null: return SdkDataResult.failure("AUTH_CANCELLED", "Player session changed", 409)
	_finalize_request_meta(request_meta, prep.header_state)
	return result

func _ensure_controlled_http_capability(runtime: Node, controlled: Node, deadline: int, force_refresh: bool) -> SdkDataResult:
	var cap: RefCounted = controlled._commerce_http_capability()
	if not force_refresh and _controlled_capability_valid(runtime, cap):
		return SdkDataResult.success()
	if deadline > 0 and Time.get_ticks_msec() >= deadline:
		return SdkDataResult.failure("RECOVERY_DEADLINE_MISSED", "HTTP request budget expired", 504)
	var ctrl_options := {
		"deadline_msec": deadline,
		"cancelled": func() -> bool: return _owner() == null or not is_instance_valid(controlled) or not controlled.is_active(),
	}
	var step: SdkDataResult
	if not runtime.auth.has_controlled_session():
		step = await runtime.auth.establish_controlled_identity(ctrl_options)
		if not step.ok: return step
	if _owner() == null: return SdkDataResult.failure("AUTH_CANCELLED", "Player session changed", 409)
	if deadline > 0 and Time.get_ticks_msec() >= deadline:
		return SdkDataResult.failure("RECOVERY_DEADLINE_MISSED", "HTTP request budget expired", 504)
	step = await controlled.open_control(true, ctrl_options)
	if not step.ok: return step
	if _owner() == null: return SdkDataResult.failure("AUTH_CANCELLED", "Player session changed", 409)
	if not _controlled_capability_valid(runtime, controlled._commerce_http_capability(), 0.0):
		return SdkDataResult.failure("NATIVE_PLAYER_DATA_HTTP_UNAVAILABLE", "Controlled HTTP credential was not issued", 503)
	return SdkDataResult.success()

static func _controlled_capability_valid(runtime: Node, cap: RefCounted, skew_seconds := 5.0) -> bool:
	if cap == null or not runtime.auth.has_controlled_session(): return false
	if cap.session_id != runtime.auth.realtime_session_id or cap.user_id != runtime.auth.principal.get("user_id") or cap.client_instance_id != runtime.auth.client_instance_id:
		return false
	return _iso8601_unix(cap.expires_at) > Time.get_unix_time_from_system() + skew_seconds

static func _iso8601_unix(stamp: String) -> float:
	if not stamp.ends_with("Z"): return 0.0
	var normalized := stamp.trim_suffix("Z").get_slice(".", 0)
	return float(Time.get_unix_time_from_datetime_string(normalized))

static func _controlled_http_client(runtime: Node, host: Object, base_url: String) -> PlatformClient:
	var normalized_base := base_url.trim_suffix("/")
	var holder: Dictionary = runtime.get_meta(_CONTROLLED_HTTP_KEY) if runtime.has_meta(_CONTROLLED_HTTP_KEY) and runtime.get_meta(_CONTROLLED_HTTP_KEY) is Dictionary else {}
	var existing_client: PlatformClient = holder.get("client") if is_instance_valid(holder.get("client")) else null
	var existing_host: Object = holder.get("host").get_ref() if holder.get("host") is WeakRef else null
	if existing_client != null and existing_host == host and str(holder.get("base_url", "")) == normalized_base:
		return existing_client
	if existing_client != null:
		existing_client.close()
		existing_client.queue_free()
	var existing_port: Node = holder.get("port") if is_instance_valid(holder.get("port")) else null
	if existing_port != null:
		existing_port.close()
		existing_port.queue_free()
	var port := ControlledHttp.new()
	port.configure(host, normalized_base, "player_data")
	runtime.add_child(port)
	var client := PlatformClient.new(normalized_base, port)
	runtime.add_child(client)
	runtime.set_meta(_CONTROLLED_HTTP_KEY, {
		"host": weakref(host),
		"base_url": normalized_base,
		"port": port,
		"client": client,
	})
	return client

func sorted(ascending: bool, limit: int, cursor: String) -> SdkDataResult:
	var retry_deadline := Time.get_ticks_msec() + _RETRY_BUDGET_MS
	var raw: SdkDataResult
	for retry: int in range(_MAX_RATE_LIMIT_RETRIES + 1):
		raw = await _protocol.sorted(ascending, limit, cursor, retry_deadline)
		if not _is_retryable_read(raw) or retry == _MAX_RATE_LIMIT_RETRIES:
			return raw
		if not await _wait_retry(_retry_delay_ms(raw, retry), retry_deadline):
			if _owner() == null:
				return SdkDataResult.failure("AUTH_CANCELLED", "Player session changed", 409)
			return raw
	return raw

func _read_with_retries(retry_deadline: int, known_revision: String) -> Dictionary:
	var raw: SdkDataResult
	var request_meta: Dictionary = {}
	for retry: int in range(_MAX_RATE_LIMIT_RETRIES + 1):
		request_meta = {"metadata_known_revision": known_revision} if not known_revision.is_empty() else {}
		raw = await _protocol.read(retry_deadline, request_meta)
		if not _is_retryable_read(raw) or retry == _MAX_RATE_LIMIT_RETRIES:
			break
		if not await _wait_retry(_retry_delay_ms(raw, retry), retry_deadline):
			if _owner() == null:
				_clear_cached_record()
				return {"raw": SdkDataResult.failure("AUTH_CANCELLED", "Player session changed", 409), "meta": request_meta, "cancelled": true}
			break
	return {"raw": raw, "meta": request_meta, "cancelled": false}

func read() -> SdkStorageResult:
	var retry_deadline := Time.get_ticks_msec() + _RETRY_BUDGET_MS
	var read_epoch := _cache_epoch
	var known_revision := ""
	var known_value: Variant = null
	if not _board and _has_valid_cached_value():
		known_revision = str(_cached_record.revision)
		known_value = _clone_value(_cached_record.value)
	var attempt := await _read_with_retries(retry_deadline, known_revision)
	if attempt.cancelled:
		return SdkStorageResult.from_data(attempt.raw)
	var raw: SdkDataResult = attempt.raw
	var request_meta: Dictionary = attempt.meta
	if not _board and raw.ok and raw.data is Dictionary:
		var rep_count := int(request_meta.get("representation_count", 0))
		var rep_matched := bool(request_meta.get("representation_matched", false))
		var omitted: bool = raw.data.get("value_omitted", false) == true
		if rep_count > 0 or omitted:
			if not known_revision.is_empty() and bool(request_meta.get("metadata_requested", false)) \
					and rep_matched and omitted \
					and raw.data.get("found") == true and raw.data.get("deleted") == false \
					and not raw.data.has("value") \
					and raw.data.get("revision") is String and str(raw.data.revision) == known_revision:
				var hydrated := raw.copy()
				hydrated.data = {
					"found": true,
					"deleted": false,
					"revision": known_revision,
					"value": _clone_value(known_value),
				}
				raw = hydrated
			else:
				# Malformed or mismatched metadata reply: invalidate cache and
				# safely fall back once to a full live read without metadata headers.
				_clear_cached_record()
				read_epoch = _cache_epoch
				if Time.get_ticks_msec() < retry_deadline:
					var fallback := await _read_with_retries(retry_deadline, "")
					if fallback.cancelled:
						return SdkStorageResult.from_data(fallback.raw)
					raw = fallback.raw
					var full_meta: Dictionary = fallback.meta
					if raw.ok and raw.data is Dictionary and (int(full_meta.get("representation_count", 0)) > 0 or raw.data.get("value_omitted", false) == true):
						raw = SdkDataResult.failure("STORAGE_RESULT_INVALID", "Storage full read returned omitted metadata", 502)
				else:
					raw = SdkDataResult.failure("STORAGE_RESULT_INVALID", "Storage metadata read response is invalid", 502)
	if _board and raw.ok and not _valid_board_record(raw.data):
		_clear_cached_record()
		return SdkStorageResult.failure_result("INVALID_RESPONSE", "Malformed leaderboard record", 502)
	var typed := SdkStorageResult.from_data(raw)
	if typed.ok:
		_cache_record(raw.data, false, read_epoch)
	return typed

static func _revision_at_least(candidate: String, existing: String) -> bool:
	if existing.is_empty(): return true
	if not candidate.is_valid_int() or not existing.is_valid_int(): return false
	return int(candidate) >= int(existing)

func _cache_record(data: Variant, force := true, expected_epoch := -1) -> void:
	if expected_epoch >= 0 and expected_epoch != _cache_epoch:
		return
	if not data is Dictionary:
		return
	var parsed := SdkStorageRecord.from_wire(data)
	if parsed == null:
		return
	if _board and not _valid_board_record(data):
		return
	var floor_rev := str(_cached_record.get("revision", ""))
	if not _high_water_revision.is_empty() and _revision_at_least(_high_water_revision, floor_rev):
		floor_rev = _high_water_revision
	if force or _revision_at_least(parsed.revision, floor_rev):
		_cached_record = data.duplicate(true)
		if _revision_at_least(parsed.revision, _high_water_revision):
			_high_water_revision = parsed.revision

func _clear_cached_record() -> void:
	_cache_epoch += 1
	_cached_record.clear()

func _is_rate_limited(raw: SdkDataResult) -> bool:
	return raw != null and not raw.ok and raw.error != null and (
		raw.status_code == 429 or raw.error.code in ["RATE_LIMITED", "CONCURRENCY_LIMITED"]
	)

func _is_retryable_read(raw: SdkDataResult) -> bool:
	if _is_rate_limited(raw):
		return true
	return raw != null and not raw.ok and raw.error != null and raw.status_code == 503 and raw.error.code == "UNAVAILABLE"

func _retry_delay_ms(raw: SdkDataResult, attempt: int) -> int:
	var retry_ms := RetryAfter.from_result(raw)
	if retry_ms <= 0 and raw != null and raw.error != null:
		var sec: Variant = raw.error.details.get("retry_after_seconds", 0)
		if sec is int and sec > 0:
			retry_ms = mini(sec, _RETRY_BUDGET_MS) * 1000 if sec < _RETRY_BUDGET_MS / 1000 else _RETRY_BUDGET_MS
		elif sec is float and is_finite(sec) and sec > 0.0:
			retry_ms = _RETRY_BUDGET_MS if sec >= float(_RETRY_BUDGET_MS) / 1000.0 else int(ceil(sec * 1000.0))
	if retry_ms > _RETRY_BUDGET_MS:
		retry_ms = _RETRY_BUDGET_MS
	var base_ms := int(250.0 * pow(2.0, attempt))
	return maxi(retry_ms, base_ms) + randi_range(0, 100)

func _wait_retry(delay_ms: int, deadline: int) -> bool:
	var runtime := _owner()
	if runtime == null:
		return false
	var now := Time.get_ticks_msec()
	if delay_ms >= deadline - now:
		return false
	var tree := runtime.get_tree()
	if tree == null:
		return false
	var wait_until := now + delay_ms
	while Time.get_ticks_msec() < wait_until:
		if _owner() == null:
			return false
		if Time.get_ticks_msec() >= deadline:
			return false
		await tree.process_frame
	return _owner() != null and Time.get_ticks_msec() < deadline

func _ensure_auth_ready(deadline: int) -> SdkDataResult:
	var runtime := _owner()
	if runtime == null:
		return SdkDataResult.failure("AUTH_CANCELLED", "Player session is unavailable", 401)
	if not _valid_name:
		return SdkDataResult.failure("INVALID_ARGUMENT", "Invalid player store or board name")
	if _is_controlled_multiplayer(runtime):
		return SdkDataResult.success()
	if runtime.has_method("has_local_dev_data_identity") and runtime.has_local_dev_data_identity():
		return SdkDataResult.success()
	var scope := CAPABILITY
	if not (runtime.auth.has_controlled_host() and is_instance_valid(runtime.application.controlled_host) and runtime.application.controlled_host.has_player_data()):
		if not runtime.auth.has_game_scope(CAPABILITY) and runtime.auth.has_game_scope(MULTIPLAYER_CAPABILITY):
			scope = MULTIPLAYER_CAPABILITY
	var ready: SdkDataResult = await runtime._ensure_game_scope(scope, deadline)
	if not ready.ok:
		return ready
	if _owner() == null:
		return SdkDataResult.failure("AUTH_CANCELLED", "Player session changed", 409)
	return SdkDataResult.success()

func _valid_board_record(data: Dictionary) -> bool:
	return (not data.get("found", false) or SdkLeaderboardRecord.valid_score(data.get("value"))) and data.get("display_name", "") is String and (not data.has("metadata") or data.get("found", false))

func _board_write_options(options: Dictionary) -> SdkDataResult:
	if options.is_empty(): return SdkDataResult.success({})
	if not _board: return SdkDataResult.failure("INVALID_ARGUMENT", "Store updates do not accept options")
	var normalized := options.duplicate(true)
	for key: Variant in normalized:
		if key != "metadata": return SdkDataResult.failure("INVALID_ARGUMENT", "Only metadata is supported")
	if normalized.has("metadata") and normalized.metadata != null:
		var encoded := StorageJSON.encode(normalized.metadata, 2048)
		if not encoded.ok: return encoded
	return SdkDataResult.success(normalized)

func update(transform: Callable, options: Dictionary = {}) -> SdkStorageResult:
	if not transform.is_valid(): return SdkStorageResult.failure_result("INVALID_TRANSFORM", "Expected a synchronous transform")
	var checked_options := _board_write_options(options)
	if not checked_options.ok: return SdkStorageResult.from_data(checked_options)
	if _busy or not _update_queue.is_empty():
		if _update_queue.size() >= _MAX_QUEUED_UPDATES:
			return SdkStorageResult.failure_result("CONCURRENCY_LIMITED", "Too many updates queued for store", 429)
		var ticket := _next_ticket
		_next_ticket += 1
		_update_queue.append(ticket)
		var wait_deadline := Time.get_ticks_msec() + _UPDATE_QUEUE_TIMEOUT_MS
		while _busy or _update_queue.is_empty() or _update_queue[0] != ticket:
			var runtime := _owner()
			if runtime == null:
				_update_queue.erase(ticket)
				return SdkStorageResult.failure_result("AUTH_CANCELLED", "Player session is unavailable", 409)
			if Time.get_ticks_msec() >= wait_deadline:
				_update_queue.erase(ticket)
				return SdkStorageResult.failure_result("UNAVAILABLE", "Update queue deadline expired", 503)
			var tree := runtime.get_tree()
			if tree == null:
				_update_queue.erase(ticket)
				return SdkStorageResult.failure_result("AUTH_CANCELLED", "Player session is unavailable", 409)
			await tree.process_frame
		_update_queue.erase(ticket)
	_busy = true
	if not _pending.is_empty():
		var previous := await _resolve()
		if not previous.ok and previous.error.code in ["OPERATION_EXPIRED", "AUTH_CANCELLED"]:
			_busy = false
			return previous
		if not previous.ok and not _pending.is_empty():
			_busy = false
			return SdkStorageResult.failure_result("PREVIOUS_WRITE_UNCONFIRMED", "The previous write still needs confirmation", 409, _unknown().error.details)
	var result := await _update(transform, checked_options.data)
	_busy = false
	return result

func _update(transform: Callable, options: Dictionary = {}) -> SdkStorageResult:
	var op := OperationId.create()
	var result: SdkStorageResult
	for index: int in range(1, 4):
		var current: SdkStorageResult
		var used_optimistic := false
		if index == 1 and not _cached_record.is_empty():
			var auth_ready := await _ensure_auth_ready(Time.get_ticks_msec() + 15000)
			if not auth_ready.ok:
				return SdkStorageResult.from_data(auth_ready)
			# Re-check cache after awaiting auth: a concurrent read may have cleared it.
			if not _cached_record.is_empty():
				var candidate := SdkStorageResult.from_data(SdkDataResult.success(_cached_record.duplicate(true)))
				if candidate.ok and candidate.record != null and (not _board or _valid_board_record(candidate.data)):
					current = candidate
					used_optimistic = true
				else:
					_clear_cached_record()
		if current == null:
			current = await read()
			if not current.ok: return current
		var value: Variant
		if _board:
			value = transform.call(SdkLeaderboardRecord.from_wire(current.data))
		else:
			value = transform.call(current.record.copy())
		if _owner() == null: return SdkStorageResult.failure_result("AUTH_CANCELLED", "Player session changed during update", 409)
		if value == null and used_optimistic:
			# Cancelling skips CAS verification, so re-read live state before returning cancelled.
			current = await read()
			if not current.ok: return current
			if _board:
				value = transform.call(SdkLeaderboardRecord.from_wire(current.data))
			else:
				value = transform.call(current.record.copy())
			if _owner() == null: return SdkStorageResult.failure_result("AUTH_CANCELLED", "Player session changed during update", 409)
		if value == null: return SdkStorageResult.from_data(SdkDataResult.success({"record": current.data, "cancelled": true}))
		if _board and (not value is int or not SdkLeaderboardRecord.valid_score(value)):
			return SdkStorageResult.failure_result("INVALID_ARGUMENT", "Score must be a safe integer")
		var encoded := StorageJSON.encode(value)
		if not encoded.ok: return SdkStorageResult.from_data(encoded)
		if not _board:
			_warn_if_large_value(str(encoded.data.text).to_utf8_buffer().size())
		_pending = {"value": value, "expected_revision": current.record.revision, "operation_id": op,
			"attempt_id": OperationId.create(), "attempt_index": index}.duplicate(true)
		if options.has("metadata"):
			_pending["metadata"] = options.metadata.duplicate(true) if options.metadata is Dictionary or options.metadata is Array else options.metadata
		result = await _submit()
		if result.ok or result.error.code != "CONFLICT": return result
	return result

func _warn_if_large_value(actual_bytes: int) -> void:
	if actual_bytes <= StorageJSON.SOFT_WARN_BYTES:
		return
	var now := Time.get_ticks_msec()
	if _size_warned_at >= 0 and now - _size_warned_at < _SOFT_SIZE_WARN_WINDOW_MS:
		return
	_size_warned_at = now
	push_warning(("[storage] Store \"%s\" value is %d bytes (soft limit %d bytes, hard limit %d bytes). "
		+ "Keep hot saves compact or split static data into secondary stores.") % [
		_name, actual_bytes, StorageJSON.SOFT_WARN_BYTES, StorageJSON.VALUE_LIMIT_BYTES,
	])

func _clear_pending() -> void:
	_pending.clear()
	_pending_force_plain_attempt = ""

func _submit(replay := false) -> SdkStorageResult:
	var retry_deadline := Time.get_ticks_msec() + _RETRY_BUDGET_MS
	var raw: SdkDataResult
	var request_meta: Dictionary = {}
	for retry: int in range(_MAX_RATE_LIMIT_RETRIES + 1):
		_cas_dispatched = false
		var force_plain := not _pending_force_plain_attempt.is_empty() and _pending_force_plain_attempt == str(_pending.get("attempt_id", ""))
		request_meta = {"request_metadata": not _board, "force_plain": force_plain}
		raw = await _protocol.submit(_pending, retry_deadline, request_meta)
		if not _cas_dispatched:
			if _is_rate_limited(raw) and retry < _MAX_RATE_LIMIT_RETRIES:
				if await _wait_retry(_retry_delay_ms(raw, retry), retry_deadline):
					continue
				if _owner() == null:
					_clear_cached_record()
					if not replay: _clear_pending()
					return SdkStorageResult.failure_result("AUTH_CANCELLED", "Player session changed", 409)
			if not replay: _clear_pending()
			return SdkStorageResult.from_data(raw)
		if raw.ok:
			return _observe(raw, "committed", request_meta)
		if _is_rate_limited(raw) and retry < _MAX_RATE_LIMIT_RETRIES:
			if await _wait_retry(_retry_delay_ms(raw, retry), retry_deadline):
				continue
			if _owner() == null:
				_clear_cached_record()
				if not replay: _clear_pending()
				return SdkStorageResult.failure_result("AUTH_CANCELLED", "Player session changed", 409)
		break
	if raw.error.code == "CONFLICT":
		_clear_cached_record()
		var evidence: Variant = raw.error.details.get("receipt")
		if evidence is Dictionary:
			return _observe(SdkDataResult.success(evidence), "conflict")
		return _unknown()
	if raw.error.details.get("receipt") is Dictionary:
		_clear_cached_record()
		return _observe(SdkDataResult.success(raw.error.details.receipt), "rejected")
	# A bare refusal of the replay can race with the original write committing.
	# Only a correlated terminal receipt or an explicit OPERATION_EXPIRED (410)
	# can settle that earlier dispatch. On a bare 400/413, recheck the receipt
	# once in case the original in-flight write already reached a terminal state,
	# but never clear _pending on an uncorrelated refusal.
	if replay:
		_clear_cached_record()
		if raw.status_code == 410 and raw.error != null and raw.error.code == "OPERATION_EXPIRED":
			raw.error.details.merge({"operation_id": _pending.operation_id, "attempt_id": _pending.attempt_id, "write_outcome": "expired_unknown"}, true)
			_clear_pending()
			return SdkStorageResult.from_data(raw)
		if raw.status_code in [400, 413] and Time.get_ticks_msec() < retry_deadline:
			var recheck := await _protocol.receipt(_pending.operation_id, _pending.attempt_id, retry_deadline)
			if _owner() == null:
				return SdkStorageResult.failure_result("AUTH_CANCELLED", "Player session changed", 409)
			if recheck.ok:
				var rechecked := SdkStorageReceiptResult.from_data(recheck, _pending.operation_id, _pending.attempt_id)
				if rechecked.ok and rechecked.terminal:
					return _observe(recheck, rechecked.receipt_status)
			elif recheck.status_code == 410 and recheck.error != null and recheck.error.code == "OPERATION_EXPIRED":
				recheck.error.details.merge({"operation_id": _pending.operation_id, "attempt_id": _pending.attempt_id, "write_outcome": "expired_unknown"}, true)
				_clear_pending()
				return SdkStorageResult.from_data(recheck)
		return _unknown()
	if raw.status_code >= 500 or raw.status_code < 100 or raw.status_code == 408 or raw.error.code in ["OUTCOME_UNKNOWN", "RESULT_INVALID", "INVALID_RESPONSE"]:
		_clear_cached_record()
		return _unknown()
	_clear_cached_record()
	_clear_pending()
	return SdkStorageResult.from_data(raw)

func resolve() -> SdkStorageResult:
	if _busy: return SdkStorageResult.failure_result("REQUEST_IN_FLIGHT", "A write is in progress", 409)
	if _pending.is_empty(): return SdkStorageResult.failure_result("NO_PENDING_WRITE", "No unresolved write", 409)
	_busy = true
	var result := await _resolve()
	_busy = false
	return result

func _resolve() -> SdkStorageResult:
	var raw := await _protocol.receipt(_pending.operation_id, _pending.attempt_id)
	var result: SdkStorageResult
	if raw.ok:
		var evidence := SdkStorageReceiptResult.from_data(raw, _pending.operation_id, _pending.attempt_id)
		if evidence.ok and evidence.terminal:
			result = _observe(raw, evidence.receipt_status)
		elif evidence.ok and evidence.receipt_status in ["pending", "unknown"]:
			# The first request may have stopped immediately after admission.
			# MPS serializes execution of this same attempt.
			result = await _submit(true)
		else:
			result = _unknown()
	else:
		if raw.error.code == "OPERATION_EXPIRED":
			raw.error.details.merge({"operation_id": _pending.operation_id, "attempt_id": _pending.attempt_id, "write_outcome": "expired_unknown"}, true)
			_clear_pending()
		result = SdkStorageResult.from_data(raw)
	return result

func _observe(raw: SdkDataResult, expected: String, request_meta: Dictionary = {}) -> SdkStorageResult:
	var observed := raw
	if expected == "committed" and not _board and raw.ok and raw.data is Dictionary:
		var rep_count := int(request_meta.get("representation_count", 0))
		var rep_matched := bool(request_meta.get("representation_matched", false)) and bool(request_meta.get("metadata_requested", false))
		var record_wire: Variant = raw.data.get("record")
		var has_omitted: bool = record_wire is Dictionary and record_wire.get("value_omitted", false) == true
		if rep_count > 0 or has_omitted:
			observed = SdkStorageReceiptResult.hydrate_write_metadata(
				raw,
				str(_pending.operation_id),
				str(_pending.attempt_id),
				int(_pending.attempt_index),
				_pending.value,
				rep_matched
			)
	var evidence := SdkStorageReceiptResult.from_data(observed, _pending.operation_id, _pending.attempt_id)
	if not evidence.ok or evidence.receipt_status != expected:
		_clear_cached_record()
		return _unknown()
	if _board and evidence.record != null and not _valid_board_record(observed.data.record):
		_clear_cached_record()
		return _unknown()
	_clear_pending()
	if expected == "committed":
		if observed.data is Dictionary and observed.data.get("record") is Dictionary:
			_cache_record(observed.data.record, false)
		return SdkStorageResult.from_data(observed, true)
	_clear_cached_record()
	return SdkStorageResult.from_data(SdkDataResult.failure(evidence.error_code, "Player write was rejected", 409, {"receipt": observed.data}))

func _unknown() -> SdkStorageResult:
	return SdkStorageResult.from_data(SdkDataResult.failure("OUTCOME_UNKNOWN", "Confirm this write before starting another", 0, {
		"operation_id": _pending.operation_id, "attempt_id": _pending.attempt_id, "write_outcome": "unknown"}))
