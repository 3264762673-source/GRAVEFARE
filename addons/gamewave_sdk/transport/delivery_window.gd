extends RefCounted
## Internal window owner. Clock and packet submission are injected for deterministic tests.
## Wire ACKs confirm complete reassembly, not gameplay installation or persistence.
signal received(peer: int, stream: String, bytes: PackedByteArray)
signal submitted(peer: int, stream: String, batch: int)
const WebRTCFlow := preload("./delivery_webrtc_flow.gd")
var _flows: Dictionary[int, WebRTCFlow] = {}

func enable_webrtc_flow(peer: int) -> void:
	if not _flows.has(peer): _flows[peer] = WebRTCFlow.new()

const DEFAULT_WIRE := 1024
const MIN_WIRE := 900
const MAX_WIRE := 1400
var _wire_limits: Dictionary[int, int] = {}
var _piece_sizes: Dictionary[int, Dictionary] = {}
const MAX_STREAMS := 64
const MAX_PEER_BYTES := 4194304
const NATIVE_FRAME_BYTES := 79
const SHORT_FRAME_BYTES := 512
const MAX_SEQUENCE := 2147483647
const ACK_INTERVAL := 50
const ADAPTIVE_ACK_MIN_MS := 10
const ADAPTIVE_ACK_MAX_MS := 25
const ADAPTIVE_ACK_BYTES := 4096
const SNAPSHOT_FLIGHTS := 3
const SNAPSHOT_PROBE_MS := 180
const ENET_PROBE_MS := 50
# A quiet return path can hide successful delivery. Keep a bounded cadence
# near 30 Hz briefly, only when independent traffic went quiet with the ACKs.
const ENET_QUIET_PROBE_MS := 30
const ENET_QUIET_SKEW_MS := 100
const ENET_QUIET_GRACE_MS := 2000
const ENET_QUIET_CREDIT := 128 * 1024
const ENET_DRAIN_MS := 1500
const ENET_DRAIN_PROBE_MS := 100

func snapshot_backlogged(peer: int, key: String) -> bool:
	if not _flows.has(peer) or not _peers.has(peer): return false
	var stream: Stream = _peers[peer].streams.get(key)
	return stream != null and _policies[key]._pace_latest_snapshots and stream.flights.size() >= SNAPSHOT_FLIGHTS

class Batch extends RefCounted:
	# Immutable framed size for eligible shorts; zero for other batches.
	var short_frame_bytes := 0
	var sequence: int
	var created: int
	var bytes: PackedByteArray
	var cursor := 0
	var last_attempt := -100000
	var first_submitted := -1
	var replacement_key := PackedByteArray()
	var superseded := false
	var retried := false
	var repair_due := -1
	var repair_end := -1
	var repair_selective := false
	var last_selective_ms := -100000
	var admitted := false
	var acknowledged := false
	var confirmed_parts: Dictionary[int, bool] = {}
	var partial_repairs: Array[int] = []
	var partial_sent: Dictionary[int, int] = {}
	var initial_sent: Dictionary[int, int] = {}
	var partial_timeout := false
	var partial_last_attempt := -1
	var partial_evidence := 0

class Flight extends RefCounted:
	var created: int
	var count: int
	var parts: Dictionary[int, int] = {}
	var admitted := false

class Assembly extends RefCounted:
	var created: int
	var size: int
	var pieces: Array[PackedByteArray] = []
	var present: Dictionary[int, bool] = {}
	var highest := -1
	var holes: Dictionary[int, int] = {}
	var reported_holes: Dictionary[int, bool] = {}
	var feedback_since := -1

class Stream extends RefCounted:
	var last_snapshot_start := -SNAPSHOT_PROBE_MS
	# Start of the current ENet feedback gap. A missing older ACK alone must
	# not throttle a healthy stream with several flights per round trip.
	var enet_progress_ms := -1
	# Only a complete ACK can establish return-path history. A first send
	# starts the timeout clock but does not qualify as a received ACK.
	var enet_ack_ms := -1
	var enet_drain_until := -1
	var enet_fresh_ms := 0
	var batches_started := 0
	var retry_bytes := 0
	var batches_staged := 0
	var batches_submitted := 0
	var expired_unconfirmed := 0
	var evicted_unconfirmed := 0
	var unsent_discarded := 0
	var cancelled := 0
	var duplicate_fragments := 0
	var stale_fragments := 0
	var missing_fragment_observations := 0
	var reported_fragment_observations := 0
	var ack_rtt: Array[float] = []
	var ack_rtt_samples := 0
	var data_sent := 0
	var data_received := 0
	var retry_sent := 0
	var bytes_sent := 0
	var bytes_received := 0
	var ack_entries_sent := 0
	var ack_entries_received := 0
	var partial_ack_sent := 0
	var partial_ack_received := 0
	var batches_acked := 0
	var messages_received := 0
	var last_message_bytes := -1
	var last_sent_message_bytes := -1
	var last_received_ms := -1
	var last_reassembly_ms := -1
	var next := 1
	var highest := 0
	var outgoing: Array[Batch] = []
	var incoming: Dictionary[int, Assembly] = {}
	var flights: Dictionary[int, Flight] = {}
	var receipts: Dictionary[int, int] = {}
	var ack_cursor := 0
	var reorder_ms := 0.0
	var reorder_variation_ms := 0.0
	var reorder_samples := 0
	var partial_feedback_deferred := 0
	var ack_wait_total_ms := 0
	var ack_wait_max_ms := 0
	var ack_wait_samples := 0
	var feedback_sent: Dictionary[int, int] = {}
	var feedback_version: Dictionary[int, int] = {}
	var closed: Dictionary[int, bool] = {}

## Internal pending bookkeeping for one ACK entry, committed after native acceptance.
class FeedbackCommit extends RefCounted:
	var stream_key: String
	var stream: Stream
	var sequence: int
	var version: int
	var cursor: int
	var queued_since: int
	var holes: Array[int] = []

class Peer extends RefCounted:
	var streams: Dictionary[String, Stream] = {}
	var last_unreliable_ms := -1
	var unreliable_resumed_ms := -1
	var short_streams: Dictionary[String, int] = {}
	var short_rotation := 0
	var enet_short_due := false
	var partial_pumping := false
	var tokens := 2700.0
	var updated: int
	var next_ack := 0
	var last_ack_attempt := -100000
	var ack_pending_bytes := 0
	var ack_packets_sent := 0
	var ack_bytes_sent := 0
	var ack_submit_blocked := 0
	var rotation := 0
	var ack_rotation := 0
	var partial_rotation := 0
	var feedback_commit := 0
	var inflight_bytes := 0
	var feedback_ms := 0.0
	var variation_ms := 0.0
	var retry_floor_ms := 0
	var backoff_since := -1
	var next_backoff_at := 0

var _policies: Dictionary[String, DeliveryPolicy] = {}
var _peers: Dictionary[int, Peer] = {}

# The scoped session installs the bilateral budget before allocating batches.
func set_wire_limit(peer: int, limit: int) -> Error:
	if limit < MIN_WIRE or limit > MAX_WIRE: return ERR_INVALID_PARAMETER
	if _peers.has(peer): return ERR_ALREADY_IN_USE
	_wire_limits[peer] = limit
	_piece_sizes.erase(peer)
	return OK

func wire_limit(peer: int) -> int:
	return _wire_limits.get(peer, DEFAULT_WIRE)

func piece_bytes(peer: int, stream: String) -> int:
	if not _policies.has(stream): return 0
	if not _piece_sizes.has(peer): _piece_sizes[peer] = {}
	if not _piece_sizes[peer].has(stream):
		# Variant integer slots have a fixed size in this bounded protocol.
		# PackedByteArray payloads round up to four bytes, including UTF-8 keys.
		var header := var_to_bytes([0, stream, MAX_SEQUENCE, 1, MAX_SEQUENCE, MAX_SEQUENCE, MAX_PEER_BYTES, PackedByteArray()]).size()
		_piece_sizes[peer][stream] = ((wire_limit(peer) - header) / 4) * 4
	return _piece_sizes[peer][stream]

