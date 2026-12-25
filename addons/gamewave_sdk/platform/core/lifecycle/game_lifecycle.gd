class_name PlatformGameAdapter
extends RefCounted

const ConnectionCodec := preload("res://addons/gamewave_sdk/platform/protocol/codec/connection_codec.gd")

const LobbyContract := preload("res://addons/gamewave_sdk/platform/contracts/lobby/lobby_contract.gd")

const SdkResultScript := preload("res://addons/gamewave_sdk/platform/contracts/common/sdk_data_result.gd")
const ConnectPlanScript := preload("res://addons/gamewave_sdk/platform/contracts/connection/connect_plan.gd")
const EntryProbe := preload("res://addons/gamewave_sdk/platform/diagnostics/entry_phase_probe.gd")

signal bootstrap_finished(result: SdkDataResult)
signal state_changed(state: String)
signal connection_ready(result: SdkDataResult)
signal connection_failed(result: SdkDataResult)
## Mutable-room formation precedes allocation and its frozen admission roster.
signal waiting_for_players(count: int, capacity: int, seconds_remaining: int)
## An acknowledged solo cancellation still holds the prior Match's server scope.
signal waiting_for_match_cleanup
## Allocation identity only; the receiving Match owns grant and peer preparation.
signal match_assigned(game_session_id: String)

const MATCH_WAIT_SECONDS := 60
const MATCH_ASSIGNMENT_WAIT_SECONDS := 180

const STEP_BOOTSTRAP := "bootstrap"
const STEP_INPUT := "input"
const STEP_COMPLETE := "complete"
const STEP_DRAIN := "drain"

var _platform: Node
var _config: Dictionary = {}

var game_id: String = ""
var mode: String = "single"
var region: String = "local"
var player_id: String = "player-1"
var multiplayer: bool = false
var entry_mode: String = "single"
var room_id: String = ""
var room_name: String = ""
var lobby_options: Dictionary = {}
var prefetch_paths: Array = []

var release_id: String = ""
var party_id: String = ""
var match_id: String = ""
var session_id: String = ""
var ticket: Dictionary = {}
var _last_result: SdkDataResult
var last_result: SdkDataResult:
	get: return _last_result.copy() if _last_result != null else null
	set(value): _last_result = value.copy() if value != null else null
var state := "idle"
var _assigned_session := ""
var _match_play_id := ""
var _bootstrap_in_flight := false
var _bootstrap_result: SdkDataResult
var _draining := false
var _lobby_signal_source: Variant

class ConnectionOperation extends "res://addons/gamewave_sdk/platform/contracts/common/pending_request.gd":
	var generation := 0
	var cancelled := false
	var session_id := ""
	var attempt_id := ""
	var rtc_cleanup: Callable
	func is_cancelled() -> bool:
		return cancelled

## Internal issuer observation; a signaling failure cannot replay an issued grant.
class ReadyWorldAttempt extends RefCounted:
	var not_ready_before_issuance := false
	func observe(result: SdkDataResult) -> void:
		not_ready_before_issuance = not result.ok and result.status_code == 409 and result.error != null and result.error.code == "RUNTIME_NOT_READY"

class WorldRefresh extends RefCounted:
	var result: SdkWorldResult

var _connection_result: SdkDataResult
var connection_result: SdkDataResult:
	get: return _connection_result.copy() if _connection_result != null else null
	set(value): _connection_result = value.copy() if value != null else null
var _connection_session := ""
var _connection_generation := 0
var _connection_pending: ConnectionOperation
var _prepared_rtc_cleanup: Callable
var _refresh_pending: ConnectionOperation
var _grant_keys: Dictionary = {}
var _configured := false
var _configuration_generation := 0

## Connection generations fence tickets and transports; LifecycleManager owns identity/initialization cancellation.
var lifecycle_generation: int:
	get:
		return _connection_generation

func _init(platform: Node) -> void:
	_platform = platform
	_bind_lobby()

func configure(options: Dictionary) -> void:
	_assigned_session = ""
	_match_play_id = ""
	_configuration_generation += 1
	cancel_connection()
	if str(options.get("player_id", "")) != player_id or str(options.get("entry_mode", "")) == "session":
		# A new continuous-session flow needs a fresh grant/ticket operation.
		# Retries within that configured flow still reuse prepare_connection's key.
		_grant_keys.clear()
	var launch_context: Dictionary = _platform.launch_context
	_config = options.duplicate(true)
	game_id = _configured_string("game_id", launch_context, "")
	mode = _configured_string("mode", launch_context, "single")
	region = _configured_string("region", launch_context, "local")
	player_id = str(_config.get("player_id", "player-1"))
	multiplayer = bool(_config.get("multiplayer", mode != "single"))
	entry_mode = _configured_entry_mode()
	room_id = str(_config.get("room_id", ""))
	room_name = str(_config.get("room_name", ""))
	lobby_options = _config.get("lobby_options", {}).duplicate(true)
	prefetch_paths = _config.get("prefetch_paths", [])

	release_id = ""
	party_id = ""
	match_id = ""
	session_id = ""
	ticket = {}
	last_result = null
	_bootstrap_in_flight = false
	_bootstrap_result = null
	_draining = false
	_set_state("idle")
	_bind_lobby()
	_configured = true

func _configured_entry_mode() -> String:
	var configured_mode := str(_config.get("entry_mode", ""))
	if configured_mode == "auto":
		return "room_join" if str(_config.get("room_id", "")) != "" else "lobby"
	if configured_mode != "":
		return configured_mode
	if not multiplayer:
		return "single"
	return "room"

func _configured_string(key: String, launch_context: Dictionary, fallback: String) -> String:
	var configured_value: String = str(_config.get(key, ""))
	if configured_value != "":
		return configured_value
	var context_value: String = str(launch_context.get(key, ""))
	if context_value != "":
		return context_value
	return fallback

func step(step_name: String, payload: Dictionary = {}) -> SdkDataResult:
	if step_name == STEP_BOOTSTRAP:
		if _bootstrap_result != null and _bootstrap_result.ok:
			last_result = _bootstrap_result
		elif _bootstrap_in_flight:
			last_result = await bootstrap_finished
		else:
			_bootstrap_in_flight = true
			var configuration_generation := _configuration_generation
			var result: SdkDataResult = await _bootstrap()
			if configuration_generation != _configuration_generation:
				return SdkResultScript.failure("CONNECTION_CANCELLED", "Bootstrap was superseded", 409)
			_bootstrap_result = result
			_bootstrap_in_flight = false
			last_result = _bootstrap_result
			bootstrap_finished.emit(_bootstrap_result.copy())
	elif step_name == STEP_INPUT:
		last_result = await _submit_input(payload)
	elif step_name == STEP_COMPLETE:
		last_result = await _complete(payload)
	elif step_name == STEP_DRAIN:
		last_result = await shutdown(str(payload.get("reason", "game_exit")))
	else:
		last_result = _error_result("UNKNOWN_STEP", "Unsupported game lifecycle step: %s" % step_name)
	return last_result.copy()

