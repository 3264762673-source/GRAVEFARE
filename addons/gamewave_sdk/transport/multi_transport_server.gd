## Server-side composition of several listeners (ENet, WebRTC) for one authoritative world.
## Raw mode (default) preserves the transport-local packet API. With the `attach_to_engine` option,
## one composite server peer owns both native peers and feeds SceneMultiplayer.
class_name MultiTransportServer
extends Node

const SdkLog := preload("res://addons/gamewave_sdk/monitoring/sdk_log.gd")

## Emitted when a listener's transport connects (for a server listener this is when it is bound). [param transport_kind] is `enet` or `webrtc`.
signal transport_connected(transport_kind: String, peer_id: int)
## Emitted when a listener's transport fails. [param code] and [param error] come from the underlying [signal PlatformTransport.connection_failed], or `INVALID_SERVER_PEER` when the composite peer refuses the listener's peer.
signal transport_failed(transport_kind: String, code: StringName, error: Error)
## Emitted when a listener's transport disconnects, including the local [method stop] (with its reason).
signal transport_disconnected(transport_kind: String, reason: String)
## Emitted for a raw packet received on a listener (or, in engine mode, for a raw packet from the engine; then [param transport_kind] is the kind owning [param peer_id]). Same fields as [signal PlatformTransport.packet_received].
signal packet_received(transport_kind: String, packet: PackedByteArray, peer_id: int, delivery: StringName, channel: int)
## Emitted in engine mode (`attach_to_engine`) when the composite peer has been installed into the host's [SceneMultiplayer].
signal peer_installed(peer: MultiplayerPeer)
## Emitted when the composite peer refuses a remote peer. [param code] is `PEER_ID_COLLISION` or `INVALID_PEER_ID`; the peer has been disconnected.
signal peer_rejected(transport_kind: String, peer_id: int, code: StringName)

const PlatformTransportScript := preload("./platform_transport.gd")
const SignalingAdapterScript := preload("./signaling/signaling_adapter.gd")
const MultiTransportPeerScript := preload("./multi_transport_peer.gd")

class EngineTransport extends PlatformTransportScript:
	func _connect_transport(options: Dictionary) -> Error:
		role = ROLE_SERVER
		var peer: MultiplayerPeer = options["peer"]
		var error := _install_multiplayer_peer(peer)
		if error == OK:
			_mark_connected(1)
		return error

## The listener contract that carries JSON numbers. The control plane decodes all
## three as integers, so they must leave this adapter as whole numbers.
const NUMERIC_LISTENER_KEYS := ["container_port", "external_port", "priority"]

var _transports: Dictionary = {}
var _listeners: Array = []
var _engine_transport: PlatformTransport
var _peer: MultiTransportPeerScript
var _generation := 0

