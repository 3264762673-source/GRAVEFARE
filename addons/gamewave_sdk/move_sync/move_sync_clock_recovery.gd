extends RefCounted
## MoveSync's compatibility adapter for the pinned netfox clock (every mode).
## Reanchors the existing clock; it never advances ticks or owns another clock.
## The private scheduling fields are intentionally confined to this adapter.

const SdkLog := preload("res://addons/gamewave_sdk/monitoring/sdk_log.gd")
## netfox advances _tick and _next_tick_time together, so after start or a
## reanchor `_tick - _next_tick_time * tickrate` stays in (-1, 0]. Only the
## native stall branch moves _tick without the schedule, leaving the gap at the
## pause-frame error minus up to two ticks of scheduling phase. A gap outside the
## tolerance therefore means that branch ran unrepaired: the stall landed after
## this frame's hook. Reanchoring then is what an earlier hook would have done.
const ORIGIN_SPLIT_TOLERANCE_TICKS := 1.5
## Passive backlog observation (server only). A frame shorter than stall_threshold
## runs at most max_ticks_per_frame ticks, so a sustained overload lets the executed
## tick trail the reference clock without any stall or panic. A five-second window
## whose every sample trails by at least BACKLOG_REPORT_TICKS starts an episode; a
## single long frame that is caught up again does not. An episode reports `started`
## and `ongoing` summaries every minute (WARN), and `recovered` (INFO) after a whole
## window stays below the threshold. Observation never changes the clock.
const BACKLOG_REPORT_TICKS := 15
const BACKLOG_WINDOW_SECONDS := 5.0
const BACKLOG_SUMMARY_SECONDS := 60.0
const DEFAULT_TICK_CAP := 8
# Repay up to one extra step per sixteen real intervals under sustained
# remote intent. Idle worlds retain the full configured catch-up rate.
const INPUT_RECOVERY_RATE := 17.0 / 16.0
## Clients synchronize to the server process clock, which a backlogged authority's
## executed tick trails. The client estimates that lag from accepted authority ticks
## and reports a reference that follows the executed timeline (plus this tolerance)
## instead of outrunning it. Healthy frame phase and latency stay below the
## tolerance and leave the reference unchanged. Network delay only inflates a
## sample, so each window keeps its minimum. Scope: the lag value belongs to the
## connection's clock generation (adapter start, after_sync retire it); its
## measurement, the authority floor and the open window belong to a map visit.
## Entering a visit (join, map change, same-map transfer) keeps the value but marks
## it unmeasured, and the first own authority state of the visit replaces it at
## once. Otherwise a client ahead of the executed tick by more than the replay
## history (on join, or after a sample-free transfer gap while the backlog grew)
## sees every later own checkpoint expire and never obtains a sample.
const TIMELINE_TOLERANCE_TICKS := 3.0
const TIMELINE_WINDOW_SECONDS := 1.0
const Timeline := preload("move_sync_authority_timeline_clock.gd")
const CollisionHistory := preload("res://addons/gamewave_sdk/simulation/simulation_collision_history.gd")
## Typed clients steer by input arrival instead (`observe_input_timing`): the server
## reports, per controls packet, its proposed tick minus the server tick at receipt.
## With adaptive lead disabled, the controller only keeps the margin inside the
## SDK's own admission and replay limits, acting when the margin crosses them or,
## from its measured growth, would cross them before the next feedback can arrive.
## Early inputs can delay the reference by the observed margin. Late inputs can
## advance it to proven authority. A repair fences feedback for earlier inputs. A single out-of-limit sample,
## such as one packet delayed alone, is not clock evidence: two consecutive samples
## must leave the same limit, and the prediction horizon covers that extra feedback
## interval. Any other repair that moves the timeline (stall, origin split, lead,
## panic, after_sync), and a map change that resets the barrier, fences feedback:
## samples in flight describe the old timeline, so the next sample only raises the
## barrier to the newest sent input and clears the pending side and growth.
const INPUT_FEEDBACK_TICKS := 3
const INPUT_BEHIND_TICKS := 120
const INPUT_QUEUE_FRAMES := 120
const INPUT_GROWTH_SECONDS := 0.5
const LEAD_WINDOW_SECONDS := 3.0
const LEAD_DEADBAND := 0.5
const LEAD_MIN_COVERAGE := 2.0
const LEAD_DOWN_HOLD := 5.0
const LEAD_FEEDBACK_TIMEOUT := 1.0
const LEAD_TARGET_MARGIN := 1.0
const LEAD_UP_RATE := 2.0
const LEAD_DOWN_RATE := 0.25

class SentInput extends RefCounted:
	var sequence: int
	var lead: float
	var sent_at: float

class LeadSample extends RefCounted:
	var margin: float
	var received_at: float

class LeadBudget extends RefCounted:
	var history_span := 0.0
	var collision_span := -INF
	var available := false

