## Base class of the GameWave packet transports (ENet, WebRTC, WebSocket): connection state machine, four delivery channels, packet signals, optional hosting of the peer in the engine's [SceneMultiplayer], and outbound/inbound hooks. Games create a concrete subclass (or use [MultiTransportServer]); it is used on both client and server.
class_name PlatformTransport
extends Node

## Emitted whenever [member state] changes (never for a no-op). [param previous] and [param current] are `STATE_*` values.
signal state_changed(previous: StringName, current: StringName)
## Emitted once when the transport becomes connected. [param local_peer_id] is the local peer id (the engine unique id for a client; ENet servers report the server's own id).
signal transport_connected(local_peer_id: int)
## Emitted by [method disconnect_transport] after the transport has been closed. [param reason] is the string passed in (default `local_request`).
signal transport_disconnected(reason: String)
## The peer is installed and usable. **In hosted mode the engine already owns it**
## (`api.multiplayer_peer` is this peer), but it is **not required to be connected yet**.
##
## Why this fires earlier than transport_connected: the WebRTC handshake is long, and the
## server replays existing entities the moment the peer is admitted. A client that waits for
## transport_connected before creating its MultiplayerSpawner misses that replay, which shows up as
## `Node not found: "MoveSync/Spawner"` errors and no entities at all (ENet is unaffected because the two moments are close enough).
## Consumers that need to be ready before the handshake (such as move_sync) should connect to this signal.
##
## Emitted at a fixed point: inside `_install_multiplayer_peer()`, **after** `_bind_to_engine()` succeeds
## (or after the signals are wired in non-hosted mode). So `multiplayer.multiplayer_peer` read in the
## callback is always this peer. If binding fails the signal is **not** emitted; callers still handle the
## return value of `connect_transport()` and `connection_failed`.
signal peer_installed(peer: MultiplayerPeer)
## Emitted when a remote peer connects to the underlying peer. [param peer_id] is the Godot peer id.
signal peer_connected(peer_id: int)
## Emitted when a previously connected remote peer disconnects. [param peer_id] is the Godot peer id.
signal peer_disconnected(peer_id: int)
## Emitted for each accepted inbound packet after [member receive_hook]. [param delivery] is a `DELIVERY_*` value and [param channel] a logical `CHANNEL_*` value; in hosted mode they are [constant DELIVERY_UNKNOWN] and [constant CHANNEL_UNKNOWN].
signal packet_received(packet: PackedByteArray, peer_id: int, delivery: StringName, channel: int)
## Emitted only when transport diagnostics are explicitly enabled with [method configure_diagnostics].
signal diagnostic_snapshot_ready(snapshot: Dictionary)
## Emitted when an inbound packet is discarded before delivery. [param code] is `UNKNOWN_CHANNEL`, `CHANNEL_MODE_MISMATCH` or `INVALID_PACKET_SIZE`.
signal packet_rejected(peer_id: int, code: StringName)
## Emitted once when the connection fails; the transport is then in [constant STATE_FAILED]. [param code] is a transport-specific error code string and [param error] the Godot [enum Error] (also kept in [member last_error_code] and [member last_error]).
signal connection_failed(code: StringName, error: Error)
## A single peer failed: that peer has been released and the transport as a whole stays usable.
## Only transports that lose their sole remote end (for example WebRTC in the client role) escalate it to connection_failed.
signal peer_failed(peer_id: int, code: StringName, error: Error)

const STATE_IDLE := &"idle"
const STATE_CONNECTING := &"connecting"
const STATE_CONNECTED := &"connected"
const STATE_DISCONNECTING := &"disconnecting"
const STATE_DISCONNECTED := &"disconnected"
const STATE_FAILED := &"failed"

const ROLE_CLIENT := &"client"
const ROLE_SERVER := &"server"

const DELIVERY_RELIABLE := &"reliable"
const DELIVERY_UNRELIABLE := &"unreliable"
const DELIVERY_ORDERED := &"ordered"
const DELIVERY_UNORDERED := &"unordered"

## Placeholder for hosted mode. SceneMultiplayer's peer_packet carries neither the original channel nor the transfer mode
## (the engine drops both in the _process_packet branch), so they cannot be recovered on receipt.
## Only unknown can be reported; never fill in a concrete value as if it were a fact.
const DELIVERY_UNKNOWN := &"unknown"
const CHANNEL_UNKNOWN := -1

# Explicit channels keep unrelated traffic from sharing head-of-line blocking.
const CHANNEL_RELIABLE := 1
const CHANNEL_UNRELIABLE := 2
const CHANNEL_ORDERED := 3
const CHANNEL_UNORDERED := 4
const CHANNEL_COUNT := 4

## In hosted mode SceneMultiplayer prepends a 1-byte command header (NETWORK_COMMAND_RAW) to the payload.
const ENGINE_RAW_HEADER_BYTES := 1

const MAX_RELIABLE_PACKET_BYTES := 65536
const MAX_REALTIME_PACKET_BYTES := 1200
const MAX_PACKETS_PER_POLL := 256
const MAX_DEFERRED_PACKETS := 4096
const MAX_DEFERRED_BYTES := 8 * 1024 * 1024
const DEFAULT_DIAGNOSTIC_INTERVAL_SECONDS := 5.0
const MAX_DIAGNOSTIC_INTERVAL_SECONDS := 60.0

## Current connection state, one of the `STATE_*` constants. Changes are announced by [signal state_changed].
var state: StringName = STATE_IDLE
## [constant ROLE_CLIENT] or [constant ROLE_SERVER]. Chosen by the subclass from its connect options; reset to client on each [method connect_transport].
var role: StringName = ROLE_CLIENT
## Local peer id reported by [signal transport_connected]; 0 until connected.
var local_peer_id := 0
## Code of the last connection error (empty when none). Cleared on a new connect attempt and when the transport connects.
var last_error_code: StringName = &""
## Godot [enum Error] of the last connection failure; [constant OK] when none.
var last_error := OK

