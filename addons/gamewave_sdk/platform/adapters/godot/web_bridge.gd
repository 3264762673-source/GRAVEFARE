extends Node

## GameWave Web launch bridge: the only postMessage boundary between host and SDK.
## Raw JavaScript events never reach gameplay; credentials are not logged or persisted.
## Lifecycle subscribes to launch_context_received and calls complete_initialization().

const PROTOCOL_VERSION := 1
const AgentContract := preload("res://addons/gamewave_sdk/platform/contracts/common/agent_contract.gd")
const _RandomBytes := preload("res://addons/gamewave_sdk/platform/contracts/common/random_bytes.gd")
const MAX_REQUEST_ID_LENGTH := 256
const MAX_NONCE_LENGTH := 256
const MAX_GAME_ID_LENGTH := 256
const JS_BRIDGE_KEY := "__gamewave_sdk_bridge"
const JS_CALLBACK_KEY := "__gamewave_sdk_bridge_callback"

signal launch_context_received(context: Dictionary)
signal client_takeover_requested()
signal protocol_error(result: SdkDataResult)
signal initialization_completed(result: SdkDataResult)

var allowed_origins: Array[String] = []
var project_game_id := ""
var trusted_host_origin := ""
var expected_request_id := ""
var expected_nonce := ""
var expected_expires_at := 0.0
var allow_debug_fallback := false

var _javascript_bridge: Variant
var _javascript_window: Variant
var _javascript_callback: Variant
var _listener_installed := false
var _listener_owner := ""
var _started := false
var _initializing := false
var _completed := false
var _accepted_request_id := ""
var _accepted_nonce := ""
var _accepted_origin := ""
var _accepted_context: Dictionary = {}
var _completion_result: SdkDataResult
var _memory_token := ""
var _used_nonces: Dictionary = {}
var _takeover_offered := false
var _runtime: WeakRef
var _pending_launch_timing: Dictionary = {}
var _pending_launch_timing_request := ""
var _status_channel := ""
var _status_sequence := 0
var _status_elapsed := 0.0
var _sdk_versions: Dictionary[String, String] = {}
var _sdk_versions_loaded := false
var _departure_owner: WeakRef
var _departure: Callable
var _departure_generation := 0
class UpdateDepartureRequest extends RefCounted:
	var update_id: String
	var target_release_id: String
	func same(other: UpdateDepartureRequest) -> bool:
		return other != null and update_id == other.update_id and target_release_id == other.target_release_id

var _update_request: UpdateDepartureRequest
var _update_reply: Dictionary = {}

## Internal assembly hook. The host asks the current GameSession to leave;
## gameplay never receives raw postMessage events or release credentials.
func bind_update_departure(owner: Node, departure: Callable) -> void:
	_departure_generation += 1
	_departure_owner = weakref(owner) if is_instance_valid(owner) else null
	_departure = departure
	_update_request = null
	_update_reply.clear()

func _prepare_release_update(data: Dictionary) -> SdkDataResult:
	if not _completed or _completion_result == null or not _completion_result.ok or _status_channel.is_empty():
		return _error("RELEASE_UPDATE_UNAVAILABLE", "The launch owner is not ready", 409)
	if data.get("version") != 1 or data.get("channel_id") != _status_channel or data.get("game_id") != project_game_id \
			or data.get("release_id") != _accepted_context.get("release_id") \
			or not data.get("update_id") is String or str(data.update_id).is_empty() or str(data.update_id).length() > 256 \
			or not data.get("target_release_id") is String or str(data.target_release_id).is_empty() or str(data.target_release_id).length() > 256:
		return _error("RELEASE_UPDATE_INVALID", "Update does not belong to this launch", 409)
	var request := UpdateDepartureRequest.new()
	request.update_id = data.update_id
	request.target_release_id = data.target_release_id
	if _update_request != null:
		if not request.same(_update_request): return _error("RELEASE_UPDATE_CONFLICT", "Another update owns departure", 409)
		if not _update_reply.is_empty(): _post_message(_update_reply, _accepted_origin)
		return _ok({"status": "shared"})
	var owner: Node = _departure_owner.get_ref() if _departure_owner != null else null
	if not is_instance_valid(owner) or not owner.is_inside_tree() or not _departure.is_valid():
		return _error("RELEASE_UPDATE_UNAVAILABLE", "There is no live gameplay owner", 409)
	_update_request = request
	_depart_for_update.call_deferred(_departure_generation, request)
	return _ok({"status": "preparing"})

