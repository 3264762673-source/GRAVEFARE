class_name WorldSnapshot
extends RefCounted

const PlayerIdentity := preload("res://addons/gamewave_sdk/platform/contracts/common/game_player_identity.gd")
var player_identity_protocol: String = ""

const Fields := preload("res://addons/gamewave_sdk/platform/contracts/common/wire_fields.gd")
const STRING_FIELDS := ["world_instance_id", "world_shard_id", "world_definition_id", "game_id", "release_id", "allocation_status",
	"runtime_state", "runtime_id", "operation", "failure_reason", "completion_outcome", "observed_at", "runtime_lease_expires_at"]
var world_instance_id := ""
var assigned_maps: Array[String] = []
var world_shard_id: String = ""
var world_definition_id: String = ""
var game_id: String = ""
var release_id: String = ""
var allocation_status: String = ""
var runtime_state: String = ""
var runtime_id: String = ""
var operation: String = ""
var failure_reason: String = ""
var completion_outcome: String = ""
var observed_at: String = ""
var runtime_lease_expires_at: String = ""
var revision: int = 0
var runtime_epoch: int = 0
var runtime_ready: bool = false
var maps: Array[String] = []
var members: Dictionary[String, WorldMember] = {}
## Explicit backend attestations for clients accepted by this World generation.
var client_compatibility: Array[WorldClientCompatibility] = []
## Active Transfer selected by MPS for a full-process world_resume.
var resume_transfer: WorldTransferSnapshot

## Decode the public projection, never the backend's internal allocation/grants.
static func from_wire(value: Variant) -> WorldSnapshot:
	if not value is Dictionary or not Fields.strings(value, STRING_FIELDS, ["world_shard_id"]): return null
	if not Fields.unsigned(value.get("revision", 0)) or not Fields.unsigned(value.get("runtime_epoch", 0)): return null
	if value.has("runtime_ready") and not value.runtime_ready is bool: return null
	if value.has("maps") and not value.maps is Array: return null
	if value.has("members") and not value.members is Dictionary: return null
	if not PlayerIdentity.valid_protocol(value): return null
	var snapshot := WorldSnapshot.new()
	snapshot.player_identity_protocol = value.get("player_identity_protocol", "")
	for field: String in STRING_FIELDS: snapshot.set(field, value.get(field, ""))
	snapshot.revision = int(value.get("revision", 0))
	snapshot.runtime_epoch = int(value.get("runtime_epoch", 0))
	snapshot.runtime_ready = value.get("runtime_ready", false)
	for map: Variant in value.get("maps", []):
		if not map is String or map.is_empty(): return null
		snapshot.maps.append(map)
	if value.has("assigned_maps") and not value.assigned_maps is Array: return null
	for map: Variant in value.get("assigned_maps", []):
		if not map is String or map.is_empty() or map in snapshot.assigned_maps or map not in snapshot.maps: return null
		snapshot.assigned_maps.append(map)
	for key: Variant in value.get("members", {}):
		if not key is String or key.is_empty(): return null
		var member := WorldMember.from_wire(value.members[key], value.has("player_identity_protocol"))
		if member == null: return null
		snapshot.members[key] = member
	if value.has("client_compatibility") and (not value.client_compatibility is Array or value.client_compatibility.size() > 128): return null
	for raw: Variant in value.get("client_compatibility", []):
		var proof := WorldClientCompatibility.from_wire(raw)
		if proof == null or not proof.matches(snapshot.game_id, proof.client_release_id, snapshot.release_id, snapshot.world_shard_id, snapshot.runtime_epoch): return null
		snapshot.client_compatibility.append(proof)
	if value.has("resume_transfer"):
		snapshot.resume_transfer = WorldTransferSnapshot.from_wire(value.resume_transfer)
		if snapshot.resume_transfer == null: return null
	return snapshot

func to_wire() -> Dictionary:
	var wire := {"assigned_maps": assigned_maps.duplicate(),"revision": revision, "runtime_epoch": runtime_epoch, "runtime_ready": runtime_ready, "maps": maps.duplicate(), "members": {}}
	for field: String in STRING_FIELDS:
		var value: String = get(field)
		if not value.is_empty(): wire[field] = value
	for key: String in members: wire.members[key] = members[key].to_wire()
	if not client_compatibility.is_empty(): wire["client_compatibility"] = client_compatibility.map(func(proof: WorldClientCompatibility) -> Dictionary: return proof.to_wire())
	if resume_transfer != null: wire["resume_transfer"] = resume_transfer._wire.duplicate(true)
	if not player_identity_protocol.is_empty(): wire["player_identity_protocol"] = player_identity_protocol
	return wire

func copy() -> WorldSnapshot:
	return from_wire(to_wire())

## Exact release remains the default; diagnostics alone never authorize a mismatch.
func accepts_client(client: String) -> bool:
	if release_id == client: return true
	for proof: WorldClientCompatibility in client_compatibility:
		if proof.matches(game_id, client, release_id, world_shard_id, runtime_epoch): return true
	return false
