## Client-side handle for an already assigned game (match). Existing allocation entries
## own selection; this optional composition owns its [GameSession] and match view.
## Create it with [method join]; observe [signal changed], [signal started],
## [signal finished] and [signal failed]. Read the current [member info] in [signal changed],
## which is only an invalidation. Never use tickets, endpoints, Ready counters or Platform
## services from gameplay code. The [code]match/reconnect_grace_seconds[/code] project setting
## is the finite nonnegative reconnect window passed to [GameSession] as
## [code]grace_seconds[/code] (default 30); an invalid value fails with
## [code]MATCH_CONFIG_INVALID[/code]. It does not extend a Runtime Host deadline. At FINISHING
## the client freezes prediction and input. A target that is an absent or World assignment is
## rejected with [code]MATCH_ASSIGNMENT_REQUIRED[/code].
class_name Match
extends Node

## Lifecycle of a [Match] handle, exposed as [member state]. [code]FINISHED[/code], [code]CANCELLED[/code], [code]FAILED[/code] and [code]LEFT[/code] are terminal.
enum State { FINDING, JOINING, PLAYING, RECONNECTING, FINISHING, FINISHED, CANCELLED, FAILED, LEFT }
## Emitted when [member state], [member info] or [member online_count] changes.
signal changed()
## Emitted once, when the authoritative match is running and this client's session is ready ([member state] becomes [code]PLAYING[/code]).
signal started()
## Emitted once when the match ends. [param outcome] is a copy of the final [MatchOutcome]; [member state] is [code]FINISHED[/code] or [code]CANCELLED[/code].
signal finished(outcome: MatchOutcome)
## Emitted when the handle enters [code]FAILED[/code]. [param error] carries the code, for example [code]MATCH_ASSIGNMENT_REQUIRED[/code], [code]MATCH_CONFIG_INVALID[/code], [code]MATCH_START_TIMEOUT[/code] or [code]MATCH_INSTANCE_LOST[/code].
signal failed(error: SdkError)
signal _leave_finished()

static var _current: Match
## Current lifecycle state of this handle.
var state: State:
	get: return _state
## Detached copy of the latest [MatchInfo] received from the server, or [code]null[/code] before the first snapshot.
## Players have stable per-match IDs ([member MatchPlayer.id]).
var info: MatchInfo:
	get: return _info.copy() if _info != null else null
## Number of online members in the owned [GameSession], or 0 when the session is gone.
var online_count: int:
	get: return _session.online_count if is_instance_valid(_session) else 0

var _state := State.FINDING
var _info: MatchInfo
var _host: Node
var _platform: Node
var _session: GameSession
var _channel: MatchChannel
var _channel_token := ""
var _session_id := ""
var _closed := false
var _started_emitted := false
var _finished_emitted := false
var _leave_pending := false
var _leave_result: SdkResult
var _start_error: SdkError
var _session_ready := false
var _session_issue: SessionResult
var _session_issue_ms := 0
var _started_ms := 0
var _terminal_ms := 0

## Client side. Creates the match handle as a child of [param host] and starts joining the match assigned by the existing allocation entry.
## Returns [code]null[/code] if [param host] is invalid, outside the tree or being freed. If [param host] already owns an active handle, that handle is returned. If another host owns an active match, the returned handle fails with [code]MATCH_ALREADY_ACTIVE[/code] through [signal failed].
## Requires the [code]match/player_scene[/code] project setting and the managed Platform autoload; otherwise [signal failed] is emitted.
static func join(host: Node) -> Match:
	if not is_instance_valid(host) or not host.is_inside_tree() or host.is_queued_for_deletion(): return null
	if is_instance_valid(_current) and not _current._terminal():
		if _current._host == host: return _current
		var rejected := Match.new()
		rejected._host = host
		rejected._start_error = SdkError.new("MATCH_ALREADY_ACTIVE", "Another host owns an active match")
		host.add_child(rejected)
		rejected._begin.call_deferred()
		return rejected
	var handle := Match.new()
	handle.name = "Match"
	handle._host = host
	handle._platform = host.get_node_or_null(^"/root/Platform")
	_current = handle
	host.add_child(handle)
	handle._begin.call_deferred()
	return handle

## Internal entry handoff captures the current allocation, rather than reusing
## a previous launch assignment when a lobby creates a new game.
static func _join_assigned(host: Node, session_id: String) -> Match:
	var handle := join(host)
	if handle != null: handle._session_id = session_id
	return handle

