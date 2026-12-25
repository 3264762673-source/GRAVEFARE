extends RefCounted
## Internal ordered native-reliable staging. Bilateral receive repair retains
## bounded original fragments until cumulative application receipt or explicit failure.
signal received(peer: int, stream: String, bytes: PackedByteArray)
signal failed(peer: int, stream: String, code: StringName)
const MAX_PENDING := 1048576
const MAX_MESSAGES := 256
const MAX_FRAGMENTS_PER_PUMP := 32
const REPAIR_FRAGMENTS_PER_PUMP := 2
const REPAIR_MS := 250
const MAX_REPAIR_MS := 4000
const REPAIR_ADVERTISEMENT_MS := 2000
const SERVICE_GAP_MS := 3 * REPAIR_ADVERTISEMENT_MS
const RECEIPT_TIMEOUT_MS := 30000
const RECEIPT_HARD_LIMIT_MS := 90000
const WORLD_UDP_RECEIPT_HARD_LIMIT_MS := 300000
const MAX_UNCONFIRMED := 32
const RECOVERY_TIMEOUT_MS := 5000
const POST_RESUME_GRACE_MS := 2500
const RECOVERY_PAUSE_CAP_MS := 30000
const RECOVERY_FRAME_MS := 250

class Message extends RefCounted:
	var bytes: PackedByteArray
	var sequence: int
	var cursor := 0
	var chunk := 0
	var submitted := false
	var last := 0
	var first_sent_ms := -1
	var repaired := false
	var repairing := false
	var repair_delay := REPAIR_MS
	var submitted_at := -1
	var paused_at_submission := 0

class Stream extends RefCounted:
	var next := 1
	var expected := 1
	var queue: Array[Message] = []
	# Already submitted via legacy fallback, outside active staging until selection.
	var provisional := 0
	var incoming := PackedByteArray()
	var part := 0
	var count := 0
	var size := 0
	var tx := 0
	var rx := 0
	var tx_bytes := 0
	var rx_bytes := 0
	var submitted := 0
	var delivered := 0
	var last_size := -1
	var last_sent_size := -1
	var last_received := -1
	var submitted_sequence := 0
	var confirmed_sequence := 0
	var receipt_pending := false
	var next_receipt := 0
	var repairs := 0
	var repair_bytes := 0
	# Highest rejected sequence that still needs an ordered replay.
	var gap_through := 0
	var gap_polled := 0
	var gap_elapsed := 0
	var gap_transport_paused := false
	var gap_transport_pause_ms := 0
	var gap_resume_grace_used := false

class Peer extends RefCounted:
	var streams: Dictionary[String, Stream] = {}
	var pending := 0
	var messages := 0
	var pumping := false
	var rotation := 0
	var receipt_rotation := 0
	var repair := false
	var background_since := -1
	var background_ms := 0
	var last_receipt := -1
	var last_advertisement := -1
	var paused_ms := 0
	var provisional_until := -1
	var provisional_bytes := 0
	var provisional_count := 0
	var feedback_ms := 0.0
	var variation_ms := 0.0
	var repair_floor_ms := 0
	var next_backoff_at := 0
	var failure: StringName = &""

	# Announced pauses are owned by the admission's separate idle clock.
	# Measure repair gaps on this same timeline to avoid crediting them twice.
	func delivery_time(now: int) -> int:
		return (background_since if background_since >= 0 else now) - background_ms

	# Both endpoints send scoped repair advertisements from their game loop.
	# A gap can reflect either endpoint pausing, or loss. Account for its
	# inactive tail once, including before the first resumed frame or receipt.
	func pause_total(now: int) -> int:
		if last_advertisement < 0: return 0
		return paused_ms + maxi(0, now - last_advertisement - SERVICE_GAP_MS)

# Read the current logical route even if the offer arrived after repair HELLO.
var world_udp_resume: Callable
# Pause client receive-gap expiry while an authenticated UDP route probe or handoff runs.
var transport_recovering: Callable
# Monotonic timestamp when the client's bound route became serviceable, or -1 if unbound.
var transport_bound_at: Callable
var policies: Dictionary[String, DeliveryPolicy] = {}
var _peers: Dictionary[int, Peer] = {}

