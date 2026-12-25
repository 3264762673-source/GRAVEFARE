## One-button match entry (client side): background room, automatic Ready and a sixty-second wait.
## Global pairing is reserved; Platform owns allocation, and the receiving
## [Match] owns ticket preparation, admission and the sole gameplay peer.
## Call [method play], observe [member status] and [signal changed], and bind game protocols on [signal match_created].
##
## No create/join/Ready/Start window is shown. A background room waits at most sixty seconds;
## a full ready room starts early and a partial one starts at the deadline when it satisfies
## the published minimum ([code]min_players[/code] in [code]manifest.json[/code]). Missing or
## unready participants, or lost host control, return a named failure instead of weakening the
## range. Allocation freezes the actual roster before admission; after formation all
## participants get a separate 180-second assignment budget. Without an assignment or supplied
## room, play creates a background room; an absent or World assignment fails with
## [code]MATCH_ASSIGNMENT_REQUIRED[/code]. After confirmed cleanup, play forms a fresh room.
## Await [method leave] for final cleanup before calling [method play] again; every new game
## needs a new allocation and an old handle or credentials are never reused. Leave/return
## cleans up the current handle and does not restart a completed server.
class_name MatchEntry
extends Node

## Emitted whenever [member status] changes, including when a leave completes and the status resets.
signal changed()
## Emitted when the owned [Match] has been created after an assignment arrived. Bind UI and game protocols here. This does not imply admission or [code]PLAYING[/code]; [param handle] is not ready yet.
signal match_created(handle: Match)
## Entry and owned-Match failures. Subscribe here when using MatchEntry;
## direct Match.join callers subscribe to Match.failed instead.
signal failed(error: SdkError)
## Return attempt completed after retiring the owned Match. Inspect result.ok;
## a failed lobby return is also a completion, not a successful lobby entry. The owned Match is
## retired first, so a new [method play] can start from an observer.
signal return_completed(result: SdkResult)
## Compatibility alias, emitted before return_completed with a detached copy.
## Subscribe to one of these signals, not both; prefer [signal return_completed].
signal returned(result: SdkResult)
signal _leave_finished(result: SdkResult)

## Title forwarded to the platform entry that provides the waiting room.
@export var game_title := ""
## Zero uses the published maximum. Nonzero is an advanced capacity override and must stay
## within the published range; values outside 0 to 64 fail with [code]MATCH_ENTRY_CONFIG_INVALID[/code].
@export_range(0, 64) var max_players := 0
## If true, a default [MatchWaitingScreen] is shown while connecting and waiting for players. Disable it to render [member status] yourself on [signal changed]; the default screen only
## renders status and calls [method leave] on Cancel. Gameplay state stays on [Match].
@export var show_waiting_screen := true
var _status := MatchEntryStatus.new()
## Detached copy of the current entry status (phase, player counts, countdown, error).
var status: MatchEntryStatus:
	get: return _status.copy()
## The owned [Match] handle, or [code]null[/code] before assignment and after [method leave].
var current_match: Match:
	get: return _match
var _match: Match
var _entry: PlatformGameIntegration
var _generation := 0
var _leaving := false
var _leave_result: SdkResult
var _closed := false
var _waiting_layer: MatchWaitingScreen

## Starts the entry. Ignored unless the phase is [code]IDLE[/code] or [code]FAILED[/code] and no entry, match or leave is in progress.
## Emits [signal failed] with [code]MATCH_ENTRY_CONFIG_INVALID[/code] if [member max_players] is outside 0 to 64. Later failures arrive through [signal failed]. In debug builds started with the [code]--local-direct[/code] user argument it skips the platform lobby and joins directly.
func play() -> void:
	if _closed or _leaving or _status.phase not in [MatchEntryStatus.Phase.IDLE, MatchEntryStatus.Phase.FAILED] or is_instance_valid(_entry) or is_instance_valid(_match): return
	if max_players < 0 or max_players > 64:
		failed.emit(SdkError.new("MATCH_ENTRY_CONFIG_INVALID", "Player capacity must be zero (published default) or between one and 64"))
		return
	_generation += 1
	_leave_result = null
	var generation := _generation
	_set_phase(MatchEntryStatus.Phase.CONNECTING)
	if not _current(generation): return
	if OS.is_debug_build() and "--local-direct" in OS.get_cmdline_user_args():
		_join(generation)
		return
	_entry = _create_platform_entry()
	_entry.game_title = game_title
	_entry.entry_mode = "room_auto"
	_entry.show_lobby = false
	_show_waiting()
	_entry.waiting_for_players.connect(func(count: int, capacity: int, seconds: int) -> void:
		if not _current(generation): return
		if seconds > 0: MoveSync._prepare_runtime_resources(self)
		_status.players = count
		_status.capacity = capacity
		_status.seconds_remaining = seconds
		_set_phase(MatchEntryStatus.Phase.WAITING if seconds > 0 else MatchEntryStatus.Phase.STARTING))
	_entry.waiting_for_match_cleanup.connect(func() -> void:
		if _current(generation): _set_phase(MatchEntryStatus.Phase.CLEANING_UP))
	_entry.connection_profile = "advanced_materials_only"
	_entry.auto_connect_transport = false
	_entry.lobby_options = {"max_players": max_players} if max_players > 0 else {}
	_entry.match_assigned.connect(func(assignment: String) -> void:
		if not _current(generation): return
		if assignment.is_empty() or assignment.begins_with("world:"):
			failed.emit(SdkError.new("MATCH_ASSIGNMENT_REQUIRED", "Entry requires an assigned match"))
			return
		_set_phase(MatchEntryStatus.Phase.JOINING)
		_hide_waiting()
		_join(generation, assignment))
	_entry.platform_failed.connect(func(error: SdkError) -> void:
		if _current(generation):
			_status.error = error.copy()
			_set_phase(MatchEntryStatus.Phase.FAILED)
			if _current(generation): failed.emit(error.copy()))
	var owned_entry := _entry
	_entry.returned_to_lobby.connect(func(result: SdkDataResult) -> void:
		if _entry == owned_entry and _current(generation): _returned_from_platform(result))
	add_child(_entry)
	var platform := get_node_or_null("/root/Platform")
	if platform != null and platform.has_method("_register_native_gameplay"):
		platform.call("_register_native_gameplay", self, _native_status, leave, 1)

