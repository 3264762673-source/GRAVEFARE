## Server-only handle for a verified session player: a game identity binding captured
## from the authoritative roster. Obtained from [method SessionServer.player],
## [method SessionServer.player_for_peer] or [method SessionServer.match_player].
## No account ID, storage key or credential is published to the client.
## It is not an actor node or peer ID; games own health, inventory and other state.
##
## Lookups: [method SessionServer.player_for_peer] with
## [code]multiplayer.get_remote_sender_id()[/code] for an RPC or movement connection
## (returns [code]null[/code] for an unadmitted, disconnected or retired peer; peer IDs
## can be reused by another account, so resolve on every request and never cache the
## binding); [method SessionServer.player] when you hold a verified game player ID;
## [method SessionServer.match_player] for a Match participant slot (also inside
## [code]MatchGame[/code] hooks, including [code]save[/code]).
## [member id], [member display_name] and [member online] are read-only. Game player IDs
## are stable within the game, Match participant IDs identify a slot in one assigned
## Match, peer IDs identify replaceable connections. Public views
## ([SessionMember], [MatchPlayer]) carry no account IDs.
##
## Data calls on a retired handle return [code]PLAYER_DATA_RETIRED[/code]; a handle
## without a verified account returns [code]PLAYER_DATA_UNAVAILABLE[/code]; a write
## after persistence closed returns [code]PLAYER_DATA_CLOSED[/code]. A disconnected
## handle alone does not retain remote write authority. In managed Worlds, await
## final personal saves in SessionServer's [code]save_player[/code] callback before
## departure completes; a live server or a later timer is not a save barrier.
class_name GamePlayer
extends PlayerProfileSource

const _MAP_CHECKPOINTS_PATH := "res://addons/gamewave_sdk/session/map_checkpoints.gd"
static var _map_checkpoints_script: GDScript
## Internal lazy accessor for [code]map_checkpoints.gd[/code].
static var MapCheckpoints: GDScript:
	get: return _map_checkpoints()
const _StorageJSON := preload("res://addons/gamewave_sdk/platform/contracts/storage/storage_json.gd")
const _MAX_BOARD_METADATA_BYTES := 2048
const WORLD_STORE_PREFIX := "world."

## Server-only account binding captured from a verified session player.
## No account ID, storage key or credential is published to the client.
signal online_changed(online: bool)
class ProfileRead extends RefCounted:
	signal completed()
	var result: UserProfileResult

var _profile: UserProfile
var _profile_read: ProfileRead
var _profile_epoch := 0
var _online := false
## Whether the player currently has an admitted connection.
var online: bool:
	get: return _online

## The initial roster is a silent baseline; owner retirement is not a remote leave.
func _set_online(value: bool, notify := true) -> void:
	if _online == value: return
	_online = value
	if not value: _invalidate_profile()
	if notify: online_changed.emit(value)

## Update calls for one player and store within [constant WRITE_RATE_WINDOW_MS] that
## are allowed before a warning is logged.
const WRITE_RATE_WARNING := 60
## Length of the update-rate window in milliseconds.
const WRITE_RATE_WINDOW_MS := 60000

class WriteSlot extends RefCounted:
	var _key := ""
	var busy := false
	var queued := 0
	var pending: SdkResult
	var resolver: Callable
	var operation_id := ""
	var attempt_id := ""
	var cached_record: Dictionary = {}

## Recent update calls for one account and store on this server. Kept apart from
## [code]WriteSlot[/code] so a reconnect or a new World Visit does not reset the count.
class WriteRate extends RefCounted:
	## Start times (ms) of the latest update calls, at most WRITE_RATE_WARNING + 1.
	var recent: Array[int] = []
	## Time (ms) of the latest warning, or -1 before the first one.
	var warned_at := -1
	## Warnings logged for this account and store.
	var warnings := 0

var _host: WeakRef
var _runtime: WeakRef
var _generation := -1
var _identity := ""
var _participant := ""
var _account := ""
var _name := ""
var _client_platform := ""
var _is_bot := false
var _incarnation := ""
var _connection_id := 0
var _retired := false
var _write_deadline := 0
var _retirement_started := false
# Ordinary departure does not collect a transfer's immutable receipt journal.
var _departure_save_started := false
# Admission closes before the execution deadline for already accepted updates.
var _departure_sealed := false
var _departure_write_error: SdkError
var _late_save_warned := false
var _entry_context: WorldEntryContext
## Detached copy of the World entry context this player joined with, or null.
var entry_context: WorldEntryContext:
	get: return _entry_context.copy() if _entry_context != null else null
## Connection-local routing for a verified World preparation/actor. This is
## neither an account ID nor permission to handle gameplay before admission.
## A successful player_for_peer lookup selects that admitted connection, including
## local rejoin. Resolve again after an await or another connection's lookup.
var connection_id: int:
	get:
		var host: Node = _host.get_ref() if _host != null else null
		return _connection_id if host != null and host._player_data_current(self) else 0

class ObservedWrite extends RefCounted:
	var kind: String
	var name: String
	var operation_id: String
	var attempt_id: String
	var outcome := "unknown"

