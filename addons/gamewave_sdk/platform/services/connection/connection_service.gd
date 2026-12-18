extends RefCounted

const SdkResultScript := preload("res://addons/gamewave_sdk/platform/contracts/common/sdk_data_result.gd")
const ConnectPlanScript := preload("res://addons/gamewave_sdk/platform/contracts/connection/connect_plan.gd")
const Protocol := preload("res://addons/gamewave_sdk/platform/protocol/clients/multiplayer_client.gd")
const ConnectionCodec := preload("res://addons/gamewave_sdk/platform/protocol/codec/connection_codec.gd")
const EntryProbe := preload("res://addons/gamewave_sdk/platform/diagnostics/entry_phase_probe.gd")
const StartupStatus := preload("res://addons/gamewave_sdk/platform/contracts/connection/runtime_startup_status.gd")
const WireFields := preload("res://addons/gamewave_sdk/platform/contracts/common/wire_fields.gd")

var _client: PlatformClient
var _protocol: RefCounted
var auth: RefCounted
var _entry_telemetry: WeakRef
var grant_timeout_seconds := 60.0
var grant_retry_delay_seconds := 0.4
var _refresh_pending: Dictionary = {}

class RefreshOperation extends "res://addons/gamewave_sdk/platform/contracts/common/pending_request.gd":
	var auth_generation := -1
	var session_id := ""
	var attempt_id := ""
	var cancelled := false
var access_token: String:
	get: return auth.access_token if auth != null else ""
var client_instance_id: String:
	get: return auth.client_instance_id if auth != null else ""

func _init(client: PlatformClient, auth_service: RefCounted) -> void:
	_client = client
	_protocol = Protocol.new(client)
	auth = auth_service
	_entry_telemetry = client.entry_telemetry if client != null else null

