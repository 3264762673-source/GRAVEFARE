class_name NetSession
extends RefCounted

const CapabilityLaunch := preload("res://addons/gamewave_sdk/platform/contracts/common/capability_launch.gd")
const ConnectionCodec := preload("res://addons/gamewave_sdk/platform/protocol/codec/connection_codec.gd")
const ConnectionContext := preload("res://addons/gamewave_sdk/platform/contracts/connection/connection_context.gd")
const SdkResultScript := preload("res://addons/gamewave_sdk/platform/contracts/common/sdk_data_result.gd")

const STATE_DISCONNECTED := "disconnected"
const STATE_CONNECTABLE := "connectable"
const STATE_CONNECTING := "connecting"
const STATE_CONNECTED := "connected"
const STATE_ERROR := "error"
const STATE_TRANSPORT_CONNECTING := "transport_connecting"
const STATE_TRANSPORT_CONNECTED := "transport_connected"
const WEBSOCKET_TRANSPORT_PATH := "res://addons/gamewave_sdk/platform/transport/websocket/websocket_transport.gd"
## Transport selection only honors explicit declarations: the grant's signaling/endpoint
## descriptors or caller options, never URL schemes, so webrtc/enet cannot be shadowed
## by a ws-looking address.
const TRANSPORT_KIND_RAW_WEBSOCKET := "raw_websocket"
const TRANSPORT_KIND_WEBRTC := "webrtc"
const TRANSPORT_KIND_ENET := "enet"
const SUPPORTED_TRANSPORT_KINDS := [TRANSPORT_KIND_RAW_WEBSOCKET, TRANSPORT_KIND_WEBRTC, TRANSPORT_KIND_ENET]
const WEBSOCKET_ENDPOINT_SCHEMES := ["ws", "wss"]
const ENET_ENDPOINT_SCHEME := "udp"
## Grant capabilities are declared with release transport names, while the SDK
## routes by transport kind. Keeping the mapping in one place lets a client
## declare an ordered preference list and still reject a grant that hands back
## something it never asked for.
const CAPABILITIES_BY_TRANSPORT_KIND := {
	TRANSPORT_KIND_RAW_WEBSOCKET: ["ws", "wss"],
	TRANSPORT_KIND_WEBRTC: ["webrtc"],
	TRANSPORT_KIND_ENET: ["udp"],
}
const TRANSPORT_KIND_BY_SCRIPT_SUFFIX := {
	"/webrtc_transport.gd": TRANSPORT_KIND_WEBRTC,
	"/enet_transport.gd": TRANSPORT_KIND_ENET,
}
## Optional signaling descriptor (the grant's signaling field): a signaling address
## must not masquerade as the gameplay data endpoint.
const SIGNALING_MODE_LOBBY_WS := "lobby_ws"
const SIGNALING_VERSION := "1"

signal state_changed(state: String)
signal snapshot_received(snapshot: Dictionary)
signal transport_ready(result: SdkDataResult)
signal transport_failed(result: SdkDataResult)
signal packet_received(packet: PackedByteArray)

class TransportOperation extends "res://addons/gamewave_sdk/platform/contracts/common/pending_request.gd":
	pass

var transport: Variant
var state := STATE_DISCONNECTED
var session_id := ""
var player_id := ""
var ticket: JoinTicket
var connection_context: ConnectionContext
var last_snapshot: Dictionary = {}
var _transport_result: SdkDataResult
var transport_result: SdkDataResult:
	get: return _transport_result.copy() if _transport_result != null else null
	set(value): _transport_result = value.copy() if value != null else null

var _raw_transport: Node
var _transport_generation := 0
var _transport_operation: TransportOperation
## Remember validation failures so callers ignoring prepare_connection() cannot
## reuse a previous grant through connect_transport().
var _prepare_error: SdkDataResult

func _init(transport_value: Variant = null) -> void:
	transport = transport_value

func set_transport(transport_value: Variant) -> void:
	transport = transport_value

