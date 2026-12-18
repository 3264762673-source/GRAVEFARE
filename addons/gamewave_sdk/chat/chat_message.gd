## Public text event delivered to chat subscribers. A null [member sender] denotes a server announcement.
class_name ChatMessage
extends RefCounted

## Unique message identifier.
var id := ""
## Server-wide increasing sequence number; clients drop messages that do not advance it per scope.
var sequence := 0
## Audience scope, a [ChatScope] value.
var scope := ChatScope.SERVER
## Identifier of the audience (server runtime, room, run, world or map) that received the message; matches the target of [member scope].
var target_id := ""
## Sending member, or [code]null[/code] for a server announcement.
## Account IDs and credentials stay server-side.
var sender: SessionMember
## Message text (plain text, 1 to [constant ChatScope.MAX_TEXT_BYTES] UTF-8 bytes).
var text := ""
## Server time of delivery in Unix milliseconds.
var sent_at_unix_ms := 0
## History cursor of this message (channel-local ordering key for [method ChatClient.load_history]); empty if it has none.
var cursor := ""

## Serializes to a plain Dictionary.
func to_wire() -> Dictionary:
	return {"id": id, "sequence": sequence, "scope": scope, "target_id": target_id,
		"sender": sender.to_wire() if sender != null else null, "text": text, "sent_at_unix_ms": sent_at_unix_ms, "cursor": cursor}

## Validates and parses a wire value. Returns [code]null[/code] if it is malformed.
static func from_wire(value: Variant) -> ChatMessage:
	if not value is Dictionary or not ChatScope.identifier(value.get("id")) or not ChatScope.identifier(value.get("target_id")) \
			or not ChatScope.valid(value.get("scope")) or not ChatScope.valid_text(value.get("text")) \
			or not value.get("sequence") is int or value.sequence <= 0 \
			or not value.get("sent_at_unix_ms") is int or value.sent_at_unix_ms < 0 or not value.has("sender"): return null
	if not value.get("cursor", "") is String or (not value.get("cursor", "").is_empty() and not ChatScope.cursor_valid(value.cursor)): return null
	var message := ChatMessage.new()
	message.id = value.id
	message.sequence = value.sequence
	message.scope = value.scope
	message.target_id = value.target_id
	message.text = value.text
	message.sent_at_unix_ms = value.sent_at_unix_ms
	message.cursor = value.get("cursor", "")
	if value.sender != null:
		message.sender = SessionMember.from_wire(value.sender)
		if message.sender == null or message.sender.display_name.length() > 256: return null
	return message

## Returns an independent copy.
func copy() -> ChatMessage:
	return from_wire(to_wire())
