## Server-only composition of the native server [MultiplayerPeer]s of several transports (ENet, WebRTC) into one peer for [SceneMultiplayer]. Used by [MultiTransportServer].
## Packets are passed through byte-transparently and native peer ids are kept end to end:
## a collision rejects the new connection, because rewriting only the server id would break client authority and RPC identity.
class_name MultiTransportPeer
extends MultiplayerPeerExtension

## Emitted when a connecting remote peer is refused and disconnected. [param code] is `PEER_ID_COLLISION` (the id is already routed) or `INVALID_PEER_ID` (id not above 1 or above the maximum).
signal peer_rejected(transport_kind: String, peer_id: int, code: StringName)

const MAX_PEER_ID := 2147483647
const ServerPerf := preload("res://addons/gamewave_sdk/monitoring/server_performance.gd")
var _perf_last_poll_us := 0
const Traffic := preload("res://addons/gamewave_sdk/monitoring/enet_traffic.gd")
var _traffic: Dictionary[String, RefCounted] = {}

const MAX_PACKETS_PER_TRANSPORT := 256
const MAX_QUEUED_PACKETS := 4096
const MAX_QUEUED_BYTES := 8 * 1024 * 1024

class BackendBinding extends RefCounted:
	var connected: Callable
	var disconnected: Callable
	var setup_revision := 0
	var setup_depth := 0

var _transports: Dictionary = {}
var _bindings: Dictionary[String, BackendBinding] = {}
var _routes: Dictionary = {}
var _epochs: Dictionary = {}
var _next_epoch := 0
var _announced: Dictionary = {}
var _membership: Array[Dictionary] = []
var _event_hold := 0
var _dispatching := false

class QueuedPacket extends RefCounted:
	var peer: int
	var channel: int
	var mode: MultiplayerPeer.TransferMode
	var enet_fragment: bool
	var enqueued_us: int
	var data: PackedByteArray

# Ring capacity follows peak occupancy, not cumulative traffic.
var _packets: Array[QueuedPacket] = []
var _packet_head := 0
var _packet_count := 0
var _queued_bytes := 0
var _target := 0
var _channel := 0
var _mode := MultiplayerPeer.TRANSFER_MODE_RELIABLE
var _closed := false
var _refuse := false

## Adds the native server peer [param peer] under [param kind]. Returns [constant ERR_INVALID_PARAMETER] if closed, [param kind] empty or taken, [param peer] null, or its unique id is not 1.
func add_transport(kind: String, peer: MultiplayerPeer) -> Error:
	if _closed or kind.is_empty() or peer == null or _transports.has(kind):
		return ERR_INVALID_PARAMETER
	if peer.get_unique_id() != 1:
		return ERR_INVALID_PARAMETER
	_transports[kind] = peer
	if (peer is ENetMultiplayerPeer or peer.has_method("_enet_pop_counters")) and peer.is_server_relay_supported(): _traffic[kind] = Traffic.new()
	var binding := BackendBinding.new()
	binding.connected = _on_connected.bind(kind, peer)
	binding.disconnected = _on_disconnected.bind(kind, peer)
	_bindings[kind] = binding
	peer.peer_connected.connect(binding.connected)
	peer.peer_disconnected.connect(binding.disconnected)
	peer.refuse_new_connections = _refuse
	return OK

## Detaches the peer registered under [param kind] and retires every remote peer routed through it.
func remove_transport(kind: String) -> void:
	var peer: MultiplayerPeer = _transports.get(kind)
	if peer == null:
		return
	var binding := _bindings[kind]
	peer.peer_connected.disconnect(binding.connected)
	peer.peer_disconnected.disconnect(binding.disconnected)
	_transports.erase(kind)
	_traffic.erase(kind)
	_bindings.erase(kind)
	# Remove ownership before emitting: callbacks may immediately reconnect.
	_event_hold += 1
	for id: int in _routes.keys():
		if _routes[id] == kind:
			_retire_route(id)
	_event_hold -= 1
	_dispatch_membership()

