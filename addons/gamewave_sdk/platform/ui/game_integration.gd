class_name PlatformGameIntegration
extends Node

const SdkLog := preload("res://addons/gamewave_sdk/monitoring/sdk_log.gd")

const AgentContract := preload("res://addons/gamewave_sdk/platform/contracts/common/agent_contract.gd")
const LobbyScreenScript := preload("res://addons/gamewave_sdk/platform/ui/lobby/lobby_screen.gd")
const MultiplayerPeerSession := preload("res://addons/gamewave_sdk/platform/services/connection/multiplayer_peer_session.gd")

signal connection_ready(result: SdkDataResult)
signal transport_ready(result: SdkDataResult)
signal transport_state_changed(state: String)
signal transport_packet_received(packet: PackedByteArray)
signal failed(result: SdkDataResult)
## Stable ordinary-game events; lower-level result signals serve advanced adapters.
signal game_started(context: Dictionary)
signal waiting_for_players(count: int, capacity: int, seconds_remaining: int)
## Solo reentry is waiting for the previous Match to release its server scope.
signal waiting_for_match_cleanup
## Allocation handoff for room_auto; no ticket or gameplay peer is prepared here.
signal match_assigned(game_session_id: String)
signal platform_failed(error: SdkError)
signal returned_to_lobby(result: SdkDataResult)
signal raw_message_received(payload: PackedByteArray)
## The selected transport has installed its MultiplayerPeer into the engine.
## This precedes WebRTC handshake completion and is the safe boundary for
## MoveSync/MultiplayerSpawner initialization.
signal multiplayer_peer_installed(peer: MultiplayerPeer)

@export_storage var game_id := ""
@export_storage var connection_profile := "sdk_managed_transport"
@export var game_title := ""
@export var mode := ""
@export var region := ""
@export_enum("auto", "lobby", "room_create", "room_join", "room", "room_auto", "single") var entry_mode := "auto"
@export var room_id := ""
@export var room_name := ""
@export var lobby_options: Dictionary = {}
@export var show_lobby := true
@export var ui_layer := 1
@export var auto_connect_transport: bool = bool(ProjectSettings.get_setting("platform_sdk/auto_connect_transport", false))
@export_range(0.05, 60.0) var transport_connect_timeout: float = float(ProjectSettings.get_setting("platform_sdk/transport_connect_timeout", 10.0))
@export var transport_script: Script
@export var transport_options: Dictionary = {}
## Optional signaling implementation for managed WebRTC. Platform SDK owns the
## lobby provider and short-lived capability; the game only selects the adapter.
@export var signaling_adapter_script: Script
## Existing custom transports remain compatible by default. Enable this, or
## connect multiplayer_peer_installed before _ready, to require the early signal.
@export var require_peer_installed := false
## Optional per-kind transport implementations (transport kind -> Script) so one
## client can declare several capabilities and still load the matching script.
@export var transport_scripts: Dictionary = {}
@export var supported_transports: Array[String] = []
@export var callback_target_path: NodePath = NodePath("..")
@export var connection_ready_method := ""
@export var transport_ready_method := ""
@export var transport_state_method := ""
@export var transport_packet_method := ""
@export var failed_method := ""
@export var gameplay_active_method := ""

var _platform: Node
var _bound_net_session: Variant
var _screen: Control
var _session_notified := ""
var _transport_notified: SdkDataResult
var _started_key := ""
var _failed_codes: Dictionary = {}
var _error_scope := ""
var _rooms_loaded := false
var _multiplayer_session: Node
var _multiplayer_key := ""
var _multiplayer_context: Dictionary = {}
## _ready() and explicit start_session() share the same entry operation.
var _session_started := false
var _session_result: SdkDataResult

