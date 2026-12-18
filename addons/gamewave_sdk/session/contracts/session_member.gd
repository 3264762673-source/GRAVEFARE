## Public admitted-member view held by a client ([method GameSession.members],
## [signal GameSession.member_joined]). Account IDs and admission credentials stay server-side.
class_name SessionMember
extends RefCounted

## Multiplayer peer ID of the member.
var peer_id: int = 0
## Public display name of the member.
var display_name: String = ""
## Join time in Unix milliseconds; descriptive, not a unique incarnation ID.
var joined_at_unix_ms: int = 0

## Build a member from a Dictionary with [code]peer_id[/code] (greater than 1),
## [code]display_name[/code] and [code]joined_at_unix_ms[/code] (non-negative).
## Returns null if any field is missing or invalid.
static func from_wire(value: Variant) -> SessionMember:
	if not value is Dictionary or not value.get("peer_id") is int or value.peer_id <= 1 \
			or not value.get("display_name") is String or not value.get("joined_at_unix_ms") is int \
			or value.joined_at_unix_ms < 0:
		return null
	var member := SessionMember.new()
	member.peer_id = value.peer_id
	member.display_name = value.display_name
	member.joined_at_unix_ms = value.joined_at_unix_ms
	return member

## Return an independent copy of this member.
func copy() -> SessionMember:
	return from_wire(to_wire())

## Serialize to a Dictionary accepted by [method from_wire].
func to_wire() -> Dictionary:
	return {"peer_id": peer_id, "display_name": display_name, "joined_at_unix_ms": joined_at_unix_ms}
