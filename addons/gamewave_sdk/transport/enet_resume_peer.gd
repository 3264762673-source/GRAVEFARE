# The engine owns this peer for the full session. Only the authenticated ENet
# route changes. No admission, identity or World decisions belong in this layer.
# Silence starts route repair; only the session owner ends the logical lifetime.
extends MultiplayerPeerExtension

const Backend := preload("enet_backend.gd")
const Traffic := preload("../monitoring/enet_traffic.gd")
const PING_MS := 1000
const SILENCE_MS := 3000
const CANDIDATE_TIMEOUTS_MS: Array[int] = [4000, 4000, 6000]
const RESUME_ACCEPT_GRACE_MS := 3000
const RETRY_DELAY_MS := 750
const MAX_EARLY_RETRIES := 6
const RECOVERY_PAUSE_CAP_MS := 30000
const RECOVERY_PAUSE_FRAME_MS := 250
const MAX_PACKETS := 256
const MAX_BACKLOG_PACKETS := 2048
const MAX_BYTES := 1024 * 1024
const MAGIC := 0x525747ff
const HEADER := 13
enum Frame { OFFER, PING, PONG, RESUME, ACCEPT, DATA, LEAVE }

class Packet extends RefCounted:
	var id: int
	var mode: MultiplayerPeer.TransferMode
	var channel: int
	var fragment: bool
	var bytes: PackedByteArray

class Route extends RefCounted:
	var physical: int
	var enabled := false
	# The server frames DATA behind OFFER immediately. Only a client that
	# demonstrated support can recover after losing this physical binding.
	var offer_pending := false
	var on_unreachable_timeout: Callable
	var recovery_ms := 0
	var owns_session: Callable
	var last_payload_ms := 0
	var handoff_until := 0
	var generation := 0
	var awaiting_confirmation := false
	var seen := 0
	var next_reliable_pong := 0
	var sent := 0
	var received := 0
	var acknowledged := 0
	var retained := 0
	var queued := 0
	var backlog: Array[PackedByteArray] = []

	func last_contact() -> int:
		return maxi(seen, last_payload_ms)

	func acknowledge(sequence: int) -> bool:
		if sequence > sent: return false
		var drop := sequence - acknowledged
		if drop <= 0: return true
		for i in drop:
			retained -= backlog[i].size()
		if drop >= backlog.size(): backlog.clear()
		else: backlog = backlog.slice(drop)
		acknowledged = sequence
		return true

class Candidate extends RefCounted:
	var expires: int
	var route: Route

var _native: MultiplayerPeer
var _capacity: int
var _server: bool
var _unique: int
var _status: MultiplayerPeer.ConnectionStatus
var _routes: Dictionary[int, Route] = {}
var _logical: Dictionary[int, int] = {}
var _pending: Dictionary[int, Candidate] = {}
var _departures: Dictionary[int, Route] = {}
var _queue: Array[Packet] = []
var _queue_bytes := 0
var _target := 0
var _mode := MultiplayerPeer.TRANSFER_MODE_RELIABLE
var _channel := 0
var _closed := false
var _leaving := false
var _renew: Callable
var _authorize: Callable
var _next_ping := 0
var _last_poll_ms := -1
var _probe_until := 0
var _retry_at := 0
var _candidate_index := 0
var _early_retries := 0
var _recovering := false
var _started_ms := 0
var _recovery_pause_ms := 0
var _route_bound_ms := -1
var _requesting := false
var _proof := PackedByteArray()
var _next_sweep := 0
var _next_recovery_check := 0
var _recovery_sample_ms := 0
var _recovery_remaining := 0

func _init(peer: MultiplayerPeer, server: bool, callback: Callable, capacity := 32) -> void:
	_capacity = capacity
	_server = server
	_native = peer
	_unique = peer.get_unique_id()
	_status = peer.get_connection_status()
	if server: _authorize = callback
	else: _renew = callback
	_bind(peer)

func _bind(peer: MultiplayerPeer) -> void:
	peer.peer_connected.connect(_connected.bind(peer.get_instance_id()))
	peer.peer_disconnected.connect(_disconnected.bind(peer.get_instance_id()))

