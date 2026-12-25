extends Node
## Platform-owned client observer, independent of a gameplay/metrics session.
const Capture := preload("res://addons/gamewave_sdk/platform/diagnostics/client_error_capture.gd")
const Browser := preload("res://addons/gamewave_sdk/platform/diagnostics/browser_client_errors.gd")
var capture := Capture.new()
var _browser := Browser.new()
var _sink: WeakRef
var _next_drain_ms := 0
var _stopped := false

func start(sink: RefCounted, scope: Capture.Scope) -> void:
	_sink = weakref(sink)
	process_mode = Node.PROCESS_MODE_ALWAYS
	capture.set_scope(scope)
	capture.start()
	_browser.start(scope.to_context())

func update_scope(scope: Capture.Scope) -> void:
	if _stopped: return
	if capture.set_scope(scope): _browser.set_context(scope.to_context())

func _process(_delta: float) -> void:
	var now := Time.get_ticks_msec()
	if now >= _next_drain_ms:
		_next_drain_ms = now + 250
		drain()

func has_pending_errors() -> bool:
	return not _stopped and capture.has_pending_errors()

func drain(stopping := false) -> void:
	if _stopped: return
	var sink: RefCounted = _sink.get_ref() if _sink != null else null
	if sink != null: sink._refresh_client_error_scope()
	for record: Dictionary in _browser.take():
		var scope := Capture.Scope.new(record["context"])
		capture.observe("browser", str(record["kind"]), str(record["message"]), str(record["file"]), "", int(record["line"]), scope)
	# A controlled host can be the only destination. Keep records buffered
	# until an allowed batch or legacy route can actually accept this event name.
	if sink == null or not sink._can_deliver_client_error(): return
	if not stopping and not sink._has_client_error_work_budget():
		_next_drain_ms = 0
		return
	var records := capture.take()
	if records.is_empty(): return
	capture.submitting(true)
	var deferred_errors: Array[Capture.Record] = sink._submit_client_errors(records, not stopping)
	capture.submitting(false)
	if not deferred_errors.is_empty():
		capture.requeue_errors(deferred_errors)
		_next_drain_ms = 0
	elif not stopping and capture.has_pending_errors():
		_next_drain_ms = 0

func stop() -> void:
	if _stopped: return
	drain(true)
	_stopped = true
	set_process(false)
	capture.stop()
	_browser.stop()

func _exit_tree() -> void:
	stop()
