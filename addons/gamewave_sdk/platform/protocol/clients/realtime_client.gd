extends RefCounted

const Launch := preload("res://addons/gamewave_sdk/platform/contracts/common/capability_launch.gd")
const Transport := preload("res://addons/gamewave_sdk/platform/transport/websocket/websocket_transport.gd")
const Result := preload("res://addons/gamewave_sdk/platform/contracts/common/sdk_data_result.gd")
const Fields := preload("res://addons/gamewave_sdk/platform/contracts/common/wire_fields.gd")
const DiagnosticCodes := preload("res://addons/gamewave_sdk/platform/contracts/connection/connection_diagnostic_codes.gd")
const Pending := preload("res://addons/gamewave_sdk/platform/contracts/common/pending_request.gd")
const OpenProbe := preload("res://addons/gamewave_sdk/platform/diagnostics/lobby_open_probe.gd")
const LobbyCodec := preload("res://addons/gamewave_sdk/platform/protocol/codec/lobby_codec.gd")

signal connected()
signal disconnected()
signal connection_finished(result: SdkDataResult)
signal message_received(message: Dictionary)
signal world_transfer_connect_frame(message: Dictionary)
signal recovery_required()
signal command_finished(command_id: String, op: String, outcome: String)
## Internal observations contain only bounded reasons and numeric protocol facts.
signal control_diagnostic(properties: Dictionary)
## RTC signaling frames are a control-plane exchange between two endpoints: they
## carry no command id, so they are routed here instead of the request table.
signal rtc_event_received(event: Dictionary)

const RTC_BACKLOG_LIMIT := 64
const HEARTBEAT_INTERVAL_SECONDS := 15.0
## An RTC frame can arrive between the socket handshake and the adapter that
## consumes it. The backlog is bounded and handed over exactly once, so a late
## subscriber does not lose the pairing it was about to answer.
const RTC_EVENT_PREFIX := "rtc_"
# Confirmed transient RFC 6455 close codes during handshake.
# remote_close_code == -1 (no close frame received) is also transient unless
# the controlled capability launch itself was retired: native WebSocketPeer
# and older mobile hosts report -1 on pre-open TCP/TLS/upgrade drops.
const _TRANSIENT_CLOSE_CODES := [1001, 1005, 1006, 1011, 1012, 1013, 1014]
# Confirmed transient transport connect/receive/send errors. Local config or
# authorization failures (such as ERR_INVALID_PARAMETER, ERR_UNAUTHORIZED, or
# URL/subprotocol validation codes) stay terminal 400.
const _TRANSIENT_CONNECT_CODES := [&"WEBSOCKET_CONNECT_FAILED", &"CONNECT_FAILED", &"WEBSOCKET_RECEIVE_FAILED"]
const _TRANSIENT_TRANSPORT_ERRORS := [
	FAILED,
	ERR_UNAVAILABLE,
	ERR_CANT_OPEN,
	ERR_CANT_CREATE,
	ERR_TIMEOUT,
	ERR_CANT_CONNECT,
	ERR_CANT_RESOLVE,
	ERR_CONNECTION_ERROR,
	ERR_BUSY,
]

var generation := 0
var _rtc_backlog: Array[Dictionary] = []
var _rtc_consumers := 0
var _rtc_backlog_enabled := true
var request_timeout_seconds := 8.0
var _client: Node
var _transport: Variant
var _owns_transport := true
var _using_lobby_gateway := false
var _hello_received := false
var _connected := false
var _closed := false
var _stream_epoch := 0
var _sequence := 0
var _command_prefix := ""
var _connecting: RefCounted
var _initial_world_entry: CommandRequest
var _initial_world_current: Callable
var _world_upgrade_attempt: CommandRequest
var _pending: Dictionary = {}
var _heartbeat: Timer
var lobby_recovery_version := 0
var lobby_restore_version := 0
var _match_play_version := 0
var _match_play_enabled := false
var rtc_grant_attach_version := 0
var rtc_world_grant_attach_version := 0
var world_entry_version := 0
var world_entry_selected_version := 0
var world_entry_idle_version := 0
var world_transfer_connect_version := 0
var world_transfer_control_owner: WeakRef
var _world_transfer_connect_cid := ""
class PreparedRTC extends RefCounted:
	var generation: int
	var session_id: String
	var attempt_id: String
	var grant_id: String
	var key: String
	var ready: Dictionary
var _prepared_rtc: PreparedRTC
var _rtc_preparation_owner := -1
var _retired_rtc_commands: Dictionary[String, int] = {}
var recovery_deadline_msec := 0
var mutations_paused := false
var _user_id := ""
var _client_id := ""
var _session_id := ""
var _received_seq := 0
var terminal_control_error: SdkDataResult
var last_launch_retired := false
const MAX_INFLIGHT_MUTATIONS := 16
const IDLE_PROBE_INTERVAL_MSEC := 5000
const IDLE_PROBE_TIMEOUT_SECONDS := 6.0
const _POST_STALL_POLL_GAP_MSEC := 1000
const _CONTROLLED_POST_STALL_GRACE_MSEC := 4000
const _CONTROLLED_CONNECT_GRACE_MIN_POLLS := 2
const _CONTROLLED_CONNECT_STALL_HARD_CAP_MSEC := 8000
var _last_received_msec := 0
const RECOVERABLE_COMMANDS := ["lobby_create", "lobby_join", "lobby_start", "match_play"]
const COMMAND_RETENTION_MSEC := 24 * 60 * 60 * 1000
const WORLD_ENTRY_WAIT_MSEC := 90000
const WORLD_ENTRY_DELIVERY_GRACE_MSEC := 2000
class CommandRequest extends "res://addons/gamewave_sdk/platform/contracts/common/pending_request.gd":
	var command_id: String
	var wire_cid: String
	var op: String
	var payload: Dictionary
	var response_key: String
	var outcome := "NOT_SENT"
	var user_id: String
	var client_id: String
	var session_id: String
	var created_msec: int
	var sent_msec := 0
	var deadline_msec := 0
	var armed_deadline_msec := 0
	var sent_poll_count := 0
	var stall_grace_used := false
	var diagnostic_generation := 0
	var entry_observation: RefCounted
	var recovery_result: SdkDataResult
	var match_play_owner: Callable
	var match_receipt_needs_restore := false
	var upgrade_uncertain := false # An earlier Upgrade may already have committed this staged entry.
	var upgrade_taken := false
	var terminal_close_error: SdkDataResult
	var merged_world_init := false
	var world_deadline_known := false
	var initial_create := false
	var cancelled_initial := false
	var initial_cleanup := false
	var cancel_join: CommandRequest
	var cancel_operation: CommandRequest

	func _match_play_owner_retired() -> bool:
		return match_play_owner.is_valid() and not match_play_owner.call()

class InitialCreate extends RefCounted:
	var command: CommandRequest
	var cid: String
	var reply: Dictionary = {}
	var attempts := 0
	var broadcast: Dictionary = {}

var _initial_create: InitialCreate
var _retired_initial_cid := ""
var _retired_initial_room := ""
var _settling_initial := false
const INITIAL_CREATE_FALLBACK_SECONDS := 0.1

var _rtc_diagnostic_generation := -1
var _rtc_failure_diagnostics := 0

var _recovery_commands: Array[CommandRequest] = []

func set_command_identity(user_id: String, client_id: String, session_id: String) -> void:
	if user_id != _user_id or client_id != _client_id or session_id != _session_id:
		_retire_initial_lobby_create()
		_clear_initial_world_entry(_initial_world_entry)
	_user_id = user_id
	_client_id = client_id
	_session_id = session_id
	terminal_control_error = null
	last_launch_retired = false

func command_outcomes() -> Array[Dictionary]:
	var output: Array[Dictionary] = []
	for request in _recovery_commands:
		output.append({"command_id": request.command_id, "op": request.op, "outcome": request.outcome})
	return output

func _retired_match_play_in_flight() -> bool:
	for request: CommandRequest in _pending.values():
		if request.result == null and request._match_play_owner_retired():
			return true
	return false

func _init(client: Node = null, transport: Variant = null) -> void:
	_client = client
	_transport = transport
	_owns_transport = transport == null
	_command_prefix = _new_command_prefix()

func configure(client: Node) -> void:
	close_socket()
	_client = client

func is_connected_to_service() -> bool:
	return _connected

## Internal bounded acquisition reports [code]WEBSOCKET_CONNECT_TIMEOUT[/code]
## if the attempt expires before the lobby hello.
## [code]WEBSOCKET_CONNECT_FAILED[/code] can require retrying on a compatible
## node when a first World command may already have committed.
func connect_socket(timeout: int = 10, deadline_msec: int = 0) -> SdkDataResult:
	if _owns_transport and Launch.is_unsupported_host():
		return Result.failure(Launch.unsupported_host_code(), Launch.unsupported_host_message(), 400 if Launch.view() != null else 426)
	if not is_instance_valid(_client):
		return Result.failure("MULTIPLAYER_CLIENT_NOT_CONFIGURED", "Multiplayer HTTP client is not configured")
	if _connected:
		# An established socket is reused as-is. connect_socket_ticket() opens the
		# same socket for a Dedicated Server, which by design carries no user
		# realtime token, so the user-auth gate below must not reject the commands
		# that server sends over its ticket-authenticated socket.
		return Result.success({"status": "already_connected"})
	var authenticated: bool = _client.has_realtime_auth() if _client.has_method("has_realtime_auth") else not _client.realtime_access_token.is_empty()
	if not authenticated:
		return Result.failure("REALTIME_AUTH_REQUIRED", "Complete Multiplayer realtime authentication first", 401)
	if _connecting != null:
		var pending_operation := _connecting
		if deadline_msec > 0:
			while pending_operation.result == null and Time.get_ticks_msec() < deadline_msec:
				await _client.get_tree().process_frame
			if pending_operation.result == null:
				return Result.failure("WEBSOCKET_CONNECT_TIMEOUT", "Lobby WebSocket connection timed out", 504)
		else:
			await pending_operation.finished
		return pending_operation.result
	_closed = false
	last_launch_retired = false
	generation += 1
	var operation := Pending.new()
	_connecting = operation
	var initial_ticket := ""
	# Region proof must be bound at ticket issuance. A prefetched ordinary ticket
	# carries no regional intent. Hosted Web already obtains its ticket here.
	if _client is PlatformClient and _client._initial_socket_ticket_provider.is_valid() \
			and not (_initial_world_entry != null and _initial_world_entry.payload.has("network_region_id")):
		initial_ticket = _client._initial_socket_ticket_provider.call(timeout * 1000 + 1000)
	# Auth atomically consumes the optional material. A rejected handshake uses
	# the existing retry owner, which requests a fresh ticket on its next attempt.
	_connect_with_ticket(initial_ticket, timeout, generation, operation, true, deadline_msec)
	if (operation.result == null):
		await operation.finished
	return operation.result

## Server-side handoff path. Runtime Host supplies a one-shot socket ticket in
## the protected capability file, so a Dedicated Server can create its own
## lobby socket without user realtime authentication or player-socket reuse.
func connect_socket_ticket(socket_ticket: String, timeout: int = 10) -> SdkDataResult:
	if not is_instance_valid(_client):
		return Result.failure("MULTIPLAYER_CLIENT_NOT_CONFIGURED", "Multiplayer HTTP client is not configured")
	if socket_ticket.strip_edges().is_empty():
		return Result.failure("SOCKET_TICKET_UNAVAILABLE", "A server socket ticket is required", 401)
	if _connected:
		return Result.success({"status": "already_connected"})
	if _connecting != null:
		var pending_operation := _connecting
		await pending_operation.finished
		return pending_operation.result
	_closed = false
	last_launch_retired = false
	generation += 1
	var operation := Pending.new()
	_connecting = operation
	_connect_with_ticket(socket_ticket.strip_edges(), timeout, generation, operation)
	if (operation.result == null):
		await operation.finished
	return operation.result