func _begin() -> void:
	if _closed: return
	if _start_error != null:
		_fail(_start_error)
		return
	if not is_instance_valid(_platform):
		_fail(SdkError.new("PLATFORM_UNAVAILABLE", "Match requires the managed Platform entry"))
		return
	var scene_path: Variant = ProjectSettings.get_setting("match/player_scene", "")
	var scene: PackedScene = load(scene_path) as PackedScene if scene_path is String and not scene_path.is_empty() else null
	if scene == null:
		_fail(SdkError.new("MATCH_CONFIG_INVALID", "Configure match/player_scene with a PackedScene"))
		return
	# Selection remains at the existing allocation boundary. Never treat a missing
	# match assignment as a request to enter the default persistent World.
	if _session_id.is_empty():
		_session_id = str(_platform.launch_context.get("game_session_id", _platform.sdk_config.game_session_id)).strip_edges()
		if _session_id.is_empty(): _session_id = str(_platform.game.session_id).strip_edges()
	if OS.is_debug_build() and "--local-direct" in OS.get_cmdline_user_args():
		_session_id = "local-session"
		for argument: String in OS.get_cmdline_user_args():
			if argument.begins_with("--session-id="): _session_id = argument.trim_prefix("--session-id=")
	if _session_id.is_empty() or _session_id.begins_with("world:"):
		_fail(SdkError.new("MATCH_ASSIGNMENT_REQUIRED", "The existing allocation entry must assign a match before joining"))
		return
	_channel = MatchChannel.ensure(self)
	if _channel == null:
		_fail(SdkError.new("MATCH_RPC_PATH_OCCUPIED", "The SDK match RPC path is occupied"))
		return
	if not _channel.is_inside_tree(): await _channel.tree_entered
	if _closed: return
	_channel.changed.connect(_received)
	_started_ms = Time.get_ticks_msec()
	var grace: Variant = ProjectSettings.get_setting("match/reconnect_grace_seconds", 30.0)
	if not (grace is float or grace is int) or not is_finite(float(grace)) or grace < 0:
		_fail(SdkError.new("MATCH_CONFIG_INVALID", "Reconnect grace must be a finite nonnegative number"))
		return
	_session = GameSession.start(self, {"session_id": _session_id, "player_scene": scene, "start_timeout": 330.0, "grace_seconds": float(grace)})
	if _session == null:
		_fail(SdkError.new(GameSession.last_start_error(), "GameSession could not start"))
		return
	_bind_session()
	_set_state(State.JOINING)
	while not _closed:
		if is_instance_valid(_session) and _session.state() == GameSession.STATE_SUSPENDED:
			_session_ready = false
			_channel.deactivate(_channel_token)
			_set_state(State.RECONNECTING)
		if _session_ready:
			_channel.request_snapshot(_channel_token)
			_publish_usable()
		if _session_issue != null or (_info != null and _info.phase in [MatchInfo.Phase.FINISHED, MatchInfo.Phase.CANCELLED]):
			await _recover_terminal()
			if _closed or _state == State.FAILED: return
		if _session_issue != null and Time.get_ticks_msec() - _session_issue_ms >= 10000 and not _finished_emitted:
			_fail(SdkError.new(_session_issue.code, _session_issue.message()))
			return
		if not _started_emitted and not _finished_emitted and Time.get_ticks_msec() - _started_ms >= 330000:
			_fail(SdkError.new("MATCH_START_TIMEOUT", "The assigned match did not become usable"))
			return
		if _finished_emitted and (_info.result_confirmed or Time.get_ticks_msec() - _terminal_ms >= 30000): return
		await get_tree().create_timer(0.5).timeout

func _bind_session() -> void:
	# READY can precede the first authoritative RUNNING snapshot.
	_session._playable_frame_input_allowed = _can_forward_input
	_session.on_ready.connect(_ready_session)
	_session.on_failed.connect(_failed_session)
	_session.online_count_changed.connect(func(_count: int) -> void:
		if not _closed: changed.emit())
	if _session.state() == GameSession.STATE_READY: _ready_session(_session.context())

func _ready_session(context: GameSessionContext) -> void:
	if _closed or context.session_id != _session_id: return
	_session_ready = true
	_channel_token = _channel.activate(_session_id)
	changed.emit()
	if not _closed: _publish_usable()
func _failed_session(issue: SessionResult) -> void:
	if _closed or _finished_emitted: return
	_session_issue = issue.copy()
	_session_issue_ms = Time.get_ticks_msec()
	_set_state(State.FINISHING)
func _received(snapshot: MatchInfo) -> void:
	if _closed or snapshot.id != _session_id: return
	if _info != null and (_info.runtime_id != snapshot.runtime_id or _info.runtime_epoch != snapshot.runtime_epoch):
		_fail(SdkError.new("MATCH_INSTANCE_LOST", "The game runtime changed without a restored match baseline"))
		return
	if _info != null and not _same_players(_info, snapshot):
		_fail(SdkError.new("MATCH_RESPONSE_INVALID", "The frozen participant set changed"))
		return
	if _info != null and _info.phase in [MatchInfo.Phase.FINISHED, MatchInfo.Phase.CANCELLED]: return
	_info = snapshot.copy()
	changed.emit()
	if _closed: return
	if snapshot.phase in [MatchInfo.Phase.FINISHED, MatchInfo.Phase.CANCELLED]:
		_publish_terminal()
	else:
		_publish_usable()
