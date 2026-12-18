extends RefCounted

const PlayerIdentity := preload("res://addons/gamewave_sdk/platform/contracts/common/game_player_identity.gd")

const Fields := preload("res://addons/gamewave_sdk/platform/contracts/common/wire_fields.gd")

## Existing authenticated session reads, with no new matching endpoint. A durable
## terminal result can recover a lost RPC; nonterminal backend phases never decide
## the local whole-game start. This query has no runtime identity: its result
## must be bound to an already observed Match snapshot before client publication.
static func terminal(value: Variant, session_id: String) -> SdkMatchResult:
	if not value is Dictionary or not PlayerIdentity.valid_protocol(value) or value.get("id") != session_id or not Fields.strings(value, ["id", "state"], ["id", "state"]): return _invalid()
	if value.state not in ["Creating", "Connecting", "CONNECTABLE", "ACTIVE", "COMPLETED", "ABORTED"]: return _invalid()
	if value.state not in ["COMPLETED", "ABORTED"]: return SdkMatchResult.new()
	if not value.get("roster") is Array or value.roster.is_empty() or value.roster.size() > 64 or not Fields.unsigned(value.get("revision"), 1): return _invalid()
	var info := MatchReceipt.new()
	info.id = session_id
	info.revision = int(value.revision)
	var seen: Dictionary[String, bool] = {}
	if not PlayerIdentity.valid_protocol(value): return _invalid()
	for member: Variant in value.roster:
		var exposed := PlayerIdentity.decode(member, value.has("player_identity_protocol"))
		if exposed == null: return _invalid()
		member = member.merged(exposed.fields(), true)
		if not member is Dictionary or not Fields.strings(member, ["user_id", "client_instance_id", "display_name", "participant_id"], ["user_id", "client_instance_id"]): return _invalid()
		var player := MatchPlayer.new()
		player.id = member.get("participant_id", MatchPlayer.identity(session_id, member.user_id, member.client_instance_id))
		if player.id.is_empty() or seen.has(player.id): return _invalid()
		seen[player.id] = true
		player.display_name = member.get("display_name", "")
		info.players.append(player)
	if value.state == "ABORTED":
		if value.has("abort_reason") and not value.abort_reason is String: return _invalid()
		info.phase = MatchReceipt.Phase.CANCELLED
		info.outcome = MatchOutcome.new("cancelled", value.get("abort_reason", "Match cancelled"))
	else:
		if not value.get("result") is Dictionary or not Fields.strings(value.result, ["result_id", "end_reason"], ["result_id", "end_reason"]): return _invalid()
		info.outcome = MatchOutcome.from_wire(value.result.get("result_payload"))
		if info.outcome == null or value.result.end_reason != info.outcome.reason: return _invalid()
		info.phase = MatchReceipt.Phase.FINISHED
		info.result_confirmed = true
		var requested: Variant = info.outcome.details.get("persistence_requested", false)
		if not requested is bool: return _invalid()
		info.persistence_requested = requested
		var summary: Variant = info.outcome.details.get("storage_save")
		if summary != null:
			if not summary is Dictionary or summary.get("status") not in ["confirmed", "failed", "unknown"]: return _invalid()
			info.persistence_status = summary.status
		else:
			info.persistence_status = "unknown"
	return SdkMatchResult.new(info)

static func _invalid() -> SdkMatchResult:
	return SdkMatchResult.failure("MATCH_RESULT_INVALID", "Invalid terminal match response", 502)
