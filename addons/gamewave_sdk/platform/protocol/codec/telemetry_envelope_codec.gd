# Internal wire encoding and sizing for telemetry admission and batch selection.
extends RefCounted

# UTF-8 framing for {"events":[]} and commas between event envelopes.
const BATCH_ENVELOPE_BYTES := 13
const EVENT_SEPARATOR_BYTES := 1
const SDKVersion := preload("res://addons/gamewave_sdk/platform/contracts/common/sdk_version.gd")
static var _runtime_versions: Dictionary[String, String] = {}


static func prepare_mobile_log() -> void:
	if not _runtime_versions.is_empty(): return
	_runtime_versions = {
		"game_version": str(ProjectSettings.get_setting("application/config/version", "")).strip_edges().left(128),
		"gamewave_sdk_version": SDKVersion.installed(),
		"godot_version": str(Engine.get_version_info().get("string", "")).left(128),
	}
	for field: String in _runtime_versions.keys():
		if _runtime_versions[field].is_empty(): _runtime_versions.erase(field)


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


# Encode once at admission; the service retains these bytes through retries.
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
	return encoded.to_utf8_buffer().size() + 5 * (encoded.count("<") + encoded.count(">") + encoded.count("&")) + 3 * (encoded.count("\u2028") + encoded.count("\u2029"))