static func _initial_repair_delay(owner: Peer) -> int:
	var base := REPAIR_MS if owner.feedback_ms <= 0.0 else clampi(int(ceil(owner.feedback_ms + 4.0 * owner.variation_ms)), REPAIR_MS, MAX_REPAIR_MS)
	return clampi(maxi(base, owner.repair_floor_ms), REPAIR_MS, MAX_REPAIR_MS)

static func _observe_receipt_rtt(owner: Peer, message: Message, now: int) -> bool:
	if message.repaired or message.first_sent_ms < 0 or now < message.first_sent_ms: return false
	var sample := float(maxi(1, now - message.first_sent_ms))
	if sample > float(MAX_REPAIR_MS): return false
	if owner.feedback_ms <= 0.0:
		owner.feedback_ms = sample
		owner.variation_ms = sample / 2.0
	else:
		owner.variation_ms = 0.75 * owner.variation_ms + 0.25 * absf(owner.feedback_ms - sample)
		owner.feedback_ms = 0.875 * owner.feedback_ms + 0.125 * sample
	return true

func background(peer: int) -> bool:
	var owner: Peer = _peers.get(peer)
	return owner != null and owner.background_since >= 0

# Shed only replaceable publication when the application cannot service it.
# Keep polling pending originals, including the absolute unannounced deadline.
func publication_paused(peer: int, now: int) -> bool:
	var owner: Peer = _peers.get(peer)
	if owner == null: return false
	if owner.background_since >= 0: return true
	return owner.repair and owner.pending > 0 and owner.delivery_time(now) - maxi(owner.last_advertisement, owner.last_receipt) > SERVICE_GAP_MS

func set_background(peer: int, value: bool, now: int) -> void:
	if background(peer) == value: return
	if not _peers.has(peer): _peers[peer] = Peer.new()
	var owner := _peers[peer]
	if value:
		# A late notification must not hide an already terminal receipt.
		poll(peer, now)
		if _peers.get(peer) != owner or not owner.failure.is_empty(): return
		owner.background_since = now
	else:
		owner.background_ms += maxi(0, now - owner.background_since)
		owner.background_since = -1

func enable_repair(peer: int, now: int = -1) -> void:
	if not _peers.has(peer): _peers[peer] = Peer.new()
	var owner := _peers[peer]
	if not owner.failure.is_empty(): return
	if now < 0: now = Time.get_ticks_msec()
	var delivery_now := owner.delivery_time(now)
	owner.paused_ms = owner.pause_total(delivery_now)
	owner.last_advertisement = delivery_now
	if owner.repair: return
	_settle_provisional(owner, now)
	owner.repair = true

# Native acceptance releases legacy admission capacity immediately. Keep the
# submitted prefix in place only while it fits in otherwise unused staging.
func _settle_provisional(owner: Peer, selected_at: int = -1) -> void:
	if owner.provisional_count == 0: return
	var promote := selected_at >= 0 and selected_at < owner.provisional_until
	for stream: Stream in owner.streams.values():
		if stream.provisional == 0: continue
		if promote:
			# Give cumulative receipts one interval before sending duplicates, and
			# clear pre-negotiation timestamps so handshake delay never skews RTT.
			for index: int in stream.provisional:
				stream.queue[index].last = selected_at
				stream.queue[index].first_sent_ms = -1
		else:
			stream.queue = stream.queue.slice(stream.provisional)
		stream.provisional = 0
	if promote:
		owner.pending += owner.provisional_bytes
		owner.messages += owner.provisional_count
	owner.provisional_bytes = 0
	owner.provisional_count = 0