func _show_waiting() -> void:
	if not show_waiting_screen: return
	_waiting_layer = MatchWaitingScreen.new()
	_waiting_layer.layer = 10
	add_child(_waiting_layer)
	_waiting_layer.bind(self)

func _hide_waiting() -> void:
	if is_instance_valid(_waiting_layer):
		_waiting_layer.hide()
		_waiting_layer.queue_free()
	_waiting_layer = null

func _set_phase(phase: MatchEntryStatus.Phase) -> void:
	_status.phase = phase
	changed.emit()

func _create_platform_entry() -> PlatformGameIntegration:
	return PlatformGameIntegration.new()

func _current(generation: int) -> bool:
	return not _closed and not _leaving and generation == _generation and is_inside_tree() and not is_queued_for_deletion()

func _join(generation: int, assignment: String = "") -> void:
	if not _current(generation) or is_instance_valid(_match): return
	if _status.phase != MatchEntryStatus.Phase.JOINING: _set_phase(MatchEntryStatus.Phase.JOINING)
	if not _current(generation): return
	_match = Match._join_assigned(self, assignment)
	if _match == null:
		failed.emit(SdkError.new("MATCH_UNAVAILABLE", "Match could not start"))
		return
	_match.started.connect(func() -> void:
		if _current(generation):
			_set_phase(MatchEntryStatus.Phase.ACTIVE)
			if _current(generation) and is_instance_valid(_entry): _entry.set_gameplay_active(true))
	_match.failed.connect(func(error: SdkError) -> void:
		if _current(generation):
			_status.error = error.copy()
			_set_phase(MatchEntryStatus.Phase.FAILED)
			if _current(generation): failed.emit(error.copy()))
	# Creation precedes all deferred readiness/failure events. Consumers bind UI
	# and game protocols here; this signal does not imply admission or PLAYING.
	match_created.emit(_match)

## Cancels the entry or leaves the match, then returns to the lobby. Awaitable.
## Returns an [SdkResult]; check [code]ok[/code]. Concurrent calls wait for the same operation, and later calls return the cached result until the next [method play]. [signal returned] and [signal return_completed] fire afterwards.
func leave() -> SdkResult:
	if _leaving:
		# A resumed caller can start the next entry and clear the cached result.
		# Waiters resolve from this operation's signal payload instead.
		var finished: SdkResult = await _leave_finished
		return finished.copy()
	if _leave_result != null: return _leave_result.copy()
	_leaving = true
	_set_phase(MatchEntryStatus.Phase.LEAVING)
	_hide_waiting()
	_generation += 1
	var result := await _leave_match()
	var entry := _entry
	if not _closed and result.ok and is_instance_valid(entry):
		var left: SdkDataResult = await entry.return_to_lobby_completed()
		if not left.ok: result = SdkResult.new(left.status_code, left.error.copy())
	_finish_leave(result)
	return result.copy()

func _leave_match() -> SdkResult:
	var departing := _match
	_match = null
	if not is_instance_valid(departing): return SdkResult.new()
	var result := await departing.leave()
	departing.queue_free()
	return result

func _returned_from_platform(result: SdkDataResult) -> void:
	_leaving = true
	_set_phase(MatchEntryStatus.Phase.LEAVING)
	_hide_waiting()
	_generation += 1
	var left := await _leave_match()
	if not result.ok: left = SdkResult.new(result.status_code, result.error.copy())
	_finish_leave(left)

func _finish_leave(result: SdkResult) -> void:
	var platform := get_node_or_null("/root/Platform") if is_inside_tree() else null
	if platform != null and platform.has_method("_unregister_native_gameplay"):
		platform.call("_unregister_native_gameplay", self)
	var entry := _entry
	_entry = null
	if is_instance_valid(entry): entry.queue_free()
	_leave_result = result.copy()
	_leaving = false
	_status = MatchEntryStatus.new()
	changed.emit()
	_leave_finished.emit(result.copy())
	if not _closed:
		# Do not read or modify entry state between aliases: an observer can play
		# again, remove this node, or mutate its own detached result.
		returned.emit(result.copy())
		return_completed.emit(result.copy())

func _exit_tree() -> void:
	var platform := get_node_or_null("/root/Platform")
	if platform != null and platform.has_method("_unregister_native_gameplay"):
		platform.call("_unregister_native_gameplay", self)
	_closed = true
	_generation += 1
	if is_instance_valid(_match): _match.queue_free()
	_match = null

func _native_status() -> String:
	return "running" if _status.phase == MatchEntryStatus.Phase.ACTIVE else ("failed" if _status.phase == MatchEntryStatus.Phase.FAILED else "connecting")
