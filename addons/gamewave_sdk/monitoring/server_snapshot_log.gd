extends RefCounted

# Internal automatic-server stdout owner. Explicit report()/snapshot() and
# client telemetry retain their existing records. Each output is queryable JSON.
const StdoutProjection := preload("snapshot_stdout.gd")
const FORMAT := "monitoring-groups-v1"
const NETWORK_EVENT := "gamewave.monitoring_network"
const PERFORMANCE_EVENT := "gamewave.monitoring_performance"
const DIAGNOSTIC_EVENT := "gamewave.monitoring_diagnostic"
const INCIDENT_EVENT := "gamewave.monitoring_incident"
const MAX_LINE_BYTES := 3072
const MAX_PERIOD_BYTES := 8192
const MAX_DIAGNOSTIC_BYTES := 32768
const MAX_LINES := 24
const MAX_CHANNELS := 64
const MAX_CHANNEL_ROWS := 8
const MAX_DETAIL_PEERS := 4
const MAX_PIPELINE_EVENTS := 1
const NETWORK_PERIOD_MS := 30000
const PERFORMANCE_PERIOD_MS := 60000
const REQUIRED_EXECUTION_FIELDS := ["sim_wall_ratio", "max_ticks_per_loop",
	"simulation_seconds", "latest_local_tick", "backlog_ticks", "tick_over_budget", "loop_over_budget"]

var _last_network_ms := -1
var _last_performance_ms := -1
var _network_skipped := 0
var _performance_skipped := 0
var _network_signature := ""

# Internal one-report admission state. Reserve a complete health line before
# optional groups; bytes include headers, metadata, UTF-8 and newline delimiters.
class Batch extends RefCounted:
	var lines := PackedStringArray()
	var bytes := 0
	var limit := MAX_PERIOD_BYTES
	var omitted: Dictionary[String, int] = {}

# Internal bounded ranking entry; the row itself remains the raw wire schema.
class Candidate extends RefCounted:
	var row: Dictionary
	var score: float


func lines(record: Dictionary, final := false) -> PackedStringArray:
	var body: Dictionary = record.get("payload", {})
	var now := int(record.get("monotonic_ms", 0))
	var batch := Batch.new()
	var diagnostic := bool(ProjectSettings.get_setting(StdoutProjection.FULL_SETTING, false))
	if diagnostic: batch.limit = MAX_DIAGNOSTIC_BYTES
	# Incidents already obey the collection owner's cooldown. Do not delay them
	# behind either routine group's cadence, and never expand full slow ticks.
	var incidents: Variant = body.get("performance_incidents", {}).get("records", [])
	if incidents is Array:
		for index in mini(2, incidents.size()):
			if incidents[index] is Dictionary:
				_append(batch, record, "incident", {"incident": incidents[index]}, 0, 0, index)
	var signature := _pressure_signature(body)
	var changed := not _network_signature.is_empty() and signature != _network_signature
	if final or changed or _last_network_ms < 0 or now - _last_network_ms >= NETWORK_PERIOD_MS:
		if _append(batch, record, "network", _network(body), NETWORK_PERIOD_MS, _network_skipped):
			_last_network_ms = now
			_network_skipped = 0
			_network_signature = signature
		else:
			_network_skipped += 1
	else:
		_network_skipped += 1
	if final or _last_performance_ms < 0 or now - _last_performance_ms >= PERFORMANCE_PERIOD_MS:
		if _append(batch, record, "performance", _performance(body), PERFORMANCE_PERIOD_MS, _performance_skipped):
			_last_performance_ms = now
			_performance_skipped = 0
		else:
			_performance_skipped += 1
	else:
		_performance_skipped += 1
	if diagnostic: _diagnostics(batch, record, body)
	var health := {"reporting": {"detail_level": "group_summary", "complete": false,
		"diagnostic": diagnostic, "omitted_records": batch.omitted,
		"detail_policy": "opt_in_bounded_rows", "max_line_bytes": MAX_LINE_BYTES,
		"max_period_bytes": batch.limit}}
	health.merge(_health(body))
	var line := _encode(record, "health", health, 0, 0)
	batch.lines.insert(0, line)
	return batch.lines