func _depart_for_update(generation: int, request: UpdateDepartureRequest) -> void:
	if generation != _departure_generation or request != _update_request: return
	var owner: Node = _departure_owner.get_ref() if _departure_owner != null else null
	var result: Variant = _error("RELEASE_UPDATE_UNAVAILABLE", "Gameplay owner retired before departure", 409)
	if is_instance_valid(owner) and owner.is_inside_tree() and _departure.is_valid():
		result = await _departure.call()
	if generation != _departure_generation or request != _update_request: return
	var valid := result is SdkResult
	_update_reply = {"type": "gamewave:release-update-prepared", "version": 1,
		"channel_id": _status_channel, "game_id": project_game_id,
		"release_id": _accepted_context.get("release_id", ""),
		"update_id": request.update_id, "target_release_id": request.target_release_id,
		"ok": valid and result.ok,
		"code": "" if valid and result.ok else result.error.code if valid else "RELEASE_UPDATE_RESULT_INVALID"}
	_post_message(_update_reply, _accepted_origin)

## Passive host diagnostics. Reads the current connection owner; never initiates
## networking or exposes grants, tickets, endpoints, account IDs or credentials.
func observe_runtime(runtime: Node) -> void:
	_runtime = weakref(runtime) if is_instance_valid(runtime) else null
	_publish_launch_timing()
	process_mode = Node.PROCESS_MODE_ALWAYS

func _process(delta: float) -> void:
	_status_elapsed += delta
	if _status_elapsed < 0.5: return
	_status_elapsed = 0.0
	if not _completed or _completion_result == null or not _completion_result.ok or _status_channel.is_empty(): return
	var runtime: Node = _runtime.get_ref() if _runtime != null else null
	if not is_instance_valid(runtime): return
	var state := "disconnected"
	var shard := ""
	var epoch := 0
	var server_version := {}
	var session_id := ""
	var connection: ConnectionContext = runtime.net_session.connection_context if runtime.net_session != null else null
	if connection != null and is_instance_valid(runtime.game) and not connection.connection_key().is_empty() \
			and connection.connection_key() == runtime.game.current_connection_key():
		var managed_state := PlatformSessionEntry.current_transport_state(runtime)
		if not managed_state.is_empty():
			state = managed_state
		elif runtime.net_session.state == NetSession.STATE_TRANSPORT_CONNECTED:
			state = "connected"
		elif runtime.net_session.state == NetSession.STATE_TRANSPORT_CONNECTING:
			state = "connecting"
		if state != "disconnected":
			session_id = connection.game_session_id
			shard = session_id.trim_prefix("world:") if session_id.begins_with("world:") else ""
			epoch = connection.runtime_epoch
			server_version = {"release_id": connection.server_release_id, "game_version": connection.server_game_version}
			if not connection.server_sdk_version.is_empty():
				server_version["gamewave_sdk"] = connection.server_sdk_version
	if not _sdk_versions_loaded:
		_sdk_versions_loaded = true
		_sdk_versions = _read_sdk_versions()
	_status_sequence += 1
	_post_message({"type": "gamewave:connection-status", "version": 1,
		"channel_id": _status_channel, "request_id": _accepted_request_id, "sequence": _status_sequence,
		"game_id": project_game_id, "release_id": str(_accepted_context.get("release_id", "")),
		"state": state, "game_session_id": session_id, "world_shard_id": shard, "runtime_epoch": epoch, "sdk_versions": _sdk_versions,
		"client_game_version": str(ProjectSettings.get_setting("application/config/version", "")),
		"server_version": server_version}, _accepted_origin)

