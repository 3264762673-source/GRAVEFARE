## MPS-owned checkpoint handoff decision for one World admission.
class_name CheckpointHandoff
extends RefCounted

## Transfer whose sidecar may be touched; empty only for [constant ACTION_NONE].
var transfer_id := ""
## One of NONE, PREPARE, PROMOTE or DISCARD.
var action := "NONE"
## World shard authorized by MPS for this admission.
var authority_world_shard_id := ""

const ACTION_NONE := "NONE"
const ACTION_PREPARE := "PREPARE"
const ACTION_PROMOTE := "PROMOTE"
const ACTION_DISCARD := "DISCARD"
const ACTIONS := [ACTION_NONE, ACTION_PREPARE, ACTION_PROMOTE, ACTION_DISCARD]

## Decodes a strict handoff proof, or returns null.
static func from_wire(value: Variant) -> CheckpointHandoff:
	if not value is Dictionary or value.size() != 3:
		return null
	for field: String in ["transfer_id", "action", "authority_world_shard_id"]:
		if not value.get(field) is String:
			return null
	if value.action not in ACTIONS or value.authority_world_shard_id.is_empty():
		return null
	if value.action == ACTION_NONE:
		if not value.transfer_id.is_empty(): return null
	elif value.transfer_id.is_empty():
		return null
	var result := CheckpointHandoff.new()
	result.transfer_id = value.transfer_id
	result.action = value.action
	result.authority_world_shard_id = value.authority_world_shard_id
	return result

## Serializes this proof for admission boundaries.
func to_wire() -> Dictionary:
	return {"transfer_id": transfer_id, "action": action,
		"authority_world_shard_id": authority_world_shard_id}
