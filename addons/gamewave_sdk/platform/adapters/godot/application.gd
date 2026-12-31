extends Node

const CapabilityLaunch := preload("res://addons/gamewave_sdk/platform/contracts/common/capability_launch.gd")
const CapabilitySession := preload("res://addons/gamewave_sdk/platform/adapters/godot/capability_session.gd")
const HostBinding := preload("res://addons/gamewave_sdk/platform/contracts/common/controlled_host_binding.gd")
const _WebHost := preload("res://addons/gamewave_sdk/platform/adapters/godot/web_host.gd")

const NativeBridge := preload("res://addons/gamewave_sdk/platform/adapters/godot/native_bridge.gd")
const WebBridge := preload("res://addons/gamewave_sdk/platform/adapters/godot/web_bridge.gd")
const WebHostSession := preload("res://addons/gamewave_sdk/platform/adapters/godot/web_host_session.gd")
const EntryFileSink := preload("res://addons/gamewave_sdk/platform/diagnostics/entry_observation_file_sink.gd")
const EntryObservation := preload("res://addons/gamewave_sdk/platform/diagnostics/world_entry_observation.gd")
const DesktopFocus := preload("./desktop_focus.gd")
const WebVisibility := preload("res://addons/gamewave_sdk/platform/adapters/godot/web_visibility.gd")

# Official browser hosts only. Local/custom hosts remain explicit project settings.
const DEFAULT_WEB_ALLOWED_ORIGINS := ["https://api-test.neon-arcade.ai"]

signal lifecycle_event(type: String, properties: Dictionary)
signal web_launch_context_received(context: Dictionary)
signal web_bridge_error(result: SdkDataResult)
var _scene_id := 0
var web_bridge: Node
var native_bridge: Node
var controlled_host: Node
var web_host_session: Node
var _entry_controlled_host: Object
var _entry_file_sink: RefCounted
var _entry_observation: Node
var _entry_native_host: Object
var _runtime: WeakRef
var _gameplay_owners: Array[NativeBridge.GameplayOwner] = []
var _gameplay_generation := 0
var _web_gameplay_owner: WeakRef
var _web_gameplay_leave: Callable
var _gameplay_connection := ""
var _gameplay_connection_revision := 0
# Keep the last host observation across late session binding and scene changes.
var _desktop_focus := DesktopFocus.new() if DesktopFocus.hosted() else null
var _visibility := WebVisibility.new()
var _last_visibility: WebVisibility.Snapshot
var _playtime_visibility: WebVisibility.Snapshot
var _polling_visibility: WebVisibility.Snapshot
var _visibility_elapsed := 0.0

## Internal bounded observation of the gameplay callback already registered by
## GameSession. A terminal observation cannot be rewritten by a late reply.
class WindowDeparture extends RefCounted:
	var source: WeakRef
	var owner: WeakRef
	var leave: Callable
	var gameplay_generation := -1
	var native_source: WeakRef
	var native_generation := -1
	var native_gameplay_generation := -1
	var deadline_msec: int
	var done := false
	var current := true
	var result: SdkResult
	func complete(value: SdkResult) -> void:
		if done: return
		result = value.copy()
		done = true

func _prune_gameplay_owners() -> void:
	for index in range(_gameplay_owners.size() - 1, -1, -1):
		var entry := _gameplay_owners[index]
		var node: Node = entry.owner.get_ref() as Node if entry.owner != null else null
		if not is_instance_valid(node) or node.is_queued_for_deletion():
			_gameplay_owners.remove_at(index)

func _session_gameplay_owner() -> Node:
	if is_instance_valid(native_bridge):
		var selected := _window_gameplay()
		return selected.owner.get_ref() as Node if selected != null and selected.owner != null else null
	_prune_gameplay_owners()
	for entry in _gameplay_owners:
		if entry.priority == 0:
			return entry.owner.get_ref() as Node
	if _web_gameplay_owner != null:
		var node: Node = _web_gameplay_owner.get_ref() as Node
		if is_instance_valid(node) and not node.is_queued_for_deletion():
			return node
	return null

