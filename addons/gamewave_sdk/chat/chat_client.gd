## Client-side runtime chat for one [GameSession], reached as [code]session.chat[/code]. Loads retained history and merges it with live messages per [ChatScope]; games render it themselves or bind a [GameChatPanel].
class_name ChatClient
extends Node

## Emitted for each new live message accepted for the current chat binding, with a detached copy. Messages replayed by [method load_history] do not emit it.
signal message_received(message: ChatMessage)
## Emitted after [method load_history] fetched a page for [param scope], with a detached copy of the result (also on failure, unless the binding changed meanwhile).
signal history_loaded(scope: int, result: ChatHistoryResult)
## Emitted when the chat binding (available scopes) or the retained history of any scope changed, and when the client is deactivated.
signal changed()
## Emitted once when chat becomes unusable for the current activation (for example the server provides no runtime chat, the binding was lost, or capability negotiation timed out). [param result] carries the error code.
signal failed(result: ChatResult)

class Pending extends RefCounted:
	var scope := 0
	var epoch := 0
	var target := ""
	var result: ChatResult

class HistoryPending extends RefCounted:
	var scope := 0
	var epoch := 0
	var target := ""
	var before := ""
	var limit := 0
	var result: ChatHistoryResult

var _channel: ChatChannel
var _context: ChatContext
var _token := ""
var _active := false
var _closed := false
var _generation := 0
var _serial := 0
var _deadline := 0
var _pending: Dictionary[int, Pending] = {}
var _history: Dictionary[int, Array] = {}
var _last_sequence: Dictionary[int, int] = {}
var _history_pending: Dictionary[int, HistoryPending] = {}

## Internal; do not call from game code. Binds this client to the shared chat RPC endpoint under [param host]; returns false if no endpoint is available or another client already owns it.
func setup(host: Node) -> bool:
	_channel = ChatChannel.ensure(host)
	if _channel == null or (is_instance_valid(_channel.client) and _channel.client != self): return false
	_channel.client = self
	return true

## Internal; do not call from game code. Starts a new chat activation and subscribes to the server; ignored until the owning [GameSession] is ready.
func activate() -> void:
	if _closed: return
	var expected := _generation + 1
	deactivate()
	if _closed or expected != _generation: return
	if get_parent() is GameSession and (GameSession.instance() != get_parent() or not get_parent().is_ready()): return
	_active = true
	_token = ChatScope.id()
	_serial = 0
	_deadline = Time.get_ticks_msec() + 5000
	_channel.client = self
	_subscribe.call_deferred(_token)

func _subscribe(token: String) -> void:
	if _active and token == _token: _channel.subscribe(token)

## Internal; do not call from game code. Ends the current activation: pending sends resolve with [code]CHAT_OUTCOME_UNKNOWN[/code], pending history requests with [code]CHAT_HISTORY_RETIRED[/code], and cached history is cleared.
func deactivate() -> void:
	_generation += 1
	_active = false
	_token = ""
	_context = null
	if is_instance_valid(_channel) and _channel.client == self: _channel.client = null
	for pending: Pending in _pending.values():
		if pending.result == null: pending.result = ChatResult.failure("CHAT_OUTCOME_UNKNOWN", "Observation retired; an accepted message may already have been sent")
	_pending.clear()
	for pending: HistoryPending in _history_pending.values():
		pending.result = ChatHistoryResult.failure("CHAT_HISTORY_RETIRED", "The chat session has ended")
	_history_pending.clear()
	_history.clear()
	_last_sequence.clear()
	changed.emit()

## Returns true while chat is active and the player currently has an audience in [param scope] (a [ChatScope] value). Check this before offering a scope in the UI.
func available(scope: int) -> bool:
	return ChatScope.valid(scope) and _active and _context != null and not _context.target(scope).is_empty()

## Returns detached copies of the retained messages of [param scope], oldest first (at most [constant ChatScope.HISTORY_LIMIT]).
func history(scope: int) -> Array[ChatMessage]:
	var messages: Array[ChatMessage] = []
	for message: ChatMessage in _history.get(scope, []): messages.append(message.copy())
	return messages