var _multiplayer_peer: MultiplayerPeer
var _connected_peers: Dictionary = {}
var _last_connection_status := MultiplayerPeer.CONNECTION_DISCONNECTED
var _closing := false
var _connect_revision := 0

## Hosted mode: hand the peer to the engine's MultiplayerAPI, which does the sending and receiving
## (send_bytes / peer_packet); the transport no longer polls by itself. Off by default; when off, behavior is unchanged. Set from the `attach_to_engine` option of [method connect_transport].
var attach_to_engine := false

## A composite MultiplayerPeer owns polling/receiving these server-side peers.
## Signaling still runs here. Internal composition option; defaults to self-managed.
var _external_peer_poll := false

## Node whose MultiplayerAPI hosts the peer; defaults to the SceneTree root. A custom multiplayer branch can set it explicitly via the `engine_host` option of [method connect_transport].
var engine_host: Node = null

const PacketBridge := preload("./engine_packet_bridge.gd")
var _packet_bridge: RefCounted
var _engine_api: SceneMultiplayer = null
var _owns_peer := true
## Remembered when the engine held an OfflineMultiplayerPeer placeholder before takeover; restored on unbind.
var _displaced_offline_peer := false

## Optional outbound packet hook. Decorator layers such as network impairment, packet capture and byte counters attach here;
## the transport itself does not need to know about them.
##
## Signature: `(packet: PackedByteArray, peer_id: int, delivery: StringName, channel: int) -> Dictionary`
##
## Return value:
##
## | Return | Behavior |
## | --- | --- |
## | `{}` or `{"action": "pass"}` | Sent as is; `{"packet": <rewritten packet>}` rewrites it |
## | `{"action": "drop"}` | Dropped (counted in `dropped_outbound`) |
## | `{"action": "defer", "delay_ms": 120.0, "duplicate": false}` | Queued by the transport and sent as is when the delay expires (optionally sent twice) |
##
## The transport queues the delay instead of the decorator resending, so that "when to send" has a single owner;
## the decorator only makes pure decisions; the transport retains ownership of its deferred queue.
var transmit_hook: Callable

## Optional inbound packet hook. Same signature as [member transmit_hook], but `peer_id` is the source peer.
## Returning `{"action": "drop"}` drops the inbound packet; `{"packet": ...}` rewrites it.
var receive_hook: Callable

## Outbound packets dropped by [member transmit_hook] since the last [method reset_hook_stats].
var dropped_outbound := 0
## Inbound packets dropped by [member receive_hook] since the last [method reset_hook_stats].
var dropped_inbound := 0
## Outbound packets queued for delayed sending by [member transmit_hook] since the last [method reset_hook_stats].
var deferred_outbound := 0

var _deferred: Array = []
var _deferred_bytes := 0
## Deferred packets refused because the queue limit (4096 packets or 8 MiB) was reached; those sends return [constant ERR_OUT_OF_MEMORY].
var deferred_dropped := 0

## Diagnostics are opt-in. They do not emit snapshots or logs until explicitly enabled.
var diagnostics_enabled := false
var diagnostics_interval_seconds := DEFAULT_DIAGNOSTIC_INTERVAL_SECONDS
var _diagnostic_elapsed := 0.0
var _diagnostic_started_ms := 0
var _diagnostic_sent_packets := 0
var _diagnostic_sent_bytes := 0
var _diagnostic_send_errors := 0
var _diagnostic_last_send_error := OK
var _diagnostic_sent_by_delivery: Dictionary = {}


func _ready() -> void:
	set_process(false)
	_diagnostic_started_ms = Time.get_ticks_msec()


## Starts connecting with transport-specific [param options] (subclasses document theirs). Common options: `attach_to_engine` (bool), `engine_host` (Node). Returns [constant OK] when connecting has started (the result arrives via [signal transport_connected] or [signal connection_failed]), [constant ERR_SKIP] if a callback superseded this attempt, or the error that made it fail synchronously (also emitted as [signal connection_failed]). Any previous connection is closed first.
func connect_transport(options: Dictionary = {}) -> Error:
	_connect_revision += 1
	var revision := _connect_revision
	_reset_for_connect()
	# The hosting switch must take effect after _reset_for_connect(): unbinding the previous connection has to follow the previous mode,
	# otherwise the peer left on the engine would be orphaned.
	attach_to_engine = bool(options.get("attach_to_engine", false))
	_external_peer_poll = bool(options.get("external_peer_poll", false))
	var host_option: Variant = options.get("engine_host", null)
	if host_option is Node:
		engine_host = host_option
	elif engine_host == null or not is_instance_valid(engine_host):
		engine_host = get_tree().root if is_inside_tree() else null
	_set_state(STATE_CONNECTING)
	if revision != _connect_revision:
		return ERR_SKIP
	var error := _connect_transport(options)
	# Public callbacks can disconnect or begin a replacement connection inline.
	if revision != _connect_revision:
		return ERR_SKIP
	# A transport can fail synchronously via an adapter callback during startup.
	# _fail_connection already cleaned up and emitted the failure once.
	if state == STATE_FAILED:
		return last_error
	if error != OK:
		if last_error_code.is_empty():
			last_error_code = &"CONNECT_FAILED"
		last_error = error
		_close_runtime()
		_set_state(STATE_FAILED)
		connection_failed.emit(last_error_code, error)
		return error
	set_process(true)
	return OK


## Closes the connection and emits [signal transport_disconnected] with [param reason]. Does nothing when the transport is idle or already disconnected.
func disconnect_transport(reason: String = "local_request") -> void:
	if _closing or state in [STATE_IDLE, STATE_DISCONNECTED]:
		return
	_connect_revision += 1
	_closing = true
	_set_state(STATE_DISCONNECTING)
	_close_runtime()
	_set_state(STATE_DISCONNECTED)
	_closing = false
	transport_disconnected.emit(reason)