func configure(stream: String, policy: DeliveryPolicy) -> Error:
	if policy != null and policy.mode == DeliveryPolicy.Mode.RELIABLE: return ERR_INVALID_PARAMETER
	if stream.is_empty() or stream.to_utf8_buffer().size() > 48 or policy == null or not policy.is_valid(): return ERR_INVALID_PARAMETER
	if not _policies.has(stream) and _policies.size() >= MAX_STREAMS: return ERR_OUT_OF_MEMORY
	# Reconfiguration requires no live state; sequence numbers must not be reused.
	for peer: Peer in _peers.values():
		if peer.streams.has(stream): return ERR_ALREADY_IN_USE
	_policies[stream] = policy.copy()
	return OK

func _stream(peer: int, stream: String, now: int) -> Stream:
	if not _peers.has(peer):
		var owner := Peer.new(); owner.updated = now; _peers[peer] = owner
	if not _peers[peer].streams.has(stream): _peers[peer].streams[stream] = Stream.new()
	return _peers[peer].streams[stream]

func send(peer: int, stream: String, bytes: PackedByteArray, now: int, replacement_key := PackedByteArray(), enet := false) -> int:
	if not _policies.has(stream) or bytes.is_empty() or bytes.size() > _policies[stream]._wire_message_limit(): return -ERR_INVALID_PARAMETER
	_prune_peer(_peers.get(peer), now)
	var owner := _stream(peer, stream, now)
	if owner.next > MAX_SEQUENCE: return -ERR_OUT_OF_MEMORY
	var policy := _policies[stream]
	var flow: WebRTCFlow = _flows.get(peer) if policy.mode == DeliveryPolicy.Mode.WINDOW_ACK else null
	var coalescing := policy.mode == DeliveryPolicy.Mode.WINDOW_ACK and not replacement_key.is_empty()
	var projected := _buffered(peer) + bytes.size() + replacement_key.size()
	for previous: Batch in owner.outgoing:
		if previous.sequence <= owner.next - policy.batch_window or (coalescing and previous.first_submitted < 0 and previous.replacement_key == replacement_key): projected -= previous.bytes.size() + previous.replacement_key.size()
	if projected > MAX_PEER_BYTES: return -ERR_OUT_OF_MEMORY
	var paced := (enet or flow != null) and policy._pace_latest_snapshots and coalescing
	if enet and paced and owner.enet_progress_ms < 0:
		owner.enet_progress_ms = now
	# The pruned old window must be observed before this new batch becomes pending.
	if flow != null: flow.offered(now, bytes.size(), _has_pending_window(_peers[peer]))
	var batch := Batch.new(); batch.sequence = owner.next; batch.created = now; batch.bytes = bytes.duplicate()
	batch.replacement_key = replacement_key.duplicate()
	if policy.mode == DeliveryPolicy.Mode.UNRELIABLE:
		var overhead := wire_limit(peer) - piece_bytes(peer, stream) - wire_limit(peer) % 4 + NATIVE_FRAME_BYTES
		var framed := ceili(bytes.size() / 4.0) * 4 + overhead
		if framed <= SHORT_FRAME_BYTES: batch.short_frame_bytes = framed
	owner.next += 1
	owner.batches_staged += 1
	var insertion := owner.outgoing.size()
	for index: int in range(owner.outgoing.size() - 1, -1, -1):
		var previous := owner.outgoing[index]
		if paced and previous.replacement_key == replacement_key:
			previous.superseded = true
		var replacing := coalescing and previous.first_submitted < 0 and previous.replacement_key == replacement_key
		if previous.sequence <= batch.sequence - policy.batch_window or replacing:
			if replacing:
				insertion = index
				if flow != null: flow.replaced += 1
			elif index < insertion: insertion -= 1
			_discard_observation(owner, owner.outgoing[index], false)
			owner.outgoing.remove_at(index)
	# Both modes bound unsent staging; only WINDOW_ACK retains submitted bytes.
	owner.outgoing.insert(mini(insertion, owner.outgoing.size()), batch)
	if policy.mode == DeliveryPolicy.Mode.UNRELIABLE:
		var short_bytes := _stream_short_bytes(owner)
		if short_bytes > 0:
			_peers[peer].short_streams[stream] = short_bytes
		else: _peers[peer].short_streams.erase(stream)
	return batch.sequence

func _buffered(peer: int) -> int:
	if not _peers.has(peer): return 0
	var total := 0
	for stream: Stream in _peers[peer].streams.values():
		for batch: Batch in stream.outgoing: total += batch.bytes.size() + batch.replacement_key.size()
		for assembly: Assembly in stream.incoming.values(): total += assembly.size
	return total

func discard_outgoing(peer: int, stream: String) -> void:
	if _peers.has(peer) and _peers[peer].streams.has(stream):
		_peers[peer].streams[stream].cancelled += _peers[peer].streams[stream].outgoing.size()
		_peers[peer].streams[stream].outgoing.clear()
		_peers[peer].streams[stream].enet_progress_ms = -1
		_peers[peer].streams[stream].enet_ack_ms = -1
		_peers[peer].streams[stream].enet_drain_until = -1
		_peers[peer].short_streams.erase(stream)


func discard_outgoing_matching(peer: int, stream: String, should_discard: Callable) -> void:
	if not should_discard.is_valid() or not _peers.has(peer) or not _peers[peer].streams.has(stream): return
	var owner: Peer = _peers[peer]
	var state: Stream = owner.streams[stream]
	if state.outgoing.is_empty(): return
	var kept: Array[Batch] = []
	var removed := 0
	for batch: Batch in state.outgoing:
		if should_discard.call(batch.replacement_key):
			removed += 1
			continue
		kept.append(batch)
	if removed == 0: return
	state.outgoing = kept
	state.cancelled += removed
	if state.outgoing.is_empty():
		state.enet_progress_ms = -1
		state.enet_ack_ms = -1
		state.enet_drain_until = -1
		owner.short_streams.erase(stream)
	elif _policies.has(stream) and _policies[stream].mode == DeliveryPolicy.Mode.UNRELIABLE:
		var short_bytes := _stream_short_bytes(state)
		if short_bytes > 0: owner.short_streams[stream] = short_bytes
		else: owner.short_streams.erase(stream)

func forget(peer: int) -> void:
	_flows.erase(peer)
	_wire_limits.erase(peer); _piece_sizes.erase(peer)
	_peers.erase(peer)

func clear() -> void:
	_flows.clear()
	_wire_limits.clear(); _piece_sizes.clear()
	_peers.clear()

func prune(now: int) -> void:
	for peer: Peer in _peers.values():
		_prune_peer(peer, now)

# Credit and memory limits are shared across this peer's streams, not peers.
# Active operations expire their own peer before admission or scheduling.
func _prune_peer(peer: Peer, now: int) -> void:
	if peer == null: return
	for key: String in peer.streams:
		var stream := peer.streams[key]; var policy := _policies[key]
		for index: int in range(stream.outgoing.size() - 1, -1, -1):
			if now - stream.outgoing[index].created >= policy.time_window_ms:
				_discard_observation(stream, stream.outgoing[index], true)
				stream.outgoing.remove_at(index)
			elif stream.outgoing[index].sequence <= stream.next - 1 - policy.batch_window:
				_discard_observation(stream, stream.outgoing[index], false)
				stream.outgoing.remove_at(index)
		if key in peer.short_streams:
			var short_bytes := _stream_short_bytes(stream)
			if short_bytes > 0: peer.short_streams[key] = short_bytes
			else: peer.short_streams.erase(key)
		for sequence: int in stream.flights.keys():
			if now - stream.flights[sequence].created >= policy.time_window_ms:
				for cost: int in stream.flights[sequence].parts.values(): peer.inflight_bytes -= cost
				stream.flights.erase(sequence)
		for sequence: int in stream.incoming.keys():
			if now - stream.incoming[sequence].created >= policy.time_window_ms or sequence <= stream.highest - policy.batch_window:
				stream.incoming.erase(sequence)
		for sequence: int in stream.closed.keys():
			if sequence <= stream.highest - policy.batch_window:
				stream.closed.erase(sequence); stream.feedback_sent.erase(sequence); stream.feedback_version.erase(sequence)
		for sequence: int in stream.receipts.keys():
			if now - stream.receipts[sequence] >= policy.time_window_ms or sequence <= stream.highest - policy.batch_window:
				stream.receipts.erase(sequence)
		for sequence: int in stream.feedback_sent.keys():
			if sequence <= stream.highest - policy.batch_window or (not stream.incoming.has(sequence) and not stream.receipts.has(sequence)):
				stream.feedback_sent.erase(sequence); stream.feedback_version.erase(sequence)

