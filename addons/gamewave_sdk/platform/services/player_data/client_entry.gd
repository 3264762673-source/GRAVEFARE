extends RefCounted

const OperationId := preload("../../contracts/storage/operation_id.gd")
const StorageJSON := preload("../../contracts/storage/storage_json.gd")
const ControlledHttp := preload("../../transport/http/controlled_http_transport.gd")
const CAPABILITY := "player_storage:self"
const MULTIPLAYER_CAPABILITY := "lobby"
const _CACHE_KEY := &"gamewave_player_data_entries"
const _CONTROLLED_HTTP_KEY := &"gamewave_player_data_controlled_http"

var _platform: WeakRef
var _auth: WeakRef
var _generation := -1
const Protocol := preload("../../protocol/clients/player_data_client.gd")
var _protocol: Protocol
var _valid_name: bool
var _board: bool
var _busy := false
var _cas_dispatched := false
var _pending: Dictionary = {}

static func for_runtime(runtime: Node, name: String, board: bool) -> RefCounted:
	if not is_instance_valid(runtime) or not runtime.is_inside_tree() or runtime.get_node_or_null("/root/Platform") != runtime or runtime.auth == null:
		return new(null, name, board)
	var cache: Dictionary = runtime.get_meta(_CACHE_KEY) if runtime.has_meta(_CACHE_KEY) and runtime.get_meta(_CACHE_KEY) is Dictionary else {}
	var cached_auth: Object = cache.get("auth").get_ref() if cache.get("auth") is WeakRef else null
	if cached_auth != runtime.auth or int(cache.get("generation", -2)) != runtime.auth.generation:
		cache = {
			"auth": weakref(runtime.auth),
			"generation": runtime.auth.generation,
			"stores": {},
			"boards": {},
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

func _request(method: HTTPClient.Method, path: String, payload: Variant = null) -> SdkDataResult:
	var runtime := _owner()
	if runtime == null: return SdkDataResult.failure("AUTH_CANCELLED", "Player session is unavailable", 401)
	if not _valid_name: return SdkDataResult.failure("INVALID_ARGUMENT", "Invalid player store or board name")
	var deadline := Time.get_ticks_msec() + 15000
	if _is_controlled_multiplayer(runtime):
		return await _request_controlled_multiplayer(runtime, method, path, payload, deadline)
	if runtime.has_method("has_local_dev_data_identity") and runtime.has_local_dev_data_identity():
		return await _request_local_dev_data(runtime, method, path, payload, deadline)
	var scope := CAPABILITY
	if not (runtime.auth.has_controlled_host() and is_instance_valid(runtime.application.controlled_host) and runtime.application.controlled_host.has_player_data()):
		if not runtime.auth.has_game_scope(CAPABILITY) and runtime.auth.has_game_scope(MULTIPLAYER_CAPABILITY):
			scope = MULTIPLAYER_CAPABILITY
	var ready: SdkDataResult = await runtime._ensure_game_scope(scope, deadline)
	if not ready.ok: return ready
	if _owner() == null: return SdkDataResult.failure("AUTH_CANCELLED", "Player session changed", 409)
	var options := {"deadline_msec": deadline, "max_redirects": 0, "cancelled": func() -> bool: return _owner() == null}
	if payload != null:
		var encoded := StorageJSON.encode(payload, 131072)
		if not encoded.ok: return encoded
		options.encoded_json = encoded.data.text
	if payload != null: _cas_dispatched = true
	var result: SdkDataResult = await runtime.client.request(method, path, payload, options)
	if _owner() == null: return SdkDataResult.failure("AUTH_CANCELLED", "Player session changed", 409)
	return result

func _request_local_dev_data(runtime: Node, method: HTTPClient.Method, path: String, payload: Variant, deadline: int) -> SdkDataResult:
	var encoded_text := ""
	if payload != null:
		var encoded := StorageJSON.encode(payload, 131072)
		if not encoded.ok: return encoded
		encoded_text = encoded.data.text
	var tok_res: SdkDataResult = await runtime._ensure_local_dev_data_token(deadline, false)
	if not tok_res.ok: return tok_res
	if _owner() == null: return SdkDataResult.failure("AUTH_CANCELLED", "Player session changed", 409)
	var options := {
		"auth_token": str(tok_res.data.access_token),
		"use_realtime_auth": false,
		"retry_realtime_auth": false,
		"deadline_msec": deadline,
		"max_redirects": 0,
		"cancelled": func() -> bool: return _owner() == null,
	}
	if payload != null:
		options.encoded_json = encoded_text
		_cas_dispatched = true
	var result: SdkDataResult = await runtime.client.request(method, path, payload, options)
	if _owner() == null: return SdkDataResult.failure("AUTH_CANCELLED", "Player session changed", 409)
	if result.status_code == 401 and result.error != null and result.error.code == "AUTH_INVALID":
		var renewed: SdkDataResult = await runtime._ensure_local_dev_data_token(deadline, true)
		if _owner() == null: return SdkDataResult.failure("AUTH_CANCELLED", "Player session changed", 409)
		if not renewed.ok: return renewed
		options.auth_token = str(renewed.data.access_token)
		result = await runtime.client.request(method, path, payload, options)
		if _owner() == null: return SdkDataResult.failure("AUTH_CANCELLED", "Player session changed", 409)
	return result

func _request_controlled_multiplayer(runtime: Node, method: HTTPClient.Method, path: String, payload: Variant, deadline: int) -> SdkDataResult:
	var controlled: Node = runtime.auth._controlled_host
	if not is_instance_valid(controlled) or not is_instance_valid(controlled._host) or not controlled._host.has_method("create_https_stream"):
		return SdkDataResult.failure("NATIVE_PLAYER_DATA_HTTP_UNAVAILABLE", "The current Player has no controlled HTTP byte stream", 503)
	var encoded_text := ""
	if payload != null:
		var encoded := StorageJSON.encode(payload, 131072)
		if not encoded.ok: return encoded
		encoded_text = encoded.data.text
	var ensured := await _ensure_controlled_http_capability(runtime, controlled, deadline, false)
	if not ensured.ok: return ensured
	if _owner() == null: return SdkDataResult.failure("AUTH_CANCELLED", "Player session changed", 409)
	var cap: RefCounted = controlled._commerce_http_capability()
	if cap == null: return SdkDataResult.failure("AUTH_CANCELLED", "Controlled HTTP credential is unavailable", 401)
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
	if payload != null:
		options.encoded_json = encoded_text
		_cas_dispatched = true
	var result: SdkDataResult = await client.request(method, path, payload, options)
	if _owner() == null: return SdkDataResult.failure("AUTH_CANCELLED", "Player session changed", 409)
	if result.status_code == 401 and result.error != null and result.error.code == "AUTH_INVALID":
		var renewed := await _ensure_controlled_http_capability(runtime, controlled, deadline, true)
		if _owner() == null: return SdkDataResult.failure("AUTH_CANCELLED", "Player session changed", 409)
		if not renewed.ok: return renewed
		cap = controlled._commerce_http_capability()
		if cap == null: return SdkDataResult.failure("AUTH_CANCELLED", "Controlled HTTP credential is unavailable", 401)
		options.auth_token = cap.access_token
		result = await client.request(method, path, payload, options)
		if _owner() == null: return SdkDataResult.failure("AUTH_CANCELLED", "Player session changed", 409)
	return result

func _ensure_controlled_http_capability(runtime: Node, controlled: Node, deadline: int, force_refresh: bool) -> SdkDataResult:
	var cap: RefCounted = controlled._commerce_http_capability()
	if not force_refresh and _controlled_capability_valid(runtime, cap):
		return SdkDataResult.success()
	var ctrl_options := {
		"deadline_msec": deadline,
		"cancelled": func() -> bool: return _owner() == null or not is_instance_valid(controlled) or not controlled.is_active(),
	}
	var step: SdkDataResult
	if not runtime.auth.has_controlled_session():
		step = await runtime.auth.establish_controlled_identity(ctrl_options)
		if not step.ok: return step
	if _owner() == null: return SdkDataResult.failure("AUTH_CANCELLED", "Player session changed", 409)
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
	port.configure(host, normalized_base)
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
	return await _protocol.sorted(ascending, limit, cursor)

func read() -> SdkStorageResult:
	var raw := await _protocol.read()
	if _board and raw.ok and not _valid_board_record(raw.data):
		return SdkStorageResult.failure_result("INVALID_RESPONSE", "Malformed leaderboard record", 502)
	return SdkStorageResult.from_data(raw)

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
	if _busy: return SdkStorageResult.failure_result("REQUEST_IN_FLIGHT", "A write is in progress", 409)
	_busy = true
	if not _pending.is_empty():
		var previous := await _resolve()
		if not previous.ok and previous.error.code == "OPERATION_EXPIRED":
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
		var current := await read()
		if not current.ok: return current
		var value: Variant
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
		_pending = {"value": value, "expected_revision": current.record.revision, "operation_id": op,
			"attempt_id": OperationId.create(), "attempt_index": index}.duplicate(true)
		if options.has("metadata"):
			_pending["metadata"] = options.metadata.duplicate(true) if options.metadata is Dictionary or options.metadata is Array else options.metadata
		result = await _submit()
		if result.ok or result.error.code != "CONFLICT": return result
	return result

func _submit(replay := false) -> SdkStorageResult:
	_cas_dispatched = false
	var raw := await _protocol.submit(_pending)
	if not _cas_dispatched:
		if not replay: _pending.clear()
		return SdkStorageResult.from_data(raw)
	if raw.ok:
		return _observe(raw, "committed")
	if raw.error.code == "CONFLICT":
		var evidence: Variant = raw.error.details.get("receipt")
		if evidence is Dictionary:
			return _observe(SdkDataResult.success(evidence), "conflict")
		return _unknown()
	if raw.error.details.get("receipt") is Dictionary:
		return _observe(SdkDataResult.success(raw.error.details.receipt), "rejected")
	# A refusal of the replay can race with the original write committing.
	# Only a correlated terminal receipt can settle that earlier dispatch.
	if replay: return _unknown()
	if raw.status_code >= 500 or raw.status_code < 100 or raw.status_code == 408 or raw.error.code in ["OUTCOME_UNKNOWN", "RESULT_INVALID", "INVALID_RESPONSE"]:
		return _unknown()
	_pending.clear()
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
			_pending.clear()
		result = SdkStorageResult.from_data(raw)
	return result

func _observe(raw: SdkDataResult, expected: String) -> SdkStorageResult:
	var evidence := SdkStorageReceiptResult.from_data(raw, _pending.operation_id, _pending.attempt_id)
	if not evidence.ok or evidence.receipt_status != expected: return _unknown()
	if _board and evidence.record != null and not _valid_board_record(raw.data.record): return _unknown()
	_pending.clear()
	if expected == "committed": return SdkStorageResult.from_data(raw, true)
	return SdkStorageResult.from_data(SdkDataResult.failure(evidence.error_code, "Player write was rejected", 409, {"receipt": raw.data}))

func _unknown() -> SdkStorageResult:
	return SdkStorageResult.from_data(SdkDataResult.failure("OUTCOME_UNKNOWN", "Confirm this write before starting another", 0, {
		"operation_id": _pending.operation_id, "attempt_id": _pending.attempt_id, "write_outcome": "unknown"}))
