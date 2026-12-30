# Single low-priority worker for detached encoding or native HTTP. The
# service always owns admission, routing, retries and receipt application.
extends RefCounted

const EnvelopeCodec := preload("res://addons/gamewave_sdk/platform/protocol/codec/telemetry_envelope_codec.gd")
const MAX_EVENTS := 16
const MAX_BYTES := 32 * 1024
const APPLY_EVENTS := 8
const APPLY_USEC := 250
const MAX_STALLED_PUBLICATIONS := 2

# Only one runtime may own a live encoder. Never replace a retiring thread.
static var _owner: RefCounted

var _thread := Thread.new()
var _wake := Semaphore.new()
var _finished := Semaphore.new()
var _stop := Semaphore.new()
var _closing := false
var _pending := false
var _upload: PlatformClient.Upload
var _input: Array[Dictionary] = []
var _output: PackedStringArray
var _batch_parts: PackedStringArray
var _body: PackedByteArray


static func has_owner() -> bool:
	return _owner != null


func running() -> bool:
	return not _closing and _thread.is_alive()


func start() -> bool:
	var tree := Engine.get_main_loop() as SceneTree
	if _owner != null or tree == null or not tree.root.is_inside_tree() or not OS.has_feature("threads"):
		return false
	if _thread.start(_run, Thread.PRIORITY_LOW) != OK:
		return false
	_owner = self
	tree.root.tree_exiting.connect(_join, CONNECT_ONE_SHOT)
	return true


# One producer, one consumer. Posting a semaphore transfers exclusive
# ownership of the slot. No locks or waits on the frame thread.
func offer(snapshots: Array[Dictionary]) -> bool:
	if _closing or _pending or snapshots.is_empty() or snapshots.size() > MAX_EVENTS:
		return false
	_pending = true
	_input = snapshots
	_wake.post()
	return true


func take() -> PackedStringArray:
	if not _pending or not _finished.try_wait(): return PackedStringArray()
	_pending = false
	var result := _output
	_output = PackedStringArray()
	return result


# One service-selected batch, already bounded by the HTTP count and byte
# limits. Only immutable JSON strings cross the boundary. No queue entries,
# transport, credentials or engine objects are needed to prepare the body.
func offer_batch(parts: PackedStringArray) -> bool:
	if _closing or _pending or parts.is_empty(): return false
	_pending = true
	_batch_parts = parts.duplicate()
	_wake.post()
	return true


func take_batch() -> PackedByteArray:
	if not _pending or not _finished.try_wait(): return PackedByteArray()
	_pending = false
	var result := _body
	_body = PackedByteArray()
	return result


func offer_http(job: PlatformClient.Upload) -> bool:
	if _closing or _pending: return false
	_pending = true
	_upload = job
	_wake.post()
	return true


func _complete_http(job: PlatformClient.Upload) -> void:
	if _upload != job: return
	_upload = null
	_pending = false
	job.complete()


func _run() -> void:
	var session: RefCounted
	while true:
		_wake.wait()
		if _stop.try_wait(): break
		if _upload != null:
			session = _upload.execute(session)
			_complete_http.call_deferred(_upload)
			continue
		if not _batch_parts.is_empty():
			_body = EnvelopeCodec.encode_batch(_batch_parts).to_utf8_buffer()
			_batch_parts = PackedStringArray()
			_finished.post()
			continue
		var parts := PackedStringArray()
		for event: Dictionary in _input:
			if _stop.try_wait():
				if session != null: session.close()
				return
			parts.append(EnvelopeCodec.encode_event(event))
		_input = []
		_output = parts
		_finished.post()
	if session != null: session.close()


func _request_stop() -> void:
	_closing = true
	if _upload != null: _upload.cancel_request("")
	_stop.post()
	_wake.post()


func close() -> void:
	if _closing or _owner != self: return
	_request_stop()
	_reap()


func _reap() -> void:
	if _owner != self: return
	var tree := Engine.get_main_loop() as SceneTree
	if _thread.is_alive() and tree != null and tree.root.is_inside_tree():
		tree.process_frame.connect(_reap, CONNECT_ONE_SHOT)
	else:
		_join()


# Only final tree teardown may wait for a running worker primitive.
func _join() -> void:
	if _owner != self: return
	if not _closing: _request_stop()
	_thread.wait_to_finish()
	var tree := Engine.get_main_loop() as SceneTree
	if tree != null:
		if tree.root.tree_exiting.is_connected(_join): tree.root.tree_exiting.disconnect(_join)
		if tree.process_frame.is_connected(_reap): tree.process_frame.disconnect(_reap)
	_owner = null
	# Stopped before consuming a published upload, or deferred delivery pending.
	if _upload != null: _complete_http(_upload)
