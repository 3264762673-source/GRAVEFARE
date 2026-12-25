## Server-side authority for runtime chat, reached as [code]server.chat[/code] on [SessionServer]. It validates and rate-limits client commands, delivers messages to the audiences of verified members, keeps retained history and sends server announcements with [method announce].
class_name ChatService
extends ChatAuthority

class Receipt extends RefCounted:
	var fingerprint := ""
	var result: ChatResult

class Subscription extends RefCounted:
	var player: GamePlayer
	var token := ""
	var context: ChatContext
	var serial := 0
	var receipts: Dictionary[int, Receipt] = {}
	var window := 0
	var requests := 0
	var wire_window := 0
	var wire_requests := 0
	var joined_at := 0
	var audience_generation := 0
	var audience_stamp := ""
	var history_serial := 0

class HistoryBuffer extends RefCounted:
	var messages: Array[ChatMessage] = []
	var touched := 0

class HistoryPending extends RefCounted:
	var subscription: Subscription
	var peer := 0
	var serial := 0
	var token := ""
	var generation := 0
	var scope := 0
	var target := ""
	var epoch := 0
	var deadline := 0

var _server: SessionServer
var _channel: ChatChannel
var _instance := ChatScope.id()
var _subscriptions: Dictionary[int, Subscription] = {}
var _sequence := 0
var _stopped := false
var _relay: ChatRelay
var _relay_revision := 0
var _relay_stamp := ""
var _relay_sync_at := 0
var _relay_context_revision := 0
var _next_relay_check := 0
var _relay_seen: Dictionary[String, bool] = {}
var _local_history: Dictionary[String, HistoryBuffer] = {}
var _relay_history: Dictionary[String, HistoryPending] = {}
class RelayPending extends RefCounted:
	var subscription: Subscription
	var peer := 0
	var serial := 0
	var token := ""
	var result: ChatResult
	var deadline := 0
var _relay_pending: Dictionary[String, RelayPending] = {}


## Internal; do not call from game code. Binds the service to [param server] and the shared chat RPC endpoint; returns false if the endpoint already has a service.
func setup(server: SessionServer) -> bool:
	_server = server
	_channel = ChatChannel.ensure(server)
	if _channel == null or is_instance_valid(_channel.service): return false
	_channel.service = self
	_server._runtime.roster_changed.connect(_roster_changed)
	if _server.rooms != null: _server.rooms.membership_changed.connect(_refresh)
	if SessionServer._is_server_runtime(server._runtime) and server._runtime.is_managed() and server._runtime.game_session_id().begins_with("world:"):
		_relay = ChatRelay.new()
		_relay.setup(server._runtime)
		_relay.state_changed.connect(_relay_state)
		_relay.frame_received.connect(_relay_frame)
		add_child(_relay)
	return true

## Internal; do not call from game code. Stops serving chat, resolves pending relay and history requests and drops subscriptions.
func stop() -> void:
	if _stopped: return
	_stopped = true
	if _relay != null: _relay.queue_free()
	_finish_relay_pending()
	_finish_history_pending()
	_local_history.clear()
	_subscriptions.clear()
	if is_instance_valid(_channel) and _channel.service == self: _channel.service = null
	if is_instance_valid(_server):
		if is_instance_valid(_server._runtime) and _server._runtime.roster_changed.is_connected(_roster_changed): _server._runtime.roster_changed.disconnect(_roster_changed)
		if is_instance_valid(_server.rooms) and _server.rooms.membership_changed.is_connected(_refresh): _server.rooms.membership_changed.disconnect(_refresh)

func _current(peer: int, sub: Subscription) -> bool:
	return not _stopped and _server._listening and _server.player_for_peer(peer) == sub.player and sub.player.online

func _joined_at(peer: int) -> int:
	for member: PlatformPlayer in _server._runtime.joined_players():
		if member.peer_id == peer: return member.joined_at_unix_ms
	return -1

