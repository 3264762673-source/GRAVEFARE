class_name WorldTransferSnapshot
extends RefCounted

const STATES := ["PREPARING_TARGET", "CLOSING_SOURCE", "CONNECTING_TARGET", "RETURNING_SOURCE", "COMPLETED", "ROLLED_BACK", "CANCELLED", "FAILED"]
const TERMINAL := ["COMPLETED", "ROLLED_BACK", "CANCELLED", "FAILED"]
const Fields := preload("res://addons/gamewave_sdk/platform/contracts/common/wire_fields.gd")

class Role extends RefCounted:
	var world_shard_id: String
	var visit_id: String
	var visit_state: String
	var binding: RuntimeBinding
	var retirement_started_at := -1
	var retirement_required := false
	var retired_visit_id := ""
	var quiescence := "unknown"
	var task_scope := "UNKNOWN"
	var writes: Array[WorldTransferWrite] = []

## Internal authenticated RoomRun recovery observation; grants retain authority.
class RoomRecovery extends RefCounted:
	var world_shard_id := ""
	var runtime_epoch := 0
	var status := ""
	var transfer_id := ""
	var deadline := 0
	var retry_after_ms := 1000

class Receipt extends RefCounted:
	var transfer_id: String
	var state: String
	var visit_id: String
	var committed_at: int
	var request_digest: String
	var outcome: String

var transfer_id: String
var state: String
var revision: int
var checkpoint_protocol := 0
## Source Runtime checkpoint capability frozen by MPS.
var source_checkpoint_protocol := 0
## Target Runtime checkpoint capability frozen by MPS.
var target_checkpoint_protocol := 0
var request_digest: String
var source: Role
var target: Role
var return_role: Role
var requested_at: int
var deadline: int
var phase_deadline: int
var server_time: int
var target_policy: String
var target_origin: String
var cancel_requested := false
var reason := ""
var receipt: Receipt
var isolation_state: String
var isolation_roles: Array[Role] = []
var cleanup_pending := false
var ordinary_admission_blocked := true
var reentry_allowed := false
# Detached original wire is private and used only for copy, never authority.
var _wire: Dictionary
## Optional private recovery hint for this transfer participant.
var room_recovery: RoomRecovery

static func from_wire(value: Variant) -> WorldTransferSnapshot:
	if not value is Dictionary: return null
	for key: String in ["transfer_id", "state", "revision", "request_digest", "source", "target", "requested_at", "deadline", "phase_deadline", "server_time", "target_policy", "target_origin", "cancel_requested", "reason", "receipt", "isolation", "cleanup_pending", "ordinary_admission_blocked", "reentry_allowed"]:
		if not value.has(key): return null
	if not Fields.strings(value, ["transfer_id", "state", "request_digest", "target_policy", "target_origin", "reason"], ["transfer_id", "state", "request_digest"]) or value.state not in STATES or not Fields.unsigned(value.get("revision"), 1): return null
	for key: String in ["cancel_requested", "cleanup_pending", "ordinary_admission_blocked", "reentry_allowed"]:
		if not value.get(key) is bool: return null
	var result := WorldTransferSnapshot.new()
	var checkpoint_protocol: Variant = value.get("checkpoint_protocol", 0)
	if typeof(checkpoint_protocol) not in [TYPE_INT, TYPE_FLOAT] or int(checkpoint_protocol) not in [0, 3] or float(checkpoint_protocol) != floorf(float(checkpoint_protocol)): return null
	result.checkpoint_protocol = int(checkpoint_protocol)
	for field: String in ["source_checkpoint_protocol", "target_checkpoint_protocol"]:
		var protocol: Variant = value.get(field, 0)
		if typeof(protocol) not in [TYPE_INT, TYPE_FLOAT] or int(protocol) not in [0, 3] or float(protocol) != floorf(float(protocol)): return null
		result.set(field, int(protocol))
	result.source = _role(value.get("source"))
	result.target = _role(value.get("target"))
	if result.source == null or result.target == null or result.source.binding == null: return null
	if value.get("return_role") != null:
		result.return_role = _role(value.get("return_role"))
		if result.return_role == null or result.return_role.binding == null: return null
	for key: String in ["requested_at", "deadline", "phase_deadline", "server_time"]:
		var parsed := timestamp_ms(value.get(key))
		if parsed < 0: return null
		result.set(key, parsed)
	if result.deadline < result.requested_at or result.phase_deadline > result.deadline: return null
	for key: String in ["transfer_id", "state", "request_digest", "target_policy", "target_origin", "reason", "cancel_requested", "cleanup_pending", "ordinary_admission_blocked", "reentry_allowed"]:
		result.set(key, value[key])
	result.revision = int(value.revision)
	var isolation: Variant = value.get("isolation")
	if not isolation is Dictionary or isolation.get("state") not in ["NONE", "BLOCKED", "CLEARED"] or not isolation.get("roles") is Array: return null
	result.isolation_state = isolation.state
	for raw: Variant in isolation.roles:
		var role := _role(raw, true)
		if role == null: return null
		result.isolation_roles.append(role)
	if result.cleanup_pending != (result.isolation_state == "BLOCKED") or result.ordinary_admission_blocked != (result.state not in TERMINAL or result.cleanup_pending) or result.reentry_allowed == result.ordinary_admission_blocked: return null
	if value.get("receipt") != null:
		var raw: Variant = value.receipt
		if not raw is Dictionary or not Fields.strings(raw, ["transfer_id", "state", "visit_id", "request_digest", "outcome"], ["transfer_id", "state", "request_digest"]) or raw.transfer_id != result.transfer_id or raw.state != result.state or raw.request_digest != result.request_digest or result.state not in TERMINAL: return null
		result.receipt = Receipt.new()
		for key: String in ["transfer_id", "state", "visit_id", "request_digest", "outcome"]: result.receipt.set(key, raw[key])
		result.receipt.committed_at = timestamp_ms(raw.get("committed_at"))
		if result.receipt.committed_at < 0: return null
	if value.has("room_recovery"):
		var raw: Variant = value.room_recovery
		if not raw is Dictionary or not Fields.strings(raw, ["world_shard_id", "status"], ["world_shard_id", "status"]) or not Fields.unsigned(raw.get("runtime_epoch"), 1) or not Fields.unsigned(raw.get("retry_after_ms")): return null
		if raw.status not in ["OBSERVING", "BACKOFF", "BLOCKED", "STARTING", "HEALTHY", "EXHAUSTED", "TERMINAL", "ADMISSION_READY"] or not raw.get("transfer_id", "") is String: return null
		var recovery := RoomRecovery.new()
		recovery.deadline = timestamp_ms(raw.get("deadline"))
		if recovery.deadline < 0 or raw.world_shard_id != result.target.world_shard_id: return null
		recovery.world_shard_id = raw.world_shard_id
		recovery.runtime_epoch = int(raw.runtime_epoch)
		recovery.status = raw.status
		recovery.transfer_id = raw.get("transfer_id", "")
		recovery.retry_after_ms = int(raw.retry_after_ms)
		if recovery.status == "ADMISSION_READY" and (recovery.transfer_id.is_empty() or result.target.binding == null or recovery.runtime_epoch <= result.target.binding.runtime_epoch): return null
		result.room_recovery = recovery
	result._wire = value.duplicate(true)
	return result

