# Internal, monotonic application-upload policy. This does not own gameplay
# transport state or promise an operating-system/TLS bandwidth reservation.
extends RefCounted

const REQUEST_ALLOWANCE := 1024
const MAX_BODY_BYTES := 1024 * 1024
const MAX_BURST_BYTES := MAX_BODY_BYTES + REQUEST_ALLOWANCE
const NORMAL_GAP_MS := 5000
const PRESSURE_GAP_MS := 10000
# One shared nonrenewable allowance for final direct-upload batches (including
# control-plane entry diagnostics that do not go through host handoff) plus
# per-attempt request overhead.
const HOST_EXIT_BYTES := 64 * 1024
const PRESSURE_STALE_MS := 5000
const MONITOR_PRESSURE_GAP_MS := 30000
const GAMEPLAY_QUIET_MS := 2000
const GAMEPLAY_POLL_MS := 250
const MONITOR_ENVELOPE_ALLOWANCE := 40960
# Initial direct-HTTP exit batch target before a same-destination receipt or
# timeout/rejection observes link speed. Fits typical control-plane exit
# backlogs in one TCP initial congestion window instead of deadlocking at 1 KiB
# under high cross-region RTT.
const HOST_EXIT_DIRECT_INITIAL_TARGET_BYTES := 16 * 1024
# Direct exit grouping cap after a recent same-destination receipt proves the
# link is responsive. Keeps non-handoff routes out of 5 s gameplay pacing
# without changing ordinary gameplay limits.
const HOST_EXIT_DIRECT_TARGET_BYTES := 32 * 1024
# Hard wall-clock cap for best-effort direct-HTTP background diagnostics during
# host_exit (after game cleanup). Critical session observations and active host
# durable handoff routes retain the full remaining host_exit deadline.
const HOST_EXIT_DIRECT_BACKGROUND_MS := 2500
# Grouped exit handoff batches leave 8 KiB headroom below desktop 64 KiB
# timing-IPC framing limits while staying within 2 ms frame bounds.
const HOST_EXIT_HANDOFF_TARGET_BYTES := 57344

var bytes_per_second := 4096
var burst_bytes := MAX_BURST_BYTES
var max_batch_bytes := MAX_BODY_BYTES
var max_queue_bytes := MAX_BODY_BYTES
var configured_queue_bytes := MAX_BODY_BYTES
var payload_visit_limit := 2048
var target_batch_bytes := 1024
var backlog_batch_bytes := 8192
# Independent opt-ins. Existing numeric limits remain available for rollback
# and for protected traffic even while fresh ordinary uploads bypass them.
var immediate_upload_enabled := false
var unbounded_batch_target_enabled := false
var unmetered_upload_enabled := false
var _quiet_link := false
var max_age_ms := 30000
# Four reporting periods give a delayed session batch time to drain.
var interval_age_ms := 120000
var pending_bytes := 0
var pending_events := 0
var busy := false
var gameplay_observed := false
var _tokens := 4096.0
var _refilled_ms := -1
var _credit_rate := 4096
var _pressure_credit := false
var _last_attempt_ms := -1
var _last_protected_attempt_ms := -1
# Only one dispatch can hold the shared lease. Keep its pre-debit state
# until the synchronous direct HTTP offer has either started or declined.
var _prior_tokens := 0.0
var _prior_attempt_ms := -1
var _prior_protected_ms := -1
var _prior_exit_left := -1
var _prior_session_left := 0
var _exit_bytes_left := -1
var _session_exit_bytes_left := 0
var _session_exit_spent := 0
var session_exit_deadline_ms := -1
var _last_monitor_ms := -1
var _last_backlog_ms := -1
var _busy_since_ms := -1
var _busy_until_ms := -1
var _busy_total_ms := 0
var _pressure_observed_ms := -1
var _congested := false
var _reason := "normal"
var _pause_since := -1
var _pause_until := -1
var _paused_total_ms := 0
var _pause_reason := "normal"
var _app_background := false
var _bg_only_since := -1
var _bg_only_total_ms := 0
var counters := {
	"attempted_batches": 0, "attempted_body_bytes": 0,
	"estimated_upload_bytes": 0, "retry_batches": 0,
	"expired_events": 0, "overflow_events": 0, "oversize_events": 0,
	"coalesced_events": 0, "suppressed_reports": 0, "compacted_snapshots": 0,
	"sanitization_truncated_events": 0,
	"paused_upload_attempts": 0, "gameplay_pauses": 0,
	"handed_off_batches": 0, "handed_off_events": 0,
	"admission_usec": 0, "max_admission_usec": 0,
	"collection_usec": 0, "max_collection_usec": 0,
}