## Loads one retained page of [param scope] (WORLD, MAP, ROOM or RUN) older than the cursor [param before] (empty for the newest page), at most [param limit] messages. Pages are merged into [method history], [signal changed] and [signal history_loaded] follow. The SDK already loads up to 100 messages for each new binding automatically. Fails with [code]CHAT_HISTORY_BUSY[/code] while another request for the scope is pending and with [code]CHAT_HISTORY_UNAVAILABLE[/code] when the binding has no history. Use [member ChatHistoryResult.next_before] as the next [param before].
func load_history(scope: int, before := "", limit := ChatScope.HISTORY_LIMIT) -> ChatHistoryResult:
	if not scope in ChatScope.PLAYER_SCOPES or limit < 1 or limit > ChatScope.HISTORY_LIMIT \
			or (not before.is_empty() and not ChatScope.cursor_valid(before)):
		return ChatHistoryResult.failure("CHAT_INVALID", "Choose a player chat scope and a valid history cursor")
	if not available(scope) or not _context.history_supported:
		return ChatHistoryResult.failure("CHAT_HISTORY_UNAVAILABLE", "History is unavailable for the current chat binding")
	for item: HistoryPending in _history_pending.values():
		if item.scope == scope: return ChatHistoryResult.failure("CHAT_HISTORY_BUSY", "A history request is already pending for this scope")
	var token := _token
	_serial += 1
	var serial := _serial
	var pending := HistoryPending.new()
	pending.scope = scope
	pending.target = _context.target(scope)
	pending.epoch = _context.epoch(scope)
	pending.before = before
	pending.limit = limit
	_history_pending[serial] = pending
	_channel.fetch_history(token, _context.lease, serial, scope, pending.target, pending.epoch, before, limit)
	var deadline := Time.get_ticks_msec() + 5000
	while pending.result == null and _history_binding(token, scope, pending.target, pending.epoch) and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	if _history_pending.get(serial) == pending: _history_pending.erase(serial)
	if not _history_binding(token, scope, pending.target, pending.epoch):
		return ChatHistoryResult.failure("CHAT_HISTORY_RETIRED", "The previous chat audience is no longer current")
	var result := pending.result if pending.result != null else ChatHistoryResult.failure("CHAT_HISTORY_UNAVAILABLE", "History request timed out")
	if result.ok:
		_merge(scope, result.messages)
		changed.emit()
	if not _history_binding(token, scope, pending.target, pending.epoch):
		return ChatHistoryResult.failure("CHAT_HISTORY_RETIRED", "The previous chat audience is no longer current")
	history_loaded.emit(scope, result.copy())
	if not _history_binding(token, scope, pending.target, pending.epoch):
		return ChatHistoryResult.failure("CHAT_HISTORY_RETIRED", "The previous chat audience is no longer current")
	return result.copy()

func _history_binding(token: String, scope: int, target: String, epoch: int) -> bool:
	return _active and token == _token and available(scope) and _context.target(scope) == target and _context.epoch(scope) == epoch

func _load_binding_history(scope: int, token: String, target: String, epoch: int) -> void:
	var before := ""
	var count := 0
	var retries := 0
	while _history_binding(token, scope, target, epoch) and count < ChatScope.HISTORY_LIMIT:
		var result := await load_history(scope, before, ChatScope.HISTORY_LIMIT - count)
		if not result.ok:
			if not result.error.code in ["CHAT_RATE_LIMITED", "CHAT_HISTORY_BUSY", "CHAT_HISTORY_UNAVAILABLE"] or retries >= 6: return
			retries += 1
			await get_tree().create_timer(minf(0.25 * pow(2.0, retries), 4.0) + randf() * 0.25).timeout
			continue
		retries = 0
		count += result.messages.size()
		if not result.has_more or result.messages.is_empty(): return
		before = result.next_before
		# Bound automatic page traffic independently of game sends.
		await get_tree().create_timer(0.2).timeout

func _merge(scope: int, messages: Array[ChatMessage]) -> bool:
	if not _history.has(scope): _history[scope] = []
	var rows: Array = _history[scope]
	var ids: Dictionary[String, bool] = {}
	for item: ChatMessage in rows: ids[item.id] = true
	var added := false
	for item: ChatMessage in messages:
		if ids.has(item.id): continue
		ids[item.id] = true
		rows.append(item.copy())
		added = true
	rows.sort_custom(func(a: ChatMessage, b: ChatMessage) -> bool:
		if not a.cursor.is_empty() and not b.cursor.is_empty(): return ChatScope.cursor_less(a.cursor, b.cursor)
		return a.sequence < b.sequence)
	while rows.size() > ChatScope.HISTORY_LIMIT: rows.pop_front()
	return added