func _append(batch: Batch, record: Dictionary, category: String, payload: Dictionary,
		period_ms: int, skipped: int, index := 0) -> bool:
	var line := _encode(record, category, payload, period_ms, skipped, index)
	var size := line.to_utf8_buffer().size() + 1
	if batch.lines.size() >= MAX_LINES - 1 or batch.bytes + size + MAX_LINE_BYTES > batch.limit:
		batch.omitted[category] = batch.omitted.get(category, 0) + 1
		return false
	batch.lines.append(line)
	batch.bytes += size
	return true


func _encode(record: Dictionary, category: String, payload: Dictionary,
		period_ms: int, skipped: int, index := 0) -> String:
	var wire := StdoutProjection._header(record)
	wire["snapshot_id"] = wire.event_id
	if category != "health":
		wire["event_id"] = "%s-%s-%d" % [wire.event_id, category, index]
	wire["event_name"] = StdoutProjection.SNAPSHOT_EVENT if category == "health" else \
		NETWORK_EVENT if category == "network" else PERFORMANCE_EVENT if category == "performance" else \
		INCIDENT_EVENT if category == "incident" else DIAGNOSTIC_EVENT
	wire["monitoring_group"] = {"format": FORMAT, "category": category,
		"period_ms": period_ms, "skipped_reports": skipped,
		"sampling": "latest_source_window", "truncated": false}
	if category == "health":
		wire.monitoring_group["omitted_records"] = payload.reporting.omitted_records
	var budget := StdoutProjection.Budget.new()
	budget.bytes = maxi(0, MAX_LINE_BYTES - JSON.stringify(wire).to_utf8_buffer().size() - 128)
	budget.nodes = 256
	var required := {}
	if category == "health" and payload.get("execution") is Dictionary:
		var scalars := _pick(payload.execution, REQUIRED_EXECUTION_FIELDS)
		if not scalars.is_empty():
			# Reserve the complete execution fragment before optional diagnostic
			# detail can consume its bytes/nodes. Keep the local source detached.
			required = StdoutProjection._project({"execution": scalars}, budget)
			payload = payload.duplicate()
			payload["execution"] = payload.execution.duplicate()
			for field: String in REQUIRED_EXECUTION_FIELDS:
				payload.execution.erase(field)
	wire["payload"] = StdoutProjection._project(payload, budget)
	if not required.is_empty():
		var execution: Dictionary = wire.payload.get("execution", {})
		execution.merge(required.execution)
		wire.payload["execution"] = execution
	wire.monitoring_group.truncated = budget.truncated
	if category == "performance":
		var omitted: Dictionary = payload.get("performance", {}).get("report_omitted", {})
		wire.monitoring_group.truncated = budget.truncated or int(omitted.get("duration_scopes", 0)) > 0
	return _finish_line(wire, required)


func _finish_line(wire: Dictionary, required: Dictionary) -> String:
	var line := JSON.stringify(wire)
	if line.to_utf8_buffer().size() + 1 > MAX_LINE_BYTES:
		wire["payload"] = {"reporting": {"detail_level": "group_omitted", "reason": "line_budget"}}
		wire.payload.merge(required)
		wire.monitoring_group.truncated = true
		line = JSON.stringify(wire)
	return line


static func _pick(source: Dictionary, fields: Array) -> Dictionary:
	var result := {}
	for field: String in fields:
		if source.has(field): result[field] = source[field]
	return result


