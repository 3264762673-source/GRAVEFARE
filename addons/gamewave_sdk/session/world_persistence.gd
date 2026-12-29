## Optional continuous-session player persistence, server-owned and keyed by
## admitted account identity. No round-end event or client-supplied key is used.
## Add the node to the scene on both server and client with the same name (same RPC
## path), set [member adapter] on the server and pass it as the [code]world_state[/code]
## option of [method SessionServer.start]. Clients may call [method request_progress]
## to observe their own progress status.
##
## The SDK coordinates pre-admission preparation, same-account write serialization,
## unknown-outcome confirmation and late-callback fencing; the key is
## [code]user_<admitted user_id>[/code] outside a managed World, or a stable World/account
## key in the reserved [code]world.[/code] store namespace inside one; it is never
## client-chosen. A failed or unknown save
## cannot become a successful drain receipt. [code]unknown[/code] means a write may have
## committed: the SDK keeps the operation and attempt IDs and confirms the outcome before
## the next write for that account (the pending request lives only in the original
## process); an initial unknown load disables persistence for that visit. Storage
## unavailable or invalid saved data unlocks default-position gameplay, reports
## [code]unavailable[/code] and does not overwrite malformed data; a successful checkpoint
## clears the account's earlier save-failure status. Checkpoints run every thirty seconds
## (the published game parameter [code]checkpoint_interval_seconds[/code], a positive
## number, overrides it) and on departure. A periodic checkpoint is skipped while the
## [method WorldStateAdapter.snapshot] value equals the last successfully saved one.
## Departure and [method flush] skip an untouched first entry after a confirmed empty read.
## Once activation starts its write, departure still waits for confirmation.
## Concurrent sessions of one account use CAS and
## the last committed position wins. Keep persisted values versioned and readable by later
## releases. Not usable together with [code]match_game[/code]; Match games persist through
## [method MatchGame.save].
class_name WorldPersistence
extends Node

const EntryProbe := preload("res://addons/gamewave_sdk/platform/diagnostics/entry_phase_probe.gd")

## Client: emitted with the player's own progress after [method request_progress].
## [param status] is one of [code]loading[/code], [code]loaded[/code], [code]saved[/code],
## [code]unknown[/code] or [code]unavailable[/code]; [param visits] comes from
## [method WorldStateAdapter.display_value]. Emitted with [code]offline[/code] and 0 by [method clear_progress].
signal progress_changed(status: String, visits: int)

## Server: the game's schema and actor capture/restore behavior. Required before
## [method SessionServer.start]; startup fails with [code]WORLD_STATE_CONFIG_INVALID[/code] if null.
var adapter: WorldStateAdapter
var _server: Node
## Name of the Storage store that holds the player records. Defaults to [code]session_players[/code]; inside a managed World the store is [code]world.[/code] followed by this name.
var store_name: String = "session_players"
## Default periodic checkpoint interval in seconds. The published game parameter
## [code]checkpoint_interval_seconds[/code] overrides it.
const CHECKPOINT_SECONDS := 30.0

# Only allocated on an overlapping departure. The whole update owns this
# result, including any intermediate CAS conflicts and subsequent attempts.
class WriteJoin extends RefCounted:
	var entry: WeakRef
	var deadline_ms: int
	var done := false
	var confirmed := false

class Entry extends RefCounted:
	var peer_id: int
	var user_id: String
	var generation: int
	var progress: RefCounted
	var adapter: WorldStateAdapter
	var node: Node
	var status: String = "loading"
	var token: String = ""
	var writable: bool = false
	var restoring: bool = true
	var invalid_record: bool = false
	var owner: WeakRef
	var order: int = 0
	var visit_id: String = ""
	var key: String = ""
	var activation_pending := false
	var updating := false
	var join: WriteJoin
	var unwritten_first_entry := false
	var preparing: bool = false
	var save_result: SdkDataResult
	var write_deadline := 0
	var retired := false
	# Snapshot of the last periodic or final save that produced a valid receipt.
	# Periodic checkpoints skip an unchanged snapshot; departure and flush never do.
	var saved_snapshot: Variant = null
	var has_saved_snapshot := false

class PendingWrite extends RefCounted:
	var operation_id: String
	var attempt_id: String
	var activation_entry: Entry

var _world_entries: Dictionary[String, Entry] = {}
var _world_owned := false
var _world_order := 0
var _runtime: Node
var _store: RefCounted
var _entries: Dictionary[int, Entry] = {}
var _locks: Dictionary[String, Entry] = {}
var _departures: Dictionary[String, int] = {}
var _unknown: Dictionary[String, PendingWrite] = {}
var _generation := 0
var _elapsed := 0.0
var _client_token := ""
var _closing := false
var _jobs := 0
var _failed_accounts: Dictionary[String, bool] = {}

