class_name MultiplayerOnlineProvider
extends RefCounted

const Protocol := preload("res://addons/gamewave_sdk/platform/protocol/clients/lobby_client.gd")
const PartyProvider := preload("res://addons/gamewave_sdk/platform/services/party/multiplayer_party_provider.gd")
const ChatProvider := preload("res://addons/gamewave_sdk/platform/services/chat/multiplayer_chat_provider.gd")
const Result := preload("res://addons/gamewave_sdk/platform/contracts/common/sdk_data_result.gd")
const WorldEntryResult := preload("res://addons/gamewave_sdk/platform/contracts/world/world_entry_result.gd")
const ConnectionCodec := preload("res://addons/gamewave_sdk/platform/protocol/codec/connection_codec.gd")
const MultiplayerProtocol := preload("res://addons/gamewave_sdk/platform/protocol/clients/multiplayer_client.gd")

signal party_changed(party: Dictionary)
signal room_changed(room: Dictionary)
signal room_restored(room: Dictionary)
signal presence_changed(event: Dictionary)
signal chat_message_received(message: Dictionary)
signal connected()
signal disconnected()
signal recovery_required()
signal control_diagnostic(properties: Dictionary)
signal connection_finished(result: SdkDataResult)
## RTC signaling is carried on the same lobby socket the provider owns; the
## adapter never polls the socket itself.
signal rtc_event_received(event: Dictionary)

var _protocol: RefCounted
var _party: RefCounted
var _chat: RefCounted
var _control_attempt_generation := 0
## Internal ownership observation for an initial fixed-release profile read.
var _profile_client: PlatformClient:
	get: return _protocol._http
var _connected: bool:
	get: return _protocol.realtime.is_connected_to_service()
var request_timeout_seconds: float = 8.0:
	set(value):
		request_timeout_seconds = value
		if _protocol != null:
			_protocol.realtime.request_timeout_seconds = value

func _prefetch_profile(options: Dictionary) -> SdkDataResult:
	var requested := options.duplicate(true)
	requested["resolve_active_release"] = true
	return await _protocol.multiplayer_profile(requested, true)

func _prepare_initial_lobby(value: Variant, options: Dictionary) -> SdkDataResult:
	return _protocol._prepare_initial_lobby(value, options)

func _init(client: PlatformClient = null, transport: Variant = null) -> void:
	_protocol = Protocol.new(client, transport)
	_party = PartyProvider.new(_protocol)
	_chat = ChatProvider.new(_protocol)
	_party.party_changed.connect(party_changed.emit)
	_chat.chat_message_received.connect(chat_message_received.emit)
	_protocol.room_received.connect(_receive_room)
	_protocol.control_room_received.connect(room_restored.emit)
	_protocol.presence_received.connect(presence_changed.emit)
	_protocol.realtime.connected.connect(connected.emit)
	_protocol.realtime.disconnected.connect(_on_disconnected)
	_protocol.realtime.connection_finished.connect(connection_finished.emit)
	_protocol.realtime.rtc_event_received.connect(rtc_event_received.emit)
	_protocol.realtime.recovery_required.connect(recovery_required.emit)
	_protocol.realtime.control_diagnostic.connect(control_diagnostic.emit)

func _world_transfer_realtime() -> RefCounted:
	return _protocol.realtime

func supports_control_recovery() -> bool:
	return _protocol.realtime.lobby_recovery_version == 1

func set_command_identity(user_id: String, client_id: String, session_id: String) -> void:
	_protocol.realtime.set_command_identity(user_id, client_id, session_id)

func control_identity_matches(user_id: String, client_id: String, session_id: String) -> bool:
	return not user_id.is_empty() and not client_id.is_empty() and not session_id.is_empty() and user_id == _protocol.realtime._user_id and client_id == _protocol.realtime._client_id and session_id == _protocol.realtime._session_id

func pause_control() -> void:
	_protocol.realtime.mutations_paused = true