## Starts one transport per entry of [param listeners] (Dictionaries with `capability`/`transport_kind` of `udp`/`enet` or `webrtc`, plus `container_port`/`port`, optional `signaling`), parented under [param owner], which must be inside the tree. Any previous run is stopped first.
## [param options]: `attach_to_engine` (bool, needs at least one listener), `engine_host`, `transport_options` (per-kind option Dictionaries), `transport_scripts`.
## Returns [constant OK]; [constant ERR_INVALID_PARAMETER] for a bad owner, empty listeners or a duplicate kind; [constant ERR_INVALID_DATA] for a non-Dictionary listener; [constant ERR_UNAVAILABLE] when no script exists for a kind; [constant ERR_SKIP] if a callback restarted or stopped it meanwhile; or the error of the failing transport (everything is stopped then).
func start(listeners: Array, owner: Node, options: Dictionary = {}) -> Error:
	if not is_instance_valid(owner) or not owner.is_inside_tree():
		return ERR_INVALID_PARAMETER
	var previous_generation := _generation
	stop("restart")
	if _generation != previous_generation + 1:
		return ERR_SKIP
	var generation := _generation
	if bool(options.get("attach_to_engine", false)):
		if listeners.is_empty():
			return ERR_INVALID_PARAMETER
		_peer = MultiTransportPeerScript.new()
		_peer.peer_rejected.connect(_on_peer_rejected.bind(generation))
		_engine_transport = EngineTransport.new()
		_engine_transport.peer_installed.connect(_on_peer_installed.bind(generation))
		_engine_transport.packet_received.connect(_on_engine_packet.bind(generation))
		owner.add_child(_engine_transport)
		if generation != _generation:
			return ERR_SKIP
		var error := _engine_transport.connect_transport({
			"peer": _peer, "attach_to_engine": true,
			"engine_host": options.get("engine_host", owner),
		})
		if generation != _generation:
			return ERR_SKIP
		if error != OK:
			stop("engine_bind_failed")
			return error
	_listeners = listeners.duplicate(true)
	for listener in _listeners:
		if not listener is Dictionary:
			stop("invalid_listener")
			return ERR_INVALID_DATA
		var kind := _transport_kind(listener)
		if kind.is_empty() or _transports.has(kind):
			stop("duplicate_or_invalid_listener")
			return ERR_INVALID_PARAMETER
		var script: Variant = _script_for(kind, options)
		if not script is Script:
			stop("missing_transport_script")
			return ERR_UNAVAILABLE
		var adapter: PlatformTransport = script.new()
		adapter.name = "%sServerTransport" % kind.capitalize()
		adapter.peer_installed.connect(_on_transport_peer_installed.bind(kind, generation))
		adapter.transport_disconnected.connect(_on_transport_closed.bind(kind, generation))
		adapter.connection_failed.connect(_on_transport_failed.bind(kind, generation))
		adapter.transport_connected.connect(_on_connected.bind(kind, generation))
		adapter.connection_failed.connect(_on_failed.bind(kind, generation))
		adapter.transport_disconnected.connect(_on_disconnected.bind(kind, generation))
		adapter.packet_received.connect(_on_packet.bind(kind, generation))
		# Register before entering the tree or binding. Those operations can emit
		# callbacks inline, and cancellation must already own this adapter.
		_transports[kind] = adapter
		owner.add_child(adapter)
		if generation != _generation:
			return ERR_SKIP
		# A transport can emit `transport_connected`
		# synchronously (ENet server does this), and observers must see a complete
		# listener set from that callback onward.
		var connect_error := adapter.connect_transport(_options_for(kind, listener, options))
		if generation != _generation:
			return ERR_SKIP
		if connect_error != OK:
			stop("start_failed")
			return connect_error
	return OK

## Reads a JSON Array of listeners from [param path] and calls [method start]. Returns [constant ERR_CANT_OPEN] if the file cannot be opened and [constant ERR_INVALID_DATA] if it is not a JSON Array.
func start_from_file(path: String, owner: Node, options: Dictionary = {}) -> Error:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return ERR_CANT_OPEN
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	if not parsed is Array:
		return ERR_INVALID_DATA
	return start(parsed, owner, options)

## Stops and frees every transport and the composite peer, then emits [signal transport_disconnected] for each listener that was running, with [param reason].
func stop(reason: String = "local_request") -> void:
	_generation += 1
	var generation := _generation
	var engine := _engine_transport
	var adapters := _transports.duplicate()
	var closed: Array[String] = []
	_engine_transport = null
	_peer = null
	_transports.clear()
	_listeners.clear()
	if is_instance_valid(engine):
		engine.disconnect_transport(reason)
		engine.queue_free()
	for kind: String in adapters:
		var adapter: PlatformTransport = adapters[kind]
		if is_instance_valid(adapter):
			if adapter.state not in [PlatformTransport.STATE_IDLE, PlatformTransport.STATE_DISCONNECTED]:
				closed.append(kind)
			adapter.disconnect_transport(reason)
			adapter.queue_free()
	# Preserve local-stop notifications, after every old listener has closed.
	# A callback can start a replacement without colliding with the old ports.
	for kind: String in closed:
		if generation != _generation:
			return
		transport_disconnected.emit(kind, reason)