## Bounded graceful shutdown. An abrupt process kill may lose the last interval;
## timeout means unconfirmed, never a successful save receipt. It waits at most five
## seconds and is not a remote World closure or drain receipt; call it after stopping the
## server on a window close request.
func flush() -> bool:
	_closing = true
	for entry: Entry in _entries.values():
		_flush_entry(entry)
	# Hard runtime retirement has already removed World roster entries. Preserve
	# their captured final state for this explicit best-effort local flush.
	for entry: Entry in _world_entries.values():
		if _entries.get(entry.peer_id) == entry: continue
		_flush_entry(entry)
	var deadline := Time.get_ticks_msec() + 5000
	while _jobs > 0 and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	return _jobs == 0 and _unknown.is_empty() and _failed_accounts.is_empty()

func _flush_entry(entry: Entry) -> void:
	_capture(entry)
	if entry.writable and not _can_discard_first_entry(entry):
		_checkpoint(entry, true)

## SDK-owned binding; ordinary callers pass this component in world_state.
func _bind_server(value: Node) -> SdkDataResult:
	# Resolve the concrete authority only at the server binding boundary.
	if not is_instance_valid(value) or not is_instance_of(value, load("res://addons/gamewave_sdk/session/session_server.gd")):
		return SdkDataResult.failure("WORLD_STATE_CONFIG_INVALID", "Persistence needs a SessionServer")
	var result := _bind_runtime(value._runtime)
	if result.ok: _server = value
	return result

## Internal fixture binding; ordinary games use SessionServer.start(world_state).
func _bind_runtime(runtime: Node) -> SdkDataResult:
	if adapter == null or store_name.strip_edges().is_empty() or not is_instance_valid(runtime):
		return SdkDataResult.failure("WORLD_STATE_CONFIG_INVALID", "Persistence needs an adapter, store name and live runtime")
	if is_instance_valid(_runtime):
		return SdkDataResult.failure("WORLD_STATE_ALREADY_BOUND", "Persistence belongs to one runtime incarnation")
	for method: String in ["is_managed", "joined_players", "is_peer_admitted"]:
		if not runtime.has_method(method):
			return SdkDataResult.failure("WORLD_STATE_CONFIG_INVALID", "Persistence runtime is missing " + method)
	for event: String in ["player_joined", "player_left"]:
		if not runtime.has_signal(event):
			return SdkDataResult.failure("WORLD_STATE_CONFIG_INVALID", "Persistence runtime is missing " + event)
	var storage: Variant = runtime.get("storage")
	if not storage is Object or not is_instance_valid(storage) or not storage.has_method("get_store"):
		return SdkDataResult.failure("WORLD_STATE_CONFIG_INVALID", "Persistence requires runtime Storage")
	var store: Variant = storage.call("get_store", ("world." if _managed_world(runtime) else "") + store_name)
	if not store is RefCounted or not store.has_method("update") or not store.has_method("resolve_write"):
		return SdkDataResult.failure("WORLD_STATE_CONFIG_INVALID", "Persistence requires a usable Storage store")
	var managed: bool = runtime.call("is_managed")
	if managed and not runtime.has_method("game_session_id"):
		return SdkDataResult.failure("WORLD_STATE_CONFIG_INVALID", "Managed persistence requires session identity")
	var world_owned: bool = managed and str(runtime.call("game_session_id")).begins_with("world:")
	if world_owned and not runtime.has_method("configure_world_persistence"):
		return SdkDataResult.failure("WORLD_STATE_CONFIG_INVALID", "World runtime has no persistence binding")
	_runtime = runtime
	_store = store
	_world_owned = world_owned
	if _world_owned:
		var owner: Node = runtime.call("_ensure_world_session") if runtime.has_method("_ensure_world_session") else null
		var configured: Variant
		if owner != null:
			configured = owner.configure_persistence(_prepare_world_player, _save_world_player, _discard_unwritten)
		else:
			configured = runtime.call("configure_world_persistence", _prepare_world_player, _save_world_player)
		if not configured is SdkDataResult or not configured.ok:
			_runtime = null
			_store = null
			_world_owned = false
			return configured if configured is SdkDataResult else SdkDataResult.failure("WORLD_STATE_CONFIG_INVALID", "World persistence binding must return SdkDataResult")
	_runtime.player_joined.connect(_joined)
	_runtime.player_left.connect(_left)
	for player: PlatformPlayer in _runtime.joined_players():
		_joined(player)
	return SdkDataResult.success()