## Returns the kind that carries [param id], or an empty string if the peer is unknown.
func transport_for_peer(id: int) -> String:
	return str(_routes.get(id, ""))

func _delivery_backend(id: int) -> MultiplayerPeer:
	return _transports.get(transport_for_peer(id)) if not _closed else null


func _send_buffered_bytes(id: int) -> int:
	var epoch: int = _epochs.get(id, 0)
	var backend := _delivery_backend(id)
	if backend == null or backend.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED: return -2
	var rtc := backend as WebRTCMultiplayerPeer
	var amount := -1 if rtc == null else preload("./webrtc_channel_peer.gd")._send_buffered_bytes(rtc, id)
	# A provider callback can retire or replace this connection during sampling.
	return amount if _epochs.get(id, 0) == epoch else -2


## Returns the sorted ids of connected remote peers, optionally only those of [param kind].
func connected_peer_ids(kind: String = "") -> Array[int]:
	var ids: Array[int] = []
	for id: int in _routes:
		if kind.is_empty() or _routes[id] == kind:
			ids.append(id)
	ids.sort()
	return ids

func _on_connected(id: int, kind: String, peer: MultiplayerPeer) -> void:
	if _closed or _transports.get(kind) != peer:
		return
	if _routes.get(id, "") == kind:
		return
	if id <= 1 or id > MAX_PEER_ID or _routes.has(id):
		peer.disconnect_peer(id, true)
		peer_rejected.emit(kind, id, &"PEER_ID_COLLISION" if _routes.has(id) else &"INVALID_PEER_ID")
		return
	_routes[id] = kind
	_next_epoch += 1
	_epochs[id] = _next_epoch
	_membership.append({"id": id, "epoch": _next_epoch, "connected": true})
	_dispatch_membership()

func _on_disconnected(id: int, kind: String, peer: MultiplayerPeer) -> void:
	if _closed or _transports.get(kind) != peer or _routes.get(id, "") != kind:
		return
	_retire_route(id)
	_dispatch_membership()

func _retire_route(id: int) -> void:
	_membership.append({"id": id, "epoch": _epochs[id], "connected": false})
	_routes.erase(id)
	_epochs.erase(id)
	_discard_packets(id)

func _dispatch_membership() -> void:
	if _event_hold > 0 or _dispatching:
		return
	_dispatching = true
	while not _closed and not _membership.is_empty():
		var event: Dictionary = _membership.pop_front()
		var id: int = event["id"]
		var epoch: int = event["epoch"]
		if event["connected"]:
			# A connection that disappeared before publication never enters the
			# engine roster. An id reused during callbacks is a new incarnation.
			if _epochs.get(id, 0) != epoch or _announced.has(id):
				continue
			_announced[id] = epoch
			peer_connected.emit(id)
		elif _announced.get(id, 0) == epoch:
			_announced.erase(id)
			peer_disconnected.emit(id)
	_dispatching = false

func _grow_packet_ring() -> void:
	# The ring is full. Linearize a wrapped FIFO before changing its modulus.
	if _packet_head != 0:
		var ordered := _packets.slice(_packet_head)
		ordered.append_array(_packets.slice(0, _packet_head))
		_packets = ordered
		_packet_head = 0
	_packets.resize(clampi(_packet_count * 2, 1, MAX_QUEUED_PACKETS))

func _discard_packets(id: int) -> void:
	# Compact in FIFO order, including across wrap. Swap into earlier holes
	# to keep each reusable slot unique and release only the departing peer.
	var kept := 0
	for offset in _packet_count:
		var index := (_packet_head + offset) % _packets.size()
		var packet := _packets[index]
		if packet.peer == id:
			_queued_bytes -= packet.data.size()
			packet.data = PackedByteArray()
			continue
		if kept != offset:
			var target := (_packet_head + kept) % _packets.size()
			_packets[index] = _packets[target]
			_packets[target] = packet
		kept += 1
	_packet_count = kept
	if kept == 0: _packet_head = 0