## Read installed package metadata once, including in exported games. Never use
## the platform's latest version or require another SDK package to be installed.
func _read_sdk_versions() -> Dictionary[String, String]:
	var versions: Dictionary[String, String] = {}
	var version := preload("res://addons/gamewave_sdk/platform/contracts/common/sdk_version.gd").installed()
	if not version.is_empty(): versions["gamewave_sdk"] = version
	return versions


func configure(options: Dictionary = {}) -> void:
	if _started:
		return
	if options.has("allowed_origins"):
		allowed_origins = _normalize_origins(options.get("allowed_origins"))
	if options.has("project_game_id"):
		project_game_id = str(options.get("project_game_id", "")).strip_edges()
	if options.has("trusted_host_origin"):
		trusted_host_origin = _normalize_origin(str(options.get("trusted_host_origin", "")))
	if options.has("expected_request_id"):
		expected_request_id = str(options.get("expected_request_id", "")).strip_edges()
	if options.has("expected_nonce"):
		expected_nonce = str(options.get("expected_nonce", "")).strip_edges()
	if options.has("expected_expires_at"):
		expected_expires_at = float(options.get("expected_expires_at", 0.0))
	if options.has("allow_debug_fallback"):
		allow_debug_fallback = bool(options.get("allow_debug_fallback", false))
	if trusted_host_origin != "" and not allowed_origins.has(trusted_host_origin):
		allowed_origins.append(trusted_host_origin)

## Inject a bridge only for headless tests or trusted host adapters.
## Production Web requires the fixed GameWave host boundary.
func set_javascript_bridge(value: Variant) -> void:
	if _started:
		return
	_javascript_bridge = value

## Install one message listener. Native tests can use receive_message() or
## accept_host_context() without a browser runtime.
func start() -> SdkDataResult:
	if _started:
		return _ok({"status": "already_started"})
	if OS.has_feature("web"):
		var unavailable := _error("WEB_HOST_BRIDGE_REQUIRED", "Launch through a supported GameWave host", 503)
		protocol_error.emit(unavailable.copy())
		return unavailable
	_started = true
	_install_listener()
	if not OS.has_feature("web") and allow_debug_fallback and OS.is_debug_build():
		var fallback := _read_debug_fallback()
		if not fallback.is_empty():
			_accept_context(fallback, "", false)
	return _ok({"status": "started", "listener_installed": _listener_installed})

## Complete a fully validated initialization request and always remove its listener.
func complete_initialization(result: SdkDataResult) -> SdkDataResult:
	if _completed:
		return _completion_result.copy()
	if _accepted_request_id == "":
		return _error("BRIDGE_NOT_INITIALIZED", "No valid launch request has been accepted", 409)
	var safe_result := _sanitize_result(result)
	_completion_result = safe_result.copy()
	if safe_result.ok:
		_post_message({
			"type": "gamewave:ready",
			"version": PROTOCOL_VERSION,
			"request_id": _accepted_request_id,
		}, _accepted_origin)
	else:
		_post_message({
			"type": "gamewave:error",
			"version": PROTOCOL_VERSION,
			"request_id": _accepted_request_id,
			"error": safe_result.error.to_wire(),
		}, _accepted_origin)
	_completed = true
	_initializing = false
	# Drop bridge-owned credentials; lifecycle can finish authentication with its detached signal view.
	_accepted_context.erase("launch_token")
	_accepted_context.erase("access_token")
	_memory_token = ""
	if not _takeover_offered and _status_channel.is_empty():
		_remove_listener()
	initialization_completed.emit(safe_result.copy())
	return safe_result

func fail_initialization(result: SdkDataResult) -> SdkDataResult:
	return complete_initialization(result)

func stop() -> void:
	_pending_launch_timing.clear()
	_pending_launch_timing_request = ""
	_departure_generation += 1
	_update_request = null
	_update_reply.clear()
	_remove_listener()
	_started = false
	_initializing = false
	_completed = false
	_accepted_request_id = ""
	_accepted_nonce = ""
	_accepted_origin = ""
	_accepted_context = {}
	_completion_result = null
	_memory_token = ""
	_status_channel = ""
	_runtime = null

