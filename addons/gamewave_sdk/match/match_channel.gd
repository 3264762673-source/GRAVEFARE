## SDK-owned match baseline channel (client and server). Runtime owns decisions; this channel only transports
## detached views to admitted peers. Each activation rejects old subscriptions.
class_name MatchChannel
extends Node

## Emitted on a client when a newer [MatchInfo] snapshot (higher revision) arrives for the active session. [param info] is a copy.
signal changed(info: MatchInfo)
## Name of the resident node under the scene root that carries the match RPCs.
const NODE_NAME := "GameWaveMatch"
static var _pending: MatchChannel
var _runtime: Node
var _session_id := ""
var _token := ""
var _revision := -1
var _subscriptions: Dictionary[int, String] = {}

## Returns the shared channel under the scene root, creating it (deferred) if needed. Returns [code]null[/code] if [param host] is invalid or outside the tree.
static func ensure(host: Node) -> MatchChannel:
	if not is_instance_valid(host) or not host.is_inside_tree(): return null
	var existing := host.get_tree().root.get_node_or_null(NodePath(NODE_NAME))
	if existing != null: return existing as MatchChannel
	if is_instance_valid(_pending) and not _pending.is_queued_for_deletion(): return _pending
	_pending = MatchChannel.new()
	_pending.name = NODE_NAME
	host.get_tree().root.add_child.call_deferred(_pending)
	return _pending

## Server side. Binds the authoritative runtime whose [code]match_changed[/code] signal feeds subscribed peers. Replaces a previous binding.
func bind_runtime(runtime: Node) -> void:
	unbind_runtime()
	_runtime = runtime
	runtime.connect("match_changed", _runtime_changed)
	multiplayer.peer_disconnected.connect(_peer_disconnected)
## Server side. Releases the runtime binding and drops all subscriptions.
func unbind_runtime() -> void:
	if is_instance_valid(_runtime) and _runtime.is_connected("match_changed", _runtime_changed): _runtime.disconnect("match_changed", _runtime_changed)
	if is_inside_tree() and multiplayer.peer_disconnected.is_connected(_peer_disconnected): multiplayer.peer_disconnected.disconnect(_peer_disconnected)
	_runtime = null
	_subscriptions.clear()
## Client side. Starts a new subscription for [param session_id] and requests a snapshot. Returns the activation token to pass to [method request_snapshot] and [method deactivate].
func activate(session_id: String) -> String:
	_session_id = session_id
	_token = Crypto.new().generate_random_bytes(16).hex_encode()
	_revision = -1
	request_snapshot(_token)
	return _token
## Client side. Asks the server for the current snapshot when connected and [param token] is the active token; otherwise does nothing.
func request_snapshot(token: String) -> void:
	if token == _token and is_inside_tree() and not _token.is_empty() and not multiplayer.is_server() and multiplayer.multiplayer_peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
		_request.rpc_id(1, _session_id, _token)
## Client side. Ends the activation identified by [param token]; other tokens are ignored.
func deactivate(token: String) -> void:
	if token != _token: return
	_token = ""
	_session_id = ""
	_revision = -1

@rpc("any_peer", "call_remote", "reliable")
func _request(session_id: String, token: String) -> void:
	if not multiplayer.is_server() or not is_instance_valid(_runtime) or token.is_empty() or token.length() > 64: return
	var peer := multiplayer.get_remote_sender_id()
	if peer <= 1 or not _runtime.call("is_peer_admitted", peer): return
	var snapshot: MatchInfo = _runtime.call("current_match")
	if snapshot == null or snapshot.id != session_id: return
	_subscriptions[peer] = token
	_receive.rpc_id(peer, token, snapshot.to_wire())

@rpc("authority", "call_remote", "reliable")
func _receive(token: String, value: Dictionary) -> void:
	if token != _token or _token.is_empty(): return
	var parsed := MatchInfo.from_wire(value)
	if parsed == null or parsed.id != _session_id or parsed.revision <= _revision: return
	_revision = parsed.revision
	changed.emit(parsed.copy())
func _runtime_changed(_view: MatchInfo) -> void:
	if not is_inside_tree() or not is_instance_valid(_runtime): return
	var info: MatchInfo = _runtime.call("current_match")
	if info == null: return
	for peer: int in _subscriptions:
		if _runtime.call("is_peer_admitted", peer) and peer in multiplayer.get_peers(): _receive.rpc_id(peer, _subscriptions[peer], info.to_wire())
func _peer_disconnected(peer: int) -> void:
	_subscriptions.erase(peer)