func _is_server() -> bool:
	return true

func _is_server_relay_supported() -> bool:
	return true

func _get_unique_id() -> int:
	return 1

func _get_connection_status() -> MultiplayerPeer.ConnectionStatus:
	# This is engine-host ownership, not listener readiness. Installing before
	# listener startup is required by SceneMultiplayer; use listener_status().
	return MultiplayerPeer.CONNECTION_DISCONNECTED if _closed else MultiplayerPeer.CONNECTION_CONNECTED

func _get_max_packet_size() -> int:
	return 65535

func _get_available_packet_count() -> int:
	return _packet_count

func _get_packet_peer() -> int:
	return _packets[_packet_head].peer if _packet_count else 0

func _get_packet_channel() -> int:
	return _packets[_packet_head].channel if _packet_count else 0

func _get_packet_mode() -> MultiplayerPeer.TransferMode:
	return _packets[_packet_head].mode if _packet_count else MultiplayerPeer.TRANSFER_MODE_RELIABLE

func _enet_is_unreliable_fragment() -> bool:
	return _packet_count > 0 and _packets[_packet_head].enet_fragment

func _get_packet_script() -> PackedByteArray:
	if _packet_count == 0:
		return PackedByteArray()
	var packet := _packets[_packet_head]
	var data := packet.data
	packet.data = PackedByteArray()
	_packet_count -= 1
	_packet_head = (_packet_head + 1) % _packets.size() if _packet_count else 0
	_queued_bytes -= data.size()
	ServerPerf.elapsed(&"composite_queue_wait_ms", packet.enqueued_us)
	return data

func _set_target_peer(id: int) -> void:
	_target = id

func _set_transfer_channel(channel: int) -> void:
	_channel = channel

func _get_transfer_channel() -> int:
	return _channel

func _set_transfer_mode(mode: MultiplayerPeer.TransferMode) -> void:
	_mode = mode

func _get_transfer_mode() -> MultiplayerPeer.TransferMode:
	return _mode

func _put_packet_script(data: PackedByteArray) -> Error:
	if _closed:
		return ERR_UNCONFIGURED
	if data.is_empty() or data.size() > _get_max_packet_size() or _channel < 0:
		return ERR_INVALID_PARAMETER
	# Earlier recipients can trigger a nested send or a same-id reconnect.
	# A route created after this point cannot be an original recipient.
	var target := _target
	var channel := _channel
	var mode := _mode
	var last_epoch := _next_epoch
	if target > 0 and not _routes.has(target):
		return ERR_INVALID_PARAMETER
	var result := OK
	# A positive target already passed route validation. Broadcast and exclusion
	# preserve the complete ordered roster; directed sends need only one route.
	var recipients: Array[int] = []
	if target > 0: recipients.append(target)
	else: recipients = connected_peer_ids()
	for id: int in recipients:
		if target < 0 and id == -target:
			continue
		var epoch: int = _epochs.get(id, 0)
		if epoch == 0 or epoch > last_epoch:
			result = ERR_CONNECTION_ERROR
			continue
		var error := _send_to(id, epoch, data, channel, mode)
		if error != OK:
			result = error
	return result

func _send_to(id: int, epoch: int, data: PackedByteArray, channel: int, mode: MultiplayerPeer.TransferMode) -> Error:
	var kind: String = _routes[id]
	var peer: MultiplayerPeer = _transports[kind]
	var binding := _bindings[kind]
	# The backend shares its target, channel and mode across all recipients.
	# Allow one nested setup. If it overwrites these fields, prepare again
	# once before handing off any bytes. Never retry put_packet itself.
	if binding.setup_depth >= 2: return ERR_BUSY
	for _attempt in 2:
		binding.setup_depth += 1
		if _closed or not _can_send(peer, id) or _epochs.get(id, 0) != epoch:
			binding.setup_depth -= 1
			return ERR_CONNECTION_ERROR
		binding.setup_revision += 1
		var revision := binding.setup_revision
		peer.set_target_peer(id)
		peer.transfer_channel = channel
		peer.transfer_mode = mode
		binding.setup_depth -= 1
		if _epochs.get(id, 0) != epoch:
			return ERR_CONNECTION_ERROR
		if revision == binding.setup_revision:
			return peer.put_packet(data)
	return ERR_BUSY