var _observed_writes: Dictionary[String, ObservedWrite] = {}
var _write_observers: Dictionary[String, Node] = {}
var _owned_slots: Dictionary[String, WeakRef] = {}
## Stable exposed ID assigned by MPS for this game and player. Legacy mode uses
## the account ID; opaque mode uses a game-scoped alias. Never infer another game
## or account identity from it.
var id: String:
	get: return _account
## Display name snapshot taken from the roster; not a storage key and not a live
## profile subscription.
var display_name: String:
	get: return _name
## Normalized client platform hint from runtime admission (for example "ios",
## "android", "web", "macos", "windows", "desktop"), or "" when unavailable.
var client_platform: String:
	get: return _client_platform
## Whether this player was admitted with a platform bot credential.
var is_bot: bool:
	get: return _is_bot

func _check(writing := false) -> SdkResult:
	var host: Node = _host.get_ref() if _host != null else null
	if host == null or not host._player_data_current(self):
		return SdkResult.new(409, SdkError.new("PLAYER_DATA_RETIRED", "Player data belongs to a retired session"))
	if _account.is_empty(): return SdkResult.new(403, SdkError.new("PLAYER_DATA_UNAVAILABLE", "The roster has no verified account binding"))
	if writing and (not host._player_writes_open or (_write_deadline > 0 and Time.get_ticks_msec() >= _write_deadline)):
		return SdkResult.new(409, SdkError.new("PLAYER_DATA_CLOSED", "Game persistence no longer accepts writes"))
	return SdkResult.new()

## Returns the player's [UserProfileResult], cached for the player's online session. Pass [param refresh] [code]true[/code] to read it again from the service. Concurrent reads share one request. An offline or retired handle returns [code]PROFILE_RETIRED[/code] and never reuses an earlier result.
func get_profile(refresh := false) -> UserProfileResult:
	var checked := _check()
	if not checked.ok: return UserProfileResult.new(null, checked.status_code, checked.error)
	if not online: return _profile_retired()
	if not refresh and _profile != null: return UserProfileResult.new(_profile.copy())
	var request := _profile_read
	var epoch := _profile_epoch
	if request != null:
		await request.completed
	else:
		var runtime: Node = _runtime.get_ref() if _runtime != null else null
		if not is_instance_valid(runtime) or not runtime.has_method("read_user_profile"):
			return UserProfileResult.new(null, 503, SdkError.new("PROFILE_UNAVAILABLE", "Runtime does not support profiles"))
		request = ProfileRead.new()
		_profile_read = request
		var result: UserProfileResult = await runtime.call("read_user_profile", _account)
		checked = _check()
		if not checked.ok or not online or epoch != _profile_epoch:
			result = _profile_retired()
		elif result.ok:
			_profile = result.profile.copy()
		request.result = result.copy()
		if _profile_read == request: _profile_read = null
		request.completed.emit()
	checked = _check()
	if not checked.ok or not online or epoch != _profile_epoch: return _profile_retired()
	return request.result.copy()

func _get_character_profile(_refresh: bool, allowed_asset_hosts: PackedStringArray) -> UserProfileResult:
	var checked := _check()
	if not checked.ok:
		return UserProfileResult.new(null, checked.status_code, checked.error)
	if not online:
		return _profile_retired()
	var runtime: Node = _runtime.get_ref() if _runtime != null else null
	if not is_instance_valid(runtime) or not runtime.has_method("_read_character_profile"):
		return await get_profile(_refresh)
	var epoch := _profile_epoch
	var result: UserProfileResult = await runtime.call("_read_character_profile", _account, allowed_asset_hosts)
	if epoch != _profile_epoch or not online or not _check().ok:
		return _profile_retired()
	return result

func _invalidate_profile() -> void:
	_profile_epoch += 1
	_profile = null
	_profile_read = null

func _profile_retired() -> UserProfileResult:
	return UserProfileResult.new(null, 409, SdkError.new("PROFILE_RETIRED", "Player is no longer online"))

## Per-player Storage view for the store [param name]. The account key is implied
## (the SDK binds [code]user_<exposed player ID>[/code] in the game's namespace);
## reads and updates use the typed [SdkStorageResult] API.
## The handle has [code]get_entry()[/code], [code]update(transform)[/code] and
## [code]resolve_write()[/code].
## [br]The [code]update[/code] transform is synchronous and pure, receives an
## [SdkStorageRecord], may run again after a confirmed conflict and must not await,
## grant rewards or emit side effects. Returning [code]null[/code] cancels the update
## ([code]cancelled[/code] is true and the current record is returned).
## Read [code].record[/code], not the raw [code].data[/code].
## [br]Updates for one account and store name share a queue of 16 waiting updates, then
## [code]CONCURRENCY_LIMITED[/code]. Update when an important event happens, not every
## frame: more than 60 update calls for one player and store within a minute log a
## warning (queued and rejected calls count; nothing else changes). An [code]OUTCOME_UNKNOWN[/code] result blocks the
## next update on that handle until [code]resolve_write()[/code] confirms the original
## operation; it returns [code]NO_PENDING_WRITE[/code] when nothing is pending and
## [code]REQUEST_IN_FLIGHT[/code] while a write is running. Recovery is in-process: a
## crash loses the replay material. [code]query_write(operation_id, attempt_id)[/code]
## can inspect a retained backend receipt without replay, within current authority.
## [br]Store and board writes are separate operations, not one transaction.
func get_store(name: String) -> Store:
	return Store.new(self, name)

