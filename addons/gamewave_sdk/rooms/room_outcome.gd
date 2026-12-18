## A local gameplay result of a room run, passed to [signal RoomGame.completed]. It is not a persistence receipt.
class_name RoomOutcome
extends RefCounted

## Short reason code, 1 to 64 characters.
var reason := ""
## Bounded plain game data (see [method RoomWire.safe]).
var data: Dictionary = {}

## Creates an outcome with [param why] as the reason and a deep copy of [param values] as data.
func _init(why := "", values: Dictionary = {}) -> void:
	reason = why
	data = values.duplicate(true)

## Serializes to a plain Dictionary.
func to_wire() -> Dictionary:
	return {"reason": reason, "data": data.duplicate(true)}

## Validates and parses a wire value. Returns [code]null[/code] if it is malformed.
static func from_wire(value: Variant) -> RoomOutcome:
	if not value is Dictionary or not value.get("reason") is String or value.reason.is_empty() \
			or value.reason.length() > 64 or not value.get("data") is Dictionary or not RoomWire.safe(value.data): return null
	return RoomOutcome.new(value.reason, value.data)

## Returns an independent copy.
func copy() -> RoomOutcome:
	return from_wire(to_wire())