func confirm(peer: int, key: String, through: int, now: int = -1) -> void:
	var owner: Peer = _peers.get(peer)
	if owner == null or not owner.repair or not owner.failure.is_empty() or not owner.streams.has(key): return
	var stream := owner.streams[key]
	if through < 1 or through > stream.submitted_sequence: return
	# Engine input may run before the next process turn. An overdue receipt
	# cannot remove the very original whose deadline would fail this link.
	if now < 0: now = Time.get_ticks_msec()
	if _receipt_expired(peer, key, owner, stream, now): return
	var delivery_now := owner.delivery_time(now)
	var batch_repaired := false
	var latest: Message = null
	while not stream.queue.is_empty() and stream.queue[0].sequence <= through:
		var message: Message = stream.queue.pop_front()
		owner.pending -= message.bytes.size(); owner.messages -= 1
		if message.repaired: batch_repaired = true
		latest = message
	# Only cumulative progress releases backoff. Duplicate receipts cannot keep
	# an unresponsive receiver at the initial replay frequency or clear Karn's floor.
	if through > stream.confirmed_sequence:
		owner.last_receipt = delivery_now
		stream.confirmed_sequence = through
		# Sample at most once per cumulative ACK (RFC 6298 / Karn's algorithm) on delivery
		# time; clear Karn's backoff floor only on an unambiguous, accepted receipt.
		if not batch_repaired and latest != null and _observe_receipt_rtt(owner, latest, delivery_now):
			owner.repair_floor_ms = 0
			owner.next_backoff_at = 0
		var base_delay := _initial_repair_delay(owner)
		for pending: Message in stream.queue: pending.repair_delay = base_delay

func receipts(peer: int, now: int) -> Array[Array]:
	var out: Array[Array] = []
	var owner: Peer = _peers.get(peer)
	if owner == null or not owner.repair or not owner.failure.is_empty(): return out
	var keys := owner.streams.keys()
	for _visit: int in keys.size():
		var key: String = keys[owner.receipt_rotation % keys.size()]
		owner.receipt_rotation += 1
		var stream := owner.streams[key]
		if stream.receipt_pending and now >= stream.next_receipt:
			stream.receipt_pending = false; stream.next_receipt = now + 50
			out.append([key, stream.expected - 1])
			if out.size() >= 4: break
	return out

func configure(key: String, policy: DeliveryPolicy) -> Error:
	if policies.has(key): return OK if policies[key].equivalent(policy) else ERR_ALREADY_IN_USE
	policies[key] = policy.copy()
	return OK

func _stream(peer: int, key: String) -> Stream:
	if not _peers.has(peer): _peers[peer] = Peer.new()
	if not _peers[peer].streams.has(key): _peers[peer].streams[key] = Stream.new()
	return _peers[peer].streams[key]

func send(peer: int, key: String, bytes: PackedByteArray) -> Error:
	if not policies.has(key) or bytes.is_empty() or bytes.size() > policies[key]._wire_message_limit(): return ERR_INVALID_PARAMETER
	var stream := _stream(peer, key)
	var owner := _peers[peer]
	if not owner.failure.is_empty(): return ERR_UNAVAILABLE
	if owner.pending + bytes.size() > MAX_PENDING or owner.messages >= MAX_MESSAGES: return ERR_BUSY
	if owner.provisional_count > 0 and (
			owner.pending + owner.provisional_bytes + bytes.size() > MAX_PENDING
			or owner.messages + owner.provisional_count >= MAX_MESSAGES):
		_settle_provisional(owner)
	var message := Message.new(); message.bytes = bytes.duplicate(); message.sequence = stream.next
	stream.next += 1; stream.queue.append(message)
	owner.pending += bytes.size(); owner.messages += 1
	return OK

