extends RefCounted

const PlayerIdentity := preload("res://addons/gamewave_sdk/platform/contracts/common/game_player_identity.gd")

const Context := preload("res://addons/gamewave_sdk/platform/contracts/connection/connection_context.gd")
const Ticket := preload("res://addons/gamewave_sdk/platform/contracts/connection/join_ticket.gd")
const Endpoint := preload("res://addons/gamewave_sdk/platform/contracts/connection/endpoint.gd")
const Fields := preload("res://addons/gamewave_sdk/platform/contracts/common/wire_fields.gd")

## Decode legacy aliases once. Failed decoding never publishes partial material.
static func decode_context(value: Variant, session_id: String, player_id: String) -> SdkConnectionResult:
	if session_id.strip_edges().is_empty() or player_id.strip_edges().is_empty() or not value is Dictionary or not Fields.strings(value,
		["game_session_id", "session_id", "player_id", "connection_attempt_id", "connection_grant_id", "grant_id", "runtime_id", "ticket_state"]):
		return SdkConnectionResult.failure("CONNECTION_CONTEXT_INVALID", "Connection context contains invalid identifier types")
	for key: String in ["game_session_id", "session_id"]:
		if value.has(key) and value[key] != session_id:
			return SdkConnectionResult.failure("CONNECTION_CONTEXT_INVALID", "Connection context session ID does not match")
	if value.get("player_id", player_id) != player_id:
		return SdkConnectionResult.failure("CONNECTION_CONTEXT_INVALID", "Connection context player identity does not match")
	var raw_ticket: Variant = value.get("join_ticket", {})
	if not raw_ticket is Dictionary or raw_ticket.is_empty(): raw_ticket = value.get("ticket", {})
	if raw_ticket is Dictionary and raw_ticket.has("ok"):
		raw_ticket = raw_ticket.get("data", {}) if raw_ticket.get("ok", false) else {}
	var ticket := Ticket.from_wire(raw_ticket)
	if ticket == null: return SdkConnectionResult.failure("INVALID_JOIN_TICKET", "Connection context requires a valid JoinTicket")
	if value.has("ticket_generation") and ticket_generation(value) < 0:
		return SdkConnectionResult.failure("CONNECTION_CONTEXT_INVALID", "Context and JoinTicket generations must agree")
	for key: String in ["signaling", "ice", "game_context"]:
		if value.has(key) and not value[key] is Dictionary:
			return SdkConnectionResult.failure("CONNECTION_CONTEXT_INVALID", "Invalid connection descriptor: " + key)
	for key: String in ["runtime_epoch", "lifecycle_generation", "ticket_generation"]:
		if value.has(key) and not Fields.unsigned(value[key]):
			return SdkConnectionResult.failure("CONNECTION_CONTEXT_INVALID", "Invalid connection generation: " + key)
	if value.has("consumed") and not value.consumed is bool:
		return SdkConnectionResult.failure("CONNECTION_CONTEXT_INVALID", "Invalid ticket consumption flag")
	if value.has("endpoints") and not value.endpoints is Array:
		return SdkConnectionResult.failure("TRANSPORT_ENDPOINT_INVALID", "Endpoints must be an array")
	var context := Context.new()
	context.game_session_id = session_id
	context.player_id = player_id
	if value.has("player_identity") or value.has("player_identity_protocol"):
		context.identity = PlayerIdentity.decode(value)
		if context.identity == null or context.identity.player_id != player_id:
			return SdkConnectionResult.failure("CONNECTION_CONTEXT_INVALID", "Invalid game player identity")
	context.connection_attempt_id = value.get("connection_attempt_id", "")
	context.connection_grant_id = value.get("connection_grant_id", value.get("grant_id", ""))
	context.runtime_id = value.get("runtime_id", "")
	# Existing grant release_id already names the actual server. Older services
	# omit the optional game version; never substitute the loaded client release.
	var server_release: Variant = value.get("release_id", "")
	if server_release is String and server_release.length() <= 256: context.server_release_id = server_release
	var server_version: Variant = value.get("server_version")
	if server_version is Dictionary:
		var reported_release: Variant = server_version.get("release_id")
		var server_game: Variant = server_version.get("game_version")
		if reported_release is String and reported_release == context.server_release_id and server_game is String and server_game.length() <= 64:
			context.server_game_version = server_game
		if reported_release is String and reported_release == context.server_release_id and not context.server_release_id.is_empty() and preload("res://addons/gamewave_sdk/platform/contracts/common/sdk_version.gd").valid(server_version.get("gamewave_sdk")):
			context.server_sdk_version = server_version.gamewave_sdk
	context.runtime_epoch = int(value.get("runtime_epoch", 0))
	context.lifecycle_generation = int(value.get("lifecycle_generation", -1))
	context.ticket_generation = int(value.get("ticket_generation", -1))
	context.join_ticket = ticket
	context.signaling = value.get("signaling", {}).duplicate(true)
	context.ice = value.get("ice", {}).duplicate(true)
	context.game_context = value.get("game_context", {}).duplicate(true)
	if context.game_context.has("room_data") and preload("res://addons/gamewave_sdk/platform/contracts/game_room/room_data.gd").decode(context.game_context.room_data) == null:
		return SdkConnectionResult.failure("CONNECTION_CONTEXT_INVALID", "Invalid accepted room configuration")
	context.ticket_state = value.get("ticket_state", ticket.state)
	context.consumed = value.get("consumed", false)
	for key: String in ["client_endpoint", "endpoint"]:
		if value.has(key) and (not value[key] is Dictionary or not value[key].is_empty()):
			var candidate := Endpoint.from_wire(value[key])
			if candidate == null: return SdkConnectionResult.failure("TRANSPORT_ENDPOINT_INVALID", "Invalid endpoint descriptor")
			if context.client_endpoint == null: context.client_endpoint = candidate
			elif context.client_endpoint.to_wire() != candidate.to_wire():
				return SdkConnectionResult.failure("TRANSPORT_ENDPOINT_INVALID", "Conflicting client_endpoint and endpoint aliases")
	for raw: Variant in value.get("endpoints", []):
		var candidate := Endpoint.from_wire(raw)
		if candidate == null: return SdkConnectionResult.failure("TRANSPORT_ENDPOINT_INVALID", "Invalid endpoint descriptor")
		context.endpoints.append(candidate)
	if context.endpoint() != null and not context.is_complete():
		return SdkConnectionResult.failure("CONNECTION_CONTEXT_INVALID", "Transport context requires attempt/runtime identity, positive runtime/ticket generations and a lifecycle generation")
	return SdkConnectionResult.new(context)

