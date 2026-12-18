## Public identity of a room member within this runtime (client and server). Account IDs stay on the authority.
class_name RoomMember
extends RefCounted

## Public member identifier for this runtime; not an account ID.
var id := ""
## Name shown to other members.
var display_name := ""
## True if the member marked themselves ready.
var ready := false
## True while the member is connected.
var online := false
## Assigned team under RoomMatchRules; otherwise the legacy queue-origin tag.
var team := 0

## Serializes to a plain Dictionary.
func to_wire() -> Dictionary:
	return {"id": id, "display_name": display_name, "ready": ready, "online": online, "team": team}

## Validates and parses a wire value. Returns [code]null[/code] if it is malformed.
static func from_wire(value: Variant) -> RoomMember:
	if not value is Dictionary or not RoomWire.identifier(value.get("id")) \
			or not value.get("display_name") is String or value.display_name.length() > 256 \
			or not value.get("ready") is bool or not value.get("online") is bool \
			or not value.get("team") is int or value.team < 0 or value.team > 64: return null
	var member := RoomMember.new()
	member.id = value.id
	member.display_name = value.display_name
	member.ready = value.ready
	member.online = value.online
	member.team = value.team
	return member

## Returns an independent copy.
func copy() -> RoomMember:
	return from_wire(to_wire())
