extends RefCounted
## Internal single raw engine packet entry. Engine/native polling ownership is unchanged.
signal observed(peer: int, bytes: PackedByteArray)
signal unclaimed(peer: int, bytes: PackedByteArray)
const META := "gamewave_engine_packet_bridge"
var _api: WeakRef
var _routes: Dictionary[String, Callable] = {}

static func ensure(api: SceneMultiplayer) -> RefCounted:
	if api.has_meta(META): return api.get_meta(META)
	var bridge = load("res://addons/gamewave_sdk/transport/engine_packet_bridge.gd").new()
	bridge._api = weakref(api)
	api.set_meta(META, bridge)
	api.peer_packet.connect(bridge._receive)
	return bridge

func route(prefix: String, callback: Callable) -> Error:
	if prefix.length() != 6 or not callback.is_valid(): return ERR_INVALID_PARAMETER
	if _routes.has(prefix) and _routes[prefix].is_valid() and _routes[prefix] != callback: return ERR_ALREADY_IN_USE
	_routes[prefix] = callback
	return OK

func unroute(prefix: String, callback: Callable) -> void:
	if _routes.get(prefix) == callback: _routes.erase(prefix)

func send(bytes: PackedByteArray, peer: int, mode: MultiplayerPeer.TransferMode, channel: int) -> Error:
	var api = _api.get_ref()
	if not is_instance_valid(api) or api.multiplayer_peer == null: return ERR_UNAVAILABLE
	return api.send_bytes(bytes, peer, mode, channel)

func _receive(peer: int, bytes: PackedByteArray) -> void:
	var api = _api.get_ref()
	if not is_instance_valid(api): return
	var incarnation = api.multiplayer_peer
	observed.emit(peer, bytes)
	if api.multiplayer_peer != incarnation: return
	var prefix := bytes.slice(0, 6).get_string_from_ascii() if bytes.size() >= 6 else ""
	var callback: Callable = _routes.get(prefix, Callable())
	if callback.is_valid(): callback.call(peer, bytes)
	else: unclaimed.emit(peer, bytes)
