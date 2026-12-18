## Platform room entry before gameplay admission. Uses existing Lobby/World APIs;
## does not change the process-local RoomService or session.rooms contracts.
## Open on a persistent host, subscribe to session_ready, then list/create/join.
## See the shipped game-rooms guide for current backend limitations.
class_name GameRoomService
extends Node

const _Gateway := preload("res://addons/gamewave_sdk/platform/core/lifecycle/game_room_gateway.gd")
const _OWNER_KEY := &"gamewave_game_room_owner"

## Public lifecycle milestones; room membership is distinct from gameplay READY.
enum Status {
	## No room membership or gameplay admission.
	BROWSING,
	## Creating or joining a selected room.
	ENTERING,
	## In a preparation room, waiting for authoritative start.
	IN_ROOM,
	## SDK-owned gameplay admission or scene loading is in progress.
	CONNECTING,
	## The current GameSession has authoritative READY evidence.
	PLAYING,
	## Recovering an existing gameplay session.
	RECOVERING,
	## Membership and owned gameplay resources are being retired.
	LEAVING,
	## A command or gameplay lifecycle failed; inspect error and current.
	FAILED,
}

## Current room, status or lifecycle failure changed. Read detached properties.
signal changed()
## The owned session reached READY. May fire again after successful recovery.
signal session_ready(session: GameSession)
## The owned handle exists before deferred startup. Bind loading/context observers
## here; this signal does not mean transport connection or gameplay readiness.
signal session_created(session: GameSession)

var _room: GameRoomInfo
var _session: GameSession
var _status: Status = Status.BROWSING
var _error: SdkError
var _gateway: RefCounted
var _platform: Node
var _options: Dictionary = {}
var _generation := 0
var _list_serial := 0
var _busy := false
var _closed := false
var _create_key := ""
var _create_spec: GameRoomSpec
var _uncertain_create := false

## Detached confirmed membership, or null. A persisted creation target on failure
## belongs to result.room and is not manufactured into current membership.
var current: GameRoomInfo:
	get: return _room.copy() if _room != null else null
## SDK-owned gameplay handle, null before entry and after retirement.
var session: GameSession:
	get: return _session
## Current UI milestone. CONNECTING never promises gameplay readiness.
var status: Status:
	get: return _status
## Detached command/lifecycle failure, null when no failure is active.
var error: SdkError:
	get: return _error.copy() if _error != null else null

## Creates a service without joining a room/server. The persistent host owns it.
## session_options are forwarded to GameSession, including optional player_scene.
## Missing player_scene is allowed for browsing/preparation, but blocks gameplay
## entry before a create/join with immediate continuous admission is sent.
static func open(host: Node, session_options: Dictionary = {}) -> GameRoomService:
	if not is_instance_valid(host) or host.is_queued_for_deletion(): return null
	var service := GameRoomService.new()
	service._options = session_options.duplicate(true)
	service.name = "GameRoomService"
	host.add_child(service)
	return service

func _ensure_gateway() -> GameRoomResult:
	if _closed or not is_inside_tree(): return _Gateway.cancelled()
	if _gateway == null:
		if GameSession.instance() != null: return _occupied()
		_platform = get_node_or_null(^"/root/Platform")
		if _platform == null: return GameRoomResult.failure("GAME_ROOM_PLATFORM_REQUIRED", "Platform identity/control must be available", 503)
		var prior: Variant = _platform.get_meta(_OWNER_KEY) if _platform.has_meta(_OWNER_KEY) else null
		var owner: Object = prior.get_ref() if prior is WeakRef else null
		if is_instance_valid(owner) and owner != self: return _busy_result()
		if not _platform.lobby.current_room.is_empty():
			return GameRoomResult.failure("GAME_ROOM_OCCUPIED", "An existing Lobby owner must leave before this service can claim entry")
		_platform.set_meta(_OWNER_KEY, weakref(self))
		_gateway = _make_gateway(_platform)
		_gateway.room_changed.connect(_on_room_changed)
	var result: GameRoomResult = await _gateway.prepare()
	return result

