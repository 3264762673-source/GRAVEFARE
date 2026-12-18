class_name PlatformRuntimeMatch
extends RefCounted

const PlayerIdentity := preload("res://addons/gamewave_sdk/platform/contracts/common/game_player_identity.gd")

## One owner for the whole-game barrier and terminal decision. World runtimes do
## not create this component. Game phases inside a running match remain game-owned.
signal changed(info: MatchInfo)
signal started(info: MatchInfo)
signal finished(info: MatchInfo)

var _runtime: Node
var _info: MatchInfo
var _initialized := false
var _closed := false
var _generation := 0
var _starting := false
var _finishing := false
var _all_arrived := false
var _members: Dictionary[String, int] = {}
var _local_fixture := false
var _local_members: Dictionary[String, int] = {}
var _outcome: MatchOutcome
var _finish_result: SdkDataResult
var _closing := false
var _notified := false
var _accounts: Dictionary[String, String] = {}
var _save_callback: Callable
var _save_started := false
var _save_result: SdkResult
signal _save_finished(result: SdkResult)

func configure(runtime: Node, document: Dictionary) -> SdkResult:
	if _info != null: return SdkResult.new(409, SdkError.new("MATCH_ALREADY_CONFIGURED", "A runtime match incarnation cannot be reused"))
	if document.get("runtime_kind") != "match" or not document.get("frozen_roster") is Array or document.frozen_roster.is_empty() or document.frozen_roster.size() > 64 or not is_instance_valid(runtime):
		return SdkResult.new(400, SdkError.new("MATCH_CONTEXT_INVALID", "Match requires a frozen runtime roster"))
	var binding := RuntimeBinding.from_wire(document.get("runtime_binding"))
	if binding == null or not binding.is_complete(): return SdkResult.new(400, SdkError.new("MATCH_CONTEXT_INVALID", "Match runtime binding is missing"))
	var snapshot := MatchInfo.new()
	snapshot.id = binding.game_session_id
	snapshot.runtime_id = binding.runtime_id
	snapshot.runtime_epoch = binding.runtime_epoch
	snapshot.revision = 1
	var seen: Dictionary[String, bool] = {}
	var members: Dictionary[String, int] = {}
	var accounts: Dictionary[String, String] = {}
	if not PlayerIdentity.valid_protocol(document): return SdkResult.new(400, SdkError.new("MATCH_CONTEXT_INVALID", "Unsupported player identity protocol"))
	for member: Variant in document.frozen_roster:
		var exposed := PlayerIdentity.decode(member, document.has("player_identity_protocol"))
		if exposed == null or (exposed.mode == "opaque" and not document.has("player_identity_protocol")): return SdkResult.new(400, SdkError.new("MATCH_CONTEXT_INVALID", "Frozen player identity is invalid"))
		member = member.merged(exposed.fields(), true)
		if not member is Dictionary or not member.get("user_id") is String or member.user_id.is_empty() or not member.get("client_instance_id") is String or member.client_instance_id.is_empty() or not member.get("display_name", "") is String:
			return SdkResult.new(400, SdkError.new("MATCH_CONTEXT_INVALID", "Frozen participant identity is missing"))
		var participant: Variant = member.get("participant_id", MatchPlayer.identity(snapshot.id, member.user_id, member.client_instance_id))
		if not participant is String or participant.is_empty() or seen.has(participant): return SdkResult.new(400, SdkError.new("MATCH_CONTEXT_INVALID", "Frozen participant is invalid or duplicated"))
		seen[participant] = true
		var identity := JSON.stringify([member.user_id, member.client_instance_id])
		if members.has(identity): return SdkResult.new(400, SdkError.new("MATCH_CONTEXT_INVALID", "Frozen participant identity is duplicated"))
		var player := MatchPlayer.new()
		player.id = participant
		player.display_name = member.get("display_name", "")
		members[identity] = snapshot.players.size()
		accounts[participant] = member.user_id
		snapshot.players.append(player)
	_generation += 1
	_closed = false
	_runtime = runtime
	_members = members
	_accounts = accounts
	_info = snapshot
	_local_fixture = document.get("management_mode") == "local-fixture"
	if _local_fixture: _accounts.clear()
	if runtime.has_method("supports_match_drain") and runtime.call("supports_match_drain"):
		if not runtime.has_method("bind_to_close") or not runtime.has_signal("match_closing"):
			close()
			return SdkResult.new(400, SdkError.new("MATCH_CLOSE_BINDING_FAILED", "Runtime close contract is incomplete"))
		var bound: Variant = runtime.call("bind_to_close", "gamewave.match", _notify_close)
		if not bound is SdkDataResult or not bound.ok:
			close()
			return SdkResult.new(400, SdkError.new("MATCH_CLOSE_BINDING_FAILED", "Match notification could not bind to runtime close"))
		runtime.connect("match_closing", _begin_close)
	return SdkResult.new()