func _ready() -> void:
	if OS.has_feature("dedicated_server") or "--server" in OS.get_cmdline_user_args() or "--headless" in OS.get_cmdline_user_args():
		return
	# Defer one frame so the parent can subscribe to semantic events.
	await get_tree().process_frame
	if not is_inside_tree():
		return
	_platform = get_node_or_null("/root/Platform")
	if _platform == null:
		SdkLog.error("platform", "Enable the Platform SDK plugin or register the Platform Autoload")
		return
	if connection_profile == "sdk_managed_multiplayer":
		_multiplayer_session = MultiplayerPeerSession.new()
		_multiplayer_session.peer_installed.connect(_on_multiplayer_peer_installed)
		_multiplayer_session.connected.connect(_on_multiplayer_connected)
		_multiplayer_session.failed.connect(_on_failed)
		_multiplayer_session.connection_diagnostic.connect(_platform._on_control_diagnostic)
		add_child(_multiplayer_session)
	_platform.game.waiting_for_players.connect(waiting_for_players.emit)
	_platform.game.waiting_for_match_cleanup.connect(waiting_for_match_cleanup.emit)
	_platform.game.match_assigned.connect(match_assigned.emit)
	_platform.managed_connection_ready.connect(_emit_game_started)
	_platform.returned_to_lobby.connect(_on_returned_to_lobby)
	_platform.connection_ready.connect(_on_connection_ready)
	_platform.transport_ready.connect(_on_transport_ready)
	_platform.lifecycle_failed.connect(_on_failed)
	_platform.lifecycle_state_changed.connect(_on_state_changed)
	_platform.net_session_changed.connect(_on_net_session_changed)
	_bind_net_session(_platform.net_session)
	if show_lobby:
		var layer := CanvasLayer.new()
		layer.layer = ui_layer
		add_child(layer)
		_screen = LobbyScreenScript.new()
		_screen.lobby_options = lobby_options
		_screen.game_title = game_title
		_screen.set_services(_platform.lobby, _platform.chat, _platform.game)
		_screen.retry_requested.connect(retry)
		_screen.return_to_lobby_requested.connect(return_to_lobby)
		layer.add_child(_screen)
		_screen.set_lifecycle_state("waiting_identity")
	var result: SdkDataResult = await start_session()
	if not is_inside_tree():
		return
	_on_state_changed(_platform.lifecycle_state)
	# Another caller owns the pending entry. Its bound semantic signals will
	# reconcile connection/failure when it completes; null is not a failure.
	if result == null:
		return
	if result.ok and _platform.lifecycle_state in ["connection_ready", "transport_connecting", "transport_ready"]:
		_on_connection_ready(_platform.game.connection_result)
	if _platform.net_session.state == "transport_connected":
		_on_transport_ready(_platform.net_session.transport_result)
	if not result.ok:
		_on_failed(result)
	_emit_game_started(_platform.managed_connection_result)


## Start the managed entry once. Repeated calls return a detached completed result,
## or null while the same entry is still pending.
func start_session() -> SdkDataResult:
	if _session_started:
		return _session_result.copy() if _session_result != null else null
	_session_started = true
	if _platform == null:
		_platform = get_node_or_null("/root/Platform")
	if _platform == null:
		_session_result = SdkDataResult.from_wire({"ok": false, "status_code": 503,
			"error": {"code": "PLATFORM_UNAVAILABLE",
				"message": "Platform Autoload is not registered"}})
		return _session_result.copy() if _session_result != null else null
	_session_result = await _platform.initialize_game({
		"connection_profile": connection_profile,
		"game_id": game_id, "mode": mode, "region": region,
		"entry_mode": entry_mode, "entry_owner": get_instance_id(), "room_id": room_id,
		"room_name": room_name, "lobby_options": lobby_options,
		"auto_connect_transport": auto_connect_transport, "transport_connect_timeout": transport_connect_timeout,
		"transport_script": transport_script, "transport_options": transport_options,
		"transport_scripts": transport_scripts, "supported_transports": supported_transports,
	})
	return _session_result.copy() if _session_result != null else null


func _exit_tree() -> void:
	if is_instance_valid(_multiplayer_session):
		_multiplayer_session.close("integration_removed")
	if not is_instance_valid(_platform):
		return
	if entry_mode == "room_auto": _platform.game.cancel_automatic_entry(get_instance_id())
	if not _platform.managed_connection_ready.is_connected(_emit_game_started):
		return
	if _platform.game.waiting_for_players.is_connected(waiting_for_players.emit): _platform.game.waiting_for_players.disconnect(waiting_for_players.emit)
	if _platform.game.waiting_for_match_cleanup.is_connected(waiting_for_match_cleanup.emit): _platform.game.waiting_for_match_cleanup.disconnect(waiting_for_match_cleanup.emit)
	if _platform.game.match_assigned.is_connected(match_assigned.emit): _platform.game.match_assigned.disconnect(match_assigned.emit)
	_platform.managed_connection_ready.disconnect(_emit_game_started)
	_platform.returned_to_lobby.disconnect(_on_returned_to_lobby)
	_platform.connection_ready.disconnect(_on_connection_ready)
	_platform.transport_ready.disconnect(_on_transport_ready)
	_platform.lifecycle_failed.disconnect(_on_failed)
	_platform.lifecycle_state_changed.disconnect(_on_state_changed)
	if _platform.net_session_changed.is_connected(_on_net_session_changed):
		_platform.net_session_changed.disconnect(_on_net_session_changed)
	_unbind_net_session()

