extends RefCounted

# Reserved SDK-only negotiated channel. Never reads game channels or drives recovery.
# RTT includes both endpoint scheduling. Timeout rate is NOT SCTP/IP packet loss.
const CHANNEL_ID := 31
const PERIOD_US := 1000000
const TIMEOUT_US := 3000000
const WINDOW := 60
const ECHO_BYTES := 17
const SCTP_ECHO_BYTES := 25
# Legacy responders echo the sequence verbatim. Reserve its top bit to opt in
# without changing the request size or the legacy RTT reply.
const WANT_SERVER_SCTP := 1 << 63
var _channel: Variant
var _client := false
var _server_metrics: Callable
var _nonce := Crypto.new().generate_random_bytes(8)
var _sequence := 0
var _pending: Dictionary = {}
var _samples: Array[float] = []
var _outcomes: Array[int] = []
var _last_send := -PERIOD_US
var _last_echo := -PERIOD_US
var _last_poll := -1
var _max_poll_gap_us := 0
var _last_sample := -1
var _sctp_request_at := -1
var _cwnd := 0
var _flight_size := 0
var _send_errors := 0
var _closed := false

func start(connection: WebRTCPeerConnection, client := false) -> void:
	_client = client
	if not client and connection.has_method("get_sctp_send_metrics"):
		_server_metrics = Callable(connection, "get_sctp_send_metrics")
	_channel = connection.create_data_channel("gamewave-link-v1", {
		"negotiated": true, "id": CHANNEL_ID, "ordered": false, "maxRetransmits": 0})

func poll(now: int = Time.get_ticks_usec()) -> void:
	if _closed or _channel == null or _channel.get_ready_state() != WebRTCDataChannel.STATE_OPEN: return
	if _last_poll >= 0: _max_poll_gap_us = maxi(_max_poll_gap_us, now - _last_poll)
	_last_poll = now
	# A malicious or busy endpoint cannot make observation drain unbounded work.
	for _index in range(mini(8, _channel.get_available_packet_count())):
		var packet: PackedByteArray = _channel.get_packet()
		if packet.size() not in [ECHO_BYTES, SCTP_ECHO_BYTES]: continue
		if packet.size() == ECHO_BYTES and packet[0] == 0 and now - _last_echo >= PERIOD_US / 4:
			_last_echo = now
			if _channel.get_buffered_amount() <= 4096:
				_echo(packet)
		elif packet[0] == 1 and packet.slice(1, 9) == _nonce:
			var sequence := packet.decode_u64(9)
			if packet.size() == SCTP_ECHO_BYTES and (not _client or sequence >= 0): continue
			if not _pending.has(sequence): continue
			var sent_at := int(_pending[sequence])
			var elapsed := now - sent_at
			_pending.erase(sequence)
			_outcome(1 if elapsed >= TIMEOUT_US else 0)
			if elapsed >= TIMEOUT_US: continue
			if packet.size() == SCTP_ECHO_BYTES and sent_at > _sctp_request_at and packet.decode_u32(ECHO_BYTES) > 0:
				_sctp_request_at = sent_at
				_cwnd = packet.decode_u32(ECHO_BYTES)
				_flight_size = packet.decode_u32(ECHO_BYTES + 4)
			_samples.append(elapsed / 1000.0)
			if _samples.size() > WINDOW: _samples.pop_front()
			_last_sample = now
	for sequence: int in _pending.keys():
		if now - int(_pending[sequence]) >= TIMEOUT_US:
			_pending.erase(sequence)
			_outcome(1)
	if now - _last_send < PERIOD_US or _pending.size() >= 4: return
	_last_send = now
	if _channel.get_buffered_amount() > 4096: return
	_sequence += 1
	var sequence := _sequence | WANT_SERVER_SCTP if _client else _sequence
	var packet := PackedByteArray([0])
	packet.append_array(_nonce)
	packet.resize(ECHO_BYTES)
	packet.encode_u64(9, sequence)
	if _channel.put_packet(packet) == OK: _pending[sequence] = now
	else: _send_errors += 1

func _echo(packet: PackedByteArray) -> void:
	packet[0] = 1
	if packet.decode_u64(9) < 0:
		var sample := _read_server_sctp()
		if not sample.is_empty():
			packet.resize(SCTP_ECHO_BYTES)
			packet.encode_u32(ECHO_BYTES, sample[0])
			packet.encode_u32(ECHO_BYTES + 4, sample[1])
	if _channel.put_packet(packet) != OK: _send_errors += 1

func _read_server_sctp() -> PackedInt64Array:
	if not _server_metrics.is_valid(): return PackedInt64Array()
	var sample: Variant = _server_metrics.call()
	if sample is PackedInt64Array and sample.size() == 2 and sample[0] > 0 and sample[0] <= 0xffffffff and sample[1] >= 0 and sample[1] <= 0xffffffff:
		return sample
	return PackedInt64Array()

func _outcome(timeout: int) -> void:
	_outcomes.append(timeout)
	if _outcomes.size() > WINDOW: _outcomes.pop_front()

func snapshot(now: int = Time.get_ticks_usec()) -> Dictionary:
	var result := {"coverage": "webrtc_probe", "measurement": "unreliable_echo_endpoint_scheduling_included",
		"probe_timeout_ms": TIMEOUT_US / 1000, "probe_completed": _outcomes.size(),
		"pending_probes": _pending.size(), "send_errors": _send_errors,
		"max_poll_gap_ms": _max_poll_gap_us / 1000.0, "closed": _closed,
		"native_packet_loss": "unavailable", "sample_count": _samples.size(),
		"availability": "closed" if _closed else "unavailable" if _channel == null else "warming" if _samples.is_empty() else "available"}
	if not _outcomes.is_empty():
		var lost := 0
		for value: int in _outcomes: lost += value
		result["probe_timeout_ratio"] = float(lost) / _outcomes.size()
	if not _samples.is_empty():
		var mean := 0.0
		for value: float in _samples: mean += value
		mean /= _samples.size()
		var variance := 0.0
		var jitter := 0.0
		for index: int in range(_samples.size()):
			variance += pow(_samples[index] - mean, 2)
			if index > 0: jitter += absf(_samples[index] - _samples[index - 1])
		result["rtt_ms"] = _samples[-1]
		result["rtt_mean_ms"] = mean
		result["rtt_variance_ms2"] = variance / _samples.size()
		if _samples.size() > 1: result["rtt_jitter_ms"] = jitter / (_samples.size() - 1)
		result["sample_age_ms"] = (now - _last_sample) / 1000.0
	result["server_sctp"] = "unavailable"
	if not _closed and _client and _sctp_request_at >= 0:
		var age := now - _sctp_request_at
		result["server_sctp"] = "stale" if age >= TIMEOUT_US else "available"
		result["sctp_sample_age_upper_bound_ms"] = age / 1000.0
		result["cwnd"] = _cwnd
		result["flight_size"] = _flight_size
	elif not _closed and not _client:
		var sample := _read_server_sctp()
		if not sample.is_empty():
			result["server_sctp"] = "available"
			result["cwnd"] = sample[0]
			result["flight_size"] = sample[1]
	return result

func close() -> void:
	_closed = true
	_pending.clear()
	_server_metrics = Callable()
	if _channel != null: _channel.close()
	_channel = null