func _connected(id: int, source_id: int) -> void:
	var source := _native
	if _closed or source == null or source.get_instance_id() != source_id or _leaving: return
	if source is ENetMultiplayerPeer and (_server or id == 1):
		var link := (source as ENetMultiplayerPeer).get_peer(id)
		if link != null: link.throttle_configure(500, 8, 2)
	if _server:
		# A candidate must never appear as a second Player in SceneMultiplayer.
		if _routes.has(id) or _pending.has(id):
			_native.disconnect_peer(id, true)
			return
		var candidate := Candidate.new()
		candidate.expires = Time.get_ticks_msec() + 10000
		_pending[id] = candidate
		return
	if id != 1: return
	if _recovering:
		if not _routes.has(1) or _proof.is_empty(): return
		var route := _routes[1]
		if _send(1, _frame(Frame.RESUME, _unique, route.received, _proof)) == OK:
			_proof.clear()
			# Handshake completion fires inside source.poll() right before _tick_client().
			# Preserve one bounded accept window so a stall-crossed candidate is not
			# destroyed on the same poll that queues RESUME.
			_retry_at = maxi(_retry_at, Time.get_ticks_msec() + RESUME_ACCEPT_GRACE_MS)
		return
	_unique = source.get_unique_id()
	_status = MultiplayerPeer.CONNECTION_CONNECTED
	_attach(id)

func _attach(id: int) -> void:
	var route := Route.new()
	route.physical = id
	_routes[id] = route
	_logical[id] = id
	if not _server and id == 1:
		_recovery_pause_ms = 0
		_route_bound_ms = Time.get_ticks_msec()
	peer_connected.emit(id)

func _disconnected(physical: int, source_id: int) -> void:
	if _closed or _native == null or _native.get_instance_id() != source_id: return
	_pending.erase(physical)
	_detach(physical, false)

# Native loss and a failed sequenced write must make the same decision.
func _detach(physical: int, disconnect: bool) -> void:
	var id: int = _logical.get(physical, 0)
	if id == 0: return
	_logical.erase(physical)
	var route := _routes[id]
	route.physical = 0
	if disconnect and _native != null and _native.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
		_native.disconnect_peer(physical, true)
		if _routes.get(id) != route: return
	if not _server:
		_route_bound_ms = -1
		if not _recovering and _probe_until == 0: _recovery_pause_ms = 0
	if not route.enabled or _leaving or (route.offer_pending and not _departures.has(id)):
		_retire(id, false)

func _is_unreachable(route: Route, now: int) -> bool:
	return route.physical == 0 or route.awaiting_confirmation or now - route.seen >= SILENCE_MS

# Called when the session removes this Player or an unreachable replay suffix
# overflows. A received LEAVE may still be draining its last reliable action.
func _prepare_session_timeout(id: int, now := -1) -> void:
	var route: Route = _routes.get(id)
	if not _server or _closed or route == null or not route.enabled or _departures.has(id): return
	if not _is_unreachable(route, Time.get_ticks_msec() if now < 0 else now): return
	if route.on_unreachable_timeout.is_valid(): route.on_unreachable_timeout.call()

func _retire(id: int, disconnect: bool, force := true) -> void:
	var route: Route = _routes.get(id)
	if route == null: return
	_departures.erase(id)
	_routes.erase(id)
	if route.physical != 0:
		_logical.erase(route.physical)
		if disconnect and _native != null: _native.disconnect_peer(route.physical, force)
	elif not _server:
		# An unbound candidate has no logical disconnect callback.
		var candidate := _native
		_native = null
		_proof.clear()
		if candidate != null: candidate.close()
	for i in range(_queue.size() - 1, -1, -1):
		if _queue[i].id == id:
			_queue_bytes -= _queue[i].bytes.size()
			_queue.remove_at(i)
	if not _server:
		_status = MultiplayerPeer.CONNECTION_DISCONNECTED
		_route_bound_ms = -1
		_recovery_pause_ms = 0
	peer_disconnected.emit(id)