## World hooks carry SDK-owned identity; the game never parses admission data.
func _prepare_world_player(player: PlatformPlayer, visit_id: String) -> SdkDataResult:
	var diagnostic := EntryProbe.new("world_persistence_prepare", {"game_session_id": str(_runtime.game_session_id()), "peer_id": player.peer_id, "visit_id": visit_id})
	var entry := Entry.new()
	entry.adapter = adapter
	entry.peer_id = player.peer_id
	entry.user_id = player.user_id
	entry.generation = _generation
	entry.owner = weakref(self)
	_world_order += 1
	entry.order = _world_order
	entry.visit_id = visit_id
	var context: Variant = null
	# Clients also parse this script. Bind the server capability without a concrete type.
	if _runtime.has_method("_entry_context_for_visit"):
		context = _runtime.call("_entry_context_for_visit", visit_id)
	elif _runtime.has_method("world_entry_context"): context = _runtime.world_entry_context(player.peer_id)
	var checkpoints: Script = load("res://addons/gamewave_sdk/session/map_checkpoints.gd")
	entry.key = checkpoints.player_key(checkpoints.world_scope(context, str(_runtime.game_session_id())), player.user_id)
	entry.preparing = true
	if _runtime.has_method("world_transfer_deadline"): entry.write_deadline = _runtime.call("world_transfer_deadline", visit_id)
	_world_entries[visit_id] = entry
	var deadline := Time.get_ticks_msec() + 5000
	if _previous_world_entry(entry): diagnostic.mark("previous_visit_wait_started")
	while _previous_world_entry(entry) and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
		if entry.generation != _generation:
			diagnostic.finish("retired")
			return SdkDataResult.failure("SESSION_STORAGE_RETIRED", "Persistence owner retired")
	diagnostic.mark("previous_visit_wait_returned")
	if _previous_world_entry(entry):
		entry.preparing = false
		entry.status = "unavailable"
		# Nothing was read or written for this candidate. Do not leave a new
		# permanently unwritable owner behind after refusing its preparation.
		_world_entries.erase(visit_id)
		entry.retired = true
		diagnostic.finish("previous_visit_timeout")
		var pending := SdkDataResult.failure("WORLD_PREVIOUS_VISIT_PENDING", "The previous Visit still owns unconfirmed progress", 409)
		pending.error.retryable = true
		return pending
	_entries[player.peer_id] = entry
	if is_instance_valid(_server): _server._world_player(player, visit_id)
	diagnostic.mark("progress_load_started")
	await _load(entry, diagnostic)
	diagnostic.mark("progress_load_returned")
	entry.preparing = false
	diagnostic.finish("ok")
	# Optional Storage failure remains visible and gameplay can use its spawn.
	# The save hook still prevents an unknown/failed write being called drained.
	return SdkDataResult.success()

func _previous_world_entry(entry: Entry) -> bool:
	for previous: Entry in _world_entries.values():
		if previous != entry and previous.user_id == entry.user_id and previous.generation == entry.generation and previous.visit_id != entry.visit_id:
			# Only older owners block. A later preparation must not deadlock the
			# earlier one while both wait for the same account.
			if previous.order < entry.order and (previous.preparing or not _runtime.is_peer_admitted(previous.peer_id)): return true
	return false

func _can_discard_first_entry(entry: Entry) -> bool:
	return entry.unwritten_first_entry and entry.restoring \
		and entry.save_result == null and not _unknown.has(entry.user_id) and not _failed_accounts.has(entry.user_id)

# Terminal cleanup cannot start a checkpoint. Use the same absence proof
# as ordinary departure, scoped to the original, quiescent preparation.
func _discard_unwritten(visit_id: String) -> bool:
	var entry: Entry = _world_entries.get(visit_id)
	if entry == null or entry.generation != _generation or entry.retired or entry.preparing or not _can_discard_first_entry(entry):
		return false
	if _entries.get(entry.peer_id) == entry:
		_entries.erase(entry.peer_id)
	_world_entries.erase(visit_id)
	return true

