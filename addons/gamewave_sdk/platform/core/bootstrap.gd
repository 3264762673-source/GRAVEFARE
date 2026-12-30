extends RefCounted

const Client := preload("res://addons/gamewave_sdk/platform/protocol/clients/http_client.gd")
const Auth := preload("res://addons/gamewave_sdk/platform/services/auth/auth_service.gd")
const Connection := preload("res://addons/gamewave_sdk/platform/services/connection/connection_service.gd")
const Lobby := preload("res://addons/gamewave_sdk/platform/services/lobby/lobby_service.gd")
const Party := preload("res://addons/gamewave_sdk/platform/services/party/party_service.gd")
const Chat := preload("res://addons/gamewave_sdk/platform/services/chat/chat_service.gd")
const Session := preload("res://addons/gamewave_sdk/platform/services/session/session_service.gd")
const Launch := preload("res://addons/gamewave_sdk/platform/services/launch/launch_service.gd")
const Asset := preload("res://addons/gamewave_sdk/platform/services/asset/asset_service.gd")
const Matchmaking := preload("res://addons/gamewave_sdk/platform/services/matchmaking/matchmaking_service.gd")
const Telemetry := preload("res://addons/gamewave_sdk/platform/services/telemetry/telemetry_service.gd")
const Benchmark := preload("res://addons/gamewave_sdk/platform/services/telemetry/benchmark_service.gd")
const Provider := preload("res://addons/gamewave_sdk/platform/services/lobby/multiplayer_lobby_provider.gd")
const Online := preload("res://addons/gamewave_sdk/platform/core/runtime/online_runtime.gd")
const Game := preload("res://addons/gamewave_sdk/platform/core/lifecycle/game_lifecycle.gd")
const NetSession := preload("res://addons/gamewave_sdk/platform/services/connection/net_session.gd")
const Application := preload("res://addons/gamewave_sdk/platform/adapters/godot/application.gd")
const LoginConnectionWarmup := preload("res://addons/gamewave_sdk/platform/adapters/godot/login_connection_warmup.gd")
const HttpDiagnostics := preload("res://addons/gamewave_sdk/platform/diagnostics/http_diagnostics.gd")
const World := preload("res://addons/gamewave_sdk/platform/services/world/world_service.gd")
const PreEntryDiagnostics := preload("res://addons/gamewave_sdk/platform/diagnostics/pre_entry_diagnostics.gd")
const GameConfig := preload("res://addons/gamewave_sdk/platform/services/config/game_config_service.gd")
const ClientPlaytime := preload("res://addons/gamewave_sdk/platform/core/lifecycle/client_playtime.gd")

