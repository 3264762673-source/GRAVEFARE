extends RefCounted
## Internal compact view of passive observations.
const Summary := preload("./console_summary.gd")

static func format(snapshot: Dictionary, fps: float, detailed: bool = false) -> String:
	var lines: Array[String] = ["PERF / SYNC / NET"]
	var execution: Dictionary = snapshot.get("execution", {})
	var frame: Dictionary = snapshot.get("presentation", {}).get("frame_time_ms", {})
	lines.append("FPS %.0f  frame P95 %s ms  sim %s  backlog %s" % [fps, _sample(frame, "p95"), _percent(execution.get("sim_wall_ratio")), _num(execution.get("backlog_ticks"))])
	var work: Dictionary = execution.get("stages", {}).get("engine_process_ms", {})
	lines.append("Local work P95 %s / frame budget %s ms  tick loop P95 %s ms" % [_sample(work, "p95"), _num(execution.get("frame_budget_ms")), _sample(execution.get("tick_loop_elapsed_ms", {}), "p95")])
	var owner: Dictionary = snapshot.get("owner_motion", {})
	var reasons: Dictionary = owner.get("prediction_reasons", {})
	var observations := 0
	for count: Variant in reasons.values():
		if count is int and count > 0: observations += count
	if owner.get("available", false):
		lines.append("Replay P95 %s ms / %s ticks  budget hits %s" % [_sample(owner.get("replay_cpu_ms", {}), "p95"), _sample(owner.get("replayed_ticks", {}), "p95"), "%d/%d since report" % [reasons.get("frame_budget", 0), observations] if observations > 0 else "—"])
	var pressure: Array[String] = []
	var budget: Variant = execution.get("frame_budget_ms")
	if (budget is int or budget is float) and budget > 0 and work.get("count", 0) > 0 and work.get("p95", 0) > budget:
		pressure.append("work exceeds frame budget")
	if execution.get("backlog_coverage", "unavailable") != "unavailable" and execution.get("backlog_ticks", 0) > 0:
		pressure.append("simulation backlog")
	if owner.get("available", false) and reasons.get("frame_budget", 0) > 0:
		pressure.append("replay budget hit")
	if not pressure.is_empty(): lines.append("Local pressure: " + "; ".join(pressure))
	var health: Dictionary = snapshot.get("sync_clock", {}).get("prediction_health", {})
	if not health.is_empty():
		var reason: String = health.get("reason", "unknown")
		var status := "STOPPED: history expired" if reason == "history_expired" else reason
		lines.append("Prediction %s  history left %s ms (%s/%s ticks)" % [status, _num(health.get("history_remaining_ms")), _num(health.get("history_remaining_ticks")), _num(health.get("history_limit_ticks"))])
		if health.get("history_expirations", 0) > 0:
			lines.append("History expired %s  recovery pending %s ms  last recovery %s ms" % [_num(health.get("history_expirations")), _num(health.get("history_stopped_ms")), _num(health.get("history_last_recovery_ms"))])
	var links: Dictionary = snapshot.get("transport", {}).get("peers", {})
	for id: Variant in links.keys().slice(0, 1):
		var link: Dictionary = links[id]
		var rtt_scope := "probe" if link.get("coverage") == "webrtc_probe" else "native"
		lines.append("RTT (%s) %s ms  jitter %s ms  native loss %s" % [rtt_scope, _num(link.get("rtt_ms")), _num(link.get("rtt_jitter_ms")), _percent(link.get("packet_loss_ratio"))])
		if link.has("probe_timeout_ratio"):
			lines.append("Probe timeout %s  sample age %s ms (not packet loss)" % [_percent(link.get("probe_timeout_ratio")), _num(link.get("sample_age_ms"))])
		if link.get("coverage") == "webrtc_probe":
			lines.append("Server SCTP " + Summary.server_sctp_text(link))
		if link.has("native_send_queue"):
			var queue: Dictionary = link.native_send_queue
			lines.append("Native pending " + Summary._native_pending_text(queue.get("availability"), queue.get("pending_bytes")))
	var delivery: Dictionary = snapshot.get("delivery", {})
	var peers: Dictionary = delivery.get("peers", {})
	if peers.is_empty(): lines.append("Delivery: %s" % ("negotiating" if delivery.get("enabled", false) else "unavailable / disabled"))
	for id: Variant in peers.keys().slice(0, 1):
		var peer: Dictionary = peers[id]
		lines.append("Delivery peer %s: ready=%s  typed=%s  profile=%s" % [str(id) if str(id).is_valid_int() else "?", peer.get("ready", false), "WINDOW_ACK" if peer.get("typed_window_ack", false) else ("legacy" if peer.get("typed_ready", false) else "negotiating"), _num(peer.get("typed_profile"))])
		var traffic: Dictionary = peer.get("traffic", {})
		var data_rate: Dictionary = traffic.get("data", {})
		lines.append("Delivery TX/RX %s/%s Mbps  %s/%s packet/s" % [_rate(data_rate.get("tx_mbps")), _rate(data_rate.get("rx_mbps")), _num(data_rate.get("tx_packets_s")), _num(data_rate.get("rx_packets_s"))])
		if detailed and traffic.get("available", false):
			var ack_rate: Dictionary = traffic.get("ack", {})
			lines.append("  ACK TX/RX %s/%s Mbps  %s/%s packet/s  interval %s ms" % [_rate(ack_rate.get("tx_mbps")), _rate(ack_rate.get("rx_mbps")), _num(ack_rate.get("tx_packets_s")), _num(ack_rate.get("rx_packets_s")), _num(traffic.get("interval_ms"))])
		var receipts: Dictionary = peer.get("packet_receipts", {})
		if receipts.get("available", false):
			var data: Dictionary = receipts.get("data", {})
			var ack: Dictionary = receipts.get("ack", {})
			lines.append("Transport missing RX data/ACK %s/%s  TX data/ACK %s/%s  report age %s ms" % [
				_percent(data.get("rx", {}).get("missing_ratio")), _percent(ack.get("rx", {}).get("missing_ratio")),
				_percent(data.get("remote_rx", {}).get("missing_ratio")), _percent(ack.get("remote_rx", {}).get("missing_ratio")), _num(receipts.get("report_age_ms"))])
			if detailed:
				for kind: String in ["data", "ack"]:
					var row: Dictionary = receipts.get(kind, {})
					var rx: Dictionary = row.get("rx", {})
					lines.append("  Transport %s TX/RX %s/%s  late/dup %s/%s  unclassified %s  grace %s ms" % [kind, _num(row.get("tx_packets")), _num(rx.get("unique_packets")), _num(rx.get("late_packets")), _num(rx.get("duplicate_packets")), _num(rx.get("unclassified_packets")), _num(receipts.get("reorder_grace_ms"))])
				lines.append("  Delivery gaps after grace; not physical loss. Native reliable/probes excluded.")
		var streams: Dictionary = peer.get("streams", {})
		if not detailed:
			var first: Variant = _total(streams, "first_sent")
			var retry: Variant = _total(streams, "retry_sent")
			var retry_ratio: Variant = float(retry) / (first + retry) if first != null and retry != null and first + retry > 0 else null
			lines.append("Delivery total TX/RX %s/%s KiB  retry %s" % [_kib(_total(streams, "bytes_sent")), _kib(_total(streams, "bytes_received")), _percent(retry_ratio)])
			continue
		var keys: Array = streams.keys().slice(0, 8)
		for key: String in keys:
			var row: Dictionary = streams.get(key, {})
			if row.is_empty(): continue
			lines.append("%s %s: idle %s ms  reassembly %s ms  size tx/rx %s/%s B" % [key, "ACK" if row.get("mode") == 1 else "RELIABLE" if row.get("mode") == 2 else "UNREL", _num(row.get("no_update_ms")), _num(row.get("reassembly_ms")), _num(row.get("last_sent_message_bytes")), _num(row.get("last_message_bytes"))])
			lines.append("  TX first/retry %s/%s pkts %s/%s B  RX %s pkts %s B dup %s" % [_num(row.get("first_sent")), _num(row.get("retry_sent")), _num(row.get("first_bytes")), _num(row.get("retry_bytes")), _num(row.get("data_received")), _num(row.get("bytes_received")), _percent(row.get("duplicate_ratio"))])
			if row.get("mode") != 1: continue
			lines.append("  retry pkt/byte %s/%s  confirmed %s  missing %s  expiry/evict %s/%s" % [_percent(row.get("retry_ratio")), _percent(row.get("retry_byte_ratio")), _percent(row.get("confirmation_ratio")), _percent(row.get("reported_missing_ratio")), _percent(row.get("expired_ratio")), _percent(row.get("evicted_ratio"))])
			if row.get("adaptive_feedback", false):
				lines.append("  ACK wait %s ms  reorder wait %s ms  retry wait %s ms" % [_num(row.get("ack_wait_mean_ms")), _num(row.get("reorder_grace_ms")), _num(row.get("effective_retry_ms"))])
			var rtt: Dictionary = row.get("ack_rtt_ms", {})
			lines.append("  ACK RTT mean/P95 %s/%s ms  jitter %s ms" % [_sample(rtt, "mean"), _sample(rtt, "p95"), _sample(rtt, "jitter")])
	if peers.size() > 1: lines.append("+ %d peers in telemetry" % (peers.size() - 1))
	lines.append("Timing: elapsed, not CPU %. Counters: connection total except replay hits since report. — = unmeasured")
	return "\n".join(lines)

static func _num(value: Variant) -> String:
	return str(snappedf(float(value), 0.1)) if value is int or value is float else "—"

static func _percent(value: Variant) -> String:
	return "%.1f%%" % (float(value) * 100.0) if value is int or value is float else "—"

static func _sample(value: Dictionary, key: String) -> String:
	return _num(value.get(key)) if value.get("count", 0) > 0 else "—"

# Aggregate counters, not averages of per-channel percentages. Missing fields
# keep the total unknown rather than silently reporting a partial sum.
static func _total(streams: Dictionary, field: String) -> Variant:
	var found := false
	var total := 0.0
	for value: Dictionary in streams.values():
		if value.is_empty(): continue
		var count: Variant = value.get(field)
		if not (count is int or count is float): return null
		found = true
		total += float(count)
	return total if found else null

static func _kib(value: Variant) -> String:
	return _num(float(value) / 1024.0) if value != null else "—"

static func _rate(value: Variant) -> String:
	return "%.3f" % float(value) if value is int or value is float else "—"
