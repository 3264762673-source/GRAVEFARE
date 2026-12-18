class_name ConnectPlan
extends RefCounted

const AgentContract := preload("res://addons/gamewave_sdk/platform/contracts/common/agent_contract.gd")
const TransportKind := preload("res://addons/gamewave_sdk/platform/contracts/common/transport_kind.gd")
const Fields := preload("res://addons/gamewave_sdk/platform/contracts/common/wire_fields.gd")

const STATE_PREPARED := "prepared"
const STATE_CONNECTABLE := "connectable"
const STATE_TRANSPORT_CONNECTING := "transport_connecting"
const STATE_TRANSPORT_READY := "transport_ready"
const STATE_ADMISSION_PENDING := "admission_pending"
const STATE_ADMITTED := "admitted"
const STATE_RECONNECTING := "reconnecting"
const STATE_REPLAN_REQUIRED := "replan_required"
const STATE_EXPIRED := "expired"
const STATE_INVALIDATED := "invalidated"
const STATE_CLOSED := "closed"
const STATE_FAILED := "failed"

const REDACTED := "[redacted]"
const NETWORK_URI_SCHEMES := ["ws:", "wss:", "turn:", "turns:", "stun:", "stuns:"]
const SECRET_KEY_PARTS := [
	"token",
	"ticket",
	"secret",
	"password",
	"credential",
	"authorization",
	"socket_ticket",
	"signaling_token",
]

class Handle extends RefCounted:
	var connection_id: String = ""
	var game_session_id: String = ""
	var connection_attempt_id: String = ""
	var connection_grant_id: String = ""
	var player_session_id: String = ""
	var runtime_id: String = ""
	func to_wire() -> Dictionary:
		var wire := {}
		if not connection_id.is_empty(): wire["connection_id"] = connection_id
		if not game_session_id.is_empty(): wire["game_session_id"] = game_session_id
		if not connection_attempt_id.is_empty(): wire["connection_attempt_id"] = connection_attempt_id
		if not connection_grant_id.is_empty(): wire["connection_grant_id"] = connection_grant_id
		if not player_session_id.is_empty(): wire["player_session_id"] = player_session_id
		if not runtime_id.is_empty(): wire["runtime_id"] = runtime_id
		return wire
	func copy() -> Handle:
		var value := Handle.new()
		value.connection_id = connection_id
		value.game_session_id = game_session_id
		value.connection_attempt_id = connection_attempt_id
		value.connection_grant_id = connection_grant_id
		value.player_session_id = player_session_id
		value.runtime_id = runtime_id
		return value

class Metadata extends RefCounted:
	var game_session_id: String = ""
	var player_id: String = ""
	var transport_kind: String = ""
	var protocol_version: String = ""
	var ticket_state: String = ""
	var runtime_generation: String = ""
	func to_wire() -> Dictionary:
		var wire := {}
		if not game_session_id.is_empty(): wire["game_session_id"] = game_session_id
		if not player_id.is_empty(): wire["player_id"] = player_id
		if not transport_kind.is_empty(): wire["transport_kind"] = transport_kind
		if not protocol_version.is_empty(): wire["protocol_version"] = protocol_version
		if not ticket_state.is_empty(): wire["ticket_state"] = ticket_state
		if not runtime_generation.is_empty(): wire["runtime_generation"] = runtime_generation
		return wire
	func copy() -> Metadata:
		var value := Metadata.new()
		value.game_session_id = game_session_id
		value.player_id = player_id
		value.transport_kind = transport_kind
		value.protocol_version = protocol_version
		value.ticket_state = ticket_state
		value.runtime_generation = runtime_generation
		return value