func _can_send(peer: MultiplayerPeer, id: int) -> bool:
	if peer.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED: return false
	var rtc := peer as WebRTCMultiplayerPeer
	if rtc == null: return true
	if not rtc.has_peer(id): return false
	var view: Dictionary = rtc.get_peer(id)
	if not view.connected: return false
	# Native SCTP/channel closure can precede its next peer-disconnected poll.
	for channel: WebRTCDataChannel in view.channels:
		if channel.get_ready_state() != WebRTCDataChannel.STATE_OPEN: return false
	return true

## Internal native service at a completed simulation boundary. Application data
## stays in each backend until the engine's normal composite poll drains it.
func _service_native_transports() -> void:
	if _closed: return
	_event_hold += 1
	for kind: String in _transports.keys():
		var peer: MultiplayerPeer = _transports.get(kind)
		if _closed or peer == null: continue
		peer.poll()
	_event_hold -= 1
	_dispatch_membership()


func _poll() -> void:
	if _closed:
		return
	var perf_poll := ServerPerf.begin()
	if perf_poll > 0:
		ServerPerf.elapsed(&"poll_interval_ms", _perf_last_poll_us)
		_perf_last_poll_us = perf_poll
	var drained := 0
	var pending := 0
	var cap_hits := 0
	_event_hold += 1
	# Update every native route before SceneMultiplayer can broadcast membership
	# changes. Otherwise simultaneous departures can send to a closed backend.
	_service_native_transports()
	for kind: String in _transports.keys():
		var peer: MultiplayerPeer = _transports.get(kind)
		if _closed or peer == null:
			continue
		if _traffic.has(kind): _traffic[kind].sample(peer.host if peer is ENetMultiplayerPeer else peer, Time.get_ticks_usec())
		var count := 0
		while not _closed and _transports.get(kind) == peer \
				and peer.get_available_packet_count() > 0 and count < MAX_PACKETS_PER_TRANSPORT \
				and _packet_count < MAX_QUEUED_PACKETS \
				and _queued_bytes <= MAX_QUEUED_BYTES - _get_max_packet_size():
			var id := peer.get_packet_peer()
			var channel := peer.get_packet_channel()
			var mode := peer.get_packet_mode()
			var enet_fragment := mode == MultiplayerPeer.TRANSFER_MODE_UNRELIABLE_ORDERED and preload("enet_backend.gd").is_unreliable_fragment(peer)
			var data := peer.get_packet()
			count += 1; drained += 1
			if _routes.get(id, "") != kind or data.is_empty() or data.size() > _get_max_packet_size():
				continue
			# No raw-protocol validation here: channel 0 and all RPC modes are valid.
			if _packet_count == _packets.size(): _grow_packet_ring()
			var tail := (_packet_head + _packet_count) % _packets.size()
			var packet := _packets[tail]
			if packet == null:
				packet = QueuedPacket.new()
				_packets[tail] = packet
			packet.peer = id
			packet.channel = channel
			packet.mode = mode
			packet.enet_fragment = enet_fragment
			packet.data = data
			packet.enqueued_us = ServerPerf.begin()
			_packet_count += 1
			_queued_bytes += data.size()
		if perf_poll > 0 and not _closed and _transports.get(kind) == peer:
			pending += peer.get_available_packet_count()
		if count >= MAX_PACKETS_PER_TRANSPORT: cap_hits += 1
	_event_hold -= 1
	_dispatch_membership()
	ServerPerf.elapsed(&"transport_poll_ms", perf_poll)
	ServerPerf.sample(&"packets_drained", drained)
	ServerPerf.sample(&"native_pending_packets", pending)
	ServerPerf.sample(&"composite_queued_packets", _packet_count)
	ServerPerf.sample(&"transport_cap_hits", cap_hits)

