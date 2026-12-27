## Identifies the World (game, release and World shard) a player enters or transfers to. Used by the host entry flow and by [method SessionServer.teleport_players]; server and client side.
class_name WorldEntryTarget
extends RefCounted

## Whether the World routes players between server-assigned maps; copied from the host selection or lobby profile and sent on entry when [code]true[/code].
var map_routing := false
## Authenticated predecessor identities of this account save. Resolver-only;
## never serialized into a caller-supplied selection or admission command.
var upgrade_source_worlds: Array[String] = []
# Internal marker set by read-only prefetch so formal entry runs save upgrade.
var _player_upgrade_required := false
## Destination map for a map-routed transfer; when non-empty it is sent as [code]target_map_id[/code] in the transfer request.
var target_map_id := ""
## Map the player is leaving, sent together with [member target_map_id].
var source_map_id := ""
## Game the World belongs to.
var game_id: String
## Release of the game the World was created for.
var release_id: String
## Identifier of the persistent World shard; empty in a transfer target selects or creates a public World.
var world_shard_id: String
## Runtime epoch the host expects for this World; sent only when greater than zero.
var expected_runtime_epoch := 0
## Whether entry may wake a dormant World runtime; sent only when [code]true[/code].
var wake_if_dormant := false
## Bounded game-owned scene/spawn hints for World transfer only (for example
## `{"scene": "ruins"}`). Never put credentials or rewards here. These values
## are not account, storage, reward, or authorization material.
var data: Dictionary = {}

## Creates a target for [param game], [param release] and [param shard].
func _init(game: String = "", release: String = "", shard: String = "") -> void:
	game_id = game
	release_id = release
	world_shard_id = shard

## New games have a release-independent identity. A persistent backend may
## return an adopted legacy identity instead; always prefer its profile field.
static func default_for(game: String, release: String) -> WorldEntryTarget:
	if game.strip_edges().is_empty() or release.strip_edges().is_empty(): return null
	return WorldEntryTarget.new(game, release, "default-" + JSON.stringify([game]).sha256_text())

## Compatibility only for a backend without persistent World identity support.
static func legacy_default_for(game: String, release: String) -> WorldEntryTarget:
	if game.strip_edges().is_empty() or release.strip_edges().is_empty(): return null
	return WorldEntryTarget.new(game, release, "default-" + JSON.stringify([game, release]).sha256_text())

## Returns a deep copy.
func copy() -> WorldEntryTarget:
	var result := WorldEntryTarget.new(game_id, release_id, world_shard_id)
	result.expected_runtime_epoch = expected_runtime_epoch
	result.wake_if_dormant = wake_if_dormant
	result.map_routing = map_routing
	result.upgrade_source_worlds = upgrade_source_worlds.duplicate()
	result._player_upgrade_required = _player_upgrade_required
	result.target_map_id = target_map_id
	result.source_map_id = source_map_id
	result.data = data.duplicate(true)
	return result

## Serializes the identity fields to a Dictionary; [member expected_runtime_epoch], [member wake_if_dormant] and [member map_routing] appear only when set. [member data] is not included.
func to_wire() -> Dictionary:
	var wire := {"game_id": game_id, "release_id": release_id, "world_shard_id": world_shard_id}
	if expected_runtime_epoch > 0: wire["expected_runtime_epoch"] = expected_runtime_epoch
	if wake_if_dormant: wire["wake_if_dormant"] = true
	if map_routing: wire["map_routing"] = true
	return wire

## Decode a complete host selection. Epoch zero/absence is never a default-entry
## request except for map-routed instance resumption (`map_routing == true`
## without `wake_if_dormant`); JSON numbers must be exact safe integers.
static func from_selection(value: Dictionary) -> WorldEntryTarget:
	for key in ["game_id", "release_id", "world_shard_id"]:
		if not value.get(key) is String or str(value[key]).strip_edges().is_empty(): return null
	if value.has("wake_if_dormant") and not value.wake_if_dormant is bool: return null
	var wake: bool = value.get("wake_if_dormant", false)
	if value.has("map_routing") and not value.map_routing is bool: return null
	var routed: bool = value.get("map_routing", false)
	var epoch: Variant = value.get("expected_runtime_epoch")
	var min_epoch := 0 if routed and not wake else 1
	if routed and not wake and not value.has("expected_runtime_epoch"):
		epoch = 0
	if not (epoch is int or epoch is float): return null
	if not is_finite(float(epoch)) or epoch < min_epoch or epoch > 9007199254740991 or float(epoch) != floor(float(epoch)): return null
	var target := WorldEntryTarget.new(value.game_id, value.release_id, value.world_shard_id)
	target.expected_runtime_epoch = int(epoch)
	target.wake_if_dormant = wake
	target.map_routing = routed
	return target