func _make_gateway(platform: Node) -> RefCounted:
	return _Gateway.new(platform)

## Reads a typed directory snapshot without gameplay admission. Empty query uses
## the current host/SDK region. Listing does not subscribe or reserve seats.
func list(query: GameRoomQuery = null) -> GameRoomResult:
	var supplied := query.copy() if query != null else GameRoomQuery.new()
	if supplied.limit < 1 or supplied.limit > 100 or supplied.cursor.length() > 512 or supplied.region_id.length() > 128:
		return _failure("GAME_ROOM_QUERY_INVALID", "Invalid directory bounds", 400)
	_list_serial += 1
	var serial := _list_serial
	var generation := _generation
	var prepared := await _ensure_gateway()
	if not _current(generation) or serial != _list_serial: return _Gateway.cancelled()
	if not prepared.ok: return _record_failure(prepared)
	var result: GameRoomResult = await _gateway.list_rooms(supplied)
	if not _current(generation) or serial != _list_serial: return _Gateway.cancelled()
	if not _gateway.current(): return _record_failure(_Gateway.cancelled())
	return result.copy()

## Read the top 1-100 entries of an explicitly public runtime board (name starts
## with public.). No room, Visit or gameplay connection is created. Keys are
## opaque aliases; this bounded top page does not expose a continuation cursor.
## Requires the public-ranking backend route; old services return an error.
## @deprecated: Declare [code]leaderboards.client_access[/code] in [code]manifest.json[/code] and use [code]GameLeaderboards.for_client().get_board(name).get_sorted()[/code] instead. Scheduled for removal from new SDK packages after 2026-12-22; backend public-ranking routes remain permanently supported for already published releases.
func get_leaderboard(board: String, ascending: bool=false, limit: int=50) -> SdkLeaderboardResult:
	if not board.begins_with("public.") or board=="public." or board.length()>64 or RegEx.create_from_string("^[A-Za-z0-9_.-]+$").search(board)==null or limit<1 or limit>100:
		return SdkLeaderboardResult.new(400,SdkError.new("INVALID_ARGUMENT","Invalid public board or limit"))
	var generation := _generation
	var prepared := await _ensure_gateway()
	if not _current(generation): return SdkLeaderboardResult.new(409,SdkError.new("CONNECTION_CANCELLED","Ranking owner changed"))
	if not prepared.ok: return SdkLeaderboardResult.new(prepared.status_code,prepared.error.copy())
	var result: SdkLeaderboardResult=await _gateway.public_leaderboard(board,ascending,limit)
	if not _current(generation): return SdkLeaderboardResult.new(409,SdkError.new("CONNECTION_CANCELLED","Ranking owner changed"))
	return result.copy() as SdkLeaderboardResult

## Creates AND joins the creator. Opt-in World player rooms persist public data.
## Private visibility and World name/capacity overrides remain unsupported.
## A World retry on this service reuses its creation key until confirmed leave.
func create(spec: GameRoomSpec) -> GameRoomResult:
	if _busy: return _busy_result()
	if _room != null or is_instance_valid(_session): return _occupied()
	if spec == null or spec.name.length() > 128 or spec.capacity < 0 or spec.capacity > 64:
		return _failure("GAME_ROOM_SPEC_INVALID", "Invalid room name or capacity", 400)
	var supplied := spec.copy()
	if not supplied.public: return _record_failure(_Gateway.unsupported("Private platform rooms are not available"))
	var valid: SdkDataResult = preload("res://addons/gamewave_sdk/platform/contracts/game_room/room_data.gd").validate(supplied.data)
	if not valid.ok: return _record_failure(GameRoomResult.from_result(valid))
	if _uncertain_create and _create_spec != null and (supplied.name != _create_spec.name or supplied.capacity != _create_spec.capacity or supplied.data != _create_spec.data or supplied.public != _create_spec.public):
		return _creation_unconfirmed()
	var generation := _begin(Status.ENTERING)
	if not _current(generation): return _Gateway.cancelled()
	var prepared := await _ensure_gateway()
	if not _current(generation): return _Gateway.cancelled()
	if not prepared.ok: return _finish(prepared)
	if _gateway.runtime_kind == "world" and not _has_player_scene(): return _finish(_player_scene_required())
	if _uncertain_create and _gateway.runtime_kind != "world": return _finish(_creation_unconfirmed())
	if _create_key.is_empty(): _create_key = "game-room-" + Crypto.new().generate_random_bytes(16).hex_encode()
	_create_spec = supplied
	var result: GameRoomResult = await _gateway.create_room(supplied, _create_key)
	if not _current(generation): return _Gateway.cancelled()
	if not _gateway.current(): return _finish(_Gateway.cancelled())
	if not result.ok:
		_uncertain_create = result.status_code == 0 or result.status_code >= 500 or result.error.code in ["CONNECTION_CANCELLED", "GAME_ROOM_CANCELLED"]
		return _finish(result)
	_uncertain_create = false
	if result.room.kind == GameRoomInfo.Kind.CONTINUOUS:
		return await _enter_world(result.room, generation)
	_room = result.room.copy()
	_set_status(Status.IN_ROOM)
	if not _current(generation): return _Gateway.cancelled()
	_schedule_match()
	return _finish(result)