static func _health(body: Dictionary) -> Dictionary:
	var result := {}
	for field: String in ["presentation", "sync_clock", "link_health"]:
		if body.has(field): result[field] = body[field]
	if body.has("execution"):
		result["execution"] = _pick(body.execution, ["network_tick_elapsed_ms", "tick_loop_elapsed_ms",
			"completed_ticks", "tick_over_budget", "loop_over_budget", "backlog_ticks",
			"max_backlog_ticks", "interval_wall_seconds", "tick_interval_ms", "frame_budget_ms",
			"sim_wall_ratio", "max_ticks_per_loop", "simulation_seconds", "latest_local_tick", "measurement"])
	if body.has("lag"):
		result["lag"] = _pick(body.lag, ["observed_streams", "omitted_streams", "accepted",
			"send_failed", "input_rejected", "stale_or_duplicate"])
	# Server owner motion is normally unavailable. Preserve a single explicit
	# availability bit instead of a client-only table of empty measurements.
	var motion: Dictionary = body.get("owner_motion", {})
	if not motion.is_empty():
		result["owner_motion"] = motion if motion.get("available", false) else {"available": false}
	return result


static func _network(body: Dictionary) -> Dictionary:
	var result := {}
	for field: String in ["transport", "delivery_credit", "telemetry_delivery", "link_health"]:
		if body.has(field): result[field] = body[field]
	if body.has("connections"):
		var selected := {}
		for name: String in ["server", "default"]:
			if body.connections.has(name): selected[name] = body.connections[name]
		var visited := 0
		for name: Variant in body.connections:
			if visited >= 32 or selected.size() >= 4: break
			visited += 1
			if name is String and name.length() <= 64: selected[name] = body.connections[name]
		result["connections"] = selected
		result["omitted_connections"] = body.connections.size() - selected.size()
	if body.has("delivery"):
		var delivery: Dictionary = body.delivery
		result["delivery"] = _pick(delivery, ["enabled", "observed_peers", "omitted_peers"])
		if delivery.has("peers"): result.delivery["observed_peers"] = delivery.peers.size()
	return result


static func _performance(body: Dictionary) -> Dictionary:
	var result := {}
	var source: Dictionary = body.get("performance", {})
	if not source.is_empty():
		result["performance"] = _pick(source, ["schema_version", "interval_start_us", "interval_end_us",
			"measurement", "completed_ticks", "over_budget_ticks", "incomplete_ticks", "dropped_labels",
			"rejected_samples", "duration_observations", "work", "gauges", "maxima", "report_omitted"])
		var scopes := {}
		var omitted_scopes := 0
		var omitted_observations := 0
		for name: String in source.get("duration_scopes", {}):
			var row: Dictionary = source.duration_scopes[name]
			if scopes.size() >= 16:
				omitted_scopes += 1
				omitted_observations += int(row.get("count", 0))
				continue
			scopes[name] = _pick(row, ["count", "total_us", "max_us", "mean_us", "percentile_upper_us"])
			if int(row.get("items", 0)) > 0:
				scopes[name]["items"] = row.items
				scopes[name]["mean_us_per_item"] = row.get("mean_us_per_item")
		if omitted_scopes > 0:
			var omitted: Dictionary = source.get("report_omitted", {}).duplicate()
			omitted["duration_scopes"] = int(omitted.get("duration_scopes", 0)) + omitted_scopes
			omitted["duration_observations"] = int(omitted.get("duration_observations", 0)) + omitted_observations
			result.performance["report_omitted"] = omitted
		result.performance["duration_scopes"] = scopes
	else:
		# This is a different, bounded recent-sample window. Do not merge its
		# percentiles with interval histogram quantiles or label it a 60s window.
		result["execution_stages"] = body.get("execution", {}).get("stages", {})
		result["stage_window"] = "bounded_recent_samples"
	return result


static func _pressure_signature(body: Dictionary) -> String:
	var transport: Dictionary = body.get("transport", {})
	var lag: Dictionary = body.get("lag", {})
	var health: Dictionary = body.get("link_health", {})
	var native: Dictionary = health.get("native_send_queue", {})
	return JSON.stringify([str(health.get("availability", "")).left(64), str(health.get("reason", "")).left(64),
		_number(health.get("buffered_bytes")) > 0, str(native.get("availability", "")).left(64),
		_number(native.get("pending_bytes")) > 0,
		_number(transport.get("queued_bytes")) > 0, _number(transport.get("queued_packets")) > 0,
		int(lag.get("send_failed", 0)) > 0, int(lag.get("input_rejected", 0)) > 0])


