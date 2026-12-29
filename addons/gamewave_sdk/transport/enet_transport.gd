## Native ENet (UDP) implementation of [PlatformTransport] for desktop/mobile clients and dedicated servers; not available on web exports.
## Connect options: `role` (`client`/`server`, default `client`), `port` (1-65535, default 9000), `in_bandwidth`, `out_bandwidth`, `connect_timeout` (seconds, clamped to 1-60, default 10); client: `address` (default `127.0.0.1`), `local_port`; server: `bind_ip` (default `*`), `max_clients` (1-4095, default 32). Failures use codes such as `ENET_UNAVAILABLE_ON_WEB`, `INVALID_ROLE`, `INVALID_PORT`, `ENET_CREATE_FAILED` and `ENET_CONNECT_TIMEOUT`. Each connected remote peer (all of them on a server, the server peer on a client) gets ENet throttle settings configured (interval 500 ms, acceleration 8, deceleration 2).
class_name ENetTransport
extends "./platform_transport.gd"

const DEFAULT_PORT := 9000
const DEFAULT_MAX_CLIENTS := 32
const THROTTLE_INTERVAL_MSEC := 500
const THROTTLE_ACCELERATION := 8
const THROTTLE_DECELERATION := 2
const _RECOVERY_GAP_MSEC := 1000
const Launch := preload("res://addons/gamewave_sdk/platform/contracts/common/capability_launch.gd")
const Backend := preload("enet_backend.gd")
const ResumePeer := preload("enet_resume_peer.gd")
var _resume_host: Object
var _resume_generation: Variant

## Server address a client connects to; set from the `address` option.
var address := "127.0.0.1"
## UDP port the server listens on or the client connects to; set from the `port` option.
var port := DEFAULT_PORT
## Interface address a server binds to; set from the `bind_ip` option.
var bind_ip := "*"
var _elapsed := 0.0
var _connect_timeout := 10.0
var _departure_revision := -1
var _server_link: ENetPacketPeer
var _last_server_packet_msec := -1
var _last_recovery_ping_msec := -1
var _probed_throttle_epoch := -1


func _connect_transport(options: Dictionary) -> Error:
	if OS.has_feature("web"):
		_set_connect_error(&"ENET_UNAVAILABLE_ON_WEB", ERR_UNAVAILABLE)
		return ERR_UNAVAILABLE
	role = StringName(str(options.get("role", ROLE_CLIENT)).to_lower())
	if role not in [ROLE_CLIENT, ROLE_SERVER]:
		_set_connect_error(&"INVALID_ROLE", ERR_INVALID_PARAMETER)
		return ERR_INVALID_PARAMETER
	port = int(options.get("port", DEFAULT_PORT))
	if port < 1 or port > 65535:
		_set_connect_error(&"INVALID_PORT", ERR_INVALID_PARAMETER)
		return ERR_INVALID_PARAMETER
	var in_bandwidth := maxi(0, int(options.get("in_bandwidth", 0)))
	var out_bandwidth := maxi(0, int(options.get("out_bandwidth", 0)))
	_connect_timeout = clampf(float(options.get("connect_timeout", 10.0)), 1.0, 60.0)
	_elapsed = 0.0
	# The controlled desktop host owns the socket and its generation. Never
	# bypass it with a raw ENet socket when its factory refuses admission.
	if Launch.view() != null:
		if role == ROLE_CLIENT:
			if in_bandwidth != 0 or out_bandwidth != 0 or int(options.get("local_port", 0)) != 0:
				_set_connect_error(&"NATIVE_ENET_OPTIONS_UNSUPPORTED", ERR_UNAVAILABLE)
				return ERR_UNAVAILABLE
			var host := Launch.host()
			var generation: Variant = Launch.context().get("generation")
			address = str(options.get("address", "127.0.0.1")).strip_edges()
			var managed_peer := Backend.create_with_grant(host, options.get("_connection_ref"))
			if managed_peer != null and not Launch.matches(host, generation):
				managed_peer.close()
				managed_peer = null
			if managed_peer != null and options.has("_renew_udp"):
				_resume_host = host
				_resume_generation = generation
				managed_peer = ResumePeer.new(managed_peer, false, options._renew_udp)
			return _install_controlled(managed_peer)
	elif Engine.has_singleton("GameWaveHost") and Engine.get_singleton("GameWaveHost").has_method("get_protocol") and Engine.get_singleton("GameWaveHost").call("get_protocol") == 2:
		return _connect_controlled(options, in_bandwidth, out_bandwidth)
	var peer := Backend.create()
	if peer == null:
		_set_connect_error(&"ENET_BACKEND_UNAVAILABLE", ERR_UNAVAILABLE)
		return ERR_UNAVAILABLE
	var error := OK
	if role == ROLE_SERVER:
		bind_ip = str(options.get("bind_ip", "*")).strip_edges()
		var max_clients := int(options.get("max_clients", DEFAULT_MAX_CLIENTS))
		if bind_ip.is_empty() or max_clients < 1 or max_clients > 4095:
			_set_connect_error(&"INVALID_SERVER_CONFIG", ERR_INVALID_PARAMETER)
			return ERR_INVALID_PARAMETER
		peer.call("set_bind_ip", bind_ip)
		# A full listener must still accept a candidate before the stale route
		# times out. The bridge enforces the original logical capacity.
		var slots := mini(4095, max_clients + mini(8, max_clients)) if options.has("_authorize_udp") else max_clients
		error = peer.call("create_server", port, slots, CHANNEL_COUNT, in_bandwidth, out_bandwidth)
	else:
		address = str(options.get("address", "127.0.0.1")).strip_edges()
		var local_port := int(options.get("local_port", 0))
		if address.is_empty() or local_port < 0 or local_port > 65535:
			_set_connect_error(&"INVALID_CLIENT_CONFIG", ERR_INVALID_PARAMETER)
			return ERR_INVALID_PARAMETER
		error = peer.call("create_client", address, port, CHANNEL_COUNT, in_bandwidth, out_bandwidth, local_port)
	if error != OK:
		_set_connect_error(&"ENET_CREATE_FAILED", error)
		peer.close()
		return error
	if role == ROLE_SERVER and options.has("_authorize_udp"):
		peer = ResumePeer.new(peer, true, options._authorize_udp, int(options.get("max_clients", DEFAULT_MAX_CLIENTS)))
	var install_error := _install_multiplayer_peer(peer)
	if install_error == ERR_SKIP:
		# A peer_installed listener retired or replaced this connection. Do not
		# mark the superseded connection connected after the callback returns.
		return ERR_SKIP
	if install_error != OK:
		# Installation already rolled back and closed the peer. Preserve that
		# failure instead of publishing a connection without an engine peer.
		if last_error_code.is_empty():
			_set_connect_error(&"ENET_INSTALL_FAILED", install_error)
		return install_error
	if role == ROLE_SERVER:
		_mark_connected(peer.get_unique_id())
	return OK