func prepare_game_connection(options: Dictionary = {}) -> SdkDataResult:
	var auth_result := _require_realtime_auth()
	if not auth_result.ok:
		return auth_result
	var game_session_id := str(options.get("game_session_id", options.get("session_id", "")))
	if game_session_id == "":
		return SdkResultScript.failure("GAME_SESSION_NOT_READY", "Room start result did not return game_session_id")
	if not str(options.get("transfer_id", "")).is_empty():
		return await create_transfer_grant(str(options.transfer_id), options)
	var cancelled: Callable = options.get("cancelled", Callable())
	var protocol_default := not options.has("grant_timeout_seconds") and grant_timeout_seconds == 60.0
	var started := Time.get_ticks_msec()
	var timeout := float(options.get("grant_timeout_seconds", grant_timeout_seconds))
	var grant_options := options.duplicate(true)
	grant_options["game_session_id"] = game_session_id
	var combined: Callable = options.get("_grant_attach", Callable())
	if combined.is_valid():
		var result := await _request_grant_attach(game_session_id, grant_options)
		if result.ok: return _require_join_ticket(result)
		# Only explicit pre-issuance refusal can use the ordinary wait protocol.
		# Timeouts, malformed success and post-issuance errors remain terminal.
		var pre_auth_refusal := result.status_code == 401 and result.error != null and result.error.code == "AUTH_INVALID"
		if not pre_auth_refusal and (result.error == null or result.error.code not in ["RUNTIME_NOT_READY", "RTC_GRANT_ATTACH_UNSUPPORTED"]):
			return result
		# A pre-issuance refusal consumes this one combined attempt. Keep the
		# original key, but do not send it again after the fallback observation.
		options = options.duplicate(true)
		options.erase("_grant_attach")
		grant_options.erase("_grant_attach")
		if options.has("_connection_deadline_msec"):
			timeout = minf(timeout, float(int(options._connection_deadline_msec) - Time.get_ticks_msec()) / 1000.0)
			if timeout <= 0:
				return SdkResultScript.failure("CONNECTION_TIMEOUT", "Connection preparation deadline expired", 409)
	var use_early := _can_wait_in_grant(game_session_id, options, timeout)
	if use_early:
		# One key owns the early request and its legacy fallback. Non-target
		# flows retain the original key generation at ordinary issuance.
		if str(grant_options.get("idempotency_key", "")).is_empty():
			grant_options["idempotency_key"] = _default_idempotency_key(game_session_id)
		if cancelled.is_valid() and cancelled.call():
			return SdkResultScript.failure("CONNECTION_CANCELLED", "Connection preparation was cancelled", 409)
		var generation := _auth_generation()
		var early_options := grant_options.duplicate(true)
		early_options["_wait_until_connectable_ms"] = int(minf(10.0, timeout - 2.0) * 1000)
		early_options["timeout_seconds"] = timeout
		var diagnostic := EntryProbe.new("connection_wait_grant", {"game_session_id": game_session_id}, _entry_telemetry.get_ref() if _entry_telemetry != null else null)
		var early: SdkDataResult = await create_connection_grant(game_session_id, early_options)
		if cancelled.is_valid() and cancelled.call():
			diagnostic.finish("cancelled")
			return SdkResultScript.failure("CONNECTION_CANCELLED", "Connection preparation was cancelled", 409)
		if not _is_auth_current(generation):
			diagnostic.finish("identity_changed")
			return SdkResultScript.failure("AUTH_CANCELLED", "Connection identity changed during preparation", 409)
		if early.ok:
			diagnostic.bind(early.data)
			diagnostic.finish("ok")
			return early
		# Only explicit not-ready / unsupported-option responses are known not
		# to have issued a ticket. Unknown outcomes retain normal retry ownership.
		var fallback := early.error != null and (early.error.code == "RUNTIME_NOT_READY" or (early.status_code == 400 and early.error.code == "INVALID_ARGUMENT"))
		diagnostic.finish("fallback" if fallback else "failed", EntryProbe.result_metrics(early, not fallback))
		if not fallback:
			return early
	var wait_options := options.duplicate(true)
	if use_early: wait_options["_connection_started_msec"] = started
	var wait_result: SdkDataResult = await wait_until_connectable(game_session_id, timeout, cancelled, protocol_default, wait_options)
	if not wait_result.ok:
		return wait_result
	if cancelled.is_valid() and cancelled.call():
		return SdkResultScript.failure("CONNECTION_CANCELLED", "Connection preparation was cancelled", 409)
	if options.has("_connection_deadline_msec"):
		var remaining := float(int(options._connection_deadline_msec) - Time.get_ticks_msec()) / 1000.0
		if remaining <= 0:
			return SdkResultScript.failure("RUNTIME_NOT_READY", "Connection deadline expired before issuance", 409)
		grant_options["timeout_seconds"] = remaining
	var result: SdkDataResult = await create_connection_grant(game_session_id, grant_options)
	if cancelled.is_valid() and cancelled.call():
		return SdkResultScript.failure("CONNECTION_CANCELLED", "Connection preparation was cancelled", 409)
	# Ready is an observation: replacement may race the following grant request.
	# Never hand a different selected generation to the transport owner.
	if result.ok and options.has("expected_runtime_epoch"):
		if not WireFields.unsigned(result.data.get("runtime_epoch"), 1):
			return SdkResultScript.failure("RUNTIME_STATUS_INVALID", "Connection grant has an invalid runtime epoch", 502)
		if result.data.runtime_epoch != options.expected_runtime_epoch:
			return SdkResultScript.failure("WORLD_GENERATION_CHANGED", "The selected server instance changed; select a server again", 409)
	return result

func _request_grant_attach(session_id: String, options: Dictionary) -> SdkDataResult:
	var generation := _auth_generation()
	var cancelled: Callable = options.get("cancelled", Callable())
	var combined: Callable = options.get("_grant_attach", Callable())
	var diagnostic := EntryProbe.new("connection_grant_attach", {"game_session_id": session_id}, _entry_telemetry.get_ref() if _entry_telemetry != null else null)
	var result: SdkDataResult = await combined.call(session_id, options)
	if result.ok: diagnostic.bind(result.data)
	diagnostic.finish("ok" if result.ok else "failed", {} if result.ok else EntryProbe.result_metrics(result))
	if (cancelled.is_valid() and cancelled.call()) or not _is_auth_current(generation):
		return SdkResultScript.failure("CONNECTION_CANCELLED", "Connection preparation was cancelled", 409)
	return result

