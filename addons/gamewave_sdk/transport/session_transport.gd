## Transport-owned registered byte channels with configurable unreliable, window-ACK or native reliable delivery.
## Obtain through GameSession.transport or SessionServer.transport. Gameplay admission
## remains the caller's existing SessionServer Player check; transport readiness is separate.
class_name SessionTransport
extends Node

## A complete message arrived on a configured stream. Messages may arrive out of order.
signal received(peer: int, stream: String, bytes: PackedByteArray)
## Internal observation: every fragment of a batch was accepted by the native peer.
signal _submitted(peer: int, stream: String, batch: int)
## Internal scheduling boundary for producers with a coalesced, current offer.
signal _before_window_pump(peer: int)
## Internal lifecycle boundary: observers finish before connection counters clear.
signal _retiring
## Internal failure of one current peer's ordered reliable delivery.
signal _delivery_failed(peer: int, stream: String, code: StringName, scope: String)
const MessageCodec := preload("./delivery_message_codec.gd")
const DeliveryWindow :=  preload("./delivery_window.gd")
## Internal wire identifier for scoped delivery packets.
const MAGIC := "GWDM3\n"
## Internal wire identifier for capability negotiation.
const HELLO := "GWDH3\n"
## Internal wire identifier for native reliable fragments.
const RELIABLE := "GWDR2\n"
## Internal shared-owner metadata key on SceneMultiplayer.
const META := "gamewave_delivery_owner"

## Internal bounded packet observations.
const PacketReceipts := preload("./packet_receipts.gd")
## Internal optional scoped extension; preceding peers continue using MAGIC unchanged.
const NUMBERED := "GWDQ1\n"
## Internal cumulative observation report prefix.
const RECEIPTS := "GWDS1\n"
## Internal optional receive-repair advertisement and cumulative receipt.
const RELIABLE_REPAIR := "GWDC1\n"
## Internal cumulative ordered-byte receipt, scoped to both connection nonces.
const RELIABLE_ACK := "GWDA1\n"
## Internal grace for optional repair negotiation after ordinary HELLO.
const _RELIABLE_GRACE_MS := 500
## Internal byte cost of a packet kind and sequence.
const NUMBER_HEADER := 9

class Link extends RefCounted:
	var enet := false
	var receipts := PacketReceipts.new()
	var traffic := preload("./traffic_rates.gd").new()
	var local_nonce := Crypto.new().generate_random_bytes(16).hex_encode()
	var remote_nonce := ""
	var confirmed_ms := -1
	var confirmed: bool:
		get: return confirmed_ms >= 0
	var next_hello := 0
	var offered_budget := 0
	var remote_budget := 0
	var packet_budget := 0
	var reliable_repair := false
	var next_repair_hello := 0
	var repair_hello_attempts := 0
	var reliable_start_after := -1
	var delivery_failure: StringName = &""
	var delivery_failure_stream := ""
	var delivery_failure_reported := false
	var submission_frame := -1
	var submission_pending := 0
	var submission_revision := 0

	func pending_for_submit(observed: int, frame: int, reserve := true) -> int:
		if observed < 0: return observed
		submission_revision += 1
		if not reserve:
			# No waiting short packet, or no selected provider queue: preserve
			# the existing native observation without a local burst reservation.
			submission_frame = -1; submission_pending = 0
			return observed
		# Native workers may publish pending bytes after send() returns. Keep a
		# conservative floor for this process frame, shared by all delivery modes.
		if frame != submission_frame:
			submission_frame = frame
			submission_pending = observed
		else: submission_pending = maxi(submission_pending, observed)
		return submission_pending

	func reserve_submit(cost: int) -> int:
		submission_pending += cost
		submission_revision += 1
		return submission_revision

	func refund_submit(revision: int, cost: int) -> void:
		# Reentrant observation, release or submission owns a newer floor. Keep
		# it conservative until release/the next frame instead of subtracting
		# an old reservation from possibly overlapping native observations.
		if submission_revision != revision: return
		submission_pending -= cost
		submission_revision += 1

	func _init() -> void:
		traffic.sample(Time.get_ticks_msec())

var _webrtc_overload_protection: bool = bool(ProjectSettings.get_setting("gamewave_sdk/delivery/webrtc_overload_protection", true))
var _window := DeliveryWindow.new()
var _reliable := preload("./delivery_reliable.gd").new()
## Internal scoped engine receive-integrity observer.
const ReceiveGuard := preload("./webrtc_receive_guard.gd")
var _receive_guard: ReceiveGuard
const PacketBridge := preload("./engine_packet_bridge.gd")
var _bridge: RefCounted
var _channels: Dictionary[String, TransportChannel] = {}
## Error from the most recent channel registration; null registration never changes existing state.
var registration_error: Error = OK
var _api: SceneMultiplayer
var _peer: MultiplayerPeer
var _links: Dictionary[int, Link] = {}
var _enabled := false
var _trace_counts: Dictionary[String, int] = {}
var _opt_in := bool(ProjectSettings.get_setting("gamewave_sdk/delivery/enabled", true))
var _mtu := clampi(int(ProjectSettings.get_setting("gamewave_sdk/delivery/mtu", 1200)), 1200, 1400)
var _compression := str(ProjectSettings.get_setting("gamewave_sdk/delivery/compression", "zstd"))
var _transport_frozen := false
## Normal session departure pauses SDK delivery while the engine peer closes.
var _departure_frozen := false
## Departing session owners retain their freeze independently of other users.
var _departure_freezes: Dictionary[int, bool] = {}
var _blocked_submissions := 0
var _scope: WeakRef
var _users: Dictionary[int, WeakRef] = {}
var _retired := false