func _connect_with_ticket(socket_ticket: String, timeout: int, attempt: int, operation: RefCounted, observe_player_open := false, deadline_msec: int = 0) -> void:
	if operation.result != null or attempt != generation:
		return
	_hello_received = false
	lobby_recovery_version = 0
	lobby_restore_version = 0
	_match_play_version = 0
	_match_play_enabled = false
	rtc_grant_attach_version = 0
	rtc_world_grant_attach_version = 0
	world_entry_version = 0
	world_entry_selected_version = 0
	world_entry_idle_version = 0
	world_transfer_connect_version = 0
	_world_transfer_connect_cid = ""
	_received_seq = 0
	if _owns_transport:
		_transport = Transport.new()
		_client.add_child(_transport)
	_bind_transport()
	var transport: Variant = _transport
	if recovery_deadline_msec > 0:
		deadline_msec = mini(deadline_msec, recovery_deadline_msec) if deadline_msec > 0 else recovery_deadline_msec
	var ticket_result := Result.success({"socket_ticket": socket_ticket}) if not socket_ticket.is_empty() else await _issue_socket_ticket(attempt, deadline_msec)
	if operation.result != null or attempt != generation:
		return
	if not ticket_result.ok:
		_finish_connect(operation, ticket_result)
		return
	if deadline_msec > 0 and Time.get_ticks_msec() >= deadline_msec:
		_finish_connect(operation, Result.failure("WEBSOCKET_CONNECT_TIMEOUT", "Lobby WebSocket connection timed out", 504))
		return
	var resolved_ticket := str(ticket_result.data.get("socket_ticket", "")).strip_edges()
	if resolved_ticket.is_empty():
		_finish_connect(
			operation,
			Result.failure(
				"SOCKET_TICKET_UNAVAILABLE",
				"Multiplayer service returned an empty WebSocket socket ticket",
				502
			)
		)
		return
	var query := {
		"format": "json",
		"ticket": resolved_ticket,
	}
	if _client.network_region != null: query["network_region_protocol_version"] = "1"
	if observe_player_open:
		query["grant_view_version"] = "1"
		query["rtc_grant_attach_version"] = "1"
		query["rtc_world_grant_attach_version"] = "1"
		query["world_entry_version"] = "1"
		query["world_entry_selected_version"] = "1"
		query["world_entry_idle_version"] = "1"
		query["world_transfer_connect_version"] = "1"
		query["lobby_restore_version"] = "1"
		query["match_play_version"] = "1"
		var initial := _initial_create_query()
		if not initial.is_empty(): query["initial_lobby_create"] = initial
	var gateway := ""
	_using_lobby_gateway = false
	if observe_player_open and _owns_transport and _client is PlatformClient and _client._lobby_gateway_base_url.is_valid():
		gateway = _client._lobby_gateway_base_url.call()
		_using_lobby_gateway = not gateway.is_empty()
		_diagnose("lobby_gateway_route", {"gateway_selected": _using_lobby_gateway})
	if observe_player_open and _owns_transport and not _using_lobby_gateway:
		var entry := _prepare_world_upgrade()
		if not entry.is_empty():
			var entry_key := "initial_selected_world_enter" if _staged_selected_world() else "initial_world_enter"
			if _staged_idle_world():
				entry_key = "initial_idle_world_enter"
			query[entry_key] = entry
			query["world_entry_init_version"] = "1"
	var url: String = _client.websocket_url("/v1/ws", query) if gateway.is_empty() else _client.websocket_url("/v1/ws", query, gateway)
	var transport_options := {"url": url, "connect_timeout": timeout, "max_receive_bytes": 1024 * 1024, "_connect_deadline_msec": deadline_msec}
	if observe_player_open and _owns_transport:
		if Launch.is_unsupported_host():
			_finish_connect(operation, Result.failure(Launch.unsupported_host_code(), Launch.unsupported_host_message(), 400 if Launch.view() != null else 426))
			return
		if Launch.is_configured():
			transport_options["_controlled_realtime"] = true
	if observe_player_open and _owns_transport and _client is PlatformClient:
		var open_scope := {"session_id": _session_id}
		if _client.pre_entry_diagnostics != null: open_scope.merge(_client.pre_entry_diagnostics.scope())
		transport_options["_open_probe"] = OpenProbe.new(_client.get_tree(), open_scope, _client.entry_telemetry.get_ref() if _client.entry_telemetry != null else null)
	var connect_started_msec := Time.get_ticks_msec()
	var error: Error = _transport.connect_transport(transport_options)
	if _transport != transport:
		return
	if error != OK:
		var failure_code: StringName = _transport.last_error_code if _transport is Transport and not _transport.last_error_code.is_empty() else &"WEBSOCKET_CONNECT_FAILED"
		var launch_retired: bool = _transport is Transport and _transport._is_launch_retired()
		last_launch_retired = launch_retired
		_finish_connect(operation, Result.failure("WEBSOCKET_CONNECT_FAILED", "Unable to start lobby WebSocket connection", _handshake_failure_status(failure_code, error, -1, launch_retired)))
		return
	var deadline := connect_started_msec + timeout * 1000
	if deadline_msec > 0:
		deadline = mini(deadline, deadline_msec)
	var connect_stall_grace_used := false
	var connect_grace_hard_deadline := 0
	var connect_grace_started_poll_count := 0
	while operation.result == null and attempt == generation and _transport == transport:
		var now := Time.get_ticks_msec()
		if deadline_msec <= 0 and not connect_stall_grace_used and is_instance_valid(_transport) and _transport.has_method("_connect_grace_deadline_value"):
			var transport_grace := int(_transport._connect_grace_deadline_value())
			if transport_grace > 0:
				connect_stall_grace_used = true
				deadline = transport_grace
				connect_grace_hard_deadline = int(_transport._connect_grace_hard_deadline_value()) if _transport.has_method("_connect_grace_hard_deadline_value") else transport_grace
				connect_grace_started_poll_count = int(_transport._connect_grace_started_poll_count_value()) if _transport.has_method("_connect_grace_started_poll_count_value") else _transport_poll_count()
		var controlled := _transport_is_controlled()
		var launch_retired: bool = _transport is Transport and _transport._is_launch_retired()
		# SceneTree emits process_frame before Node::_process(). Before deciding
		# connect timeout on any frame at or past deadline, synchronously drain
		# a live controlled capability socket once for this frame so buffered
		# open + hello + world_entry_result frames are not discarded by close().
		if now >= deadline and not launch_retired and not (_hello_received and _transport.is_connected_to_transport()) \
				and controlled and is_instance_valid(_transport) \
				and _transport.has_method("_poll_for_frame") and not _transport._has_polled_this_frame():
			_transport._poll_for_frame()
			if operation.result != null or attempt != generation or _transport != transport:
				return
			now = Time.get_ticks_msec()
			launch_retired = _transport is Transport and _transport._is_launch_retired()
			if deadline_msec <= 0 and not connect_stall_grace_used and is_instance_valid(_transport) and _transport.has_method("_connect_grace_deadline_value"):
				var post_poll_grace := int(_transport._connect_grace_deadline_value())
				if post_poll_grace > 0:
					connect_stall_grace_used = true
					deadline = post_poll_grace
					connect_grace_hard_deadline = int(_transport._connect_grace_hard_deadline_value()) if _transport.has_method("_connect_grace_hard_deadline_value") else post_poll_grace
					connect_grace_started_poll_count = int(_transport._connect_grace_started_poll_count_value()) if _transport.has_method("_connect_grace_started_poll_count_value") else _transport_poll_count()
		# Controlled sockets prioritize delivering an already-open + hello
		# connection drained on this frame (including post-stall recovery and
		# exact deadline frames); uncontrolled sockets retain the strict check.
		var allow_ready := (controlled and not launch_retired) or deadline_msec <= 0 or now < deadline
		if allow_ready and not launch_retired and _hello_received and _transport.is_connected_to_transport():
			if _initial_world_requires_replay() and not _supports_staged_world_protocol():
				_finish_connect(operation, Result.failure("WEBSOCKET_CONNECT_FAILED", "World entry recovery needs a compatible node", 503))
				return
			_connected = true
			_start_heartbeat(attempt)
			connected.emit()
			if attempt == generation:
				_finish_connect(operation, Result.success({"status": "connected", "stream_epoch": _stream_epoch}))
			return
		if now >= deadline:
			if not launch_retired and deadline_msec <= 0 and controlled:
				var stall_threshold := mini(_POST_STALL_POLL_GAP_MSEC, maxi(1, timeout * 1000))
				var last_stall := _transport_last_stall_msec()
				var recent_stall := last_stall >= 0 and last_stall >= connect_started_msec and now - last_stall < _CONTROLLED_POST_STALL_GRACE_MSEC
				if not connect_stall_grace_used and (_transport_poll_gap_msec(now) >= stall_threshold or recent_stall or (_transport_poll_count() < 2 and now - connect_started_msec >= stall_threshold)):
					connect_stall_grace_used = true
					var grace_ms := mini(_CONTROLLED_POST_STALL_GRACE_MSEC, maxi(1, timeout * 1000))
					deadline = now + grace_ms
					connect_grace_hard_deadline = now + mini(_CONTROLLED_CONNECT_STALL_HARD_CAP_MSEC, grace_ms * 2)
					connect_grace_started_poll_count = _transport_poll_count()
					await _client.get_tree().process_frame
					continue
				if connect_stall_grace_used and (_transport_poll_count() - connect_grace_started_poll_count) < _CONTROLLED_CONNECT_GRACE_MIN_POLLS and now < connect_grace_hard_deadline:
					await _client.get_tree().process_frame
					continue
			last_launch_retired = launch_retired
			var timeout_status := 400 if launch_retired else (504 if deadline_msec > 0 else 0)
			_finish_connect(operation, Result.failure("WEBSOCKET_CONNECT_TIMEOUT", "Lobby WebSocket connection timed out", timeout_status))
			return
		await _client.get_tree().process_frame

func _issue_socket_ticket(attempt: int, deadline_msec: int) -> SdkDataResult:
	var body: Variant = null
	var staged := _initial_world_entry
	if staged != null and staged.payload.has("network_region_id") and _initial_world_current.call():
		await _client.refresh_network_region({"deadline_msec": deadline_msec, "cancelled": func() -> bool: return attempt != generation})
		if attempt != generation:
			return Result.failure("CONNECTION_CANCELLED", "World ticket request was retired", 409)
		if _initial_world_entry == staged and _initial_world_current.call():
			var region: NetworkRegionSelection = _client.network_region
			if region == null or region.id != staged.payload.network_region_id \
					or region.game_id != staged.payload.game_id or region.release_id != staged.payload.release_id:
				return Result.failure("CONNECTION_CANCELLED", "World entry region changed before the handshake", 409)
			var selection := region.to_wire()
			selection["game_id"] = region.game_id
			selection["release_id"] = region.release_id
			body = {"world_entry_region": selection}
	var result: SdkDataResult = await _client.request(
		HTTPClient.METHOD_POST,
		"/v1/realtime/socket-tickets",
		body,
		{"use_realtime_auth": true, "deadline_msec": deadline_msec, "retry_realtime_auth": deadline_msec == 0,
		"cancelled": func() -> bool: return attempt != generation}
	)
	if not result.ok:
		if attempt != generation:
			return Result.failure("CONNECTION_CANCELLED", "World ticket request was retired", 409)
		var relaunch := LobbyCodec.playtest_version_changed_result(result)
		if relaunch.error != null and relaunch.error._requires_client_relaunch() and deadline_msec > 0 and Time.get_ticks_msec() >= deadline_msec:
			return Result.failure("RECOVERY_DEADLINE_MISSED", "Socket ticket request exceeded its recovery window", 504)
		return relaunch
	var data: Variant = result.data
	if not (data is Dictionary):
		return Result.failure(
			"SOCKET_TICKET_UNAVAILABLE",
			"Multiplayer service returned an invalid WebSocket socket-ticket response",
			502
		)
	var socket_ticket := str(data.get("socket_ticket", "")).strip_edges()
	if socket_ticket.is_empty():
		return Result.failure(
			"SOCKET_TICKET_UNAVAILABLE",
			"Multiplayer service returned an empty WebSocket socket ticket",
			502
		)
	var normalized := result.copy()
	normalized.data = data.duplicate(true)
	normalized.data["socket_ticket"] = socket_ticket
	return normalized

func _finish_connect(operation: RefCounted, result: SdkDataResult) -> void:
	if operation.result != null:
		return
	if _connecting == operation:
		_connecting = null
	if not result.ok:
		_retire_lobby_gateway()
		_release_transport()
		_retire_world_upgrade(result if _is_terminal_transport_close(result) else Result.failure("WEBSOCKET_CLOSED", "World control connection closed", 409))
	operation.complete(result)
	connection_finished.emit(result.copy())