## Joins the selected detached row, retaining its region and observed generation.
## Never falls back to a different room, World or region after rejection.
func join(selected_room: GameRoomInfo) -> GameRoomResult:
	if _busy: return _busy_result()
	if _uncertain_create: return _creation_unconfirmed()
	if _room != null or is_instance_valid(_session): return _occupied()
	if selected_room == null: return _failure("GAME_ROOM_TARGET_INVALID", "Select a directory room first", 400)
	var selected := selected_room.copy()
	var generation := _begin(Status.ENTERING)
	if not _current(generation): return _Gateway.cancelled()
	var prepared := await _ensure_gateway()
	if not _current(generation): return _Gateway.cancelled()
	if not prepared.ok: return _finish(prepared)
	if selected.game_id != _gateway.game_id or selected.release_id != _gateway.release_id or selected.region_id != _gateway.region_id \
		or selected.id.is_empty() or (selected.kind == GameRoomInfo.Kind.CONTINUOUS) != (_gateway.runtime_kind == "world"):
		return _finish(_failure("GAME_ROOM_TARGET_INVALID", "Selected room is outside this game/release/region", 400))
	if selected.kind == GameRoomInfo.Kind.CONTINUOUS:
		if not _has_player_scene(): return _finish(_player_scene_required())
		return await _enter_world(selected, generation)
	var result: GameRoomResult = await _gateway.join_room(selected)
	if not _current(generation): return _Gateway.cancelled()
	if not _gateway.current(): return _finish(_Gateway.cancelled())
	if result.ok:
		_room = result.room.copy()
		_set_status(Status.IN_ROOM)
		if not _current(generation): return _Gateway.cancelled()
		_schedule_match()
	return _finish(result)

func _enter_world(room: GameRoomInfo, generation: int) -> GameRoomResult:
	var target := room._target
	if target == null or target.world_shard_id != room.id or target.game_id != room.game_id or target.release_id != room.release_id or target.expected_runtime_epoch <= 0:
		return _finish(_failure("GAME_ROOM_TARGET_INVALID", "Selected room has no valid generation binding", 400))
	var options := _options.duplicate(true)
	options.merge({"world_shard_id": target.world_shard_id, "release_id": target.release_id, "expected_runtime_epoch": target.expected_runtime_epoch, "wake_if_dormant": target.wake_if_dormant, "map_routing": target.map_routing}, true)
	var intent: RefCounted = _gateway.entry_intent(room)
	if intent == null: return _finish(_Gateway.cancelled())
	options["_game_room_entry"] = intent
	if not _start_owned_session(options):
		var failed := _failure("GAME_ROOM_SESSION_CONFLICT", "A different session owns gameplay entry")
		failed.room = room.copy()
		return _finish(failed)
	_set_status(Status.CONNECTING)
	if not _current(generation): return _Gateway.cancelled()
	var outcome: SessionResult = await _session.start_operation().wait_for_result()
	if not _current(generation): return _Gateway.cancelled()
	if not _gateway.current(): return _finish(_Gateway.cancelled())
	if outcome == null or not outcome.ok:
		var failed := GameRoomResult.failure(outcome.code if outcome != null else "GAME_ROOM_CANCELLED", outcome.message() if outcome != null else "Room entry was cancelled")
		failed.room = room.copy()
		return _finish(failed)
	var context: GameSessionContext = _session.context()
	if room._data_required and (context == null or not context.room_data_available):
		var failed := _failure("GAME_ROOM_DATA_UNCONFIRMED", "The admitted session omitted confirmed room settings", 502)
		failed.room = room.copy()
		return _finish(failed)
	_room = room.copy()
	if context != null and context.room_data_available:
		_room.data = context.room_data.duplicate(true)
		_room.data_available = true
	_set_status(Status.PLAYING)
	if not _current(generation): return _Gateway.cancelled()
	var result := GameRoomResult.new()
	result.room = _room.copy()
	_busy = false
	session_ready.emit(_session)
	return result