static func _ensure(host: Node, lifetime: Node = null) -> SessionTransport:
	if not is_instance_valid(host) or not host.is_inside_tree() or host.is_queued_for_deletion(): return null
	var api := host.multiplayer as SceneMultiplayer
	if api == null: return null
	if lifetime == null: lifetime = host
	if not is_instance_valid(lifetime) or lifetime.is_queued_for_deletion(): return null
	var reference: Variant = api.get_meta(META) if api.has_meta(META) else null
	if reference is WeakRef:
		var existing: Variant = reference.get_ref()
		if is_instance_valid(existing) and not existing._retired and not existing.is_queued_for_deletion():
			existing._retain(lifetime)
			return existing
	# Retain the former public type for source-compatible session.delivery callers.
	var owner: SessionTransport = load("res://addons/gamewave_sdk/session/session_delivery.gd").new()
	owner.name = "GameWaveDelivery"
	owner._scope = weakref(api)
	owner._retain(lifetime)
	api.set_meta(META, weakref(owner))
	# Separate subtrees can explicitly share one engine API. The SceneTree owns
	# the shared node; routing uses the captured API rather than inherited scope.
	var parent := host.get_tree().root
	if parent.is_node_ready():
		owner._attach(parent)
		if owner._retired: return null
	else: owner._attach.call_deferred(parent)
	return owner

func _attach(parent: Node) -> void:
	# Initial scene readiness can still be iterating this scope's children.
	# Cancellation before the deferred mount must not revive a retired owner.
	if _retired or is_queued_for_deletion(): return
	if not is_instance_valid(parent) or not parent.is_inside_tree() or parent.is_queued_for_deletion():
		_retire()
		queue_free()
		return
	parent.add_child(self)
	if not is_inside_tree():
		# A ready parent can still be locked by a synchronous exit callback.
		_retire()
		queue_free()

func _retain(lifetime: Node) -> void:
	var id := lifetime.get_instance_id()
	if _users.has(id): return
	_users[id] = weakref(lifetime)
	lifetime.tree_exiting.connect(_release.bind(id), CONNECT_ONE_SHOT)

func _release(id: int) -> void:
	var reference: WeakRef = _users.get(id)
	if reference == null: return
	var lifetime: Node = reference.get_ref()
	var callback := _release.bind(id)
	if is_instance_valid(lifetime) and lifetime.tree_exiting.is_connected(callback):
		lifetime.tree_exiting.disconnect(callback)
	_users.erase(id)
	_departure_freezes.erase(id)
	_departure_frozen = not _departure_freezes.is_empty()
	if _users.is_empty():
		_retire()
		queue_free()

## Freeze SDK sends and delivery pumps while a session-owned peer negotiates
## closure. The receiver routes and engine peer remain mounted.
func _freeze_for_departure(owner_id: int) -> void:
	if not _retired and _users.has(owner_id):
		_departure_freezes[owner_id] = true
		_departure_frozen = true

## Release one completed departure while the lifetime owner remains in the tree.
func _unfreeze_for_departure(owner_id: int) -> void:
	_departure_freezes.erase(owner_id)
	_departure_frozen = not _departure_freezes.is_empty()

func _retire() -> void:
	if _retired: return
	_retired = true
	set_process(false)
	_unroute()
	_retiring.emit()
	var api: SceneMultiplayer = _scope.get_ref() if _scope != null else null
	if is_instance_valid(api) and api.has_meta(META):
		var reference: Variant = api.get_meta(META)
		if reference is WeakRef and reference.get_ref() == self: api.remove_meta(META)
	for id: int in _users.keys():
		var lifetime: Node = _users[id].get_ref()
		var callback := _release.bind(id)
		if is_instance_valid(lifetime) and lifetime.tree_exiting.is_connected(callback):
			lifetime.tree_exiting.disconnect(callback)
	_users.clear()
	_departure_freezes.clear()
	_departure_frozen = false
	_detach()
	_channels.clear()

func _world_udp_resume_enabled(peer: int) -> bool:
	if _retired or _peer == null or _api == null or _api.multiplayer_peer != _peer or not _links.has(peer): return false
	var backend := _peer._delivery_backend(peer) as MultiplayerPeer if _peer is MultiTransportPeer else _peer
	return backend != null and backend.has_method("_world_udp_resume_enabled") and backend.call("_world_udp_resume_enabled", peer) == true

func _transport_recovering(peer: int) -> bool:
	if _retired or _departure_frozen or peer != 1: return false
	var api: SceneMultiplayer = _api if _api != null else (_scope.get_ref() as SceneMultiplayer if _scope != null else null)
	if api == null: return false
	var current: MultiplayerPeer = _peer if _peer != null else api.multiplayer_peer
	if current == null or api.multiplayer_peer != current: return false
	var backend := current._delivery_backend(peer) as MultiplayerPeer if current is MultiTransportPeer else current
	return backend != null and backend.has_method("_client_route_recovering") and backend.call("_client_route_recovering") == true

func _transport_route_bound_ms(peer: int) -> int:
	if _retired or _departure_frozen or peer != 1: return -1
	var api: SceneMultiplayer = _api if _api != null else (_scope.get_ref() as SceneMultiplayer if _scope != null else null)
	if api == null: return -1
	var current: MultiplayerPeer = _peer if _peer != null else api.multiplayer_peer
	if current == null or api.multiplayer_peer != current: return -1
	var backend := current._delivery_backend(peer) as MultiplayerPeer if current is MultiTransportPeer else current
	if backend != null and backend.has_method("_client_route_bound_ms"):
		return int(backend.call("_client_route_bound_ms"))
	return -1

