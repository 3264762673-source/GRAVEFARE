extends Node

## Local assembly observations contain actual backend operation IDs. They never
## enter the wire payload and do not turn an unknown outcome into a receipt.
signal write_started(store: String, key: String, operation_id: String, attempt_id: String)
signal write_observed(store: String, key: String, operation_id: String, attempt_id: String, result: SdkDataResult)

const EntryProbe := preload("res://addons/gamewave_sdk/platform/diagnostics/entry_phase_probe.gd")
const Result := preload("res://addons/gamewave_sdk/platform/contracts/common/sdk_data_result.gd")
const Json := preload("res://addons/gamewave_sdk/platform/contracts/storage/storage_json.gd")
const Store := preload("res://addons/gamewave_sdk/platform/server/storage_store.gd")
const Auth := preload("res://addons/gamewave_sdk/platform/server/storage_auth.gd")
const Http := preload("res://addons/gamewave_sdk/platform/transport/http/http_transport.gd")
const NativeHttp := preload("res://addons/gamewave_sdk/platform/transport/http/storage_http_transport.gd")
const ReadyAck := preload("res://addons/gamewave_sdk/platform/server/runtime_ready_ack.gd")
const RetryAfter := preload("res://addons/gamewave_sdk/platform/contracts/common/retry_after.gd")
const WINDOW_SECONDS := 86400
const _SOFT_SIZE_WARN_WINDOW_MS := 60000
const _CHECKPOINT_PAIR_ROUTE := "/storage/world-checkpoints?key="
const _MAX_TERMINAL_OUTCOMES := 128
const _MAX_PENDING_WRITES := 128
const _SUMMARY_SAMPLES := 8

## Internal process-local observation; pending replay material has a separate owner.
class Outcome extends RefCounted:
	var scope_generation: int
	var result: SdkDataResult
	var write: Dictionary
	func _init(generation: int, observed: SdkDataResult, summary: Dictionary) -> void:
		scope_generation = generation
		result = observed.copy()
		write = summary.duplicate(true)
var _namespace := ""
var _namespace_verified := false
var _migration_callback := Callable()
var _migration_generation := 0
var _migration_polling := false
var _migration_cursor := ""
var _migration_next_poll := 0
var _auth: Node
var _ready_ack: ReadyAck
var _http: Node
var _closed := false
var _write_deadline := 0
var _configuration_generation := 0
var scope_id: String:
	get: return "%d:%d" % [get_instance_id(), _configuration_generation]
var _active: Dictionary = {}
var _outcomes: Dictionary[String, Outcome] = {}
var _terminal_order: Array[String] = []
var _archived_confirmed := 0
var _archived_failed := 0
var _archived_failure: Dictionary = {}
# A busy slot records its World guard owner ID, or zero for other updates.
var _busy_keys: Dictionary[String, int] = {}
var _queued: Dictionary = {}
var _raw_updates: Dictionary[String, int] = {}
var _pending: Dictionary = {}
var _size_warned_at: Dictionary = {}
var _close_deadline := 0
var _configured := false
var _managed_mode := false
var _journal_source: WeakRef
var _journal_source_scope := ""
var _unavailable_reason: SdkDataResult = Result.failure("STORAGE_UNSUPPORTED", "Storage has no runtime configuration")

func _init(shared_auth: Node = null, source: Node = null) -> void:
	_auth = shared_auth if shared_auth != null else Auth.new()
	_http = Http.new() if OS.has_feature("web") else NativeHttp.new()
	if shared_auth == null: add_child(_auth)
	add_child(_http)
	if source != null:
		_ready_ack = source._ready_ack
		_journal_source = weakref(source)
		_journal_source_scope = source.scope_id
		_namespace = source._namespace
		_namespace_verified = source._namespace_verified
		_configured = source._configured
		_managed_mode = source._managed_mode
		_unavailable_reason = source._unavailable_reason.copy() if source._unavailable_reason != null else null
		if source._http is NativeHttp and _http is NativeHttp:
			_http.set_max_connections(source._http.max_connections())

## Internal optional-capability journal. Shares the source credential owner, but
## owns its HTTP requests, replay material, capacity and close summary. It never
## contributes observations or unknown writes to the source's critical journal.
func _isolated_journal() -> Node:
	if _journal_source != null or not _configured or _closed or not is_inside_tree() or not is_instance_valid(_auth): return null
	return load("res://addons/gamewave_sdk/platform/server/storage_service.gd").new(_auth, self)

func _journal_current(writing := false) -> bool:
	if _journal_source == null: return true
	var source: Node = _journal_source.get_ref()
	return is_instance_valid(source) and source.is_inside_tree() and not source.is_queued_for_deletion() \
		and source.scope_id == _journal_source_scope and source._auth == _auth and is_instance_valid(_auth) \
		and (not writing or (not source._closed and (source._write_deadline <= 0 or Time.get_ticks_msec() < source._write_deadline)))

## Internal cancellation of an optional journal. Unknown outcomes remain unknown;
## cancellation never changes the source's critical write evidence.
func _retire_isolated() -> void:
	if _journal_source == null: return
	_closed = true
	_configuration_generation += 1
	_http.close()

## Assembly-owned deadline. Existing operations observe tightening before every
## dispatch; confirmation reads retain their independent close budget.
func limit_write_deadline(deadline_ticks_ms: int) -> void:
	_write_deadline = mini(_write_deadline, deadline_ticks_ms) if _write_deadline > 0 else deadline_ticks_ms

func get_store(name: String) -> RefCounted:
	return Store.new(self, name)

func configure_managed(url: String, context: Dictionary) -> SdkDataResult:
	if _journal_source != null: return Result.failure("STORAGE_UNSUPPORTED", "An isolated journal uses its source configuration")
	_ready_ack = null
	_namespace = str(ProjectSettings.get_setting("gamewave/storage_namespace", ""))
	_namespace_verified = _namespace.is_empty()
	_configuration_generation += 1
	_reset_migration_poll()
	_managed_mode = true
	var result: SdkDataResult = _auth.configure_managed(url, context)
	if result.ok and _auth.kind == "host_proxy" and context.storage_namespace != _namespace:
		result = Result.failure("STORAGE_NAMESPACE_UNSUPPORTED", "Host Storage namespace does not match the frozen release")
	_configured = result.ok
	_unavailable_reason = null if result.ok else result.copy()
	return result

func configure_local_development(url: String, game_id: String, trusted_cli_path: String) -> SdkDataResult:
	if _journal_source != null: return Result.failure("STORAGE_UNSUPPORTED", "An isolated journal uses its source configuration")
	if _managed_mode: return Result.failure("STORAGE_UNSUPPORTED", "Managed Storage cannot use developer credentials")
	if not _is_server(): return Result.failure("NOT_SERVER", "Only a server process may access Storage")
	_namespace = str(ProjectSettings.get_setting("gamewave/storage_namespace", ""))
	_namespace_verified = _namespace.is_empty()
	_configuration_generation += 1
	_reset_migration_poll()
	var result: SdkDataResult = _auth.configure_local_development(url, game_id, trusted_cli_path)
	_configured = result.ok
	_unavailable_reason = null if result.ok else result.copy()
	return result

func _is_server() -> bool:
	return OS.has_feature("dedicated_server") or "--server" in OS.get_cmdline_user_args()