func pump(peer: int, budget: int, transmit: Callable, now: int = -1) -> void:
	var owner: Peer = _peers.get(peer)
	if owner == null or owner.pumping or owner.background_since >= 0 or not owner.failure.is_empty(): return
	if now < 0: now = Time.get_ticks_msec()
	poll(peer, now)
	if _peers.get(peer) != owner or not owner.failure.is_empty(): return
	owner.pumping = true
	var repairs := 0
	var delivery_now := owner.delivery_time(now)
	var silent := owner.repair and delivery_now - owner.last_advertisement > SERVICE_GAP_MS
	for _attempt: int in MAX_FRAGMENTS_PER_PUMP:
		var keys := owner.streams.keys()
		var sent := false
		for _visit: int in keys.size():
			var key: String = keys[owner.rotation % keys.size()]; owner.rotation += 1
			var stream := owner.streams[key]
			if stream.queue.size() == stream.provisional: continue
			var message: Message
			# A late selection can inherit a longer native prefix. Only the
			# leading window is eligible until a cumulative receipt advances it.
			var limit := mini(stream.queue.size(), stream.provisional + MAX_UNCONFIRMED)
			for index: int in range(stream.provisional, limit):
				var candidate := stream.queue[index]
				if candidate.submitted:
					if repairs >= REPAIR_FRAGMENTS_PER_PUMP: continue
					# Do not spend extra retries during the suspended part of the grace period.
					if silent and delivery_now - candidate.submitted_at >= RECEIPT_TIMEOUT_MS: continue
					if not candidate.repairing and now - candidate.last < candidate.repair_delay: continue
				message = candidate
				break
			if message == null: continue
			if message.chunk == 0:
				# Variant byte arrays pad to four bytes; subtract their actual empty header.
				message.chunk = (budget - var_to_bytes([key,message.sequence,0,1,message.bytes.size(),PackedByteArray()]).size()) / 4 * 4
			if message.chunk < 4: owner.pumping = false; return
			var count := ceili(float(message.bytes.size()) / message.chunk)
			var starting_repair := message.submitted and not message.repairing
			var part := 0 if starting_repair else message.cursor
			var wire := var_to_bytes([key,message.sequence,part,count,message.bytes.size(),message.bytes.slice(part*message.chunk,(part+1)*message.chunk)])
			var status: Error = transmit.call(peer, wire)
			if _peers.get(peer) != owner: return
			if status != OK: owner.pumping = false; return
			if not message in stream.queue: continue
			if starting_repair: message.cursor = 0; message.repairing = true
			stream.tx += 1; stream.tx_bytes += wire.size(); message.cursor += 1
			if message.repairing:
				repairs += 1; stream.repairs += 1; stream.repair_bytes += wire.size()
				if message.cursor == 1:
					message.repaired = true
					# Karn's algorithm part 2: retain the backed-off floor as soon as a
					# repair fragment actually transmits, including multi-chunk messages.
					if delivery_now >= owner.next_backoff_at:
						var next_delay := mini(MAX_REPAIR_MS, message.repair_delay * 2)
						owner.repair_floor_ms = mini(MAX_REPAIR_MS, maxi(next_delay, _initial_repair_delay(owner) * 2))
						owner.next_backoff_at = delivery_now + owner.repair_floor_ms
			if message.cursor == count:
				if not message.submitted:
					stream.submitted += 1; stream.last_sent_size = message.bytes.size()
					stream.submitted_sequence = message.sequence
					message.first_sent_ms = delivery_now
					message.repair_delay = _initial_repair_delay(owner)
					message.submitted_at = delivery_now
					message.paused_at_submission = owner.pause_total(delivery_now)
				elif message.repairing:
					message.repair_delay = mini(MAX_REPAIR_MS, message.repair_delay * 2)
				message.submitted = true; message.repairing = false; message.last = now
				if not owner.repair:
					owner.pending -= message.bytes.size(); owner.messages -= 1
					if owner.provisional_until < 0: owner.provisional_until = now + RECOVERY_TIMEOUT_MS
					if now < owner.provisional_until:
						stream.provisional += 1
						owner.provisional_bytes += message.bytes.size()
						owner.provisional_count += 1
					else:
						stream.queue.pop_front()
			sent = true; break
		if not sent: break
	owner.pumping = false