func _has_pending_window(peer: Peer) -> bool:
	for key: String in peer.streams:
		if _policies[key].mode != DeliveryPolicy.Mode.WINDOW_ACK: continue
		var stream := peer.streams[key]
		if not stream.outgoing.is_empty() or not stream.flights.is_empty(): return true
	return false

func _pause_snapshot_start(peer: Peer, stream: Stream, policy: DeliveryPolicy, now: int, webrtc: bool, limit: int) -> bool:
	if stream.flights.size() < SNAPSHOT_FLIGHTS: return false
	var elapsed := now - stream.last_snapshot_start
	if webrtc: return elapsed < SNAPSHOT_PROBE_MS
	if stream.enet_progress_ms < 0 or elapsed >= ENET_DRAIN_PROBE_MS: return false
	if now < stream.enet_drain_until:
		# A return-only outage can deliver old and fresh ACKs in one burst.
		# Keep the ordinary interval while the return path settles.
		var settling := peer.unreliable_resumed_ms >= 0 and now - peer.unreliable_resumed_ms < ENET_QUIET_SKEW_MS
		return not settling or elapsed < ENET_PROBE_MS
	if now - stream.enet_progress_ms < _retry_delay(peer, policy): return false
	# After a long interruption the earliest receipts can refer to expired
	# flights. Sustained return traffic without ACK progress is an earlier
	# hint to leave room for queued State. It never releases credit.
	if stream.enet_ack_ms >= 0 and peer.unreliable_resumed_ms > stream.enet_progress_ms \
			and now - peer.unreliable_resumed_ms < ENET_DRAIN_MS \
			and peer.last_unreliable_ms - peer.unreliable_resumed_ms >= ENET_QUIET_SKEW_MS \
			and now - peer.last_unreliable_ms < ENET_QUIET_SKEW_MS: return true
	if elapsed >= ENET_PROBE_MS: return false
	# A continuing reverse stream, no prior signal, or rising credit pressure
	# keeps the conservative interval. Silence never acknowledges a flight.
	var quiet := stream.enet_ack_ms >= 0 and peer.last_unreliable_ms >= 0 \
			and absi(peer.last_unreliable_ms - stream.enet_ack_ms) <= ENET_QUIET_SKEW_MS \
			and now - peer.last_unreliable_ms >= ENET_QUIET_SKEW_MS \
			and now - stream.enet_ack_ms < ENET_QUIET_GRACE_MS \
			and peer.inflight_bytes < mini(ENET_QUIET_CREDIT, limit / 4)
	return not quiet or elapsed < ENET_QUIET_PROBE_MS

