extends RefCounted
## Internal Typed observer preference. One sampler per eligible client and
## one expiring sequence per subscribed observer. Never changes NetworkTime.

const Collision := preload("../simulation/simulation_collision.gd")
const Config := preload("move_sync_config.gd")
const REFRESH_MS := 2000
const LEASE_MS := 6500
const INITIAL_HOLD_MS := 30000
const MAX_HOLD_MS := 300000
const PROBE_MS := 10000
const FULL := 1
const REDUCED := 2
const LOW := 3
# Keep existing wire values. The new hint means two sends in three ticks.
const TWO_THIRDS := 4
const AUTO_TIERS := [FULL, TWO_THIRDS, REDUCED, LOW]

# One slot per key. For 20 and 25 Hz, stagger the one omitted tick instead
# of the one transmitted tick. All decisions use the authority tick.
class Phase extends RefCounted:
	var period: int
	var offset: int
	var omit: bool
	var count := 0

	func _init(every: int, index: int, skip: bool) -> void:
		period = every
		offset = index
		omit = skip

	func scheduled(tick: int) -> bool:
		return (tick % period == offset) != omit

# Internal server lease. The enclosing StateObserver owns its entire lifetime.
class Lease extends RefCounted:
	var sequence := 0
	var expires_ms := 0
	var divisor := FULL
	var _reduced: Array[Phase] = []
	var _thirds: Array[Phase] = []
	var _two_thirds: Array[Phase] = []
	var _assigned: Dictionary[String, Phase] = {}

	func _init(mode: Config.MobileUpdateMode = Config.MobileUpdateMode.AUTO) -> void:
		match mode:
			Config.MobileUpdateMode.FIXED_25HZ:
				# Spread the first three omissions over the whole cycle.
				_reduced = _phases([0, 2, 4, 1, 3, 5], true)
			Config.MobileUpdateMode.FIXED_20HZ:
				_reduced = _phases([0, 1, 2], true)
			Config.MobileUpdateMode.FIXED_10HZ:
				_reduced = _phases([0, 1, 2])
			_:
				_reduced = _phases([0, 1])
				if mode == Config.MobileUpdateMode.AUTO:
					_thirds = _phases([0, 1, 2])
					_two_thirds = _phases([0, 1, 2], true)

	static func _phases(offsets: Array[int], omit := false) -> Array[Phase]:
		var result: Array[Phase] = []
		for offset: int in offsets: result.append(Phase.new(offsets.size(), offset, omit))
		return result

	func accept(report: Dictionary, now: int) -> void:
		var serial: Variant = report.get("sequence")
		var requested: Variant = report.get("divisor")
		if not serial is int or serial <= sequence or serial > 9007199254740991 \
				or not requested is int or requested not in AUTO_TIERS: return
		sequence = serial
		# Fixed servers map any reduction to their own schedule.
		divisor = mini(requested, REDUCED) if _thirds.is_empty() else requested
		expires_ms = now + LEASE_MS

	func current(now: int) -> int:
		return divisor if now < expires_ms else FULL

	func forget(key: String) -> void:
		var phase: Phase = _assigned.get(key)
		if phase == null: return
		phase.count -= 1
		_assigned.erase(key)

	# Called only for installed, ordinary State. A change in visibility order
	# must never move an Entity away from a publication it was already owed.
	func due(key: String, tick: int, tier: int) -> bool:
		if tier == FULL:
			forget(key)
			return true
		var phases := _reduced
		if tier == TWO_THIRDS and not _two_thirds.is_empty(): phases = _two_thirds
		elif tier == LOW and not _thirds.is_empty(): phases = _thirds
		var previous: Phase = _assigned.get(key)
		var owed := previous != null and previous.scheduled(tick)
		# At 20 and 10 Hz the period is identical but the schedules are opposite.
		var same := previous != null and previous.period == phases.size() and previous.omit == phases[0].omit
		if same and (not owed or previous.count == 1): return owed
		var lightest := phases[0]
		for candidate: Phase in phases:
			if candidate.count < lightest.count: lightest = candidate
		# After departures, rebalance only on a due tick. An unchanged group
		# keeps its exact cadence, with no sorting or additional entity pass.
		if same and previous.count <= lightest.count + 1: return true
		if previous != null: previous.count -= 1
		_assigned[key] = lightest
		lightest.count += 1
		return owed or lightest.scheduled(tick)


var sequence := 0
var fixed_rate: bool
var _last_ms := -1
var _start_ms := -1
var _frames := 0
var _below_24 := 0
var _below_20 := 0
var _below_17 := 0
var _at_least_20 := 0
var _at_least_23 := 0
var _at_least_27 := 0
var _divisor := FULL
# A local FPS reset does not revoke a request already sent to the server.
var _reduction_requested := false
var _next_report := 0
var _hold_ms := INITIAL_HOLD_MS
var _recover_at_ms := 0
var _last_raise_ms := -1


func _init(fixed := false) -> void:
	fixed_rate = fixed


static func mobile() -> bool:
	return OS.has_feature("mobile") or OS.has_feature("android") or OS.has_feature("ios") \
		or OS.has_feature("web_android") or OS.has_feature("web_ios")


func foreground() -> bool:
	return DisplayServer.window_is_focused()


