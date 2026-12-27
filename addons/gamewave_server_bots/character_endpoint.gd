extends Node
## Protocol-only owner: content lives on the authoritative server.
func request_state(peer: int, generation: int, period: int) -> void:
	_request.rpc_id(1,peer,generation,period)

@rpc("any_peer", "call_remote", "reliable")
func _entry_ready(_generation: int, _period: int, _epoch: int, _key: String, _fallback: bool) -> void:
	pass
@rpc("any_peer", "call_remote", "reliable")
func _request(_peer: int, _generation: int, _period: int) -> void:
	pass
@rpc("authority", "call_remote", "reliable")
func _receive(peer: int, state: Dictionary) -> void:
	var endpoint := get_parent().get_parent()
	if peer != endpoint.peer_id or state.get("profile_status") != "ready": return
	endpoint.entry_ready = state.get("entry_phase") == 1
	if endpoint.entry_ready: return
	var description := CharacterDescription.from_wire(state.get("description"))
	if description == null: return
	var key := JSON.stringify(description.to_wire(false)).sha256_text()
	_entry_ready.rpc_id(1, int(state.generation), int(state.period), int(state.map_epoch), key, false)