func _wire_allowed(sub: Subscription) -> bool:
	var now := Time.get_ticks_msec()
	if now - sub.wire_window >= 1000:
		sub.wire_window = now
		sub.wire_requests = 0
	sub.wire_requests += 1
	return sub.wire_requests <= 32

func _roster_changed(_status: RefCounted) -> void:
	if _subscriptions.is_empty(): return
	# Read one authoritative roster per transition, not once per recipient.
	var admitted: Dictionary[int, PlatformPlayer] = {}
	for member: PlatformPlayer in _server._runtime.joined_players(): admitted[member.peer_id] = member
	for peer: int in _subscriptions.keys():
		var sub := _subscriptions[peer]
		var member: PlatformPlayer = admitted.get(peer)
		if member == null or member.user_id != sub.player.id or member.joined_at_unix_ms != sub.joined_at or not _current(peer, sub):
			_subscriptions.erase(peer)

## Internal; do not call from game code. Registers or refreshes the chat subscription of [param peer] for activation [param token] and sends it the audience binding.
func subscribe(peer: int, token: String) -> void:
	if _stopped or not _server._listening or not ChatScope.identifier(token): return
	var player := _server.player_for_peer(peer)
	if player == null: return
	var sub: Subscription = _subscriptions.get(peer)
	if sub == null or not _current(peer, sub):
		sub = Subscription.new()
		sub.player = player
		sub.joined_at = _joined_at(peer)
		_subscriptions[peer] = sub
	if not _wire_allowed(sub): return
	# A new activation rotates receipts and authority, but not its rate budget.
	if sub.token != token:
		sub.token = token
		sub.serial = 0
		sub.history_serial = 0
		sub.receipts.clear()
		sub.context = ChatContext.new()
		sub.context.runtime_id = _instance
		sub.context.lease = ChatScope.id()
		sub.context.history_supported = _relay == null or _relay.history_supported
	_update_scope(sub)
	_publish_context(peer, sub)

func _target(player: GamePlayer, scope: int) -> String:
	if scope == ChatScope.SERVER: return _instance
	if scope == ChatScope.WORLD: return ""
	if scope == ChatScope.MAP:
		var map_id := _server.map_of(player)
		return (_instance + ":" + map_id).md5_text() if not map_id.is_empty() else ""
	if _server.rooms == null: return ""
	return _server.rooms.room_id_for(player) if scope == ChatScope.ROOM else _server.rooms.run_id_for(player)

func _update_scope(sub: Subscription) -> bool:
	if _relay != null: return false
	var room := _target(sub.player, ChatScope.ROOM)
	var run := _target(sub.player, ChatScope.RUN)
	var map_id := _target(sub.player, ChatScope.MAP) if is_instance_valid(_server._sync) else ""
	var changed := room != sub.context.room_id or run != sub.context.run_id or map_id != sub.context.map_id
	if map_id != sub.context.map_id:
		sub.context.map_id = map_id
		sub.context.map_epoch += 1
	if room != sub.context.room_id:
		sub.context.room_id = room
		sub.context.room_epoch += 1
	if run != sub.context.run_id:
		sub.context.run_id = run
		sub.context.run_epoch += 1
	if changed: sub.context.revision += 1
	return changed

func _refresh() -> void:
	if _stopped: return
	for peer: int in _subscriptions.keys():
		var sub := _subscriptions[peer]
		if not _current(peer, sub): _subscriptions.erase(peer)
		elif _update_scope(sub): _publish_context(peer, sub)
	_sync_relay()

func _publish_context(peer: int, sub: Subscription) -> void:
	_channel.publish(peer, sub.token, {"schema": 1, "context": sub.context.to_wire()})

func _receipt(peer: int, sub: Subscription, serial: int, result: ChatResult) -> void:
	_channel.publish(peer, sub.token, {"schema": 1, "runtime_id": _instance, "lease": sub.context.lease, "serial": serial, "result": result.to_wire()})