## Per-player Storage view for the store [param name] in the reserved [code]world.[/code] namespace: private progress shared by the maps of the selected World. Same handle API as [method get_store]; its calls fail with [code]WORLD_STATE_UNAVAILABLE[/code] unless the server runs a public managed World and the player is not in a room run.
func get_world_store(name: String) -> Store:
	return Store.new(self, WORLD_STORE_PREFIX + name, true)

## Per-player leaderboard view for the board [param name]. The account key is implied;
## results are typed [SdkLeaderboardResult].
## [br]The handle has [code]get_entry()[/code], [code]update(transform)[/code],
## [code]resolve_write()[/code] and
## [code]get_sorted(ascending = false, page_size = 20, cursor = "")[/code]. Writes
## carry the verified display name. Page size is 1 to 100; pass the result's
## [code]next_cursor[/code] as [code]cursor[/code] for the next page, an empty cursor
## ends pagination.
## [br]The [code]update[/code] transform is synchronous, never awaits, has no side
## effects, returns an integer or [code]null[/code] (cancel) and may run up to three
## times after confirmed conflicts. Scores are integers with absolute value at most
## 9007199254740991. Check [code]found[/code] before reading [code]value[/code]: a
## missing record's value is 0. Submit only scores the server measured.
## [br]After [code]OUTCOME_UNKNOWN[/code], call [code]resolve_write()[/code] on the same
## handle (same process only); do not submit the score again. One bound account key
## stores that account's best settled score; multiple rows per account are a game
## policy.
func get_board(name: String) -> Board:
	return Board.new(self, name)

func _service(kind: String) -> Node:
	var host: Node = _host.get_ref() if _host != null else null
	return host.storage() if kind == "store" and host != null else host.leaderboards() if host != null else null

func _slot(kind: String, name: String) -> WriteSlot:
	var host: Node = _host.get_ref()
	var slot_key := JSON.stringify([_identity, _generation, _incarnation, kind, name, _account])
	var slot: WriteSlot = host._player_write_slot(slot_key)
	_owned_slots[slot_key] = weakref(slot)
	return slot

func _write_permitted() -> bool:
	return _check(true).ok

func _observe_writes() -> void:
	for kind: String in ["store", "board"]:
		var service := _service(kind)
		if service == null or not service.has_signal("write_started"): continue
		_write_observers[kind] = service
		service.connect("write_started", _write_started.bind(kind))
		service.connect("write_observed", _write_observed.bind(kind))

## Player-owned Storage keys: `user_<account>`, and World state entries whose
## key ends with this account.
func _owns_key(kind: String, name: String, key: String) -> bool:
	return key == "user_" + _account or (kind == "store" and name.begins_with(WORLD_STORE_PREFIX) and key == _world_store_key())

func _write_started(name: String, key: String, operation_id: String, attempt_id: String, kind: String) -> void:
	if _retired or not _owns_key(kind, name, key): return
	var identity := JSON.stringify([kind, name, operation_id])
	var item := ObservedWrite.new()
	item.kind = kind
	item.name = name
	item.operation_id = operation_id
	item.attempt_id = attempt_id
	_observed_writes[identity] = item

# Keep only the first failure and its diagnostic code, never the receipt payload.
# A rejected operation remains failed even if its backend code is empty.
func _record_departure_failure(code: String) -> void:
	# Transfer cleanup runs after the freeze and before save_player starts.
	if (_departure_sealed or _departure_save_started or _retirement_started) and _departure_write_error == null:
		_departure_write_error = SdkError.new(code if not code.is_empty() else "PLAYER_SAVE_UNCONFIRMED")

func _settle_expired_slot(kind: String, name: String, operation_id: String, attempt_id: String) -> void:
	var host: Node = _host.get_ref() if _host != null else null
	if host == null: return
	var slot_key := JSON.stringify([_identity, _generation, _incarnation, kind, name, _account])
	var slot: WriteSlot = host._player_slots.get(slot_key)
	if slot == null or slot.busy or slot.pending == null: return
	if slot.operation_id != operation_id or slot.attempt_id != attempt_id: return
	_record_departure_failure("OPERATION_EXPIRED")
	slot.pending = null
	slot.resolver = Callable()
	slot.operation_id = ""
	slot.attempt_id = ""
	slot.cached_record.clear()
	_prune_slot(slot)

