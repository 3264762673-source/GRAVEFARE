class_name LobbyService
extends RefCounted

const LobbyContractScript := preload("res://addons/gamewave_sdk/platform/contracts/lobby/lobby_contract.gd")
const SdkResultScript := preload("res://addons/gamewave_sdk/platform/contracts/common/sdk_data_result.gd")
const SOLO_CLEANUP_WINDOW_MSEC := 180000

signal domain_event(type: String, properties: Dictionary)
signal state_changed(state: String)
signal rooms_changed(rooms: Array)
signal room_changed(room: Dictionary)
signal presence_changed(event: Dictionary)
signal room_exit_started()
signal control_state_changed(ready: bool)

class PendingOperation extends "res://addons/gamewave_sdk/platform/contracts/common/pending_request.gd":
	var generation := 0
	var cancelled := false

## A speculative read never publishes state until the lifecycle accepts it.
class ProfilePrefetch extends PendingOperation:
	var initial_create_id: String
	var source: RefCounted
	var source_client: PlatformClient
	var options: Dictionary
	var service_release: String
	var started := false
	var retired := false
	var accepted := false
	func is_cancelled() -> bool:
		return cancelled


class SoloCancelDeparture:
	var game_id: String
	var release_id: String
	var user_id: String
	var client_id: String
	var deadline_msec: int

var provider: Variant
var release_id := ""
var current_room: Dictionary = {}
var rooms: Array = []
var state := LobbyContractScript.STATE_IDLE
## Player range the published release declares, learned from the control plane.
## `published_max_players == 0` means "not known yet"; it is the only capacity a
## host can pick before a room exists.
var published_min_players := 0
var published_max_players := 0
var _published_profile_loaded := false

var _generation := 0
var _pending_requests: Array = []
var _initial_profile_prefetch: ProfilePrefetch
var _start_pending: PendingOperation
var _accept_room_updates := false
var _leaving_room := false
# The receipt can survive returning to the lobby, but is scoped to the same
# release and authenticated client. MPS remains the authority on reopening.
var _solo_match_room_id := ""
var _solo_cancel_departure: SoloCancelDeparture
var control_ready := true

func suspend_control() -> void:
	control_ready = false
	cancel_pending()
	_accept_room_updates = not current_room.is_empty()
	control_state_changed.emit(false)

func restore_control_ready(room_list: Array) -> void:
	rooms = room_list.duplicate(true)
	rooms_changed.emit(rooms)
	control_ready = true
	control_state_changed.emit(true)

func _resume_control() -> void:
	if control_ready:
		return
	control_ready = true
	control_state_changed.emit(true)

func _control_paused() -> SdkDataResult:
	return SdkResultScript.failure("LOBBY_CONTROL_RECOVERING", "Lobby control is unavailable; mutations are suspended", 409, {"outcome": "NOT_SENT"})

func _init(provider_value: Variant = null) -> void:
	set_provider(provider_value)

func set_provider(provider_value: Variant) -> void:
	if provider == provider_value:
		return
	if not current_room.is_empty():
		room_exit_started.emit()
	_disconnect_provider_signals()
	cancel_pending()
	provider = provider_value
	_solo_cancel_departure = null
	_connect_provider_signal("room_changed", "_on_provider_room_changed")
	_connect_provider_signal("room_restored", "_on_provider_room_restored")
	_connect_provider_signal("presence_changed", "_on_provider_presence_changed")
	reset_session()

func detach_provider() -> void:
	if not current_room.is_empty():
		room_exit_started.emit()
	_disconnect_provider_signals()
	provider = null
	_solo_cancel_departure = null
	reset_session()

func reset_session() -> void:
	control_ready = true
	cancel_pending()
	_accept_room_updates = false
	_leaving_room = false
	_solo_match_room_id = ""
	current_room = {}
	rooms = []
	published_min_players = 0
	published_max_players = 0
	_published_profile_loaded = false
	_set_state(LobbyContractScript.STATE_IDLE)
	room_changed.emit(current_room)
	rooms_changed.emit(rooms)

func cancel_pending() -> void:
	_cancel_pending(false)

