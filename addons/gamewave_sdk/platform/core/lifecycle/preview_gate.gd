extends Node

# One optional host handshake per Platform instance. Only the trusted host
# decides admission, expiry, surface identity and when to unmask input.
signal receipt(result: Dictionary)

const Launch := preload("res://addons/gamewave_sdk/platform/contracts/common/capability_launch.gd")
var _attempt := ""
var _instance := ""
var _launch := ""
var _phase := "preparing"
var _error := ""
var _scene: Node
var _resume: Callable
var _mode: Node.ProcessMode
var _host: Object
var _generation: Variant
var _dispatching := false
var _released := false

static func _valid(id: String) -> bool:
	return not id.is_empty() and id.length() <= 80 and ("id_" + id.replace("-", "_")).is_valid_ascii_identifier()

static func install(runtime: Node, ids: PackedStringArray) -> Node:
	if ids.is_empty(): return null
	var gate := new()
	gate.name = "PreviewGate"
	gate._host = Launch.view()
	gate._generation = Launch.context().get("generation")
	if ids.size() != 2 or not _valid(ids[0]) or not _valid(ids[1]):
		gate._phase = "failed"
		gate._error = "invalid_binding"
	else:
		gate._attempt = ids[0]
		gate._instance = ids[1]
	runtime.add_child(gate)
	return gate

func blocks_entry() -> bool:
	# After an accepted start, retry and scene replacement belong to the game.
	return not _released and _phase != "starting"

# A rejected synchronous start must not create an observation scope, even
# if game code runs nested callbacks while the start request is in flight.
func blocks_observation() -> bool:
	return _dispatching or blocks_entry()

# These dictionaries are the native adapter wire format. Always return a
# detached snapshot, including after a synchronous, reentrant receipt.
func snapshot() -> Dictionary:
	return {"attempt_id": _attempt, "instance_id": _instance, "launch_id": _launch,
		"status": _phase, "error": _error}

func _publish() -> Dictionary:
	receipt.emit(snapshot())
	return snapshot()

func _reject(reason: String) -> Dictionary:
	var result := snapshot()
	result.status = "rejected"
	result.error = reason
	return result

func prepare(scene: Node, resume: Callable) -> bool:
	if not blocks_entry(): return false
	if not is_instance_valid(scene) or not scene.is_inside_tree() or scene.get_parent() != get_tree().root:
		if _phase == "preparing": _fail("invalid_scene")
		return true
	if _scene == scene: return true
	var mode := scene.process_mode
	scene.process_mode = Node.PROCESS_MODE_DISABLED
	if _phase in ["failed", "cancelled"]: return true
	if _scene != null or not resume.is_valid() or resume.get_object() != scene:
		_fail("invalid_scene")
		return true
	_scene = scene
	_mode = mode
	_resume = resume
	scene.tree_exiting.connect(_scene_exiting, CONNECT_ONE_SHOT)
	if DisplayServer.get_name() == "headless":
		_fail("no_renderer")
		return true
	RenderingServer.frame_pre_draw.connect(_before_draw)
	return true

func _current() -> bool:
	if not is_inside_tree() or is_queued_for_deletion(): return false
	var runtime := get_parent()
	return is_instance_valid(_scene) and _scene == get_tree().current_scene and _scene.is_node_ready() \
		and not _scene.is_queued_for_deletion() and not runtime._shutdown_started and not runtime._exit_requested \
		and not runtime.is_background and not runtime._client_replaced and not runtime._client_conflict \
		and (Launch.matches(_host, _generation) if _generation != null else Launch.view() == null) \
		and (not is_instance_valid(runtime.application.native_bridge) or runtime.application.native_bridge.is_active()) \
		and (not is_instance_valid(runtime.application.controlled_host) or runtime.application.controlled_host.is_active())

func _before_draw() -> void:
	if not _current():
		_fail("stale_scene")
		return
	if get_window().can_draw() and not RenderingServer.frame_post_draw.is_connected(_after_draw):
		RenderingServer.frame_post_draw.connect(_after_draw, CONNECT_ONE_SHOT)

func _after_draw() -> void:
	if _phase != "preparing": return
	if not _current():
		_fail("stale_scene")
		return
	if not get_window().can_draw(): return
	_stop_watch()
	_phase = "ready"
	_publish()

func _stop_watch() -> void:
	if RenderingServer.frame_pre_draw.is_connected(_before_draw):
		RenderingServer.frame_pre_draw.disconnect(_before_draw)
	if RenderingServer.frame_post_draw.is_connected(_after_draw):
		RenderingServer.frame_post_draw.disconnect(_after_draw)