class CredentialSummary extends RefCounted:
	var available: bool = false
	var credential_class: String = ""
	var single_use: bool = false
	var token_redacted: bool = false
	var consumer: String = ""
	var ticket_id: String = ""
	var generation: String = ""
	var expiry_bucket: String = ""
	var mode: String = ""
	var version: String = ""
	var transport_kind: String = ""
	func to_wire() -> Dictionary:
		var wire := {}
		wire["available"] = available
		if not credential_class.is_empty(): wire["credential_class"] = credential_class
		wire["single_use"] = single_use
		wire["token_redacted"] = token_redacted
		if not consumer.is_empty(): wire["consumer"] = consumer
		if not ticket_id.is_empty(): wire["ticket_id"] = ticket_id
		if not generation.is_empty(): wire["generation"] = generation
		if not expiry_bucket.is_empty(): wire["expiry_bucket"] = expiry_bucket
		if not mode.is_empty(): wire["mode"] = mode
		if not version.is_empty(): wire["version"] = version
		if not transport_kind.is_empty(): wire["transport_kind"] = transport_kind
		return wire
	func copy() -> CredentialSummary:
		var value := CredentialSummary.new()
		value.available = available
		value.credential_class = credential_class
		value.single_use = single_use
		value.token_redacted = token_redacted
		value.consumer = consumer
		value.ticket_id = ticket_id
		value.generation = generation
		value.expiry_bucket = expiry_bucket
		value.mode = mode
		value.version = version
		value.transport_kind = transport_kind
		return value

class Credentials extends RefCounted:
	var join_ticket: CredentialSummary = CredentialSummary.new()
	var signaling_capability: CredentialSummary
	func to_wire() -> Dictionary:
		var wire := {"join_ticket": join_ticket.to_wire()}
		if signaling_capability != null: wire["signaling_capability"] = signaling_capability.to_wire()
		return wire
	func copy() -> Credentials:
		var value := Credentials.new()
		value.join_ticket = join_ticket.copy()
		value.signaling_capability = signaling_capability.copy() if signaling_capability != null else null
		return value

## Capability documents are extensible, recursively redacted JSON diagnostics.
## They are not executable transport configuration or credential material.
class NetworkCapability extends RefCounted:
	var client_endpoint: Dictionary = {}
	var endpoints: Array = []
	var signaling: Dictionary = {}
	var ice: Dictionary = {}
	var ice_servers: Array = []
	func to_wire() -> Dictionary:
		var wire := {}
		if not client_endpoint.is_empty(): wire["client_endpoint"] = client_endpoint.duplicate(true)
		if not endpoints.is_empty(): wire["endpoints"] = endpoints.duplicate(true)
		if not signaling.is_empty(): wire["signaling"] = signaling.duplicate(true)
		if not ice.is_empty(): wire["ice"] = ice.duplicate(true)
		elif not ice_servers.is_empty(): wire["ice"] = ice_servers.duplicate(true)
		return wire
	func copy() -> NetworkCapability:
		var value := NetworkCapability.new()
		value.client_endpoint = client_endpoint.duplicate(true)
		value.endpoints = endpoints.duplicate(true)
		value.signaling = signaling.duplicate(true)
		value.ice = ice.duplicate(true)
		value.ice_servers = ice_servers.duplicate(true)
		return value

## A backend-specific fallback remains a redacted capability document.
class Fallback extends RefCounted:
	var metadata: Dictionary = {}
	var credentials: Dictionary = {}
	var network_capability: Dictionary = {}
	func to_wire() -> Dictionary:
		return {"metadata": metadata.duplicate(true), "credentials": credentials.duplicate(true),
			"network_capability": network_capability.duplicate(true)}
	func copy() -> Fallback:
		var value := Fallback.new()
		value.metadata = metadata.duplicate(true)
		value.credentials = credentials.duplicate(true)
		value.network_capability = network_capability.duplicate(true)
		return value

var status: String = STATE_PREPARED
## -1 means the producer has not supplied an ordering revision.
var revision: int = -1
var handle: Handle = Handle.new()
var metadata: Metadata = Metadata.new()
var credentials: Credentials = Credentials.new()
var network_capability: NetworkCapability = NetworkCapability.new()
var fallback: Fallback

