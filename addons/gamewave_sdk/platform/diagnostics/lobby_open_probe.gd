extends RefCounted

## Observes only the player socket's connect-to-OPEN interval. Never drives it.
const EntryProbe := preload("res://addons/gamewave_sdk/platform/diagnostics/entry_phase_probe.gd")
const FrameProbe := preload("res://addons/gamewave_sdk/platform/diagnostics/browser_frame_probe.gd")

var _probe: RefCounted
var _tree: WeakRef
var _browser_key := ""
var _closed := false
var _last_frame := Time.get_ticks_usec()
var _last_poll := _last_frame
var _poll_started := 0
var _metrics := {"frame_sample_count": 0, "max_frame_gap_us": 0,
	"poll_count": 0, "poll_cpu_us": 0, "max_poll_call_us": 0, "max_poll_gap_us": 0}

func _init(tree: SceneTree, scope: Dictionary = {}, telemetry: Object = null) -> void:
	_probe = EntryProbe.new("lobby_socket_open", scope, telemetry)
	_tree = weakref(tree)
	tree.process_frame.connect(_sample_frame)

func connect_called(_url: String) -> void:
	if _closed: return
	_probe.mark("connect_called")
	# Browser socket observation has no fixed platform capability.

func connect_returned(result: int) -> void:
	if _closed: return
	_browser_call("restore")
	_probe.mark("connect_returned", {"result": result})

func poll_started() -> void:
	if _closed: return
	_poll_started = Time.get_ticks_usec()
	var gap := _poll_started - _last_poll
	if gap > int(_metrics.max_poll_gap_us):
		_metrics.merge({"max_poll_gap_us": gap, "max_poll_gap_start_us": _last_poll,
			"max_poll_gap_end_us": _poll_started}, true)
	_last_poll = _poll_started

func poll_finished() -> void:
	if _closed: return
	var duration := Time.get_ticks_usec() - _poll_started
	_metrics.poll_count += 1
	_metrics.poll_cpu_us += duration
	_metrics.max_poll_call_us = maxi(_metrics.max_poll_call_us, duration)

func observed_open() -> void:
	if _closed: return
	_probe.mark("godot_open", {"godot_open_monotonic_us": Time.get_ticks_usec()})
	finish("open")

func _sample_frame() -> void:
	if _closed: return
	var now := Time.get_ticks_usec()
	var gap := now - _last_frame
	if gap > int(_metrics.max_frame_gap_us):
		_metrics.merge({"max_frame_gap_us": gap, "max_frame_gap_start_us": _last_frame,
			"max_frame_gap_end_us": now}, true)
	_last_frame = now
	_metrics.frame_sample_count += 1

func finish(reason := "retired") -> void:
	if _closed: return
	_sample_frame()
	var snapshot: Variant = _browser_call("finish")
	_browser_key = ""
	var browser: Variant = JSON.parse_string(snapshot) if snapshot is String else null
	if browser is Dictionary:
		_metrics.merge(browser, true)
		if browser.has("browser_open_perf_ms"): _probe.mark("browser_open", browser)
	else:
		_metrics["browser_probe_available"] = false
	_probe.finish(reason, _metrics)
	_closed = true
	var tree: SceneTree = _tree.get_ref() if _tree != null else null
	if tree != null and tree.process_frame.is_connected(_sample_frame):
		tree.process_frame.disconnect(_sample_frame)
	_tree = null

func _browser_call(_method: String) -> Variant:
	return null
