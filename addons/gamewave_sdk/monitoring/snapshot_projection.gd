extends RefCounted

# Internal bounded scalar projections. Complete diagnostic snapshots never enter
# this module on the automatic reporting path.
class Omissions extends RefCounted:
	var connections := 0
	var frame_gaps := 0
	var browser_gaps := 0
	var visibility_events := 0
	var owner_events := 0
	var lag_streams := 0

static func clock(source: Dictionary) -> Dictionary:
	var result := _pick(source, ["schema_version", "mode", "prediction_enabled", "tick_status", "prediction_status", "local_tick", "authority_tick", "predicted_tick", "tick_rate"])
	var health: Variant = source.get("prediction_health")
	if health is Dictionary and not health.is_empty():
		result["prediction_health"] = _pick(health, ["reason", "history_expirations", "history_remaining_ms", "history_stopped_ms", "history_last_recovery_ms"])
	return result

static func delivery(source: Dictionary) -> Dictionary:
	return _pick(source, ["schema_version", "mode", "reason", "pending_bytes", "pending_events",
		"retry_batches", "overflow_events", "cpu_rejected_events", "oversize_events", "expired_events", "coalesced_events",
		"compacted_snapshots", "suppressed_reports", "sanitization_truncated_events", "gameplay_paused_ms"])

static func reporting(diagnostic: bool, full: bool, omitted: Omissions) -> Dictionary:
	var result := {"schema_version": 1, "tier": "diagnostic" if diagnostic else "basic",
		"detail_level": "full" if full else "summary", "detail_scope": "current_report_interval_not_diagnostic_period"}
	if full: return result
	result.merge({"omitted_sections": ["lag", "owner_motion", "transport", "delivery", "delivery_channels", "execution", "performance"] if not diagnostic else
		["transport", "delivery", "delivery_channels", "lag.streams", "owner_motion.trace", "presentation.frame_gaps", "browser_frames.gaps", "browser_frames.visibility_events", "connections.*.transport"],
		"omitted_connections": omitted.connections, "omitted_frame_gaps": omitted.frame_gaps,
		"omitted_browser_gaps": omitted.browser_gaps, "omitted_visibility_events": omitted.visibility_events,
		"omitted_owner_events": omitted.owner_events, "omitted_lag_streams": omitted.lag_streams})
	return result

static func _pick(source: Dictionary, fields: Array) -> Dictionary:
	var result := {}
	for field: String in fields:
		if source.has(field): result[field] = source[field]
	return result