func cancel_control_attempt(close_connection: bool = true) -> void:
	_control_attempt_generation += 1
	_protocol.cancel_restore()
	_protocol.realtime.recovery_deadline_msec = 0
	if close_connection or not _protocol.realtime.is_connected_to_service():
		_protocol.realtime.close_socket(1000, "recovery_cancelled")
	else:
		_protocol.realtime.cancel_requests()

func resume_control() -> void:
	_protocol.realtime.recovery_deadline_msec = 0
	_protocol.realtime.mutations_paused = false

func restore_control(room: Dictionary, party: Dictionary, channel: Dictionary, options: Dictionary) -> SdkDataResult:
	if _protocol.realtime.terminal_control_error != null:
		return _protocol.realtime.terminal_control_error.copy()
	_control_attempt_generation += 1
	var attempt := _control_attempt_generation
	var source: RefCounted = self
	var cancelled: Callable = options.cancelled
	var request_options := options.duplicate()
	request_options["cancelled"] = func() -> bool: return source._control_attempt_generation != attempt or not cancelled.is_valid() or cancelled.call()
	_protocol.realtime.recovery_deadline_msec = int(options.deadline_msec)
	var connected: SdkDataResult = await connect_socket()
	if attempt != _control_attempt_generation or request_options.cancelled.call():
		return Result.failure("CONNECTION_CANCELLED", "Control attempt was cancelled", 409)
	if not connected.ok:
		return connected
	return await _protocol.restore_control(str(room.get("room_id", "")), str(party.get("party_id", "")), str(room.get("game_session_id", "")), str(channel.get("channel_id", "")), request_options)

func configure(client: PlatformClient) -> void:
	close_socket()
	_protocol.configure(client)

# A fresh connect advances the socket generation once. Joining an existing
# connection or handshake never grants the departure permission to close it.
func _departure_socket_guard() -> Callable:
	var realtime: RefCounted = _protocol.realtime
	var owned: bool = not realtime.is_connected_to_service() and realtime._connecting == null
	# A transfer can take over a healthy socket without reconnecting.
	var attempt := _control_attempt_generation
	var expected: int = realtime.generation + int(owned)
	return func(release: bool) -> bool:
		if attempt != _control_attempt_generation or _protocol.realtime != realtime or realtime.generation != expected: return false
		if release and owned and (realtime.is_connected_to_service() or realtime._connecting != null):
			close_socket()
		return true

func connect_socket(_appear_online: bool = true, timeout: int = 10) -> SdkDataResult:
	return await _protocol.realtime.connect_socket(timeout)

func _connect_world_control(deadline_msec: int) -> SdkDataResult:
	var refusal: SdkDataResult = _protocol.realtime.terminal_control_error
	if refusal != null and refusal.status_code == 403:
		return refusal.copy()
	return await _protocol.realtime.connect_socket(10, deadline_msec)

## Dedicated Server signaling uses a Runtime Host-issued one-shot socket ticket;
## it must not go through the user-authenticated socket-ticket endpoint.
func connect_socket_ticket(socket_ticket: String, timeout: int = 10) -> SdkDataResult:
	return await _protocol.realtime.connect_socket_ticket(socket_ticket, timeout)

func close_socket(code: int = 1000, reason: String = "client_close") -> SdkDataResult:
	return _protocol.realtime.close_socket(code, reason)

func _on_disconnected() -> void:
	_party.reset()
	disconnected.emit()

func _send_command(op: String, payload: Dictionary, response_key: String) -> SdkDataResult:
	return await _protocol.realtime.send_command(op, payload, response_key)

func _prefetch_world_entry(game_id: String, release_id: String, options: Dictionary) -> SdkWorldEntryResult:
	return await _protocol._prefetch_world_entry(game_id, release_id, options)

func _complete_world_entry_upgrade(target: WorldEntryTarget, deadline_msec: int = 0, cancelled: Callable = Callable()) -> SdkWorldEntryResult:
	var generation: int = _protocol.realtime.generation
	var result: SdkWorldEntryResult = await _protocol._complete_world_entry_upgrade(target, deadline_msec, cancelled)
	if generation != _protocol.realtime.generation or (cancelled.is_valid() and cancelled.call()):
		return WorldEntryResult.failure("CONNECTION_CANCELLED", "World target resolution was cancelled", 409)
	return result.copy()