func close_socket(_code: int = 1000, reason: String = "client_close") -> SdkDataResult:
	return _close_socket_with_status(reason, 409)

func _close_socket_with_status(reason: String, status_code: int) -> SdkDataResult:
	var cancelled := reason not in ["transport_failed", "remote_closed", "connection_failed", "heartbeat_failed"]
	# Local failure releases unbind transport callbacks. Retire before publishing
	# disconnection so the existing recovery owner cannot select this gateway.
	if not cancelled: _retire_lobby_gateway()
	_retire_initial_lobby_create("", cancelled)
	if _connected or _connecting != null:
		_diagnose("local_close", {"close_source": _diagnostic_code(reason, ["client_close", "heartbeat_failed", "transport_failed", "recovery_cancelled", "identity_changed", "shutdown", "provider_replaced", "node_removed"])})
	generation += 1
	lobby_restore_version = 0
	_match_play_version = 0
	_match_play_enabled = false
	rtc_grant_attach_version = 0
	rtc_world_grant_attach_version = 0
	world_entry_version = 0
	world_entry_selected_version = 0
	world_entry_idle_version = 0
	world_transfer_connect_version = 0
	_world_transfer_connect_cid = ""
	_prepared_rtc = null
	_rtc_preparation_owner = -1
	_retired_rtc_commands.clear()
	_rtc_backlog = []
	_rtc_backlog_enabled = true
	_closed = true
	_connected = false
	_hello_received = false
	var connection := _connecting
	_connecting = null
	_release_transport(reason)
	var error := Result.failure("WEBSOCKET_CLOSED", "Lobby connection is closed", status_code)
	_retire_world_upgrade(error)
	var requests := _pending.values()
	_pending.clear()
	for operation in requests:
		if operation.initial_create and cancelled: operation.cancelled_initial = true
		_complete_command(operation, error, false)
	if connection != null:
		connection.complete(error)
		connection_finished.emit(error.copy())
	disconnected.emit()
	return Result.success({"status": "closed", "reason": reason})

func cancel_requests() -> void:
	_cancel_initial_lobby_create()
	var requests := _pending.values()
	_pending.clear()
	for request: CommandRequest in requests:
		if request.initial_create: request.cancelled_initial = true
		_complete_command(request, Result.failure("CONNECTION_CANCELLED", "Control attempt requests were cancelled", 409), false)

## register_rtc_consumer marks a live consumer (the signaling adapter): frames
## delivered while one is attached are consumed from the signal, not buffered.
func register_rtc_consumer() -> void:
	_rtc_consumers += 1
	_rtc_backlog_enabled = true


func unregister_rtc_consumer() -> void:
	_rtc_consumers = maxi(_rtc_consumers - 1, 0)
	if _rtc_consumers == 0:
		# Events arriving after the previous adapter detached belong to its
		# binding generation. Do not replay that handoff window into a new one.
		_rtc_backlog = []
		_rtc_backlog_enabled = false


## take_rtc_backlog returns the RTC frames buffered before a consumer attached
## and clears the buffer, so the same event is never applied twice.
func take_rtc_backlog() -> Array[Dictionary]:
	var buffered := _rtc_backlog
	_rtc_backlog = []
	return buffered

## Internal, single-owner handoff from grant preparation to the RTC adapter.
## No gameplay peer or admission is created by this protocol operation.
func supports_grant_attach() -> bool:
	return is_connected_to_service() and rtc_grant_attach_version == 1 and not mutations_paused and _rtc_consumers == 0

func _supports_world_grant_attach() -> bool:
	return supports_grant_attach() and rtc_world_grant_attach_version == 1

func prepare_grant_attach(session_id: String, options: Dictionary) -> SdkDataResult:
	if not (_supports_world_grant_attach() if session_id.begins_with("world:") else supports_grant_attach()):
		return Result.failure("RTC_GRANT_ATTACH_UNSUPPORTED", "Combined RTC preparation is unavailable", 501)
	if _rtc_preparation_owner == generation or _prepared_rtc != null:
		return Result.failure("JOIN_ATTEMPT_IN_PROGRESS", "An RTC preparation already owns this socket", 409)
	var owner := generation
	var cancelled: Callable = options.get("cancelled", Callable())
	var key := str(options.get("idempotency_key", ""))
	if cancelled.is_valid() and cancelled.call():
		return Result.failure("CONNECTION_CANCELLED", "Connection preparation was cancelled", 409)
	_rtc_preparation_owner = owner
	_rtc_backlog = []
	_rtc_backlog_enabled = true
	var payload := {
		"game_session_id": session_id, "idempotency_key": key,
		"access_token": _client.realtime_access_token,
		"supported_transports": options.get("supported_transports", []),
		"supported_protocol_versions": options.get("supported_protocol_versions", ["1"]),
	}
	var command := "rtc_grant_attach"
	if session_id.begins_with("world:"):
		payload["capabilities"] = preload("res://addons/gamewave_sdk/platform/protocol/clients/multiplayer_client.gd")._grant_capabilities(options)
		payload["expected_game_id"] = str(options.get("expected_game_id", ""))
		payload["expected_client_release_id"] = str(options.get("expected_client_release_id", ""))
		if options.has("expected_runtime_epoch"):
			if not Fields.unsigned(options.expected_runtime_epoch, 1):
				_rtc_preparation_owner = -1
				return Result.failure("RUNTIME_STATUS_INVALID", "Selected World epoch is invalid", 502)
			# A distinct command makes old servers refuse before issuance rather
			# than silently ignore a new JSON assertion. The hello is unchanged.
			command = "rtc_grant_attach_epoch"
			payload["expected_runtime_epoch"] = options.expected_runtime_epoch
	var result := await send_command(command, payload, "rtc_grant", false, minf(float(options.get("grant_timeout_seconds", 60.0)), request_timeout_seconds))
	if _rtc_preparation_owner == owner: _rtc_preparation_owner = -1
	if owner != generation:
		return Result.failure("CONNECTION_CANCELLED", "RTC socket ownership changed", 409)
	if not result.ok:
		# Previous servers reject this unknown rtc_* command before dispatching
		# any issuer, either at the empty-binding gate or the command switch.
		if command == "rtc_grant_attach_epoch" and result.error != null and result.error.code in ["RTC_UNAVAILABLE", "INVALID_ARGUMENT"]:
			return Result.failure("RTC_GRANT_ATTACH_UNSUPPORTED", "Epoch-fenced RTC preparation is unavailable", 501)
		return result
	var raw: Variant = result.data.get("rtc_grant")
	var ready: Variant = result.data.get("rtc_ready")
	var valid_ready: bool = ready is Dictionary and Fields.strings(ready, ["rtc_binding_id", "role"], ["rtc_binding_id", "role"]) \
		and ready.role == "player" and Fields.unsigned(ready.get("local_peer_id"), 2) and ready.local_peer_id <= 2147483647 \
		and ready.get("ice_servers") is Array and ready.get("ice_transport_policy") in ["all", "relay"]
	if not raw is Dictionary or not Fields.strings(raw, ["game_session_id", "connection_attempt_id", "connection_grant_id", "signaling_token"], ["game_session_id", "connection_attempt_id", "connection_grant_id", "signaling_token"]) \
			or raw.game_session_id != session_id or not valid_ready:
		_retire_rtc_reply(ready, owner)
		return Result.failure("MULTIPLAYER_RESPONSE_INVALID", "Combined RTC response is invalid", 502)
	if mutations_paused or (cancelled.is_valid() and cancelled.call()):
		_retire_rtc_reply(ready, owner)
		return Result.failure("CONNECTION_CANCELLED", "Connection preparation was cancelled", 409)
	if command == "rtc_grant_attach_epoch" and (not Fields.unsigned(raw.get("runtime_epoch"), 1) or raw.runtime_epoch != options.expected_runtime_epoch):
		_retire_rtc_reply(ready, owner)
		return Result.failure("WORLD_GENERATION_CHANGED", "The selected server instance changed; select a server again", 409)
	var prepared := PreparedRTC.new()
	prepared.generation = owner
	prepared.session_id = session_id
	prepared.attempt_id = raw.connection_attempt_id
	prepared.grant_id = raw.connection_grant_id
	prepared.key = key
	prepared.ready = ready.duplicate(true)
	_prepared_rtc = prepared
	return Result.success(preload("res://addons/gamewave_sdk/platform/protocol/codec/connection_codec.gd").normalize(raw))

func take_prepared_rtc(session_id: String, attempt_id: String, grant_id: String) -> SdkDataResult:
	var prepared := _prepared_rtc
	if prepared == null: return Result.success()
	if prepared.generation != generation or prepared.session_id != session_id or prepared.attempt_id != attempt_id or prepared.grant_id != grant_id:
		return Result.failure("RTC_PREPARATION_STALE", "RTC preparation belongs to another connection", 409)
	_prepared_rtc = null
	return Result.success({"rtc_ready": prepared.ready.duplicate(true)})

func cancel_prepared_rtc(session_id: String, key: String) -> void:
	var prepared := _prepared_rtc
	if prepared == null or prepared.session_id != session_id or prepared.key != key: return
	_prepared_rtc = null
	_retire_rtc_reply(prepared.ready, prepared.generation)

func _retire_rtc_reply(ready: Variant, owner: int) -> void:
	if owner != generation or not is_connected_to_service() or not ready is Dictionary or not ready.get("rtc_binding_id") is String or ready.rtc_binding_id.is_empty(): return
	await send_command("rtc_detach", {"rtc_binding_id": ready.rtc_binding_id}, "")


func _rtc_event(message: Dictionary) -> Dictionary:
	for key in message:
		var name := str(key)
		if name.begins_with(RTC_EVENT_PREFIX):
			var event := message.duplicate(true)
			event["event"] = name
			return event
	return {}


func _prepare_initial_lobby_create(payload: Dictionary) -> bool:
	if _client.network_region != null: return false
	if _initial_create != null or _connected or _connecting != null or mutations_paused or not _recovery_commands.is_empty() or _user_id.is_empty() or _client_id.is_empty() or _session_id.is_empty(): return false
	if payload.get("party_id", "") != "" or payload.get("name") != "Auto game" or not Fields.unsigned(payload.get("max_players"), 1) or payload.max_players > 64: return false
	for key in ["game_id", "release_id"]:
		if not payload.get(key) is String or not _initial_public_id(payload[key]): return false
	var initial := InitialCreate.new()
	initial.command = CommandRequest.new()
	initial.command.command_id = _new_command_id()
	initial.command.op = "lobby_create"
	initial.command.payload = payload.duplicate(true)
	initial.command.payload["game_client_protocol"] = "game-client-owner-v1"
	initial.command.response_key = "lobby_snapshot"
	initial.command.user_id = _user_id
	initial.command.client_id = _client_id
	initial.command.session_id = _session_id
	initial.command.created_msec = Time.get_ticks_msec()
	initial.command.initial_create = true
	initial.cid = "initial-" + _new_command_prefix()
	_initial_create = initial
	return true

static func _initial_public_id(value: String) -> bool:
	if value.is_empty() or value.length() > 128: return false
	for c in value:
		if not c in "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-.": return false
	return true

func _initial_create_query() -> String:
	var initial := _initial_create
	if initial == null: return ""
	var command := initial.command
	if command.user_id != _user_id or command.client_id != _client_id or command.session_id != _session_id: return ""
	initial.reply = {}
	initial.broadcast = {}
	initial.attempts += 1
	# A failed handshake may have committed remotely. Every retry keeps this ID.
	command.outcome = "UNKNOWN"
	var wire := {"cid": initial.cid, "command_id": command.command_id, "game_id": command.payload.game_id, "release_id": command.payload.release_id, "max_players": command.payload.max_players, "game_client_protocol": command.payload.game_client_protocol}
	_diagnose("initial_lobby_create_carried", {"attempt": initial.attempts})
	return Marshalls.utf8_to_base64(JSON.stringify(wire)).replace("+", "-").replace("/", "_").trim_suffix("==").trim_suffix("=")

