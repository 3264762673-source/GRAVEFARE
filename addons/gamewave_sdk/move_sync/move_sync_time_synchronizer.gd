extends "res://addons/gamewave_sdk/third_party/netfox/network-time-synchronizer.gd"
## Internal SDK clock sampling, bootstrap lifecycle and correction policy.
## The vendor keeps its original clocks, scheduler and RPC wire declarations.

# Broad arithmetic envelope, not an input-admission or skew threshold.
const _MAX_CLOCK_SECONDS := 3155760000.0

# Internal elapsed clocks preserve the public vendor classes' epoch semantics.
class _MonotonicSystemClock extends NetworkClocks.SystemClock:
	func get_raw_time() -> float:
		return float(Time.get_ticks_usec()) / 1000000.0

class _MonotonicSteppingClock extends NetworkClocks.SteppingClock:
	func get_raw_time() -> float:
		return float(Time.get_ticks_usec()) / 1000000.0

var _sync_peer: MultiplayerPeer
var _initial_sync_pending := false

func _init() -> void:
	_clock = _MonotonicSystemClock.new()

func _enter_tree() -> void:
	# The existing synchronizer Autoload enters before game startup. Inject
	# elapsed-time ownership without replacing the vendor scheduler Autoload.
	if get_parent() == get_tree().root and name == "NetworkTimeSynchronizer":
		var time := get_tree().root.get_node_or_null("NetworkTime") as _NetworkTime
		if time != null:
			time._clock = _MonotonicSteppingClock.new()
			_install_isolated_tickrate_adapter(time)


func _install_isolated_tickrate_adapter(time: _NetworkTime) -> void:
	if not preload("res://addons/gamewave_sdk/platform/contracts/common/capability_launch.gd")._is_isolated_desktop(): return
	# Autoloads can all enter the tree before Netfox creates the handshake in _ready.
	if not time.is_node_ready():
		var install := _install_isolated_tickrate_adapter.bind(time)
		if not time.ready.is_connected(install):
			time.ready.connect(install, CONNECT_ONE_SHOT)
		return
	if not is_inside_tree() or time.get_parent() != get_tree().root: return
	var handshake := time._tickrate_handshake
	if not is_instance_valid(handshake):
		push_error("NetworkTime is ready without a tickrate handshake")
		return
	var adapter: Script = load("res://addons/gamewave_sdk/move_sync/isolated_tickrate_handshake.gd")
	if handshake.get_script() == adapter: return
	var action: int = handshake.mismatch_action
	handshake.set_script(adapter)
	handshake.mismatch_action = action


func start() -> void:
	if _active:
		return
	_generation += 1
	_awaiting_samples.clear()
	_clock.set_time(0.)
	_offset = 0.0
	_rtt = 0.0
	_rtt_jitter = 0.0
	_initial_sync_pending = false

	if not multiplayer.is_server():
		_active = true
		_sync_peer = multiplayer.multiplayer_peer
		_sample_buffer = _RingBuffer.new(sync_samples)

		_initial_sync_pending = true
		# Reuse the existing correlated probes and retry loop for bootstrap.
		_loop()

## Stop the time synchronization loop.
func stop() -> void:
	_generation += 1
	_active = false
	_initial_sync_pending = false
	_offset = 0.0
	_rtt = 0.0
	_rtt_jitter = 0.0
	_sync_peer = null
	_awaiting_samples.clear()
	if _sample_buffer != null: _sample_buffer.clear()

func _loop() -> void:
	var generation := _generation
	_logger.info("Time sync loop started! Initial timestamp: %ss", [_clock.get_time()])
	while _active and generation == _generation:
		if multiplayer.is_server():
			return stop()
		if not _owns_sync():
			return

		_send_ping.rpc_id(1, _begin_sample())

		await get_tree().create_timer(sync_interval).timeout

func _begin_sample() -> int:
	var sample := NetworkClockSample.new()
	# Probe endpoints stay in raw monotonic coordinates while the reference
	# clock is corrected by other in-flight replies.
	sample.ping_sent = _clock.get_raw_time()
	var idx := _sample_idx
	_awaiting_samples[idx] = sample
	_sample_idx += 1
	return idx

func _valid_clock_value(value: float) -> bool:
	return is_finite(value) and absf(value) <= _MAX_CLOCK_SECONDS

func _valid_sample(sample: NetworkClockSample) -> bool:
	return sample != null and _valid_clock_value(sample.ping_sent) \
		and _valid_clock_value(sample.pong_received) and _valid_clock_value(sample.ping_received) \
		and _valid_clock_value(sample.pong_sent) and sample.ping_received >= 0.0 \
		and sample.pong_sent >= sample.ping_received \
		and _valid_clock_value(sample.get_rtt()) and sample.get_rtt() >= 0.0 \
		and _valid_clock_value(sample.get_offset())

func _owns_sync() -> bool:
	if not _active: return false
	if _sync_peer != multiplayer.multiplayer_peer or _sync_peer == null \
			or _sync_peer.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
		stop()
		return false
	var native := _sync_peer as ENetMultiplayerPeer
	if native != null:
		# ENet releases channels before MultiplayerPeer publishes disconnection.
		var remote := native.get_peer(1)
		if remote == null or not remote.is_active() \
				or remote.get_state() != ENetPacketPeer.STATE_CONNECTED or remote.get_channels() <= 1:
			stop()
			return false
	return true

