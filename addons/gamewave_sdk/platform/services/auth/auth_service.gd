extends RefCounted

const CapabilityLaunch := preload("res://addons/gamewave_sdk/platform/contracts/common/capability_launch.gd")
const PlayerIdentity := preload("res://addons/gamewave_sdk/platform/contracts/common/game_player_identity.gd")
var player_identity: PlayerIdentity.Record

const SdkResultScript := preload("res://addons/gamewave_sdk/platform/contracts/common/sdk_data_result.gd")

const Protocol := preload("res://addons/gamewave_sdk/platform/protocol/clients/multiplayer_client.gd")
const Fields := preload("res://addons/gamewave_sdk/platform/contracts/common/wire_fields.gd")

## Auth owns one optional initial credential. Protocol owners can only take it;
## it is never a second reusable session or lobby-state cache.
class InitialSocketTicket extends RefCounted:
	var value: String
	var session_id: String
	var client_id: String
	var user_id: String
	var generation: int
	var revision: int
	var deadline_msec: int
	var deadline_unix: float

var _initial_socket_ticket: InitialSocketTicket

var _protocol: RefCounted
var _client: PlatformClient
var client_instance_id := ""
var realtime_session_id := ""
var access_token := ""
var access_token_expires_at := ""
## True when the host handed this session over with
## configure_realtime_session() instead of letting the SDK exchange an identity
## token. Such a session is the host's to rotate: the SDK must not re-exchange a
## cached identity token behind its back (see lifecycle_manager), and telemetry
## uploads that fall back to the realtime token count as host-supplied too.
var realtime_token_host_supplied := false
# Host-v2 game credentials cannot observe account ownership or edit Game Config.
# Keep this contract with Auth, not in a decoded token or a second lifecycle cache.
var _game_scoped_session := false
## Dedicated client-telemetry ingest credential issued with the realtime session.
var client_telemetry_ingest_token := ""
## True when client_telemetry_ingest_token was handed over by the host instead of
## being issued by the session exchange. A host-owned credential is not part of
## the session the SDK rotates, so telemetry 401s on it must not trigger a session
## renewal and a renewal must not overwrite it (see lifecycle_manager).
var client_telemetry_ingest_token_host_supplied := false
var principal: Dictionary = {}
var _generation := 0
var credential_revision := 0
## Read-only session incarnation shared with connection refresh guards.
## Complete same-binding host updates retain this generation.
var generation: int:
	get:
		return _generation
var _telemetry: RefCounted

func _init(client: PlatformClient, telemetry: RefCounted = null) -> void:
	_client = client
	_telemetry = telemetry
	_protocol = Protocol.new(client)
	client_instance_id = _default_client_instance_id()

## Player 2 owns credentials in the native host. Auth retains validated
## public identity from the host binding and authenticated control hello.
var _controlled_host: Node
var _controlled_telemetry: RefCounted
var _controlled_host_close_callback: Callable
var _controlled_client_instance_bound := false

static func _decode_controlled_binding(adapter: Variant) -> Dictionary:
	if not is_instance_valid(adapter) or not adapter.is_active() or not adapter.has_method("binding"):
		return {}
	var raw: Variant = adapter.binding()
	if not raw is Dictionary or raw.is_empty():
		return {}
	var instance_id: Variant = raw.get("client_instance_id")
	if not instance_id is String or instance_id.is_empty() or instance_id != instance_id.strip_edges():
		return {}
	var identity := PlayerIdentity.decode(raw)
	if identity == null:
		return {}
	return {"identity": identity, "client_instance_id": instance_id}

func _disconnect_controlled_host(adapter: Variant) -> void:
	var callback := _controlled_host_close_callback
	_controlled_host_close_callback = Callable()
	if is_instance_valid(adapter) and adapter.has_signal("closed") and callback.is_valid() and adapter.closed.is_connected(callback):
		adapter.closed.disconnect(callback)

func _clear_controlled_identity() -> void:
	realtime_session_id = ""
	realtime_token_host_supplied = false
	player_identity = null
	principal = {}
	if _controlled_client_instance_bound:
		client_instance_id = _default_client_instance_id()
		_controlled_client_instance_bound = false