func _retire_initial_lobby_create(command_id: String = "", cancelled: bool = true) -> void:
	var initial := _initial_create
	if initial == null or (not command_id.is_empty() and initial.command.command_id != command_id): return
	_initial_create = null
	var command := initial.command
	if command.outcome != "UNKNOWN": return
	command.cancelled_initial = cancelled
	_retired_initial_cid = initial.cid
	if initial.reply.get("lobby_snapshot") is Dictionary:
		_retired_initial_room = str(initial.reply.lobby_snapshot.get("id", ""))
	if initial.reply.get("lobby_snapshot") is Dictionary:
		command.outcome = "COMMITTED"
		command.recovery_result = Result.success(initial.reply)
	elif initial.reply.get("error") is Dictionary:
		var error: Dictionary = initial.reply.error
		if Fields.unsigned(error.get("code")) and Fields.strings(error, ["message"], ["message"]): return
	_recovery_commands.append(command)

func _cancel_initial_lobby_create() -> void:
	_retire_initial_lobby_create()
	for cid in _pending.keys():
		var command: CommandRequest = _pending[cid]
		if not command.initial_create: continue
		command.cancelled_initial = true
		_retired_initial_cid = str(cid)
		_pending.erase(cid)
		_complete_command(command, Result.failure("CONNECTION_CANCELLED", "Initial room create was cancelled", 409), false)

func _take_initial_lobby_create() -> SdkDataResult:
	var initial := _initial_create
	_initial_create = null
	var command := initial.command
	if command.user_id != _user_id or command.client_id != _client_id or command.session_id != _session_id:
		return Result.failure("COMMAND_SCOPE_CHANGED", "Initial command identity changed", 403)
	_observe_lobby_command(command, "inline_adoption")
	var attempt := generation
	command.diagnostic_generation = attempt
	command.deadline_msec = _command_deadline(request_timeout_seconds)
	_pending[initial.cid] = command
	if not initial.reply.is_empty():
		message_received.emit(initial.reply)
		if attempt == generation: _deliver_command_response(initial.reply)
	if command.result == null:
		_client.get_tree().create_timer(INITIAL_CREATE_FALLBACK_SECONDS, true, false, true).timeout.connect(_fallback_initial_create.bind(initial, attempt))
		_arm_request_timeout(initial.cid)
		await command.finished
	_pending.erase(initial.cid)
	var result: SdkDataResult = command.result
	if result.ok and attempt == generation and not initial.broadcast.is_empty():
		var latest: Dictionary = initial.broadcast.lobby_snapshot
		var acknowledged: Variant = result.data.get("lobby_snapshot")
		if acknowledged is Dictionary and latest.get("id") == acknowledged.get("id") and Fields.unsigned(latest.get("revision"), 1) and latest.revision >= acknowledged.get("revision", 0):
			message_received.emit(initial.broadcast.duplicate(true))
			result = Result.success(initial.broadcast)
	if not result.ok or initial.attempts < 2: return result
	# An earlier socket's normal Disconnect may have marked the room offline.
	# Re-subscribe through the existing join rules after replaying the same create.
	var snapshot: Variant = result.data.get("lobby_snapshot")
	if not snapshot is Dictionary or not snapshot.get("id") is String:
		return Result.failure("MULTIPLAYER_RESPONSE_INVALID", "Initial room snapshot is invalid", 502)
	return await send_command("lobby_join", {"lobby_id": snapshot.id}, "lobby_snapshot", true)

func _fallback_initial_create(initial: InitialCreate, attempt: int) -> void:
	var command := initial.command
	if command.result != null or attempt != generation or _closed or not _connected or not _pending.has(initial.cid): return
	_diagnose("initial_lobby_create_fallback")
	var error: Error = _transport.send_text(JSON.stringify({"cid": initial.cid, "command_id": command.command_id, "stream_epoch": _stream_epoch, "lobby_create": command.payload}))
	if error != OK:
		# A previous handshake may have committed: send failure cannot prove NOT_SENT.
		_complete_command(command, Result.failure("WEBSOCKET_SEND_FAILED", "Initial room fallback send failed", _send_failure_status(error)), false)

func _settle_cancelled_initials() -> SdkDataResult:
	if _settling_initial: return Result.failure("LOBBY_CONTROL_RECOVERING", "Initial cancellation settlement is already running", 409)
	for original in _recovery_commands.duplicate():
		if original.cancelled_initial:
			var attempt := generation
			_settling_initial = true
			var result := await _settle_cancelled_initial(original)
			_settling_initial = false
			if _is_terminal_transport_close(result): return result
			if attempt != generation: return Result.failure("CONNECTION_CANCELLED", "Initial cancellation recovery was retired", 409)
			if not result.ok: return result
	return Result.success({})

func _copy_command_request(original: CommandRequest) -> CommandRequest:
	var replay := CommandRequest.new()
	replay.command_id = original.command_id
	replay.op = original.op
	replay.payload = original.payload.duplicate(true)
	replay.response_key = original.response_key
	replay.user_id = original.user_id
	replay.client_id = original.client_id
	replay.session_id = original.session_id
	replay.created_msec = original.created_msec
	replay.initial_cleanup = original.initial_cleanup
	return replay

func _settle_cancelled_initial(original: CommandRequest) -> SdkDataResult:
	var attempt := generation
	if original.user_id != _user_id or original.client_id != _client_id or Time.get_ticks_msec() - original.created_msec >= COMMAND_RETENTION_MSEC:
		return Result.failure("COMMAND_SCOPE_CHANGED", "Cancelled initial command requires its original identity and retention window", 403)
	if original.outcome != "COMMITTED":
		var replayed := await _send_command_request(_copy_command_request(original))
		if _is_terminal_transport_close(replayed): return replayed
		if attempt != generation: return Result.failure("CONNECTION_CANCELLED", "Initial cancellation recovery was retired", 409)
		if not replayed.ok:
			# A rejection of this replay cannot settle the original uncertain send.
			return replayed
		original.outcome = "COMMITTED"
		original.recovery_result = replayed.copy()
	if original.cancel_operation == null:
		var snapshot: Variant = original.recovery_result.data.get("lobby_snapshot")
		if not snapshot is Dictionary or not snapshot.get("id") is String:
			return Result.failure("MULTIPLAYER_RESPONSE_INVALID", "Cancelled initial snapshot is invalid", 502)
		_retired_initial_room = snapshot.id
		if original.cancel_join == null:
			original.cancel_join = _copy_command_request(original)
			original.cancel_join.op = "lobby_join"
			original.cancel_join.command_id = _new_command_id()
			original.cancel_join.payload = {"lobby_id": snapshot.id}
			original.cancel_join.initial_cleanup = true
		var joined := await _send_command_request(_copy_command_request(original.cancel_join))
		if _is_terminal_transport_close(joined): return joined
		if attempt != generation: return Result.failure("CONNECTION_CANCELLED", "Initial cancellation join was retired", 409)
		if not joined.ok: return joined
		var current: Variant = joined.data.get("lobby_snapshot")
		if not current is Dictionary or current.get("id") != snapshot.id or not Fields.unsigned(current.get("revision"), 1):
			return Result.failure("MULTIPLAYER_RESPONSE_INVALID", "Cancelled room revision is invalid", 502)
		original.cancel_operation = _copy_command_request(original)
		original.cancel_operation.op = "lobby_leave"
		original.cancel_operation.initial_cleanup = true
		original.cancel_operation.command_id = "cancel-" + (original.command_id + ":" + str(int(current.revision))).sha256_text()
		original.cancel_operation.payload = {"lobby_id": snapshot.id, "expected_revision": int(current.revision)}
	var left := await _send_command_request(_copy_command_request(original.cancel_operation))
	if _is_terminal_transport_close(left): return left
	if attempt != generation: return Result.failure("CONNECTION_CANCELLED", "Initial cancellation leave was retired", 409)
	if not left.ok:
		if left.error.details.get("outcome") == "REJECTED":
			original.cancel_operation = null
			original.cancel_join = null
		return left
	_recovery_commands.erase(original)
	return Result.success({})

## Internal bounded command dispatch reports [code]MULTIPLAYER_REQUEST_TIMEOUT[/code]
## when the budget expires before dispatch or before a response is accepted, and
## [code]WEBSOCKET_SEND_FAILED[/code] when writing a frame fails (503 for transient
## transport errors, 400 for invalid parameters or retired capability launches).
func send_command(op: String, payload: Dictionary, response_key: String, restoring: bool = false, timeout_seconds: float = -1.0, deadline_msec: int = 0, command_id: String = "", can_send: Callable = Callable()) -> SdkDataResult:
	payload = payload.duplicate(true)
	var sends_game_client_protocol := op in ["lobby_create", "lobby_join", "world_create", "world_enter", "world_join", "world_resume"]
	if sends_game_client_protocol:
		payload["game_client_protocol"] = "game-client-owner-v1"
	# Match play renews the same region proof and sets ownership protocol server-side.
	var enters_network_region := sends_game_client_protocol or op == "match_play"
	if enters_network_region and _client.network_region != null and not restoring:
		var owner_generation := generation
		if op == "world_enter" and deadline_msec > 0:
			var cancelled := func() -> bool:
				return generation != owner_generation or (can_send.is_valid() and not can_send.call())
			if cancelled.call():
				return Result.failure("CONNECTION_CANCELLED", "World entry lost ownership", 409, {"outcome": "NOT_SENT"})
			if Time.get_ticks_msec() < deadline_msec:
				await _client.refresh_network_region({"deadline_msec": deadline_msec, "cancelled": cancelled})
			if cancelled.call():
				return Result.failure("CONNECTION_CANCELLED", "World entry lost ownership", 409, {"outcome": "NOT_SENT"})
			if Time.get_ticks_msec() >= deadline_msec:
				return Result.failure("MULTIPLAYER_REQUEST_TIMEOUT", "World entry expired before dispatch", 504, {"outcome": "NOT_SENT"})
		else:
			await _client.refresh_network_region()
		if generation != owner_generation: return Result.failure("CONNECTION_CANCELLED", "Entry generation changed", 409)
	if can_send.is_valid() and not can_send.call():
		return Result.failure("CONNECTION_CANCELLED", "Command owner changed before dispatch", 409, {"outcome": "NOT_SENT"})
	if _client.network_region != null and (enters_network_region or op == "lobby_restore"):
		payload.merge(_client.network_region.to_wire(), true)
	if mutations_paused and not (restoring and op in ["lobby_join", "lobby_leave", "party_join", "channel_join", "resync_request", "world_refresh", "lobby_restore"]) and not op.begins_with("rtc_"):
		return Result.failure("LOBBY_CONTROL_RECOVERING", "Lobby mutations are suspended during control recovery", 409, {"outcome": "NOT_SENT"})
	if op in RECOVERABLE_COMMANDS:
		for request in _recovery_commands:
			if not (restoring and op == "lobby_join" and request.outcome == "COMMITTED"):
				return Result.failure("COMMAND_OUTCOME_UNKNOWN", "Restore the original command before issuing another mutation", 409, {"outcome": "NOT_SENT"})
	if op in RECOVERABLE_COMMANDS:
		var count := 0
		for request: CommandRequest in _pending.values():
			if request.op in RECOVERABLE_COMMANDS: count += 1
		if count >= MAX_INFLIGHT_MUTATIONS:
			return Result.failure("COMMAND_CAPACITY_EXCEEDED", "Too many in-flight lobby mutations", 409, {"outcome": "NOT_SENT"})
	if _initial_create != null and op == "lobby_create":
		if _initial_create.command.payload != payload:
			return Result.failure("COMMAND_OUTCOME_UNKNOWN", "Initial room intent differs from the pending command", 409)
		return await _take_initial_lobby_create()
	var operation := CommandRequest.new()
	operation.command_id = _new_command_id() if command_id.is_empty() else command_id
	operation.op = op
	operation.payload = payload.duplicate(true)
	operation.response_key = response_key
	operation.user_id = _user_id
	operation.client_id = _client_id
	operation.session_id = _session_id
	operation.created_msec = Time.get_ticks_msec()
	if op == "match_play":
		operation.match_play_owner = can_send
	return await _send_command_request(operation, timeout_seconds, deadline_msec, can_send)

