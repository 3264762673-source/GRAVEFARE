## Client-side, session-owned room commands and detached authoritative projections, available as [code]session.rooms[/code].
## Every command returns a [RoomResult]; inspect [member RoomResult.ok]. See the rooms README.
class_name RoomClient
extends Node

## Emitted when the room view changes. [param room] is a copy of the new view, or [code]null[/code] when this client has no room.
signal changed(room: RoomView)
## Emitted when the run view changes. [param run] is a copy, or [code]null[/code] when the run is cleared.
signal run_changed(run: RoomRunView)
## Emitted when the authoritative run is [code]RUNNING[/code], this client has arrived on the run map and the server permits input. May fire again after a reconnect; never award results from it.
##
## Requires the authoritative RUNNING baseline, local map and entity arrival, and server permission for this member.
signal run_ready(run: RoomRunView)
## Emitted after this client's authoritative return from a run. [param result] is the server's return result.
##
## Wait for it before showing the lobby again; a result in ENDING is not arrival back. The room returns to OPEN when its other members have returned or departed. For a dedicated run the result may have [code]run == null[/code]; [code]return_run_id[/code] identifies the prior run, and lobby groups are not migrated back.
signal return_completed(result: RoomResult)
## Emitted when room support is lost, after the client has deactivated. [param result] carries [code]ROOMS_UNSUPPORTED[/code], [code]ROOM_INSTANCE_LOST[/code] or [code]ROOMS_UNAVAILABLE[/code] (negotiation deadline of ten seconds).
signal failed(result: RoomResult)

class Pending extends RefCounted:
	var result: RoomResult
	var enqueue_epoch := -1

## Detached copy of the current room, or [code]null[/code].
var current: RoomView:
	get: return _room.copy() if _room != null else null
## Detached copy of the current run, or [code]null[/code].
var current_run: RoomRunView:
	get: return _run.copy() if _run != null else null
## Queue commands for this client.
var matchmaking: RoomMatchmaking
## This client's public member identifier ([member RoomMember.id]); empty until the first server state.
var member_id: String:
	get: return _member_id
var _member_id := ""
var _room: RoomView
var _run: RoomRunView
var _channel: RoomChannel
var _scenes: Dictionary[String, PackedScene] = {}
var _token := ""
var _instance := ""
var _revision := -1
var _local_map := ""
var _ready_run := ""
var _playable := false
var _playtime_team := 0
var _ticket_epoch := 0
var _loaded_run := ""
var _returned := ""
var _return_result: RoomResult
var _serial := 0
var _generation := 0
var _pending: Dictionary[String, Pending] = {}
var _closed := false
var _active := false
var _deadline := 0
var _subscribe_id := ""
var _subscribe_at := 0

## Binds the client to the shared [RoomChannel] and registers [param scenes] (content key to [PackedScene]) as the allowlist for run maps. Returns false if a key or scene is invalid or the channel is already owned by another client.
func setup(host: Node, scenes: Dictionary) -> bool:
	for key: Variant in scenes:
		if not key is String or key.is_empty() or key.length() > 64 or not scenes[key] is PackedScene: return false
		_scenes[key] = scenes[key]
	_channel = RoomChannel.ensure(host)
	if _channel == null or (is_instance_valid(_channel.client) and _channel.client != self): return false
	_channel.client = self
	matchmaking = RoomMatchmaking.new(self)
	return true

## Starts a new activation: resets previous state and subscribes to the server. Does nothing if closed, or if the parent [GameSession] is not the current ready session.
func activate() -> void:
	if _closed: return
	var expected := _generation + 1
	deactivate()
	if _closed or _generation != expected: return
	if get_parent() is GameSession and (GameSession.instance() != get_parent() or not get_parent().is_ready()): return
	# Managed arrival may commit after MoveSync already emitted its initial map.
	# Recover that current-owner baseline after resetting the old activation.
	var session := get_parent() as GameSession
	if session != null and is_instance_valid(session._sync) and session._sync.has_method("current_map"):
		_local_map = session._sync.call("current_map")
	_active = true
	_channel.client = self
	_token = RoomWire.id()
	_serial = 0
	_deadline = Time.get_ticks_msec() + 10000
	_subscribe_id = RoomWire.id()
	_subscribe_at = 0
	_subscribe.call_deferred(_token)

