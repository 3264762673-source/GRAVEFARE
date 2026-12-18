## Internal. Detached server-issued audience binding for one chat activation: which room, run, world and map the player is in, with epochs that change with each audience. Not a client authorization claim.
class_name ChatContext
extends RefCounted

## Identifier of the server runtime that issued this binding; target of [constant ChatScope.SERVER].
var runtime_id := ""
## Identifier of this binding; commands carry it so the server can reject stale ones.
var lease := ""
## Increases whenever the audience set changes; older revisions are ignored.
var revision := 0
## Current room audience; empty when the player is in no room.
var room_id := ""
## Current run audience; empty when there is none (requires a room).
var run_id := ""
## Current World audience; empty when unavailable.
var world_id := ""
## Current map audience; empty when unavailable.
var map_id := ""
## Changes when [member world_id] changes.
var world_epoch := 0
## Changes when [member map_id] changes.
var map_epoch := 0
## Changes when [member room_id] changes.
var room_epoch := 0
## Changes when [member run_id] changes.
var run_epoch := 0
## True if the server can answer history requests for this binding.
var history_supported := false

## Returns the audience ID for [param scope]; empty if there is none.
func target(scope: int) -> String:
	match scope:
		ChatScope.SERVER: return runtime_id
		ChatScope.ROOM: return room_id
		ChatScope.RUN: return run_id
		ChatScope.WORLD: return world_id
		ChatScope.MAP: return map_id
	return ""

## Returns the epoch of [param scope]; 0 for [constant ChatScope.SERVER] and unknown scopes.
func epoch(scope: int) -> int:
	match scope:
		ChatScope.ROOM: return room_epoch
		ChatScope.RUN: return run_epoch
		ChatScope.WORLD: return world_epoch
		ChatScope.MAP: return map_epoch
	return 0

## Serializes to a plain Dictionary.
func to_wire() -> Dictionary:
	return {"runtime_id": runtime_id, "lease": lease, "revision": revision, "room_id": room_id,
		"run_id": run_id, "room_epoch": room_epoch, "run_epoch": run_epoch, "world_id": world_id, "map_id": map_id, "world_epoch": world_epoch, "map_epoch": map_epoch, "history_supported": history_supported}

## Validates and parses a wire value. Returns [code]null[/code] if it is malformed.
static func from_wire(value: Variant) -> ChatContext:
	if not value is Dictionary or not ChatScope.identifier(value.get("runtime_id")) or not ChatScope.identifier(value.get("lease")): return null
	for key: String in ["revision", "room_epoch", "run_epoch"]:
		if not value.get(key) is int or value[key] < 0: return null
	for key: String in ["room_id", "run_id"]:
		if not value.get(key) is String or (not value[key].is_empty() and not ChatScope.identifier(value[key])): return null
	if not value.run_id.is_empty() and value.room_id.is_empty(): return null
	for key: String in ["world_id", "map_id"]:
		if not value.get(key, "") is String or (not value.get(key, "").is_empty() and not ChatScope.identifier(value[key])): return null
	for key: String in ["world_epoch", "map_epoch"]:
		if not value.get(key, 0) is int or value.get(key, 0) < 0: return null
	if not value.get("history_supported", false) is bool: return null
	var context := ChatContext.new()
	context.history_supported = value.get("history_supported", false)
	context.world_id = value.get("world_id", "")
	context.map_id = value.get("map_id", "")
	context.world_epoch = value.get("world_epoch", 0)
	context.map_epoch = value.get("map_epoch", 0)
	context.runtime_id = value.runtime_id
	context.lease = value.lease
	context.revision = value.revision
	context.room_id = value.room_id
	context.run_id = value.run_id
	context.room_epoch = value.room_epoch
	context.run_epoch = value.run_epoch
	return context

## Returns an independent copy.
func copy() -> ChatContext:
	return from_wire(to_wire())
