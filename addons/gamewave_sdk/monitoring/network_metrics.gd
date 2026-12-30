## Network measurements collected on the game side of a packet transport.
##
## RTT can be supplied directly by a transport or measured with a probe id.
## Packet loss is explicit because a generic transport cannot reliably infer a
## loss from sequence gaps when it supports reordering or retransmission.
class_name GameWaveNetworkMetrics
extends RefCounted

const MetricWindow := preload("res://addons/gamewave_sdk/monitoring/metric_window.gd")

## Maximum number of unfinished RTT probes and, separately, input acknowledgements.
const MAX_PENDING_PROBES := 256

## Round-trip time samples in milliseconds.
var rtt_ms: MetricWindow
## Samples of the time from sending an input until the authority acknowledged it, in milliseconds.
var input_ack_ms: MetricWindow
var _pending_probes: Dictionary = {}
var _pending_input_acks: Dictionary = {}
var _interval_started_ms := 0
var _sent_packets := 0
var _received_packets := 0
var _lost_packets := 0
var _loss_observed := false
var _send_observed := false
var _receive_observed := false
var _rejected_packets := 0
var _out_of_order_packets := 0
var _sent_bytes := 0
var _received_bytes := 0
var _sent_by_delivery: Dictionary = {}
var _received_by_delivery: Dictionary = {}
var _last_rtt_observed_ms := -1
var _last_ack_at_ms := -1
var _max_ack_start_ms := -1
var _max_ack_end_ms := -1


## Creates the metrics with [param window_size] samples per window.
func _init(window_size: int = MetricWindow.DEFAULT_WINDOW_SIZE) -> void:
	rtt_ms = MetricWindow.new(window_size)
	input_ack_ms = MetricWindow.new(window_size)
	_interval_started_ms = Time.get_ticks_msec()


## Records an RTT in ms (0 to 60000). Returns false if out of range.
func record_rtt(milliseconds: float) -> bool:
	if not is_finite(milliseconds) or milliseconds < 0.0 or milliseconds > 60000.0:
		return false
	rtt_ms.add(milliseconds)
	_last_rtt_observed_ms = Time.get_ticks_msec()
	return true


## Starts timing a probe; see [method GameWaveMonitoring.begin_rtt_probe].
func begin_rtt_probe(probe_id: Variant, sent_at_ms: int = -1) -> bool:
	if probe_id == null or _pending_probes.has(probe_id):
		return false
	if _pending_probes.size() >= MAX_PENDING_PROBES:
		return false
	_pending_probes[probe_id] = Time.get_ticks_msec() if sent_at_ms < 0 else sent_at_ms
	return true


## Finishes a probe and returns the RTT in ms, or -1.0 if unknown or out of range.
func finish_rtt_probe(probe_id: Variant, received_at_ms: int = -1) -> float:
	if not _pending_probes.has(probe_id):
		return -1.0
	var sent_at_ms := int(_pending_probes[probe_id])
	_pending_probes.erase(probe_id)
	var now_ms := Time.get_ticks_msec() if received_at_ms < 0 else received_at_ms
	var measured := float(now_ms - sent_at_ms)
	return measured if record_rtt(measured) else -1.0


## Record the time from sending a gameplay input until the authority confirms
## that exact input. This measures useful control latency, not just ping.
func begin_input_ack(input_id: Variant, sent_at_ms: int = -1) -> bool:
	if input_id == null or _pending_input_acks.has(input_id):
		return false
	if _pending_input_acks.size() >= MAX_PENDING_PROBES:
		return false
	_pending_input_acks[input_id] = Time.get_ticks_msec() if sent_at_ms < 0 else sent_at_ms
	return true


## Finishes an input acknowledgement and returns the latency in ms, or -1.0 if unknown or out of range.
func finish_input_ack(input_id: Variant, acknowledged_at_ms: int = -1) -> float:
	if not _pending_input_acks.has(input_id):
		return -1.0
	var sent_at_ms := int(_pending_input_acks[input_id])
	_pending_input_acks.erase(input_id)
	var now_ms := Time.get_ticks_msec() if acknowledged_at_ms < 0 else acknowledged_at_ms
	var measured := float(now_ms - sent_at_ms)
	if measured < 0.0 or measured > 60000.0:
		return -1.0
	input_ack_ms.add(measured)
	_last_ack_at_ms = now_ms
	if _max_ack_start_ms < 0 or measured > _max_ack_end_ms - _max_ack_start_ms:
		_max_ack_start_ms = sent_at_ms
		_max_ack_end_ms = now_ms
	return measured


## Counts a sent packet of [param byte_count] bytes (must be positive) under [param delivery]. Returns false otherwise.
func record_outbound_packet(byte_count: int, delivery: StringName = &"") -> bool:
	if byte_count <= 0:
		return false
	_send_observed = true
	_sent_packets += 1
	_sent_bytes += byte_count
	_increment_delivery(_sent_by_delivery, delivery)
	return true


## Counts a received packet of [param byte_count] bytes (must be positive) under [param delivery]. Returns false otherwise.
func record_inbound_packet(byte_count: int, delivery: StringName = &"") -> bool:
	if byte_count <= 0:
		return false
	_receive_observed = true
	_received_packets += 1
	_received_bytes += byte_count
	_increment_delivery(_received_by_delivery, delivery)
	return true