func _write_observed(name: String, key: String, operation_id: String, attempt_id: String, result: SdkDataResult, kind: String) -> void:
	if not _owns_key(kind, name, key): return
	var expired: bool = not result.ok and result.error.code == "OPERATION_EXPIRED" \
		and result.error.details.get("operation_id") == operation_id \
		and result.error.details.get("attempt_id") == attempt_id \
		and result.error.details.get("write_outcome") == "expired_unknown"
	if expired:
		_settle_expired_slot(kind, name, operation_id, attempt_id)
	var identity := JSON.stringify([kind, name, operation_id])
	var item: ObservedWrite = _observed_writes.get(identity)
	if item == null or item.attempt_id != attempt_id: return
	var receipt: Variant = result.data if result.ok else result.error.details.get("receipt")
	if receipt is Dictionary and receipt.get("operation_id") == operation_id and receipt.get("attempt_id") == attempt_id:
		if result.ok and receipt.get("status") == "committed": item.outcome = "confirmed"
		elif not result.ok and receipt.get("status") in ["rejected", "conflict"]: item.outcome = "failed"
	elif not result.ok and (result.error.code == "PLAYER_DATA_RETIRED" or result.error.details.get("write_outcome") == "not_committed"):
		# The service proved this attempt did not commit (e.g. pre-dispatch refusal,
		# rate limit, or unavailable without any prior uncertain dispatch).
		item.outcome = "failed"
	elif expired:
		# The confirmation window ended without a receipt: preserve departure
		# failure and transfer unknown evidence, while freeing live capacity.
		_record_departure_failure(result.error.code)
		if not _retirement_started: _observed_writes.erase(identity)
		return
	# A raw account-key rejection can arrive while another slot is settling.
	# A CAS conflict is intermediate and may still commit on its next attempt.
	if not result.ok and item.outcome == "failed":
		var retryable: bool = receipt is Dictionary and receipt.get("status") == "conflict" and result.error.code == "CONFLICT"
		if not retryable: _record_departure_failure(result.error.code)
	if item.outcome != "unknown" and not _retirement_started: _observed_writes.erase(identity)

func _retirement_writes() -> Array[WorldTransferWrite]:
	var result: Array[WorldTransferWrite] = []
	for item: ObservedWrite in _observed_writes.values():
		var write := WorldTransferWrite.new()
		write.handler_id = item.kind + ":" + item.name
		write.operation_id = item.operation_id
		write.outcome = item.outcome
		result.append(write)
	return result

func _prune_slot(slot: WriteSlot) -> void:
	if not _retired or slot == null or slot._key.is_empty(): return
	var host: Node = _host.get_ref() if _host != null else null
	if host != null: host._prune_player_write_slot(slot._key)

func _retire_data() -> void:
	_invalidate_profile()
	_retired = true
	_write_deadline = Time.get_ticks_msec()
	var host: Node = _host.get_ref() if _host != null else null
	for slot_key: String in _owned_slots:
		var ref: WeakRef = _owned_slots[slot_key]
		var slot: WriteSlot = ref.get_ref() if ref != null else null
		if slot != null:
			slot.cached_record.clear()
		if host != null:
			host._prune_player_write_slot(slot_key)
	_owned_slots.clear()
	_set_online(false)

func _disconnect_write_observers() -> void:
	for kind: String in _write_observers:
		var service := _write_observers[kind]
		if not is_instance_valid(service): continue
		for pair: Array in [["write_started", _write_started.bind(kind)], ["write_observed", _write_observed.bind(kind)]]:
			if service.is_connected(pair[0], pair[1]): service.disconnect(pair[0], pair[1])
	_write_observers.clear()

static func _revision_at_least(candidate: String, existing: String) -> bool:
	if existing.is_empty(): return true
	if not candidate.is_valid_int() or not existing.is_valid_int(): return false
	return int(candidate) >= int(existing)

static func _store_cached_record(slot: WriteSlot, wire: Dictionary) -> void:
	if wire.is_empty() or not wire.get("revision") is String:
		return
	var existing_rev := str(slot.cached_record.get("revision", ""))
	if slot.cached_record.is_empty() or _revision_at_least(str(wire.revision), existing_rev):
		slot.cached_record = wire.duplicate(true)

func _cache_slot_record(slot: WriteSlot, wire: Dictionary) -> void:
	if _retired or not _check().ok:
		slot.cached_record.clear()
		return
	_store_cached_record(slot, wire)

static func _wire_record(result: SdkResult) -> Dictionary:
	if result is SdkStorageResult:
		var storage_result := result as SdkStorageResult
		if storage_result.record != null:
			return storage_result.record.to_wire()
	elif result is SdkLeaderboardResult:
		var board_result := result as SdkLeaderboardResult
		if board_result.record != null:
			var raw: Dictionary = board_result.record.to_wire()
			if str(raw.get("key", "")).is_empty(): raw.erase("key")
			return raw
	return {}

static func _result_cancelled(result: SdkResult) -> bool:
	if result is SdkStorageResult: return (result as SdkStorageResult).cancelled
	if result is SdkLeaderboardResult: return (result as SdkLeaderboardResult).cancelled
	return false