func _save_world_player(_player: PlatformPlayer, visit_id: String) -> SdkDataResult:
	var entry := _world_entries.get(visit_id) as Entry
	if entry == null:
		return SdkDataResult.success() # An orphan admission never prepared game data.
	_capture(entry)
	if _entries.get(entry.peer_id) == entry:
		_entries.erase(entry.peer_id)
	if not _can_discard_first_entry(entry):
		if not entry.writable:
			return SdkDataResult.failure("SESSION_STORAGE_UNCONFIRMED", "Player progress was not confirmed")
		await _checkpoint(entry, true)
		if entry.save_result == null or _saved_progress(entry.save_result) == null:
			return entry.save_result if entry.save_result != null and not entry.save_result.ok else SdkDataResult.failure("SESSION_STORAGE_UNCONFIRMED", "Save has no valid receipt")
	_world_entries.erase(visit_id)
	return SdkDataResult.success()

## Client: ask the server for this player's progress status. The reply arrives as
## [signal progress_changed], now and after later status changes.
func request_progress() -> void:
	_client_token = Crypto.new().generate_random_bytes(16).hex_encode()
	_request_progress.rpc_id(1, _client_token)

## Client: forget the progress subscription and emit [signal progress_changed] with
## [code]"offline"[/code] and 0.
func clear_progress() -> void:
	_client_token = ""
	progress_changed.emit("offline", 0)

func _joined(player: PlatformPlayer) -> void:
	if _world_owned:
		_activate_transfer_player(_runtime.world_visit_id(player.peer_id))
		return # Preparation staged the value; ACTIVE permits its first write.
	# An earlier departure observer can readmit before our older callback runs.
	# Retire retained entries before installing/loading the new account visit.
	for previous: Entry in _entries.values():
		if previous.peer_id == player.peer_id or (previous.user_id == player.user_id and not _runtime.is_peer_admitted(previous.peer_id)):
			_retire(previous)
	var entry := Entry.new()
	entry.adapter = adapter
	entry.peer_id = player.peer_id
	entry.user_id = player.user_id
	entry.generation = _generation
	entry.owner = weakref(self)
	_entries[entry.peer_id] = entry
	_load(entry)

func _left(player: PlatformPlayer) -> void:
	# A prior departure observer may have readmitted this same peer ID. The
	# current runtime roster wins over the retained older departure notification.
	if is_instance_valid(_runtime) and _runtime.is_peer_admitted(player.peer_id): return
	var entry := _entries.get(player.peer_id) as Entry
	if entry == null or entry.user_id != player.user_id:
		return
	if _world_owned:
		_capture(entry)
		_entries.erase(entry.peer_id)
	else:
		_retire(entry)

func _retire(entry: Entry) -> void:
	if _entries.get(entry.peer_id) != entry: return
	_capture(entry)
	_entries.erase(entry.peer_id)
	if entry.writable:
		_checkpoint(entry, true)

func _current(entry: Entry) -> bool:
	return is_inside_tree() and entry.generation == _generation and _entries.get(entry.peer_id) == entry \
		and is_instance_valid(_runtime) and ((entry.preparing and _world_owned and _runtime.world_visit_state(entry.visit_id) in ["PREPARING", "ACTIVE"]) or _runtime.is_peer_admitted(entry.peer_id))

func _acquire(entry: Entry, departing: bool = false) -> bool:
	while _locks.has(entry.user_id) or (not departing and _departures.get(entry.user_id, 0) > 0):
		await get_tree().process_frame
		if entry.generation != _generation or (not departing and not _current(entry)):
			return false
	if entry.generation != _generation or (not departing and not _current(entry)):
		return false
	_locks[entry.user_id] = entry
	return true

# The lock outlives individual HTTP attempts, including the reads before
# dispatch and between retries. Capture only an automatic World update.
func _join_world_write(visit_id: String, account: String, deadline_ms: int) -> WriteJoin:
	var entry: Entry = _world_entries.get(visit_id)
	if entry == null or not entry.updating or entry.user_id != account or _locks.get(account) != entry or not _activation_owned(entry):
		return null
	if entry.join == null:
		entry.join = WriteJoin.new()
		entry.join.entry = weakref(entry)
		entry.join.deadline_ms = deadline_ms
	return entry.join

func _world_write_current(join: WriteJoin) -> bool:
	var entry: Entry = join.entry.get_ref()
	if entry == null or not _activation_owned(entry): return false
	if join.done: return true
	var storage: Node = _runtime.storage
	if entry.join != join or _locks.get(entry.user_id) != entry or not is_instance_valid(storage): return false
	# While this automatic update holds the account lock, a previous receipt
	# stays in _unknown only through _confirm_previous, before the new GET.
	var pending: PendingWrite = _unknown.get(entry.user_id)
	var store := "world." + store_name
	if pending != null:
		return storage.has_method("_resolving_world_attempt") and storage._resolving_world_attempt(
			entry.visit_id, store, entry.key, pending.operation_id, pending.attempt_id)
	return storage.has_method("_owns_world_update") and storage._owns_world_update(self, store, entry.key)