## Accept explicit launch context from a trusted standalone SDK host.
## Standalone mode does not consume arbitrary message events.
func accept_host_context(context: Dictionary, host_origin: String = "") -> SdkDataResult:
	if not _started:
		start()
	var origin := _normalize_origin(host_origin)
	if origin == "":
		origin = trusted_host_origin
	if not _origin_allowed(origin):
		# Ignore an untrusted standalone source without affecting lifecycle errors.
		return _reject("ORIGIN_NOT_ALLOWED", "Launch host origin is not allowed", "", false, false)
	return _accept_context(context, origin, true)

## Native adapters supply only source_is_parent, origin and data.
## JavaScript event objects never cross this boundary.
func receive_event(event: Dictionary) -> SdkDataResult:
	var raw_parent: Variant = event.get("source_is_parent", false)
	var source_is_parent: bool = raw_parent is bool and raw_parent
	var origin := _normalize_origin(str(event.get("origin", "")))
	var data: Variant = event.get("data", {})
	if data is String:
		var parsed := JSON.parse_string(data)
		data = parsed if parsed != null else {}
	if not data is Dictionary:
		return _reject("INVALID_MESSAGE", "Launch message data must be an object", "", false)
	if not source_is_parent:
		# Ignore an invalid source without closing the listener.
		return _reject("SOURCE_NOT_ALLOWED", "Launch message source is not allowed", "", false, false)
	if not _origin_allowed(origin):
		# Ignore an invalid origin while retaining the listener.
		return _reject("ORIGIN_NOT_ALLOWED", "Launch message origin is not allowed", "", false, false)
	if origin == _accepted_origin and data.get("type") == "gamewave:prepare-release-update":
		return _prepare_release_update(data)
	if origin == _accepted_origin and data.get("type") == "gamewave:client-takeover" and _takeover_offered and data.get("request_id") == _accepted_request_id:
		client_takeover_requested.emit()
		return _ok({})
	var timing: Variant = data.get("host_launch_timing")
	var received_wall_ms := int(Time.get_unix_time_from_system() * 1000) if timing is Dictionary and timing.get("version") == 1 else 0
	if str(data.get("type", "")) == "gamewave:launch-context":
		data = _existing_host_context(data)
	var first_context := _accepted_request_id.is_empty()
	var result := _accept_context(data, origin, false)
	if received_wall_ms > 0 and first_context and result.ok and result.data.get("status") == "accepted" \
			and not _accepted_request_id.is_empty() and result.data.get("request_id") == _accepted_request_id:
		_pending_launch_timing = _launch_timing_values(timing, event, received_wall_ms)
		_pending_launch_timing_request = _accepted_request_id
		_publish_launch_timing()
	return result

func _launch_timing_values(host_timing: Variant, event: Dictionary, received_wall_ms: int) -> Dictionary:
	var values := {"godot_context_received_wall_ms": received_wall_ms}
	var host: Dictionary = host_timing if host_timing is Dictionary and host_timing.get("version") == 1 else {}
	for key: String in preload("res://addons/gamewave_sdk/platform/diagnostics/entry_phase_probe.gd").HOST_CONTEXT_METRICS:
		if key == "godot_context_received_wall_ms": continue
		var value: Variant = host.get(key) if key.begins_with("host_") else event.get(key)
		if (value is int or value is float) and is_finite(float(value)) and value >= received_wall_ms - 86400000 and value <= received_wall_ms + 1000:
			values[key] = value
	return values

func _publish_launch_timing() -> void:
	if _pending_launch_timing.is_empty(): return
	if _pending_launch_timing_request != _accepted_request_id:
		_pending_launch_timing.clear()
		return
	var runtime: Node = _runtime.get_ref() if _runtime != null else null
	if not is_instance_valid(runtime): return
	var client: Variant = runtime.get("client")
	var telemetry: Object = client.entry_telemetry.get_ref() if client is PlatformClient and client.entry_telemetry != null else null
	var probe := preload("res://addons/gamewave_sdk/platform/diagnostics/entry_phase_probe.gd").new("host_launch_context", _accepted_context, telemetry)
	probe.finish("ok", _pending_launch_timing)
	_pending_launch_timing.clear()