func _validate(store: String, key: String, writing: bool = false) -> SdkDataResult:
	if not _is_server(): return Result.failure("NOT_SERVER", "Only a server process may access Storage")
	if not _journal_current(writing): return Result.failure("CONNECTION_CANCELLED", "Optional Storage source retired")
	if not _configured: return _unavailable_reason.copy()
	if writing and (_closed or (_write_deadline > 0 and Time.get_ticks_msec() >= _write_deadline)): return Result.failure("STORAGE_CLOSED", "Storage rejects new writes after close")
	var pattern := RegEx.create_from_string("^[A-Za-z0-9_.-]{1,64}$")
	if pattern.search(store) == null or store in [".", ".."] or key.to_utf8_buffer().size() not in range(1, 257) or key in [".", ".."]:
		return Result.failure("INVALID_ARGUMENT", "Invalid store or key")
	for i: int in key.length():
		var c := key.unicode_at(i)
		if c < 32 or (c >= 127 and c <= 159): return Result.failure("INVALID_ARGUMENT", "Key contains a control character")
	return Result.success()

func _path(store: String, key: String, suffix: String = "") -> String:
	return "/v1/games/%s/storage/stores/%s/entries%s?key=%s" % [_auth.game_id.uri_encode(), store.uri_encode(), suffix, key.uri_encode()]

func _adopt_admission_connection(pool: RefCounted) -> bool:
	return _managed_mode and _configured and not _closed and _http is NativeHttp \
		and _http.adopt_idle_connection(pool, _auth.base_url)

func sync_player_capacity(player_count: int) -> void:
	if _http is NativeHttp:
		_http.set_max_connections(NativeHttp.RuntimeHTTP.recommended_connections_for_players(player_count))

func read_entry(store: String, key: String, visit_id: String = "") -> SdkDataResult:
	var checked := _validate(store, key)
	if not checked.ok: return checked
	var result := await _request(HTTPClient.METHOD_GET, _path(store, key), "", Time.get_ticks_msec() + 35000, false, false, Callable(), visit_id)
	if result.ok and not _record_valid(result.data): return Result.failure("UNAVAILABLE", "Storage Record is malformed")
	return result

## Internal: STORAGE_CHECKPOINT_PAIR_UNAVAILABLE allows fallback when an older replica lacks this route.
func _read_world_checkpoint_pair(key: String, visit_id: String) -> SdkDataResult:
	var checked := _validate("world.gamewave.map_checkpoint", key)
	if not checked.ok: return checked
	var path: String = "/v1/games/" + _auth.game_id.uri_encode() + _CHECKPOINT_PAIR_ROUTE + key.uri_encode()
	var result := await _request(HTTPClient.METHOD_GET, path, "", Time.get_ticks_msec() + 35000, false, false, Callable(), visit_id)
	if result.ok and (not result.data is Dictionary or not _record_valid(result.data.get("base")) or not _record_valid(result.data.get("pending"))):
		return Result.failure("UNAVAILABLE", "Storage checkpoint pair is malformed")
	return result

func write_entry(store: String, key: String, value: Variant) -> SdkDataResult:
	return await _write_simple(store, key, value, false)

func delete_entry(store: String, key: String) -> SdkDataResult:
	return await _write_simple(store, key, null, true)

func _write_simple(store: String, key: String, value: Variant, deleting: bool, options: Dictionary = {}) -> SdkDataResult:
	var checked := _validate(store, key, true)
	if not checked.ok: return checked
	if not deleting and value == null: return Result.failure("INVALID_ARGUMENT", "Top-level null cannot be stored; use delete")
	var encoded := Json.encode(value)
	if not deleting and not encoded.ok: return encoded
	if not deleting:
		_warn_if_large_value(store, key, str(encoded.data.text).to_utf8_buffer().size())
	var q := {"operation_id": _uuid(), "attempt_id": _uuid(), "attempt_index": 1}
	if not deleting:
		q["value"] = value
		q.merge(options)
	return await _write_attempt(store, key, q, "delete" if deleting else "set", Time.get_ticks_msec() + 35000)

## Applies a transform to the current record. INVALID_TRANSFORM means the callable is missing.
func update_entry(store: String, key: String, transform: Callable, options: Dictionary = {}, guard: Callable = Callable()) -> SdkDataResult:
	# World persistence and map checkpoints call the service directly and
	# join their own guarded operations after the game save.
	if store.begins_with("world.") and not key.begins_with("user_") and not guard.is_null():
		return await _update_entry(store, key, transform, options, guard)
	return await _update_from_store(store, key, transform, options, guard)

func _update_from_store(store: String, key: String, transform: Callable, options: Dictionary, guard: Callable) -> SdkDataResult:
	# Store and Board transforms can queue or read before write_started
	# has an attempt ID. A caller-provided guard need not own a player slot.
	if not key.begins_with("user_") and not store.begins_with("world."):
		return await _update_entry(store, key, transform, options, guard)
	var slot := str(_configuration_generation) + "\n" + key
	_raw_updates[slot] = _raw_updates.get(slot, 0) + 1
	var result := await _update_entry(store, key, transform, options, guard)
	_raw_updates[slot] -= 1
	if _raw_updates[slot] == 0: _raw_updates.erase(slot)
	return result

func _has_raw_update(account_key: String, world_key: Callable) -> bool:
	if _raw_updates.is_empty(): return false
	var prefix := str(_configuration_generation) + "\n"
	if _raw_updates.has(prefix + account_key): return true
	var scoped: String = world_key.call() if world_key.is_valid() else ""
	return not scoped.is_empty() and _raw_updates.has(prefix + scoped)

# Reads before the first CAS or between retries have no live attempt ID.
func _owns_world_update(owner: Node, store: String, key: String) -> bool:
	return _busy_keys.get(store + "\n" + key) == owner.get_instance_id()

# The operation ID identifies an attempt group, not its caller. A queued
# checkpoint must not claim another writer's in-flight CAS on the same key.
func _owns_world_attempt(owner: Node, visit_id: String, store: String, key: String, operation_id: String, attempt_id: String) -> bool:
	return _owns_world_update(owner, store, key) and _matches_world_attempt(visit_id, store, key, operation_id, attempt_id)

# A receipt lookup (including its guarded replay) uses the active operation
# journal, not the update slot. Never wait behind a separate update on this key.
func _resolving_world_attempt(visit_id: String, store: String, key: String, operation_id: String, attempt_id: String) -> bool:
	return not _busy_keys.has(store + "\n" + key) and _matches_world_attempt(visit_id, store, key, operation_id, attempt_id)

func _matches_world_attempt(visit_id: String, store: String, key: String, operation_id: String, attempt_id: String) -> bool:
	var write: Dictionary = _active.get(operation_id, {})
	return not write.is_empty() and write.scope_generation == _configuration_generation \
		and write.kind == "cas" and write.visit_id == visit_id and write.store == store and write.key == key \
		and write.attempt_id == attempt_id

## Internal single-writer personal-store entry that supplies a cached record for attempt 1.
func update_entry_optimistic(store: String, key: String, transform: Callable, options: Dictionary, guard: Callable, optimistic_record: Dictionary) -> SdkDataResult:
	return await _update_entry(store, key, transform, options, guard, "", {}, optimistic_record)