var _time: _NetworkTime
var _owner_history := preload("owner_prediction_history.gd").new()
var _reference: _NetworkTimeSynchronizer
var _tree: SceneTree
var _authority_floor := -1
var _timeline: Timeline
var _lag_window_start := -1.0
var _lag_window_min := INF
var _lag_known := false
var input_feedback := false
var adaptive_input_lead := false
var _lead_entity := ""
var _sent_inputs: Array[SentInput] = []
var _lead_samples: Array[LeadSample] = []
var _lead_budget := LeadBudget.new()
var _lead_need := 0.0
var _lead_target := 0.0
var _lead_cap := 0.0
var _lead_reason := "inactive"
var _lead_last_time := -1.0
var _lead_down_since := -1.0
var _lead_growing := false
var _lead_released_at := -1.0
var _lead_episode := false
var _lead_reanchored := false
var _lead_safe_since := -1.0
var _lead_reported: Dictionary[String, bool] = {}
var _lead_binding := "inactive"
var _timing_entity := ""
var _timing_barrier := 0
var _timing_last_sequence := 0
var _timing_last_margin := 0
var _timing_anchor_margin := 0.0
var _timing_anchor_time := -1.0
var _timing_growth := 0.0
## 0: no pending sample; +1 / -1: one sample beyond the upper / lower limit.
var _timing_pending := 0
var _timing_fence := false
var _backlog_window_start := -1.0
var _backlog_window_tick := 0
var _backlog_window_frames := 0
var _backlog_window_min := 0
var _backlog_window_max := 0
var _backlog_window_longest := 0.0
var _backlog_since := -1.0
var _backlog_episode_peak := 0
var _backlog_interval_start := 0.0
var _backlog_interval_tick := 0
var _backlog_interval_frames := 0
var _backlog_interval_peak := 0
var _backlog_interval_longest := 0.0
var _catching_up := false
var _next_input_step := -1.0
var _saved_tick_cap := 0


## Resolved at use time so tickrate negotiation also applies to the lead budget.
func prediction_history_limit() -> int:
	return _owner_history.limit(NetworkRollback.history_limit, _time.tickrate if _time != null else 0)


func start(tree: SceneTree) -> Error:
	stop()
	_time = tree.root.get_node_or_null("NetworkTime") as _NetworkTime
	_reference = tree.root.get_node_or_null("NetworkTimeSynchronizer") as _NetworkTimeSynchronizer
	if _time == null or _reference == null: return ERR_UNCONFIGURED
	_tree = tree
	# Resolve export features at the SDK adapter boundary. Keep the pinned
	# Netfox scheduler unchanged and retain its default when no setting exists.
	_apply_configured_tick_cap()
	# Installed for every role: a peer may start before its client connection
	# exists. Only clients estimate a lag; with none, it reports the wrapped time.
	_timeline = Timeline.new(_reference._clock)
	_reference._clock = _timeline
	_lag_known = false
	_time.after_sync.connect(_after_sync)
	_time.after_tick_loop.connect(_restore_tick_cap)
	_reference.on_panic.connect(_on_panic)
	# SceneTree emits these before processing the existing autoload. Detect a
	# stall before its partial pause reset can split tick and clock origins.
	_tree.process_frame.connect(_before_process)
	_tree.physics_frame.connect(_before_physics)
	return OK


func _apply_configured_tick_cap() -> void:
	var setting := "netfox/time/max_ticks_per_frame"
	if ProjectSettings.has_setting(setting):
		_set_configured_tick_cap(ProjectSettings.get_setting_with_override(setting))
		return
	# Feature-only settings are valid too. Check for an active override before
	# asking Godot to resolve it, since an absent setting produces a warning.
	for property: Dictionary in ProjectSettings.get_property_list():
		var name := String(property.name)
		if not name.begins_with(setting + "."): continue
		for feature: String in name.trim_prefix(setting + ".").split("."):
			if OS.has_feature(feature.strip_edges()):
				_set_configured_tick_cap(ProjectSettings.get_setting_with_override(setting))
				return


func _set_configured_tick_cap(value: Variant) -> void:
	if value is int and value > 0:
		_time._max_ticks_per_frame = value
		return
	# Never preserve an invalid value already cached by the vendor at startup.
	_time._max_ticks_per_frame = DEFAULT_TICK_CAP
	SdkLog.warn("sync", "[move_sync] netfox/time/max_ticks_per_frame must be a positive integer; using default %d" % DEFAULT_TICK_CAP)


func _before_process() -> void:
	if _time != null and not _time.sync_to_physics: _before_frame()


func _before_physics() -> void:
	if _time != null and _time.sync_to_physics: _before_frame()