func _can_wait_in_grant(game_session_id: String, options: Dictionary, timeout: float) -> bool:
	# World/transfer progress and explicitly selected generations keep their
	# existing observation protocol. Ordinary games need no new integration.
	return not game_session_id.begins_with("world:") and not options.has("expected_runtime_epoch") \
		and bool(options.get("early_grant", true)) and timeout > 2.0 \
		and bool(options.get("require_signaling_capability", false)) \
		and "webrtc" in options.get("supported_transports", [])

func prepare_connect_plan(options: Dictionary = {}) -> SdkConnectPlanResult:
	var result: SdkDataResult = await prepare_game_connection(options)
	return ConnectPlanScript.from_connection_result(result, options)

func wait_until_connectable(game_session_id: String, timeout_seconds: float = 60.0, cancelled: Callable = Callable(), protocol_default: bool = false, options: Dictionary = {}) -> SdkDataResult:
	var diagnostic := EntryProbe.new("runtime_wait", {"game_session_id": game_session_id}, _entry_telemetry.get_ref() if _entry_telemetry != null else null)
	var started := int(options.get("_connection_started_msec", Time.get_ticks_msec()))
	var deadline := started + int(timeout_seconds * 1000.0)
	var last_retry_attempt := 0
	while Time.get_ticks_msec() <= deadline:
		if cancelled.is_valid() and cancelled.call():
			diagnostic.finish("cancelled")
			return SdkResultScript.failure("CONNECTION_CANCELLED", "Waiting for Runtime was cancelled", 409)
		var remaining := maxf(float(deadline - Time.get_ticks_msec()) / 1000.0, 0.1)
		var result: SdkDataResult = await _protocol.game_session(game_session_id, {"timeout_seconds": remaining})
		var status_metrics := EntryProbe.result_metrics(result)
		status_metrics["state"] = str(result.data.get("state", ""))
		diagnostic.mark("runtime_status_returned", status_metrics)
		if cancelled.is_valid() and cancelled.call():
			diagnostic.finish("cancelled")
			return SdkResultScript.failure("CONNECTION_CANCELLED", "Waiting for Runtime was cancelled", 409)
		if Time.get_ticks_msec() > deadline:
			break
		if not result.ok:
			if result.status_code == 0 and result.error != null and result.error.code == "HOST_BUSY":
				await _sleep(minf(grant_retry_delay_seconds, maxf(float(deadline - Time.get_ticks_msec()) / 1000.0, 0.0)))
				continue
			diagnostic.finish("failed", EntryProbe.result_metrics(result))
			return result
		var data: Dictionary = result.data
		if protocol_default:
			var release: Variant = data.get("release")
			if release is Dictionary and release.get("gameplay_ready_protocol_version") == "1.0.0":
				deadline = started + 180000
			protocol_default = false
		var state := str(data.get("state", ""))
		if data.has("runtime_epoch") and not WireFields.unsigned(data.runtime_epoch, 1):
			diagnostic.finish("invalid_runtime_epoch", {"http_status": result.status_code, "error_code": "RUNTIME_STATUS_INVALID"})
			return SdkResultScript.failure("RUNTIME_STATUS_INVALID", "Server returned an invalid runtime epoch", 502)
		# A selected epoch must never silently follow a replacement generation.
		if options.has("expected_runtime_epoch") and data.has("runtime_epoch") and data.runtime_epoch != options.expected_runtime_epoch:
			diagnostic.finish("generation_changed")
			return SdkResultScript.failure("WORLD_GENERATION_CHANGED", "The selected server instance changed; select a server again", 409)
		var startup: RefCounted = StartupStatus.from_wire(data.startup) if data.has("startup") else null
		if data.has("startup") and startup == null:
			diagnostic.finish("invalid_startup_status")
			return SdkResultScript.failure("RUNTIME_STATUS_INVALID", "Server returned invalid startup progress", 502)
		if startup != null and startup.retrying and startup.attempt > last_retry_attempt:
			last_retry_attempt = startup.attempt
			var progress: Callable = options.get("_startup_progress", Callable())
			if progress.is_valid(): progress.call(startup.attempt, startup.max_attempts, startup.failure_reason)
			if cancelled.is_valid() and cancelled.call():
				diagnostic.finish("cancelled")
				return SdkResultScript.failure("CONNECTION_CANCELLED", "Waiting for Runtime was cancelled", 409)
		if state == "FAILED" or state == "RELEASED":
			diagnostic.finish("startup_failed")
			var exhausted: bool = startup != null and startup.attempt >= startup.max_attempts
			return SdkResultScript.failure("WORLD_STARTUP_RETRIES_EXHAUSTED" if exhausted else "WORLD_RUNTIME_FAILED",
				"Server startup failed after %d attempts" % startup.attempt if exhausted else "Server instance stopped before it was ready", 503)
		if state == "CONNECTABLE" or state == "ACTIVE":
			diagnostic.finish("connectable")
			return result
		if state == "COMPLETED" or state == "ABORTED":
			diagnostic.finish("session_closed")
			return SdkResultScript.failure("GAME_SESSION_CLOSED", "GameSession has ended: %s" % state, 409, data)
		diagnostic.mark("retry_sleep_started", {"sleep_ms": int(grant_retry_delay_seconds*1000)})
		await _sleep(minf(grant_retry_delay_seconds, maxf(float(deadline - Time.get_ticks_msec()) / 1000.0, 0.0)))
		diagnostic.mark("retry_sleep_returned")
	diagnostic.finish("timeout")
	return SdkResultScript.failure("RUNTIME_NOT_READY", "Timed out waiting for Runtime Ready", 409, {"game_session_id": game_session_id})