func prepare_connection(session_value: String, player_value: String, connection_result: SdkDataResult) -> SdkDataResult:
	_prepare_error = null
	if not connection_result.ok:
		return _remember_prepare_error(connection_result)
	var decoded := ConnectionCodec.decode_context(connection_result.data, session_value, player_value)
	if not decoded.ok:
		return _remember_prepare_error(_set_error(str(decoded.error.code), str(decoded.error.message)))
	var data: ConnectionContext = decoded.data
	var same_grant := session_id == session_value and player_id == player_value and connection_context != null and connection_context.same_grant(data)
	if not same_grant:
		close_transport("grant_changed")
	if data.ticket_state.to_upper() in ["CONNECTED", "CONSUMED", "USED"] or data.consumed or data.join_ticket.consumed:
		return _remember_prepare_error(_set_error("JOIN_TICKET_CONSUMED", "JoinTicket has already been consumed"))
	if not data.join_ticket.expires_at.is_empty():
		var prepare_expiry := _ticket_expiry(data.join_ticket.expires_at)
		if prepare_expiry > 0.0 and prepare_expiry <= Time.get_unix_time_from_system():
			return _remember_prepare_error(SdkResultScript.failure("JOIN_TICKET_EXPIRED", "JoinTicket has expired. Request a new valid ticket", 409))
	if same_grant and state in [STATE_TRANSPORT_CONNECTING, STATE_TRANSPORT_CONNECTED]:
		return SdkResultScript.success({"status": state, "session_id": session_id,
			"lifecycle_generation": data.lifecycle_generation,
			"connection_attempt_id": data.connection_attempt_id,
			"ticket_generation": data.ticket_generation})
	session_id = session_value
	player_id = player_value
	ticket = data.join_ticket
	connection_context = data
	_set_state(STATE_CONNECTABLE)
	return SdkResultScript.success({
		"status": "connectable",
		"session_id": session_id,
		"player_id": player_id,
		"client_endpoint": data.client_endpoint.to_wire() if data.client_endpoint != null else {},
		"connection_attempt_id": data.connection_attempt_id,
		"lifecycle_generation": data.lifecycle_generation,
		"ticket_generation": data.ticket_generation,
	})

func connect_transport(owner: Node, options: Dictionary = {}) -> SdkDataResult:
	if _prepare_error != null:
		var rejected := _prepare_error
		_prepare_error = null
		return _transport_error(rejected)
	if state == STATE_TRANSPORT_CONNECTED and is_instance_valid(_raw_transport):
		return transport_result
	if _transport_operation != null:
		var pending_operation := _transport_operation
		await pending_operation.finished
		return pending_operation.result
	var transport_kind := resolve_transport_kind(options)
	if not SUPPORTED_TRANSPORT_KINDS.has(transport_kind):
		return _transport_error(SdkResultScript.failure("TRANSPORT_KIND_UNSUPPORTED", "Connection grant does not declare a supported transport_kind", 422))
	var capability_check := _validate_granted_capability(transport_kind, options)
	if not capability_check.ok:
		return _transport_error(capability_check)
	var validation := _validate_transport_context(transport_kind)
	if not validation.ok:
		return _transport_error(validation)
	if not is_instance_valid(owner) or not owner.is_inside_tree():
		return _transport_error(SdkResultScript.failure("TRANSPORT_OWNER_REQUIRED", "Transport nodes must be attached to a running scene node"))
	var script_result := _transport_script(transport_kind, options)
	if not script_result.ok:
		return _transport_error(script_result)
	var transport_script: Script = script_result.data.get("script")
	var endpoint: ConnectionEndpoint = validation.data.endpoint
	var transport_options: Dictionary = _connect_options(transport_kind, endpoint, options)
	if transport_kind == TRANSPORT_KIND_WEBRTC:
		var signaling := _apply_webrtc_signaling(transport_options)
		if not signaling.ok:
			return _transport_error(signaling)
		transport_options = signaling.data.get("options", transport_options)
	close_transport("transport_retry")
	var generation := _transport_generation
	var operation := TransportOperation.new()
	_transport_operation = operation
	_raw_transport = transport_script.new()
	_raw_transport.transport_connected.connect(_on_transport_connected.bind(generation))
	_raw_transport.connection_failed.connect(_on_transport_failed.bind(generation))
	_raw_transport.transport_disconnected.connect(_on_transport_disconnected.bind(generation))
	_raw_transport.packet_received.connect(_on_transport_packet.bind(generation))
	owner.add_child(_raw_transport)
	_set_state(STATE_TRANSPORT_CONNECTING)
	if generation != _transport_generation or not is_instance_valid(_raw_transport):
		return operation.result
	var error: Error = _raw_transport.connect_transport(transport_options)
	if error != OK and (operation.result == null):
		_on_transport_failed(&"TRANSPORT_CONNECT_FAILED", error, generation)
	if (operation.result == null):
		await operation.finished
	return operation.result

