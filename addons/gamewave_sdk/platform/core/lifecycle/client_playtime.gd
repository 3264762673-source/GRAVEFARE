extends Node

# Internal application-running observation. No multiplayer Session is required.
const EVENT := "gamewave.playtime"
const LIFECYCLE_EVENT := "gamewave.client_lifecycle"
const INTERVAL_MS := 30000
const MAX_GAP_MS := 5000
const CapabilityLaunch := preload("res://addons/gamewave_sdk/platform/contracts/common/capability_launch.gd")
const ENTRY_SOURCES := ["direct", "invite", "party", "unknown"]

## Internal immutable attribution for one client launch and identity incarnation.
class Scope extends RefCounted:
	var owner: String
	var game: String
	var release: String
	var kind: String
	var kind_pending := false
	var entry_source := "unknown"
	func same_binding(other: Scope) -> bool:
		return other != null and owner == other.owner and game == other.game and release == other.release
	func same(other: Scope) -> bool:
		return same_binding(other) and kind == other.kind

var _runtime: Node
var _scope: Scope
var _session := ""
var _sequence := 0
var _pending := 0
var _last := -1
var _running := false
var _closed := false
var _lifecycle_sequence := 0
var _gameplay_owner: WeakRef
var _gameplay_scope: Scope
var _gameplay_entered := false
var _gameplay_terminal := false
var _local_entered := false
var _gameplay_recovery := ""
var _frame_observed := false
var _drawing_target_id := 0
var _drawing_scene_id := 0

func _init(runtime: Node) -> void:
	_runtime = runtime
	process_mode = Node.PROCESS_MODE_ALWAYS
	runtime.events.event_published.connect(_on_runtime_event)
	runtime.telemetry._lifecycle_route_supported = _lifecycle_route_supported

func _process(_delta: float) -> void:
	var now := Time.get_ticks_msec()
	if _last < 0 or now - _last >= 1000:
		sample(now)

func _active_controlled_host() -> bool:
	return _runtime.auth.has_method("has_controlled_host") and _runtime.auth.has_controlled_host() \
		and _runtime.auth._controlled_host.is_active()

# A destination can change while the launch, attribution and duration stay
# the same. Check the current route for new events and again before dispatch.
func _lifecycle_route_supported() -> bool:
	if not is_instance_valid(_runtime) or not is_instance_valid(_runtime.auth): return false
	var bound := _active_controlled_host()
	var controlled := bound or CapabilityLaunch.is_configured()
	var context: Dictionary = _runtime.application._playtime_context() if controlled else _runtime.launch_context
	var source: Variant = context.get("entry_source")
	if controlled and source not in ENTRY_SOURCES: return false
	var telemetry: PlatformTelemetry = _runtime.telemetry
	if _platform() != "web" or telemetry._uses_separate_http(): return true
	var host_provider: Variant = _runtime.auth._controlled_telemetry if bound else null
	if bound and not is_instance_valid(host_provider): return false
	return telemetry._web_lifecycle_source(source, host_provider) in ENTRY_SOURCES