## Returns the composite [MultiplayerPeer] in engine mode, or null in raw mode.
func get_multiplayer_peer() -> MultiplayerPeer:
	return _peer

## Sends a reliable packet. [param peer_id] 0 broadcasts, otherwise targets that peer; a non-empty [param transport_kind] restricts the send to that listener. Returns [constant OK], or the last failing listener's error ([constant ERR_INVALID_PARAMETER] for an unknown kind, a negative id, or a peer that does not belong to the given kind; [constant ERR_UNAVAILABLE] when that kind has no connected peer in engine mode).
func send_reliable(packet: PackedByteArray, peer_id: int = 0, transport_kind: String = "") -> Error:
	return _send("send_reliable", packet, peer_id, transport_kind)

## Unreliable counterpart of [method send_reliable], with the same parameters and return values.
func send_unreliable(packet: PackedByteArray, peer_id: int = 0, transport_kind: String = "") -> Error:
	return _send("send_unreliable", packet, peer_id, transport_kind)


func _send(method: String, packet: PackedByteArray, peer_id: int, transport_kind: String) -> Error:
	if _engine_transport != null:
		if peer_id < 0 or (transport_kind != "" and not _transports.has(transport_kind)):
			return ERR_INVALID_PARAMETER
		if transport_kind == "":
			return _engine_transport.call(method, packet, peer_id)
		if peer_id > 0:
			if _peer.transport_for_peer(peer_id) != transport_kind:
				return ERR_INVALID_PARAMETER
			return _engine_transport.call(method, packet, peer_id)
		var ids := _peer.connected_peer_ids(transport_kind)
		if ids.is_empty():
			return ERR_UNAVAILABLE
		var result := OK
		for id: int in ids:
			var error: Error = _engine_transport.call(method, packet, id)
			if error != OK:
				result = error
		return result
	var targets := [_transports[transport_kind]] if transport_kind != "" and _transports.has(transport_kind) else _transports.values()
	var result := OK
	for adapter in targets:
		var error: Error = adapter.call(method, packet, peer_id)
		if error != OK:
			result = error
	return result

## Returns a copy of each started listener with a `ready` flag set from the adapter's actual bind state, and the numeric keys `container_port`, `external_port` and `priority` normalized to whole numbers (`ready` is false if one is fractional). This is
## intended for Platform.server.mark_ready_from_transport().
func listener_status() -> Array:
	var result: Array = []
	for listener in _listeners:
		if not listener is Dictionary:
			continue
		var kind := _transport_kind(listener)
		var adapter: Variant = _transports.get(kind)
		var status: Dictionary = listener.duplicate(true)
		status["ready"] = is_instance_valid(adapter) and adapter.is_connected_to_transport()
		# The runtime hands this listener list over as JSON, where every number is a
		# float. Echoing 7655.0 back is rejected with INVALID_ARGUMENT and
		# RuntimeReady never lands, so normalize the JSON float form here, where the
		# contract leaves JSON. A fractional value is refused instead of truncated:
		# silently advertising 7655 for a 7655.9 listener would publish a port
		# nobody bound, and mark_ready_from_transport() is what turns that refusal
		# into a failed ready report.
		if not _normalize_listener_numbers(status):
			status["ready"] = false
		result.append(status)
	return result

func _normalize_listener_numbers(status: Dictionary) -> bool:
	var valid := true
	for numeric_key in NUMERIC_LISTENER_KEYS:
		var value: Variant = status.get(numeric_key)
		if value == null or value is int:
			continue
		if value is float and is_finite(value) and value == floorf(value):
			status[numeric_key] = int(value)
			continue
		SdkLog.error("transport", "MultiTransportServer listener %s must be a whole number, got %s" % [numeric_key, str(value)])
		valid = false
	return valid