func send_reliable(packet: PackedByteArray) -> Error:
	if state != STATE_TRANSPORT_CONNECTED or not is_instance_valid(_raw_transport):
		return ERR_UNCONFIGURED
	return _raw_transport.send_reliable(packet)

func close_transport(reason: String = "game_exit") -> void:
	_transport_generation += 1
	transport_result = null
	var operation := _transport_operation
	_transport_operation = null
	_release_raw_transport(reason)
	if state in [STATE_TRANSPORT_CONNECTING, STATE_TRANSPORT_CONNECTED]:
		_set_state(STATE_CONNECTABLE if connection_context != null else STATE_DISCONNECTED)
	if operation != null:
		operation.complete(SdkResultScript.failure("TRANSPORT_CANCELLED", "Transport connection was cancelled", 409))

func _release_raw_transport(reason: String) -> void:
	var node := _raw_transport
	_raw_transport = null
	if is_instance_valid(node):
		node.disconnect_transport(reason)
		node.queue_free()

func _on_transport_connected(_peer_id: int, generation: int) -> void:
	if generation != _transport_generation or connection_context == null:
		return
	var endpoint: ConnectionEndpoint = connection_context.client_endpoint
	transport_result = SdkResultScript.success({"status": STATE_TRANSPORT_CONNECTED, "session_id": session_id,
		"connection_attempt_id": connection_context.connection_attempt_id,
		"lifecycle_generation": connection_context.lifecycle_generation,
		"ticket_generation": connection_context.ticket_generation,
		"transport": endpoint.transport if endpoint != null else "", "protocol_version": endpoint.protocol_version if endpoint != null else ""})
	var operation := _transport_operation
	_set_state(STATE_TRANSPORT_CONNECTED)
	if generation != _transport_generation:
		return
	var result := transport_result
	transport_ready.emit(result.copy())
	if generation != _transport_generation:
		return
	_transport_operation = null
	if operation != null:
		operation.complete(result)

func _on_transport_failed(code: StringName, error: Error, generation: int) -> void:
	if generation != _transport_generation:
		return
	var operation := _transport_operation
	_transport_operation = null
	_transport_generation += 1
	_release_raw_transport("transport_failed")
	# Carry the transport's own error code into the message: the raw Error enum is
	# just a number, so "Transport connection failed: 4" would otherwise hide which
	# contract (adapter, port range, ICE, runtime availability) rejected the attempt.
	var result := _transport_error(SdkResultScript.failure(str(code), "Transport connection failed: %s (%s)" % [error, code], 502))
	if operation != null:
		operation.complete(result)

func _on_transport_disconnected(_reason: String, generation: int) -> void:
	_on_transport_failed(&"TRANSPORT_DISCONNECTED", ERR_CONNECTION_ERROR, generation)

func _on_transport_packet(packet: PackedByteArray, _peer_id: int, _delivery: StringName, _channel: int, generation: int) -> void:
	if generation == _transport_generation and state == STATE_TRANSPORT_CONNECTED:
		packet_received.emit(packet)

func _transport_error(result: SdkDataResult) -> SdkDataResult:
	transport_result = null
	_set_state(STATE_ERROR)
	transport_failed.emit(result.copy())
	return result

## resolve_transport_kind priority: caller options → the grant's signaling descriptor →
## the grant's endpoint descriptor → the legacy grant's transport=ws|wss field (an explicit
## field, not a URL guess). Returns an empty string when none is present; the caller reports
## TRANSPORT_KIND_UNSUPPORTED instead of guessing a fallback.
func resolve_transport_kind(options: Dictionary = {}) -> String:
	var explicit := _normalize_transport_kind(options.get("transport_kind", ""))
	if explicit != "":
		return transport_kind_for_capability(explicit)
	if connection_context == null: return ""
	var signaling: Variant = connection_context.signaling
	if signaling is Dictionary:
		var signaling_kind := _normalize_transport_kind(signaling.get("transport_kind", ""))
		if signaling_kind != "":
			return signaling_kind
	var endpoint := _transport_endpoint()
	var declared_kind := endpoint.kind() if endpoint != null else ""
	if declared_kind != "":
		return declared_kind
	return ""