static func from_connection_result(result: SdkDataResult, options: Dictionary = {}) -> SdkConnectPlanResult:
	if result == null:
		return SdkConnectPlanResult.failure("RESULT_INVALID", "Connection result is absent", 502)
	if not result.ok:
		return SdkConnectPlanResult.new(null, result.status_code, AgentContract.error(result))
	var data := result.data
	if not _valid_connection_material(data):
		return SdkConnectPlanResult.failure("RESULT_INVALID", "Connection result requires a session, endpoint and ticket descriptor or lifecycle state", 502)
	var plan := ConnectPlan.new()
	plan.handle = _handles(data)
	plan.metadata = _metadata(data, options)
	plan.credentials = _credentials(data)
	plan.status = _status_for(data, plan.credentials.join_ticket.available)
	plan.network_capability = _network_capability(data)
	plan.fallback = _fallback(data)
	return SdkConnectPlanResult.new(plan, result.status_code)

## A diagnostic projection requires scope and capability even before a usable
## ticket exists. Transport/admission owners validate executable grant material.
static func _valid_connection_material(data: Dictionary) -> bool:
	if not Fields.strings(data, ["game_session_id", "session_id", "ticket_state"]): return false
	if _game_session_id(data).strip_edges().is_empty(): return false
	if data.has("game_session_id") and data.has("session_id") and data.game_session_id != data.session_id: return false
	var endpoint := ConnectionEndpoint.from_wire(_endpoint(data))
	if endpoint == null or endpoint.kind().is_empty(): return false
	var has_ticket := false
	for field: String in ["ticket", "join_ticket"]:
		if not data.has(field): continue
		var raw: Variant = data[field]
		if not raw is Dictionary: return false
		if field == "ticket" and raw.has("ok"):
			var decoded := SdkDataResult.from_wire(raw)
			if not decoded.ok: return false
			raw = decoded.data
		if not Fields.strings(raw, ["token", "ticket_id", "expires_at"]): return false
		# An explicit empty token is the prepared diagnostic state.
		if not raw.has("token") or (not raw.token.is_empty() and raw.token.strip_edges().is_empty()): return false
		if raw.has("generation") and not Fields.unsigned(raw.generation): return false
		has_ticket = true
	return has_ticket or data.get("ticket_state", "").to_lower() in ["accepted", "connected", "expired", "invalidated", "cancelled", "closed"]

## Check mutable typed records before copying them at a public boundary.
func is_valid() -> bool:
	return status in [STATE_PREPARED, STATE_CONNECTABLE, STATE_TRANSPORT_CONNECTING,
		STATE_TRANSPORT_READY, STATE_ADMISSION_PENDING, STATE_ADMITTED, STATE_RECONNECTING,
		STATE_REPLAN_REQUIRED, STATE_EXPIRED, STATE_INVALIDATED, STATE_CLOSED, STATE_FAILED] \
		and revision >= -1 and handle != null and metadata != null \
		and credentials != null and credentials.join_ticket != null and network_capability != null

static func _status_for(data: Dictionary, ticket_available: bool) -> String:
	match _string(data.get("ticket_state", "")).to_lower():
		"accepted": return STATE_ADMISSION_PENDING
		"connected": return STATE_ADMITTED
		"expired": return STATE_EXPIRED
		"invalidated": return STATE_INVALIDATED
		"cancelled", "closed": return STATE_CLOSED
	return STATE_CONNECTABLE if ticket_available else STATE_PREPARED

func to_wire() -> Dictionary:
	var wire := {"status": status, "handle": handle.to_wire(), "metadata": metadata.to_wire(),
		"credentials": credentials.to_wire(), "network_capability": network_capability.to_wire()}
	if revision >= 0: wire["revision"] = revision
	if fallback != null: wire["fallback"] = fallback.to_wire()
	return wire