func _before_frame() -> void:
	_restore_tick_cap()
	_catching_up = false
	if not is_instance_valid(_time) or not _time._is_active() or _tree.paused:
		_next_input_step = -1.0
		return
	var elapsed := _time._clock.get_raw_time() - _time._clock.last_step
	if _time._was_paused or elapsed > _time.stall_threshold:
		_fence_input_timing()
		_reanchor()
		return
	# A stall inside this frame after the hook (a process_frame callback or a
	# coroutine resumed by it) reaches the native branch first. Repair the split
	# origin on the next frame before convergence can make it permanent.
	var split := float(_time._tick) - _time._next_tick_time * float(_time.tickrate)
	if absf(split) > ORIGIN_SPLIT_TOLERANCE_TICKS:
		SdkLog.info("sync", "[move_sync] clock origin split repaired split_ticks=%.2f tick=%d" % [split, _time._tick])
		_fence_input_timing()
		_reanchor()
		return
	# A client may follow a server slower than its minimum stretch (1/max_time_stretch)
	# can track. The reference keeps up, the stretched scheduler cannot; treat a lead
	# beyond the stall threshold like a stall. The server keeps its backlog instead.
	# An accepted authority tick stays a lower bound: when a recovering server jumps
	# ahead of a lagging reference, pulling back below it would fight observe_authority.
	if not _time.multiplayer.is_server():
		var floor_time := maxf(_reference.get_time(), float(_authority_floor) / float(_time.tickrate))
		var lead := float(_time._tick) / float(_time.tickrate) - floor_time
		if lead > _time.stall_threshold:
			SdkLog.info("sync", "[move_sync] clock lead over reference repaired lead_ticks=%.1f tick=%d" % [lead * _time.tickrate, _time._tick])
			_fence_input_timing()
			_reanchor(_authority_floor)
			return
	_observe_backlog(elapsed)
	# Only unfinished work carried from a previous frame is debt. Several
	# ordinarily due steps on a low-FPS server still run together.
	_catching_up = input_feedback and _time.multiplayer.is_server() and _time.diagnostic_backlog_ticks() > 0
	if not _catching_up:
		_next_input_step = -1.0
	elif _next_input_step >= 0.0:
		var now := _time._clock.get_raw_time()
		var interval := _time.ticktime / INPUT_RECOVERY_RATE
		# A deadline is at most one interval ahead. After a wall-clock
		# rollback, wait one interval instead of freezing until the old time.
		_next_input_step = minf(_next_input_step, now + interval)
		# Discard credit only if a whole extra step would exceed the cap.
		# Rounding a fractional interval away each frame can stall recovery
		# at low caps even when the host has spare capacity.
		if now - _next_input_step >= _time.max_ticks_per_frame * interval:
			_next_input_step = now - (_time.max_ticks_per_frame - 1) * interval
		if now < _next_input_step:
			# A deferred call can run between process_frame and _process.
			# Keep this frame's zero allowance until the next frame hook
			# (or retirement). Netfox still samples elapsed time normally.
			_saved_tick_cap = _time.max_ticks_per_frame
			_time._max_ticks_per_frame = 0


func _pace_committed_tick(remote_intent: bool) -> void:
	if not _catching_up: return
	if not remote_intent or _time.diagnostic_backlog_ticks() <= 1:
		_next_input_step = -1.0
		return
	# The first live step starts a new interval without banking prior idle
	# time. Netfox checks its limit again after this complete transaction.
	var now := _time._clock.last_step
	if _next_input_step < 0.0: _next_input_step = now
	_next_input_step += _time.ticktime / INPUT_RECOVERY_RATE
	if _next_input_step > now and _time.max_ticks_per_frame > 1:
		_saved_tick_cap = _time.max_ticks_per_frame
		_time._max_ticks_per_frame = 1


func _restore_tick_cap() -> void:
	if _saved_tick_cap == 0: return
	if is_instance_valid(_time): _time._max_ticks_per_frame = _saved_tick_cap
	_saved_tick_cap = 0


## One accepted authority tick is a sample of how far the server's executed tick
## trails its process clock: synchronized process time, minus the tick time, minus
## half the round trip. Delay only inflates a sample; each window keeps its minimum.
## A larger lag is followed by the lead repair, a smaller one by observe_authority.
func _observe_authority_lag(tick: int) -> void:
	if input_feedback or _timeline == null or _reference._clock != _timeline or _time.multiplayer.is_server(): return
	var now := _timeline.get_raw_time()
	var sample := _timeline.process_time() - float(tick) / float(_time.tickrate) - _reference.rtt * 0.5
	if not is_finite(sample): return
	if not _lag_known:
		# Bootstrap: one sample is a provisional upper bound; windows refine it.
		_timeline.lag = maxf(0.0, sample - TIMELINE_TOLERANCE_TICKS / float(_time.tickrate))
		_lag_known = true
		_lag_window_start = now
		_lag_window_min = INF
		return
	_lag_window_min = minf(_lag_window_min, sample)
	if _lag_window_start < 0.0: _lag_window_start = now
	if now - _lag_window_start < TIMELINE_WINDOW_SECONDS: return
	_timeline.lag = maxf(0.0, _lag_window_min - TIMELINE_TOLERANCE_TICKS / float(_time.tickrate))
	_lag_window_start = now
	_lag_window_min = INF


