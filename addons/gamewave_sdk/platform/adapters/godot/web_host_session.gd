extends Node

const _WebHost := preload("res://addons/gamewave_sdk/platform/adapters/godot/web_host.gd")
const Snapshot := preload("res://addons/gamewave_sdk/platform/contracts/common/capability_snapshot.gd")

## Host-v2 supplies an already authorized game session. No account exchange is
## performed, and no browser object or credential enters the event/run journal.
var _runtime: Node
var _preview: Node
var _revision := -1
var _preview_revision := -1
var _elapsed := 0.0
var _busy := false
var _active := false
var _entry_observed := false
var _play_checkpoint_request := ""

static func _read(operation: String) -> Dictionary:
	if not OS.has_feature("web"):
		return {}
	return _WebHost.call_json(operation, {})

static func read_context() -> Dictionary:
	return _read("host.snapshot")

func configure(runtime: Node) -> void:
	_runtime = runtime
	_preview = runtime.get_node_or_null(^"PreviewGate")
	process_mode = Node.PROCESS_MODE_ALWAYS
	_active = true
	_poll.call_deferred()

# The launch facade has already exchanged its ticket before the Module starts.
# A main scene can ask for its identity during _ready, before the deferred poll.
func synchronize() -> void:
	_poll()

func synchronize_for_preview() -> String:
	if not _active or not is_instance_valid(_runtime): return "host_session_unavailable"
	if _busy: return "host_session_pending"
	var status := _read_status()
	_apply_status(status, true)
	return _preview_error(status)

func preview_session_error(synced: bool) -> String:
	if not _active: return "host_session_unavailable"
	if not synced: return ""
	return _preview_error(_read_status())

# A newer advertised revision fences the previous installation even if its
# snapshot is delayed or a subsequent status read goes backwards.
func _read_status() -> Dictionary:
	var status := _call_host("host.status", {})
	if _preview != null and _preview.blocks_entry() and Snapshot._valid_sequence(status.get("revision")):
		_preview_revision = maxi(_preview_revision, int(status.revision))
	return status

func _preview_error(status: Dictionary) -> String:
	if not _active or status.get("retired", false) or status.get("exit_requested", false) or status.get("available") == false:
		return "host_session_unavailable"
	if status.get("available") != true or not Snapshot._valid_sequence(status.get("revision")):
		return "host_session_pending"
	var revision := int(status.revision)
	if _busy or revision != _preview_revision or _revision != revision: return "host_session_pending"
	return ""

# A v2 Host advertises this only when its telemetry proxy attaches the
# signed launch. Never reuse a capability after retirement or a revision change.
func _supports_client_biz_events() -> bool:
	if not _active or _busy or _revision < 0 or not is_instance_valid(_runtime): return false
	var status := _read_status()
	if status.get("available") != true or status.get("retired") == true or status.get("exit_requested") == true \
			or status.get("revision") != _revision: return false
	var context := _call_host("host.snapshot", {})
	var lifecycle: Variant = context.get("lifecycle_context")
	return context.get("host_protocol") == "gw.host/v2" and context.get("host_revision") == _revision \
		and context.get("game_id") == _runtime.sdk_config.game_id \
		and context.get("release_id") == _runtime.launch_context.get("release_id") \
		and context.get("channel") in ["public", "testing"] and context.get("channel") == _runtime.launch_context.get("channel") \
		and lifecycle is Dictionary and lifecycle.get("client_biz_events") == true

func request_refresh() -> bool:
	return _active and _read("host.refresh").get("status") == "REQUESTED"

func begin_play_checkpoint(next_stage_label: String, request_id: String) -> bool:
	if not _active or not _play_checkpoint_request.is_empty(): return false
	var reply := _call_host("play_access.checkpoint", {"request_id": request_id, "next_stage_label": next_stage_label})
	if reply.get("status") != "ACCEPTED" or reply.get("request_id") != request_id: return false
	_play_checkpoint_request = request_id
	return true

func play_checkpoint_result(request_id: String) -> Variant:
	if not _active or request_id != _play_checkpoint_request: return false
	var host := _call_host("host.status", {})
	if host.get("available") != true or host.get("retired", false) or host.get("exit_requested", false): return false
	var reply := _call_host("play_access.checkpoint_result", {"request_id": request_id})
	if reply.get("request_id") != request_id: return false
	if reply.get("status") == "PENDING": return null
	if reply.get("status") != "COMPLETE" or not reply.get("allowed") is bool: return false
	_play_checkpoint_request = ""
	return reply.allowed

func end_play_checkpoint(request_id: String) -> void:
	if request_id != _play_checkpoint_request: return
	_play_checkpoint_request = ""
	if _active: _call_host("play_access.checkpoint_cancel", {"request_id": request_id})

func _call_host(operation: String, payload: Dictionary) -> Dictionary:
	return _WebHost.call_json(operation, payload)

func _process(delta: float) -> void:
	_elapsed += delta
	if _active and not _busy and _elapsed >= 0.25:
		_elapsed = 0.0
		_poll()

func _poll() -> void:
	if not _active or _busy or not is_instance_valid(_runtime):
		return
	_apply_status(_read_status())

func _apply_status(status: Dictionary, for_preview := false) -> void:
	if for_preview and not status.has("available"): return
	if status.get("retired", false) or not status.get("available", false):
		_active = false
		_runtime._fail_lifecycle(SdkDataResult.failure("WEB_HOST_RETIRED", "Restart the game from its trusted host", 401))
		get_tree().quit()
		return
	if status.get("exit_requested", false):
		_active = false
		_runtime.request_exit("host_exit")
		return
	if not for_preview and _preview != null and _preview.blocks_entry(): return
	if for_preview and (not Snapshot._valid_sequence(status.get("revision")) or status.revision < _preview_revision): return
	var next_revision := int(status.get("revision", -1))
	if next_revision <= _revision:
		_report_entry()
		return
	var context := _call_host("host.snapshot", {})
	if for_preview and not Snapshot._valid_sequence(context.get("host_revision")): return
	if context.get("host_protocol", "") != "gw.host/v2" or int(context.get("host_revision", -1)) != next_revision:
		return
	_busy = true
	var result: SdkDataResult = await _runtime.provide_realtime_session(context)
	_busy = false
	if result.ok and _active: _revision = next_revision
	if result.ok and _active and is_instance_valid(_runtime) and is_instance_valid(_runtime.application) and _runtime.application.has_method("observe_entry_host_context"):
		_runtime.application.observe_entry_host_context(context)
	if not result.ok and _active and is_inside_tree():
		_active = false
		_runtime._fail_lifecycle(result)
		get_tree().quit()

# A scene may become ready before or after the host authenticates. This signal
# carries no identity and also covers games that never open a data handle.
func _report_entry() -> void:
	if _preview != null and _preview.blocks_observation(): return
	if _entry_observed or not _runtime.auth.has_game_scope("player_storage:self") or not is_inside_tree():
		return
	var scene := get_tree().current_scene
	if scene == null or not scene.is_node_ready():
		return
	_entry_observed = true
	_WebHost.call_json("entry.observation.signal", {"operation": "gameplay.entered"})

func _exit_tree() -> void:
	_active = false
