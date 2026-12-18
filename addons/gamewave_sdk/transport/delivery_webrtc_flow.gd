extends RefCounted
## Internal per-WebRTC-peer overload controller. Feedback is application ACK timing,
## not SCTP cwnd, physical bandwidth, wire RTT or packet loss.

const MAX_RECORDS := 4096
const MAX_DEBT_BYTES := 4194304
const RECORD_IDLE_MS := 10000

class Sample:
	var at: int
	var amount: float
	func _init(time: int, value: float) -> void:
		at = time
		amount = value

class Fragment:
	var batch_key := ""
	var part := -1
	var debt := 0
	var cost: int
	var first: int
	var last: int
	var attempts := 0
	var retired := false
	var confirmed := false

class Receipt:
	var parts: Dictionary[int, bool] = {}
	var count: int
	var admitted := false
	var initial_budgeted := false
	var initial_next := 0
	var last: int

var _receipts: Dictionary[String, Receipt] = {}
var mode := "normal"
var active_limit := 128
var debt := 0
var cap := 65536.0
var replaced := 0
var retired_bytes := 0
var transitions := 0
var feedback := 200.0
var ratio := 1.0
var submitted_ratio := 1.0
var _last_clean_ack := -100000
var _clean_batches: Array[String] = []
var enter_ms := 750
var leave_ms := 500
var _started := -1
var _sampled := -1
var _bad := -1
var _good := -1
var _since := 0
var _probe := -1000
var _tokens := 0.0
var _offered: Array[Sample] = []
var _confirmed: Array[Sample] = []
var _submitted: Array[Sample] = []
var _delays: Array[Sample] = []
var _records: Dictionary[String, Fragment] = {}
var _seen: Dictionary[String, int] = {}
var _unconfirmed_since := -1
var _active_since := -1

func offered(now: int, size: int, pending := false) -> void:
	# Inspect previous work before this offer can hide an unsampled idle gap.
	# Retained submission estimates are not live window credit.
	var recent := (not _offered.is_empty() and now - _offered[-1].at <= 1000) \
		or (not _submitted.is_empty() and now - _submitted[-1].at <= 1000)
	if not pending and not recent:
		_active_since = -1
		_bad = -1
	_add(_offered, now, size)

# Bucket counters to bound memory even when producers outrun a stalled peer.
func _add(samples: Array[Sample], now: int, amount: float) -> void:
	if not samples.is_empty() and samples[-1].at / 10 == now / 10:
		samples[-1].amount += amount
	else:
		samples.append(Sample.new(now, amount))
	while not samples.is_empty() and now - samples[0].at > 2000:
		samples.pop_front()