## Share grant validation and endpoint selection with the managed Godot RPC peer.
## This does not connect the raw-message transport.
func multiplayer_peer_options(options: Dictionary = {}) -> SdkDataResult:
	var kind := resolve_transport_kind(options)
	if not SUPPORTED_TRANSPORT_KINDS.has(kind):
		return SdkResultScript.failure("TRANSPORT_KIND_UNSUPPORTED", "Connection grant does not declare a supported transport_kind", 422)
	var capability := _validate_granted_capability(kind, options)
	if not capability.ok:
		return capability
	var endpoint := _validate_transport_context(kind)
	if not endpoint.ok:
		return endpoint
	var transport_options := _connect_options(kind, endpoint.data.endpoint, options)
	# The managed MultiplayerPeer path must resolve exactly the same signaling
	# contract as the raw transport path. Returning unresolved options here made
	# WebRTC fail later inside the transport.
	var has_signaling_adapter := transport_options.get("signaling_adapter") is Object \
		or transport_options.get("signaling_adapter_factory") is Callable
	if kind == TRANSPORT_KIND_WEBRTC and (has_signaling_adapter or bool(options.get("require_signaling_adapter", false))):
		var signaling := _apply_webrtc_signaling(transport_options)
		if not signaling.ok:
			return signaling
		transport_options = signaling.data.get("options", transport_options)
	return SdkResultScript.success({"transport_kind": kind, "options": transport_options})

func _normalize_transport_kind(value: Variant) -> String:
	return ConnectionCodec.normalize_transport_kind(str(value))


## Backend endpoint descriptors use release capabilities (udp/ws/wss), while
## NetSession uses implementation kinds (enet/raw_websocket). Keep the mapping
## at this boundary so the wire contract remains independent of SDK internals.
static func transport_kind_for_capability(value: String) -> String:
	match value.strip_edges().to_lower():
		"udp", "enet":
			return TRANSPORT_KIND_ENET
		"ws", "wss", "raw_websocket":
			return TRANSPORT_KIND_RAW_WEBSOCKET
		"webrtc":
			return TRANSPORT_KIND_WEBRTC
		_:
			return value.strip_edges().to_lower()


## webrtc/enet transport implementations are injected by the caller; platform_sdk does not
## depend on upper-layer addons.
func _transport_script(transport_kind: String, options: Dictionary) -> SdkDataResult:
	if transport_kind != TRANSPORT_KIND_RAW_WEBSOCKET:
		var injected := _injected_transport_script(transport_kind, options)
		if not (injected is Script):
			return SdkResultScript.failure("TRANSPORT_SCRIPT_REQUIRED", "%s transport requires the caller to inject transport_script" % transport_kind, 422)
		var script_kind := transport_kind_for_script(injected)
		# A known script that belongs to another transport would silently run the
		# wrong protocol (a WebRTC script driven with ENet options still reports a
		# successful connect), so it is rejected instead. Unknown scripts stay
		# allowed because they may be custom transports.
		if script_kind != "" and script_kind != transport_kind:
			return SdkResultScript.failure("TRANSPORT_SCRIPT_MISMATCH",
				"%s transport cannot use the %s transport script" % [transport_kind, script_kind], 422)
		return SdkResultScript.success({"script": injected})
	if not ResourceLoader.exists(WEBSOCKET_TRANSPORT_PATH):
		return SdkResultScript.failure("WEBSOCKET_TRANSPORT_UNAVAILABLE", "Platform SDK WebSocketTransport module is unavailable")
	var script := load(WEBSOCKET_TRANSPORT_PATH) as Script
	if script == null:
		return SdkResultScript.failure("WEBSOCKET_TRANSPORT_UNAVAILABLE", "Platform SDK WebSocketTransport module is unavailable")
	return SdkResultScript.success({"script": script})


## Per-kind script map wins over the single transport_script so one client can
## declare several capabilities and still get the matching implementation.
func _injected_transport_script(transport_kind: String, options: Dictionary) -> Variant:
	var scripts: Variant = options.get("transport_scripts", {})
	if scripts is Dictionary and scripts.has(transport_kind):
		return scripts[transport_kind]
	return options.get("transport_script", null)


## Resolve the transport kind a transport script implements, or "" when the
## script is not one of the built-in transports.
static func transport_kind_for_script(script: Script) -> String:
	if script == null:
		return ""
	var path := str(script.resource_path).to_lower()
	for suffix in TRANSPORT_KIND_BY_SCRIPT_SUFFIX:
		if path.ends_with(suffix):
			return TRANSPORT_KIND_BY_SCRIPT_SUFFIX[suffix]
	return ""