func _read_scope() -> Scope:
	if not is_instance_valid(_runtime) or _runtime._is_server_process() or _runtime._shutdown_started \
			or _runtime._client_replaced or _runtime._client_conflict \
			or (not bool(ProjectSettings.get_setting("platform_sdk/playtime_enabled", true)) \
				and not bool(ProjectSettings.get_setting("platform_sdk/client_lifecycle_enabled", true))):
		return null
	var context: Dictionary = _runtime.launch_context
	var options: Dictionary = _runtime._game_options
	var client: PlatformClient = _runtime.client
	var telemetry: PlatformTelemetry = _runtime.telemetry
	if not is_instance_valid(client) or not is_instance_valid(telemetry):
		return null
	var controlled := CapabilityLaunch.is_configured() or _active_controlled_host()
	if controlled:
		var metadata: Dictionary = _runtime.application._playtime_context()
		if metadata.get("game_id", "") != _runtime.sdk_config.game_id \
				or metadata.get("release_id", "") != _first_text("release_id", context, options, "") \
				or metadata.get("channel", "") not in ["public", "testing"] \
				or metadata.get("runtime_kind", "") not in ["local", "client_only", "match", "world"]:
			return null
		context = context.merged(metadata, true)
	if str(context.get("channel", options.get("channel", "public"))) != "public":
		return null
	if client.identity_access_token.is_empty() and not client.has_realtime_auth() and not controlled:
		return null
	# Single-player hosts can supply an account identity without exchanging a
	# multiplayer session. Configure only the existing independent collector.
	if not telemetry._supports_separate_batch_provider() and not client.identity_access_token.is_empty() \
			and not client.telemetry_base_url.is_empty() and client.telemetry_base_url != client.base_url:
		telemetry.configure_separate_http({"host_url": client.telemetry_base_url})
	if not telemetry._routes_separately(EVENT) and not telemetry._routes_separately(LIFECYCLE_EVENT):
		return null
	var scope := Scope.new()
	scope.owner = telemetry._playtime_owner()
	scope.game = str(_runtime.sdk_config.game_id)
	scope.release = _first_text("release_id", context, options, str(ProjectSettings.get_setting("platform_sdk/release_id", "")))
	scope.kind = _first_text("runtime_kind", context, options, "")
	# Published client-only releases use local execution in the telemetry schema.
	if scope.kind == "client_only": scope.kind = "local"
	var source := _first_text("entry_source", context, options, "unknown")
	if source in ENTRY_SOURCES: scope.entry_source = source
	if scope.kind.is_empty():
		var mode := str(context.get("mode", options.get("mode", _runtime.sdk_config.mode)))
		var assigned := str(options.get("game_session_id", ""))
		if assigned.is_empty(): assigned = str(context.get("game_session_id", ""))
		if mode in ["single", "local"]: scope.kind = "local"
		elif assigned.begins_with("world:") or (assigned.is_empty() and str(options.get("entry_mode", "")) == "session"): scope.kind = "world"
		else:
			scope.kind = "match"
			scope.kind_pending = assigned.is_empty() and str(options.get("entry_mode", "")).is_empty() and not _gameplay_entered
	if scope.owner.is_empty() or scope.game.is_empty() or scope.release.is_empty() or _platform().is_empty() or scope.kind not in ["local", "world", "match"]:
		return null
	return scope

func _first_text(key: String, context: Dictionary, options: Dictionary, fallback: String) -> String:
	for source: Dictionary in [context, options]:
		var value: Variant = source.get(key)
		if value is String and not value.is_empty(): return value
	return fallback

func sample(now: int = -1) -> void:
	if _closed:
		return
	if now < 0: now = Time.get_ticks_msec()
	var next := _read_scope()
	var foreground: bool = next != null and not _runtime.is_background and not get_tree().paused
	var duration_enabled: bool = next != null and bool(ProjectSettings.get_setting("platform_sdk/playtime_enabled", true)) \
		and _runtime.telemetry._routes_separately(EVENT)
	var running: bool = foreground and duration_enabled
	if not duration_enabled:
		_pending = 0
		_running = false
	var same := _scope != null and (_scope.same(next) or (_scope.kind_pending and _scope.same_binding(next)))
	# An inferred pre-entry kind is not a second launch. Retain its ID, counters
	# and elapsed tail when initialization publishes the definitive kind.
	if same and _scope.kind_pending: _scope = next
	# Changed identity never contributes even a partial old-account tail.
	if _scope != null and not same:
		_stop_frame_watch()
		if next != null and _scope.owner == next.owner:
			_flush("stopped", now)
		_scope = null
		_pending = 0
		_running = false
	if next != null and _scope == null:
		_scope = next
		_session = Crypto.new().generate_random_bytes(16).hex_encode()
		_sequence = 0
		_lifecycle_sequence = 0
		_local_entered = false
		_frame_observed = false
		_last = now
		_emit_lifecycle("started", "")
	if _scope != null and _scope.kind == "local" and foreground and not _local_entered:
		_local_entered = true
		_emit_lifecycle("entered", "client_running")
	var gap := now - _last
	if same and _running and gap > 0 and gap <= MAX_GAP_MS:
		_pending += gap
	_last = now
	if same and _running and not running:
		_flush("suspended", now)
	elif _pending >= INTERVAL_MS:
		_flush("interval", now)
	_running = running

