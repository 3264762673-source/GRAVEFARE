extends RefCounted

# Internal, bounded decoding. Preserve only a delay, never response headers or
# credentials. Accept both RFC delay-seconds and the preferred HTTP-date form.
static func from_headers(headers: Variant) -> int:
	if not headers is Array and not headers is PackedStringArray: return 0
	var delay := 0
	for header: Variant in headers:
		var text := str(header)
		var colon := text.find(":")
		if colon < 0 or text.left(colon).strip_edges().to_lower() != "retry-after": continue
		delay = maxi(delay, parse(text.substr(colon + 1).strip_edges()))
	return delay

static func parse(value: String) -> int:
	if value.length() <= 8 and value.is_valid_int() and int(value) >= 0:
		return int(value) * 1000
	var match_value := RegEx.create_from_string("^(Mon|Tue|Wed|Thu|Fri|Sat|Sun), ([0-9]{2}) (Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec) ([0-9]{4}) ([0-9]{2}):([0-9]{2}):([0-9]{2}) GMT$").search(value)
	if match_value == null: return 0
	var months := ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
	var date := {"year": int(match_value.get_string(4)), "month": months.find(match_value.get_string(3)) + 1,
		"day": int(match_value.get_string(2)), "hour": int(match_value.get_string(5)), "minute": int(match_value.get_string(6)), "second": int(match_value.get_string(7))}
	if date.year < 1970 or date.month < 1 or date.day < 1 or date.day > 31 or date.hour > 23 or date.minute > 59 or date.second > 59: return 0
	var days := [31, 29 if date.year % 4 == 0 and (date.year % 100 != 0 or date.year % 400 == 0) else 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
	if date.day > days[date.month - 1]: return 0
	var timestamp := Time.get_unix_time_from_datetime_dict(date)
	var normalized := Time.get_datetime_dict_from_unix_time(timestamp)
	for field: String in date:
		if date[field] != normalized[field]: return 0
	return maxi(0, int(ceil((timestamp - Time.get_unix_time_from_system()) * 1000.0)))

static func _decode_ms(value: Variant) -> int:
	if value is int: return value if value >= 0 and value <= 9007199254740991 else 0
	if value is float and is_finite(value) and value >= 0 and value <= 9007199254740991 and value == floor(value): return int(value)
	if value is String and value.length() <= 11 and value.is_valid_int(): return maxi(0, int(value))
	return 0

static func from_result(result: SdkResult) -> int:
	if result == null or result.error == null: return 0
	var delay := maxi(0, result.error._http_retry_after_ms)
	var details := result.error.details
	delay = maxi(delay, _decode_ms(details.get("retry_after_ms", 0)))
	# WS failures carry the canonical delay inside error.context without shadowing
	# a stronger HTTP Retry-After header captured on the same response.
	if details.get("context") is Dictionary:
		delay = maxi(delay, _decode_ms(details.context.get("retry_after_ms", 0)))
	return delay