func _update_entry(store: String, key: String, transform: Callable, options: Dictionary, guard: Callable,
		read_revision := "", value: Dictionary = {}, optimistic_record: Dictionary = {}) -> SdkDataResult:
	options = options.duplicate(true)
	var checked := _validate(store, key, true)
	if not checked.ok: return checked
	if read_revision.is_empty() and not transform.is_valid(): return Result.failure("INVALID_TRANSFORM", "Transform must be callable")
	var generation := _configuration_generation
	var deadline := Time.get_ticks_msec() + 35000
	if _write_deadline > 0: deadline = mini(deadline, _write_deadline)
	var slot := store + "\n" + key
	var waiting := int(_queued.get(slot, 0))
	if waiting >= 16: return Result.failure("CONCURRENCY_LIMITED", "Too many updates queued for key", 429)
	_queued[slot] = waiting + 1
	while _busy_keys.has(slot):
		if _closed or Time.get_ticks_msec() >= deadline or (guard.is_valid() and not guard.call()):
			_decrement_queued(slot)
			return Result.failure("STORAGE_CLOSED" if _closed else "UNAVAILABLE", "Update queue deadline expired")
		var tree := get_tree()
		if tree == null:
			_decrement_queued(slot)
			return Result.failure("CONNECTION_CANCELLED", "Storage service left the scene tree")
		await tree.process_frame
	_decrement_queued(slot)
	if generation != _configuration_generation: return Result.failure("CONNECTION_CANCELLED", "Queued update belongs to a retired configuration")
	var visit_id: String = options.get("world_visit_id", "")
	_busy_keys[slot] = guard.get_object_id() if not visit_id.is_empty() and guard.is_valid() else 0
	var diagnostic: RefCounted
	if store == "world.gamewave.map_checkpoint.pending" and not visit_id.is_empty():
		diagnostic = EntryProbe.new("world_pending_checkpoint_storage", {"game_id": _auth.game_id, "visit_id": visit_id})
	var result: SdkDataResult
	if read_revision.is_empty():
		result = await _update(store, key, transform, deadline, options, guard, diagnostic, optimistic_record)
	else:
		result = await _write_checkpoint_revision(store, key, read_revision, value, visit_id, guard, deadline, diagnostic)
	if diagnostic != null:
		diagnostic.finish("ok" if result.ok else result.error.code, {"result_status": result.status_code})
	_busy_keys.erase(slot)
	return result

# Internal checkpoint write. The caller owns the Visit and the earlier read;
# a conflict or uncertain receipt must stay visible to that same caller.
func _compare_exchange_read_revision(store: String, key: String, revision: String, value: Dictionary,
		visit_id: String, guard: Callable, serialize_by_key := false) -> SdkDataResult:
	var checked := _validate(store, key, true)
	if not checked.ok: return checked
	if visit_id.is_empty() or not guard.is_valid() or not _valid_revision(revision):
		return Result.failure("INVALID_ARGUMENT", "A checkpoint revision and current Visit guard are required")
	if not guard.call(): return Result.failure("PLAYER_DATA_RETIRED", "Player write permission ended")
	if serialize_by_key:
		return await _update_entry(store, key, Callable(), {"world_visit_id": visit_id}, guard, revision, value)
	var deadline := Time.get_ticks_msec() + 35000
	if _write_deadline > 0: deadline = mini(deadline, _write_deadline)
	var diagnostic := EntryProbe.new("world_pending_checkpoint_storage", {"game_id": _auth.game_id, "visit_id": visit_id})
	var result := await _write_checkpoint_revision(store, key, revision, value, visit_id, guard, deadline, diagnostic)
	diagnostic.finish("ok" if result.ok else result.error.code, {"result_status": result.status_code})
	return result

func _write_checkpoint_revision(store: String, key: String, revision: String, value: Dictionary,
		visit_id: String, guard: Callable, deadline: int, diagnostic: RefCounted) -> SdkDataResult:
	if not guard.call(): return Result.failure("PLAYER_DATA_RETIRED", "Player write permission ended")
	if _closed or (_write_deadline > 0 and Time.get_ticks_msec() >= _write_deadline):
		return Result.failure("STORAGE_CLOSED", "Storage rejects new update attempts after close")
	if _remaining(deadline) <= 0: return Result.failure("UNAVAILABLE", "Update deadline expired before dispatch")
	var q := {"operation_id": _uuid(), "attempt_id": _uuid(), "attempt_index": 1, "expected_revision": revision, "value": value}
	if diagnostic != null: diagnostic.mark("pending_cas_started", {"request_index": 1})
	var result := await _write_attempt(store, key, q, "cas", deadline, "", guard, visit_id)
	if diagnostic != null: diagnostic.mark("pending_cas_returned", {"request_index": 1, "http_status": result.status_code})
	return result

func _update(store: String, key: String, transform: Callable, deadline: int, options: Dictionary = {}, guard: Callable = Callable(), diagnostic: RefCounted = null, optimistic_record: Dictionary = {}) -> SdkDataResult:
	var visit_id: String = options.get("world_visit_id", "")
	options.erase("world_visit_id")
	var generation := _configuration_generation
	var op := _uuid()
	var last_conflict: SdkDataResult
	for index: int in range(1, 4):
		if generation != _configuration_generation or not _journal_current(true): return Result.failure("CONNECTION_CANCELLED", "Storage update belongs to a retired configuration")
		if guard.is_valid() and not guard.call(): return Result.failure("PLAYER_DATA_RETIRED", "Player write permission ended")
		if _closed or (_write_deadline > 0 and Time.get_ticks_msec() >= _write_deadline): return Result.failure("STORAGE_CLOSED", "Storage rejects new update attempts after close")
		if _remaining(deadline) <= 0: return Result.failure("UNAVAILABLE", "Update deadline expired before dispatch")
		var record: Dictionary
		var used_optimistic := false
		if index == 1 and not optimistic_record.is_empty() and _record_valid(optimistic_record):
			record = optimistic_record
			used_optimistic = true
		else:
			# Conflict receipts can be stale even on the first send of a CAS.
			if diagnostic != null: diagnostic.mark("pending_write_reread_started", {"request_index": index})
			var current := await _request(HTTPClient.METHOD_GET, _path(store, key), "", deadline, false, false, Callable(), visit_id)
			if diagnostic != null: diagnostic.mark("pending_write_reread_returned", {"request_index": index, "http_status": current.status_code})
			if not current.ok: return current
			if not _record_valid(current.data): return Result.failure("UNAVAILABLE", "Storage Record is malformed")
			record = current.data
		if guard.is_valid() and not guard.call(): return Result.failure("PLAYER_DATA_RETIRED", "Player write permission ended")
		if _closed or (_write_deadline > 0 and Time.get_ticks_msec() >= _write_deadline): return Result.failure("STORAGE_CLOSED", "Storage rejects new update attempts after close")
		if _remaining(deadline) <= 0: return Result.failure("UNAVAILABLE", "Update deadline expired before transform")
		var value: Variant = transform.call(record.duplicate(true))
		if generation != _configuration_generation: return Result.failure("CONNECTION_CANCELLED", "Transform replaced its Storage configuration")
		if value == null and used_optimistic:
			# Cancelling skips CAS verification, so verify against a live read before returning cancelled.
			if diagnostic != null: diagnostic.mark("pending_write_reread_started", {"request_index": index})
			var fresh := await _request(HTTPClient.METHOD_GET, _path(store, key), "", deadline, false, false, Callable(), visit_id)
			if diagnostic != null: diagnostic.mark("pending_write_reread_returned", {"request_index": index, "http_status": fresh.status_code})
			if not fresh.ok: return fresh
			if not _record_valid(fresh.data): return Result.failure("UNAVAILABLE", "Storage Record is malformed")
			record = fresh.data
			if guard.is_valid() and not guard.call(): return Result.failure("PLAYER_DATA_RETIRED", "Player write permission ended")
			if _closed or (_write_deadline > 0 and Time.get_ticks_msec() >= _write_deadline): return Result.failure("STORAGE_CLOSED", "Storage rejects new update attempts after close")
			if _remaining(deadline) <= 0: return Result.failure("UNAVAILABLE", "Update deadline expired before transform")
			value = transform.call(record.duplicate(true))
			if generation != _configuration_generation: return Result.failure("CONNECTION_CANCELLED", "Transform replaced its Storage configuration")
		if value == null: return Result.success({"cancelled": true, "record": record})
		var encoded := Json.encode(value)
		if not encoded.ok: return encoded
		_warn_if_large_value(store, key, str(encoded.data.text).to_utf8_buffer().size())
		var q := {"operation_id": op, "attempt_id": _uuid(), "attempt_index": index, "expected_revision": record.revision, "value": value}
		q.merge(options)
		if guard.is_valid() and not guard.call(): return Result.failure("PLAYER_DATA_RETIRED", "Player write permission ended")
		if diagnostic != null: diagnostic.mark("pending_cas_started", {"request_index": index})
		var result := await _write_attempt(store, key, q, "cas", deadline, "", guard, visit_id)
		if diagnostic != null: diagnostic.mark("pending_cas_returned", {"request_index": index, "http_status": result.status_code})
		if result.ok or result.error.code != "CONFLICT": return result
		last_conflict = result
	return Result.failure("CONFLICT", "CAS exhausted three confirmed conflicts", 409, last_conflict.error.details.duplicate(true))