func activate(attempt: String, instance: String, launch: String) -> Dictionary:
	if attempt != _attempt or instance != _instance: return _reject("stale_instance")
	if not _valid(launch): return _reject("invalid_launch")
	if _phase in ["activated", "starting", "playing"]:
		return snapshot() if launch == _launch else _reject("already_claimed")
	if _phase != "ready": return _reject("not_ready")
	if not _current(): return _fail("stale_scene")
	_launch = launch
	_phase = "activated"
	return _publish()

func reveal(attempt: String, instance: String, launch: String) -> Dictionary:
	if attempt != _attempt or instance != _instance: return _reject("stale_instance")
	if launch != _launch or launch.is_empty(): return _reject("wrong_launch")
	if not blocks_entry() or _dispatching: return snapshot()
	if _phase != "activated": return _reject("not_activated")
	if not _current() or not _resume.is_valid(): return _fail("stale_scene")
	# Keep entry closed through synchronous host and scene notifications.
	var runtime := get_parent()
	var observer: Node = runtime._playtime
	var adapter: Node = runtime.application.web_host_session
	_dispatching = true
	var error := _release_error(observer, adapter)
	if error.is_empty() and is_instance_valid(adapter):
		error = adapter.synchronize_for_preview()
		if error.is_empty(): error = _release_error(observer, adapter, true)
	if error.is_empty():
		# NOTIFICATION_ENABLED can pause, block input or cancel the claim.
		_scene.process_mode = _mode
		error = _release_error(observer, adapter, true)
		if not error.is_empty() and is_instance_valid(_scene):
			_scene.process_mode = Node.PROCESS_MODE_DISABLED
	if not error.is_empty():
		_dispatching = false
		if _phase != "activated": return snapshot()
		return _reject(error) if error in ["output_blocked", "host_session_pending"] else _fail(error)
	_phase = "starting"
	var resume := _resume
	_resume = Callable()
	var accepted: bool = resume.call() == true
	_dispatching = false
	if _phase != "starting": return snapshot()
	if not accepted or not _current() or not is_instance_valid(observer) or observer != runtime._playtime:
		return _fail("start_failed")
	_released = true
	if observer._play_state == GameWave.PlayState.PLAYING: _phase = "playing"
	# Start the clock at release and arm the existing first-draw observer.
	# The receipt itself does not depend on telemetry or channel eligibility.
	observer.sample()
	return _publish()

func _release_error(observer: Node, adapter: Node, synced := false) -> String:
	if _phase != "activated" or not is_instance_valid(observer): return "stale_scene"
	var input_ready: bool = observer.preview_input_available()
	# The Web status read may itself run host code. Recheck local ownership afterwards.
	var web_error := ""
	if _generation == null and is_instance_valid(adapter):
		web_error = adapter.preview_session_error(synced)
	if not _current() or _phase != "activated" or not _resume.is_valid(): return "stale_scene"
	var runtime := get_parent()
	if observer != runtime._playtime or adapter != runtime.application.web_host_session: return "stale_scene"
	if not web_error.is_empty(): return web_error
	if _generation != null:
		if not is_instance_valid(adapter): return "host_session_unavailable"
		var error: String = adapter.preview_session_error(synced)
		if not error.is_empty(): return error
	if is_instance_valid(runtime.application.native_bridge) and (runtime.identity_generation <= 0 or runtime._changing_identity):
		return "host_session_unavailable"
	if not input_ready or get_tree().paused or get_window().is_input_disabled() or not get_window().can_draw(): return "output_blocked"
	return ""

func observe_play_state(state: int) -> void:
	if not _released or _phase != "starting" or state != GameWave.PlayState.PLAYING: return
	if not _current():
		_fail("stale_scene")
		return
	_phase = "playing"
	_publish()

func entry_failed() -> void:
	if _phase == "starting": _fail("start_failed")

func _scene_exiting() -> void:
	if _phase == "starting":
		_fail("scene_lost")
	else:
		_retire()

func cancel(attempt: String, instance: String) -> Dictionary:
	if attempt != _attempt or instance != _instance: return _reject("stale_instance")
	if not blocks_entry(): return _reject("use_active_exit")
	_retire()
	return snapshot()

func _retire() -> void:
	if _phase not in ["preparing", "ready", "activated"]: return
	_stop_watch()
	_resume = Callable()
	_phase = "cancelled"
	_publish()

func _fail(reason: String) -> Dictionary:
	_stop_watch()
	_resume = Callable()
	_phase = "failed"
	_error = reason
	if not _released and is_instance_valid(_scene) and _scene.is_inside_tree():
		_scene.process_mode = Node.PROCESS_MODE_DISABLED
	return _publish()

func _exit_tree() -> void:
	_stop_watch()