func _ready() -> void:
	_reliable.world_udp_resume = _world_udp_resume_enabled
	_reliable.transport_recovering = _transport_recovering
	_reliable.transport_bound_at = _transport_route_bound_ms
	_reliable.received.connect(_dispatch_received)
	_reliable.failed.connect(_reliable_failed)
	_window.received.connect(_dispatch_received)
	_window.submitted.connect(_dispatch_submitted)
	process_mode = Node.PROCESS_MODE_ALWAYS

## Register a logical channel on both endpoints. Names do not allocate native channels.
## Repeating the same resolved policy returns the same handle; conflicts return null.
## Handles survive peer reconnects. Unbind receivers on game/session retirement.
func register_channel(key: String, policy: DeliveryPolicy) -> TransportChannel:
	policy = _resolved_policy(policy)
	registration_error = OK
	if _retired or not _opt_in:
		registration_error = ERR_UNAVAILABLE
		return null
	if policy == null or not policy.is_valid():
		registration_error = ERR_INVALID_PARAMETER
		return null
	if _channels.has(key):
		if not _channels[key]._policy.equivalent(policy):
			registration_error = ERR_ALREADY_IN_USE
			return null
		return _channels[key]
	var existing: DeliveryPolicy = _reliable.policies.get(key) if _reliable.policies.has(key) else _window._policies.get(key)
	if existing != null:
		if not existing.equivalent(policy):
			registration_error = ERR_ALREADY_IN_USE
			return null
	else:
		registration_error = configure(key, policy)
		if registration_error != OK: return null
	var channel := TransportChannel.new()
	channel._owner = weakref(self)
	channel._key = key
	channel._policy = policy.copy()
	_channels[key] = channel
	return channel

func _dispatch_received(peer: int, key: String, bytes: PackedByteArray) -> void:
	if _retired or is_queued_for_deletion(): return
	var policy: DeliveryPolicy = _reliable.policies.get(key) if _reliable.policies.has(key) else _window._policies.get(key)
	if policy == null: return
	bytes = MessageCodec.decode(bytes, policy.max_message_bytes)
	if bytes.is_empty(): return
	var channel: TransportChannel = _channels.get(key)
	if channel != null: channel.received.emit(peer, bytes)
	if not _retired and not is_queued_for_deletion(): received.emit(peer, key, bytes)

func _dispatch_submitted(peer: int, key: String, batch: int) -> void:
	if _retired or is_queued_for_deletion(): return
	var channel: TransportChannel = _channels.get(key)
	if channel != null: channel.submitted.emit(peer, batch)
	if not _retired and not is_queued_for_deletion(): _submitted.emit(peer, key, batch)

## Override connection defaults before the first delivery capability offer.
## Omit mtu (-1) or compression (empty) to retain the captured project/default value.
## Supports MTU 1200-1400 and default channel compression "none", "fastlz" or "zstd".
## Register channels after configuring this default; existing policies are immutable. Invalid values fail atomically; changed
## values after negotiation starts return ERR_ALREADY_IN_USE. Identical calls are OK.
func configure_transport(mtu: int = -1, compression: String = "") -> Error:
	if _retired: return ERR_UNAVAILABLE
	var resolved_mtu := _mtu if mtu == -1 else mtu
	var resolved_codec := _compression if compression.is_empty() else compression
	if resolved_mtu < 1200 or resolved_mtu > 1400 or resolved_codec not in ["none", "fastlz", "zstd"]: return ERR_INVALID_PARAMETER
	if _transport_frozen and (resolved_mtu != _mtu or resolved_codec != _compression): return ERR_ALREADY_IN_USE
	_mtu = resolved_mtu
	_compression = resolved_codec
	return OK

func _transport_valid() -> bool:
	return _mtu >= 1200 and _mtu <= 1400 and _compression in ["none", "fastlz", "zstd"]

func _compression_mode() -> FileAccess.CompressionMode:
	return FileAccess.COMPRESSION_ZSTD if _compression == "zstd" else FileAccess.COMPRESSION_FASTLZ

## Configure the same stream and mode on both endpoints before sending.
## Configuration is copied. Changing a live stream returns ERR_ALREADY_IN_USE.
## Returns ERR_UNAVAILABLE unless delivery was explicitly enabled before construction.
func configure(stream: String, policy: DeliveryPolicy) -> Error:
	policy = _resolved_policy(policy)
	if _retired or not _opt_in: return ERR_UNAVAILABLE
	if _channels.has(stream): return OK if policy != null and _channels[stream]._policy.equivalent(policy) else ERR_ALREADY_IN_USE
	if not _transport_valid() or policy == null or not policy.is_valid(): return ERR_INVALID_PARAMETER
	if stream.is_empty() or stream.to_utf8_buffer().size() > 48: return ERR_INVALID_PARAMETER
	if _reliable.policies.has(stream) and policy.mode != DeliveryPolicy.Mode.RELIABLE: return ERR_ALREADY_IN_USE
	if _window._policies.has(stream) and policy.mode == DeliveryPolicy.Mode.RELIABLE: return ERR_ALREADY_IN_USE
	if not _window._policies.has(stream) and not _reliable.policies.has(stream) and _window._policies.size()+_reliable.policies.size()>=8: return ERR_OUT_OF_MEMORY
	if policy.mode == DeliveryPolicy.Mode.RELIABLE:
		var framed := policy.copy(); framed._message_framing_bytes = MessageCodec.HEADER
		var result := _reliable.configure(stream, framed)
		if result == OK: _enabled = true
		return result
	if policy.mode == DeliveryPolicy.Mode.WINDOW_ACK:
		for link: Link in _links.values():
			if link.offered_budget > policy.max_inflight_bytes + 70: return ERR_ALREADY_IN_USE
	var framed := policy.copy(); framed._message_framing_bytes = MessageCodec.HEADER
	var status := _window.configure(stream, framed)
	if status == OK: _enabled = true
	return status