## A private server capability; public MatchPlayer never carries account IDs.
func account_id(participant_id: String) -> String:
	return "" if _closed or _info == null or (_local_fixture and participant_id not in _accounts) else _accounts.get(participant_id, "")

func bind_save(callback: Callable) -> SdkResult:
	if _closed or _initialized or _save_callback.is_valid() or not callback.is_valid(): return SdkResult.new(409, SdkError.new("MATCH_SAVE_BINDING_INVALID", "Bind one game save hook before initialization"))
	_save_callback = callback
	return SdkResult.new()

func save_result() -> SdkResult:
	return _save_result.copy() if _save_result != null else null

func _save_once(budget_ms: int = 10000) -> SdkResult:
	if _save_result != null: return _save_result.copy()
	if _save_started:
		var shared: SdkResult = await _save_finished
		return shared.copy()
	_save_started = true
	var generation := _generation
	var reply: Variant = await _save_callback.call(_info.copy(), _outcome.copy(), budget_ms) if _save_callback.is_valid() else SdkResult.new(204)
	if _closed or generation != _generation: return SdkResult.new(409, SdkError.new("CONNECTION_CANCELLED", "Game save incarnation retired"))
	_save_result = reply.copy() if reply is SdkResult else SdkResult.new(502, SdkError.new("MATCH_SAVE_RESULT_INVALID", "Game save requires SdkResult"))
	_info.persistence_requested = _save_result.status_code != 204
	_info.persistence_status = "unknown" if not _save_result.ok and _save_result.error.code == "OUTCOME_UNKNOWN" else "failed" if not _save_result.ok else "pending"
	_save_finished.emit(_save_result.copy())
	return _save_result.copy()

func snapshot() -> MatchInfo:
	return _info.copy() if _info != null else null

func initialized(start_immediately: bool = true) -> void:
	if _closed or _closing or _info == null or _initialized: return
	_initialized = true
	_info.gameplay_ready = true
	_info.revision += 1
	changed.emit(_info.copy())
	if not _closed and start_immediately: _try_start()

func observe(roster: RosterStatus, start_immediately: bool = true) -> void:
	if _closed or _closing or _info == null or _info.phase in [MatchInfo.Phase.FINISHING, MatchInfo.Phase.FINISHED, MatchInfo.Phase.CANCELLED]: return
	_all_arrived = roster.all_arrived and roster.expected_count == _info.players.size() and roster.joined_count >= _info.players.size()
	var peers: Array[int] = []
	peers.resize(_info.players.size())
	for index in range(roster.joined_players.size()):
		var joined: PlatformPlayer = roster.joined_players[index]
		var slot := int(_members.get(JSON.stringify([joined.user_id, joined.client_instance_id]), -1))
		if _local_fixture:
			slot = int(_local_members.get(joined.user_id, -1))
			if slot < 0:
				for candidate in range(peers.size()):
					if candidate not in _local_members.values():
						slot = candidate
						_local_members[joined.user_id] = slot
						_accounts[_info.players[slot].id] = joined.user_id
						_info.players[slot].display_name = joined.display_name
						break
		if slot >= 0 and slot < peers.size(): peers[slot] = joined.peer_id
	var updated := false
	for index in range(peers.size()):
		if _info.players[index].peer_id != peers[index]:
			_info.players[index].peer_id = peers[index]
			updated = true
	if updated:
		_info.revision += 1
		changed.emit(_info.copy())
	if not _closed and start_immediately: _try_start()

func _try_start() -> void:
	if _closed or _closing or not _initialized or _starting or _info.phase != MatchInfo.Phase.WAITING or not _all_arrived: return
	_starting = true
	_starting = false
	_info.phase = MatchInfo.Phase.RUNNING
	_info.revision += 1
	changed.emit(_info.copy())
	if not _closed and not _closing: started.emit(_info.copy())