func shutdown(reason: String = "game_exit") -> SdkDataResult:
	if _draining:
		return _success_result({"status": "already_draining", "session_id": session_id})
	var previous_session := session_id
	_draining = true
	cancel_connection()
	_platform.lobby.cancel_pending()
	_set_state("closing")
	if _platform.net_session != null:
		await _platform.net_session.disconnect_session(reason)
	await _platform.lobby.leave_room()
	await _platform.party.leave_party()
	if previous_session == "":
		return _success_result({"status": "skipped", "reason": "no_session"})
	return _success_result({"status": "closed_local", "session_id": previous_session, "reason": reason})

func _bootstrap() -> SdkDataResult:
	if game_id == "":
		return _error_result("INVALID_ARGUMENT", "game_id cannot be empty")

	if entry_mode == "single":
		return _error_result("SINGLE_SESSION_UNSUPPORTED", "The current multiplayer-service does not provide client single-player Session creation")
	if entry_mode == "session":
		# A session entry owns target selection after platform initialization. Do
		# not consume launch targets or an unrelated room's startup lifecycle.
		_set_state("lobby_ready")
		return _success_result({"status": "initialized"})
	var configured_session := _configured_string("game_session_id", _platform.launch_context, "")
	if configured_session != "":
		if entry_mode == "room_auto": return _publish_match_assignment(configured_session)
		var connection: SdkDataResult = await prepare_connection(configured_session, _lobby_request_options())
		if connection.ok:
			await _consume_connection_result(connection)
		return connection
	if entry_mode == "lobby":
		if not _platform.lobby.current_room.is_empty():
			return await _bootstrap_from_room()
		_set_state("lobby_ready")
		return _success_result({"status": "lobby_ready"})

	if entry_mode == "room_auto":
		return await _bootstrap_auto_room()

	if entry_mode == "room_create":
		return await _bootstrap_from_room_action(true)

	if entry_mode == "room_join":
		return await _bootstrap_from_room_action(false)

	if entry_mode == "room":
		return await _bootstrap_from_room()

	return _error_result("MATCHMAKING_UNSUPPORTED", "The current multiplayer-service does not provide client quick match")

## Fixed view of the already-normalized LobbyService room, never a game payload.
class WaitingRoom:
	var id: String
	var host: String
	var capacity: int
	var count: int
	var all_ready := true
	var self_ready := false
	var allocated := false

	static func read(room: Dictionary, player: String) -> WaitingRoom:
		if not room.get("room_id") is String or not room.get("host_user_id") is String or not room.get("max_size") is int or not room.get("members") is Array: return null
		if room.room_id.is_empty() or room.host_user_id.is_empty() or room.max_size < 1: return null
		var value := WaitingRoom.new()
		value.id = room.room_id
		value.host = room.host_user_id
		value.capacity = room.max_size
		value.count = room.members.size()
		if value.count < 1 or value.count > value.capacity: return null
		var identities: Dictionary[String, bool] = {}
		for member: Variant in room.members:
			if not member is Dictionary or not member.get("user_id") is String or not member.get("ready") is bool or not member.get("online") is bool: return null
			if member.user_id.is_empty() or identities.has(member.user_id): return null
			identities[member.user_id] = true
			value.all_ready = value.all_ready and member.ready and member.online
			if member.user_id == player: value.self_ready = member.ready and member.online
		if not identities.has(player): return null
		value.allocated = str(room.get("game_session_id", "")) != "" or str(room.get("phase", "")).to_upper() in ["STARTING", "CONNECTABLE", "ACTIVE"]
		return value

func _auto_room_current(owner: int, selected_room: String = "") -> bool:
	var node_owner := int(_config.get("entry_owner", 0))
	if node_owner != 0:
		var entry := instance_from_id(node_owner) as Node
		if not is_instance_valid(entry) or not entry.is_inside_tree() or entry.is_queued_for_deletion(): return false
	return owner == _configuration_generation and not _draining and (selected_room.is_empty() or str(_platform.lobby.current_room.get("room_id", "")) == selected_room)

func _auto_room_now() -> int: return Time.get_ticks_msec()

func _auto_room_tick() -> void:
	await _platform.get_tree().create_timer(0.25, true, false, true).timeout

func _bootstrap_auto_room() -> SdkDataResult:
	var owner := _configuration_generation
	if not _auto_room_current(owner): return _error_result("CONNECTION_CANCELLED", "Automatic entry was cancelled")
	var options := _lobby_request_options()
	if _platform.lobby is LobbyService and int(options.get("max_players", 0)) == 1 \
			and _configured_string("room_id", _platform.launch_context, "").is_empty() \
			and str(options.get("party_id", "")).is_empty():
		var solo_options: Dictionary = _platform.lobby._release_options(options)
		if not str(solo_options.get("release_id", "")).is_empty():
			_match_play_id = _platform.lobby._new_solo_match_id()
			if not _match_play_id.is_empty():
				_set_state("waiting_runtime")
				_run_solo_match_play.call_deferred(owner, solo_options, _match_play_id)
				return _success_result({"status": "waiting_start"})
	var selected: LobbyService.ProfileResult = await _platform.lobby.published_profile(options)
	if not _auto_room_current(owner): return _error_result("CONNECTION_CANCELLED", "Automatic entry was cancelled")
	if not selected.ok: return SdkDataResult.new({}, selected.status_code, selected.error.copy())
	var minimum := selected.profile.minimum
	options["release_id"] = selected.profile.release_id
	var capacity := int(options.get("max_players", selected.profile.maximum))
	if capacity < minimum or capacity > selected.profile.maximum:
		return _error_result("MATCH_ENTRY_CONFIG_INVALID", "Room capacity is outside the published player range")
	options["max_players"] = capacity
	if _platform.lobby.current_room.is_empty():
		var selected_room_id := _configured_string("room_id", _platform.launch_context, "")
		var entered: SdkDataResult
		if selected_room_id.is_empty(): entered = await _platform.lobby.create_room("Auto game", options)
		else: entered = await _platform.lobby.join_room(selected_room_id, options)
		if not _auto_room_current(owner): return _error_result("CONNECTION_CANCELLED", "Automatic entry was cancelled")
		if not entered.ok: return entered
	var current_room: Dictionary = _platform.lobby.current_room.duplicate(true)
	if current_room.get("game_id") != selected.profile.game_id:
		return _error_result("MATCH_ROOM_INVALID", "Current room belongs to another game")
	# The joined room owns its frozen policy even after its release is no
	# longer distributed. No client/server release comparison or catalog read.
	var room_minimum: Variant = current_room.get("min_players")
	if room_minimum is int and room_minimum > 0 and room_minimum <= int(current_room.get("max_size", 0)):
		minimum = room_minimum
	var selected_room := str(current_room.get("room_id", ""))
	if selected_room.is_empty(): return _error_result("MATCH_ROOM_INVALID", "Automatic entry requires a room identity")
	room_id = selected_room
	_set_state("waiting_start")
	_run_auto_room.call_deferred(owner, selected_room, minimum, _auto_room_now() + MATCH_WAIT_SECONDS * 1000)
	return _success_result({"status": "waiting_start", "room_id": selected_room})