## Whether byte delivery was enabled at construction; defaults to true.
## Set gamewave_sdk/delivery/enabled before creating the session; reconnect to change it.
func is_enabled() -> bool:
	return _opt_in

## Whether this connection incarnation completed its delivery handshake.
## Native reliable messages can enqueue before this milestone; submission waits
## for HELLO and the optional repair-capability decision.
func is_ready(peer: int) -> bool:
	return _api != null and _peer != null and _peer == _api.multiplayer_peer \
		and _peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED and peer in _api.get_peers() \
		and _links.has(peer) and _links[peer].confirmed and _links[peer].delivery_failure.is_empty()

# Only a timely echo on the current link counts, even when a late packet
# arrives before the next process turn. Disconnect retires the link.
func _confirmed_before(peer: int, deadline_ms: int) -> bool:
	var link: Link = _links.get(peer)
	return link != null and link.confirmed and link.confirmed_ms < deadline_ms \
		and link.delivery_failure.is_empty() and _api != null and _peer != null and _peer == _api.multiplayer_peer

## Queue an owned payload copy. OK means staged, not delivered or installed.
## Window modes never wait for ACKs and may evict expired/old batches.
## RELIABLE uses bounded unsent staging, returns ERR_BUSY when full, and never evicts
## accepted messages. Native acceptance is not proof of remote application handling.
func send(peer: int, stream: String, bytes: PackedByteArray) -> Error:
	if _departure_frozen: return ERR_UNAVAILABLE
	if _links.has(peer) and not _links[peer].delivery_failure.is_empty(): return ERR_UNAVAILABLE
	if _reliable.policies.has(stream):
		if not _enabled or not _refresh_peer() or peer not in _api.get_peers(): return ERR_UNAVAILABLE
		if not _links.has(peer): _links[peer] = Link.new()
		var encoded := MessageCodec.encode(bytes, _reliable.policies[stream])
		if encoded.is_empty(): return ERR_INVALID_PARAMETER
		return _reliable.send(peer, stream, encoded)
	var batch := _send_batch(peer, stream, bytes)
	return OK if batch >= 0 else -batch as Error

func _send_batch(peer: int, stream: String, bytes: PackedByteArray, replacement_key := PackedByteArray()) -> int:
	if _departure_frozen: return -ERR_UNAVAILABLE
	if not _enabled or not _refresh_peer() or peer not in _api.get_peers(): return -ERR_UNAVAILABLE
	if not is_ready(peer): return -ERR_UNAVAILABLE
	if not _links.has(peer): _links[peer] = Link.new()
	if not _window._policies.has(stream): return -ERR_INVALID_PARAMETER
	var encoded := MessageCodec.encode(bytes, _window._policies[stream])
	if encoded.is_empty(): return -ERR_INVALID_PARAMETER
	var backend: MultiplayerPeer = _peer._delivery_backend(peer) if _peer is MultiTransportPeer else _peer
	if _webrtc_overload_protection and backend is WebRTCMultiplayerPeer: _window.enable_webrtc_flow(peer)
	return _window.send(peer, stream, encoded, Time.get_ticks_msec(), replacement_key, _links[peer].enet)

## Internal, scoped to the current native peer. Never suspend disconnection,
## the handshake, application receipts or the server's inactivity deadline.
func _set_peer_background(peer: int, value: bool) -> void:
	if _retired or _departure_frozen: return
	if value and (not _enabled or not _refresh_peer() or peer not in _api.get_peers()): return
	if value and not _links.has(peer): _links[peer] = Link.new()
	_reliable.set_background(peer, value, Time.get_ticks_msec())

func _publication_paused(peer: int, now: int = Time.get_ticks_msec()) -> bool:
	# Silence can shed server snapshots. Foreground input and recovery requests
	# to the authority must keep working even if unreliable advertisements drop.
	if peer == 1: return _reliable.background(peer)
	return _reliable.publication_paused(peer, now)

## Cancel all cached and partial messages for a disconnected peer incarnation.
func forget(peer: int) -> void:
	_links.erase(peer); _window.forget(peer); _reliable.forget(peer)
	for key: String in _trace_counts.keys():
		if key.begins_with(str(peer) + ":"): _trace_counts.erase(key)

func _reliable_failed(peer: int, stream: String, code: StringName) -> void:
	if _retired or not _links.has(peer) or _reliable.failure(peer) != code: return
	var link := _links[peer]
	link.delivery_failure = code; link.delivery_failure_stream = stream
	_report_delivery_failure(peer, link)

func _report_delivery_failure(peer: int, link: Link) -> void:
	if _retired or _departure_frozen or _links.get(peer) != link or link.delivery_failure_reported: return
	link.delivery_failure_reported = true
	_delivery_failed.emit(peer, link.delivery_failure_stream, link.delivery_failure, link.local_nonce)

func _failure_current(peer: int, scope: String) -> bool:
	var link: Link = _links.get(peer)
	return not _retired and not is_queued_for_deletion() and link != null \
		and (_api == null or _api.multiplayer_peer == _peer) \
		and link.local_nonce == scope and not link.delivery_failure.is_empty()

func _reliable_recovering(peer: int) -> bool:
	return not _retired and _reliable.recovering(peer)

