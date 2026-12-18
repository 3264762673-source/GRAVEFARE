extends Node

var demo: Node
var _moved := false
var _chat_seen: Array[String] = []
var _history_seeded := false
func _ready() -> void:
	demo = load("res://examples/rooms/Main.tscn").instantiate()
	add_child(demo)
	if demo.session != null:
		demo.session.chat.message_received.connect(func(message: ChatMessage) -> void:
			_chat_seen.append(message.text)
			print("CHAT_BROWSER_RECEIVED " + message.text))
		demo.session.on_ready.connect(func(_context: GameSessionContext) -> void:
			var result: RoomResult = await demo.session.matchmaking.enqueue("coop")
			if not result.ok: push_error(result.error.code)
			else: print("ROOM_BROWSER_QUEUED"))
		demo.session.rooms.run_ready.connect(func(_run: RoomRunView) -> void:
			print("ROOM_BROWSER_STARTED")
			_exercise_chat())
		demo.session.rooms.return_completed.connect(func(result: RoomResult) -> void:
			if result.ok:
				print("ROOM_BROWSER_RETURNED")
				_verify_chat()
			else: push_error(result.error.code))
func _process(_delta: float) -> void:
	if demo.server == null or _moved: return
	for peer: int in multiplayer.get_peers():
		var player: GamePlayer = demo.server.player_for_peer(peer)
		if player == null: continue
		var actor: Node = demo.server.character(player)
		if actor != null and demo.server.map_of(player).begins_with("room_") and actor.position.x > 170:
			_moved = true
			print("ROOM_BROWSER_AUTHORITATIVE_MOVEMENT")
		if actor != null and demo.server.map_of(player).begins_with("room_") and not _history_seeded:
			_history_seeded = true
			_seed_history(player)

func _seed_history(player: GamePlayer) -> void:
	for index in 100:
		var result: ChatResult = await demo.server.chat.announce(ChatScope.ROOM, "History-%03d" % index, player)
		if not result.ok:
			push_error("CHAT_BROWSER_HISTORY_SEED " + result.error.code)
			return
	await demo.server.chat.announce(ChatScope.ROOM, "History-ready", player)

func _exercise_chat() -> void:
	var chat: ChatClient = demo.session.chat
	var deadline := Time.get_ticks_msec() + 5000
	while not chat.available(ChatScope.RUN) and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	var label := "Browser" if OS.has_feature("web") else "Native"
	for scope: int in [ChatScope.SERVER, ChatScope.ROOM, ChatScope.RUN]:
		var result := await chat.send(scope, label + ":" + str(scope))
		if not result.ok: push_error("CHAT_BROWSER_SEND " + result.error.code)
	await _exercise_history(chat)

func _exercise_history(chat: ChatClient) -> void:
	var deadline := Time.get_ticks_msec() + 10000
	while not _chat_seen.has("History-ready") and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	var page: ChatHistoryResult
	while Time.get_ticks_msec() < deadline:
		page = await chat.load_history(ChatScope.ROOM)
		if page.ok or page.error.code != "CHAT_HISTORY_BUSY": break
		await get_tree().create_timer(0.2).timeout
	if page == null or not page.ok or not page.has_more or page.messages.is_empty():
		push_error("CHAT_BROWSER_HISTORY_FIRST_PAGE")
		return
	var before := page.next_before
	page = await chat.load_history(ChatScope.ROOM, before)
	if not page.ok or page.messages.is_empty() or not ChatScope.cursor_less(page.messages.back().cursor, before) or chat.history(ChatScope.ROOM).size() != 100:
		push_error("CHAT_BROWSER_HISTORY_SECOND_PAGE")
		return
	print("CHAT_BROWSER_HISTORY_VERIFIED encoded-pages=bounded cache=100")

func _verify_chat() -> void:
	var chat: ChatClient = demo.session.chat
	var other := "Native" if OS.has_feature("web") else "Browser"
	var deadline := Time.get_ticks_msec() + 5000
	while chat.available(ChatScope.RUN) and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	for scope: int in [ChatScope.SERVER, ChatScope.ROOM, ChatScope.RUN]:
		if not _chat_seen.has(other + ":" + str(scope)):
			push_error("CHAT_BROWSER_MISSING " + other + ":" + str(scope))
			return
	if chat.available(ChatScope.RUN) or not chat.history(ChatScope.RUN).is_empty() or not chat.available(ChatScope.ROOM):
		push_error("CHAT_BROWSER_RETIREMENT")
		return
	print("CHAT_BROWSER_VERIFIED scopes=SERVER,ROOM,RUN history=retired")