## Ordered client capabilities for the grant request. The declaration decides
## which transports the client is willing to accept; the server picks one.
func declared_capabilities(options: Dictionary = {}) -> Array:
	var declared: Variant = options.get("supported_transports", [])
	var capabilities: Array = []
	if declared is Array:
		for capability in declared:
			var normalized := str(capability).strip_edges().to_lower()
			if normalized != "" and not capabilities.has(normalized):
				capabilities.append(normalized)
	return capabilities


## A grant must hand back a transport the client declared. An empty declaration
## means the caller never constrained the client (manual net_session use), so the
## guard only applies when capabilities were declared.
func _validate_granted_capability(transport_kind: String, options: Dictionary) -> SdkDataResult:
	var declared := declared_capabilities(options)
	if declared.is_empty():
		return SdkResultScript.success({})
	var accepted: Array = CAPABILITIES_BY_TRANSPORT_KIND.get(transport_kind, [])
	for capability in accepted:
		if declared.has(capability):
			return SdkResultScript.success({})
	return SdkResultScript.failure("TRANSPORT_NOT_DECLARED",
		"Connection grant selected %s but the client declared %s" % [transport_kind, ", ".join(declared)], 422)


## Only raw_websocket uses the ws/wss endpoint; other kinds hand their options to the
## injected transport and refuse to reuse the ws/wss gameplay endpoint as a signaling address.
func _connect_options(transport_kind: String, endpoint: ConnectionEndpoint, options: Dictionary) -> Dictionary:
	if transport_kind == TRANSPORT_KIND_RAW_WEBSOCKET:
		return {"url": endpoint.url,
			"connect_timeout": float(options.get("connect_timeout", 10.0)),
			"require_secure_transport": bool(options.get("require_secure_transport", false))}
	var transport_options: Variant = options.get("transport_options", {})
	var merged: Dictionary = transport_options.duplicate(true) if transport_options is Dictionary else {}
	# Both shapes are in use, so both are accepted: a dedicated server configures
	# transport_options.<kind> (MultiTransportServer reads that map per kind), while
	# a client may pass one flat map. The per-kind entry is the more specific one,
	# so its keys win, and the nested entry is left in place because the transport
	# ignores options it does not know.
	if merged.get(transport_kind) is Dictionary:
		var per_kind: Dictionary = merged[transport_kind]
		for key in per_kind:
			merged[key] = per_kind[key]
	if transport_kind == TRANSPORT_KIND_ENET:
		var parsed := _parse_enet_endpoint(str(endpoint.url))
		# The grant endpoint is authoritative. Caller options may tune ENet, but
		# cannot redirect a client to a different host or port.
		merged["address"] = parsed.get("address", "")
		merged["port"] = int(parsed.get("port", 0))
		if CapabilityLaunch.view() != null:
			merged["_connection_ref"] = connection_context.connection_attempt_id
	if transport_kind == TRANSPORT_KIND_WEBRTC:
		var signaling: Variant = endpoint.signaling if not endpoint.signaling.is_empty() else connection_context.signaling
		if signaling is Dictionary and not signaling.is_empty():
			merged["signaling_descriptor"] = signaling.duplicate(true)
		var ice: Variant = connection_context.ice
		if ice is Dictionary and not ice.is_empty():
			merged["ice_descriptor"] = ice.duplicate(true)
	if not merged.has("connect_timeout"):
		merged["connect_timeout"] = float(options.get("connect_timeout", 10.0))
	return merged


## WebRTC signaling is business protocol, so platform_sdk never picks an adapter
## nor invents a wire format. The caller injects transport_options.signaling_adapter,
## or registers a transport_options.signaling_adapter_factory Callable that receives
## the grant context and returns the adapter. NetSession then fills the grant-scoped
## options that every platform adapter shares, so a caller does not have to re-plumb
## values NetSession already holds, and a missing adapter fails here with a named
## code instead of surfacing as the transport's opaque "Transport connection failed: N".
func _apply_webrtc_signaling(transport_options: Dictionary) -> SdkDataResult:
	var resolved: Dictionary = transport_options.duplicate(true)
	var adapter: Variant = resolved.get("signaling_adapter")
	var factory: Variant = resolved.get("signaling_adapter_factory")
	if not _is_signaling_adapter(adapter) and factory is Callable:
		adapter = factory.call(_signaling_factory_context())
		resolved["signaling_adapter"] = adapter
	if not _is_signaling_adapter(adapter):
		return SdkResultScript.failure("INVALID_SIGNALING_ADAPTER",
			"WebRTC requires transport_options.signaling_adapter or transport_options.signaling_adapter_factory; platform_sdk does not choose a signaling wire format", 422)
	var configured: Variant = resolved.get("signaling_options")
	var signaling_options: Dictionary = configured.duplicate(true) if configured is Dictionary else {}
	var defaults := _grant_signaling_options()
	for key in defaults:
		if not signaling_options.has(key) or str(signaling_options[key]).strip_edges() == "":
			signaling_options[key] = defaults[key]
	resolved["signaling_options"] = signaling_options
	return SdkResultScript.success({"options": resolved})


