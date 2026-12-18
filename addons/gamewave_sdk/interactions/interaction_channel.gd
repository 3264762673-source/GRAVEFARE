## Internal resident endpoint. Public callers use GameSession.interactions.
class_name InteractionChannel
extends Node

const VERSION := 1
const NODE_NAME := "GameWaveInteractions"
static var _pending: InteractionChannel
var service: InteractionAuthority
var client: InteractionClient

static func ensure(host: Node) -> InteractionChannel:
	if not is_instance_valid(host) or not host.is_inside_tree(): return null
	var existing := host.get_tree().root.get_node_or_null(NodePath(NODE_NAME))
	if existing != null: return existing as InteractionChannel
	if is_instance_valid(_pending) and not _pending.is_queued_for_deletion(): return _pending
	_pending = InteractionChannel.new()
	_pending.name = NODE_NAME
	host.get_tree().root.add_child.call_deferred(_pending)
	return _pending

func connected() -> bool:
	return is_inside_tree() and multiplayer.multiplayer_peer != null and not multiplayer.multiplayer_peer is OfflineMultiplayerPeer \
		and multiplayer.multiplayer_peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED

func hello(token: String, generation: int, ready: bool) -> void:
	if connected() and not multiplayer.is_server(): _hello.rpc_id(1, VERSION, token, generation, ready)

func send(token: String, lease: String, serial: int, offer: Dictionary) -> void:
	if connected() and not multiplayer.is_server(): _request.rpc_id(1, token, lease, serial, offer)

func publish(peer: int, token: String, value: Dictionary) -> void:
	if connected() and peer in multiplayer.get_peers(): _receive.rpc_id(peer, token, value)

@rpc("any_peer", "call_remote", "reliable")
func _hello(version: int, token: String, generation: int, ready: bool) -> void:
	if not multiplayer.is_server() or token.is_empty() or token.length() > 128: return
	var peer := multiplayer.get_remote_sender_id()
	if version != VERSION or not is_instance_valid(service):
		publish(peer, token, {"kind": "unsupported", "version": VERSION})
	else: service.subscribe(peer, token, generation, ready)

@rpc("any_peer", "call_remote", "reliable")
func _request(token: String, lease: String, serial: int, offer: Dictionary) -> void:
	if not multiplayer.is_server() or not is_instance_valid(service) or token.length() > 128 or lease.length() > 128 \
		or serial < 1 or serial > 1000000000 or not InteractionOffer._bounded(offer): return
	service.receive(multiplayer.get_remote_sender_id(), token, lease, serial, offer)

@rpc("authority", "call_remote", "reliable")
func _receive(token: String, value: Dictionary) -> void:
	if not multiplayer.is_server() and multiplayer.get_remote_sender_id() == 1 and is_instance_valid(client) \
		and InteractionOffer._bounded(value): client.accept(token, value)

func _exit_tree() -> void:
	service = null
	client = null
	if _pending == self: _pending = null