func _subscribe(token: String) -> void:
	var now := Time.get_ticks_msec()
	if not _active or token != _token or not _instance.is_empty() or now >= _deadline or now < _subscribe_at: return
	# Transport admission can precede the server's asynchronous room bootstrap.
	# Repeat only the idempotent subscription within its original total budget.
	_subscribe_at = now + 500
	_channel.send(token, _subscribe_id, "", 0, "subscribe", {})

## Retires the current activation. Pending commands complete with [code]ROOMS_SUSPENDED[/code]; room and run views are cleared.
func deactivate() -> void:
	_generation += 1
	if is_instance_valid(_channel) and _channel.client == self: _channel.client = null
	_active = false
	_token = ""
	_subscribe_id = ""
	_subscribe_at = 0
	_instance = ""
	_revision = -1
	_local_map = ""
	_ready_run = ""
	_playable = false
	_playtime_team = 0
	_loaded_run = ""
	_return_result = null
	_room = null
	_run = null
	for pending: Pending in _pending.values(): pending.result = RoomResult.failure("ROOMS_SUSPENDED", "Room command observation was retired")
	_pending.clear()
	if matchmaking != null: matchmaking._set_ticket("")

## Permanently closes the client; it cannot be activated again.
func close() -> void:
	_closed = true
	deactivate()
	if is_instance_valid(_channel) and _channel.client == self: _channel.client = null

## Lists public rooms in [member RoomResult.rooms] (at most 32 per call). [param query] is an optional filter Dictionary such as [code]{"offset": 0}[/code]; any other type fails with [code]ROOM_QUERY_INVALID[/code]. Awaitable.
##
## A private room can be joined by its ID when policy permits.
func list(query: Variant = null) -> RoomResult:
	if query != null and not query is Dictionary: return RoomResult.failure("ROOM_QUERY_INVALID", "Query must be an optional filter")
	return await _command("list", query if query != null else {})

## Creates a room from [param spec] and joins it. Awaitable. Fails with [code]ROOM_SPEC_INVALID[/code] if [param spec] is [code]null[/code]; server codes include [code]ROOM_OCCUPIED[/code] and [code]ROOM_CAPACITY[/code].
func create(spec: RoomSpec) -> RoomResult:
	if spec == null: return RoomResult.failure("ROOM_SPEC_INVALID", "A room specification is required")
	return await _command("create", spec.to_wire())

## Joins room [param room_id]. Awaitable. Server codes include [code]ROOM_GONE[/code], [code]ROOM_LOCKED[/code], [code]ROOM_FULL[/code] and [code]ROOM_OCCUPIED[/code].
func join(room_id: String) -> RoomResult:
	return await _command("join", {"room": room_id})

## Leaves the current room. Awaitable. Fails with [code]ROOM_RUN_ACTIVE[/code] while the room has a run.
func leave() -> RoomResult:
	return await _command("leave", {})

## Marks this member ready or not ready. Awaitable. Fails with [code]ROOM_LOCKED[/code] unless the room is open, or [code]ROOM_CHANGED[/code] if the local room view is stale.
func set_ready(value: bool) -> RoomResult:
	return await _command("ready", {"ready": value})

## Asks the server to start the room's run. Awaitable. Only the room host may start ([code]ROOM_HOST_REQUIRED[/code]). Success means accepted, not playing; wait for [signal run_ready].
##
## A lost command response reports [code]ROOM_OUTCOME_UNKNOWN[/code]: refresh the room state before issuing a new command; it does not mean the server cancelled the command.
func request_start() -> RoomResult:
	return await _command("start", {})

func _command(verb: String, data: Dictionary) -> RoomResult:
	if not _active or _closed: return RoomResult.failure("ROOMS_UNAVAILABLE", "Wait for the current session to be ready")
	if not RoomWire.safe(data): return RoomResult.failure("ROOM_DATA_INVALID", "Room data must be bounded plain values")
	var token := _token
	var deadline := Time.get_ticks_msec() + 10000
	while _instance.is_empty() and _active and token == _token and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	if not _active or token != _token: return RoomResult.failure("ROOMS_SUSPENDED", "The current activation retired")
	if _instance.is_empty(): return RoomResult.failure("ROOMS_UNAVAILABLE", "The room protocol did not become available")
	if _pending.size() >= 16: return RoomResult.failure("ROOM_BUSY", "Too many room commands are pending")
	var id := "%032x" % (_serial + 1)
	var pending := Pending.new()
	if verb == "enqueue" and matchmaking.ticket_id.is_empty():
		pending.enqueue_epoch = _ticket_epoch
		_notify_playtime()
	_pending[id] = pending
	_send(id, _room.revision if _room != null else -1, verb, data)
	while pending.result == null and _active and token == _token and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	if _pending.get(id) == pending: _pending.erase(id)
	return pending.result.copy() if pending.result != null else RoomResult.failure("ROOM_OUTCOME_UNKNOWN", "Refresh authoritative state before expressing a new intent")