func _decrement_queued(slot: String) -> void:
	var remaining := int(_queued.get(slot, 0)) - 1
	if remaining <= 0:
		_queued.erase(slot)
	else:
		_queued[slot] = remaining

func _expire_pending_write(write: Dictionary) -> SdkDataResult:
	var op: String = write.operation_id
	var attempt: String = write.attempt_id
	var expired := Result.failure("OPERATION_EXPIRED", "Confirmation window has expired", 410, {"operation_id": op, "attempt_id": attempt, "write_outcome": "expired_unknown"})
	_pending.erase(op)
	_remember_outcome(write, expired)
	write_observed.emit(write.store, write.key, op, attempt, expired.copy())
	return expired

func _prune_expired_pending() -> void:
	var now := Time.get_unix_time_from_system()
	for op: String in _pending.keys():
		if _active.has(op): continue
		var write: Dictionary = _pending[op]
		if now >= float(write.get("expires_at", 0)):
			_expire_pending_write(write)

func _write_attempt(store: String, key: String, q: Dictionary, kind: String, deadline: int, original_payload: String = "", guard: Callable = Callable(), visit_id: String = "") -> SdkDataResult:
	# Never evict an uncertain request to admit another mutation. A replay of
	# that same operation still owns its original slot, bytes and Visit.
	if not _pending.has(q.operation_id):
		if _pending.size() >= _MAX_PENDING_WRITES:
			_prune_expired_pending()
		if _pending.size() >= _MAX_PENDING_WRITES:
			return Result.failure("CONCURRENCY_LIMITED", "Confirm pending writes before starting another operation", 429)
	# Keep original bytes and IDs for every transport retry and in-process replay.
	var encoded := Json.encode(q, Json.REQUEST_ENVELOPE_LIMIT_BYTES) if original_payload.is_empty() else Result.success({"text": original_payload})
	if not encoded.ok: return encoded
	var write := {"visit_id": visit_id, "scope_generation": _configuration_generation, "base_url": _auth.base_url, "game_id": _auth.game_id, "store": store, "key": key, "kind": kind, "payload": encoded.data.text, "request": q.duplicate(true), "operation_id": q.operation_id, "attempt_id": q.attempt_id, "expires_at": int(_id_seconds(q.operation_id) + WINDOW_SECONDS)}
	_pending[q.operation_id] = write
	_active[q.operation_id] = write
	write_started.emit(store, key, q.operation_id, q.attempt_id)
	var method := HTTPClient.METHOD_DELETE if kind == "delete" else HTTPClient.METHOD_POST if kind == "cas" else HTTPClient.METHOD_PUT
	var path := _path(store, key, "/compare-exchange" if kind == "cas" else "")
	var result := await _request(method, path, encoded.data.text, deadline, true, false, guard, visit_id)
	if result.ok:
		if not result.data is Dictionary or result.data.get("status") != "committed" or result.data.get("operation_id") != q.operation_id or result.data.get("attempt_id") != q.attempt_id or not _record_valid(result.data.get("record", {})):
			result = _unknown(write, "RESULT_UNCONFIRMED")
	elif result.error.code == "CONFLICT":
		var receipt: Variant = result.error.details.get("receipt")
		if not receipt is Dictionary or receipt.get("status") != "conflict" or receipt.get("operation_id") != q.operation_id or receipt.get("attempt_id") != q.attempt_id or not _record_valid(receipt.get("record")):
			result = _unknown(write, "RESULT_UNCONFIRMED")
	elif not original_payload.is_empty():
		# A replay of an already-unknown write can only settle on a matching
		# terminal receipt; auth/fence/throttle/local rejections prove nothing
		# about the earlier dispatch.
		var receipt: Variant = result.error.details.get("receipt")
		var matching_rejected: bool = receipt is Dictionary and receipt.get("status") == "rejected" \
			and receipt.get("operation_id") == q.operation_id and receipt.get("attempt_id") == q.attempt_id
		if not matching_rejected:
			result = _unknown(write, "RESULT_UNCONFIRMED")
	elif result.error.code == "OUTCOME_UNKNOWN":
		result = _unknown(write, "RESULT_UNCONFIRMED")
	_active.erase(q.operation_id)
	if result.ok or result.error.code != "OUTCOME_UNKNOWN": _pending.erase(q.operation_id)
	_remember_outcome(write, result)
	var observed := result.copy()
	if not observed.ok and observed.error.code != "OUTCOME_UNKNOWN":
		# Definite non-commit on a fresh write or matching conflict/rejected receipt.
		observed.error.details["write_outcome"] = "not_committed"
	write_observed.emit(store, key, q.operation_id, q.attempt_id, observed)
	return result

func _warn_if_large_value(store: String, key: String, actual_bytes: int) -> void:
	if actual_bytes <= Json.SOFT_WARN_BYTES:
		return
	var slot := store + "\n" + key
	var now := Time.get_ticks_msec()
	var prev := int(_size_warned_at.get(slot, -1))
	if prev >= 0 and now - prev < _SOFT_SIZE_WARN_WINDOW_MS:
		return
	for existing_slot: String in _size_warned_at.keys():
		if now - int(_size_warned_at[existing_slot]) >= _SOFT_SIZE_WARN_WINDOW_MS:
			_size_warned_at.erase(existing_slot)
	_size_warned_at[slot] = now
	push_warning(("[storage] Value for store \"%s\" key \"%s\" is %d bytes (soft limit %d bytes, hard limit %d bytes). "
		+ "Keep hot saves compact or split static data into secondary stores.") % [
		store, key, actual_bytes, Json.SOFT_WARN_BYTES, Json.VALUE_LIMIT_BYTES,
	])