func _window_gameplay() -> NativeBridge.GameplayOwner:
	if is_instance_valid(native_bridge): return native_bridge._selected_owner()
	_prune_gameplay_owners()
	var selected: NativeBridge.GameplayOwner = null
	for entry in _gameplay_owners:
		var node: Node = entry.owner.get_ref() as Node if entry.owner != null else null
		if not is_instance_valid(node) or not node.is_inside_tree():
			continue
		if selected == null or entry.priority >= selected.priority:
			selected = entry
	if selected != null:
		return selected
	var fallback := NativeBridge.GameplayOwner.new()
	fallback.owner = _web_gameplay_owner
	fallback.leave = _web_gameplay_leave
	return fallback

func _window_departure_current(departure: WindowDeparture) -> bool:
	if not is_inside_tree() or departure.source.get_ref() != self: return false
	if departure.native_source != null:
		# Normal GameSession leave queues its owner for deletion before returning.
		# Registration identity survives that retirement; selecting again would
		# prune the successful owner and misclassify it as a replacement.
		return is_instance_valid(native_bridge) and departure.native_source.get_ref() == native_bridge \
			and native_bridge._generation == departure.native_generation \
			and native_bridge._gameplay_generation == departure.native_gameplay_generation
	return not is_instance_valid(native_bridge) and _gameplay_generation == departure.gameplay_generation

func _capture_window_departure(deadline_msec: int) -> WindowDeparture:
	var departure := WindowDeparture.new()
	departure.source = weakref(self)
	departure.deadline_msec = deadline_msec
	departure.gameplay_generation = _gameplay_generation
	var selected := _window_gameplay()
	if selected != null:
		departure.owner = selected.owner
		departure.leave = selected.leave
	if is_instance_valid(native_bridge):
		departure.native_source = weakref(native_bridge)
		departure.native_generation = native_bridge._generation
		departure.native_gameplay_generation = native_bridge._gameplay_generation
	return departure

func _prepare_window_departure(deadline_msec: int, captured: WindowDeparture = null) -> WindowDeparture:
	var departure := captured if captured != null else _capture_window_departure(deadline_msec)
	# Capture precedes exit observers, which may synchronously replace gameplay.
	departure.current = _window_departure_current(departure)
	if not departure.current:
		departure.complete(SdkResult.new(409, SdkError.new("CONNECTION_CANCELLED", "The gameplay owner changed before window departure")))
		return departure
	var owner: Node = departure.owner.get_ref() as Node if departure.owner != null else null
	if not is_instance_valid(owner) or not owner.is_inside_tree():
		departure.complete(SdkResult.new())
		return departure
	if not departure.leave.is_valid() or Time.get_ticks_msec() >= departure.deadline_msec:
		departure.complete(SdkResult.new(504, SdkError.new("OUTCOME_UNKNOWN", "Window departure is unavailable or its deadline elapsed")))
		return departure
	_observe_window_departure(departure)
	while not departure.done and is_inside_tree() and _window_departure_current(departure) and Time.get_ticks_msec() < departure.deadline_msec:
		await get_tree().process_frame
	departure.current = _window_departure_current(departure)
	if not departure.current:
		departure.complete(SdkResult.new(409, SdkError.new("CONNECTION_CANCELLED", "The gameplay owner changed during window departure")))
	elif not departure.done:
		departure.complete(SdkResult.new(504, SdkError.new("OUTCOME_UNKNOWN", "Gameplay departure exceeded the window exit deadline")))
	return departure

func _observe_window_departure(departure: WindowDeparture) -> void:
	var result: Variant = await departure.leave.call()
	if departure.done: return
	departure.current = _window_departure_current(departure)
	if not departure.current:
		departure.complete(SdkResult.new(409, SdkError.new("CONNECTION_CANCELLED", "The gameplay owner changed during window departure")))
	elif Time.get_ticks_msec() >= departure.deadline_msec:
		departure.complete(SdkResult.new(504, SdkError.new("OUTCOME_UNKNOWN", "Gameplay departure exceeded the window exit deadline")))
	elif result is SdkResult:
		departure.complete(result)
	else:
		departure.complete(SdkResult.new(502, SdkError.new("OUTCOME_UNKNOWN", "Gameplay departure returned an invalid result")))

