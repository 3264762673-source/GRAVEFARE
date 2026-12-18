extends RefCounted

## Internal single-owner sampler for ENet's destructive host counters.
## Only the owning process callback samples; console/report reads return a copy.
const PERIOD_US := 1000000
var _owner: WeakRef
var _at := -1
var _view: Dictionary = {}
var _generation := -1

func sample(host: Object, now: int, final := false) -> void:
	if host == null:
		_owner = null; _at = -1; _generation = -1; _view.clear()
		return
	var generation := int(host.call("get_enet_counter_generation")) if host.has_method("get_enet_counter_generation") else -1
	if _owner == null or _owner.get_ref() != host or generation != _generation:
		_owner = weakref(host); _at = now; _generation = generation; _view.clear()
		_read(host)
		return
	if now <= _at or (not final and now - _at < PERIOD_US): return
	var counters := _read(host)
	var seconds := float(now - _at) / 1000000.0
	_at = now
	_view = {"measurement": "enet_host_udp_including_protocol", "interval_seconds": seconds, "sampled_at_us": now,
		"outbound_bytes_per_second": counters[0] / seconds,
		"inbound_bytes_per_second": counters[1] / seconds,
		"packets_sent": counters[2], "packets_received": counters[3]}

func snapshot(host: Object) -> Dictionary:
	var generation := int(host.call("get_enet_counter_generation")) if host != null and host.has_method("get_enet_counter_generation") else -1
	return _view.duplicate(true) if _owner != null and _owner.get_ref() == host and generation == _generation else {}

static func _read(host: Object) -> Array[float]:
	if not host is ENetConnection:
		var values: PackedFloat64Array = host.call("_enet_pop_counters")
		var result: Array[float] = [0.0, 0.0, 0.0, 0.0]
		if values.size() == 4:
			for index: int in 4: result[index] = values[index]
		return result
	return [host.pop_statistic(ENetConnection.HOST_TOTAL_SENT_DATA),
		host.pop_statistic(ENetConnection.HOST_TOTAL_RECEIVED_DATA),
		host.pop_statistic(ENetConnection.HOST_TOTAL_SENT_PACKETS),
		host.pop_statistic(ENetConnection.HOST_TOTAL_RECEIVED_PACKETS)]