# Called only after negotiated admission and activation.
func _enable_resume(id: int, on_unreachable_timeout := Callable(), recovery_ms := 0, owns_session := Callable()) -> void:
	var route: Route = _routes.get(id)
	if not _server or route == null or route.enabled: return
	route.on_unreachable_timeout = on_unreachable_timeout
	route.recovery_ms = recovery_ms
	route.owns_session = owns_session
	route.enabled = _send(route.physical, _frame(Frame.OFFER, id)) == OK
	route.offer_pending = route.enabled
	route.seen = Time.get_ticks_msec()

func _frame(kind: int, value := 0, ack := 0, payload := PackedByteArray()) -> PackedByteArray:
	var bytes := PackedByteArray()
	bytes.resize(HEADER)
	bytes.encode_u32(0, MAGIC)
	bytes[4] = kind
	bytes.encode_u32(5, value)
	bytes.encode_u32(9, ack)
	bytes.append_array(payload)
	return bytes

func _send(physical: int, bytes: PackedByteArray, mode := MultiplayerPeer.TRANSFER_MODE_RELIABLE, channel := 0) -> Error:
	if _native == null or physical == 0 or _native.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
		return ERR_UNAVAILABLE
	_native.set_target_peer(physical)
	_native.transfer_mode = mode
	_native.transfer_channel = channel
	return _native.put_packet(bytes)

func _poll() -> void:
	if _closed: return
	# LEAVE follows the last reliable action on the same lane. Let the outer
	# multiplayer poll deliver that action before announcing disconnection.
	if not _departures.is_empty():
		for id: int in _departures.keys():
			if _departures.has(id) and _departures[id].queued == 0: _retire(id, true, false)
			if _closed: return
	var source := _native
	var drained := 0
	if source != null and source.get_connection_status() != MultiplayerPeer.CONNECTION_DISCONNECTED:
		source.poll()
		for index in MAX_PACKETS:
			if _closed or source != _native or _queue.size() >= MAX_PACKETS or _queue_bytes >= MAX_BYTES or source.get_available_packet_count() == 0: break
			var physical := source.get_packet_peer()
			var mode := source.get_packet_mode()
			var channel := source.get_packet_channel()
			var fragment := mode == MultiplayerPeer.TRANSFER_MODE_UNRELIABLE_ORDERED and Backend.is_unreliable_fragment(source)
			_receive(physical, source.get_packet(), mode, channel, fragment)
			drained = index + 1
	if _closed: return
	var now := Time.get_ticks_msec()
	if _server:
		if now >= _next_sweep:
			_next_sweep = now + 100
			for physical: int in _pending.keys():
				if _pending.has(physical) and now >= _pending[physical].expires: _reject(physical)
		if not _closed: _poll_recovery(now, drained)
	else:
		_tick_client(now)

# Freeze the unread FIFO prefix at the sweep boundary. A full application queue
# may take several polls to drain. Later arrivals cannot extend the prefix, and
# routes that only expire during the drain belong to the next sample.
func _poll_recovery(now: int, drained: int) -> void:
	if _recovery_remaining == 0 and now < _next_recovery_check: return
	var unread := 0
	if _native != null and _native.get_connection_status() != MultiplayerPeer.CONNECTION_DISCONNECTED:
		unread = _native.get_available_packet_count()
	if _recovery_remaining > 0:
		_recovery_remaining = clampi(_recovery_remaining - drained, 0, unread)
	else:
		_next_recovery_check = now + 1000
		_recovery_sample_ms = now
		_recovery_remaining = unread
	if _recovery_remaining == 0: _check_recovery(_recovery_sample_ms)

