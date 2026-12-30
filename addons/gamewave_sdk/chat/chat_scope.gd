## Chat audience values and limits shared by [ChatClient] and the server chat service, plus helpers that validate chat wire data.
class_name ChatScope
extends RefCounted

const _RandomBytes := preload("res://addons/gamewave_sdk/platform/contracts/common/random_bytes.gd")

## Logical audiences; SERVER remains runtime-local. A missing audience never falls back to SERVER.
## [constant SERVER] reaches every chat subscriber of this server. [constant ROOM] and [constant RUN] reach the player's current room and run. [constant MAP] reaches the players in the same map. [constant WORLD] needs a shared World chat binding and is unavailable otherwise.
enum { SERVER, ROOM, RUN, WORLD, MAP }
## All scope values, including [constant SERVER].
const ALL := [SERVER, ROOM, RUN, WORLD, MAP]
## Scopes that keep retained history: [constant WORLD], [constant MAP], [constant ROOM] and [constant RUN] ([constant SERVER] has none).
const PLAYER_SCOPES := [WORLD, MAP, ROOM, RUN]
## Maximum size of one message in UTF-8 bytes.
const MAX_TEXT_BYTES := 1024
## Maximum number of messages per history page and per retained scope history.
const HISTORY_LIMIT := 100
## How long, in seconds, a server keeps retained messages for history.
const HISTORY_TTL_SECONDS := 86400

## Returns true if [param value] is an integer scope value.
static func valid(value: Variant) -> bool:
	return value is int and value >= SERVER and value <= MAP

## Returns true if [param value] is a String with non-blank text of at most [constant MAX_TEXT_BYTES] UTF-8 bytes.
static func valid_text(value: Variant) -> bool:
	return value is String and not value.strip_edges().is_empty() and value.to_utf8_buffer().size() <= MAX_TEXT_BYTES

## Returns true if [param value] is a 32-character hexadecimal identifier as produced by [method id].
static func identifier(value: Variant) -> bool:
	return value is String and value.length() == 32 and value.is_valid_hex_number()

## Returns a new random 32-character hexadecimal identifier.
static func id() -> String:
	return _RandomBytes.hex_or_fallback(16)

## Returns true if [param value] is a well-formed history cursor: two decimal numbers joined by [code]-[/code], each within unsigned 64-bit range.
static func cursor_valid(value: Variant) -> bool:
	if not value is String: return false
	var parts: PackedStringArray = value.split("-")
	if parts.size() != 2: return false
	for part: String in parts:
		if part.is_empty() or part.length() > 20 or (part.length() > 1 and part.begins_with("0")): return false
		for index in part.length():
			var digit := part.unicode_at(index)
			if digit < 48 or digit > 57: return false
		if part.length() == 20 and part > "18446744073709551615": return false
	return true

## Returns true if cursor [param a] orders strictly before [param b]. Both must satisfy [method cursor_valid].
static func cursor_less(a: String, b: String) -> bool:
	var left := a.split("-")
	var right := b.split("-")
	for index in 2:
		if left[index].length() != right[index].length(): return left[index].length() < right[index].length()
		if left[index] != right[index]: return left[index] < right[index]
	return false
