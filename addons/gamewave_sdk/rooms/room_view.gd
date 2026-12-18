## Detached, member-visible state of a room (client and server); not the authoritative membership owner.
class_name RoomView
extends RefCounted

## Room progress: [code]OPEN[/code] accepts joins and ready changes; [code]QUEUED[/code] is waiting in matchmaking; [code]STARTING[/code] and [code]ACTIVE[/code] have a run; [code]CLOSED[/code] is finished.
enum Phase {
	## Members can join, leave and mark Ready.
	OPEN,
	## The group holds a matchmaking ticket.
	QUEUED,
	## A run was launched and is preparing.
	STARTING,
	## The run is running, or it ran and its members are returning.
	ACTIVE,
	## The room was closed and removed.
	CLOSED,
}
## Room identifier.
var id := ""
## Game mode.
var mode := ""
## Number of seats.
var capacity := 0
## Current phase.
var phase: Phase = Phase.OPEN
## Increases when the room changes; commands that depend on state carry it.
var revision := 0
## [member RoomMember.id] of the host.
var host_id := ""
## Current members.
var members: Array[RoomMember] = []
## Bounded plain game data attached at creation.
var data: Dictionary = {}

## Serializes to a plain Dictionary.
func to_wire() -> Dictionary:
	var people: Array = []
	for member: RoomMember in members: people.append(member.to_wire())
	return {"id": id, "mode": mode, "capacity": capacity, "phase": phase, "revision": revision,
		"host_id": host_id, "members": people, "data": data.duplicate(true)}

## Validates and parses a wire value. Returns [code]null[/code] if it is malformed.
static func from_wire(value: Variant) -> RoomView:
	if not value is Dictionary or not RoomWire.identifier(value.get("id")) \
			or not value.get("mode") is String or value.mode.is_empty() or value.mode.length() > 64 \
			or not value.get("capacity") is int or value.capacity < 1 or value.capacity > 64 \
			or not value.get("phase") is int or value.phase < Phase.OPEN or value.phase > Phase.CLOSED \
			or not value.get("revision") is int or value.revision < 0 \
			or not value.get("host_id") is String or not value.get("members") is Array \
			or value.members.size() > value.capacity or not value.get("data") is Dictionary or not RoomWire.safe(value.data): return null
	var view := RoomView.new()
	view.id = value.id
	view.mode = value.mode
	view.capacity = value.capacity
	view.phase = value.phase
	view.revision = value.revision
	view.host_id = value.host_id
	view.data = value.data.duplicate(true)
	var seen := {}
	for raw: Variant in value.members:
		var member := RoomMember.from_wire(raw)
		if member == null or seen.has(member.id): return null
		seen[member.id] = true
		view.members.append(member)
	if not view.members.is_empty() and not seen.has(view.host_id): return null
	return view

## Returns an independent copy.
func copy() -> RoomView:
	return from_wire(to_wire())