func pump(peer_id: int, now: int, transmit: Callable, prioritize_short: bool = false, enet := false) -> void:
	_prune_peer(_peers.get(peer_id), now)
	var peer: Peer = _peers.get(peer_id)
	if peer == null: return
	# A per-pump scheduling hint, owned by this peer. Scan at most 64 streams
	# and their bounded outgoing windows; do not reserve idle control capacity.
	peer.short_streams.clear()
	for key: String in peer.streams:
		if _policies[key].mode != DeliveryPolicy.Mode.UNRELIABLE: continue
		var short_bytes := _stream_short_bytes(peer.streams[key])
		if short_bytes > 0: peer.short_streams[key] = short_bytes
	var limit := 1048576
	for policy: DeliveryPolicy in _policies.values():
		if policy.mode == DeliveryPolicy.Mode.WINDOW_ACK: limit = mini(limit, policy.max_inflight_bytes)
	var flow: WebRTCFlow = _flows.get(peer_id)
	if flow != null:
		var oldest := 0
		for key: String in peer.streams:
			if _policies[key].mode != DeliveryPolicy.Mode.WINDOW_ACK: continue
			for batch: Batch in peer.streams[key].outgoing:
				if batch.first_submitted >= 0: oldest = maxi(oldest, now - batch.first_submitted)
		flow.update(now, oldest, _has_pending_window(peer))
	var rate := 0
	for key: String in peer.streams:
		var configured := _policies[key].bytes_per_second
		if configured > 0: rate = configured if rate == 0 else mini(rate, configured)
	if rate > 0: peer.tokens = minf(2700.0, peer.tokens + maxf(0, now - peer.updated) * rate / 1000.0)
	peer.updated = now
	# ACKs have a reserved small budget and do not depend on outgoing data or ACKs.
	var adaptive := false
	for key: String in peer.streams:
		if _policies[key].mode == DeliveryPolicy.Mode.WINDOW_ACK and _policies[key].adaptive_feedback: adaptive = true
	if now >= peer.next_ack:
		peer.last_ack_attempt = now
		peer.next_ack = now + (ADAPTIVE_ACK_MAX_MS if adaptive else ACK_INTERVAL)
		var ack: Array = []
		var pending_feedback: Array[FeedbackCommit] = []
		var keys := peer.streams.keys()
		for offset: int in keys.size():
			var key: String = keys[(peer.ack_rotation + offset) % keys.size()]
			var stream := peer.streams[key]
			if _policies[key].mode != DeliveryPolicy.Mode.WINDOW_ACK: continue
			var feedback: Array = []
			for sequence: int in stream.receipts:
				if _feedback_due(stream, sequence, -1, now, peer): feedback.append([key, sequence])
			for sequence: int in stream.incoming:
				var assembly := stream.incoming[sequence]
				if not _partial_feedback_ready(stream, assembly, _policies[key], now):
					stream.partial_feedback_deferred += 1
					continue
				if not _feedback_due(stream, sequence, assembly.present.size(), now, peer): continue
				var mask := PackedByteArray(); mask.resize(ceili(float(assembly.pieces.size()) / 8.0))
				for part: int in assembly.present: mask[part / 8] |= 1 << (part % 8)
				feedback.append([key, sequence, mask])
			var start := stream.ack_cursor
			for index: int in feedback.size():
				ack.append(feedback[(start + index) % feedback.size()])
				if var_to_bytes([1, ack]).size() > wire_limit(peer_id):
					ack.pop_back(); break
				var selected: Array = feedback[(start + index) % feedback.size()]
				var version := -1 if selected.size() == 2 else (stream.incoming[selected[1]].present.size() if stream.incoming.has(selected[1]) else 0)
				var commit := FeedbackCommit.new()
				commit.stream_key = key; commit.stream = stream; commit.sequence = selected[1]
				commit.queued_since = stream.receipts.get(selected[1], now) if version < 0 else stream.incoming[selected[1]].feedback_since
				if version >= 0: commit.holes.assign(stream.incoming[selected[1]].holes.keys())
				commit.version = version; commit.cursor = (start + index + 1) % feedback.size()
				pending_feedback.append(commit)
				if ack.size() >= 16: break
			if ack.size() >= 16: break
		peer.ack_rotation += 1
		if not ack.is_empty():
			var revision := peer.feedback_commit
			var pending_bytes := peer.ack_pending_bytes
			var packet := var_to_bytes([1, ack])
			var status: Error = transmit.call(peer_id, packet)
			if _peers.get(peer_id) != peer: return
			# Only actual native acceptance starts the duplicate-feedback cooldown.
			# A nested successful pump owns its newer feedback metadata.
			if status != OK: peer.ack_submit_blocked += 1
			else:
				peer.ack_packets_sent += 1; peer.ack_bytes_sent += packet.size()
			if status == OK and peer.feedback_commit == revision:
				peer.ack_pending_bytes = maxi(0, peer.ack_pending_bytes - pending_bytes)
				for entry: FeedbackCommit in pending_feedback:
					if peer.streams.get(entry.stream_key) != entry.stream: continue
					entry.stream.ack_entries_sent += 1
					if entry.stream.feedback_version.get(entry.sequence, -2) != entry.version:
						var waited := maxi(0, now - entry.queued_since)
						entry.stream.ack_wait_total_ms += waited; entry.stream.ack_wait_samples += 1
						entry.stream.ack_wait_max_ms = maxi(entry.stream.ack_wait_max_ms, waited)
					if entry.version >= 0 and entry.stream.incoming.has(entry.sequence):
						entry.stream.incoming[entry.sequence].feedback_since = now
						for part: int in entry.holes: entry.stream.incoming[entry.sequence].reported_holes[part] = true
					if entry.version >= 0: entry.stream.partial_ack_sent += 1
					entry.stream.feedback_sent[entry.sequence] = now
					entry.stream.feedback_version[entry.sequence] = entry.version
					entry.stream.ack_cursor = entry.cursor
				peer.feedback_commit += 1
		if _peers.get(peer_id) != peer: return
	# Partial initial flights can consume all credit before admission. Repair only
	# their already charged pieces, within the same per-pump submission budget.
	# Preserve nested ACK feedback, but one partial-repair callback cannot
	# reenter this peer's data scheduling and consume its pending cursor.
	if peer.partial_pumping: return
	# Enter the opaque native queue with waiting short streams first. Native
	# acceptance does not let the SDK reorder a bulk packet afterwards.
	var priority_pending := (enet or prioritize_short) and not peer.short_streams.is_empty()
	# A spare packet slot alone cannot pay for a due repair. Only a shaped
	# ENet peer with competing shorts needs this additional bounded pass.
	var shaped_priority := enet and rate > 0 and priority_pending
	if not shaped_priority: peer.enet_short_due = false
	var defer_partial := priority_pending
	var partial_count := 0
	if not defer_partial:
		peer.partial_pumping = true
		partial_count = _repair_partial_flight(peer_id, peer, now, limit, rate, transmit)
		peer.partial_pumping = false
	if partial_count < 0 or _peers.get(peer_id) != peer: return
	# Fair pieces across streams; active batches finish before retrying older ones.
	var keys := peer.streams.keys()
	var reserve := _enet_window_reserve(peer_id, peer, keys, now, limit, rate) if shaped_priority else 0
	var rotation := peer.rotation
	# Controls may progress while data waits, without taking its next probe turn.
	var waiting_rotation := -1
	# Native busy is retried next pump, with one bounded retry after a short
	# releases its temporary reservation. At most 32 packets are accepted; busy
	# attempts are bounded by twice MAX_STREAMS plus one partial-repair attempt.
	var blocked: Dictionary[String, bool] = {}
	var resumed_after_short := false
	var accepted_packets := partial_count
	var priority_accepted := 0
	var priority_start := peer.short_rotation
	var priority_offset := 0 if priority_pending else keys.size()
	for _attempt: int in range(32):
		if accepted_packets >= 32: break
		var progressed := false
		var ordinary_visits := 0
		while ordinary_visits < keys.size():
			var priority_slot := -1
			# Visit each short stream once and leave a slot for ordinary data
			# or repair even when every available short stream is backlogged.
			while priority_accepted < 31 and priority_offset < keys.size():
				var candidate := (priority_start + priority_offset) % keys.size()
				priority_offset += 1
				if peer.short_streams.has(keys[candidate]) and not blocked.has(keys[candidate]):
					priority_slot = candidate
					break
			var priority := priority_slot >= 0
			if not priority and defer_partial:
				defer_partial = false
				var before_repair := peer.rotation
				peer.partial_pumping = true
				var repaired := _repair_partial_flight(peer_id, peer, now, limit, rate, transmit, 32 - accepted_packets)
				peer.partial_pumping = false
				if repaired < 0 or _peers.get(peer_id) != peer: return
				accepted_packets += repaired
				if repaired > 0 and reserve > 0:
					peer.enet_short_due = true
					reserve = 0
				if accepted_packets >= 32: return
				if peer.rotation != before_repair:
					rotation = peer.rotation; waiting_rotation = -1
			var slot := priority_slot if priority else rotation % keys.size()
			var key: String = keys[slot]
			if priority:
				peer.short_rotation = slot + 1
			else:
				ordinary_visits += 1
				rotation += 1
				peer.rotation = rotation if waiting_rotation < 0 else waiting_rotation
			if blocked.has(key): continue
			var stream := peer.streams[key]; var policy := _policies[key]
			var selected := _next_batch(peer, stream, policy, now, limit, wire_limit(peer_id), flow != null)
			if selected == null: continue
			# Keep the existing stream order. A pending short cannot move
			# another, larger batch from the same stream into this pass.
			if priority and selected.short_frame_bytes == 0: continue
			var chunk := piece_bytes(peer_id, key)
			var count := ceili(float(selected.bytes.size()) / chunk)
			# Keep an accepted repair pass bounded across backpressure and pumps.
			# A bitmap proves holes only below a positively received later piece.
			if selected.admitted and selected.repair_end < 0:
				selected.repair_selective = now - selected.last_attempt < _retry_delay(peer, policy)
				selected.repair_end = _highest_confirmed(selected) if selected.repair_selective else count
			var end := selected.repair_end if selected.admitted else count
			selected.cursor = _next_unconfirmed(selected, end)
			if selected.cursor >= end:
				selected.cursor = 0; selected.last_attempt = now; selected.repair_due = -1; selected.repair_end = -1
				continue
			var piece := selected.bytes.slice(selected.cursor * chunk, (selected.cursor + 1) * chunk)
			var packet := var_to_bytes([0, key, selected.sequence, int(policy.mode), selected.cursor, count, selected.bytes.size(), piece])
			if packet.size() > wire_limit(peer_id) or (rate > 0 and peer.tokens < packet.size()): continue
			# The ordinary pass can revisit a short skipped in the priority pass.
			if reserve > 0 and policy.mode == DeliveryPolicy.Mode.UNRELIABLE and peer.tokens < packet.size() + reserve: continue
			var flight: Flight = stream.flights.get(selected.sequence)
			var needs_credit := policy.mode == DeliveryPolicy.Mode.WINDOW_ACK and (flight == null or not flight.parts.has(selected.cursor))
			if needs_credit and peer.inflight_bytes + packet.size() > limit: continue
			# Estimate backpressure applies only to WINDOW_ACK data. Keep visiting
			# other streams; native busy also yields, while unavailability stops.
			if flow != null and policy.mode == DeliveryPolicy.Mode.WINDOW_ACK and not flow.allows_packet(key, selected.sequence, selected.cursor, packet.size() + NATIVE_FRAME_BYTES, now):
				if waiting_rotation < 0: waiting_rotation = slot
				peer.rotation = waiting_rotation
				continue
			var selective_retry := selected.admitted and selected.repair_selective
			var timeout_retry := selected.admitted and not selective_retry
			var before_callback := peer.rotation
			var status := _flow_transmit(peer_id, packet, now, transmit, selected)
			if _peers.get(peer_id) != peer: return
			if status == ERR_BUSY:
				blocked[key] = true
				if peer.rotation != before_callback:
					rotation = peer.rotation; waiting_rotation = -1
				elif flow != null and policy.mode == DeliveryPolicy.Mode.WINDOW_ACK:
					if waiting_rotation < 0: waiting_rotation = slot
					peer.rotation = waiting_rotation
				elif not priority and waiting_rotation < 0:
					waiting_rotation = rotation % keys.size()
					peer.rotation = waiting_rotation
				continue
			if status != OK: return
			if _peers.get(peer_id) != peer or not stream.outgoing.has(selected): return
			if peer.rotation != before_callback:
				# A nested pump owns its newer cursor.
				rotation = peer.rotation; waiting_rotation = -1
			elif not priority and waiting_rotation == slot:
				waiting_rotation = -1; peer.rotation = rotation
			stream.data_sent += 1
			stream.bytes_sent += packet.size()
			if selected.admitted:
				stream.retry_sent += 1; stream.retry_bytes += packet.size()
			if policy.mode == DeliveryPolicy.Mode.WINDOW_ACK:
				if reserve > 0:
					peer.enet_short_due = true
					reserve = 0
				if flight == null:
					# Native busy time before the first acceptance is not an ACK gap.
					if stream.enet_progress_ms >= 0 and stream.flights.is_empty():
						stream.enet_progress_ms = now
						stream.enet_drain_until = -1
						if now - stream.enet_ack_ms > ENET_QUIET_SKEW_MS: stream.enet_ack_ms = -1
					flight = Flight.new(); flight.created = now; flight.count = count; stream.flights[selected.sequence] = flight
				if needs_credit:
					flight.parts[selected.cursor] = packet.size(); peer.inflight_bytes += packet.size()
			if rate > 0: peer.tokens -= packet.size()
			progressed = true
			accepted_packets += 1
			if priority: priority_accepted += 1
			if selected.first_submitted < 0:
				selected.first_submitted = now; stream.batches_started += 1
				if (flow != null or stream.enet_progress_ms >= 0) and policy._pace_latest_snapshots and not selected.replacement_key.is_empty():
					stream.last_snapshot_start = now
			if not selected.admitted and not selected.initial_sent.has(selected.cursor): selected.initial_sent[selected.cursor] = now
			if selected.admitted:
				if timeout_retry: _note_retry(peer, policy, now)
				if selective_retry: selected.last_selective_ms = now
				selected.retried = true
			selected.cursor += 1
			if selected.cursor == end:
				selected.cursor = 0; selected.last_attempt = now; selected.repair_due = -1; selected.repair_end = -1
				var first := not selected.admitted; selected.admitted = true
				selected.partial_repairs.clear(); selected.partial_sent.clear(); selected.initial_sent.clear()
				if flight != null: flight.admitted = true
				if policy.mode == DeliveryPolicy.Mode.UNRELIABLE:
					stream.outgoing.erase(selected)
					if selected.short_frame_bytes > 0:
						peer.enet_short_due = false
						var short_bytes := _stream_short_bytes(stream)
						if short_bytes > 0:
							peer.short_streams[key] = short_bytes
						else: peer.short_streams.erase(key)
				if first:
					stream.batches_submitted += 1
					if flow != null and _flows.get(peer_id) == flow: flow.mark_admitted(key, selected.sequence)
					stream.last_sent_message_bytes = selected.bytes.size()
					before_callback = peer.rotation
					submitted.emit(peer_id, key, selected.sequence)
					if peer.rotation != before_callback:
						rotation = peer.rotation; waiting_rotation = -1
				if _peers.get(peer_id) != peer: return
				if policy.mode == DeliveryPolicy.Mode.UNRELIABLE and selected.short_frame_bytes > 0 \
						and peer.short_streams.is_empty() and not resumed_after_short and not blocked.is_empty():
					# A temporary short reservation no longer vetoes these streams.
					# Retry once, with the same remaining packet/rate/credit budget.
					blocked.clear(); resumed_after_short = true
			break
		if not progressed: break