func _cancel_pending(keep_initial_create: bool) -> void:
	_generation += 1
	if not keep_initial_create and provider is MultiplayerOnlineProvider:
		provider._protocol.realtime._cancel_initial_lobby_create()
	_initial_profile_prefetch = null
	var cancelled_result := SdkResultScript.failure("CONNECTION_CANCELLED", "Lobby request was cancelled", 409)
	var requests := _pending_requests.duplicate()
	_pending_requests.clear()
	for request in requests:
		request.cancelled = true
		request.complete(cancelled_result)
	if _start_pending != null:
		var pending := _start_pending
		_start_pending = null
		pending.cancelled = true
		pending.complete(cancelled_result)

func list_rooms(options: Dictionary = {}) -> SdkDataResult:
	var result: SdkDataResult = await _invoke_provider("list_rooms", [_release_options(options)])
	if not result.ok:
		return result
	var next_rooms: Array = []
	var data := _result_data(result)
	var source_rooms: Variant = data.get("rooms", [])
	if source_rooms is Array:
		for room in source_rooms:
			if room is Dictionary:
				next_rooms.append(room.duplicate(true))
	rooms = next_rooms
	rooms_changed.emit(rooms)
	return _with_data(result, {"rooms": rooms})

func create_room(room_name: String, options: Dictionary = {}) -> SdkDataResult:
	if not control_ready:
		return _control_paused()
	if not current_room.is_empty():
		room_exit_started.emit()
	# This ordinary caller adopts the prepared create; all explicit cancellation
	# paths still retire it, including cancellation during fallback grace.
	_cancel_pending(true)
	var operation_id := _generation
	_accept_room_updates = false
	_leaving_room = false
	var request_options := _release_options(options)
	await _resolve_room_capacity(request_options)
	if operation_id != _generation:
		return SdkResultScript.failure("CONNECTION_CANCELLED", "Create room was cancelled", 409)
	var result: SdkDataResult = await _invoke_provider("create_room", [room_name, request_options])
	if not result.ok:
		_restore_room_updates_after_failed_replacement(operation_id)
		return result
	if operation_id != _generation:
		return SdkResultScript.failure("CONNECTION_CANCELLED", "Create room was cancelled", 409)
	var room := _extract_data_object(result, "room")
	current_room = room
	_accept_room_updates = not current_room.is_empty()
	_set_state(_state_for_room(current_room))
	room_changed.emit(current_room)
	domain_event.emit("room_created", {"room_id": current_room.get("room_id", "")})
	return _with_data(result, {"room": current_room})

func _release_options(options: Dictionary) -> Dictionary:
	var request_options := options.duplicate(true)
	if str(request_options.get("release_id", "")) == "" and release_id != "":
		request_options["release_id"] = release_id
	return request_options

## _resolve_room_capacity fills in the room capacity the caller left open. A game
## may pin it through `lobby_options.max_players`; otherwise the published
## release's own limit is the only value that cannot be rejected, because the
## control plane accepts nothing outside the declared player range. When the
## range is unknown the field stays unset, which leaves the decision with the
## service instead of inventing a capacity.
func _resolve_room_capacity(options: Dictionary) -> void:
	if options.has("max_players") or options.has("max_size"):
		return
	var capacity := await published_max_room_players(options)
	if capacity > 0:
		options["max_players"] = capacity

class PublishedProfile:
	var game_id: String
	var release_id: String
	var minimum: int
	var maximum: int
	var runtime_kind: String
	func copy() -> PublishedProfile:
		var value := PublishedProfile.new()
		value.game_id = game_id
		value.release_id = release_id
		value.minimum = minimum
		value.maximum = maximum
		value.runtime_kind = runtime_kind
		return value

class ProfileResult extends SdkResult:
	var profile: PublishedProfile
	func _init(value: PublishedProfile = null, status: int = 200, issue: SdkError = null) -> void:
		if issue == null and (value == null or value.game_id.is_empty() or value.release_id.is_empty() or value.minimum < 1 or value.maximum < value.minimum or value.maximum > 64 or value.runtime_kind != "match"):
			issue = SdkError.new("RESULT_INVALID", "Successful room profile requires a valid Match policy")
			status = 502
		super(status, issue)
		profile = value
	func copy() -> ProfileResult:
		return ProfileResult.new(profile.copy() if profile != null else null, status_code, error.copy() if error != null else null)