func _owns_world_write(join: WriteJoin, store: String, operation_id: String, attempt_id: String) -> bool:
	var entry: Entry = join.entry.get_ref()
	if entry == null or entry.join != join or store != "world." + store_name or not _activation_owned(entry): return false
	var pending: PendingWrite = _unknown.get(entry.user_id)
	if pending != null:
		return pending.operation_id == operation_id and pending.attempt_id == attempt_id and _world_write_current(join)
	var storage: Node = _runtime.storage
	return is_instance_valid(storage) and storage.has_method("_owns_world_attempt") \
		and storage._owns_world_attempt(self, entry.visit_id, store, entry.key, operation_id, attempt_id)

func _release(entry: Entry, confirmed := false) -> void:
	if _locks.get(entry.user_id) == entry:
		entry.updating = false
		if entry.join != null:
			entry.join.confirmed = confirmed and _activation_owned(entry)
			entry.join.done = true
			entry.join = null
		_locks.erase(entry.user_id)

func _confirm_previous(entry: Entry) -> SdkDataResult:
	if not _unknown.has(entry.user_id):
		return SdkDataResult.success()
	var pending := _unknown[entry.user_id]
	var key := entry.key if _world_owned else "user_" + entry.user_id
	var result: SdkDataResult
	# A departure can attach its deadline while the receipt GET is in flight.
	# Check it again before Storage replays an unresolved request.
	if entry.updating or entry.write_deadline > 0:
		result = await _store.resolve_write(key, pending.operation_id, pending.attempt_id, _write_allowed.bind(entry))
	else:
		result = await _store.resolve_write(key, pending.operation_id, pending.attempt_id)
	var terminal := result.ok
	if not result.ok:
		var receipt: Variant = result.error.details.get("receipt")
		terminal = receipt is Dictionary and receipt.get("status") in ["conflict", "rejected"] \
			and receipt.get("operation_id") == pending.operation_id and receipt.get("attempt_id") == pending.attempt_id \
			and receipt.get("error_code") == result.error.code
	if entry.generation == _generation and terminal:
		if result.ok and pending.activation_entry != null and _activation_owned(pending.activation_entry) and pending.activation_entry.restoring:
			var confirmed := _saved_progress(result)
			if confirmed == null:
				return SdkDataResult.failure("SESSION_STORAGE_UNCONFIRMED", "Activation receipt has no valid progress")
			# Only an unrestored activation needs this baseline. Never replace
			# actor changes captured after an earlier unknown checkpoint/restore.
			pending.activation_entry.progress = confirmed
		_unknown.erase(entry.user_id)
		return SdkDataResult.success()
	return result

func _load(entry: Entry, diagnostic: RefCounted = null) -> void:
	_jobs += 1
	await _load_owned(entry, diagnostic)
	_jobs -= 1

func _load_owned(entry: Entry, diagnostic: RefCounted = null) -> void:
	if diagnostic != null: diagnostic.mark("storage_lock_started")
	if not await _acquire(entry):
		if diagnostic != null: diagnostic.mark("storage_lock_rejected")
		return
	if diagnostic != null: diagnostic.mark("storage_lock_acquired")
	if diagnostic != null: diagnostic.mark("previous_write_confirm_started")
	var result := await _confirm_previous(entry)
	if diagnostic != null: diagnostic.mark("previous_write_confirm_returned", {"result_status": result.status_code})
	if result.ok and _current(entry):
		if _world_owned:
			# Preparation reads and stages the game value; writes start after ACTIVE.
			if diagnostic != null: diagnostic.mark("progress_read_started")
			var loaded: SdkDataResult = await _runtime.storage.read_entry("world." + store_name, entry.key, entry.visit_id)
			if diagnostic != null: diagnostic.mark("progress_read_returned", {"result_status": loaded.status_code})
			result = loaded
			var saved_record: Dictionary = loaded.data if loaded.ok else {}
			if result.ok and _current(entry):
				var staged: Variant = get_script()._join_value(saved_record, entry)
				if staged != null:
					# Only a validated revision zero proves the row never existed.
					entry.unwritten_first_entry = saved_record.revision == "0"
					result = SdkDataResult.success({"record": {"found": true, "value": staged, "deleted": false, "revision": str(saved_record.get("revision", "0"))}})
					entry.activation_pending = true
				else: result = SdkDataResult.failure("WORLD_STATE_SCHEMA_INVALID", "World progress cannot be staged")
			elif loaded.ok and not entry.retired and entry.generation == _generation and _world_entries.get(entry.visit_id) == entry \
					and is_instance_valid(_runtime) and (_runtime.world_visit_state(entry.visit_id) in ["PREPARING", "CLOSING"] \
					or (_runtime.has_method("_retains_world_read") and _runtime.call("_retains_world_read", entry.visit_id))):
				# The terminal heartbeat may win the race with a disconnected
				# player's read. Preserve only evidence of absence for cleanup.
				var record := _typed_record(saved_record)
				entry.unwritten_first_entry = record != null and record.revision == "0"
		else:
			result = await _store.update("user_" + entry.user_id, get_script()._join_value.bind(entry))
	_remember_unknown(entry, result)
	_release(entry)
	entry.progress = _saved_progress(result)
	if not _current(entry):
		if diagnostic != null: diagnostic.mark("progress_owner_retired")
		return
	entry.writable = entry.progress != null and not entry.invalid_record
	if not entry.writable: entry.unwritten_first_entry = false
	entry.status = "loaded" if entry.writable else "unknown" if not result.ok and result.error.code == "OUTCOME_UNKNOWN" else "unavailable"
	entry.restoring = true
	_publish(entry)
	if diagnostic != null: diagnostic.mark("progress_published", {"result_status": result.status_code})

