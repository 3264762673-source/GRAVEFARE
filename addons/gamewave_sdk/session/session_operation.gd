## Asynchronous operation handle for the local session lifecycle, returned by
## [GameSession] (start, leave, close) and [SessionServer] (map transfers).
## [method cancel] only stops local waiting; an accepted server operation is not undone.
## It does not retire the session, suppress [signal GameSession.on_failed], disable the
## readiness deadline or undo remote work, and it is never a way to leave.
## [signal completed] fires at most once and never after cancellation. Typical use:
##     var operation := session.start_operation()
##     operation.completed.connect(_on_start_completed)  # Gets a SessionResult once.
##     var outcome := await operation.wait_for_result()  # Also safe after synchronous completion
## [method GameSession.close] and an IDLE/LEAVING [method GameSession.leave] complete before
## returning, so subscribing to [signal completed] afterwards would wait forever;
## [method wait_for_result] returns the stored terminal result immediately instead.
class_name SessionOperation
extends RefCounted

## Emitted at most once with a detached [SessionResult] when the operation completes.
## Never emitted after [method cancel]; not replayed to late subscribers.
signal completed(result: SessionResult)
## Emitted once when the operation reaches any terminal state, including
## cancellation. `completed` is not replayed; awaiters use this signal so a
## cancel() while they are suspended still resolves them.
signal settled()

## Unique label of this operation, built from the creating label, time and a sequence number.
var operation_id := ""
## Whether initiation was accepted; immediate_error explains rejection.
var accepted := false
## An immediate initiation failure, or null.
var immediate_error: SessionResult = null

var _done := false
var _cancelled := false
var _result: SessionResult = null
var _notification_pending := false
static var _sequence := 0


## Create a pending operation whose [member operation_id] starts with [param label].
static func create(label: String) -> SessionOperation:
	_sequence += 1
	var operation := SessionOperation.new()
	operation.operation_id = "%s-%d-%d" % [label, Time.get_ticks_usec(), _sequence]
	return operation


## True once the operation completed or was cancelled.
func is_done() -> bool:
	return _done


## True if [method cancel] ended the operation before it completed.
func is_cancelled() -> bool:
	return _cancelled


## A detached terminal result, or null while pending or after cancellation.
func result() -> SessionResult:
	return _result.copy() if _result != null else null


## Await the terminal result without the `completed` subscription race.
## Signals are not replayed, so awaiting `completed` after a synchronous
## close()/leave() would never return. This helper resolves immediately when the
## operation already settled, waits otherwise, and returns null after cancel() —
## including a cancel() that arrives while this call is suspended.
##
##     var result := await game.close().wait_for_result()
func wait_for_result() -> SessionResult:
	if not _done:
		await settled
	return result()


## Cancel local waiting without overwriting an already completed result.
func cancel() -> void:
	if _done:
		return
	_done = true
	_cancelled = true
	settled.emit()


## Complete once; duplicate calls, including after cancellation, do not emit.
func complete(value: SessionResult) -> void:
	if _store_completion(value):
		_notify_completion()


## Internal transaction boundary: fix all outcomes before invoking observers.
## Legacy complete() still stores and notifies synchronously in the same call.
func _store_completion(value: SessionResult) -> bool:
	if _done:
		return false
	_done = true
	# Input, stored result and emitted view have separate ownership.
	_result = value.copy()
	_notification_pending = true
	return true


func _notify_completion() -> void:
	if not _notification_pending:
		return
	_notification_pending = false
	completed.emit(_result.copy())
	# A waiter that subscribed before this call is released after `completed`; an
	# awaiter that arrives later reads the stored result without waiting.
	settled.emit()


## Record an immediate error and complete with initiation rejected.
func reject(code: String, message := "", retryable := false) -> void:
	immediate_error = SessionResult.failure(code, message, retryable)
	accepted = false
	complete(immediate_error)
