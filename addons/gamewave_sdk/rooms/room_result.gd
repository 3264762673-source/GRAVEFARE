## Checked result of a room command or return (client and server), independent of gameplay readiness. Always check [member ok].
class_name RoomResult
extends RefCounted

## True if the command was accepted. Acceptance of a start is not arrival in the game.
var ok := false
## Failure cause when [member ok] is false, otherwise [code]null[/code].
var error: SdkError
## Identifier of the command this result answers.
var command_id := ""
## Room-service revision the result was produced at.
var revision := 0
## Room view after the command, when the command returns one.
var room: RoomView
## Run view, when the command returns one (start, return).
var run: RoomRunView
## Public room summaries returned by a list command (at most 32).
var rooms: Array[RoomSummary] = []
## Queue ticket associated with a matchmaking command.
var ticket_id := ""
## Map the player returns to after a run.
var return_map := ""
## Correlates a remote return when the destination has no previous run view.
var return_run_id := ""

## Creates a successful result.
static func success() -> RoomResult:
	var result := RoomResult.new()
	result.ok = true
	return result

## Creates a failed result with [param code] and an optional [param message].
static func failure(code: String, message := "") -> RoomResult:
	var result := RoomResult.new()
	result.error = SdkError.new(code, message)
	return result

## Serializes to a plain Dictionary.
func to_wire() -> Dictionary:
	var listed: Array = []
	for item: RoomSummary in rooms: listed.append(item.to_wire())
	return {"ok": ok, "code": error.code if error != null else "", "message": error.message if error != null else "",
		"command_id": command_id, "revision": revision, "room": room.to_wire() if room != null else null,
		"run": run.to_wire() if run != null else null, "rooms": listed, "ticket_id": ticket_id, "return_map": return_map, "return_run_id": return_run_id}

## Validates and parses a wire value. Returns [code]null[/code] if it is malformed.
static func from_wire(value: Variant) -> RoomResult:
	if not value is Dictionary or not value.get("ok") is bool or not value.get("code") is String \
			or not value.get("message") is String or value.message.length() > 1024 \
			or not value.get("command_id") is String or value.command_id.length() > 64 \
			or not value.get("revision") is int or value.revision < 0 or not value.get("ticket_id") is String \
			or not value.get("return_map") is String or value.return_map.length() > 32 \
			or not value.get("return_run_id", "") is String or (not str(value.get("return_run_id", "")).is_empty() and not RoomWire.identifier(value.return_run_id)) \
			or not value.get("rooms") is Array or value.rooms.size() > 32 \
			or (value.ok and not value.code.is_empty()) or (not value.ok and value.code.is_empty()): return null
	var result := success() if value.ok else failure(value.code, value.message)
	result.command_id = value.command_id
	result.revision = value.revision
	result.ticket_id = value.ticket_id
	result.return_map = value.return_map
	result.return_run_id = value.get("return_run_id", "")
	if value.get("room") != null:
		result.room = RoomView.from_wire(value.room)
		if result.room == null: return null
	if value.get("run") != null:
		result.run = RoomRunView.from_wire(value.run)
		if result.run == null: return null
	for raw: Variant in value.rooms:
		var item := RoomSummary.from_wire(raw)
		if item == null: return null
		result.rooms.append(item)
	return result

## Returns an independent copy.
func copy() -> RoomResult:
	return from_wire(to_wire())