func _run_solo_match_play(owner: int, options: Dictionary, command_id: String) -> void:
	if not _auto_room_current(owner) or command_id != _match_play_id:
		return
	var cleanup_deadline: int = _platform.lobby._solo_cleanup_deadline(options)
	if cleanup_deadline <= _auto_room_now(): cleanup_deadline = 0
	var retry_delay_msec := 1000
	var waiting_for_cleanup := false
	waiting_for_players.emit(1, 1, 0)
	while _auto_room_current(owner) and _owns_solo_match_play(command_id):
		var attempt_id := command_id
		var owns_entry := func() -> bool: return _auto_room_current(owner) and _owns_solo_match_play(attempt_id)
		var result: SdkDataResult = await _platform.lobby._play_solo_match(options, attempt_id, owns_entry)
		if not owns_entry.call():
			return
		if result.ok:
			if waiting_for_cleanup:
				waiting_for_players.emit(1, 1, 0)
			_resume_solo_match_play(attempt_id)
			return
		if result.error.details.get("outcome") == "UNKNOWN":
			return
		if cleanup_deadline <= 0 or result.status_code != 409 or result.error.code != "MATCH_PLAY_ROOM_EXISTS" \
				or result.error.details.get("outcome") != "REJECTED":
			_fail_solo_match_play(owner, result)
			return
		if not waiting_for_cleanup:
			waiting_for_cleanup = true
			waiting_for_match_cleanup.emit()
		var retry_at := _auto_room_now() + retry_delay_msec
		retry_delay_msec = mini(retry_delay_msec * 2, 4000)
		while owns_entry.call() and _auto_room_now() < cleanup_deadline \
				and (_auto_room_now() < retry_at or not _platform.lobby.control_ready):
			await _auto_room_tick()
		if not owns_entry.call():
			return
		if _auto_room_now() >= cleanup_deadline:
			_fail_solo_match_play(owner, SdkResultScript.failure("MATCH_CLEANUP_TIMEOUT", "The previous Match is still being cleaned up", 504))
			return
		if _platform.lobby._solo_cleanup_deadline(options) != cleanup_deadline:
			_fail_solo_match_play(owner, SdkResultScript.failure("CONNECTION_CANCELLED", "The previous Match owner changed", 409))
			return
		# Only a command with a definitive rejection can be followed by a new ID.
		command_id = _platform.lobby._new_solo_match_id()
		if command_id.is_empty():
			_fail_solo_match_play(owner, _platform.lobby._control_paused())
			return
		_match_play_id = command_id

func _fail_solo_match_play(owner: int, result: SdkDataResult) -> void:
	_on_lobby_connection_failed(result)
	if _auto_room_current(owner):
		suspend_connections()

func _owns_solo_match_play(command_id: String) -> bool:
	return entry_mode == "room_auto" and not command_id.is_empty() and command_id == _match_play_id and _auto_room_current(_configuration_generation)

func _resume_solo_match_play(command_id: String) -> void:
	var owner := _configuration_generation
	if command_id.is_empty() or command_id != _match_play_id or not room_id.is_empty() or not _auto_room_current(owner):
		return
	room_id = str(_platform.lobby.current_room.get("room_id", ""))
	if room_id.is_empty():
		return
	_wait_solo_match_assignment.call_deferred(owner, room_id, _auto_room_now() + MATCH_ASSIGNMENT_WAIT_SECONDS * 1000)

func _wait_solo_match_assignment(owner: int, selected_room: String, deadline: int) -> void:
	var result := await _wait_auto_assignment(owner, selected_room, deadline)
	if _auto_room_current(owner, selected_room) and not result.ok:
		_on_lobby_connection_failed(result)
		if _auto_room_current(owner, selected_room): suspend_connections()

func _room_has_assignment(room: Dictionary) -> bool:
	return not str(room.get("game_session_id", "")).is_empty() \
		and (_match_play_id.is_empty() or (_platform.lobby.control_ready and str(room.get("phase", "")).to_upper() in ["CONNECTABLE", "ACTIVE"]))

func cancel_automatic_entry(entry_owner: int) -> void:
	if entry_mode == "room_auto" and int(_config.get("entry_owner", 0)) == entry_owner:
		suspend_connections()

func _run_auto_room(owner: int, selected_room: String, minimum: int, deadline: int) -> void:
	var result := await _wait_auto_room(owner, selected_room, minimum, deadline)
	if _auto_room_current(owner, selected_room) and not result.ok:
		_on_lobby_connection_failed(result)
		# Failure retires this formation owner; late room replication cannot reopen it.
		if _auto_room_current(owner, selected_room): suspend_connections()

func _wait_auto_room(owner: int, selected_room: String, minimum: int, deadline: int) -> SdkDataResult:
	while _auto_room_current(owner, selected_room):
		var view := WaitingRoom.read(_platform.lobby.current_room, player_id)
		if view == null: return _error_result("MATCH_ROOM_INVALID", "Automatic entry requires a valid current room membership")
		if view.allocated: return await _wait_auto_assignment(owner, selected_room, _auto_room_now() + MATCH_ASSIGNMENT_WAIT_SECONDS * 1000)
		var remaining := maxi(0, ceili(float(deadline - _auto_room_now()) / 1000.0))
		waiting_for_players.emit(view.count, view.capacity, remaining)
		# Signal observers can synchronously leave or replace this entry.
		if not _auto_room_current(owner, selected_room): break
		view = WaitingRoom.read(_platform.lobby.current_room, player_id)
		if view == null: return _error_result("MATCH_ROOM_INVALID", "Room membership changed during notification")
		if view.allocated: return await _wait_auto_assignment(owner, selected_room, _auto_room_now() + MATCH_ASSIGNMENT_WAIT_SECONDS * 1000)
		if remaining == 0 and not view.self_ready: return _error_result("MATCH_WAIT_TIMEOUT", "Readiness was not confirmed within sixty seconds")
		if _platform.lobby.control_ready and not view.self_ready:
			var ready: SdkDataResult = await _platform.lobby.set_ready(true)
			if not _auto_room_current(owner, selected_room): break
			if not ready.ok and ready.error.code not in ["CONFLICT", "LOBBY_CONTROL_RECOVERING"]: return ready
			# Always reread after await; a replacement roster can differ from view.
			if ready.ok:
				await _auto_room_tick()
				continue
		elif _platform.lobby.control_ready and view.host == player_id and view.all_ready and view.count >= minimum and (view.count == view.capacity or remaining == 0):
			var assignment_deadline := _auto_room_now() + MATCH_ASSIGNMENT_WAIT_SECONDS * 1000
			var started: SdkDataResult = await _platform.lobby.start_game()
			if not _auto_room_current(owner, selected_room): break
			if started.ok: return await _wait_auto_assignment(owner, selected_room, assignment_deadline)
			return started
		if _auto_room_now() >= deadline:
			if _platform.lobby.control_ready and view.all_ready and view.count >= minimum and view.host != player_id:
				return await _wait_auto_assignment(owner, selected_room, _auto_room_now() + MATCH_ASSIGNMENT_WAIT_SECONDS * 1000)
			return _error_result("MATCH_WAIT_TIMEOUT", "The room could not start within sixty seconds; minimum players, readiness or host control is unavailable")
		await _auto_room_tick()
	return _error_result("CONNECTION_CANCELLED", "Automatic entry was cancelled")