## Read-only clock evidence for diagnostics records. `clock_reference_tick` is the
## synchronized reference time in ticks (the host's own time on the server, the
## estimate of it on a client); `clock_backlog_ticks` is how far the executed tick
## trails it. Empty while no active clock is bound.
func clock_diagnostics() -> Dictionary:
	if not is_instance_valid(_time) or not is_instance_valid(_reference) or not _time._is_active(): return {}
	var reference_tick := _time.seconds_to_ticks(_reference.get_time())
	var record := {"clock_reference_tick": reference_tick, "clock_backlog_ticks": reference_tick - int(_time.tick)}
	if _timeline != null: record["clock_authority_lag_ticks"] = snappedf(_timeline.lag * _time.tickrate, 0.1)
	if input_feedback and not _timing_entity.is_empty(): record["clock_input_margin_ticks"] = _timing_last_margin
	if adaptive_input_lead and _timeline != null:
		var realized := _realized_lead()
		record.merge({"input_lead": _timeline.input_lead * _time.tickrate,
			"ell_r": realized, "L_need": _lead_need, "L_target": _lead_target,
			"L_max": _lead_cap, "input_lead_reason": _lead_reason,
			"input_lead_binding_budget": _lead_binding,
			"tracking_error_ticks": realized - _timeline.input_lead * _time.tickrate})
	return record


## Internal lead-free reference mapping for remote presentation.
func presentation_tick() -> float:
	if adaptive_input_lead and _timeline != null and _reference._clock == _timeline:
		return _timeline.presentation_time() * float(_time.tickrate)
	return float(_time.tick) + _time.tick_factor


## Internal successful-controls evidence. ACKs deliberately do not retire it.
func record_input_sent(entity_key: String, sequence: int, proposed_tick: int, base_ticks: float) -> void:
	if not adaptive_input_lead or entity_key != _lead_entity or _timeline == null: return
	var now := _timeline.get_raw_time()
	_prune_sent(now)
	var record := SentInput.new()
	record.sequence = sequence
	record.lead = float(proposed_tick) - base_ticks
	record.sent_at = now
	_sent_inputs.append(record)
	while _sent_inputs.size() > ceili(2.0 * _time.tickrate): _sent_inputs.pop_front()


## Internal local-controller lifetime notification, independent of feedback arrival.
func controlled_entity_changed(entity_key: String) -> void:
	if not adaptive_input_lead or entity_key == _lead_entity: return
	_lead_entity = entity_key
	_sent_inputs.clear()
	_clear_lead_window()
	_reset_lead_episode()
	_reset_input_timing()
	_timing_entity = entity_key
	_lead_budget = LeadBudget.new()


func _prune_sent(now: float, barrier: int = -1) -> void:
	while not _sent_inputs.is_empty() and (now - _sent_inputs[0].sent_at > 2.0 or _sent_inputs[0].sequence <= barrier):
		_sent_inputs.pop_front()


func _sent_input(sequence: int, now: float) -> SentInput:
	_prune_sent(now)
	for record: SentInput in _sent_inputs:
		if record.sequence == sequence: return record
	return null


func _clear_lead_window() -> void:
	_lead_samples.clear()
	_lead_down_since = -1.0
	_lead_last_time = -1.0
	_lead_growing = false


func _reset_lead_episode() -> void:
	_lead_episode = false
	_lead_reanchored = false
	_lead_safe_since = -1.0
	_lead_reported.erase("over_budget")
	_lead_reported.erase("reference_over_cap")
	_lead_reported.erase("capped")
	_lead_need = 0.0
	_lead_target = 0.0
	_lead_cap = 0.0
	_lead_reason = "inactive"
	_lead_binding = "inactive"


func _reset_lead_clock() -> void:
	if _timeline != null: _timeline.input_lead = 0.0
	_sent_inputs.clear()
	_clear_lead_window()
	_reset_lead_episode()
	_lead_budget = LeadBudget.new()
	_lead_released_at = -1.0
	_lead_reported.clear()


func _realized_lead() -> float:
	return float(_time.tick) + _time.tick_factor - _timeline.presentation_time() * _time.tickrate


func _input_upper() -> float:
	var rtt_ticks := maxf(0.0, _reference.rtt) * _time.tickrate
	return maxf(1.0, minf(float(SimulationEntity.MAX_INPUT_FUTURE_TICKS),
		minf(float(INPUT_QUEUE_FRAMES), float(prediction_history_limit()) - rtt_ticks)) - 1.0)


func _input_horizon() -> float:
	return maxf(0.0, _reference.rtt) + 2.0 * float(INPUT_FEEDBACK_TICKS) / float(_time.tickrate)


func _lead_up_rate() -> float:
	return minf(LEAD_UP_RATE, 0.5 * _time.tickrate * maxf(0.0, _time.clock_stretch_max - 1.0))


func _lead_projection(base_margin: float, horizon: float) -> float:
	var carried := maxf(_realized_lead(), _timeline.input_lead * _time.tickrate)
	var growth := 0.0
	if _lead_growing and _lead_target > carried + LEAD_DEADBAND:
		growth = minf(_lead_up_rate() * horizon, maxf(0.0, _lead_target - carried))
	return base_margin + _timing_growth * horizon + carried + growth


