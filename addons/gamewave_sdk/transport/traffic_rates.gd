extends RefCounted
## Internal passive, connection-scoped data and ACK rates; no scheduling decisions.

var _counts: Array[int] = [0, 0, 0, 0, 0, 0, 0, 0]
var _previous: Array[int] = [0, 0, 0, 0, 0, 0, 0, 0]
var _since := -1
var _view: Dictionary = {"available": false}

func record(transmitting: bool, ack: bool, size: int) -> void:
	var offset := (4 if ack else 0) + (0 if transmitting else 2)
	_counts[offset] += size
	_counts[offset + 1] += 1

func sample(now: int) -> void:
	if _since < 0:
		_since = now
		_previous = _counts.duplicate()
		return
	var elapsed := now - _since
	if elapsed < 1000: return
	_view = {"available": true, "sample_ms": now, "interval_ms": elapsed}
	for kind: int in 2:
		var row := {}
		for direction: int in 2:
			var index := kind * 4 + direction * 2
			var prefix := "tx" if direction == 0 else "rx"
			row[prefix + "_mbps"] = float(_counts[index] - _previous[index]) * 0.008 / elapsed
			row[prefix + "_packets_s"] = float(_counts[index + 1] - _previous[index + 1]) * 1000.0 / elapsed
		_view["data" if kind == 0 else "ack"] = row
	_previous = _counts.duplicate()
	_since = now

func snapshot() -> Dictionary:
	return _view.duplicate(true)
