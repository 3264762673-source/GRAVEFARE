## Internal; do not call from game code. The map checkpoint record of each player (session/README.md, "Maps"), owned by SessionServer when map persistence is enabled.
##
## Managed World records use the reserved `world.gamewave.map_checkpoint`
## Storage store and a length-delimited stable World/account key. Every read,
## CAS and replay carries the original Visit. MPS authorizes that Visit under
## the same lock as lifecycle transitions; the loaded revision also fences
## another writer's claim. Local direct mode uses process memory only.
##
## Write outcomes, reported to the transfer endpoint (move_sync_transfer.gd):
## COMMITTED, FENCED (the record moved past the claim), VISIT_CLOSED, REJECTED
## (other proven rejections) and UNCONFIRMED (still unknown at the deadline, or
## unresolvable). An unknown write is confirmed through its receipt, which
## resends the identical attempt while Storage has none, until the deadline.
extends Node

const SdkLog := preload("res://addons/gamewave_sdk/monitoring/sdk_log.gd")
const StorageJson := preload("res://addons/gamewave_sdk/platform/contracts/storage/storage_json.gd")

const CodecScript := preload("res://addons/gamewave_sdk/move_sync/move_sync_state_codec.gd")
const STORE := "world.gamewave.map_checkpoint"
const PENDING_STORE := "world.gamewave.map_checkpoint.pending"
const SCHEMA_VERSION := 1
const TYPED_SCHEMA_VERSION := 2
const HANDOFF_SCHEMA_VERSION := 3
const COMMITTED := "COMMITTED"
const FENCED := "FENCED"
const VISIT_CLOSED := "VISIT_CLOSED"
const REJECTED := "REJECTED"
const UNCONFIRMED := "UNCONFIRMED"
const RETRY_INITIAL := 0.25
const RETRY_MAX := 4.0
## Handler of this record's writes in World transfer retirement evidence.
const HANDLER := "map-checkpoint"
## Storage refusals that end this runtime's or Visit's write permission.
const CLOSED_CODES := ["WORLD_VISIT_REQUIRED", "WORLD_VISIT_EXPIRED", "WORLD_VISIT_PREPARING", "PLAYER_DATA_RETIRED", "STORAGE_CLOSED", "RUNTIME_FENCED", "CONNECTION_CANCELLED"]

## A decoded record.
class Record extends RefCounted:
	var map_name: String
	var transfer_epoch: int
	var state: Dictionary

## One immutable operation binding. A Visit is the managed peer incarnation;
## setup generation and the caller guard also fence runtime replacement/cancel.
class Owner extends RefCounted:
	var runtime: Node
	var generation: int
	var peer_id: int
	var user: String
	var visit: String
	## Storage key of the record, bound with the Visit.
	var key: String
	var managed: bool
	var current: Callable
	var has_guard: bool
	var return_visit := false
	var codec: RefCounted

## The Storage state of one Visit's record: its claim, the write in progress
## and the operations reported in transfer retirement evidence.
class Claim extends RefCounted:
	var visit: String
	var key: String
	## State schema used to decode this record when its revision is refreshed.
	var types: Dictionary = {}
	## Durable envelope read by this Visit: 0 absent, otherwise v1/v2/v3.
	var schema_version := 0
	## Revision read or last committed by this Visit; empty requires a read.
	var revision := ""
	var record: Record
	var sidecar_revision := ""
	var sidecar: Variant = null
	var sidecar_read := false
	var discard_transfer_id := ""
	var busy := false
	var sidecar_busy := false
	## An unresolved write: confirmed only through its own receipt.
	var operation := ""
	var attempt := ""
	var sidecar_operation := ""
	var sidecar_attempt := ""
	var sidecar_unknown := false
	## operation id -> "confirmed", "failed" or "unknown".
	var writes: Dictionary[String, String] = {}
	var receipt_poll_at := 0

var deadline_seconds := 60.0
## Internal opt-in collaborator installed by the existing MoveSync owner. It
## validates complete typed State and never owns Storage, claims or Visit state.
var checkpoint_codec: RefCounted
var _generation := 0

var _runtime_server: Node
## Process-wide fallback store, user_id -> {revision, value}.
var _memory: Dictionary = {}
## Users with a write in flight in this process, user_id -> count.
var _writing: Dictionary = {}
## Managed records, "visit\nuser" -> Claim.
var _claims: Dictionary[String, Claim] = {}
## Visits retiring through a World transfer keep terminal write evidence.
var _transfer_closing: Dictionary[String, bool] = {}
## Visits that refuse new writes; an unresolved write may still be confirmed.
var _sealed: Dictionary[String, bool] = {}
var _terminal_visits: Dictionary[String, bool] = {}


## Bind to [param runtime_server] and set the write [param deadline] in seconds.
## Outside a managed World an in-memory store is used (not durable).
func setup(runtime_server: Node, deadline: float) -> void:
	_generation += 1
	_watch_visits(false)
	_runtime_server = runtime_server
	checkpoint_codec = null
	deadline_seconds = deadline
	_claims.clear()
	_transfer_closing.clear()
	_sealed.clear()
	_terminal_visits.clear()
	_watch_visits(true)
	if not _managed_world():
		SdkLog.warn("session", "[session] map checkpoints use the in-memory store: not durable, for development and tests")


## Read a player's record at entry. Returns {"ok": bool, "record": Record or null}.
## Waits, bounded by the deadline, while an older Visit of the same user still
## has a write in flight in this process (section 8, fencing).
func read(peer_id: int, types: Dictionary, diagnostic: RefCounted = null) -> Dictionary:
	return await _read(_capture_owner(peer_id), types, diagnostic)