## Internal; do not call from game code. Handles one client send command: checks activation, rate limit, audience and text, then delivers it and replies with a receipt. Repeated serials answer from the stored receipt.
func receive(peer: int, token: String, lease: String, serial: int, scope: int, target: String, epoch: int, text: String) -> void:
	var sub: Subscription = _subscriptions.get(peer)
	if sub == null or not _current(peer, sub) or sub.token != token or sub.context.lease != lease \
			or serial < 1 or serial > 1000000000 or not ChatScope.valid(scope): return
	if not _wire_allowed(sub): return
	_refresh()
	var fingerprint := JSON.stringify([scope, target, epoch, text]).sha256_text()
	if serial <= sub.serial:
		var previous: Receipt = sub.receipts.get(serial)
		if previous != null and previous.fingerprint == fingerprint and previous.result == null: return
		_receipt(peer, sub, serial, previous.result if previous != null and previous.result != null and previous.fingerprint == fingerprint else ChatResult.failure("CHAT_COMMAND_EXPIRED", "An old or conflicting command cannot execute again"))
		return
	sub.serial = serial
	var now := Time.get_ticks_msec()
	if now - sub.window >= 1000:
		sub.window = now
		sub.requests = 0
	sub.requests += 1
	var result: ChatResult
	if sub.requests > 5: result = ChatResult.failure("CHAT_RATE_LIMITED", "At most five messages per second are allowed")
	elif not ChatScope.valid_text(text): result = ChatResult.failure("CHAT_INVALID", "Text must contain 1 to 1024 UTF-8 bytes")
	elif target.is_empty() or sub.context.target(scope) != target or sub.context.epoch(scope) != epoch:
		result = ChatResult.failure("CHAT_SCOPE_CHANGED", "The requested audience is no longer current")
	else:
		var sender: SessionMember
		for member: PlatformPlayer in _server._runtime.joined_players():
			if member.peer_id == peer and member.user_id == sub.player.id:
				sender = SessionMember.from_wire({"peer_id": peer, "display_name": sub.player.display_name.left(256), "joined_at_unix_ms": member.joined_at_unix_ms})
				break
		if sender == null: result = ChatResult.failure("CHAT_NOT_ADMITTED", "The sender is no longer admitted")
		elif _relay != null and scope != ChatScope.SERVER:
			var pending := _relay_send(peer, sub, serial, scope, text)
			result = pending.result
		else: result = _deliver(scope, target, text, sender)
	var receipt := Receipt.new()
	receipt.fingerprint = fingerprint
	receipt.result = result.copy() if result != null else null
	sub.receipts[serial] = receipt
	if sub.receipts.size() > 32: sub.receipts.erase(sub.receipts.keys()[0])
	if result != null: _receipt(peer, sub, serial, result)

## Sends [param text] as a server announcement (no sender). [constant ChatScope.SERVER] reaches every chat subscriber of this server. Any other scope needs [param member], a current verified [GamePlayer], and reaches that member's audience in the scope. Returns a [ChatResult] with the message ID, or a failure such as [code]CHAT_SCOPE_UNAVAILABLE[/code] when the member has no audience there.
func announce(scope: int, text: String, member: GamePlayer = null) -> ChatResult:
	if _stopped or not _server._listening: return ChatResult.failure("CHAT_UNAVAILABLE", "The server is not serving chat")
	if not ChatScope.valid(scope) or not ChatScope.valid_text(text): return ChatResult.failure("CHAT_INVALID", "Invalid scope or text")
	if scope != ChatScope.SERVER and (member == null or _server.player(member.id) != member or not member.online):
		return ChatResult.failure("CHAT_NOT_ADMITTED", "A current verified member is required")
	_refresh()
	var target := _target(member, scope)
	if _relay != null and scope != ChatScope.SERVER:
		for sub: Subscription in _subscriptions.values():
			if sub.player == member: target = sub.context.target(scope)
	if target.is_empty(): return ChatResult.failure("CHAT_SCOPE_UNAVAILABLE", "The member has no audience in this scope")
	if _relay != null and scope != ChatScope.SERVER:
		var peer := 0
		for key: int in _subscriptions:
			if _subscriptions[key].player == member: peer = key
		if peer == 0: return ChatResult.failure("CHAT_SCOPE_UNAVAILABLE", "No current chat subscription")
		var pending := _relay_send(peer, _subscriptions[peer], 0, scope, text, true)
		while pending.result == null and not _stopped: await get_tree().process_frame
		return pending.result if pending.result != null else ChatResult.failure("CHAT_OUTCOME_UNKNOWN", "Runtime chat stopped")
	return _deliver(scope, target, text, null)