func _existing_host_context(message: Dictionary) -> Dictionary:
	var context: Variant = message.get("context", {})
	if not context is Dictionary:
		return {}
	var request_id := _accepted_request_id
	if request_id == "":
		request_id = expected_request_id
	if request_id == "":
		request_id = "host-%s" % _RandomBytes.hex_or_fallback(16)
	var normalized := {
		"type": "gamewave:init",
		"version": PROTOCOL_VERSION,
		"request_id": request_id,
		"nonce": _RandomBytes.hex_or_fallback(16),
		"expires_at": Time.get_unix_time_from_system() + 60.0,
		"token": str(context.get("access_token", "")),
		"game_id": str(context.get("game_id", "")),
		"release_id": str(context.get("release_id", "")),
		"language": context.get("language", ""),
		"mode": str(context.get("mode", "multiplayer")),
		"region": str(context.get("region", "local")),
		"connection_status_id": context.get("connection_status_id", ""),
	}
	for key in ["environment", "client_instance_id", "game_id", "release_id", "channel", "runtime_kind", "entry_source", "world_shard_id", "expected_runtime_epoch", "wake_if_dormant", "map_routing", "world_rejoin", "shard_policy", "game_session_id", "room_id", "network_region_id", "directory_version", "network_region_protocol_version"]:
		if context.has(key): normalized[key] = context[key]
	return normalized

## Test helper for event.source === window.parent.
func receive_message(data: Dictionary, origin: String, source_is_parent: bool = true) -> SdkDataResult:
	return receive_event({
		"source_is_parent": source_is_parent,
		"origin": origin,
		"data": data,
	})

## Allow context delivery for a new lifecycle generation. Used nonces remain
## retired to prevent replay across generations.
func reset_for_new_generation() -> void:
	_pending_launch_timing.clear()
	_pending_launch_timing_request = ""
	_departure_generation += 1
	_update_request = null
	_update_reply.clear()
	_remove_listener()
	_started = false
	_initializing = false
	_completed = false
	_accepted_request_id = ""
	_accepted_nonce = ""
	_accepted_origin = ""
	_accepted_context = {}
	_completion_result = null
	_memory_token = ""
	_status_channel = ""
	_status_sequence = 0
	start()

func has_active_listener() -> bool:
	return _listener_installed

func current_request_id() -> String:
	return _accepted_request_id

func current_context() -> Dictionary:
	var safe := _accepted_context.duplicate(true)
	safe.erase("launch_token")
	safe.erase("access_token")
	return safe

