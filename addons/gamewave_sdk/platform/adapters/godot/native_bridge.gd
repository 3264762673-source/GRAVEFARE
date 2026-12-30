extends Node

const Pending := preload("res://addons/gamewave_sdk/platform/contracts/common/pending_request.gd")
const _RandomBytes := preload("res://addons/gamewave_sdk/platform/contracts/common/random_bytes.gd")

class GameplayOwner extends RefCounted:
	var owner: WeakRef
	var status: Callable
	var leave: Callable
	var priority: int

var _host: Object
var _runtime: Node
var _context: Dictionary = {}
var _pending: Dictionary[String, RefCounted] = {}
var _owners: Array[GameplayOwner] = []
var _active := false
var _stopping := false
var _failed := false
var _generation := 0
var _reported := ""
var _runtime_subscribed := false
var _status_elapsed := 0.0
var _status_sequence := 0
var _gameplay_generation := 0
var _sdk_version := ""
var _update_request: Dictionary = {}
var _update_reply: Dictionary = {}
var _departure_started := false
var _departure_done := false
var _departure_result: Variant
var _departure_owner: WeakRef

func is_active() -> bool: return _active and not _stopping and not _failed

func configure(runtime: Node, host: Object) -> void:
	_runtime = runtime
	_host = host
	_active = true
	process_mode = Node.PROCESS_MODE_ALWAYS
	_runtime.set_identity_provider(resolve_identity)
	_host.message_received.connect(_on_message)
	_context = _host.get_launch_context().duplicate(true)
	var binding: SdkDataResult = runtime.sdk_config.validate_binding(_context, {})
	if _context.get("native_protocol") != 1 or not binding.ok or str(_context.get("release_id", "")).is_empty():
		_fail("NATIVE_CONTEXT_INVALID")
		return
	if _context.has("world_shard_id") or _context.has("expected_runtime_epoch") or _context.has("wake_if_dormant"):
		var target := WorldEntryTarget.from_selection(_context)
		if target == null:
			_fail("WORLD_SELECTION_INVALID")
			return
	if _context.has("webrtc_extension"):
		var status := GDExtensionManager.load_extension(str(_context.webrtc_extension))
		if status not in [GDExtensionManager.LOAD_STATUS_OK, GDExtensionManager.LOAD_STATUS_ALREADY_LOADED]:
			_fail("NATIVE_WEBRTC_UNAVAILABLE")
			return
	i18n._receive_language(_context.get("language", ""))
	_sdk_version = preload("res://addons/gamewave_sdk/platform/contracts/common/sdk_version.gd").installed()
	_bootstrap.call_deferred(_generation)

func _bootstrap(generation: int) -> void:
	var identity: SdkDataResult = await resolve_identity()
	if not is_active() or generation != _generation: return
	if not identity.ok:
		_fail("AUTH_REQUIRED")
		return
	var result: SdkDataResult = await _runtime.provide_identity(str(identity.data.access_token), _context.duplicate(true))
	if is_active() and generation == _generation and not result.ok:
		_fail(result.error.code)

func report_client_replaced() -> void:
	_send({"type": "status", "state": "failed", "code": "CLIENT_REPLACED"})
	if is_inside_tree():
		get_tree().quit()

func _fail(code: String) -> void:
	if not is_active(): return
	_failed = true
	_generation += 1
	_cancel_pending()
	_reported = "failed"
	_send({"type":"status","state":"failed","code":code})

func resolve_identity() -> SdkDataResult:
	if not is_active(): return SdkDataResult.failure("AUTH_CANCELLED", "Native host identity request cancelled", 409)
	var generation := _generation
	var request := _RandomBytes.hex_or_fallback(16)
	var pending := Pending.new()
	_pending[request] = pending
	_send({"type": "identity_required", "request_id": request})
	var deadline := Time.get_ticks_msec() + 15000
	while pending.result == null and is_active() and generation == _generation and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	_pending.erase(request)
	if not is_active() or generation != _generation: return SdkDataResult.failure("AUTH_CANCELLED", "Native host identity request cancelled", 409)
	return pending.result.copy() if pending.result != null else SdkDataResult.failure("AUTH_TIMEOUT", "Native host identity request timed out", 504)