func resolve_world_entry(game_id: String, release_id: String = "") -> SdkWorldEntryResult:
	var generation: int = _protocol.realtime.generation
	var result: SdkWorldEntryResult = await _protocol.resolve_world_entry(game_id, release_id)
	if generation != _protocol.realtime.generation:
		return WorldEntryResult.failure("CONNECTION_CANCELLED", "World target resolution was cancelled", 409)
	return result.copy()

func _resolve_world_entry_guarded(game_id: String, release_id: String = "", deadline_msec: int = 0, cancelled: Callable = Callable()) -> SdkWorldEntryResult:
	var generation: int = _protocol.realtime.generation
	var result: SdkWorldEntryResult = await _protocol._resolve_world_entry_guarded(game_id, release_id, deadline_msec, cancelled)
	if generation != _protocol.realtime.generation or (cancelled.is_valid() and cancelled.call()):
		return WorldEntryResult.failure("CONNECTION_CANCELLED", "World target resolution was cancelled", 409)
	return result.copy()

func send_world_command(op: String, payload: Dictionary, response_key: String = "world_snapshot") -> SdkDataResult:
	if op not in ["world_enter", "world_join", "world_resume", "world_refresh", "world_leave"]:
		return Result.failure("INVALID_WORLD_COMMAND", "Unsupported World command: %s" % op, 400)
	return await _protocol.realtime.send_command(op, payload, response_key)

func _supports_world_control_entry(selected: bool = false) -> bool:
	if selected:
		return _protocol.realtime.world_entry_selected_version == 1
	return _protocol.realtime.world_entry_version == 1 and _profile_client.network_region == null

## [code]COMMAND_OUTCOME_UNKNOWN[/code] requires the same request on a node
## that supports World entry recovery.
func _enter_world_control(game_id: String, release_id: String, key: String, access_token: String, options: Dictionary, deadline: int, staged: RefCounted = null, can_send := Callable()) -> SdkDataResult:
	var realtime = _protocol.realtime
	var upgrade: RefCounted = realtime._take_world_upgrade(staged)
	if upgrade != null:
		if upgrade.result == null:
			await upgrade.finished
		if realtime._pending.get(upgrade.wire_cid) == upgrade:
			realtime._pending.erase(upgrade.wire_cid)
		return _world_control_result(upgrade.result)
	if options.get("shard_policy") == "idle" or not _supports_world_control_entry(not str(options.get("world_shard_id", "")).is_empty()):
		return Result.failure("COMMAND_OUTCOME_UNKNOWN", "Restore World entry on a compatible control connection", 409)
	var payload := _world_control_payload(game_id, release_id, access_token, options)
	if staged != null and staged.outcome != "NOT_SENT":
		payload = staged.payload.duplicate(true)
		payload.connection.access_token = access_token
		var region: NetworkRegionSelection = _profile_client.network_region
		if str(payload.get("network_region_id", "")) != (region.id if region != null else ""):
			return Result.failure("CONNECTION_CANCELLED", "Selected World region changed during entry", 409)
		payload.erase("network_region_id")
	var result: SdkDataResult = await realtime.send_command(
		"world_enter", payload, "world_entry_result", false, maxf(0.001, float(deadline - Time.get_ticks_msec()) / 1000.0), deadline, key, can_send)
	return _world_control_result(result)

func _stage_initial_world_control(game_id: String, release_id: String, key: String, options: Dictionary, deadline: int, current: Callable) -> RefCounted:
	var payload := _world_control_payload(game_id, release_id, _profile_client.realtime_access_token, options)
	var region: NetworkRegionSelection = _profile_client.network_region
	if (payload.has("world_shard_id") or payload.has("shard_policy")) and region != null:
		if region.game_id != game_id or region.release_id != release_id:
			return null
		payload["network_region_id"] = region.id
	return _protocol.realtime._stage_initial_world_entry(key, payload, deadline, current)