# The draw callbacks still have to verify scene, input and rendering eligibility.
func _draw_focused(window: Window, forwarded_input := false) -> bool:
	# A bound input getter may substitute for window focus only without an
	# application snapshot. It cannot override an explicit focus loss or pause.
	if _desktop_focus != null: return _desktop_focus.foreground()
	return OS.has_feature("web") or (window != null and window.has_focus()) or forwarded_input

## Internal visibility snapshot, including events recorded between engine frames.
func web_visibility() -> WebVisibility.Snapshot:
	return _visibility.read()

# Reports between lifecycle polls need their own up-to-date evidence.
# During a background callback reuse the exact observation that triggered it.
func _playtime_cutoff() -> int:
	var current := _polling_visibility if _polling_visibility != null else web_visibility()
	var cutoff := _playtime_visibility.observed_ms if _playtime_interrupted(current) else -1
	_playtime_visibility = current
	return cutoff

func _playtime_interrupted(current: WebVisibility.Snapshot) -> bool:
	return _playtime_visibility != null and (_playtime_visibility.hidden \
		or (not current.hidden and _playtime_visibility.interrupted_by(current)))

func _playtime_frame_visible() -> bool:
	_playtime_visibility = web_visibility()
	return not _playtime_visibility.hidden

func _process(delta: float) -> void:
	_visibility_elapsed += delta
	if not OS.has_feature("web") or _visibility_elapsed < 0.25: return
	_visibility_elapsed = 0.0
	var current := web_visibility()
	var transitioned := _last_visibility != null and (_last_visibility.hidden or _last_visibility.interrupted_by(current))
	if transitioned:
		_polling_visibility = current
		if not _last_visibility.hidden: lifecycle_event.emit("app_background", {})
		if not current.hidden: lifecycle_event.emit("app_foreground", {})
		_polling_visibility = null
	# A first draw or an early check can have evidence the lifecycle poll lacks.
	if transitioned or not _playtime_interrupted(current): _playtime_visibility = current
	_last_visibility = current

func register_gameplay(owner: Node, leave: Callable, priority: int = 0) -> void:
	_prune_gameplay_owners()
	_gameplay_generation += 1
	for index in range(_gameplay_owners.size() - 1, -1, -1):
		if _gameplay_owners[index].priority == priority or _gameplay_owners[index].owner.get_ref() == owner:
			_gameplay_owners.remove_at(index)
	if is_instance_valid(owner):
		var entry := NativeBridge.GameplayOwner.new()
		entry.owner = weakref(owner)
		entry.leave = leave
		entry.priority = priority
		_gameplay_owners.append(entry)
	if priority == 0:
		if _web_gameplay_owner == null or _web_gameplay_owner.get_ref() != owner:
			_gameplay_connection = ""
		_web_gameplay_owner = weakref(owner) if is_instance_valid(owner) else null
		_web_gameplay_leave = leave
		if is_instance_valid(web_bridge): web_bridge.bind_update_departure(owner, leave)

func unregister_gameplay(owner: Node) -> void:
	if is_instance_valid(native_bridge): native_bridge.unregister_gameplay(owner)
	_prune_gameplay_owners()
	for index in range(_gameplay_owners.size() - 1, -1, -1):
		if _gameplay_owners[index].owner.get_ref() == owner:
			_gameplay_owners.remove_at(index)
	if _web_gameplay_owner != null and _web_gameplay_owner.get_ref() == owner:
		_web_gameplay_owner = null
		_web_gameplay_leave = Callable()

func register_web_gameplay(owner: Node, leave: Callable) -> void:
	register_gameplay(owner, leave, 0)

