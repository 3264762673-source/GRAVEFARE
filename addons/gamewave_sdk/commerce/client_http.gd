extends Node
## Internal direct HTTP port. Only current game-scoped credentials enter it.

const Launch := preload("res://addons/gamewave_sdk/platform/contracts/common/capability_launch.gd")
const CanonicalJson := preload("res://addons/gamewave_sdk/platform/contracts/storage/storage_json.gd")
const ControlledHttp := preload("res://addons/gamewave_sdk/platform/transport/http/controlled_http_transport.gd")
const Contract := preload("res://addons/gamewave_sdk/commerce/client_contract.gd")
const MAX_REQUEST := 16384
const MAX_PRODUCTS_REQUEST := ControlledHttp.MAX_PRODUCTS_REQUEST_BODY
const MAX_RESPONSE := 65536

class Binding extends RefCounted:
	var auth: RefCounted
	var generation: int
	var base_url: String
	var user_id: String
	var game_id: String
	var release_id: String
	var client_id: String
	var session_id: String
	var channel: String
	var token: String
	var expiry: float
	var native_host: Object
	func scope(server_id: String = "") -> String:
		var scope_parts := [base_url, user_id, game_id, release_id, channel]
		if not server_id.is_empty():
			scope_parts.append(server_id)
		return JSON.stringify(scope_parts)

class ObservationOwner extends RefCounted:
	var auth_id: int
	var user_id: String
	var identity_generation: int

class Refresh extends RefCounted:
	signal completed
	var result: Dictionary = {}

var _refresh: Refresh
var _native_port: Node
var _runtime: WeakRef
var _protocol: PlatformClient
var _closed := false

func configure(_owner: Node) -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var runtime := tree.root.get_node_or_null("Platform") if tree != null else null
	if runtime != null: _runtime = weakref(runtime)
	_protocol = PlatformClient.new()
	_protocol._transport.response_body_limit = MAX_RESPONSE
	add_child(_protocol)

func binding() -> Binding:
	if _closed or _runtime == null: return null
	var runtime: Node = _runtime.get_ref()
	if runtime == null or runtime.auth == null: return null
	var auth: RefCounted = runtime.auth
	# Controlled Native credentials are supplied separately by open_control;
	# its restricted profile transport must never become generic HTTP.
	if auth.has_controlled_host():
		var adapter: Node = auth._controlled_host
		var cap: RefCounted = adapter._commerce_http_capability()
		if cap == null or not auth.has_controlled_session() or cap.session_id != auth.realtime_session_id or cap.user_id != auth.principal.get("user_id") or cap.client_instance_id != auth.client_instance_id: return null
		var native := Binding.new()
		native.auth = auth
		native.generation = auth.generation
		native.base_url = cap.base_url
		native.game_id = cap.game_id
		native.release_id = cap.release_id
		native.user_id = cap.user_id
		native.client_id = cap.client_instance_id
		native.session_id = cap.session_id
		native.channel = "controlled"
		native.token = cap.access_token
		native.expiry = Contract.expiry(cap.expires_at)
		native.native_host = adapter._host
		return native
	if not auth.is_game_scoped_session() or not runtime.client.has_realtime_auth(): return null
	var result := Binding.new()
	result.auth = auth
	result.generation = auth.generation
	result.base_url = runtime.client.base_url.trim_suffix("/")
	result.game_id = runtime.sdk_config.game_id
	result.release_id = str(runtime.launch_context.get("release_id", ""))
	result.user_id = str(auth.principal.get("user_id", ""))
	result.client_id = auth.client_instance_id
	result.session_id = auth.realtime_session_id
	result.channel = str(runtime.launch_context.get("channel", "public"))
	result.native_host = Launch.host() if Launch.is_configured() else null
	result.token = auth.access_token
	result.expiry = Contract.expiry(auth.access_token_expires_at)
	if result.user_id.is_empty() or result.game_id.is_empty() or result.release_id.is_empty() or result.client_id.is_empty() or result.session_id.is_empty(): return null
	if not result.base_url.begins_with("https://") and not (OS.is_debug_build() and (result.base_url.begins_with("http://127.0.0.1:") or result.base_url.begins_with("http://localhost:"))): return null
	return result

func resolve(deadline: int = 0) -> Dictionary:
	if _closed or _runtime == null or _runtime.get_ref() == null: return failure(-6, "NOT_SUPPORTED")
	if deadline > 0 and Time.get_ticks_msec() >= deadline: return failure(-2, "TIMEOUT")
	var fresh := binding()
	if fresh != null and fresh.expiry > Time.get_unix_time_from_system() + 5:
		_install_native(fresh)
		return {"code": 0}
	if _refresh != null:
		var waiting := _refresh
		if deadline > 0: return await _wait_resolution(waiting, deadline, get_tree())
		await waiting.completed
		return waiting.result
	var operation := Refresh.new()
	_refresh = operation
	_resolve_async(weakref(self), _runtime.get_ref(), operation, deadline)
	if deadline > 0: return await _wait_resolution(operation, deadline, get_tree())
	if operation.result.is_empty(): await operation.completed
	return operation.result

