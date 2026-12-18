## Internal server-only account preference authority. Clients select neither an
## account nor a Storage address; the admitted GamePlayer supplies both.
## STORAGE_UNAVAILABLE reports missing backend configuration. An activation must
## read before writing (PREFERENCES_ACTIVATION_REQUIRED); a repeated serial with
## changed content returns PREFERENCES_REQUEST_REPLAY. Storage failure codes are
## forwarded without credentials, account IDs or backend diagnostic payloads.
extends Node

const Channel := preload("./preferences_channel.gd")
const Wire := preload("./preferences_wire.gd")
const STORE_NAME := "player_preferences"
const REQUESTS_PER_SECOND := 16
const RETIRED_CONFIRM_INTERVAL_MS := 250

class PeerState extends RefCounted:
	var player: GamePlayer
	var store: RefCounted
	var token := ""
	var retired_tokens: Array[String] = []
	var serial := 0
	var fingerprint := ""
	var response: Dictionary = {}
	var busy := false
	var window := 0
	var requests := 0

## Internal optional Store; fixed account address and original receipt identity.
## It deliberately bypasses GamePlayer's critical save slots and observers.
class AccountStore extends RefCounted:
	var guard: Callable
	var _journal: Node
	var _player: GamePlayer
	var _key: String
	var _pending: SdkStorageResult
	var _retired := false
	var _resolving := false
	func _init(journal: Node, player: GamePlayer) -> void:
		_journal = journal
		_player = player
		_key = "user_" + player.id
	func retire() -> void:
		_retired = true
		guard = Callable()
		_player = null
	func _allowed() -> bool:
		return not _retired and is_instance_valid(_journal) and guard.is_valid() and guard.call() and _player._write_permitted()
	func _failure(checked: SdkResult) -> SdkStorageResult:
		return SdkStorageResult.failure_result(checked.error.code, checked.error.message, checked.status_code)
	func get_entry() -> SdkStorageResult:
		if _retired: return SdkStorageResult.failure_result("PLAYER_DATA_RETIRED", "Preference Player retired")
		var checked := _player._check()
		if not checked.ok: return _failure(checked)
		if not is_instance_valid(_journal) or not _journal._journal_current():
			return SdkStorageResult.failure_result("CONNECTION_CANCELLED", "Preference Storage source retired")
		return SdkStorageResult.from_data(await _journal.read_entry(STORE_NAME, _key))
	func update(transform: Callable) -> SdkStorageResult:
		if _pending != null: return _pending.copy()
		if not _allowed(): return SdkStorageResult.failure_result("PLAYER_DATA_RETIRED", "Preference write permission ended")
		var convert := func(raw: Dictionary) -> Variant:
			if not _allowed(): return null
			var record := SdkStorageRecord.from_wire(raw)
			return transform.call(record) if record != null else null
		var result := SdkStorageResult.from_data(await _journal.update_entry(STORE_NAME, _key, convert, {}, _allowed), true)
		if not result.ok and result.error.code == "OUTCOME_UNKNOWN": _pending = result.copy()
		return result
	func resolve_write() -> SdkStorageResult:
		if _pending == null: return SdkStorageResult.failure_result("NO_PENDING_WRITE", "No unknown preference write")
		if _resolving: return _pending.copy()
		if not is_instance_valid(_journal): return _pending.copy()
		var operation := _pending.operation_id
		var attempt := _pending.attempt_id
		if operation.is_empty() or attempt.is_empty(): return _pending.copy()
		_resolving = true
		var result := SdkStorageResult.from_data(await _journal.resolve_write(STORE_NAME, _key, operation, attempt, _allowed), true)
		_resolving = false
		var terminal := result.ok and result.record != null and result.operation_id == operation and result.attempt_id == attempt
		if not result.ok:
			var receipt: Variant = result.error.details.get("receipt")
			terminal = receipt is Dictionary and receipt.get("status") in ["rejected", "conflict"] \
				and receipt.get("operation_id") == operation and receipt.get("attempt_id") == attempt and receipt.get("error_code") == result.error.code
		if not terminal: return _pending.copy()
		_pending = null
		return result

var _server: SessionServer
var _channel: Node
var _journal: Node
var _states: Dictionary[int, PeerState] = {}
var _stopped := true
var _retired_stores: Array[AccountStore] = []
var _recovering := false
var _recovery_epoch := 0
var _next_recovery := 0