# Only the first response to a live enqueue can establish a direct rejection.
# Once a ticket was observed, its explicit end owns the failure instead.
func _receive_result(result: RoomResult, ticket: String) -> String:
	if result == null: return ""
	var pending: Pending = _pending.get(result.command_id)
	if pending == null or pending.result != null: return ""
	pending.result = result
	if result.ok or pending.enqueue_epoch != _ticket_epoch or not ticket.is_empty() or not result.ticket_id.is_empty():
		return ""
	var code := result.error.code
	if code in ["ROOM_OUTCOME_UNKNOWN", "OUTCOME_UNKNOWN", "ROOM_COMMAND_EXPIRED", "ROOMS_SUSPENDED", "MATCH_QUEUE_TIMEOUT"]:
		return ""
	return code

func _notify_playtime(reason := "") -> void:
	var session := get_parent() as GameSession
	if session != null and session.rooms == self: session._room_playtime_changed(reason)

## Internal: called by [RoomChannel] with a server state payload for activation [param token].
func accept(token: String, value: Dictionary) -> void:
	if not _active or token != _token or value.get("schema") != 1: return
	if _instance.is_empty() and Time.get_ticks_msec() >= _deadline:
		_fatal("ROOMS_UNAVAILABLE", "Room capability negotiation exceeded its deadline")
		return
	if value.get("unsupported") == true:
		_fatal("ROOMS_UNSUPPORTED", "This Runtime does not enable Pod-local rooms")
		return
	if not RoomWire.identifier(value.get("instance")) or not value.get("revision") is int or value.revision < 0: return
	if not _instance.is_empty() and value.instance != _instance:
		_fatal("ROOM_INSTANCE_LOST", "The previous Pod-local room state no longer exists")
		return
	if value.revision < _revision: return
	var room := RoomView.from_wire(value.room) if value.get("room") != null else null
	var run := RoomRunView.from_wire(value.run) if value.get("run") != null else null
	if (value.get("room") != null and room == null) or (value.get("run") != null and run == null): return
	if run != null and (room == null or run.room_id != room.id): return
	var result := RoomResult.from_wire(value.result) if value.get("result") != null else null
	var returned := RoomResult.from_wire(value.returned) if value.get("returned") != null else null
	if (value.get("result") != null and result == null) or (value.get("returned") != null and returned == null): return
	if returned != null and ((returned.run == null and not RoomWire.identifier(returned.return_run_id)) or not RoomWire.identifier(returned.command_id) or (returned.ok and returned.return_map.is_empty())): return
	if not value.get("ticket") is String or not RoomWire.identifier(value.get("self")) or not value.get("playable") is bool: return
	if run == null and _run != null and returned != null and returned.ok and _local_map != returned.return_map:
		run = _run.copy() # Keep ENDING visible until local authoritative arrival.
	var was_playable := can_input() and not _waiting_for_play()
	var previous_run := _run.id if _run != null else ""
	var previous_team := _playtime_team
	var member_changed: bool = _member_id != value.self
	_playable = value.playable
	var room_changed := (_room.to_wire() if _room != null else {}) != (room.to_wire() if room != null else {})
	var run_different := (_run.to_wire() if _run != null else {}) != (run.to_wire() if run != null else {})
	_member_id = value.self
	_instance = value.instance
	_revision = value.revision
	_room = room
	_run = run
	var rejection := _receive_result(result, value.ticket)
	var revision := _revision
	# Commit all views before reentrant observers; every later emission is fenced.
	var previous_ticket := matchmaking.ticket_id
	var reason := ""
	if value.ticket.is_empty() and not previous_ticket.is_empty() and value.get("ended_ticket") is String \
			and value.ended_ticket == previous_ticket and value.get("queue_reason") is String \
			and value.get("queue_reason") in ["MATCH_QUEUE_TIMEOUT", "MATCH_QUEUE_CANCELLED", "MATCH_QUEUE_DISCONNECTED", "MATCH_QUEUE_CLOSED", "MATCH_QUEUE_FAILED"]:
		reason = value.queue_reason
	if run_different or member_changed:
		_playtime_team = 0
		if run != null:
			for member: RoomMember in run.members:
				if member.id == _member_id:
					_playtime_team = member.team
					break
	# Observe the committed state before changed handlers can reenter accept().
	matchmaking._ticket = value.ticket
	if previous_ticket != value.ticket and not value.ticket.is_empty(): _ticket_epoch += 1
	var failure := reason if not reason.is_empty() else rejection
	if not failure.is_empty() or previous_ticket != value.ticket or was_playable != (can_input() and not _waiting_for_play()) \
			or previous_run != (run.id if run != null else "") or previous_team != _playtime_team:
		_notify_playtime(failure)
	if token != _token or revision != _revision: return
	if previous_ticket != value.ticket: matchmaking.changed.emit(value.ticket)
	if token != _token or revision != _revision: return
	if not reason.is_empty(): matchmaking.ended.emit(previous_ticket, reason)
	if token != _token or revision != _revision: return
	if room_changed: changed.emit(current)
	if token != _token or revision != _revision: return
	if run_different: run_changed.emit(current_run)
	if token != _token or revision != _revision: return
	if returned != null and returned.command_id != _returned: _return_result = returned
	_maybe_returned()
	if token != _token or revision != _revision: return
	_maybe_loaded()
	_maybe_ready()