## Static transforms survive Node destruction. The retained entry only holds a
## weak owner reference, so SDK CAS retries cannot call a freed Node lambda.
static func _join_value(record: Dictionary, entry: Entry, activation: bool = false) -> Variant:
	var owner: Node = entry.owner.get_ref()
	if not is_instance_valid(owner): return null
	var owned: bool = owner._current(entry)
	if activation:
		# A departed peer can still own an already-started ACTIVE write through
		# its retained Visit. Its departure checkpoint waits on this same lock.
		owned = owner._activation_owned(entry)
	if not owned: return null
	var view := _typed_record(record)
	if view == null:
		entry.invalid_record = true
		return null
	var value: Variant = entry.adapter.enter(view)
	if value == null: entry.invalid_record = true
	return value

static func _checkpoint_value(record: Dictionary, entry: Entry, point: Variant) -> Variant:
	var owner: Node = entry.owner.get_ref()
	if not is_instance_valid(owner) or entry.generation != owner._generation: return null
	if owner._world_owned and not owner._closing and (owner._world_entries.get(entry.visit_id) != entry or owner._runtime.world_visit_state(entry.visit_id) not in ["PREPARING", "ACTIVE", "CLOSING"]): return null
	var view := _typed_record(record)
	return entry.adapter.checkpoint(view, point) if view != null else null

static func _typed_record(record: Dictionary) -> SdkStorageRecord:
	return SdkStorageRecord.from_wire(record)

func _saved_progress(result: SdkDataResult) -> RefCounted:
	if not result.ok or result.data.get("cancelled") == true or not result.data.get("record") is Dictionary:
		return null
	return adapter.decode(result.data.record.get("value"))

func _remember_unknown(entry: Entry, result: SdkDataResult, activation: bool = false) -> void:
	if entry.generation != _generation or result.ok or result.error.code != "OUTCOME_UNKNOWN":
		return
	var details := result.error.details
	var pending := PendingWrite.new()
	pending.activation_entry = entry if activation else null
	if details.get("operation_id") is String and details.get("attempt_id") is String:
		pending.operation_id = details.operation_id
		pending.attempt_id = details.attempt_id
	# Missing confirmation material also blocks new writes; it cannot establish
	# that a dispatched increment did not commit.
	_unknown[entry.user_id] = pending

func _capture(entry: Entry) -> void:
	if entry.writable and is_instance_valid(entry.node) and not entry.restoring and adapter.ready(entry.node):
		adapter.capture(entry.node, entry.progress)

func _checkpoint(entry: Entry, departing: bool = false) -> void:
	if not departing and _locks.has(entry.user_id):
		return
	_jobs += 1
	if departing: _departures[entry.user_id] = _departures.get(entry.user_id, 0) + 1
	await _checkpoint_owned(entry, departing)
	if departing:
		var remaining: int = _departures[entry.user_id] - 1
		if remaining == 0: _departures.erase(entry.user_id)
		else: _departures[entry.user_id] = remaining
	_jobs -= 1