func regulate_input_lead(frame_seconds: float) -> void:
	_lead_growing = false
	if not adaptive_input_lead or _timeline == null or not input_feedback \
			or not _time._is_active() or _time.multiplayer.is_server(): return
	var rate := float(_time.tickrate)
	var now := _timeline.get_raw_time()
	var dt := minf(maxf(0.0, frame_seconds), maxf(0.0, now - _lead_last_time)) if _lead_last_time >= 0.0 else 0.0
	_lead_last_time = now
	while not _lead_samples.is_empty() and now - _lead_samples[0].received_at > LEAD_WINDOW_SECONDS:
		_lead_samples.pop_front()
	var applied := _timeline.input_lead * rate
	var realized := _realized_lead()
	var high := -INF
	var margins: Array[float] = []
	for sample: LeadSample in _lead_samples:
		high = maxf(high, sample.margin)
		margins.append(sample.margin)
	var admission := _input_upper() - 2.0 - high - _timing_growth * _input_horizon()
	var history_room := float(prediction_history_limit()) - 2.0 - _lead_budget.history_span
	var collision_room := float(CollisionHistory.MAX_EXTRAPOLATION_TICKS) - 2.0 - _lead_budget.collision_span
	_lead_cap = 0.25 * rate
	_lead_binding = "time"
	if admission < _lead_cap:
		_lead_cap = admission
		_lead_binding = "admission"
	if realized + history_room < _lead_cap:
		_lead_cap = realized + history_room
		_lead_binding = "history"
	if realized + collision_room < _lead_cap:
		_lead_cap = realized + collision_room
		_lead_binding = "collision"
	if not _lead_budget.available and applied < _lead_cap:
		_lead_cap = applied
		_lead_binding = "dependency"
	var expected := LEAD_WINDOW_SECONDS * rate / float(INPUT_FEEDBACK_TICKS)
	var warm := margins.size() >= clampi(ceili(0.6 * expected), 6, 20) \
		and _lead_samples[-1].received_at - _lead_samples[0].received_at >= LEAD_MIN_COVERAGE
	if warm:
		margins.sort()
		_lead_need = maxf(0.0, LEAD_TARGET_MARGIN - margins[maxi(1, ceili(0.1 * margins.size())) - 1])
	var previous_target := _lead_target
	_lead_target = minf(_lead_need, maxf(0.0, _lead_cap))
	if _lead_target > previous_target: _lead_down_since = -1.0
	var admission_now := high + _timing_growth * _input_horizon() + maxf(realized, applied)
	var over := history_room < 0.0 or collision_room < 0.0 or admission_now > _input_upper() - 2.0
	if over:
		_lead_episode = true
		_lead_safe_since = -1.0
		var repaired := clampf(_lead_cap, 0.0, applied)
		_timeline.input_lead = repaired / rate
		var hard := _lead_budget.history_span > prediction_history_limit() \
			or _lead_budget.collision_span > CollisionHistory.MAX_EXTRAPOLATION_TICKS \
			or admission_now >= _input_upper()
		var reanchor := hard and not _lead_reanchored
		if applied - repaired >= LEAD_DEADBAND or reanchor:
			_fence_input_timing()
		else:
			_clear_lead_window()
		if reanchor:
			_lead_reanchored = true
			_reanchor(_authority_floor)
		_set_lead_reason("over_budget")
		return
	if _lead_episode:
		if _lead_safe_since < 0.0: _lead_safe_since = now
		if now - _lead_safe_since >= 1.0:
			_lead_episode = false
			_lead_reanchored = false
			_lead_reported.erase("over_budget")
	if applied > maxf(0.0, _lead_cap):
		_timeline.input_lead = maxf(0.0, _lead_cap) / rate
		_lead_down_since = -1.0
		_set_lead_reason("reference_over_cap")
		return
	_lead_reported.erase("reference_over_cap")
	if not _lead_budget.available:
		_lead_down_since = -1.0
		_set_lead_reason("dependency_unavailable")
		return
	_lead_reported.erase("dependency_unavailable")
	if _lead_need <= _lead_cap: _lead_reported.erase("capped")
	if _time.clock_stretch_max <= 1.0 or expected < 6.0:
		_set_lead_reason("stretch_disabled" if _time.clock_stretch_max <= 1.0 else "feedback_rate")
		return
	if _lead_entity.is_empty() or _timing_fence or _lead_samples.is_empty() \
			or now - _lead_samples[-1].received_at > LEAD_FEEDBACK_TIMEOUT or now == _lead_released_at:
		_lead_down_since = -1.0
		_set_lead_reason("capped" if _lead_need > _lead_cap else "feedback_hold")
		return
	if not warm:
		_lead_down_since = -1.0
		_set_lead_reason("warmup")
		return
	_set_lead_reason("capped" if _lead_need > _lead_cap else "within_budget")
	if _lead_target > applied + LEAD_DEADBAND:
		_lead_growing = true
		_lead_down_since = -1.0
		applied = minf(_lead_target, applied + _lead_up_rate() * dt)
	elif _lead_target < applied - LEAD_DEADBAND:
		if _lead_down_since < 0.0: _lead_down_since = now
		if now - _lead_down_since >= LEAD_DOWN_HOLD:
			var down := minf(LEAD_DOWN_RATE, 0.5 * rate * (1.0 - 1.0 / _time.clock_stretch_max))
			applied = maxf(_lead_target, applied - down * dt)
	else:
		_lead_down_since = -1.0
	_timeline.input_lead = applied / rate


