extends RefCounted

# Internal bounded stream observations. Sequence gaps are not packet-loss proof.
const MetricWindow :=  preload("metric_window.gd")
const LIMIT := 64

class Stream extends RefCounted:
	var connection_incarnation := ""
	var sequence := -1
	var authority_tick := -1
	var local_tick := -1
	var epoch := -1
	var received_at_ms := -1
	var accepted := 0
	var stale := 0
	var gaps := 0
	var attempted := 0
	var sent := 0
	var failed := 0
	var sent_ticks := 0
	var last_sent_at_ms := -1
	var send_interval := MetricWindow.new()
	var tick_rate := 0.0
	var interval := MetricWindow.new()
	var tick_age := MetricWindow.new()
	var processing := MetricWindow.new()
	var input_age := MetricWindow.new()
	var input_rejected := 0
	var drawn_sequence := -1
	var draw_frames := 0
	var draw_lag_frames := 0
	var received_to_draw := MetricWindow.new()
	var since_ms := Time.get_ticks_msec()
	var simulation_active := false
	var simulation_baseline := -1.0
	var simulation_latest := -1.0
	var simulation_since_ms := -1

	func snapshot(now: int) -> Dictionary:
		return _full_snapshot(now, null)

	func _full_snapshot(now: int, pending: GameWaveMetricWindow.PendingSummaries) -> Dictionary:
		return {"connection_incarnation": connection_incarnation, "epoch": epoch, "latest_sequence": sequence, "authority_tick": authority_tick,
			"local_tick": local_tick, "tick_rate": tick_rate, "accepted": accepted,
			"stale_or_duplicate": stale, "unobserved_sequence_steps": gaps,
			"last_received_at_ms": received_at_ms,
			"progress_age_ms": -1 if received_at_ms < 0 else maxi(0, now - received_at_ms),
			"arrival_interval_ms": interval._full_summary(pending), "tick_age_estimate_ms": tick_age._full_summary(pending),
			"age_source": "synchronized_tick_estimate_not_one_way_network_latency",
			"processing_ms": processing._full_summary(pending), "send_attempts": attempted,
			"send_accepted": sent, "distinct_sent_ticks": sent_ticks,
			"last_sent_at_ms": last_sent_at_ms, "send_interval_ms": send_interval._full_summary(pending), "send_failed": failed, "input_age_ticks": input_age._full_summary(pending),
			"simulation_active": simulation_active,
			"simulation_seconds_delta": -1.0 if simulation_baseline < 0 else simulation_latest - simulation_baseline,
			"simulation_wall_seconds": -1.0 if simulation_since_ms < 0 else float(now - simulation_since_ms) / 1000.0,
			"sim_wall_ratio": -1.0 if not simulation_active or simulation_since_ms < 0 or now <= simulation_since_ms else (simulation_latest - simulation_baseline) * 1000.0 / float(now - simulation_since_ms),
			"input_rejected": input_rejected, "drawn_sequence": drawn_sequence,
			"draw_frames": draw_frames, "draw_lag_frames": draw_lag_frames,
			"received_to_draw_ms": received_to_draw._full_summary(pending), "render_coverage": "draw_callback_not_gpu_present", "interval_start_ms": since_ms, "interval_end_ms": now}

	func reset_interval(now: int) -> void:
		accepted = 0; stale = 0; gaps = 0; attempted = 0; sent = 0; failed = 0; input_rejected = 0; sent_ticks = 0
		since_ms = now
		draw_frames = 0; draw_lag_frames = 0
		if simulation_latest >= 0:
			simulation_baseline = simulation_latest; simulation_since_ms = now
		for window in [interval, tick_age, processing, input_age, received_to_draw, send_interval]: window.clear()

var _streams: Dictionary[String, Stream] = {}
var omitted := 0

func _stream(id: String, epoch: int) -> Stream:
	if id.is_empty() or id.length() > 96: return null
	var stream: Stream = _streams.get(id)
	if stream != null and stream.epoch != epoch:
		_streams.erase(id); stream = null
	if stream == null:
		if _streams.size() >= LIMIT:
			omitted += 1; return null
		stream = Stream.new(); stream.epoch = epoch; _streams[id] = stream
	return stream

func bind(id: String, incarnation: String, epoch: int) -> void:
	if incarnation.is_empty() or incarnation.length() > 96: return
	var stream: Stream = _streams.get(id)
	if stream != null and not stream.connection_incarnation.is_empty() and stream.connection_incarnation != incarnation:
		_streams.erase(id)
	stream = _stream(id, epoch)
	if stream != null: stream.connection_incarnation = incarnation

