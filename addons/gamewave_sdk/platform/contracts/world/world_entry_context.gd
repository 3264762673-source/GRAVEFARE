## Admission-owned provenance, never a player-provided permission or save file.
## Read it as `player.entry_context`; never parse an assignment, ticket or
## backend Visit state in game code. `kind` is `direct`, `transfer` or
## `transfer_return`; a returning player gets a fresh GamePlayer. In a map-routed
## World `assigned_maps` lists the maps this server opens and `map_id` the
## requested destination (entries outside `assigned_maps` are rejected).
class_name WorldEntryContext
extends RefCounted
## Identifier of the World instance the player entered.
var world_instance_id := ""
## Requested destination map in a map-routed World, or empty. When set, always one of [member assigned_maps].
var map_id := ""
## Maps this server opens in a map-routed World; empty otherwise.
var assigned_maps: Array[String] = []
## Transfer that established the committed MPS route; empty before any successful cross-shard transfer.
var location_transfer_id := ""
## Scope of MPS map authority. `shard` means [member map_id] may lag a local move inside [member assigned_maps].
var map_authority := ""
## SDK checkpoint wire protocol selected by the release; zero keeps legacy v1/v2 behavior.
var checkpoint_protocol := 0
## MPS checkpoint decision; required for protocol 3 and absent for protocol 0.
var checkpoint_handoff: CheckpointHandoff
# Optional MPS read capability, independent of the checkpoint authority.
var _checkpoint_pair_read := false
## [code]direct[/code], [code]transfer[/code] (arrived from another World) or [code]transfer_return[/code] (coming back).
var kind := "direct"
## Identifier of the World transfer; empty for [code]direct[/code].
var transfer_id := ""
## World shard the player came from; empty for [code]direct[/code].
var source_world_shard_id := ""
## World shard the player entered.
var destination_world_shard_id := ""
## [member WorldEntryTarget.data] of the transfer (at most 4096 bytes of JSON); empty for [code]direct[/code].
var data: Dictionary = {}

## Validates and parses a wire value. Returns [code]null[/code] if it is malformed.
static func from_wire(value: Variant) -> WorldEntryContext:
	if not value is Dictionary: return null
	for field: String in ["kind", "transfer_id", "source_world_shard_id", "destination_world_shard_id"]:
		if not value.get(field) is String: return null
	if value.kind not in ["direct", "transfer", "transfer_return"] or value.destination_world_shard_id.is_empty() or not value.get("data") is Dictionary: return null
	if JSON.stringify(value.data).to_utf8_buffer().size() > 4096: return null
	if value.kind == "direct" and (not value.transfer_id.is_empty() or not value.source_world_shard_id.is_empty() or not value.data.is_empty()): return null
	if value.kind != "direct" and (value.transfer_id.is_empty() or value.source_world_shard_id.is_empty()): return null
	for field: String in ["world_instance_id", "map_id"]:
		if value.has(field) and not value[field] is String: return null
	for field: String in ["location_transfer_id", "map_authority"]:
		if value.has(field) and not value[field] is String: return null
	if value.has("checkpoint_protocol") and typeof(value.checkpoint_protocol) not in [TYPE_INT, TYPE_FLOAT]: return null
	if value.has("assigned_maps") and not value.assigned_maps is Array: return null
	var result := WorldEntryContext.new()
	result.world_instance_id = value.get("world_instance_id", "")
	result.map_id = value.get("map_id", "")
	result.location_transfer_id = value.get("location_transfer_id", "")
	result.map_authority = value.get("map_authority", "")
	result.checkpoint_protocol = int(value.get("checkpoint_protocol", 0))
	var pair_version: Variant = value.get("checkpoint_pair_version")
	result._checkpoint_pair_read = (pair_version is int or pair_version is float) and pair_version == 1 and result.checkpoint_protocol == 3
	if result.map_authority not in ["", "shard"] or result.checkpoint_protocol not in [0, 3]: return null
	if result.checkpoint_protocol == 3:
		result.checkpoint_handoff = CheckpointHandoff.from_wire(value.get("checkpoint_handoff"))
		if result.checkpoint_handoff == null or result.checkpoint_handoff.authority_world_shard_id != value.destination_world_shard_id: return null
	elif value.has("checkpoint_handoff"):
		return null
	for item: Variant in value.get("assigned_maps", []):
		if not item is String or item.is_empty() or item in result.assigned_maps: return null
		result.assigned_maps.append(item)
	if not result.map_id.is_empty() and result.map_id not in result.assigned_maps: return null
	result.kind = value.kind
	result.transfer_id = value.transfer_id
	result.source_world_shard_id = value.source_world_shard_id
	result.destination_world_shard_id = value.destination_world_shard_id
	result.data = value.data.duplicate(true)
	return result

## Returns an independent copy.
func copy() -> WorldEntryContext:
	return from_wire(to_wire())

## Serializes to a plain Dictionary.
func to_wire() -> Dictionary:
	var wire := {"world_instance_id": world_instance_id, "map_id": map_id, "assigned_maps": assigned_maps.duplicate(),
		"location_transfer_id": location_transfer_id, "map_authority": map_authority,
		"checkpoint_protocol": checkpoint_protocol, "kind": kind, "transfer_id": transfer_id,
		"source_world_shard_id": source_world_shard_id, "destination_world_shard_id": destination_world_shard_id,
		"data": data.duplicate(true)}
	if checkpoint_handoff != null: wire["checkpoint_handoff"] = checkpoint_handoff.to_wire()
	if _checkpoint_pair_read: wire["checkpoint_pair_version"] = 1
	return wire
