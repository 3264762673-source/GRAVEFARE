extends RefCounted
## Internal bounded packet observations; never acknowledges gameplay or changes delivery.
const CAPACITY := 4096
const GRACE_MS := 1000
const MAX_SEQUENCE := 0x7fffffff
const REPORT_FIELDS := 7

class Entry extends RefCounted:
	var since: int
	var received := false

class ReceiptWindow extends RefCounted:
	var highest := 0
	var entries: Dictionary[int, Entry] = {}
	var retired_expected := 0
	var retired_missing := 0
	var omitted := 0
	var unique := 0
	var duplicates := 0
	var late := 0
	var too_old := 0

	func advance(sequence: int, now: int) -> void:
		if sequence <= highest: return
		var floor_sequence := maxi(1, sequence - CAPACITY + 1)
		for id: int in range(maxi(1, highest - CAPACITY + 1), mini(highest + 1, floor_sequence)):
			if not entries.has(id): continue
			var entry := entries[id]
			if now - entry.since >= GRACE_MS:
				retired_expected += 1
				if not entry.received: retired_missing += 1
			else: omitted += 1
			entries.erase(id)
		omitted += maxi(0, floor_sequence - highest - 1)
		for id: int in range(maxi(highest + 1, floor_sequence), sequence + 1):
			var entry := Entry.new(); entry.since = now; entries[id] = entry
		highest = sequence

	func receive(sequence: int, now: int) -> void:
		advance(sequence, now)
		if not entries.has(sequence): too_old += 1; return
		var entry := entries[sequence]
		if entry.received: duplicates += 1; return
		if now - entry.since >= GRACE_MS: late += 1
		entry.received = true; unique += 1

	func counts(now: int) -> Array[int]:
		var expected := retired_expected
		var missing := retired_missing
		for entry: Entry in entries.values():
			if now - entry.since < GRACE_MS: continue
			expected += 1
			if not entry.received: missing += 1
		return [expected, missing, late, unique, duplicates, omitted + too_old]

var supported := false
var sending := false
var tx: Array[int] = [0, 0]
var rx: Array[ReceiptWindow] = [ReceiptWindow.new(), ReceiptWindow.new()]
var next_report := 0
var report_sequence := 0
var remote_sequence := 0
var remote_received_ms := -1
var remote: Array = []

# Two independent spaces: data attempts (including repairs) and ACK packets.
func next_sequence(kind: int) -> int:
	return tx[kind] + 1 if tx[kind] < MAX_SEQUENCE else 0

func commit(kind: int, sequence: int) -> void:
	tx[kind] = sequence

func receive(kind: int, sequence: int, now: int) -> bool:
	if kind not in [0, 1] or sequence < 1 or sequence > MAX_SEQUENCE: return false
	rx[kind].receive(sequence, now)
	return true

# Cumulative reports are not ACKed. Later reports cover lost reports and trailing loss.
func report(now: int) -> PackedByteArray:
	var bytes := PackedByteArray(); bytes.resize(8 + 2 * REPORT_FIELDS * 8)
	report_sequence += 1; bytes.encode_u64(0, report_sequence)
	for kind: int in 2:
		var values: Array[int] = [tx[kind]]; values.append_array(rx[kind].counts(now))
		for index: int in REPORT_FIELDS: bytes.encode_u64(8 + (kind * REPORT_FIELDS + index) * 8, values[index])
	return bytes

func accept_report(bytes: PackedByteArray, now: int) -> bool:
	if bytes.size() != 8 + 2 * REPORT_FIELDS * 8: return false
	var sequence := bytes.decode_u64(0)
	if sequence <= remote_sequence or sequence > MAX_SEQUENCE: return false
	var parsed: Array = []
	for kind: int in 2:
		var values: Array[int] = []
		for index: int in REPORT_FIELDS:
			var value := bytes.decode_u64(8 + (kind * REPORT_FIELDS + index) * 8)
			if value < 0 or value > MAX_SEQUENCE: return false
			values.append(value)
		if values[2] > values[1]: return false
		# A stale/malformed watermark cannot invent sends by this endpoint.
		if values[1] > tx[kind] or values[4] > tx[kind]: return false
		parsed.append(values)
	remote = parsed; remote_sequence = sequence; remote_received_ms = now; supported = true
	for kind: int in 2: rx[kind].advance(remote[kind][0], now)
	return true

func snapshot(now: int) -> Dictionary:
	var result := {"available": supported, "reorder_grace_ms": GRACE_MS,
		"report_age_ms": now - remote_received_ms if remote_received_ms >= 0 else null}
	if not supported: return result
	for kind: int in 2:
		var values := rx[kind].counts(now)
		var other: Array = remote[kind].slice(1)
		result["data" if kind == 0 else "ack"] = {"tx_packets": tx[kind],
			"rx": _view(values), "remote_rx": _view(other)}
	return result

func _view(values: Array) -> Dictionary:
	return {"eligible_packets": values[0], "missing_packets": values[1],
		"missing_ratio": float(values[1]) / values[0] if values[0] > 0 else null,
		"late_packets": values[2], "unique_packets": values[3],
		"duplicate_packets": values[4], "unclassified_packets": values[5]}