# One current gameplay owner; late callbacks from a retired session are ignored.
func observe_gameplay(owner: Node) -> void:
	if not is_instance_valid(owner): return
	if _gameplay_owner != null and _gameplay_owner.get_ref() == owner: return
	if _scope == null or _scope.kind != "local": _stop_frame_watch()
	else: _drawing_target_id = 0
	_gameplay_owner = weakref(owner)
	_gameplay_scope = null
	_gameplay_entered = false
	_gameplay_terminal = false
	_gameplay_recovery = ""

func observe_gameplay_state(owner: Node, _previous: String, state: String, reason: String) -> void:
	if _closed or _gameplay_owner == null or _gameplay_owner.get_ref() != owner or _gameplay_terminal: return
	if state != "READY": _drawing_target_id = 0
	if state in ["FAILED", "LEAVING", "CLOSED"]: _stop_frame_watch()
	var scope := _read_scope()
	if scope == null: return
	# JOIN_REQUEST precedes managed entry options. Keep its credential binding,
	# but allow the inferred runtime kind to resolve until the first READY.
	if _gameplay_scope != null and (not _gameplay_scope.same_binding(scope) \
			or (_gameplay_entered and not _gameplay_scope.same(scope))): return
	_gameplay_scope = scope
	match state:
		"READY":
			if not _gameplay_entered:
				_gameplay_entered = true
				if scope.kind != "local": record_lifecycle("entered", "gameplay_ready")
				else: sample()
			elif _gameplay_recovery == "network": record_lifecycle("reconnected", "")
			elif _gameplay_recovery == "transfer": record_lifecycle("transfer_completed", "")
			_gameplay_recovery = ""
		"SUSPENDED":
			if _gameplay_entered:
				_gameplay_recovery = reason if reason in ["network", "transfer"] else ""
				if reason == "network": record_lifecycle("reconnecting", "")
				elif reason == "transfer": record_lifecycle("transfer_started", "")
		"FAILED":
			_gameplay_terminal = true
			record_lifecycle("kicked" if reason == "CLIENT_REPLACED" else ("disconnected" if _gameplay_entered else "entry_failed"), reason)
		"LEAVING", "CLOSED":
			_gameplay_terminal = true
			record_lifecycle("left", "voluntary" if state == "LEAVING" else "closed")

func record_lifecycle(action: String, reason: String = "") -> void:
	if _closed or _read_scope() == null: return
	sample()
	if _scope != null: _emit_lifecycle(action, reason)

func _emit_lifecycle(action: String, reason: String) -> void:
	if _scope == null or not bool(ProjectSettings.get_setting("platform_sdk/client_lifecycle_enabled", true)) \
			or not _runtime.telemetry._routes_separately(LIFECYCLE_EVENT) \
			or not _runtime.telemetry.is_event_name_allowed(LIFECYCLE_EVENT) or not _lifecycle_route_supported(): return
	# Bound lifecycle bursts independently of duration reporting. No free-form
	# messages, invitation codes, credentials or remote account IDs are copied.
	if _lifecycle_sequence >= 4096: return
	if action == "entered" and not _frame_observed and DisplayServer.get_name() != "headless" \
			and not RenderingServer.frame_pre_draw.is_connected(_before_draw):
		RenderingServer.frame_pre_draw.connect(_before_draw)
	if not RegEx.create_from_string("^[A-Za-z0-9_.:-]{0,64}$").search(reason): reason = "other"
	_lifecycle_sequence += 1
	_runtime.telemetry.submit({
		"event_name": LIFECYCLE_EVENT, "event_id": "%s:life:%d" % [_session, _lifecycle_sequence],
		"timestamp_ms": int(Time.get_unix_time_from_system() * 1000.0),
		"monotonic_ms": Time.get_ticks_msec(), "game_id": _scope.game,
		"release_id": _scope.release, "session_id": "",
		"payload": {"play_session_id": _session, "sequence": _lifecycle_sequence,
			"action": action, "runtime_kind": _scope.kind, "platform": _platform(),
			"entry_source": _scope.entry_source, "reason": reason},
	})