# This hint never bypasses native readiness, failure, threshold or window credit.
func short_packet_waiting(peer_id: int) -> bool:
	var peer: Peer = _peers.get(peer_id)
	return peer != null and not peer.short_streams.is_empty()

# At most 64 cached stream maxima; no payload scan or native query on admission.
func short_packet_bytes(peer_id: int) -> int:
	var peer: Peer = _peers.get(peer_id)
	var largest := 0
	if peer != null:
		for key: String in peer.short_streams: largest = maxi(largest, peer.short_streams[key])
	return largest

func _stream_short_bytes(stream: Stream) -> int:
	var largest := 0
	for batch: Batch in stream.outgoing:
		largest = maxi(largest, batch.short_frame_bytes)
	return largest

# The byte shaper and the actual sender must agree on which piece is next.
func _next_batch(peer: Peer, stream: Stream, policy: DeliveryPolicy, now: int, limit: int, wire: int, webrtc: bool) -> Batch:
	# Repair of already charged pieces can progress even at full credit.
	if peer.inflight_bytes + wire > limit:
		for batch: Batch in stream.outgoing:
			if batch.admitted and _repair_ready(peer, batch, policy, now): return batch
	for batch: Batch in stream.outgoing:
		if not batch.admitted and batch.cursor > 0: return batch
	var paused := policy._pace_latest_snapshots and _pause_snapshot_start(peer, stream, policy, now, webrtc, limit)
	var selected: Batch
	for batch: Batch in stream.outgoing:
		if paused and not batch.replacement_key.is_empty(): continue
		# Typed replacements retain fair slots. Opaque messages use newest first.
		if not batch.admitted and (selected == null or batch.replacement_key.is_empty()): selected = batch
	if selected != null: return selected
	for batch: Batch in stream.outgoing:
		if batch.admitted and not batch.superseded and _repair_ready(peer, batch, policy, now): return batch
	return null

func _next_unconfirmed(batch: Batch, end: int) -> int:
	var part := batch.cursor
	while part < end and batch.confirmed_parts.has(part): part += 1
	return part

# Protect one actual window charge across both short-message passes. Look
# ahead without advancing cursors, charging tokens or starting a retry.
func _enet_window_reserve(peer_id: int, peer: Peer, keys: Array, now: int, limit: int, rate: int) -> int:
	var wire := wire_limit(peer_id)
	var ordinary := 0
	for offset: int in keys.size():
		var key: String = keys[(peer.rotation + offset) % keys.size()]
		var policy := _policies[key]
		if policy.mode != DeliveryPolicy.Mode.WINDOW_ACK: continue
		var stream := peer.streams[key]
		# Partial repairs run before ordinary rotation and already own credit.
		if not peer.enet_short_due:
			for pending: Batch in stream.outgoing:
				if pending.admitted or pending.first_submitted < 0: continue
				var partial: Flight = stream.flights.get(pending.sequence)
				if partial == null: continue
				_prepare_partial_repairs(peer, pending, partial, policy, now, limit, wire)
				for part: int in pending.partial_repairs:
					if not partial.parts.has(part): continue
					var charge := partial.parts[part]
					if _can_fund(peer, pending, policy, now, rate, charge): return charge
					break
		if ordinary > 0: continue
		var batch := _next_batch(peer, stream, policy, now, limit, wire, false)
		if batch == null or batch.first_submitted < 0: continue
		# Give the short a turn after a protected send, except for the single
		# initial continuation just unlocked by a successful partial repair.
		if peer.enet_short_due:
			if batch.admitted or not batch.retried: continue
			if batch.initial_sent.get(batch.cursor - 1, now) > batch.partial_last_attempt: continue
		if batch.admitted:
			var flight: Flight = stream.flights.get(batch.sequence)
			if flight == null: continue
			var end := batch.repair_end
			if end < 0:
				end = _highest_confirmed(batch) if now - batch.last_attempt < _retry_delay(peer, policy) else flight.count
			var part := _next_unconfirmed(batch, end)
			if part < end: ordinary = flight.parts.get(part, 0)
		else:
			var chunk := piece_bytes(peer_id, key)
			var remaining := mini(chunk, batch.bytes.size() - batch.cursor * chunk)
			var cost := wire - wire % 4 - chunk + ceili(remaining / 4.0) * 4
			if peer.inflight_bytes + cost <= limit: ordinary = cost
		if ordinary > 0 and not _can_fund(peer, batch, policy, now, rate, ordinary): ordinary = 0
	return ordinary

# At expiry the batch is pruned before sending. Do not hold up short traffic
# for a piece that even uninterrupted refill cannot pay for by the last ms.
func _can_fund(peer: Peer, batch: Batch, policy: DeliveryPolicy, now: int, rate: int, charge: int) -> bool:
	var remaining_ms := batch.created + policy.time_window_ms - now - 1
	return peer.tokens + remaining_ms * rate / 1000.0 >= charge

func _prepare_partial_repairs(peer: Peer, batch: Batch, flight: Flight, policy: DeliveryPolicy, now: int, limit: int, wire: int) -> void:
	if not batch.partial_repairs.is_empty() or peer.inflight_bytes + wire <= limit: return
	var delay := _retry_delay(peer, policy)
	var evidence := batch.confirmed_parts.size() > batch.partial_evidence
	var timeout := now - maxi(batch.first_submitted, batch.partial_last_attempt) >= delay
	if not evidence and not timeout: return
	var highest := -1
	for part: int in batch.confirmed_parts: highest = maxi(highest, part)
	for part: int in flight.parts:
		if evidence and part >= highest: continue
		# Timeout age belongs to this piece, not the older batch start.
		if not evidence and now - batch.initial_sent[part] < delay: continue
		if now - batch.partial_sent.get(part, -100000) < delay: continue
		batch.partial_repairs.append(part)
	batch.partial_repairs.sort(); batch.partial_repairs.reverse()
	batch.partial_timeout = not evidence
	batch.partial_evidence = batch.confirmed_parts.size()