func _apply_controlled_binding(bound: Dictionary) -> void:
	var decoded: PlayerIdentity.Record = bound.identity
	var instance_id: String = bound.client_instance_id
	player_identity = decoded
	principal = decoded.fields().merged({"client_instance_id": instance_id})
	client_instance_id = instance_id
	_controlled_client_instance_bound = true

func _retire_controlled_identity(adapter: Variant) -> void:
	_disconnect_controlled_host(adapter)
	_generation += 1
	_initial_socket_ticket = null
	_clear_controlled_identity()

func _on_controlled_host_closed(adapter: Variant) -> void:
	if not is_instance_valid(adapter) or adapter != _controlled_host:
		return
	_retire_controlled_identity(adapter)

func bind_controlled_host(adapter: Node, telemetry_provider: RefCounted = null) -> void:
	close()
	_controlled_host = adapter
	_controlled_telemetry = telemetry_provider
	if is_instance_valid(adapter) and adapter.is_active():
		if adapter.has_signal("closed"):
			_controlled_host_close_callback = _on_controlled_host_closed.bind(adapter)
			adapter.closed.connect(_controlled_host_close_callback)
		var bound := _decode_controlled_binding(adapter)
		if not bound.is_empty():
			_apply_controlled_binding(bound)
		# Host telemetry uses the validated launch/account binding, including local
		# games. Opening multiplayer control is not a prerequisite for observation.
		if is_instance_valid(_telemetry) and is_instance_valid(_controlled_telemetry):
			_telemetry.configure_separate_provider(_controlled_telemetry)

func has_controlled_host() -> bool:
	return is_instance_valid(_controlled_host)

func has_controlled_session() -> bool:
	return has_controlled_host() and _controlled_host.is_active() and not realtime_session_id.is_empty()

func establish_controlled_identity(options: Dictionary = {}) -> SdkDataResult:
	if not has_controlled_host():
		if _controlled_client_instance_bound:
			_retire_controlled_identity(_controlled_host)
		return SdkResultScript.failure("HOST_CLOSED", "Controlled identity is unavailable", 409)
	var adapter := _controlled_host
	if not adapter.is_active():
		_retire_controlled_identity(adapter)
		return SdkResultScript.failure("HOST_CLOSED", "Controlled identity is unavailable", 409)
	var owner := _generation
	var result: SdkDataResult = await adapter.open_control() if options.is_empty() else await adapter.open_control(false, options)
	if owner != _generation or adapter != _controlled_host:
		return SdkResultScript.failure("AUTH_CANCELLED", "Controlled identity owner changed", 409)
	if not result.ok: return result
	if not result.data is Dictionary or not result.data.get("realtime_session_id") is String or str(result.data.get("realtime_session_id", "")).is_empty():
		return SdkResultScript.failure("AUTH_RESPONSE_INVALID", "Controlled session response is missing session id", 502)
	var bound := _decode_controlled_binding(adapter)
	if bound.is_empty():
		_retire_controlled_identity(adapter)
		return SdkResultScript.failure("HOST_CLOSED", "Controlled identity was revoked", 409)
	var decoded: PlayerIdentity.Record = bound.identity
	var instance_id: String = bound.client_instance_id
	if player_identity != null and (not player_identity.same_binding(decoded) or instance_id != client_instance_id):
		return SdkResultScript.failure("SESSION_BINDING_MISMATCH", "Controlled identity cannot change or downgrade in this session", 403)
	_apply_controlled_binding(bound)
	realtime_session_id = result.data.realtime_session_id
	realtime_token_host_supplied = true
	credential_revision += 1
	if is_instance_valid(_telemetry) and is_instance_valid(_controlled_telemetry):
		_telemetry.configure_separate_provider(_controlled_telemetry)
	return SdkResultScript.success({"principal": principal.duplicate(true)})

