## Resident reliable RPC endpoint for runtime chat (client and server); authority belongs to [ChatService].
## SDK plumbing: games use [ChatClient] and [ChatService].
class_name ChatChannel
extends Node

## Name of the resident node under the scene root that carries the chat RPCs.
const NODE_NAME := "GameWaveChat"
static var _pending: ChatChannel
## Server-side [ChatService] bound to this endpoint, or [code]null[/code].
var service: ChatAuthority
## Client-side [ChatClient] bound to this endpoint, or [code]null[/code].
var client: ChatClient

## Returns the shared channel under the scene root, creating it (deferred) if needed. Returns [code]null[/code] if [param host] is invalid or outside the tree.
static func ensure(host: Node) -> ChatChannel:
	if not is_instance_valid(host) or not host.is_inside_tree(): return null
	var existing := host.get_tree().root.get_node_or_null(NodePath(NODE_NAME))
	if existing != null: return existing as ChatChannel
	if is_instance_valid(_pending) and not _pending.is_queued_for_deletion(): return _pending
	_pending = ChatChannel.new()
	_pending.name = NODE_NAME
	host.get_tree().root.add_child.call_deferred(_pending)
	return _pending

## Returns true when a real multiplayer peer is connected.
func connected() -> bool:
	return is_inside_tree() and multiplayer.multiplayer_peer != null and not multiplayer.multiplayer_peer is OfflineMultiplayerPeer \
		and multiplayer.multiplayer_peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED

## Client side. Asks the server to subscribe this peer with activation [param token]. Does nothing when not connected or on the server.
func subscribe(token: String) -> void:
	if connected() and not multiplayer.is_server(): _subscribe.rpc_id(1, token)

## Client side. Sends one chat command to the server; arguments mirror [method ChatService.receive]. Does nothing when not connected or on the server.
func send(token: String, lease: String, serial: int, scope: int, target: String, epoch: int, text: String) -> void:
	if connected() and not multiplayer.is_server(): _request.rpc_id(1, token, lease, serial, scope, target, epoch, text)

## Client side. Asks the server for one history page of [param scope] older than the cursor [param before], at most [param limit] messages. Arguments otherwise mirror [method send]; does nothing when not connected or on the server.
func fetch_history(token: String, lease: String, serial: int, scope: int, target: String, epoch: int, before: String, limit: int) -> void:
	if connected() and not multiplayer.is_server(): _history_request.rpc_id(1, token, lease, serial, scope, target, epoch, before, limit)

## Server side. Sends [param value] to [param peer] for subscription [param token], if the peer is connected.
func publish(peer: int, token: String, value: Dictionary) -> void:
	if connected() and peer in multiplayer.get_peers(): _receive.rpc_id(peer, token, value)

@rpc("any_peer", "call_remote", "reliable")
func _subscribe(token: String) -> void:
	if not multiplayer.is_server() or not ChatScope.identifier(token): return
	if is_instance_valid(service): service.subscribe(multiplayer.get_remote_sender_id(), token)
	else: publish(multiplayer.get_remote_sender_id(), token, {"schema": 1, "unsupported": true})

@rpc("any_peer", "call_remote", "reliable")
func _request(token: String, lease: String, serial: int, scope: int, target: String, epoch: int, text: String) -> void:
	if not multiplayer.is_server() or not is_instance_valid(service) or not ChatScope.identifier(token) \
			or not ChatScope.identifier(lease) or not ChatScope.identifier(target) or not ChatScope.valid(scope) \
			or serial < 1 or serial > 1000000000 or epoch < 0 or text.to_utf8_buffer().size() > ChatScope.MAX_TEXT_BYTES: return
	service.receive(multiplayer.get_remote_sender_id(), token, lease, serial, scope, target, epoch, text)

@rpc("any_peer", "call_remote", "reliable")
func _history_request(token: String, lease: String, serial: int, scope: int, target: String, epoch: int, before: String, limit: int) -> void:
	if not multiplayer.is_server() or not is_instance_valid(service) or not ChatScope.identifier(token) \
			or not ChatScope.identifier(lease) or not ChatScope.identifier(target) or not scope in ChatScope.PLAYER_SCOPES \
			or serial < 1 or serial > 1000000000 or epoch < 0 or limit < 1 or limit > ChatScope.HISTORY_LIMIT \
			or (not before.is_empty() and not ChatScope.cursor_valid(before)): return
	service.fetch_history(multiplayer.get_remote_sender_id(), token, lease, serial, scope, target, epoch, before, limit)

@rpc("authority", "call_remote", "reliable")
func _receive(token: String, value: Dictionary) -> void:
	if is_instance_valid(client): client.accept(token, value)

func _exit_tree() -> void:
	service = null
	client = null
	if _pending == self: _pending = null