func _checkpoint_owned(entry: Entry, departing: bool) -> void:
	if not await _acquire(entry, departing):
		return
	# Confirming an earlier receipt can yield before this checkpoint's GET.
	entry.updating = _world_owned and not departing
	var result := await _confirm_previous(entry)
	var point: Variant = null
	if result.ok and entry.generation == _generation:
		# Freeze the snapshot before the asynchronous update: capture() may mutate the
		# returned Dictionary/Array in place while the request is in flight, and the
		# value written and the value remembered as saved must be the same.
		point = _detached_snapshot(adapter.snapshot(entry.progress))
		result = await _runtime.storage.update_entry("world." + store_name, entry.key, get_script()._checkpoint_value.bind(entry, point), {"world_visit_id":entry.visit_id}, _write_allowed.bind(entry)) if _world_owned else await _store.update("user_" + entry.user_id, get_script()._checkpoint_value.bind(entry, point))
	_remember_unknown(entry, result)
	var confirmed := _saved_progress(result) != null
	_release(entry, confirmed and result.data.get("status") == "committed")
	entry.save_result = result
	if not confirmed: _failed_accounts[entry.user_id] = true
	else: _failed_accounts.erase(entry.user_id)
	entry.has_saved_snapshot = confirmed and _comparable_snapshot(point)
	entry.saved_snapshot = point if entry.has_saved_snapshot else null
	if _current(entry):
		entry.status = "saved" if confirmed else "unknown" if not result.ok and result.error.code == "OUTCOME_UNKNOWN" else "unavailable"
		_publish(entry)
	# A departure has no client to acknowledge; retain its unknown receipt in
	# memory and confirm it before this account's next write.

func _process(delta: float) -> void:
	if not is_instance_valid(_runtime): return
	_elapsed += delta
	var interval := CHECKPOINT_SECONDS
	var parameters: Variant = _runtime.get("game_config")
	if parameters is Object and is_instance_valid(parameters) and parameters.has_method("get_value"):
		var value: Variant = parameters.call("get_value", "checkpoint_interval_seconds", CHECKPOINT_SECONDS)
		if (value is int or value is float) and is_finite(float(value)) and float(value) > 0.0:
			interval = float(value)
	var checkpoint := _elapsed >= interval
	if checkpoint: _elapsed = 0.0
	for entry: Entry in _entries.values():
		if not _current(entry) or entry.preparing: continue
		if entry.activation_pending and _world_owned: _activate_transfer_player(entry.visit_id)
		if not is_instance_valid(entry.node):
			entry.node = MoveSync.of(entry.peer_id)
		if is_instance_valid(entry.node):
			if entry.restoring and entry.status != "loading":
				adapter.restore(entry.node, entry.progress)
				entry.restoring = false
		_capture(entry)
		if checkpoint and not _closing and entry.writable and not entry.restoring and is_instance_valid(entry.node) and adapter.ready(entry.node) and not _unchanged_since_save(entry):
			_checkpoint(entry)

# A periodic checkpoint is redundant only when the last save produced a valid
# receipt, no earlier write is failed or unconfirmed, and the adapter's snapshot
# (what a checkpoint saves) equals that saved snapshot by value.
func _unchanged_since_save(entry: Entry) -> bool:
	if not entry.has_saved_snapshot or _unknown.has(entry.user_id) or _failed_accounts.has(entry.user_id):
		return false
	var point: Variant = adapter.snapshot(entry.progress)
	return _comparable_snapshot(point) and point == entry.saved_snapshot

# Objects, callables and other reference-like values cannot be compared by value,
# so their snapshots are always written.
static func _comparable_snapshot(value: Variant) -> bool:
	match typeof(value):
		TYPE_OBJECT, TYPE_CALLABLE, TYPE_SIGNAL, TYPE_RID, TYPE_MAX:
			return false
		TYPE_FLOAT:
			return is_finite(value)
		TYPE_ARRAY:
			for item: Variant in value:
				if not _comparable_snapshot(item): return false
		TYPE_DICTIONARY:
			for key: Variant in value:
				if not _comparable_snapshot(key) or not _comparable_snapshot(value[key]): return false
	return true

static func _detached_snapshot(value: Variant) -> Variant:
	match typeof(value):
		TYPE_ARRAY, TYPE_DICTIONARY:
			return value.duplicate(true)
		TYPE_PACKED_BYTE_ARRAY, TYPE_PACKED_INT32_ARRAY, TYPE_PACKED_INT64_ARRAY, TYPE_PACKED_FLOAT32_ARRAY, TYPE_PACKED_FLOAT64_ARRAY, TYPE_PACKED_STRING_ARRAY, TYPE_PACKED_VECTOR2_ARRAY, TYPE_PACKED_VECTOR3_ARRAY, TYPE_PACKED_COLOR_ARRAY, TYPE_PACKED_VECTOR4_ARRAY:
			return value.duplicate()
	return value

