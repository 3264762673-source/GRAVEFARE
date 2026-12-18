class_name EntityOperation
extends RefCounted

## @experimental: Opt-in typed simulation API. Default games use MoveSync _move_* callbacks.

## Typed observation of entity work. Cancellation never cancels authority work.
signal completed(result: EntityResult)
signal settled()

var accepted: bool:
	get:
		return _owner != null and _owner.accepted
var immediate_error: EntityResult:
	get:
		return _project(_owner.immediate_error) if _owner != null and _owner.immediate_error != null else null

var _owner: SessionOperation
var _completed_projection: Callable
var _settled_projection: Callable


static func create(label: String) -> EntityOperation:
	var operation := EntityOperation.new()
	operation._owner = SessionOperation.create(label)
	# The completion owner must not keep the observation handle alive.
	operation._completed_projection = _completed.bind(weakref(operation))
	operation._settled_projection = _settled.bind(weakref(operation))
	operation._owner.completed.connect(operation._completed_projection)
	operation._owner.settled.connect(operation._settled_projection)
	return operation


func is_done() -> bool:
	return _owner != null and _owner.is_done()


func is_cancelled() -> bool:
	return _owner != null and _owner.is_cancelled()


func result() -> EntityResult:
	if _owner == null:
		return EntityResult.failed("SYNC_RESULT_INVALID", "Uninitialized entity operation")
	if _owner.is_cancelled():
		return EntityResult.failed("SYNC_OBSERVATION_CANCELLED", "Local observation was cancelled")
	return _project(_owner.result()) if _owner.is_done() else null


func wait_for_result() -> EntityResult:
	if _owner != null and not _owner.is_done():
		await settled
	return result()


func cancel() -> void:
	if _owner != null:
		_owner.cancel()


func _accept() -> void:
	if _owner != null and not _owner.is_done():
		_owner.accepted = true


func _complete(value: SessionResult) -> void:
	if _owner != null:
		_owner.complete(_project(value))


## Store every transaction result before any observer can reenter the runtime.
func _commit(value: SessionResult) -> bool:
	return _owner._store_completion(_project(value)) if _owner != null else false


func _notify() -> void:
	if _owner != null:
		_owner._notify_completion()


func _reject(code: String, message: String = "", reference: EntityRef = null) -> void:
	if _owner == null or _owner.is_done():
		return
	var failure := EntityResult.failed(code, message, reference)
	_owner.accepted = false
	_owner.immediate_error = failure.copy()
	_owner.complete(failure)


static func _project(value: SessionResult) -> EntityResult:
	if not value is EntityResult or not value._valid():
		return EntityResult.failed("SYNC_RESULT_INVALID", "The entity producer returned an invalid result")
	return value.copy() as EntityResult


static func _completed(value: SessionResult, observation: WeakRef) -> void:
	var operation: EntityOperation = observation.get_ref() as EntityOperation
	if operation != null:
		operation.completed.emit(_project(value))


static func _settled(observation: WeakRef) -> void:
	var operation: EntityOperation = observation.get_ref() as EntityOperation
	if operation == null:
		return
	# Disconnect before user callbacks can drop or reenter the handle.
	if operation._owner.completed.is_connected(operation._completed_projection):
		operation._owner.completed.disconnect(operation._completed_projection)
	if operation._owner.settled.is_connected(operation._settled_projection):
		operation._owner.settled.disconnect(operation._settled_projection)
	operation._completed_projection = Callable()
	operation._settled_projection = Callable()
	operation.settled.emit()