static func assemble(runtime: Node, url: String, telemetry_url: String = "") -> void:
	runtime.client = Client.new(url)
	runtime.add_child(runtime.client)
	runtime.client.control_command_finished.connect(runtime._on_client_ownership_result)
	var launch := preload("res://addons/gamewave_sdk/platform/contracts/common/capability_launch.gd").context()
	runtime.client.set_telemetry_base_url(str(launch.get("telemetry_base_url", telemetry_url)))
	runtime.telemetry = Telemetry.new(runtime.client)
	if not runtime._is_server_process():
		# Fresh ordinary client telemetry drains at the first safe opportunity.
		# Keep startup, pressure, retry and shutdown protections independent.
		runtime.telemetry.configure({
			"immediate_upload_enabled": true,
			"unbounded_batch_target_enabled": true,
			"unmetered_upload_enabled": true,
			"background_encoding_enabled": true,
			"background_upload_enabled": true,
			"deferred_admission_enabled": true,
			"count_limited_admission_enabled": true,
		})
		# Errors can precede the deferred app_started event. Capture the bound
		# game ID now so a native host can validate the whole batch.
		if not runtime.sdk_config.game_id.is_empty():
			runtime.telemetry.set_context({"game_id": runtime.sdk_config.game_id})
		runtime.telemetry.start_client_error_capture(runtime)
	runtime.client.entry_telemetry = weakref(runtime.telemetry)
	if preload("res://addons/gamewave_sdk/platform/contracts/common/capability_launch.gd").is_configured():
		var port := preload("res://addons/gamewave_sdk/platform/transport/http/capability_http_transport.gd").new()
		port.configure(url, str(preload("res://addons/gamewave_sdk/platform/contracts/common/capability_launch.gd").context().get("telemetry_base_url", telemetry_url)))
		runtime.client.add_child(port)
		runtime.client.set_transport(port)
	runtime.auth = Auth.new(runtime.client, runtime.telemetry)
	if runtime.sdk_config.login_connection_warmup and preload("res://addons/gamewave_sdk/platform/contracts/common/capability_launch.gd").view() == null and OS.has_feature("web") and not runtime._is_server_process():
		runtime._login_connection_warmup = LoginConnectionWarmup.new(url, HttpDiagnostics.is_enabled())
	if not runtime.sdk_config.lobby_gateway_base_url.is_empty() and preload("res://addons/gamewave_sdk/platform/contracts/common/capability_launch.gd").view() == null and OS.has_feature("web") and not runtime._is_server_process():
		runtime._lobby_connection_warmup = LoginConnectionWarmup.new(runtime.sdk_config.lobby_gateway_base_url, HttpDiagnostics.is_enabled(), true)
		runtime.client._lobby_gateway_base_url = runtime._lobby_connection_warmup.select_lobby_base_url
		runtime.client._lobby_gateway_retire = runtime._lobby_connection_warmup.close
	var auth_ref := weakref(runtime.auth)
	runtime.client.pre_entry_diagnostics = PreEntryDiagnostics.new(runtime.telemetry, func() -> String:
		var owner: RefCounted = auth_ref.get_ref()
		return owner.realtime_session_id if owner != null else "", runtime.get_tree())
	runtime.events.event_published.connect(runtime.client.pre_entry_diagnostics.observe_event)
	runtime.client.realtime_auth_recovery = runtime._recover_realtime_auth
	runtime.client.realtime_auth_generation = func() -> int: return runtime.auth.generation
	runtime.client.telemetry_identity_generation = func() -> String:
		# Account observations survive initial control authentication and renewal.
		# Host-supplied sessions still fence replacement credentials by Auth generation.
		if not runtime.client.identity_access_token.is_empty() and not runtime.auth.realtime_token_host_supplied:
			return "account:%d" % runtime.identity_generation
		return "session:%d:%d" % [runtime.identity_generation, runtime.auth.generation]
	runtime.client._initial_socket_ticket_provider = runtime.auth._take_initial_socket_ticket
	runtime.game_config = GameConfig.new(runtime.client, runtime.auth)
	runtime.game_config.changed.connect(runtime._on_console_access_changed)
	if is_instance_valid(runtime._config_sync): runtime.game_config._bind_values(runtime._config_sync)
	runtime.connection = Connection.new(runtime.client, runtime.auth)
	runtime.lobby = Lobby.new()
	runtime.party = Party.new()
	runtime.chat = Chat.new()
	runtime.session = Session.new(runtime.client)
	runtime.world = World.new()
	runtime.launch = Launch.new()
	runtime.asset = Asset.new()
	runtime.matchmaking = Matchmaking.new()
	runtime.benchmark = Benchmark.new()
	runtime.online = Online.new()
	runtime.online.server_runtime = runtime.server
	runtime.online.disconnected.connect(runtime._on_lobby_disconnected)
	runtime.online.recovery_required.connect(runtime._on_lobby_disconnected)
	runtime.online.control_diagnostic.connect(runtime._on_control_diagnostic)
	runtime.net_session = NetSession.new()
	runtime.game = Game.new(runtime)
	runtime.game.connection_ready.connect(runtime._on_connection_ready)
	runtime.game.connection_failed.connect(runtime._fail_lifecycle)
	runtime.game.state_changed.connect(runtime._on_game_state_changed)
	runtime.configure_online_provider(Provider.new(runtime.client), true)
	runtime.world.configure(runtime.online)
	runtime.world.left.connect(runtime._on_world_left)
	runtime.telemetry.attach_events(runtime.events)
	# Telemetry asks for a fresh credential when its queue is stuck on 401, so a
	# session whose token expired mid-match renews instead of dropping events.
	runtime.telemetry.auth_required.connect(runtime._on_telemetry_auth_required)
	for service in [runtime.lobby, runtime.party]:
		service.domain_event.connect(runtime._publish_domain_event)
	if not is_instance_valid(runtime.application):
		runtime.application = Application.new()
		runtime.application.lifecycle_event.connect(runtime._on_application_event)
		runtime.add_child(runtime.application)
	if not runtime.application.web_launch_context_received.is_connected(runtime._on_web_launch_context):
		runtime.application.web_launch_context_received.connect(runtime._on_web_launch_context)
	if not runtime.application.web_bridge_error.is_connected(runtime._on_web_bridge_error):
		runtime.application.web_bridge_error.connect(runtime._on_web_bridge_error)

	runtime.application.attach_native(runtime)
	runtime.application.attach_web_session(runtime)
	if not runtime._is_server_process():
		runtime._playtime = ClientPlaytime.new(runtime, runtime._take_pending_play_state())
		runtime._playtime.name = "ClientPlaytime"
		runtime.add_child(runtime._playtime)
