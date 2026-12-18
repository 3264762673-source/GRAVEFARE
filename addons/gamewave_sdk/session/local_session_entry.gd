## Client-side local debug entry used by [GameSession] when [code]--local-direct[/code]
## is passed. It connects directly to a local server over ENet or WebRTC. It uses public
## admission contracts and never substitutes for a failed managed entry or
## supplies production credentials.
extends Node

## Emitted when the local transport has installed its multiplayer peer.
signal multiplayer_peer_installed(peer: MultiplayerPeer)
## Emitted after the transport connected and admission was requested; [param context]
## holds [code]game_id[/code], [code]game_session_id[/code] and [code]player_id[/code].
signal game_started(context: Dictionary)
## Emitted when the local transport fails after start, or with DISCONNECTED
## after unexpected remote closure. Expected normal departure is not a failure.
signal failed(result: SessionResult)

const LocalDevelopment := preload("res://addons/gamewave_sdk/platform/runtime/local_development.gd")
const Transport := preload("res://addons/gamewave_sdk/transport/enet_transport.gd")
var _platform: Node
var _transport: Node
var _started := false
var _closed := false
var _identity_generation := -1
var _leave_operation: SessionOperation

func _init(platform: Node) -> void:
	_platform = platform

## Connect to the local server. Returns success once connecting began, or a failure
## ([code]LOCAL_ENTRY_DISABLED[/code] without explicit debug or CLI-authorized Web entry,
## [code]LOCAL_TRANSPORT_UNSUPPORTED[/code], [code]LOCAL_CONNECT_FAILED[/code],
## [code]CANCELLED[/code] after cancel). A second call returns null.
func start_session() -> SessionResult:
	if _closed or _leave_operation != null:
		return SessionResult.failure("CANCELLED", "Local entry was retired")
	if _started:
		return null
	_started = true
	if (not OS.is_debug_build() and LocalDevelopment.credential(_platform).is_empty()) or not "--local-direct" in OS.get_cmdline_user_args():
		return SessionResult.failure("LOCAL_ENTRY_DISABLED", "Local entry requires explicit debug mode")
	if "--local-platform" in OS.get_cmdline_user_args():
		if not _platform.has_method("ensure_identity"):
			return SessionResult.failure("LOCAL_PLATFORM_UNSUPPORTED", "Update the SDK for remote platform identity")
		var identity: SdkDataResult = await _platform.ensure_identity()
		if _closed or not is_inside_tree(): return SessionResult.failure("CANCELLED", "Local entry was retired")
		if not identity.ok: return SessionResult.failure(identity.error.code, identity.error.message)
		_identity_generation = _platform.auth.generation
	var kind := argument("transport", "webrtc" if OS.has_feature("web") else "enet")
	if kind not in ["enet", "udp", "webrtc"]: return SessionResult.failure("LOCAL_TRANSPORT_UNSUPPORTED", "Local transport must be ENet or WebRTC")
	_transport = preload("res://addons/gamewave_sdk/transport/webrtc_transport.gd").new() if kind == "webrtc" else Transport.new()
	_transport.peer_installed.connect(func(peer: MultiplayerPeer) -> void:
		if not _closed and _leave_operation == null: multiplayer_peer_installed.emit(peer))
	_transport.transport_connected.connect(_connected)
	_transport.connection_failed.connect(func(code: StringName, error: Error) -> void:
		if not _closed and _leave_operation == null: failed.emit(SessionResult.failure(str(code), error_string(error))))
	_transport.transport_disconnected.connect(func(reason: String) -> void:
		if not _closed and _leave_operation == null: failed.emit(SessionResult.failure("DISCONNECTED", reason)))
	add_child(_transport)
	var options := {"role": "client", "attach_to_engine": true, "engine_host": get_tree().root}
	if kind == "webrtc":
		options["signaling_adapter"] = preload("res://addons/gamewave_sdk/transport/signaling/flat_websocket_signaling_adapter.gd").new()
		options["signaling_options"] = {"signaling_url": argument("signaling-url", "ws://127.0.0.1:8765"), "room_id": argument("room", "match-demo")}
	else:
		options.merge({"address": "127.0.0.1", "port": int(argument("port", "7654"))})
	var error: Error = _transport.connect_transport(options)
	if error != OK:
		return SessionResult.failure("LOCAL_CONNECT_FAILED", error_string(error))
	return SessionResult.success()

func _connected(_peer_id: int) -> void:
	if _closed or _leave_operation != null:
		return
	var user_id := argument("local-user-id", "")
	var name := argument("local-name", "Local player")
	var instance := argument("local-client-instance-id", "")
	if "--local-platform" in OS.get_cmdline_user_args():
		if _identity_generation != _platform.auth.generation or _platform.auth.principal.is_empty():
			failed.emit(SessionResult.failure("AUTH_CANCELLED", "Local connection identity changed"))
			return
		user_id = str(_platform.auth.principal.user_id)
		name = str(_platform.auth.principal.get("display_name", name))
		instance = _platform.auth.client_instance_id
	var credential := LocalDevelopment.credential(_platform)
	if not OS.is_debug_build():
		if credential.is_empty():
			failed.emit(SessionResult.failure("LOCAL_ENTRY_DISABLED", "Local development authorization expired"))
			return
		_platform.runtime_client.set_join_credential(credential)
	_platform.runtime_client.request_admission(name, user_id, instance)
	if not OS.is_debug_build():
		_platform.runtime_client.clear_join_credential()
	game_started.emit({"game_id": _platform.sdk_config.game_id, "game_session_id": argument("session-id", "local-session"),
		"player_id": user_id if not user_id.is_empty() else "local-peer-%d" % _platform.get_multiplayer().get_unique_id()})

## Retire local play after normal transport departure. A disconnect timeout
## returns TRANSPORT_LEAVE_UNCONFIRMED although local resources are released.
## An entry already retired by session failure confirms local cleanup only;
## local-direct has no managed World membership or save confirmation to perform.
func leave_session() -> SessionResult:
	if _leave_operation == null:
		_leave_operation = SessionOperation.create("local_leave")
		if _closed:
			_leave_operation.complete(SessionResult.success({"local_only": true, "already_retired": true}))
		else:
			_depart_async()
	return await _leave_operation.wait_for_result()

func _depart_async() -> void:
	var transport := _transport
	var departure := OK
	if is_instance_valid(transport):
		departure = await transport.disconnect_gracefully("session_leave")
	if _closed or transport != _transport:
		return
	var result := SessionResult.success()
	if departure != OK:
		result = SessionResult.failure("TRANSPORT_LEAVE_UNCONFIRMED",
			"Local transport closed; remote disconnect is unconfirmed", false,
			{"local_left": true, "transport_disconnected": false, "engine_error": departure})
	_retire_local(result)

## Retire this entry and disconnect the local transport. Idempotent; no further signals are emitted.
func cancel() -> void:
	_retire_local(SessionResult.failure("CANCELLED", "Local departure was superseded"))

func _retire_local(result: SessionResult) -> void:
	if _closed: return
	_closed = true
	var transport := _transport
	_transport = null
	if is_instance_valid(transport):
		transport.disconnect_transport("session_leave")
		transport.queue_free()
	if _leave_operation != null:
		_leave_operation.complete(result)

func _exit_tree() -> void:
	cancel()

## Value of the user command-line argument [code]--key=value[/code], or [param fallback] if absent.
static func argument(key: String, fallback: String) -> String:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--%s=" % key):
			return arg.trim_prefix("--%s=" % key)
	return fallback
