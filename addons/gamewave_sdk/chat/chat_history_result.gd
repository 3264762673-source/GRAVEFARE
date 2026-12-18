## Result of [method ChatClient.load_history]: one detached page of retained chat messages, oldest first, with a cursor for the next older page. Used by client code and carried in [signal ChatClient.history_loaded].
class_name ChatHistoryResult
extends RefCounted

## True if the page was loaded; otherwise [member error] is set.
var ok := false
## Failure cause when [member ok] is false, otherwise [code]null[/code].
var error: SdkError
## Messages of this page, oldest first (at most [constant ChatScope.HISTORY_LIMIT]); empty on failure.
var messages: Array[ChatMessage] = []
## Cursor to pass as [code]before[/code] to [method ChatClient.load_history] for the next older page; empty when the page has no messages.
var next_before := ""
## True if older retained messages exist beyond this page.
var has_more := false

## Creates a failed result with error [param code] and [param message].
static func failure(code: String, message: String) -> ChatHistoryResult:
	var result := ChatHistoryResult.new()
	result.error = SdkError.new(code, message)
	return result

## Serializes to a plain Dictionary.
func to_wire() -> Dictionary:
	var rows: Array[Dictionary] = []
	for item: ChatMessage in messages: rows.append(item.to_wire())
	return {"ok": ok, "code": error.code if error != null else "", "message": error.message if error != null else "",
		"messages": rows, "next_before": next_before, "has_more": has_more}

## Validates and parses a wire value. Returns [code]null[/code] if it is malformed.
static func from_wire(value: Variant) -> ChatHistoryResult:
	if not value is Dictionary or not value.get("ok") is bool or not value.get("code") is String \
			or value.code.length() > 64 or not value.get("message") is String or value.message.length() > 256: return null
	if not value.ok:
		return failure(value.code, value.message) if not value.code.is_empty() else null
	if not value.code.is_empty() or not value.get("messages") is Array or value.messages.size() > ChatScope.HISTORY_LIMIT \
			or not value.get("next_before") is String or not value.get("has_more") is bool: return null
	var result := ChatHistoryResult.new()
	result.ok = true
	result.next_before = value.next_before
	result.has_more = value.has_more
	var previous: ChatMessage
	var seen: Dictionary[String, bool] = {}
	for row: Variant in value.messages:
		var item := ChatMessage.from_wire(row)
		if item == null or not ChatScope.cursor_valid(item.cursor) or seen.has(item.id): return null
		if previous != null and (item.scope != previous.scope or item.target_id != previous.target_id or not ChatScope.cursor_less(previous.cursor, item.cursor)): return null
		seen[item.id] = true
		result.messages.append(item)
		previous = item
	if result.messages.is_empty():
		if not result.next_before.is_empty() or result.has_more: return null
	elif result.next_before != result.messages[0].cursor: return null
	return result

## Returns an independent copy.
func copy() -> ChatHistoryResult:
	return from_wire(to_wire())