func _deliver(scope: int, target: String, text: String, sender: SessionMember) -> ChatResult:
	_sequence += 1
	var message := ChatMessage.new()
	message.id = ChatScope.id()
	message.sequence = _sequence
	message.scope = scope
	message.target_id = target
	message.sender = sender
	message.text = text
	message.sent_at_unix_ms = int(Time.get_unix_time_from_system() * 1000)
	if scope in ChatScope.PLAYER_SCOPES:
		message.cursor = "0-%d" % _sequence
		_remember(message)
	# No await or game callback between authorization and directed publication.
	for peer: int in _subscriptions.keys():
		var sub := _subscriptions[peer]
		if _current(peer, sub) and _target(sub.player, scope) == target:
			_channel.publish(peer, sub.token, {"schema": 1, "runtime_id": _instance, "lease": sub.context.lease,
				"epoch": sub.context.epoch(scope), "message": message.to_wire()})
	return ChatResult.success(message.id)

func _remember(message: ChatMessage) -> void:
	var now := Time.get_ticks_msec()
	for key: String in _local_history.keys():
		if now - _local_history[key].touched >= ChatScope.HISTORY_TTL_SECONDS * 1000: _local_history.erase(key)
	var key := "%d:%s" % [message.scope, message.target_id]
	if not _local_history.has(key):
		if _local_history.size() >= 256:
			var oldest: String = _local_history.keys()[0]
			for candidate: String in _local_history:
				if _local_history[candidate].touched < _local_history[oldest].touched: oldest = candidate
			_local_history.erase(oldest)
		_local_history[key] = HistoryBuffer.new()
	var buffer := _local_history[key]
	buffer.touched = now
	buffer.messages.append(message.copy())
	while buffer.messages.size() > ChatScope.HISTORY_LIMIT: buffer.messages.pop_front()

func _history_reply(peer: int, sub: Subscription, serial: int, epoch: int, result: ChatHistoryResult) -> void:
	if not _current(peer, sub): return
	var page := result.copy()
	var envelope := {"schema": 1, "runtime_id": _instance, "lease": sub.context.lease,
		"history_serial": serial, "epoch": epoch, "history": page.to_wire()}
	# Variant dictionaries have more overhead than JSON. Bound the actual game
	# payload too, leaving room for WebRTC's RPC header and argument encoding.
	while var_to_bytes([sub.token, envelope]).size() > 12288 and page.ok:
		page.messages.pop_front()
		if page.messages.is_empty():
			page = ChatHistoryResult.failure("CHAT_HISTORY_UNAVAILABLE", "A history row exceeds the game transport budget")
		else:
			page.has_more = true
			page.next_before = page.messages[0].cursor
		envelope.history = page.to_wire()
	_channel.publish(peer, sub.token, envelope)