func received(id: String, sequence: int, authority: int, local: int, rate: float,
		epoch: int, processing_ms: float, now: int = -1, applied: bool = true) -> void:
	if sequence < 0 or authority < 0 or local < 0 or not is_finite(rate) or rate <= 0: return
	var stream := _stream(id, epoch)
	if stream == null: return
	if not applied or sequence <= stream.sequence:
		stream.stale += 1; return
	if now < 0: now = Time.get_ticks_msec()
	if stream.received_at_ms >= 0: stream.interval.add(float(maxi(0, now - stream.received_at_ms)))
	if stream.sequence >= 0: stream.gaps += maxi(0, sequence - stream.sequence - 1)
	stream.sequence = sequence; stream.authority_tick = authority; stream.local_tick = local
	stream.tick_rate = rate; stream.received_at_ms = now; stream.accepted += 1
	stream.tick_age.add(float(local - authority) * 1000.0 / rate)
	if is_finite(processing_ms) and processing_ms >= 0: stream.processing.add(processing_ms)

func sent(id: String, sequence: int, tick: int, epoch: int, status: Error) -> void:
	var stream := _stream(id, epoch)
	if stream == null: return
	stream.attempted += 1
	if status == OK:
		stream.sent += 1
		if sequence > stream.sequence:
			var now := Time.get_ticks_msec()
			if stream.last_sent_at_ms >= 0: stream.send_interval.add(float(now - stream.last_sent_at_ms))
			stream.last_sent_at_ms = now; stream.sent_ticks += 1
			stream.sequence = sequence; stream.authority_tick = tick
	else: stream.failed += 1

func input(id: String, proposed: int, authority: int, epoch: int, accepted: bool) -> void:
	var stream := _stream(id, epoch)
	if stream == null: return
	stream.input_age.add(float(authority - proposed))
	if not accepted: stream.input_rejected += 1

func simulation(id: String, seconds: float, active: bool, now: int = -1) -> void:
	if not is_finite(seconds) or seconds < 0: return
	var stream := _stream(id, 0)
	if stream == null: return
	if now < 0: now = Time.get_ticks_msec()
	if stream.simulation_baseline < 0 or seconds < stream.simulation_latest or active != stream.simulation_active:
		stream.simulation_baseline = seconds; stream.simulation_since_ms = now
	stream.simulation_latest = seconds; stream.simulation_active = active

func presented(id: String, sequence: int, epoch: int, now: int = -1) -> void:
	var stream: Stream = _streams.get(id)
	if stream == null or stream.epoch != epoch or sequence < 0 or sequence > stream.sequence: return
	if now < 0: now = Time.get_ticks_msec()
	stream.draw_frames += 1
	if sequence < stream.sequence: stream.draw_lag_frames += 1
	if sequence > stream.drawn_sequence:
		if sequence == stream.sequence and stream.received_at_ms >= 0:
			stream.received_to_draw.add(float(maxi(0, now - stream.received_at_ms)))
		stream.drawn_sequence = sequence

func snapshot(reset := false, now: int = -1) -> Dictionary:
	return _full_snapshot(reset, now, null)

func _full_snapshot(reset: bool, now: int, pending: GameWaveMetricWindow.PendingSummaries) -> Dictionary:
	if now < 0: now = Time.get_ticks_msec()
	var result := {}
	for id: String in _streams:
		result[id] = _streams[id]._full_snapshot(now, pending) if pending != null else _streams[id].snapshot(now)
		if reset: _streams[id].reset_interval(now)
	return {"streams": result, "omitted_streams": omitted}

func _discard_interval() -> int:
	var now := Time.get_ticks_msec()
	for stream: Stream in _streams.values(): stream.reset_interval(now)
	return _streams.size()

func _take_summary() -> Dictionary:
	var result := {"observed_streams": _streams.size(), "omitted_streams": omitted,
		"accepted": 0, "stale_or_duplicate": 0, "send_failed": 0, "input_rejected": 0}
	for stream: Stream in _streams.values():
		result.accepted += stream.accepted
		result.stale_or_duplicate += stream.stale
		result.send_failed += stream.failed
		result.input_rejected += stream.input_rejected
	_discard_interval()
	return result

func retire(id: String) -> void:
	_streams.erase(id)