func _accept_context(data: Dictionary, origin: String, standalone: bool) -> SdkDataResult:
	# Ignore unrelated host messages before reading launch fields; they must not
	# become SDK lifecycle failures.
	if not (data.get("type", null) is String) or str(data.get("type", "")) != "gamewave:init":
		return _reject("INVALID_MESSAGE_TYPE", "Launch message type is invalid", "", false, false)
	var normalized_data := data.duplicate(true)
	if not normalized_data.has("token"):
		for token_key in ["launch_token", "access_token"]:
			if str(normalized_data.get(token_key, "")).strip_edges() != "":
				normalized_data["token"] = normalized_data[token_key]
				break
	data = normalized_data
	if _completed:
		return _error("BRIDGE_COMPLETED", "Launch bridge has already completed", 409)
	if _initializing:
		var duplicate_id := str(data.get("request_id", "")).strip_edges()
		if duplicate_id == _accepted_request_id:
			return _error("DUPLICATE_REQUEST", "Launch request is already being initialized", 409, {"request_id": duplicate_id})
		return _error("REQUEST_ID_MISMATCH", "A different launch request is already active", 409)
	var request_value: Variant = data.get("request_id", null)
	if not request_value is String:
		return _reject("INVALID_REQUEST_ID", "Launch request_id is invalid", "", true)
	var request_id := str(request_value).strip_edges()
	if request_id == "" or request_id.length() > MAX_REQUEST_ID_LENGTH:
		return _reject("INVALID_REQUEST_ID", "Launch request_id is invalid", request_id, true)
	if expected_request_id != "" and request_id != expected_request_id:
		return _reject("REQUEST_ID_MISMATCH", "Launch request_id does not match the expected request", request_id, true)
	var version_value: Variant = data.get("version", null)
	if not ((version_value is int and version_value == PROTOCOL_VERSION) or (version_value is float and is_finite(version_value) and version_value == float(PROTOCOL_VERSION))):
		return _reject("UNSUPPORTED_VERSION", "Launch protocol version is not supported", request_id, true)
	var token := str(data.get("token", ""))
	if token.strip_edges() == "":
		return _reject("TOKEN_REQUIRED", "Launch token is required", request_id, true)
	var nonce_value: Variant = data.get("nonce", null)
	if not nonce_value is String:
		return _reject("NONCE_REQUIRED", "Launch nonce is required", request_id, true)
	var nonce := str(nonce_value).strip_edges()
	if nonce == "" or nonce.length() > MAX_NONCE_LENGTH:
		return _reject("NONCE_REQUIRED", "Launch nonce is required", request_id, true)
	if _used_nonces.has(nonce):
		return _reject("NONCE_REPLAYED", "Launch nonce has already been used", request_id, true)
	if expected_nonce != "" and nonce != expected_nonce:
		return _reject("NONCE_MISMATCH", "Launch nonce does not match the expected nonce", request_id, true)
	var expiry_value: Variant = data.get("expires_at", data.get("expiry", data.get("expiresAt", null)))
	if expiry_value == null or not (expiry_value is int or expiry_value is float):
		return _reject("EXPIRY_REQUIRED", "Launch expiry is required", request_id, true)
	var expires_at := float(expiry_value)
	var now := Time.get_unix_time_from_system()
	if not is_finite(expires_at) or expires_at <= now:
		return _reject("NONCE_EXPIRED", "Launch nonce has expired", request_id, true)
	if expires_at - now > 300.0:
		return _reject("EXPIRY_TOO_LONG", "Launch expiry exceeds the maximum lifetime", request_id, true)
	if expected_expires_at > 0.0 and expires_at > expected_expires_at:
		return _reject("EXPIRY_MISMATCH", "Launch expiry is outside the trusted window", request_id, true)
	if project_game_id == "":
		return _reject("GAME_ID_NOT_BOUND", "Project game_id is not bound", request_id, true)
	var message_game_id := str(data.get("game_id", "")).strip_edges()
	if message_game_id.length() > MAX_GAME_ID_LENGTH:
		return _reject("GAME_ID_MISMATCH", "Launch game_id is invalid", request_id, true)
	if project_game_id != "" and message_game_id != "" and message_game_id != project_game_id:
		return _reject("GAME_ID_MISMATCH", "Launch game_id does not match the bound project", request_id, true)
	var debug_fallback := str(data.get("source", "")) == "debug_fallback" and allow_debug_fallback and OS.is_debug_build()
	if standalone and trusted_host_origin == "" and origin == "" and not debug_fallback:
		return _reject("TRUSTED_HOST_REQUIRED", "Standalone launch requires a trusted SDK host", request_id, false)
	if not standalone and origin == "" and not debug_fallback:
		return _reject("ORIGIN_REQUIRED", "Embedded launch requires an origin", request_id, false)

	var selection: WorldEntryTarget
	if data.has("world_shard_id") or data.has("expected_runtime_epoch") or data.has("wake_if_dormant"):
		selection = WorldEntryTarget.from_selection(data)
		if selection == null or selection.game_id != project_game_id or not str(data.get("game_session_id", "")).is_empty():
			return _reject("WORLD_SELECTION_INVALID", "Host selection requires game, release, shard and positive epoch without a session target", request_id, true)
	if data.has("entry_source"):
		if not data.entry_source is String or not (str(data.entry_source) in ["direct", "invite", "party", "unknown"]):
			return _reject("WORLD_SELECTION_INVALID", "entry_source must be a known entry source", request_id, true)
	if data.has("map_routing") and not data.map_routing is bool:
		return _reject("WORLD_SELECTION_INVALID", "map_routing must be a boolean", request_id, true)
	if data.has("world_rejoin") and not data.world_rejoin is bool:
		return _reject("WORLD_SELECTION_INVALID", "world_rejoin must be a boolean", request_id, true)
	if data.has("shard_policy"):
		if not data.shard_policy is String or str(data.shard_policy).strip_edges().is_empty() or str(data.shard_policy).length() > 16:
			return _reject("WORLD_SELECTION_INVALID", "shard_policy must be a non-empty string", request_id, true)
	if data.has("network_region_id"):
		if not data.network_region_id is String or data.network_region_id.is_empty() or data.network_region_id.length() > 64 or data.get("network_region_protocol_version") != 1 or not data.get("directory_version") is String or data.directory_version.is_empty() or data.directory_version.length() > 64:
			return _reject("NETWORK_REGION_INVALID", "Invalid regional launch", request_id, true)

	_used_nonces[nonce] = expires_at
	# Optional correlation value belongs only to this host document, not to auth.
	var status_channel: Variant = data.get("connection_status_id", "")
	_status_channel = status_channel if status_channel is String and status_channel.length() <= 64 else ""
	_status_sequence = 0
	_accepted_request_id = request_id
	_accepted_nonce = nonce
	_accepted_origin = origin
	_memory_token = token
	_initializing = true
	var context := {
		"client_instance_id": str(data.get("client_instance_id", "")),
		"source": "sdk_host" if standalone else "web_parent",
		"origin": origin,
		"target_origin": origin,
		"request_id": request_id,
		"nonce": nonce,
		"expires_at": expires_at,
		"game_id": message_game_id,
		"release_id": str(data.get("release_id", "")),
		"channel": data.get("channel", "public"),
		"runtime_kind": data.get("runtime_kind", ""),
		"language": data.get("language", ""),
		"mode": str(data.get("mode", "multiplayer")),
		"region": str(data.get("region", "local")),
		"room_id": str(data.get("room_id", "")),
		"game_session_id": str(data.get("game_session_id", "")),
		"launch_token": token,
		"access_token": token,
	}
	if data.get("environment") is String and not data.environment.strip_edges().is_empty():
		context["environment"] = data.environment.strip_edges().left(64)
	if data.has("entry_source"):
		context["entry_source"] = str(data.entry_source)
	if selection != null:
		context.merge(selection.to_wire(), true)
	# Placement policy is independent of a named shard. Preserve it even when
	# the host asks for idle placement without selecting an instance.
	if data.has("map_routing"):
		context["map_routing"] = data.map_routing
	if data.has("world_rejoin"):
		context["world_rejoin"] = data.world_rejoin
	if data.has("shard_policy"):
		context["shard_policy"] = str(data.shard_policy)
	if data.has("network_region_id"):
		context.merge({"network_region_id": data.network_region_id, "directory_version": data.directory_version, "network_region_protocol_version": 1})
	_accepted_context = context.duplicate(true)
	var emitted_context := context.duplicate(true)
	launch_context_received.emit(emitted_context)
	return _ok({"status": "accepted", "request_id": request_id})