func recover_unknown() -> SdkDataResult:
	var attempt := generation
	var responses: Array[Dictionary] = []
	for original in _recovery_commands.duplicate():
		if original.user_id.is_empty() or original.user_id != _user_id or original.client_id != _client_id:
			return Result.failure("COMMAND_SCOPE_CHANGED", "Command recovery requires the original user and client", 403)
		if original.cancelled_initial:
			_settling_initial = true
			var retired := await _settle_cancelled_initial(original)
			_settling_initial = false
			if _is_terminal_transport_close(retired): return retired
			if attempt != generation: return Result.failure("CONNECTION_CANCELLED", "Initial cancellation recovery was retired", 409)
			if not retired.ok: return retired
			continue
		if original.op == "match_play" and _match_play_version != 1 and original.outcome != "COMMITTED":
			return Result.failure("MATCH_PLAY_RECOVERY_UNAVAILABLE", "Recover the original Match command on a compatible control connection", 503)
		# A replay ACK is a checkpoint, not completion of the control barrier.
		if original.outcome == "COMMITTED":
			responses.append(original.recovery_result.data.duplicate(true))
			continue
		if Time.get_ticks_msec() - original.created_msec >= COMMAND_RETENTION_MSEC:
			return Result.failure("COMMAND_RETENTION_EXPIRED", "Command retention has elapsed; result recovery is unsupported", 409)
		var result := await _send_command_request(_copy_command_request(original))
		if attempt == generation and original.op == "match_play" and not result.ok \
				and result.error.code == "NETWORK_REGION_DIRECTORY_EXPIRED" and result.error.details.get("outcome") == "REJECTED":
			result = await _retry_match_play_with_region_proof(original, attempt, result)
		if _is_terminal_transport_close(result):
			return result
		if attempt != generation:
			return Result.failure("CONNECTION_CANCELLED", "Command recovery was cancelled", 409)
		if not result.ok:
			# Rejection of this replay cannot settle the original uncertain send.
			return result
		if original.op == "match_play" and result.data.get("match_play_id") != original.command_id:
			return Result.failure("RESYNC_RESPONSE_INVALID", "Match play recovery receipt does not belong to the request", 502)
		original.outcome = "COMMITTED"
		original.recovery_result = result.copy()
		responses.append(result.data.duplicate(true))
	return Result.success({"responses": responses})

## A committed session can return its receipt with the old proof. Renew only
## after a correlated expiry rejection and keep the original business key.
## COMMAND_SCOPE_CHANGED fences renewal outside the original region.
func _retry_match_play_with_region_proof(original: CommandRequest, attempt: int, rejected: SdkDataResult) -> SdkDataResult:
	var region: NetworkRegionSelection = _client.network_region
	var payload := original.payload
	if region == null or region.game_id != payload.get("game_id") or region.release_id != payload.get("release_id") \
			or region.id != payload.get("network_region_id") or payload.get("network_region_protocol_version") != 1:
		return Result.failure("COMMAND_SCOPE_CHANGED", "Match recovery requires the original network region", 409)
	var old_proof := str(payload.get("directory_token", ""))
	await _client.refresh_network_region({"force": region.token == old_proof, "deadline_msec": recovery_deadline_msec,
		"cancelled": func() -> bool: return attempt != generation})
	if attempt != generation or region != _client.network_region:
		return Result.failure("CONNECTION_CANCELLED", "Match proof renewal was cancelled", 409)
	if region.token.is_empty() or region.token == old_proof:
		return rejected
	payload["directory_token"] = region.token
	payload["directory_version"] = region.version
	return await _send_command_request(_copy_command_request(original))

func _retire_recovered_match_play(command_id: String) -> void:
	for request in _recovery_commands.duplicate():
		if request.op == "match_play" and request.command_id == command_id and request.outcome == "COMMITTED":
			_recovery_commands.erase(request)
			return

func commit_recovered_commands(attempt: int, restored_match_play: String = "") -> bool:
	if attempt != generation:
		return false
	for request in _recovery_commands:
		# An ACK can arrive after restore took its recovery snapshot.
		if request.match_receipt_needs_restore and request.command_id != restored_match_play:
			return false
	for request in _recovery_commands.duplicate():
		if request.outcome == "COMMITTED" and not request.cancelled_initial:
			_recovery_commands.erase(request)
	return true

func _send_command_request(operation: CommandRequest, timeout_seconds: float = -1.0, deadline_msec: int = 0, can_send: Callable = Callable()) -> SdkDataResult:
	operation.diagnostic_generation = generation
	_observe_lobby_command(operation, "normal_dispatch")
	if _closed:
		_complete_command(operation, Result.failure("WEBSOCKET_CLOSED", "Lobby connection is closed. Please reinitialize", 409), false)
		return operation.result
	var connection: SdkDataResult = await connect_socket(10, deadline_msec)
	if not connection.ok:
		_complete_command(operation, connection, false)
		return operation.result
	if can_send.is_valid() and not can_send.call():
		_complete_command(operation, Result.failure("CONNECTION_CANCELLED", "Command owner changed before dispatch", 409), false)
		return operation.result
	_dispatch_command_request(operation, timeout_seconds, deadline_msec)
	if operation.result == null:
		await operation.finished
	_pending.erase(operation.wire_cid)
	var result: SdkDataResult = operation.result
	if result.ok and operation.response_key != "" and not result.data.has(operation.response_key):
		return Result.failure("MULTIPLAYER_RESPONSE_INVALID", "Server did not return %s" % operation.response_key, 502, result.data)
	return result

func _dispatch_command_request(operation: CommandRequest, timeout_seconds: float, deadline_msec: int) -> void:
	operation.diagnostic_generation = generation
	_sequence += 1
	var cid := "%s-%d-%d" % [_command_prefix, generation, _sequence]
	operation.wire_cid = cid
	operation.deadline_msec = _command_deadline(request_timeout_seconds if timeout_seconds < 0.0 else timeout_seconds)
	if deadline_msec > 0:
		operation.deadline_msec = mini(operation.deadline_msec, deadline_msec)
		if Time.get_ticks_msec() >= operation.deadline_msec:
			_complete_command(operation, Result.failure("MULTIPLAYER_REQUEST_TIMEOUT", "Lobby command budget expired before sending", 504), false)
			return
	_pending[cid] = operation
	# Mark before send: synchronous fixture callbacks may acknowledge immediately.
	operation.outcome = "UNKNOWN"
	operation.sent_msec = Time.get_ticks_msec()
	operation.sent_poll_count = _transport_poll_count()
	operation.armed_deadline_msec = operation.deadline_msec
	if operation.entry_observation != null: operation.entry_observation.probe.mark("command_send_called")
	var envelope := {"cid": cid, "command_id": operation.command_id, "stream_epoch": _stream_epoch, operation.op: operation.payload}
	var error: Error = _transport.send_text(JSON.stringify(envelope))
	if error != OK:
		operation.outcome = "NOT_SENT"
		_complete_command(operation, Result.failure("WEBSOCKET_SEND_FAILED", "Lobby command send failed", _send_failure_status(error)), false)
	if operation.result == null:
		_arm_request_timeout(cid)

# Best effort on the original live socket only. Never acquire a new socket,
# queue a replay, or extend the entry deadline waiting for this reply.
func _cancel_world_reentry(request_id: String, owner: int) -> void:
	if owner != generation or _closed or not _connected or mutations_paused or request_id.is_empty():
		return
	# A retry may already have reached the server. Its unknown outcome
	# supersedes the earlier refusal, even on the same command key.
	for request: CommandRequest in _pending.values():
		if request.op == "world_enter" and request.result == null:
			return
	_sequence += 1
	var cid := "%s-reentry-cancel-%d-%d" % [_command_prefix, generation, _sequence]
	_transport.send_text(JSON.stringify({"cid": cid, "stream_epoch": _stream_epoch,
		"world_entry_cancel": {"request_id": request_id}}))

# A transfer has multiple replies under one command. Keep its private frames
# out of the public message signal and let the session lifecycle own replay.
func _start_world_transfer_connect(command_id: String, frozen: Dictionary) -> bool:
	if not _connected or world_transfer_connect_version != 1:
		return false
	_sequence += 1
	_world_transfer_connect_cid = "%s-transfer-%d-%d" % [_command_prefix, generation, _sequence]
	var payload := frozen.duplicate(true)
	payload["access_token"] = _client.realtime_access_token
	var envelope := {"cid": _world_transfer_connect_cid, "command_id": command_id,
		"stream_epoch": _stream_epoch, "world_transfer_connect": payload}
	return _transport.send_text(JSON.stringify(envelope)) == OK

func _stage_initial_world_entry(key: String, payload: Dictionary, deadline: int, current: Callable) -> CommandRequest:
	if _connected or _connecting != null or not _owns_transport or _initial_world_entry != null \
			or not _recovery_commands.is_empty() or _initial_create != null or mutations_paused:
		return null
	var request := CommandRequest.new()
	request.op = "world_enter"
	request.command_id = key
	request.payload = payload.duplicate(true)
	request.response_key = "world_entry_result"
	request.user_id = _user_id
	request.client_id = _client_id
	request.session_id = _session_id
	request.created_msec = Time.get_ticks_msec()
	request.deadline_msec = deadline
	_initial_world_entry = request
	_initial_world_current = current
	return request

func _initial_world_requires_replay() -> bool:
	var request := _initial_world_entry
	return request != null and request.outcome != "NOT_SENT" and _initial_world_current.call()

func _clear_initial_world_entry(request: CommandRequest) -> void:
	if request == null or request != _initial_world_entry:
		return
	_initial_world_entry = null
	_initial_world_current = Callable()
	_retire_world_upgrade(Result.failure("CONNECTION_CANCELLED", "Initial World entry was retired", 409))

func _staged_selected_world() -> bool:
	return _initial_world_entry != null and _initial_world_entry.payload.has("world_shard_id")

func _staged_idle_world() -> bool:
	return _initial_world_entry != null and _initial_world_entry.payload.get("shard_policy") == "idle"

func _supports_staged_world_protocol() -> bool:
	if _staged_idle_world():
		return world_entry_idle_version == 1
	return (world_entry_selected_version if _staged_selected_world() else world_entry_version) == 1

func _prepare_world_upgrade() -> String:
	var staged := _initial_world_entry
	if staged == null or not _initial_world_current.call() or Time.get_ticks_msec() >= staged.deadline_msec:
		return ""
	var material := {
		"request_id": staged.command_id, "game_id": staged.payload.game_id, "release_id": staged.payload.release_id,
		"supported_transports": staged.payload.connection.supported_transports,
		"supported_protocol_versions": staged.payload.connection.supported_protocol_versions,
		"capabilities": staged.payload.connection.capabilities,
	}
	if _staged_selected_world():
		for key: String in ["world_shard_id", "expected_runtime_epoch", "wake_if_dormant", "network_region_id"]:
			if staged.payload.has(key): material[key] = staged.payload[key]
	elif _staged_idle_world():
		material["shard_policy"] = "idle"
		if staged.payload.has("network_region_id"):
			material["network_region_id"] = staged.payload.network_region_id
	var encoded := Marshalls.raw_to_base64(JSON.stringify(material).to_utf8_buffer()).replace("+", "-").replace("/", "_").replace("=", "")
	if encoded.length() > 2048:
		return ""
	var request := CommandRequest.new()
	request.op = staged.op
	request.response_key = staged.response_key
	request.command_id = staged.command_id
	request.wire_cid = staged.command_id
	request.user_id = staged.user_id
	request.client_id = staged.client_id
	request.session_id = staged.session_id
	request.deadline_msec = staged.deadline_msec
	request.diagnostic_generation = generation
	request.outcome = "UNKNOWN"
	staged.outcome = "UNKNOWN"
	_world_upgrade_attempt = request
	_pending[request.wire_cid] = request
	_observe_lobby_command(request, "world_entry_upgrade")
	return encoded

# A well-formed hello on this socket can prove this particular offer was
# ignored. It cannot prove an earlier attempt did not commit before disconnect.
func _confirm_world_upgrade(hello: Variant, envelope: Dictionary) -> bool:
	var request := _world_upgrade_attempt
	if request == null:
		return true
	if not hello is Dictionary or hello.get("protocol_version") != "1" \
			or not Fields.unsigned(envelope.get("stream_epoch"), 1) or not Fields.unsigned(envelope.get("seq"), 1):
		return false
	if hello.has("world_entry_init_version"):
		return _confirm_merged_world_upgrade(request, hello, envelope)
	if hello.has("world_entry_request_id"):
		if hello.world_entry_request_id != request.command_id or not _supports_staged_world_protocol():
			return false
		_arm_request_timeout(request.wire_cid)
		return true
	_world_upgrade_attempt = null
	_pending.erase(request.wire_cid)
	var staged := _initial_world_entry
	if staged != null and not staged.upgrade_uncertain:
		staged.outcome = "NOT_SENT"
	request.outcome = "NOT_SENT"
	_complete_command(request, Result.failure("WORLD_ENTRY_UNSUPPORTED", "MPS did not accept the Upgrade entry", 501), false)
	return true