func _process(_delta: float) -> void:
	if _retired or _departure_frozen: return
	if not _enabled and not OS.has_feature("web"): return
	if not _refresh_peer(): return
	if not _enabled: return
	var now := Time.get_ticks_msec()
	var peers := _api.get_peers()
	for id: int in _links.keys():
		if id not in peers: forget(id)
	for id: int in peers:
		if _retired or _departure_frozen: return
		if not _links.has(id): _links[id] = Link.new()
		if _links[id].offered_budget == 0: _links[id].offered_budget = _packet_budget(id)
		var link := _links[id]
		if not link.delivery_failure.is_empty():
			_report_delivery_failure(id, link)
			continue
		link.traffic.sample(now)
		if link.confirmed and now >= link.next_repair_hello:
			link.repair_hello_attempts += 1
			link.next_repair_hello = now + (_reliable.REPAIR_ADVERTISEMENT_MS if link.reliable_repair or link.repair_hello_attempts >= 3 else 100)
			var capability := RELIABLE_REPAIR.to_ascii_buffer()
			capability.append_array(link.local_nonce.to_ascii_buffer()); capability.append_array(link.remote_nonce.to_ascii_buffer())
			_bridge.send(capability, id, MultiplayerPeer.TRANSFER_MODE_UNRELIABLE, 0)
			if _links.get(id) != link or _retired or _departure_frozen or _api.multiplayer_peer != _peer: return
		if now >= link.next_hello:
			link.next_hello = now + (2000 if link.confirmed else 100)
			var hello := HELLO.to_ascii_buffer()
			hello.append_array(link.local_nonce.to_ascii_buffer())
			hello.append_array((link.remote_nonce if not link.remote_nonce.is_empty() else "0".repeat(32)).to_ascii_buffer())
			hello.resize(72)
			hello.encode_u16(70, link.offered_budget)
			var status: Error = _bridge.send(hello, id, MultiplayerPeer.TRANSFER_MODE_UNRELIABLE, 0)
			_trace(id, "send_hello", "", status)
			if _links.get(id) != link or _retired or _departure_frozen or _api.multiplayer_peer != _peer: return
		# Keep originals staged until normal HELLO and a bounded opportunity for
		# optional repair advertisements. Legacy peers retain native-only delivery.
		if link.confirmed and link.reliable_start_after < 0:
			link.reliable_start_after = now + _RELIABLE_GRACE_MS
		if link.confirmed and (link.reliable_repair or now >= link.reliable_start_after):
			_reliable.pump(id, _native_packet_budget(id)-38, _transmit_reliable, now)
		else:
			_reliable.poll(id, now)
		if _retired or _departure_frozen or _links.get(id) != link: return
		if not link.delivery_failure.is_empty(): continue
		if link.confirmed:
			for receipt: Array in _reliable.receipts(id, now):
				var ack := RELIABLE_ACK.to_ascii_buffer()
				ack.append_array(link.local_nonce.to_ascii_buffer()); ack.append_array(link.remote_nonce.to_ascii_buffer())
				ack.append_array(var_to_bytes(receipt))
				if ack.size() <= _native_packet_budget(id):
					_bridge.send(ack, id, MultiplayerPeer.TRANSFER_MODE_UNRELIABLE, 0)
				if _links.get(id) != link or _retired or _departure_frozen or _api.multiplayer_peer != _peer: return
			if _reliable.background(id): continue
			_before_window_pump.emit(id)
			if _retired or _departure_frozen or is_queued_for_deletion() or _links.get(id) != link \
					or _api == null or _api.multiplayer_peer != _peer: return
			if not link.delivery_failure.is_empty() or _reliable.background(id): continue
			var native_priority := not link.enet and _window.short_packet_waiting(id) and _native_queue_selected(id)
			_window.pump(id, Time.get_ticks_msec(), _transmit, native_priority, link.enet)
			if _departure_frozen: return
			if _links.get(id) == link and now >= link.receipts.next_report:
				link.receipts.next_report = now + 1000
				var report := RECEIPTS.to_ascii_buffer()
				report.append_array(link.local_nonce.to_ascii_buffer()); report.append_array(link.remote_nonce.to_ascii_buffer())
				report.append_array(link.receipts.report(now))
				_bridge.send(report, id, MultiplayerPeer.TRANSFER_MODE_UNRELIABLE, 0)

func _transmit_reliable(peer: int, bytes: PackedByteArray) -> Error:
	if _departure_frozen: return ERR_UNAVAILABLE
	if _api == null or _peer != _api.multiplayer_peer or not _links.has(peer) or peer not in _api.get_peers(): return ERR_UNAVAILABLE
	var link := _links[peer]
	var api := _api; var backend := _peer
	var route := backend.call("_delivery_backend", peer) as MultiplayerPeer if backend.has_method("_delivery_backend") else backend
	var available: bool = route == null or not route.has_method("_delivery_can_send") or route.call("_delivery_can_send", peer) == true
	var selected := _native_queue_selected(peer)
	var observed := _buffered_bytes(peer)
	if _retired or _departure_frozen or _links.get(peer) != link or _api != api or _peer != backend: return ERR_UNAVAILABLE
	if api != null and api.multiplayer_peer != backend: return ERR_UNAVAILABLE
	# The Delivery owner retains the original until a route can service it.
	if not available: return ERR_BUSY
	var reserve := selected and _window.short_packet_waiting(peer)
	var buffered := link.pending_for_submit(observed, Engine.get_process_frames(), reserve)
	if buffered == -2: return ERR_UNAVAILABLE
	# Bound native staging when its backlog is observable; ENet does not expose it.
	var limit := 262144
	for policy: DeliveryPolicy in _reliable.policies.values(): limit = mini(limit, policy.native_buffer_bytes)
	if buffered >= limit: return ERR_BUSY
	var packet := RELIABLE.to_ascii_buffer()
	packet.append_array(_links[peer].local_nonce.to_ascii_buffer()); packet.append_array(bytes)
	if packet.size() > _native_packet_budget(peer): return ERR_INVALID_DATA
	var reservation := link.reserve_submit(packet.size()) if reserve and buffered >= 0 else -1
	var status: Error = _bridge.send(packet, peer, MultiplayerPeer.TRANSFER_MODE_RELIABLE, 0)
	if reservation >= 0 and status != OK: link.refund_submit(reservation, packet.size())
	if status == OK: link.traffic.record(true, false, packet.size())
	return status