## Normal client departure. The base implementation closes locally; ENet waits
## up to [param timeout_seconds] for its reliable disconnect before local cleanup.
## [constant OK] observes transport closure, not Runtime roster or World save confirmation.
## Cancellation and replacement keep [method disconnect_transport] immediate.
func disconnect_gracefully(reason: String = "session_leave", timeout_seconds: float = 5.0) -> Error:
	if not is_finite(timeout_seconds) or timeout_seconds <= 0.0:
		return ERR_INVALID_PARAMETER
	disconnect_transport(reason)
	return OK


## Sends a reliable, ordered packet on channel 1 (at most 64 KiB). [param peer_id] 0 means the server on a client and every peer on a server. Returns [constant OK], [constant ERR_UNAVAILABLE] when not connected or no peer is reachable, or [constant ERR_INVALID_PARAMETER] for an empty/oversized packet or an unknown peer. Same return values for the other send methods.
func send_reliable(packet: PackedByteArray, peer_id: int = 0) -> Error:
	return _dispatch_packet(packet, peer_id, DELIVERY_RELIABLE, MultiplayerPeer.TRANSFER_MODE_RELIABLE, CHANNEL_RELIABLE, MAX_RELIABLE_PACKET_BYTES)


## Sends an unreliable, unordered packet on channel 2 (at most 1200 bytes, 1199 in hosted mode). See [method send_reliable] for [param peer_id] and return values.
func send_unreliable(packet: PackedByteArray, peer_id: int = 0) -> Error:
	return _dispatch_packet(packet, peer_id, DELIVERY_UNRELIABLE, MultiplayerPeer.TRANSFER_MODE_UNRELIABLE, CHANNEL_UNRELIABLE, _realtime_max_bytes())


## Sends an unreliable, ordered packet on channel 3 (at most 1200 bytes, 1199 in hosted mode). See [method send_reliable].
func send_ordered(packet: PackedByteArray, peer_id: int = 0) -> Error:
	return _dispatch_packet(packet, peer_id, DELIVERY_ORDERED, MultiplayerPeer.TRANSFER_MODE_UNRELIABLE_ORDERED, CHANNEL_ORDERED, _realtime_max_bytes())


## Sends an unreliable, unordered packet on channel 4 (at most 1200 bytes, 1199 in hosted mode). See [method send_reliable].
func send_unordered(packet: PackedByteArray, peer_id: int = 0) -> Error:
	return _dispatch_packet(packet, peer_id, DELIVERY_UNORDERED, MultiplayerPeer.TRANSFER_MODE_UNRELIABLE, CHANNEL_UNORDERED, _realtime_max_bytes())


## Sends a packet whose delay has expired (it does not pass through the hook again, avoiding double scheduling). Decorator layers normally do not call this directly.
func send_deferred(packet: PackedByteArray, peer_id: int, delivery: StringName, channel: int) -> Error:
	return _send_packet(packet, peer_id, _delivery_mode(delivery), channel, _delivery_max_bytes(delivery))


## Number of packets currently queued for sending (for diagnostics and tests).
func deferred_pending() -> int:
	return _deferred.size()


## Enables opt-in transport diagnostics. Recognized options are `enabled` and
## `interval_seconds`; snapshots are available through [method diagnostics_snapshot]
## and [signal diagnostic_snapshot_ready]. No diagnostics are emitted by default.
func configure_diagnostics(options: Dictionary = {}) -> void:
	var was_enabled := diagnostics_enabled
	if options.has("enabled"):
		diagnostics_enabled = bool(options["enabled"])
	if options.has("interval_seconds"):
		diagnostics_interval_seconds = clampf(float(options["interval_seconds"]), 0.1, MAX_DIAGNOSTIC_INTERVAL_SECONDS)
	if diagnostics_enabled and not was_enabled:
		reset_diagnostics()
	_diagnostic_elapsed = 0.0
	set_process(state in [STATE_CONNECTING, STATE_CONNECTED])


## Returns the current transport backlog and send counters. The default result
## is `{"enabled": false}` so callers can query this without opting in.
func diagnostics_snapshot() -> Dictionary:
	if not diagnostics_enabled:
		return {"enabled": false}
	var specific := _diagnostic_specific_snapshot()
	var buffered_bytes := int(specific.get("buffered_bytes", 0))
	return {
		"enabled": true,
		"schema_version": 1,
		"transport": get_class(),
		"state": str(state),
		"role": str(role),
		"connected_peer_ids": connected_peer_ids(),
		"interval_start_ms": _diagnostic_started_ms,
		"interval_end_ms": Time.get_ticks_msec(),
		"outbound": {
			"packets": _diagnostic_sent_packets,
			"bytes": _diagnostic_sent_bytes,
			"send_errors": _diagnostic_send_errors,
			"last_send_error": _diagnostic_last_send_error,
			"by_delivery": _diagnostic_sent_by_delivery.duplicate(true),
		},
		"deferred": {
			"pending_packets": _deferred.size(),
			"pending_bytes": _deferred_bytes,
			"enqueued": deferred_outbound,
			"dropped": deferred_dropped,
			"max_packets": MAX_DEFERRED_PACKETS,
			"max_bytes": MAX_DEFERRED_BYTES,
		},
		"pending_send_bytes": _deferred_bytes + buffered_bytes,
		"transport_specific": specific,
	}


## Clears the opt-in interval counters without disabling diagnostics.
func reset_diagnostics() -> void:
	_diagnostic_started_ms = Time.get_ticks_msec()
	_diagnostic_elapsed = 0.0
	_diagnostic_sent_packets = 0
	_diagnostic_sent_bytes = 0
	_diagnostic_send_errors = 0
	_diagnostic_last_send_error = OK
	_diagnostic_sent_by_delivery.clear()


## Subclasses add effective transport configuration and native backlog fields.
func _diagnostic_specific_snapshot() -> Dictionary:
	return {}