func _read(owner: Owner, types: Dictionary, diagnostic: RefCounted = null) -> Dictionary:
	var failed := {"ok": false, "record": null}
	if not _owner_current(owner): return failed
	var until := Time.get_ticks_msec() + int(deadline_seconds * 1000.0)
	if diagnostic != null: diagnostic.mark("prior_checkpoint_write_wait_started")
	while int(_writing.get(owner.user, 0)) > 0 and Time.get_ticks_msec() < until:
		await get_tree().process_frame
		if not _owner_current(owner): return failed
	if diagnostic != null: diagnostic.mark("prior_checkpoint_write_wait_returned")
	if not _owner_current(owner) or int(_writing.get(owner.user, 0)) > 0: return failed
	var value: Variant = null
	var paired := false
	if owner.managed:
		var storage := _storage(owner)
		if storage == null: return failed
		var context: Variant
		if owner.return_visit: context = owner.runtime._entry_context_for_visit(owner.visit)
		elif owner.runtime.has_method("world_entry_context"): context = owner.runtime.world_entry_context(owner.peer_id)
		var read_pending: bool = context is WorldEntryContext and context.checkpoint_protocol == HANDOFF_SCHEMA_VERSION
		var base_record: Dictionary
		var pending_record: Dictionary
		if read_pending and context._checkpoint_pair_read and context.kind == "transfer" and context.data.has("room_run_return") \
				and storage.has_method("_read_world_checkpoint_pair"):
			if diagnostic != null: diagnostic.mark("checkpoint_pair_read_started")
			var pair: SdkDataResult = await storage._read_world_checkpoint_pair(owner.key, owner.visit)
			if diagnostic != null: diagnostic.mark("checkpoint_pair_read_returned", {"http_status": pair.status_code})
			if not _owner_current(owner): return failed
			if pair.ok:
				base_record = pair.data.base
				pending_record = pair.data.pending
				paired = true
			elif pair.status_code not in [404, 405]:
				return failed
		# During a mixed MPS rollout another replica may lack the pair route.
		if base_record.is_empty():
			if diagnostic != null: diagnostic.mark("base_checkpoint_read_started")
			var result: SdkDataResult = await storage.read_entry(STORE, owner.key, owner.visit)
			if diagnostic != null: diagnostic.mark("base_checkpoint_read_returned", {"http_status": result.status_code})
			if not _owner_current(owner) or not result.ok: return failed
			base_record = result.data
		_claim(owner).revision = str(base_record.get("revision", ""))
		value = base_record.get("value") if bool(base_record.get("found", false)) else null
		if read_pending:
			if pending_record.is_empty():
				if diagnostic != null: diagnostic.mark("pending_checkpoint_read_started")
				var pending_result: SdkDataResult = await storage.read_entry(PENDING_STORE, owner.key, owner.visit)
				if diagnostic != null: diagnostic.mark("pending_checkpoint_read_returned", {"http_status": pending_result.status_code})
				if not _owner_current(owner) or not pending_result.ok: return failed
				pending_record = pending_result.data
			_claim(owner).sidecar_revision = str(pending_record.get("revision", ""))
			_claim(owner).sidecar_read = true
			var pending_value: Variant = pending_record.get("value") if bool(pending_record.get("found", false)) else null
			_claim(owner).sidecar = _decode_sidecar(pending_value) if pending_value != null else null
			if pending_value != null and _claim(owner).sidecar == null: return failed
	else:
		value = _memory.get(owner.user)
	var record := _decode(value, types)
	# A typed record that cannot be restored is a failed entry, never an absent
	# save whose required fields may silently fall back to constructor defaults.
	if value is Dictionary and _record_version(value) != SCHEMA_VERSION and record == null:
		return failed
	var claim := _claim(owner)
	claim.types = types.duplicate(true)
	claim.schema_version = _record_version(value) if value is Dictionary else 0
	claim.record = record
	return {"ok": true, "record": record, "sidecar": claim.sidecar, "paired": paired}


## Write `map_name` and `state` for `peer_id` as transfer `epoch`; calls
## `on_done(outcome)` once.
func write(peer_id: int, map_name: String, state: Dictionary, epoch: int, on_done: Callable) -> void:
	var owner := _capture_owner(peer_id)
	var claim := _claim(owner)
	var written_schema := claim.schema_version if claim.schema_version in [SCHEMA_VERSION, TYPED_SCHEMA_VERSION] \
		else (TYPED_SCHEMA_VERSION if checkpoint_codec != null else SCHEMA_VERSION)
	var value := _encode_record_version(map_name, state, epoch, written_schema)
	if value.is_empty():
		on_done.call(REJECTED)
		return
	var outcome := await _write(owner, value)
	if outcome == COMMITTED and _owner_current(owner):
		claim.schema_version = written_schema
		claim.record = _decode(value, claim.types)
		if not claim.discard_transfer_id.is_empty():
			_discard_after_committed_write.call_deferred(owner, claim, claim.discard_transfer_id)
	on_done.call(outcome)


func defer_discard(peer_id: int, transfer_id: String) -> void:
	if transfer_id.is_empty(): return
	var owner := _capture_owner(peer_id)
	_claim(owner).discard_transfer_id = transfer_id


func _discard_after_committed_write(owner: Owner, claim: Claim, transfer_id: String) -> void:
	if not _owner_current(owner) or _claim(owner) != claim or claim.discard_transfer_id != transfer_id:
		return
	var outcome := await _retry_sidecar_marker(owner, transfer_id, "DISCARDED")
	if outcome == COMMITTED and _owner_current(owner) and _claim(owner) == claim:
		claim.discard_transfer_id = ""
	elif outcome != COMMITTED:
		SdkLog.warn("session", "[session] Source sidecar discard remains pending: %s" % outcome)