## A detached policy read. Automatic entry keeps this result locally, not in the
## compatibility capacity cache, so a late read cannot rewrite a new entry's policy.
func published_profile(options: Dictionary = {}) -> ProfileResult:
	var requested := _release_options(options)
	requested["resolve_active_release"] = true
	var result := _take_profile_prefetch(requested)
	if result == null:
		result = await _invoke_provider("multiplayer_profile", [requested])
	if not result.ok: return ProfileResult.new(null, result.status_code, result.error.copy())
	var data := result.data
	var game_id: Variant = data.get("game_id")
	var selected: Variant = data.get("release_id")
	var minimum: Variant = data.get("min_players")
	var maximum: Variant = data.get("max_players")
	if not game_id is String or game_id != requested.get("game_id") or not selected is String or selected.is_empty() \
			or (requested.get("release_id", "") != "" and selected != requested.release_id) \
			or not minimum is int or not maximum is int or minimum < 1 or maximum < minimum or maximum > 64:
		return ProfileResult.new(null, 502, SdkError.new("MATCH_PLAYER_RANGE_UNAVAILABLE", "Published room profile is invalid"))
	if data.get("runtime_kind") != "match": return ProfileResult.new(null, 409, SdkError.new("MATCH_ASSIGNMENT_REQUIRED", "Automatic Match entry requires a Match release"))
	var profile := PublishedProfile.new()
	profile.game_id = game_id
	profile.release_id = selected
	profile.minimum = minimum
	profile.maximum = maximum
	profile.runtime_kind = data.runtime_kind
	return ProfileResult.new(profile, result.status_code)

## published_max_room_players resolves how many players the published release
## allows. The answer is cached for the session; a failed lookup is not, so a
## transient error or a service without the profile route does not become
## permanent state. Zero means unknown.
func published_max_room_players(options: Dictionary = {}) -> int:
	if _published_profile_loaded:
		return published_max_players
	var result: SdkDataResult = await _invoke_provider("multiplayer_profile", [_release_options(options)])
	if not result.ok:
		return 0
	var data := _result_data(result)
	published_min_players = int(data.get("min_players", 0))
	published_max_players = int(data.get("max_players", 0))
	_published_profile_loaded = published_max_players > 0
	return published_max_players

func _prepare_profile_prefetch(options: Dictionary, initial_profile: Variant = null) -> ProfilePrefetch:
	_finish_profile_prefetch(_initial_profile_prefetch, false)
	_initial_profile_prefetch = null
	if not current_room.is_empty() or not (provider is MultiplayerOnlineProvider) or provider._connected:
		return null
	var request_options := _release_options(options)
	if str(request_options.get("game_id", "")).is_empty() or str(request_options.get("release_id", "")).is_empty():
		return null
	if bool(request_options.get("resolve_active_release", false)):
		return null
	# Caller-owned cancellation, credentials and deadlines retain their original
	# dispatch point. Only the SDK-owned fixed-release read is speculative.
	for key in ["cancelled", "deadline_msec", "auth_token", "headers", "base_url", "use_realtime_auth"]:
		if request_options.has(key):
			return null
	var pending := ProfilePrefetch.new()
	pending.generation = _generation
	pending.source = provider
	pending.source_client = provider._profile_client
	pending.options = request_options
	pending.service_release = release_id
	_initial_profile_prefetch = pending
	if initial_profile != null:
		var inline_result: SdkDataResult = provider._prepare_initial_lobby(initial_profile, request_options)
		if inline_result.ok:
			pending.initial_create_id = inline_result.data._initial_command_id
			pending.started = true
			pending.complete(inline_result)
	return pending

func _start_profile_prefetch(pending: ProfilePrefetch) -> void:
	if pending == null or pending.started or pending.retired:
		return
	if pending != _initial_profile_prefetch or not _profile_prefetch_current(pending):
		return
	pending.started = true
	_pending_requests.append(pending)
	var options := pending.options.duplicate(true)
	options["cancelled"] = pending.is_cancelled
	# A speculative failure must not start a second authentication recovery.
	# The normal demand read keeps its existing recovery and timeout policy.
	options["retry_realtime_auth"] = false
	_run_provider_request(pending.source, "_prefetch_profile", [options], pending)

func _finish_profile_prefetch(pending: ProfilePrefetch, accept: bool) -> void:
	if pending == null or pending.retired:
		return
	var result := pending.result
	var current: bool = pending == _initial_profile_prefetch and _profile_prefetch_current(pending)
	pending.retired = true
	pending.cancelled = true
	_pending_requests.erase(pending)
	if result != null and result.ok and accept and current and current_room.is_empty():
		pending.accepted = true
		return
	if not pending.initial_create_id.is_empty():
		pending.source._protocol.realtime._retire_initial_lobby_create(pending.initial_create_id)
	if pending == _initial_profile_prefetch:
		_initial_profile_prefetch = null
	if result == null:
		pending.complete(SdkResultScript.failure("CONNECTION_CANCELLED", "Speculative profile read was retired", 409))