func _reject(code: String, message: String, request_id: String = "", notify: bool = true, send_error: bool = true) -> SdkDataResult:
	var result := _error(code, message, 400, {"request_id": request_id} if request_id != "" else {})
	if notify:
		protocol_error.emit(result.copy())
	if send_error and _accepted_origin != "" and request_id != "":
		_post_message({
			"type": "gamewave:error",
			"version": PROTOCOL_VERSION,
			"request_id": request_id,
			"error": result.error.to_wire(),
		}, _accepted_origin)
	return result

func _install_listener() -> void:
	# Browser launch is supplied by the fixed GameWave host boundary. Legacy
	# postMessage injection is intentionally unavailable without that capability.
	pass

func _remove_listener() -> void:
	_listener_installed = false
	_javascript_callback = null
	_javascript_window = null

func _on_javascript_message(args: Array) -> void:
	if args.is_empty():
		return
	var encoded := str(args[0])
	var event := JSON.parse_string(encoded)
	if event is Dictionary:
		var raw_standalone: Variant = event.get("standalone", false)
		if raw_standalone is bool and raw_standalone:
			accept_host_context(event.get("data", {}) if event.get("data", {}) is Dictionary else {}, str(event.get("origin", "")))
		else:
			receive_event(event)

func _post_message(_payload: Dictionary, _origin: String) -> void:
	# The fixed host owns browser messaging; native protocol tests use signals.
	pass

