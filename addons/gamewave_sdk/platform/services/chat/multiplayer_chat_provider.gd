extends RefCounted

signal chat_message_received(message: Dictionary)
const RECENT_MESSAGE_LIMIT := 256
var _protocol: RefCounted
var _channels: Dictionary = {}
var _recent_ids: Dictionary = {}

func _init(protocol: RefCounted) -> void:
	_protocol = protocol
	_protocol.chat_received.connect(_receive)

func reset() -> void:
	_channels.clear()
	_recent_ids.clear()

func leave_room(room_id: String) -> void:
	_channels.erase(_room_key(room_id))

func join_chat(room_id: String, options: Dictionary = {}) -> SdkDataResult:
	return await _join_target(_room_key(room_id), _room_channel(room_id), options)

func join_lobby_chat(game_id: String, options: Dictionary = {}) -> SdkDataResult:
	return await _join_target(_lobby_key(game_id), _lobby_channel(game_id), options)

func send_chat(room_id: String, content: Dictionary) -> SdkDataResult:
	var key := _room_key(room_id)
	if str(_channels.get(key, "")) == "":
		var joined: SdkDataResult = await join_chat(room_id)
		if not joined.ok:
			return joined
	return await _protocol.send_chat(str(_channels.get(key, "")), content)

func send_lobby_chat(game_id: String, content: Dictionary) -> SdkDataResult:
	var key := _lobby_key(game_id)
	if str(_channels.get(key, "")) == "":
		var joined: SdkDataResult = await join_lobby_chat(game_id)
		if not joined.ok:
			return joined
	return await _protocol.send_chat(str(_channels.get(key, "")), content)

func list_chat_history(room_id: String, options: Dictionary = {}) -> SdkDataResult:
	var channel_id := str(_channels.get(_room_key(room_id), options.get("channel_id", "")))
	return await _protocol.list_chat_history(channel_id if channel_id != "" else _room_channel(room_id), options)

func list_lobby_chat_history(game_id: String, options: Dictionary = {}) -> SdkDataResult:
	var channel_id := str(_channels.get(_lobby_key(game_id), options.get("channel_id", "")))
	return await _protocol.list_chat_history(channel_id if channel_id != "" else _lobby_channel(game_id), options)

func _receive(message: Dictionary) -> void:
	var message_id := str(message.get("message_id", ""))
	if message_id != "":
		if _recent_ids.has(message_id):
			return
		_recent_ids[message_id] = true
		if _recent_ids.size() > RECENT_MESSAGE_LIMIT:
			_recent_ids.erase(_recent_ids.keys()[0])
	chat_message_received.emit(message)

func _join_target(key: String, fallback_channel: String, options: Dictionary) -> SdkDataResult:
	var channel_id := str(options.get("channel_id", options.get("target", "")))
	if channel_id == "":
		channel_id = fallback_channel
	var result: SdkDataResult = await _protocol.join_chat(channel_id, int(options.get("channel_type", 1)))
	if result.ok:
		_channels[key] = str(result.data.get("channel", {}).get("channel_id", channel_id))
	return result

func _room_channel(room_id: String) -> String:
	return "forest-chat-" + room_id.sha256_text().substr(0, 32)

func _lobby_channel(game_id: String) -> String:
	return "game-chat-" + game_id

func _room_key(room_id: String) -> String:
	return "room:%s" % room_id

func _lobby_key(game_id: String) -> String:
	return "game:%s" % game_id
