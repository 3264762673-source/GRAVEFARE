extends RefCounted

# Internal server-only stdout projection. Local records and attached sinks stay
# untouched; automatic servers persist this projection through Runtime Host.
const ErrorCapture := preload("res://addons/gamewave_sdk/platform/diagnostics/client_error_capture.gd")
const MAX_LINE_BYTES := 7168
const MAX_REPORT_BYTES := 1048576
const PART_BYTES := 5120
const MAX_PARTS := 256
const PART_EVENT := "gamewave.monitoring_snapshot_part"
const FORMAT := "json-zlib-base64-v1"
const FULL_SETTING := "gamewave_sdk/monitoring_stdout_full"
const SNAPSHOT_EVENT := "gamewave.monitoring_snapshot"
const HEADER_BYTES := 1536
const HEADER_FIELDS := ["sdk", "component", "source_role", "timestamp_ms",
	"monotonic_ms", "game_id", "release_id", "session_id", "level", "log_level"]
static var _auth_scheme := _make_auth_scheme()

# Internal accounting, shared by recursive visits rather than copied per branch.
class Budget extends RefCounted:
	var bytes := 4600
	var nodes := 512
	var truncated := false


static func lines(record: Dictionary) -> PackedStringArray:
	if not bool(ProjectSettings.get_setting(FULL_SETTING, false)):
		var summary := JSON.stringify(_summary_record(record))
		if summary.to_utf8_buffer().size() + 1 <= MAX_LINE_BYTES:
			return PackedStringArray([summary])
		return PackedStringArray([_summary(record, 0, "summary_line_limit")])
	var budget := Budget.new()
	budget.bytes = MAX_REPORT_BYTES
	budget.nodes = 65536
	if not _within_limits(record, budget):
		return PackedStringArray([_summary(record, 0, "raw_report_limit")])
	var raw := JSON.stringify(_redact(record)).to_utf8_buffer()
	if raw.size() + 1 <= MAX_LINE_BYTES:
		return PackedStringArray([raw.get_string_from_utf8()])
	if raw.size() > MAX_REPORT_BYTES:
		return PackedStringArray([_summary(record, 0, "raw_report_limit")])
	var compressed := raw.compress(FileAccess.COMPRESSION_DEFLATE)
	var encoded := Marshalls.raw_to_base64(compressed)
	if encoded.is_empty() or encoded.length() > MAX_REPORT_BYTES:
		return PackedStringArray([_summary(record, 0, "compressed_report_limit")])
	var count: int = ceili(float(encoded.length()) / PART_BYTES)
	if count > MAX_PARTS:
		return PackedStringArray([_summary(record, 0, "part_limit")])
	var header := _header(record)
	var result := PackedStringArray()
	var summary := _summary(record, count, "parts")
	result.append(summary)
	var total := result[0].to_utf8_buffer().size() + 1
	for index in count:
		var part := header.duplicate()
		part["event_name"] = PART_EVENT
		part["event_id"] = "%s-part-%d" % [record["event_id"], index]
		part["snapshot_part"] = {"format": FORMAT, "id": record["event_id"],
			"index": index, "count": count, "encoding": "base64", "codec": "zlib"}
		part["snapshot_data"] = encoded.substr(index * PART_BYTES, PART_BYTES)
		var line := JSON.stringify(part)
		var size := line.to_utf8_buffer().size() + 1
		if size > MAX_LINE_BYTES:
			return PackedStringArray([_summary(record, 0, "line_limit")])
		total += size
		if total > MAX_REPORT_BYTES:
			return PackedStringArray([_summary(record, 0, "total_report_limit")])
		result.append(line)
	return result


