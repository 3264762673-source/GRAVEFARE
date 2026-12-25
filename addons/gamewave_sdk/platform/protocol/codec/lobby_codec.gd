extends "res://addons/gamewave_sdk/platform/contracts/lobby/lobby_contract.gd"

const Fields := preload("res://addons/gamewave_sdk/platform/contracts/common/wire_fields.gd")

# Only profile reads, lobby_restore, and playtest socket-ticket rejections
# carry these package-retirement proofs. An ordinary missing shard must still
# be eligible for same-region placement.
static func profile_result(result: SdkDataResult, lobby_restore := false) -> SdkDataResult:
	# Both transports can fall back to a server message as the error code.
	# Reserve this SDK decision for structured service responses below.
	if result.error != null and result.error.code == "CLIENT_RELAUNCH_REQUIRED":
		var invalid := result.copy()
		invalid.error.code = "MULTIPLAYER_RESPONSE_INVALID"
		return invalid
	var playtest := playtest_version_changed_result(result, lobby_restore)
	if playtest != result:
		return playtest
	if result.status_code != 404 or result.error == null or result.error.code != "NOT_FOUND":
		return result
	var context: Variant = result.error.details.get("context")
	if not context is Dictionary: return result
	var reason: Variant = context.get("reason") if lobby_restore else result.error.details.get("reason")
	var resolution: Variant = context.get("resolution")
	if not reason is String or reason != "NOT_FOUND" or not resolution is String or resolution != "CLIENT_RELAUNCH_REQUIRED":
		return result
	return _confirmed_relaunch_result(result)

static func playtest_version_changed_result(result: SdkDataResult, lobby_restore := false) -> SdkDataResult:
	if result.error != null and result.error.code == "CLIENT_RELAUNCH_REQUIRED":
		var invalid := result.copy()
		invalid.error.code = "MULTIPLAYER_RESPONSE_INVALID"
		return invalid
	if result.status_code != 409 or result.error == null or result.error.code != "PLAYTEST_VERSION_CHANGED":
		return result
	var reason: Variant = null
	if lobby_restore:
		var context: Variant = result.error.details.get("context")
		if not context is Dictionary: return result
		reason = context.get("reason")
	else:
		reason = result.error.details.get("reason")
	if not reason is String or reason != "PLAYTEST_VERSION_CHANGED":
		return result
	return _confirmed_relaunch_result(result)

static func _confirmed_relaunch_result(result: SdkDataResult) -> SdkDataResult:
	var failure := result.copy()
	failure.error.code = "CLIENT_RELAUNCH_REQUIRED"
	failure.error.retryable = false
	failure.error._client_relaunch_confirmed = true
	return failure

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
