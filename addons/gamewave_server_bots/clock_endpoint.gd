extends Node
## The endpoint shares the authoritative process clock; no client clock loop.
func announce() -> void:
	_submit_sync_success.rpc()

@rpc("any_peer", "reliable", "call_local")
func _submit_sync_success() -> void:
	pass