## Cross-runtime Target preparation. The committed Source value remains intact
## until MPS proves this transfer completed.
func write_pending(peer_id: int, transfer_id: String, map_name: String, state: Dictionary, epoch: int, on_done: Callable) -> void:
	var owner := _capture_owner(peer_id)
	var claim := _claim(owner)
	var context: Variant = owner.runtime.world_entry_context(peer_id) if owner.runtime.has_method("world_entry_context") else null
	if claim.revision.is_empty() or not context is WorldEntryContext \
			or context.checkpoint_protocol != HANDOFF_SCHEMA_VERSION or context.checkpoint_handoff == null \
			or context.checkpoint_handoff.action != CheckpointHandoff.ACTION_PREPARE \
			or context.checkpoint_handoff.transfer_id != transfer_id:
		on_done.call(REJECTED)
		return
	var candidate_schema := claim.schema_version if claim.schema_version in [SCHEMA_VERSION, TYPED_SCHEMA_VERSION] \
		else (TYPED_SCHEMA_VERSION if checkpoint_codec != null else SCHEMA_VERSION)
	var candidate := _encode_record_version(map_name, state, epoch, candidate_schema)
	var value := _encode_sidecar(transfer_id, claim.revision, candidate)
	if candidate.is_empty() or value.is_empty():
		on_done.call(REJECTED)
		return
	var outcome := await _replace_pending_sidecar(owner, value)
	if outcome == COMMITTED and _owner_current(owner):
		claim.sidecar = value
	on_done.call(outcome)


## Idempotently promotes the pending Target selected by an authoritative MPS
## COMPLETED receipt or admission PROMOTE proof. Recovery may call before entry
## has read a claim; supply installed State types for that first read. Success
## requires both the committed main record and the PROMOTED sidecar marker.
func promote_pending(peer_id: int, transfer_id: String, types: Dictionary = {}) -> String:
	return await _promote_pending(_capture_owner(peer_id), transfer_id, types, true)


func _promote_pending(owner: Owner, transfer_id: String, types: Dictionary, allow_direct: bool) -> String:
	var claim := _claim(owner)
	var guard := _sidecar_write_allowed.bind(owner)
	if not guard.call(): return UNCONFIRMED
	if claim.sidecar_unknown:
		var resolved := await _resolve_sidecar_write(claim, owner.generation, guard)
		if not guard.call(): return UNCONFIRMED
		if resolved not in [COMMITTED, FENCED]: return resolved
		if resolved == COMMITTED and claim.sidecar is Dictionary \
				and claim.sidecar.transfer_id == transfer_id and claim.sidecar.status == "PROMOTED":
			return COMMITTED
	if not claim.operation.is_empty():
		var resumed := await _resume_unknown_write(owner, claim)
		if resumed != COMMITTED:
			return resumed
	# The Target can receive the authoritative COMPLETED receipt after another
	# confirmed write advanced this key. Refresh both the durable value and its
	# revision so promotion does not loop forever on a stale CAS claim.
	var direct := false
	if owner.managed:
		var refreshed := await _read(owner, types if not types.is_empty() else claim.types)
		if not bool(refreshed.get("ok", false)):
			return REJECTED
		claim = _claim(owner)
		var storage := _storage(owner)
		direct = allow_direct and bool(refreshed.get("paired", false)) and storage != null \
			and storage.has_method("_compare_exchange_read_revision")
	if claim.sidecar == null or claim.sidecar.transfer_id != transfer_id or claim.sidecar.status not in ["PENDING", "PROMOTED"]:
		return REJECTED
	var value := _sidecar_candidate(claim.sidecar)
	var current_wire := _encode_record_version(claim.record.map_name, claim.record.state, claim.record.transfer_epoch, claim.schema_version) if claim.record != null else {}
	if current_wire == value:
		return await _retry_sidecar_marker(owner, transfer_id, "PROMOTED", direct)
	if claim.revision != claim.sidecar.base_revision:
		# PROMOTE is MPS proof that this Target owns the committed record. If a
		# prior Target Visit already advanced it after the candidate CAS, preserve
		# that newer value and converge only the still-pending marker.
		return await _retry_sidecar_marker(owner, transfer_id, "PROMOTED", direct) if claim.record != null else FENCED
	var outcome := await _write(owner, value, direct)
	if direct and outcome == FENCED and _owner_current(owner):
		return await _promote_pending(owner, transfer_id, types, false)
	if outcome == COMMITTED and _owner_current(owner):
		claim.record = _decode(value, claim.types)
		claim.schema_version = _record_version(value)
		return await _retry_sidecar_marker(owner, transfer_id, "PROMOTED", direct)
	return outcome


func _resume_unknown_write(owner: Owner, claim: Claim) -> String:
	if claim.operation.is_empty():
		return COMMITTED
	if not _owner_current(owner):
		return UNCONFIRMED
	var storage := _storage(owner)
	if storage == null:
		return UNCONFIRMED
	var guard := _owner_current.bind(owner)
	claim.busy = true
	var result: SdkDataResult = await storage.resolve_write(STORE, claim.key, claim.operation, claim.attempt, guard)
	claim.busy = false
	if not _owner_current(owner):
		return UNCONFIRMED
	var outcome := _settle(claim, result, true)
	return UNCONFIRMED if outcome.is_empty() else outcome


func clear_pending(peer_id: int, transfer_id: String) -> String:
	var owner := _capture_owner(peer_id)
	var claim := _claim(owner)
	if claim.sidecar == null:
		return COMMITTED
	if not transfer_id.is_empty() and claim.sidecar.transfer_id != transfer_id:
		return REJECTED
	return await _mark_sidecar(owner, claim.sidecar.transfer_id, "DISCARDED")


func _write_sidecar(owner: Owner, value: Dictionary, use_read_revision := false) -> String:
	if not _owner_current(owner) or not owner.managed: return VISIT_CLOSED
	var claim := _claim(owner)
	if _sealed.has(owner.visit): return VISIT_CLOSED
	if not claim.sidecar_read or claim.sidecar_busy: return REJECTED
	var storage := _storage(owner)
	if storage == null: return REJECTED
	var guard := _sidecar_write_allowed.bind(owner)
	if claim.sidecar_unknown:
		var resumed := await _resolve_sidecar_write(claim, owner.generation, guard)
		if not guard.call(): return UNCONFIRMED
		return (COMMITTED if claim.sidecar == value else FENCED) if resumed == COMMITTED else resumed
	var expected := claim.sidecar_revision
	claim.sidecar_busy = true
	var result: SdkDataResult
	var promoting: bool = value.get("status") == "PROMOTED"
	if use_read_revision and promoting:
		result = await storage._compare_exchange_read_revision(PENDING_STORE, claim.key, expected, value, owner.visit, guard, true)
	elif use_read_revision and storage.has_method("_compare_exchange_read_revision"):
		result = await storage._compare_exchange_read_revision(PENDING_STORE, claim.key, expected, value, owner.visit, guard)
	else:
		var transform := func(record: Dictionary) -> Variant:
			return value.duplicate(true) if str(record.get("revision")) == expected else null
		result = await storage.update_entry(PENDING_STORE, claim.key, transform,
			{"world_visit_id": owner.visit}, guard)
	claim.sidecar_busy = false
	if owner.generation != _generation: return UNCONFIRMED
	var outcome := _settle_sidecar(claim, result, false)
	if not guard.call(): return UNCONFIRMED
	if use_read_revision and promoting and outcome == UNCONFIRMED:
		outcome = await _resolve_sidecar_write(claim, owner.generation, guard)
		if not guard.call(): return UNCONFIRMED
		if outcome == COMMITTED and claim.sidecar != value: return FENCED
	return outcome