## Resets the hook counters [member dropped_outbound], [member dropped_inbound], [member deferred_outbound] and [member deferred_dropped]. It does not clear the deferred queue.
func reset_hook_stats() -> void:
	dropped_outbound = 0
	dropped_inbound = 0
	deferred_outbound = 0
	deferred_dropped = 0


## Connects [param callback] to [signal packet_received]. Returns [constant ERR_INVALID_PARAMETER] for an invalid callable and [constant ERR_ALREADY_EXISTS] if it is already connected.
func on_packet(callback: Callable) -> Error:
	if not callback.is_valid():
		return ERR_INVALID_PARAMETER
	if packet_received.is_connected(callback):
		return ERR_ALREADY_EXISTS
	packet_received.connect(callback)
	return OK


## Disconnects [param callback] from [signal packet_received] if it is connected.
func off_packet(callback: Callable) -> void:
	if packet_received.is_connected(callback):
		packet_received.disconnect(callback)


## Returns true while [member state] is [constant STATE_CONNECTED].
func is_connected_to_transport() -> bool:
	return state == STATE_CONNECTED


## Returns the sorted ids of the remote peers currently connected.
func connected_peer_ids() -> Array[int]:
	var result: Array[int] = []
	for peer_id in _connected_peers.keys():
		result.append(int(peer_id))
	result.sort()
	return result


## Returns the underlying [MultiplayerPeer], or null when none is installed.
func get_multiplayer_peer() -> MultiplayerPeer:
	return _multiplayer_peer


## Returns the four transfer modes (reliable, unreliable, unreliable ordered, unreliable) in the order of the logical channels, for peers that take a channel configuration.
static func channel_config() -> Array:
	return [
		MultiplayerPeer.TRANSFER_MODE_RELIABLE,
		MultiplayerPeer.TRANSFER_MODE_UNRELIABLE,
		MultiplayerPeer.TRANSFER_MODE_UNRELIABLE_ORDERED,
		MultiplayerPeer.TRANSFER_MODE_UNRELIABLE,
	]


## Returns the logical channel contract used by WebRTC and ENet transports.
## Effective WebRTC values are read back from each native data channel.
static func channel_diagnostics_config() -> Array[Dictionary]:
	return [
		{"channel": CHANNEL_RELIABLE, "label": "reliable", "delivery": DELIVERY_RELIABLE, "transfer_mode": MultiplayerPeer.TRANSFER_MODE_RELIABLE},
		{"channel": CHANNEL_UNRELIABLE, "label": "unreliable", "delivery": DELIVERY_UNRELIABLE, "transfer_mode": MultiplayerPeer.TRANSFER_MODE_UNRELIABLE},
		{"channel": CHANNEL_ORDERED, "label": "ordered", "delivery": DELIVERY_ORDERED, "transfer_mode": MultiplayerPeer.TRANSFER_MODE_UNRELIABLE_ORDERED},
		{"channel": CHANNEL_UNORDERED, "label": "unordered", "delivery": DELIVERY_UNORDERED, "transfer_mode": MultiplayerPeer.TRANSFER_MODE_UNRELIABLE},
	]


func _process(delta: float) -> void:
	# _poll_transport must stay outside the branch: WebRTC uses it to poll signaling, heartbeats and
	# offer/answer/candidate, and hosted mode needs it too.
	_poll_transport(delta)
	if _multiplayer_peer == null:
		_poll_diagnostics(delta)
		return
	if attach_to_engine or _external_peer_poll:
		# Hosted mode does not poll, drain or push connection state itself: the engine does that.
		# The deferred queue still belongs to the SDK (network impairment depends on it).
		_flush_deferred()
		_poll_diagnostics(delta)
		return
	_multiplayer_peer.poll()
	_update_connection_status()
	_drain_packets()
	_flush_deferred()
	_poll_diagnostics(delta)


func _connect_transport(_options: Dictionary) -> Error:
	_set_connect_error(&"TRANSPORT_NOT_IMPLEMENTED", ERR_UNAVAILABLE)
	return ERR_UNAVAILABLE


func _poll_transport(_delta: float) -> void:
	pass


func _close_transport() -> void:
	pass


func _after_peer_disconnected(_peer_id: int) -> void:
	pass


## Releases a single peer and reports the failure without affecting other peers or the state of the whole transport.
## The default semantics are "disconnect only this one"; transports that must escalate to a whole-transport failure by role override this method.
func _fail_peer(peer_id: int, code: StringName, error: Error) -> void:
	_after_peer_disconnected(peer_id)
	if _connected_peers.has(peer_id):
		_on_peer_disconnected(peer_id)
	if _closing or state in [STATE_FAILED, STATE_DISCONNECTED, STATE_IDLE]:
		return
	peer_failed.emit(peer_id, code, error)


## Installs the peer. In hosted mode it is also handed to the engine; a binding failure must roll back so the engine is not left half-bound.
## `owns_peer` false means the peer was passed in from outside; unbinding then only unbinds and does not close it.
##
## `peer_installed` is a **synchronous** public signal: a listener may call `disconnect_transport()` inside the callback
## or start a replacement connection directly. So after emitting it, `_connect_revision` / `_multiplayer_peer` are compared again;
## if superseded, `ERR_SKIP` is returned so the caller skips `_mark_connected()`. Otherwise a connection that was already disconnected
## would be marked CONNECTED again and emit a wrong `transport_connected`. The promise in `transport/README.md`
## that a connect_transport() superseded in a synchronous connection callback returns ERR_SKIP exists for this reason.
func _install_multiplayer_peer(peer: MultiplayerPeer, owns_peer: bool = true) -> Error:
	_release_multiplayer_peer()
	_multiplayer_peer = peer
	_owns_peer = owns_peer
	_last_connection_status = peer.get_connection_status()
	var revision := _connect_revision
	if attach_to_engine:
		var bind_error := _bind_to_engine()
		if bind_error != OK:
			_release_multiplayer_peer()
			return bind_error
	# The order is deliberate: **let the engine take over first, then connect our own peer signals**. Godot dispatches signals in connection order;
	# if we connected ahead of SceneMultiplayer, `transport_connected` would fire before the engine
	# registered the remote peer. On an ENet client `multiplayer.get_peers()` was measured to be still empty at that point
	# ([1] only appears on the next frame), so the SDK's admission RPC failed with "unknown peer ID: 1" and the whole
	# hosted connection was judged failed. The longer WebRTC handshake masked the same problem.
	_multiplayer_peer.peer_connected.connect(_on_peer_connected)
	_multiplayer_peer.peer_disconnected.connect(_on_peer_disconnected)
	# Emitted only after binding succeeded: the callback must be able to read the peer the engine already owns.
	peer_installed.emit(_multiplayer_peer)
	return ERR_SKIP if _install_superseded(revision, peer) else OK