func _transmit(peer: int, bytes: PackedByteArray) -> Error:
	if _departure_frozen: return ERR_UNAVAILABLE
	if not is_ready(peer): return ERR_UNAVAILABLE
	var limit := 262144
	for policy: DeliveryPolicy in _window._policies.values(): limit = mini(limit, policy.native_buffer_bytes)
	var link := _links[peer]
	var api := _api; var backend := _peer
	var selected := _native_queue_selected(peer)
	var observed := _buffered_bytes(peer)
	if _retired or _departure_frozen or _links.get(peer) != link or _api != api or _peer != backend: return ERR_UNAVAILABLE
	if api != null and api.multiplayer_peer != backend: return ERR_UNAVAILABLE
	var reserve := selected and _window.short_packet_waiting(peer)
	var buffered := link.pending_for_submit(observed, Engine.get_process_frames(), reserve)
	if buffered == -2: return ERR_UNAVAILABLE
	if buffered >= limit:
		_blocked_submissions += 1
		return ERR_BUSY
	var tracked := link.receipts.supported
	if link.receipts.sending: return ERR_BUSY
	# Fixed Variant Array header followed by the first small integer (data=0, ACK=1).
	if bytes.size() < 16 or bytes.decode_u32(8) != TYPE_INT: return ERR_INVALID_DATA
	var kind := int(bytes.decode_u32(12))
	if kind not in [0, 1]: return ERR_INVALID_DATA
	# Preserve native headroom for short responses and feedback. Pending excludes
	# current flight; the empty-queue exception preserves one full packet even
	# when the configured threshold is smaller than that packet's wire cost.
	var cost := bytes.size() + 70 + (NUMBER_HEADER if tracked else 0)
	var short_bytes := _window.short_packet_bytes(peer)
	if short_bytes > 0 and not tracked: short_bytes -= NUMBER_HEADER
	if kind == 0 and buffered > 0 and cost > DeliveryWindow.SHORT_FRAME_BYTES \
			and short_bytes > 0 \
			and buffered + cost > maxi(cost, limit - short_bytes):
		_blocked_submissions += 1
		return ERR_BUSY
	var sequence: int = link.receipts.next_sequence(kind) if tracked else 0
	if tracked and sequence == 0: return ERR_OUT_OF_MEMORY
	var packet := (NUMBERED if tracked else MAGIC).to_ascii_buffer()
	packet.append_array(link.local_nonce.to_ascii_buffer())
	packet.append_array(link.remote_nonce.to_ascii_buffer())
	if tracked:
		packet.resize(70 + NUMBER_HEADER); packet[70] = kind; packet.encode_u64(71, sequence)
	packet.append_array(bytes)
	if packet.size() > link.packet_budget + (NUMBER_HEADER if tracked else 0): return ERR_INVALID_DATA
	link.receipts.sending = true
	var reservation := link.reserve_submit(packet.size()) if reserve and buffered >= 0 else -1
	var status: Error = _bridge.send(packet, peer, MultiplayerPeer.TRANSFER_MODE_UNRELIABLE, 0)
	if reservation >= 0 and status != OK: link.refund_submit(reservation, packet.size())
	link.receipts.sending = false
	if status == OK:
		link.traffic.record(true, kind == 1, packet.size())
		if tracked: link.receipts.commit(kind, sequence)
	return status

