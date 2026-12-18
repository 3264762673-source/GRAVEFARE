class_name RoomRunAssignment
extends RefCounted

const PlayerIdentity := preload("res://addons/gamewave_sdk/platform/contracts/common/game_player_identity.gd")

## Internal, authenticated runtime bootstrap. Never publish account IDs to peers.
const Fields := preload("res://addons/gamewave_sdk/platform/contracts/common/wire_fields.gd")

class Seat extends RefCounted:
	var account := ""
	var member_id := ""
	var source_visit_id := ""
	var display_name := ""
	var team := 0
	var transfer_id := ""
	var return_transfer_id := ""
	var released := false

var world_shard_id := ""
var parent_shard_id := ""
var purpose := ""
var runtime_epoch := 0
var revision := 0
var server_time := 0
var run_id := ""
var room_id := ""
var mode := ""
var target_map_id := ""
var state := ""
var started := false
var reason := ""
var start_deadline := 0
var deadline := 0
var source: RuntimeBinding
var data: Dictionary = {}
var outcome: Dictionary = {}
var seats: Array[Seat] = []
var transfers: Array[WorldTransferSnapshot] = []

static func decode(value: Variant, required: bool = false) -> RoomRunAssignment:
	if not value is Dictionary or value.get("protocol") != 1 or not PlayerIdentity.valid_protocol(value): return null
	for key: String in ["world_shard_id", "parent_shard_id", "purpose"]:
		if not value.get(key) is String: return null
	if value.world_shard_id.is_empty() or value.purpose not in ["WORLD", "ROOM_RUN"]: return null
	for key: String in ["runtime_epoch", "revision"]:
		if not Fields.unsigned(value.get(key), 1): return null
	var result := RoomRunAssignment.new()
	result.world_shard_id = value.world_shard_id
	result.parent_shard_id = value.parent_shard_id
	result.purpose = value.purpose
	result.runtime_epoch = int(value.runtime_epoch)
	result.revision = int(value.revision)
	result.server_time = _utc(value.get("server_time"))
	if result.server_time <= 0: return null
	if result.purpose == "WORLD": return result if value.get("run") == null else null
	var run: Variant = value.get("run")
	if not run is Dictionary or result.parent_shard_id.is_empty(): return null
	for key: String in ["run_id", "room_id", "mode", "state", "reason"]:
		if not run.get(key) is String: return null
	if run.run_id.is_empty() or run.room_id.is_empty() or run.mode.is_empty() or run.state not in ["PREPARING", "RUNNING", "RETURNING", "CLOSED"]: return null
	if not run.get("started") is bool or run.state == "RUNNING" and not run.started: return null
	if not run.get("data") is Dictionary or not run.get("seats") is Array or run.seats.is_empty() or run.seats.size() > 64: return null
	if run.has("target_map_id") and not run.target_map_id is String: return null
	result.target_map_id = run.get("target_map_id", "")
	result.run_id = run.run_id
	result.room_id = run.room_id
	result.mode = run.mode
	result.state = run.state
	result.started = run.started
	result.reason = run.reason
	result.data = run.data.duplicate(true)
	result.source = RuntimeBinding.from_wire(run.get("source_binding"))
	result.start_deadline = _utc(run.get("start_deadline"))
	result.deadline = _utc(run.get("deadline"))
	if result.source == null or (result.source.game_session_id != "world:" + result.parent_shard_id and result.target_map_id.is_empty()) or result.start_deadline <= 0 or result.deadline < result.start_deadline: return null
	if run.has("outcome"):
		if not run.outcome is Dictionary: return null
		result.outcome = run.outcome.duplicate(true)
	var seen := {}
	for raw: Variant in run.seats:
		var exposed := PlayerIdentity.decode(raw, required or value.has("player_identity_protocol"))
		if exposed == null: return null
		raw = raw.merged(exposed.fields(), true)
		for key: String in ["user_id", "member_id", "source_visit_id", "transfer_id"]:
			if not raw.get(key) is String or raw[key].is_empty(): return null
		if seen.has(raw.user_id) or seen.has("member:" + raw.member_id): return null
		if not Fields.unsigned(raw.get("team")) or raw.team > 64 or not raw.get("released") is bool: return null
		if raw.has("display_name") and not raw.display_name is String: return null
		if raw.has("return_transfer_id") and not raw.return_transfer_id is String: return null
		seen[raw.user_id] = true
		seen["member:" + raw.member_id] = true
		var seat := Seat.new()
		seat.account = raw.user_id
		seat.member_id = raw.member_id
		seat.source_visit_id = raw.source_visit_id
		seat.transfer_id = raw.transfer_id
		seat.return_transfer_id = raw.get("return_transfer_id", "")
		seat.display_name = raw.get("display_name", "")
		seat.team = int(raw.team)
		seat.released = raw.released
		result.seats.append(seat)
	if not value.get("transfers") is Array: return null
	for raw: Variant in value.transfers:
		var transfer := WorldTransferSnapshot.from_wire(raw)
		if transfer == null: return null
		result.transfers.append(transfer)
	return result

static func _utc(value: Variant) -> int:
	return WorldTransferSnapshot.timestamp_ms(value)
