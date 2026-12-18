extends RefCounted

## Validation shared only by JSON decoders. Domain code reads typed fields.
static func strings(source: Dictionary, fields: Array, required: Array = []) -> bool:
	for field: String in fields:
		if source.has(field) and not source[field] is String:
			return false
	for field: String in required:
		if not source.has(field) or not source[field] is String or source[field].strip_edges().is_empty():
			return false
	return true

static func integer(value: Variant) -> bool:
	if value is int: return true
	# JSON numbers arrive as floats. Reject truncation and values outside the
	# exactly representable integer range before converting to Godot's int64.
	return value is float and is_finite(value) and absf(value) <= 9007199254740991.0 and value == floor(value)

static func unsigned(value: Variant, minimum: int = 0) -> bool:
	return integer(value) and value >= minimum

## Decode an RFC 3339 instant including fractional seconds and numeric UTC offsets.
static func timestamp_seconds(value: String) -> float:
	var pattern := RegEx.new()
	pattern.compile("^(\\d{4}-\\d{2}-\\d{2}T\\d{2}:\\d{2}:\\d{2})(\\.\\d+)?(Z|[+-]\\d{2}:\\d{2})$")
	var matched := pattern.search(value)
	if matched == null:
		return -1.0
	var datetime := matched.get_string(1)
	var timestamp := Time.get_unix_time_from_datetime_string(datetime)
	if Time.get_datetime_string_from_unix_time(timestamp) != datetime:
		return -1.0
	var zone := matched.get_string(3)
	var offset := 0
	if zone != "Z":
		var hours := int(zone.substr(1, 2))
		var minutes := int(zone.substr(4, 2))
		if hours > 23 or minutes > 59:
			return -1.0
		offset = (hours * 60 + minutes) * 60 * (-1 if zone.begins_with("-") else 1)
	return float(timestamp - offset) + float("0" + matched.get_string(2))
