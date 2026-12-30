extends RefCounted

# Per admitted World. Validated control resets the outage, but cannot reset
# the dispatch rate limit. A socket hello alone never validates control.
const FAST_WINDOW_MSEC := 24000
const ATTEMPT_WINDOW_MSEC := 8000
const DEFAULT_LOBBY_DELAYS: Array[float] = [0.5, 1.0, 2.0]
const WORLD_CAPS_MSEC := [500, 1000, 2000, 3000, 5000, 5000]
const MIN_INTERVAL_MSEC := 1000
const MAX_QUICK_DELAY_MSEC := 5000
const BACKGROUND_BASES_MSEC := [5000, 10000, 20000, 30000]
const SERVER_SPREAD_MSEC := 1000
var _started := -1
var _ready := -1
var fast_attempts := 0
var renewal_attempted := false
var _not_before := 0
var _background_slot := 0
var _wake_pending := false
var _wake_used := false
var _random := RandomNumberGenerator.new()

func _init(seed_value: int = 0) -> void:
	if seed_value == 0: _random.randomize()
	else: _random.seed = seed_value

func disconnected(now: int) -> int:
	var stable_msec := now - _ready if _ready >= 0 else 0
	renewal_attempted = false
	_started = now
	_ready = -1
	return stable_msec

func fast_deadline_msec() -> int:
	return _started + FAST_WINDOW_MSEC

func confirmed(now: int) -> void:
	_ready = now
	fast_attempts = 0
	_background_slot = 0
	_wake_pending = false
	_wake_used = false

func dispatched(now: int) -> void:
	_not_before = maxi(_not_before, now + MIN_INTERVAL_MSEC)
	_wake_used = _wake_used or _wake_pending
	_wake_pending = false

func respect_floor(now: int, server_delay: int) -> void:
	if server_delay > 0:
		# A fresh snapshot can shorten a normal wait, never the randomized
		# release after a shared server cooldown. Sample once per reply.
		_not_before = maxi(_not_before, now + server_delay + _random.randi_range(1, SERVER_SPREAD_MSEC))

func remaining_floor_msec(now: int) -> int:
	return maxi(0, _not_before - now)

func gameplay_resumed() -> void:
	if not _wake_used: _wake_pending = true

func can_expedite(now: int) -> bool:
	return _wake_pending and now >= _not_before

func next_delay_msec(now: int, fast_delays: Array[float], server_delay_msec: int = 0) -> int:
	if fast_attempts >= WORLD_CAPS_MSEC.size() or now - _started >= FAST_WINDOW_MSEC: return -1
	var cap: int = WORLD_CAPS_MSEC[fast_attempts]
	if not fast_delays.is_empty() and fast_delays != DEFAULT_LOBBY_DELAYS:
		var custom := fast_delays[mini(fast_attempts, fast_delays.size() - 1)]
		cap = clampi(int(custom * 1000.0), 100, MAX_QUICK_DELAY_MSEC)
	var minimum := 1 if fast_attempts == 0 else cap - cap / 4
	var delay := _random.randi_range(minimum, cap)
	# Rate-limited peers stay spread out even when the server floor is shared.
	var floor_ms := maxi(_not_before - now, server_delay_msec)
	if floor_ms >= delay:
		delay = floor_ms + (0 if server_delay_msec > 0 else _random.randi_range(1, 250))
	if delay >= FAST_WINDOW_MSEC - (now - _started): return -1
	fast_attempts += 1
	return delay

# Waiting for a route inside the original window is not a background failure.
func route_delay_msec(now: int) -> int:
	var delay := _random.randi_range(MAX_QUICK_DELAY_MSEC * 3 / 4, MAX_QUICK_DELAY_MSEC)
	return maxi(delay, remaining_floor_msec(now))

func background_delay_msec(server_delay_msec: int = 0) -> int:
	var base: int = BACKGROUND_BASES_MSEC[_background_slot]
	_background_slot = mini(_background_slot + 1, BACKGROUND_BASES_MSEC.size() - 1)
	return maxi(base, server_delay_msec) + _random.randi_range(1, base / 4)