func create_connection_grant(game_session_id: String, options: Dictionary = {}) -> SdkDataResult:
	var auth_result := _require_realtime_auth()
	if not auth_result.ok:
		return auth_result
	if auth.has_method("has_controlled_session") and auth.has_controlled_session():
		if "udp" not in options.get("supported_transports", []) or (options.get("world_transfer", false) and not game_session_id.begins_with("world:")):
			return SdkResultScript.failure("HOST_OPERATION_NOT_ALLOWED", "Controlled host currently supports fixed UDP World entry", 400)
		# A game can install the World transfer lifecycle while making an ordinary
		# initial World entry. Actual transfer requests keep their separate API gate.
		options = options.duplicate(true)
		options.supported_transports = ["udp"]
		options.require_signaling_capability = false
	var combined: Callable = options.get("_grant_attach", Callable())
	if game_session_id.begins_with("world:") and combined.is_valid():
		var combined_result := await _request_grant_attach(game_session_id, options)
		var observer: Callable = options.get("_observe_grant_issuance", Callable())
		if observer.is_valid(): observer.call(combined_result.copy())
		if combined_result.ok: return _require_join_ticket(combined_result)
		# The lifecycle owns Ready-to-not-ready observation. Unknown or issued
		# outcomes cannot select HTTP; explicit refusal keeps the frozen key.
		var refused := combined_result.error != null and (combined_result.error.code == "RTC_GRANT_ATTACH_UNSUPPORTED" or (combined_result.status_code == 401 and combined_result.error.code == "AUTH_INVALID"))
		if not refused: return combined_result
	var idempotency_key := str(options.get("idempotency_key", ""))
	if idempotency_key == "":
		idempotency_key = _default_idempotency_key(game_session_id)
	var result := _require_join_ticket(await _protocol.create_grant(game_session_id, client_instance_id, idempotency_key, options))
	# Lifecycle may speculate from a Ready snapshot, but only the issuer's
	# explicit refusal permits fallback. A later capability failure does not.
	var issuance_observer: Callable = options.get("_observe_grant_issuance", Callable())
	if issuance_observer.is_valid(): issuance_observer.call(result.copy())
	var cancelled: Callable = options.get("cancelled", Callable())
	if options.has("_wait_until_connectable_ms") and cancelled.is_valid() and cancelled.call():
		return SdkResultScript.failure("CONNECTION_CANCELLED", "Connection preparation was cancelled", 409)
	return await _complete_grant_signaling(game_session_id, result, bool(options.get("require_signaling_capability", false)))

func _complete_grant_signaling(game_session_id: String, result: SdkDataResult, required: bool) -> SdkDataResult:
	if not result.ok or not _grant_uses_webrtc(result) or not required:
		return result
	var data: Dictionary = result.data
	if not _signaling_token(data).is_empty():
		return result
	var capability := await create_signaling_capability(game_session_id,
		str(data.get("connection_attempt_id", "")),
		str(data.get("connection_grant_id", data.get("grant_id", ""))))
	if not capability.ok:
		return capability
	return _merge_signaling_capability(result, capability.data)

