## Frozen gameplay launch facts shared by local and dedicated execution. Read it from [member RoomRun.plan].
class_name RoomLaunchPlan
extends RefCounted

var _run: RoomRunView
var _instance := ""
var _room_revision := 0
var _data: Dictionary = {}
var _game_id := ""
var _release_id := ""
var _deadline_ms := 0
var _parent_shard_id := ""
## Provenance, not a Storage namespace or permission. Empty for local runs.
##
## Parent linkage does not grant access to the parent's World KV namespace; long-term progress belongs under account keys, not under the ephemeral child's World prefix. Available during [method RoomGame.prepare], before the server listens. [code]server.context()[/code] exposes [code]world_shard_id[/code] and, on an opted-in server, [code]shard_purpose[/code], [code]parent_shard_id[/code] and [code]room_run_id[/code].
var parent_shard_id: String:
	get: return _parent_shard_id
## Game identifier of the server context, or empty.
var game_id: String:
	get: return _game_id
## Release identifier of the server runtime, or empty.
var release_id: String:
	get: return _release_id
## Preparation deadline as an engine tick time in milliseconds ([method Time.get_ticks_msec]).
var deadline_ms: int:
	get: return _deadline_ms
## Run identifier.
var id: String:
	get: return _run.id
## Instance identifier of the [RoomService] that created the run.
var runtime_instance: String:
	get: return _instance
## Revision of the room when the run was created.
var room_revision: int:
	get: return _room_revision
## Returns a detached copy of the run view as launched.
func view() -> RoomRunView:
	return _run.copy()
## Returns a deep copy of the room data frozen at launch.
func data() -> Dictionary:
	return _data.duplicate(true)