func _set_lead_reason(reason: String) -> void:
	_lead_reason = reason
	if reason not in ["over_budget", "reference_over_cap", "capped", "dependency_unavailable", "stretch_disabled", "feedback_rate"]: return
	if _lead_reported.has(reason): return
	_lead_reported[reason] = true
	SdkLog.info("sync", "[move_sync] input lead capped reason=%s lead=%.2f realized=%.2f cap=%.2f need=%.2f target=%.2f budget=%s" % [reason, _timeline.input_lead * _time.tickrate, _realized_lead(), _lead_cap, _lead_need, _lead_target, _lead_binding])


func _observe_backlog(frame_seconds: float) -> void:
	if not _time.multiplayer.is_server(): return # Server-only report.
	var now := _time._clock.get_raw_time()
	var tick := int(_time.tick)
	var backlog := _time.seconds_to_ticks(_reference.get_time()) - tick
	if _backlog_window_start < 0.0:
		# Open the window at this frame boundary; frames are counted as intervals.
		_reset_backlog_window(now, tick)
		return
	_backlog_window_frames += 1
	_backlog_window_min = mini(_backlog_window_min, backlog)
	_backlog_window_max = maxi(_backlog_window_max, backlog)
	_backlog_window_longest = maxf(_backlog_window_longest, frame_seconds)
	if now - _backlog_window_start < BACKLOG_WINDOW_SECONDS: return
	if _backlog_since < 0.0:
		if _backlog_window_min >= BACKLOG_REPORT_TICKS:
			_backlog_since = _backlog_window_start
			_backlog_episode_peak = _backlog_window_max
			_begin_backlog_interval(_backlog_window_start, _backlog_window_tick)
			_add_backlog_window()
			_emit_backlog("started", now, tick, backlog, _backlog_interval_peak)
			_begin_backlog_interval(now, tick)
	else:
		_add_backlog_window()
		_backlog_episode_peak = maxi(_backlog_episode_peak, _backlog_window_max)
		if _backlog_window_max < BACKLOG_REPORT_TICKS:
			_emit_backlog("recovered", now, tick, backlog, _backlog_episode_peak)
			_backlog_since = -1.0
		elif now - _backlog_interval_start >= BACKLOG_SUMMARY_SECONDS:
			_emit_backlog("ongoing", now, tick, backlog, _backlog_interval_peak)
			_begin_backlog_interval(now, tick)
	_reset_backlog_window(now, tick)


func _reset_backlog_window(now: float, tick: int) -> void:
	_backlog_window_start = now
	_backlog_window_tick = tick
	_backlog_window_frames = 0
	_backlog_window_min = 9223372036854775807
	_backlog_window_max = -9223372036854775807
	_backlog_window_longest = 0.0


func _begin_backlog_interval(now: float, tick: int) -> void:
	_backlog_interval_start = now
	_backlog_interval_tick = tick
	_backlog_interval_frames = 0
	_backlog_interval_peak = 0
	_backlog_interval_longest = 0.0


func _add_backlog_window() -> void:
	_backlog_interval_frames += _backlog_window_frames
	_backlog_interval_peak = maxi(_backlog_interval_peak, _backlog_window_max)
	_backlog_interval_longest = maxf(_backlog_interval_longest, _backlog_window_longest)


## `peak_backlog_ticks` covers the reported interval, or the whole episode when recovered.
func _emit_backlog(phase: String, now: float, tick: int, backlog: int, peak: int) -> void:
	var interval := now - _backlog_interval_start
	var advanced := tick - _backlog_interval_tick
	SdkLog.event(GameWaveLog.Level.INFO if phase == "recovered" else GameWaveLog.Level.WARN, "sync", {
		"event_name": "gamewave.clock_backlog", "phase": phase, "source_role": "server",
		"timestamp_ms": int(Time.get_unix_time_from_system() * 1000),
		"monotonic_ms": Time.get_ticks_msec(), "tick": tick,
		"clock_reference_tick": tick + backlog, "clock_backlog_ticks": backlog,
		"peak_backlog_ticks": peak, "duration_ms": roundi((now - _backlog_since) * 1000.0),
		"interval_ms": roundi(interval * 1000.0), "interval_ticks": advanced,
		"interval_frames": _backlog_interval_frames,
		"longest_frame_ms": roundi(_backlog_interval_longest * 1000.0),
		"observed_tickrate": snappedf(float(advanced) / interval, 0.01) if interval > 0.0 else 0.0,
		"threshold_ticks": BACKLOG_REPORT_TICKS, "tickrate": int(_time.tickrate),
		"max_ticks_per_frame": int(_time.max_ticks_per_frame)})