func accept(peer: int, wire: PackedByteArray, now: int) -> void:
	var value: Variant = bytes_to_var(wire)
	if not value is Array or value.size() != 6 or not value[0] is String or not policies.has(value[0]): return
	for index: int in range(1,5):
		if not value[index] is int: return
	if value[1] < 1 or value[2] < 0 or value[3] < 1 or value[3] > 262144 or value[2] >= value[3] or value[4] < 1 or value[4] > policies[value[0]]._wire_message_limit() or not value[5] is PackedByteArray or value[5].is_empty(): return
	var key: String = value[0]; var stream := _stream(peer, key)
	var owner := _peers[peer]
	if not owner.failure.is_empty(): return
	_poll_stream(peer, key, owner, stream, now)
	if _peers.get(peer) != owner or not owner.failure.is_empty(): return
	stream.receipt_pending = true
	if value[1] != stream.expected or value[2] != stream.part:
		# Old fragments are harmless duplicates. Only a forward hole requires recovery.
		if value[1] > stream.expected or (value[1] == stream.expected and value[2] > stream.part):
			if stream.gap_through == 0:
				stream.gap_polled = now; stream.gap_elapsed = 0
				stream.gap_transport_paused = false; stream.gap_transport_pause_ms = 0; stream.gap_resume_grace_used = false
			stream.gap_through = maxi(stream.gap_through, value[1])
			# The opposite capability advertisement may arrive later. Retain the
			# original deadline instead of failing a recoverable asymmetric handshake.
		return
	if stream.part == 0:
		stream.count = value[3]; stream.size = value[4]
	if value[3] != stream.count or value[4] != stream.size or stream.incoming.size()+value[5].size() > stream.size: return
	if (stream.part+1 == stream.count) != (stream.incoming.size()+value[5].size() == stream.size): return
	stream.incoming.append_array(value[5]); stream.part += 1; stream.rx += 1; stream.rx_bytes += wire.size()
	if stream.part != stream.count: return
	var result := stream.incoming
	stream.incoming = PackedByteArray(); stream.part = 0; stream.expected += 1
	if stream.gap_through > 0:
		# The rejected bytes were never buffered. Stay in recovery until the
		# entire observed prefix has arrived in order, including its last message.
		if stream.expected > stream.gap_through:
			stream.gap_through = 0
			stream.gap_transport_paused = false; stream.gap_transport_pause_ms = 0; stream.gap_resume_grace_used = false
		else:
			stream.gap_elapsed = 0 # Only a complete original advances the deadline.
			stream.gap_transport_pause_ms = 0
			stream.gap_resume_grace_used = false
	stream.delivered += 1; stream.last_size = result.size(); stream.last_received = now
	received.emit(peer, key, result)

# Native first submission is FIFO. Only the oldest retained original can
# own the earliest receipt deadline. Failure may synchronously retire its owner.
func _receipt_expired(peer: int, key: String, owner: Peer, stream: Stream, now: int) -> bool:
	if not owner.repair or stream.queue.is_empty(): return false
	var message := stream.queue[0]
	now = owner.delivery_time(now)
	var age := now - message.submitted_at
	if message.submitted_at < 0 or age < RECEIPT_TIMEOUT_MS: return false
	# Only gaps overlapping this original count. Neither a retry nor a new
	# advertisement resets either deadline. Native disconnects still retire immediately.
	var paused := owner.pause_total(now) - message.paused_at_submission
	if age - paused < RECEIPT_TIMEOUT_MS:
		if age < RECEIPT_HARD_LIMIT_MS: return false
		if age < WORLD_UDP_RECEIPT_HARD_LIMIT_MS and world_udp_resume.is_valid() and world_udp_resume.call(peer): return false
	_fail(peer, key, owner, &"RELIABLE_ACK_TIMEOUT")
	return true

func poll(peer: int, now: int) -> void:
	var owner: Peer = _peers.get(peer)
	if owner == null or not owner.failure.is_empty(): return
	if owner.provisional_count > 0 and now >= owner.provisional_until:
		_settle_provisional(owner)
	for key: String in owner.streams.keys():
		var stream := owner.streams[key]
		if _receipt_expired(peer, key, owner, stream, now): return
		_poll_stream(peer, key, owner, stream, now)
		if _peers.get(peer) != owner or not owner.failure.is_empty(): return

func recovering(peer: int) -> bool:
	var owner: Peer = _peers.get(peer)
	if owner == null or not owner.failure.is_empty(): return false
	for stream: Stream in owner.streams.values():
		if stream.gap_through > 0: return true
	return false

func failure(peer: int) -> StringName:
	var owner: Peer = _peers.get(peer)
	return owner.failure if owner != null else &""

func pending_count(peer: int, key: String) -> int:
	var owner: Peer = _peers.get(peer)
	if owner == null or not owner.streams.has(key): return 0
	var stream := owner.streams[key]
	return stream.queue.size() - stream.provisional