func world_transfer_status(transfer_id: String, options: Dictionary = {}) -> SdkDataResult:
	var checked := _require_realtime_auth()
	return await _protocol.world_transfer_status(transfer_id, options) if checked.ok else checked

func cancel_world_transfer(transfer_id: String, revision: int, options: Dictionary = {}) -> SdkDataResult:
	var checked := _require_realtime_auth()
	return await _protocol.cancel_world_transfer(transfer_id, revision, options) if checked.ok else checked

func create_transfer_grant(transfer_id: String, options: Dictionary) -> SdkDataResult:
	var checked := _require_realtime_auth()
	if not checked.ok: return checked
	if auth.has_method("has_controlled_session") and auth.has_controlled_session():
		if "udp" not in options.get("supported_transports", []):
			return SdkResultScript.failure("HOST_OPERATION_NOT_ALLOWED", "Controlled host requires fixed UDP transfer entry", 400)
		# Match ordinary controlled grants when the game offers several transports.
		options = options.duplicate(true)
		options.supported_transports = ["udp"]
		options.require_signaling_capability = false
	var key := str(options.get("idempotency_key", ""))
	if transfer_id.is_empty() or key.is_empty(): return SdkResultScript.failure("WORLD_TRANSFER_INVALID", "Transfer and frozen grant key are required", 400)
	var result := _require_join_ticket(await _protocol.create_transfer_grant(transfer_id, client_instance_id, key, options))
	if not result.ok or not _grant_uses_webrtc(result) or not bool(options.get("require_signaling_capability", false)): return result
	if not _signaling_token(result.data).is_empty(): return result
	var session_id := str(result.data.get("game_session_id", result.data.get("session_id", "")))
	var capability := await create_signaling_capability(session_id, str(result.data.get("connection_attempt_id", "")), str(result.data.get("connection_grant_id", result.data.get("grant_id", ""))))
	return _merge_signaling_capability(result, capability.data) if capability.ok else capability

## Returns the short-lived WebRTC capability bound to one already-issued
## connection grant. MultiplayerPeerSession consumes it through the managed
## multiplayer path so games do not need to read SDK-owned connection state.
func create_signaling_capability(game_session_id: String, connection_attempt_id: String, connection_grant_id: String) -> SdkDataResult:
	var auth_result := _require_realtime_auth()
	if not auth_result.ok:
		return auth_result
	if game_session_id.is_empty() or connection_attempt_id.is_empty() or connection_grant_id.is_empty():
		return SdkResultScript.failure("SIGNALING_CAPABILITY_ARGUMENTS_REQUIRED",
			"Signaling capability requires a session, attempt and grant", 422)
	return await _protocol.create_signaling_capability(game_session_id, connection_attempt_id, connection_grant_id)

func _grant_uses_webrtc(result: SdkDataResult) -> bool:
	var data: Variant = result.data
	return data is Dictionary and ConnectionCodec.uses_transport(data, "webrtc")

func _signaling_token(data: Dictionary) -> String:
	return str(ConnectionCodec.signaling_capability(data).get("signaling_token", "")).strip_edges()

func _merge_signaling_capability(result: SdkDataResult, capability: Variant) -> SdkDataResult:
	if not capability is Dictionary or str(capability.get("signaling_token", "")).strip_edges().is_empty():
		return SdkResultScript.failure("SIGNALING_CAPABILITY_INVALID", "WebRTC signaling capability is incomplete", 502)
	var merged := result.copy()
	var data: Dictionary = merged.data
	for key in ["signaling_token", "signaling_version", "ice_servers"]:
		if capability.has(key):
			data[key] = capability[key]
	merged.data = data
	return merged

func connection_attempt(game_session_id: String, attempt_id: String) -> SdkDataResult:
	var auth_result := _require_realtime_auth()
	if not auth_result.ok:
		return auth_result
	return await _protocol.connection_attempt(game_session_id, attempt_id)