func _origin_allowed(origin: String) -> bool:
	var normalized := _normalize_origin(origin)
	if normalized == "":
		return false
	for allowed in allowed_origins:
		if _normalize_origin(allowed) == normalized:
			return true
	return false

func _normalize_origins(value: Variant) -> Array[String]:
	var output: Array[String] = []
	if value is String:
		value = [value]
	if value is Array or value is PackedStringArray:
		for item in value:
			var normalized := _normalize_origin(str(item))
			if normalized != "" and normalized != "*" and not output.has(normalized):
				output.append(normalized)
	return output

func _normalize_origin(value: String) -> String:
	var normalized := value.strip_edges()
	while normalized.ends_with("/"):
		normalized = normalized.trim_suffix("/")
	return normalized

func _read_debug_fallback() -> Dictionary:
	var token := str(OS.get_environment("PLATFORM_ACCESS_TOKEN")).strip_edges()
	if token == "":
		token = str(OS.get_environment("PLATFORM_LAUNCH_TOKEN")).strip_edges()
	var context := {
		"source": "debug_fallback",
		"type": "gamewave:init",
		"version": PROTOCOL_VERSION,
		"request_id": "debug-%d" % OS.get_process_id(),
		"nonce": "debug-%d-%d" % [OS.get_process_id(), Time.get_ticks_msec()],
		"expires_at": Time.get_unix_time_from_system() + 300.0,
		"token": token,
		"game_id": str(ProjectSettings.get_setting("platform_sdk/game_id", "")),
	}
	for argument in OS.get_cmdline_args():
		if argument.begins_with("--platform-launch-token=") and token == "":
			context["token"] = argument.trim_prefix("--platform-launch-token=")
		elif argument.begins_with("--platform-game-id="):
			context["game_id"] = argument.trim_prefix("--platform-game-id=")
		elif argument.begins_with("--platform-mode="):
			context["mode"] = argument.trim_prefix("--platform-mode=")
		elif argument.begins_with("--platform-region="):
			context["region"] = argument.trim_prefix("--platform-region=")
	if str(context.get("token", "")).strip_edges() == "":
		return {}
	context["launch_token"] = context["token"]
	context.erase("token")
	return context

func _sanitize_result(result: SdkDataResult) -> SdkDataResult:
	if result.ok:
		return SdkDataResult.success({"status": "ready"}, result.status_code)
	return SdkDataResult.new({}, result.status_code, AgentContract.error(result))

func _ok(data: Dictionary) -> SdkDataResult:
	return SdkDataResult.success(data)

func _error(code: String, message: String, status_code: int = 400, data: Dictionary = {}) -> SdkDataResult:
	var result := SdkDataResult.failure(code, message, status_code)
	result.error.retryable = status_code >= 500 or status_code == 409
	if not data.is_empty():
		result.data = data.duplicate(true)
	return result

## The parent confirms only this launch's offer. Scope/authority stay in the SDK.
func offer_client_takeover(game_wide: bool = false, release_only: bool = false, occupied_game_id: String = "") -> void:
	if _accepted_request_id.is_empty() or _accepted_origin.is_empty(): return
	_takeover_offered = true
	_install_listener()
	var message := {"type": "gamewave:client-conflict", "version": 1, "request_id": _accepted_request_id, "game_wide": game_wide, "release_only": release_only}
	if not occupied_game_id.is_empty():
		message["occupied_game_id"] = occupied_game_id
	_post_message(message, _accepted_origin)

func report_client_takeover(status: String, room_id: String = "") -> void:
	var message := {"type": "gamewave:client-takeover-result", "version": 1, "request_id": _accepted_request_id, "status": status}
	if status == "ready" and not room_id.is_empty(): message["room_id"] = room_id
	_post_message(message, _accepted_origin)
	if status == "ready": _takeover_offered = false

func report_client_replaced() -> void:
	_post_message({"type": "gamewave:client-replaced", "version": 1, "request_id": _accepted_request_id}, _accepted_origin)