func _schedule_match() -> void:
	if _status != Status.LEAVING and _room != null and not _room._session_id.is_empty() and not is_instance_valid(_session): _enter_match.call_deferred(_generation)

func _enter_match(generation: int) -> void:
	if not _current(generation) or _status == Status.LEAVING or _room == null or _room._session_id.is_empty() or is_instance_valid(_session): return
	if not _has_player_scene():
		_record_failure(_player_scene_required())
		return
	var options := _options.duplicate(true)
	options["session_id"] = _room._session_id
	options["release_id"] = _room.release_id
	if not _start_owned_session(options):
		_record_failure(_failure("GAME_ROOM_SESSION_CONFLICT", "A different session owns gameplay entry"))
		return
	_set_status(Status.CONNECTING)
	if not _current(generation): return
	var outcome: SessionResult = await _session.start_operation().wait_for_result()
	if not _current(generation): return
	if outcome == null or not outcome.ok:
		_record_failure(_failure(outcome.code if outcome != null else "GAME_ROOM_CANCELLED", outcome.message() if outcome != null else "Match entry was cancelled"))
		return
	_set_status(Status.PLAYING)
	if _current(generation) and _gateway.current(): session_ready.emit(_session)

func _start_owned_session(options: Dictionary) -> bool:
	_session = _make_session(options)
	if not is_instance_valid(_session): return false
	_session.on_failed.connect(_on_session_failed)
	_session.on_ready.connect(_on_session_ready_again)
	session_created.emit(_session)
	return not _closed and is_instance_valid(_session)

func _make_session(options: Dictionary) -> GameSession:
	return GameSession.start(self, options)

func _on_session_failed(result: SessionResult) -> void:
	if not _closed and _status != Status.LEAVING: _record_failure(_failure(result.code, result.message()))

func _process(_delta: float) -> void:
	if not _closed and is_instance_valid(_session) and _status == Status.PLAYING and _session.state() == GameSession.STATE_SUSPENDED:
		_set_status(Status.RECOVERING)

func _on_session_ready_again(_context: GameSessionContext) -> void:
	if _closed or _gateway == null or not _gateway.current() or _status not in [Status.PLAYING, Status.RECOVERING]: return
	_set_status(Status.PLAYING)
	if not _closed: session_ready.emit(_session)

func _on_room_changed(room: GameRoomInfo) -> void:
	if _closed or _room == null: return
	if room == null:
		_room = null
		if not is_instance_valid(_session) and not _busy: _set_status(Status.BROWSING)
		return
	if room.id != _room.id or room.revision < _room.revision: return
	_room = room.copy()
	changed.emit()
	if not _closed: _schedule_match()