func configure(options: Dictionary, now: int) -> bool:
	_refill(now)
	var changed := false
	if options.get("immediate_upload_enabled") is bool and options.immediate_upload_enabled != immediate_upload_enabled:
		immediate_upload_enabled = options.immediate_upload_enabled
		changed = true
	if options.get("unbounded_batch_target_enabled") is bool and options.unbounded_batch_target_enabled != unbounded_batch_target_enabled:
		unbounded_batch_target_enabled = options.unbounded_batch_target_enabled
		changed = true
	if options.get("unmetered_upload_enabled") is bool and options.unmetered_upload_enabled != unmetered_upload_enabled:
		unmetered_upload_enabled = options.unmetered_upload_enabled
		changed = true
	bytes_per_second = clampi(int(options.get("upload_bytes_per_second", bytes_per_second)), 128, 65536)
	if options.has("max_batch_bytes"):
		payload_visit_limit = clampi(int(options.max_batch_bytes), 2048, 8192)
	max_batch_bytes = clampi(int(options.get("max_batch_bytes", max_batch_bytes)), 1024, MAX_BODY_BYTES)
	backlog_batch_bytes = clampi(int(options.get("target_batch_bytes", backlog_batch_bytes)), 1024, 8192)
	burst_bytes = clampi(int(options.get("upload_burst_bytes", burst_bytes)), max_batch_bytes + REQUEST_ALLOWANCE, MAX_BURST_BYTES)
	if session_exit_deadline_ms >= 0:
		# Tightening includes requests already attempted. Raising the cap cannot refill the grant.
		_session_exit_bytes_left = mini(_session_exit_bytes_left, maxi(0, burst_bytes - _session_exit_spent))
	configured_queue_bytes = clampi(int(options.get("max_queue_bytes", configured_queue_bytes)), max_batch_bytes, 1048576)
	max_queue_bytes = configured_queue_bytes
	if options.has("max_event_age_seconds"):
		max_age_ms = clampi(int(float(options.max_event_age_seconds) * 1000.0), 1000, 120000)
		interval_age_ms = max_age_ms
	_tokens = minf(_tokens, float(burst_bytes))
	_update_rate(now)
	return changed

func begin_gameplay(now: int) -> void:
	_quiet_link = false
	gameplay_observed = true
	_refill(now)
	_hold_gameplay(now, "gameplay_warmup")

func _hold_gameplay(now: int, reason: String) -> void:
	paused_ms(now)
	if _pause_since < 0:
		_pause_since = now
		counters.gameplay_pauses += 1
	_pause_until = now + GAMEPLAY_QUIET_MS
	_pause_reason = reason
	_credit_rate = 0
	if _app_background:
		# Freeze background-only suspension while gameplay pause covers [now, _pause_until).
		if _bg_only_since >= 0 and now > _bg_only_since:
			_bg_only_total_ms += now - _bg_only_since
		_bg_only_since = _pause_until

# The monotonic pause clock lets queued incident evidence survive gameplay-only
# suspension. Ordinary errors retain their original wall-clock expiration.
func paused_ms(now: int) -> int:
	if _pause_since >= 0 and now >= _pause_until:
		_paused_total_ms += _pause_until - _pause_since
		_pause_since = -1
		_pause_reason = "normal"
	return _paused_total_ms + (maxi(0, now - _pause_since) if _pause_since >= 0 else 0)

# Track OS background suspension outside gameplay pauses so queued playtime
# evidence does not double-count overlaps or expire while the app is suspended.
func set_app_background(active: bool, now: int) -> void:
	paused_ms(now)
	if active == _app_background: return
	_app_background = active
	if active:
		_bg_only_since = maxi(now, _pause_until) if _pause_since >= 0 else now
	else:
		if _bg_only_since >= 0 and now > _bg_only_since:
			_bg_only_total_ms += now - _bg_only_since
		_bg_only_since = -1