func _discipline_clock() -> void:
	if not _owns_sync() or _sample_buffer == null: return
	# Sort a copy: the ring's insertion order must keep aging out old probes.
	var sorted_samples: Array = _sample_buffer.get_data().duplicate()
	for sample: NetworkClockSample in sorted_samples:
		if not _valid_sample(sample):
			_sample_buffer.clear()
			return
	sorted_samples.sort_custom(
		func(a: NetworkClockSample, b: NetworkClockSample):
			return a.get_rtt() < b.get_rtt()
	)
	# Revalidate buffered data as well as wire ingress. Publish no partial
	# clock/metric update if a calculation cannot produce a valid correction.
	var offset := 0.0
	var offset_weight := 0.0
	for sample: NetworkClockSample in sorted_samples:
		var w := 1.0 / maxf(sample.get_rtt(), 0.001)
		var term := sample.get_offset() * w
		var next_offset := offset + term
		var next_weight := offset_weight + w
		if not is_finite(w) or w <= 0.0 or not is_finite(term) \
				or not is_finite(next_offset) or not is_finite(next_weight) or next_weight <= 0.0:
			_sample_buffer.clear()
			return
		offset = next_offset
		offset_weight = next_weight
	if sorted_samples.is_empty() or not is_finite(offset_weight) or offset_weight <= 0.0: return
	offset /= offset_weight
	if not _valid_clock_value(offset) or not _valid_clock_value(_clock.offset): return
	# Samples estimate the absolute raw-to-server mapping. Compare that mapping
	# with the CURRENT reference offset; never reapply a cached correction.
	offset -= _clock.offset
	if not _valid_clock_value(offset) or adjust_steps <= 0: return
	var initial := _initial_sync_pending
	# Nonnegative one-way delays bound the raw-to-server mapping. Once synced,
	# a current mapping inside the best probe's interval is still plausible:
	# even a whole window of queued pongs is not evidence of clock drift.
	var best: NetworkClockSample = sorted_samples.front()
	var lower := best.pong_sent - best.pong_received
	var upper := best.ping_received - best.ping_sent
	if lower > upper or not _valid_clock_value(lower) or not _valid_clock_value(upper): return
	if not initial:
		# Move only as far as the nearest feasible bound. A tiny drift beyond
		# an interval must not authorize its midpoint's large queueing bias.
		offset = clampf(_clock.offset, lower, upper) - _clock.offset
	var panic := not initial and absf(offset) > panic_threshold
	var nudge := offset if initial or panic else offset / adjust_steps
	var next_clock_offset := _clock.offset + nudge
	var next_time := _clock.get_raw_time() + next_clock_offset
	var remaining := 0.0 if initial or panic else offset - nudge
	var rtt_min: float = sorted_samples.front().get_rtt()
	var rtt_max: float = sorted_samples.back().get_rtt()
	var next_rtt := rtt_min / 2.0 + rtt_max / 2.0
	var next_jitter := (rtt_max - rtt_min) / 2.0
	if not _valid_clock_value(nudge) or not _valid_clock_value(next_clock_offset) \
			or not _valid_clock_value(next_time) or not _valid_clock_value(remaining) \
			or not _valid_clock_value(next_rtt) or not _valid_clock_value(next_jitter): return
	_clock.adjust(nudge)
	_rtt = next_rtt
	_rtt_jitter = next_jitter
	_offset = remaining
	if initial:
		# Publish once before the signal: listeners may stop/restart reentrantly.
		_initial_sync_pending = false
		on_initial_sync.emit()
		return
	if panic:
		_sample_buffer.clear()
		_awaiting_samples.clear()
		_logger.warning("Offset %ss is above panic threshold %ss! Resetting clock", [offset, panic_threshold])
		on_panic.emit(offset)
	else:
		_logger.trace("Adjusted clock by %.2fms, offset: %.2fms, new time: %.4fss", [nudge * 1000., offset * 1000., _clock.get_time()])

@rpc("any_peer", "call_remote", "unreliable")
func _send_pong(idx: int, ping_received: float, pong_sent: float) -> void:
	if not _owns_sync() or multiplayer.get_remote_sender_id() != 1: return
	var pong_received := _clock.get_raw_time()

	if not _awaiting_samples.has(idx):
		# Sample was dropped mid-flight during a panic episode
		return

	var sample := _awaiting_samples[idx] as NetworkClockSample
	sample.ping_received = ping_received
	sample.pong_sent = pong_sent
	sample.pong_received = pong_received

	# Once a sample is done, remove from in-flight samples and move to sample buffer
	_awaiting_samples.erase(idx)
	# A malformed reply must not poison every later clock correction.
	if not _valid_sample(sample):
		return
	_logger.trace("Received sample: %s", [sample])
	_sample_buffer.push(sample)

	# Discipline clock based on new sample
	_discipline_clock()

@rpc("any_peer", "call_remote", "reliable")
@warning_ignore("unused_parameter")
func _set_timestamp(timestamp: float) -> void:
	# Legacy replies have no request identity and cannot belong to a proven
	# generation. New clients bootstrap only from a current probe ID. Keep
	# this RPC and the server's legacy responder wire-compatible with old peers.
	pass
