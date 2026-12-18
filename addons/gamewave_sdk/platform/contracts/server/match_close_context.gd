class_name MatchCloseContext
extends RefCounted

## One close generation. The game must freeze custom simulation synchronously.
var operation_id: String = ""
var reason: String = ""
var completion_kind: String = "abort"
var cancelled: bool = false
var _deadline_ticks_ms: int = 0

func remaining_budget_ms() -> int:
	return 0 if cancelled else maxi(0, _deadline_ticks_ms - Time.get_ticks_msec())

func tighten(deadline_ticks_ms: int) -> void:
	_deadline_ticks_ms = mini(_deadline_ticks_ms, deadline_ticks_ms) if _deadline_ticks_ms > 0 else deadline_ticks_ms