## Read one ticket generation before lifecycle decoration can overwrite wire
## material. Missing, fractional or conflicting declarations are never repaired.
static func ticket_generation(data: Dictionary) -> int:
	var raw: Variant = data.get("join_ticket", data.get("ticket", {}))
	if not raw is Dictionary or raw.is_empty(): raw = data.get("ticket", {})
	if raw is Dictionary and raw.has("ok"):
		raw = raw.get("data", {}) if raw.get("ok", false) else {}
	var ticket := Ticket.from_wire(raw)
	if ticket == null or ticket.generation <= 0: return -1
	if data.has("ticket_generation") and (not Fields.unsigned(data.ticket_generation, 1) or data.ticket_generation != ticket.generation):
		return -1
	return ticket.generation

## Decode grant material at the protocol boundary; contracts know no Auth service.
static func admission_credential(grant: SdkDataResult, user_id: String, client_instance_id: String, identity: PlayerIdentity.Record = null) -> SdkAdmissionResult:
	if not grant.ok or not grant.data is Dictionary:
		return SdkAdmissionResult.failure("ADMISSION_CONTEXT_INVALID", "Connection grant is unavailable", 409)
	var data: Dictionary = grant.data
	var session: Variant = data.get("game_session_id", data.get("session_id", ""))
	if not session is String:
		return SdkAdmissionResult.failure("ADMISSION_CONTEXT_INVALID", "Connection session identity is invalid", 409)
	var decoded := decode_context(data, session, user_id)
	if not decoded.ok: return SdkAdmissionResult.new(null, decoded.status_code, decoded.error)
	if identity != null:
		if identity.player_id != user_id or (decoded.data.identity != null and not identity.same_binding(decoded.data.identity)):
			return SdkAdmissionResult.failure("ADMISSION_CONTEXT_INVALID", "Grant changed the authenticated game identity", 403)
		decoded.data.identity = PlayerIdentity.decode(identity.fields())
	var credential := AdmissionCredential.from_context(decoded.data, user_id, client_instance_id)
	if credential == null:
		return SdkAdmissionResult.failure("ADMISSION_CONTEXT_INVALID", "Connection grant or identity is incomplete", 409)
	return SdkAdmissionResult.new(credential)

const SdkResultScript := preload("res://addons/gamewave_sdk/platform/contracts/common/sdk_data_result.gd")
const TransportKind := preload("res://addons/gamewave_sdk/platform/contracts/common/transport_kind.gd")

