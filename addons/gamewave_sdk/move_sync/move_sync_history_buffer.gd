extends _PropertyHistoryBuffer
## Internal indexed history for MoveSync rollback state and input.
## The live dictionary alias keeps netfox semantics, including after clear.

var _sorted_ticks: Array[int] = []
var _buffer_exposed := false

func set_snapshot(tick: int, data):
	var existed := _buffer.has(tick)
	super(tick, data)
	if not _buffer_exposed and not existed and _buffer.has(tick):
		_sorted_ticks.insert(_sorted_ticks.bsearch(tick), tick)

func get_buffer() -> Dictionary:
	# Preserve this legacy live alias. Once exposed, external key mutations can
	# bypass our methods, so indexed queries must permanently use the reference
	# path instead. MoveSync never exposes its histories.
	_buffer_exposed = true
	return _buffer

func get_earliest_tick() -> int:
	if not _buffer_exposed and not _sorted_ticks.is_empty():
		return _sorted_ticks[0]
	return _buffer.keys().min()

func get_latest_tick() -> int:
	if not _buffer_exposed and not _sorted_ticks.is_empty():
		return _sorted_ticks[-1]
	return _buffer.keys().max()

func get_closest_tick(tick: int) -> int:
	if _buffer.has(tick):
		return tick

	if _buffer.is_empty():
		return -1
	if not _buffer_exposed:
		# Sparse replay queries otherwise allocate several key arrays and invoke
		# a GDScript callback for every retained tick, for every replayed tick.
		var insertion := _sorted_ticks.bsearch(tick)
		return _sorted_ticks[maxi(0, insertion - 1)]

	return super(tick)

func trim(earliest_tick_to_keep: int = NetworkRollback.history_start) -> void:
	if not _buffer_exposed:
		var count := _sorted_ticks.bsearch(earliest_tick_to_keep)
		for index in count:
			_buffer.erase(_sorted_ticks[index])
		if count > 0:
			_sorted_ticks = _sorted_ticks.slice(count)
		return
	var ticks := _buffer.keys()
	for tick in ticks:
		if tick < earliest_tick_to_keep:
			_buffer.erase(tick)

func clear():
	_buffer.clear()
	_sorted_ticks.clear()

func erase(tick):
	if not _buffer_exposed and _buffer.has(tick):
		_sorted_ticks.remove_at(_sorted_ticks.bsearch(tick))
	_buffer.erase(tick)