func register_gameplay(owner: Node, status: Callable, leave: Callable, priority: int) -> void:
	if not is_active() or not is_instance_valid(owner) or not status.is_valid() or not leave.is_valid(): return
	for current in _owners:
		if current.owner.get_ref() == owner: return
	var entry := GameplayOwner.new()
	entry.owner = weakref(owner)
	entry.status = status
	entry.leave = leave
	entry.priority = priority
	_owners.append(entry)
	_gameplay_generation += 1

func unregister_gameplay(owner: Node) -> void:
	for index in range(_owners.size() - 1, -1, -1):
		if _owners[index].owner.get_ref() == owner:
			_owners.remove_at(index)

func _selected_owner() -> GameplayOwner:
	var selected: GameplayOwner
	for index in range(_owners.size() - 1, -1, -1):
		var entry := _owners[index]
		var owner: Node = entry.owner.get_ref() as Node
		if not is_instance_valid(owner) or not owner.is_inside_tree() or owner.is_queued_for_deletion():
			_owners.remove_at(index)
		elif selected == null or entry.priority >= selected.priority:
			selected = entry
	return selected

func _process(_delta: float) -> void:
	if not is_active(): return
	_status_elapsed += _delta
	if _runtime_subscribed and _status_elapsed >= 0.5:
		_status_elapsed = 0.0
		_send(runtime_diagnostic())
	var owner := _selected_owner()
	var state: String = str(owner.status.call()) if owner != null else "connecting"
	if state not in ["connecting", "running", "failed"]: state = "connecting"
	if state == "failed":
		_fail("GAME_START_FAILED")
		return
	if state == _reported: return
	_reported = state
	_send({"type": "status", "state": state, "code": ""})

func _on_message(message: Dictionary) -> void:
	if message.get("type") == "stop" and _active and not _stopping:
		_leave_and_stop()
		return
	if not is_active(): return
	if message.get("type") == "runtime_subscribe" and message.get("version") == 1:
		_runtime_subscribed = true
		_send({"type":"runtime_capabilities","version":1,"connection_status":1,"release_updates":1})
		_send(runtime_diagnostic())
		return
	if message.get("type") == "prepare_release_update":
		_prepare_release_update(message)
		return
	if message.get("type") == "identity":
		var request: String = str(message.get("request_id", ""))
		var pending: RefCounted = _pending.get(request)
		if pending == null or pending.result != null: return
		var token: String = str(message.get("access_token", ""))
		pending.complete(SdkDataResult.success({"access_token": token}) if not token.is_empty() else SdkDataResult.failure("AUTH_REQUIRED", "Sign in to the desktop application again", 401))

func _leave_and_stop() -> void:
	_stopping = true
	_generation += 1
	_cancel_pending()
	if is_instance_valid(_runtime) and _runtime.has_method("_prepare_exit_snapshot"):
		_runtime.call("_prepare_exit_snapshot")
	var owner := _selected_owner()
	if owner != null and owner.leave.is_valid(): await _depart_once(owner)
	if not is_instance_valid(_runtime) or not is_inside_tree(): return
	var result: SdkDataResult = await _runtime.shutdown("native_host_exit", 1.5)
	_send({"type": "stopped", "clean_exit": result.ok and not bool(result.data.get("timed_out", true))})
	get_tree().quit()

func runtime_diagnostic() -> Dictionary:
	var state := "disconnected"
	var session_id := ""
	var shard := ""
	var epoch := 0
	var server_version: Dictionary = {}
	var connection: ConnectionContext
	if is_instance_valid(_runtime) and "net_session" in _runtime and _runtime.net_session != null:
		connection = _runtime.net_session.connection_context
	if connection != null and "game" in _runtime and is_instance_valid(_runtime.game) and not connection.connection_key().is_empty() and connection.connection_key() == _runtime.game.current_connection_key():
		var managed_state := PlatformSessionEntry.current_transport_state(_runtime)
		if not managed_state.is_empty(): state = managed_state
		elif _runtime.net_session.state == NetSession.STATE_TRANSPORT_CONNECTED: state = "connected"
		elif _runtime.net_session.state == NetSession.STATE_TRANSPORT_CONNECTING: state = "connecting"
		if state != "disconnected":
			session_id = connection.game_session_id
			shard = session_id.trim_prefix("world:") if session_id.begins_with("world:") else ""
			epoch = connection.runtime_epoch
			server_version = {"release_id":connection.server_release_id,"game_version":connection.server_game_version,"gamewave_sdk":connection.server_sdk_version}
	var owner := _selected_owner()
	var gameplay_state := str(owner.status.call()) if owner != null else "connecting"
	if gameplay_state not in ["running","connecting","failed"]: gameplay_state = "connecting"
	_status_sequence += 1
	return {"type":"connection_status","sequence":_status_sequence,"game_id":str(_context.get("game_id","")),"release_id":str(_context.get("release_id","")),
		"state":state,"gameplay_state":gameplay_state,"game_session_id":session_id,"world_shard_id":shard,"runtime_epoch":epoch,
		"sdk_versions":{"gamewave_sdk":_sdk_version} if not _sdk_version.is_empty() else {},
		"client_game_version":str(ProjectSettings.get_setting("application/config/version","")),"server_version":server_version}