## Internal MoveSync hook. Returns true if [param transfer] targets a room run map (names starting with [code]room_[/code]) and was handled; fails the transfer with [code]room_content_missing[/code] if the scene key is not registered.
func handle_transfer(transfer: MapTransfer) -> bool:
	_local_map = ""
	_ready_run = ""
	_loaded_run = ""
	if not transfer.map_name.begins_with("room_"): return false
	if not _active or _run == null or transfer.map_name != _run.map_id or not _scenes.has(_run.scene_key):
		transfer.fail("room_content_missing")
		return true
	if transfer.scene_required: transfer.ready(_scenes[_run.scene_key].instantiate())
	return true

## Internal MoveSync hook: records that the local map is now [param map_name].
func transfer_completed(map_name: String) -> void:
	_local_map = map_name
	_maybe_returned()
	_maybe_loaded()
	_maybe_ready()

func _maybe_loaded() -> void:
	if not _active or _run == null or _local_map != _run.map_id or _loaded_run == _run.id or _run.phase > RoomRunView.Phase.RUNNING: return
	_loaded_run = _run.id
	_send("%032x" % (_serial + 1), -1, "loaded", {"run": _run.id})

func _maybe_ready() -> void:
	if not _active or not _playable or _run == null or _run.phase != RoomRunView.Phase.RUNNING or _local_map != _run.map_id or _ready_run == _run.id: return
	_ready_run = _run.id
	run_ready.emit(current_run)

# Lobby navigation and ready buttons can accept input during a queue.
# A failed attempt invalidates only the in-flight draw in ClientPlaytime.
func _waiting_for_play() -> bool:
	return (matchmaking != null and not matchmaking.ticket_id.is_empty()) or (_room != null and _run == null)

## Returns true when gameplay input is allowed: the client is active and server-permitted, no return is pending, and any current run is running on the local run map. The parameter is unused.
func can_input(_peer := 0) -> bool:
	return _active and not _instance.is_empty() and _playable and _return_result == null and (_run == null or (_run.phase == RoomRunView.Phase.RUNNING and _local_map == _run.map_id))

func _process(_delta: float) -> void:
	if _active and _instance.is_empty():
		if Time.get_ticks_msec() >= _deadline:
			_fatal("ROOMS_UNAVAILABLE", "Room capability negotiation exceeded its deadline")
		else:
			_subscribe(_token)

func _fatal(code: String, message: String) -> void:
	var result := RoomResult.failure(code, message)
	deactivate()
	failed.emit(result)

func _exit_tree() -> void:
	close()

func _send(id: String, revision: int, verb: String, data: Dictionary) -> void:
	_serial += 1
	var payload := data.duplicate(true)
	payload["_sequence"] = _serial
	_channel.send(_token, id, _instance, revision, verb, payload)

func _maybe_returned() -> void:
	if _return_result == null or (_return_result.ok and _local_map != _return_result.return_map): return
	var result := _return_result
	_return_result = null
	_returned = result.command_id
	var token := _token
	if _run != null and (_run.id == result.return_run_id or (result.run != null and _run.id == result.run.id)):
		_run = null
		run_changed.emit(null)
	if token == _token and _active: return_completed.emit(result.copy())