func _sidecar_write_allowed(owner: Owner) -> bool:
	return _owner_current(owner) and not _sealed.has(owner.visit)


func _settle_sidecar(claim: Claim, result: SdkDataResult, after_unknown: bool) -> String:
	if not result.ok:
		var details: Dictionary = result.error.details if result.error != null else {}
		if result.error != null and result.error.code == "OUTCOME_UNKNOWN":
			claim.sidecar_unknown = true
			var operation: Variant = details.get("operation_id")
			var attempt: Variant = details.get("attempt_id")
			if operation is String and attempt is String and not operation.is_empty() and not attempt.is_empty():
				claim.sidecar_operation = operation
				claim.sidecar_attempt = attempt
				claim.writes[operation] = "unknown"
			return UNCONFIRMED
		var receipt: Variant = details.get("receipt")
		if after_unknown and not (receipt is Dictionary and receipt.get("status") in ["conflict", "rejected"] \
				and receipt.get("operation_id") == claim.sidecar_operation and receipt.get("attempt_id") == claim.sidecar_attempt):
			return UNCONFIRMED
		return _finish_sidecar(claim, FENCED if result.error != null and result.error.code == "CONFLICT" else REJECTED, "failed")
	var data: Dictionary = result.data if result.data is Dictionary else {}
	if bool(data.get("cancelled", false)):
		if after_unknown: return UNCONFIRMED
		var current: Variant = data.get("record")
		if current is Dictionary:
			claim.sidecar_revision = str(current.get("revision", ""))
			var current_value: Variant = current.get("value") if bool(current.get("found", false)) else null
			claim.sidecar = _decode_sidecar(current_value) if current_value != null else null
		return _finish_sidecar(claim, FENCED, "")
	var record: Variant = data.get("record")
	if not record is Dictionary or str(data.get("operation_id", "")).is_empty() \
			or (after_unknown and (data.get("operation_id") != claim.sidecar_operation or data.get("attempt_id") != claim.sidecar_attempt)):
		claim.sidecar_unknown = true
		return UNCONFIRMED
	claim.sidecar_revision = str(record.get("revision", ""))
	claim.sidecar = _decode_sidecar(record.get("value", {}))
	return _finish_sidecar(claim, COMMITTED, "confirmed", str(data.operation_id))


func _finish_sidecar(claim: Claim, outcome: String, evidence: String, operation := "") -> String:
	if operation.is_empty(): operation = claim.sidecar_operation
	if not operation.is_empty() and not evidence.is_empty():
		claim.writes[operation] = evidence
		if not _transfer_closing.has(claim.visit): claim.writes.erase(operation)
	claim.sidecar_operation = ""
	claim.sidecar_attempt = ""
	claim.sidecar_unknown = false
	return outcome


func _resolve_sidecar_write(claim: Claim, generation: int, replay_guard: Callable) -> String:
	var storage: Variant = _runtime_server.get("storage") if is_instance_valid(_runtime_server) else null
	if generation != _generation or claim.sidecar_busy or claim.sidecar_operation.is_empty() or not storage is Node or not is_instance_valid(storage): return UNCONFIRMED
	claim.sidecar_busy = true
	var result: SdkDataResult = await storage.resolve_write(PENDING_STORE, claim.key, claim.sidecar_operation, claim.sidecar_attempt, replay_guard)
	claim.sidecar_busy = false
	return _settle_sidecar(claim, result, true) if generation == _generation else UNCONFIRMED


func _replace_pending_sidecar(owner: Owner, value: Dictionary) -> String:
	var until := Time.get_ticks_msec() + int(deadline_seconds * 1000.0)
	var delay := RETRY_INITIAL
	while _owner_current(owner):
		var outcome := await _write_sidecar(owner, value, true)
		if outcome == COMMITTED:
			return COMMITTED
		if outcome != FENCED or Time.get_ticks_msec() >= until:
			return outcome
		if not await _refresh_sidecar(owner):
			return outcome
		var current: Variant = _claim(owner).sidecar
		if current is Dictionary and current.transfer_id == value.transfer_id:
			return COMMITTED if current == value else REJECTED
		await get_tree().create_timer(minf(delay, maxf(0.0, (until - Time.get_ticks_msec()) / 1000.0))).timeout
		delay = minf(delay * 2.0, RETRY_MAX)
	return VISIT_CLOSED


func _mark_sidecar(owner: Owner, transfer_id: String, status: String, use_read_revision := false) -> String:
	var claim := _claim(owner)
	if claim.sidecar == null or claim.sidecar.transfer_id != transfer_id: return REJECTED
	if claim.sidecar.status == status:
		return await _resolve_sidecar_write(claim, _generation, _sidecar_write_allowed.bind(owner)) if claim.sidecar_unknown else COMMITTED
	var value: Dictionary = claim.sidecar.duplicate(true)
	value.status = status
	return await _write_sidecar(owner, value, use_read_revision)