func _diagnostics(batch: Batch, record: Dictionary, body: Dictionary) -> void:
	var rows: Variant = body.get("delivery_channels", [])
	var peers: Dictionary = body.get("delivery", {}).get("peers", {})
	var emitted := 0
	if rows is Array:
		# Inspect at most the producer's 64 rows, then select one worst channel
		# per peer. A busy first peer must not consume all eight diagnostic rows.
		var per_peer: Dictionary[String, Candidate] = {}
		for index in mini(MAX_CHANNELS, rows.size()):
			if not rows[index] is Dictionary: continue
			var row: Dictionary = rows[index]
			var peer := str(row.get("peer", ""))
			var score := _number(row.get("oldest_pending_ms")) + 1000.0 * (
				_number(row.get("expired_unconfirmed")) + _number(row.get("evicted_unconfirmed")))
			if not per_peer.has(peer) or score > per_peer[peer].score:
				var candidate := Candidate.new()
				candidate.row = row
				candidate.score = score
				per_peer[peer] = candidate
		var candidates: Array = per_peer.values()
		candidates.sort_custom(func(a: Candidate, b: Candidate) -> bool: return a.score > b.score)
		for index in mini(MAX_CHANNEL_ROWS, candidates.size()):
			var row: Dictionary = candidates[index].row
			var selected := _pick(row, ["peer", "channel", "mode", "messages_received", "bytes_sent",
				"bytes_received", "pending_batches", "oldest_pending_ms", "ack_wait_max_ms",
				"ack_rtt_ms", "retry_bytes", "retry_ratio", "expired_unconfirmed", "evicted_unconfirmed",
				"unconfirmed_discard_ratio", "cancelled"])
			selected["connection_id"] = peers.get(str(row.get("peer", "")), {}).get("connection_id")
			if not _append(batch, record, "channel", {"channel": selected}, 0, 0, index): break
			emitted += 1
		if rows.size() > emitted: batch.omitted["channel_rows"] = rows.size() - emitted
	var visited := 0
	var peer_rows := 0
	var pipeline_rows := 0
	for peer: String in peers:
		if visited >= MAX_DETAIL_PEERS: break
		visited += 1
		var source: Dictionary = peers[peer]
		var selected := _pick(source, ["connection_id", "ready", "mtu", "feedback", "packet_receipts"])
		selected["peer"] = peer
		selected["transport"] = body.get("transport", {}).get("peers", {}).get(peer, {})
		var pipeline: Dictionary = source.get("state_pipeline", {})
		selected["state_pipeline"] = _pick(pipeline, ["enabled", "omitted", "counts"])
		if not _append(batch, record, "peer", {"peer": selected}, 0, 0, visited):
			break
		peer_rows += 1
		var events: Variant = pipeline.get("events", [])
		var kept := 0
		if events is Array:
			for index in mini(MAX_PIPELINE_EVENTS, events.size()):
				var item: Variant = events[events.size() - 1 - index]
				if not item is Dictionary: continue
				if not _append(batch, record, "pipeline",
						{"peer": peer, "pipeline_event": item}, 0, 0, visited * MAX_PIPELINE_EVENTS + index): break
				kept += 1
			pipeline_rows += kept
	if peers.size() > peer_rows: batch.omitted["peer_rows"] = peers.size() - peer_rows
	var pipeline_events := 0
	visited = 0
	for peer: String in peers:
		if visited >= 64: break
		visited += 1
		var events: Variant = peers[peer].get("state_pipeline", {}).get("events", [])
		if events is Array: pipeline_events += events.size()
	if pipeline_events > pipeline_rows: batch.omitted["pipeline_events"] = pipeline_events - pipeline_rows
	if peers.size() > visited: batch.omitted["pipeline_peers_uninspected"] = peers.size() - visited


static func _number(value: Variant) -> float:
	return float(value) if (value is int or value is float) and is_finite(float(value)) else 0.0