func _disconnect_peer(id: int, force: bool) -> void:
	var kind := transport_for_peer(id)
	var peer: MultiplayerPeer = _transports.get(kind)
	if peer == null:
		return
	_event_hold += 1
	# SceneMultiplayer removes its engine roster before requesting force=false.
	# Retire application ownership and buffered packets now, even while native
	# graceful shutdown waits for a later callback. The force flag still selects
	# the backend's shutdown policy; duplicate callbacks cannot retire it twice.
	_retire_route(id)
	peer.disconnect_peer(id, force)
	_event_hold -= 1
	_dispatch_membership()

func _set_refuse_new_connections(value: bool) -> void:
	_refuse = value
	for peer: MultiplayerPeer in _transports.values():
		peer.refuse_new_connections = value

func _is_refusing_new_connections() -> bool:
	return _refuse

func _close() -> void:
	if _closed:
		return
	_closed = true
	for kind: String in _transports.keys():
		var peer: MultiplayerPeer = _transports[kind]
		var binding := _bindings[kind]
		peer.peer_connected.disconnect(binding.connected)
		peer.peer_disconnected.disconnect(binding.disconnected)
		peer.close()
	_transports.clear()
	_traffic.clear()
	_bindings.clear()
	_routes.clear()
	_epochs.clear()
	_announced.clear()
	_membership.clear()
	_packets.clear()
	_packet_head = 0
	_packet_count = 0
	_queued_bytes = 0


# Internal read-only diagnostics; route epochs prevent treating reused peer IDs
# as one connection. Non-ENet links keep explicit unavailable native counters.
func _lag_transport_summary(limit := 4) -> Dictionary:
	var traffic := {}
	var visited := 0
	for kind: String in _traffic:
		if visited >= limit: break
		visited += 1
		var source := _transports.get(kind) as MultiplayerPeer
		if source != null: traffic[kind + "_udp"] = _traffic[kind].snapshot(source.host if source is ENetMultiplayerPeer else source)
	return {"coverage": "aggregate_only", "transport": "mixed", "traffic": traffic,
		"peer_details_omitted": true, "omitted_transports": maxi(0, _traffic.size() - traffic.size()),
		"queued_packets": _packet_count, "queued_bytes": _queued_bytes}


func _lag_transport_snapshot() -> Dictionary:
	var peers := {}
	var native_views := {}
	for kind: String in _transports:
		var source: MultiplayerPeer = _transports[kind]
		if source.has_method("_lag_transport_snapshot"): native_views[kind] = source.call("_lag_transport_snapshot")
	for id: int in _routes:
		var kind: String = _routes[id]
		var source: MultiplayerPeer = _transports.get(kind)
		var value := {"transport": kind, "route_epoch": _epochs.get(id, -1), "coverage": "native_counters_unavailable"}
		if source is ENetMultiplayerPeer:
			value.merge(SessionMetrics._enet_snapshot(source.get_peer(id)))
			value["coverage"] = "enet"
		elif native_views.has(kind):
			var view: Dictionary = native_views[kind]
			var link: Dictionary = view.get("peers", {}).get(str(id), {})
			# The composite owns the transport and epoch. The backend owns coverage.
			value["coverage"] = link.get("coverage", value.coverage)
			value.merge(link)
		elif source is WebRTCMultiplayerPeer and source.has_peer(id):
			value.merge(SessionMetrics._webrtc_link_snapshot(source.get_peer(id).get("connection"), source.get_unique_id() == 1))
		peers[str(id)] = value
	var result := _lag_transport_summary(_traffic.size())
	result["coverage"] = "per_peer"
	result["peers"] = peers
	result.erase("peer_details_omitted")
	result.erase("omitted_transports")
	return result