func _take_profile_prefetch(requested: Dictionary) -> SdkDataResult:
	var pending := _initial_profile_prefetch
	if pending == null or not pending.accepted:
		return null
	_initial_profile_prefetch = null
	if not _profile_prefetch_current(pending):
		return null
	if str(requested.get("game_id", "")) != str(pending.options.game_id) or str(requested.get("release_id", "")) != str(pending.options.release_id):
		return null
	# The existing published_profile decoder still validates target, Match kind
	# and player range. This is a one-shot operation result, not a policy cache.
	return pending.result

func _profile_prefetch_current(pending: ProfilePrefetch) -> bool:
	return pending.generation == _generation and pending.source == provider and pending.service_release == release_id and pending.source_client == provider._profile_client

# The provider refuses requests while a handshake create already owns entry.
func _new_solo_match_id() -> String:
	if not control_ready or not current_room.is_empty() or not provider is MultiplayerOnlineProvider:
		return ""
	return provider._new_solo_match_id()

func _play_solo_match(options: Dictionary, command_id: String, owns_entry: Callable) -> SdkDataResult:
	if not control_ready or not current_room.is_empty() or not provider is MultiplayerOnlineProvider:
		return _control_paused()
	var owner := _generation
	var source: MultiplayerOnlineProvider = provider
	var can_send := func() -> bool:
		return owner == _generation and source == provider and control_ready and not _leaving_room and owns_entry.call()
	var result: SdkDataResult = await source._play_solo_match(options, command_id, can_send)
	if not result.ok:
		return result
	var room: Dictionary = result.data.room
	if owner != _generation or source != provider or _leaving_room or not owns_entry.call():
		# Recovery owns the acknowledged receipt after the entry retires.
		return SdkResultScript.failure("CONNECTION_CANCELLED", "Match play owner changed", 409)
	# Retain a known receipt even if the control socket closes immediately
	# afterwards. Recovery needs the committed room ID for its snapshot.
	_confirm_match_play_room(str(room.room_id))
	current_room = _select_newer_room(current_room, room)
	_accept_room_updates = true
	_set_state(_state_for_room(current_room))
	room_changed.emit(current_room)
	domain_event.emit("room_created", {"room_id": room.room_id})
	return result

func _confirm_match_play_room(room_id: String) -> void:
	_solo_match_room_id = room_id
	_solo_cancel_departure = null

func _solo_cleanup_deadline(options: Dictionary) -> int:
	if _solo_cancel_departure == null or not provider is MultiplayerOnlineProvider:
		return 0
	var realtime = provider._protocol.realtime
	if _solo_cancel_departure.game_id != options.get("game_id") or _solo_cancel_departure.release_id != options.get("release_id") \
			or _solo_cancel_departure.user_id != realtime._user_id or _solo_cancel_departure.client_id != realtime._client_id:
		return 0
	return int(_solo_cancel_departure.deadline_msec)

func _unadmitted_solo_match_room() -> Dictionary:
	if _solo_match_room_id.is_empty() or current_room.get("room_id") != _solo_match_room_id \
			or str(current_room.get("game_session_id", "")).is_empty() \
			or str(current_room.get("phase", "")).to_upper() not in ["STARTING", "CONNECTABLE", "ABORTED"]:
		return {}
	return current_room.duplicate(true)

