# Pure wire projection shared by synchronous reports and detached jobs.
# All route choices are frozen by the service before any work begins.
extends RefCounted

const EnvelopeCodec := preload("res://addons/gamewave_sdk/platform/protocol/codec/telemetry_envelope_codec.gd")
const MAX_EVENT_PAYLOAD_BYTES := 32768
var max_batch_bytes: int
var mobile_log: bool
var runtime_metadata: bool
var deadline_usec: int


func _init(limit: int, mobile: bool, runtime: bool, deadline := 0) -> void:
	max_batch_bytes = limit
	mobile_log = mobile
	runtime_metadata = runtime
	deadline_usec = deadline


func _admission_expired() -> bool:
	return deadline_usec > 0 and Time.get_ticks_usec() >= deadline_usec


func _payload_dictionary(value: Variant) -> Dictionary:
	return value if value is Dictionary else {}


func _compact_summary(source: Dictionary) -> Dictionary:
	var result := {}
	for key: String in ["last", "p95", "max", "count", "window_size"]:
		if source.has(key): result[key] = source[key]
	return result


# Internal observer bridge; games do not supply or interpret these observations.
# Oversized built-in snapshots retain the existing queried summaries. Detailed
# records are optional observations, never authoritative gameplay data.
func _compact_fields(source: Dictionary, fields: Array) -> Dictionary:
	var result := {}
	for key: String in fields:
		if source.has(key): result[key] = source[key]
	return result


func compact(event: Dictionary, observed: Dictionary) -> void:
	if _admission_expired(): return
	var original: Dictionary = event.payload
	var presentation := _payload_dictionary(original.get("presentation"))
	var frame := _compact_fields(presentation, ["interval_start_ms", "interval_end_ms", "interval_seconds", "frames", "hitches", "max_frame_gap_ms"])
	frame["frame_time_ms"] = _compact_summary(_payload_dictionary(presentation.get("frame_time_ms")))
	var frame_mean: Dictionary = _payload_dictionary(presentation.get("frame_time_ms"))
	if frame_mean.has("mean"): frame.frame_time_ms["mean"] = frame_mean.mean
	var delivery := _compact_fields(observed, ["schema_version", "mode", "reason", "pending_bytes", "pending_events",
		"retry_batches", "overflow_events", "cpu_rejected_events", "oversize_events", "expired_events", "coalesced_events", "suppressed_reports", "gameplay_paused_ms"])
	var compact := {"presentation": frame, "connections": {}, "sync_clock": {}, "telemetry_delivery": delivery}
	var credit := _payload_dictionary(original.get("delivery_credit"))
	if not credit.is_empty():
		var summary := _compact_fields(credit, ["inflight_bytes", "measured_peers", "unavailable_peers", "omitted_peers"])
		summary["omitted_peer_details"] = int(credit.get("measured_peers", 0)) + int(credit.get("unavailable_peers", 0))
		compact["delivery_credit"] = summary
	for id: String in ["default", "server"]:
		var source := _payload_dictionary(_payload_dictionary(original.get("connections")).get(id))
		if source.is_empty(): continue
		var network := _payload_dictionary(source.get("network"))
		var sync := _payload_dictionary(source.get("sync"))
		var net := _compact_fields(network, ["packet_loss_rate"])
		net["rtt_ms"] = _compact_summary(_payload_dictionary(network.get("rtt_ms")))
		var state := _compact_fields(sync, ["snapshots_received", "progress_age_ms", "stale_snapshots", "corrections", "visible_corrections", "authoritative_mismatches"])
		state["tick_lag"] = _compact_summary(_payload_dictionary(sync.get("tick_lag")))
		compact.connections[id] = {"network": net, "sync": state}
	var clock := _payload_dictionary(original.get("sync_clock"))
	compact.sync_clock = _compact_fields(clock, ["schema_version", "mode", "local_tick", "authority_tick", "predicted_tick", "tick_rate", "tick_status", "prediction_status", "prediction_enabled"])
	if clock.has("prediction_health"):
		var prediction_health := _compact_fields(_payload_dictionary(clock.prediction_health), ["reason", "history_expirations", "history_remaining_ms", "history_stopped_ms", "history_last_recovery_ms"])
		if not prediction_health.is_empty(): compact.sync_clock["prediction_health"] = prediction_health
	if original.has("link_health"): compact["link_health"] = original.link_health
	if original.has("reporting"):
		compact["reporting"] = _compact_fields(_payload_dictionary(original.reporting), ["schema_version", "tier"])
		compact.reporting.merge({"detail_level": "budget_summary", "omitted_sections": ["owner_motion", "lag", "execution", "performance", "transport", "delivery", "delivery_channels"]})
	compact.telemetry_delivery["compacted"] = true
	event.payload = compact
	# Trim repeated delivery metadata and optional tags before spending the
	# collector allowance on the worst incident evidence.
	_fit_snapshot_envelope(event)
	_compact_incidents(event, original)
	var raw_warmups: Variant = original.get("shader_warmup")
	if raw_warmups is Array and not (raw_warmups as Array).is_empty():
		var warmups := raw_warmups as Array
		var base_size := EnvelopeCodec.event_bytes(event, mobile_log, runtime_metadata)
		var max_bytes := max_batch_bytes - EnvelopeCodec.BATCH_ENVELOPE_BYTES
		var used := base_size + 19 # ,"shader_warmup":[]
		var kept := 0
		var rec_sizes: PackedInt32Array = PackedInt32Array()
		for idx: int in range(warmups.size()):
			var rec_bytes := EnvelopeCodec.value_bytes(warmups[idx]) + (1 if idx > 0 else 0)
			if used + rec_bytes > max_bytes:
				break
			used += rec_bytes
			rec_sizes.append(rec_bytes)
			kept = idx + 1
		if kept < warmups.size() and compact.has("reporting"):
			compact.reporting.omitted_sections.append("shader_warmup")
			used += 16 # ,"shader_warmup"
			while kept > 0 and used > max_bytes:
				kept -= 1
				used -= rec_sizes[kept]
		if kept > 0:
			compact["shader_warmup"] = warmups.slice(0, kept) if kept < warmups.size() else warmups
			while kept > 0 and not _snapshot_fits(event):
				if kept == warmups.size() and compact.has("reporting"):
					compact.reporting.omitted_sections.append("shader_warmup")
				kept -= 1
				if kept > 0:
					compact["shader_warmup"] = warmups.slice(0, kept)
				else:
					compact.erase("shader_warmup")
	# Keep game-supplied performance aggregates whenever the stricter HTTP
	# envelope still fits. Business custom metrics use their separate log path.
	if original.has("performance"):
		compact["performance"] = original.performance
		if not _snapshot_fits(event):
			compact.erase("performance")
		elif compact.has("reporting"):
			compact.reporting.omitted_sections.erase("performance")
	_fit_snapshot_envelope(event)