# One pass over each bounded roster. Only live candidates hold a route while
# authorizing. An accepted binding gets its own grace, never another's deadline.
func _check_recovery(now: int) -> void:
	var pending: Dictionary[Route, int] = {}
	for candidate: Candidate in _pending.values():
		if candidate.route != null:
			pending[candidate.route] = maxi(pending.get(candidate.route, 0), candidate.expires)
	for id: int in _routes.keys():
		var route: Route = _routes.get(id)
		if route == null or not route.enabled or route.recovery_ms <= 0 or _departures.has(id): continue
		var contact := route.last_contact()
		var deadline := contact + route.recovery_ms
		if route.awaiting_confirmation and route.physical != 0:
			deadline = maxi(deadline, route.handoff_until) + RESUME_ACCEPT_GRACE_MS
		if now < deadline or now < pending.get(route, 0) or not route.owns_session.is_valid(): continue
		var generation := route.generation
		if not route.owns_session.call(): continue
		if _routes.get(id) != route or route.generation != generation or _departures.has(id) or route.last_contact() != contact: continue
		_retire(id, true)
		GameWaveLog.event(GameWaveLog.Level.INFO, "native_enet", {
			"event": "udp_recovery_expired", "peer_id": id, "generation": generation,
			"silence_ms": now - contact, "physical_bound": route.physical != 0,
			"awaiting_confirmation": route.awaiting_confirmation,
		})

func _tick_client(now: int) -> void:
	var poll_gap := now - _last_poll_ms if _last_poll_ms >= 0 else 0
	_last_poll_ms = now
	var route: Route = _routes.get(1)
	if route == null or not route.enabled or _leaving:
		if _status != MultiplayerPeer.CONNECTION_DISCONNECTED and _native != null: _status = _native.get_connection_status()
		return
	var was_recovering := _unbound_client() or _probe_until != 0
	if was_recovering:
		_recovery_pause_ms = mini(RECOVERY_PAUSE_CAP_MS, _recovery_pause_ms + clampi(poll_gap, 0, RECOVERY_PAUSE_FRAME_MS))
	if not _recovering and (route.physical == 0 or now - route.seen >= SILENCE_MS):
		# A local stall can skip the scheduled reliable retry. Keep receiving
		# on the old route for one bounded round trip before destroying it.
		if route.physical != 0:
			if _probe_until == 0 and poll_gap > PING_MS:
				_probe_until = now + PING_MS
				_next_ping = _probe_until
				_route_bound_ms = -1
				if not was_recovering: _recovery_pause_ms = 0
				if _send(route.physical, _frame(Frame.PING, route.generation, route.received), MultiplayerPeer.TRANSFER_MODE_RELIABLE) == OK:
					GameWaveLog.event(GameWaveLog.Level.INFO, "native_enet", {
						"event": "udp_route_probe", "poll_gap_ms": poll_gap,
						"silence_ms": now - route.seen, "generation": route.generation,
					})
					return
			elif _probe_until != 0 and now < _probe_until:
				return
		_probe_until = 0
		_recovering = true
		_route_bound_ms = -1
		if not was_recovering: _recovery_pause_ms = 0
		_started_ms = now
		_candidate_index = 0
		_early_retries = 0
		_retry_at = now
	if _recovering:
		if _requesting: return
		# An async native open can fail without emitting peer_connected.
		# Only shorten waits before RESUME. Keep normal backoff on sustained failure.
		if _native != null and not _proof.is_empty() and _early_retries < MAX_EARLY_RETRIES \
				and _native.get_connection_status() == MultiplayerPeer.CONNECTION_DISCONNECTED:
			var failed := _native
			_native = null
			_proof.clear()
			_early_retries += 1
			_retry_at = mini(_retry_at, now + RETRY_DELAY_MS)
			failed.close()
		if now >= _retry_at: _replace(route)
	elif now >= _next_ping:
		# ENet can discard an unreliable packet after accepting the write.
		# Upgrade the next scheduled round trip if the previous ping went
		# unanswered, or a late poll leaves only one interval before recovery.
		var missed := route.seen < _next_ping - PING_MS
		var last_chance := now - route.seen >= SILENCE_MS - PING_MS
		var first_offer := route.generation == 0 and _next_ping == 0
		var mode := MultiplayerPeer.TRANSFER_MODE_RELIABLE if first_offer or missed or last_chance else MultiplayerPeer.TRANSFER_MODE_UNRELIABLE
		_next_ping = now + PING_MS
		_send(1, _frame(Frame.PING, route.generation, route.received), mode)

func _replace(route: Route) -> void:
	var old := _native
	_native = null
	_logical.clear()
	route.physical = 0
	if old != null: old.close()
	_proof.clear()
	route.generation += 1
	_requesting = true
	if _renew.is_valid(): await _renew.call(self, route.generation)
	_requesting = false
	if _native == null: _retry_at = Time.get_ticks_msec() + RETRY_DELAY_MS