func _retry_sidecar_marker(owner: Owner, transfer_id: String, status: String, use_read_revision := false) -> String:
	var until := Time.get_ticks_msec() + int(deadline_seconds * 1000.0)
	var delay := RETRY_INITIAL
	while _sidecar_write_allowed(owner):
		var claim := _claim(owner)
		if claim.sidecar == null or claim.sidecar.transfer_id != transfer_id:
			return REJECTED
		if claim.sidecar.status == status:
			return await _mark_sidecar(owner, transfer_id, status)
		var outcome := await _mark_sidecar(owner, transfer_id, status, use_read_revision)
		if outcome == COMMITTED or not _sidecar_write_allowed(owner):
			return outcome
		if use_read_revision and status == "PROMOTED" and claim.sidecar_unknown: return UNCONFIRMED
		if Time.get_ticks_msec() >= until:
			return outcome
		if not await _refresh_sidecar(owner):
			return outcome
		claim = _claim(owner)
		if claim.sidecar == null or claim.sidecar.transfer_id != transfer_id:
			return REJECTED
		if claim.sidecar.status == status:
			return await _mark_sidecar(owner, transfer_id, status)
		use_read_revision = false
		await get_tree().create_timer(minf(delay, maxf(0.0, (until - Time.get_ticks_msec()) / 1000.0))).timeout
		delay = minf(delay * 2.0, RETRY_MAX)
	return VISIT_CLOSED


func _refresh_sidecar(owner: Owner) -> bool:
	if not _owner_current(owner): return false
	var claim := _claim(owner)
	if claim.sidecar_busy: return false
	var storage := _storage(owner)
	if storage == null: return false
	claim.sidecar_busy = true
	var result: SdkDataResult = await storage.read_entry(PENDING_STORE, claim.key, owner.visit)
	claim.sidecar_busy = false
	if not _owner_current(owner) or not result.ok: return false
	claim.sidecar_revision = str(result.data.get("revision", ""))
	claim.sidecar_read = true
	var value: Variant = result.data.get("value") if bool(result.data.get("found", false)) else null
	claim.sidecar = _decode_sidecar(value) if value != null else null
	return value == null or claim.sidecar != null


func _write(owner: Owner, value: Dictionary, use_read_revision := false) -> String:
	if not _owner_current(owner): return VISIT_CLOSED
	_writing[owner.user] = int(_writing.get(owner.user, 0)) + 1
	var outcome: String
	if owner.managed:
		outcome = await _write_world(owner, value, use_read_revision)
	else:
		outcome = _write_memory(owner.user, value)
	_writing[owner.user] = int(_writing.get(owner.user, 0)) - 1
	if int(_writing[owner.user]) <= 0: _writing.erase(owner.user)
	return outcome


func _write_world(owner: Owner, value: Dictionary, use_read_revision: bool) -> String:
	var claim := _claim(owner)
	if _sealed.has(owner.visit): return VISIT_CLOSED
	# Refused before sending: no claim to commit against, another write of
	# this Visit still running, or an earlier write still unresolved.
	if claim.revision.is_empty() or claim.busy or not claim.operation.is_empty(): return REJECTED
	var storage := _storage(owner)
	if storage == null: return REJECTED
	var expected := claim.revision
	var guard := _owner_current.bind(owner)
	# A transform that sees another revision cancels: never retried (FENCED).
	var transform := func(record: Dictionary) -> Variant:
		return value.duplicate(true) if str(record.get("revision")) == expected else null
	claim.busy = true
	var result: SdkDataResult
	if use_read_revision:
		result = await storage._compare_exchange_read_revision(STORE, claim.key, expected, value, owner.visit, guard, true)
	else:
		result = await storage.update_entry(STORE, claim.key, transform, {"world_visit_id": owner.visit}, guard)
	claim.busy = false
	var until := Time.get_ticks_msec() + int(deadline_seconds * 1000.0)
	var delay := RETRY_INITIAL
	var after_unknown := false
	while true:
		var outcome := _settle(claim, result, after_unknown)
		# An already sent write may have committed for the old owner. Its
		# evidence is kept, but its late success is not published and it is not
		# confirmed for a replacement incarnation.
		if not _owner_current(owner): return UNCONFIRMED
		if not outcome.is_empty(): return outcome
		if Time.get_ticks_msec() >= until: return UNCONFIRMED
		await get_tree().create_timer(minf(delay, maxf(0.0, (until - Time.get_ticks_msec()) / 1000.0))).timeout
		delay = minf(delay * 2.0, RETRY_MAX)
		if not _owner_current(owner): return UNCONFIRMED
		after_unknown = true
		claim.busy = true
		result = await storage.resolve_write(STORE, claim.key, claim.operation, claim.attempt, guard)
		claim.busy = false
	return UNCONFIRMED


## Classify one Storage result of `claim`'s write; empty while it stays unknown
## and can still be confirmed. `after_unknown`: an earlier attempt was unknown,
## so only a receipt proves that nothing committed.
func _settle(claim: Claim, result: SdkDataResult, after_unknown: bool) -> String:
	if result.ok:
		var data: Dictionary = result.data if result.data is Dictionary else {}
		if bool(data.get("cancelled", false)):
			claim.revision = ""
			return _finish(claim, FENCED, "")
		var record: Variant = data.get("record")
		if not record is Dictionary or str(data.get("operation_id", "")).is_empty():
			return _unresolved(claim, data)
		claim.revision = str(record.get("revision", ""))
		return _finish(claim, COMMITTED, "confirmed", str(data.operation_id))
	var error: SdkError = result.error
	var details: Dictionary = error.details if error != null else {}
	if error != null and error.code == "OUTCOME_UNKNOWN":
		return _unresolved(claim, details)
	var receipt: Variant = details.get("receipt")
	var operation := str(receipt.get("operation_id", "")) if receipt is Dictionary else claim.operation
	if error != null and error.code == "CONFLICT":
		claim.revision = ""
		return _finish(claim, FENCED, "failed", operation)
	if after_unknown and not (receipt is Dictionary and receipt.get("status") == "rejected"):
		return UNCONFIRMED
	return _finish(claim, VISIT_CLOSED if error != null and error.code in CLOSED_CODES else REJECTED, "failed", operation)


