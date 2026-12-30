# Internal. One lazy admission budget per client runtime, independent of the
# server writer and of the telemetry work/byte budgets that still apply.
extends RefCounted

const EVENT := "gamewave.biz_event_v1"
const BURST := 6
const MAX_NAMES := 128
const Envelope := preload("res://addons/gamewave_sdk/platform/protocol/codec/telemetry_envelope_codec.gd")

# The validated payload is built from bounded primitives owned by this
# result. No caller collection survives. Reuse the exact size already
# obtained for the collector limit when the service can stage the event.
class Prepared extends SdkDataResult:
	var wire_bytes: int

	func _init(payload: Dictionary, id: String, size: int) -> void:
		data = {"event_name": EVENT, "schema_version": 1, "event_id": id, "payload": payload}
		wire_bytes = size


var _tokens := float(BURST)
var _last_ms := -1
var _names: Dictionary[String, bool] = {}
var _crypto := Crypto.new()
var _name := RegEx.create_from_string(r"^[a-z][a-z0-9_]{0,63}\z")
var _key := RegEx.create_from_string(r"^[a-z][a-z0-9_]{0,31}\z")
var _reason := RegEx.create_from_string(r"^[A-Za-z0-9_.-]{0,64}\z")
var _sensitive_key := RegEx.create_from_string("(?i)token|secret|password|passwd|authorization|cookie|credential|ticket|key|proof|email|phone|mobile|id_card")
var _sensitive_value := RegEx.create_from_string(r"(?i)gwctx_|gwp[ctbe]_|mps_test\.|gwc1\.|(?:^|[^a-z0-9_])bearer\s+|eyJ[A-Za-z0-9_-]{6,}\.[A-Za-z0-9_-]{6,}\.[A-Za-z0-9_-]{6,}")

func take(now: int) -> bool:
	if _last_ms < 0: _last_ms = now
	if now > _last_ms:
		_tokens = minf(BURST, _tokens + float(now - _last_ms) / 500.0)
		_last_ms = now
	if _tokens < 1.0: return false
	_tokens -= 1.0
	return true

static func _number(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value)) and absf(float(value)) <= 1.0e12

static func _text(value: Variant) -> bool:
	return value is String or value is StringName

func prepare(event_name: String, props: Dictionary, options: Dictionary, channel: String, platform: String) -> SdkDataResult:
	if event_name.length() > 64 or _name.search(event_name) == null or _sensitive_value.search(event_name) != null:
		return SdkDataResult.failure("BIZ_EVENT_NAME_INVALID", "Invalid business event name")
	if not _names.has(event_name) and _names.size() >= MAX_NAMES:
		return SdkDataResult.failure("BIZ_EVENT_CARDINALITY_LIMITED", "Maximum distinct business event names exceeded", 429)
	if options.size() > 4:
		return SdkDataResult.failure("BIZ_EVENT_OPTION_INVALID", "Unsupported business event option")
	for raw_key: Variant in options:
		if not _text(raw_key):
			return SdkDataResult.failure("BIZ_EVENT_OPTION_INVALID", "Unsupported business event option")
		var key: String = raw_key if raw_key is String else String(raw_key)
		if key not in ["category", "result", "reason_code", "value"]:
			return SdkDataResult.failure("BIZ_EVENT_OPTION_INVALID", "Unsupported business event option")
	var raw_category: Variant = options.get("category", "custom")
	var raw_result: Variant = options.get("result", "ok")
	var raw_reason: Variant = options.get("reason_code", "")
	var value: Variant = options.get("value", 0)
	if not _text(raw_category) or not _text(raw_result) or not _text(raw_reason) or not _number(value):
		return SdkDataResult.failure("BIZ_EVENT_OPTION_INVALID", "Invalid business event options")
	var category: String = raw_category if raw_category is String else String(raw_category)
	var result: String = raw_result if raw_result is String else String(raw_result)
	var reason: String = raw_reason if raw_reason is String else String(raw_reason)
	if category not in ["funnel", "economy", "commerce", "gameplay", "custom"] \
			or result not in ["ok", "rejected", "error", "cancel", "timeout"] \
			or reason.length() > 64 or _reason.search(reason) == null or _sensitive_value.search(reason) != null:
		return SdkDataResult.failure("BIZ_EVENT_OPTION_INVALID", "Invalid business event options")
	if props.size() > 16:
		return SdkDataResult.failure("BIZ_EVENT_PROPS_INVALID", "At most 16 properties are supported")
	var strings := {}
	var numbers := {}
	for raw_key: Variant in props:
		if not _text(raw_key):
			return SdkDataResult.failure("BIZ_EVENT_PROPS_INVALID", "Invalid property name")
		var key: String = raw_key if raw_key is String else String(raw_key)
		if key.length() > 32 or _key.search(key) == null:
			return SdkDataResult.failure("BIZ_EVENT_PROPS_INVALID", "Invalid property name")
		var item: Variant = props[raw_key]
		if item == null: continue
		var is_text := _text(item)
		var text := ""
		if is_text:
			text = item if item is String else String(item)
			if text.length() > 128 or text.to_utf8_buffer().size() > 128:
				return SdkDataResult.failure("BIZ_EVENT_PROPS_INVALID", "String property exceeds 128 UTF-8 bytes")
		elif not item is bool and not _number(item):
			return SdkDataResult.failure("BIZ_EVENT_PROPS_INVALID", "Use only flat scalar properties")
		# The telemetry sanitizer also removes sensitive keys. Discard them
		# before building the snapshot so both size checks see the same maps.
		if _sensitive_key.search(key) != null or _sensitive_value.search(key) != null: continue
		if is_text:
			strings[key] = "[redacted]" if _sensitive_value.search(text) != null else text
		elif item is bool:
			strings[key] = "true" if item else "false"
		else:
			numbers[key] = item
	var payload := {"name": event_name, "category": category, "result": result, "reason_code": reason,
		"value": value, "s": strings, "n": numbers, "platform": platform, "play_channel": channel, "sdk_runtime": "godot"}
	var size := Envelope.bounded_payload_bytes(payload, 2048)
	if size < 0:
		return SdkDataResult.failure("BIZ_EVENT_TOO_LARGE", "Business event payload exceeds 2048 bytes")
	var id := _crypto.generate_random_bytes(16).hex_encode()
	if id.length() != 32:
		return SdkDataResult.failure("BIZ_EVENT_IDENTITY_UNAVAILABLE", "Event identity unavailable", 503)
	_names[event_name] = true
	return Prepared.new(payload, id, size)
