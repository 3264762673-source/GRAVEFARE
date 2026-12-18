## Whole-game outcome. Details remain extensible game-owned content.
class_name MatchOutcome
extends RefCounted

## Outcome category: [code]completed[/code], [code]lost[/code], [code]abandoned[/code] or [code]cancelled[/code] ([method from_wire] rejects other values).
var reason: String = "completed"
## Human-readable text for the outcome; may be empty.
var message: String = ""
## Extensible game-owned content describing the outcome; copied on construction.
var details: Dictionary = {}

func _init(disposition: String = "completed", text: String = "", payload: Dictionary = {}) -> void:
	reason = disposition
	message = text
	details = payload.duplicate(true)

## Returns a detached copy.
func copy() -> MatchOutcome:
	return MatchOutcome.new(reason, message, details)

## Serializes to a Dictionary with [code]schema_version[/code] 1 and a deep-copied [member details].
func to_wire() -> Dictionary:
	return {"schema_version": 1, "reason": reason, "message": message, "details": details.duplicate(true)}

## Parses a wire Dictionary; returns [code]null[/code] for a wrong schema version, an unknown reason or wrongly typed fields.
static func from_wire(value: Variant) -> MatchOutcome:
	if not value is Dictionary or value.get("schema_version") != 1 \
			or not value.get("reason") is String or value.reason not in ["completed", "lost", "abandoned", "cancelled"] \
			or not value.get("message") is String or not value.get("details") is Dictionary: return null
	return MatchOutcome.new(value.reason, value.message, value.details)