static func _summary_record(record: Dictionary) -> Dictionary:
	var result := _header(record)
	var source: Dictionary = record.get("payload", {})
	var budget := Budget.new()
	var payload := {"reporting": {"schema_version": 1, "tier": "summary",
		"detail_level": "stdout_summary", "complete": false,
		"omitted_sections": ["delivery_channels", "delivery_traffic", "delivery_credit.peers",
			"lag.streams", "owner_motion.trace", "performance.slow_ticks", "additional_fields"]}}
	# Preserve the existing two-record incident budget before routine health fields.
	if source.get("performance_incidents") is Dictionary:
		payload["performance_incidents"] = _incidents(source.performance_incidents, budget)
	# Preserve nested aggregates used by diagnostics; detail arrays are never walked.
	for field: String in ["sync_clock", "link_health", "presentation", "execution",
		"connections", "owner_motion", "lag", "performance", "transport", "telemetry_delivery"]:
		if source.has(field):
			if field == "connections":
				payload[field] = _connections(source[field], budget)
			else:
				payload[field] = _project(source[field], budget)
	if source.has("delivery"):
		var delivery: Dictionary = _project(source.delivery, budget, 0, true)
		if source.delivery is Dictionary and source.delivery.has("peers"):
			delivery["peer_count"] = source.delivery.peers.size()
		payload["delivery"] = delivery
	for field: String in ["delivery_channels", "delivery_traffic"]:
		if source.has(field):
			var rows: Variant = source[field]
			payload[field] = {"rows": rows.size() if rows is Array else 0, "omitted": true}
	if source.has("delivery_credit"):
		var credit: Dictionary = _project(source.delivery_credit, budget, 0, true)
		if source.delivery_credit is Dictionary and source.delivery_credit.has("peers"):
			credit["peer_rows"] = source.delivery_credit.peers.size()
			credit["peer_details_omitted"] = true
		payload["delivery_credit"] = credit
	if source.has("reporting"):
		payload.reporting["source"] = _project(source.reporting, budget)
	payload.reporting["summary_truncated"] = budget.truncated
	result["payload"] = payload
	return result


static func _incidents(source: Dictionary, budget: Budget) -> Dictionary:
	var result: Dictionary = _project(source, budget)
	var records: Variant = source.get("records", [])
	if not records is Array: return result
	var selected: Array = []
	for index in mini(2, records.size()):
		if records[index] is Dictionary:
			selected.append(_project(records[index], budget))
	if records.size() > selected.size(): budget.truncated = true
	result["records"] = selected
	return result


static func _connections(source: Dictionary, budget: Budget) -> Dictionary:
	var selected := {}
	# The log viewer consumes these named connections. Reserve them before peers.
	for name: String in ["server", "default"]:
		if source.has(name): selected[name] = source[name]
	var visited := 0
	for name: Variant in source:
		if selected.size() >= 4 or visited >= 32: break
		visited += 1
		if name is String and name.length() <= 64:
			selected[name] = source[name]
	if selected.size() < source.size(): budget.truncated = true
	return _project(selected, budget)


static func _project(value: Variant, budget: Budget, depth := 0, scalars_only := false) -> Variant:
	budget.nodes -= 1
	if depth > 6 or budget.nodes < 0 or budget.bytes < 32:
		budget.truncated = true
		return {} if value is Dictionary else null
	budget.bytes -= 2
	if value is Dictionary:
		var result := {}
		var visited := 0
		for key: Variant in value:
			if visited >= 32 or budget.nodes <= 0 or budget.bytes < 32:
				budget.truncated = true
				break
			visited += 1
			if key is not String or key.length() > 64:
				budget.truncated = true
				continue
			var item: Variant = value[key]
			if key in ["peers", "streams", "slow_ticks", "trace", "frame_gaps", "records"]:
				continue
			if scalars_only and (item is Dictionary or item is Array):
				continue
			var cost := JSON.stringify(key).to_utf8_buffer().size() + 2
			if budget.bytes < cost + 32:
				budget.truncated = true
				break
			budget.bytes -= cost
			result[key] = _project("[REDACTED]" if _sensitive_name(key) else item, budget, depth + 1)
		return result
	if value is Array:
		budget.bytes -= 40
		return {"count": value.size(), "omitted": true}
	if value is String:
		if value.length() > 256: budget.truncated = true
		value = _redact_string(value.left(256) + ("…" if value.length() > 256 else ""))
	if value != null and not (value is String or value is int or value is float or value is bool):
		budget.truncated = true
		return null
	var cost := JSON.stringify(value).to_utf8_buffer().size()
	if cost > budget.bytes:
		budget.truncated = true
		return null
	budget.bytes -= cost
	return value