## Whether this install was superseded by a disconnect/reconnect inside the `peer_installed` callback.
## Both `disconnect_transport()` and another `connect_transport()` advance `_connect_revision`.
func _install_superseded(revision: int, peer: MultiplayerPeer) -> bool:
	return revision != _connect_revision or _multiplayer_peer != peer


## Hands the peer to the engine's MultiplayerAPI. Returns OK on success; on failure returns a specific error code and sets last_error_code.
func _bind_to_engine() -> Error:
	if engine_host == null or not is_instance_valid(engine_host):
		_set_connect_error(&"ENGINE_HOST_MISSING", ERR_UNCONFIGURED)
		return ERR_UNCONFIGURED
	var api := engine_host.multiplayer
	if not api is SceneMultiplayer:
		# A custom MultiplayerAPI has no peer_packet / send_bytes and cannot be a hosting target.
		_set_connect_error(&"ENGINE_MULTIPLAYER_UNSUPPORTED", ERR_UNAVAILABLE)
		return ERR_UNAVAILABLE
	var existing := api.multiplayer_peer
	# The engine initially attaches an OfflineMultiplayerPeer (an offline placeholder, status
	# CONNECTED) to its own MultiplayerAPI. It is nobody's real connection and may be taken over; any other peer is never overwritten:
	# overwriting silently abandons the previous connection, because on a peer swap the engine only clear()s its own state and does not close the old peer.
	# Network impairment (NetImpairment.attach) wraps whatever peer the engine holds at that time, so
	# the fact that the engine holds an offline placeholder is hidden behind the wrapper, and a direct type check would misjudge it as
	# someone else's real connection and refuse the takeover. A wrapper around an offline placeholder can be taken over as well.
	#
	# Check MultiplayerPeerExtension + has_method("unwrap") rather than the NetImpairmentPeer
	# type: the transport layer must not depend on the net_impairment module. The engine's built-in peers
	# (ENet / Offline / WebSocket) are not MultiplayerPeerExtension, so this half alone
	# narrows the scope to wrappers implemented by script or extension.
	#
	# After takeover the wrapper wraps our peer again on the next frame (it reconciles every frame),
	# so network impairment still applies; this is the path move_sync uses for impairment tests in hosted mode.
	_displaced_offline_peer = existing is OfflineMultiplayerPeer
	var unwrapped := _unwrap_peer(existing)
	if not _displaced_offline_peer and unwrapped != null:
		_displaced_offline_peer = unwrapped is OfflineMultiplayerPeer
	if existing != null and existing != _multiplayer_peer and not _displaced_offline_peer:
		_set_connect_error(&"ENGINE_PEER_IN_USE", ERR_ALREADY_IN_USE)
		return ERR_ALREADY_IN_USE
	var scene := api as SceneMultiplayer
	api.multiplayer_peer = _multiplayer_peer
	if api.multiplayer_peer != _multiplayer_peer:
		# For a peer in an invalid state the engine does ERR_FAIL_COND and returns (it must be CONNECTING/CONNECTED).
		_displaced_offline_peer = false
		_set_connect_error(&"ENGINE_PEER_REJECTED", ERR_CANT_CONNECT)
		return ERR_CANT_CONNECT
	_engine_api = scene
	_packet_bridge = PacketBridge.ensure(scene)
	_packet_bridge.observed.connect(_on_engine_packet)
	api.connected_to_server.connect(_on_engine_connected_to_server)
	api.connection_failed.connect(_on_engine_connection_failed)
	api.server_disconnected.connect(_on_engine_server_disconnected)
	return OK


## Strips **one** wrapper layer (such as NetImpairmentPeer) and returns the peer it wraps.
## Returns null when it is not a wrapper. There is currently no nested-wrapper case (NetImpairment itself
## rejects double wrapping in _ensure_wrapped()), so it does not recurse.
## See the note in _bind_to_engine().
func _unwrap_peer(peer: MultiplayerPeer) -> MultiplayerPeer:
	if peer == null or not peer is MultiplayerPeerExtension or not peer.has_method("unwrap"):
		return null
	var inner = peer.unwrap()
	return inner if inner is MultiplayerPeer else null


## The unbind order is fixed: check ownership -> engine lets go -> disconnect our own signals; finally the caller decides whether to close.
func _unbind_from_engine(peer: MultiplayerPeer) -> void:
	var scene := _engine_api
	var restore_offline := _displaced_offline_peer
	_engine_api = null
	_displaced_offline_peer = false
	if scene == null or not is_instance_valid(scene):
		return
	if _packet_bridge != null and _packet_bridge.observed.is_connected(_on_engine_packet):
		_packet_bridge.observed.disconnect(_on_engine_packet)
	_packet_bridge = null
	if scene.connected_to_server.is_connected(_on_engine_connected_to_server):
		scene.connected_to_server.disconnect(_on_engine_connected_to_server)
	if scene.connection_failed.is_connected(_on_engine_connection_failed):
		scene.connection_failed.disconnect(_on_engine_connection_failed)
	if scene.server_disconnected.is_connected(_on_engine_server_disconnected):
		scene.server_disconnected.disconnect(_on_engine_server_disconnected)
	# Let go only if the engine still holds our own peer, to avoid removing a connection installed later by someone else.
	# A wrapper (NetImpairment) wraps our peer, so a direct comparison would miss it,
	# and unbinding would leave the wrapper and the closed peer on the engine.
	var installed := scene.multiplayer_peer
	var still_ours := installed == peer
	if not still_ours:
		still_ours = _unwrap_peer(installed) == peer and peer != null
	if still_ours:
		# If we took over the engine's offline placeholder, restore the same placeholder: the engine API's factory shape is
		# "there is an OfflineMultiplayerPeer"; leaving null would make calls such as multiplayer.get_unique_id()
		# start to error, shifting the SDK's exit cost onto game code.
		scene.multiplayer_peer = OfflineMultiplayerPeer.new() if restore_offline else null