func _receive(peer: int, bytes: PackedByteArray) -> void:
	if _retired or not _opt_in: return
	if _links.has(peer) and not _links[peer].delivery_failure.is_empty(): return
	if _api == null or _api.multiplayer_peer != _peer or peer not in _api.get_peers() or bytes.size() < 38 or bytes.size() > 1400: return
	if not _check_receive_integrity(): return
	if bytes.slice(0,6).get_string_from_ascii() == RELIABLE:
		var source := bytes.slice(6,38).get_string_from_ascii()
		if source.length()!=32 or not source.is_valid_hex_number(false) or source=="0".repeat(32): return
		if not _links.has(peer): _links[peer] = Link.new()
		var link := _links[peer]
		if not link.remote_nonce.is_empty() and link.remote_nonce != source: return
		link.remote_nonce = source
		link.traffic.record(false, false, bytes.size())
		_reliable.accept(peer, bytes.slice(38), Time.get_ticks_msec())
		return
	if bytes.size() < 70: return
	var prefix := bytes.slice(0, 6).get_string_from_ascii()
	if prefix not in [MAGIC, HELLO, NUMBERED, RECEIPTS, RELIABLE_REPAIR, RELIABLE_ACK]: return
	if not _links.has(peer): _links[peer] = Link.new()
	var link := _links[peer]
	var source := bytes.slice(6, 38).get_string_from_ascii()
	var target := bytes.slice(38, 70).get_string_from_ascii()
	if source.length() != 32 or not source.is_valid_hex_number(false) or source == "0".repeat(32): return
	if prefix == HELLO:
		_trace(peer, "receive_hello")
		if bytes.size() != 72 or (not link.remote_nonce.is_empty() and source != link.remote_nonce):
			_trace(peer, "reject_hello", "length_or_remote_scope")
			return
		var budget := int(bytes.decode_u16(70))
		if budget < DeliveryWindow.MIN_WIRE + 70 or budget > 1400:
			_trace(peer, "reject_hello", "invalid_budget")
			return
		if link.remote_budget != 0 and budget != link.remote_budget:
			_trace(peer, "reject_hello", "changed_budget")
			return
		if link.offered_budget == 0: link.offered_budget = _packet_budget(peer)
		link.remote_nonce = source
		link.remote_budget = budget
		if target == link.local_nonce and not link.confirmed:
			link.packet_budget = mini(link.offered_budget, budget)
			if _window.set_wire_limit(peer, link.packet_budget - 70) != OK: return
			var backend: MultiplayerPeer = _peer._delivery_backend(peer) if _peer is MultiTransportPeer else _peer
			link.enet = preload("enet_backend.gd").is_enet(backend)
			link.confirmed_ms = Time.get_ticks_msec()
			_trace(peer, "confirmed")
		elif not link.confirmed:
			_trace(peer, "wait_echo", "target_not_local_scope")
		return
	if not link.confirmed or source != link.remote_nonce or target != link.local_nonce: return
	if prefix == RELIABLE_REPAIR:
		if bytes.size() != 70: return
		link.reliable_repair = true
		_reliable.enable_repair(peer)
		return
	if prefix == RELIABLE_ACK:
		if not link.reliable_repair: return
		var receipt: Variant = bytes_to_var(bytes.slice(70))
		if receipt is Array and receipt.size() == 2 and receipt[0] is String and receipt[1] is int:
			_reliable.confirm(peer, receipt[0], receipt[1], Time.get_ticks_msec())
		return
	var now := Time.get_ticks_msec()
	if prefix == RECEIPTS:
		link.receipts.accept_report(bytes.slice(70), now)
		return
	var offset := 70
	if prefix == NUMBERED:
		if bytes.size() < 70 + NUMBER_HEADER + 16 or bytes.size() > link.packet_budget + NUMBER_HEADER: return
		var kind := int(bytes[70])
		if bytes.decode_u32(70 + NUMBER_HEADER + 8) != TYPE_INT or bytes.decode_u32(70 + NUMBER_HEADER + 12) != kind: return
		if not link.receipts.receive(kind, bytes.decode_u64(71), now): return
		offset += NUMBER_HEADER
	elif bytes.size() > link.packet_budget: return
	if bytes.size() >= offset + 16 and bytes.decode_u32(offset + 8) == TYPE_INT:
		var traffic_kind := int(bytes.decode_u32(offset + 12))
		if traffic_kind in [0, 1]: link.traffic.record(false, traffic_kind == 1, bytes.size())
	_window.accept(peer, bytes.slice(offset), now)

func _unroute() -> void:
	if _bridge != null:
		for prefix: String in [MAGIC, HELLO, RELIABLE, NUMBERED, RECEIPTS, RELIABLE_REPAIR, RELIABLE_ACK]: _bridge.unroute(prefix, _receive)
	_bridge = null
	if _api != null and _api.peer_disconnected.is_connected(forget): _api.peer_disconnected.disconnect(forget)

func _detach() -> void:
	if _receive_guard != null:
		_receive_guard.stop()
		_receive_guard = null
	_unroute()
	_links.clear(); _window.clear(); _reliable.clear(); _api = null; _peer = null

func _exit_tree() -> void:
	_retire()

# Safe IP packet budget, not a claim of measured path MTU. Native PMTU is not
# exposed to scripts. Reserve IPv6+UDP (48), transport, and SceneMultiplayer (1).
func _native_packet_budget(peer: int) -> int:
	_transport_frozen = true
	var backend: MultiplayerPeer = _peer._delivery_backend(peer) if _peer is MultiTransportPeer else _peer
	var transport_header := 32 if preload("enet_backend.gd").is_enet(backend) else 128
	return _mtu - 48 - transport_header - 1

func _packet_budget(peer: int) -> int:
	var budget := _native_packet_budget(peer) - NUMBER_HEADER
	for policy: DeliveryPolicy in _window._policies.values():
		if policy.mode == DeliveryPolicy.Mode.WINDOW_ACK: budget = mini(budget, policy.max_inflight_bytes + 70)
	return budget

func _native_queue_selected(peer: int) -> bool:
	var backend: MultiplayerPeer = _peer._delivery_backend(peer) if _peer is MultiTransportPeer else _peer
	var rtc := backend as WebRTCMultiplayerPeer
	if rtc == null or not rtc.has_peer(peer): return false
	return preload("./webrtc_channel_peer.gd")._connection_uses_native_queue(rtc.get_peer(peer).connection, rtc.get_unique_id() == 1)

func _buffered_bytes(peer: int) -> int:
	if _peer is MultiTransportPeer: return _peer._send_buffered_bytes(peer)
	var rtc := _peer as WebRTCMultiplayerPeer
	if rtc == null: return -1
	return preload("./webrtc_channel_peer.gd")._send_buffered_bytes(rtc, peer)