func playtime_suspended_ms(now: int) -> int:
	var paused := paused_ms(now)
	var bg := _bg_only_total_ms + (maxi(0, now - _bg_only_since) if _bg_only_since >= 0 else 0)
	return paused + bg

func gameplay_paused(now: int) -> bool:
	paused_ms(now)
	return _pause_since >= 0

# Keep sampling while gameplay uses an uncertain uplink. This clock only
# covers diagnostic deferral, never a session, business or retry deadline.
func _observe_busy(now: int, active: bool) -> void:
	if _busy_since_ms >= 0 and (not active or now >= _busy_until_ms):
		_busy_total_ms += mini(now, _busy_until_ms) - _busy_since_ms
		_busy_since_ms = -1
		_busy_until_ms = -1
	if active:
		if _busy_since_ms < 0: _busy_since_ms = now
		_busy_until_ms = now + GAMEPLAY_QUIET_MS

func busy_link_ms(now: int) -> int:
	return _busy_total_ms + (mini(now, _busy_until_ms) - _busy_since_ms if _busy_since_ms >= 0 else 0)

func defer_diagnostics(now: int, fast_receipt_ms := -1) -> bool:
	return now < _busy_until_ms and fast_receipt_ms < _busy_since_ms \
		and _exit_bytes_left < 0 and session_exit_deadline_ms < 0

func observe_pressure(now: int, rtt_ms: float, loss: float, buffered: int,
		outbound_bytes_per_second := -1.0, backlog_ticks := 0, probe_timeout := -1.0) -> void:
	_refill(now)
	_pressure_observed_ms = now
	# Missing traffic or loss samples cannot establish a quiet gameplay link.
	_quiet_link = rtt_ms > 0 and rtt_ms < 150 and loss >= 0 and loss < 0.02 \
		and outbound_bytes_per_second >= 0 and outbound_bytes_per_second < 256 \
		and buffered == 0 and backlog_ticks == 0 and probe_timeout < 0.1
	_observe_busy(now, outbound_bytes_per_second >= 256.0 and (rtt_ms >= 150.0 or loss >= 0.02 or probe_timeout >= 0.1))
	# A long round trip is not evidence of queued gameplay work. Only the
	# first real backlog sample can stop uploads. Repeated or alternating
	# observations share that deadline until the backlog sample goes stale.
	_congested = buffered >= 1024 or backlog_ticks >= 2
	if _congested:
		if _last_backlog_ms < 0 or now - _last_backlog_ms > PRESSURE_STALE_MS:
			_hold_gameplay(now, "gameplay_backlog")
		_last_backlog_ms = now
		_reason = "send_queue" if buffered >= 1024 else "gameplay_backlog"
	else:
		_reason = "normal"
	_update_rate(now)

func retire_pressure(now: int) -> void:
	gameplay_observed = false
	_observe_busy(now, false)
	_refill(now)
	paused_ms(now)
	if _pause_since >= 0:
		_paused_total_ms += maxi(0, now - _pause_since)
		_pause_since = -1
	_pause_until = -1
	_pause_reason = "normal"
	if _app_background:
		_bg_only_since = mini(_bg_only_since, now) if _bg_only_since >= 0 else now
	_reason = "normal"
	_congested = false
	_last_backlog_ms = -1
	_pressure_observed_ms = -1
	_update_rate(now)

func congested(now: int) -> bool:
	return pending_bytes >= max_queue_bytes * 3 / 4 or (_congested and _pressure_observed_ms >= 0 and now - _pressure_observed_ms <= PRESSURE_STALE_MS)

# The legacy expansion requires a positive receipt from this destination.
# The opt-in policy packs ready ordinary events up to the actual body limit.
func routine_target(now: int, fast_until: int) -> int:
	if unbounded_batch_target_enabled and _exit_bytes_left < 0 and not congested(now) and not gameplay_paused(now):
		return max_batch_bytes
	if now >= fast_until or congested(now) or gameplay_paused(now):
		return mini(target_batch_bytes, max_batch_bytes)
	if gameplay_observed and (not _quiet_link or _pressure_observed_ms < 0 or now - _pressure_observed_ms > GAMEPLAY_QUIET_MS):
		return mini(target_batch_bytes, max_batch_bytes)
	return mini(maxi(target_batch_bytes, backlog_batch_bytes), max_batch_bytes)