## Duck-typed adapter contract, so platform_sdk keeps its "no upper-layer addon
## dependency" rule while still rejecting an object that only looks like one.
func _is_signaling_adapter(candidate: Variant) -> bool:
	return candidate is Object and candidate.has_method("acquire") \
		and candidate.has_method("validate_options") and candidate.has_method("start")


## Handed only to a trusted signaling adapter factory. Excludes the JoinTicket.
## Signaling/ICE descriptors can contain scoped credentials; keep this context
## inside the adapter boundary and never forward it to gameplay UI.
func _signaling_factory_context() -> Dictionary:
	var signaling: Variant = connection_context.signaling
	var ice: Variant = connection_context.ice
	return {
		"session_id": session_id,
		"game_session_id": str(connection_context.game_session_id),
		"player_id": player_id,
		"connection_attempt_id": str(connection_context.connection_attempt_id),
		"connection_grant_id": str(connection_context.connection_grant_id),
		"client_endpoint": _transport_endpoint(TRANSPORT_KIND_WEBRTC).to_wire(),
		"signaling": signaling.duplicate(true) if signaling is Dictionary else {},
		"ice": ice.duplicate(true) if ice is Dictionary else {},
	}


## Grant-scoped values the platform signaling adapters share. Only values NetSession
## actually holds are offered, and the caller wins, so an adapter that expects a
## different key layout is unaffected.
func _grant_signaling_options() -> Dictionary:
	var defaults: Dictionary = {}
	var session := str(connection_context.game_session_id).strip_edges()
	if session != "":
		defaults["game_session_id"] = session
	var attempt := str(connection_context.connection_attempt_id).strip_edges()
	if attempt != "":
		defaults["connection_attempt_id"] = attempt
	var grant := str(connection_context.connection_grant_id).strip_edges()
	if grant != "":
		defaults["connection_grant_id"] = grant
	return defaults


func _transport_endpoint(requested_kind: String = "") -> ConnectionEndpoint:
	if connection_context == null: return null
	var requested := requested_kind
	if requested == "":
		var signaling: Variant = connection_context.signaling
		if signaling is Dictionary:
			requested = str(signaling.get("transport_kind", ""))
	return connection_context.endpoint(ConnectionCodec.normalize_transport_kind(requested))