func copy() -> ConnectPlan:
	var plan := ConnectPlan.new()
	plan.status = status
	plan.revision = revision
	plan.handle = handle.copy()
	plan.metadata = metadata.copy()
	plan.credentials = credentials.copy()
	plan.network_capability = network_capability.copy()
	plan.fallback = fallback.copy() if fallback != null else null
	return plan

static func _handles(data: Dictionary) -> Handle:
	var handle := Handle.new()
	for field: String in ["connection_id", "connection_attempt_id", "connection_grant_id", "player_session_id", "runtime_id"]:
		handle.set(field, _string(data.get(field, "")))
	handle.game_session_id = _game_session_id(data)
	return handle

static func _metadata(data: Dictionary, options: Dictionary) -> Metadata:
	var endpoint := _endpoint(data)
	var metadata := Metadata.new()
	metadata.game_session_id = _game_session_id(data)
	metadata.player_id = _string(data.get("player_id", options.get("player_id", "")))
	metadata.transport_kind = _transport_kind(data)
	metadata.protocol_version = _string(endpoint.get("protocol_version", data.get("protocol_version", "")))
	metadata.ticket_state = _string(data.get("ticket_state", ""))
	metadata.runtime_generation = _string(data.get("runtime_generation", data.get("runtime_epoch", "")))
	return metadata

static func _credentials(data: Dictionary) -> Credentials:
	var output := Credentials.new()
	output.join_ticket = _join_ticket_info(data)
	var signaling: Variant = data.get("signaling", {})
	if signaling is Dictionary and _contains_secret(signaling):
		var summary := CredentialSummary.new()
		summary.available = true
		summary.credential_class = "signaling_capability"
		summary.token_redacted = true
		summary.consumer = "signaling_attach"
		summary.mode = _string(signaling.get("mode", ""))
		summary.version = _string(signaling.get("version", ""))
		summary.transport_kind = _string(signaling.get("transport_kind", ""))
		output.signaling_capability = summary
	return output

static func _join_ticket_info(data: Dictionary) -> CredentialSummary:
	var ticket := _join_ticket(data)
	var summary := CredentialSummary.new()
	summary.available = not _string(ticket.get("token", "")).is_empty()
	summary.credential_class = "join_ticket"
	summary.single_use = true
	summary.token_redacted = summary.available
	summary.consumer = "runtime_admission"
	summary.ticket_id = _string(ticket.get("ticket_id", ""))
	summary.generation = _string(ticket.get("generation", ""))
	summary.expiry_bucket = _expiry_bucket(_string(ticket.get("expires_at", "")))
	return summary

static func _network_capability(data: Dictionary) -> NetworkCapability:
	var output := NetworkCapability.new()
	output.client_endpoint = _sanitize_network_value(_endpoint(data))
	var endpoints: Variant = data.get("endpoints", [])
	if endpoints is Array: output.endpoints = _sanitize_network_value(endpoints)
	var signaling: Variant = data.get("signaling", {})
	if signaling is Dictionary: output.signaling = _sanitize_network_value(signaling)
	var ice: Variant = data.get("ice", {})
	if ice is Dictionary: output.ice = _sanitize_network_value(ice)
	elif ice is Array: output.ice_servers = _sanitize_network_value(ice)
	return output

static func _fallback(data: Dictionary) -> Fallback:
	var raw: Variant = data.get("fallback", {})
	if not raw is Dictionary or raw.is_empty(): return null
	var output := Fallback.new()
	if raw.has("metadata") or raw.has("credentials") or raw.has("network_capability"):
		output.metadata = _sanitize_network_value(raw.get("metadata", {})) if raw.get("metadata", {}) is Dictionary else {}
		output.credentials = _sanitize_network_value(raw.get("credentials", {})) if raw.get("credentials", {}) is Dictionary else {}
		output.network_capability = _sanitize_network_value(raw.get("network_capability", {})) if raw.get("network_capability", {}) is Dictionary else {}
	else:
		var network: Dictionary = raw.duplicate(true)
		network.erase("enabled")
		network.erase("transport")
		output.metadata = {"enabled": bool(raw.get("enabled", false)),
			"transport_kind": TransportKind.normalize(raw.get("transport", ""))}
		output.credentials = {"redacted": true} if _contains_secret(raw) else {}
		output.network_capability = _sanitize_network_value(network)
	return output