func _install_candidate(peer: MultiplayerPeer, generation: int, proof: PackedByteArray) -> void:
	if _closed or _leaving or not _recovering or not _routes.has(1) or _routes[1].generation != generation or proof.is_empty():
		peer.close()
		return
	_native = peer
	_proof = proof
	_bind(peer)
	# Only installed sockets consume the fast retries. Grant requests can fail
	# before a socket exists, and generations span multiple interruptions.
	_retry_at = Time.get_ticks_msec() + CANDIDATE_TIMEOUTS_MS[_candidate_index]
	_candidate_index = mini(_candidate_index + 1, CANDIDATE_TIMEOUTS_MS.size() - 1)

func _reject_renewal(generation: int) -> void:
	if _closed or _leaving or not _recovering or not _requesting: return
	var route: Route = _routes.get(1)
	if route != null and route.generation == generation: _retire(1, false)

func _receive(physical: int, bytes: PackedByteArray, mode: MultiplayerPeer.TransferMode, channel: int, fragment: bool) -> void:
	var framed := bytes.size() >= HEADER and bytes.decode_u32(0) == MAGIC
	if _server and _pending.has(physical):
		var candidate := _pending[physical]
		if candidate.route != null: return
		if framed:
			if bytes[4] == Frame.RESUME and bytes.size() <= 8192 and mode == MultiplayerPeer.TRANSFER_MODE_RELIABLE:
				_handoff(physical, candidate, bytes)
			else: _reject(physical)
			return
		if _routes.size() >= _capacity:
			_reject(physical)
			return
		_pending.erase(physical)
		_attach(physical)
	if not _server and _recovering:
		if _leaving: return
		if framed and bytes[4] == Frame.ACCEPT and _routes.has(1):
			var client := _routes[1]
			if bytes.decode_u32(5) != client.generation or not client.acknowledge(bytes.decode_u32(9)): return
			client.physical = 1
			_logical[1] = 1
			client.seen = Time.get_ticks_msec()
			_recovering = false
			_recovery_pause_ms = 0
			_route_bound_ms = client.seen
			GameWaveLog.event(GameWaveLog.Level.INFO, "native_enet", {
				"event": "udp_route_resumed", "elapsed_ms": client.seen - _started_ms, "generation": client.generation,
			})
			_next_ping = 0
			_replay(client)
		return
	var id: int = _logical.get(physical, 0)
	var route: Route = _routes.get(id)
	if route == null or route.physical != physical or _departures.has(id): return
	if framed:
		var value := bytes.decode_u32(5)
		var ack := bytes.decode_u32(9)
		if not _server and bytes[4] == Frame.OFFER and not route.enabled and value == _unique:
			route.seen = Time.get_ticks_msec()
			# A buffered OFFER can predate a long stall. Let this poll use the
			# existing bounded probe instead of starting a new silence window.
			if _last_poll_ms >= 0 and route.seen - _last_poll_ms >= SILENCE_MS:
				route.seen = _last_poll_ms
			route.enabled = true
			return
		if not route.enabled: return
		match bytes[4]:
			Frame.LEAVE:
				if _server: _departures[id] = route
				return
			Frame.PING, Frame.PONG:
				if bytes.size() != HEADER or _server != (bytes[4] == Frame.PING) or value != route.generation or not route.acknowledge(ack): return
				route.offer_pending = false
				route.awaiting_confirmation = false
				route.seen = Time.get_ticks_msec()
				if not _server and _probe_until != 0:
					_probe_until = 0
					_recovery_pause_ms = 0
					_route_bound_ms = route.seen
				if _server:
					# Protect both directions of a retry. Bound reliable responses
					# independently of the sender's packet rate, allowing for jitter.
					var reply := MultiplayerPeer.TRANSFER_MODE_UNRELIABLE
					if mode == MultiplayerPeer.TRANSFER_MODE_RELIABLE and route.seen >= route.next_reliable_pong:
						route.next_reliable_pong = route.seen + PING_MS / 2
						reply = MultiplayerPeer.TRANSFER_MODE_RELIABLE
					_send(physical, _frame(Frame.PONG, value, route.received), reply)
				return
			Frame.DATA:
				if mode != MultiplayerPeer.TRANSFER_MODE_RELIABLE or value != route.received + 1 or ack > 255 or bytes.size() == HEADER: return
				# Older clients may lose their first best-effort PING.
				route.offer_pending = false
				# The client only replays after ACCEPT. This confirms the new
				# path even if its first unreliable PING was lost.
				if route.awaiting_confirmation:
					route.awaiting_confirmation = false
					route.seen = Time.get_ticks_msec()
				route.received = value
				if value % 32 == 0:
					var kind := Frame.PONG if _server else Frame.PING
					_send(physical, _frame(kind, route.generation, value), MultiplayerPeer.TRANSFER_MODE_UNRELIABLE)
				channel = ack
				bytes = bytes.slice(HEADER)
			_: return
	# Current-route payloads also prove inbound activity. Keep the heartbeat
	# separate: gameplay alone cannot establish a return path for Delivery.
	if _server and route.enabled and not route.awaiting_confirmation and not bytes.is_empty() \
			and (framed or mode != MultiplayerPeer.TRANSFER_MODE_RELIABLE):
		route.last_payload_ms = Time.get_ticks_msec()
	var packet := Packet.new()
	packet.id = id
	packet.channel = channel
	packet.mode = mode
	packet.fragment = fragment
	packet.bytes = bytes
	route.queued += 1
	_queue.append(packet)
	_queue_bytes += bytes.size()