# A caller may retire while another caller still needs the same Host acknowledgement.
func _wait_for_runtime_ready(deadline: int, mutation: bool, guard: Callable) -> SdkDataResult:
	var generation := _configuration_generation
	var interrupted := func() -> SdkDataResult:
		if generation != _configuration_generation or not _journal_current(mutation):
			return Result.failure("CONNECTION_CANCELLED", "Storage configuration retired before dispatch")
		if mutation and guard.is_valid() and not guard.call():
			return Result.failure("PLAYER_DATA_RETIRED", "Player write permission ended")
		if mutation and _write_deadline > 0 and Time.get_ticks_msec() >= _write_deadline:
			return Result.failure("STORAGE_CLOSED", "Storage write deadline expired")
		if _remaining(deadline) <= 0:
			return Result.failure("UNAVAILABLE", "Storage deadline expired before dispatch")
		return null
	var limit := mini(deadline, _write_deadline) if mutation and _write_deadline > 0 else deadline
	if _close_deadline > 0: limit = mini(limit, _close_deadline)
	var tree := get_tree()
	if tree == null:
		return Result.failure("CONNECTION_CANCELLED", "Storage service left the scene tree")
	return await _ready_ack.wait(tree, limit, interrupted)

func _mutation_dispatch_allowed(generation: int, deadline: int, guard: Callable) -> bool:
	if not guard.is_null() and (not guard.is_valid() or not guard.call()): return false
	return generation == _configuration_generation and _journal_current(true) and _remaining(deadline) > 0 \
		and (_write_deadline <= 0 or Time.get_ticks_msec() < _write_deadline)

func _request(method: int, path: String, body: String, deadline: int, mutation: bool = false, confirmation_only: bool = false, guard: Callable = Callable(), visit_id: String = "") -> SdkDataResult:
	var generation := _configuration_generation
	if not _journal_current(mutation): return Result.failure("CONNECTION_CANCELLED", "Optional Storage source retired")
	if not confirmation_only and _ready_ack != null and _ready_ack.pending():
		var failure := await _wait_for_runtime_ready(deadline, mutation, guard)
		if failure != null: return failure
	if mutation and not _namespace.is_empty() and not _namespace_verified:
		var verified: SdkDataResult = await _request(HTTPClient.METHOD_GET, _path("_gamewave_namespace", "probe"), "", deadline)
		if generation != _configuration_generation: return Result.failure("CONNECTION_CANCELLED", "Namespace verification owner retired")
		if not verified.ok: return verified
	var origin: String = _auth.base_url
	var uncertain := false
	var last_retryable_error: SdkDataResult = null
	for retry: int in range(3):
		if not _journal_current(mutation): return Result.failure("OUTCOME_UNKNOWN" if uncertain else "CONNECTION_CANCELLED", "Optional Storage source retired")
		if mutation and guard.is_valid() and not guard.call():
			return Result.failure("OUTCOME_UNKNOWN" if uncertain else "PLAYER_DATA_RETIRED", "Player write permission ended")
		if mutation and _write_deadline > 0: deadline = mini(deadline, _write_deadline)
		var remaining := _remaining(deadline, confirmation_only)
		if remaining <= 0: break
		var credential: SdkDataResult = await _auth.credential()
		if generation != _configuration_generation or not _journal_current(mutation): return Result.failure("OUTCOME_UNKNOWN" if uncertain else "CONNECTION_CANCELLED", "Storage configuration changed before dispatch")
		if not credential.ok:
			_unavailable_reason = credential.copy()
			return Result.failure("OUTCOME_UNKNOWN", "Write result is unknown") if uncertain else credential
		_unavailable_reason = null
		if mutation and guard.is_valid() and not guard.call():
			return Result.failure("OUTCOME_UNKNOWN" if uncertain else "PLAYER_DATA_RETIRED", "Player write permission ended")
		if mutation and _write_deadline > 0: deadline = mini(deadline, _write_deadline)
		if _remaining(deadline, confirmation_only) <= 0: break
		var headers := PackedStringArray(["Content-Type: application/json", "Authorization: Bearer " + credential.data.token, "X-GameWave-Credential-Type: " + credential.data.kind, "X-Request-Id: " + _uuid()])
		if not _namespace.is_empty(): headers.append("X-GameWave-Storage-Namespace: " + _namespace)
		if not visit_id.is_empty(): headers.append("X-GameWave-World-Visit: " + visit_id)
		var send: Callable = _http.request
		if mutation and _http is NativeHttp:
			send = send.bind(_mutation_dispatch_allowed.bind(generation, deadline, guard))
		var response: Dictionary = await send.call(method, origin + path, headers, body.to_utf8_buffer(), minf(10.0, float(_remaining(deadline, confirmation_only)) / 1000.0), _uuid(), 0)
		if response.get("dispatch_denied", false):
			if uncertain: return Result.failure("OUTCOME_UNKNOWN", "An earlier write still needs confirmation")
			if generation != _configuration_generation or not _journal_current(true): return Result.failure("CONNECTION_CANCELLED", "Storage configuration retired before dispatch")
			if not guard.is_null() and (not guard.is_valid() or not guard.call()): return Result.failure("PLAYER_DATA_RETIRED", "Player write permission ended")
			return Result.failure("STORAGE_CLOSED", "Storage write deadline expired before dispatch")
		if generation != _configuration_generation or not _journal_current(): return Result.failure("OUTCOME_UNKNOWN" if mutation else "CONNECTION_CANCELLED", "Storage response belongs to a retired configuration")
		# An old replica can return its plain-text 404 before Storage headers
		# or JSON envelopes exist. This fallback is scoped to the pair GET.
		if response.ok and method == HTTPClient.METHOD_GET and path.contains(_CHECKPOINT_PAIR_ROUTE) and int(response.status_code) in [404, 405]:
			return Result.failure("STORAGE_CHECKPOINT_PAIR_UNAVAILABLE", "This replica does not serve checkpoint pairs", int(response.status_code))
		if not response.ok:
			uncertain = uncertain or mutation
			last_retryable_error = null
		else:
			var parsed: Variant = _parse_json(response.body.get_string_from_utf8())
			if not parsed is Dictionary or not parsed.get("ok") is bool or (parsed.ok and not parsed.get("data") is Dictionary) or (not parsed.ok and (not parsed.get("error") is Dictionary or not parsed.error.get("code") is String)):
				uncertain = uncertain or mutation
				last_retryable_error = null
			else:
				var namespace_headers := 0
				for header: String in response.headers:
					if header.to_lower().begins_with("x-gamewave-storage-namespace:"):
						namespace_headers += 1
						if header.get_slice(":", 1).strip_edges() != _namespace: return Result.failure("OUTCOME_UNKNOWN" if mutation else "STORAGE_NAMESPACE_UNSUPPORTED", "Storage namespace does not match the frozen release")
				if not _namespace.is_empty() and namespace_headers != 1: return Result.failure("OUTCOME_UNKNOWN" if mutation else "STORAGE_NAMESPACE_UNSUPPORTED", "Storage namespace is not supported by this backend")
				var protocol := false
				for header: String in response.headers:
					if header.to_lower() == _protocol_header(): protocol = true
				if not protocol: return Result.failure("OUTCOME_UNKNOWN" if mutation else "STORAGE_UNSUPPORTED", "Storage protocol does not match")
				if int(response.status_code) == 401 and _auth.kind == "developer":
					_auth.invalidate_local()
					_unavailable_reason = Result.failure("UNAUTHENTICATED", "Run gamewave_cli auth login for the configured platform")
					if not parsed.ok: parsed.error.message = "Run gamewave_cli auth login for the configured platform"
				# An explicit unknown outcome retains the original journal entry;
				# retrying here could replace it with a later Host fence refusal.
				if int(response.status_code) not in [429, 503] or (not parsed.ok and parsed.error.code == "OUTCOME_UNKNOWN"):
					if uncertain and not parsed.ok and str(parsed.get("error", {}).get("code", "")) != "CONFLICT": return Result.failure("OUTCOME_UNKNOWN", "Earlier write result remains unknown")
					parsed["status_code"] = response.status_code
					var decoded := Result.from_wire(parsed)
					# An undecodable response cannot establish whether a dispatched write committed.
					if not decoded.ok and decoded.error.code == "RESULT_INVALID":
						return Result.failure("OUTCOME_UNKNOWN" if mutation else "UNAVAILABLE", "Storage response is malformed")
					if decoded.ok: _namespace_verified = true
					return decoded
				parsed["status_code"] = response.status_code
				var retryable_decoded := Result.from_wire(parsed)
				if not retryable_decoded.ok and retryable_decoded.error.code != "RESULT_INVALID":
					last_retryable_error = retryable_decoded
				else:
					last_retryable_error = null
					uncertain = uncertain or mutation
		if retry == 2: break
		var delay_ms := int(round((0.5 * pow(2.0, retry) + randf_range(0.0, 0.25)) * 1000.0))
		if response.ok and int(response.status_code) in [429, 503]:
			delay_ms = maxi(delay_ms, RetryAfter.from_headers(response.get("headers", [])))
		if delay_ms >= _remaining(deadline, confirmation_only): break
		var resume_at := Time.get_ticks_msec() + delay_ms
		while Time.get_ticks_msec() < resume_at:
			if generation != _configuration_generation or not _journal_current(mutation):
				return Result.failure("OUTCOME_UNKNOWN" if uncertain else "CONNECTION_CANCELLED", "Storage configuration retired during retry backoff")
			if mutation and not guard.is_null() and (not guard.is_valid() or not guard.call()):
				return Result.failure("OUTCOME_UNKNOWN" if uncertain else "PLAYER_DATA_RETIRED", "Player write permission ended")
			if mutation and _closed:
				return Result.failure("OUTCOME_UNKNOWN", "Earlier write result remains unknown") if uncertain else Result.failure("STORAGE_CLOSED", "Storage closed during retry backoff")
			if mutation and _write_deadline > 0:
				deadline = mini(deadline, _write_deadline)
			if _remaining(deadline, confirmation_only) <= 0:
				break
			var tree := get_tree()
			if tree == null:
				return Result.failure("OUTCOME_UNKNOWN" if uncertain else "CONNECTION_CANCELLED", "Storage service left the scene tree")
			await tree.process_frame
	if not uncertain and last_retryable_error != null:
		return last_retryable_error
	return Result.failure("OUTCOME_UNKNOWN" if mutation else "UNAVAILABLE", "Storage request deadline or retries exhausted")