func _transport_kind(listener: Dictionary) -> String:
	var capability := str(listener.get("capability", listener.get("transport_kind", ""))).to_lower()
	return "enet" if capability == "udp" or capability == "enet" else capability

func _script_for(kind: String, options: Dictionary) -> Variant:
	var scripts: Variant = options.get("transport_scripts", {})
	if scripts is Dictionary and scripts.has(kind):
		return scripts[kind]
	if kind == "enet":
		return load("res://addons/gamewave_sdk/transport/enet_transport.gd")
	if kind == "webrtc":
		return load("res://addons/gamewave_sdk/transport/webrtc_transport.gd")
	return null

func _options_for(kind: String, listener: Dictionary, options: Dictionary) -> Dictionary:
	var result: Dictionary = {}
	var per_kind: Variant = options.get("transport_options", {})
	if per_kind is Dictionary:
		var configured: Variant = per_kind.get(kind, {})
		if configured is Dictionary:
			result = configured.duplicate(true)
	result["role"] = "server"
	result["attach_to_engine"] = false
	result["external_peer_poll"] = _peer != null
	var port := int(listener.get("container_port", listener.get("port", 0)))
	if kind == "enet":
		result["port"] = port
	if kind == "webrtc":
		if not result.get("signaling_adapter") is SignalingAdapterScript:
			return {}
		result["udp_port_range"] = [port, port]
		var descriptor: Variant = listener.get("signaling")
		if descriptor is Dictionary:
			result["signaling_descriptor"] = descriptor.duplicate(true)
	return result

func _on_connected(peer_id: int, kind: String, generation: int) -> void:
	if generation == _generation:
		transport_connected.emit(kind, peer_id)


func _on_failed(code: StringName, error: Error, kind: String, generation: int) -> void:
	if generation == _generation:
		transport_failed.emit(kind, code, error)

func _on_disconnected(reason: String, kind: String, generation: int) -> void:
	if generation == _generation:
		transport_disconnected.emit(kind, reason)

func _on_packet(packet: PackedByteArray, peer_id: int, delivery: StringName, channel: int, kind: String, generation: int) -> void:
	if generation == _generation:
		packet_received.emit(kind, packet, peer_id, delivery, channel)

func _on_peer_installed(peer: MultiplayerPeer, generation: int) -> void:
	if generation == _generation:
		peer_installed.emit(peer)

func _on_transport_peer_installed(peer: MultiplayerPeer, kind: String, generation: int) -> void:
	if generation != _generation or _peer == null:
		return
	var error := _peer.add_transport(kind, peer)
	if error != OK:
		stop("invalid_server_peer")
		if _generation == generation + 1:
			transport_failed.emit(kind, &"INVALID_SERVER_PEER", error)

func _on_engine_packet(packet: PackedByteArray, peer_id: int, delivery: StringName, channel: int, generation: int) -> void:
	if generation == _generation and _peer != null:
		packet_received.emit(_peer.transport_for_peer(peer_id), packet, peer_id, delivery, channel)

func _on_peer_rejected(kind: String, peer_id: int, code: StringName, generation: int) -> void:
	if generation != _generation:
		return
	var adapter: PlatformTransport = _transports.get(kind)
	if adapter != null:
		adapter._fail_peer(peer_id, code, ERR_ALREADY_IN_USE if code == &"PEER_ID_COLLISION" else ERR_INVALID_DATA)
	if generation == _generation:
		peer_rejected.emit(kind, peer_id, code)

func _on_transport_closed(_reason: String, kind: String, generation: int) -> void:
	if generation == _generation and _peer != null:
		_peer.remove_transport(kind)

func _on_transport_failed(_code: StringName, _error: Error, kind: String, generation: int) -> void:
	_on_transport_closed("failed", kind, generation)

func _exit_tree() -> void:
	stop("tree_exit")