## An unknown write keeps its operation pending; empty while a receipt lookup
## can still confirm it.
func _unresolved(claim: Claim, details: Dictionary) -> String:
	var operation: Variant = details.get("operation_id")
	var attempt: Variant = details.get("attempt_id")
	if operation is String and attempt is String and not operation.is_empty() and not attempt.is_empty():
		claim.operation = operation
		claim.attempt = attempt
		claim.writes[operation] = "unknown"
	if claim.operation.is_empty() or details.get("reason") == "REPLAY_UNAVAILABLE":
		return UNCONFIRMED
	return ""


func _finish(claim: Claim, outcome: String, evidence: String, operation := "") -> String:
	if operation.is_empty(): operation = claim.operation
	if not operation.is_empty() and not evidence.is_empty():
		claim.writes[operation] = evidence
		if not _transfer_closing.has(claim.visit): claim.writes.erase(operation)
	claim.operation = ""
	claim.attempt = ""
	return outcome


## In one process the writes of a user are serialized by the transfer endpoint,
## so there is no other incarnation to fence: every write commits.
func _write_memory(user: String, value: Dictionary) -> String:
	_memory[user] = value.duplicate(true)
	return COMMITTED


func _decode(value: Variant, types: Dictionary) -> Record:
	if not value is Dictionary:
		return null
	var version := _record_version(value)
	if version not in [SCHEMA_VERSION, TYPED_SCHEMA_VERSION]:
		push_warning("[session] map checkpoint has an unsupported schema version")
		return null
	var map_name: Variant = value.get("map")
	var epoch: Variant = value.get("transfer_epoch")
	if not map_name is String or typeof(epoch) not in [TYPE_INT, TYPE_FLOAT] or int(epoch) < 0:
		SdkLog.warn("session", "[session] map checkpoint does not decode; treated as no record")
		return null
	var state: Variant
	if version == TYPED_SCHEMA_VERSION:
		if value.size() != 4 or not value.has("state") or map_name.is_empty() \
				or not is_finite(float(epoch)) or float(epoch) != floorf(float(epoch)) \
				or not _has_checkpoint_codec():
			push_warning("[session] typed map checkpoint envelope or codec is invalid")
			return null
		state = checkpoint_codec.call("decode_checkpoint", value.state)
		if not state is Dictionary:
			push_warning("[session] typed map checkpoint State does not match the installed schema")
			return null
	else:
		state = CodecScript.decode(value.get("state", {}), types)
	if state == null:
		SdkLog.warn("session", "[session] map checkpoint state does not decode; treated as no record")
		return null
	var record := Record.new()
	record.map_name = map_name
	record.transfer_epoch = int(epoch)
	record.state = state
	return record


func _record_version(value: Dictionary) -> int:
	# Missing schema_version belongs to the pre-versioned legacy representation.
	var version: Variant = value.get("schema_version", SCHEMA_VERSION)
	if typeof(version) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(float(version)) \
			or float(version) != floorf(float(version)):
		return -1
	return int(version)


func _has_checkpoint_codec() -> bool:
	return checkpoint_codec != null and is_instance_valid(checkpoint_codec) \
		and checkpoint_codec.has_method("encode_checkpoint") and checkpoint_codec.has_method("decode_checkpoint")


func _encode_record(map_name: String, state: Dictionary, epoch: int) -> Dictionary:
	if checkpoint_codec == null:
		return _encode_v1(map_name, state, epoch)
	if not _has_checkpoint_codec() or map_name.is_empty() or epoch < 0:
		return {}
	var wire: Variant = checkpoint_codec.call("encode_checkpoint", state)
	if not wire is Dictionary or wire.is_empty():
		return {}
	return {"schema_version": TYPED_SCHEMA_VERSION, "map": map_name, "transfer_epoch": epoch,
		"state": wire}


func _encode_record_version(map_name: String, state: Dictionary, epoch: int, version: int) -> Dictionary:
	if version == SCHEMA_VERSION:
		return _encode_v1(map_name, state, epoch)
	if version == TYPED_SCHEMA_VERSION:
		return _encode_record(map_name, state, epoch)
	return {}


func _encode_sidecar(transfer_id: String, base_revision: String, candidate: Dictionary, status: String = "PENDING") -> Dictionary:
	if transfer_id.is_empty() or base_revision.is_empty() or status not in ["PENDING", "PROMOTED", "DISCARDED"] \
			or _record_version(candidate) not in [SCHEMA_VERSION, TYPED_SCHEMA_VERSION]:
		return {}
	var encoded := StorageJson.encode(candidate)
	if not encoded.ok: return {}
	# Store the hashed bytes as JSON text. Re-parsing a JSON number in Godot can
	# shift its last bit, so re-encoding a numeric object is not a stable digest.
	var candidate_json: String = encoded.data.text
	var digest := _candidate_digest(candidate_json)
	return {"handoff_protocol": HANDOFF_SCHEMA_VERSION, "transfer_id": transfer_id, "status": status,
		"base_revision": base_revision, "base_value_digest": digest,
		"candidate": candidate_json}


func _decode_sidecar(value: Variant) -> Variant:
	if not value is Dictionary or value.size() != 6 or value.get("handoff_protocol") != HANDOFF_SCHEMA_VERSION \
			or not value.get("transfer_id") is String or value.transfer_id.is_empty() \
			or value.get("status") not in ["PENDING", "PROMOTED", "DISCARDED"] \
			or not value.get("base_revision") is String or value.base_revision.is_empty() \
			or not value.get("base_value_digest") is String or value.base_value_digest != _candidate_digest(value.get("candidate")):
		return null
	var candidate := _sidecar_candidate(value)
	if candidate.is_empty() or _record_version(candidate) not in [SCHEMA_VERSION, TYPED_SCHEMA_VERSION]:
		return null
	return value.duplicate(true)


func _candidate_digest(candidate: Variant) -> String:
	if candidate is String:
		return "sha256:" + candidate.sha256_text()
	# Character positions and typed State may contain fractional numbers. Hash
	# the same canonical JSON used by Storage, preserving integer-only digests.
	var encoded := StorageJson.encode(candidate)
	return "sha256:" + str(encoded.data.text).sha256_text() if encoded.ok else ""