static func _wait_resolution(operation: Refresh, deadline: int, tree: SceneTree) -> Dictionary:
	if Time.get_ticks_msec() >= deadline: return failure(-2, "TIMEOUT")
	if not operation.result.is_empty(): return operation.result
	var observer := Refresh.new()
	var completed := _forward_resolution.bind(operation, observer, deadline)
	operation.completed.connect(completed, CONNECT_ONE_SHOT)
	var timer := tree.create_timer(maxf(float(deadline - Time.get_ticks_msec()) / 1000.0, 0.0), true, false, true)
	var expired := _timeout_resolution.bind(observer)
	timer.timeout.connect(expired, CONNECT_ONE_SHOT)
	if observer.result.is_empty(): await observer.completed
	if operation.completed.is_connected(completed): operation.completed.disconnect(completed)
	if timer.timeout.is_connected(expired): timer.timeout.disconnect(expired)
	return observer.result

static func _forward_resolution(operation: Refresh, observer: Refresh, deadline: int) -> void:
	if not observer.result.is_empty(): return
	observer.result = failure(-2, "TIMEOUT") if Time.get_ticks_msec() >= deadline else operation.result
	observer.completed.emit()

static func _timeout_resolution(observer: Refresh) -> void:
	if not observer.result.is_empty(): return
	observer.result = failure(-2, "TIMEOUT")
	observer.completed.emit()

static func _resolve_async(source: WeakRef, runtime: Node, operation: Refresh, deadline: int) -> void:
	var auth: RefCounted = runtime.auth
	var generation: int = auth.generation
	var controlled: Node = auth._controlled_host if auth.has_controlled_host() else null
	var options := {"deadline_msec": deadline if deadline > 0 else Time.get_ticks_msec() + 15000, "cancelled": func() -> bool: return source.get_ref() == null or source.get_ref()._closed or not is_instance_valid(runtime) or runtime.auth != auth or auth.generation != generation}
	var result: SdkDataResult
	if controlled != null:
		if not is_instance_valid(controlled._host) or not controlled._host.has_method("create_https_stream"):
			result = SdkDataResult.failure("NATIVE_COMMERCE_HTTP_UNAVAILABLE", "The Player has no controlled HTTP byte stream", 503)
		else:
			if not auth.has_controlled_session(): result = await auth.establish_controlled_identity(options)
			if result == null or result.ok: result = await controlled.open_control(true, options)
	elif auth.is_game_scoped_session():
		result = await runtime._recover_realtime_auth(auth.access_token, {"deadline_msec": deadline if deadline > 0 else Time.get_ticks_msec() + 8000, "cancelled": func() -> bool: return source.get_ref() == null or source.get_ref()._closed})
	else:
		result = SdkDataResult.failure("NOT_SUPPORTED", "Commerce requires the current game-scoped session", 403)
	var owner: Node = source.get_ref()
	if owner == null or not operation.result.is_empty(): return
	var resolved: Dictionary
	if owner._closed or not is_instance_valid(runtime) or runtime.auth != auth or auth.generation != generation or (controlled != null and not controlled.is_active()):
		resolved = failure(-5, "SESSION_RETIRED")
	else:
		var fresh: Binding = owner.binding()
		if result != null and result.ok and fresh != null and fresh.expiry > Time.get_unix_time_from_system():
			owner._install_native(fresh)
			resolved = {"code": 0}
		else: resolved = failure(-6, result.error.code if result != null and result.error != null else "NOT_SUPPORTED")
	if resolved.code != 0:
		resolved.stage = "binding" if resolved.error == "SESSION_RETIRED" else "auth"
		if result != null and result.error != null:
			_response_diagnostics(resolved, result)
	owner._finish_resolution(operation, resolved)

func _finish_resolution(operation: Refresh, result: Dictionary) -> void:
	if not operation.result.is_empty(): return
	operation.result = result
	if _refresh == operation: _refresh = null
	operation.completed.emit()

func _install_native(owner: Binding) -> void:
	if owner.native_host == null or _native_port != null: return
	_native_port = ControlledHttp.new()
	_native_port.configure(owner.native_host, owner.base_url, "commerce" if Launch.is_configured() else "")
	add_child(_native_port)
	_protocol.set_transport(_native_port)