func _reject(physical: int) -> void:
	_pending.erase(physical)
	_native.disconnect_peer(physical, true)

func _handoff(physical: int, candidate: Candidate, bytes: PackedByteArray) -> void:
	var id := bytes.decode_u32(5)
	var route: Route = _routes.get(id)
	var ack := bytes.decode_u32(9)
	if route == null or _departures.has(id) or not route.enabled or ack > route.sent or not _authorize.is_valid():
		_reject(physical)
		return
	# Only a candidate started during the original window can delay retirement.
	# Repeated or stalled authorizations cannot move the ceiling forward.
	if route.recovery_ms > 0 and Time.get_ticks_msec() >= route.last_contact() + route.recovery_ms:
		_reject(physical)
		return
	candidate.route = route
	var generation: int = await _authorize.call(id, bytes.slice(HEADER).get_string_from_utf8())
	if _closed or _pending.get(physical) != candidate: return
	var now := Time.get_ticks_msec()
	if generation <= route.generation or _departures.has(id) or _routes.get(id) != route or now >= candidate.expires:
		_reject(physical)
		return
	_pending.erase(physical)
	var old := route.physical
	if old != 0:
		_logical.erase(old)
		_native.disconnect_peer(old, true)
	route.physical = physical
	_logical[physical] = id
	route.generation = generation
	route.offer_pending = false
	route.next_reliable_pong = 0
	# Issuing ACCEPT alone does not establish a working return path.
	route.handoff_until = candidate.expires
	route.awaiting_confirmation = true
	route.acknowledge(ack)
	if _write_reliable(route, _frame(Frame.ACCEPT, generation, route.received)):
		_replay(route)

# Once sequenced, the bridge owns the frame. Never send a later sequence
# past a failed write, even when heartbeats on that socket still work.
func _write_reliable(route: Route, bytes: PackedByteArray) -> bool:
	var physical := route.physical
	if physical == 0: return false
	if _send(physical, bytes) == OK: return true
	if route.physical == physical and _routes.get(_logical.get(physical, 0)) == route:
		_detach(physical, true)
	return false

func _replay(route: Route) -> void:
	for bytes: PackedByteArray in route.backlog:
		if not _write_reliable(route, bytes): break