func _validate_transport_context(transport_kind: String = TRANSPORT_KIND_RAW_WEBSOCKET) -> SdkDataResult:
	if connection_context == null or not connection_context.is_complete() or session_id == "" or player_id == "":
		return SdkResultScript.failure("CONNECTION_CONTEXT_INVALID", "Connection context is missing or has conflicting managed identity/generations")
	if connection_context.player_id != player_id:
		return SdkResultScript.failure("CONNECTION_CONTEXT_INVALID", "Connection context player identity does not match")
	if connection_context.game_session_id != session_id:
		return SdkResultScript.failure("CONNECTION_CONTEXT_INVALID", "Connection context session ID does not match")
	if ticket == null or ticket.token.is_empty() or ticket.ticket_id.is_empty() or ticket.to_wire() != connection_context.join_ticket.to_wire():
		return SdkResultScript.failure("INVALID_JOIN_TICKET", "Connection requires a complete JoinTicket")
	if connection_context.ticket_state.to_upper() in ["CONNECTED", "CONSUMED", "USED"] or connection_context.consumed or ticket.consumed:
		return SdkResultScript.failure("JOIN_TICKET_CONSUMED", "JoinTicket has already been consumed", 409)
	var expires := _ticket_expiry(ticket.expires_at)
	if expires <= 0.0:
		return SdkResultScript.failure("INVALID_JOIN_TICKET", "JoinTicket expires_at must be a valid RFC3339 timestamp")
	if expires <= Time.get_unix_time_from_system():
		return SdkResultScript.failure("JOIN_TICKET_EXPIRED", "JoinTicket has expired. Request a new valid ticket", 409)
	var endpoint := _transport_endpoint(transport_kind)
	if endpoint == null or ConnectionEndpoint.from_wire(endpoint.to_wire()) == null or endpoint.kind() != transport_kind:
		return SdkResultScript.failure("TRANSPORT_ENDPOINT_INVALID", "Connection endpoint format is invalid")
	if transport_kind != TRANSPORT_KIND_RAW_WEBSOCKET:
		if str(endpoint.transport) in WEBSOCKET_ENDPOINT_SCHEMES:
			return SdkResultScript.failure("TRANSPORT_ENDPOINT_INVALID", "webrtc/enet transports must not reuse the ws/wss gameplay endpoint")
		if transport_kind == TRANSPORT_KIND_ENET:
			var parsed := _parse_enet_endpoint(str(endpoint.url))
			if parsed.is_empty() or str(endpoint.transport).strip_edges().to_lower() != ENET_ENDPOINT_SCHEME:
				return SdkResultScript.failure("TRANSPORT_ENDPOINT_INVALID", "ENet endpoint must use udp://host:port")
			if str(endpoint.protocol_version) != "1":
				return SdkResultScript.failure("TRANSPORT_PROTOCOL_UNSUPPORTED", "Current ENet transport only accepts protocol version 1", 422)
		for signaling in [connection_context.signaling, endpoint.signaling]:
			if signaling is Dictionary and not signaling.is_empty():
				if str(signaling.get("mode", "")) != SIGNALING_MODE_LOBBY_WS:
					return SdkResultScript.failure("SIGNALING_DESCRIPTOR_UNSUPPORTED", "Only the lobby_ws signaling mode is supported", 422)
				if str(signaling.get("version", "")) != SIGNALING_VERSION:
					return SdkResultScript.failure("SIGNALING_VERSION_UNSUPPORTED", "The signaling descriptor version is not supported", 422)
		return SdkResultScript.success({"endpoint": endpoint})
	var protocol := str(endpoint.transport)
	if protocol not in WEBSOCKET_ENDPOINT_SCHEMES or not str(endpoint.url).begins_with("%s://" % protocol):
		return SdkResultScript.failure("TRANSPORT_ENDPOINT_INVALID", "Connection endpoint must use the matching ws or wss scheme")
	if str(endpoint.protocol_version) != "1":
		return SdkResultScript.failure("TRANSPORT_PROTOCOL_UNSUPPORTED", "Current transport only accepts protocol version 1", 422)
	return SdkResultScript.success({"endpoint": endpoint})

func _parse_enet_endpoint(value: String) -> Dictionary:
	var matcher := RegEx.new()
	matcher.compile("^udp://(\\[[^\\]]+\\]|[^:]+):(\\d+)$")
	var match := matcher.search(value.strip_edges())
	if match == null:
		return {}
	var address := match.get_string(1)
	if address.begins_with("[") and address.ends_with("]"):
		address = address.substr(1, address.length() - 2)
	var port := int(match.get_string(2))
	if address.is_empty() or port < 1 or port > 65535:
		return {}
	return {"address": address, "port": port}

func _ticket_expiry(value: String) -> float:
	return ConnectionCodec.ticket_expiry(value)

func connect_session(session_value: String, player_value: String, ticket_result: SdkDataResult) -> SdkDataResult:
	if state == STATE_CONNECTED and session_id == session_value and player_id == player_value:
		return SdkResultScript.success({
			"status": "already_connected",
			"session_id": session_id,
		})
	if not ticket_result.ok:
		return ticket_result
	var ticket_data := JoinTicket.from_wire(ticket_result.data)
	if ticket_data == null:
		return _set_error("INVALID_TICKET", "Realtime session requires a valid connection ticket")
	if transport == null or not (transport is Object) or not transport.has_method("connect_session"):
		return _set_error("GAMEPLAY_TRANSPORT_UNSUPPORTED", "The current SDK has not implemented GameServer gameplay transport yet")
	if state != STATE_DISCONNECTED and session_id != "" and (session_id != session_value or player_id != player_value):
		var close_result: SdkDataResult = await disconnect_session("session_switch")
		if not close_result.ok:
			return close_result

	session_id = session_value
	player_id = player_value
	ticket = ticket_data
	_set_state(STATE_CONNECTING)
	var result: SdkDataResult = await _invoke_transport("connect_session", [session_id, player_id, SdkResultScript.success(ticket.to_wire())])
	if not result.ok:
		_set_state(STATE_ERROR)
		return result
	_set_state(STATE_CONNECTED)
	return _with_data(result, {
		"session_id": session_id,
		"player_id": player_id,
		"status": "connected",
	})