static func _sensitive_name(value: String) -> bool:
	var name := value.to_lower()
	for part: String in ["authorization", "cookie", "secret", "ticket", "token",
		"password", "credential", "private_key", "private-key", "privatekey",
		"control_key", "control-key", "controlkey", "api_key", "api-key", "apikey"]:
		if name.contains(part): return true
	return false


static func _within_limits(value: Variant, budget: Budget, depth := 0) -> bool:
	budget.nodes -= 1
	budget.bytes -= 4
	if depth > 32 or budget.nodes < 0 or budget.bytes < 0:
		return false
	if value is Dictionary:
		for key: Variant in value:
			if key is not String or not _within_limits(key, budget, depth + 1):
				return false
			if not _within_limits(value[key], budget, depth + 1):
				return false
	elif value is Array:
		for item: Variant in value:
			if not _within_limits(item, budget, depth + 1): return false
	elif value is String:
		if value.length() > budget.bytes: return false
		budget.bytes -= value.to_utf8_buffer().size()
	elif value != null and not (value is int or value is float or value is bool):
		return false
	return budget.bytes >= 0


static func _redact(value: Variant) -> Variant:
	if value is Dictionary:
		var result := {}
		for key: Variant in value:
			var name := str(key)
			result[name] = "[REDACTED]" if _sensitive_name(name) else _redact(value[key])
		return result
	if value is Array:
		var result: Array = []
		for item: Variant in value:
			result.append(_redact(item))
		return result
	if value is String:
		return _redact_string(value)
	return value


static func _redact_string(value: String) -> String:
	var lower := value.to_lower()
	# Whole-value removal covers escaped JSON and multiword credentials without
	# guessing delimiters. Compression makes Host's later redaction ineffective.
	if _sensitive_name(lower) or value.contains("eyJ"):
		return "[REDACTED]"
	if value.length() > 65536:
		return "[REDACTED]" if lower.contains("bearer") or lower.contains("basic") \
			or lower.contains("http://") or lower.contains("https://") else value
	if _auth_scheme.search(value) != null:
		return "[REDACTED]"
	if lower.contains("http://") or lower.contains("https://"):
		return ErrorCapture.redact(value)
	return value


static func _make_auth_scheme() -> RegEx:
	var pattern := RegEx.new()
	pattern.compile("(?i)\\b(?:bearer|basic)\\s")
	return pattern


static func _header(record: Dictionary) -> Dictionary:
	var result := {"event_name": SNAPSHOT_EVENT, "event_id": str(record.get("event_id", "")).left(128)}
	for field: String in HEADER_FIELDS:
		var value: Variant = record.get(field)
		if value is String: value = _redact_string(value.left(128))
		if value is String or value is int or value is float:
			result[field] = value
			if JSON.stringify(result).to_utf8_buffer().size() > HEADER_BYTES:
				result.erase(field)
	var source_tags: Dictionary = record.get("tags", {})
	var tags := {}
	for field: String in ["client_instance_id", "local_peer_id", "map_epoch",
		"sync_connection_id", "world_shard_id", "runtime_id", "process_id", "stdout_case"]:
		var value: Variant = source_tags.get(field)
		if (value is String and value.length() <= 128) or value is int:
			tags[field] = _redact_string(value) if value is String else value
			result["tags"] = tags
			if JSON.stringify(result).to_utf8_buffer().size() > HEADER_BYTES:
				tags.erase(field)
	result["tags"] = tags
	return result


static func _summary(record: Dictionary, count: int, status: String) -> String:
	var result := _header(record)
	result["stdout_snapshot"] = {"format": FORMAT, "status": status, "parts": count,
		"max_line_bytes": MAX_LINE_BYTES, "max_report_bytes": MAX_REPORT_BYTES}
	result["payload"] = {"reporting": {"detail_level": "stdout_parts" if count > 0 else "stdout_omitted",
		"complete": false}}
	if count == 0:
		result["level"] = "WARN"
		result["log_level"] = "WARN"
	return JSON.stringify(result)
