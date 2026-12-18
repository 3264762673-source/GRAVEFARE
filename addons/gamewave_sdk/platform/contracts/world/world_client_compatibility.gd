## Backend-attested compatibility for one client and immutable World generation.
class_name WorldClientCompatibility
extends RefCounted

## Bound game identity.
var game_id := ""
## Loaded client artifact identity.
var client_release_id := ""
## Actual server artifact identity.
var runtime_release_id := ""
## Physical World identity.
var world_shard_id := ""
## Actual server epoch.
var runtime_epoch := 0
## Publisher RPC and state contract digest, verified by the backend.
var contract := ""

## Reject incomplete or malformed attestations before publishing them.
static func from_wire(value: Variant) -> WorldClientCompatibility:
	if not value is Dictionary or value.get("protocol_version") != 1: return null
	var result := WorldClientCompatibility.new()
	for field: String in ["game_id", "client_release_id", "runtime_release_id", "world_shard_id", "contract"]:
		if not value.get(field) is String or value[field].is_empty(): return null
		result.set(field, value[field])
	if not value.get("runtime_epoch") is float and not value.get("runtime_epoch") is int: return null
	if float(value.runtime_epoch) != floor(float(value.runtime_epoch)) or value.runtime_epoch <= 0: return null
	if RegEx.create_from_string("^sha256:[0-9a-f]{64}$").search(result.contract) == null: return null
	result.runtime_epoch = int(value.runtime_epoch)
	return result

## Accept only the loaded client and this exact World generation.
func matches(game: String, client: String, runtime: String, world: String, epoch: int) -> bool:
	return game_id == game and client_release_id == client and runtime_release_id == runtime and world_shard_id == world and runtime_epoch == epoch

## Detached wire representation for public snapshot copies.
func to_wire() -> Dictionary:
	return {"protocol_version": 1, "game_id": game_id, "client_release_id": client_release_id, "runtime_release_id": runtime_release_id, "world_shard_id": world_shard_id, "runtime_epoch": runtime_epoch, "contract": contract}