## Internal; do not call from game code. Handles one client history request: validates the audience and cursor and replies with a page of at most [param limit] messages (also bounded in bytes).
func fetch_history(peer: int, token: String, lease: String, serial: int, scope: int, target: String, epoch: int, before: String, limit: int) -> void:
	_refresh()
	var sub: Subscription = _subscriptions.get(peer)
	if sub == null or not _current(peer, sub) or sub.token != token or sub.context.lease != lease or not _wire_allowed(sub): return
	if not scope in ChatScope.PLAYER_SCOPES or target.is_empty() or target != sub.context.target(scope) or epoch != sub.context.epoch(scope) \
			or limit < 1 or limit > ChatScope.HISTORY_LIMIT or (not before.is_empty() and not ChatScope.cursor_valid(before)):
		_history_reply(peer, sub, serial, epoch, ChatHistoryResult.failure("CHAT_SCOPE_UNAVAILABLE", "The requested audience is no longer current"))
		return
	if serial <= sub.history_serial:
		_history_reply(peer, sub, serial, epoch, ChatHistoryResult.failure("CHAT_HISTORY_RETIRED", "An old history request cannot execute again"))
		return
	sub.history_serial = serial
	if _relay != null:
		if not _relay.online or not _relay.history_supported:
			_history_reply(peer, sub, serial, epoch, ChatHistoryResult.failure("CHAT_HISTORY_UNAVAILABLE", "Shared chat history is unavailable"))
			return
		if _relay_history.size() >= 256:
			_history_reply(peer, sub, serial, epoch, ChatHistoryResult.failure("CHAT_RATE_LIMITED", "Too many history requests are pending"))
			return
		var pending := HistoryPending.new()
		pending.subscription = sub
		pending.peer = peer
		pending.serial = serial
		pending.token = token
		pending.generation = sub.audience_generation
		pending.scope = scope
		pending.target = target
		pending.epoch = epoch
		pending.deadline = Time.get_ticks_msec() + 4500
		var id := ChatScope.id()
		_relay_history[id] = pending
		_relay_revision += 1
		if not _relay.send({"revision": _relay_revision, "members": _relay_members(), "id": id,
			"history": {"peer": peer, "scope": scope, "before": before, "limit": limit}}):
			_finish_history(id, ChatHistoryResult.failure("CHAT_HISTORY_UNAVAILABLE", "Shared chat history is unavailable"))
		return
	var result := ChatHistoryResult.new()
	result.ok = true
	var buffer: HistoryBuffer = _local_history.get("%d:%s" % [scope, target])
	var bytes := 0
	if buffer != null:
		for index in range(buffer.messages.size() - 1, -1, -1):
			var item := buffer.messages[index]
			if item.sent_at_unix_ms < int(Time.get_unix_time_from_system() * 1000) - ChatScope.HISTORY_TTL_SECONDS * 1000 \
					or (not before.is_empty() and not ChatScope.cursor_less(item.cursor, before)): continue
			var size := JSON.stringify(item.to_wire()).to_utf8_buffer().size()
			if result.messages.size() >= limit or bytes + size > 12288:
				result.has_more = true
				break
			result.messages.push_front(item.copy())
			result.next_before = item.cursor
			bytes += size
	_history_reply(peer, sub, serial, epoch, result)

func _finish_history(id: String, result: ChatHistoryResult) -> void:
	var pending: HistoryPending = _relay_history.get(id)
	if pending == null: return
	_relay_history.erase(id)
	var sub := pending.subscription
	if not _current(pending.peer, sub) or sub.token != pending.token or sub.audience_generation != pending.generation \
			or sub.context.target(pending.scope) != pending.target or sub.context.epoch(pending.scope) != pending.epoch: return
	_history_reply(pending.peer, sub, pending.serial, pending.epoch, result)

func _finish_history_pending() -> void:
	for id: String in _relay_history.keys():
		_finish_history(id, ChatHistoryResult.failure("CHAT_HISTORY_UNAVAILABLE", "The history connection has ended"))

func _exit_tree() -> void:
	stop()