# The Host observes the active GameSession independently of analytics eligibility.
# Never promote a first-entry failure (except an explicit host-driven world_rejoin),
# a control socket loss or a map transfer to a disconnect.
func observe_gameplay_connection(owner: Node, state: String, reason: String) -> void:
	if _web_gameplay_owner == null or _web_gameplay_owner.get_ref() != owner: return
	# Closing a failed session for re-entry must keep its disconnect visible.
	# A custom integration can return to the lobby and reuse the same owner.
	if _gameplay_connection == "disconnected" and state != "IDLE": return
	if _gameplay_connection == "left" and state != "READY": return
	var value := ""
	match state:
		"READY": value = "connected"
		"SUSPENDED":
			if reason == "network": value = "reconnecting"
		"FAILED": value = "disconnected"
		"LEAVING", "CLOSED", "IDLE": value = "left"
	if value.is_empty() or value == _gameplay_connection: return
	var host_rejoin := false
	var current_runtime: Node = _runtime.get_ref() if _runtime != null else null
	if is_instance_valid(current_runtime):
		var raw_rejoin: Variant = current_runtime.launch_context.get("world_rejoin", false)
		host_rejoin = raw_rejoin is bool and raw_rejoin
	if _gameplay_connection.is_empty() and value != "connected" and not (host_rejoin and value == "disconnected"): return
	_gameplay_connection = value
	# While the bridge enters the tree, the same state can recur. Only the
	# newest observation of this registration may resume and publish.
	_gameplay_connection_revision += 1
	var revision := _gameplay_connection_revision
	var registration := _web_gameplay_owner
	var bridge := await GameWave.host_bridge()
	if is_instance_valid(bridge) and is_inside_tree() and registration == _web_gameplay_owner and revision == _gameplay_connection_revision:
		bridge._report_connection(value)

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_last_visibility = web_visibility()
	_playtime_visibility = _last_visibility
	if _last_visibility.hidden: lifecycle_event.emit("app_background", {})
	if get_tree().has_signal("scene_changed"):
		get_tree().connect("scene_changed", _main_scene_ready)
	_setup_web_bridge.call_deferred()
	_main_scene_ready.call_deferred()

func _exit_tree() -> void:
	if _entry_file_sink != null: _entry_file_sink.close()
	if is_instance_valid(_entry_observation): _entry_observation.close()
	if is_instance_valid(_entry_native_host) and _entry_native_host.has_signal("message_received") and _entry_native_host.message_received.is_connected(_on_entry_host_message):
		_entry_native_host.message_received.disconnect(_on_entry_host_message)
	if is_instance_valid(controlled_host): controlled_host.close()
	if is_instance_valid(native_bridge): native_bridge.stop()
	if get_tree().has_signal("scene_changed") and get_tree().is_connected("scene_changed", _main_scene_ready):
		get_tree().disconnect("scene_changed", _main_scene_ready)
	if is_instance_valid(web_bridge) and web_bridge.has_method("stop"):
		web_bridge.stop()

func _setup_web_bridge() -> void:
	if is_instance_valid(native_bridge) or is_instance_valid(web_host_session) or Engine.has_singleton("GameWaveHost") or OS.has_feature("web"): return
	if not is_inside_tree() or is_instance_valid(web_bridge):
		return
	web_bridge = WebBridge.new()
	web_bridge.name = "WebBridge"
	var configured_origins: Variant = ProjectSettings.get_setting("platform_sdk/web_allowed_origins",
		ProjectSettings.get_setting("platform_sdk/web_allowed_origin", DEFAULT_WEB_ALLOWED_ORIGINS))
	if configured_origins is String and str(configured_origins).strip_edges() == "":
		configured_origins = ProjectSettings.get_setting("platform_sdk/web_allowed_origin", "")
	web_bridge.configure({
		"allowed_origins": configured_origins,
		"project_game_id": str(ProjectSettings.get_setting("platform_sdk/game_id", "")),
		"trusted_host_origin": str(ProjectSettings.get_setting("platform_sdk/web_trusted_host_origin", "")),
		"allow_debug_fallback": OS.is_debug_build(),
	})
	web_bridge.launch_context_received.connect(_on_web_launch_context)
	web_bridge.protocol_error.connect(_on_web_bridge_error)
	add_child(web_bridge)
	web_bridge.start()
	if _web_gameplay_owner != null:
		web_bridge.bind_update_departure(_web_gameplay_owner.get_ref(), _web_gameplay_leave)
	if _runtime != null: web_bridge.observe_runtime(_runtime.get_ref())