func exchange_heimdall_access_token(heimdall_access_token: String, options: Dictionary = {}) -> SdkDataResult:
	if CapabilityLaunch.is_unsupported_host():
		return SdkResultScript.failure(CapabilityLaunch.unsupported_host_code(), CapabilityLaunch.unsupported_host_message(), 400)
	if CapabilityLaunch.view() != null or has_controlled_host() or (player_identity != null and player_identity.mode == "opaque"):
		return SdkResultScript.failure("AUTH_HOST_OWNED", "Game identity requires its trusted host", 403)
	if heimdall_access_token.strip_edges() == "":
		return SdkResultScript.failure("AUTH_TOKEN_REQUIRED", "Heimdall Access Token cannot be empty", 401)
	if str(options.get("client_instance_id", "")) != "":
		client_instance_id = str(options.get("client_instance_id", ""))
	_generation += 1
	_initial_socket_ticket = null
	var generation := _generation
	var request_options := options.duplicate(true)
	var requested_scopes: Array = []
	var requested_value: Variant = request_options.get("requested_scopes", [])
	if requested_value is Array:
		requested_scopes = requested_value.duplicate()
	if not requested_scopes.has("telemetry:write"):
		requested_scopes.append("telemetry:write")
	request_options["requested_scopes"] = requested_scopes
	# Count the entire exchange conservatively, including network/suspension.
	var requested_at_msec := Time.get_ticks_msec()
	var requested_at_unix := Time.get_unix_time_from_system()
	var result: SdkDataResult = await _protocol.exchange_identity(heimdall_access_token, client_instance_id, request_options)
	if generation != _generation:
		return SdkResultScript.failure("AUTH_CANCELLED", "Authentication was cancelled", 409)
	if not result.ok:
		return result
	return _publish_packet(result, false, requested_at_msec if options.get("include_socket_ticket", false) == true else -1, requested_at_unix)

## The signed old token proves binding even after expiry; only the live upstream
## session authorizes renewal. Rotation does not change identity generation.
## Returns [code]AUTH_RENEWAL_UNSUPPORTED[/code] when the backend cannot renew the original session.
func renew_heimdall_access_token(token: String, options: Dictionary = {}) -> SdkDataResult:
	if realtime_token_host_supplied:
		return SdkResultScript.failure("AUTH_HOST_RENEWAL_REQUIRED", "Host owns session renewal", 401)
	var owner := _generation
	var revision := credential_revision
	var previous := access_token
	var sid := realtime_session_id
	var instance := client_instance_id
	if token.strip_edges().is_empty() or previous.is_empty() or sid.is_empty():
		return SdkResultScript.failure("AUTH_TOKEN_REQUIRED", "Renewal requires an existing session and upstream identity", 401)
	var result: SdkDataResult = await _protocol.renew_identity(token, sid, instance, previous, options)
	if owner != _generation or revision != credential_revision or (options.get("cancelled", Callable()).is_valid() and options.cancelled.call()) or (options.has("deadline_msec") and Time.get_ticks_msec() >= int(options.deadline_msec)):
		return SdkResultScript.failure("AUTH_CANCELLED", "Renewal owner changed", 409)
	var mapped: SdkDataResult
	if result.status_code in [404, 405, 501]:
		mapped = SdkResultScript.failure("AUTH_RENEWAL_UNSUPPORTED", "Backend does not support original-session renewal", 501)
	elif not result.ok:
		return result
	else:
		mapped = _publish_packet(result, true)
	if not mapped.ok:
		# Keep the wire response separate from the mapped authentication error.
		mapped.error._origin_http_status = result.status_code if result.ok else result.error._origin_http_status
		var trace := result._response_trace()
		if SdkError._valid_response_trace(trace): mapped._origin_trace_id = trace
	return mapped