func _set_audiences(peer: int, sub: Subscription, world: String, map_id: String, room: String, run: String) -> void:
	var changed := false
	for item: Array in [["world_id", "world_epoch", world], ["map_id", "map_epoch", map_id], ["room_id", "room_epoch", room], ["run_id", "run_epoch", run]]:
		if sub.context.get(item[0]) == item[2]: continue
		sub.context.set(item[0], item[2])
		sub.context.set(item[1], int(sub.context.get(item[1])) + 1)
		changed = true
	if changed:
		sub.context.revision += 1
		_publish_context(peer, sub)

func _relay_members() -> Array[Dictionary]:
	var members: Array[Dictionary] = []
	for peer: int in _subscriptions.keys():
		var sub := _subscriptions[peer]
		if not _current(peer, sub): continue
		var room := _target(sub.player, ChatScope.ROOM)
		var run := _target(sub.player, ChatScope.RUN)
		var map_id := _server.map_of(sub.player)
		var visit: String = str(_server._runtime.call("world_visit_id", peer))
		var stamp := JSON.stringify([sub.token, visit, map_id, room, run])
		if sub.audience_stamp != stamp:
			sub.audience_stamp = stamp
			sub.audience_generation += 1
			# Retire the old audience before sending its replacement attestation.
			_set_audiences(peer, sub, "", "", "", "")
		members.append({"peer": peer, "token": sub.token, "generation": sub.audience_generation, "visit_id": visit,
			"map_id": map_id, "room_id": room, "run_id": run})
	return members

func _sync_relay(force := false) -> void:
	if _relay == null or _stopped: return
	var members := _relay_members()
	var stamp := JSON.stringify(members)
	var now := Time.get_ticks_msec()
	if not _relay.online or (not force and stamp == _relay_stamp and now < _relay_sync_at): return
	_relay_stamp = stamp
	_relay_sync_at = now + 1000
	_relay_revision += 1
	_relay.send({"revision": _relay_revision, "members": members})

func _relay_state(ready: bool) -> void:
	_relay_stamp = ""
	_relay_context_revision = 0
	for peer: int in _subscriptions.keys():
		_subscriptions[peer].audience_generation += 1
		_subscriptions[peer].context.history_supported = ready and _relay != null and _relay.history_supported
		_set_audiences(peer, _subscriptions[peer], "", "", "", "")
	if not ready:
		_finish_relay_pending()
		_finish_history_pending()
	else: _sync_relay(true)

func _relay_send(peer: int, sub: Subscription, serial: int, scope: int, text: String, announcement := false) -> RelayPending:
	var pending := RelayPending.new()
	pending.subscription = sub
	pending.peer = peer
	pending.serial = serial
	pending.token = sub.token
	pending.deadline = Time.get_ticks_msec() + 5000
	var id := ChatScope.id()
	_relay_pending[id] = pending
	_relay_revision += 1
	if not _relay.send({"revision": _relay_revision, "members": _relay_members(), "id": id,
		"command": {"peer": peer, "scope": scope, "text": text, "announcement": announcement}}):
		_finish_relay(id, ChatResult.failure("CHAT_UNAVAILABLE", "Cross-runtime chat is unavailable"))
	return pending

func _finish_relay(id: String, result: ChatResult) -> void:
	var pending: RelayPending = _relay_pending.get(id)
	if pending == null: return
	_relay_pending.erase(id)
	pending.result = result
	var sub := pending.subscription
	if pending.serial == 0 or not _current(pending.peer, sub) or sub.token != pending.token: return
	var receipt: Receipt = sub.receipts.get(pending.serial)
	if receipt == null: return
	receipt.result = result.copy()
	_receipt(pending.peer, sub, pending.serial, result)

func _finish_relay_pending() -> void:
	for id: String in _relay_pending.keys():
		_finish_relay(id, ChatResult.failure("CHAT_OUTCOME_UNKNOWN", "Chat binding retired; a message may already have been accepted"))