func _remaining(deadline: int, confirmation_only: bool = false) -> int:
	return mini(deadline, _close_deadline if _close_deadline > 0 and not confirmation_only else deadline) - Time.get_ticks_msec()

func resolve_write(store: String, key: String, op: String, attempt: String, replay_guard: Callable = Callable()) -> SdkDataResult:
	return await _resolve_write(store, key, op, attempt, true, replay_guard)

## Query an existing receipt without local replay material. Only GET is sent;
## pending/unknown receipts do not cause replay or change the local write journal.
func query_write(store: String, key: String, op: String, attempt: String, visit_id: String = "") -> SdkStorageReceiptResult:
	var checked := _validate(store, key)
	if not checked.ok: return SdkStorageReceiptResult.from_data(checked, op, attempt)
	var pattern := RegEx.create_from_string("^[0-9a-f]{8}-[0-9a-f]{4}-7[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$")
	if pattern.search(op) == null or pattern.search(attempt) == null:
		return SdkStorageReceiptResult.failure_result("INVALID_ARGUMENT", "Invalid write identifiers")
	var response := await _request(HTTPClient.METHOD_GET, _path(store, key, "/operations/%s/attempts/%s" % [op.uri_encode(), attempt.uri_encode()]), "", Time.get_ticks_msec() + 35000, false, false, Callable(), visit_id)
	return SdkStorageReceiptResult.from_data(response, op, attempt)

func _resolve_write(store: String, key: String, op: String, attempt: String, explicit_confirmation: bool, replay_guard: Callable = Callable(), confirmation_deadline: int = 0) -> SdkDataResult:
	var checked := _validate(store, key)
	if not checked.ok: return checked
	var pattern := RegEx.create_from_string("^[0-9a-f]{8}-[0-9a-f]{4}-7[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$")
	if pattern.search(op) == null or pattern.search(attempt) == null: return Result.failure("INVALID_ARGUMENT", "Invalid write identifiers")
	var write: Dictionary = _pending.get(op, {})
	if write.is_empty():
		var known: Outcome = _outcomes.get(op)
		if known != null and known.scope_generation == _configuration_generation and known.write.attempt_id == attempt and known.write.store == store and known.write.key == key:
			return known.result.copy()
		return Result.failure("OUTCOME_UNKNOWN", "No in-memory request; cross-process recovery is unsupported", 0, {"reason": "REPLAY_UNAVAILABLE", "operation_id": op, "attempt_id": attempt, "write_outcome": "unknown"})
	if write.get("scope_generation") != _configuration_generation or write.attempt_id != attempt or write.store != store or write.key != key or write.game_id != _auth.game_id or write.base_url != _auth.base_url:
		return Result.failure("INVALID_ARGUMENT", "Write identifiers do not match this request scope")
	if _active.has(op): return _unknown(write, "REQUEST_IN_FLIGHT")
	if Time.get_unix_time_from_system() >= write.expires_at:
		return _expire_pending_write(write)
	_active[op] = write
	var deadline := mini(Time.get_ticks_msec() + 35000, confirmation_deadline) if confirmation_deadline > 0 else Time.get_ticks_msec() + 35000
	var result := await _resolve_pending(write, deadline, explicit_confirmation, replay_guard)
	_active.erase(op)
	_trim_terminal_history()
	write_observed.emit(store, key, op, attempt, result.copy())
	return result

