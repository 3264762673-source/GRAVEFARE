## Typed, detached session identity and event context, used by clients
## ([method GameSession.context], [signal GameSession.on_ready]) and by
## [method SessionServer.context]. Known fields have named properties; [member raw]
## preserves the extensible event snapshot. It authorizes nothing.
class_name GameSessionContext
extends RefCounted

## Identifier of the game this session is bound to.
var game_id := ""
## Platform-assigned identifier of the current session.
var session_id := ""
## Current persistent shard identity; empty for Match and unassigned local sessions.
## Games may opt into a Storage prefix. Storage never adds this automatically.
var world_shard_id := ""
## Authenticated server bootstrap; empty on clients and unmanaged sessions.
var shard_purpose := ""
## Stable save identity of the logical World this runtime belongs to; empty outside a World.
var world_instance_id := ""
## Maps this runtime serves, as published by the control plane; empty when none are assigned.
var assigned_maps: Array[String] = []
## Parent shard of a dedicated room-run shard; empty otherwise.
var parent_shard_id := ""
## Room run this runtime serves; empty outside a room-run shard.
var room_run_id := ""
## Player identity string carried by the event context (the exposed game player identity, or [code]local-peer-<peer id>[/code] for a local session without an account); empty when the event has none.
## It is not the peer ID that [signal GameSession.player_added] passes as its [code]player_id[/code] parameter: peer IDs are connection-local, this string is stable within the game and agrees with the server GamePlayer.id.
var player_id := ""
## Identifier of the connection attempt carried by the event context; empty when absent.
var connection_attempt_id := ""
## Identifier of the runtime carried by the event context; empty when absent.
var runtime_id := ""
## True when the client resumed an existing session instead of starting a new one.
var resumed := false
## Accepted public room settings, detached from SDK state.
var room_data: Dictionary = {}
## True only when the session carries a confirmed configuration record.
var room_data_available := false
## Copy of the original event snapshot Dictionary.
var raw: Dictionary = {}


## Build a context from an event Dictionary. Returns null if [param value] is not a
## Dictionary or a known field has the wrong type (for example a non-string [code]game_id[/code]).
static func from_wire(value: Variant) -> GameSessionContext:
	if not value is Dictionary or (value.has("game_id") and not value.game_id is String):
		return null
	var context := GameSessionContext.new()
	context.raw = value.duplicate(true)
	context.game_id = value.get("game_id", "")
	if value.has("room_data"):
		var settings: RefCounted = preload("res://addons/gamewave_sdk/platform/contracts/game_room/room_data.gd").decode(value.room_data)
		if settings == null or settings.status != "CONFIRMED": return null
		context.room_data_available = true
		context.room_data = settings.data.duplicate(true)
	context.session_id = str(value.get("game_session_id", value.get("session_id", "")))
	if context.session_id.begins_with("world:"):
		context.world_shard_id = context.session_id.trim_prefix("world:")
	for key: String in ["world_instance_id", "shard_purpose", "parent_shard_id", "room_run_id"]:
		if value.has(key) and not value[key] is String: return null
	if value.has("assigned_maps") and not value.assigned_maps is Array: return null
	context.world_instance_id = value.get("world_instance_id", "")
	for map: Variant in value.get("assigned_maps", []):
		if not map is String or map.is_empty() or context.assigned_maps.has(map): return null
		context.assigned_maps.append(map)
	context.shard_purpose = str(value.get("shard_purpose", ""))
	context.parent_shard_id = str(value.get("parent_shard_id", ""))
	context.room_run_id = str(value.get("room_run_id", ""))
	context.player_id = str(value.get("player_id", ""))
	context.connection_attempt_id = str(value.get("connection_attempt_id", ""))
	context.runtime_id = str(value.get("runtime_id", ""))
	context.resumed = bool(value.get("resumed", false))
	return context


## Return the original event snapshot, independent of subsequent typed-field edits.
func to_wire() -> Dictionary:
	return raw.duplicate(true)