func _world_control_payload(game_id: String, release_id: String, access_token: String, options: Dictionary) -> Dictionary:
	var payload := {
		"game_id": game_id, "release_id": release_id,
		"game_client_protocol": "game-client-owner-v1",
		"connection": {
			"access_token": access_token,
			"supported_transports": options.get("supported_transports", ["ws", "wss"]),
			"supported_protocol_versions": options.get("supported_protocol_versions", ["1"]),
			"capabilities": MultiplayerProtocol._grant_capabilities(options),
		},
	}
	var world_id := str(options.get("world_shard_id", ""))
	if options.get("shard_policy") == "idle":
		payload["shard_policy"] = "idle"
	if not world_id.is_empty():
		payload["world_shard_id"] = world_id
		for key: String in ["expected_runtime_epoch", "wake_if_dormant"]:
			if options.has(key): payload[key] = options[key]
	return payload

func _world_control_result(result: SdkDataResult) -> SdkDataResult:
	if not result.ok:
		return result
	var entry: Dictionary = result.data.world_entry_result
	return Result.success({"world_snapshot": entry.world_snapshot, "grant": ConnectionCodec.normalize(entry.grant)})

func _restore_world_control_before(world_id: String, deadline_msec: int) -> SdkDataResult:
	return await _protocol.realtime.send_command("world_refresh", {"world_shard_id":world_id}, "world_snapshot", true, -1.0, deadline_msec)

## send_rtc_command sends one rtc_* command on the shared lobby socket and waits
## for its acknowledgement. It is the only way signaling reaches the service:
## the adapter never opens or polls a socket of its own.
func send_rtc_command(op: String, payload: Dictionary) -> SdkDataResult:
	if not op.begins_with("rtc_"):
		return Result.failure("INVALID_RTC_COMMAND", "Not an RTC signaling command: %s" % op, 400)
	return await _protocol.realtime.send_command(op, payload, "")

## take_rtc_backlog returns RTC frames that arrived before an adapter attached.
func supports_grant_attach() -> bool:
	return _protocol.realtime.supports_grant_attach()

func _supports_world_grant_attach() -> bool:
	return _protocol.realtime._supports_world_grant_attach()

func prepare_grant_attach(session_id: String, options: Dictionary) -> SdkDataResult:
	return await _protocol.realtime.prepare_grant_attach(session_id, options)

func take_prepared_rtc(session_id: String, attempt_id: String, grant_id: String) -> SdkDataResult:
	return _protocol.realtime.take_prepared_rtc(session_id, attempt_id, grant_id)

func cancel_prepared_rtc(session_id: String, key: String) -> void:
	_protocol.realtime.cancel_prepared_rtc(session_id, key)

func take_rtc_backlog() -> Array[Dictionary]:
	return _protocol.realtime.take_rtc_backlog()


## The RTC adapter registers as the live consumer of rtc frames: while it is
## attached frames are delivered on rtc_event_received instead of being buffered.
func register_rtc_consumer() -> void:
	_protocol.realtime.register_rtc_consumer()


func unregister_rtc_consumer() -> void:
	_protocol.realtime.unregister_rtc_consumer()


## rtc_context is a read-only view of the connection the signaling rides on.
func rtc_context() -> Dictionary:
	return {
		"connected": _protocol.realtime.is_connected_to_service(),
		"generation": _protocol.realtime.generation,
	}

func list_rooms(options: Dictionary = {}) -> SdkDataResult:
	var generation: int = _protocol.realtime.generation
	var result: SdkDataResult = await _protocol.list_rooms(options)
	if generation != _protocol.realtime.generation:
		return Result.failure("CONNECTION_CANCELLED", "Room list request was cancelled", 409)
	if not result.ok:
		return result
	return result

func _new_solo_match_id() -> String:
	var realtime = _protocol.realtime
	if not realtime._match_play_enabled or realtime._initial_create != null or not realtime._recovery_commands.is_empty():
		return ""
	return realtime._new_command_id()

