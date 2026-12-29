extends Node

# Internal application-running observation. No multiplayer Session is required.
const Effective := preload("res://addons/gamewave_sdk/platform/core/lifecycle/effective_playtime.gd")
const BizEvents := preload("res://addons/gamewave_sdk/platform/services/telemetry/client_biz_events.gd")
const EVENT := "gamewave.playtime"
const LIFECYCLE_EVENT := "gamewave.client_lifecycle"
const INTERVAL_MS := 30000
const MAX_GAP_MS := 5000
# One block/restore pair across all observations in one engine frame.
const INPUT_HISTORY_PER_FRAME := 2
const CapabilityLaunch := preload("res://addons/gamewave_sdk/platform/contracts/common/capability_launch.gd")
const ENTRY_SOURCES := ["direct", "invite", "party", "unknown"]

# Internal admission marker for one gameplay cycle, independent of queue lifetime.
class Departure extends RefCounted:
	var leaving := false
	var recorded := false
	var submitting := false

# Internal deferred observation with its original departure incarnation.
class DeferredObservation extends RefCounted:
	var event: Dictionary
	var departure: Departure
	var preparation: PlatformTelemetry.TimerPreparation
	func _init(value: Dictionary, cycle: Departure, timer: PlatformTelemetry.TimerPreparation = null) -> void:
		event = value
		departure = cycle
		preparation = timer

# One original launch or draw. Waiting behind launch does not spend the
# draw's retry turns. Never re-observe a later frame as the first draw.
class StartupObservation extends RefCounted:
	const FAST_TURNS := 4
	const RETRY_MS := 250
	var event: Dictionary
	var preparation: PlatformTelemetry.TimerPreparation
	var frame := Engine.get_process_frames()
	var fast_turns := FAST_TURNS
	var retry_at_ms := 0
	func _init(value: Dictionary, context: PlatformTelemetry.TimerPreparation) -> void:
		event = value
		preparation = context

# Timed running reports share the bounded FIFO with Web observations and
# negotiated exit tails. Effective intervals have a separate retry slot.
class AdmissionRetry extends RefCounted:
	const LIMIT := 8
	var startup: Array[StartupObservation] = []
	var startup_exit_turns := StartupObservation.FAST_TURNS
	var events: Array[DeferredObservation] = []
	var interval: Dictionary = {}
	var preparation: PlatformTelemetry.TimerPreparation
	var interval_turns := 0
	var interval_frame := -1
	var frame := Engine.get_process_frames()
	var turns := 4
	var leading_timer_turns := -1
	var route: PlatformTelemetry.ObservationRoute

## Internal immutable attribution for one client launch and identity incarnation.
class Scope extends RefCounted:
	var owner: String
	var game: String
	var release: String
	var channel: String
	var host_signs := false
	var kind: String
	var kind_pending := false
	var entry_source := "unknown"
	var launch_generation: Variant = null
	func same_binding(other: Scope) -> bool:
		return other != null and owner == other.owner and game == other.game and release == other.release and launch_generation == other.launch_generation
	func same(other: Scope) -> bool:
		return same_binding(other) and kind == other.kind

var _runtime: Node
var _retry: AdmissionRetry
var _business: BizEvents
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
var _departure := Departure.new()
var _local_entered := false
var _gameplay_recovery := ""
var _start_admitted := false
var _frame_observed := false
# One unresolved cause per launch, never a timer or a list of retries.
var _pending_failure := ""
var _pending_channel_generation := 0
var _runtime_sequence := 0
var _preview: Node
var _play_state := GameWave.PlayState.PLAYING
var _effective := Effective.new()
var _effective_enabled := false
var _history_frame := -1
var _history_remaining := 0
var _input_provider_generation := -1
var _capability_input := false
var _capability_host: Variant
var _capability_generation: Variant
var _host_input: Callable
var _host_changes: Callable
var _host_clock: Callable
var _entry_blocked := false
var _drawing_target_id := 0
var _drawing_scene_id := 0

func _init(runtime: Node) -> void:
	_runtime = runtime
	_preview = runtime.get_node_or_null(^"PreviewGate")
	if _preview != null and _preview.blocks_entry(): _play_state = GameWave.PlayState.WAITING
	process_mode = Node.PROCESS_MODE_ALWAYS
	runtime.events.event_published.connect(_on_runtime_event)
	runtime.telemetry._lifecycle_route_supported = _lifecycle_route_supported
	runtime.telemetry._session_route_supported = _session_route_supported
	runtime.telemetry._runtime_channel_provider = _runtime_channel
	runtime.telemetry._play_session_validator = _play_session_matches_live_binding
	runtime.telemetry._encoding_frame_ready = _first_playable_frame_observed

func _process(_delta: float) -> void:
	if _retry != null: _retry_admission()
	var now := Time.get_ticks_msec()
	if _last < 0 or now - _last >= 1000:
		sample(now)
	elif _frame_observed:
		_observe_effective(now)

func _session_route_supported(provider: Object, capability: String) -> bool:
	if not is_instance_valid(_runtime): return false
	if _active_controlled_host():
		return provider == _runtime.auth._controlled_telemetry and _runtime.application._playtime_context().get(capability) == true
	return _runtime.telemetry._uses_separate_http() and _http_capability_supported(capability)

func _http_capability_supported(capability: String) -> bool:
	if CapabilityLaunch.is_configured():
		return _runtime.application._playtime_context().get(capability) == true
	if capability == "client_biz_events" and is_instance_valid(_runtime.application.web_host_session):
		var bridge: Node = _runtime.application.web_host_session
		return bridge.has_method("_supports_client_biz_events") and bridge.call("_supports_client_biz_events")
	# Direct HTTP requires explicit operator opt-in after collector deployment.
	return ProjectSettings.get_setting("platform_sdk/%s_enabled" % capability, false) == true

func _clear_host_input(reset_history := true) -> void:
	_capability_input = false
	_capability_host = null
	_capability_generation = null
	_host_clock = Callable()
	_host_input = Callable()
	_host_changes = Callable()
	if reset_history:
		_effective.reset_input_history()

func _host_input_current() -> bool:
	if _closed: return false
	if _capability_input:
		return CapabilityLaunch.matches(_capability_host, _capability_generation)
	return true