func _confirm_merged_world_upgrade(request: CommandRequest, hello: Dictionary, envelope: Dictionary) -> bool:
	if not Fields.unsigned(hello.get("world_entry_init_version"), 1) or hello.world_entry_init_version != 1 or not _supports_staged_world_protocol() \
			or envelope.get("seq") != 1 or envelope.get("cid") != request.command_id:
		return false
	var disposition: Variant = hello.get("world_entry_disposition")
	var error: Variant = envelope.get("error")
	var has_result := envelope.has("world_entry_result")
	match disposition:
		"accepted":
			if hello.get("world_entry_request_id") != request.command_id or has_result == (error is Dictionary):
				return false
		"fallback":
			if has_result or not error is Dictionary or not error.get("context") is Dictionary \
					or error.context.get("reason") != "WORLD_ENTRY_UNSUPPORTED" or hello.has("world_entry_request_id"):
				return false
		"unknown":
			if has_result or not error is Dictionary or hello.has("world_entry_request_id"):
				return false
		_:
			return false
	request.merged_world_init = true
	# Opening is bounded by its own first-frame timeout. Before any accepted
	# window is known, the provisional legacy deadline must not reject READY.
	if not _initial_world_entry.world_deadline_known:
		request.deadline_msec = 0
	else:
		# Replayed STARTING can retain the same deadline and never re-arm it.
		_arm_request_timeout(request.wire_cid)
	if disposition != "fallback":
		_initial_world_entry.upgrade_uncertain = true
	return true

func _retire_world_upgrade(error: SdkDataResult) -> void:
	var request := _world_upgrade_attempt
	_world_upgrade_attempt = null
	var staged := _initial_world_entry
	if _is_terminal_transport_close(error) and staged != null:
		var current_region: Variant = _client.get("network_region") if _client != null else null
		var region_id: String = str(current_region.id) if current_region != null else ""
		var staged_current: bool = (not _initial_world_current.is_valid() or _initial_world_current.call()) \
			and str(staged.payload.get("network_region_id", "")) == region_id \
			and staged.user_id == _user_id and staged.client_id == _client_id and staged.session_id == _session_id
		if staged_current:
			staged.terminal_close_error = error.copy()
		_initial_world_entry = null
		_initial_world_current = Callable()
	if request == null:
		return
	_pending.erase(request.wire_cid)
	if staged != null:
		var refused := request.result != null and request.result.error != null and request.result.error.code == "WORLD_ENTRY_UNSUPPORTED"
		if not refused:
			staged.upgrade_uncertain = true
		elif not staged.upgrade_uncertain:
			staged.outcome = "NOT_SENT"
	_complete_command(request, error, false)

func _take_world_upgrade(staged: RefCounted) -> CommandRequest:
	var request := _world_upgrade_attempt
	if staged == null or staged != _initial_world_entry or request == null or request.upgrade_taken \
			or request.diagnostic_generation != generation:
		return null
	request.upgrade_taken = true
	return request

func _observe_lobby_command(operation: CommandRequest, mode: String) -> void:
	if operation.entry_observation != null or operation.result != null or not is_instance_valid(_client) or not _client is PlatformClient or _client.pre_entry_diagnostics == null: return
	operation.entry_observation = _client.pre_entry_diagnostics.begin_command(operation.op)
	if operation.entry_observation == null: return
	var event_id := _command_event_id(operation.user_id, operation.session_id, operation.command_id)
	operation.entry_observation.probe.mark("command_correlated", {"command_event_id": event_id, "state": mode})

static func _command_event_id(user_id: String, session_id: String, command_id: String) -> String:
	# Go's separator is a zero byte. Godot strings reject embedded NUL, so hash
	# the original UTF-8 bytes directly instead of a lossy string conversion.
	var bytes := user_id.to_utf8_buffer()
	bytes.append(0)
	bytes.append_array(session_id.to_utf8_buffer())
	bytes.append(0)
	bytes.append_array(command_id.to_utf8_buffer())
	var digest := HashingContext.new()
	digest.start(HashingContext.HASH_SHA256)
	digest.update(bytes)
	return "cmd-" + digest.finish().hex_encode()

func _complete_command(operation: CommandRequest, result: SdkDataResult, acknowledged: bool) -> void:
	if operation.result != null:
		return
	if operation.op in ["rtc_grant_attach", "rtc_grant_attach_epoch"] and not acknowledged and operation.outcome == "UNKNOWN" and operation.diagnostic_generation == generation and not operation.wire_cid.is_empty():
		_retired_rtc_commands[operation.wire_cid] = generation
		if _retired_rtc_commands.size() > RTC_BACKLOG_LIMIT:
			_retired_rtc_commands.erase(_retired_rtc_commands.keys()[0])
	if operation.entry_observation != null:
		if is_instance_valid(_client) and _client is PlatformClient and _client.pre_entry_diagnostics != null:
			_client.pre_entry_diagnostics.finish_command(operation.entry_observation, "ok" if result.ok else "failed", result.status_code)
		else:
			operation.entry_observation.probe.finish("owner_retired")
	if acknowledged:
		operation.outcome = "COMMITTED" if result.ok else "REJECTED"
	if operation.outcome == "UNKNOWN" and operation.op in RECOVERABLE_COMMANDS and not operation.initial_cleanup:
		var exists := false
		for original in _recovery_commands:
			exists = exists or original.command_id == operation.command_id
		if not exists:
			_recovery_commands.append(operation)
	var updated := result.copy()
	if not updated.ok:
		updated.error.details.merge({"outcome": operation.outcome, "command_id": operation.command_id}, true)
	_diagnose_rtc_command(operation, result, acknowledged)
	command_finished.emit(operation.command_id, operation.op, operation.outcome)
	if not result.ok and result.status_code == 503 and result.error.code == "NODE_DRAINING":
		_diagnose("node_draining")
		mutations_paused = true
		recovery_required.emit()
	# A successful receipt can outlive the entry that sent it. Checkpoint it
	# before resuming the caller so recovery owns the exact room and session.
	if acknowledged and result.ok and operation._match_play_owner_retired() \
			and updated.data.get("match_play_id") == operation.command_id and updated.data.get("lobby_snapshot") is Dictionary \
			and operation.diagnostic_generation == generation and operation.session_id == _session_id \
			and operation.user_id == _user_id and operation.client_id == _client_id:
		operation.recovery_result = updated.copy()
		operation.match_receipt_needs_restore = true
		_recovery_commands.append(operation)
	operation.match_play_owner = Callable()
	operation.complete(updated)
	# A synchronous completion can switch identity before this notification.
	var current_identity := operation.user_id == _user_id and operation.client_id == _client_id and operation.session_id == _session_id
	if not _closed and current_identity and is_instance_valid(_client) and _client.has_signal("control_command_finished"):
		_client.emit_signal("control_command_finished", updated.copy())
	var uncertain := operation.outcome == "UNKNOWN" and operation.op in RECOVERABLE_COMMANDS and not operation.initial_cleanup
	if operation.match_receipt_needs_restore and current_identity and not _closed and not mutations_paused:
		recovery_required.emit()
	elif uncertain and lobby_recovery_version == 1 and not mutations_paused:
		_diagnose("unknown_command_result", {"operation": operation.op})
		recovery_required.emit()

## Successful candidate ACKs are intentionally silent. A failed negotiation can
## complete many pending candidates at once; retain the first eight failures per
## socket generation, including the initiating fault rather than only cleanup.
func _diagnose_rtc_command(operation: CommandRequest, result: SdkDataResult, acknowledged: bool) -> void:
	if operation.op not in ["rtc_attach", "rtc_grant_attach", "rtc_grant_attach_epoch", "rtc_detach", "rtc_description", "rtc_candidate"]:
		return
	if result.ok and operation.op == "rtc_candidate":
		return
	if _rtc_diagnostic_generation != operation.diagnostic_generation:
		_rtc_diagnostic_generation = operation.diagnostic_generation
		_rtc_failure_diagnostics = 0
	if not result.ok:
		_rtc_failure_diagnostics += 1
		if _rtc_failure_diagnostics > 8:
			return
	var code := ""
	if not result.ok and result.error != null:
		code = result.error.code
		var context: Variant = result.error.details.get("context", {})
		if context is Dictionary and context.has("reason"):
			code = str(context["reason"])
	_diagnose("rtc_command_completed", {
		"operation": operation.op, "ok": result.ok, "acknowledged": acknowledged,
		"outcome": operation.outcome, "status_code": result.status_code,
		"error_code": "" if result.ok else DiagnosticCodes.error_code(code),
		"elapsed_ms": maxi(0, Time.get_ticks_msec() - operation.created_msec),
		"request_generation": operation.diagnostic_generation,
	})

func _command_deadline(timeout_seconds: float) -> int:
	var deadline := Time.get_ticks_msec() + maxi(1, int(timeout_seconds * 1000.0))
	return mini(deadline, recovery_deadline_msec) if recovery_deadline_msec > 0 else deadline

func _transport_is_controlled() -> bool:
	return is_instance_valid(_transport) and _transport.has_method("_is_controlled_socket") and bool(_transport._is_controlled_socket())

func _transport_poll_count() -> int:
	return int(_transport._poll_count_value()) if is_instance_valid(_transport) and _transport.has_method("_poll_count_value") else 0

func _transport_poll_gap_msec(now: int = -1) -> int:
	return int(_transport._last_poll_gap_value(now)) if is_instance_valid(_transport) and _transport.has_method("_last_poll_gap_value") else 0

func _transport_last_stall_msec() -> int:
	return int(_transport._last_stall_msec_value()) if is_instance_valid(_transport) and _transport.has_method("_last_stall_msec_value") else -1

func _arm_request_timeout(cid: String, target_deadline: int = -1) -> void:
	var request: CommandRequest = _pending.get(cid)
	if request == null or request.result != null:
		return
	var deadline := target_deadline if target_deadline > 0 else request.deadline_msec
	request.armed_deadline_msec = deadline
	var remaining := deadline - Time.get_ticks_msec()
	_client.get_tree().create_timer(maxf(float(remaining) / 1000.0, 0.001), true, false, true).timeout.connect(
		_on_request_timer.bind(cid, generation, deadline))

func _on_request_timer(cid: String, socket_generation: int, deadline: int) -> void:
	var request: CommandRequest = _pending.get(cid)
	if generation == socket_generation and request != null and request.result == null and request.armed_deadline_msec == deadline:
		_on_request_timeout(cid)

func _effective_request_deadline(request: CommandRequest) -> int:
	var target := request.armed_deadline_msec if request.armed_deadline_msec > 0 else request.deadline_msec
	if request.stall_grace_used and recovery_deadline_msec > 0:
		target = mini(target, recovery_deadline_msec)
	return target

func _is_ping_grace_expired(request: CommandRequest, now: int) -> bool:
	if not request.stall_grace_used:
		return false
	var limit := _effective_request_deadline(request)
	return limit > 0 and now >= limit

func _on_request_timeout(cid: String) -> void:
	if _pending.has(cid):
		var request: CommandRequest = _pending[cid]
		var now := Time.get_ticks_msec()
		var target := _effective_request_deadline(request)
		# SceneTreeTimer can debit work from before this command was sent.
		# An early wake only re-arms the same absolute budget; it cannot fail
		# the command or extend the parent recovery deadline.
		if now < target:
			_arm_request_timeout(cid, target)
			return
		if _grant_controlled_ping_stall_grace(cid, request, now):
			return
		_expire_request(cid)

func _grant_controlled_ping_stall_grace(cid: String, request: CommandRequest, now: int) -> bool:
	# Controlled capability sockets pump inbound host frames asynchronously across
	# IPC rather than inside poll(). After a main-thread stall, give a pending
	# ping one bounded drain window so a buffered pong can arrive via normal
	# _process() polling without relaxing non-ping or invalid-pong deadlines.
	if request.op != "ping" or not _connected or _closed or request.stall_grace_used or not _transport_is_controlled():
		return false
	if recovery_deadline_msec > 0 and now >= recovery_deadline_msec:
		return false
	var last_stall := _transport_last_stall_msec()
	var recent_stall := last_stall >= 0 and last_stall >= request.sent_msec and now - last_stall < _CONTROLLED_POST_STALL_GRACE_MSEC
	if _transport_poll_gap_msec(now) < _POST_STALL_POLL_GAP_MSEC and not recent_stall and _transport_poll_count() - request.sent_poll_count >= 2:
		return false
	var grace := now + _CONTROLLED_POST_STALL_GRACE_MSEC
	if recovery_deadline_msec > 0:
		grace = mini(grace, recovery_deadline_msec)
	if grace <= now:
		return false
	request.stall_grace_used = true
	_arm_request_timeout(cid, grace)
	return true