func refresh_join_ticket(game_session_id: String, attempt_id: String, idempotency_key: String = "") -> SdkDataResult:
	var auth_result := _require_realtime_auth()
	if not auth_result.ok:
		return auth_result
	var auth_generation := _auth_generation()
	var pending_key := "%s\n%s" % [game_session_id, attempt_id]
	var existing: RefreshOperation = _refresh_pending.get(pending_key)
	if existing != null and not existing.cancelled:
		if existing.auth_generation == auth_generation:
			var pending_operation := existing
			await pending_operation.finished
			return pending_operation.result
		existing.cancelled = true
		existing.complete(SdkResultScript.failure("AUTH_CANCELLED", "Authentication was changed during ticket refresh", 409))
	if idempotency_key == "":
		idempotency_key = _default_idempotency_key("%s/%s/ticket" % [game_session_id, attempt_id])
	var pending := RefreshOperation.new()
	pending.auth_generation = auth_generation
	pending.session_id = game_session_id
	pending.attempt_id = attempt_id
	_refresh_pending[pending_key] = pending
	_run_refresh(game_session_id, attempt_id, idempotency_key, pending_key, pending)
	if (pending.result == null):
		await pending.finished
	return pending.result

func _has_realtime_auth() -> bool:
	return not access_token.is_empty() or (is_instance_valid(_client) and _client.has_realtime_auth()) \
		or (auth != null and auth.has_method("has_controlled_session") and auth.has_controlled_session())

func _require_realtime_auth() -> SdkDataResult:
	if not _has_realtime_auth():
		return SdkResultScript.failure("REALTIME_AUTH_REQUIRED", "Complete Multiplayer realtime authentication first", 401)
	return SdkResultScript.success()

func _require_join_ticket(result: SdkDataResult) -> SdkDataResult:
	if not result.ok:
		return result
	var data: Dictionary = result.data
	var ticket: Variant = data.get("ticket", data.get("join_ticket", {}))
	var ticket_data: Dictionary = {}
	if ticket is Dictionary and ticket.has("ok"):
		ticket_data = ticket.get("data", {}) if ticket.get("data", {}) is Dictionary else {}
	else:
		ticket_data = ticket if ticket is Dictionary else {}
	var ticket_state := str(data.get("ticket_state", ticket_data.get("ticket_state", ""))).to_upper()
	if ticket_state == "INVALIDATED":
		return SdkResultScript.failure("CONNECTION_INVALIDATED", "Runtime replaced this connection; prepare a new connection", 409)
	if ticket_state in ["CONNECTED", "CONSUMED", "USED"] or bool(ticket_data.get("consumed", false)):
		return SdkResultScript.failure("JOIN_TICKET_CONSUMED", "JoinTicket has already been consumed", 409)
	if str(ticket_data.get("token", "")) != "":
		if ConnectionCodec.ticket_generation(data) < 0:
			return SdkResultScript.failure("JOIN_TICKET_UNAVAILABLE", "Server did not return a ticket generation", 502)
		if ticket is Dictionary and not ticket.has("ok"):
			var normalized := result.copy()
			var normalized_data := data.duplicate(true)
			normalized_data["ticket"] = SdkResultScript.success(ticket_data).to_wire()
			normalized_data.erase("join_ticket")
			normalized.data = normalized_data
			return normalized
		return result
	return SdkResultScript.failure("JOIN_TICKET_UNAVAILABLE", "Server did not return a usable JoinTicket", 409)

func _run_refresh(game_session_id: String, attempt_id: String, idempotency_key: String, pending_key: String, pending: RefreshOperation) -> void:
	var result: SdkDataResult = await _protocol.refresh_ticket(game_session_id, attempt_id, idempotency_key)
	if not _is_auth_current(pending.auth_generation):
		result = SdkResultScript.failure("AUTH_CANCELLED", "Authentication was changed during ticket refresh", 409)
	elif result.ok:
		result = _require_join_ticket(result)
	if _refresh_pending.get(pending_key) == pending:
		_refresh_pending.erase(pending_key)
	if pending.cancelled:
		return
	pending.complete(result)

func _auth_generation() -> int:
	return int(auth.generation) if auth != null else -1

func _is_auth_current(generation: int) -> bool:
	return auth != null and _auth_generation() == generation and _has_realtime_auth()

func _default_idempotency_key(scope: String) -> String:
	return "%s-%s-%d" % [client_instance_id, scope.replace("/", "-"), Time.get_ticks_msec()]

func _sleep(seconds: float) -> void:
	var tree := Engine.get_main_loop()
	if tree is SceneTree:
		await tree.create_timer(seconds, true, false, true).timeout
