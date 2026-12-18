extends SceneTree

var demo: Node
var _control := ""
var _last_command := 0
var _last_result := {}
var _map := ""
var _ready_run := ""
var _returns := 0
var _arrivals: Dictionary[String, int] = {}
var _timer := 0.0
var _busy := false
var _chat_seen: Array[String] = []
var _characters: Dictionary[int, Node] = {}
func _initialize() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--control="): _control = arg.get_slice("=", 1)
	_start.call_deferred()
func _start() -> void:
	demo = load("res://examples/dedicated_rooms/Main.tscn" if "--dedicated-rooms" in OS.get_cmdline_user_args() else "res://examples/team_match/Main.tscn" if "--team-match" in OS.get_cmdline_user_args() else "res://examples/rooms/Main.tscn").instantiate()
	root.add_child(demo)
	if demo.server != null and "--room-faults" in OS.get_cmdline_user_args():
		demo.server._room_rules.game_scene = load("res://tests/RoomFaultGame.tscn")
		for argument: String in OS.get_cmdline_user_args():
			if argument.begins_with("--max-rooms="): demo.server._room_rules.max_rooms = int(argument.get_slice("=", 1))
	if demo.session != null:
		demo.session.chat.message_received.connect(func(message: ChatMessage) -> void: _chat_seen.append(message.text))
		demo.session.transfer_completed.connect(func(map_name: String) -> void:
			_map = map_name
			if map_name.begins_with("room_"): _arrivals[map_name] = int(_arrivals.get(map_name, 0)) + 1)
		demo.session.player_added.connect(func(peer: int, actor: Node) -> void: _characters[peer] = actor)
		demo.session.player_removed.connect(func(peer: int) -> void: _characters.erase(peer))
		demo.session.rooms.run_ready.connect(func(run: RoomRunView) -> void: _ready_run = run.id)
		demo.session.rooms.return_completed.connect(func(result: RoomResult) -> void:
			if result.ok: _returns += 1
			_ready_run = "")
func _process(delta: float) -> bool:
	_timer += delta
	if demo == null or _timer < 0.1: return false
	_timer = 0.0
	if not _control.is_empty() and FileAccess.file_exists(_control) and not _busy:
		var command: Variant = JSON.parse_string(FileAccess.get_file_as_string(_control))
		if command is Dictionary and command.get("id", 0) > _last_command:
			_last_command = int(command.id)
			_dispatch(command)
	var session: GameSession = demo.session
	if session == null:
		if demo.server != null:
			var runs: Array = demo.server.rooms._runs.values()
			print("ROOM_SAMPLE " + JSON.stringify({"server": true, "admitted": demo.server._runtime.joined_players().size(), "subscriptions": demo.server.rooms._subscriptions.keys(), "runs": runs.size(), "rooms": demo.server.rooms._rooms.size(), "queued": demo.server.rooms._queued.size(), "run": runs[0].view().to_wire() if not runs.is_empty() else null, "result": _last_result}))
		return false
	var room := session.rooms.current
	var run := session.rooms.current_run
	var positions := {}
	for peer: int in _characters:
		if is_instance_valid(_characters[peer]): positions[str(peer)] = [_characters[peer].position.x, _characters[peer].position.y]
	print("ROOM_SAMPLE " + JSON.stringify({"state": session.state(), "error": session.error().code if session.error() != null else "", "error_message": session.error().message() if session.error() != null else "", "session_object": session.get_instance_id(), "session_id": session.context().session_id if session.context() != null else "", "instance": session.rooms._instance,
		"room": room.to_wire() if room != null else null, "run": run.to_wire() if run != null else null,
		"map": _map, "ready_run": _ready_run, "returns": _returns, "result": _last_result,
		"arrivals": _arrivals, "ticket": session.matchmaking.ticket_id, "member": session.rooms.member_id, "positions": positions, "count": session.online_count, "chat_seen": _chat_seen, "chat_scopes": [session.chat.available(ChatScope.SERVER), session.chat.available(ChatScope.ROOM), session.chat.available(ChatScope.RUN)], "run_history": session.chat.history(ChatScope.RUN).size()}))
	return false
func _dispatch(command: Dictionary) -> void:
	_busy = true
	if demo.session != null and command.get("verb") == "chat":
		var chat_result: ChatResult = await demo.session.chat.send(int(command.scope), str(command.text))
		_last_result = chat_result.to_wire()
		_last_result["id"] = _last_command
		_busy = false
		return
	var result: RoomResult
	if demo.server != null and command.get("verb") == "close":
		result = demo.server.rooms.close(str(command.room))
	elif demo.server != null and command.get("verb") == "return-first":
		var runs: Array = demo.server.rooms._runs.values()
		if not runs.is_empty() and not runs[0].players().is_empty():
			result = demo.server.rooms.return_player(runs[0].players()[0], runs[0].id)
	elif demo.server != null and command.get("verb") == "match-condition":
		demo.server._room_rules.matchmaking.blocked = bool(command.get("blocked", false))
		result = RoomResult.success()
	elif demo.session != null:
		result = await _client_command(command)
	if result != null:
		_last_result = result.to_wire()
		_last_result["id"] = _last_command
	_busy = false

func _client_command(command: Dictionary) -> RoomResult:
	var result: RoomResult
	match command.get("verb"):
		"walk":
			var event := InputEventKey.new()
			event.physical_keycode = KEY_RIGHT
			event.keycode = KEY_RIGHT
			event.pressed = bool(command.get("pressed", true))
			Input.parse_input_event(event)
			result = RoomResult.success()
		"create":
			var spec := RoomSpec.new(demo.mode, int(command.get("capacity", 2)))
			spec.data = command.get("data", {})
			result = await demo.session.rooms.create(spec)
		"join": result = await demo.session.rooms.join(str(command.room))
		"list": result = await demo.session.rooms.list()
		"ready": result = await demo.session.rooms.set_ready(bool(command.get("ready", true)))
		"start": result = await demo.session.rooms.request_start()
		"leave": result = await demo.session.rooms.leave()
		"enqueue":
			var target_map_id := str(command.get("target_map_id", ""))
			result = await demo.session.matchmaking.enqueue(demo.mode, target_map_id)
		"cancel": result = await demo.session.matchmaking.cancel(demo.session.matchmaking.ticket_id)
	return result