func _on_state_changed(value: String) -> void:
	if is_instance_valid(_screen):
		_screen.player_id = str(_platform.launch_context.get("player_id", ""))
		_screen.game_id = str(_platform.game.game_id)
		_screen.game_title = game_title
		_screen.mode = str(_platform.game.mode)
		_screen.region = str(_platform.game.region)
		_screen.set_services(_platform.lobby, _platform.chat, _platform.game)
		_screen.set_lifecycle_state(value)
	if not _rooms_loaded and value in ["lobby_ready", "waiting_start", "connection_ready", "transport_connecting", "transport_ready"]:
		_rooms_loaded = true
		if is_instance_valid(_screen):
			_screen.refresh_rooms()

func _on_connection_ready(result: SdkDataResult) -> void:
	var session_id := str(result.data.get("session_id", ""))
	if connection_profile == "sdk_managed_multiplayer":
		var key := AgentContract.connection_key(result.data)
		if key == "" or key == _multiplayer_key or not is_instance_valid(_multiplayer_session):
			return
		_multiplayer_key = key
		_multiplayer_context = _build_agent_context(result)
		_multiplayer_session.connect_grant(_platform, result, {
			"supported_transports": supported_transports if not supported_transports.is_empty() else _platform._supported_transports,
			"transport_script": transport_script,
			"transport_scripts": transport_scripts,
			"transport_options": transport_options,
			"signaling_adapter_script": signaling_adapter_script,
			"require_peer_installed": require_peer_installed or not multiplayer_peer_installed.get_connections().is_empty(),
			"connect_timeout": transport_connect_timeout,
		})
		return
	if session_id == "" or session_id == _session_notified:
		return
	_session_notified = session_id
	connection_ready.emit(result.copy())
	_call_callback(connection_ready_method, [result.copy()])

func _on_transport_ready(result: SdkDataResult) -> void:
	if _platform.net_session != null and _platform.net_session.state != "transport_connected":
		return
	if _transport_notified != null and result.to_wire() == _transport_notified.to_wire():
		return
	_transport_notified = result.copy()
	transport_ready.emit(result.copy())
	_call_callback(transport_ready_method, [result.copy()])

func _on_transport_state_changed(value: String) -> void:
	transport_state_changed.emit(value)
	_call_callback(transport_state_method, [value])

func _on_transport_packet_received(packet: PackedByteArray) -> void:
	transport_packet_received.emit(packet)
	_call_callback(transport_packet_method, [packet])
	if _platform.net_session != null and _platform.net_session.state == "transport_connected" and not raw_message_received.get_connections().is_empty():
		raw_message_received.emit(packet)

func _on_net_session_changed(session: Variant) -> void:
	_unbind_net_session()
	_bind_net_session(session)

func _bind_net_session(session: Variant) -> void:
	if session == null or not (session is Object):
		return
	_bound_net_session = session
	_bound_net_session.state_changed.connect(_on_transport_state_changed)
	_bound_net_session.packet_received.connect(_on_transport_packet_received)

func _unbind_net_session() -> void:
	if _bound_net_session == null or not (_bound_net_session is Object):
		_bound_net_session = null
		return
	if _bound_net_session.state_changed.is_connected(_on_transport_state_changed):
		_bound_net_session.state_changed.disconnect(_on_transport_state_changed)
	if _bound_net_session.packet_received.is_connected(_on_transport_packet_received):
		_bound_net_session.packet_received.disconnect(_on_transport_packet_received)
	_bound_net_session = null