func setup(server: SessionServer) -> bool:
	if not is_instance_valid(server) or not server.is_inside_tree(): return false
	var channel := Channel.ensure(server)
	if channel == null or is_instance_valid(channel.service): return false
	_server = server
	_channel = channel
	_channel.service = self
	_stopped = false
	_server.multiplayer.peer_disconnected.connect(_peer_disconnected)
	return true

func shutdown() -> void:
	if _stopped: return
	_stopped = true
	for state: PeerState in _states.values(): _retire_store(state.store)
	_states.clear()
	_retire_journal()
	if is_instance_valid(_channel) and _channel.service == self: _channel.service = null
	if is_instance_valid(_server) and _server.multiplayer.peer_disconnected.is_connected(_peer_disconnected):
		_server.multiplayer.peer_disconnected.disconnect(_peer_disconnected)

func _retire_journal() -> void:
	_recovery_epoch += 1
	_recovering = false
	_next_recovery = 0
	_retired_stores.clear()
	if is_instance_valid(_journal):
		_journal._retire_isolated()
		_journal.queue_free()
	_journal = null

func _peer_disconnected(peer: int) -> void:
	var state: PeerState = _states.get(peer)
	if state != null: _retire_store(state.store)
	_states.erase(peer)

func _retire_store(store: RefCounted) -> void:
	if not store is AccountStore: return
	store.retire()
	_retired_stores.erase(store)
	# An in-flight resolver owns the result until request completion. Queued
	# owners each hold one of the journal's bounded unknown operations.
	if not _stopped and store._journal == _journal and store._pending != null and not store._resolving:
		_retired_stores.append(store)

func _process(_delta: float) -> void:
	if Time.get_ticks_msec() >= _next_recovery: _recover_retired()

func _recover_retired() -> void:
	if _stopped or _recovering or _retired_stores.is_empty() or not is_instance_valid(_journal) or not _journal._journal_current(): return
	_next_recovery = Time.get_ticks_msec() + RETIRED_CONFIRM_INTERVAL_MS
	var store: AccountStore = _retired_stores.pop_front()
	if store._pending == null: return
	if store._resolving:
		_retired_stores.append(store)
		return
	var epoch := _recovery_epoch
	_recovering = true
	# retire() permanently disables replay, including a pending/unknown receipt.
	await store.resolve_write()
	if epoch != _recovery_epoch: return
	_recovering = false
	_retire_store(store)

func _current(peer: int, state: PeerState) -> bool:
	return not _stopped and is_instance_valid(_server) and _states.get(peer) == state \
		and _server.player_for_peer(peer) == state.player and state.player.online

func _current_weak(peer: int, state_ref: WeakRef) -> bool:
	var state: PeerState = state_ref.get_ref()
	return state != null and _current(peer, state)

func _scope(player: GamePlayer) -> String:
	var storage := _server.storage()
	if not is_instance_valid(storage): return ""
	var auth: Variant = storage.get("_auth")
	if not auth is Node or not is_instance_valid(auth): return ""
	var backend: Variant = auth.get("base_url")
	var game: Variant = auth.get("game_id")
	var storage_namespace: Variant = storage.get("_namespace")
	if not backend is String or backend.is_empty() or not game is String or game.is_empty() or not storage_namespace is String: return ""
	return JSON.stringify([backend.trim_suffix("/"), game, storage_namespace, player.id]).sha256_text()

func _store_for(player: GamePlayer) -> RefCounted:
	if is_instance_valid(_journal) and not _journal._journal_current():
		_retire_journal()
	if not is_instance_valid(_journal):
		var storage := _server.storage()
		if not is_instance_valid(storage) or not storage.has_method("_isolated_journal"): return null
		_journal = storage._isolated_journal()
		if _journal == null: return null
		add_child(_journal)
	return AccountStore.new(_journal, player)

func _failure(code: String, scope := "") -> Dictionary:
	if RegEx.create_from_string("^[A-Z][A-Z0-9_]{0,63}$").search(code) == null: code = "PREFERENCES_UNAVAILABLE"
	return {"ok": false, "code": code, "scope": scope, "found": false, "value": {}}

func _record(result: SdkStorageResult, scope: String) -> Dictionary:
	if not result.ok: return _failure(result.error.code, scope)
	if result.cancelled or result.record == null: return _failure("PREFERENCES_DATA_INVALID", scope)
	var value := Wire.snapshot(result.record.value) if result.record.found else Wire.empty()
	if value.is_empty(): return _failure("PREFERENCES_DATA_INVALID", scope)
	return {"ok": true, "code": "", "scope": scope, "found": result.record.found, "value": value}