func _put_packet_script(bytes: PackedByteArray) -> Error:
	var id := _target if _server else 1
	var route: Route = _routes.get(id)
	if route == null: return ERR_UNAVAILABLE
	if not route.enabled: return _send(route.physical, bytes, _mode, _channel)
	if _mode != MultiplayerPeer.TRANSFER_MODE_RELIABLE:
		if route.physical == 0: return OK
		return _send(route.physical, bytes, _mode, _channel)
	# Serialize reliable traffic on the same native lane as ACCEPT. Preserve
	# Godot channel metadata and retain only a bounded unacknowledged suffix.
	if route.backlog.size() >= MAX_BACKLOG_PACKETS or route.retained + bytes.size() + HEADER > MAX_BYTES:
		var now := Time.get_ticks_msec()
		var unreachable := _is_unreachable(route, now)
		GameWaveLog.event(GameWaveLog.Level.WARN, "native_enet", {
			"event": "udp_backlog_overflow",
			"role": "server" if _server else "client",
			"peer_id": id,
			"generation": route.generation,
			"backlog_packets": route.backlog.size(),
			"retained_bytes": route.retained,
			"packet_bytes": bytes.size(),
			"silence_ms": maxi(0, now - route.seen),
			"physical_bound": route.physical != 0,
			"awaiting_confirmation": route.awaiting_confirmation,
			"unreachable": unreachable,
			"leaving": _departures.has(id) if _server else _leaving,
		})
		# LEAVE already scheduled retirement in _poll. Even with queued == 0,
		# the composite may still be dispatching this player's final actions.
		if _departures.has(id): return ERR_OUT_OF_MEMORY
		if _server: _prepare_session_timeout(id, now)
		if _routes.get(id) == route: _retire(id, true)
		return ERR_OUT_OF_MEMORY
	var frame := _frame(Frame.DATA, route.sent + 1, _channel, bytes)
	route.sent += 1
	route.retained += frame.size()
	route.backlog.append(frame)
	if not _write_reliable(route, frame) and _routes.get(id) != route:
		return ERR_CONNECTION_ERROR
	return OK

func _unbound_client() -> bool:
	return not _server and (_recovering or (_routes.has(1) and _routes[1].physical == 0))

# Active client route probe or handoff within the bounded pause budget;
# closed, leaving, retired and pause-exhausted peers return false.
func _client_route_recovering() -> bool:
	return not _server and not _closed and not _leaving and _routes.has(1) \
		and (_unbound_client() or _probe_until != 0) and _recovery_pause_ms < RECOVERY_PAUSE_CAP_MS

# Monotonic timestamp when the bound client route became serviceable, or -1 if unbound/unavailable.
func _client_route_bound_ms() -> int:
	if _server or _closed or _leaving or not _routes.has(1) or _unbound_client() or _probe_until != 0:
		return -1
	return _route_bound_ms

# Negotiation belongs to the logical route and survives physical replacement.
func _world_udp_resume_enabled(id: int) -> bool:
	var route: Route = _routes.get(id if _server else 1)
	return not _closed and not _leaving and route != null and route.enabled

# MoveSync samples the same native link that sends unreliable input. A
# connected candidate is not the authority until ACCEPT restores the binding.
func _bound_authority_link() -> ENetPacketPeer:
	if _client_route_bound_ms() < 0 or not _world_udp_resume_enabled(1):
		return null
	if not _native is ENetMultiplayerPeer or _native.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
		return null
	if _routes[1].physical != 1 or _logical.get(1) != 1:
		return null
	return (_native as ENetMultiplayerPeer).get_peer(1)

# Delivery already owns its originals. Do not fill the route's replay suffix
# with repeated repair fragments while the remote application cannot service it.
func _delivery_can_send(id: int) -> bool:
	var route: Route = _routes.get(id if _server else 1)
	return not _closed and not _leaving and route != null and route.physical != 0 \
		and not route.awaiting_confirmation and (not route.enabled or Time.get_ticks_msec() - route.seen < SILENCE_MS)

func _disconnect_peer(id: int, force: bool) -> void:
	if _server:
		_retire(id, true, force)
		return
	_leaving = true
	if _unbound_client():
		_retire(1, false)
		return
	if _routes.has(1) and _routes[1].enabled and not force and _send(1, _frame(Frame.LEAVE)) == OK:
		return
	if _native != null and _native.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
		_native.disconnect_peer(id, force)
	else: _retire(id, false)