## Client typed input arrival feedback. `margin` is the proposed tick minus the server
## tick at receipt; `sent_sequence` is the newest controls sequence already sent.
func observe_input_timing(entity_key: String, sequence: int, margin: int, sent_sequence: int,
		authority_at_receipt: int = -1) -> void:
	if _timeline == null or _reference._clock != _timeline or not is_instance_valid(_time) \
			or not _time._is_active() or _time.multiplayer.is_server(): return
	if adaptive_input_lead and (entity_key != _lead_entity or _lead_entity.is_empty()): return
	if entity_key != _timing_entity:
		# Each controlled entity restarts its controls sequence.
		_reset_input_timing()
		_timing_entity = entity_key
	if sequence <= _timing_barrier or sequence <= _timing_last_sequence: return
	if _timing_fence:
		# Sent before the repair, or in flight across it: not evidence about the new
		# timeline. Inputs already sent may have been proposed on the old one.
		# Evidence from before the repair, a pending side or measured growth, is
		# not confirmation for the new timeline either.
		_timing_fence = false
		_timing_barrier = maxi(sequence, sent_sequence)
		_timing_pending = 0
		_timing_anchor_time = -1.0
		_timing_growth = 0.0
		if adaptive_input_lead:
			_prune_sent(_timeline.get_raw_time(), _timing_barrier)
			_clear_lead_window()
		return
	_timing_last_sequence = sequence
	_timing_last_margin = margin
	var rate := float(_time.tickrate)
	var now := _timeline.get_raw_time()
	var evidence: SentInput = _sent_input(sequence, now) if adaptive_input_lead else null
	var base_margin := float(margin) - evidence.lead if evidence != null else float(margin)
	if evidence != null:
		var sample := LeadSample.new()
		sample.margin = base_margin
		sample.received_at = now
		_lead_samples.append(sample)
		while not _lead_samples.is_empty() and now - _lead_samples[0].received_at > LEAD_WINDOW_SECONDS:
			_lead_samples.pop_front()
		while _lead_samples.size() > ceili(LEAD_WINDOW_SECONDS * rate): _lead_samples.pop_front()
	if adaptive_input_lead and evidence == null:
		pass
	elif _timing_anchor_time < 0.0:
		_timing_anchor_margin = base_margin
		_timing_anchor_time = now
	elif now - _timing_anchor_time >= INPUT_GROWTH_SECONDS:
		_timing_growth = (base_margin - _timing_anchor_margin) / (now - _timing_anchor_time)
		_timing_anchor_margin = base_margin
		_timing_anchor_time = now
	# Limits come from admission (future window, behind window, queue) and from the
	# replay history: an own checkpoint is about margin + RTT old when it arrives.
	var rtt_ticks := maxf(0.0, _reference.rtt) * rate
	var upper := maxf(1.0, minf(float(SimulationEntity.MAX_INPUT_FUTURE_TICKS),
		minf(float(INPUT_QUEUE_FRAMES), float(prediction_history_limit()) - rtt_ticks)) - 1.0)
	var lower := 1.0 - float(INPUT_BEHIND_TICKS)
	var horizon := maxf(0.0, _reference.rtt) + 2.0 * float(INPUT_FEEDBACK_TICKS) / rate
	var predicted := float(margin) + _timing_growth * horizon
	if evidence != null: predicted = _lead_projection(base_margin, horizon)
	var side := 0
	if float(margin) >= upper: side = 1
	elif float(margin) <= lower: side = -1
	elif predicted >= upper: side = 1
	elif predicted <= lower: side = -1
	if side == 0 or side != _timing_pending:
		_timing_pending = side
		return
	_timing_pending = 0
	var correction := float(margin) / rate
	if margin < 0:
		# A delayed Control can reach the server long after its proposed tick.
		# Only an observed authority tick ahead of the client proves a clock deficit.
		var proven_tick := maxi(_authority_floor, authority_at_receipt)
		if proven_tick <= _time.tick: return
		var headroom := float(proven_tick) / rate - _reference.get_time()
		if headroom <= 0.0: return
		correction = maxf(correction, -headroom)
	_timeline.lag += correction
	_timing_barrier = sent_sequence
	_timing_anchor_time = -1.0
	_timing_growth = 0.0
	if adaptive_input_lead:
		_prune_sent(now, _timing_barrier)
		_clear_lead_window()
		_reset_lead_episode()
	SdkLog.info("sync", "[move_sync] input arrival corrected margin_ticks=%d predicted=%.1f upper=%.1f" % [margin, predicted, upper])
	_reanchor(_authority_floor)