func _expire_request(cid: String) -> void:
	if not _pending.has(cid):
		return
	var request: CommandRequest = _pending[cid]
	_diagnose("heartbeat_timeout" if request.op == "ping" else "command_timeout", {"operation": _diagnostic_code(request.op, ["ping", "world_enter", "world_join", "world_refresh", "world_leave", "resync_request", "resume_request", "rtc_attach", "rtc_detach", "rtc_description", "rtc_candidate", "lobby_create", "lobby_join", "lobby_start"])})
	_complete_command(request, Result.failure("MULTIPLAYER_REQUEST_TIMEOUT", "Timed out waiting for lobby command response", 504, {"cid": cid}), false)

func _on_message(packet: PackedByteArray, _is_text: bool) -> void:
	var parsed: Variant = JSON.parse_string(packet.get_string_from_utf8())
	if not (parsed is Dictionary):
		return
	if _world_upgrade_attempt != null and not _hello_received and not parsed.has("hello"):
		return
	if parsed.has("resync_response"):
		parsed["_snapshot_wire_bytes"] = _snapshot_wire_bytes(packet)
	var attempt := generation
	if parsed.has("hello"):
		var hello: Variant = parsed.hello
		if _hello_received and hello is Dictionary and hello.has("world_entry_init_version"):
			return
		_stream_epoch = int(parsed.get("stream_epoch", 0))
		rtc_grant_attach_version = 1 if hello is Dictionary and Fields.unsigned(hello.get("rtc_grant_attach_version")) and hello.rtc_grant_attach_version == 1 else 0
		rtc_world_grant_attach_version = 1 if hello is Dictionary and Fields.unsigned(hello.get("rtc_world_grant_attach_version")) and hello.rtc_world_grant_attach_version == 1 else 0
		world_entry_version = 1 if hello is Dictionary and Fields.unsigned(hello.get("world_entry_version")) and hello.world_entry_version == 1 else 0
		world_entry_selected_version = 1 if hello is Dictionary and Fields.unsigned(hello.get("world_entry_selected_version")) and hello.world_entry_selected_version == 1 else 0
		world_entry_idle_version = 1 if hello is Dictionary and Fields.unsigned(hello.get("world_entry_idle_version")) and hello.world_entry_idle_version == 1 else 0
		world_transfer_connect_version = 1 if hello is Dictionary and Fields.unsigned(hello.get("world_transfer_connect_version")) and hello.world_transfer_connect_version == 1 else 0
		if _client.network_region != null and (not hello is Dictionary or hello.get("network_region_protocol_version") != 1):
			terminal_control_error = Result.failure("NETWORK_REGION_PROTOCOL_UNSUPPORTED", "MPS must support regional entry v1", 503)
			if _connecting != null: _finish_connect(_connecting, terminal_control_error)
			return
		if hello is Dictionary and hello.get("protocol_version") is String and hello.protocol_version == "1" and Fields.unsigned(hello.get("lobby_recovery_version")) and hello.lobby_recovery_version == 1:
			if not Fields.unsigned(parsed.get("stream_epoch"), 1) or not Fields.unsigned(parsed.get("seq"), 1):
				_diagnose("invalid_hello")
				terminal_control_error = Result.failure("RESYNC_RESPONSE_INVALID", "Recovery v1 hello requires a positive stream epoch and sequence", 502)
				if _connecting != null:
					_finish_connect(_connecting, terminal_control_error)
				return
			lobby_recovery_version = 1
			lobby_restore_version = 1 if Fields.unsigned(hello.get("lobby_restore_version")) and hello.lobby_restore_version == 1 else 0
			_match_play_version = 1 if Fields.unsigned(hello.get("match_play_version")) and hello.match_play_version == 1 else 0
			_match_play_enabled = _match_play_version == 1 and hello.get("match_play_enabled") == true
		if not _hello_received and not _confirm_world_upgrade(hello, parsed):
			if _connecting != null:
				_finish_connect(_connecting, Result.failure("WEBSOCKET_CONNECT_FAILED", "Invalid World entry acknowledgement", 502))
			return
		_hello_received = true
	elif int(parsed.get("stream_epoch", _stream_epoch)) != _stream_epoch:
		return
	elif lobby_recovery_version == 1 and (not Fields.unsigned(parsed.get("stream_epoch"), 1) or not Fields.unsigned(parsed.get("seq"), 1)):
		_diagnose("invalid_envelope")
		terminal_control_error = Result.failure("RESYNC_RESPONSE_INVALID", "Recovery v1 envelope requires a positive stream epoch and sequence", 502)
		recovery_required.emit()
		return
	_last_received_msec = Time.get_ticks_msec()
	var seq := int(parsed.get("seq", 0))
	if seq > 0:
		if seq <= _received_seq:
			return
		if _received_seq > 0 and seq != _received_seq + 1:
			_diagnose("sequence_gap", {"expected_sequence": _received_seq + 1, "observed_sequence": seq})
			recovery_required.emit()
		_received_seq = seq
	if parsed.get("status") == "RESYNC_REQUIRED" and parsed.get("reason") == "stream_gap":
		_diagnose("server_stream_gap")
		recovery_required.emit()
	# Consume the private reply after sequence accounting, even on rejection.
	if str(parsed.get("cid", "")).begins_with(_command_prefix + "-reentry-cancel-"):
		return
	if parsed.has("world_transfer_connect_result") or (not _world_transfer_connect_cid.is_empty() and parsed.get("cid") == _world_transfer_connect_cid):
		if parsed.get("cid") == _world_transfer_connect_cid:
			world_transfer_connect_frame.emit(parsed)
		return
	if parsed.has("world_entry_result"):
		_deliver_world_entry(parsed)
		return
	if _initial_create != null and str(parsed.get("cid", "")) == _initial_create.cid:
		# Keep one current-socket wire result until the ordinary create caller
		# adopts it. No room/signal is published during socket initialization.
		if _initial_create.reply.is_empty():
			_initial_create.reply = parsed.duplicate(true)
			_diagnose("initial_lobby_create_received")
		return
	if _initial_create != null and parsed.get("lobby_snapshot") is Dictionary and str(parsed.get("cid", "")).is_empty():
		# Normal server broadcasts can follow the create ACK in the same poll.
		# Keep only the latest full snapshot until the ordinary caller adopts it.
		_initial_create.broadcast = parsed.duplicate(true)
		return
	if not _retired_initial_cid.is_empty() and str(parsed.get("cid", "")) == _retired_initial_cid:
		if parsed.get("lobby_snapshot") is Dictionary: _retired_initial_room = str(parsed.lobby_snapshot.get("id", ""))
		return
	var retired_room: bool = parsed.get("lobby_snapshot") is Dictionary and not _retired_initial_room.is_empty() and parsed.lobby_snapshot.get("id") == _retired_initial_room
	var private_settlement: bool = parsed.has("lobby_snapshot") and (_settling_initial or (str(parsed.get("cid", "")).is_empty() and retired_room))
	if not private_settlement: message_received.emit(parsed)
	if attempt != generation:
		return
	var cid := str(parsed.get("cid", ""))
	if cid.is_empty() and parsed.get("error") is Dictionary:
		var error: Dictionary = parsed.error
		if Fields.unsigned(error.get("code")) and Fields.strings(error, ["message"], ["message"]):
			var context: Variant = error.get("context", {})
			var reason := str(context.get("reason", error.message)) if context is Dictionary else str(error.message)
			var result := Result.failure(reason, error.message, int(error.code), error)
			_diagnose("server_control_error", {"status_code": int(error.code), "error_code": DiagnosticCodes.error_code(reason)})
			if int(error.code) in [401, 403]:
				terminal_control_error = result
			if _connecting != null:
				_finish_connect(_connecting, result)
			else:
				recovery_required.emit()
		return
	if cid == "":
		var event := _rtc_event(parsed)
		if not event.is_empty():
			# Only the window before a consumer attaches is buffered: a live
			# consumer already sees the frame, and replaying it into the next
			# adapter generation would leak the previous binding. The explicit
			# consumer count is authoritative: the lobby provider keeps its
			# forwarding subscription for its whole lifetime, so the signal
			# connection count never reflects a live consumer.
			if _rtc_consumers == 0 and _rtc_backlog_enabled:
				_rtc_backlog.append(event)
				if _rtc_backlog.size() > RTC_BACKLOG_LIMIT:
					_rtc_backlog = _rtc_backlog.slice(_rtc_backlog.size() - RTC_BACKLOG_LIMIT)
			rtc_event_received.emit(event)
			return
	# Only accepts pending requests; late responses are not stored in the protocol client.
	_deliver_command_response(parsed)

## [code]MULTIPLAYER_RESPONSE_INVALID[/code] guards the original request ID and
## the World/grant shape before a retained reply can publish.
func _deliver_world_entry(parsed: Dictionary) -> void:
	var cid := str(parsed.get("cid", ""))
	var request: CommandRequest = _pending.get(cid)
	if request == null or request.response_key != "world_entry_result":
		return
	var result: Variant = parsed.world_entry_result
	if not result is Dictionary or result.get("entry_request_id") != request.command_id or not result.get("world_snapshot") is Dictionary:
		_complete_command(request, Result.failure("MULTIPLAYER_RESPONSE_INVALID", "Invalid World entry result", 502), false)
		return
	if result.get("status") == "STARTING" and not result.has("grant"):
		if request.result == null and (request.merged_world_init or result.has("remaining_ms")):
			_adopt_world_entry_deadline(request, result.get("remaining_ms"))
		return
	if result.get("status") != "READY" or not result.get("grant") is Dictionary:
		_complete_command(request, Result.failure("MULTIPLAYER_RESPONSE_INVALID", "Invalid World connection grant", 502), false)
		return
	_deliver_command_response(parsed)

func _adopt_world_entry_deadline(request: CommandRequest, remaining: Variant) -> void:
	var staged := _initial_world_entry
	if staged == null or staged.command_id != request.command_id or not Fields.unsigned(remaining, 1) \
			or int(remaining) > WORLD_ENTRY_WAIT_MSEC:
		_complete_command(request, Result.failure("MULTIPLAYER_RESPONSE_INVALID", "Invalid World entry wait window", 502), false)
		return
	var deadline := Time.get_ticks_msec() + int(remaining) + WORLD_ENTRY_DELIVERY_GRACE_MSEC
	if staged.world_deadline_known:
		deadline = mini(staged.deadline_msec, deadline)
		if request.deadline_msec > 0:
			deadline = mini(request.deadline_msec, deadline)
	staged.world_deadline_known = true
	staged.deadline_msec = deadline
	if request.deadline_msec != deadline:
		request.deadline_msec = deadline
		_arm_request_timeout(request.wire_cid)

func _deliver_command_response(parsed: Dictionary) -> void:
	var cid := str(parsed.get("cid", ""))
	if _retired_rtc_commands.has(cid):
		var owner := _retired_rtc_commands[cid]
		_retired_rtc_commands.erase(cid)
		_retire_rtc_reply(parsed.get("rtc_ready"), owner)
		return
	if not _pending.has(cid):
		return
	var request: CommandRequest = _pending[cid]
	if request.result == null and request.op == "world_enter" and parsed.has("world_entry_remaining_ms"):
		_adopt_world_entry_deadline(request, parsed.world_entry_remaining_ms)
	var now := Time.get_ticks_msec()
	var grace_expired := _is_ping_grace_expired(request, now)
	# Transport provides no per-frame receive timestamps. While a ping CID is still
	# pending on the active socket, a valid non-error pong arriving via normal
	# _process() polling proves live bidirectional liveness even past deadline_msec,
	# unless a bounded post-stall grace window was granted and has already expired.
	var valid_late_pong := not grace_expired and request.op == "ping" and _connected and not _closed \
		and not parsed.has("error") and parsed.get("pong") is Dictionary
	if grace_expired or (not valid_late_pong and request.deadline_msec > 0 and now >= request.deadline_msec):
		_expire_request(cid)
		return
	if parsed.has("error"):
		var error: Variant = parsed.error
		if not error is Dictionary or not Fields.strings(error, ["message"], ["message"]) or not Fields.unsigned(error.get("code")):
			_complete_command(request, Result.failure("MULTIPLAYER_RESPONSE_INVALID", "Server returned an invalid command error", 502), false)
		else:
			var context: Variant = error.get("context", {})
			var reason := str(context.get("reason", error.message)) if context is Dictionary else str(error.message)
			_complete_command(request, Result.failure(reason, error.message, int(error.code), error), true)
	else:
		if (not request.response_key.is_empty() and not parsed.has(request.response_key)) \
			or (request.op == "ping" and not parsed.get("pong") is Dictionary):
			_complete_command(request, Result.failure("MULTIPLAYER_RESPONSE_INVALID", "Server omitted or returned an invalid command response", 502), false)
		else:
			_complete_command(request, Result.success(parsed), true)