static func read_native_context() -> Dictionary:
	if CapabilityLaunch.is_configured():
		var launch := CapabilityLaunch.context()
		var selection: Variant = launch.get("world_selection")
		if selection is Dictionary:
			for key: String in ["world_shard_id", "expected_runtime_epoch", "wake_if_dormant", "map_routing", "shard_policy", "network_region_id", "world_rejoin"]:
				if selection.has(key): launch[key] = selection[key]
		return launch
	if CapabilityLaunch.view() != null: return {}
	if not Engine.has_singleton("GameWaveHost"): return {}
	var host: Object = Engine.get_singleton("GameWaveHost")
	var context: Dictionary = host.get_launch_context().duplicate(true)
	if host.has_method("get_protocol") and host.get_protocol() == 2:
		var result := {"source": "native", "game_id": context.get("game_id", ""), "release_id": context.get("client_release_id", ""),
			"channel": context.get("channel", "public"), "runtime_kind": context.get("runtime_kind", ""),
			"language": context.get("language", "")}
		if context.get("environment") is String and not context.environment.strip_edges().is_empty():
			result["environment"] = context.environment.strip_edges().left(64)
		if context.get("app_context") is Dictionary:
			result["app_context"] = context.app_context
		if host.has_method("get_entry_context"):
			result["entry_context"] = host.get_entry_context()
		var binding := HostBinding.read(host)
		var project_game_id := str(ProjectSettings.get_setting("platform_sdk/game_id", "")).strip_edges()
		if not binding.is_empty() and not project_game_id.is_empty() and binding.game_id == project_game_id:
			result["player_id"] = binding.user_id
		return result
	return context

static func read_web_host_context() -> Dictionary:
	if OS.has_feature("web") and CapabilityLaunch.view() != null: return read_native_context()
	return WebHostSession.read_context()

func _detach_host_session() -> void:
	var previous := web_host_session
	web_host_session = null
	if is_instance_valid(previous):
		# Run _exit_tree now, before any pending polling can touch the new runtime.
		if previous.get_parent() == self: remove_child(previous)
		previous.queue_free()

func attach_web_session(runtime: Node) -> void:
	_runtime = weakref(runtime)
	_detach_host_session()
	if CapabilityLaunch.is_unsupported_host(): return
	var managed := CapabilityLaunch.is_configured()
	if not managed and WebHostSession.read_context().get("host_protocol", "") != "gw.host/v2":
		return
	if is_instance_valid(web_bridge):
		web_bridge.stop()
		web_bridge.queue_free()
		web_bridge = null
	if managed:
		web_host_session = CapabilitySession.new()
		add_child(web_host_session)
		web_host_session.configure(runtime)
		observe_entry_host_context(CapabilityLaunch.context())
		return
	web_host_session = WebHostSession.new()
	web_host_session.name = "WebHostSession"
	add_child(web_host_session)
	web_host_session.configure(runtime)
	observe_entry_host_context(WebHostSession.read_context())

