## Client request to create a room (see [method RoomClient.create]). A request, never authority over server mode or capacity policy.
class_name RoomSpec
extends RefCounted

## Game mode; the server accepts only its configured [member RoomRules.mode].
var mode := ""
## Requested number of seats.
##
## One account has one group or queue occupancy. Capacity is at most 64; premade rooms under team matching can have capacities from one to the team size.
var capacity := 4
## If true, the room appears in public listings.
var public := true
## Bounded plain game data attached to the room (see [method RoomWire.safe]).
##
## Keep it plain and small: at most 8192 bytes encoded, nesting at most 6, String values at most 2048 characters, Arrays at most 64 items, Dictionaries at most 32 String keys; objects and resources are rejected. A dedicated run reads it as [code]RoomRun.plan.data()[/code]; pass launch settings here rather than re-reading mutable parent settings.
var data: Dictionary = {}

## Creates a request for [param mode_key] with [param max_players] seats.
func _init(mode_key := "", max_players := 4) -> void:
	mode = mode_key
	capacity = max_players

## Serializes to a plain Dictionary.
func to_wire() -> Dictionary:
	return {"mode": mode, "capacity": capacity, "public": public, "data": data.duplicate(true)}

## Validates and parses a wire value. Returns [code]null[/code] if it is malformed.
static func from_wire(value: Variant) -> RoomSpec:
	if not value is Dictionary or not value.get("mode") is String or value.mode.is_empty() or value.mode.length() > 64 \
			or not value.get("capacity") is int or value.capacity < 1 or value.capacity > 64 \
			or not value.get("public") is bool or not value.get("data") is Dictionary or not RoomWire.safe(value.data): return null
	var spec := RoomSpec.new(value.mode, value.capacity)
	spec.public = value.public
	spec.data = value.data.duplicate(true)
	return spec