func _connect_controlled(options: Dictionary, in_bandwidth: int, out_bandwidth: int) -> Error:
	address = str(options.get("address", "127.0.0.1")).strip_edges()
	if role != ROLE_CLIENT or address != "127.0.0.1" or port != 1 or in_bandwidth != 0 or out_bandwidth != 0 or int(options.get("local_port", 0)) != 0:
		_set_connect_error(&"NATIVE_ENET_OPTIONS_UNSUPPORTED", ERR_UNAVAILABLE)
		return ERR_UNAVAILABLE
	var host: Object = Engine.get_singleton("GameWaveHost")
	return _install_controlled(Backend.create_controlled(host, CHANNEL_COUNT))


func _install_controlled(peer: MultiplayerPeer) -> Error:
	if not Backend.is_enet(peer):
		if peer != null: peer.close()
		_set_connect_error(&"HOST_PEER_UNAVAILABLE", ERR_UNAUTHORIZED)
		return ERR_UNAUTHORIZED
	var error := _install_multiplayer_peer(peer)
	if error != OK and error != ERR_SKIP and last_error_code.is_empty(): _set_connect_error(&"ENET_INSTALL_FAILED", error)
	return error


func _poll_transport(delta: float) -> void:
	if role != ROLE_CLIENT or state != STATE_CONNECTING:
		return
	_elapsed += delta
	if _elapsed >= _connect_timeout:
		_fail_connection(&"ENET_CONNECT_TIMEOUT", ERR_TIMEOUT)


func _replace_udp(owner: MultiplayerPeer, generation: int, reference: String, proof: Dictionary) -> void:
	if owner != _multiplayer_peer or state != STATE_CONNECTED or not Launch.matches(_resume_host, _resume_generation): return
	var peer := Backend.create_with_grant(_resume_host, reference)
	if peer == null: return
	if owner != _multiplayer_peer or not Launch.matches(_resume_host, _resume_generation):
		peer.close()
		return
	owner.call("_install_candidate", peer, generation, JSON.stringify(proof).to_utf8_buffer())


func _close_transport() -> void:
	_reset_server_link()
	_resume_host = null
	_resume_generation = null
	_elapsed = 0.0
	_departure_revision = -1


func _reset_server_link() -> void:
	_server_link = null
	_last_server_packet_msec = -1
	_last_recovery_ping_msec = -1
	_probed_throttle_epoch = -1