func _close() -> void:
	_closed = true
	_status = MultiplayerPeer.CONNECTION_DISCONNECTED
	_route_bound_ms = -1
	_recovery_pause_ms = 0
	_routes.clear()
	_departures.clear()
	_logical.clear()
	_pending.clear()
	_queue.clear()
	_queue_bytes = 0
	_proof.clear()
	if _native != null: _native.close()
	_native = null

func _get_available_packet_count() -> int:
	return _queue.size()

func _get_packet_script() -> PackedByteArray:
	if _queue.is_empty(): return PackedByteArray()
	var packet: Packet = _queue.pop_front()
	_routes[packet.id].queued -= 1
	_queue_bytes -= packet.bytes.size()
	return packet.bytes

func _get_packet_peer() -> int:
	return _queue[0].id if not _queue.is_empty() else 0

func _get_packet_channel() -> int:
	return _queue[0].channel if not _queue.is_empty() else 0

func _get_packet_mode() -> MultiplayerPeer.TransferMode:
	return _queue[0].mode if not _queue.is_empty() else MultiplayerPeer.TRANSFER_MODE_RELIABLE

func _enet_is_unreliable_fragment() -> bool:
	return not _queue.is_empty() and _queue[0].fragment

func _get_unique_id() -> int:
	return _unique

func _get_connection_status() -> MultiplayerPeer.ConnectionStatus:
	return _status

func _get_max_packet_size() -> int:
	return 65535 - HEADER

func _is_server() -> bool:
	return _server

func _is_server_relay_supported() -> bool:
	return true

func _set_target_peer(id: int) -> void:
	_target = id

func _set_transfer_mode(mode: MultiplayerPeer.TransferMode) -> void:
	_mode = mode

func _get_transfer_mode() -> MultiplayerPeer.TransferMode:
	return _mode

func _set_transfer_channel(channel: int) -> void:
	_channel = channel

func _get_transfer_channel() -> int:
	return _channel

func _set_refuse_new_connections(value: bool) -> void:
	if _native != null: _native.refuse_new_connections = value

func _is_refusing_new_connections() -> bool:
	return _native != null and _native.refuse_new_connections

func get_enet_transport_contract() -> String:
	return Backend.CONTRACT

func get_enet_counter_generation() -> int:
	return _native.get_instance_id() if _native != null else -1

# Read only the current binding. Candidates and retired sockets must never
# contribute measurements to a logical peer, including during a handoff.
func _lag_transport_snapshot() -> Dictionary:
	var peers := {}
	var source := _native
	if source != null and source.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
		var native_peers := {}
		if not source is ENetMultiplayerPeer and source.has_method("_lag_transport_snapshot"):
			native_peers = source.call("_lag_transport_snapshot").get("peers", {})
		for id: int in _routes:
			var route := _routes[id]
			var physical := route.physical
			if physical == 0 or _logical.get(physical) != id or route.awaiting_confirmation or _departures.has(id):
				continue
			var link := {}
			if source is ENetMultiplayerPeer:
				link = SessionMetrics._enet_snapshot(source.get_peer(physical))
			else:
				# Keep native identifiers and provider-owned records out of the logical view.
				var sample: Dictionary = native_peers.get(str(physical), {})
				for key in ["rtt_ms", "rtt_variance_ms", "packet_loss_ratio"]:
					if sample.get(key) is float or sample.get(key) is int: link[key] = sample[key]
				if sample.get("measurement") is String: link["measurement"] = sample.measurement
			if link.has("rtt_ms") or link.has("packet_loss_ratio"):
				link["coverage"] = "enet"
				peers[str(id)] = link
	return {"transport": "enet", "coverage": "enet" if not peers.is_empty() else "native_counters_unavailable",
		"peers": peers, "queued_packets": _queue.size()}

func _enet_pop_counters() -> PackedFloat64Array:
	if _native == null or _native.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED: return PackedFloat64Array()
	if _native is ENetMultiplayerPeer: return PackedFloat64Array(Traffic._read((_native as ENetMultiplayerPeer).host))
	return _native.call("_enet_pop_counters") if _native.has_method("_enet_pop_counters") else PackedFloat64Array()
