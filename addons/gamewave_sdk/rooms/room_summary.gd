## Directory projection of a public room (see [member RoomResult.rooms]); intentionally excludes member identities and private data.
class_name RoomSummary
extends RefCounted

## Room identifier.
var id := ""
## Game mode.
var mode := ""
## Current number of members.
var count := 0
## Number of seats.
var capacity := 0
## Room phase, a [enum RoomView.Phase] value.
var phase := RoomView.Phase.OPEN

## Serializes to a plain Dictionary.
func to_wire() -> Dictionary:
	return {"id": id, "mode": mode, "count": count, "capacity": capacity, "phase": phase}

## Validates and parses a wire value. Returns [code]null[/code] if it is malformed.
static func from_wire(value: Variant) -> RoomSummary:
	if not value is Dictionary or not RoomWire.identifier(value.get("id")) or not value.get("mode") is String \
			or value.mode.is_empty() or value.mode.length() > 64 or not value.get("count") is int \
			or not value.get("capacity") is int or value.capacity < 1 or value.capacity > 64 \
			or value.count < 0 or value.count > value.capacity or not value.get("phase") is int \
			or value.phase < 0 or value.phase > RoomView.Phase.CLOSED: return null
	var item := RoomSummary.new()
	item.id = value.id
	item.mode = value.mode
	item.count = value.count
	item.capacity = value.capacity
	item.phase = value.phase
	return item
