class_name WorldTransferChannel
extends Node

## Stable SDK RPC path; the offered ID is observed through authenticated MPS
## status before any client changes connection. A client ACK is only readiness
## evidence and is bound again to the admitted Visit on the authoritative side.
signal offered(transfer_id: String)
signal scene_ready(peer_id: int, transfer_id: String, visit_id: String)
signal entry_preparing(transfer_id: String, visit_id: String)
signal arrival_confirmed(transfer_id: String, visit_id: String)
const NODE_NAME := "GameWaveWorldTransfer"
static var _pending: WorldTransferChannel

static func ensure(host: Node) -> WorldTransferChannel:
	if not is_instance_valid(host) or not host.is_inside_tree(): return null
	var existing := host.get_tree().root.get_node_or_null(NodePath(NODE_NAME))
	if existing != null: return existing as WorldTransferChannel
	if is_instance_valid(_pending) and not _pending.is_queued_for_deletion(): return _pending
	_pending = WorldTransferChannel.new()
	_pending.name = NODE_NAME
	host.get_tree().root.add_child.call_deferred(_pending)
	return _pending

func offer(peer_id: int, transfer_id: String) -> void:
	if multiplayer.is_server() and peer_id in multiplayer.get_peers():
		_offer.rpc_id(peer_id, transfer_id)

func confirm_scene(transfer_id: String, visit_id: String) -> void:
	if not multiplayer.is_server() and not transfer_id.is_empty() and not visit_id.is_empty():
		_scene_ready.rpc_id(1, transfer_id, visit_id)

func prepare_entry(peer_id: int, transfer_id: String, visit_id: String) -> void:
	if multiplayer.is_server() and peer_id in multiplayer.get_peers(): _entry_preparing.rpc_id(peer_id, transfer_id, visit_id)

func confirm_arrival(peer_id: int, transfer_id: String, visit_id: String) -> void:
	if multiplayer.is_server() and peer_id in multiplayer.get_peers(): _arrival_confirmed.rpc_id(peer_id, transfer_id, visit_id)

@rpc("authority", "call_remote", "reliable")
func _offer(transfer_id: String) -> void:
	if not multiplayer.is_server() and transfer_id.length() in range(1, 129):
		offered.emit(transfer_id)

@rpc("authority", "call_remote", "reliable")
func _entry_preparing(transfer_id: String, visit_id: String) -> void:
	if not multiplayer.is_server() and transfer_id.length() in range(1, 129) and visit_id.length() in range(1, 129): entry_preparing.emit(transfer_id, visit_id)

@rpc("authority", "call_remote", "reliable")
func _arrival_confirmed(transfer_id: String, visit_id: String) -> void:
	if not multiplayer.is_server() and transfer_id.length() in range(1, 129) and visit_id.length() in range(1, 129): arrival_confirmed.emit(transfer_id, visit_id)

@rpc("any_peer", "call_remote", "reliable")
func _scene_ready(transfer_id: String, visit_id: String) -> void:
	if multiplayer.is_server() and transfer_id.length() in range(1, 129) and visit_id.length() in range(1, 129):
		scene_ready.emit(multiplayer.get_remote_sender_id(), transfer_id, visit_id)

func _exit_tree() -> void:
	if _pending == self: _pending = null