## Sends [param text] (1 to [constant ChatScope.MAX_TEXT_BYTES] UTF-8 bytes) to the current audience of [param scope] and waits up to about five seconds for the server receipt. Success means the server accepted the message. Fails locally, with nothing sent, with [code]CHAT_INVALID[/code] for an unknown scope or blank text or more than [constant ChatScope.MAX_TEXT_BYTES] UTF-8 bytes (never truncated), [code]CHAT_UNAVAILABLE[/code] before chat is active and [code]CHAT_BUSY[/code] with eight commands pending. Other failures include [code]CHAT_SCOPE_UNAVAILABLE[/code] when the player has no audience in the scope, [code]CHAT_RATE_LIMITED[/code], [code]CHAT_SCOPE_CHANGED[/code], [code]CHAT_NOT_ADMITTED[/code] and [code]CHAT_OUTCOME_UNKNOWN[/code] when no receipt arrived.
func send(scope: int, text: String) -> ChatResult:
	if not ChatScope.valid(scope) or not ChatScope.valid_text(text): return ChatResult.failure("CHAT_INVALID", "Choose a supported scope and 1 to 1024 UTF-8 bytes of text")
	if not _active: return ChatResult.failure("CHAT_UNAVAILABLE", "Wait for the current session and chat capability")
	var token := _token
	var deadline := Time.get_ticks_msec() + 5000
	while _context == null and _active and token == _token and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	if not _active or token != _token or _context == null: return ChatResult.failure("CHAT_UNAVAILABLE", "Chat capability is unavailable for this activation")
	if not available(scope): return ChatResult.failure("CHAT_SCOPE_UNAVAILABLE", "The current player has no audience in this scope")
	if _pending.size() >= 8: return ChatResult.failure("CHAT_BUSY", "Too many chat commands are pending")
	_serial += 1
	var serial := _serial
	var pending := Pending.new()
	pending.scope = scope
	pending.target = _context.target(scope)
	pending.epoch = _context.epoch(scope)
	_pending[serial] = pending
	_channel.send(token, _context.lease, serial, scope, pending.target, pending.epoch, text)
	while pending.result == null and _active and token == _token and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	if _pending.get(serial) == pending: _pending.erase(serial)
	return pending.result.copy() if pending.result != null else ChatResult.failure("CHAT_OUTCOME_UNKNOWN", "No receipt arrived; the message may already have been accepted")

## Internal; do not call from game code. Receives a server frame (context, history page, receipt or live message) for activation [param token] and validates it before use.
func accept(token: String, value: Dictionary) -> void:
	if not _active or token != _token or value.get("schema") != 1: return
	if value.get("unsupported") == true:
		_fail("CHAT_UNSUPPORTED", "The server does not provide runtime chat")
		return
	if value.has("context"):
		var next := ChatContext.from_wire(value.context)
		if next == null: return
		var load_scopes: Array[int] = []
		if next.history_supported:
			for scope: int in ChatScope.PLAYER_SCOPES:
				if not next.target(scope).is_empty() and (_context == null or not _context.history_supported or next.target(scope) != _context.target(scope) or next.epoch(scope) != _context.epoch(scope)):
					load_scopes.append(scope)
		if _context != null:
			if next.lease != _context.lease or next.runtime_id != _context.runtime_id:
				_fail("CHAT_INSTANCE_LOST", "The previous chat binding no longer exists")
				return
			if next.revision <= _context.revision: return
			for scope: int in ChatScope.ALL:
				if next.target(scope) == _context.target(scope) and next.epoch(scope) == _context.epoch(scope): continue
				_history.erase(scope)
				_last_sequence.erase(scope)
				for pending: Pending in _pending.values():
					if pending.scope == scope and pending.result == null: pending.result = ChatResult.failure("CHAT_OUTCOME_UNKNOWN", "Audience changed; a previous message may already have been accepted")
				for pending: HistoryPending in _history_pending.values():
					if pending.scope == scope: pending.result = ChatHistoryResult.failure("CHAT_HISTORY_RETIRED", "The chat audience changed")
		_context = next
		changed.emit()
		for scope: int in load_scopes:
			_load_binding_history.call_deferred(scope, _token, next.target(scope), next.epoch(scope))
		return
	if _context == null or value.get("lease") != _context.lease or value.get("runtime_id") != _context.runtime_id: return
	if value.has("history_serial"):
		if not value.history_serial is int: return
		var pending: HistoryPending = _history_pending.get(value.history_serial)
		var result := ChatHistoryResult.from_wire(value.get("history"))
		if pending == null or result == null or pending.target != _context.target(pending.scope) or pending.epoch != _context.epoch(pending.scope) or value.get("epoch") != pending.epoch: return
		if result.messages.size() > pending.limit: return
		for item: ChatMessage in result.messages:
			if item.scope != pending.scope or item.target_id != pending.target or (not pending.before.is_empty() and not ChatScope.cursor_less(item.cursor, pending.before)): return
		pending.result = result
		return
	if value.has("result"):
		if not value.get("serial") is int: return
		var pending: Pending = _pending.get(value.serial)
		var result := ChatResult.from_wire(value.result)
		if pending != null and result != null and pending.target == _context.target(pending.scope) and pending.epoch == _context.epoch(pending.scope): pending.result = result
		return
	var message := ChatMessage.from_wire(value.get("message"))
	if message == null or not available(message.scope) or message.target_id != _context.target(message.scope) \
			or value.get("epoch") != _context.epoch(message.scope) or message.sequence <= _last_sequence.get(message.scope, 0): return
	_last_sequence[message.scope] = message.sequence
	var messages: Array[ChatMessage] = [message]
	if _merge(message.scope, messages): message_received.emit(message.copy())

func _process(_delta: float) -> void:
	if _active and _context == null and Time.get_ticks_msec() >= _deadline:
		_fail("CHAT_UNAVAILABLE", "Chat capability negotiation exceeded its deadline")

func _fail(code: String, text: String) -> void:
	var result := ChatResult.failure(code, text)
	deactivate()
	failed.emit(result)

func _exit_tree() -> void:
	_closed = true
	deactivate()