func _resolve_pending(write: Dictionary, deadline: int, explicit_confirmation: bool = false, replay_guard: Callable = Callable()) -> SdkDataResult:
	if write.get("scope_generation") != _configuration_generation: return _unknown(write, "CONFIGURATION_RETIRED")
	var store: String = write.store
	var key: String = write.key
	var op: String = write.operation_id
	var attempt: String = write.attempt_id
	var queried := await _request(HTTPClient.METHOD_GET, _path(store, key, "/operations/%s/attempts/%s" % [op.uri_encode(), attempt.uri_encode()]), "", deadline, false, explicit_confirmation, Callable(), str(write.get("visit_id", "")))
	if not queried.ok: return _unknown(write, "RESULT_UNCONFIRMED")
	if not queried.data is Dictionary or queried.data.get("status") not in ["committed", "conflict", "rejected", "pending", "unknown"]:
		return _unknown(write, "RESULT_UNCONFIRMED")
	var receipt: Dictionary = queried.data
	if receipt.status == "committed":
		if receipt.get("operation_id") != op or receipt.get("attempt_id") != attempt or not _record_valid(receipt.get("record")): return _unknown(write, "RESULT_UNCONFIRMED")
		_pending.erase(op)
		var result := Result.success(receipt)
		_remember_outcome(write, result)
		return result
	if receipt.status in ["conflict", "rejected"]:
		if receipt.get("operation_id") != op or receipt.get("attempt_id") != attempt or not receipt.get("error_code") is String: return _unknown(write, "RESULT_UNCONFIRMED")
		if receipt.status == "conflict" and (receipt.error_code != "CONFLICT" or not _record_valid(receipt.get("record"))): return _unknown(write, "RESULT_UNCONFIRMED")
		_pending.erase(op)
		var result := Result.failure(str(receipt.error_code), "Write has a confirmed terminal result", 409, {"receipt": receipt})
		_remember_outcome(write, result)
		return result
	if not _journal_current(true): return _unknown(write, "CONFIGURATION_RETIRED")
	if _closed: return _unknown(write, "PENDING_TIMEOUT")
	if replay_guard.is_valid() and not replay_guard.call(): return _unknown(write, "PLAYER_DATA_RETIRED")
	var result := await _write_attempt(store, key, write.request, write.kind, deadline, write.payload, replay_guard, str(write.get("visit_id", "")))
	return _unknown(write, "PENDING_TIMEOUT" if receipt.status == "pending" else "RESULT_UNCONFIRMED") if not result.ok and result.error.code == "OUTCOME_UNKNOWN" else result

func _unknown(write: Dictionary, reason: String) -> SdkDataResult:
	return Result.failure("OUTCOME_UNKNOWN", "Save result needs confirmation", 0, {"reason": reason, "operation_id": write.operation_id, "attempt_id": write.attempt_id, "expires_at": write.expires_at, "write_outcome": "unknown"})

func _outcome_category(result: SdkDataResult, write: Dictionary = {}) -> String:
	if result.ok: return "confirmed"
	if result.error.code == "OUTCOME_UNKNOWN": return "unknown"
	# A verified CAS conflict made no mutation; the caller owns the next attempt.
	if result.error.code == "CONFLICT" and result.error.details.get("receipt", {}).get("status") == "conflict": return ""
	# A definite owner-transfer fence made no mutation; another client or server
	# now holds that account's save authority, so this runtime cannot confirm it at drain.
	if result.error.code == "PLAYER_OWNER_FENCED" and _is_owner_transfer_fence(result, write): return ""
	return "failed"

func _is_owner_transfer_fence(result: SdkDataResult, write: Dictionary) -> bool:
	var details: Dictionary = result.error.details
	var reason: String = str(details.get("reason", ""))
	if reason in ["not_current_client", "seat_inactive", "held_elsewhere"]:
		return true
	if not reason.is_empty():
		return false
	var receipt: Variant = details.get("receipt")
	var op: String = str(write.get("operation_id", ""))
	var attempt: String = str(write.get("attempt_id", ""))
	return receipt is Dictionary and not op.is_empty() and not attempt.is_empty() \
		and receipt.get("status") == "rejected" and receipt.get("error_code") == "PLAYER_OWNER_FENCED" \
		and receipt.get("operation_id") is String and receipt.get("operation_id") == op \
		and receipt.get("attempt_id") is String and receipt.get("attempt_id") == attempt

func _remember_outcome(write: Dictionary, result: SdkDataResult) -> void:
	var op: String = write.operation_id
	_outcomes[op] = Outcome.new(write.scope_generation, result, _summary_item(write))
	_terminal_order.erase(op)
	if _outcome_category(result, write) != "unknown": _terminal_order.append(op)
	_trim_terminal_history()

func _trim_terminal_history() -> void:
	while _terminal_order.size() > _MAX_TERMINAL_OUTCOMES:
		var removed := false
		for op: String in _terminal_order:
			if _active.has(op) or _pending.has(op): continue
			var entry: Outcome = _outcomes[op]
			var category := _outcome_category(entry.result, entry.write)
			if category == "confirmed": _archived_confirmed += 1
			elif category == "failed":
				_archived_failed += 1
				if _archived_failure.is_empty():
					_archived_failure = _summary_item(entry.write)
					_archived_failure["error"] = {"code": entry.result.error.code}
			_outcomes.erase(op)
			_terminal_order.erase(op)
			removed = true
			break
		if not removed: break

func _append_summary(summary: Dictionary, category: String, item: Dictionary) -> void:
	summary[category + "_count"] += 1
	if summary[category].size() < _SUMMARY_SAMPLES: summary[category].append(item)

func flush(timeout_ms: int = 20000) -> SdkDataResult:
	var deadline := Time.get_ticks_msec() + clampi(timeout_ms, 1, 20000)
	if _close_deadline > 0: deadline = mini(deadline, _close_deadline)
	return await _flush_until(deadline)

func _flush_until(deadline: int) -> SdkDataResult:
	while (not _active.is_empty() or not _busy_keys.is_empty()) and Time.get_ticks_msec() < deadline:
		var tree := get_tree()
		if tree == null: break
		await tree.process_frame
	var summary := {"confirmed": [], "failed": [], "unknown": [],
		"confirmed_count": _archived_confirmed, "failed_count": _archived_failed, "unknown_count": 0}
	if not _archived_failure.is_empty(): summary.failed.append(_archived_failure.duplicate(true))
	for entry: Outcome in _outcomes.values():
		if _active.has(entry.write.operation_id): continue
		var category := _outcome_category(entry.result, entry.write)
		if category.is_empty(): continue
		var item := _summary_item(entry.write)
		if category == "failed": item["error"] = {"code": entry.result.error.code}
		_append_summary(summary, category, item)
	for write: Dictionary in _active.values(): _append_summary(summary, "unknown", _summary_item(write))
	summary["samples_truncated"] = summary.confirmed_count + summary.failed_count + summary.unknown_count > summary.confirmed.size() + summary.failed.size() + summary.unknown.size()
	return Result.success(summary)

func close(timeout_ms: int = 20000) -> SdkDataResult:
	var confirmation_only := _closed
	_closed = true
	var deadline := Time.get_ticks_msec() + clampi(timeout_ms, 1, 20000)
	_close_deadline = mini(_close_deadline, deadline) if _close_deadline > 0 else deadline
	# Later close calls may read the same unresolved receipts with a fresh bounded
	# read budget. The original write deadline remains sealed, and _closed
	# prevents unknown/pending receipts from resending any mutation.
	var confirmation_deadline := deadline if confirmation_only else _close_deadline
	for entry: Outcome in _outcomes.values():
		if Time.get_ticks_msec() >= confirmation_deadline: break
		if not entry.result.ok and entry.result.error.code == "OUTCOME_UNKNOWN":
			_resolve_write(entry.write.store, entry.write.key, entry.write.operation_id, entry.write.attempt_id, confirmation_only, Callable(), confirmation_deadline)
			while _active.has(entry.write.operation_id) and Time.get_ticks_msec() < confirmation_deadline:
				var tree := get_tree()
				if tree == null: break
				await tree.process_frame
	return await _flush_until(confirmation_deadline)

func _summary_item(write: Dictionary) -> Dictionary:
	return {"visit_id": str(write.get("visit_id", "")), "store": write.store, "key": write.key, "operation_id": write.operation_id, "attempt_id": write.attempt_id, "expires_at": write.expires_at}

