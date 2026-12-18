extends RefCounted

## Local joined observations can lag or lose a committed MPS admission response.
## Bound the initial empty runtime independently of the control-plane phase.
var enabled := false
var retired := false
var had_player := false
var roster_arrived := false
var roster_deadline_msec := 0
var empty_deadline_msec := 0
var _empty_grace_msec := 0
var _joined_count := 0

func configure(runtime_kind: String, now_msec: int, roster_wait_msec: int, empty_grace_msec: int) -> void:
	enabled = runtime_kind == "match"
	retired = false
	had_player = false
	roster_arrived = false
	_joined_count = 0
	_empty_grace_msec = maxi(0, empty_grace_msec)
	roster_deadline_msec = now_msec + roster_wait_msec if roster_wait_msec > 0 else 0
	empty_deadline_msec = now_msec + _empty_grace_msec if _empty_grace_msec > 0 else 0

func observe(joined_count: int, all_arrived: bool, now_msec: int) -> void:
	if not enabled or retired:
		return
	_joined_count = joined_count
	if all_arrived:
		roster_arrived = true
	if joined_count > 0:
		had_player = true
		empty_deadline_msec = 0
	elif had_player and empty_deadline_msec == 0 and _empty_grace_msec > 0:
		empty_deadline_msec = now_msec + _empty_grace_msec

func expire_reason(now_msec: int) -> String:
	if not enabled or retired:
		return ""
	if not had_player:
		if (roster_deadline_msec > 0 and now_msec >= roster_deadline_msec) \
				or (empty_deadline_msec > 0 and now_msec >= empty_deadline_msec):
			return "local_admission_timeout"
		return ""
	if _joined_count == 0:
		return "all_players_gone" if empty_deadline_msec > 0 and now_msec >= empty_deadline_msec else ""
	if not roster_arrived and roster_deadline_msec > 0 and now_msec >= roster_deadline_msec:
		return "roster_admission_timeout"
	return ""

func retire() -> void:
	retired = true