## Formation is over; all participants wait for the same authoritative assignment.
## Only the host dispatches Start. Receipt delay never makes a guest dispatch it.
func _wait_auto_assignment(owner: int, selected_room: String, deadline: int) -> SdkDataResult:
	while _auto_room_current(owner, selected_room):
		if _assigned_session != "": return _success_result({"status": "assigned", "game_session_id": _assigned_session})
		var room: Dictionary = _platform.lobby.current_room
		if _room_has_assignment(room): return await _bootstrap_from_room()
		if not _match_play_id.is_empty() and str(room.get("phase", "")).to_upper() in ["ABORTED", "CANCELLED", "CLOSED", "FAILED"]:
			return _error_result("MATCH_ALLOCATION_FAILED", "The Match closed before it became connectable")
		if _auto_room_now() >= deadline: return _error_result("MATCH_ALLOCATION_TIMEOUT", "Timed out waiting for the room assignment")
		var view := WaitingRoom.read(room, player_id)
		if view == null: return _error_result("MATCH_ROOM_INVALID", "Assignment wait lost valid membership")
		waiting_for_players.emit(view.count, view.capacity, 0)
		if not _auto_room_current(owner, selected_room): break
		await _auto_room_tick()
	return _error_result("CONNECTION_CANCELLED", "Automatic assignment wait was cancelled")

func _bootstrap_from_room_action(create_room: bool) -> SdkDataResult:
	var current_room_id := str(_platform.lobby.current_room.get("room_id", ""))
	if current_room_id != "" and (create_room or current_room_id == room_id):
		room_id = current_room_id
		return await _bootstrap_from_room()
	var room_result: SdkDataResult
	var room_options := _lobby_request_options()
	if create_room:
		var configured_name := room_name if room_name != "" else "Game Room"
		room_result = await _platform.lobby.create_room(configured_name, room_options)
	else:
		if room_id == "":
			return _error_result("ROOM_NOT_READY", "Room join mode requires room_id")
		room_result = await _platform.lobby.join_room(room_id, room_options)
	if not room_result.ok:
		return room_result

	var room_data: Dictionary = room_result.data
	var room: Dictionary = room_data.get("room", {})
	room_id = str(room.get("room_id", room_id))
	return await _bootstrap_from_room()

func _bootstrap_from_room() -> SdkDataResult:
	if room_id == "":
		room_id = str(_platform.lobby.current_room.get("room_id", ""))
	if room_id == "":
		return _error_result("ROOM_NOT_READY", "Room mode requires room_id")
	if _platform.lobby.current_room.is_empty():
		return _error_result("ROOM_NOT_READY", "Room mode requires joining a lobby room first")

	var started_session := str(_platform.lobby.current_room.get("game_session_id", ""))
	if started_session != "":
		if entry_mode == "room_auto": return _publish_match_assignment(started_session)
		var connection: SdkDataResult = await prepare_connection(started_session, _lobby_request_options())
		if connection.ok:
			await _consume_connection_result(connection)
		return connection
	_set_state("waiting_start")
	return _success_result({"status": "waiting_start", "room_id": room_id})

func _publish_match_assignment(assigned: String) -> SdkDataResult:
	if not _auto_room_current(_configuration_generation): return _error_result("CONNECTION_CANCELLED", "Automatic entry was cancelled")
	if assigned.is_empty() or assigned.begins_with("world:"): return _error_result("MATCH_ASSIGNMENT_REQUIRED", "Automatic entry requires a Match assignment")
	if _assigned_session != assigned:
		_assigned_session = assigned
		match_assigned.emit(assigned)
	return _success_result({"status": "assigned", "game_session_id": assigned})

func _bind_lobby() -> void:
	if _lobby_signal_source == _platform.lobby:
		return
	for signal_name in ["room_changed", "room_exit_started", "state_changed"]:
		var callback := Callable(self, "_on_lobby_%s" % signal_name)
		if _lobby_signal_source != null and _lobby_signal_source.is_connected(signal_name, callback):
			_lobby_signal_source.disconnect(signal_name, callback)
		_platform.lobby.connect(signal_name, callback)
	_lobby_signal_source = _platform.lobby

func _consume_connection_result(result: SdkDataResult) -> SdkDataResult:
	return await _consume_connection_result_for_generation(result, _connection_generation)

func _consume_connection_result_for_generation(result: SdkDataResult, generation: int, force: bool = false) -> SdkDataResult:
	if not result.ok:
		return result
	if generation != _connection_generation or _draining:
		return SdkResultScript.failure("CONNECTION_CANCELLED", "Connection preparation was cancelled", 409)
	var data: Dictionary = result.data
	var next_session := str(data.get("session_id", ""))
	var attempt_id := str(data.get("connection_attempt_id", ""))
	if next_session == "" or attempt_id == "":
		return SdkResultScript.failure("CONNECTION_CONTEXT_INVALID", "Connection result is missing session or connection attempt identity", 409)
	# Assigned World sessions can prepare a grant without a World snapshot.
	# Compare immutable grant release_id with the loaded client configuration;
	# optional server_version diagnostics never authorize compatibility.
	var client_release := _configured_string("release_id", _platform.launch_context, "")
	if next_session.begins_with("world:") and not client_release.is_empty():
		var server_release: Variant = data.get("release_id")
		if not server_release is String or server_release.is_empty():
			return SdkResultScript.failure("WORLD_CLIENT_RELEASE_UNKNOWN", "Refresh the game before joining this World.", 409, {"action":"refresh"})
		var proof := WorldClientCompatibility.from_wire(data.get("world_client_compatibility"))
		var compatible: bool = proof != null and data.get("client_release_id") == client_release and proof.matches(_configured_string("game_id", _platform.launch_context, ""), client_release, server_release, next_session.trim_prefix("world:"), int(data.get("runtime_epoch", 0)))
		if server_release != client_release and not compatible:
			return SdkResultScript.failure("WORLD_CLIENT_RELEASE_MISMATCH", "The client and World versions differ. Refresh after the World has been updated.", 409, {"action":"refresh_after_world_update", "client_release_id":client_release, "runtime_release_id":server_release})
	result = _decorate_connection_result(result, generation)
	data = result.data
	if _ticket_generation(data, -1) < 0:
		return SdkResultScript.failure("CONNECTION_CONTEXT_INVALID", "Connection result is missing ticket generation", 409)
	if not force and next_session == session_id and state == "connection_ready":
		return result
	session_id = next_session
	release_id = str(data.get("release_id", ""))
	ticket = data.get("ticket", {}).duplicate(true)
	var connection: SdkDataResult = await _connect_net_session(result)
	if generation != _connection_generation or _draining:
		return SdkResultScript.failure("CONNECTION_CANCELLED", "Connection preparation was cancelled", 409)
	last_result = connection
	if not connection.ok:
		# Failed grant validation clears local material so old tickets cannot be reused.
		session_id = ""
		ticket = {}
		connection_result = null
		return connection
	session_id = next_session
	ticket = data.get("ticket", {}).duplicate(true)
	# Store this result before synchronous observers read the connection.
	connection_result = connection.copy()
	_set_state("connection_ready")
	if generation == _connection_generation and not _draining:
		connection_ready.emit(connection.copy())
	return connection

