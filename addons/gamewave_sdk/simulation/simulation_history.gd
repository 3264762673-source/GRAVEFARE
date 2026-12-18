class_name SimulationHistory
extends RefCounted

## @experimental: Opt-in typed simulation API. Default games use MoveSync _move_* callbacks.
## Borrowed authority capability; no client timestamps or game history store.
var _active := true
var _factory: Callable
var _failed: Callable
var _views: Array[HistoricalQuery] = []
var _unavailable_code := "SYNC_HISTORY_ACTION_REQUIRED"

## Offset is game weapon policy in seconds, bounded by the same receipt window.
func for_action(offset_seconds: float = 0.0) -> HistoricalQuery:
	var view: HistoricalQuery
	if _active and _factory.is_valid(): view = _factory.call(offset_seconds)
	else:
		view = HistoricalQuery.new()
		view._code = _unavailable_code if _active else "SYNC_HISTORY_RETIRED"
		if _active and _failed.is_valid(): _failed.call(view._code)
	if _active: _views.append(view)
	else: view._close()
	return view

func _close() -> void:
	_active = false
	_factory = Callable()
	_failed = Callable()
	for view: HistoricalQuery in _views: view._close()
	_views.clear()