func report_allowed(now: int, final := false) -> bool:
	var backlog := pending_bytes >= max_queue_bytes * 3 / 4
	# Collector payloads are bounded separately from the HTTP body. Do not
	# consume an interval when a configured small queue cannot hold one report.
	var reserve := mini(configured_queue_bytes, mini(max_batch_bytes, MONITOR_ENVELOPE_ALLOWANCE))
	if pending_bytes > configured_queue_bytes - reserve: return false
	# A full queue cannot prime or renew a health cooldown. Preserve the window
	# until backlog falls; the low-frequency exception applies to link pressure.
	if backlog: return false
	# Preparing a final report grants no upload credit or gaming link access.
	if final: return true
	if gameplay_paused(now): return false
	return not congested(now) or _last_monitor_ms < 0 or now - _last_monitor_ms >= MONITOR_PRESSURE_GAP_MS

func monitor_admitted(now: int) -> void:
	_last_monitor_ms = now

func admit(size: int, replaced_bytes := 0, replaced_events := 0) -> bool:
	var now := Time.get_ticks_msec()
	# Another append in the same millisecond earns no credit. Below the
	# backlog threshold it cannot change the rate, pause or queue ceiling.
	if now == _refilled_ms and replaced_bytes == 0 and replaced_events == 0 \
			and max_queue_bytes == configured_queue_bytes and pending_bytes + size < max_queue_bytes * 3 / 4:
		pending_bytes += size
		pending_events += 1
		return true
	_refill(now)
	if replaced_bytes < 0 or replaced_bytes > pending_bytes or replaced_events < 0 or replaced_events > pending_events or pending_bytes - replaced_bytes + size > configured_queue_bytes:
		counters.overflow_events += 1
		return false
	# Replacing queued entries is one accounting transition. In-flight entries
	# never appear in the replacement plan and retain their full occupancy.
	pending_bytes += size - replaced_bytes
	pending_events += 1 - replaced_events
	max_queue_bytes = maxi(configured_queue_bytes, pending_bytes)
	_update_rate(now)
	return true

func release(size: int) -> void:
	var now := Time.get_ticks_msec()
	_refill(now)
	pending_bytes -= size
	pending_events -= 1
	max_queue_bytes = maxi(configured_queue_bytes, pending_bytes)
	_update_rate(now)
	assert(pending_bytes >= 0 and pending_events >= 0)

func begin_host_exit(now: int) -> void:
	if _exit_bytes_left >= 0: return
	# Gameplay has finished. Stop the warmup/pressure pause and fund the
	# terminal allowance once, without exceeding the configured burst cap.
	if _pause_since >= 0: _pause_until = mini(now, _pause_until)
	set_app_background(false, now)
	_refill(now)
	_exit_bytes_left = mini(HOST_EXIT_BYTES, burst_bytes)
	_tokens = maxf(_tokens, float(_exit_bytes_left))

# Ordinary shutdown has no host handoff or extended deadline. Keep this
# allowance separate so it cannot refill gameplay or diagnostic traffic.
func begin_session_exit(deadline: int) -> void:
	if session_exit_deadline_ms >= 0 or _exit_bytes_left >= 0: return
	session_exit_deadline_ms = deadline
	_session_exit_bytes_left = mini(HOST_EXIT_BYTES, burst_bytes)

func session_exit_fits(body_bytes: int, now: int) -> bool:
	return now < session_exit_deadline_ms and body_bytes + REQUEST_ALLOWANCE <= _session_exit_bytes_left

# Launch and first draw can precede the end of startup quiet time.
# The initial yield to measured backlog also covers these requests.
func upload_paused(now: int, early_startup: bool) -> bool:
	return gameplay_paused(now) and not (early_startup and _pause_reason == "gameplay_warmup")