func _confirm(slot: WriteSlot) -> SdkResult:
	if slot.pending == null: return SdkResult.new()
	if slot.operation_id.is_empty() or slot.attempt_id.is_empty() or not slot.resolver.is_valid(): return slot.pending.copy()
	var op := slot.operation_id
	var attempt := slot.attempt_id
	var pending_snapshot := slot.pending.copy()
	var result: Variant = await slot.resolver.call(op, attempt)
	if not result is SdkStorageResult and not result is SdkLeaderboardResult: return pending_snapshot
	var terminal: bool = result.ok and result.record != null and result.operation_id == op and result.attempt_id == attempt
	var expired := false
	if not result.ok:
		var receipt: Variant = result.error.details.get("receipt")
		terminal = receipt is Dictionary and receipt.get("status") in ["conflict", "rejected"] and receipt.get("operation_id") == op and receipt.get("attempt_id") == attempt and receipt.get("error_code") == result.error.code
		if not terminal and result.error.code == "OPERATION_EXPIRED" \
				and result.error.details.get("operation_id") == op \
				and result.error.details.get("attempt_id") == attempt \
				and result.error.details.get("write_outcome") == "expired_unknown":
			terminal = true
			expired = true
	if terminal:
		if not result.ok:
			_record_departure_failure(result.error.code)
		slot.pending = null
		slot.resolver = Callable()
		slot.operation_id = ""
		slot.attempt_id = ""
		var wire := _wire_record(result) if result.ok else {}
		if not wire.is_empty():
			_cache_slot_record(slot, wire)
		else:
			slot.cached_record.clear()
	return result.copy() if terminal else pending_snapshot

func _write_rate(kind: String, name: String) -> WriteRate:
	var host: Node = _host.get_ref() if _host != null else null
	return host._player_write_rate(JSON.stringify([_account, kind, name])) if host != null else null

## Warn once per minute when one account's store or board on this server receives
## more than WRITE_RATE_WARNING updates in a minute, counting queued and rejected
## calls and surviving reconnects. Diagnostics only: results, queueing and limits
## are unchanged. No account text.
func _note_write_rate(kind: String, name: String) -> void:
	var rate := _write_rate(kind, name)
	if rate == null: return
	var now := Time.get_ticks_msec()
	rate.recent.append(now)
	if rate.recent.size() > WRITE_RATE_WARNING + 1: rate.recent.pop_front()
	if rate.recent.size() <= WRITE_RATE_WARNING or now - rate.recent[0] >= WRITE_RATE_WINDOW_MS: return
	if rate.warned_at >= 0 and now - rate.warned_at < WRITE_RATE_WINDOW_MS: return
	rate.warned_at = now
	rate.warnings += 1
	push_warning(("[session] Player %s \"%s\" received more than %d updates in 60 seconds. Update it when an "
		+ "important event happens (purchase, reward, unlock); save positions and other frequently "
		+ "changing state with WorldPersistence checkpoints instead.") % ["board" if kind == "board" else "store", name, WRITE_RATE_WARNING])

func _write(kind: String, name: String, action: Callable, resolver: Callable) -> SdkResult:
	var checked := _check(true)
	if not checked.ok: return checked
	if _departure_sealed:
		return SdkResult.new(409, SdkError.new("PLAYER_DATA_CLOSED", "Departure no longer accepts player updates"))
	_note_departed_write()
	_note_write_rate(kind, name)
	var slot := _slot(kind, name)
	if _observed_writes.size() >= 128: return SdkResult.new(429, SdkError.new("CONCURRENCY_LIMITED", "Confirm existing player write outcomes before starting more updates"))
	if slot.queued >= 16: return SdkResult.new(429, SdkError.new("CONCURRENCY_LIMITED", "Too many player updates are queued"))
	slot.queued += 1
	while slot.busy:
		checked = _check(true)
		if not checked.ok:
			slot.queued -= 1
			_prune_slot(slot)
			return checked
		var host: Node = _host.get_ref()
		var tree := host.get_tree() if host != null else null
		if tree == null:
			slot.queued -= 1
			_prune_slot(slot)
			return SdkResult.new(409, SdkError.new("PLAYER_DATA_RETIRED", "Player data belongs to a retired session"))
		await tree.process_frame
	slot.queued -= 1
	checked = _check(true)
	if not checked.ok:
		_prune_slot(slot)
		return checked
	slot.busy = true
	var had_pending := slot.pending != null
	var result := await _confirm(slot)
	checked = _check(true)
	var expired_pending := had_pending and not result.ok and result.error.code == "OPERATION_EXPIRED"
	if slot.pending == null and checked.ok and not expired_pending:
		var submitted: Variant = await action.call()
		result = submitted if (kind == "store" and submitted is SdkStorageResult) or (kind == "board" and submitted is SdkLeaderboardResult) else SdkResult.new(0, SdkError.new("OUTCOME_UNKNOWN", "A player write requires a typed receipt"))
	elif not checked.ok:
		result = checked
	elif not expired_pending:
		# A previous unresolved update prevented this queued action from running.
		# A later receipt for the previous action cannot confirm both.
		_record_departure_failure("PLAYER_SAVE_UNCONFIRMED")
	if not result.ok and result.error.code != "OUTCOME_UNKNOWN":
		_record_departure_failure(result.error.code)
	# Commit the slot before exposing callbacks, even when its owner retired.
	# Both committed writes and verified cancelled reads return an authoritative
	# record; refresh monotonically only while this Visit is still active.
	if result.ok:
		var wire := _wire_record(result)
		if not wire.is_empty():
			_cache_slot_record(slot, wire)
		else:
			slot.cached_record.clear()
	else:
		slot.cached_record.clear()
	if slot.pending == null and not result.ok and result.error.code == "OUTCOME_UNKNOWN":
		slot.pending = result.copy()
		slot.resolver = resolver
		var operation: Variant = result.error.details.get("operation_id")
		var attempt: Variant = result.error.details.get("attempt_id")
		slot.operation_id = operation if operation is String else ""
		slot.attempt_id = attempt if attempt is String else ""
	slot.busy = false
	_prune_slot(slot)
	checked = _check()
	return result.copy() if checked.ok else checked