static func _join_ticket(data: Dictionary) -> Dictionary:
	var wrapped: Variant = data.get("ticket", {})
	if wrapped is Dictionary:
		if wrapped.has("data") and wrapped.get("data", {}) is Dictionary:
			return wrapped.get("data", {}).duplicate(true)
		if _string(wrapped.get("token", "")) != "":
			return wrapped.duplicate(true)
	var direct: Variant = data.get("join_ticket", {})
	if direct is Dictionary:
		return direct.duplicate(true)
	return {}

static func _endpoint(data: Dictionary) -> Dictionary:
	var endpoint: Variant = data.get("client_endpoint", data.get("endpoint", {}))
	if endpoint is Dictionary:
		return endpoint.duplicate(true)
	return {}

static func _transport_kind(data: Dictionary) -> String:
	var signaling: Variant = data.get("signaling", {})
	if signaling is Dictionary and _string(signaling.get("transport_kind", "")) != "":
		return TransportKind.normalize(signaling.get("transport_kind", ""))
	var endpoint := _endpoint(data)
	return TransportKind.normalize(endpoint.get("capability", endpoint.get("transport_kind", endpoint.get("transport", ""))))

static func _sanitize_network_value(value: Variant) -> Variant:
	if value is Dictionary:
		var output := {}
		for key in value.keys():
			var key_text := _string(key)
			if _is_secret_key(key_text):
				output[key] = REDACTED
			elif key_text == "url":
				output[key] = _redact_url(_string(value[key]))
			else:
				output[key] = _sanitize_network_value(value[key])
		return output
	if value is Array:
		var output: Array = []
		for item in value:
			output.append(_sanitize_network_value(item))
		return output
	if value is String and _is_network_uri(value) and (value.find("?") >= 0 or value.find("#") >= 0):
		return _redact_url(value)
	return value

static func _contains_secret(value: Variant) -> bool:
	if value is Dictionary:
		for key in value.keys():
			if _is_secret_key(_string(key)):
				return true
			if _contains_secret(value[key]):
				return true
	elif value is Array:
		for item in value:
			if _contains_secret(item):
				return true
	return false

static func _is_secret_key(key: String) -> bool:
	var normalized := key.strip_edges().to_lower()
	for part in SECRET_KEY_PARTS:
		if normalized.find(part) >= 0:
			return true
	return false

static func _is_network_uri(value: String) -> bool:
	if value.find("://") >= 0:
		return true
	var normalized := value.strip_edges().to_lower()
	for scheme in NETWORK_URI_SCHEMES:
		if normalized.begins_with(scheme):
			return true
	return false

static func _redact_url(value: String) -> String:
	var query := value.find("?")
	var fragment := value.find("#")
	if fragment >= 0 and (query < 0 or fragment < query):
		return "%s#%s" % [value.substr(0, fragment), REDACTED]
	if query >= 0:
		return "%s?%s" % [value.substr(0, query), REDACTED]
	return value

static func _game_session_id(data: Dictionary) -> String:
	return _string(data.get("game_session_id", data.get("session_id", "")))

static func _expiry_bucket(value: String) -> String:
	if value == "":
		return ""
	var timestamp := Fields.timestamp_seconds(value)
	if timestamp <= 0.0:
		return "unknown"
	var remaining := timestamp - Time.get_unix_time_from_system()
	if remaining <= 0.0:
		return "expired"
	if remaining <= 30.0:
		return "lte_30s"
	if remaining <= 120.0:
		return "lte_2m"
	if remaining <= 600.0:
		return "lte_10m"
	return "gt_10m"

static func _string(value: Variant) -> String:
	if value == null:
		return ""
	return str(value)
