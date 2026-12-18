## Detached authoritative projection; null before assignment or for a World.
class_name MatchInfo
extends RefCounted

## Lifecycle phase of the match; terminal phases are [code]FINISHED[/code] and [code]CANCELLED[/code]. [code]FINISHING[/code], [code]FINISHED[/code] and [code]CANCELLED[/code] always carry an [member outcome].
enum Phase { WAITING, RUNNING, FINISHING, FINISHED, CANCELLED }
## Match identifier.
var id: String = ""
## Identifier of the runtime (Pod) hosting the match.
var runtime_id: String = ""
## Epoch of the hosting runtime; a larger epoch supersedes an older runtime generation.
var runtime_epoch: int = 0
## Current [enum Phase].
var phase: Phase = Phase.WAITING
## Monotonic revision of this projection; compare to discard stale updates.
var revision: int = 0
## Frozen roster of the match as [MatchPlayer] records.
var players: Array[MatchPlayer] = []
## Whole-game [MatchOutcome]; [code]null[/code] while WAITING or RUNNING.
var outcome: MatchOutcome
## [code]true[/code] once the backend confirmed the result; only possible in [code]FINISHED[/code].
var result_confirmed: bool = false
## Result persistence state: [code]pending[/code], [code]confirmed[/code], [code]failed[/code] or [code]unknown[/code].
var persistence_status: String = "pending"
## Whether result persistence was requested for this match.
var persistence_requested: bool = false
## Used internally to wait for initialization before spending admission time.
var gameplay_ready: bool = false

## Returns a deep copy including copies of players and outcome.
func copy() -> MatchInfo:
	var info := MatchInfo.new()
	info.id = id
	info.runtime_id = runtime_id
	info.runtime_epoch = runtime_epoch
	info.phase = phase
	info.revision = revision
	for player in players: info.players.append(player.copy())
	info.outcome = outcome.copy() if outcome != null else null
	info.result_confirmed = result_confirmed
	info.persistence_status = persistence_status
	info.persistence_requested = persistence_requested
	info.gameplay_ready = gameplay_ready
	return info

## Serializes to a Dictionary with [code]schema_version[/code] 1.
func to_wire() -> Dictionary:
	var participants: Array = []
	for player in players: participants.append(player.to_wire())
	return {"schema_version": 1, "id": id, "runtime_id": runtime_id, "runtime_epoch": runtime_epoch, "phase": phase, "revision": revision,
		"players": participants, "outcome": outcome.to_wire() if outcome != null else null,
		"result_confirmed": result_confirmed, "persistence_status": persistence_status, "persistence_requested": persistence_requested, "gameplay_ready": gameplay_ready}

## Parses and validates a wire Dictionary (schema version, ID strings, phase/outcome consistency, at most 64 unique players); returns [code]null[/code] when invalid.
static func from_wire(value: Variant) -> MatchInfo:
	const Fields := preload("res://addons/gamewave_sdk/platform/contracts/common/wire_fields.gd")
	if not value is Dictionary or value.get("schema_version") != 1 or not Fields.strings(value, ["id", "runtime_id", "persistence_status"], ["id", "runtime_id", "persistence_status"]) \
			or not Fields.unsigned(value.get("runtime_epoch"), 1) or not Fields.unsigned(value.get("phase")) or value.phase > Phase.CANCELLED \
			or not Fields.unsigned(value.get("revision"), 1) or not value.get("players") is Array or value.players.is_empty() or value.players.size() > 64 \
			or not value.get("result_confirmed") is bool or not value.get("gameplay_ready") is bool: return null
	if value.persistence_status not in ["pending", "confirmed", "failed", "unknown"]: return null
	if value.has("persistence_requested") and not value.persistence_requested is bool: return null
	var parsed := MatchInfo.new()
	parsed.id = value.id
	parsed.runtime_id = value.runtime_id
	parsed.runtime_epoch = int(value.runtime_epoch)
	parsed.phase = int(value.phase) as Phase
	parsed.revision = int(value.revision)
	parsed.result_confirmed = value.result_confirmed
	parsed.persistence_status = value.persistence_status
	parsed.persistence_requested = value.get("persistence_requested", false)
	parsed.gameplay_ready = value.gameplay_ready
	var seen: Dictionary[String, bool] = {}
	for item: Variant in value.players:
		if not item is Dictionary or not Fields.strings(item, ["id", "display_name"], ["id"]) or seen.has(item.id): return null
		if item.has("peer_id") and (not Fields.unsigned(item.peer_id) or item.peer_id == 1): return null
		seen[item.id] = true
		var player := MatchPlayer.new()
		player.id = item.id
		player.display_name = item.get("display_name", "")
		player.peer_id = int(item.get("peer_id", 0))
		parsed.players.append(player)
	if value.get("outcome") != null:
		parsed.outcome = MatchOutcome.from_wire(value.outcome)
		if parsed.outcome == null: return null
	if parsed.phase in [Phase.FINISHING, Phase.FINISHED, Phase.CANCELLED] and parsed.outcome == null: return null
	if parsed.phase in [Phase.WAITING, Phase.RUNNING] and parsed.outcome != null: return null
	if parsed.phase in [Phase.RUNNING, Phase.FINISHING, Phase.FINISHED] and not parsed.gameplay_ready: return null
	if parsed.result_confirmed and parsed.phase != Phase.FINISHED: return null
	return parsed