func update(now: int, oldest: int, pending := false) -> void:
	if _started < 0: _started = now
	if _sampled >= 0 and now - _sampled < 100: return
	var elapsed := maxi(0, now - _sampled) if _sampled >= 0 else 0
	_sampled = now
	var has_work := pending or oldest > 0
	var unconfirmed := false
	for record: Fragment in _records.values():
		if not record.confirmed:
			unconfirmed = true
			oldest = maxi(oldest, now - record.first)
	if not unconfirmed: _unconfirmed_since = -1
	# Sequence eviction and payload expiry cannot restart a no-progress clock.
	if _unconfirmed_since >= 0: oldest = maxi(oldest, now - _unconfirmed_since)
	for samples: Array[Sample] in [_offered, _confirmed, _submitted]:
		while not samples.is_empty() and now - samples[0].at > 1000: samples.pop_front()
	while not _delays.is_empty() and now - _delays[0].at > 2000: _delays.pop_front()
	var offered_bytes := 0.0
	var confirmed_bytes := 0.0
	var submitted_bytes := 0.0
	for sample: Sample in _offered: offered_bytes += sample.amount
	for sample: Sample in _confirmed: confirmed_bytes += sample.amount
	for sample: Sample in _submitted: submitted_bytes += sample.amount
	# Retained debt alone is not current congestion. A genuinely idle interval
	# ends the activity epoch, while pending credit or continuing offers retain it.
	has_work = has_work or offered_bytes > 0 or submitted_bytes > 0
	if has_work:
		if _active_since < 0: _active_since = now
		oldest = mini(oldest, now - _active_since)
	else:
		_active_since = -1
		oldest = 0
	ratio = confirmed_bytes / maxf(1.0, offered_bytes)
	submitted_ratio = confirmed_bytes / maxf(1.0, submitted_bytes)
	var delays: Array[float] = []
	for sample: Sample in _delays: delays.append(sample.amount)
	delays.sort()
	if delays.size() >= 8 and mode == "normal" and submitted_ratio >= 0.5:
		feedback = clampf(delays[int((delays.size() - 1) * 0.25)], 50.0, 600.0)
	enter_ms = maxi(750, int(2.0 * feedback + 200.0))
	leave_ms = maxi(500, int(feedback + 250.0))
	var clean := now - _last_clean_ack <= leave_ms
	var bad := has_work and now - _started >= 2000 and oldest > enter_ms and submitted_ratio < 0.5 and not clean
	if not clean: _clean_batches.clear()
	_bad = (now if _bad < 0 else _bad) if bad else -1
	_good = (now if _good < 0 else _good) if oldest < leave_ms else -1
	var previous := mode
	if _bad >= 0 and now - _bad >= 300:
		mode = "protect"; active_limit = 1; _since = now; _good = -1
	elif mode != "normal" and clean and _clean_batches.size() >= 3:
		mode = "normal"; active_limit = 128; _bad = -1
	elif mode == "protect" and (clean or (_good >= 0 and now - _good >= 1500)):
		mode = "recover"; active_limit = 2; _since = now
	elif mode == "recover":
		active_limit = mini(8, 2 << mini(2, int((now - _since) / 500)))
		if now - _since >= 1500: mode = "normal"; active_limit = 128
	if previous != mode: transitions += 1
	# Bound normal submissions before the sustained-overload detector reacts.
	# This estimates outstanding work; it does not observe the native queue.
	var floor_ms := minf(2000.0, delays[0]) if not delays.is_empty() else 200.0
	# Normal startup is bounded without shrinking the existing protection budget.
	var minimum := 4096.0 if mode == "normal" else 8192.0
	var target := clampf(confirmed_bytes * (floor_ms + 100.0) / 1000.0, minimum, 262144.0)
	if mode == "normal" and confirmed_bytes > 0:
		# Fresh progress must restore normal allowance after a past outage.
		target = maxf(target, minf(65536.0, cap + 32768.0 * elapsed / 1000.0))
	cap = target if target < cap else minf(target, cap + 32768.0 * elapsed / 1000.0)
	# Expiring an SDK batch does not prove the native queue drained.
	_tokens = minf(2048.0, _tokens + 4096.0 * elapsed / 1000.0)
	for key: String in _records.keys():
		var record := _records[key]
		if now - record.last > 6000:
			var amount := mini(record.debt, int(_tokens))
			record.debt -= amount; debt -= amount; _tokens -= amount
			if amount > 0: record.retired = true; retired_bytes += amount
			# This expires an estimate, not native credit or proof of delivery.
			if now - record.last > RECORD_IDLE_MS: _forget_record(key)
	if _records.is_empty(): _unconfirmed_since = -1
	for key: String in _receipts.keys():
		var receipt := _receipts[key]
		if receipt.parts.is_empty() and now - receipt.last > RECORD_IDLE_MS:
			_receipts.erase(key)
	for key: String in _seen.keys():
		if now - _seen[key] > RECORD_IDLE_MS: _seen.erase(key)

func _erase_record(key: String) -> void:
	var record := _records[key]
	if _receipts.has(record.batch_key):
		var receipt := _receipts[record.batch_key]
		receipt.parts.erase(record.part)
		# A partial ACK settles debt, not the rest of a budgeted first pass.
		if receipt.parts.is_empty() and (not receipt.initial_budgeted or receipt.admitted):
			_receipts.erase(record.batch_key)
	_records.erase(key)

func _forget_record(key: String) -> void:
	var record := _records[key]
	debt -= record.debt
	retired_bytes += record.debt
	_erase_record(key)

# The window owner checks unique-fragment credit before calling this gate.
# Native submission debt includes framing and repeated attempts, so it cannot
# substitute for that credit or veto the bounded recovery probe.
func allows(cost: int, now: int) -> bool:
	return debt + cost <= cap or now - _probe >= (100 if mode == "recover" else 250)

# Only a first pass actually started within normal budget may finish under
# the unchanged unique-fragment credit. Repairs and probe starts cannot borrow.
func allows_packet(stream: String, sequence: int, part: int, cost: int, now: int) -> bool:
	var receipt: Receipt = _receipts.get("%s/%d" % [stream, sequence])
	return (mode == "normal" and receipt != null and receipt.initial_budgeted and not receipt.admitted and part == receipt.initial_next) or allows(cost, now)