func _unmetered(now: int, ordinary: bool) -> bool:
	return ordinary and unmetered_upload_enabled and _exit_bytes_left < 0 and not congested(now)

func wait_ms(body_bytes: int, now: int, early_startup := false, ordinary := true, session_exit := false, prompt_metered := false) -> int:
	_refill(now)
	if upload_paused(now, early_startup): return GAMEPLAY_POLL_MS
	# Only the first SDK launch and draw attempts may overdraw. begin()
	# still debits the full request. Refill pays down a negative balance
	# before other metered records can use the shared credit.
	if early_startup: return 0
	if session_exit and session_exit_fits(body_bytes, now): return 0
	if not prompt_metered and _unmetered(now, ordinary): return pacing_wait_ms(now, ordinary)
	var cost := body_bytes + REQUEST_ALLOWANCE
	var rate := _rate(now)
	if rate == 0: return 0 if cost <= _tokens else GAMEPLAY_POLL_MS
	var wait := maxi(0, int(ceil((float(cost) - _tokens) * 1000.0 / float(rate))))
	if cost <= _exit_bytes_left: return wait
	# First snapshots and observed intervals keep their full byte charge.
	# Ordinary pacing cannot renew the protected stream's clock.
	return maxi(wait, pacing_wait_ms(now, ordinary or prompt_metered))

func pacing_wait_ms(now: int, ordinary := true) -> int:
	if _last_attempt_ms < 0: return 0
	if congested(now): return maxi(0, PRESSURE_GAP_MS - (now - _last_attempt_ms))
	if immediate_upload_enabled and _exit_bytes_left < 0:
		# Continuous ordinary traffic must not keep pushing out a scheduled
		# session, retry or health report. Pressure still sees every attempt.
		if ordinary or _last_protected_attempt_ms < 0: return 0
		return maxi(0, NORMAL_GAP_MS - (now - _last_protected_attempt_ms))
	return maxi(0, NORMAL_GAP_MS - (now - _last_attempt_ms))

func minimum_pacing_wait_ms(now: int) -> int:
	# This lower bound is independent of queued expiry and changing pressure.
	# It can defer preparation before a sweep without extending a legal send.
	if _last_attempt_ms < 0 or _exit_bytes_left > REQUEST_ALLOWANCE: return 0
	if immediate_upload_enabled and _exit_bytes_left < 0: return 0
	if session_exit_fits(1, now): return 0
	return maxi(0, NORMAL_GAP_MS - (now - _last_attempt_ms))

# Even an immediate end to congestion cannot refill faster than this.
# An exit observation is protected traffic, never an unmetered detail.
func minimum_credit_wait_ms(body_bytes: int, now: int) -> int:
	_refill(now)
	var missing := float(body_bytes + REQUEST_ALLOWANCE) - _tokens
	return maxi(0, int(ceil(missing * 1000.0 / float(maxi(1, bytes_per_second)))))

func begin(body_bytes: int, retry: bool, now: int, early_startup := false, ordinary := true, session_exit := false, prompt_metered := false) -> bool:
	if retry and early_startup: return false
	prompt_metered = prompt_metered and not retry and not session_exit and not early_startup
	ordinary = ordinary and not retry and not early_startup and not prompt_metered
	if busy or body_bytes > max_batch_bytes or wait_ms(body_bytes, now, early_startup, ordinary, session_exit, prompt_metered) > 0: return false
	_prior_tokens = _tokens
	_prior_attempt_ms = _last_attempt_ms
	_prior_protected_ms = _last_protected_attempt_ms
	_prior_exit_left = _exit_bytes_left
	_prior_session_left = _session_exit_bytes_left
	if session_exit and not early_startup and session_exit_fits(body_bytes, now):
		_session_exit_spent += body_bytes + REQUEST_ALLOWANCE
		_session_exit_bytes_left -= body_bytes + REQUEST_ALLOWANCE
	elif not _unmetered(now, ordinary):
		_tokens -= float(body_bytes + REQUEST_ALLOWANCE)
	if _exit_bytes_left > 0:
		_exit_bytes_left = maxi(0, _exit_bytes_left - body_bytes - REQUEST_ALLOWANCE)
	# Early observations spend credit without extending ordinary pacing.
	if not early_startup: mark_attempt(now, ordinary or prompt_metered)
	busy = true
	counters.attempted_batches += 1
	counters.attempted_body_bytes += body_bytes
	counters.estimated_upload_bytes += body_bytes + REQUEST_ALLOWANCE
	if retry: counters.retry_batches += 1
	return true

