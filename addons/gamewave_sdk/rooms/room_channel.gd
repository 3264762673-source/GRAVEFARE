## Resident RPC endpoint for Pod-local rooms (client and server). Admission and room state belong to the bound service.
## SDK plumbing: games use [RoomClient] and [RoomService].
class_name RoomChannel
extends Node

## Name of the resident node under the scene root that carries the room RPCs.
const NODE_NAME := "GameWaveRooms"
static var _pending: RoomChannel
## Server-side [RoomService] bound to this endpoint, or [code]null[/code].
var service: Node
## Client-side [RoomClient] bound to this endpoint, or [code]null[/code].
var client: Node

## Returns the shared channel under the scene root, creating it (deferred) if needed. Returns [code]null[/code] if [param host] is [code]null[/code] or outside the tree.
static func ensure(host: Node) -> RoomChannel:
	if host == null or not host.is_inside_tree(): return null
	var existing := host.get_tree().root.get_node_or_null(NodePath(NODE_NAME))
	if existing != null: return existing as RoomChannel
	if is_instance_valid(_pending) and not _pending.is_queued_for_deletion(): return _pending
	_pending = RoomChannel.new()
	_pending.name = NODE_NAME
	host.get_tree().root.add_child.call_deferred(_pending)
	return _pending

## Client side. Sends one room command to the server. Does nothing when not connected.
func send(token: String, command_id: String, instance: String, revision: int, verb: String, data: Dictionary) -> void:
	if _connected(): _request.rpc_id(1, token, command_id, instance, revision, verb, data)

## Server side. Sends [param value] to [param peer] for subscription [param token], if the peer is connected.
func publish(peer: int, token: String, value: Dictionary) -> void:
	if _connected() and peer in multiplayer.get_peers(): _receive.rpc_id(peer, token, value)

func _connected() -> bool:
	return is_inside_tree() and multiplayer.multiplayer_peer != null and not multiplayer.multiplayer_peer is OfflineMultiplayerPeer \
		and multiplayer.multiplayer_peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED

@rpc("any_peer", "call_remote", "reliable")
func _request(token: String, command_id: String, instance: String, revision: int, verb: String, data: Dictionary) -> void:
	if not multiplayer.is_server() or not RoomWire.identifier(token) or not RoomWire.identifier(command_id) \
			or verb.length() > 32 or not RoomWire.safe(data): return
	var sender := multiplayer.get_remote_sender_id()
	if not is_instance_valid(service):
		publish(sender, token, {"schema": 1, "unsupported": true})
		return
	service.receive(sender, token, command_id, instance, revision, verb, data)

@rpc("authority", "call_remote", "reliable")
func _receive(token: String, value: Dictionary) -> void:
	if is_instance_valid(client): client.accept(token, value)

func _exit_tree() -> void:
	service = null
	client = null
	if _pending == self: _pending = null