static func normalize(data_value: Variant) -> Dictionary:
	var data := {}
	if data_value is Dictionary:
		data = data_value.duplicate(true)
	if Fields.unsigned(data.get("grant_view_version"), 1) and data.grant_view_version == 1:
		_expand_grant_view(data)
	var game_session_id := str(data.get("game_session_id", data.get("session_id", "")))
	if game_session_id != "":
		data["game_session_id"] = game_session_id
		data["session_id"] = game_session_id
	var endpoint: Dictionary = {}
	if data.get("client_endpoint", {}) is Dictionary \
			and not data.get("client_endpoint", {}).is_empty():
		endpoint = data.get("client_endpoint", {}).duplicate(true)
	elif data.get("endpoint", {}) is Dictionary:
		endpoint = data.get("endpoint", {}).duplicate(true)
	var join_ticket: Dictionary = {}
	if data.get("join_ticket", {}) is Dictionary:
		join_ticket = data.get("join_ticket", {}).duplicate(true)
	# Preserve a supplied alias until the decoder can check it against canonical
	# material; normalization must not erase evidence of contradictory input.
	if not data.has("endpoint"): data["endpoint"] = endpoint
	var endpoints: Array = []
	if data.get("endpoints", []) is Array:
		endpoints = data.get("endpoints", []).duplicate(true)
	data["endpoints"] = endpoints
	if data.get("signaling", {}) is Dictionary:
		data["signaling"] = data.get("signaling", {}).duplicate(true)
	if data.get("ice", {}) is Dictionary:
		data["ice"] = data.get("ice", {}).duplicate(true)
	data["ticket"] = SdkResultScript.success(join_ticket).to_wire()
	data["protocol"] = str(endpoint.get("protocol_version", ""))
	data["server_epoch"] = str(data.get("runtime_epoch", ""))
	data["game_server_id"] = str(data.get("runtime_id", ""))
	data["protocol_version"] = str(endpoint.get("protocol_version", ""))
	data["expires_at"] = ticket_expiry(str(join_ticket.get("expires_at", "")))
	return data


static func _expand_grant_view(data: Dictionary) -> void:
	# Restore legacy SDK projections from the canonical fields. Supplied aliases
	# are left intact so normal validation still sees contradictory input.
	var attempt_id: Variant = data.get("connection_attempt_id")
	if not data.has("connection_id") and attempt_id is String:
		data["connection_id"] = attempt_id
	var endpoint: Variant = data.get("client_endpoint")
	if endpoint is Dictionary and endpoint.get("transport") is String:
		if not endpoint.has("transport_kind"): endpoint["transport_kind"] = endpoint.transport
		if not data.has("transport"): data["transport"] = endpoint.transport
	if data.has("connection_handle"): return
	var handle := {}
	for field: String in ["connection_id", "connection_attempt_id", "connection_grant_id", "game_session_id",
			"runtime_id", "runtime_epoch", "player_session_id", "connection_epoch"]:
		if data.has(field): handle[field] = data[field]
	var status: Variant = data.get("ticket_state", "")
	if status is String:
		handle["status"] = {"issued": "connectable", "accepted": "admission_pending", "connected": "admitted"}.get(status, status)
	data["connection_handle"] = handle


## Canonical transport selection for every connection consumer. Grants exist in
## three wire-compatible shapes: client_endpoint, endpoint, and endpoints[].
## Keeping the scan here prevents the grant service and NetSession from making
## different decisions about the same response.
static func transport_endpoint(data: Dictionary, requested_kind: String = "") -> Dictionary:
	var requested := normalize_transport_kind(requested_kind)
	for candidate in endpoint_candidates(data):
		if requested == "" or endpoint_transport_kind(candidate) == requested:
			return candidate.duplicate(true)
	return {}


static func uses_transport(data: Dictionary, requested_kind: String) -> bool:
	var requested := normalize_transport_kind(requested_kind)
	var signaling: Variant = data.get("signaling", {})
	if signaling is Dictionary \
			and normalize_transport_kind(str(signaling.get("transport_kind", ""))) == requested:
		return true
	return not transport_endpoint(data, requested).is_empty()


static func signaling_capability(data: Dictionary) -> Dictionary:
	var capability: Dictionary = {}
	_merge_signaling_fields(capability, data)
	var signaling: Variant = data.get("signaling", {})
	if signaling is Dictionary:
		_merge_signaling_fields(capability, signaling)
	var endpoint := transport_endpoint(data, "webrtc")
	if not endpoint.is_empty():
		_merge_signaling_fields(capability, endpoint)
		var endpoint_signaling: Variant = endpoint.get("signaling", {})
		if endpoint_signaling is Dictionary:
			_merge_signaling_fields(capability, endpoint_signaling)
	return capability


static func endpoint_candidates(data: Dictionary) -> Array:
	var candidates: Array = []
	for key in ["client_endpoint", "endpoint"]:
		var candidate: Variant = data.get(key, {})
		if candidate is Dictionary and not candidate.is_empty() and not candidates.has(candidate):
			candidates.append(candidate)
	var listed: Variant = data.get("endpoints", [])
	if listed is Array:
		for candidate in listed:
			if candidate is Dictionary and not candidate.is_empty() and not candidates.has(candidate):
				candidates.append(candidate)
	return candidates


static func endpoint_transport_kind(endpoint: Dictionary) -> String:
	var declared := endpoint.get("capability",
		endpoint.get("transport_kind", endpoint.get("transport", "")))
	return normalize_transport_kind(str(declared))


static func normalize_transport_kind(value: String) -> String:
	return TransportKind.normalize(value)


static func _merge_signaling_fields(destination: Dictionary, source: Dictionary) -> void:
	for key in ["signaling_token", "signaling_version", "ice_servers"]:
		if not destination.has(key) and source.has(key):
			destination[key] = source[key]

static func ticket_expiry(value: String) -> float:
	return Fields.timestamp_seconds(value)
