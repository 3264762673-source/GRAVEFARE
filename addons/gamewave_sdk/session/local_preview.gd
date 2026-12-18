extends Node

var _room: String

func _init(room: String) -> void:
	_room = room

func ready_event() -> void:
	print("GAME_PREVIEW_EVENT " + JSON.stringify({"event": "ready", "room_id": _room}))

func player_event(player: PlatformPlayer, event: String) -> void:
	var generation := player.client_instance_id.trim_prefix("preview-client-")
	if generation == player.client_instance_id or not generation.is_valid_int() or not player.user_id.is_valid_int():
		return
	print("GAME_PREVIEW_EVENT " + JSON.stringify({"event": event, "room_id": _room,
		"player": player.user_id.to_int(), "peer": player.peer_id, "client_generation": generation.to_int()}))