# Initial progress and repair have separate cursors. No new credit is charged;
# partial repair never emits submitted or makes a full ACK admissible early.
func _repair_partial_flight(peer_id: int, peer: Peer, now: int, limit: int, rate: int, transmit: Callable, packet_limit: int = 32) -> int:
	var accepted := 0
	var flow: WebRTCFlow = _flows.get(peer_id)
	var keys := peer.streams.keys()
	for _offset: int in keys.size():
		var key: String = keys[peer.partial_rotation % keys.size()]
		peer.partial_rotation += 1
		var stream := peer.streams[key]; var policy := _policies[key]
		if policy.mode != DeliveryPolicy.Mode.WINDOW_ACK: continue
		for batch: Batch in stream.outgoing:
			if batch.admitted or batch.first_submitted < 0: continue
			var flight: Flight = stream.flights.get(batch.sequence)
			if flight == null: continue
			_prepare_partial_repairs(peer, batch, flight, policy, now, limit, wire_limit(peer_id))
			if batch.partial_repairs.is_empty(): continue
			var chunk := piece_bytes(peer_id, key)
			var count := ceili(float(batch.bytes.size()) / chunk)
			while not batch.partial_repairs.is_empty() and accepted < packet_limit:
				var part := batch.partial_repairs[0]
				if not flight.parts.has(part) or batch.confirmed_parts.has(part):
					batch.partial_repairs.pop_front(); continue
				var piece := batch.bytes.slice(part * chunk, (part + 1) * chunk)
				var packet := var_to_bytes([0, key, batch.sequence, int(policy.mode), part, count, batch.bytes.size(), piece])
				if packet.size() > wire_limit(peer_id) or (rate > 0 and peer.tokens < packet.size()): return accepted
				if flow != null and not flow.allows_packet(key, batch.sequence, part, packet.size() + NATIVE_FRAME_BYTES, now): return accepted
				var status := _flow_transmit(peer_id, packet, now, transmit, batch)
				if _peers.get(peer_id) != peer: return -1
				if status == ERR_BUSY: return accepted
				if status != OK: return -1
				if _peers.get(peer_id) != peer or not stream.outgoing.has(batch): return accepted
				batch.partial_repairs.pop_front(); batch.partial_sent[part] = now
				batch.partial_last_attempt = now; batch.retried = true
				if batch.partial_timeout: _note_retry(peer, policy, now)
				else: batch.last_selective_ms = now
				stream.data_sent += 1; stream.bytes_sent += packet.size(); stream.retry_sent += 1; stream.retry_bytes += packet.size()
				if rate > 0: peer.tokens -= packet.size()
				accepted += 1
			if accepted > 0: return accepted
	return accepted

func accept(peer_id: int, bytes: PackedByteArray, now: int) -> void:
	if bytes.size() < 8 or bytes.size() > wire_limit(peer_id) or bytes.decode_u32(0) != TYPE_ARRAY: return
	var value: Variant = bytes_to_var(bytes)
	if not value is Array or value.size() < 2 or not value[0] is int: return
	if value[0] == 1:
		_accept_ack(peer_id, value, now); return
	if value.size() != 8 or value[0] != 0 or not value[1] is String or not _policies.has(value[1]): return
	for index: int in range(2, 7):
		if not value[index] is int: return
	if not value[7] is PackedByteArray: return
	var key: String = value[1]; var sequence: int = value[2]; var policy := _policies[key]
	var part: int = value[4]; var count: int = value[5]; var size: int = value[6]
	var chunk := piece_bytes(peer_id, key)
	if value[3] != int(policy.mode) or sequence < 1 or sequence > MAX_SEQUENCE or size < 1 or size > policy._wire_message_limit() \
		or count != ceili(float(size) / chunk) or part < 0 or part >= count \
		or value[7].size() != mini(chunk, size - part * chunk): return
	_prune_peer(_peers.get(peer_id), now)
	var stream := _stream(peer_id, key, now)
	stream.data_received += 1
	stream.bytes_received += bytes.size()
	if sequence <= stream.highest - policy.batch_window:
		stream.stale_fragments += 1
		return
	if stream.closed.has(sequence):
		stream.duplicate_fragments += 1
		# A duplicate is evidence that our complete ACK may have been lost.
		stream.feedback_sent.erase(sequence)
		if policy.adaptive_feedback and policy.mode == DeliveryPolicy.Mode.WINDOW_ACK: _schedule_feedback(_peers[peer_id], now, 0, true)
		return
	# Staging IDs can be skipped before native submission. A numeric gap alone
	# does not prove packet loss; completely lost batches use the sender timer.
	stream.highest = maxi(stream.highest, sequence)
	var assembly: Assembly = stream.incoming.get(sequence)
	if assembly == null:
		if stream.incoming.size() >= policy.batch_window or _buffered(peer_id) + size > MAX_PEER_BYTES: return
		assembly = Assembly.new(); assembly.created = now; assembly.size = size; assembly.pieces.resize(count)
		assembly.feedback_since = now
		stream.incoming[sequence] = assembly
	if assembly.size != size or assembly.pieces.size() != count: return
	if assembly.present.has(part):
		stream.duplicate_fragments += 1
		return
	if policy.adaptive_feedback and policy.mode == DeliveryPolicy.Mode.WINDOW_ACK:
		if assembly.holes.has(part) and not assembly.reported_holes.has(part):
			var sample := float(maxi(0, now - assembly.holes[part]))
			if stream.reorder_samples == 0:
				stream.reorder_ms = sample; stream.reorder_variation_ms = sample / 2.0
			else:
				stream.reorder_variation_ms = 0.75 * stream.reorder_variation_ms + 0.25 * absf(sample - stream.reorder_ms)
				stream.reorder_ms = 0.875 * stream.reorder_ms + 0.125 * sample
			stream.reorder_samples += 1
		assembly.holes.erase(part); assembly.reported_holes.erase(part)
		for missing: int in range(assembly.highest + 1, part): assembly.holes[missing] = now
		assembly.highest = maxi(assembly.highest, part)
		if stream.feedback_version.get(sequence, -2) == assembly.present.size(): assembly.feedback_since = now
		_schedule_feedback(_peers[peer_id], now, bytes.size(), assembly.present.size() + 1 == count)
	assembly.present[part] = true; assembly.pieces[part] = value[7]
	if assembly.present.size() != count: return
	var result := PackedByteArray()
	for piece: PackedByteArray in assembly.pieces: result.append_array(piece)
	stream.incoming.erase(sequence); stream.closed[sequence] = true
	if policy.mode == DeliveryPolicy.Mode.WINDOW_ACK: stream.receipts[sequence] = now
	if policy.mode == DeliveryPolicy.Mode.UNRELIABLE and sequence == stream.highest:
		var peer := _peers[peer_id]
		if peer.last_unreliable_ms >= 0 and now - peer.last_unreliable_ms >= 2 * ENET_QUIET_SKEW_MS:
			peer.unreliable_resumed_ms = now
		peer.last_unreliable_ms = now
	stream.messages_received += 1
	stream.last_message_bytes = result.size()
	stream.last_received_ms = now
	stream.last_reassembly_ms = maxi(0, now - assembly.created)
	received.emit(peer_id, key, result)

# Feedback cadence is independent of data credit and bounded even for duplicate floods.
func _schedule_feedback(peer: Peer, now: int, bytes: int, complete: bool) -> void:
	peer.ack_pending_bytes += bytes
	var delay := 0 if complete or peer.ack_pending_bytes >= ADAPTIVE_ACK_BYTES else ADAPTIVE_ACK_MAX_MS
	peer.next_ack = mini(peer.next_ack, maxi(peer.last_ack_attempt + ADAPTIVE_ACK_MIN_MS, now + delay))

func _reorder_grace(stream: Stream, policy: DeliveryPolicy) -> int:
	if not policy.adaptive_feedback or stream.reorder_samples == 0: return policy.reorder_grace_ms
	# Only holes filled before missing feedback are sampled; repaired packets
	# cannot inflate the reorder estimate. This is not network RTT or loss.
	var ceiling := mini(policy.time_window_ms, maxi(policy.reorder_grace_ms, 200))
	return clampi(int(ceil(stream.reorder_ms + 4.0 * stream.reorder_variation_ms)), policy.reorder_grace_ms, ceiling)

func _partial_feedback_ready(stream: Stream, assembly: Assembly, policy: DeliveryPolicy, now: int) -> bool:
	if not policy.adaptive_feedback: return now - assembly.created >= policy.reorder_grace_ms
	# Contiguous progress can free credit immediately. A bitmap exposing holes
	# waits for every represented hole; it must never falsely confirm young holes.
	for since: int in assembly.holes.values():
		if now - since < _reorder_grace(stream, policy): return false
	return true