func _refresh_host_input() -> void:
	# The destination or capability launch can change between one-second scope samples.
	var capability_changed: bool = _capability_input != CapabilityLaunch.is_configured() \
		or (_capability_input and not CapabilityLaunch.matches(_capability_host, _capability_generation))
	if capability_changed or _input_provider_generation != _runtime.telemetry._separate_provider_generation:
		_bind_host_input(bool(ProjectSettings.get_setting("platform_sdk/playtime_enabled", true)))

func _bind_host_input(time_allowed: bool) -> void:
	var prev_capability := _capability_input
	var prev_host: Variant = _capability_host
	var prev_generation: Variant = _capability_generation
	var prev_changes := _host_changes
	_input_provider_generation = _runtime.telemetry._separate_provider_generation
	var host: Variant = null
	if CapabilityLaunch.is_configured():
		_capability_input = true
		_capability_host = CapabilityLaunch.host()
		_capability_generation = CapabilityLaunch.context().get("generation")
		host = _capability_host
	elif CapabilityLaunch.is_unsupported_host():
		_capability_input = false
		_capability_host = null
		_capability_generation = null
	else:
		_capability_input = false
		_capability_host = null
		_capability_generation = null
		host = _runtime.auth._controlled_host._host if _active_controlled_host() else _runtime.telemetry._separate_provider
	_host_clock = Callable(host, "get_server_time_ms") if is_instance_valid(host) and host.has_method("get_server_time_ms") else Callable()
	_host_input = Callable(host, "is_gameplay_input_enabled") if is_instance_valid(host) and host.has_method("is_gameplay_input_enabled") else Callable()
	var changes := Callable(host, "get_gameplay_input_changes") if _host_input.is_valid() and host.has_method("get_gameplay_input_changes") else Callable()
	var same_host: bool = (typeof(prev_host) == TYPE_NIL and typeof(_capability_host) == TYPE_NIL) or (is_instance_valid(prev_host) and is_instance_valid(_capability_host) and prev_host == _capability_host)
	if changes != prev_changes or prev_capability != _capability_input or not same_host or prev_generation != _capability_generation:
		_host_changes = changes
		_effective.reset_input_history()
	_effective_enabled = time_allowed and _runtime.telemetry._accepts_effective_playtime()
	if not _effective_enabled: _effective.discard()

# The desktop Client owns system focus and forwards input to its Player.
# Keep local eligibility separate from the Host snapshot so even a blocked
# snapshot can carry earlier transitions for the open interval.
func _local_input_available() -> bool:
	return _play_state == GameWave.PlayState.PLAYING and _presentation_accepts_input()

func _presentation_accepts_input() -> bool:
	if not is_inside_tree(): return false
	var viewport := get_viewport()
	if viewport == null or viewport.is_input_disabled(): return false
	return _runtime.application._draw_focused(get_window(), _forwards_desktop_input())

# The game is still WAITING. Check the same output and host as the first
# playable draw without creating a session or requiring a telemetry route.
func preview_input_available() -> bool:
	_refresh_host_input()
	return not _closed and _host_allows_input() and _presentation_accepts_input()

func _forwards_desktop_input() -> bool:
	if not OS.has_feature("pc") or not _host_input.is_valid(): return false
	var host := _host_input.get_object()
	if _capability_input:
		return _host_input_current()
	return _active_controlled_host() and _runtime.auth._controlled_host._host == host

func _host_allows_input() -> bool:
	if _capability_input and not _host_input_current():
		_clear_host_input()
		return false
	return _host_input.is_null() or (_host_input.is_valid() and _host_input.call() == true)

func set_play_state(state: GameWave.PlayState) -> void:
	if _closed or state == _play_state or state not in GameWave.PlayState.values(): return
	_play_state = state
	_drawing_target_id = 0
	_observe_effective(Time.get_ticks_msec())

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

func _runtime_channel() -> String:
	if not is_instance_valid(_runtime) or not is_instance_valid(_runtime.auth): return ""
	if CapabilityLaunch.is_configured() or _active_controlled_host():
		return str(_runtime.application._playtime_context().get("channel", ""))
	return str(_runtime.launch_context.get("channel", _runtime._game_options.get("channel", "public")))

func _record_biz_event(event_name: String, props: Dictionary, options: Dictionary) -> SdkResult:
	if _closed or not is_instance_valid(_runtime) or _runtime._exit_requested or _runtime._shutdown_started:
		return SdkResult.new(409, SdkError.new("BIZ_EVENT_SESSION_UNAVAILABLE", "The client launch is closing"))
	if _business == null: _business = BizEvents.new()
	# Charge attempts before reading Host metadata or traversing game data.
	if not _business.take(Time.get_ticks_msec()):
		return SdkResult.new(429, SdkError.new("BIZ_EVENT_RATE_LIMITED", "Business event rate limit exceeded"))
	var initial_owner: String = _runtime.telemetry._playtime_owner()
	var scope := _read_scope(false, true)
	if scope == null or initial_owner != scope.owner:
		return SdkResult.new(409, SdkError.new("BIZ_EVENT_IDENTITY_UNAVAILABLE", "A supported client launch is required"))
	var telemetry: PlatformTelemetry = _runtime.telemetry
	var route := PlatformTelemetry.ObservationRoute.new(telemetry)
	route.business_valid = _business_current.bind(scope)
	route.business_generation = scope.launch_generation
	route.require_business_proof = telemetry._uses_separate_http() and not scope.host_signs
	var event := _business.prepare(event_name, props, options, scope.channel, _platform())
	if not event.ok: return event
	event.data.game_id = scope.game
	event.data.release_id = scope.release
	var receipt := telemetry._submit(event.data, null, false, route)
	if not receipt.ok or receipt.data.get("filtered", 0) != 0:
		return SdkResult.new(409, SdkError.new("BIZ_EVENT_IDENTITY_UNAVAILABLE", "Client telemetry is unavailable"))
	if receipt.data.get("accepted", 0) != 1:
		return SdkResult.new(429, SdkError.new("BIZ_EVENT_QUEUE_FULL", "Client telemetry budget exhausted"))
	return SdkResult.new()

func _business_current(expected: Scope) -> bool:
	var live := _read_scope(true, true)
	return expected.same_binding(live) and expected.channel == live.channel and expected.host_signs == live.host_signs

