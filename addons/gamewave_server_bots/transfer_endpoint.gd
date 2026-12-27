extends Node
@rpc("any_peer", "call_remote", "reliable")
func _transfer_ready(_epoch: int) -> void: pass
@rpc("any_peer", "call_remote", "reliable")
func _transfer_fail(_epoch: int, _reason: String) -> void: pass
@rpc("authority", "call_remote", "reliable")
func _transfer_begin(epoch: int, _map_name: String, _map_epoch: int) -> void:
	get_parent().get_parent().prepare_transfer()
	_transfer_ready.rpc_id(1, epoch)
@rpc("authority", "call_remote", "reliable")
func _transfer_completed(epoch: int) -> void:
	get_parent().get_parent().transfer_epoch = epoch