func _on_lobby_connection_failed(result: SdkDataResult) -> void:
	if _draining:
		return
	if entry_mode == "room_auto" and result.error != null and is_instance_valid(_platform) and _platform.has_method("_observe_match_failure"):
		_platform.call("_observe_match_failure", null, result.error.code)
	last_result = result
	_set_state("failed")
	connection_failed.emit(result.copy())

func _on_lobby_room_exit_started() -> void:
	if entry_mode == "session":
		return
	cancel_connection()

func _on_lobby_room_changed(room: Dictionary) -> void:
	if not _platform.lobby.control_ready:
		return
	_platform.chat.set_room(str(room.get("room_id", "")))
	if _draining or entry_mode == "session":
		return
	if entry_mode == "room_auto":
		if str(room.get("room_id", "")) == room_id and not room_id.is_empty() and _room_has_assignment(room):
			_publish_match_assignment(str(room.game_session_id))
		return
	var next_room := str(room.get("room_id", ""))
	if next_room != room_id or next_room == "":
		cancel_connection()
	room_id = next_room
	if room_id == "":
		_set_state("lobby_ready")
	elif str(room.get("game_session_id", "")) == "":
		_set_state("waiting_runtime" if str(room.get("phase", "")).to_upper() == "STARTING" else "waiting_start")
	var game_session_id := str(room.get("game_session_id", ""))
	if _configured and game_session_id != "" and game_session_id != _connection_session:
		prepare_connection(game_session_id)

func suspend_connections() -> void:
	_configuration_generation += 1
	_draining = true
	cancel_connection()

func _end_world_visit(world_shard_id: String, current: Callable = Callable()) -> void:
	var ended_session := "world:" + world_shard_id
	# Without a confirmed shard, leave ends all local World scopes. Match keys
	# remain retryable; failed leave and ordinary cancellation retain their keys.
	var unconfirmed := world_shard_id.is_empty()
	for grant_session: String in _grant_keys.keys():
		if grant_session == ended_session or (unconfirmed and grant_session.begins_with("world:")):
			_grant_keys.erase(grant_session)
	var transport_session: String = _platform.net_session.session_id if _platform.net_session != null else ""
	for active_session: String in [_connection_session, session_id, transport_session]:
		if active_session == ended_session or (unconfirmed and active_session.begins_with("world:")):
			_cancel_connection_guarded(current)
			break

## A pre-admission control loss retires the pending World reservation. Its
## generated operation key belongs to that reservation, not to the re-entry.
## Fence only the captured World scope before cancellation can invoke observers.
func _retire_world_entry_connection(expected_session_id: String) -> void:
	if not expected_session_id.begins_with("world:") or expected_session_id != _connection_session:
		return
	_grant_keys.erase(expected_session_id)
	cancel_connection()

func cancel_connection() -> void:
	_cancel_connection_guarded(Callable())

func _cancel_connection_guarded(current: Callable) -> void:
	_advance_connection_generation()
	var generation := _connection_generation
	var net: RefCounted = _platform.net_session
	var cleanup := _prepared_rtc_cleanup
	var pending := _connection_pending
	var refresh := _refresh_pending
	# Detach all old work before any completion callback can prepare a successor.
	_prepared_rtc_cleanup = Callable()
	_connection_pending = null
	_refresh_pending = null
	_connection_session = ""
	connection_result = null
	session_id = ""
	release_id = ""
	ticket = {}
	_bootstrap_result = null
	if pending != null: pending.cancelled = true
	if refresh != null: refresh.cancelled = true
	if cleanup.is_valid(): cleanup.call()
	if pending != null:
		pending.complete(SdkResultScript.failure("CONNECTION_CANCELLED", "Connection preparation was cancelled", 409))
	if refresh != null:
		refresh.complete(SdkResultScript.failure("CONNECTION_CANCELLED", "Connection refresh was cancelled", 409))
	if generation != _connection_generation or net != _platform.net_session or (current.is_valid() and not current.call()): return
	if net != null: net.disconnect_session("connection_cancelled")

func prepare_connection(game_session_id: String, options: Dictionary = {}) -> SdkDataResult:
	if _draining:
		return SdkResultScript.failure("CONNECTION_CANCELLED", "This game flow is closed", 409)
	if game_session_id == "":
		return SdkResultScript.failure("GAME_SESSION_NOT_READY", "Room has not produced a GameSession yet", 409)
	if _connection_session == game_session_id:
		if _refresh_pending != null and not _refresh_pending.cancelled:
			if _refresh_pending.session_id != game_session_id:
				return SdkResultScript.failure("CONNECTION_REFRESH_CONFLICT", "Another ticket refresh is active for a different connection attempt", 409)
			# Refresh retired old material; await the pending operation without reusing its ticket.
			var pending_operation := _refresh_pending
			await pending_operation.finished
			return pending_operation.result
		if connection_result != null and connection_result.ok:
			return connection_result.copy()
		if _connection_pending != null:
			var pending_operation := _connection_pending
			await pending_operation.finished
			return pending_operation.result
	elif _connection_session != "":
		cancel_connection()
	else:
		_advance_connection_generation()
	_connection_session = game_session_id
	var pending := ConnectionOperation.new()
	pending.generation = _connection_generation
	_connection_pending = pending
	var request := _lobby_request_options()
	request.merge(options, true)
	request["game_session_id"] = game_session_id
	var grant_scope := game_session_id
	if not str(options.get("transfer_id", "")).is_empty(): grant_scope += "\n" + str(options.transfer_id) + "\n" + str(options.get("transfer_role", "target"))
	if not _grant_keys.has(grant_scope):
		var key := str(request.get("idempotency_key", ""))
		_grant_keys[grant_scope] = key if key != "" else "godot-grant-%d-%d-%d" % [get_instance_id(), _connection_generation, Time.get_ticks_usec()]
	request["idempotency_key"] = _grant_keys[grant_scope]
	request["cancelled"] = pending.is_cancelled
	if bool(request.get("_use_lobby_grant_attach", false)) and bool(request.get("require_signaling_capability", false)) \
			and request.get("supported_transports", []) == ["webrtc"] and not game_session_id.begins_with("world:") \
			and not request.has("expected_runtime_epoch") and not request.has("transfer_id"):
		var provider: Variant = _platform.lobby.provider
		if provider != null and provider.has_method("supports_grant_attach") and provider.supports_grant_attach():
			request["_grant_attach"] = provider.prepare_grant_attach
			pending.rtc_cleanup = provider.cancel_prepared_rtc.bind(game_session_id, str(request.idempotency_key))
			_prepared_rtc_cleanup = pending.rtc_cleanup
	_set_state("waiting_runtime")
	_run_connection(request, pending)
	if (pending.result == null):
		await pending.finished
	return pending.result