func _leave_solo_match(room: Dictionary, command_id: String, current: Callable) -> SdkDataResult:
	if not provider is MultiplayerOnlineProvider:
		return SdkResultScript.failure("CONNECTION_CANCELLED", "Match cleanup provider changed", 409)
	var owner := _generation
	var source: MultiplayerOnlineProvider = provider
	_leaving_room = true
	_accept_room_updates = false
	var cancelled := func() -> bool: return owner != _generation or source != provider or not current.call()
	room_exit_started.emit()
	if cancelled.call():
		return SdkResultScript.failure("CONNECTION_CANCELLED", "Match cleanup was cancelled", 409)
	var realtime = source._protocol.realtime
	var user_id := str(realtime._user_id)
	var client_id := str(realtime._client_id)
	var result: SdkDataResult = await source._protocol._settle_cancelled_match_play(room, command_id, {
		"game_id": room.game_id, "release_id": room.release_id, "cancelled": cancelled,
		"deadline_msec": Time.get_ticks_msec() + int(source.request_timeout_seconds * 1000.0),
	}, true)
	if not cancelled.call() and result.ok and result.data is Dictionary \
			and result.data.get("left_lobby_id") == room.room_id and result.data.get("game_session_id") == room.game_session_id \
			and not user_id.is_empty() and not client_id.is_empty() and user_id == realtime._user_id and client_id == realtime._client_id:
		var departure := SoloCancelDeparture.new()
		departure.game_id = room.game_id
		departure.release_id = room.release_id
		departure.user_id = user_id
		departure.client_id = client_id
		departure.deadline_msec = Time.get_ticks_msec() + SOLO_CLEANUP_WINDOW_MSEC
		_solo_cancel_departure = departure
	return result

func join_room(room_id: String, options: Dictionary = {}) -> SdkDataResult:
	if not control_ready:
		return _control_paused()
	var same_room := not current_room.is_empty() and str(current_room.get("room_id", "")) == room_id
	var operation_id := _generation
	if not same_room:
		if not current_room.is_empty():
			room_exit_started.emit()
		cancel_pending()
		operation_id = _generation
		_accept_room_updates = false
		_leaving_room = false
	elif _leaving_room:
		room_exit_started.emit()
		cancel_pending()
		operation_id = _generation
		_accept_room_updates = false
		_leaving_room = false
	var result: SdkDataResult = await _invoke_provider("join_room", [room_id, options])
	if not result.ok:
		_restore_room_updates_after_failed_replacement(operation_id)
		return result
	if same_room and (_leaving_room or str(current_room.get("room_id", "")) != room_id):
		return SdkResultScript.failure("CONNECTION_CANCELLED", "Join room was cancelled", 409)
	if not same_room and operation_id != _generation:
		return SdkResultScript.failure("CONNECTION_CANCELLED", "Join room was cancelled", 409)
	var room := _extract_data_object(result, "room")
	current_room = _select_newer_room(current_room, room) if same_room else room
	_accept_room_updates = not current_room.is_empty()
	_set_state(_state_for_room(current_room))
	room_changed.emit(current_room)
	domain_event.emit("room_joined", {"room_id": current_room.get("room_id", "")})
	return _with_data(result, {"room": current_room})

## Explicit host/test cleanup for a started Match with no admitted players.
## Leave alone does not cancel a running allocation. MPS validates ownership and
## refuses an admitted Match. Call before leave_room clears the room identity.
func cancel_match() -> SdkDataResult:
	var session_id := str(current_room.get("game_session_id", ""))
	if session_id.is_empty():
		return SdkResultScript.failure("MATCH_SESSION_REQUIRED", "Current room has no started Match")
	return await _invoke_provider("cancel_match", [session_id])

func leave_room() -> SdkDataResult:
	if not control_ready:
		return _control_paused()
	var had_activity := not current_room.is_empty() or not _pending_requests.is_empty() or _start_pending != null
	if had_activity:
		room_exit_started.emit()
	_leaving_room = true
	_accept_room_updates = false
	var room_id := str(current_room.get("room_id", ""))
	var expected_revision := int(current_room.get("revision", 0))
	cancel_pending()
	var operation_id := _generation
	if current_room.is_empty():
		_leaving_room = false
		return SdkResultScript.success({"status": "skipped", "reason": "no_room"})
	var result: SdkDataResult = await _invoke_provider("leave_room", [room_id, expected_revision])
	if operation_id != _generation:
		return result
	if result.ok:
		current_room = {}
		_set_state(LobbyContractScript.STATE_IDLE)
		room_changed.emit(current_room)
		domain_event.emit("room_left", {"room_id": room_id})
	else:
		_accept_room_updates = not current_room.is_empty()
	_leaving_room = false
	return result

func set_ready(ready: bool) -> SdkDataResult:
	if not control_ready:
		return _control_paused()
	if current_room.is_empty():
		return SdkResultScript.failure("ROOM_NOT_READY", "Create or join a room first")
	var room_id := str(current_room.get("room_id", ""))
	var expected_revision := int(current_room.get("revision", 0))
	var result: SdkDataResult = await _invoke_provider("set_ready", [room_id, ready, expected_revision])
	if result.ok:
		var room := _extract_named_data_object(result, "room")
		if not room.is_empty():
			current_room = _select_newer_room(current_room, room)
			_accept_room_updates = true
			_set_state(_state_for_room(current_room))
			room_changed.emit(current_room)
	return result

