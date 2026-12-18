extends RefCounted

# One optional Host acknowledgement per World runtime incarnation. Storage
# callers share a timer and file probe; no work runs without a waiting caller.
const TIMEOUT_MS := 10000
const POLL_MS := 100
var _path: String
var _runtime_id: String
var _epoch: int
var _deadline := 0
var _next_probe := 0
var _tick: SceneTreeTimer
var _retired := false

func _init(path: String, runtime_id: String, epoch: int) -> void:
	_path = path
	_runtime_id = runtime_id
	_epoch = epoch

func arm() -> void:
	_deadline = Time.get_ticks_msec() + TIMEOUT_MS

func retire() -> void:
	_retired = true

func pending() -> bool:
	return _deadline > 0

func wait(tree: SceneTree, caller_deadline: int, interrupted: Callable) -> SdkDataResult:
	while true:
		var failure: SdkDataResult = interrupted.call()
		if failure != null: return failure
		if _retired: return SdkDataResult.failure("CONNECTION_CANCELLED", "Runtime retired before Storage dispatch")
		if not pending(): return null
		var now := Time.get_ticks_msec()
		if now >= caller_deadline:
			return SdkDataResult.failure("UNAVAILABLE", "Storage deadline expired before dispatch")
		if _tick == null or _tick.time_left <= 0.0 or now >= _next_probe:
			if _matches():
				_deadline = 0
				return null
			if now >= _deadline:
				_deadline = 0
				GameWaveLog.warn("server", "RUNTIME_READY_ACK_TIMEOUT runtime_id=%s epoch=%d; continuing Storage" % [_runtime_id, _epoch])
				return null
			_next_probe = mini(now + POLL_MS, _deadline)
			_tick = tree.create_timer(float(_next_probe - now) / 1000.0, true, false, true)
		var timer := _tick
		if caller_deadline < _next_probe:
			timer = tree.create_timer(float(caller_deadline - now) / 1000.0, true, false, true)
		await timer.timeout
	return null

func _matches() -> bool:
	var file := FileAccess.open(_path, FileAccess.READ)
	if file == null or file.get_length() > 4096:
		return false
	var json := JSON.new()
	if json.parse(file.get_as_text()) != OK or not json.data is Dictionary:
		return false
	var ack: Dictionary = json.data
	return typeof(ack.get("schema_version")) in [TYPE_INT, TYPE_FLOAT] and ack.schema_version == 1 \
		and ack.get("runtime_id") is String and ack.runtime_id == _runtime_id \
		and typeof(ack.get("runtime_epoch")) in [TYPE_INT, TYPE_FLOAT] and ack.runtime_epoch == _epoch