func _run_connection(request: Dictionary, pending: ConnectionOperation) -> void:
	var result: SdkDataResult = await _prepare_world_grant(request, pending)
	if pending.generation != _connection_generation or _draining:
		if pending.rtc_cleanup.is_valid(): pending.rtc_cleanup.call()
		return
	if result.ok:
		var data: Dictionary = result.data.duplicate(true)
		var ticket_value: Variant = data.get("ticket", data.get("join_ticket", {}))
		var ticket_data: Dictionary = {}
		if ticket_value is Dictionary and ticket_value.has("ok"):
			ticket_data = ticket_value.get("data", {}) if ticket_value.get("data", {}) is Dictionary else {}
		elif ticket_value is Dictionary:
			ticket_data = ticket_value
		if str(ticket_data.get("token", "")) == "":
			result = SdkResultScript.failure("JOIN_TICKET_UNAVAILABLE", "Server did not return a usable JoinTicket", 409)
		else:
			if not data.has("ticket"):
				data["ticket"] = SdkResultScript.success(ticket_data.duplicate(true)).to_wire()
			data["game_session_id"] = request["game_session_id"]
			data["session_id"] = request["game_session_id"]
			data["lifecycle_generation"] = pending.generation
			data["connection_attempt_id"] = str(data.get("connection_attempt_id", ""))
			data["ticket_generation"] = _ticket_generation(data, -1)
			var game_context := LobbyContract.game_context(_platform.lobby.current_room, _platform.party.current_party, request)
			# Lobby presentation must not erase authoritative World settings carried
			# by the grant. Only this validated protocol field crosses that boundary.
			var granted_context: Variant = data.get("game_context", {})
			if granted_context is Dictionary and granted_context.has("room_data"):
				game_context["room_data"] = granted_context.room_data.duplicate(true)
			data["game_context"] = game_context
			result = _with_data(result, data)
			result = await _consume_connection_result(result)
			if pending.generation != _connection_generation or _draining:
				if pending.rtc_cleanup.is_valid(): pending.rtc_cleanup.call()
				return
	_connection_pending = null
	connection_result = result.copy() if result.ok else null
	if not result.ok:
		if pending.rtc_cleanup.is_valid(): pending.rtc_cleanup.call()
		# A later snapshot or retry can resume this session; preserve the grant idempotency key.
		_connection_session = ""
		# The continuous World entry owns this explicit pre-grant save wait.
		# Broadcasting a terminal lifecycle failure here would retire that owner
		# before its awaited result can run the bounded reconnect backoff.
		var closing_wait := entry_mode == "session" and str(request.get("game_session_id", "")).begins_with("world:") \
				and str(request.get("transfer_id", "")).is_empty() and result.status_code == 409 \
				and result.error != null and result.error.code == "WORLD_VISIT_CLOSING"
		if not closing_wait: _on_lobby_connection_failed(result)
	pending.complete(result)

