## Detached view of a room run (client and server), including frozen members and the outcome once ending.
class_name RoomRunView
extends RefCounted

## Run progress. The outcome is present from [code]ENDING[/code] onward.
enum Phase {
	## The run was created; its map is opening and members are moving in and loading.
	PREPARING,
	## [method RoomGame.start] was called; gameplay input is accepted.
	RUNNING,
	## The run has an outcome and members are returning.
	ENDING,
	## Ended: normally after every member returned, or on the lobby once a dedicated run launched (reason [code]launched[/code]). [code]current_run[/code] never shows it; it is cleared on return.
	FINISHED,
	## Ended by the SDK (for example [code]map_transfer_failed[/code] or [code]prepare_timeout[/code]); [member outcome] holds the reason. [code]current_run[/code] never shows it; after a failed dedicated launch, [signal RoomClient.return_completed] carries it in [code]result.run[/code].
	ABORTED,
}
## Run identifier.
var id := ""
## Identifier of the owning room.
var room_id := ""
## Map that hosts the run.
var map_id := ""
## Content key of the run scene (the room mode).
var scene_key := ""
## Current phase.
var phase: Phase = Phase.PREPARING
## Members frozen at start, with their team IDs.
var members: Array[RoomMember] = []
## Result of the run, or [code]null[/code] before [code]ENDING[/code].
var outcome: RoomOutcome

## Serializes to a plain Dictionary.
func to_wire() -> Dictionary:
	var people: Array = []
	for member: RoomMember in members: people.append(member.to_wire())
	return {"id": id, "room_id": room_id, "map_id": map_id, "scene_key": scene_key,
		"phase": phase, "members": people, "outcome": outcome.to_wire() if outcome != null else null}

## Validates and parses a wire value. Returns [code]null[/code] if it is malformed.
static func from_wire(value: Variant) -> RoomRunView:
	if not value is Dictionary or not RoomWire.identifier(value.get("id")) or not RoomWire.identifier(value.get("room_id")) \
			or not value.get("map_id") is String or not value.map_id.begins_with("room_") or value.map_id.length() != 29 or not value.map_id.substr(5).is_valid_hex_number() \
			or not value.get("scene_key") is String or value.scene_key.is_empty() or value.scene_key.length() > 64 \
			or not value.get("phase") is int or value.phase < Phase.PREPARING or value.phase > Phase.ABORTED \
			or not value.get("members") is Array or value.members.is_empty() or value.members.size() > 64: return null
	var view := RoomRunView.new()
	view.id = value.id
	view.room_id = value.room_id
	view.map_id = value.map_id
	view.scene_key = value.scene_key
	view.phase = value.phase
	var seen := {}
	for raw: Variant in value.members:
		var member := RoomMember.from_wire(raw)
		if member == null or seen.has(member.id): return null
		seen[member.id] = true
		view.members.append(member)
	if value.get("outcome") != null:
		view.outcome = RoomOutcome.from_wire(value.outcome)
		if view.outcome == null: return null
	if (view.phase >= Phase.ENDING) != (view.outcome != null): return null
	return view

## Returns an independent copy.
func copy() -> RoomRunView:
	return from_wire(to_wire())
