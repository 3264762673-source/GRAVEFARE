extends RefCounted

# Internal per-lifecycle retry owner. A successful handshake alone cannot reset
# this budget: only a validated, stable World control connection can do that.
const FAST_WINDOW_MSEC := 24000
const ATTEMPT_WINDOW_MSEC := 8000
const STABLE_MSEC := 60000
var _started := -1
var _ready := -1
var _failures := 0
var _background_failures := 0
var renewal_attempted := false
var _random := RandomNumberGenerator.new()

func _init(seed_value: int = 0) -> void:
	if seed_value == 0: _random.randomize()
	else: _random.seed = seed_value

func disconnected(now: int) -> void:
	renewal_attempted = false
	if _ready >= 0 and now - _ready >= STABLE_MSEC:
		_started = -1
		_failures = 0
		_background_failures = 0
	_started = now
	_ready = -1

func confirmed(now: int) -> void:
	_ready = now

func next_delay_msec(now: int, fast_delays: Array[float], server_delay_msec: int = 0) -> int:
	if _failures >= 6 or now - _started >= FAST_WINDOW_MSEC: return -1
	var fast_delay := fast_delays[mini(_failures, fast_delays.size() - 1)]
	var base := maxi(100, int(fast_delay * 1000.0))
	var first := _failures == 0
	# A positive floor bounds each client's rate. Randomize after the server
	# floor too, so a Retry-After shared by a whole fleet cannot synchronize it.
	var floor_delay := 500 if first else base / 2
	var spread := 1500 if first else maxi(1, base / 2)
	var delay := maxi(floor_delay, server_delay_msec) + _random.randi_range(0, spread)
	if delay >= FAST_WINDOW_MSEC - (now - _started): return -1
	_failures += 1
	return delay

# One read-only probe per slow interval after the fast budget is spent. Server
# floors apply before positive jitter; no timer grants or extends authority.
func background_delay_msec(server_delay_msec: int = 0) -> int:
	var base := mini(30000, 5000 * (1 << mini(_background_failures, 3)))
	_background_failures = mini(_background_failures + 1, 3)
	return maxi(base, server_delay_msec) + _random.randi_range(0, base / 4)