func _mark_connected(peer_id: int) -> void:
	if state == STATE_CONNECTED:
		return
	local_peer_id = peer_id
	last_error_code = &""
	last_error = OK
	_set_state(STATE_CONNECTED)
	transport_connected.emit(local_peer_id)


func _set_connect_error(code: StringName, error: Error) -> void:
	last_error_code = code
	last_error = error


func _fail_connection(code: StringName, error: Error) -> void:
	if _closing or state in [STATE_FAILED, STATE_DISCONNECTED, STATE_IDLE]:
		return
	_closing = true
	last_error_code = code
	last_error = error
	_close_runtime()
	_set_state(STATE_FAILED)
	_closing = false
	connection_failed.emit(code, error)


## Single outbound entry: validate first, then let the hook decide (pass / rewrite / drop / defer), and only then actually send.
func _dispatch_packet(packet: PackedByteArray, peer_id: int, delivery: StringName, mode: MultiplayerPeer.TransferMode, channel: int, max_bytes: int) -> Error:
	# With no hook installed, go straight to the original `_send_packet()`: call chain, number of validations and returned error codes are
	# exactly the same as before the change (verified A/B: the same test produced byte-identical output on the old and the new version).
	if not transmit_hook.is_valid():
		return _send_packet(packet, peer_id, mode, channel, max_bytes)
	var error := _validate_send(packet, peer_id, max_bytes)
	if error != OK:
		return error
	var decision: Variant = transmit_hook.call(packet, peer_id, delivery, channel)
	if decision is Dictionary:
		var action := str(decision.get("action", "pass"))
		if action == "drop":
			dropped_outbound += 1
			return OK
		if decision.get("packet") is PackedByteArray:
			packet = decision["packet"]
		if action == "defer":
			if _deferred.size() >= MAX_DEFERRED_PACKETS \
					or _deferred_bytes + packet.size() > MAX_DEFERRED_BYTES:
				deferred_dropped += 1
				return ERR_OUT_OF_MEMORY
			_deferred.append({
				"due": Time.get_ticks_usec() + int(maxf(0.0, float(decision.get("delay_ms", 0.0))) * 1000.0),
				"packet": packet,
				"peer_id": peer_id,
				"delivery": delivery,
				"channel": channel,
				"duplicate": bool(decision.get("duplicate", false)),
			})
			_deferred_bytes += packet.size()
			deferred_outbound += 1
			return OK
		var passthrough_error := _send_packet(packet, peer_id, mode, channel, max_bytes)
		if passthrough_error == OK and bool(decision.get("duplicate", false)):
			_send_packet(packet, peer_id, mode, channel, max_bytes)
		return passthrough_error
	return _send_packet(packet, peer_id, mode, channel, max_bytes)


func _validate_send(packet: PackedByteArray, peer_id: int, max_bytes: int) -> Error:
	if state != STATE_CONNECTED or _multiplayer_peer == null:
		return ERR_UNAVAILABLE
	if peer_id < 0 or packet.is_empty() or packet.size() > max_bytes:
		return ERR_INVALID_PARAMETER
	var target := _resolve_target_peer(peer_id)
	if attach_to_engine:
		if _engine_api == null or not is_instance_valid(_engine_api):
			return ERR_UNCONFIGURED
		# connected_to_server can precede our native peer_connected callback.
		# Hosted raw sends use the same ready routing table as RPC, not the
		# transport's observer cache which can still lag inside that callback.
		var peers := _engine_api.get_peers()
		if target == 0 and role == ROLE_SERVER and peers.is_empty():
			return ERR_UNAVAILABLE
		if target > 0 and target not in peers:
			return ERR_INVALID_PARAMETER
		return OK
	if target == 0 and role == ROLE_SERVER and _connected_peers.is_empty():
		return ERR_UNAVAILABLE
	if target > 0 and not _connected_peers.has(target):
		return ERR_INVALID_PARAMETER
	return OK


func _send_packet(packet: PackedByteArray, peer_id: int, mode: MultiplayerPeer.TransferMode, channel: int, max_bytes: int) -> Error:
	var error := _validate_send(packet, peer_id, max_bytes)
	if error != OK:
		_record_diagnostic_send(packet, channel, error)
		return error
	var target := _resolve_target_peer(peer_id)
	if attach_to_engine:
		if _engine_api == null or not is_instance_valid(_engine_api):
			_record_diagnostic_send(packet, channel, ERR_UNCONFIGURED)
			return ERR_UNCONFIGURED
		# send_bytes adds a 1-byte command header itself and the receiver's peer_packet strips it; payload bytes are unchanged.
		error = _packet_bridge.send(packet, target, mode, channel)
		_record_diagnostic_send(packet, channel, error)
		return error
	_multiplayer_peer.transfer_mode = mode
	_multiplayer_peer.transfer_channel = channel
	_multiplayer_peer.set_target_peer(target)
	error = _multiplayer_peer.put_packet(packet)
	_record_diagnostic_send(packet, channel, error)
	return error