func start_game(options: Dictionary = {}) -> SdkDataResult:
	if not control_ready:
		return _control_paused()
	if current_room.is_empty():
		return SdkResultScript.failure("ROOM_NOT_READY", "Create or join a room first")
	var existing_session := str(current_room.get("game_session_id", ""))
	if existing_session != "":
		if _room_has_active_session(current_room):
			return SdkResultScript.success(_start_game_data(existing_session, current_room))
		current_room.erase("game_session_id")
		current_room.erase("session_id")
		current_room.erase("start_intent_id")
	if _start_pending != null:
		var pending_operation := _start_pending
		await pending_operation.finished
		return pending_operation.result
	var pending := PendingOperation.new()
	pending.generation = _generation
	_start_pending = pending
	_run_start_game(options, pending)
	if (pending.result == null):
		await pending.finished
	return pending.result

func _run_start_game(options: Dictionary, pending: PendingOperation) -> void:
	var room_id := str(current_room.get("room_id", ""))
	var expected_revision := int(current_room.get("revision", 0))
	var request_options := options.duplicate(true)
	request_options["room_id"] = room_id
	request_options["expected_revision"] = expected_revision
	_set_state(LobbyContractScript.STATE_STARTING)
	var result: SdkDataResult = await _invoke_provider("start_game", [room_id, request_options])
	if _start_pending == pending:
		_start_pending = null
	if pending.generation != _generation or pending.cancelled:
		return
	if not result.ok:
		_set_state(_state_for_room(current_room))
		pending.complete(result)
		return
	var data := _result_data(result)
	var room := current_room.duplicate(true)
	var response_room: Variant = data.get("room", {})
	if response_room is Dictionary and not response_room.is_empty():
		room = _select_newer_room(room, response_room)
	var game_session_id := str(data.get("game_session_id", data.get("session_id", room.get("game_session_id", ""))))
	if game_session_id != "":
		room["game_session_id"] = game_session_id
	current_room = room
	_set_state(_state_for_room(current_room))
	room_changed.emit(current_room)
	domain_event.emit("room_started", {"room_id": room_id, "game_session_id": game_session_id})
	pending.complete(_with_data(result, _start_game_data(game_session_id, current_room)))

func _invoke_provider(method_name: String, args: Array = []) -> SdkDataResult:
	if provider == null:
		return SdkResultScript.failure("ONLINE_PROVIDER_NOT_CONFIGURED", "Lobby online service is not configured")
	if not (provider is Object) or not provider.has_method(method_name):
		return SdkResultScript.failure("ONLINE_PROVIDER_UNSUPPORTED", "Lobby online service does not support %s" % method_name)
	var pending := PendingOperation.new()
	pending.generation = _generation
	_pending_requests.append(pending)
	_run_provider_request(provider, method_name, args, pending)
	if (pending.result == null):
		await pending.finished
	return pending.result

func _run_provider_request(source: Variant, method_name: String, args: Array, pending: PendingOperation) -> void:
	var value: Variant = await source.callv(method_name, args)
	_pending_requests.erase(pending)
	if pending.generation != _generation or source != provider or pending.cancelled:
		pending.complete(SdkResultScript.failure("CONNECTION_CANCELLED", "Lobby request was cancelled", 409))
	else:
		pending.complete(SdkResultScript.normalize(value))

func _connect_provider_signal(signal_name: String, method_name: String) -> void:
	if provider == null or not (provider is Object) or not provider.has_signal(signal_name):
		return
	var callback := Callable(self, method_name)
	if not provider.is_connected(signal_name, callback):
		provider.connect(signal_name, callback)

func _disconnect_provider_signals() -> void:
	if provider == null or not (provider is Object):
		return
	for signal_name in ["room_changed", "room_restored", "presence_changed"]:
		var callback := Callable(self, "_on_provider_%s" % signal_name)
		if provider.has_signal(signal_name) and provider.is_connected(signal_name, callback):
			provider.disconnect(signal_name, callback)