func _publish_packet(result: SdkDataResult, renewal: bool, requested_at_msec: int = -1, requested_at_unix: float = 0.0) -> SdkDataResult:
	var data: Dictionary = result.data
	var exposed := PlayerIdentity.self_record(data, player_identity != null and player_identity.declared)
	if exposed == null:
		return SdkResultScript.failure("AUTH_RESPONSE_INVALID", "Credential packet has invalid game identity", 502)
	# This packet belongs only to the legacy account-token exchange/renew path.
	# Opaque games must receive scoped credentials from Host-v2 or controlled hosts.
	if exposed.mode == "opaque":
		return SdkResultScript.failure("AUTH_HOST_OWNED", "Opaque identity requires a scoped host session", 403)
	if renewal and player_identity != null and not player_identity.same_binding(exposed):
		return SdkResultScript.failure("SESSION_BINDING_MISMATCH", "Credential packet changed game identity", 403)
	var identity: Variant = data.get("principal")
	if not Fields.strings(data, ["access_token", "realtime_session_id", "access_token_expires_at", "telemetry_ingest_token", "telemetry_ingest_token_expires_at"], ["access_token", "realtime_session_id", "access_token_expires_at", "telemetry_ingest_token", "telemetry_ingest_token_expires_at"]) or not identity is Dictionary or not Fields.strings(identity, ["user_id", "client_instance_id", "username", "display_name"], ["user_id", "client_instance_id"]) or not data.get("granted_scopes") is Array:
		return SdkResultScript.failure("AUTH_RESPONSE_INVALID", "Credential packet is incomplete", 502)
	if identity.client_instance_id != client_instance_id or _parse_iso8601(data.access_token_expires_at) <= Time.get_unix_time_from_system() or _parse_iso8601(data.telemetry_ingest_token_expires_at) <= Time.get_unix_time_from_system():
		return SdkResultScript.failure("AUTH_RESPONSE_INVALID", "Credential packet binding or expiry is invalid", 502)
	for scope in data.granted_scopes:
		if not scope is String or scope not in ["presence", "channel", "lobby", "telemetry:write", "player_storage:self"]:
			return SdkResultScript.failure("AUTH_RESPONSE_INVALID", "Credential scopes are invalid", 502)
	if renewal and (data.realtime_session_id != realtime_session_id or identity != principal or data.granted_scopes != _granted_scopes):
		return SdkResultScript.failure("SESSION_BINDING_MISMATCH", "Renewal changed the session principal or permissions", 403)
	# Everything is validated before publishing any field or credential mirror.
	_initial_socket_ticket = null
	player_identity = exposed
	principal = identity.duplicate(true)
	_granted_scopes = data.granted_scopes.duplicate()
	access_token = data.access_token
	realtime_session_id = data.realtime_session_id
	access_token_expires_at = data.access_token_expires_at
	realtime_token_host_supplied = false
	_game_scoped_session = not str(data.get("game_id", "")).is_empty() and _granted_scopes.has("player_storage:self")
	credential_revision += 1
	_client.set_realtime_access_token(access_token)
	if not client_telemetry_ingest_token_host_supplied:
		client_telemetry_ingest_token = data.telemetry_ingest_token
		_client.set_telemetry_ingest_token(client_telemetry_ingest_token)
	if not renewal and requested_at_msec >= 0:
		_initial_socket_ticket = _decode_initial_socket_ticket(data.get("initial_socket_ticket"), requested_at_msec, requested_at_unix)
		var region_profile: Variant = data.get("initial_world_region_profile")
		if region_profile is Dictionary:
			# Internal monotonic budget starts BEFORE login, never when the hint
			# is consumed. A suspended/slow login cannot extend the returned lifetime.
			region_profile.erase("_directory_expires_msec")
			region_profile.erase("_directory_expires_unix")
			var directory: Variant = region_profile.get("network_region_directory")
			var lifetime := NetworkRegionSelection._lifetime_msec(directory) if directory is Dictionary else 0
			if region_profile.get("realtime_session_id") == realtime_session_id and lifetime > 0:
				region_profile["_directory_expires_msec"] = requested_at_msec + lifetime
				region_profile["_directory_expires_unix"] = requested_at_unix + float(lifetime) / 1000.0
	_configure_telemetry()
	return result

func _decode_initial_socket_ticket(value: Variant, requested_at_msec: int, requested_at_unix: float) -> InitialSocketTicket:
	if not value is Dictionary or not value.get("single_use") is bool or not value.single_use:
		return null
	var keys := ["socket_ticket", "realtime_session_id", "client_instance_id", "user_id"]
	if not Fields.strings(value, keys, keys) or value.realtime_session_id != realtime_session_id or value.client_instance_id != client_instance_id or value.user_id != principal.user_id:
		return null
	var lifetime: Variant = value.get("expires_in_ms")
	if not Fields.unsigned(lifetime, 1) or float(lifetime) > 30000.0:
		return null
	var ticket: String = value.socket_ticket
	if not ticket.begins_with("socket_") or ticket.length() <= 7 or ticket.length() > 128:
		return null
	for character: String in ticket:
		if not character.to_lower() in "abcdefghijklmnopqrstuvwxyz0123456789_-": return null
	var material := InitialSocketTicket.new()
	material.value = ticket
	material.session_id = realtime_session_id
	material.client_id = client_instance_id
	material.user_id = principal.user_id
	material.generation = _generation
	material.revision = credential_revision
	material.deadline_msec = requested_at_msec + int(lifetime)
	material.deadline_unix = requested_at_unix + float(lifetime) / 1000.0
	return material