func _on_failed(result: SdkDataResult) -> void:
	if connection_profile == "sdk_managed_multiplayer":
		_multiplayer_key = ""
		_multiplayer_context = {}
		_started_key = ""
		if is_instance_valid(_multiplayer_session):
			_multiplayer_session.close("connection_failed")
	_transport_notified = null
	var error := _build_agent_error(result)
	var scope := "%d:%d" % [_platform.identity_generation, _platform.game.lifecycle_generation]
	if scope != _error_scope:
		_failed_codes.clear()
		_error_scope = scope
	if is_instance_valid(_screen):
		_screen.show_lifecycle_error(SdkResult.new(result.status_code, error))
	# Advanced callbacks retain the result; ordinary gameplay receives the redacted error.
	failed.emit(result.copy())
	_call_callback(failed_method, [result.copy()])
	if not _failed_codes.has(error.code):
		_failed_codes[error.code] = true
		platform_failed.emit(error.copy())

func retry() -> SdkDataResult:
	return await _platform.initialize_game()

func set_gameplay_active(value: bool) -> void:
	if is_instance_valid(_screen) and _screen.has_method("set_gameplay_active"):
		_screen.set_gameplay_active(value)
	_call_callback(gameplay_active_method, [value])

func show_game_over_actions(message: String = "Game ended") -> void:
	if is_instance_valid(_multiplayer_session):
		_multiplayer_session.close("game_finished")
	if is_instance_valid(_screen) and _screen.has_method("show_game_over_actions"):
		_screen.show_game_over_actions(message)

func return_to_lobby_completed() -> SdkDataResult:
	if not is_instance_valid(_platform): return SdkDataResult.failure("INTERNAL_UNAVAILABLE", "Platform is unavailable", 503)
	if is_instance_valid(_multiplayer_session): _multiplayer_session.close("return_to_lobby")
	return await _platform.return_to_lobby_completed()

func return_to_lobby() -> SdkDataResult:
	if not is_instance_valid(_platform):
		return SdkDataResult.new({}, 503, AgentContract.error(SdkDataResult.failure("INTERNAL_UNAVAILABLE", "Platform is unavailable", 503)))
	if is_instance_valid(_multiplayer_session):
		_multiplayer_session.close("return_to_lobby")
	return _platform.return_to_lobby()

func _on_returned_to_lobby(result: SdkDataResult) -> void:
	if is_instance_valid(_multiplayer_session):
		_multiplayer_session.close("return_to_lobby")
	_multiplayer_key = ""
	_multiplayer_context = {}
	_session_notified = ""
	_transport_notified = null
	_started_key = ""
	if result.ok:
		set_gameplay_active(false)
	if is_instance_valid(_screen):
		_screen.finish_lobby_cleanup(result)
	returned_to_lobby.emit(result.copy())

func _on_multiplayer_connected(_result: SdkDataResult) -> void:
	if _multiplayer_key == "" or _multiplayer_key == _started_key:
		return
	if _multiplayer_key != _platform.game.current_connection_key():
		return
	_started_key = _multiplayer_key
	game_started.emit(_multiplayer_context.duplicate(true))

func _on_multiplayer_peer_installed(peer: MultiplayerPeer) -> void:
	if _multiplayer_key == "" or _multiplayer_key != _platform.game.current_connection_key():
		return
	multiplayer_peer_installed.emit(peer)

func _emit_game_started(result: SdkDataResult) -> void:
	if connection_profile != "sdk_managed_transport" or result == null or not result.ok:
		return
	if not _platform.is_managed_connection_current(result):
		return
	var key := AgentContract.connection_key(result.data)
	if key == "" or key == _started_key:
		return
	_started_key = key
	game_started.emit(_build_agent_context(result))

func _build_agent_context(result: SdkDataResult) -> Dictionary:
	return AgentContract.context(result.data, str(_platform.sdk_config.game_id),
		str(_platform.game.player_id), str(_platform.game.room_id))

func _build_agent_error(result: SdkDataResult) -> SdkError:
	return AgentContract.error(result)

func submit_input(input_frame: Dictionary) -> SdkDataResult:
	return await _platform.game.step("input", {"input": input_frame})

func send_reliable(packet: PackedByteArray) -> Error:
	if _platform.net_session == null:
		return ERR_UNCONFIGURED
	return _platform.net_session.send_reliable(packet)

func complete(winner_id: String, players: Array) -> SdkDataResult:
	return await _platform.game.step("complete", {"winner_id": winner_id, "players": players})

func request_exit() -> void:
	_platform.request_exit()

func _call_callback(method_name: String, args: Array = []) -> void:
	var method := method_name.strip_edges()
	if method == "":
		return
	var target := get_node_or_null(callback_target_path)
	if target == null or not target.has_method(method):
		return
	target.callv(method, args)