func attach_native(runtime: Node, host: Object = null) -> void:
	_runtime = weakref(runtime)
	_detach_host_session()
	if is_instance_valid(native_bridge):
		native_bridge.stop()
		native_bridge.queue_free()
		native_bridge = null
	if is_instance_valid(controlled_host):
		controlled_host.close()
		controlled_host.queue_free()
		controlled_host = null
	if CapabilityLaunch.view() != null:
		if not CapabilityLaunch.is_configured():
			runtime._record_unsupported_host(SdkDataResult.failure("HOST_ABI_INVALID", CapabilityLaunch.unsupported_host_message(), 400))
		return
	if is_instance_valid(web_bridge): web_bridge.observe_runtime(runtime)
	if host == null and Engine.has_singleton("GameWaveHost"): host = Engine.get_singleton("GameWaveHost")
	if host == null: return
	# Protocol 2's controlled bridge deliberately rejects generic send(). Its
	# optional observation uses only the independent private scratch-file sink.
	var observation_host: Object = host if host.has_method("get_protocol") and host.get_protocol() == 1 else null
	if _entry_native_host != observation_host and is_instance_valid(_entry_native_host):
		if _entry_native_host.has_signal("message_received") and _entry_native_host.message_received.is_connected(_on_entry_host_message):
			_entry_native_host.message_received.disconnect(_on_entry_host_message)
		if is_instance_valid(_entry_observation):
			_entry_observation.close()
			_entry_observation.queue_free()
			_entry_observation = null
	_entry_native_host = observation_host
	if is_instance_valid(observation_host):
		if observation_host.has_signal("message_received") and not observation_host.message_received.is_connected(_on_entry_host_message):
			observation_host.message_received.connect(_on_entry_host_message)
		var entry_context: Variant = observation_host.get_launch_context().get("entry_observation") if observation_host.has_method("get_launch_context") else null
		_configure_entry_observation(entry_context)
	if is_instance_valid(web_bridge):
		web_bridge.stop()
		web_bridge.queue_free()
		web_bridge = null
	if host.has_method("get_protocol") and host.get_protocol() == 2:
		_entry_controlled_host = host
		_try_entry_file_observation()
		controlled_host = preload("res://addons/gamewave_sdk/platform/adapters/godot/controlled_profile_transport.gd").new(host, runtime.get_node_or_null(^"PreviewGate"))
		add_child(controlled_host)
		var context: Dictionary = controlled_host.binding()
		if context.is_empty() or not runtime.sdk_config.validate_binding({"game_id": context.get("game_id", ""), "release_id": context.get("client_release_id", "")}, {}).ok:
			controlled_host.close()
		runtime.client.base_url = controlled_host.BASE_URL
		runtime.client.set_transport(controlled_host)
		const ControlledTelemetry := preload("res://addons/gamewave_sdk/platform/adapters/godot/controlled_telemetry_provider.gd")
		runtime.auth.bind_controlled_host(controlled_host, ControlledTelemetry.new(controlled_host) if ControlledTelemetry.supported(controlled_host) else null)
		if runtime.auth.player_identity != null:
			runtime.launch_context["player_id"] = runtime.auth.player_identity.player_id
			var bound_host := controlled_host
			bound_host.closed.connect(func() -> void:
				var current_runtime: Node = _runtime.get_ref() if _runtime != null else null
				if is_instance_valid(current_runtime) and is_instance_valid(bound_host) and controlled_host == bound_host:
					current_runtime.launch_context.erase("player_id"))
		else:
			runtime.launch_context.erase("player_id")
		if not controlled_host.has_player_data():
			runtime.configure_online_provider(preload("res://addons/gamewave_sdk/platform/adapters/godot/controlled_world_provider.gd").new(controlled_host, runtime.client), true)
		return
	native_bridge = NativeBridge.new()
	native_bridge.name = "NativeBridge"
	add_child(native_bridge)
	native_bridge.configure(runtime, host)

func _on_web_launch_context(context: Dictionary) -> void:
	var safe_context := context.duplicate(true)
	i18n._receive_language(safe_context.get("language", ""))
	web_launch_context_received.emit(safe_context)

func _on_web_bridge_error(result: SdkDataResult) -> void:
	var safe_result := result.copy()
	web_bridge_error.emit(safe_result.copy())

## Lifecycle calls this after initialization. The bridge sends gamewave:ready or
## a redacted gamewave:error, then removes its message listener.
func complete_web_initialization(result: SdkDataResult) -> SdkDataResult:
	if is_instance_valid(web_bridge):
		return web_bridge.complete_initialization(result)
	return result

func _main_scene_ready() -> void:
	if not is_inside_tree():
		return
	var scene := get_tree().current_scene
	if scene != null and scene.get_instance_id() != _scene_id:
		_scene_id = scene.get_instance_id()
		lifecycle_event.emit("main_scene_ready", {"scene": scene.scene_file_path})