# One constant-time probe per draw until the first eligible frame. No timers,
# scene scans, synthetic input, waits, or synchronous network/flush operations.
func _draw_target() -> Node:
	if _closed or _scope == null or _frame_observed or not is_inside_tree() \
			or not is_instance_valid(_runtime) or _runtime.is_background or get_tree().paused \
			or get_viewport().is_input_disabled() or not get_window().can_draw() \
			or (not OS.has_feature("web") and not get_window().has_focus()):
		return null
	var scene := get_tree().current_scene
	if not is_instance_valid(scene) or not scene.is_node_ready() or scene.is_queued_for_deletion():
		return null
	if _scope.kind == "local" and _gameplay_owner == null:
		return scene if _local_entered else null
	if not _gameplay_entered or _gameplay_terminal or not _scope.same(_gameplay_scope):
		return null
	var owner: Node = _gameplay_owner.get_ref()
	if not is_instance_valid(owner) or not owner.has_method("_playable_frame_target"):
		return null
	return owner._playable_frame_target()

func _before_draw() -> void:
	_drawing_target_id = 0
	var target := _draw_target()
	if target == null: return
	_drawing_target_id = target.get_instance_id()
	_drawing_scene_id = get_tree().current_scene.get_instance_id()
	if not RenderingServer.frame_post_draw.is_connected(_after_draw):
		RenderingServer.frame_post_draw.connect(_after_draw, CONNECT_ONE_SHOT)

func _after_draw() -> void:
	var id := _drawing_target_id
	_drawing_target_id = 0
	if id == 0: return
	var target := _draw_target()
	if target == null or target.get_instance_id() != id or get_tree().current_scene.get_instance_id() != _drawing_scene_id:
		return
	# Visibility may have changed since the last periodic browser sample.
	if OS.has_feature("web") and _runtime.application.web_visibility().hidden: return
	_stop_frame_watch()
	if not _scope.same(_read_scope()): return
	# Consume the observation even if the bounded queue drops it. A later
	# reconnect or map transfer cannot stand in for the original first frame.
	_frame_observed = true
	_emit_lifecycle("first_playable_frame", "local_scene_drawn_estimate" if _scope.kind == "local" else "ready_input_drawn")

func _stop_frame_watch() -> void:
	_drawing_target_id = 0
	if RenderingServer.frame_pre_draw.is_connected(_before_draw):
		RenderingServer.frame_pre_draw.disconnect(_before_draw)
	if RenderingServer.frame_post_draw.is_connected(_after_draw):
		RenderingServer.frame_post_draw.disconnect(_after_draw)

func _on_runtime_event(event: Dictionary) -> void:
	match str(event.get("type", "")):
		"app_background":
			_drawing_target_id = 0
			record_lifecycle("background")
		"app_foreground": record_lifecycle("foreground")
		"app_exit_requested":
			_stop_frame_watch()
			record_lifecycle("left", "exit_requested")

func _flush(reason: String, now: int) -> void:
	if _scope == null or _pending <= 0:
		return
	_sequence += 1
	var duration := _pending
	_pending = 0
	_runtime.telemetry.submit({
		"event_name": EVENT, "event_id": "%s:%d" % [_session, _sequence],
		"timestamp_ms": int(Time.get_unix_time_from_system() * 1000.0), "monotonic_ms": now,
		"game_id": _scope.game, "release_id": _scope.release, "session_id": "",
		"payload": {
			"play_session_id": _session, "sequence": _sequence, "duration_ms": duration,
			"runtime_kind": _scope.kind, "platform": _platform(),
			"measurement": "client_running", "reason": reason,
		},
	})

func _platform() -> String:
	if OS.has_feature("web"): return "web"
	match OS.get_name():
		"Android": return "android"
		"iOS": return "ios"
		"Windows": return "windows"
		"macOS": return "macos"
		"Linux": return "linux"
		_: return ""

func finish() -> void:
	if _closed: return
	sample()
	_stop_frame_watch()
	_emit_lifecycle("stopped", "")
	_flush("stopped", Time.get_ticks_msec())
	_closed = true
	set_process(false)

func _exit_tree() -> void:
	finish()