func _write_allowed(entry: Entry) -> bool:
	return is_inside_tree() and entry.generation == _generation and not entry.retired and is_instance_valid(_runtime) and not _runtime.call("is_transport_retired") \
		and (entry.write_deadline <= 0 or Time.get_ticks_msec() < entry.write_deadline) \
		and (entry.join == null or Time.get_ticks_msec() < entry.join.deadline_ms)

func _activation_owned(entry: Entry) -> bool:
	return _world_owned and _world_entries.get(entry.visit_id) == entry and _write_allowed(entry) \
		and _runtime.world_visit_state(entry.visit_id) in ["ACTIVE", "CLOSING"]

func _limit_transfer_player(visit_id: String, deadline_ms: int) -> void:
	var entry: Entry = _world_entries.get(visit_id)
	if entry != null: entry.write_deadline = mini(entry.write_deadline, deadline_ms) if entry.write_deadline > 0 else deadline_ms

func _seal_transfer_player(visit_id: String) -> void:
	var entry: Entry = _world_entries.get(visit_id)
	if entry != null:
		entry.retired = true
		entry.write_deadline = Time.get_ticks_msec()

func _activate_transfer_player(visit_id: String) -> void:
	var entry: Entry = _world_entries.get(visit_id)
	if entry != null and not entry.retired and _runtime.world_visit_id(entry.peer_id) == visit_id and _runtime.is_peer_admitted(entry.peer_id):
		entry.write_deadline = 0
		if entry.activation_pending:
			entry.activation_pending = false
			# Even a pending enter must be confirmed after a disconnect.
			entry.unwritten_first_entry = false
			_activate_world_entry(entry)

## Initial entry is a CAS enter transform, not a checkpoint of a missing row.
## Keep restore gated until this ACTIVE-phase operation has an observable result.
func _activate_world_entry(entry: Entry) -> void:
	_jobs += 1
	entry.status = "loading"
	if await _acquire(entry):
		entry.updating = true
		var result: SdkDataResult = await _runtime.storage.update_entry("world." + store_name, entry.key, get_script()._join_value.bind(entry, true), {"world_visit_id":entry.visit_id}, _write_allowed.bind(entry))
		_remember_unknown(entry, result, true)
		var confirmed := _saved_progress(result)
		# The retained Visit still needs the committed baseline after departure.
		# Install it before releasing the account lock to the waiting checkpoint.
		if confirmed != null and _activation_owned(entry): entry.progress = confirmed
		_release(entry, confirmed != null and result.data.get("status") == "committed")
		if _current(entry):
			entry.status = "loaded" if confirmed != null else "unknown" if not result.ok and result.error.code == "OUTCOME_UNKNOWN" else "unavailable"
			entry.restoring = true
			_publish(entry)
	_jobs -= 1

func _publish(entry: Entry) -> void:
	if _current(entry) and _runtime.is_peer_admitted(entry.peer_id) and not entry.token.is_empty() and entry.peer_id in multiplayer.get_peers():
		_receive_progress.rpc_id(entry.peer_id, entry.token, entry.status, adapter.display_value(entry.progress) if entry.progress != null else 0)

@rpc("any_peer", "call_remote", "reliable")
func _request_progress(token: String) -> void:
	if not multiplayer.is_server() or not is_instance_valid(_runtime) or token.length() != 32: return
	var player: RefCounted = _server.player_for_peer(multiplayer.get_remote_sender_id()) if is_instance_valid(_server) else null
	if player == null: return
	var entry := _entries.get(multiplayer.get_remote_sender_id()) as Entry
	if entry == null or entry.user_id != player.id or not _current(entry): return
	entry.token = token
	_publish(entry)

@rpc("authority", "call_remote", "reliable")
func _receive_progress(token: String, status: String, visits: int) -> void:
	if not _client_token.is_empty() and token == _client_token and status in ["loading", "loaded", "saved", "unknown", "unavailable"] and visits >= 0:
		progress_changed.emit(status, visits)

func _exit_tree() -> void:
	_generation += 1
	if is_instance_valid(_runtime):
		if _runtime.is_connected("player_joined", _joined): _runtime.disconnect("player_joined", _joined)
		if _runtime.is_connected("player_left", _left): _runtime.disconnect("player_left", _left)
	_runtime = null
	_store = null
	_world_owned = false
	_entries.clear()
	_world_entries.clear()
	clear_progress()

static func _managed_world(runtime: Node) -> bool:
	return runtime.is_managed() and runtime.has_method("game_session_id") and str(runtime.game_session_id()).begins_with("world:")