# Old complete ACKs release credit normally. After a gap, one very late
# sample can indicate a draining queue. Freeze the pre-gap retry estimate
# so the late samples themselves cannot qualify the path as fresh.
func _enet_snapshot_ack(peer: Peer, stream: Stream, batch: Batch, policy: DeliveryPolicy, now: int) -> void:
	if not batch.retried and batch.first_submitted >= 0:
		var age := now - batch.first_submitted
		if now < stream.enet_drain_until:
			if age <= stream.enet_fresh_ms: stream.enet_drain_until = -1
		elif stream.enet_ack_ms >= 0:
			var retry := _retry_delay(peer, policy)
			if now - stream.enet_ack_ms >= retry and age >= 2 * retry:
				stream.enet_fresh_ms = retry
				stream.enet_drain_until = now + ENET_DRAIN_MS
	stream.enet_ack_ms = now

func _accept_ack(peer_id: int, value: Array, now: int) -> void:
	if value.size() != 2 or not value[1] is Array or value[1].size() > 32: return
	# Validate the entire packet before mutating any stream.
	for ack: Variant in value[1]:
		if not ack is Array or ack.size() not in [2, 3] or not ack[0] is String or not ack[1] is int or ack[1] < 1 or (ack.size() == 3 and (not ack[2] is PackedByteArray or ack[2].size() > 512)): return
	var peer: Peer = _peers.get(peer_id)
	if peer == null: return
	for ack: Array in value[1]:
		var stream: Stream = peer.streams.get(ack[0])
		if stream == null or _policies[ack[0]].mode != DeliveryPolicy.Mode.WINDOW_ACK: continue
		if _flows.has(peer_id):
			_flows[peer_id].accept_receipt(ack[0], ack[1], ack.size() == 2, PackedByteArray() if ack.size() == 2 else ack[2], now)
		var flight: Flight = stream.flights.get(ack[1])
		if flight != null:
			if ack.size() == 2 and flight.admitted:
				if stream.enet_progress_ms >= 0: stream.enet_progress_ms = now
				for part: int in flight.parts:
					peer.inflight_bytes -= flight.parts[part]
				stream.flights.erase(ack[1])
			elif ack.size() == 3 and ack[2].size() == ceili(float(flight.count) / 8.0):
				for part: int in flight.parts.keys():
					if part / 8 < ack[2].size() and ack[2][part / 8] & (1 << (part % 8)):
						peer.inflight_bytes -= flight.parts[part]; flight.parts.erase(part)
				if flight.parts.is_empty(): stream.flights.erase(ack[1])
		for batch: Batch in stream.outgoing:
			if batch.sequence != ack[1]: continue
			# Observations reuse the bounded batch lookup; no second ACK scan.
			if batch.admitted and ack.size() == 2: stream.ack_entries_received += 1
			if ack.size() == 2:
				if batch.admitted:
					# A late flight ACK after discard may settle credit, but only
					# a current covered batch establishes the quiet-path signal.
					if stream.enet_progress_ms >= 0 and not batch.replacement_key.is_empty():
						_enet_snapshot_ack(peer, stream, batch, _policies[ack[0]], now)
					if not batch.retried and batch.first_submitted >= 0:
						var sample := float(maxi(1, now - batch.first_submitted))
						stream.ack_rtt_samples += 1
						stream.ack_rtt.append(sample)
						if stream.ack_rtt.size() > 120: stream.ack_rtt.pop_front()
						if peer.feedback_ms == 0.0: peer.feedback_ms = sample; peer.variation_ms = sample / 2.0
						else:
							peer.variation_ms = 0.75 * peer.variation_ms + 0.25 * absf(peer.feedback_ms - sample)
							peer.feedback_ms = 0.875 * peer.feedback_ms + 0.125 * sample
						# A late pre-backoff ACK cannot undo the newer recovery floor.
						if batch.first_submitted >= peer.backoff_since:
							peer.retry_floor_ms = 0; peer.next_backoff_at = now
					stream.batches_acked += 1
					batch.acknowledged = true
					stream.outgoing.erase(batch)
			else:
				var count := ceili(float(batch.bytes.size()) / piece_bytes(peer_id, ack[0]))
				if ack[2].is_empty():
					# An unseen batch supplies no selective evidence; use its RTO.
					continue
				if ack[2].size() != ceili(float(count) / 8.0): continue
				stream.ack_entries_received += 1
				stream.partial_ack_received += 1
				var progress := false
				for part: int in count:
					if ack[2][part / 8] & (1 << (part % 8)):
						if not batch.confirmed_parts.has(part): progress = true
						batch.confirmed_parts[part] = true
				if progress:
					var highest := _highest_confirmed(batch)
					for part: int in highest + 1:
						stream.reported_fragment_observations += 1
						if not batch.confirmed_parts.has(part): stream.missing_fragment_observations += 1
					_request_repair(peer, batch, _policies[ack[0]], now)
			break

func _retry_delay(peer: Peer, policy: DeliveryPolicy) -> int:
	# Feedback includes receiver scheduling and ACK batching, not pure wire RTT.
	# A conservative initial estimate avoids retrying every batch before its ACK.
	var estimate := int(peer.feedback_ms + 4.0 * peer.variation_ms) if peer.feedback_ms > 0.0 else 600
	return maxi(maxi(policy.retry_ms, estimate), mini(peer.retry_floor_ms, policy.time_window_ms))

func _note_retry(peer: Peer, policy: DeliveryPolicy, now: int) -> void:
	# Increase once per peer timeout round, only after native acceptance. Repair
	# fragments in the same round must not each multiply the timeout.
	if now < peer.next_backoff_at: return
	var current := _retry_delay(peer, policy)
	# Leave at least half the lifetime for repair/progress; do not extend an
	# already longer measured timeout or turn expiration into an ACK wait.
	var cap := maxi(policy.retry_ms, policy.time_window_ms / 2)
	var raised := mini(cap, current * 2)
	if raised <= current: return
	peer.retry_floor_ms = maxi(peer.retry_floor_ms, raised)
	peer.backoff_since = now
	peer.next_backoff_at = now + peer.retry_floor_ms

func _repair_ready(peer: Peer, batch: Batch, policy: DeliveryPolicy, now: int) -> bool:
	return batch.repair_end >= 0 or now - batch.last_attempt >= _retry_delay(peer, policy) or \
		(batch.repair_due >= 0 and now >= batch.repair_due)

func _highest_confirmed(batch: Batch) -> int:
	var highest := -1
	for part: int in batch.confirmed_parts: highest = maxi(highest, part)
	return highest

func _request_repair(_peer: Peer, batch: Batch, _policy: DeliveryPolicy, now: int) -> void:
	if not batch.admitted: return
	var highest := _highest_confirmed(batch)
	var hole := false
	for part: int in highest:
		if not batch.confirmed_parts.has(part): hole = true; break
	if not hole: return
	# New bitmap progress already passed the receiver's reorder grace. Coalesce
	# further progress for one ACK interval; duplicate masks never rearm repair.
	var due := maxi(now, batch.last_selective_ms + ACK_INTERVAL)
	batch.repair_due = due if batch.repair_due < 0 else mini(batch.repair_due, due)

func _feedback_due(stream: Stream, sequence: int, version: int, now: int, peer: Peer) -> bool:
	return stream.feedback_version.get(sequence, -2) != version or now - stream.feedback_sent.get(sequence, -100000) >= maxi(250, int(peer.feedback_ms))

