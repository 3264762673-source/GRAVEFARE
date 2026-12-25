extends Node
## Internal lifecycle adapter; SDK services retain all gameplay orchestration.

const Launch := preload("res://addons/gamewave_sdk/platform/contracts/common/capability_launch.gd")
const Snapshot := preload("res://addons/gamewave_sdk/platform/contracts/common/capability_snapshot.gd")
var _runtime: Node
var _host: Variant
var _generation: Variant
var _lifecycle := Snapshot.new("lifecycle.state")
var _notifications: Variant
var _last_context: Dictionary = {}
var _last_language: Variant = null
var _language_initialized := false
var _active := true
var _synchronizing := false
var _entered := false
var _elapsed := 0.0

func configure(runtime: Node) -> void:
	_runtime = runtime
	_host = Launch.host()
	_generation = Launch.context().get("generation")
	process_mode = Node.PROCESS_MODE_ALWAYS
	if is_instance_valid(_host): _notifications = _host.call("create_event_channel")
	synchronize()

func _check_lifecycle() -> bool:
	if not Launch.matches(_host, _generation):
		_retire()
		return false
	var state := _lifecycle.current()
	if state.get("retired", false):
		_retire()
		return false
	if state.get("exit_requested", false):
		_active = false
		_runtime.request_exit("host_exit")
		return false
	return true

func synchronize() -> void:
	if not _active or not is_instance_valid(_runtime): return
	if not _check_lifecycle() or _synchronizing: return
	var state := _lifecycle.current()
	var context := Launch.context()
	var update: Variant = state.get("context")
	var update_has_language: bool = update is Dictionary and update.has("language")
	if update is Dictionary: context.merge(update, true)
	_sync_language(context, update, update_has_language)
	var session_context := context.duplicate(true)
	session_context.erase("language")
	var local_only: bool = str(session_context.get("realtime_session_id", "")).is_empty() and session_context.get("runtime_kind") in ["client_only", "local", "preview"]
	if local_only: _last_context = session_context.duplicate(true)
	if session_context != _last_context:
		_synchronizing = true
		var result: SdkDataResult = await _runtime.provide_realtime_session(session_context)
		_synchronizing = false
		if not _active: return
		if not _check_lifecycle(): return
		if not result.ok:
			_runtime._fail_lifecycle(result)
			_active = false
			return
		_last_context = session_context.duplicate(true)
	var scene: Node = get_tree().current_scene if is_inside_tree() else null
	if not _entered and scene != null and scene.is_node_ready():
		_entered = true
		notify("gameplay.entered", {})

func _sync_language(context: Dictionary, update: Variant, update_has_language: bool) -> void:
	if not _language_initialized:
		_language_initialized = true
		var initial_language: Variant = update.get("language") if update_has_language else context.get("language", "")
		_last_language = initial_language
		i18n._receive_language(initial_language)
		return
	if not update_has_language:
		return
	var next_language: Variant = update.get("language")
	if typeof(next_language) != typeof(_last_language) or next_language != _last_language:
		_last_language = next_language
		i18n._receive_language(next_language)

func request_refresh() -> bool:
	if not _active or not is_instance_valid(_runtime) or not Launch.matches(_host, _generation):
		return false
	# A new subscription reads the Player's current state even if SDK missed an event.
	var revision: int = _runtime.auth.credential_revision
	_lifecycle.request_snapshot()
	synchronize()
	if _active and _runtime.auth.credential_revision == revision:
		var topics: Dictionary = Launch.context().get("event_topics", {})
		if topics.has("lifecycle.refresh"):
			notify("lifecycle.refresh", {})
	return _active

func notify(topic: String, payload: Dictionary) -> void:
	if _active and Launch.matches(_host, _generation) and is_instance_valid(_notifications):
		_notifications.call("notify", topic, payload)

func _process(delta: float) -> void:
	_elapsed += delta
	if _elapsed < 0.1: return
	_elapsed = 0.0
	synchronize()

func _retire() -> void:
	_active = false
	_runtime.auth.invalidate_realtime_session()
	_runtime.client.cancel_all()
	_runtime._fail_lifecycle(SdkDataResult.failure("HOST_CLOSED", "The launch capability was retired", 401))
	if is_inside_tree(): get_tree().quit()

func _exit_tree() -> void:
	_active = false
	_lifecycle.close()
	if is_instance_valid(_notifications): _notifications.call("close")