func _prepare_world_grant(request: Dictionary, pending: ConnectionOperation) -> SdkDataResult:
	var control_grant: Variant = request.get("_world_control_grant")
	if control_grant is SdkDataResult:
		return await _platform.connection._complete_grant_signaling(
			str(request.game_session_id), control_grant.copy(), bool(request.get("require_signaling_capability", false)))
	# Readiness can race a drain before ticket issuance. The lifecycle owns
	# World refresh and one frozen key/deadline; a peer service does not.
	var selected_epoch := request.has("expected_runtime_epoch")
	if not str(request.game_session_id).begins_with("world:") or (not request.has("grant_timeout_seconds") and not selected_epoch) or request.has("transfer_id"):
		return await _platform.connection.prepare_game_connection(request)
	var world: WorldSnapshot = _platform.world.current_snapshot
	if world == null or request.game_session_id != "world:" + world.world_shard_id:
		return await _platform.connection.prepare_game_connection(request)
	var provider: Variant = null
	if bool(request.get("_use_lobby_grant_attach", false)) and bool(request.get("require_signaling_capability", false)) and request.get("supported_transports", []) == ["webrtc"]:
		provider = _platform.lobby.provider
	var combined_world: bool = provider != null \
		and provider.has_method("_supports_world_grant_attach") and provider._supports_world_grant_attach()
	# Selected Worlds may skip observation only through an issuer that fences
	# the expected epoch. Legacy/native/transfer callers retain their old path.
	if selected_epoch and (not combined_world or not world.runtime_ready or world.runtime_epoch != request.expected_runtime_epoch):
		return await _platform.connection.prepare_game_connection(request)
	var world_owner: int = _platform.world.context_generation()
	var auth_owner: int = _platform.auth.generation
	var timeout := float(request.get("grant_timeout_seconds", _platform.connection.grant_timeout_seconds))
	if not is_finite(timeout) or timeout <= 0:
		return await _platform.connection.prepare_game_connection(request)
	var deadline := Time.get_ticks_msec() + int(timeout * 1000.0)
	var options := request.duplicate(true)
	options["_connection_deadline_msec"] = deadline
	# A confirmed Ready snapshot is only a hint to skip a redundant observation.
	# The ordinary issuer still checks live membership, readiness and generation.
	var ready_hint := world.game_id == game_id and world.release_id == _configured_string("release_id", _platform.launch_context, "") \
		and world.runtime_ready and not world.runtime_id.is_empty() and world.runtime_epoch > 0
	while true:
		if not _world_grant_current(pending, world, world_owner, auth_owner):
			return SdkResultScript.failure("CONNECTION_CANCELLED", "World connection owner changed", 409)
		var budget := float(deadline - Time.get_ticks_msec()) / 1000.0
		if budget <= 0:
			return SdkResultScript.failure("CONNECTION_TIMEOUT", "World connection deadline expired", 409)
		options["timeout_seconds"] = budget
		options["grant_timeout_seconds"] = budget
		var used_hint := ready_hint
		ready_hint = false
		var result: SdkDataResult
		var attempt := ReadyWorldAttempt.new()
		if used_hint:
			var client: Variant = _platform.get("client")
			var telemetry: Object = client.entry_telemetry.get_ref() if client is PlatformClient and client.entry_telemetry != null else null
			var diagnostic := EntryProbe.new("world_ready_grant", {"game_id": world.game_id, "release_id": world.release_id,
				"game_session_id": request.game_session_id, "runtime_id": world.runtime_id, "runtime_epoch": world.runtime_epoch}, telemetry)
			if combined_world:
				options["_grant_attach"] = provider.prepare_grant_attach
				options["expected_game_id"] = world.game_id
				options["expected_client_release_id"] = world.release_id
				pending.rtc_cleanup = provider.cancel_prepared_rtc.bind(str(request.game_session_id), str(options.get("idempotency_key", "")))
				_prepared_rtc_cleanup = pending.rtc_cleanup
			options["_observe_grant_issuance"] = attempt.observe
			# An unsupported epoch command must restore the complete status/grant
			# path, not fall through to an unfenced speculative HTTP issuance.
			if selected_epoch:
				result = await _platform.connection.prepare_game_connection(options)
			else:
				result = await _platform.connection.create_connection_grant(str(request.game_session_id), options)
			options.erase("_observe_grant_issuance")
			options.erase("_grant_attach")
			diagnostic.finish("ok" if result.ok else "fallback" if attempt.not_ready_before_issuance else "failed", EntryProbe.result_metrics(result))
		else:
			result = await _platform.connection.prepare_game_connection(options)
		if not _world_grant_current(pending, world, world_owner, auth_owner):
			return SdkResultScript.failure("CONNECTION_CANCELLED", "World connection owner changed", 409)
		if Time.get_ticks_msec() >= deadline:
			return SdkResultScript.failure("CONNECTION_TIMEOUT", "World connection deadline expired", 409)
		if result.ok or result.status_code != 409 or result.error == null or result.error.code != "RUNTIME_NOT_READY":
			return result
		# Only explicit pre-issuance refusal permits the original status/grant
		# path. Unknown outcomes must never replay a possibly issued ticket.
		if used_hint:
			if not attempt.not_ready_before_issuance: return result
			continue
		var remaining := float(deadline - Time.get_ticks_msec()) / 1000.0
		if remaining <= 0: return result
		var retry_at := mini(deadline, Time.get_ticks_msec() + 400)
		# A timer created during a long initial frame can fire immediately.
		# Recheck real time as well as ignoring the game's time scale.
		while Time.get_ticks_msec() < retry_at and _world_grant_current(pending, world, world_owner, auth_owner):
			await _platform.get_tree().create_timer(maxf(float(retry_at - Time.get_ticks_msec()) / 1000.0, 0.001), true, false, true).timeout
		if not _world_grant_current(pending, world, world_owner, auth_owner):
			return SdkResultScript.failure("CONNECTION_CANCELLED", "World connection owner changed", 409)
		if Time.get_ticks_msec() >= deadline: return result
		var refresh := WorldRefresh.new()
		_refresh_world_grant(refresh)
		while refresh.result == null and Time.get_ticks_msec() < deadline and _world_grant_current(pending, world, world_owner, auth_owner):
			await _platform.get_tree().process_frame
		if not _world_grant_current(pending, world, world_owner, auth_owner):
			return SdkResultScript.failure("CONNECTION_CANCELLED", "World connection owner changed", 409)
		if Time.get_ticks_msec() >= deadline:
			# Retire this observation before a late response can publish its view.
			_platform.world.cancel_pending()
			return SdkResultScript.failure("CONNECTION_TIMEOUT", "World connection deadline expired", 409)
		var refreshed := refresh.result
		if not refreshed.ok: return SdkResultScript.new({}, refreshed.status_code, refreshed.error)
		remaining = float(deadline - Time.get_ticks_msec()) / 1000.0
		if remaining <= 0: return result
		options["grant_timeout_seconds"] = remaining
	return SdkResultScript.failure("RUNTIME_NOT_READY", "World connection deadline expired", 409)

func _refresh_world_grant(operation: WorldRefresh) -> void:
	operation.result = await _platform.world.refresh_snapshot()

func _world_grant_current(pending: ConnectionOperation, world: WorldSnapshot, world_owner: int, auth_owner: int) -> bool:
	if pending.cancelled or pending.generation != _connection_generation or _draining or _platform.auth.generation != auth_owner or _platform.world.context_generation() != world_owner:
		return false
	var current: WorldSnapshot = _platform.world.current_snapshot
	return current != null and current.game_id == world.game_id and current.release_id == world.release_id and current.world_shard_id == world.world_shard_id

## Advanced ticket refresh reuses the attempt and shares one concurrent operation.
func refresh_join_ticket(game_session_id: String = "", idempotency_key: String = "") -> SdkDataResult:
	if _draining:
		return SdkResultScript.failure("CONNECTION_CANCELLED", "This game flow is closed", 409)
	var session := game_session_id if game_session_id != "" else _connection_session
	if session == "":
		return SdkResultScript.failure("GAME_SESSION_NOT_READY", "No active game session is available for ticket refresh", 409)
	var current_data: Dictionary = connection_result.data if connection_result != null else {}
	if _connection_session != session or str(current_data.get("session_id", current_data.get("game_session_id", ""))) != session:
		return SdkResultScript.failure("CONNECTION_CONTEXT_INVALID", "Ticket refresh must use the active game session", 409)
	var attempt := str(current_data.get("connection_attempt_id", ""))
	if attempt == "":
		return SdkResultScript.failure("CONNECTION_CONTEXT_INVALID", "No connection attempt is available for ticket refresh", 409)
	if _refresh_pending != null and not _refresh_pending.cancelled:
		if _refresh_pending.session_id != session or _refresh_pending.attempt_id != attempt:
			return SdkResultScript.failure("CONNECTION_REFRESH_CONFLICT", "Another ticket refresh is active for a different connection attempt", 409)
		var pending_operation := _refresh_pending
		await pending_operation.finished
		return pending_operation.result
	_advance_connection_generation()
	var generation := _connection_generation
	var pending := ConnectionOperation.new()
	pending.generation = generation
	pending.session_id = session
	pending.attempt_id = attempt
	_refresh_pending = pending
	var key := idempotency_key
	if key == "":
		key = "godot-refresh-%d-%d-%d" % [get_instance_id(), generation, Time.get_ticks_usec()]
	if _platform.net_session != null:
		_platform.net_session.close_transport("ticket_refresh")
	_run_refresh(session, attempt, key, current_data, pending)
	if (pending.result == null):
		await pending.finished
	return pending.result