# Only for a synchronous refusal before transport ownership. A failed or
# cancelled request after acceptance still consumes its full allowance.
func cancel_unstarted(body_bytes: int, retry: bool) -> void:
	assert(busy)
	_tokens = _prior_tokens
	_last_attempt_ms = _prior_attempt_ms
	_last_protected_attempt_ms = _prior_protected_ms
	_exit_bytes_left = _prior_exit_left
	_session_exit_spent -= _prior_session_left - _session_exit_bytes_left
	_session_exit_bytes_left = _prior_session_left
	counters.attempted_batches -= 1
	counters.attempted_body_bytes -= body_bytes
	counters.estimated_upload_bytes -= body_bytes + REQUEST_ALLOWANCE
	if retry: counters.retry_batches -= 1

func mark_attempt(now: int, ordinary: bool) -> void:
	_last_attempt_ms = now
	if not ordinary or not immediate_upload_enabled: _last_protected_attempt_ms = now

func begin_handoff(body_bytes: int, retry: bool) -> bool:
	if busy or body_bytes <= 0 or body_bytes > max_batch_bytes: return false
	busy = true
	counters.attempted_batches += 1
	counters.attempted_body_bytes += body_bytes
	if retry: counters.retry_batches += 1
	return true

func record_handoff(event_count: int) -> void:
	counters.handed_off_batches += 1
	counters.handed_off_events += maxi(0, event_count)

func snapshot(now: int) -> Dictionary:
	var paused := gameplay_paused(now)
	var result := counters.duplicate()
	if immediate_upload_enabled or unbounded_batch_target_enabled or unmetered_upload_enabled:
		result.merge({"immediate_upload_enabled": immediate_upload_enabled,
			"unbounded_batch_target_enabled": unbounded_batch_target_enabled,
			"unmetered_upload_enabled": unmetered_upload_enabled})
	result.merge({"schema_version": 1, "mode": "paused" if paused else "congested" if congested(now) else "normal",
		"reason": _pause_reason if paused else "telemetry_backlog" if pending_bytes >= max_queue_bytes * 3 / 4 else _reason if congested(now) else "normal", "pending_bytes": pending_bytes,
		"pending_events": pending_events, "upload_bytes_per_second": _rate(now),
		"upload_burst_bytes": burst_bytes, "max_batch_bytes": max_batch_bytes, "target_batch_bytes": mini(target_batch_bytes, max_batch_bytes),
		"backlog_batch_bytes": mini(backlog_batch_bytes, max_batch_bytes),
		"max_queue_bytes": max_queue_bytes, "configured_max_queue_bytes": configured_queue_bytes, "max_event_age_ms": max_age_ms,
		"max_playtime_interval_age_ms": interval_age_ms,
		"gameplay_paused": paused, "gameplay_paused_ms": paused_ms(now),
		"measurement": "application_body_plus_estimated_request_allowance_not_wire_bytes"})
	return result

func _rate(now: int) -> int:
	if gameplay_paused(now): return 0
	return mini(bytes_per_second, 256) if congested(now) else bytes_per_second

func _update_rate(now: int) -> void:
	# An idle normal link can bank the entire burst for protected records.
	# Carry at most one pressure window into congestion, never mint credit.
	var limited := unmetered_upload_enabled and _exit_bytes_left < 0 and congested(now)
	if limited and not _pressure_credit:
		_tokens = minf(_tokens, float(mini(bytes_per_second, 256)) * PRESSURE_GAP_MS / 1000.0)
	_pressure_credit = limited
	_credit_rate = _rate(now)

func _refill(now: int) -> void:
	if _refilled_ms >= 0:
		_tokens = minf(float(burst_bytes), _tokens + float(maxi(0, now - _refilled_ms)) * float(_credit_rate) / 1000.0)
	_refilled_ms = now
	_update_rate(now)