## Leaves membership and the owned gameplay session. A failure retains its
## observable room/error; unknown remote departure is never reported as success.
func leave() -> GameRoomResult:
	if _busy: return _busy_result()
	if _closed: return _Gateway.cancelled()
	if _uncertain_create: return _creation_unconfirmed()
	var generation := _begin(Status.LEAVING)
	if not _current(generation): return _Gateway.cancelled()
	if is_instance_valid(_session):
		var leaving: SessionResult = await _session.leave().wait_for_result()
		if not _current(generation): return _Gateway.cancelled()
		if leaving == null or not leaving.ok:
			return _finish(_failure(leaving.code if leaving != null else "GAME_ROOM_CANCELLED", leaving.message() if leaving != null else "Session departure was cancelled"))
		_session = null
	if _gateway != null:
		var result: GameRoomResult = await _gateway.leave_room()
		if not _current(generation): return _Gateway.cancelled()
		if not result.ok: return _finish(result)
	_room = null
	_create_key = ""
	_create_spec = null
	_busy = false
	_error = null
	_set_status(Status.BROWSING)
	return GameRoomResult.new()

## Changes readiness for an existing preparation room only.
func set_ready(value: bool) -> GameRoomResult:
	return await _preparation_command(false, value)

## Requests authoritative preparation-Lobby start; does not mean READY.
func start() -> GameRoomResult:
	return await _preparation_command(true, false)

func _preparation_command(starting: bool, ready: bool) -> GameRoomResult:
	if _busy: return _busy_result()
	if _closed or _room == null: return _failure("GAME_ROOM_REQUIRED", "Join a room first")
	if _room.kind != GameRoomInfo.Kind.PREPARATION: return _Gateway.unsupported("Continuous rooms do not use Ready/Start")
	if starting and not _has_player_scene(): return _player_scene_required()
	_busy = true
	var generation := _generation
	var result: GameRoomResult = await _gateway.start_room() if starting else await _gateway.set_ready(ready)
	if not _current(generation): return _Gateway.cancelled()
	if not _gateway.current(): return _finish(_Gateway.cancelled())
	return _finish(result)

## Reserved host operation. Current backend has no general room kick command.
func kick(_member_id: String) -> GameRoomResult:
	return _Gateway.unsupported("Platform room kick is not available in the current backend")

## Reserved host operation. Current backend has no uniform room close command;
## use leave for your own membership, not a forged close or runtime deletion.
func close() -> GameRoomResult:
	return _Gateway.unsupported("Platform room close is not available in the current backend")

func _begin(next: Status) -> int:
	_busy = true
	_generation += 1
	_error = null
	_set_status(next)
	return _generation

func _current(generation: int) -> bool:
	return not _closed and is_inside_tree() and _generation == generation

func _finish(result: GameRoomResult) -> GameRoomResult:
	_busy = false
	return _record_failure(result) if not result.ok else result.copy()

func _record_failure(result: GameRoomResult) -> GameRoomResult:
	_error = result.error.copy() if result.error != null else null
	_set_status(Status.FAILED)
	return result.copy()

func _set_status(value: Status) -> void:
	_status = value
	changed.emit()

func _has_player_scene() -> bool:
	return _options.get("player_scene") is PackedScene

static func _failure(code: String, message: String, status_code: int = 409) -> GameRoomResult:
	return GameRoomResult.failure(code, message, status_code)

static func _busy_result() -> GameRoomResult:
	return _failure("GAME_ROOM_BUSY", "Another room operation or owner is active")

static func _occupied() -> GameRoomResult:
	return _failure("GAME_ROOM_OCCUPIED", "Leave the current room/session before joining another")

static func _player_scene_required() -> GameRoomResult:
	return _failure("GAME_ROOM_PLAYER_SCENE_REQUIRED", "Configure player_scene before gameplay entry", 400)

static func _creation_unconfirmed() -> GameRoomResult:
	return _failure("GAME_ROOM_CREATION_UNCONFIRMED", "Creation outcome is unknown; recover the same intent before another create or leave")

func _exit_tree() -> void:
	_closed = true
	_generation += 1
	if is_instance_valid(_session): _session.leave()
	if _gateway != null: _gateway.retire()
	if is_instance_valid(_platform):
		var owner: Variant = _platform.get_meta(_OWNER_KEY) if _platform.has_meta(_OWNER_KEY) else null
		if owner is WeakRef and owner.get_ref() == self: _platform.remove_meta(_OWNER_KEY)