## Synchronous destructive take: concurrent connection callers cannot share a
## ticket. Wall elapsed time also retires material after a suspended browser.
func _take_initial_socket_ticket(minimum_validity_msec: int) -> String:
	var material := _initial_socket_ticket
	_initial_socket_ticket = null
	if material == null or realtime_token_host_supplied or not is_instance_valid(_client): return ""
	if material.generation != _generation or material.revision != credential_revision or material.session_id != realtime_session_id or material.client_id != client_instance_id or material.user_id != str(principal.get("user_id", "")) or _client.realtime_access_token != access_token:
		return ""
	var budget := maxi(minimum_validity_msec, 1000)
	if Time.get_ticks_msec() + budget >= material.deadline_msec or Time.get_unix_time_from_system() + float(budget) / 1000.0 >= material.deadline_unix:
		return ""
	if _parse_iso8601(access_token_expires_at) <= Time.get_unix_time_from_system() + float(budget) / 1000.0:
		return ""
	return material.value

var _granted_scopes: Array = []

func has_game_scope(scope: String) -> bool:
	return _game_scoped_session and _granted_scopes.has(scope)


func configure_realtime_session(token: String, options: Dictionary = {}) -> SdkDataResult:
	if CapabilityLaunch.is_unsupported_host():
		return SdkResultScript.failure(CapabilityLaunch.unsupported_host_code(), CapabilityLaunch.unsupported_host_message(), 400)
	if has_controlled_host():
		return SdkResultScript.failure("AUTH_HOST_OWNED", "Controlled host owns authentication", 403)
	var managed := _matches_capability_session(options)
	if CapabilityLaunch.view() != null and not managed:
		return SdkResultScript.failure("AUTH_HOST_OWNED", "Session metadata must match this trusted launch", 403)
	if managed and not token.is_empty():
		return SdkResultScript.failure("AUTH_HOST_OWNED", "The runtime retains the managed session bearer", 403)
	if token.strip_edges() == "" and not managed:
		return SdkResultScript.failure("AUTH_TOKEN_REQUIRED", "Realtime Access Token cannot be empty", 401)
	var identity: Variant = options.get("principal")
	var exposed: PlayerIdentity.Record
	if identity is Dictionary:
		exposed = PlayerIdentity.self_record(options)
		if exposed == null:
			return SdkResultScript.failure("AUTH_PRINCIPAL_INVALID", "Host game identity is invalid", 400)
	if player_identity != null and player_identity.declared and not player_identity.same_binding(exposed):
		return SdkResultScript.failure("SESSION_BINDING_MISMATCH", "Game identity cannot change or downgrade in this session", 403)
	if options.has("principal") and (not identity is Dictionary or not Fields.strings(identity, ["user_id", "client_instance_id", "username", "display_name"], ["user_id"])):
		return SdkResultScript.failure("AUTH_PRINCIPAL_INVALID", "Host principal requires a nonempty user_id and optional string username", 400)
	if not Fields.strings(options, ["client_instance_id", "realtime_session_id", "access_token_expires_at", "telemetry_ingest_token"]):
		return SdkResultScript.failure("AUTH_SESSION_INVALID", "Host session metadata must use strings", 400)
	if not str(options.get("access_token_expires_at", "")).is_empty() and _parse_iso8601(options.access_token_expires_at) <= 0.0:
		return SdkResultScript.failure("AUTH_SESSION_INVALID", "Host expiry must be a valid UTC timestamp", 400)
	var same_binding: bool = identity is Dictionary and not realtime_session_id.is_empty() and options.get("realtime_session_id", "") == realtime_session_id and options.get("client_instance_id", "") == client_instance_id and not str(options.get("access_token_expires_at", "")).is_empty() and identity.get("client_instance_id", "") == client_instance_id and identity.get("user_id", "") == principal.get("user_id", "")
	var scopes: Variant = options.get("granted_scopes", _granted_scopes if same_binding else [])
	if not scopes is Array:
		return SdkResultScript.failure("AUTH_SESSION_INVALID", "Host scopes must be an array", 400)
	for scope: Variant in scopes:
		if not scope is String:
			return SdkResultScript.failure("AUTH_SESSION_INVALID", "Host scope must be a string", 400)
	if same_binding and _game_scoped_session and scopes != _granted_scopes:
		return SdkResultScript.failure("SESSION_BINDING_MISMATCH", "Host renewal changed granted scopes", 403)
	player_identity = exposed
	_granted_scopes = scopes.duplicate()
	if identity is Dictionary and not same_binding:
		principal = identity.duplicate(true)
	elif not identity is Dictionary and token != access_token:
		principal = {}
	if not same_binding:
		_generation += 1
	_initial_socket_ticket = null
	credential_revision += 1
	access_token = token
	realtime_token_host_supplied = true
	_game_scoped_session = (same_binding and _game_scoped_session) or options.get("host_protocol", "") == "gw.host/v2"
	# A session id only makes sense together with the token it was issued for, so
	# replacing the token without a new id clears the stale one.
	realtime_session_id = str(options.get("realtime_session_id", ""))
	if str(options.get("client_instance_id", "")) != "":
		client_instance_id = str(options.get("client_instance_id", ""))
	# The session is replaced wholesale, so a missing expiry means "unknown" rather
	# than "keep the previous session's": keeping it would make the SDK believe a
	# brand-new token is about to expire and start renewing in a loop.
	access_token_expires_at = str(options.get("access_token_expires_at", ""))
	# A host that mints the session itself can hand the ingest credential over the
	# same way. Replacing a session without a new credential must not keep the
	# previous identity's ingest token: it would attribute the new player's events
	# to the old session (or fail cross-tenant), so the token is dropped and
	# telemetry falls back to the new realtime token. A credential the host does
	# pass in is recorded as host-owned: the SDK will not renew the session around
	# it nor overwrite it when the session itself is renewed.
	if not same_binding or options.has("telemetry_ingest_token"):
		client_telemetry_ingest_token = str(options.get("telemetry_ingest_token", ""))
		client_telemetry_ingest_token_host_supplied = not client_telemetry_ingest_token.strip_edges().is_empty()
	_client.set_realtime_access_token(access_token)
	_client._host_authenticated = managed
	_client.set_telemetry_ingest_token(client_telemetry_ingest_token, client_telemetry_ingest_token_host_supplied)
	_configure_telemetry()
	return SdkResultScript.success({
		"principal": principal.duplicate(true),
		"realtime_session_id": realtime_session_id,
		"access_token": access_token,
		"access_token_expires_at": access_token_expires_at,
		"client_instance_id": client_instance_id,
	})