func _poll_stream(peer: int, key: String, owner: Peer, stream: Stream, now: int) -> void:
	if stream.gap_through == 0 or owner.background_since >= 0: return
	var recovering_route: bool = transport_recovering.is_valid() and transport_recovering.call(peer) == true
	if recovering_route and stream.gap_transport_pause_ms < RECOVERY_PAUSE_CAP_MS:
		if stream.gap_transport_paused:
			stream.gap_transport_pause_ms = mini(RECOVERY_PAUSE_CAP_MS,
				stream.gap_transport_pause_ms + clampi(now - stream.gap_polled, 0, RECOVERY_FRAME_MS))
		stream.gap_transport_paused = true
		stream.gap_polled = now
		if stream.gap_transport_pause_ms < RECOVERY_PAUSE_CAP_MS:
			return
	if stream.gap_transport_paused:
		stream.gap_transport_paused = false
		var bound_ms: int = int(transport_bound_at.call(peer)) if transport_bound_at.is_valid() else (-1 if recovering_route else now)
		if not recovering_route and bound_ms >= 0:
			stream.gap_transport_pause_ms = 0
			stream.gap_polled = clampi(bound_ms, stream.gap_polled, now)
			stream.receipt_pending = true
			stream.next_receipt = mini(stream.next_receipt, now)
			if not stream.gap_resume_grace_used and RECOVERY_TIMEOUT_MS - stream.gap_elapsed < POST_RESUME_GRACE_MS:
				# One bounded post-resume service floor per gap mirrors MoveSyncTyped's
				# lifecycle floor so pre-handoff silence cannot immediately expire.
				stream.gap_resume_grace_used = true
				stream.gap_elapsed = RECOVERY_TIMEOUT_MS - POST_RESUME_GRACE_MS
		else:
			stream.gap_polled = now
	# Paused engines cannot receive repairs. Charge resumed frame service only;
	# duplicates, later sequences and partial progress never renew this budget.
	stream.gap_elapsed += clampi(now - stream.gap_polled, 0, RECOVERY_FRAME_MS)
	stream.gap_polled = now
	if stream.gap_elapsed >= RECOVERY_TIMEOUT_MS:
		_fail(peer, key, owner, &"RELIABLE_RECOVERY_TIMEOUT" if owner.repair else &"RELIABLE_STREAM_GAP")

func _fail(peer: int, key: String, owner: Peer, code: StringName) -> void:
	if _peers.get(peer) != owner or not owner.failure.is_empty(): return
	owner.failure = code
	failed.emit(peer, key, code)

func forget(peer: int) -> void:
	_peers.erase(peer)

func clear() -> void:
	_peers.clear()

func observation(peer: int, now: int) -> Dictionary:
	var result := {}
	var owner: Peer = _peers.get(peer)
	if owner == null: return result
	for key: String in owner.streams:
		var stream := owner.streams[key]
		result[key] = {"mode":DeliveryPolicy.Mode.RELIABLE,"data_sent":stream.tx,"data_received":stream.rx,
			"recovery_pending":stream.gap_through>0 and owner.failure.is_empty(),"recovery_elapsed_ms":stream.gap_elapsed if stream.gap_through>0 else null,
			"failure_code":String(owner.failure) if not owner.failure.is_empty() else null,
			"first_sent":stream.tx-stream.repairs,"first_bytes":stream.tx_bytes-stream.repair_bytes,"bytes_sent":stream.tx_bytes,"bytes_received":stream.rx_bytes,
			"retry_sent":stream.repairs if owner.repair else null,"retry_bytes":stream.repair_bytes if owner.repair else null,
			"retry_ratio":float(stream.repairs)/maxi(1,stream.tx) if owner.repair else null,
			"retry_byte_ratio":float(stream.repair_bytes)/maxi(1,stream.tx_bytes) if owner.repair else null,"duplicate_ratio":null,
			"confirmation_ratio":null,"reported_missing_ratio":null,"expired_ratio":null,"evicted_ratio":null,"ack_rtt_ms":{},
			"batches_submitted":stream.submitted,"confirmed_sequence":stream.confirmed_sequence,"messages_received":stream.delivered,"pending_batches":stream.queue.size()-stream.provisional,
			"last_sent_message_bytes":stream.last_sent_size if stream.last_sent_size>=0 else null,
			"last_message_bytes":stream.last_size if stream.last_size>=0 else null,
			"no_update_ms":now-stream.last_received if stream.last_received>=0 else null,"receive_repair":owner.repair}
	return result