# On native WebSocketPeer, Godot's bundled wslay rewrites 1012/1013/1014 to
# 1002 ("Protocol error") and does not expose the raw wire code, so that exact
# native-only pair is bounded-retryable while controlled hosts and all other
# 1002 closes remain terminal 400.
static func _handshake_failure_status(code: StringName, error: Error, remote_close_code: int = -1, launch_retired: bool = false, native_ambiguous_proto_close: bool = false) -> int:
	if launch_retired:
		return 400
	if code == &"WEBSOCKET_CONNECT_TIMEOUT":
		return 504
	if code == &"WEBSOCKET_CLOSED":
		return 409 if remote_close_code == -1 or remote_close_code in _TRANSIENT_CLOSE_CODES or native_ambiguous_proto_close else 400
	if code in _TRANSIENT_CONNECT_CODES and error in _TRANSIENT_TRANSPORT_ERRORS:
		return 503
	return 400

static func _is_terminal_transport_close(result: SdkDataResult) -> bool:
	return result != null and not result.ok and result.status_code == 400 \
		and result.error != null and result.error.code == "WEBSOCKET_CLOSED"

static func _post_connect_failure_status(code: StringName, error: Error, remote_close_code: int = -1, launch_retired: bool = false, native_ambiguous_proto_close: bool = false) -> int:
	if launch_retired:
		return 400
	if code == &"WEBSOCKET_CLOSED":
		return 409 if remote_close_code == -1 or remote_close_code == 1000 or remote_close_code in _TRANSIENT_CLOSE_CODES or native_ambiguous_proto_close else 400
	if code == &"WEBSOCKET_RECEIVE_FAILED" and error in _TRANSIENT_TRANSPORT_ERRORS:
		return 409
	return 400

func _send_failure_status(error: Error) -> int:
	if _transport is Transport and _transport._is_launch_retired():
		return 400
	# Godot WSLPeer::_send returns ERR_OUT_OF_MEMORY when its outbound queue is
	# full; single-packet size limits are enforced beforehand by _validate_send.
	return 503 if error in _TRANSIENT_TRANSPORT_ERRORS or error == ERR_OUT_OF_MEMORY else 400

func _on_failed(code: StringName, _error: Error) -> void:
	_retire_lobby_gateway()
	var details := {"transport_code": _diagnostic_code(str(code), ["WEBSOCKET_CONNECT_TIMEOUT", "WEBSOCKET_CLOSED", "WEBSOCKET_CONNECT_FAILED", "WEBSOCKET_RECEIVE_FAILED", "CONNECT_FAILED"]), "transport_error": int(_error)}
	var remote_close_code := -1
	var launch_retired := false
	var native_ambiguous_proto_close := false
	if _transport is Transport:
		remote_close_code = _transport.remote_close_code
		launch_retired = _transport._is_launch_retired()
		native_ambiguous_proto_close = _transport._is_native_ambiguous_proto_close()
		details["remote_close_code"] = remote_close_code
	last_launch_retired = launch_retired
	_diagnose("transport_failed", details)
	if _connecting != null:
		var error_code := str(code) if code in [&"WEBSOCKET_CONNECT_TIMEOUT", &"WEBSOCKET_CLOSED"] else "WEBSOCKET_CONNECT_FAILED"
		var status_code := _handshake_failure_status(code, _error, remote_close_code, launch_retired, native_ambiguous_proto_close)
		_finish_connect(_connecting, Result.failure(error_code, "Lobby connection failed: %s" % code, status_code))
		return
	var post_connect_status := _post_connect_failure_status(code, _error, remote_close_code, launch_retired, native_ambiguous_proto_close)
	_close_socket_with_status("transport_failed", post_connect_status)

func _on_disconnected(reason: String) -> void:
	_retire_lobby_gateway()
	_diagnose("transport_disconnected", {"close_source": _diagnostic_code(reason, ["local_request", "remote_closed", "node_removed", "heartbeat_failed", "recovery_cancelled"])})
	if (_initial_create != null or _world_upgrade_attempt != null) and _connecting != null:
		_finish_connect(_connecting, Result.failure("WEBSOCKET_CLOSED", "Initial lobby socket disconnected", 409))
		return
	close_socket(1000, reason)

## Reuse the original retry owner and fresh-ticket path. Do not replay a
## handshake here or clear the existing initial-create command identity.
func _retire_lobby_gateway() -> void:
	if not _using_lobby_gateway: return
	_using_lobby_gateway = false
	if _client is PlatformClient and _client._lobby_gateway_retire.is_valid():
		_client._lobby_gateway_retire.call()
	_diagnose("lobby_gateway_fallback", {"gateway_selected": false})

func _bind_transport() -> void:
	if not _transport.message_received.is_connected(_on_message):
		_transport.message_received.connect(_on_message)
		_transport.connection_failed.connect(_on_failed)
		_transport.transport_disconnected.connect(_on_disconnected)
		if _transport.has_signal("packet_rejected"):
			_transport.packet_rejected.connect(_on_packet_rejected)

func _on_packet_rejected(_peer_id: int, _code: StringName) -> void:
	_diagnose("packet_rejected")
	terminal_control_error = Result.failure("CONTROL_FRAME_TOO_LARGE", "Control frame exceeds the bounded transport receive limit", 413)
	recovery_required.emit()

func _release_transport(reason: String = "connection_failed") -> void:
	_stop_heartbeat()
	if not is_instance_valid(_transport):
		return
	if _transport.message_received.is_connected(_on_message):
		_transport.message_received.disconnect(_on_message)
		_transport.connection_failed.disconnect(_on_failed)
		_transport.transport_disconnected.disconnect(_on_disconnected)
		if _transport.has_signal("packet_rejected") and _transport.packet_rejected.is_connected(_on_packet_rejected):
			_transport.packet_rejected.disconnect(_on_packet_rejected)
	if _owns_transport:
		_transport.disconnect_transport(reason)
		_transport.queue_free()
	if _owns_transport:
		_transport = null

## Application ping/pong also works in Web exports, where WebSocketPeer's
## protocol heartbeat is unavailable. Each callback belongs to one socket.
func _start_heartbeat(attempt: int) -> void:
	_stop_heartbeat()
	_heartbeat = Timer.new()
	_heartbeat.process_mode = Node.PROCESS_MODE_ALWAYS
	_heartbeat.ignore_time_scale = true
	_heartbeat.one_shot = true
	_heartbeat.wait_time = float(IDLE_PROBE_INTERVAL_MSEC) / 1000.0 if lobby_recovery_version == 1 else HEARTBEAT_INTERVAL_SECONDS
	_client.add_child(_heartbeat)
	_heartbeat.timeout.connect(_send_heartbeat.bind(attempt))
	_heartbeat.start()

func _stop_heartbeat() -> void:
	if is_instance_valid(_heartbeat):
		_heartbeat.stop()
		_heartbeat.queue_free()
	_heartbeat = null

func _send_heartbeat(attempt: int) -> void:
	if attempt != generation or not _connected or _closed:
		return
	if lobby_recovery_version == 1:
		var remaining := IDLE_PROBE_INTERVAL_MSEC - (Time.get_ticks_msec() - _last_received_msec)
		if remaining > 0:
			if is_instance_valid(_heartbeat):
				_heartbeat.start(float(remaining) / 1000.0)
			return
	# One timer owns both legacy keepalive and the recovery-v1 idle probe.
	var probe := CommandRequest.new()
	probe.command_id = _new_command_id()
	probe.op = "ping"
	probe.payload = {}
	probe.response_key = "pong"
	var timeout := IDLE_PROBE_TIMEOUT_SECONDS if lobby_recovery_version == 1 else -1.0
	var result: SdkDataResult = await _send_command_request(probe, timeout)
	if attempt != generation or not _connected or _closed:
		return
	if not result.ok:
		_diagnose("heartbeat_failed", {"status_code": result.status_code, "error_code": _diagnostic_code(result.error.code if result.error != null else "", ["MULTIPLAYER_REQUEST_TIMEOUT", "WEBSOCKET_CLOSED", "WEBSOCKET_SEND_FAILED", "MULTIPLAYER_RESPONSE_INVALID", "NODE_DRAINING", "AUTH_INVALID", "FENCED"])})
		close_socket(1000, "heartbeat_failed")
		return
	if is_instance_valid(_heartbeat):
		_heartbeat.wait_time = float(IDLE_PROBE_INTERVAL_MSEC) / 1000.0 if lobby_recovery_version == 1 else HEARTBEAT_INTERVAL_SECONDS
		_heartbeat.start()

func _diagnose(reason: String, details: Dictionary = {}) -> void:
	var properties := {
		"reason": reason,
		"observed_monotonic_ms": Time.get_ticks_msec(),
		"observed_wall_ms": int(Time.get_unix_time_from_system() * 1000.0),
		"control_generation": generation, "stream_epoch": _stream_epoch,
		"last_sequence": _received_seq, "pending_request_count": _pending.size(),
		"connected": _connected, "recovery_version": lobby_recovery_version,
		"idle_ms": maxi(0, Time.get_ticks_msec() - _last_received_msec),
	}
	properties.merge(details)
	control_diagnostic.emit(properties)

static func _diagnostic_code(value: String, allowed: Array) -> String:
	return value if value in allowed else "other"

func _new_command_prefix() -> String:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	return "%d-%d-%d-%d" % [
		int(Time.get_unix_time_from_system() * 1000000.0),
		Time.get_ticks_usec(),
		get_instance_id(),
		rng.randi(),
	]

func _new_command_id() -> String:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	return "cmd-%d-%d-%d-%d-%d" % [
		int(Time.get_unix_time_from_system() * 1000000.0),
		Time.get_ticks_usec(),
		get_instance_id(),
		_sequence,
		rng.randi(),
	]

## JSON.parse_string validates the document; this scanner measures the raw
## UTF-8 object span at resync_response.snapshot. Reserializing parsed floats
## would change integer formatting and incorrectly reject the exact size limit.
static func _snapshot_wire_bytes(packet: PackedByteArray) -> int:
	var depth := 0
	var string_start := -1
	var escaped := false
	var response_depth := -1
	var snapshot_depth := -1
	var snapshot_start := -1
	var pending_response := false
	var pending_snapshot := false
	var measured := -1
	for index in packet.size():
		var byte := packet[index]
		if string_start >= 0:
			if escaped:
				escaped = false
			elif byte == 92:
				escaped = true
			elif byte == 34:
				var next := index + 1
				while next < packet.size() and packet[next] in [9, 10, 13, 32]: next += 1
				if next < packet.size() and packet[next] == 58:
					var key: Variant = JSON.parse_string(packet.slice(string_start, index + 1).get_string_from_utf8())
					pending_response = depth == 1 and key == "resync_response"
					pending_snapshot = depth == response_depth and key == "snapshot"
				string_start = -1
			continue
		if byte == 34:
			string_start = index
		elif byte in [123, 91]:
			depth += 1
			if pending_response:
				response_depth = depth
				pending_response = false
			if pending_snapshot:
				snapshot_depth = depth
				snapshot_start = index
				pending_snapshot = false
		elif byte in [125, 93]:
			if depth == snapshot_depth:
				measured = index - snapshot_start + 1
				snapshot_depth = -1
			if depth == response_depth: response_depth = -1
			depth -= 1
	return measured