# Public context copies carry metadata, never authority to select another session.
func _matches_capability_session(options: Dictionary) -> bool:
	var trusted := CapabilityLaunch.context()
	if trusted.is_empty() or options.get("capability_abi") != CapabilityLaunch.ABI:
		return false
	for key: String in ["generation", "game_id", "release_id", "client_instance_id", "realtime_session_id", "principal", "granted_scopes"]:
		if not trusted.has(key) or options.get(key) != trusted[key]:
			return false
	return not str(options.get("realtime_session_id", "")).is_empty()

## Seconds until the issued session credentials expire. Returns -1 when the
## server did not report an expiry, which callers read as "nothing to refresh".
func seconds_until_expiry(now_unix: float = -1.0) -> float:
	var stamp := access_token_expires_at.strip_edges()
	if stamp.is_empty():
		return -1.0
	var expires := _parse_iso8601(stamp)
	if expires <= 0.0:
		return -1.0
	var now := now_unix if now_unix >= 0.0 else Time.get_unix_time_from_system()
	return expires - now


## True when the credential is expired or expires within `skew_seconds`. An
## unknown expiry (server did not report one) never asks for a refresh.
func is_expiring_within(skew_seconds: float, now_unix: float = -1.0) -> bool:
	var stamp := access_token_expires_at.strip_edges()
	if stamp.is_empty():
		return false
	var expires := _parse_iso8601(stamp)
	if expires <= 0.0:
		return false
	var now := now_unix if now_unix >= 0.0 else Time.get_unix_time_from_system()
	return expires - now <= skew_seconds