func finish_match(outcome: MatchOutcome) -> SdkDataResult:
	if outcome == null or outcome.reason not in ["completed", "lost", "abandoned", "cancelled"]:
		return SdkDataResult.failure("MATCH_OUTCOME_INVALID", "A typed whole-game outcome is required")
	if _closed or _info == null: return SdkDataResult.failure("MATCH_UNAVAILABLE", "Match runtime is retired")
	if _info.phase == MatchInfo.Phase.FINISHED:
		return _finish_result.copy() if outcome.to_wire() == _outcome.to_wire() else SdkDataResult.failure("MATCH_OUTCOME_CONFLICT", "The whole-game outcome is immutable", 409)
	if _finishing: return SdkDataResult.failure("MATCH_FINISH_IN_PROGRESS", "Match finalization is already running", 409)
	if _info.phase != MatchInfo.Phase.RUNNING: return SdkDataResult.failure("MATCH_NOT_RUNNING", "The whole match has not started", 409)
	_finishing = true
	_outcome = outcome.copy()
	_info.outcome = outcome.copy()
	_info.phase = MatchInfo.Phase.FINISHING
	_info.revision += 1
	var generation := _generation
	changed.emit(_info.copy())
	if _closed or generation != _generation: return SdkDataResult.failure("CONNECTION_CANCELLED", "Match retired during finalization", 409)
	await _save_once()
	if _closed or generation != _generation: return SdkDataResult.failure("CONNECTION_CANCELLED", "Match retired during game save", 409)
	var result: Variant = await _runtime.call("finish", outcome.reason, outcome.to_wire())
	if _closed or generation != _generation: return SdkDataResult.failure("CONNECTION_CANCELLED", "Late match finalization was retired", 409)
	if _notified: return _finish_result.copy()
	if not result is SdkDataResult:
		result = SdkDataResult.failure("MATCH_RUNTIME_CONTRACT_INVALID", "Runtime finalization must return SdkDataResult")
	_finish_result = result.copy()
	_finishing = false
	_info.phase = MatchInfo.Phase.FINISHED
	_info.revision += 1
	# A result file is only a local publication. The client queries MPS for the
	# correlated durable receipt; local success never sets result_confirmed.
	_info.result_confirmed = false
	var summary: Variant = result.data.get("storage_save") if result.ok else null
	_info.persistence_status = summary.status if summary is Dictionary and summary.get("status") in ["confirmed", "failed", "unknown"] else "unknown"
	changed.emit(_info.copy())
	if not _closed: finished.emit(_info.copy())
	return result.copy()

func close() -> void:
	if is_instance_valid(_runtime) and _runtime.has_signal("match_closing") and _runtime.is_connected("match_closing", _begin_close):
		_runtime.disconnect("match_closing", _begin_close)
	_closed = true
	_generation += 1
	if _save_started and _save_result == null:
		_save_result = SdkResult.new(409, SdkError.new("CONNECTION_CANCELLED", "Game save owner retired"))
		_save_finished.emit(_save_result.copy())
	_starting = false
	_finishing = false
	_runtime = null

func _begin_close(context: MatchCloseContext) -> void:
	if _closed or _closing or _info == null: return
	_closing = true
	if _outcome == null:
		_outcome = MatchOutcome.new("cancelled", context.reason)
	_info.outcome = _outcome.copy()
	_info.phase = MatchInfo.Phase.FINISHING if _info.gameplay_ready else MatchInfo.Phase.CANCELLED
	_info.revision += 1
	changed.emit(_info.copy())

func _notify_close(context: MatchCloseContext) -> SdkDataResult:
	if _closed or not _closing or context.cancelled or context.remaining_budget_ms() == 0:
		return SdkDataResult.failure("OUTCOME_UNKNOWN", "Match close notification is no longer current")
	var save_generation := _generation
	await _save_once(mini(10000, context.remaining_budget_ms()))
	if _closed or save_generation != _generation or context.cancelled or context.remaining_budget_ms() == 0: return SdkDataResult.failure("OUTCOME_UNKNOWN", "Game save outlived its close owner")
	if not _notified:
		_notified = true
		_finishing = false
		_finish_result = SdkDataResult.failure("MATCH_CLOSE_UNCONFIRMED", "Runtime close has not produced a durable receipt")
		_info.phase = MatchInfo.Phase.CANCELLED if _outcome.reason == "cancelled" else MatchInfo.Phase.FINISHED
		_info.persistence_status = "unknown"
		_info.result_confirmed = false
		_info.revision += 1
		changed.emit(_info.copy())
		if _closed: return SdkDataResult.failure("OUTCOME_UNKNOWN", "Match retired during close notification")
		finished.emit(_info.copy())
	# The Host can stop the process as soon as callbacks finish. Allow the reliable
	# terminal RPC to drain within this close budget, without claiming delivery.
	var generation := _generation
	if not _closed and is_instance_valid(_runtime) and _runtime.is_inside_tree():
		await _runtime.get_tree().create_timer(mini(750, context.remaining_budget_ms()) / 1000.0, true, false, true).timeout
	if _closed or generation != _generation or context.cancelled or context.remaining_budget_ms() == 0:
		return SdkDataResult.failure("OUTCOME_UNKNOWN", "Match notification budget expired or owner retired")
	return SdkDataResult.success()
