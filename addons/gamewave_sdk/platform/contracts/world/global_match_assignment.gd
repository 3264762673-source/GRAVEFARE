class_name GlobalMatchAssignment
extends RefCounted

const PlayerIdentity := preload("res://addons/gamewave_sdk/platform/contracts/common/game_player_identity.gd")
## Validated game identity; undeclared legacy records have declared=false.
var identity: PlayerIdentity.Record

const ACTIONS := ["TRANSFER"]
const Fields := preload("res://addons/gamewave_sdk/platform/contracts/common/wire_fields.gd")
var id := ""
var formation_id := ""
var ticket_id := ""
var user_id := ""
var source_visit_id := ""
var source_binding: RuntimeBinding
var target_world_id := ""
var expected_target_runtime_epoch := 0
var queue_key := ""
var minimum_players := 0
var capacity := 0
var action := ""
## Server-created transfer for this roster seat. The source Runtime adopts it
## instead of creating a second transfer to the same private RoomRun.
var transfer: WorldTransferSnapshot
var deadline_unix_ms := 0

static func from_wire(value: Variant) -> GlobalMatchAssignment:
	var exposed := PlayerIdentity.decode(value)
	if exposed == null: return null
	value = value.merged(exposed.fields(), true)
	if not value is Dictionary: return null
	for field: String in ["assignment_id", "formation_id", "ticket_id", "user_id", "source_visit_id", "target_world_id", "queue_key", "action"]:
		if not value.get(field) is String or str(value[field]).is_empty(): return null
	var binding := RuntimeBinding.from_wire(value.get("source_binding"))
	if binding == null or value.action not in ACTIONS: return null
	for field: String in ["expected_target_runtime_epoch", "minimum_players", "capacity", "deadline_unix_ms"]:
		if not Fields.integer(value.get(field)) or int(value[field]) < 1: return null
	if int(value.minimum_players) > int(value.capacity): return null
	var transfer := WorldTransferSnapshot.from_wire(value.get("transfer"))
	if transfer == null: return null
	var result := GlobalMatchAssignment.new()
	result.identity = exposed
	result.id = value.assignment_id
	result.formation_id = value.formation_id
	result.ticket_id = value.ticket_id
	result.user_id = value.user_id
	result.source_visit_id = value.source_visit_id
	result.source_binding = binding
	result.target_world_id = value.target_world_id
	result.expected_target_runtime_epoch = value.expected_target_runtime_epoch
	result.queue_key = value.queue_key
	result.minimum_players = value.minimum_players
	result.capacity = value.capacity
	result.action = value.action
	result.transfer = transfer
	result.deadline_unix_ms = value.deadline_unix_ms
	return result

func copy() -> GlobalMatchAssignment:
	return from_wire(to_wire())

func to_wire() -> Dictionary:
	var value := {"assignment_id": id, "formation_id": formation_id, "ticket_id": ticket_id,
		"user_id": user_id, "source_visit_id": source_visit_id, "source_binding": source_binding.to_wire(),
		"target_world_id": target_world_id, "expected_target_runtime_epoch": expected_target_runtime_epoch,
		"queue_key": queue_key, "minimum_players": minimum_players, "capacity": capacity,
		"action": action, "transfer": transfer.to_wire(), "deadline_unix_ms": deadline_unix_ms}
	if identity != null: value.merge(identity.fields(), true)
	return value