func _run_refresh(game_session_id: String, attempt_id: String, idempotency_key: String, previous_data: Dictionary, pending: ConnectionOperation) -> void:
	var result: SdkDataResult = await _platform.connection.refresh_join_ticket(game_session_id, attempt_id, idempotency_key)
	if pending.generation != _connection_generation or pending.cancelled or _draining:
		return
	if result.ok:
		var refreshed_data: Dictionary = result.data.duplicate(true)
		var merged_data: Dictionary = previous_data.duplicate(true)
		for key in ["game_session_id", "session_id", "client_endpoint", "endpoint", "runtime_id", "runtime_epoch", "game_context"]:
			if refreshed_data.has(key):
				merged_data[key] = refreshed_data[key]
		if refreshed_data.has("ticket"):
			merged_data["ticket"] = refreshed_data["ticket"]
		elif refreshed_data.has("join_ticket"):
			merged_data["ticket"] = SdkResultScript.success(refreshed_data["join_ticket"]).to_wire()
		merged_data["connection_attempt_id"] = attempt_id
		merged_data["session_id"] = game_session_id
		merged_data["game_session_id"] = game_session_id
		merged_data["lifecycle_generation"] = pending.generation
		var refreshed_ticket_generation := _ticket_generation(refreshed_data, -1)
		var previous_ticket_generation := _ticket_generation(previous_data, -1)
		if refreshed_ticket_generation < 0:
			result = SdkResultScript.failure("CONNECTION_CONTEXT_INVALID", "Refreshed ticket is missing ticket generation", 409)
		elif previous_ticket_generation >= 0 and refreshed_ticket_generation <= previous_ticket_generation:
			result = SdkResultScript.failure("CONNECTION_CONTEXT_INVALID", "Refreshed ticket generation is stale", 409)
		merged_data["ticket_generation"] = refreshed_ticket_generation
		if result.ok:
			result = await _consume_connection_result_for_generation(_with_data(result, merged_data), pending.generation, true)
	if _refresh_pending == pending:
		_refresh_pending = null
	if pending.generation != _connection_generation or pending.cancelled or _draining:
		return
	if result.ok:
		connection_result = result.copy()
	else:
		# A failed refresh keeps old material unavailable until a complete grant request.
		connection_result = null
		session_id = ""
		ticket = {}
		_connection_session = ""
		if _platform.net_session != null:
			await _platform.net_session.disconnect_session("ticket_refresh_failed")
		if pending.generation != _connection_generation or pending.cancelled or _draining:
			return
		last_result = result
		_set_state("failed")
		connection_failed.emit(result.copy())
	pending.complete(result)

func _decorate_connection_result(result: SdkDataResult, generation: int) -> SdkDataResult:
	var updated := result.copy()
	var data: Dictionary = updated.data.duplicate(true)
	data["lifecycle_generation"] = generation
	data["connection_attempt_id"] = str(data.get("connection_attempt_id", ""))
	data["ticket_generation"] = _ticket_generation(data, -1)
	updated.data = data
	return updated

func _ticket_generation(data: Dictionary, fallback: int = -1) -> int:
	var value := ConnectionCodec.ticket_generation(data)
	return value if value >= 0 else fallback

func current_connection_key() -> String:
	var data: Dictionary = connection_result.data if connection_result != null else {}
	var session := str(data.get("session_id", ""))
	var generation := int(data.get("lifecycle_generation", -1))
	var attempt := str(data.get("connection_attempt_id", ""))
	var ticket_generation := int(data.get("ticket_generation", -1))
	if session == "" or generation != _connection_generation or attempt == "" or ticket_generation < 0:
		return ""
	return "%s:%d:%s:%d" % [session, generation, attempt, ticket_generation]

func renew_transport_generation() -> void:
	if _connection_result == null:
		return
	_advance_connection_generation()
	_connection_result.data["lifecycle_generation"] = _connection_generation
	if _platform.net_session != null and _platform.net_session.connection_context != null:
		_platform.net_session.connection_context.lifecycle_generation = _connection_generation

func _advance_connection_generation() -> void:
	_connection_generation += 1

func prepare_connect_plan(game_session_id: String, options: Dictionary = {}) -> SdkConnectPlanResult:
	var result: SdkDataResult = await prepare_connection(game_session_id, options)
	return ConnectPlanScript.from_connection_result(result, options)

func _on_lobby_state_changed(lobby_state: String) -> void:
	if not _draining and entry_mode != "session" and lobby_state == "starting":
		_set_state("waiting_runtime")

func _set_state(next_state: String) -> void:
	if state != next_state:
		state = next_state
		state_changed.emit(state)

func _submit_input(payload: Dictionary) -> SdkDataResult:
	if session_id == "":
		return _error_result("SESSION_NOT_READY", "Run bootstrap first")
	return SdkResultScript.failure("GAMEPLAY_INPUT_UNSUPPORTED", "The current multiplayer-service does not provide a client gameplay input protocol", 501, payload)

func _complete(payload: Dictionary) -> SdkDataResult:
	if session_id == "":
		return _error_result("SESSION_NOT_READY", "Run bootstrap first")
	return SdkResultScript.failure("CLIENT_SETTLEMENT_UNSUPPORTED", "Settlement results must be reported by the authoritative Runtime", 501, payload)

func _success_result(data: Dictionary) -> SdkDataResult:
	return SdkDataResult.success(data)

func _lobby_request_options() -> Dictionary:
	var options := lobby_options.duplicate(true)
	# Only the SDK-owned managed MultiplayerPeer path requires the extra
	# grant-bound signaling capability. Historical self-managed WebRTC callers
	# keep the one-request grant flow and their own signaling adapter contract.
	options["require_signaling_capability"] = \
		str(_config.get("connection_profile", "advanced_materials_only")) == "sdk_managed_multiplayer"
	if not options.has("supported_transports"):
		var configured_supported_transports: Variant = _config.get("supported_transports", [])
		if configured_supported_transports is Array and not configured_supported_transports.is_empty():
			options["supported_transports"] = configured_supported_transports.duplicate()
	if str(options.get("game_id", "")) == "":
		options["game_id"] = game_id
	if str(options.get("mode", "")) == "":
		options["mode"] = mode
	if str(options.get("region", "")) == "":
		options["region"] = region
	if str(options.get("player_id", "")) == "":
		options["player_id"] = player_id
	return options

func _error_result(code: String, message: String) -> SdkDataResult:
	return SdkDataResult.failure(code, message)

func _connect_net_session(result: SdkDataResult) -> SdkDataResult:
	if _platform.net_session == null:
		return result
	var result_data: Dictionary = result.data if result.data is Dictionary else {}
	var result_session := str(result_data.get("session_id", result_data.get("game_session_id", "")))
	var connection: SdkDataResult = await _platform.net_session.prepare_connection(result_session, player_id, result)
	if not connection.ok:
		return connection
	var data: Dictionary = result_data.duplicate(true)
	data["session_id"] = result_session
	if not data.has("ticket") and data.get("join_ticket", {}) is Dictionary:
		data["ticket"] = SdkResultScript.success(data["join_ticket"]).to_wire()
	data["connection"] = connection.data
	return _with_data(result, data)

func _with_data(result: SdkDataResult, data: Dictionary) -> SdkDataResult:
	var updated := result.copy()
	updated.data = data
	return updated

func close() -> void:
	_draining = true
	cancel_connection()
	if is_instance_valid(_lobby_signal_source):
		for signal_name in ["room_changed", "room_exit_started", "state_changed"]:
			var callback := Callable(self, "_on_lobby_%s" % signal_name)
			if _lobby_signal_source.is_connected(signal_name, callback):
				_lobby_signal_source.disconnect(signal_name, callback)
	_lobby_signal_source = null