# Zero means no message. Measure wall time, not scaled/clamped simulation delta.
# A pause or background tab invalidates evidence; silence expires at the server.
func sample(now: int, active: bool, needs_full_mask := false) -> int:
	if fixed_rate:
		# No frame history or recovery probes. Retain the last request while
		# inactive so a full-mask query can still withdraw an unexpired lease.
		if needs_full_mask:
			if _divisor == FULL: return 0
			_divisor = FULL
		else:
			if not active or (_divisor == REDUCED and now < _next_report): return 0
			_divisor = REDUCED
		return _report(now)
	# A model may ask for a full-mask trace after using movement-only prediction.
	# Withdraw the preference immediately, then remain silent for this predictor.
	if needs_full_mask or not active or _last_ms < 0 or now < _last_ms:
		_last_ms = now if active and not needs_full_mask else -1
		_start_ms = now
		_frames = 0
		_clear_evidence()
		_divisor = FULL
		_hold_ms = INITIAL_HOLD_MS
		_recover_at_ms = 0
		_last_raise_ms = -1
		return _report(now) if needs_full_mask and _reduction_requested else 0
	if now - _last_ms > 250:
		# A foreground hitch invalidates the FPS window, not a pending hold.
		_last_ms = now
		_start_ms = now
		_frames = 0
		_clear_evidence()
		return _report(now) if _divisor != FULL and now >= _next_report else 0
	_last_ms = now
	_frames += 1
	var elapsed := now - _start_ms
	if elapsed < 1000: return 0
	var fps := 1000.0 * _frames / elapsed
	_frames = 0
	_start_ms = now
	# Count overlapping windows so crossing a threshold keeps slower evidence.
	_below_24 = _below_24 + 1 if fps < 24.0 else 0
	_below_20 = _below_20 + 1 if fps < 20.0 else 0
	_below_17 = _below_17 + 1 if fps < 17.0 else 0
	_at_least_20 = _at_least_20 + 1 if fps >= 20.0 else 0
	_at_least_23 = _at_least_23 + 1 if fps >= 23.0 else 0
	_at_least_27 = _at_least_27 + 1 if fps >= 27.0 else 0
	var target := _divisor
	if _below_17 >= 3: target = LOW
	elif _below_20 >= 3 and _divisor in [FULL, TWO_THIRDS]: target = REDUCED
	elif _below_24 >= 3 and _divisor == FULL: target = TWO_THIRDS
	elif now >= _recover_at_ms:
		if _divisor == LOW and _at_least_20 >= 5: target = REDUCED
		elif _divisor == REDUCED and _at_least_23 >= 5: target = TWO_THIRDS
		elif _divisor == TWO_THIRDS and _at_least_27 >= 5: target = FULL
	# Only recovery is gated. Keep renewing the current rate during the hold.
	if target != _divisor:
		_change_rate(target, now)
	elif _divisor == FULL or now < _next_report:
		return 0
	return _report(now)


func _report(now: int) -> int:
	_reduction_requested = _divisor != FULL
	_next_report = now + REFRESH_MS
	sequence += 1
	return _divisor


func _change_rate(target: int, now: int) -> void:
	if AUTO_TIERS.find(target) > AUTO_TIERS.find(_divisor):
		# A further drop within the same hold is not another failed probe.
		if _last_raise_ms >= 0:
			_hold_ms = mini(MAX_HOLD_MS, _hold_ms * 2) if now - _last_raise_ms <= PROBE_MS else INITIAL_HOLD_MS
		_recover_at_ms = now + _hold_ms
		_last_raise_ms = -1
	else:
		# Observe the intermediate tier before taking another step up.
		_last_raise_ms = now
		_recover_at_ms = now + PROBE_MS
		_clear_evidence()
	_divisor = target


func _clear_evidence() -> void:
	_below_24 = 0
	_below_20 = 0
	_below_17 = 0
	_at_least_20 = 0
	_at_least_23 = 0
	_at_least_27 = 0


# Keep movement prediction dependencies at full rate. The exclusion comes
# from the server's registered Player, never from the requesting packet.
static func tier_for(divisor: int, owner: SimulationEntity, entity: SimulationEntity,
		collision: Collision) -> int:
	if divisor <= FULL or entity == null or owner == null or owner == entity or entity.controller == owner.controller \
			or entity.discontinuity or entity.model_kind.policy.mode == SyncPolicy.Mode.SERVER_STATE:
		return FULL
	# In auto only distant server motion follows the lower tiers. Fixed
	# leases map every non-full tier to their configured schedule in due().
	var tier := TWO_THIRDS
	if entity.model_kind.policy.mode == SyncPolicy.Mode.SERVER_MOTION:
		# The generic position projection can substitute the origin or mix
		# 2D pixels with 3D world units. Only compare matching motion states.
		var source := owner.binding._state
		var target := entity.binding._state
		var squared: float
		if source is MotionState2D and target is MotionState2D:
			squared = source.position.distance_squared_to(target.position)
			if squared <= 512.0 * 512.0: return FULL
		elif source is MotionState3D and target is MotionState3D:
			squared = source.position.distance_squared_to(target.position)
			if squared <= 20.0 * 20.0: return FULL
		else:
			return FULL
		if not is_finite(squared): return FULL
		tier = divisor
	if collision.has_backend(entity) or collision.queried_by(owner, entity, owner.binding.client_prediction_excluded_layers):
		return FULL
	return tier