func current(owner: Binding) -> bool:
	var fresh := binding()
	return owner != null and fresh != null and owner.auth == fresh.auth and owner.generation == fresh.generation and owner.scope() == fresh.scope() and owner.client_id == fresh.client_id and owner.session_id == fresh.session_id

func request(operation: String, body: Dictionary, owner: Binding, context: String = "", deadline: int = 0) -> Dictionary:
	if not current(owner): return failure(-5, "SESSION_RETIRED")
	var renewed := await resolve(deadline)
	if renewed.code != 0: return renewed
	if not current(owner): return failure(-5, "SESSION_RETIRED")
	var encoded := CanonicalJson.encode(body, MAX_PRODUCTS_REQUEST if operation == "products" else MAX_REQUEST)
	if not encoded.ok: return failure(-4, "INVALID_INPUT")
	var fresh := binding()
	var headers := PackedStringArray()
	if not context.is_empty(): headers.append("X-GW-Commerce-Context: " + context)
	var result: SdkDataResult = await _protocol.request(HTTPClient.METHOD_POST, "/v1/commerce/" + operation, null, {
		"base_url": owner.base_url, "auth_token": fresh.token, "use_realtime_auth": false, "retry_realtime_auth": false,
		"encoded_json": encoded.data.text, "headers": headers, "max_redirects": 0, "timeout_seconds": 15.0,
		"deadline_msec": deadline, "cancelled": func() -> bool: return not current(owner)})
	var reply := _response(result, current(owner))
	if operation in ["init", "products"]:
		# Private per-response diagnostics, including HTTP 200 rejected by later validation.
		_response_diagnostics(reply, result)
	return reply

static func _response_diagnostics(reply: Dictionary, result: SdkDataResult) -> void:
	reply.response_trace_id = result._response_trace()
	reply.response_status = result.status_code if result.ok else 0
	if result.error != null:
		reply.response_status = result.error._origin_http_status

static func _response(result: SdkDataResult, active: bool) -> Dictionary:
	if not active: return failure(-5, "SESSION_RETIRED")
	if result.ok:
		return {"code": 0, "data": result.data.duplicate(true)}
	var symbol: String = str(result.data.get("error_code", result.error.code if result.error != null else "COMMERCE_FAILED"))
	if RegEx.create_from_string("^[A-Z0-9_]{1,96}$").search(symbol) == null: symbol = "COMMERCE_FAILED"
	return {"code": result.code if result.code > 0 else (-2 if result.status_code == 504 else -1), "error": symbol, "data": {"error_code": symbol}, "http_status": result.status_code}

# Snapshot before validation or authentication can yield, even on the first read.
func observation_owner(bound: Binding, require_user := true) -> ObservationOwner:
	if _closed or _runtime == null: return null
	var runtime: Node = _runtime.get_ref()
	if not is_instance_valid(runtime) or not is_instance_valid(runtime.auth): return null
	var uid: Variant = runtime.auth.principal.get("user_id", "")
	if not uid is String or (require_user and uid.is_empty()): return null
	if bound != null and (bound.auth != runtime.auth or bound.user_id != uid): return null
	var owner := ObservationOwner.new()
	owner.auth_id = runtime.auth.get_instance_id()
	owner.user_id = uid
	owner.identity_generation = runtime.identity_generation if "identity_generation" in runtime else -1
	return owner

func owns_observation(owner: ObservationOwner) -> bool:
	if owner == null or _runtime == null: return false
	var current_owner := observation_owner(null, false)
	return current_owner != null and current_owner.auth_id == owner.auth_id and current_owner.user_id == owner.user_id and current_owner.identity_generation == owner.identity_generation

func report_price_failure(owner: ObservationOwner, code: int, reason: String, stage: String, status: int, trace: String) -> void:
	# Run after returning to the game. A retired account must never report as its successor.
	if not owns_observation(owner): return
	var runtime: Node = _runtime.get_ref()
	if not is_instance_valid(runtime) or not "telemetry" in runtime: return
	var sink: Object = runtime.telemetry
	if not is_instance_valid(sink) or not sink.has_method("record_event"): return
	var payload := {"code": code, "reason": reason, "stage": stage, "http_status": status}
	if SdkError._valid_response_trace(trace):
		payload.response_trace_id = trace
	sink.record_event("commerce_products_failed", payload)

func _exit_tree() -> void:
	_closed = true
	if _refresh != null: _finish_resolution(_refresh, failure(-5, "SESSION_RETIRED"))
	if is_instance_valid(_native_port): _native_port.close()
	if is_instance_valid(_protocol): _protocol.close()

static func failure(code: int, symbol: String, data: Dictionary = {}) -> Dictionary:
	var details := data.duplicate(true)
	details.error_code = symbol
	return {"code": code, "error": symbol, "data": details}