func _read_scope(recheck := false, business := false) -> Scope:
	if not is_instance_valid(_runtime) or _runtime._is_server_process() or (_runtime._shutdown_started and not recheck) \
			or (_preview != null and _preview.blocks_observation()) \
			or _runtime._client_replaced or _runtime._client_conflict or CapabilityLaunch.is_unsupported_host() \
			or (not business and not bool(ProjectSettings.get_setting("platform_sdk/playtime_enabled", true)) \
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
	var channel := str(context.get("channel", options.get("channel", "public")))
	telemetry._observe_launch_channel(channel)
	if channel != "public" and not (business and channel == "testing"):
		return null
	if client.identity_access_token.is_empty() and not client.has_realtime_auth() and not controlled:
		return null
	if not business and not recheck and not telemetry._supports_separate_batch_provider() and not client.identity_access_token.is_empty() \
			and not client.telemetry_base_url.is_empty() and client.telemetry_base_url != client.base_url:
		telemetry.configure_separate_http({"host_url": client.telemetry_base_url})
	if business:
		if _runtime._changing_identity or _runtime._exit_requested or _runtime._shutdown_started \
				or context.get("game_id", _runtime.sdk_config.game_id) != _runtime.sdk_config.game_id \
				or not telemetry.separate_host_event_names.has(BizEvents.EVENT) or not telemetry.is_event_name_allowed(BizEvents.EVENT):
			return null
	elif not telemetry._routes_separately(EVENT) and not telemetry._routes_separately(LIFECYCLE_EVENT):
		return null
	var scope := Scope.new()
	scope.channel = channel
	if business: scope.host_signs = controlled or is_instance_valid(_runtime.application.web_host_session)
	scope.owner = telemetry._playtime_owner()
	scope.game = str(_runtime.sdk_config.game_id)
	scope.release = _first_text("release_id", context, options, str(ProjectSettings.get_setting("platform_sdk/release_id", "")))
	scope.kind = _first_text("runtime_kind", context, options, "")
	if CapabilityLaunch.is_configured():
		scope.launch_generation = CapabilityLaunch.context().get("generation")
	elif business and is_instance_valid(_runtime.application.web_host_session):
		# A new Web session can already have synchronized before selection.
		scope.launch_generation = _runtime.application.web_host_session.get("_revision")
	# Normalize legacy local metadata to client_only on unmanaged/standalone paths.
	# Controlled hosts (older Desktop Clients) that explicitly pass playtime_context.runtime_kind == "local"
	# still match payload.runtime_kind == "local" in host-side RuntimePlayFacts; echoing "local" keeps
	# older Desktop startup tracking intact while Collector/ClickHouse normalize it to client_only.
	if not controlled and scope.kind == "local": scope.kind = "client_only"
	var source := _first_text("entry_source", context, options, "unknown")
	if source in ENTRY_SOURCES: scope.entry_source = source
	if scope.kind.is_empty():
		var mode := str(context.get("mode", options.get("mode", _runtime.sdk_config.mode)))
		var assigned := str(options.get("game_session_id", ""))
		if assigned.is_empty(): assigned = str(context.get("game_session_id", ""))
		if mode in ["single", "local"]: scope.kind = "client_only"
		elif assigned.begins_with("world:") or (assigned.is_empty() and str(options.get("entry_mode", "")) == "session"): scope.kind = "world"
		else:
			scope.kind = "match"
			scope.kind_pending = assigned.is_empty() and str(options.get("entry_mode", "")).is_empty() and not _gameplay_entered
	if scope.owner.is_empty() or scope.game.is_empty() or scope.release.is_empty() or _platform().is_empty() or scope.kind not in ["client_only", "local", "world", "match"]:
		return null
	if business:
		# Optional observations on an old Host must not change the routing
		# of technical reports. Check launch support before installing HTTP.
		if not telemetry._supports_separate_batch_provider():
			if recheck or _active_controlled_host() or client.telemetry_base_url.is_empty() or client.telemetry_base_url == client.base_url \
					or (client.identity_access_token.is_empty() and not client._has_host_telemetry_port()) \
					or not _http_capability_supported("client_biz_events") or scope.owner != telemetry._playtime_owner():
				return null
			telemetry.configure_separate_http({"host_url": client.telemetry_base_url,
				"business_only": client.identity_access_token.is_empty() and not client.has_realtime_auth()})
		if not telemetry._routes_separately(BizEvents.EVENT) or telemetry._uses_mobile_log(true) \
				or not telemetry._supports_session_capability("client_biz_events"):
			return null
	return scope

static func _is_client_only_kind(kind: String) -> bool:
	return kind == "client_only" or kind == "local"

func _first_text(key: String, context: Dictionary, options: Dictionary, fallback: String) -> String:
	for source: Dictionary in [context, options]:
		var value: Variant = source.get(key)
		if value is String and not value.is_empty(): return value
	return fallback

func sample(now: int = -1, stopping := false) -> void:
	if _closed:
		return
	if now < 0: now = Time.get_ticks_msec()
	var next := _read_scope()
	var foreground: bool = next != null and not _runtime.is_background and not get_tree().paused
	var time_allowed := next != null and bool(ProjectSettings.get_setting("platform_sdk/playtime_enabled", true))
	var duration_enabled: bool = time_allowed and _runtime.telemetry._routes_separately(EVENT)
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
		_effective_enabled = false
		_effective = Effective.new()
		_clear_host_input()
		_end_admission_retry()
		_scope = null
		_pending = 0
		_running = false
	if next != null and _scope == null:
		_scope = next
		_session = Crypto.new().generate_random_bytes(16).hex_encode()
		_sequence = 0
		_lifecycle_sequence = 0
		_departure = Departure.new()
		_local_entered = false
		_start_admitted = false
		_frame_observed = false
		_pending_failure = ""
		_runtime_sequence = 0
		_entry_blocked = false
		_last = now
		_emit_lifecycle("started", "")
	if _scope != null and _is_client_only_kind(_scope.kind) and foreground and not _local_entered:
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
	if _scope != null:
		_bind_host_input(time_allowed)
		if _effective_enabled and _frame_observed: _observe_effective(now, "stopped" if stopping else "")

# No scene scans, network calls or input mutation. Room membership/side is
# cached on receipt of the authoritative room snapshot, never scanned per tick.
func _observe_effective(now: int, stop := "") -> void:
	if not _frame_observed or _closed or _scope == null or not is_inside_tree(): return
	if _scope.launch_generation != null and not CapabilityLaunch.matches(_capability_host, _scope.launch_generation):
		_clear_host_input()
		_effective.discard()
		return
	_refresh_host_input()
	if not _effective_enabled: return
	if _scope.launch_generation != null and not CapabilityLaunch.matches(_capability_host, _scope.launch_generation):
		_clear_host_input()
		_effective.discard()
		return
	var instance := ""
	var team := 0
	if stop.is_empty():
		if _runtime._exit_requested or _gameplay_terminal: stop = "stopped"
		elif _runtime.is_background: stop = "background"
		elif get_tree().paused or _play_state == GameWave.PlayState.PAUSED: stop = "paused"
		elif _play_state == GameWave.PlayState.WAITING or _entry_blocked: stop = "waiting"
		elif not _gameplay_recovery.is_empty(): stop = _gameplay_recovery
		elif _gameplay_owner != null:
			var owner: Node = _gameplay_owner.get_ref()
			if not is_instance_valid(owner) or not _scope.same(_gameplay_scope) or not owner.has_method("_playable_frame_target") or owner._playable_frame_target() == null:
				stop = "waiting"
			elif owner.has_method("_playtime_instance"):
				instance = owner._playtime_instance()
				team = owner._playtime_team()
		elif not _is_client_only_kind(_scope.kind): stop = "waiting"
	if not _host_input_current():
		_clear_host_input()
		return
	var local_input := stop.is_empty() and _local_input_available()
	var interactive := local_input and _host_allows_input()
	if _effective.needs_clock() and stop.is_empty():
		var server_ms: Variant = _host_clock.call() if _host_clock.is_valid() and _host_input_current() else null
		if server_ms is int and server_ms > 0:
			_effective.anchor(now, server_ms, true)
		else:
			_effective.anchor(now, int(Time.get_unix_time_from_system() * 1000.0), false)
	# Drain before closing the old span, including pause and exit tails.
	var parts := Effective.NO_SEGMENTS
	if _host_changes.is_valid() and _host_input_current():
		var changes: Variant = _host_changes.call(_effective.input_sequence)
		if not _host_input_current():
			_clear_host_input()
			return
		parts = _effective.replay_input(now, changes, local_input)
	var boundary := _effective.observe(now, stop, interactive, instance, team)
	parts = _effective.settle_reports(now, stop, parts, boundary)
	if parts.is_empty(): return
	if OS.has_feature("web"):
		var cutoff: int = _runtime.application._playtime_cutoff()
		if cutoff >= 0:
			_effective.clip_visibility(parts, cutoff, now, stop)
			if parts.is_empty(): return
	# Only the input prefix is subject to the per-frame history limit.
	var inputs := parts.size() if parts.back().reason == "input" else parts.size() - 1
	var keep := _reserve_input_history(inputs) if inputs > 0 else 0
	for i in range(inputs - keep, parts.size()):
		# A stop after an unsampled interval closes the known span as
		# "gap". Keep that boundary and its ordinary delivery priority.
		_submit_segment(parts[i], now, stop == "stopped" and i == inputs)

func _reserve_input_history(count: int) -> int:
	var frame := Engine.get_process_frames()
	if frame != _history_frame:
		_history_frame = frame
		_history_remaining = INPUT_HISTORY_PER_FRAME
	var keep := mini(count, _history_remaining) if _runtime.telemetry._work.remaining() > 0 else 0
	_history_remaining -= keep
	_runtime.telemetry._stat_dropped += count - keep
	return keep

func _submit_segment(segment: Dictionary, now: int, closing: bool) -> void:
	if segment.is_empty() or not _scope.same(_read_scope()): return
	segment["play_session_id"] = _session
	segment["runtime_kind"] = _scope.kind
	segment["platform"] = _platform()
	_submit_observation({
		"event_name": PlatformTelemetry.EFFECTIVE_EVENT, "event_id": "%s:play:%d" % [_session, segment.sequence],
		"timestamp_ms": int(Time.get_unix_time_from_system() * 1000.0), "monotonic_ms": now,
		"game_id": _scope.game, "release_id": _scope.release, "session_id": "", "payload": segment,
	}, closing)

# A synchronous restart can precede the next sample after an identity change.
func _first_playable_frame_observed() -> bool:
	return not _closed and _frame_observed and _scope != null and _scope.same(_read_scope(true))

# Query after READY registration. Temporary input and visibility gates leave
# the watch connected, even when no draw is currently eligible.
func _watching_first_playable_frame(owner: Node) -> bool:
	return not _closed and _gameplay_owner != null and _gameplay_owner.get_ref() == owner \
			and RenderingServer.frame_pre_draw.is_connected(_before_draw)

# One current gameplay owner; late callbacks from a retired session are ignored.
func observe_gameplay(owner: Node) -> void:
	if _closed or not is_instance_valid(owner): return
	if _gameplay_owner != null and _gameplay_owner.get_ref() == owner: return
	if _scope == null or not _is_client_only_kind(_scope.kind): _stop_frame_watch()
	else: _drawing_target_id = 0
	_observe_effective(Time.get_ticks_msec(), "stopped")
	_entry_blocked = false
	_pending_failure = ""
	_departure = Departure.new()
	_gameplay_owner = weakref(owner)
	_gameplay_scope = null
	_gameplay_entered = false
	_gameplay_terminal = false
	_gameplay_recovery = ""

func observe_gameplay_state(owner: Node, _previous: String, state: String, reason: String) -> void:
	if _closed or _gameplay_owner == null or _gameplay_owner.get_ref() != owner: return
	# Managed leave can drain the queue between LEAVING and CLOSED (via IDLE).
	# Only a departure from this cycle may retry. FAILED stays terminal.
	if _gameplay_terminal and (not _departure.leaving or _departure.recorded or state not in ["LEAVING", "CLOSED"]): return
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
			_pending_failure = ""
			if not _gameplay_entered:
				_gameplay_entered = true
				if not _is_client_only_kind(scope.kind): record_lifecycle("entered", "gameplay_ready")
				else: sample()
			else:
				var recovery := _gameplay_recovery
				_gameplay_recovery = ""
				if recovery == "network": record_lifecycle("reconnected", "")
				elif recovery == "transfer": record_lifecycle("transfer_completed", "")
		"SUSPENDED":
			if _gameplay_entered:
				_gameplay_recovery = reason if reason in ["network", "transfer"] else ""
				if reason == "network": record_lifecycle("reconnecting", "")
				elif reason == "transfer": record_lifecycle("transfer_started", "")
		"FAILED":
			_gameplay_terminal = true
			_observe_failure(reason)
			record_lifecycle("kicked" if reason == "CLIENT_REPLACED" else ("disconnected" if _frame_observed else "entry_failed"), reason)
		"LEAVING", "CLOSED":
			_gameplay_terminal = true
			# Sampling can create the first launch marker before gameplay READY.
			sample()
			if _scope != null and _scope.same(scope):
				_departure.leaving = true
				_emit_lifecycle("left", "voluntary" if state == "LEAVING" else "closed")

# Snapshot changes can both arrive within a single frame. Observe each boundary
# before user callbacks, without driving admission or another periodic sample.
func observe_room_state(owner: Node, reason: String) -> void:
	if _closed or _gameplay_terminal or _gameplay_owner == null or _gameplay_owner.get_ref() != owner: return
	_drawing_target_id = 0
	if _frame_observed:
		_observe_effective(Time.get_ticks_msec())
	elif not reason.is_empty():
		# RoomClient authenticates the end of the current ticket. A rejection,
		# group cancellation or a missing ticket alone cannot end a launch.
		observe_match_failure(owner, reason, true)
	else:
		_pending_failure = ""

# Stage evidence only. A recoverable attempt may still reach its first frame.
func observe_match_failure(owner: Node, reason: String, room_stage := false, current_match := false) -> void:
	if _closed or (owner != null and _gameplay_terminal): return
	if owner != null and (_gameplay_owner == null or _gameplay_owner.get_ref() != owner \
			or _gameplay_scope == null or not _gameplay_scope.same(_read_scope())): return
	if _frame_observed:
		if not room_stage and (owner != null or current_match): _observe_failure(reason)
		return
	_drawing_target_id = 0
	sample()
	if _scope == null: return
	if owner == null: _entry_blocked = true
	if not room_stage or reason == "MATCH_QUEUE_TIMEOUT": _observe_failure(reason)
	else: _pending_failure = ""
	_emit_lifecycle("entry_failed", reason)

func _observe_failure(reason: String) -> void:
	if _scope == null: sample()
	if _scope == null or _closed or not _scope.same(_read_scope()): return
	if not _frame_observed: _pending_failure = ""
	if reason in ["CLIENT_REPLACED", "CONNECTION_CANCELLED", "LIFECYCLE_CANCELLED",
			"MATCH_QUEUE_CANCELLED", "OUTCOME_UNKNOWN", "ROOM_OUTCOME_UNKNOWN", "UNKNOWN"] \
			or reason.length() > 128 or reason.ends_with("\n"): return
	if not PlatformTelemetry.EntryContextSnapshot.identifier(reason):
		# The gameplay error schema also accepts signed numeric codes.
		if not _frame_observed or RegEx.create_from_string("^[+-]?[0-9]+([.][0-9]+)?([eE][+-]?[0-9]+)?$").search(reason) == null:
			return
	if _frame_observed:
		_emit_runtime(PlatformTelemetry.GAMEPLAY_ERROR, {"error_code": reason})
	else:
		_pending_failure = reason
		_pending_channel_generation = _runtime.telemetry._channel_generation

func _has_deferred_start() -> bool:
	return _retry != null and ((not _retry.startup.is_empty() and _is_start(_retry.startup[0].event)) \
		or (not _retry.events.is_empty() and _is_start(_retry.events[0].event)))

# A failed handle or an expired ticket can be retried by the same game.
# Only irrevocable launch shutdown settles its last unresolved cause.
func _settle_failure() -> void:
	# Host exit can admit a deferred Web or mobile start after finish().
	# Wait for that result before emitting a conflicting failure.
	if _has_deferred_start() and _retry.route.current(_runtime.telemetry): return
	var code := _pending_failure
	_pending_failure = ""
	if code.is_empty() or _start_admitted or _frame_observed or _scope == null or not _scope.same(_read_scope(_closed)): return
	if _pending_channel_generation != _runtime.telemetry._channel_generation: return
	var result := "timeout" if code == "TIMEOUT" or code.ends_with("_TIMEOUT") else "fail"
	_emit_runtime(PlatformTelemetry.START_RESULT, {"load_result": result, "final": true, "fail_reason": code})

func _emit_runtime(name: String, payload: Dictionary) -> void:
	if _runtime_sequence >= 4096 or not bool(ProjectSettings.get_setting("platform_sdk/client_lifecycle_enabled", true)) \
			or _runtime.telemetry._playtime_owner() != _scope.owner or not _runtime.telemetry._routes_separately(name): return
	_runtime_sequence += 1
	payload["play_session_id"] = _session
	payload["error_source"] = "sdk"
	_runtime.telemetry.submit({
		"event_name": name, "event_id": "%s:runtime:%d" % [_session, _runtime_sequence],
		"game_id": _scope.game, "release_id": _scope.release, "session_id": "", "payload": payload,
	})

func record_lifecycle(action: String, reason: String = "") -> void:
	if _closed or _read_scope() == null: return
	sample()
	if _scope != null: _emit_lifecycle(action, reason)

func _emit_lifecycle(action: String, reason: String) -> void:
	if action == "left":
		if _departure.recorded or _departure.submitting: return
		# Preserve the lifecycle sequence and the eight Web retry slots for
		# other observations, including stopped and the final duration.
		if _retry != null and _retry.route.current(_runtime.telemetry):
			for pending in _retry.events:
				if pending.departure == _departure: return
	if _scope == null or not bool(ProjectSettings.get_setting("platform_sdk/client_lifecycle_enabled", true)): return
	# Watch the actual draw even when the entry destination accepts only
	# running time. The destination can change before the first playable frame.
	if action == "entered" and not _frame_observed and DisplayServer.get_name() != "headless" \
			and not RenderingServer.frame_pre_draw.is_connected(_before_draw):
		RenderingServer.frame_pre_draw.connect(_before_draw)
	if not _runtime.telemetry._routes_separately(LIFECYCLE_EVENT) \
			or not _runtime.telemetry.is_event_name_allowed(LIFECYCLE_EVENT) or not _lifecycle_route_supported(): return
	# Bound lifecycle bursts independently of duration reporting. No free-form
	# messages, invitation codes, credentials or remote account IDs are copied.
	if _lifecycle_sequence >= 4096: return
	if not RegEx.create_from_string("^[A-Za-z0-9_.:-]{0,64}$").search(reason): reason = "other"
	_lifecycle_sequence += 1
	_submit_observation({
		"event_name": LIFECYCLE_EVENT, "event_id": "%s:life:%d" % [_session, _lifecycle_sequence],
		"timestamp_ms": int(Time.get_unix_time_from_system() * 1000.0),
		"monotonic_ms": Time.get_ticks_msec(), "game_id": _scope.game,
		"release_id": _scope.release, "session_id": "",
		"payload": {"play_session_id": _session, "sequence": _lifecycle_sequence,
			"action": action, "runtime_kind": _scope.kind, "platform": _platform(),
			"entry_source": _scope.entry_source, "reason": reason},
	}, false, _departure if action == "left" else null)

# One constant-time probe per draw until the first eligible frame. No timers,
# scene scans, synthetic input, waits, or synchronous network/flush operations.
func _draw_target() -> Node:
	if _closed or _scope == null or _frame_observed or _entry_blocked or not is_inside_tree() \
			or not is_instance_valid(_runtime) or _runtime._exit_requested or _runtime.is_background or get_tree().paused:
		return null
	var window := get_window()
	if window == null or not window.can_draw():
		return null
	if _scope.launch_generation != null and not CapabilityLaunch.matches(_capability_host, _scope.launch_generation):
		_clear_host_input()
		return null
	_refresh_host_input()
	if not _local_input_available() or not _host_allows_input(): return null
	var scene := get_tree().current_scene
	if not is_instance_valid(scene) or not scene.is_node_ready() or scene.is_queued_for_deletion():
		return null
	if _is_client_only_kind(_scope.kind) and _gameplay_owner == null:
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
	if OS.has_feature("web") and not _runtime.application._playtime_frame_visible(): return
	_stop_frame_watch()
	if not _scope.same(_read_scope()): return
	# Consume the observation even if the bounded queue drops it. A later
	# reconnect or map transfer cannot stand in for the original first frame.
	_pending_failure = ""
	_frame_observed = true
	var gameplay_owner := _gameplay_owner
	var scope := _scope
	_emit_lifecycle("first_playable_frame", "local_scene_drawn_estimate" if _is_client_only_kind(_scope.kind) else "ready_input_drawn")
	if gameplay_owner != null and gameplay_owner == _gameplay_owner and scope.same(_scope) and scope.same(_read_scope()):
		var owner: Node = gameplay_owner.get_ref()
		if is_instance_valid(owner) and owner.has_method("_observe_first_playable_frame"):
			owner._observe_first_playable_frame()
	_observe_effective(Time.get_ticks_msec())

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
			# Window departure can be superseded. Invalidate only the current
			# draw and keep observing if the coordinator cancels this close.
			_drawing_target_id = 0
			_observe_effective(Time.get_ticks_msec(), "stopped")
			record_lifecycle("left", "exit_requested")
			if not _closed and _runtime._exit_requested and _effective_enabled and _effective.sequence > 0:
				_runtime.telemetry._hold_exit_uploads(true)

func _flush(reason: String, now: int) -> void:
	if _scope == null or _pending <= 0:
		return
	_sequence += 1
	var duration := _pending
	_pending = 0
	_submit_observation({
		"event_name": EVENT, "event_id": "%s:%d" % [_session, _sequence],
		"timestamp_ms": int(Time.get_unix_time_from_system() * 1000.0), "monotonic_ms": now,
		"game_id": _scope.game, "release_id": _scope.release, "session_id": "",
		"payload": {
			"play_session_id": _session, "sequence": _sequence, "duration_ms": duration,
			"runtime_kind": _scope.kind, "platform": _platform(),
			"measurement": "client_running", "reason": reason,
		},
	})

func _is_startup(event: Dictionary) -> bool:
	return event.event_name == LIFECYCLE_EVENT and event.payload.action in ["started", "first_playable_frame"]

func _is_start(event: Dictionary) -> bool:
	return event.event_name == LIFECYCLE_EVENT and event.payload.action == "started" and event.payload.play_session_id == _session

func _submit_mobile_startup(telemetry: PlatformTelemetry, event: Dictionary) -> void:
	var preparation := PlatformTelemetry.TimerPreparation.new(telemetry, true)
	if _retry == null or _retry.startup.is_empty():
		var route := PlatformTelemetry.ObservationRoute.new(telemetry)
		if not _submit_needs_retry(telemetry, event, null, null, false, preparation): return
		if _closed or _session != event.payload.play_session_id or not route.current(telemetry): return
		if _retry == null:
			_retry = AdmissionRetry.new()
			_retry.route = route
	elif preparation.dynamic_context:
		# Capture the draw's own labels if funded, without letting it
		# overtake the waiting launch.
		var pending := _retry
		telemetry._capture_waiting_draw(preparation)
		if _closed or pending != _retry or not pending.route.current(telemetry) or not preparation.current(telemetry):
			return
	# The draw cannot overtake a refused launch. Keep both out of the FIFO
	# reserved for running time and exit tails, even under queue pressure.
	if _retry.startup.size() < 2:
		_retry.startup.append(StartupObservation.new(event, preparation))
	else:
		telemetry._stat_dropped += 1

func _submit_observation(event: Dictionary, closing := false, departure: Departure = null) -> void:
	if _closed: return
	var telemetry: PlatformTelemetry = _runtime.telemetry
	if _retry != null and not _retry.route.current(telemetry): _end_admission_retry()
	var timer: PlatformTelemetry.TimerPreparation
	if PlatformTelemetry._is_periodic_interval(event):
		timer = PlatformTelemetry.TimerPreparation.new(telemetry)
		# Never overtake a deferred start or running report.
		if _retry == null or _retry.events.is_empty():
			var original := PlatformTelemetry.ObservationRoute.new(telemetry)
			if not _submit_needs_retry(telemetry, event, null, null, true, timer) or not original.current(telemetry): return
			if _closed or _session != event.payload.play_session_id: return
			if _retry == null:
				_retry = AdmissionRetry.new()
				_retry.route = original
		if _retry.interval.is_empty():
			_retry.interval = event
			_retry.preparation = timer
			_retry.interval_turns = 4
			_retry.interval_frame = Engine.get_process_frames()
		else:
			telemetry._stat_dropped += 1
		return
	var terminal: bool = telemetry._exit_delivery != null and (closing or event.event_name != PlatformTelemetry.EFFECTIVE_EVENT)
	if terminal: telemetry._exit_delivery.expect(event)
	if _is_startup(event) and event.payload.platform in ["android", "ios"]:
		_submit_mobile_startup(telemetry, event)
		return
	if event.event_name == EVENT and event.payload.get("reason") == "interval":
		timer = PlatformTelemetry.TimerPreparation.new(telemetry)
	elif not terminal and (event.payload.platform != "web" or (event.event_name == PlatformTelemetry.EFFECTIVE_EVENT and not closing)):
		_submit_needs_retry(telemetry, event, null, departure)
		return
	if _retry == null or _retry.events.is_empty():
		var route := PlatformTelemetry.ObservationRoute.new(telemetry)
		if not _submit_needs_retry(telemetry, event, null, departure, false, timer) or not route.current(telemetry): return
		if _closed and not terminal: return
		if _retry == null:
			_retry = AdmissionRetry.new()
			_retry.route = route
		elif _retry.events.is_empty():
			# An older timer can outlive a drained Web FIFO. The new FIFO
			# starts on this refusal, independently of either prior counter.
			_retry.turns = 4
			_retry.frame = Engine.get_process_frames()
	elif timer == null and _retry.events.size() == 1 and _retry.events[0].preparation != null:
		# The first follower starts its own FIFO window. Do not renew the
		# older running timer or shorten the exit deadline's remaining time.
		_retry.leading_timer_turns = _retry.turns
		_retry.turns = 4
	# Keep subsequent observations in sequence behind the refused one.
	if _retry.events.size() < AdmissionRetry.LIMIT: _retry.events.append(DeferredObservation.new(event, departure, timer))
	else: telemetry._stat_dropped += 1

# Only explicit pre-admission refusals are safe to repeat. Queued records
# and transport retries belong to telemetry, including on a lost receipt.
func _submit_needs_retry(telemetry: PlatformTelemetry, event: Dictionary, recovery: PlatformTelemetry.ObservationRoute = null,
		departure: Departure = null, defer_interval_overflow := false, timer: PlatformTelemetry.TimerPreparation = null) -> bool:
	if departure != null:
		if departure != _departure or departure.recorded or departure.submitting: return false
		# A custom telemetry context callback can synchronously request exit.
		departure.submitting = true
	# Only the SDK's own launch and draw observations get an early upload turn.
	var early_startup := _is_startup(event)
	var result: SdkDataResult
	if recovery == null and not early_startup and not defer_interval_overflow and timer == null:
		result = telemetry.submit(event)
	else:
		result = telemetry._submit(event, null, false, recovery, early_startup, defer_interval_overflow, false, timer)
	# Admission permits a collector success projection, even if the receipt
	# is lost. It proves neither delivery nor a playable draw.
	if _is_start(event) and result.ok and result.data.get("accepted", 0) == 1:
		_start_admitted = true
	if departure != null:
		departure.submitting = false
		departure.recorded = result.ok and result.data.get("accepted", 0) == 1
	return result is PlatformTelemetry.AdmissionReceipt and result._retryable_admission and result.data.rejected == 1

func _only_interval_pending() -> bool:
	return _retry != null and _retry.startup.is_empty() and _retry.events.is_empty() and not _retry.interval.is_empty()

func _startup_capacity_bytes() -> int:
	if _retry == null or _retry.startup.is_empty(): return 0
	return _retry.startup[0].preparation.waiting_bytes

func _retry_startup(pending: AdmissionRetry, telemetry: PlatformTelemetry) -> void:
	# Both observations share a bounded final opportunity inside host exit.
	# Never hold the exit driver open for a normal retry deadline.
	if _closed: pending.startup_exit_turns -= 1
	while pending == _retry and not pending.startup.is_empty() and pending.route.current(telemetry):
		var item := pending.startup[0]
		if item.frame == pending.frame: return
		item.frame = pending.frame
		if not ProjectSettings.get_setting("platform_sdk/client_lifecycle_enabled", true) \
				or not telemetry._routes_separately(LIFECYCLE_EVENT) or not _lifecycle_route_supported():
			telemetry._stat_dropped += 1
		elif _submit_needs_retry(telemetry, item.event, pending.route, null, false, item.preparation):
			if pending != _retry: return
			if not _closed:
				if item.fast_turns > 0: item.fast_turns -= 1
				if item.fast_turns == 0:
					# Schedule from this refusal. A long stall never accrues extra attempts.
					item.retry_at_ms = Time.get_ticks_msec() + StartupObservation.RETRY_MS
				return
			if pending.startup_exit_turns > 0: return
			telemetry._stat_dropped += 1
		pending.startup.pop_front()

# No repeat of an accepted or filtered event, and no extra CPU allowance.
# A closing observer can recheck its existing binding but cannot start a new one.
func _retry_admission() -> bool:
	var pending := _retry
	if pending == null: return false
	var startup_due := not pending.startup.is_empty()
	if startup_due and not _closed and pending.startup[0].retry_at_ms > Time.get_ticks_msec():
		# Skip ownership callbacks and preparation while only startup is waiting.
		# Running time, effective time and exit tails keep their own cadence.
		if pending.events.is_empty() and pending.interval.is_empty(): return true
		startup_due = false
	var frame := Engine.get_process_frames()
	if pending.frame == frame: return true
	pending.frame = frame
	# A callback may have added an interval before this frame's process
	# tick. It must neither spend a turn nor delay older observations.
	var interval_due := not pending.interval.is_empty() and pending.interval_frame != frame
	if interval_due: pending.interval_turns -= 1
	var current := _read_scope(true)
	var telemetry: PlatformTelemetry = _runtime.telemetry
	if _scope != null and _scope.same_binding(current) and (_scope.kind_pending or _scope.kind == current.kind) and pending.route.current(telemetry):
		# First use of this frame's existing reserve, without extending
		# the independent retry windows of running or effective time.
		if startup_due: _retry_startup(pending, telemetry)
		if pending != _retry: return _retry != null
		# A startup that just filled the last slot must make room before
		# the negotiated tail spends a turn. At most two startups can do so.
		var exit := telemetry._exit_delivery
		if _closed and startup_due and exit != null and exit.startup_full_frame == frame \
				and not pending.events.is_empty() and exit.pending.has(pending.events[0].event.event_id):
			# Only the slot count is known before encoding the tail.
			exit.waiting_bytes = 1
			return true
		if not pending.events.is_empty(): pending.turns -= 1
		if pending.leading_timer_turns > 0: pending.leading_timer_turns -= 1
		while not pending.events.is_empty() and _retry == pending and pending.route.current(telemetry):
			var observation: DeferredObservation = pending.events.front()
			var event := observation.event
			var setting := "client_lifecycle_enabled" if event.event_name == LIFECYCLE_EVENT else "playtime_enabled"
			if not ProjectSettings.get_setting("platform_sdk/" + setting, true) or not telemetry._routes_separately(event.event_name):
				telemetry._stat_dropped += 1
			elif _submit_needs_retry(telemetry, event, pending.route, observation.departure, false, observation.preparation):
				if pending != _retry: return _retry != null
				if pending.leading_timer_turns == 0:
					telemetry._stat_dropped += 1
					pending.events.pop_front()
					pending.leading_timer_turns = -1
					continue
				if pending.turns <= 0:
					# Never promote an orphan behind a failed Web start.
					if _is_start(event): break
					if pending.startup.is_empty() and (pending.interval.is_empty() or pending.interval_turns <= 0): break
					telemetry._stat_dropped += pending.events.size()
					pending.events.clear()
					pending.leading_timer_turns = -1
				if not pending.interval.is_empty() and pending.interval_turns <= 0:
					telemetry._stat_dropped += 1
					pending.interval = {}
					pending.preparation = null
				return true
			pending.events.pop_front()
			pending.leading_timer_turns = -1
		if pending == _retry and not pending.interval.is_empty() and not interval_due: return true
		if pending == _retry and not pending.interval.is_empty() and pending.events.is_empty() \
				and pending.route.current(telemetry):
			# A disabled timer must retire even when a slow startup keeps this
			# retry owner alive. Never replay it after the setting is restored.
			var enabled: bool = ProjectSettings.get_setting("platform_sdk/playtime_enabled", true)
			var refused := enabled and _submit_needs_retry(telemetry, pending.interval, pending.route, null, pending.interval_turns > 0, pending.preparation)
			if pending != _retry: return _retry != null
			if refused and pending.interval_turns > 0: return true
			if not enabled or refused: telemetry._stat_dropped += 1
			pending.interval = {}
			pending.preparation = null
			# A capability callback can synchronously enqueue a departure.
			if not pending.events.is_empty(): return true
		if pending == _retry and not pending.startup.is_empty() and pending.route.current(telemetry): return true
	if pending == _retry: _end_admission_retry()
	return false

# Retire unsent observations before settling. Once the exit driver stops,
# a deferred start must neither block a failure nor be admitted afterwards.
func _end_admission_retry() -> void:
	if _retry == null: return
	# Reentrant shutdown can interrupt normalization. Revoke a pending
	# start or timer, but let an entry-failure diagnostic already being
	# prepared after an admitted Web start finish its original submission.
	var running_timer := not _retry.events.is_empty() and _retry.events[0].preparation != null
	if not _retry.startup.is_empty() or _has_deferred_start() or running_timer or not _retry.interval.is_empty():
		_retry.route.admission_open = false
	_runtime.telemetry._stat_dropped += _retry.startup.size() + _retry.events.size() + int(not _retry.interval.is_empty())
	_retry = null
	if _closed: _settle_failure()

func _platform() -> String:
	if OS.has_feature("web"): return "web"
	match OS.get_name():
		"Android": return "android"
		"iOS": return "ios"
		"Windows": return "windows"
		"macOS": return "macos"
		"Linux": return "linux"
		_: return ""

func _current_play_session_id() -> String:
	if _closed or _scope == null:
		return ""
	var current := _read_scope(true)
	if current == null or not (_scope.same(current) or (_scope.kind_pending and _scope.same_binding(current))):
		return ""
	return _session

func _play_session_matches_live_binding(session_id: String, game_id: String, release_id: String) -> bool:
	if (_closed and (not is_instance_valid(_runtime) or not _runtime._shutdown_started)) \
			or session_id.is_empty() or _scope == null or _session != session_id:
		return false
	if not game_id.is_empty() and _scope.game != game_id:
		return false
	if not release_id.is_empty() and _scope.release != release_id:
		return false
	var current := _read_scope(true)
	return current != null and (_scope.same(current) or (_scope.kind_pending and _scope.same_binding(current)))

func _finish_current(current: Callable) -> bool:
	return not _closed and (current.is_null() or (current.is_valid() and current.call()))

func finish(current: Callable = Callable()) -> void:
	if not _finish_current(current): return
	_settle_failure()
	if not _finish_current(current): return
	sample(Time.get_ticks_msec(), true)
	# A synchronous provider may replace the launch or its gameplay entry.
	# Do not close the successor's observer while retiring the old request.
	if not _finish_current(current): return
	_stop_frame_watch()
	# Give the existing session FIFO the first funded turn at shutdown.
	if _effective_enabled and _effective.sequence > 0:
		_runtime.telemetry._session_batches = 0
	_emit_lifecycle("stopped", "")
	if not _finish_current(current): return
	_flush("stopped", Time.get_ticks_msec())
	if not _finish_current(current): return
	if is_instance_valid(_runtime.telemetry): _runtime.telemetry._hold_exit_uploads(false)
	_closed = true
	_clear_host_input(false)
	set_process(false)

func _exit_tree() -> void:
	finish()
	_end_admission_retry()