func _after_peer_disconnected(peer_id: int) -> void:
	if peer_id == MultiplayerPeer.TARGET_PEER_SERVER:
		_reset_server_link()


func _observe_valid_packet(peer_id: int) -> void:
	if _server_link == null or peer_id != MultiplayerPeer.TARGET_PEER_SERVER or state != STATE_CONNECTED:
		return
	if attach_to_engine and (_engine_api == null or _engine_api.multiplayer_peer != _multiplayer_peer):
		return
	var now := Time.get_ticks_msec()
	var previous := _last_server_packet_msec
	_last_server_packet_msec = now
	if previous < 0 or now - previous < _RECOVERY_GAP_MSEC:
		return
	# Unreliable traffic can resume while an old reliable command is in
	# exponential backoff. Give ENet a fresh chance to receive a real ACK.
	# Advancing the sample above limits this to one ping per receive gap.
	if _server_link.get_state() != ENetPacketPeer.STATE_CONNECTED:
		return
	# Sparse downlink alone must not keep adding reliable commands when
	# uplink is dead. ENet advances its throttle epoch only while handling
	# ACKs, at most once per sampling interval. Use it only as a rearm gate.
	var epoch := int(_server_link.get_statistic(ENetPacketPeer.PEER_PACKET_THROTTLE_EPOCH))
	if epoch == _probed_throttle_epoch:
		return
	_server_link.ping()
	_probed_throttle_epoch = epoch
	_last_recovery_ping_msec = now


## Retains polling and the engine binding for a reliable client disconnect.
## Timeout still closes locally and returns [constant ERR_TIMEOUT]; superseded
## work returns [constant ERR_SKIP] without closing a replacement connection.
func disconnect_gracefully(reason: String = "session_leave", timeout_seconds: float = 5.0) -> Error:
	if not is_finite(timeout_seconds) or timeout_seconds <= 0.0:
		return ERR_INVALID_PARAMETER
	if _departure_revision == _connect_revision:
		return ERR_BUSY
	var peer := _multiplayer_peer
	if role != ROLE_CLIENT or state != STATE_CONNECTED or peer == null:
		disconnect_transport(reason)
		return OK
	if not _owns_peer or not is_inside_tree():
		disconnect_transport(reason)
		return ERR_UNAVAILABLE
	var revision := _connect_revision
	_departure_revision = revision
	_set_state(STATE_DISCONNECTING)
	if _install_superseded(revision, peer):
		return ERR_SKIP
	# MultiplayerPeer's non-forced ENet disconnect requests an acknowledged,
	# retransmitted command. close() instead sends one unsequenced notification.
	var local_only: bool = peer is ResumePeer and peer._unbound_client()
	peer.disconnect_peer(1)
	var deadline := Time.get_ticks_usec() + int(minf(timeout_seconds, 5.0) * 1000000.0)
	var tree := get_tree()
	while not _install_superseded(revision, peer) \
			and peer.get_connection_status() != MultiplayerPeer.CONNECTION_DISCONNECTED \
			and Time.get_ticks_usec() < deadline:
		await tree.process_frame
	if _install_superseded(revision, peer):
		return ERR_SKIP
	var outcome := OK if peer.get_connection_status() == MultiplayerPeer.CONNECTION_DISCONNECTED else ERR_TIMEOUT
	disconnect_transport(reason)
	return ERR_UNAVAILABLE if local_only else outcome


func _fail_connection(code: StringName, error: Error) -> void:
	# Expected engine/server-disconnected observations belong to the pending
	# normal departure. Its bounded waiter closes the retained peer exactly once.
	if _departure_revision == _connect_revision:
		return
	super._fail_connection(code, error)


func _on_peer_connected(peer_id: int) -> void:
	# ENet's five-second sampling interval can keep unreliable input/state at
	# zero throttle longer than the whole rollback history after a short stall.
	# Recover promptly as RTT settles; ENet still enforces both bandwidth limits
	# and its normal deceleration. Configure before publishing this connection.
	var peer := _multiplayer_peer as ENetMultiplayerPeer
	# Other client ids are ENet relay membership, not direct native links.
	if peer != null and (role == ROLE_SERVER or peer_id == 1):
		var remote := peer.get_peer(peer_id)
		if remote != null:
			remote.throttle_configure(THROTTLE_INTERVAL_MSEC,
				THROTTLE_ACCELERATION, THROTTLE_DECELERATION)
			# Only a direct native client exposes the physical packet peer.
			# Never unwrap a controlled backend or duplicate World UDP heartbeats.
			if role == ROLE_CLIENT:
				_reset_server_link()
				_server_link = remote
	super._on_peer_connected(peer_id)