func _record_diagnostic_send(packet: PackedByteArray, channel: int, error: Error) -> void:
	if not diagnostics_enabled:
		return
	if error != OK:
		_diagnostic_send_errors += 1
		_diagnostic_last_send_error = error
		return
	_diagnostic_sent_packets += 1
	_diagnostic_sent_bytes += packet.size()
	var delivery := _delivery_for_channel(channel)
	var key := str(delivery)
	_diagnostic_sent_by_delivery[key] = int(_diagnostic_sent_by_delivery.get(key, 0)) + 1


func _delivery_for_channel(channel: int) -> StringName:
	match channel:
		CHANNEL_RELIABLE:
			return DELIVERY_RELIABLE
		CHANNEL_UNRELIABLE:
			return DELIVERY_UNRELIABLE
		CHANNEL_ORDERED:
			return DELIVERY_ORDERED
		CHANNEL_UNORDERED:
			return DELIVERY_UNORDERED
		_:
			return DELIVERY_UNKNOWN


func _poll_diagnostics(delta: float) -> void:
	if not diagnostics_enabled:
		return
	_diagnostic_elapsed += delta
	if _diagnostic_elapsed < diagnostics_interval_seconds:
		return
	_diagnostic_elapsed = 0.0
	diagnostic_snapshot_ready.emit(diagnostics_snapshot())


## Sends deferred-queue entries as is once due (they do not pass through transmit_hook again, avoiding double scheduling).
func _flush_deferred() -> void:
	if _deferred.is_empty():
		return
	var now := Time.get_ticks_usec()
	var index := 0
	while index < _deferred.size():
		var item: Dictionary = _deferred[index]
		if int(item["due"]) > now:
			index += 1
			continue
		_deferred.remove_at(index)
		_deferred_bytes -= (item["packet"] as PackedByteArray).size()
		var delivery: StringName = item["delivery"]
		var error := _send_deferred_packet(item)
		if error != OK and error != ERR_UNAVAILABLE and error != ERR_INVALID_PARAMETER:
			last_error = error
		if bool(item.get("duplicate", false)):
			_send_deferred_packet(item)


func _send_deferred_packet(item: Dictionary) -> Error:
	var delivery: StringName = item["delivery"]
	return _send_packet(item["packet"], int(item["peer_id"]), _delivery_mode(delivery), int(item["channel"]), _delivery_max_bytes(delivery))


func _delivery_mode(delivery: StringName) -> MultiplayerPeer.TransferMode:
	match delivery:
		DELIVERY_RELIABLE:
			return MultiplayerPeer.TRANSFER_MODE_RELIABLE
		DELIVERY_ORDERED:
			return MultiplayerPeer.TRANSFER_MODE_UNRELIABLE_ORDERED
		_:
			return MultiplayerPeer.TRANSFER_MODE_UNRELIABLE


func _delivery_max_bytes(delivery: StringName) -> int:
	return MAX_RELIABLE_PACKET_BYTES if delivery == DELIVERY_RELIABLE else _realtime_max_bytes()


## Payload limit for realtime packets. 1200 is chosen from the wire-packet budget; in hosted mode the engine adds a 1-byte command header,
## so the payload limit subtracts it, otherwise the wire packet would eat into the margin originally kept for the MTU.
## The reliable limit of 65536 is an SDK-side sanity limit on payload (unrelated to the MTU) and is not reduced.
func _realtime_max_bytes() -> int:
	return MAX_REALTIME_PACKET_BYTES - ENGINE_RAW_HEADER_BYTES if attach_to_engine else MAX_REALTIME_PACKET_BYTES


func _resolve_target_peer(peer_id: int) -> int:
	if role == ROLE_CLIENT:
		return MultiplayerPeer.TARGET_PEER_SERVER if peer_id == 0 else peer_id
	return MultiplayerPeer.TARGET_PEER_BROADCAST if peer_id == 0 else peer_id


# Observe transport-valid ingress before a game hook can drop the payload
# or synchronously replace the connection. Never poll or dispatch from here.
func _observe_valid_packet(_peer_id: int) -> void:
	pass


func _drain_packets() -> void:
	var drained := 0
	while _multiplayer_peer != null and _multiplayer_peer.get_available_packet_count() > 0 and drained < MAX_PACKETS_PER_POLL:
		var source_peer := _multiplayer_peer.get_packet_peer()
		var channel := _multiplayer_peer.get_packet_channel()
		var mode := _multiplayer_peer.get_packet_mode()
		# ENet's standard unreliable-fragment command does not retain the
		# unsequenced bit. Only our two unordered logical channels determine that
		# intent; raw RPC channel zero and every other mode remain untouched.
		if mode == MultiplayerPeer.TRANSFER_MODE_UNRELIABLE_ORDERED and channel in [CHANNEL_UNRELIABLE, CHANNEL_UNORDERED] and preload("enet_backend.gd").is_unreliable_fragment(_multiplayer_peer):
			mode = MultiplayerPeer.TRANSFER_MODE_UNRELIABLE
		var packet := _multiplayer_peer.get_packet()
		var rejection := _packet_rejection(packet, channel, mode)
		if not rejection.is_empty():
			packet_rejected.emit(source_peer, rejection)
			drained += 1
			continue
		_observe_valid_packet(source_peer)
		var delivery := _delivery_for(channel, mode)
		if receive_hook.is_valid():
			var decision: Variant = receive_hook.call(packet, source_peer, delivery, channel)
			if decision is Dictionary:
				if str(decision.get("action", "pass")) == "drop":
					dropped_inbound += 1
					drained += 1
					continue
				if decision.get("packet") is PackedByteArray:
					packet = decision["packet"]
		packet_received.emit(packet, source_peer, delivery, channel)
		drained += 1