func _sidecar_candidate(sidecar: Dictionary) -> Dictionary:
	var candidate: Variant = sidecar.get("candidate")
	if candidate is String:
		if candidate.to_utf8_buffer().size() > 65536: return {}
		candidate = JSON.parse_string(candidate)
	# Older object candidates remain readable with their original digest checks.
	# Validate decoded text too: malformed, nonfinite or deeply nested data fails.
	return candidate.duplicate(true) if candidate is Dictionary and StorageJson.encode(candidate).ok else {}


func _encode_v1(map_name: String, state: Dictionary, epoch: int) -> Dictionary:
	if map_name.is_empty() or epoch < 0:
		return {}
	return {"schema_version": SCHEMA_VERSION, "map": map_name, "transfer_epoch": epoch,
		"state": CodecScript.encode(state)}


func _reconcile(record: Record, sidecar: Variant, context: WorldEntryContext) -> Dictionary:
	if context == null or context.checkpoint_protocol != HANDOFF_SCHEMA_VERSION:
		return {"action": "use_committed", "record": record}
	var proof: CheckpointHandoff = context.checkpoint_handoff
	if proof == null or proof.authority_world_shard_id != context.destination_world_shard_id:
		return {"action": "reject", "record": record}
	if proof.action == CheckpointHandoff.ACTION_NONE:
		return {"action": "use_committed", "record": record}
	if proof.action == CheckpointHandoff.ACTION_DISCARD:
		return {"action": "use_committed", "record": record}
	if sidecar == null or sidecar.transfer_id != proof.transfer_id:
		return {"action": "prepare_pending" if proof.action == CheckpointHandoff.ACTION_PREPARE else "reject", "record": record}
	if proof.action == CheckpointHandoff.ACTION_PREPARE:
		return {"action": "use_pending" if sidecar.status == "PENDING" else "use_committed", "record": record}
	if proof.action == CheckpointHandoff.ACTION_PROMOTE:
		return {"action": "promote_pending" if sidecar.status == "PENDING" else "use_committed", "record": record}
	return {"action": "reject", "record": record}


func _user_of(peer_id: int) -> String:
	if _runtime_server == null or not is_instance_valid(_runtime_server):
		return ""
	if _runtime_server.has_method("world_player_identity"):
		var identity: Variant = _runtime_server.call("world_player_identity", peer_id)
		if identity != null: return str(identity.get("user_id"))
	for player: Variant in _runtime_server.joined_players():
		if not (player is Object) or not is_instance_valid(player):
			continue
		var raw_peer: Variant = (player as Object).get("peer_id")
		if raw_peer is int and int(raw_peer) == peer_id:
			var raw_user: Variant = (player as Object).get("user_id")
			var user := str(raw_user) if raw_user != null else ""
			return user if not user.is_empty() else "peer-%d" % peer_id
	return ""


func _storage(owner: Owner) -> Node:
	var storage: Variant = owner.runtime.get("storage") if is_instance_valid(owner.runtime) else null
	return storage if storage is Node and is_instance_valid(storage) and storage.has_method(&"update_entry") else null


func _key_of(peer_id: int, user: String) -> String:
	var context: Variant = _runtime_server.call(&"world_entry_context", peer_id) if _runtime_server.has_method(&"world_entry_context") else null
	return player_key(world_scope(context, str(_runtime_server.call(&"game_session_id"))), user)


## Private player scope: the logical World instance, otherwise its stable shard.
static func player_key(world: String, account: String) -> String:
	return "%d:%s%d:%s" % [world.to_utf8_buffer().size(), world, account.to_utf8_buffer().size(), account]

static func world_scope(context: Variant, game_session_id: String) -> String:
	var world: String = context.world_instance_id if context is WorldEntryContext else ""
	return world if not world.is_empty() else game_session_id.trim_prefix("world:")


func _claim(owner: Owner) -> Claim:
	var identity := owner.visit + "\n" + owner.user
	if not _claims.has(identity):
		var claim := Claim.new()
		claim.visit = owner.visit
		claim.key = owner.key
		_claims[identity] = claim
	return _claims[identity]


func _managed_world() -> bool:
	if _runtime_server == null or not is_instance_valid(_runtime_server) \
			or not _runtime_server.has_method(&"world_visit_id") or not _runtime_server.has_method(&"is_managed"):
		return false
	var managed: Variant = _runtime_server.is_managed()
	return managed is bool and managed and str(_runtime_server.call(&"game_session_id")).begins_with("world:")

func _capture_owner(peer_id: int, current: Callable = Callable()) -> Owner:
	var owner := Owner.new()
	owner.runtime = _runtime_server
	owner.generation = _generation
	owner.peer_id = peer_id
	owner.user = _user_of(peer_id)
	owner.managed = _managed_world()
	owner.visit = _runtime_server.world_visit_id(peer_id) if owner.managed else ""
	owner.key = _key_of(peer_id, owner.user) if owner.managed else ""
	owner.current = current
	owner.has_guard = not current.is_null()
	owner.codec = checkpoint_codec
	return owner


func _owner_current(owner: Owner) -> bool:
	if owner == null or not is_instance_valid(owner.runtime) or owner.runtime != _runtime_server \
			or owner.generation != _generation or owner.user.is_empty() or owner.codec != checkpoint_codec: return false
	if owner.has_guard and (not owner.current.is_valid() or not owner.current.call()): return false
	if owner.runtime.has_method("is_transport_retired") and owner.runtime.is_transport_retired(): return false
	if owner.managed != _managed_world(): return false
	if owner.return_visit:
		var original: PlatformPlayer = owner.runtime.world_visit_identity(owner.visit)
		return owner.managed and original != null and original.peer_id == owner.peer_id and original.user_id == owner.user
	if owner.user != _user_of(owner.peer_id): return false
	return not owner.managed or (not owner.visit.is_empty() and owner.runtime.world_visit_id(owner.peer_id) == owner.visit)