## Feedback only adds lag while inputs approach a limit; nothing else removes it.
## An accepted authority tick bounds how far the executed timeline can be behind
## the process clock (downlink delay only makes that bound larger), so a lag above
## it is no longer needed: the server caught up. Releasing it never puts the client
## ahead of a backlogged authority.
func _release_input_lag() -> void:
	if not input_feedback or _timeline == null or _reference._clock != _timeline \
			or _authority_floor < 0 or _time.multiplayer.is_server(): return
	var bound := maxf(0.0, _timeline.process_time() - float(_authority_floor) / float(_time.tickrate))
	if _timeline.lag > bound:
		_timeline.lag = bound
		if adaptive_input_lead:
			_clear_lead_window()
			_timing_anchor_time = -1.0
			_timing_growth = 0.0
			_lead_released_at = _timeline.get_raw_time()


func _reset_input_timing() -> void:
	_timing_entity = ""
	_timing_barrier = 0
	_timing_last_sequence = 0
	_timing_last_margin = 0
	_timing_anchor_time = -1.0
	_timing_growth = 0.0
	_timing_pending = 0


## A new sync generation is a new clock incarnation: its authority floor and lag
## evidence start empty, then the clock reanchors to the new reference.
func _after_sync() -> void:
	_reset_authority_evidence(true)
	_fence_input_timing()
	_reanchor()


## Any map change, including a same-map transfer, retires the authority evidence of
## the visit. The lag value is kept, so the client does not jump to the process
## clock during the transfer, but the next visit's first own state remeasures it.
func leave_map() -> void:
	_reset_authority_evidence(false)
	if adaptive_input_lead:
		_reset_lead_clock()
		_lead_entity = ""
	_lag_known = false
	# The reset reopens the sequence barrier; samples still in flight from the old
	# visit must not apply an already corrected margin again.
	_fence_input_timing()


func _reset_authority_evidence(retire_lag: bool) -> void:
	_reset_input_timing()
	_authority_floor = -1
	_lag_window_start = -1.0
	_lag_window_min = INF
	if retire_lag:
		_lag_known = false
		if _timeline != null: _timeline.lag = 0.0
		if adaptive_input_lead: _reset_lead_clock()


func _on_panic(_offset: float) -> void:
	if is_instance_valid(_time) and _time._is_active():
		if adaptive_input_lead: _reset_lead_clock()
		_fence_input_timing()
		_reanchor()


## Feedback corrections set their own barrier; observe_authority's forward reanchor
## is not fenced because a lagging client needs that feedback to release its lag.
func _fence_input_timing() -> void:
	if input_feedback: _timing_fence = true
	if adaptive_input_lead:
		_clear_lead_window()
		_timing_pending = 0
		_timing_anchor_time = -1.0
		_timing_growth = 0.0


## A validated authoritative snapshot/checkpoint is a lower bound on server time. Asymmetric
## latency can put the estimated clock behind a snapshot already received.
## Recover the existing clock once; never wait for it at a frozen display pose.
func observe_authority(tick: int) -> void:
	if not is_instance_valid(_time) or not _time._is_active(): return
	_observe_authority_lag(tick)
	_authority_floor = maxi(_authority_floor, tick)
	_release_input_lag()
	if tick <= _time.tick: return
	_reanchor(tick)


func _reanchor(minimum_tick: int = -1) -> void:
	if not is_instance_valid(_time) or not is_instance_valid(_reference): return
	_restore_tick_cap()
	_catching_up = false
	_next_input_step = -1.0
	var reference := maxf(_reference.get_time(), float(minimum_tick) / _time.tickrate)
	_time._clock.set_time(reference)
	_time._tick = maxi(minimum_tick, _time.seconds_to_ticks(reference))
	_time._last_process_time = reference
	_time._next_tick_time = reference
	_time._clock_stretch_factor = 1.0
	_time._was_paused = false
	# A reanchor moves the tick on purpose; restart the observation window.
	_backlog_window_start = -1.0


func stop() -> void:
	_restore_tick_cap()
	_catching_up = false
	_next_input_step = -1.0
	if is_instance_valid(_time) and _time.after_tick_loop.is_connected(_restore_tick_cap):
		_time.after_tick_loop.disconnect(_restore_tick_cap)
	_reset_lead_clock()
	_lead_entity = ""
	adaptive_input_lead = false
	if is_instance_valid(_time) and _time.after_sync.is_connected(_after_sync):
		_time.after_sync.disconnect(_after_sync)
	if is_instance_valid(_reference) and _reference.on_panic.is_connected(_on_panic):
		_reference.on_panic.disconnect(_on_panic)
	if _timeline != null and is_instance_valid(_reference) and _reference._clock == _timeline:
		# Hand the current synchronized offset back to the original clock object.
		_timeline.source.offset = _timeline.offset
		_reference._clock = _timeline.source
	_timeline = null
	_lag_window_start = -1.0
	_lag_window_min = INF
	_lag_known = false
	input_feedback = false
	_reset_input_timing()
	_timing_fence = false
	if is_instance_valid(_tree):
		if _tree.process_frame.is_connected(_before_process): _tree.process_frame.disconnect(_before_process)
		if _tree.physics_frame.is_connected(_before_physics): _tree.physics_frame.disconnect(_before_physics)
	_tree = null
	_time = null
	_reference = null
	_backlog_window_start = -1.0
	_backlog_since = -1.0
	_authority_floor = -1