func _prepare_release_update(message: Dictionary) -> void:
	if not _runtime_subscribed: return
	var request: Dictionary = {}
	for key: String in ["request_id","update_id","target_release_id","world_shard_id"]:
		var value: Variant = message.get(key)
		if not value is String or value.is_empty() or value.length() > 256: return
		request[key] = value
	request.source_epoch = message.get("source_epoch",0)
	if message.get("version") != 1 or message.get("game_id") != _context.get("game_id") or message.get("release_id") != _context.get("release_id"):
		_update_failure(request,"RELEASE_UPDATE_INVALID")
		return
	if not _update_request.is_empty():
		if request != _update_request: _update_failure(request,"RELEASE_UPDATE_CONFLICT")
		elif not _update_reply.is_empty(): _send(_update_reply)
		return
	var diagnostic := runtime_diagnostic()
	var owner := _selected_owner()
	if owner == null or diagnostic.state != "connected" or diagnostic.gameplay_state != "running" or diagnostic.world_shard_id != request.world_shard_id or diagnostic.runtime_epoch != request.source_epoch or request.source_epoch <= 0:
		_update_failure(request,"RELEASE_UPDATE_UNAVAILABLE")
		return
	_update_request = request
	_prepare_departure.call_deferred(_generation,_gameplay_generation,request,owner)

func _update_failure(request: Dictionary, code: String) -> void:
	_send({"type":"release_update_prepared","request_id":request.request_id,"update_id":request.update_id,"target_release_id":request.target_release_id,"ok":false,"code":code})

func _prepare_departure(generation: int, gameplay_generation: int, request: Dictionary, owner: GameplayOwner) -> void:
	if generation != _generation or gameplay_generation != _gameplay_generation or not is_active() or request != _update_request: return
	var result: Variant = await _depart_once(owner)
	if generation != _generation or gameplay_generation != _gameplay_generation or not is_active() or request != _update_request: return
	var valid := result is SdkResult
	_update_reply = {"type":"release_update_prepared","request_id":request.request_id,"update_id":request.update_id,"target_release_id":request.target_release_id,
		"ok":valid and result.ok,"code":"" if valid and result.ok else result.error.code if valid else "RELEASE_UPDATE_RESULT_INVALID"}
	_send(_update_reply)

func _depart_once(owner: GameplayOwner) -> Variant:
	if not _departure_started:
		_departure_started = true
		_departure_owner = owner.owner
		if is_instance_valid(owner.owner.get_ref()) and owner.leave.is_valid(): _departure_result = await owner.leave.call()
		_departure_done = true
	elif _departure_owner.get_ref() != owner.owner.get_ref():
		return SdkDataResult.failure("RELEASE_UPDATE_CONFLICT","Gameplay owner changed",409)
	while not _departure_done and _active:
		await get_tree().process_frame
	return _departure_result

func _cancel_pending() -> void:
	for pending in _pending.values():
		pending.complete(SdkDataResult.failure("AUTH_CANCELLED", "Native host stopped", 409))
	_pending.clear()

func _send(message: Dictionary) -> void:
	if is_instance_valid(_host): _host.send(message)

func stop() -> void:
	_active = false
	_generation += 1
	_cancel_pending()
	if is_instance_valid(_host) and _host.message_received.is_connected(_on_message):
		_host.message_received.disconnect(_on_message)
	_context.clear()
	_owners.clear()
	_runtime_subscribed = false
	_update_request.clear()
	_update_reply.clear()

func _exit_tree() -> void: stop()
