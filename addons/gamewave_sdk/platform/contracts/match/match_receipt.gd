class_name MatchReceipt
extends RefCounted

## Durable terminal evidence. Runtime identity belongs to an observed MatchInfo.
enum Phase { WAITING, RUNNING, FINISHING, FINISHED, CANCELLED }
var id: String = ""
var phase: Phase = Phase.WAITING
var revision: int = 0
var players: Array[MatchPlayer] = []
var outcome: MatchOutcome
var result_confirmed: bool = false
var persistence_status: String = "pending"
var persistence_requested: bool = false

func copy() -> MatchReceipt:
	var info := MatchReceipt.new()
	info.id = id
	info.phase = phase
	info.revision = revision
	for player in players: info.players.append(player.copy())
	info.outcome = outcome.copy() if outcome != null else null
	info.result_confirmed = result_confirmed
	info.persistence_status = persistence_status
	info.persistence_requested = persistence_requested
	return info

func to_wire() -> Dictionary:
	var participants: Array = []
	for player in players: participants.append(player.to_wire())
	return {"schema_version": 1, "id": id, "phase": phase, "revision": revision,
		"players": participants, "outcome": outcome.to_wire() if outcome != null else null,
		"result_confirmed": result_confirmed, "persistence_status": persistence_status, "persistence_requested": persistence_requested}

func bind_to(snapshot: MatchInfo) -> MatchInfo:
	if not is_valid() or snapshot == null or MatchInfo.from_wire(snapshot.to_wire()) == null or snapshot.id != id or snapshot.players.size() != players.size(): return null
	for index in players.size():
		if snapshot.players[index].id != players[index].id: return null
	var info := snapshot.copy()
	info.revision = revision
	info.phase = int(phase) as MatchInfo.Phase
	info.outcome = outcome.copy() if outcome != null else null
	info.result_confirmed = result_confirmed
	info.persistence_status = persistence_status
	info.persistence_requested = persistence_requested
	info.gameplay_ready = snapshot.gameplay_ready or phase == Phase.FINISHED
	return MatchInfo.from_wire(info.to_wire())

func is_valid() -> bool:
	if id.is_empty() or id.begins_with("world:") or revision < 1 or players.is_empty() or players.size() > 64 or phase not in [Phase.FINISHED, Phase.CANCELLED] or outcome == null or MatchOutcome.from_wire(outcome.to_wire()) == null: return false
	if persistence_status not in ["pending", "confirmed", "failed", "unknown"] or (result_confirmed and phase != Phase.FINISHED): return false
	var seen: Dictionary[String, bool] = {}
	for player: MatchPlayer in players:
		if player == null or player.id.is_empty() or seen.has(player.id): return false
		seen[player.id] = true
	return true