func send_input(input_frame: Dictionary) -> SdkDataResult:
	if state in [STATE_TRANSPORT_CONNECTING, STATE_TRANSPORT_CONNECTED]:
		return SdkResultScript.failure("GAMEPLAY_TRANSPORT_UNSUPPORTED", "Raw WebSocket has not completed the gameplay protocol handshake")
	if state == STATE_CONNECTABLE and (transport == null or not (transport is Object) or not transport.has_method("send_input")):
		return SdkResultScript.failure("GAMEPLAY_TRANSPORT_UNSUPPORTED", "The current multiplayer-service does not provide a client gameplay input protocol")
	if state != STATE_CONNECTED:
		return SdkResultScript.failure("NET_SESSION_NOT_CONNECTED", "Realtime session is not connected")
	var result: SdkDataResult = await _invoke_transport("send_input", [session_id, player_id, input_frame])
	if result.ok:
		_apply_snapshot(result)
	return result

func fetch_snapshot() -> SdkDataResult:
	if state in [STATE_TRANSPORT_CONNECTING, STATE_TRANSPORT_CONNECTED]:
		return SdkResultScript.failure("GAMEPLAY_TRANSPORT_UNSUPPORTED", "Raw WebSocket does not provide a gameplay snapshot protocol yet")
	if state == STATE_CONNECTABLE and (transport == null or not (transport is Object) or not transport.has_method("fetch_snapshot")):
		return SdkResultScript.failure("GAMEPLAY_TRANSPORT_UNSUPPORTED", "The current multiplayer-service does not provide a client Snapshot protocol")
	if state != STATE_CONNECTED:
		return SdkResultScript.failure("NET_SESSION_NOT_CONNECTED", "Realtime session is not connected")
	var result: SdkDataResult = await _invoke_transport("fetch_snapshot", [session_id])
	if result.ok:
		_apply_snapshot(result)
	return result

func disconnect_session(reason: String = "game_exit") -> SdkDataResult:
	_prepare_error = null
	close_transport(reason)
	var already_disconnected := state == STATE_DISCONNECTED
	var previous_session := session_id
	var previous_transport: Variant = transport
	# Release the local session first; remote close completion must not overwrite the next game connection state.
	session_id = ""
	player_id = ""
	ticket = null
	connection_context = null
	last_snapshot = {}
	_set_state(STATE_DISCONNECTED)
	if already_disconnected:
		return SdkResultScript.success({"status": "already_disconnected"})
	if is_instance_valid(previous_transport) and previous_transport.has_method("close_session"):
		return SdkResultScript.normalize(await previous_transport.close_session(previous_session, reason))
	return SdkResultScript.success({"status": "disconnected", "session_id": previous_session})

func _invoke_transport(method_name: String, args: Array) -> SdkDataResult:
	var value: Variant = await transport.callv(method_name, args)
	return SdkResultScript.normalize(value)

func _apply_snapshot(result: SdkDataResult) -> void:
	var data: Variant = result.data
	if not (data is Dictionary):
		return
	last_snapshot = data.duplicate(true)
	snapshot_received.emit(last_snapshot)

func _set_state(next_state: String) -> void:
	if state == next_state:
		return
	state = next_state
	state_changed.emit(state)

func _set_error(code: String, message: String) -> SdkDataResult:
	_set_state(STATE_ERROR)
	return SdkResultScript.failure(code, message)

func _remember_prepare_error(result: SdkDataResult) -> SdkDataResult:
	# Release old material immediately; ignored failures cannot reuse stale authority.
	close_transport("prepare_failed")
	session_id = ""
	player_id = ""
	ticket = null
	connection_context = null
	last_snapshot = {}
	_prepare_error = result.copy()
	return result

func _with_data(result: SdkDataResult, data: Dictionary) -> SdkDataResult:
	var updated := result.copy()
	updated.data = data
	return updated
