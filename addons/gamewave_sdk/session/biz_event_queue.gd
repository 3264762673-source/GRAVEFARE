## Internal single-writer queue for managed server business events.
extends RefCounted

const SdkLog := preload("res://addons/gamewave_sdk/monitoring/sdk_log.gd")
const CAPACITY := 512
const MAX_LINE_BYTES := 2048

# SessionServer has one active owner. A replacement must not start another
# thread behind a stalled pipe while the preceding owner's writer drains.
static var _owner: RefCounted

var _slots: Array[Dictionary] = []
var _head := 0
var _pending := 0
var _dropped := 0
var _closed := false
var _mutex := Mutex.new()
var _ready := Semaphore.new()
var _writer := Thread.new()
var _snapshot := PackedStringArray()
var _finished := false


func _init() -> void:
	_slots.resize(CAPACITY)


# Only the session thread offers snapshots and closes admission. The worker
# owns each snapshot from admission through the end of its output attempt.
func enqueue(event: Dictionary) -> Error:
	if _closed:
		return ERR_UNAVAILABLE
	if not _writer.is_started():
		if _owner != null:
			if _owner._writer.is_alive():
				_dropped += 1
				return ERR_BUSY
			_owner._join()
		if _writer.start(_drain) != OK:
			_dropped += 1
			return ERR_CANT_CREATE
		_owner = self
		SdkLog._automatic_snapshot_writer = _offer_snapshot
		# A session can be freed while the pipe is blocked. Only the final
		# engine teardown must join before GDScript resources are destroyed.
		(Engine.get_main_loop() as SceneTree).root.tree_exiting.connect(_join, CONNECT_ONE_SHOT)
	_mutex.lock()
	if _pending == CAPACITY:
		_dropped += 1
		_mutex.unlock()
		return ERR_BUSY
	_slots[(_head + _pending) % CAPACITY] = event
	_pending += 1
	_mutex.unlock()
	_ready.post()
	return OK


func stats() -> Dictionary:
	_mutex.lock()
	var result := {"pending": _pending, "dropped": _dropped}
	_mutex.unlock()
	return result


func close() -> void:
	if _closed:
		return
	_closed = true
	# One wake per offer, then one final wake with no pending event.
	_ready.post()


func _join() -> void:
	if _owner != self:
		return
	close()
	_writer.wait_to_finish()
	SdkLog._automatic_snapshot_writer = Callable()
	var tree := Engine.get_main_loop() as SceneTree
	if tree != null and tree.root.tree_exiting.is_connected(_join):
		tree.root.tree_exiting.disconnect(_join)
	_owner = null


# A drained queue can still leave a full kernel pipe. Send automatic reports
# through the same writer until it exits. Keep the latest bounded report in
# a separate slot so it never displaces an accepted game event.
func _offer_snapshot(lines: PackedStringArray) -> bool:
	_mutex.lock()
	if _finished or lines.is_empty():
		_mutex.unlock()
		return false
	var wake := _snapshot.is_empty()
	_snapshot = lines
	_mutex.unlock()
	if wake:
		_ready.post()
	return true


func _drain() -> void:
	while true:
		_ready.wait()
		_mutex.lock()
		if not _snapshot.is_empty():
			var report := _snapshot
			_snapshot = PackedStringArray()
			_mutex.unlock()
			for part: String in report:
				print(part)
			continue
		if _pending == 0:
			_finished = true
			_mutex.unlock()
			_join.call_deferred()
			return
		var event := _slots[_head]
		_mutex.unlock()

		# Keep this slot reserved while writing, without holding the queue lock.
		var line := JSON.stringify(event)
		var fits := line.to_utf8_buffer().size() <= MAX_LINE_BYTES
		if fits:
			print(line)

		_mutex.lock()
		if not fits:
			_dropped += 1
		_slots[_head] = {}
		_head = (_head + 1) % CAPACITY
		_pending -= 1
		_mutex.unlock()