static func _is_managed_server_runtime(runtime: Node) -> bool:
	return is_instance_valid(runtime) and runtime.has_method("is_managed") and bool(runtime.call("is_managed"))

static func _map_checkpoints() -> GDScript:
	if _map_checkpoints_script == null:
		_map_checkpoints_script = load(_MAP_CHECKPOINTS_PATH) as GDScript
	return _map_checkpoints_script

func _note_departed_write() -> void:
	if _late_save_warned or _incarnation.is_empty(): return
	var runtime: Node = _runtime.get_ref() if _runtime != null else null
	if not _is_managed_server_runtime(runtime) or not runtime.has_method("world_visit_state"): return
	if runtime.call("world_visit_state", _incarnation) not in ["CLOSED", "EXPIRED", ""]: return
	_late_save_warned = true
	push_warning("[session] Player save started after departure completed. Await final personal saves in SessionServer.start(save_player); a departure signal or timer is not a save barrier. The server still decides write authority.")

## Player Storage handle from [method GamePlayer.get_store] or
## [method GamePlayer.get_world_store]. The key is implied: the player's account
## key, or for a World store the player's key inside the selected World. It has no
## set, delete or list methods; those belong to the shared Store of
## [code]server.storage()[/code]. Update, queue and recovery rules are in
## [method GamePlayer.get_store].
class Store extends RefCounted:
	var _data: GamePlayer
	var _name: String
	var _world := false
	## Created by [method GamePlayer.get_store] and [method GamePlayer.get_world_store];
	## games do not construct it.
	func _init(data: GamePlayer, name: String, world := false) -> void:
		_data = data
		_name = name
		_world = world
	func _key() -> String:
		return _data._world_store_key() if _world else "user_" + _data._account
	func _check(writing := false) -> SdkResult:
		var checked := _data._check(writing)
		if checked.ok and not _world and _name.begins_with(WORLD_STORE_PREFIX):
			return SdkResult.new(400, SdkError.new("INVALID_ARGUMENT", "Store names starting with 'world.' are reserved; use get_world_store()"))
		if checked.ok and _world and _data._world_store_key().is_empty():
			return SdkResult.new(409, SdkError.new("WORLD_STATE_UNAVAILABLE", "A public managed World is required"))
		return checked
	func _raw() -> RefCounted:
		var service := _data._service("store")
		return service.get_store(_name) if service != null else null
	func _error(result: SdkResult) -> SdkStorageResult:
		return SdkStorageResult.failure_result(result.error.code, result.error.message, result.status_code, result.error.details) if not result.ok else SdkStorageResult.failure_result("PLAYER_DATA_RESULT_INVALID", "Player Storage requires a typed result", 502)
	## Read the player's record. [code]result.record.found[/code] is false for a missing
	## or deleted record.
	func get_entry() -> SdkStorageResult:
		var checked := _check()
		if not checked.ok: return _error(checked)
		var raw := _raw()
		if raw == null: return SdkStorageResult.failure_result("STORAGE_UNAVAILABLE", "Runtime Storage is unavailable")
		var reply: Variant = await _data._service("store").read_entry(_name, _key(), _data._incarnation) if _world else await raw.get_entry(_key())
		checked = _data._check()
		if not checked.ok: return _error(checked)
		var typed := SdkStorageResult.from_data(reply) if reply is SdkDataResult else SdkStorageResult.failure_result("PLAYER_DATA_RESULT_INVALID", "Player read requires a Storage result", 502)
		if typed.ok:
			_data._cache_slot_record(_data._slot("store", _name), GamePlayer._wire_record(typed))
		return typed
	## Replace the record with the value [param transform] returns for the current
	## [SdkStorageRecord]; returning [code]null[/code] cancels. The transform runs once and
	## again after each confirmed conflict, at most three times in total, so it must be
	## synchronous and pure.
	func update(transform: Callable) -> SdkStorageResult:
		if not transform.is_valid(): return SdkStorageResult.failure_result("INVALID_TRANSFORM", "Transform must be callable")
		var checked := _check(true)
		if not checked.ok: return _error(checked)
		var raw := _raw()
		if raw == null: return SdkStorageResult.failure_result("STORAGE_UNAVAILABLE", "Runtime Storage is unavailable")
		var convert := func(record: Dictionary) -> Variant:
			if not _data._check(true).ok: return null
			var typed := SdkStorageRecord.from_wire(record)
			return transform.call(typed) if typed != null else null
		var service := _data._service("store")
		var action := func() -> Variant:
			var opts: Dictionary = {"world_visit_id": _data._incarnation} if _world else {}
			var slot := _data._slot("store", _name)
			if not slot.cached_record.is_empty() and service.has_method("update_entry_optimistic"):
				return SdkStorageResult.from_data(await service.update_entry_optimistic(_name, _key(), convert, opts, _data._write_permitted, slot.cached_record.duplicate(true)), true)
			return SdkStorageResult.from_data(await service.update_entry(_name, _key(), convert, opts, _data._write_permitted), true)
		var resolve := func(operation: String, attempt: String) -> Variant: return SdkStorageResult.from_data(await service.resolve_write(_name, _key(), operation, attempt, _data._write_permitted), true)
		var result := await _data._write("store", _name, action, resolve)
		return result.copy() if result is SdkStorageResult else _error(result)
	## Confirm the write on this handle that ended [code]OUTCOME_UNKNOWN[/code], without
	## running the transform again. Takes no arguments: the SDK keeps the operation and
	## attempt IDs for this player and store name (the shared Store's
	## [code]resolve_write(key, operation_id, attempt_id)[/code] is a different call).
	## [code]NO_PENDING_WRITE[/code] when nothing is pending, [code]REQUEST_IN_FLIGHT[/code]
	## while a write is running; same server process and player session only.
	func resolve_write() -> SdkStorageResult:
		var checked := _check()
		if not checked.ok: return _error(checked)
		var slot := _data._slot("store", _name)
		if slot.busy: return SdkStorageResult.failure_result("REQUEST_IN_FLIGHT", "Player write is still active", 409)
		if slot.pending == null: return SdkStorageResult.failure_result("NO_PENDING_WRITE", "Player has no unknown write", 409)
		slot.busy = true
		var result := await _data._confirm(slot)
		slot.busy = false
		_data._prune_slot(slot)
		checked = _data._check()
		return result.copy() if checked.ok and result is SdkStorageResult else _error(checked if not checked.ok else result)

	## Queries a saved operation/attempt pair using this current verified account
	## and Store. Does not replay, clear a pending slot or confirm departure.
	## Re-resolve the Player after rejoin; retired handles remain unusable.
	func query_write(operation_id: String, attempt_id: String) -> SdkStorageReceiptResult:
		var checked := _check()
		if not checked.ok: return SdkStorageReceiptResult.new(checked.status_code, checked.error)
		var service := _data._service("store")
		if service == null: return SdkStorageReceiptResult.failure_result("STORAGE_UNAVAILABLE", "Runtime Storage is unavailable")
		var result: SdkStorageReceiptResult = await service.query_write(_name, _key(), operation_id, attempt_id, _data._incarnation if _world else "")
		checked = _check()
		return result.copy() if checked.ok else SdkStorageReceiptResult.new(checked.status_code, checked.error)