func _play_solo_match(options: Dictionary, command_id: String, can_send: Callable) -> SdkDataResult:
	return await _protocol._play_solo_match(options, command_id, can_send)

func create_room(room_name: String, options: Dictionary = {}) -> SdkDataResult:
	var request_options := options.duplicate(true)
	request_options["name"] = room_name
	var result: SdkDataResult = await _protocol.create_room(request_options)
	if result.ok:
		var room: Dictionary = result.data.get("room", {})
		_receive_room(room)
	return result

## multiplayer_profile exposes the published release's multiplayer contract
## (player range and transport). The lobby needs the declared range to default a
## new room's capacity to a value the control plane accepts.
func multiplayer_profile(options: Dictionary = {}) -> SdkDataResult:
	return await _protocol.multiplayer_profile(options)

func join_room(room_id: String, _options: Dictionary = {}) -> SdkDataResult:
	var result: SdkDataResult = await _protocol.join_room(room_id)
	if result.ok:
		_receive_room(result.data.get("room", {}))
	return result

func leave_room(room_id: String, expected_revision: int) -> SdkDataResult:
	if expected_revision <= 0:
		return Result.failure("ROOM_REVISION_REQUIRED", "Leave room requires the current room revision")
	var result: SdkDataResult = await _protocol.leave_room(room_id, expected_revision)
	if result.ok:
		_chat.leave_room(room_id)
	return result

func cancel_match(game_session_id: String) -> SdkDataResult:
	return await _protocol.cancel_match(game_session_id)

func set_ready(room_id: String, ready: bool, expected_revision: int) -> SdkDataResult:
	if expected_revision <= 0:
		return Result.failure("ROOM_REVISION_REQUIRED", "Ready state requires the current room revision")
	var result: SdkDataResult = await _protocol.set_ready(room_id, expected_revision, ready)
	if result.ok:
		_receive_room(result.data.get("room", {}))
		result.data["ready"] = ready
	return result

func start_game(room_id: String, options: Dictionary = {}) -> SdkDataResult:
	var revision := int(options.get("expected_revision", 0))
	if revision <= 0:
		return Result.failure("ROOM_REVISION_REQUIRED", "Start game requires the current room revision")
	var result: SdkDataResult = await _protocol.start_game(room_id, revision)
	if not result.ok:
		return result
	var data: Dictionary = result.data
	var game_session_id := str(data.get("game_session_id", data.get("session_id", "")))
	var room: Variant = data.get("room", {})
	if room is Dictionary and not room.is_empty():
		_receive_room(room)
	result.data = {
		"room_id": room_id,
		"game_session_id": game_session_id,
		"session_id": game_session_id,
		"room": room if room is Dictionary else {},
	}
	return result

func create_party(open: bool = true, max_size: int = 4) -> SdkDataResult:
	return await _party.create_party(open, max_size)

func join_party(party_id: String) -> SdkDataResult:
	return await _party.join_party(party_id)

func leave_party(party_id: String) -> SdkDataResult:
	return await _party.leave_party(party_id)

func join_chat(room_id: String, options: Dictionary = {}) -> SdkDataResult:
	return await _chat.join_chat(room_id, options)

func join_lobby_chat(game_id: String, options: Dictionary = {}) -> SdkDataResult:
	return await _chat.join_lobby_chat(game_id, options)

func send_chat(room_id: String, content: Dictionary) -> SdkDataResult:
	return await _chat.send_chat(room_id, content)

func send_lobby_chat(game_id: String, content: Dictionary) -> SdkDataResult:
	return await _chat.send_lobby_chat(game_id, content)

func list_chat_history(room_id: String, options: Dictionary = {}) -> SdkDataResult:
	return await _chat.list_chat_history(room_id, options)

func list_lobby_chat_history(game_id: String, options: Dictionary = {}) -> SdkDataResult:
	return await _chat.list_lobby_chat_history(game_id, options)

func _receive_room(room: Dictionary) -> void:
	room_changed.emit(room)