## Inbound entry for hosted mode. The engine's peer_packet carries neither channel nor transfer mode, so only the unknown placeholder can be given here;
## and because the channel is unavailable, only the packet-size validation remains in hosted mode (_packet_rejection does not apply).
func _on_engine_packet(peer_id: int, packet: PackedByteArray) -> void:
	if packet.is_empty() or packet.size() > MAX_RELIABLE_PACKET_BYTES:
		packet_rejected.emit(peer_id, &"INVALID_PACKET_SIZE")
		return
	_observe_valid_packet(peer_id)
	if receive_hook.is_valid():
		var decision: Variant = receive_hook.call(packet, peer_id, DELIVERY_UNKNOWN, CHANNEL_UNKNOWN)
		if decision is Dictionary:
			if str(decision.get("action", "pass")) == "drop":
				dropped_inbound += 1
				return
			if decision.get("packet") is PackedByteArray:
				packet = decision["packet"]
	packet_received.emit(packet, peer_id, DELIVERY_UNKNOWN, CHANNEL_UNKNOWN)


func _on_engine_connected_to_server() -> void:
	if attach_to_engine and _multiplayer_peer != null:
		_mark_connected(_multiplayer_peer.get_unique_id())


func _on_engine_connection_failed() -> void:
	_fail_connection(&"ENGINE_CONNECTION_FAILED", ERR_CONNECTION_ERROR)


func _on_engine_server_disconnected() -> void:
	_fail_connection(&"ENGINE_SERVER_DISCONNECTED", ERR_CONNECTION_ERROR)


func _packet_rejection(packet: PackedByteArray, channel: int, mode: MultiplayerPeer.TransferMode) -> StringName:
	var expected_mode := -1
	var max_bytes := MAX_REALTIME_PACKET_BYTES
	match channel:
		CHANNEL_RELIABLE:
			expected_mode = MultiplayerPeer.TRANSFER_MODE_RELIABLE
			max_bytes = MAX_RELIABLE_PACKET_BYTES
		CHANNEL_UNRELIABLE, CHANNEL_UNORDERED:
			expected_mode = MultiplayerPeer.TRANSFER_MODE_UNRELIABLE
		CHANNEL_ORDERED:
			expected_mode = MultiplayerPeer.TRANSFER_MODE_UNRELIABLE_ORDERED
		_:
			return &"UNKNOWN_CHANNEL"
	if int(mode) != expected_mode:
		return &"CHANNEL_MODE_MISMATCH"
	if packet.is_empty() or packet.size() > max_bytes:
		return &"INVALID_PACKET_SIZE"
	return &""


func _delivery_for(channel: int, mode: MultiplayerPeer.TransferMode) -> StringName:
	match channel:
		CHANNEL_RELIABLE:
			return DELIVERY_RELIABLE
		CHANNEL_UNRELIABLE:
			return DELIVERY_UNRELIABLE
		CHANNEL_ORDERED:
			return DELIVERY_ORDERED
		CHANNEL_UNORDERED:
			return DELIVERY_UNORDERED
	match mode:
		MultiplayerPeer.TRANSFER_MODE_RELIABLE:
			return DELIVERY_RELIABLE
		MultiplayerPeer.TRANSFER_MODE_UNRELIABLE_ORDERED:
			return DELIVERY_ORDERED
		_:
			return DELIVERY_UNRELIABLE


func _update_connection_status() -> void:
	if _multiplayer_peer == null:
		return
	var current := _multiplayer_peer.get_connection_status()
	if current == _last_connection_status:
		return
	_last_connection_status = current
	if current == MultiplayerPeer.CONNECTION_CONNECTED:
		_mark_connected(_multiplayer_peer.get_unique_id())
	elif current == MultiplayerPeer.CONNECTION_DISCONNECTED and role == ROLE_CLIENT:
		_fail_connection(&"REMOTE_DISCONNECTED", ERR_CONNECTION_ERROR)


func _on_peer_connected(peer_id: int) -> void:
	var peer := _multiplayer_peer
	_connected_peers[peer_id] = true
	peer_connected.emit(peer_id)
	# Hosted mode deliberately uses the engine's public readiness boundary rather
	# than inferring it from native callback order. Wait for
	# _on_engine_connected_to_server(), which Godot emits only after peer 1 is in
	# the SceneMultiplayer routing table. Self-managed transports still own the
	# native boundary because they have no engine route to wait for.
	if role == ROLE_CLIENT and not attach_to_engine \
			and peer != null and _multiplayer_peer == peer:
		_mark_connected(peer.get_unique_id())


func _on_peer_disconnected(peer_id: int) -> void:
	var was_connected := _connected_peers.has(peer_id)
	_connected_peers.erase(peer_id)
	_after_peer_disconnected(peer_id)
	if was_connected:
		peer_disconnected.emit(peer_id)


func _reset_for_connect() -> void:
	_closing = true
	_close_runtime()
	_closing = false
	if diagnostics_enabled:
		reset_diagnostics()
	role = ROLE_CLIENT
	local_peer_id = 0
	last_error_code = &""
	last_error = OK


func _close_runtime() -> void:
	set_process(false)
	_deferred.clear()
	_deferred_bytes = 0
	_close_transport()
	_release_multiplayer_peer()
	_connected_peers.clear()
	local_peer_id = 0


func _release_multiplayer_peer() -> void:
	if _multiplayer_peer == null:
		return
	var released := _multiplayer_peer
	var owns := _owns_peer
	# The order is fixed: check ownership and let the engine go first, then disconnect our own signals, and close last.
	_unbind_from_engine(released)
	if released.peer_connected.is_connected(_on_peer_connected):
		released.peer_connected.disconnect(_on_peer_connected)
	if released.peer_disconnected.is_connected(_on_peer_disconnected):
		released.peer_disconnected.disconnect(_on_peer_disconnected)
	if _multiplayer_peer == released:
		_multiplayer_peer = null
	_last_connection_status = MultiplayerPeer.CONNECTION_DISCONNECTED
	_owns_peer = true
	if owns:
		released.close()


func _set_state(next_state: StringName) -> void:
	if state == next_state:
		return
	var previous := state
	state = next_state
	state_changed.emit(previous, next_state)