func _publish_usable() -> void:
	if _closed or not _session_ready or _session_issue != null or _info == null: return
	if _info.phase == MatchInfo.Phase.RUNNING:
		_set_state(State.PLAYING)
		if not _started_emitted and not _closed:
			_started_emitted = true
			started.emit()
	elif _info.phase == MatchInfo.Phase.FINISHING:
		if is_instance_valid(_session): _session._freeze_for_close()
		_set_state(State.FINISHING)
func _publish_terminal() -> void:
	if _closed or _finished_emitted: return
	_close_session()
	_set_state(State.FINISHED if _info.phase == MatchInfo.Phase.FINISHED else State.CANCELLED)
	if _closed: return
	_finished_emitted = true
	_terminal_ms = Time.get_ticks_msec()
	finished.emit(_info.outcome.copy())

## Existing MPS session reads recover a lost final RPC and confirm result receipt.
## Runtime RPC revisions and backend revisions are separate; only terminal backend
## evidence is merged, never a second competing RUNNING decision.
func _recover_terminal() -> void:
	if "--local-direct" in OS.get_cmdline_user_args(): return
	if not is_instance_valid(_platform): return
	var response: SdkMatchResult = await _platform.session.match_result(_session_id)
	if _closed or not response.ok or response.data == null: return
	var recovered := response.data.bind_to(_info)
	if recovered == null:
		_fail(SdkError.new("MATCH_RESULT_INVALID", "Terminal recovery requires the observed runtime and frozen participants"))
		return
	if _finished_emitted and (_info.phase != recovered.phase or _info.outcome.reason != recovered.outcome.reason): return
	_info = recovered.copy()
	if not _finished_emitted: _publish_terminal()
	if not _closed: changed.emit()

func _can_forward_input() -> bool:
	return _state == State.PLAYING and is_instance_valid(_session)

## Client side. Forwards [param values] to [method GameSession.set_input] while [member state] is [code]PLAYING[/code].
## Returns [constant ERR_UNAVAILABLE] in any other state.
func set_input(values: Dictionary) -> Error:
	return _session.set_input(values) if _can_forward_input() else ERR_UNAVAILABLE


## @experimental: Opt-in typed simulation; use the established MoveSync API by default.
func set_controls(value: SimInput) -> Error:
	return _session.set_controls(value) if _can_forward_input() else ERR_UNAVAILABLE


## @experimental: Opt-in typed simulation; use the established MoveSync API by default.
func queue_action(value: SimAction) -> Error:
	return _session.queue_action(value) if _can_forward_input() else ERR_UNAVAILABLE
## Client side. Closes the owned session and moves [member state] to [code]LEFT[/code]. Awaitable.
## Returns an [SdkResult] with status 409 and the session's error code if leaving failed. Repeated or concurrent calls return the same result.
func leave() -> SdkResult:
	if _leave_result != null: return _leave_result.copy()
	if _leave_pending:
		await _leave_finished
		return _leave_result.copy()
	_leave_pending = true
	_closed = true
	_unbind_channel()
	var result := SdkResult.new()
	if is_instance_valid(_session):
		var operation := _session.leave()
		if not operation.is_done(): await operation.completed
		var left := operation.result()
		if not left.ok: result = SdkResult.new(409, SdkError.new(left.code, left.message()))
	_close_session()
	_leave_result = result.copy()
	_leave_pending = false
	_state = State.LEFT
	if _current == self: _current = null
	changed.emit()
	_leave_finished.emit()
	return result.copy()
func _close_session() -> void:
	_session_ready = false
	if is_instance_valid(_session):
		_session.close()
		_session.queue_free()
	_session = null
func _unbind_channel() -> void:
	if is_instance_valid(_channel):
		if _channel.changed.is_connected(_received): _channel.changed.disconnect(_received)
		_channel.deactivate(_channel_token)
func _set_state(value: State) -> void:
	if _closed or value == _state: return
	_state = value
	changed.emit()
func _terminal() -> bool:
	return _closed or _state in [State.FINISHED, State.CANCELLED, State.FAILED, State.LEFT]
func _fail(issue: SdkError) -> void:
	if _closed or _terminal(): return
	if _current == self and is_inside_tree() and is_instance_valid(_platform) and _platform.has_method("_observe_match_failure"):
		# Only the current handle can report a failure before GameSession exists.
		_platform.call("_observe_match_failure", _session, issue.code, true)
	_close_session()
	_unbind_channel()
	_state = State.FAILED
	changed.emit()
	if not _closed: failed.emit(issue.copy())
static func _same_players(left: MatchInfo, right: MatchInfo) -> bool:
	if left.players.size() != right.players.size(): return false
	for index in range(left.players.size()):
		if left.players[index].id != right.players[index].id: return false
	return true
func _exit_tree() -> void:
	_closed = true
	_unbind_channel()
	_close_session()
	if _current == self: _current = null