func submitted(key: String, cost: int, now: int, repeated := false, confirmed := false) -> void:
	if debt + cost > cap: _probe = now
	if not _records.has(key):
		if _records.size() >= MAX_RECORDS: _forget_record(_first_key(_records))
		var record := Fragment.new()
		record.cost = cost; record.first = now
		_records[key] = record
	var entry := _records[key]
	entry.confirmed = entry.confirmed or confirmed or _seen.has(key)
	if not entry.confirmed and _unconfirmed_since < 0: _unconfirmed_since = now
	if entry.attempts == 0 and not repeated and not entry.confirmed: _add(_submitted, now, cost)
	if repeated: entry.retired = true
	var charged := mini(cost, MAX_DEBT_BYTES - debt)
	if charged < cost:
		entry.retired = true
		retired_bytes += cost - charged
	entry.debt += charged; entry.last = now; entry.attempts += 1; debt += charged

# Called only for parts accepted by the window owner's ACK validation.
func acknowledged(key: String, now: int) -> void:
	var entry: Fragment = _records.get(key)
	if entry == null: return
	debt -= entry.debt
	_erase_record(key)
	if _records.is_empty(): _unconfirmed_since = -1
	# The window's retained batch witness survives bounded dedup-key eviction.
	# A late accepted copy still owns debt, but its ACK is not new progress.
	if entry.confirmed or _seen.has(key): return
	_unconfirmed_since = -1 if _records.is_empty() else now
	if _seen.size() >= MAX_RECORDS: _seen.erase(_first_key(_seen))
	_seen[key] = now
	_add(_confirmed, now, entry.cost)
	if entry.attempts == 1 and not entry.retired:
		if now - entry.first <= leave_ms:
			if now - _last_clean_ack > leave_ms: _clean_batches.clear()
			_last_clean_ack = now
			if not _clean_batches.has(entry.batch_key):
				_clean_batches.append(entry.batch_key)
				if _clean_batches.size() > 3: _clean_batches.pop_front()
		_delays.append(Sample.new(now, now - entry.first))
		if _delays.size() > 2048: _delays.pop_front()

func snapshot() -> Dictionary:
	return {"mode": mode, "debt_bytes": debt, "budget_bytes": int(cap),
		"confirmed_offered_ratio": ratio, "confirmed_submitted_ratio": submitted_ratio, "feedback_floor_ms": feedback,
		"enter_ms": enter_ms, "active_limit": active_limit, "replaced": replaced,
		"transitions": transitions, "retired_bytes": retired_bytes}

# Keep bounded proof of actual submission after the data window expires.
# A late receipt may release estimated native debt, never revive an expired batch.
func note_packet(stream: String, sequence: int, part: int, count: int, cost: int, now: int, repeated := false, confirmed := false) -> void:
	var batch_key := "%s/%d" % [stream, sequence]
	var key := "%s/%d" % [batch_key, part]
	var budgeted_start := part == 0 and count > 1 and not repeated and not confirmed and mode == "normal" and debt + cost <= cap
	submitted(key, cost, now, repeated, confirmed)
	if not _receipts.has(batch_key):
		if _receipts.size() >= MAX_RECORDS: _receipts.erase(_first_key(_receipts))
		var receipt := Receipt.new(); receipt.count = count
		receipt.initial_budgeted = budgeted_start
		_receipts[batch_key] = receipt
	_receipts[batch_key].last = now
	_records[key].batch_key = batch_key; _records[key].part = part
	_receipts[batch_key].parts[part] = true
	if not repeated and part == _receipts[batch_key].initial_next:
		_receipts[batch_key].initial_next += 1

func mark_admitted(stream: String, sequence: int) -> void:
	var key := "%s/%d" % [stream, sequence]
	if _receipts.has(key):
		_receipts[key].admitted = true
		if _receipts[key].parts.is_empty(): _receipts.erase(key)

func accept_receipt(stream: String, sequence: int, complete: bool, mask: PackedByteArray, now: int) -> void:
	var key := "%s/%d" % [stream, sequence]
	var receipt: Receipt = _receipts.get(key)
	if receipt == null: return
	if complete and not receipt.admitted: return
	if not complete and mask.size() != ceili(float(receipt.count) / 8.0): return
	for part: int in receipt.count:
		if complete or mask[part / 8] & (1 << (part % 8)):
			acknowledged("%s/%d" % [key, part], now)

# Dictionary iteration preserves insertion order without copying its key array.
static func _first_key(entries: Dictionary) -> String:
	for key: String in entries: return key
	return ""