func _relay_frame(frame: Dictionary) -> void:
	if _stopped: return
	# Re-read RoomService/map membership before applying a delayed relay callback.
	_sync_relay()
	if frame.has("audiences"):
		if not frame.get("revision") is int or frame.revision < _relay_context_revision or not frame.audiences is Array: return
		_relay_context_revision = frame.revision
		var matched: Dictionary[int, bool] = {}
		for value: Variant in frame.audiences:
			if not value is Dictionary: continue
			var sub: Subscription = _subscriptions.get(value.get("peer", 0))
			if sub == null or not _current(value.peer, sub) or value.get("token") != sub.token or value.get("generation") != sub.audience_generation: continue
			var valid := true
			for key: String in ["world", "map", "room", "run"]:
				if not value.get(key) is String or (not value[key].is_empty() and not ChatScope.identifier(value[key])): valid = false
			if not valid: continue
			matched[value.peer] = true
			_set_audiences(value.peer, sub, value.world, value.map, value.room, value.run)
		# A Visit rejected by MPS loses all logical audiences immediately.
		if frame.revision == _relay_revision:
			for peer: int in _subscriptions:
				if not matched.has(peer): _set_audiences(peer, _subscriptions[peer], "", "", "", "")
	elif frame.has("id"):
		if not frame.get("id") is String or not frame.get("code") is String: return
		if _relay_history.has(frame.id):
			if not frame.code.is_empty():
				_finish_history(frame.id, ChatHistoryResult.failure(frame.code, "Shared chat history could not be loaded"))
				return
			var pending := _relay_history[frame.id]
			if not frame.get("history") is Dictionary or frame.history.get("scope") != pending.scope or frame.history.get("target_id") != pending.target \
					or not frame.history.get("messages") is Array: return
			var wire: Dictionary = frame.history.duplicate(true)
			wire["ok"] = true
			wire["code"] = ""
			wire["message"] = ""
			for item: Variant in wire.messages:
				if not item is Dictionary or item.get("scope") != pending.scope or item.get("target_id") != pending.target: return
				_sequence += 1
				item["sequence"] = _sequence
			var history := ChatHistoryResult.from_wire(wire)
			if history != null: _finish_history(frame.id, history)
			return
		var result := ChatResult.success(str(frame.get("message_id", ""))) if frame.code.is_empty() else ChatResult.failure(frame.code, "Cross-runtime chat request failed")
		_finish_relay(frame.id, result)
	elif frame.has("event") and frame.get("recipients") is Array and frame.event is Dictionary:
		var wire: Dictionary = frame.event.duplicate(true)
		_sequence += 1
		wire["sequence"] = _sequence
		var message := ChatMessage.from_wire(wire)
		if message == null or _relay_seen.has(message.id): return
		_relay_seen[message.id] = true
		if _relay_seen.size() > 256: _relay_seen.erase(_relay_seen.keys()[0])
		for value: Variant in frame.recipients:
			if not value is Dictionary: continue
			var peer: int = int(value.get("peer", 0))
			var sub: Subscription = _subscriptions.get(peer)
			if sub == null or not _current(peer, sub) or value.get("token") != sub.token or value.get("generation") != sub.audience_generation or sub.context.target(message.scope) != message.target_id: continue
			_channel.publish(peer, sub.token, {"schema": 1, "runtime_id": _instance, "lease": sub.context.lease,
				"epoch": sub.context.epoch(message.scope), "message": message.to_wire()})

func _process(_delta: float) -> void:
	if _stopped: return
	if Time.get_ticks_msec() >= _next_relay_check:
		_next_relay_check = Time.get_ticks_msec() + 100
		_refresh()
	for id: String in _relay_pending.keys():
		if Time.get_ticks_msec() >= _relay_pending[id].deadline:
			_finish_relay(id, ChatResult.failure("CHAT_OUTCOME_UNKNOWN", "No chat acceptance receipt arrived"))
	for id: String in _relay_history.keys():
		if Time.get_ticks_msec() >= _relay_history[id].deadline:
			_finish_history(id, ChatHistoryResult.failure("CHAT_HISTORY_UNAVAILABLE", "History request timed out"))