func _notification(what: int) -> void:
	if _desktop_focus != null: _desktop_focus.observe(what)
	match what:
		NOTIFICATION_WM_CLOSE_REQUEST:
			lifecycle_event.emit("app_exit_requested", {})
		NOTIFICATION_APPLICATION_FOCUS_IN:
			lifecycle_event.emit("app_focus_in", {})
		NOTIFICATION_APPLICATION_FOCUS_OUT:
			lifecycle_event.emit("app_focus_out", {})
		NOTIFICATION_APPLICATION_PAUSED:
			lifecycle_event.emit("app_background", {})
		NOTIFICATION_APPLICATION_RESUMED:
			lifecycle_event.emit("app_foreground", {})
		NOTIFICATION_CRASH:
			lifecycle_event.emit("app_crash_imminent", {})

static func read_launch_context() -> Dictionary:
	var native := read_native_context()
	if not native.is_empty(): return native
	var web := read_web_host_context()
	if not web.is_empty(): return web
	var context := {
		"source": "direct",
		"game_id": "",
		"mode": str(ProjectSettings.get_setting("platform_sdk/mode", "multiplayer")),
		"region": "local",
		"launch_token": "",
	}
	# Command-line identity is a local debug fallback, never a release credential source.
	if not OS.is_debug_build():
		return context
	for argument in OS.get_cmdline_args():
		if argument.begins_with("--platform-source="):
			context["source"] = argument.trim_prefix("--platform-source=")
		elif argument.begins_with("--platform-game-id="):
			context["game_id"] = argument.trim_prefix("--platform-game-id=")
		elif argument.begins_with("--platform-mode="):
			context["mode"] = argument.trim_prefix("--platform-mode=")
		elif argument.begins_with("--platform-region="):
			context["region"] = argument.trim_prefix("--platform-region=")
		elif argument.begins_with("--platform-launch-token="):
			context["launch_token"] = argument.trim_prefix("--platform-launch-token=")
	return context

# Optional external-Player observation metadata. The fixed identity API stays
# unchanged; older Players simply do not offer duration collection.
func _playtime_context() -> Dictionary:
	if CapabilityLaunch.is_configured():
		var launch := CapabilityLaunch.context()
		var metadata: Variant = launch.get("playtime_context", {})
		var context: Dictionary = launch.merged(metadata, true) if metadata is Dictionary else launch
		var lifecycle: Variant = launch.get("lifecycle_context")
		if lifecycle is Dictionary and lifecycle.get("client_biz_events") == true:
			context["client_biz_events"] = true
		if lifecycle is Dictionary and lifecycle.get("entry_source") in ["direct", "invite", "party", "unknown"]:
			context["entry_source"] = lifecycle.entry_source
			context["effective_playtime"] = lifecycle.get("effective_playtime") == true
			context["client_runtime_events"] = lifecycle.get("client_runtime_events") == true
			context["gameload_status"] = lifecycle.get("gameload_status") == true
			context["loading_heartbeat"] = lifecycle.get("loading_heartbeat") == true
		return context
	if not is_instance_valid(controlled_host):
		return {}
	var host: Object = controlled_host._host
	if not is_instance_valid(host) or not host.has_method("get_playtime_context"):
		return {}
	var context: Variant = host.get_playtime_context()
	if not context is Dictionary: return {}
	context = context.duplicate(true)
	if host.has_method("get_lifecycle_context"):
		var lifecycle: Variant = host.get_lifecycle_context()
		if lifecycle is Dictionary and lifecycle.get("client_biz_events") == true:
			context["client_biz_events"] = true
		if lifecycle is Dictionary and lifecycle.get("entry_source") in ["direct", "invite", "party", "unknown"]:
			context["entry_source"] = lifecycle.entry_source
			context["effective_playtime"] = lifecycle.get("effective_playtime") == true
			context["client_runtime_events"] = lifecycle.get("client_runtime_events") == true
			context["gameload_status"] = lifecycle.get("gameload_status") == true
			context["loading_heartbeat"] = lifecycle.get("loading_heartbeat") == true
	return context

## Optional host observation is separate from identity and game protocol.
func observe_entry_host_context(context: Dictionary) -> void:
	var raw: Variant = context.get("entry_observation")
	if raw == null and OS.has_feature("web") and CapabilityLaunch.view() == null:
		raw = _WebHost.call_json("entry.observation.context", {})
	_configure_entry_observation(raw)