func _on_provider_room_changed(room: Dictionary) -> void:
	if _leaving_room or not _accept_room_updates:
		return
	var room_id := str(room.get("room_id", ""))
	if room_id == "":
		return
	if not current_room.is_empty() and room_id != str(current_room.get("room_id", "")):
		return
	var current_revision := int(current_room.get("revision", 0))
	var next_revision := int(room.get("revision", 0))
	if current_revision > 0 and next_revision > 0 and next_revision < current_revision:
		return
	current_room = _select_newer_room(current_room, room)
	_set_state(_state_for_room(current_room))
	room_changed.emit(current_room)

func _on_provider_room_restored(room: Dictionary) -> void:
	if control_ready or _leaving_room:
		return
	current_room = _select_newer_room(current_room, room)
	_accept_room_updates = not current_room.is_empty()
	_set_state(_state_for_room(current_room))
	room_changed.emit(current_room)

func _on_provider_presence_changed(event: Dictionary) -> void:
	presence_changed.emit(event)

func _set_state(next_state: String) -> void:
	if state == next_state:
		return
	state = next_state
	state_changed.emit(state)

func _state_for_room(room: Dictionary) -> String:
	if room.is_empty():
		return LobbyContractScript.STATE_IDLE
	var phase := str(room.get("phase", room.get("status", ""))).to_lower()
	if phase == LobbyContractScript.ROOM_STATUS_STARTING:
		return LobbyContractScript.STATE_STARTING
	if phase == LobbyContractScript.ROOM_STATUS_CONNECTABLE:
		return LobbyContractScript.STATE_CONNECTABLE
	if phase == LobbyContractScript.ROOM_STATUS_ACTIVE:
		return LobbyContractScript.STATE_ACTIVE
	return LobbyContractScript.STATE_ROOM

func _room_has_active_session(room: Dictionary) -> bool:
	var phase := str(room.get("phase", room.get("status", ""))).to_lower()
	if phase in ["aborted", "cancelled", "closed", "ended", "failed"]:
		return false
	if str(room.get("game_session_id", room.get("session_id", ""))) != "":
		return true
	return phase in [
		LobbyContractScript.ROOM_STATUS_STARTING,
		LobbyContractScript.ROOM_STATUS_CONNECTABLE,
		LobbyContractScript.ROOM_STATUS_ACTIVE,
	]

func _merge_room(base: Dictionary, patch: Dictionary) -> Dictionary:
	var merged := base.duplicate(true)
	merged.merge(patch.duplicate(true), true)
	return merged

func _select_newer_room(base: Dictionary, patch: Dictionary) -> Dictionary:
	if base.is_empty():
		return patch.duplicate(true)
	if patch.is_empty():
		return base.duplicate(true)
	var base_room_id := str(base.get("room_id", ""))
	var patch_room_id := str(patch.get("room_id", ""))
	if base_room_id != "" and patch_room_id != "" and base_room_id != patch_room_id:
		return patch.duplicate(true)
	if base_room_id == patch_room_id:
		var base_revision := int(base.get("revision", 0))
		var patch_revision := int(patch.get("revision", 0))
		if base_revision > 0 and patch_revision > 0 and patch_revision < base_revision:
			return base.duplicate(true)
	return _merge_room(base, patch)

func _start_game_data(game_session_id: String, room: Dictionary) -> Dictionary:
	return {
		"room_id": str(room.get("room_id", "")),
		"game_session_id": game_session_id,
		"session_id": game_session_id,
		"room": room.duplicate(true),
	}

func _restore_room_updates_after_failed_replacement(operation_id: int) -> void:
	if operation_id != _generation or _leaving_room:
		return
	_accept_room_updates = not current_room.is_empty()

func _result_data(result: SdkDataResult) -> Dictionary:
	var data: Variant = result.data
	if data is Dictionary:
		return data.duplicate(true)
	return {}

func _extract_data_object(result: SdkDataResult, key: String) -> Dictionary:
	var data := _result_data(result)
	var nested: Variant = data.get(key, data.get("%s_snapshot" % key, data))
	if nested is Dictionary:
		return nested.duplicate(true)
	return {}

func _extract_named_data_object(result: SdkDataResult, key: String) -> Dictionary:
	var data := _result_data(result)
	var nested: Variant = data.get(key, data.get("%s_snapshot" % key, {}))
	if nested is Dictionary:
		return nested.duplicate(true)
	return {}

func _with_data(result: SdkDataResult, data: Dictionary) -> SdkDataResult:
	var updated := result.copy()
	updated.data = data
	return updated