func _publish(peer: int, token: String, serial: int, response: Dictionary) -> void:
	if is_instance_valid(_channel): _channel.publish(peer, token, serial, response)

func request(peer: int, token: String, serial: int, operation: String, payload: Dictionary) -> void:
	if _stopped or not Channel.valid_request(token, serial, operation, payload): return
	var player := _server.player_for_peer(peer)
	if player == null or not player.online: return
	var scope := _scope(player)
	if scope.is_empty():
		_publish(peer, token, serial, _failure("STORAGE_UNAVAILABLE"))
		return
	var state: PeerState = _states.get(peer)
	if state == null or state.player != player:
		if state != null: _retire_store(state.store)
		state = PeerState.new()
		state.player = player
		_states[peer] = state
	var now := Time.get_ticks_msec()
	if now - state.window >= 1000:
		state.window = now
		state.requests = 0
	state.requests += 1
	if state.requests > REQUESTS_PER_SECOND:
		_publish(peer, token, serial, _failure("RATE_LIMITED", scope))
		return
	if state.token != token:
		if state.busy:
			_publish(peer, token, serial, _failure("REQUEST_IN_FLIGHT", scope))
			return
		if operation != "read" or token in state.retired_tokens:
			_publish(peer, token, serial, _failure("PREFERENCES_ACTIVATION_REQUIRED", scope))
			return
		if not state.token.is_empty():
			state.retired_tokens.append(state.token)
			if state.retired_tokens.size() > 8: state.retired_tokens.pop_front()
		state.token = token
		state.serial = 0
		state.response.clear()
	var normalized := Wire.patch(payload) if operation == "write" else {}
	var fingerprint := JSON.stringify([operation, normalized]).sha256_text()
	if serial == state.serial and fingerprint == state.fingerprint and not state.response.is_empty():
		_publish(peer, token, serial, state.response.duplicate(true))
		return
	if serial <= state.serial and not (state.busy and serial == state.serial and fingerprint == state.fingerprint):
		_publish(peer, token, serial, _failure("PREFERENCES_REQUEST_REPLAY", scope))
		return
	if state.busy:
		_publish(peer, token, serial, _failure("REQUEST_IN_FLIGHT", scope))
		return
	state.busy = true
	state.serial = serial
	state.fingerprint = fingerprint
	state.response.clear()
	if state.store == null: state.store = _store_for(player)
	var store := state.store
	if store is AccountStore: store.guard = _current_weak.bind(peer, weakref(state))
	var response: Dictionary
	if store == null:
		response = _failure("STORAGE_UNAVAILABLE", scope)
	elif operation == "read":
		var loaded: SdkStorageResult = await store.get_entry()
		response = _record(loaded, scope)
	else:
		response = await _write(peer, state, store, normalized, scope)
	state.busy = false
	if not _current(peer, state):
		_retire_store(store)
		return
	if state.token != token or state.serial != serial: return
	state.response = response.duplicate(true)
	_publish(peer, token, serial, response)

func _write(peer: int, state: PeerState, store: RefCounted, changes: Dictionary, scope: String) -> Dictionary:
	# A previous unknown operation must be confirmed before submitting this patch.
	# Its receipt must never acknowledge a different patch on a later request.
	var pending: SdkStorageResult = await store.resolve_write()
	if not _current(peer, state): return _failure("PLAYER_DATA_RETIRED", scope)
	if not pending.ok and pending.error.code != "NO_PENDING_WRITE": return _failure(pending.error.code, scope)
	var transform := func(record: SdkStorageRecord) -> Variant:
		if not _current(peer, state): return null
		var base := Wire.snapshot(record.value) if record.found else Wire.empty()
		if base.is_empty(): return null
		var merged := Wire.snapshot(Wire.merge(base, changes))
		return merged if not merged.is_empty() else null
	var saved: SdkStorageResult = await store.update(transform)
	if not _current(peer, state): return _failure("PLAYER_DATA_RETIRED", scope)
	if not saved.ok and saved.error.code == "OUTCOME_UNKNOWN":
		saved = await store.resolve_write()
		if not _current(peer, state): return _failure("PLAYER_DATA_RETIRED", scope)
	if saved.ok and (saved.record == null or not saved.record.found): return _failure("PREFERENCES_DATA_INVALID", scope)
	return _record(saved, scope)

func _exit_tree() -> void:
	shutdown()
