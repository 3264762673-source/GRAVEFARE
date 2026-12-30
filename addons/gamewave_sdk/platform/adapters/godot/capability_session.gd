extends Node
## Internal lifecycle adapter; SDK services retain all gameplay orchestration.

const Launch := preload("res://addons/gamewave_sdk/platform/contracts/common/capability_launch.gd")
const Snapshot := preload("res://addons/gamewave_sdk/platform/contracts/common/capability_snapshot.gd")
const EXIT_COMPLETED := "lifecycle.exit_completed"
var _runtime: Node
var _preview: Node
var _host: Variant
var _generation: Variant
var _lifecycle := Snapshot.new("lifecycle.state")
var _notifications: Variant
var _last_context: Dictionary = {}
var _preview_update: Variant
var _last_language: Variant = null
var _language_initialized := false
var _active := true
var _synchronizing := false
var _entered := false
var _elapsed := 0.0
var _exit_supported := false
var _reply_pending := false
var _exit_declined := false

func configure(runtime: Node) -> void:
	_runtime = runtime
	_preview = runtime.get_node_or_null(^"PreviewGate")
	_host = Launch.host()
	var context := Launch.context()
	_generation = context.get("generation")
	process_mode = Node.PROCESS_MODE_ALWAYS
	if is_instance_valid(_host): _notifications = _host.call("create_event_channel")
	# Consume a pushed exit without waiting for the next 100 ms refresh.
	_exit_supported = _supports_exit_receipt(context)
	if _exit_supported:
		_lifecycle.changed.connect(_check_lifecycle, CONNECT_DEFERRED)
	synchronize()

func _check_lifecycle() -> bool:
	if not _active or not is_instance_valid(_runtime): return false
	if not Launch.matches(_host, _generation):
		_retire()
		return false
	var state := _lifecycle.current()
	if state.get("retired", false):
		_retire()
		return false
	if state.get("exit_requested") != true:
		_exit_declined = false
	elif not _exit_declined:
		_active = false
		var deadline: Variant = state.get("exit_deadline_ms")
		if _exit_supported and Snapshot._valid_sequence(deadline) and is_instance_valid(_notifications):
			_reply_pending = true
			if not _runtime._request_host_exit(int(deadline), self):
				# A cancellable window departure owns this attempt. Do not
				# disable lifecycle updates if that departure is abandoned.
				_decline_exit("timed_out" if int(deadline) <= Time.get_ticks_msec() else "failed")
		else:
			_runtime.request_exit("host_exit")
		return false
	return true

func _supports_exit_receipt(context: Dictionary) -> bool:
	var topics: Variant = context.get("event_topics")
	var contract: Variant = topics.get(EXIT_COMPLETED) if topics is Dictionary else null
	return contract is Dictionary and contract.get("version") == 1 and contract.get("direction") == "sdk_to_host" \
		and is_instance_valid(_notifications) and _notifications.has_method("notify")

func _owns_host_exit() -> bool:
	return _reply_pending and is_inside_tree() and is_instance_valid(_runtime) \
		and is_instance_valid(_runtime.application) and _runtime.application.web_host_session == self \
		and Launch.matches(_host, _generation)

# A refused request may be withdrawn and replaced by a fresh host request.
func _decline_exit(status: String) -> void:
	_exit_declined = true
	_active = true
	_complete_exit(status)

func _complete_exit(status: String) -> void:
	if not _reply_pending: return
	var current := _owns_host_exit()
	_reply_pending = false
	if not current: return
	var state := _lifecycle.current()
	if _lifecycle._needs_snapshot or state.get("retired", false) or state.get("exit_requested") != true: return
	# The normal notification path is already inactive. The channel belongs
	# to the original launch and the host may retire it synchronously.
	if Launch.matches(_host, _generation) and is_instance_valid(_notifications):
		_notifications.call("notify", EXIT_COMPLETED, {"status": status})

func synchronize_for_preview() -> String:
	synchronize(true)
	return preview_session_error(true)

# A pushed withdrawal is visible before the deferred exit handler runs.
# Leave teardown and exit receipts to the normal lifecycle owner.
func preview_session_error(synced: bool) -> String:
	var state := _lifecycle.cached()
	if not _active or state.get("retired", false) or state.get("exit_requested", false):
		return "host_session_unavailable"
	if _synchronizing: return "host_session_pending"
	if synced and (not _lifecycle.is_current(_host, _generation) or _last_context.is_empty() or state.get("context") != _preview_update):
		return "host_session_pending"
	return ""

func synchronize(for_preview := false) -> void:
	if not _active or not is_instance_valid(_runtime): return
	if not _check_lifecycle() or _synchronizing: return
	var state := _lifecycle.current()
	if for_preview and not _lifecycle.is_current(_host, _generation): return
	var context := Launch.context()
	var update: Variant = state.get("context")
	if for_preview: _preview_update = update
	var update_has_language: bool = update is Dictionary and update.has("language")
	if update is Dictionary: context.merge(update, true)
	_sync_language(context, update, update_has_language)
	if not for_preview and _preview != null and _preview.blocks_entry(): return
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
	if _preview != null and _preview.blocks_observation(): return
	var scene: Node = get_tree().current_scene if is_inside_tree() else null
	if not _entered and scene != null and scene.is_node_ready():
		_entered = true
		notify("gameplay.entered", {"exit_receipt_version": 1} if _exit_supported else {})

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
	_reply_pending = false
	_active = false
	_lifecycle.close()
	if is_instance_valid(_notifications): _notifications.call("close")
