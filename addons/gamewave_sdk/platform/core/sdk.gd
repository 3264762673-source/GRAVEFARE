extends "res://addons/gamewave_sdk/platform/core/lifecycle/lifecycle_manager.gd"

const Bootstrap := preload("res://addons/gamewave_sdk/platform/core/bootstrap.gd")
const RuntimeClient := preload("res://addons/gamewave_sdk/platform/runtime/runtime_client.gd")
const RuntimeProtocol := preload("res://addons/gamewave_sdk/platform/runtime/runtime_protocol.gd")
const ConfigSync := preload("res://addons/gamewave_sdk/platform/core/runtime/game_config_sync.gd")

var _config_sync: PlatformGameConfigSync

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().set_auto_accept_quit(false)
	sdk_config = SDKConfig.from_project()
	var native := Application.read_native_context()
	if native.is_empty():
		native = Application.read_web_host_context()
	if not _is_server_process():
		i18n._receive_language(native.get("language", ""))
	if not native.is_empty() and sdk_config.validate_binding(native, {}).ok:
		var native_url := str(native.get("base_url", ""))
		if native_url.begins_with("https://") or native_url.begins_with("http://127.0.0.1:") or native_url.begins_with("http://localhost:"):
			sdk_config.base_url = native_url.trim_suffix("/")
	var runtime_protocol := RuntimeProtocol.new()
	runtime_protocol.name = "RuntimeProtocol"
	add_child(runtime_protocol)
	if _is_server_process():
		runtime_server = load("res://addons/gamewave_sdk/platform/server/server_runtime.gd").new(runtime_protocol, sdk_config)
		runtime_server.name = "RuntimeServer"
		add_child(runtime_server)
	else:
		runtime_client = RuntimeClient.new(runtime_protocol)
	_config_sync = ConfigSync.new()
	_config_sync.name = "GameConfigSync"
	add_child(_config_sync)
	_config_sync.configure(runtime_protocol, runtime_server)
	configure(sdk_config.base_url, sdk_config.telemetry_base_url)
	_initialize_lifecycle()

func _is_server_process() -> bool:
	if OS.has_feature("dedicated_server"):
		return true
	for arg in OS.get_cmdline_user_args():
		if arg in ["--server", "--headless"]:
			return true
	return false

func configure(url: String, telemetry_url: String = "") -> void:
	if _initializing or _shutdown_started:
		SdkLog.error("platform", "Platform cannot be reconfigured during initialization or shutdown")
		return
	if _login_connection_warmup != null:
		_login_connection_warmup.close()
		_login_connection_warmup = null
	if _lobby_connection_warmup != null:
		_lobby_connection_warmup.close()
		_lobby_connection_warmup = null
	_invalidate_generation()
	if game_config != null:
		game_config.update_scope("", "", -1, false)
		game_config._bind_values(null)
	if is_instance_valid(_config_sync): _config_sync.clear()
	_initialized = null
	_identity_provider = Callable()
	_transport_retry = false
	_authenticated = false
	if is_instance_valid(_playtime):
		_playtime.finish()
		_playtime.queue_free()
		_playtime = null
	if is_instance_valid(game):
		game.close()
	_detach_services()
	if is_instance_valid(online):
		online.close_provider("reconfigure")
	if is_instance_valid(telemetry):
		telemetry.close()
	if is_instance_valid(net_session):
		net_session.close_transport("reconfigure")
	if is_instance_valid(auth):
		auth.close()
	if is_instance_valid(client):
		client.close()
		client.queue_free()
	base_url = url.trim_suffix("/")
	Bootstrap.assemble(self, base_url, telemetry_url)

func configure_online_provider(provider: Variant, take_ownership: bool = false) -> Variant:
	if _shutdown_started:
		return lobby
	if online.provider != provider:
		if online.provider != null and _lobby_connection_warmup != null:
			_lobby_connection_warmup.close()
		_invalidate_generation()
		_cancel_initialization()
		_initialized = null
		_transport_retry = false
		game.cancel_connection()
		_detach_services()
		online.set_provider(provider, take_ownership)
		lobby.set_provider(provider)
		party.set_provider(provider)
		chat.set_provider(provider)
	else:
		online.set_provider(provider, take_ownership)
	return lobby

# Internal host adapter boundary; ordinary games use GameSession or MatchEntry.
func _register_native_gameplay(owner: Node, status: Callable, leave: Callable, priority: int) -> void:
	if is_instance_valid(_config_sync) and priority == 0 and owner.has_signal("on_authenticated") and owner.has_signal("on_ready"):
		_config_sync._bind_gameplay(owner)
	if is_instance_valid(application) and is_instance_valid(application.native_bridge):
		application.native_bridge.register_gameplay(owner, status, leave, priority)
	elif is_instance_valid(application) and priority == 0:
		application.register_web_gameplay(owner, leave)
	if is_instance_valid(application) and priority == 0 and application.has_method("observe_entry_gameplay"):
		application.observe_entry_gameplay(owner)
	if is_instance_valid(_playtime) and priority == 0: _playtime.observe_gameplay(owner)

func _observe_client_lifecycle(owner: Node, previous: String, state: String, reason: String) -> void:
	if is_instance_valid(_playtime): _playtime.observe_gameplay_state(owner, previous, state, reason)