static func _role(value: Variant, isolation := false) -> Role:
	if not value is Dictionary: return null
	for key: String in ["visit_id", "runtime_binding"] if isolation else ["world_shard_id", "visit_id", "visit_state", "runtime_binding"]:
		if not value.has(key): return null
	if not Fields.strings(value, ["world_shard_id", "visit_id"] if not isolation else ["visit_id"], []): return null
	var role := Role.new()
	role.world_shard_id = value.get("world_shard_id", "")
	role.visit_id = value.visit_id
	role.visit_state = value.get("visit_state", "")
	if not role.visit_state is String: return null
	if value.get("runtime_binding") != null:
		role.binding = RuntimeBinding.from_wire(value.runtime_binding)
		if role.binding == null or not role.binding.is_complete(): return null
	if value.get("retirement_started_at") != null:
		role.retirement_started_at = timestamp_ms(value.retirement_started_at)
		if role.retirement_started_at < 0: return null
	if not value.get("retirement_required", false) is bool or not value.get("retired_visit_id", "") is String or value.get("quiescence", "unknown") not in ["unknown", "confirmed"]: return null
	role.retirement_required = value.get("retirement_required", false)
	role.retired_visit_id = value.get("retired_visit_id", "")
	role.quiescence = value.get("quiescence", "unknown")
	role.task_scope = value.get("task_scope", "UNKNOWN")
	if role.task_scope not in ["UNKNOWN", "RUNTIME_LOCAL", "EXTERNAL"]: return null
	var listed: Variant = value.get("writes", [])
	if not listed is Array or listed.size() > 128: return null
	var seen := {}
	for raw: Variant in listed:
		var write := WorldTransferWrite.from_wire(raw)
		if write == null: return null
		var key := JSON.stringify([write.handler_id, write.operation_id])
		if seen.has(key): return null
		seen[key] = true
		role.writes.append(write)
	return role

## Parse millisecond UTC time without discarding the server's fractional second.
## Budgets use deadline minus authoritative server_time, then deduct request RTT.
static func timestamp_ms(value: Variant) -> int:
	if not value is String: return -1
	var pattern := RegEx.new()
	pattern.compile("^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}(\\.[0-9]{1,9})?Z$")
	if pattern.search(value) == null: return -1
	var base: String = value.left(19)
	var seconds := Time.get_unix_time_from_datetime_string(base)
	if Time.get_datetime_string_from_unix_time(seconds) != base: return -1
	var fraction := 0
	if value.length() > 20:
		var digits: String = value.substr(20, value.length() - 21)
		fraction = int((digits + "000").left(3))
	return seconds * 1000 + fraction

func copy() -> WorldTransferSnapshot:
	return from_wire(_wire)

func to_wire() -> Dictionary:
	return _wire.duplicate(true)