func _snapshot_fits(event: Dictionary) -> bool:
	return fits(event, EnvelopeCodec.event_bytes(event, mobile_log, runtime_metadata), max_batch_bytes)


# A collector escape expands one input byte to at most six. When even
# that bound fits for the entire envelope, skip encoding the payload
# a second time. Larger envelopes retain the exact collector check.
static func fits(event: Dictionary, size: int, limit: int) -> bool:
	return size + EnvelopeCodec.BATCH_ENVELOPE_BYTES <= limit and (
			size * 6 <= MAX_EVENT_PAYLOAD_BYTES or EnvelopeCodec.collector_payload_bytes(event.payload) <= MAX_EVENT_PAYLOAD_BYTES)


# Size the complete envelope after projection. Repeated delivery diagnostics
# must not evict measured summaries or their original routing/client identity.
# Full counters remain available through stats(); this never grants upload credit.
func _fit_snapshot_envelope(event: Dictionary) -> void:
	if _snapshot_fits(event): return
	var original: Dictionary = event.payload.telemetry_delivery
	var delivery := {"compacted": true, "details_omitted": true}
	for key: String in ["schema_version", "mode", "reason", "oversize_events", "compacted_snapshots", "suppressed_reports"]:
		if original.has(key): delivery[key] = original[key]
	event.payload.telemetry_delivery = delivery
	if _snapshot_fits(event): return
	# Keep optional tags before repeated counters when the envelope is tighter.
	# The explicit compaction markers are the minimum diagnostic projection.
	delivery.clear()
	delivery.merge({"compacted": true, "details_omitted": true})
	if _snapshot_fits(event): return
	# Arbitrarily large optional tags can consume the entire body allowance.
	# Keep the client key used for query grouping. Never truncate game,
	# release, session or event IDs or numerical sample values to fit.
	var tags: Dictionary = event.tags
	var keys := tags.keys()
	keys.reverse()
	for key: String in keys:
		if _admission_expired(): return
		if key == "client_instance_id": continue
		tags.erase(key)
		delivery["omitted_tags"] = int(delivery.get("omitted_tags", 0)) + 1
		if _snapshot_fits(event): return
	# A mandatory envelope exceeding the hard cap remains an explicit oversize rejection
	# in _submit. No queue bytes or network tokens have been admitted yet.


# Passive snapshot field only: preserve the worst incident before optional work
# histograms. Bound trimming even for malformed caller-supplied snapshot fields.
func _compact_incidents(event: Dictionary, original: Dictionary) -> void:
	var source := _payload_dictionary(original.get("performance_incidents"))
	if source.is_empty(): return
	var compact: Dictionary = event.payload
	var omitted: Array = compact.get("reporting", {}).get("omitted_sections", [])
	if not source.get("records") is Array or source.records.size() > 2:
		omitted.append("performance_incidents")
		return
	for row: Variant in source.records:
		if not row is Dictionary or not row.get("stage_us") is Dictionary or row.stage_us.size() > 8:
			omitted.append("performance_incidents")
			return
	var incidents := source.duplicate(true)
	# The schema/kind defines these fixed units/scope. Spend the constrained
	# envelope on actual stage evidence rather than repeated descriptors/zeros.
	incidents.erase("measurement")
	incidents.erase("stage_scope")
	for row: Dictionary in incidents.records:
		for field: String in ["omitted_stage_labels", "untracked_stage_observations"]:
			if int(row.get(field, 0)) == 0: row.erase(field)
	compact["performance_incidents"] = incidents
	while not _snapshot_fits(event):
		if _admission_expired(): return
		var trimmed := false
		for index in range(incidents.records.size() - 1, -1, -1):
			var row: Dictionary = incidents.records[index]
			if row.stage_us.size() <= 1: continue
			row.stage_us.erase(row.stage_us.keys().back())
			row["omitted_stage_labels"] = int(row.get("omitted_stage_labels", 0)) + 1
			trimmed = true
			break
		if trimmed: continue
		if incidents.records.size() == 1 and not incidents.records[0].stage_us.is_empty():
			var last: Dictionary = incidents.records[0]
			last.stage_us.clear()
			last["omitted_stage_labels"] = int(last.get("omitted_stage_labels", 0)) + 1
			continue
		if incidents.records.is_empty():
			compact.erase("performance_incidents")
			omitted.append("performance_incidents")
			return
		incidents.records.pop_back()
		incidents["omitted_records"] = int(incidents.get("omitted_records", 0)) + 1