## Adds to the lost-packet counter (negative counts are ignored).
func record_packet_loss(count: int = 1) -> void:
	if count < 0: return
	_loss_observed = true
	_lost_packets += maxi(0, count)


## Adds to the rejected-packet counter.
func record_packet_rejected(count: int = 1) -> void:
	_rejected_packets += maxi(0, count)


## Adds to the out-of-order counter.
func record_out_of_order(count: int = 1) -> void:
	_out_of_order_packets += maxi(0, count)


## Returns the metrics dictionary for the current interval (RTT and ack summaries, packet and byte counters, loss rate, throughput, pending counts).
func snapshot() -> Dictionary:
	return _full_snapshot(null)


func _full_snapshot(pending: GameWaveMetricWindow.PendingSummaries) -> Dictionary:
	var elapsed_seconds := maxf(0.001, float(Time.get_ticks_msec() - _interval_started_ms) / 1000.0)
	var received_or_lost := _received_packets + _lost_packets
	return {
		"interval_start_ms": _interval_started_ms,
		"interval_end_ms": Time.get_ticks_msec(),
		"last_rtt_observed_ms": _last_rtt_observed_ms,
		"last_ack_at_ms": _last_ack_at_ms,
		"max_ack_start_ms": _max_ack_start_ms,
		"max_ack_end_ms": _max_ack_end_ms,
		"interval_seconds": elapsed_seconds,
		"rtt_ms": rtt_ms._full_summary(pending),
		"input_ack_ms": input_ack_ms._full_summary(pending),
		"send_observed": _send_observed,
		"receive_observed": _receive_observed,
		"packets_sent": _sent_packets if _send_observed else null,
		"packets_received": _received_packets if _receive_observed else null,
		"packets_lost": _lost_packets if _loss_observed else null,
		"packets_rejected": _rejected_packets,
		"packets_out_of_order": _out_of_order_packets,
		"packet_loss_observed": _loss_observed,
		"packet_loss_rate": float(_lost_packets) / float(received_or_lost) if _loss_observed and _receive_observed and received_or_lost > 0 else null,
		"bytes_sent": _sent_bytes if _send_observed else null,
		"bytes_received": _received_bytes if _receive_observed else null,
		"outbound_bytes_per_second": float(_sent_bytes) / elapsed_seconds if _send_observed else null,
		"inbound_bytes_per_second": float(_received_bytes) / elapsed_seconds if _receive_observed else null,
		"sent_by_delivery": _sent_by_delivery.duplicate(true),
		"received_by_delivery": _received_by_delivery.duplicate(true),
		"pending_rtt_probes": _pending_probes.size(),
		"pending_input_acks": _pending_input_acks.size(),
	}


## Returns [method snapshot] and starts a new interval: packet and byte counters reset, sample windows are kept.
func take_snapshot() -> Dictionary:
	var result := snapshot()
	_reset_interval()
	return result


func _take_full(pending: GameWaveMetricWindow.PendingSummaries) -> Dictionary:
	if pending == null: return take_snapshot()
	var result := _full_snapshot(pending)
	_reset_interval()
	return result


func _take_summary(include_traffic := false, pending: GameWaveMetricWindow.PendingSummaries = null) -> Dictionary:
	var received_or_lost := _received_packets + _lost_packets
	var result := {"interval_start_ms": _interval_started_ms, "interval_end_ms": Time.get_ticks_msec(),
		"rtt_ms": rtt_ms._report_summary(pending), "input_ack_ms": input_ack_ms._report_summary(pending),
		"packet_loss_rate": float(_lost_packets) / received_or_lost if _loss_observed and _receive_observed and received_or_lost > 0 else null}
	if include_traffic:
		var seconds := maxf(0.001, float(Time.get_ticks_msec() - _interval_started_ms) / 1000.0)
		result.merge({"bytes_sent": _sent_bytes if _send_observed else null, "bytes_received": _received_bytes if _receive_observed else null,
			"outbound_bytes_per_second": float(_sent_bytes) / seconds if _send_observed else null,
			"inbound_bytes_per_second": float(_received_bytes) / seconds if _receive_observed else null,
			"packets_rejected": _rejected_packets, "packets_out_of_order": _out_of_order_packets})
	_reset_interval()
	return result


## Clears all samples, pending probes and counters.
func reset() -> void:
	rtt_ms.clear()
	input_ack_ms.clear()
	_pending_probes.clear()
	_pending_input_acks.clear()
	_last_rtt_observed_ms = -1
	_last_ack_at_ms = -1
	_send_observed = false
	_receive_observed = false
	_reset_interval()


func _reset_interval() -> void:
	_loss_observed = false
	_interval_started_ms = Time.get_ticks_msec()
	_sent_packets = 0
	_received_packets = 0
	_lost_packets = 0
	_rejected_packets = 0
	_out_of_order_packets = 0
	_sent_bytes = 0
	_received_bytes = 0
	_sent_by_delivery.clear()
	_received_by_delivery.clear()
	_max_ack_start_ms = -1
	_max_ack_end_ms = -1


func _increment_delivery(target: Dictionary, delivery: StringName) -> void:
	var key := str(delivery)
	if key.is_empty():
		key = "unknown"
	target[key] = int(target.get(key, 0)) + 1
