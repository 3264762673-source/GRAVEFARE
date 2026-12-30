# Internal wire encoding and sizing for telemetry admission and batch selection.
extends RefCounted

# UTF-8 framing for {"events":[]} and commas between event envelopes.
const BATCH_ENVELOPE_BYTES := 13
const EVENT_SEPARATOR_BYTES := 1
const SDKVersion := preload("res://addons/gamewave_sdk/platform/contracts/common/sdk_version.gd")
static var _runtime_versions: Dictionary[String, String] = {}
static var _runtime_field_bytes := 0


# JSON may decode integer counts as floats. Check before any narrowing.
# Custom batch providers may omit zero rejected and duplicate counts.
static func valid_batch_counts(data: Dictionary, size: int) -> bool:
	var total := 0
	for key: String in ["accepted", "rejected", "duplicates"]:
		var value: Variant = data.get(key, -1 if key == "accepted" else 0)
		if not (value is int or value is float) or not is_finite(float(value)) \
				or value < 0 or value > size or floorf(float(value)) != value:
			return false
		total += int(value)
	return total == size


static func prepare_mobile_log() -> void:
	if not _runtime_versions.is_empty(): return
	_runtime_versions = {
		"game_version": str(ProjectSettings.get_setting("application/config/version", "")).strip_edges().left(128),
		"gamewave_sdk_version": SDKVersion.installed(),
		"godot_version": str(Engine.get_version_info().get("string", "")).left(128),
	}
	for field: String in _runtime_versions.keys():
		if _runtime_versions[field].is_empty(): _runtime_versions.erase(field)
	_runtime_versions.make_read_only()
	_runtime_field_bytes = ',"runtime_versions":'.length() + JSON.stringify(_runtime_versions).to_utf8_buffer().size()


static func _mobile_runtime_info(payload: Dictionary) -> Dictionary:
	prepare_mobile_log()
	var info := payload.duplicate()
	for field: String in _runtime_versions:
		var version: String = _runtime_versions[field]
		if not info.has(field): info[field] = version
	return info


static func _has_version_fields(payload: Dictionary) -> bool:
	return payload.has("game_version") or payload.has("gamewave_sdk_version") or payload.has("godot_version")

static func event_bytes(event: Dictionary, mobile_log := false, runtime_metadata := false) -> int:
	return encode_event(event, mobile_log, runtime_metadata).to_utf8_buffer().size()


# The standard envelope has fixed ASCII field names. Its payload was
# measured while copying and sanitizing it. Count the framing here so admission
# can reserve exactly the same bytes before the worker runs JSON.stringify.
static func standard_event_bytes(event: Dictionary, payload_bytes: int, metadata: bool) -> int:
	var size := 1 # Two braces, minus the final comma counted below.
	if metadata:
		prepare_mobile_log()
		size += _runtime_field_bytes
	for key: String in event:
		size += key.length() + 4 # Quotes, colon and comma.
		size += payload_bytes if key == "payload" else value_bytes(event[key])
	return size


# Main-thread only. Preserve the original game event for custom providers
# and retries. The worker sees the exact wire fields, with no engine lookups.
static func standard_snapshot(event: Dictionary, metadata: bool) -> Dictionary:
	if not metadata: return event
	var wire := event.duplicate()
	wire["runtime_versions"] = _runtime_versions
	return wire


# Encode once per format; the service retains these bytes through retries.
static func encode_event(event: Dictionary, mobile_log := false, runtime_metadata := false) -> String:
	# These names belonged to the game's extensible payload before this codec.
	# Keep that event's original envelope rather than overwrite game-owned data.
	var mobile := mobile_log and not _has_version_fields(event.get("payload", {}))
	if not mobile and not runtime_metadata: return JSON.stringify(event)
	var wire := event.duplicate()
	if runtime_metadata:
		prepare_mobile_log()
		wire["runtime_versions"] = _runtime_versions
	if not mobile: return JSON.stringify(wire)
	wire["event"] = wire["event_name"]
	wire["event_timestamp"] = wire["timestamp_ms"]
	wire["game_runtime_info"] = JSON.stringify(_mobile_runtime_info(wire["payload"]))
	wire.erase("event_name")
	wire.erase("timestamp_ms")
	wire.erase("payload")
	return JSON.stringify(wire)


# Assemble cached envelopes without decoding or re-encoding admitted events.
static func encode_batch(encoded_events: PackedStringArray) -> String:
	return "{\"events\":[" + ",".join(encoded_events) + "]}"


# Sanitization needs exact escaping and UTF-8 costs for keys and scalar values.
static func value_bytes(value: Variant) -> int:
	# Scalars need no generic Variant-to-JSON traversal. Keep the same native
	# string escaping and decimal integer representation; floats and compound
	# values retain the general serializer (including its nonfinite policy).
	if value is String or value is StringName:
		var text: String = value if value is String else str(value)
		# ASCII identifiers contain no escaped or multibyte characters.
		# Validate each value; this retains no caller data or encoded-value cache.
		if text.is_valid_ascii_identifier(): return text.length() + 2
		return text.json_escape().to_utf8_buffer().size() + 2
	if value is int: return str(value).length()
	if value == null: return 4
	if value is bool: return 4 if value else 5
	return JSON.stringify(value).to_utf8_buffer().size()


# The collector marshals sanitized payloads with Go's HTML-safe JSON encoding.
# This allowance belongs to the original game payload. Optional runtime metadata
# counts in encoded event/HTTP bytes without reducing the game payload allowance.
static func collector_payload_bytes(payload: Dictionary) -> int:
	var encoded := JSON.stringify(payload)
	return encoded.to_utf8_buffer().size() + _collector_escaping(encoded)


# Reuse the UTF-8 measurement already required by the collector limit.
static func bounded_payload_bytes(payload: Dictionary, limit: int) -> int:
	var encoded := JSON.stringify(payload)
	var size := encoded.to_utf8_buffer().size()
	return size if size + _collector_escaping(encoded) <= limit else -1


static func _collector_escaping(encoded: String) -> int:
	return 5 * (encoded.count("<") + encoded.count(">") + encoded.count("&")) + 3 * (encoded.count("\u2028") + encoded.count("\u2029"))


# Proof-bearing records may share the worker. Only the sanitized payload
# crosses threads. Bind the original header on the main thread.
static func join_standard(fields: Dictionary, encoded_payload: String) -> String:
	var keys := fields.keys()
	keys.sort()
	var parts := PackedStringArray()
	for key: String in keys:
		parts.append(JSON.stringify(key) + ":" + (encoded_payload if key == "payload" else JSON.stringify(fields[key])))
	return "{" + ",".join(parts) + "}"
