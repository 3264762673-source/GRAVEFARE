extends "res://addons/gamewave_sdk/platform/contracts/lobby/lobby_contract.gd"

const Fields := preload("res://addons/gamewave_sdk/platform/contracts/common/wire_fields.gd")

static func normalize_room(data: Dictionary) -> Dictionary:
	var metadata: Variant = data.get("metadata", {})
	if not (metadata is Dictionary):
		metadata = {}
	if metadata.is_empty() and data.has("label"):
		var parsed_label: Variant = JSON.parse_string(str(data.get("label", "")))
		if parsed_label is Dictionary:
			metadata = parsed_label
	var members := _normalize_members(data.get("members", data.get("presences", [])))
	var room_id := str(data.get("room_id", data.get("match_id", data.get("id", ""))))
	var name := str(data.get("name", data.get("label", room_id)))
	var phase := str(data.get("phase", data.get("status", ROOM_STATUS_OPEN)))
	var release := _dictionary_value(data.get("release", {}))
	var room := {
		"room_id": room_id,
		"match_id": str(data.get("match_id", room_id)),
		"name": name,
		"status": phase,
		"phase": phase,
		"revision": int(data.get("revision", 0)),
		"game_id": str(data.get("game_id", release.get("game_id", metadata.get("game_id", "")))),
		"release_id": str(data.get("release_id", release.get("release_id", metadata.get("release_id", "")))),
		"game_session_id": str(data.get("game_session_id", data.get("launch_id", ""))),
		"host_user_id": str(data.get("host_user_id", data.get("host_player_id", ""))),
		"can_start": bool(data.get("can_start", false)),
		"size": int(data.get("size", data.get("player_count", members.size()))),
		"max_size": int(data.get("max_size", data.get("max_players", 0))),
		"members": members,
		"metadata": metadata.duplicate(true),
		"raw": data.duplicate(true),
	}
	var minimum: Variant = release.get("min_players", data.get("min_players"))
	if Fields.unsigned(minimum, 1) and int(minimum) <= int(room.max_size):
		room["min_players"] = int(minimum)
	return room


static func normalize_party(data: Dictionary) -> Dictionary:
	var members := _normalize_members(data.get("members", data.get("presences", [])))
	return {
		"party_id": str(data.get("party_id", "")),
		"revision": int(data.get("revision", 0)),
		"open": bool(data.get("open", true)),
		"max_size": int(data.get("max_size", data.get("max_players", 0))),
		"members": members,
		"leader": data.get("leader", {}),
		"raw": data.duplicate(true),
	}

static func normalize_chat_message(data: Dictionary) -> Dictionary:
	var content: Variant = data.get("content", {})
	if content is String:
		var parsed: Variant = JSON.parse_string(content)
		if parsed is Dictionary:
			content = parsed
	if not (content is Dictionary):
		content = {"text": str(content)}
	return {
		"message_id": str(data.get("message_id", "")),
		"channel_id": str(data.get("channel_id", "")),
		"sender_id": str(data.get("sender_id", data.get("user_id", ""))),
		"username": str(data.get("username", "")),
		"content": content.duplicate(true),
		"created_at": str(data.get("create_time", data.get("created_at", ""))),
		"raw": data.duplicate(true),
	}

static func _normalize_members(value: Variant) -> Array:
	var output: Array = []
	if value is Array:
		for member in value:
			output.append(member)
	elif value is Dictionary:
		for key in value.keys():
			output.append(value[key])
	return output

static func _dictionary_value(value: Variant) -> Dictionary:
	if value is Dictionary:
		return value
	return {}