# Detached, payload-free counters for this live peer incarnation. Reading does
# not prune, pump, reset or create streams. Wire byte counts exclude outer scope.
func observation(peer_id: int, now: int) -> Dictionary:
	var result := {}
	var peer: Peer = _peers.get(peer_id)
	if peer == null: return result
	for key: String in peer.streams.keys().slice(0, 8):
		var stream := peer.streams[key]
		var oldest := 0
		for batch: Batch in stream.outgoing: oldest = maxi(oldest, now - batch.created)
		result[key] = {
			"mode": int(_policies[key].mode), "data_sent": stream.data_sent,
			"first_sent": stream.data_sent - stream.retry_sent,
			"batches_started": stream.batches_started, "batches_staged": stream.batches_staged, "batches_submitted": stream.batches_submitted,
			"confirmation_ratio": float(stream.batches_acked) / stream.batches_submitted if _policies[key].mode == DeliveryPolicy.Mode.WINDOW_ACK and stream.batches_submitted > 0 else null,
			"expired_unconfirmed": stream.expired_unconfirmed, "evicted_unconfirmed": stream.evicted_unconfirmed,
			"expired_ratio": float(stream.expired_unconfirmed) / stream.batches_started if _policies[key].mode == DeliveryPolicy.Mode.WINDOW_ACK and stream.batches_started > 0 else null,
			"evicted_ratio": float(stream.evicted_unconfirmed) / stream.batches_started if _policies[key].mode == DeliveryPolicy.Mode.WINDOW_ACK and stream.batches_started > 0 else null,
			"unconfirmed_discard_ratio": float(stream.expired_unconfirmed + stream.evicted_unconfirmed) / stream.batches_started if _policies[key].mode == DeliveryPolicy.Mode.WINDOW_ACK and stream.batches_started > 0 else null,
			"duplicate_ratio": float(stream.duplicate_fragments) / stream.data_received if stream.data_received > 0 else null,
			"first_bytes": stream.bytes_sent - stream.retry_bytes, "retry_bytes": stream.retry_bytes,
			"retry_byte_ratio": float(stream.retry_bytes) / stream.bytes_sent if stream.bytes_sent > 0 else null,
			"unsent_discarded": stream.unsent_discarded, "cancelled": stream.cancelled,
			"duplicate_fragments": stream.duplicate_fragments, "stale_fragments": stream.stale_fragments,
			"missing_fragment_observations": stream.missing_fragment_observations,
			"reported_fragment_observations": stream.reported_fragment_observations,
			"reported_missing_ratio": float(stream.missing_fragment_observations) / stream.reported_fragment_observations if stream.reported_fragment_observations > 0 else null,
			"ack_rtt_ms": _rtt_summary(stream),
			"data_received": stream.data_received, "retry_sent": stream.retry_sent,
			"retry_ratio": float(stream.retry_sent) / stream.data_sent if stream.data_sent > 0 else null,
			"bytes_sent": stream.bytes_sent, "bytes_received": stream.bytes_received,
			"ack_entries_sent": stream.ack_entries_sent, "ack_entries_received": stream.ack_entries_received,
			"partial_ack_sent": stream.partial_ack_sent, "partial_ack_received": stream.partial_ack_received,
			"batches_acked": stream.batches_acked, "messages_received": stream.messages_received,
			"last_sent_message_bytes": stream.last_sent_message_bytes if stream.last_sent_message_bytes >= 0 else null,
			"last_message_bytes": stream.last_message_bytes if stream.last_message_bytes >= 0 else null,
			"no_update_ms": now - stream.last_received_ms if stream.last_received_ms >= 0 else null,
			"reassembly_ms": stream.last_reassembly_ms if stream.last_reassembly_ms >= 0 else null,
			"adaptive_feedback": _policies[key].adaptive_feedback and _policies[key].mode == DeliveryPolicy.Mode.WINDOW_ACK,
			"effective_retry_ms": _retry_delay(peer, _policies[key]) if _policies[key].mode == DeliveryPolicy.Mode.WINDOW_ACK else null,
			"reorder_grace_ms": _reorder_grace(stream, _policies[key]) if _policies[key].mode == DeliveryPolicy.Mode.WINDOW_ACK else null, "reorder_samples": stream.reorder_samples,
			"partial_feedback_deferred": stream.partial_feedback_deferred,
			"ack_wait_mean_ms": float(stream.ack_wait_total_ms) / stream.ack_wait_samples if stream.ack_wait_samples > 0 else null,
			"ack_wait_max_ms": stream.ack_wait_max_ms if stream.ack_wait_samples > 0 else null,
			"pending_batches": stream.outgoing.size(), "oldest_pending_ms": oldest,
		}
	return result


# Per-peer counters are not duplicated across streams by telemetry consumers.
func feedback_observation(peer_id: int) -> Dictionary:
	var peer: Peer = _peers.get(peer_id)
	if peer == null: return {}
	return {"ack_packets_sent": peer.ack_packets_sent, "ack_bytes_sent": peer.ack_bytes_sent,
		"ack_submit_blocked": peer.ack_submit_blocked, "inflight_bytes": peer.inflight_bytes,
		"ack_pending_bytes": peer.ack_pending_bytes}


func _discard_observation(stream: Stream, batch: Batch, expired: bool) -> void:
	# No ACK is not proof of packet loss. A partial initial send is still unconfirmed.
	if batch.first_submitted < 0: stream.unsent_discarded += 1
	elif expired: stream.expired_unconfirmed += 1
	else: stream.evicted_unconfirmed += 1


func _rtt_summary(stream: Stream) -> Dictionary:
	if stream.ack_rtt.is_empty(): return {}
	var values := stream.ack_rtt.duplicate()
	values.sort()
	var total := 0.0
	var jitter := 0.0
	for index: int in stream.ack_rtt.size():
		total += stream.ack_rtt[index]
		if index > 0: jitter += absf(stream.ack_rtt[index] - stream.ack_rtt[index - 1])
	return {"count": values.size(), "samples": stream.ack_rtt_samples,
		"last": stream.ack_rtt.back(), "mean": total / values.size(),
		"p95": values[ceili(values.size() * 0.95) - 1],
		"jitter": jitter / (values.size() - 1) if values.size() > 1 else null}

# The caller already owns the bounded wire shape and authenticated peer incarnation.
func _flow_transmit(peer: int, bytes: PackedByteArray, now: int, transmit: Callable, batch: Batch) -> int:
	var flow: WebRTCFlow = _flows.get(peer)
	if flow == null: return transmit.call(peer, bytes)
	var packet: Array = bytes_to_var(bytes)
	if int(packet[3]) != DeliveryPolicy.Mode.WINDOW_ACK:
		return transmit.call(peer, bytes)
	# SDK nonce envelope (70) plus the optional packet-receipt header (9).
	# Conservative framed submission estimate; excludes native/IP overhead.
	var cost := bytes.size() + NATIVE_FRAME_BYTES
	if not flow.allows_packet(packet[1], packet[2], packet[4], cost, now): return ERR_BUSY
	var flight: Flight = _peers[peer].streams[packet[1]].flights.get(packet[2])
	var repeated := flight != null and flight.parts.has(packet[4])
	var result: int = transmit.call(peer, bytes)
	if result == OK and _flows.get(peer) == flow:
		# A nested pump can complete and ACK this same batch during the call.
		# Keep its original owner reference and read its final state afterwards.
		repeated = repeated or batch.admitted or batch.initial_sent.has(packet[4])
		var confirmed := batch.acknowledged or batch.confirmed_parts.has(packet[4])
		flow.note_packet(packet[1], packet[2], packet[4], packet[5], cost, now, repeated, confirmed)
		# Recreated proof inherits the window's existing admission before the
		# next ACK, even when this repair pass spans several pumps.
		if batch.admitted: flow.mark_admitted(packet[1], packet[2])
	return result

# Recovery producers can leave pending baseline bytes and correlation under this owner.
func has_pending_coverage(peer: int, key: String, coverage: PackedByteArray, now: int,
		unstarted_batch: int = -1) -> bool:
	if coverage.is_empty() or not _peers.has(peer) or not _peers[peer].streams.has(key): return false
	for batch: Batch in _peers[peer].streams[key].outgoing:
		# Only the exact unstarted batch can donate metadata to its replacement.
		# Recovery deduplication still includes partially and fully submitted batches.
		if unstarted_batch >= 0 and (batch.sequence != unstarted_batch or batch.first_submitted >= 0): continue
		if now - batch.created < _policies[key].time_window_ms and batch.replacement_key == coverage: return true
	return false

func has_pending_coverage_matching(peer: int, key: String, matches: Callable, now: int) -> bool:
	if not matches.is_valid() or not _peers.has(peer) or not _peers[peer].streams.has(key): return false
	for batch: Batch in _peers[peer].streams[key].outgoing:
		if now - batch.created < _policies[key].time_window_ms and matches.call(batch.replacement_key): return true
	return false

# Check whether staging another batch on `key` would evict any unexpired
# in-flight batch by sequence distance (`previous.sequence <= next - batch_window`).
func recovery_window_full(peer: int, key: String, now: int) -> bool:
	if not _peers.has(peer) or not _peers[peer].streams.has(key) or not _policies.has(key): return false
	var stream: Stream = _peers[peer].streams[key]
	var policy: DeliveryPolicy = _policies[key]
	var evict_through := stream.next - policy.batch_window
	for batch: Batch in stream.outgoing:
		if now - batch.created < policy.time_window_ms and batch.sequence <= evict_through:
			return true
	return false
