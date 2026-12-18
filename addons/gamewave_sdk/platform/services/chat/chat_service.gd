extends RefCounted

const Requests := preload("res://addons/gamewave_sdk/platform/services/common/provider_requests.gd")
const Result := preload("res://addons/gamewave_sdk/platform/contracts/common/sdk_data_result.gd")
const MESSAGE_LIMIT := 256
signal chat_message_received(message: Dictionary)
signal channel_changed(channel: Dictionary)
signal _history_reconciled()
var game_id := ""
var room_id := ""
var current_channel: Dictionary = {}
var messages: Array = []
var _requests := Requests.new()
var _message_ids: Dictionary = {}
var _scope := ""
var _scope_id := ""
var _channel_generation := 0

func _init(provider: Variant = null) -> void:
	set_provider(provider)

func set_provider(provider: Variant) -> void:
	var old: Variant = _requests.provider
	if old == provider:
		return
	if is_instance_valid(old) and old.has_signal("chat_message_received") and old.chat_message_received.is_connected(_receive):
		old.chat_message_received.disconnect(_receive)
	_requests.configure(provider)
	reset()
	if is_instance_valid(provider) and provider.has_signal("chat_message_received"):
		provider.chat_message_received.connect(_receive)

func set_room(value: String) -> void:
	if room_id != value:
		reset()
		room_id = value

func set_game(value: String) -> void:
	if game_id != value:
		reset()
		game_id = value

func reset() -> void:
	_begin_channel_change()
	room_id = ""
	channel_changed.emit(current_channel)

func cancel_pending() -> void:
	_requests.cancel()

func _begin_channel_change() -> int:
	_channel_generation += 1
	cancel_pending()
	_scope = ""
	_scope_id = ""
	current_channel = {}
	messages.clear()
	_message_ids.clear()
	return _channel_generation

func join_chat(options: Dictionary = {}) -> SdkDataResult:
	if room_id == "":
		return Result.failure("ROOM_NOT_READY", "Create or join a room first")
	return await _join_channel("room", room_id, options)

func join_lobby_chat(next_game_id: String = "", options: Dictionary = {}) -> SdkDataResult:
	var target_game := next_game_id if next_game_id != "" else game_id
	if target_game == "":
		return Result.failure("GAME_NOT_READY", "Configure game_id first")
	game_id = target_game
	return await _join_channel("lobby", target_game, options)

func _join_channel(scope: String, id: String, options: Dictionary) -> SdkDataResult:
	var generation := _begin_channel_change()
	var result: SdkDataResult = await _requests.invoke("join_chat" if scope == "room" else "join_lobby_chat", [id, options])
	if generation != _channel_generation:
		return Result.failure("CONNECTION_CANCELLED", "Channel switch was cancelled", 409)
	if result.ok:
		_scope = scope
		_scope_id = id
		var data: Dictionary = result.data
		current_channel = data.get("channel", data.get("channel_snapshot", data)).duplicate(true)
		channel_changed.emit(current_channel)
	return result

func send_chat(content: Dictionary) -> SdkDataResult:
	if _scope == "lobby" or room_id == "":
		if game_id == "":
			return Result.failure("GAME_NOT_READY", "Configure game_id first")
		return await _requests.invoke("send_lobby_chat", [game_id, content])
	if room_id == "":
		return Result.failure("ROOM_NOT_READY", "Create or join a room first")
	return await _requests.invoke("send_chat", [room_id, content])

func list_chat_history(options: Dictionary = {}) -> SdkDataResult:
	var generation := _channel_generation
	var result := await _read_history(options)
	if generation != _channel_generation:
		return Result.failure("CONNECTION_CANCELLED", "Channel history request was cancelled", 409)
	if result.ok:
		for message in result.data.get("messages", []):
			if message is Dictionary:
				_record(message)
	return result

## Reads the current scope. GAME_NOT_READY indicates a missing game binding.
func _read_history(options: Dictionary) -> SdkDataResult:
	if _scope == "lobby":
		if game_id == "":
			return Result.failure("GAME_NOT_READY", "Configure game_id first")
		return await _requests.invoke("list_lobby_chat_history", [game_id, options])
	if room_id == "":
		return Result.failure("ROOM_NOT_READY", "Create or join a room first")
	return await _requests.invoke("list_chat_history", [room_id, options])

func _history_anchor() -> Dictionary:
	var last_id := "" if messages.is_empty() else str(messages.back().get("message_id", ""))
	return {"generation": _channel_generation, "last_id": last_id}

func _restore_control_history(channel_id: String, anchor: Dictionary, control_current: Callable) -> void:
	var channel_current := func() -> bool:
		return control_current.call() and _channel_generation == anchor.generation and current_channel.get("channel_id") == channel_id
	if not channel_current.call():
		return
	var options := {"channel_id": channel_id, "limit": 100, "_recovery_history_current": channel_current}
	var history := await _read_history(options)
	if not history.ok and channel_current.call():
		var retryable := history.status_code in [408, 500, 502, 503, 504] or (
			history.status_code == 0 and history.error != null and history.error.code == "HTTP_REQUEST_FAILED"
		)
		var tree := Engine.get_main_loop() as SceneTree
		if retryable and tree != null:
			await tree.create_timer(0.5, true, false, true).timeout
			if not channel_current.call():
				return
			history = await _read_history(options)
	if not channel_current.call() or not history.ok:
		return
	var split := 0
	if anchor.last_id != "":
		for index in range(messages.size()):
			if messages[index].get("message_id") == anchor.last_id:
				split = index + 1
				break
	var original_ids := _message_ids.duplicate()
	var historical: Array = []
	for message in history.data.get("messages", []):
		if not message is Dictionary or message.get("channel_id") != channel_id or str(message.get("message_id", "")).is_empty():
			continue
		if split > 0 and message.get("message_id") == anchor.last_id:
			historical.clear()
			continue
		historical.append(message)
	if historical.is_empty():
		return
	# Keep the cached prefix and catch up after its last ID when the history
	# read includes it. Then append live messages, deduplicating any overlap.
	var merged := messages.slice(0, split) + historical + messages.slice(split)
	messages = []
	_message_ids.clear()
	for message in merged:
		_record(message)
	var published := messages.duplicate()
	for message in published:
		if not channel_current.call():
			return
		if not original_ids.has(str(message.get("message_id", ""))):
			chat_message_received.emit(message)
	if channel_current.call():
		_history_reconciled.emit()

func _receive(value: Dictionary) -> void:
	if _scope == "" or _scope_id == "":
		return
	var message := value.duplicate(true)
	var channel_id := str(current_channel.get("channel_id", ""))
	var message_channel := str(message.get("channel_id", ""))
	if channel_id != "" and message_channel != "" and message_channel != channel_id:
		return
	if _record(message):
		chat_message_received.emit(message)

func _record(message: Dictionary) -> bool:
	var id := str(message.get("message_id", ""))
	if id != "" and _message_ids.has(id):
		return false
	if id != "":
		_message_ids[id] = true
	messages.append(message.duplicate(true))
	if messages.size() > MESSAGE_LIMIT:
		var removed: Dictionary = messages.pop_front()
		_message_ids.erase(str(removed.get("message_id", "")))
	return true