func _refresh_peer() -> bool:
	if _retired or not is_inside_tree(): return false
	var api: SceneMultiplayer = _scope.get_ref() if _scope != null else null
	var peer := api.multiplayer_peer if api != null else null
	if api != _api or peer != _peer:
		_detach()
		_api = api; _peer = peer
		if _api != null: _api.peer_disconnected.connect(forget)
	# A Web session may need the observer before its first byte channel.
	# Install routes only on demand, including registration on an existing peer.
	if _enabled and _api != null and _bridge == null:
		_bridge = PacketBridge.ensure(_api)
		for prefix: String in [MAGIC, HELLO, RELIABLE, NUMBERED, RECEIPTS, RELIABLE_REPAIR, RELIABLE_ACK]:
			if _bridge.route(prefix, _receive) != OK:
				_detach()
				return false
	if _api == null or _peer == null: return false
	var status := _peer.get_connection_status()
	if status == MultiplayerPeer.CONNECTION_DISCONNECTED:
		if _receive_guard != null:
			_receive_guard.stop()
			_receive_guard = null
		_links.clear(); _window.clear(); _reliable.clear(); return false
	if _receive_guard == null and OS.has_feature("web") and _peer is WebRTCMultiplayerPeer and not _api.is_server():
		_receive_guard = ReceiveGuard.new()
		_receive_guard.start()
	if status != MultiplayerPeer.CONNECTION_CONNECTED: return false
	return _check_receive_integrity()

## A failure callback can forget or replace the link synchronously. Abort the
## triggering operation even if the callback has already cleared its failure.
func _check_receive_integrity() -> bool:
	if _retired or _api == null or _api.multiplayer_peer != _peer: return false
	if _receive_guard == null or not _receive_guard.pending(): return true
	# A pending departure owns its result. Defer the failure notification,
	# but never dispatch more gameplay from a known damaged connection.
	if _departure_frozen: return false
	var peers := _api.get_peers()
	# A native channel can report loss before SceneMultiplayer publishes its
	# peer-connected event. Keep the latch until a current link can own failure.
	if peers.is_empty() or not _receive_guard.take(): return false
	var api := _api
	var native := _peer
	# The engine log has no stream identifier. Retire each current client link;
	# ordered SDK repair cannot certify native RPCs sharing the same ring.
	for peer: int in peers:
		if not _links.has(peer): _links[peer] = Link.new()
		var link := _links[peer]
		if not link.delivery_failure.is_empty(): continue
		link.delivery_failure = &"WEBRTC_RECEIVE_OVERFLOW"
		_report_delivery_failure(peer, link)
		if _retired or _api != api or _peer != native or api.multiplayer_peer != native: break
	return false

# Current negotiated connection state; no nonce or payload leaves the owner.
func _observation(include_details := true) -> Dictionary:
	var result := {"enabled": _opt_in, "peers": {}, "omitted_peers": 0}
	if _api == null: return result
	var ids := _api.get_peers()
	result.omitted_peers = maxi(0, ids.size() - 64)
	for peer: int in ids.slice(0, 64):
		if not include_details:
			result.peers[str(peer)] = {"feedback": _window.feedback_observation(peer)}
			continue
		var ready := is_ready(peer)
		var streams := _window.observation(peer, Time.get_ticks_msec()) if ready else {}
		streams.merge(_reliable.observation(peer, Time.get_ticks_msec()))
		result.peers[str(peer)] = {"ready": ready, "mtu": _mtu,
			"wire_budget": _links[peer].packet_budget if ready else null,
			"omitted_streams": maxi(0, _window._peers[peer].streams.size() - 8) if _window._peers.has(peer) else 0,
			"webrtc_flow": _window._flows[peer].snapshot() if _window._flows.has(peer) else {},
			"traffic": _links[peer].traffic.snapshot() if _links.has(peer) else {"available": false},
			"feedback": _window.feedback_observation(peer), "streams": streams,
			"packet_receipts": _links[peer].receipts.snapshot(Time.get_ticks_msec()) if ready else {"available": false}}
	return result


func _trace(peer: int, stage: String, reason: String = "", status: int = OK) -> void:
	if not GameWaveLog.is_enabled(GameWaveLog.Level.DEBUG, "delivery_handshake"): return
	var key := "%d:%s:%s" % [peer, stage, reason]
	if _trace_counts.size() >= 256 and not _trace_counts.has(key): return
	var count: int = _trace_counts.get(key, 0) + 1
	_trace_counts[key] = count
	if count > 3: return
	var link: Link = _links.get(peer)
	GameWaveLog.event(GameWaveLog.Level.DEBUG, "delivery_handshake", {
		"event": "delivery_handshake", "stage": stage, "reason": reason, "peer": peer,
		"side": "server" if _api.is_server() else "client", "monotonic_ms": Time.get_ticks_msec(),
		"connection_id": link.local_nonce.sha256_text() if link != null else "",
		"remote_connection_id": link.remote_nonce.sha256_text() if link != null and not link.remote_nonce.is_empty() else "",
		"occurrence": count, "send_result": status, "ready": is_ready(peer),
		"packet_budget": link.packet_budget if link != null else 0})

# Resolve once, without changing caller-owned policy or an existing registered channel.
func _resolved_policy(policy: DeliveryPolicy) -> DeliveryPolicy:
	if policy == null: return null
	var result := policy.copy()
	if result.compression == DeliveryPolicy.Compression.INHERIT:
		result.compression = {"none": DeliveryPolicy.Compression.NONE, "fastlz": DeliveryPolicy.Compression.FASTLZ, "zstd": DeliveryPolicy.Compression.ZSTD}.get(_compression, -2)
	return result

## Override the project's WebRTC-only overload switch before transport setup.
## Same-value calls are idempotent; a live transport rejects changes.
func configure_webrtc_overload_protection(enabled: bool) -> Error:
	if enabled == _webrtc_overload_protection: return OK
	if _transport_frozen: return ERR_ALREADY_IN_USE
	_webrtc_overload_protection = enabled
	return OK
