class_name EntityResult
extends SessionResult

## @experimental: Opt-in typed simulation API. Default games use MoveSync _move_* callbacks.

## Result of an authoritative entity operation, not a delivery or save receipt.
var entity: EntityRef = null
var applied_tick: int = -1


static func applied(reference: EntityRef, checkpoint_tick: int) -> EntityResult:
	if reference == null or not reference._valid() or checkpoint_tick < 0:
		return failed("SYNC_RESULT_INVALID", "A committed entity result needs identity and tick")
	var value := EntityResult.new()
	value.ok = true
	value.entity = reference.copy()
	value.applied_tick = checkpoint_tick
	return value


static func failed(error_code: String, text: String = "", reference: EntityRef = null) -> EntityResult:
	var value := EntityResult.new()
	value.code = error_code
	value.entity = reference.copy() if reference != null else null
	if not text.is_empty():
		value.details["message"] = text
	return value


func _valid() -> bool:
	if entity != null and not entity._valid():
		return false
	return entity != null and applied_tick >= 0 and code.is_empty() if ok \
		else applied_tick == -1 and not code.is_empty()


func copy() -> SessionResult:
	var clone := EntityResult.new()
	clone.ok = ok
	clone.code = code
	clone.retryable = retryable
	clone.trace_id = trace_id
	clone.session_id = session_id
	clone.details = details.duplicate(true)
	clone.entity = entity.copy() if entity != null else null
	clone.applied_tick = applied_tick
	return clone


func to_wire() -> Dictionary:
	var wire := super.to_wire()
	wire["entity"] = entity._to_wire() if entity != null else null
	wire["applied_tick"] = applied_tick
	return wire
