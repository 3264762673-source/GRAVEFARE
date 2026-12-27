## One subscription to an optional, launch-owned shader plan.
class_name ShaderWarmupTask
extends RefCounted

## Terminal outcome for this subscription, including immediate failures.
class Result extends RefCounted:
	## READY, UNAVAILABLE, FAILED or CANCELLED.
	var status: String
	## Machine-readable failure reason, empty on success.
	var error: String
	## Detached, versioned renderer report on success. Empty otherwise.
	var snapshot: Dictionary

	## Copy the report so each waiter can safely annotate its own result.
	func _init(state: String, reason: String, report: Dictionary) -> void:
		status = state
		error = reason
		snapshot = report.duplicate(true)

## Emitted once on every terminal path. Use wait_result() for late subscribers.
signal completed(result: Result)

var _terminal: Result
var _cancel: Callable
var _deadline: int

## Wait for a detached result, or return immediately if already settled.
func wait_result() -> Result:
	if _terminal == null:
		await completed
	return Result.new(_terminal.status, _terminal.error, _terminal.snapshot)

## Release this observer without cancelling another caller's subscription.
func cancel() -> void:
	if _terminal == null and _cancel.is_valid():
		_cancel.call(self)

func _finish(status: String, error: String, snapshot: Dictionary = {}) -> void:
	if _terminal != null:
		return
	_cancel = Callable()
	_terminal = Result.new(status, error, snapshot)
	completed.emit(Result.new(status, error, snapshot))

static func _valid_report(report: Variant, plan: String) -> bool:
	if not report is Dictionary or typeof(report.get("version")) != TYPE_INT or report.version != 1 \
			or report.get("phase") != "ready" or report.get("plan_id") != plan \
			or not report.get("run_id") is String or report.run_id.is_empty():
		return false
	for field in ["required", "compiled", "draw_required", "drawn", "failed"]:
		if typeof(report.get(field)) != TYPE_INT or report[field] < 0 or report[field] > 4096:
			return false
	return report.failed == 0 and report.compiled == report.required \
			and report.drawn == report.draw_required and report.draw_required <= report.required