func observe_entry_gameplay(owner: Node) -> void:
	if not is_instance_valid(_entry_observation):
		if CapabilityLaunch.view() != null:
			if CapabilityLaunch.is_configured():
				observe_entry_host_context(CapabilityLaunch.context())
		elif is_instance_valid(_entry_native_host) and _entry_native_host.has_method("get_launch_context"):
			_configure_entry_observation(_entry_native_host.get_launch_context().get("entry_observation"))
		elif is_instance_valid(_entry_controlled_host):
			_try_entry_file_observation()
		elif OS.has_feature("web"):
			observe_entry_host_context({})
	if is_instance_valid(_entry_observation): _entry_observation.observe_gameplay(owner)

func _on_entry_host_message(message: Dictionary) -> void:
	if message.get("type") != "entry_observation_context" or message.get("version") != 1: return
	_configure_entry_observation(message.get("payload"))

func _configure_entry_observation(raw: Variant) -> void:
	if not raw is Dictionary or raw.get("enabled") != true: return
	var runtime: Node = _runtime.get_ref() if _runtime != null else null
	if not is_instance_valid(runtime): return
	if is_instance_valid(_entry_observation):
		# Context replay cannot reset ownership or once-only observations. A new
		# root needs a distinct host generation and a new observation instance.
		var current: Variant = _entry_observation.get("_context")
		if current != null and raw.get("client_generation") == current.generation:
			return
	var observer := EntryObservation.new()
	if not observer.configure(runtime, raw, _send_entry_observation):
		observer.free()
		return
	if is_instance_valid(_entry_observation):
		_entry_observation.close()
		_entry_observation.queue_free()
	_entry_observation = observer
	add_child(observer)
	if is_instance_valid(native_bridge):
		var selected: Variant = native_bridge._selected_owner()
		if selected != null: observer.observe_gameplay(selected.owner.get_ref())
	elif _web_gameplay_owner != null:
		observer.observe_gameplay(_web_gameplay_owner.get_ref())

func _send_entry_observation(packet: Dictionary) -> void:
	if CapabilityLaunch.view() != null:
		if CapabilityLaunch.is_configured() and is_instance_valid(web_host_session): web_host_session.notify("entry.observation", packet)
		return
	if is_instance_valid(_entry_native_host) and _entry_native_host.has_method("get_protocol") and _entry_native_host.get_protocol() == 1 and _entry_native_host.has_method("send"):
		_entry_native_host.send({"type": "entry_observation_signal", "version": 1, "payload": packet})
	elif OS.has_feature("web"):
		# Bounded host data only; no source evaluation or browser object access.
		_WebHost.call_json("entry.observation.signal", packet)
	elif _entry_file_sink != null:
		_entry_file_sink.submit(packet)

func _try_entry_file_observation() -> void:
	if not is_instance_valid(_entry_controlled_host) or not _entry_controlled_host.has_method("get_protocol") or _entry_controlled_host.get_protocol() != 2:
		return
	if _entry_file_sink != null or is_instance_valid(_entry_observation): return
	var encoded := OS.get_environment("GAMEWAVE_ENTRY_OBSERVATION_CONTEXT")
	var path := OS.get_environment("GAMEWAVE_ENTRY_OBSERVATION_PATH")
	if encoded.is_empty() or encoded.to_utf8_buffer().size() > 4096 or path.is_empty(): return
	var raw: Variant = JSON.parse_string(encoded)
	var runtime: Node = _runtime.get_ref() if _runtime != null else null
	if not is_instance_valid(runtime): return
	var release: Variant = runtime.launch_context.get("release_id", runtime.launch_context.get("client_release_id", ""))
	if not release is String or EntryObservation.Context.decode(raw, str(runtime.sdk_config.game_id), release) == null: return
	var sink := EntryFileSink.new()
	if not sink.configure(path): return
	_entry_file_sink = sink
	_configure_entry_observation(raw)
	if not is_instance_valid(_entry_observation):
		sink.close()
		_entry_file_sink = null