func _record_valid(record: Variant) -> bool:
	if not record is Dictionary or not record.get("found") is bool or not record.get("deleted") is bool or not record.has("value") or not record.get("revision") is String: return false
	if record.found and (record.deleted or record.value == null): return false
	if not record.found and record.value != null: return false
	var revision: String = record.revision
	return _valid_revision(revision) and (revision != "0" or not (record.found or record.deleted))

static func _valid_revision(revision: String) -> bool:
	return RegEx.create_from_string("^(0|[1-9][0-9]{0,18})$").search(revision) != null \
		and (revision.length() < 19 or revision <= "9223372036854775807")

static func _uuid() -> String:
	return preload("res://addons/gamewave_sdk/platform/contracts/storage/operation_id.gd").create()

static func _id_seconds(id: String) -> float:
	return float(id.replace("-", "").substr(0, 12).hex_to_int()) / 1000.0

static func _parse_json(text: String) -> Variant:
	var parser := JSON.new()
	return parser.data if parser.parse(text) == OK else null

func _protocol_header() -> String:
	return "x-gamewave-storage-protocol: storage.v1"

## Read-only list shares authentication, deadlines, and generation cancellation
## with get_entry. It does not register indexes or change the write contract.
func list_entries(store: String, options: Dictionary = {}) -> SdkDataResult:
	var checked := _validate(store, "list")
	if not checked.ok: return checked
	var query := PackedStringArray()
	for key: Variant in options:
		if key not in ["prefix", "value_type", "sort_by", "order", "page_size", "include_values", "cursor"]:
			return Result.failure("INVALID_ARGUMENT", "Unknown Storage list option")
		var value: Variant = options[key]
		if key == "page_size":
			if not value is int or value < 1 or value > 100: return Result.failure("INVALID_ARGUMENT", "Page size must be 1-100")
		elif key == "include_values":
			if not value is bool: return Result.failure("INVALID_ARGUMENT", "include_values must be a boolean")
		elif not value is String:
			return Result.failure("INVALID_ARGUMENT", "List option must be a string")
		query.append(str(key).uri_encode() + "=" + str(value).to_lower().uri_encode() if value is bool else str(key).uri_encode() + "=" + str(value).uri_encode())
	if options.get("sort_by", "key") not in ["key", "value", "updated_at"] or options.get("order", "asc") not in ["asc", "desc"]:
		return Result.failure("INVALID_SORT", "Invalid sort order")
	if options.has("value_type") and options.value_type not in ["number", "string", "object", "array", "boolean"]:
		return Result.failure("INVALID_ARGUMENT", "Invalid value type")
	if options.get("sort_by") == "value" and options.get("value_type") not in ["number", "string"]:
		return Result.failure("INVALID_SORT", "Value sorting requires number or string")
	var path := _path(store, "list", "/list").get_slice("?", 0) + "?" + "&".join(query)
	return await _request(HTTPClient.METHOD_GET, path, "", Time.get_ticks_msec() + 35000)


## Read an import receipt using the current verified World persistence Visit.
## An omitted Visit is rejected for isolated managed Storage. Legacy games that
## do not opt into namespaces retain their no-migration result.
func player_migration(account: String, visit_id: String = "") -> PlayerMigrationContext:
	if not _managed_mode or _namespace.is_empty():
		return PlayerMigrationContext.from_result(Result.success({"found": false, "id": "", "namespace": _namespace, "source_namespace": ""}), _namespace)
	if visit_id.is_empty(): return PlayerMigrationContext.from_result(Result.failure("WORLD_VISIT_REQUIRED", "Migration lookup requires the verified persistence Visit"), _namespace)
	var checked := _validate("_gamewave_migrations", account)
	if not checked.ok: return PlayerMigrationContext.from_result(checked, _namespace)
	var path := "/v1/games/%s/storage/migrations/players/%s" % [_auth.game_id.uri_encode(), account.uri_encode()]
	var response := await _request(HTTPClient.METHOD_GET, path, "", Time.get_ticks_msec() + 35000, false, false, Callable(), visit_id)
	if response.ok and response.data.get("account") != account: response = Result.failure("STORAGE_MIGRATION_UNSUPPORTED", "Migration receipt is not bound to this account")
	return PlayerMigrationContext.from_result(response, _namespace)

## Configure a server-only, idempotent delivery callback. Return a successful
## SdkResult only after its account credit is durably confirmed. Unknown results
## retain the entitlement and are retried under the same immutable identity.
func configure_migration_rewards(callback: Callable) -> void:
	_migration_callback = callback
	_reset_migration_poll()

func _reset_migration_poll() -> void:
	_migration_generation += 1
	_migration_cursor = ""
	_migration_polling = false
	_migration_next_poll = 0

func _process(_delta: float) -> void:
	if not _configured or not _managed_mode or _namespace.is_empty() or _closed or not _migration_callback.is_valid() or _migration_polling or Time.get_ticks_msec() < _migration_next_poll: return
	_migration_polling = true
	_poll_migration_rewards()

func _migration_current(generation: int, owner: int) -> bool:
	return not _closed and generation == _configuration_generation and owner == _migration_generation and _migration_callback.is_valid()

func _valid_migration_cursor(value: Variant) -> bool:
	return value is String and (value.is_empty() or RegEx.create_from_string("^sha256:[a-f0-9]{64}$").search(value) != null)

func _poll_migration_rewards() -> void:
	var generation := _configuration_generation
	var owner := _migration_generation
	var path := "/v1/games/%s/storage/migrations/rewards" % _auth.game_id.uri_encode()
	var response := await _request(HTTPClient.METHOD_POST, path + "?cursor=" + _migration_cursor.uri_encode(), "{}", Time.get_ticks_msec() + 35000, true)
	if not _migration_current(generation, owner): return
	var complete: bool = response.ok and response.data.get("namespace") == _namespace and response.data.get("items") is Array and _valid_migration_cursor(response.data.get("next_cursor"))
	var rewards: Array[StorageMigrationReward] = []
	if complete:
		# Validate the entire page before invoking any game callback.
		for wire: Variant in response.data.items:
			var reward := StorageMigrationReward.from_wire(wire, _namespace)
			if reward == null:
				complete = false
				continue
			rewards.append(reward)
	# A failed account retains the page, while other valid items can still
	# settle. No failure may redirect or acknowledge that account's entitlement.
	if not rewards.is_empty():
		for reward: StorageMigrationReward in rewards:
			if not _migration_current(generation, owner): return
			# Game callbacks own mutable typed values. Capture acknowledgement
			# authority before handing the reward to game code.
			var event_id := reward.id
			var confirmation := JSON.stringify({"account": reward.account, "receipt": reward._delivery_receipt})
			var credited: Variant = await _migration_callback.call(reward)
			if not _migration_current(generation, owner): return
			if not credited is SdkResult or not credited.ok:
				complete = false
				continue
			var confirmed := await _request(HTTPClient.METHOD_POST, path + "/" + event_id.uri_encode() + "/confirm", confirmation, Time.get_ticks_msec() + 35000, true)
			if not _migration_current(generation, owner): return
			if not confirmed.ok or confirmed.data.get("confirmed") != true:
				complete = false
	if complete: _migration_cursor = response.data.next_cursor
	_migration_polling = false
	_migration_next_poll = Time.get_ticks_msec() + 1000