## Player leaderboard handle from [method GamePlayer.get_board]. The player's account
## key is implied and writes carry the verified display name. Score and recovery rules
## are in [method GamePlayer.get_board].
class Board extends RefCounted:
	var _data: GamePlayer
	var _name: String
	## Created by [method GamePlayer.get_board]; games do not construct it.
	func _init(data: GamePlayer, name: String) -> void:
		_data = data
		_name = name
	func _raw() -> RefCounted:
		var service := _data._service("board")
		return service.get_board(_name) if service != null else null
	func _error(result: SdkResult) -> SdkLeaderboardResult:
		return SdkLeaderboardResult.new(result.status_code, result.error) if not result.ok else SdkLeaderboardResult.new(502, SdkError.new("PLAYER_DATA_RESULT_INVALID", "Player leaderboard requires a typed result"))
	## Read the player's settled score record. Check [code]found[/code] before reading
	## [code]value[/code]: a missing record's value is 0.
	func get_entry() -> SdkLeaderboardResult:
		var checked := _data._check()
		if not checked.ok: return _error(checked)
		var raw := _raw()
		if raw == null: return SdkLeaderboardResult.new(503, SdkError.new("STORAGE_UNAVAILABLE", "Runtime leaderboard is unavailable"))
		var result: Variant = await raw.get_entry("user_" + _data._account)
		checked = _data._check()
		if not checked.ok: return _error(checked)
		if result is SdkLeaderboardResult and result.ok:
			_data._cache_slot_record(_data._slot("board", _name), GamePlayer._wire_record(result))
		return result.copy() if result is SdkLeaderboardResult else SdkLeaderboardResult.new(502, SdkError.new("PLAYER_DATA_RESULT_INVALID", "Player read requires a leaderboard result"))
	## Write the integer score [param transform] returns for the current
	## [SdkLeaderboardRecord]; returning [code]null[/code] cancels. The transform runs once
	## and again after each confirmed conflict, at most three times in total, so it must be
	## synchronous and pure.
	func update(transform: Callable, options: Dictionary = {}) -> SdkLeaderboardResult:
		if not transform.is_valid(): return SdkLeaderboardResult.new(400, SdkError.new("INVALID_TRANSFORM", "Transform must be callable"))
		for opt_key: Variant in options:
			if opt_key != "metadata": return SdkLeaderboardResult.new(400, SdkError.new("INVALID_ARGUMENT", "Only metadata is supported"))
		var has_metadata := options.has("metadata")
		var metadata: Variant = null
		if has_metadata and options.metadata != null:
			var encoded := _StorageJSON.encode(options.metadata, _MAX_BOARD_METADATA_BYTES)
			if not encoded.ok: return SdkLeaderboardResult.from_data(encoded)
			metadata = SdkLeaderboardRecord._clone_metadata(options.metadata)
		var checked := _data._check(true)
		if not checked.ok: return _error(checked)
		var raw := _raw()
		if raw == null: return SdkLeaderboardResult.new(503, SdkError.new("STORAGE_UNAVAILABLE", "Runtime leaderboard is unavailable"))
		var convert := func(record: Dictionary) -> Variant:
			return transform.call(SdkLeaderboardRecord.from_wire(record)) if _data._check(true).ok else null
		var service := _data._service("board")
		var write_options := {"display_name": _data._name}
		if has_metadata: write_options["metadata"] = metadata
		var action := func() -> Variant:
			var slot := _data._slot("board", _name)
			if not slot.cached_record.is_empty() and service.has_method("update_score_optimistic"):
				return SdkLeaderboardResult.from_data(await service.update_score_optimistic(_name, "user_" + _data._account, convert, write_options, _data._write_permitted, slot.cached_record.duplicate(true)))
			return SdkLeaderboardResult.from_data(await service.update_score(_name, "user_" + _data._account, convert, write_options, _data._write_permitted))
		var resolve := func(operation: String, attempt: String) -> Variant: return SdkLeaderboardResult.from_data(await service.resolve_write(_name, "user_" + _data._account, operation, attempt, _data._write_permitted))
		var result := await _data._write("board", _name, action, resolve)
		return result.copy() if result is SdkLeaderboardResult else _error(result)
	## Confirm the score write on this handle that ended [code]OUTCOME_UNKNOWN[/code];
	## do not submit the score again. Takes no arguments: the SDK keeps the IDs for this
	## player and board name. [code]NO_PENDING_WRITE[/code] when nothing is pending,
	## [code]REQUEST_IN_FLIGHT[/code] while a write is running; same server process and
	## player session only.
	func resolve_write() -> SdkLeaderboardResult:
		var checked := _data._check()
		if not checked.ok: return _error(checked)
		var slot := _data._slot("board", _name)
		if slot.busy: return SdkLeaderboardResult.new(409, SdkError.new("REQUEST_IN_FLIGHT", "Player write is still active"))
		if slot.pending == null: return SdkLeaderboardResult.new(409, SdkError.new("NO_PENDING_WRITE", "Player has no unknown write"))
		slot.busy = true
		var result := await _data._confirm(slot)
		slot.busy = false
		_data._prune_slot(slot)
		checked = _data._check()
		return result.copy() if checked.ok and result is SdkLeaderboardResult else _error(checked if not checked.ok else result)
	## One page of the board's ranking, highest score first unless [param ascending].
	## [param page_size] is 1 to 100; pass the result's [code]next_cursor[/code] as
	## [param cursor] for the next page, and an empty [code]next_cursor[/code] ends pagination.
	func get_sorted(ascending := false, page_size := 20, cursor := "") -> SdkLeaderboardResult:
		var checked := _data._check()
		if not checked.ok: return _error(checked)
		var raw := _raw()
		if raw == null: return SdkLeaderboardResult.new(503, SdkError.new("STORAGE_UNAVAILABLE", "Runtime leaderboard is unavailable"))
		var result: Variant = await raw.get_sorted(ascending, page_size, null, null, cursor)
		checked = _data._check()
		if not checked.ok: return _error(checked)
		return result.copy() if result is SdkLeaderboardResult else SdkLeaderboardResult.new(502, SdkError.new("PLAYER_DATA_RESULT_INVALID", "Ranking read requires a leaderboard result"))


## The backend validates this derived scope against the current assignment/Visit.
func _world_store_key() -> String:
	var runtime: Node = _runtime.get_ref() if _runtime != null else null
	if not _is_managed_server_runtime(runtime) or not runtime.has_method("game_session_id"): return ""
	var session_id := str(runtime.call("game_session_id"))
	if not session_id.begins_with("world:") or _incarnation.is_empty(): return ""
	if _entry_context != null and _entry_context.kind == "room_run": return ""
	var checkpoints := _map_checkpoints()
	if checkpoints == null: return ""
	return str(checkpoints.call("player_key", checkpoints.call("world_scope", _entry_context, session_id), _account))