## Capture the frozen source Character before cross-runtime retirement. The target
## may read this only after the control plane fences the source Visit. Never
## resolve the peer again as the owner of the write following an awaited read.
func save_current(peer_id: int, map_name: String, state: Dictionary, types: Dictionary, current: Callable = Callable(), protocol_override := -1) -> SdkDataResult:
	return await _save_captured(_capture_owner(peer_id, current), map_name, state, types)

func _save_captured(owner: Owner, map_name: String, state: Dictionary, types: Dictionary) -> SdkDataResult:
	var previous := await _read(owner, types)
	if not previous.ok: return SdkDataResult.failure("MAP_CHECKPOINT_READ_FAILED", "Source checkpoint could not be read by its original owner")
	var record: Record = previous.record
	var epoch := record.transfer_epoch + 1 if record != null else 1
	var schema_version := record_schema(record, _claim(owner).schema_version)
	var value := _encode_record_version(map_name, state, epoch, schema_version)
	if value.is_empty():
		return SdkDataResult.failure("MAP_CHECKPOINT_STATE_INVALID", "Source State does not match the installed checkpoint schema")
	var outcome := await _write(owner, value)
	if outcome == COMMITTED and _owner_current(owner):
		_claim(owner).record = _decode(value, types)
		_claim(owner).schema_version = _record_version(value)
	return SdkDataResult.success() if outcome == COMMITTED else SdkDataResult.failure("MAP_CHECKPOINT_SAVE_FAILED", outcome)


func record_schema(_record: Record, schema_version: int) -> int:
	return schema_version if schema_version in [SCHEMA_VERSION, TYPED_SCHEMA_VERSION] \
		else (TYPED_SCHEMA_VERSION if checkpoint_codec != null else SCHEMA_VERSION)


## World transfer retirement (SessionServer): keep the evidence of `visit_id`'s
## terminal writes until the Visit is released.
func begin_transfer_close(visit_id: String) -> void:
	_transfer_closing[visit_id] = true


## Refuse new writes of `visit_id`; true when none is running or unresolved.
func seal(visit_id: String) -> bool:
	_sealed[visit_id] = true
	for claim: Claim in _claims.values():
		if claim.visit != visit_id: continue
		var terminal := _terminal_visits.has(visit_id)
		var sidecar_ready := not claim.sidecar_busy and claim.sidecar_unknown
		if (terminal or sidecar_ready) and Time.get_ticks_msec() >= claim.receipt_poll_at:
			# Receipt-only observation; a sealed Visit cannot start a mutation.
			# At most one lookup per main/sidecar per second for each claim.
			claim.receipt_poll_at = Time.get_ticks_msec() + 1000
			if terminal and not claim.busy and not claim.operation.is_empty(): _confirm_transfer_write(claim, _generation)
			if sidecar_ready: _resolve_sidecar_write(claim, _generation, func() -> bool: return false)
		if claim.busy or not claim.operation.is_empty() or claim.sidecar_busy or claim.sidecar_unknown: return false
	if _terminal_visits.has(visit_id): release_visit(visit_id)
	return true


## Visits with a write still running or unresolved.
func unresolved_visits() -> Array[String]:
	var visits: Array[String] = []
	for claim: Claim in _claims.values():
		if (claim.busy or not claim.operation.is_empty() or claim.sidecar_busy or claim.sidecar_unknown) and not visits.has(claim.visit): visits.append(claim.visit)
	return visits


func transfer_writes(visit_id: String) -> Array[WorldTransferWrite]:
	var writes: Array[WorldTransferWrite] = []
	for claim: Claim in _claims.values():
		if claim.visit != visit_id: continue
		for operation: String in claim.writes:
			writes.append(WorldTransferWrite.new(HANDLER, operation, claim.writes[operation]))
	return writes


## Look up the receipts of `visit_id`'s unresolved writes. A retired Visit
## cannot first-commit: nothing is resent, only a receipt can confirm it.
func confirm_transfer_writes(visit_id: String) -> void:
	for claim: Claim in _claims.values():
		if claim.visit == visit_id and not claim.busy and not claim.operation.is_empty():
			_confirm_transfer_write.call_deferred(claim, _generation)
		if claim.visit == visit_id and not claim.sidecar_busy and claim.sidecar_unknown:
			_resolve_sidecar_write.call_deferred(claim, _generation, func() -> bool: return false)


func _confirm_transfer_write(claim: Claim, generation: int) -> void:
	var storage: Variant = _runtime_server.get("storage") if is_instance_valid(_runtime_server) else null
	if generation != _generation or claim.busy or claim.operation.is_empty() or not storage is Node or not is_instance_valid(storage): return
	claim.busy = true
	var result: SdkDataResult = await storage.resolve_write(STORE, claim.key, claim.operation, claim.attempt, func() -> bool: return false)
	claim.busy = false
	if generation == _generation: _settle(claim, result, true)


func release_visit(visit_id: String) -> void:
	_terminal_visits.erase(visit_id)
	_transfer_closing.erase(visit_id)
	_sealed.erase(visit_id)
	for identity: String in _claims.keys():
		if _claims[identity].visit == visit_id: _claims.erase(identity)


func _on_visit_state_changed(visit_id: String, state: String) -> void:
	if state in ["CLOSED", "EXPIRED"]: _retain_terminal_visit(visit_id)


func _on_visit_unavailable(visit_id: String, _state: String) -> void:
	_retain_terminal_visit(visit_id)

func _retain_terminal_visit(visit_id: String) -> void:
	_terminal_visits[visit_id] = true
	seal(visit_id)

func _watch_visits(connect_signals: bool) -> void:
	if _runtime_server == null or not is_instance_valid(_runtime_server): return
	for pair: Array in [[&"world_visit_state_changed", _on_visit_state_changed], [&"world_visit_unavailable", _on_visit_unavailable]]:
		if not _runtime_server.has_signal(pair[0]): continue
		var connected: bool = _runtime_server.is_connected(pair[0], pair[1])
		if connect_signals and not connected: _runtime_server.connect(pair[0], pair[1])
		elif not connect_signals and connected: _runtime_server.disconnect(pair[0], pair[1])