## ISO 8601 (RFC 3339) → unix seconds. Go emits fractional seconds
## ("2026-09-24T08:52:31.123456789Z"), which Godot's parser rejects, so the
## fraction and the trailing Z are trimmed before parsing as UTC.
func _parse_iso8601(stamp: String) -> float:
	var normalized := stamp
	if normalized.ends_with("Z"):
		normalized = normalized.substr(0, normalized.length() - 1)
	var dot := normalized.find(".")
	if dot > 0:
		normalized = normalized.substr(0, dot)
	return float(Time.get_unix_time_from_datetime_string(normalized))


func invalidate_realtime_session() -> void:
	var controlled: Variant = _controlled_host
	_disconnect_controlled_host(controlled)
	if is_instance_valid(controlled) and controlled.has_method("close"):
		controlled.close()
	_generation += 1
	_initial_socket_ticket = null
	access_token = ""
	realtime_session_id = ""
	access_token_expires_at = ""
	realtime_token_host_supplied = false
	_game_scoped_session = false
	player_identity = null
	_granted_scopes.clear()
	if is_instance_valid(controlled) or _controlled_client_instance_bound:
		principal = {}
	if _controlled_client_instance_bound:
		client_instance_id = _default_client_instance_id()
		_controlled_client_instance_bound = false
	client_telemetry_ingest_token = ""
	client_telemetry_ingest_token_host_supplied = false
	_client.clear_realtime_access_token()
	_client.clear_telemetry_ingest_token()
	# The identity credential is deliberately kept: invalidating the session must
	# not stop a separate telemetry host from authenticating while the SDK
	# re-exchanges, which is what keeps monitoring alive across control-plane
	# restarts.

func close() -> void:
	_controlled_telemetry = null
	var controlled: Variant = _controlled_host
	_controlled_host = null
	_disconnect_controlled_host(controlled)
	if is_instance_valid(controlled) and controlled.has_method("close"):
		controlled.close()
	_generation += 1
	_initial_socket_ticket = null
	access_token = ""
	realtime_session_id = ""
	access_token_expires_at = ""
	realtime_token_host_supplied = false
	_game_scoped_session = false
	player_identity = null
	_granted_scopes.clear()
	principal = {}
	if _controlled_client_instance_bound:
		client_instance_id = _default_client_instance_id()
		_controlled_client_instance_bound = false
	client_telemetry_ingest_token = ""
	client_telemetry_ingest_token_host_supplied = false
	_client.clear_realtime_access_token()
	_client.clear_telemetry_ingest_token()
	# The identity credential is a mirror of lifecycle ownership; it must not
	# outlive the session it authenticates.
	if is_instance_valid(_client):
		_client.clear_identity_access_token()


## True when the current realtime session was injected by the host, so the SDK
## leaves renewing it (and refreshing anything that authenticates with it) to the
## host instead of re-running the identity exchange.
func is_host_supplied_session() -> bool:
	return realtime_token_host_supplied

## Internal credential contract. The trusted host owns account-level takeover;
## runtime game parameters still arrive through the admitted game connection.
func is_game_scoped_session() -> bool:
	return _game_scoped_session

func _configure_telemetry() -> void:
	if not is_instance_valid(_telemetry) or not _client.has_realtime_auth():
		return
	var separate_host := _client.telemetry_base_url.strip_edges()
	if separate_host == "" or separate_host == _client.base_url:
		_telemetry.configure_http()
		return
	# Split destinations: only the declared names go to the separate telemetry
	# host, which authenticates the host's identity credential. Everything else
	# keeps the control plane, which resolves game/session attribution itself.
	#
	# Both destinations are wired from this first authentication, even before any
	# name is declared, because the declaration can arrive later than the
	# session: the gamewave monitoring module declares the snapshot names when a
	# match starts. Choosing the single-destination mode here on an empty list
	# would instead move every lifecycle event onto the standalone telemetry host
	# and never revisit the decision, and that host only accepts its own event
	# names (it answers the rest of the batch with 400 event_name_not_allowed).
	# Wiring both sides up front keeps the control-plane events on the control
	# plane and lets a late declaration start routing immediately.
	_telemetry.configure_http({"host_url": _client.base_url})
	_telemetry.configure_separate_http({"host_url": separate_host})

func _default_client_instance_id() -> String:
	return "godot-%d-%d" % [OS.get_process_id(), Time.get_ticks_msec()]
