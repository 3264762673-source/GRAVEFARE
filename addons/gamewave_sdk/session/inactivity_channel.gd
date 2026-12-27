## Internal resident inactivity endpoint, shared by client and server packs.
## Uses verified Player incarnations and server-issued tokens; heartbeats and
## neutral synchronization packets are deliberately unrelated to activity.
extends Node

const Policy := preload("./inactivity_policy.gd")
const ConnectionNotice := preload("./connection_notice.gd")
const NODE_NAME := "GameWaveInactivity"
const SCRIPT_PATH := "res://addons/gamewave_sdk/session/inactivity_channel.gd"
const REPORT_INTERVAL_MS := 1000
const HELLO_PREFIX := "GWIH1\n"
const BACKGROUND_PREFIX := "GWIB1\n"
const MISSED_FOCUS_GAP_MS := 6000
const VISIBILITY_DISPATCH_MS := 1000
const FOCUS_CHECK_MS := 250
const DesktopFocus := preload("../platform/adapters/godot/desktop_focus.gd")
const Launch := preload("../platform/contracts/common/capability_launch.gd")
const NoticeInputShield := preload("../platform/ui/notice_input_shield.gd")
const OverlayScale := preload("../platform/ui/overlay_scale.gd")
const WebHost := preload("../platform/adapters/godot/web_host.gd")
const WebVisibility := preload("../platform/adapters/godot/web_visibility.gd")
const HOST_ACTIVITY_TOPIC := "host.user_activity"
const HOST_ACTIVITY_VERSION := 1
const HOST_ACTIVITY_RETRY_MS := 500
const HOST_ACTIVITY_MAX_RETRY_MS := 5000
const HOST_ACTIVITY_POLL_MS := 250

enum Focus { FOREGROUND, VERIFYING, BACKGROUND }
var _desktop_focus: DesktopFocus
var _owns_desktop_focus := false
var _foreground_check: Callable = _window_focused
var _hidden_check: Callable = _window_hidden
var _stop_visibility: Callable
var _suspended := false
# Focus gates activity and World retry. Only a hidden surface pauses delivery.
var _hidden := false
var _verify_loss_until := -1
var _pending_input_ms := -1
var _next_focus_check := 0
var _focus := Focus.FOREGROUND
var _background: bool:
	get: return _focus == Focus.BACKGROUND
var _web_blurred := false
var _paused_token := ""
var _last_ready_frame := -1
var _gap_pending := false
var _focus_replay_until := -1
static var _pending: Node
var client: GameSession
var service: Node
var policy: Policy
var _token := ""
var _request_token := ""
var _dirty := false
var _next_report := 0
var _warning := 0
var _banner: Label
var _notice_layer: CanvasLayer
var _cover: ColorRect
const PlayerInputRuntime := preload("res://addons/gamewave_sdk/platform/adapters/godot/player_input_runtime.gd")
var _activity_input: Node
var _notice := ""
var _action: Button
var _panel: PanelContainer
var _notice_center: CenterContainer
var _notice_margin: MarginContainer
var _notice_content: VBoxContainer
var _notice_base_theme: Theme
var _notice_scale := 1.0
var _last_notice_window_size := Vector2i.ZERO
var _entry_scene := ""
var _binding := 0
var _departure_done := false
var _departure_confirmed := false
var _reentering := false
var _reentry_error := false
var _api: MultiplayerAPI
var _lifecycle_source: Object
var _notice_viewport: Viewport
var _host_activity_host: Variant
var _host_activity_generation: Variant
var _host_activity_channel: Variant
var _host_activity_sub := ""
var _host_activity_sequence := -1
var _host_activity_retry_ms := 0
var _next_host_activity_check := 0
var _host_activity_unsupported := false
var _web_bridge_provider: Callable = _default_web_host_bridge
var _web_host_bridge: GameWaveHostBridge
var _web_host_activity_sub := 0
var _web_host_activity_sequence := 0
var _web_host_activity_epoch := 0
var _web_host_activity_attaching := false
var _web_host_activity_unsupported := false
var _web_host_activity_retry_ms := 0
var _web_host_activity_retry_delay_ms := HOST_ACTIVITY_RETRY_MS

func _ready() -> void:
	_api = multiplayer
	_api.peer_packet.connect(_receive_hello)
	if OS.has_feature("web"):
		_stop_visibility = WebHost.watch_standalone_visibility(_focus_changed.bind(true))
	# The platform also observes browser visibility generations between frames.
	var platform := get_node_or_null("/root/Platform")
	if platform != null and "application" in platform and is_instance_valid(platform.application) and platform.application.has_signal("lifecycle_event"):
		_lifecycle_source = platform.application
		_lifecycle_source.lifecycle_event.connect(_on_lifecycle)
		if "_desktop_focus" in platform.application:
			_desktop_focus = platform.application._desktop_focus
		if _desktop_focus != null:
			_set_presence(not _desktop_focus.foreground(), _desktop_focus.paused)
			return
		if "is_background" in platform and platform.is_background:
			# On native targets only OS pause sets this flag. A late binding
			# must retain it until resume. Web also uses it for page visibility.
			_suspended = not OS.has_feature("web")
			_set_background(true)
	if DesktopFocus.hosted():
		# Custom integrations can run a session without the Platform autoload.
		_desktop_focus = DesktopFocus.new()
		_owns_desktop_focus = true

func _uses_window_focus() -> bool:
	return _desktop_focus == null and (OS.has_feature("web") or not OS.has_feature("mobile"))

func _on_lifecycle(event: String, _details: Dictionary) -> void:
	if _desktop_focus != null:
		if not _owns_desktop_focus and event in ["app_focus_in", "app_focus_out", "app_background", "app_foreground"]:
			_set_presence(not _desktop_focus.foreground(), _desktop_focus.paused)
		return
	# Native mobile pause and resume are handled by the OS notifications.
	if not _uses_window_focus(): return
	match event:
		"app_background": _focus_changed(false)
		"app_foreground": _focus_changed(true)

func _notification(what: int) -> void:
	if what in [NOTIFICATION_WM_DPI_CHANGE, NOTIFICATION_WM_SIZE_CHANGED] and is_inside_tree() and is_instance_valid(_panel):
		_resize_notice()
	if _desktop_focus != null:
		if _owns_desktop_focus and _desktop_focus.observe(what):
			_set_presence(not _desktop_focus.foreground(), _desktop_focus.paused)
		return
	# Send synchronously: the next animation frame may only run on return.
	match what:
		NOTIFICATION_APPLICATION_PAUSED:
			_suspended = true
			_set_background(true)
		NOTIFICATION_APPLICATION_RESUMED:
			_suspended = false
			if _uses_window_focus(): _focus_changed(true)
			else: _set_background(false)
		NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_WM_WINDOW_FOCUS_OUT:
			if _uses_window_focus(): _window_focus_lost()
		NOTIFICATION_APPLICATION_FOCUS_IN, NOTIFICATION_WM_WINDOW_FOCUS_IN:
			if _uses_window_focus():
				_web_blurred = false
				_focus_changed(true)

func _focus_changed(entering: bool) -> void:
	# A delayed loss can arrive after the first resumed button press.
	# Conversely, a visible page can still be in an unfocused window.
	var state := _presence(true)
	if state != WebVisibility.Page.FOCUSED:
		_set_presence(true, _is_hidden(state, not entering))
	elif entering: _set_background(false)

func reset_gap() -> void:
	_last_ready_frame = -1
	_gap_pending = false
	_focus_replay_until = -1

func _window_hidden() -> bool:
	if not is_inside_tree() or DisplayServer.get_name() == "headless": return false
	var window := get_window()
	return window != null and (not window.visible or window.mode == Window.MODE_MINIMIZED)

func _window_focused() -> bool:
	if not is_inside_tree(): return false
	# A headless client has no window to sample. Keep its initial admission,
	# but never infer a return from background without a positive reading.
	if DisplayServer.get_name() == "headless":
		return not OS.has_feature("web") and _focus == Focus.FOREGROUND
	var window := get_window()
	if window == null: return false
	if not window.has_focus():
		# A backend that actually observes the loss can also prove the
		# next return without a matching focus-in notification.
		_web_blurred = false
		return false
	return true

func _presence(refresh_lifecycle: bool) -> WebVisibility.Page:
	if _suspended: return WebVisibility.Page.HIDDEN
	if not OS.has_feature("web"):
		if _hidden_check.call(): return WebVisibility.Page.HIDDEN
		return WebVisibility.Page.FOCUSED if _foreground_check.call() else WebVisibility.Page.VISIBLE
	# Even an unfocused window can have a visible page. Do not short-circuit
	# the host visibility check when keyboard focus belongs elsewhere.
	var focused: bool = _foreground_check.call()
	var state := WebVisibility.page_state(_web_blurred, refresh_lifecycle)
	if state == WebVisibility.Page.FOCUSED:
		if not focused: return WebVisibility.Page.VISIBLE
		_web_blurred = false
	return state

func _is_hidden(state: WebVisibility.Page, hide_edge := false) -> bool:
	if state == WebVisibility.Page.UNKNOWN: return _hidden or hide_edge
	return state == WebVisibility.Page.HIDDEN

func _foreground_confirmed(refresh_lifecycle := true) -> bool:
	return _presence(refresh_lifecycle) == WebVisibility.Page.FOCUSED

func _after_gap(now: int) -> bool:
	return _last_ready_frame >= 0 and now - _last_ready_frame >= MISSED_FOCUS_GAP_MS

# End the old input sample exactly once. The first meaningful event may run
# before the first resumed frame. The provider invokes us before storing it.
func _observe_gap(now: int) -> void:
	if not _after_gap(now): return
	_last_ready_frame = now
	# Multiple edges can replay the same gap, but only one can arm re-entry.
	_focus_replay_until = now + VISIBILITY_DISPATCH_MS
	_gap_pending = not _background
	_clear_input()

# Desktop and Web can recover missed gains. Mobile waits for OS resume.
# A positive first frame can be stale, so verify through the final probe.
func _probe_focus(now: int, dispatch := false) -> bool:
	# A steady foreground check can reuse a legacy lifecycle subscription.
	# Current canvas observations still take precedence, even without an edge.
	var state := _presence(dispatch or _focus != Focus.FOREGROUND or _after_gap(now))
	if state != WebVisibility.Page.FOCUSED:
		_set_presence(true, _is_hidden(state), now)
		return false
	if _background:
		_set_background(false, now)
	elif _focus == Focus.VERIFYING and now >= _verify_loss_until:
		_focus = Focus.FOREGROUND
	return true

func _observe_frame(now: int) -> void:
	if _uses_window_focus() and (client.is_ready() or _focus != Focus.FOREGROUND):
		if now >= _next_focus_check or (_focus == Focus.VERIFYING and now >= _verify_loss_until):
			_next_focus_check = now + FOCUS_CHECK_MS
			_probe_focus(now)
	_observe_gap(now)
	_last_ready_frame = now if client.is_ready() else -1

func _window_focus_lost() -> void:
	var now := Time.get_ticks_msec()
	_observe_gap(now)
	# Only a measured gap permits a delayed blur. A visible Web page
	# alone cannot override an observed loss of canvas focus.
	var state := _presence(true)
	var ambiguous := not _background and now <= _focus_replay_until and state == WebVisibility.Page.FOCUSED
	if not ambiguous:
		_web_blurred = OS.has_feature("web")
		_set_presence(true, _is_hidden(state), now)
		return
	_focus = Focus.VERIFYING
	_verify_loss_until = now + VISIBILITY_DISPATCH_MS
	_next_focus_check = now
	# This might be the last callback before another long interruption.
	if _accepts_activity() and (_pending_input_ms >= 0 or _dirty): _report(now, true)

func _set_background(value: bool, now: int = -1) -> void:
	_set_presence(value, value, now)

func _set_presence(value: bool, hidden: bool, now: int = -1) -> void:
	if now < 0: now = Time.get_ticks_msec()
	_observe_gap(now)
	var missed := _gap_pending and now <= _focus_replay_until
	var focus_changed := _background != value or missed
	if not focus_changed and _hidden == hidden: return
	_hidden = hidden
	# A replayed gain may arm a retry, but cannot end verification early.
	if value and _pending_input_ms >= 0: _collect_activity(now)
	if value or _background:
		_focus = Focus.BACKGROUND if value else Focus.FOREGROUND
		_next_focus_check = now + FOCUS_CHECK_MS
	_gap_pending = false
	if not is_instance_valid(client) or policy == null: return
	_last_ready_frame = now if client.is_ready() else -1
	if focus_changed:
		if value and _activity_input != null: _activity_input.reset()
		client._world_focus_changed(value, missed, now)
	_report(now, true)

func _receive_hello(peer: int, packet: PackedByteArray) -> void:
	if not multiplayer.is_server() or not is_instance_valid(service): return
	if packet.size() == BACKGROUND_PREFIX.length() + 33:
		if packet[-1] > 1 or packet.slice(0, BACKGROUND_PREFIX.length()).get_string_from_ascii() != BACKGROUND_PREFIX: return
		service.accept_background(peer, packet.slice(BACKGROUND_PREFIX.length(), -1).get_string_from_ascii(), packet[-1] == 1)
		return
	if packet.size() != HELLO_PREFIX.length() + 32: return
	if packet.slice(0, HELLO_PREFIX.length()).get_string_from_ascii() != HELLO_PREFIX: return
	var request := packet.slice(HELLO_PREFIX.length()).get_string_from_ascii()
	if not request.is_valid_hex_number(false): return
	service.hello(peer, request)

static func ensure(host: Node) -> Node:
	var existing := host.get_tree().root.get_node_or_null(NodePath(NODE_NAME))
	if existing != null: return existing if existing.get_script() == load(SCRIPT_PATH) else null
	if is_instance_valid(_pending) and not _pending.is_queued_for_deletion(): return _pending
	_pending = load(SCRIPT_PATH).new()
	_pending.name = NODE_NAME
	_pending.process_mode = Node.PROCESS_MODE_ALWAYS
	host.get_tree().root.add_child.call_deferred(_pending)
	return _pending

func bind_client(owner: GameSession) -> void:
	_binding += 1
	client = owner
	_entry_scene = str(ProjectSettings.get_setting("application/run/main_scene", ""))
	_departure_done = false
	_departure_confirmed = false
	_reentering = false
	_reentry_error = false
	reset_gap()
	policy = owner._retry_policy if owner._retry_policy != null else Policy.new()
	connection_changed()
	if owner.is_ready(): session_ready()
	_warning = 0
	if _activity_input == null:
		_activity_input = PlayerInputRuntime.bind_player_input("activity", self, {"active":_accepts_input}) as Node
	_ensure_host_activity(true)
	_notice = ""
	_refresh_notice()

# Admission and a subsequent failure can precede the next resident frame.
func session_ready() -> void:
	var now := Time.get_ticks_msec()
	if policy.last_activity_ms < 0: policy.start(now)
	if _last_ready_frame < 0: _last_ready_frame = now
	if _background: client._world_focus_changed(true, false, now)

func _accepts_input(now := Time.get_ticks_msec()) -> bool:
	# The provider stores this event only after admission. Reset stale input
	# first, even when the first event precedes the first resumed frame.
	if not is_instance_valid(client) or not client.is_ready(): return false
	# A controller can deliver input before the next focus notification.
	if _uses_window_focus() and not _probe_focus(now): return false
	if not _accepts_activity(): return false
	_observe_gap(now)
	_pending_input_ms = now
	return true

func _accepts_activity() -> bool:
	return not _background and is_instance_valid(client) and client.is_ready() and policy != null and policy.last_activity_ms >= 0 and not policy.expired

func _accepts_host_activity(now: int) -> bool:
	if _suspended or _hidden: return false
	if not is_instance_valid(client) or not client.is_ready() or policy == null or policy.last_activity_ms < 0 or policy.expired: return false
	if _uses_window_focus():
		if OS.has_feature("web"):
			var state := WebVisibility.page_state(true, _after_gap(now))
			if state != WebVisibility.Page.VISIBLE and state != WebVisibility.Page.FOCUSED: return false
		elif _hidden_check.call():
			return false
	return true

static func _valid_host_sequence(value: Variant) -> bool:
	return value is int and value >= 0 \
		or value is float and value >= 0.0 and value <= 9007199254740991.0 and floorf(value) == value

func _ensure_host_activity(force := false, now := Time.get_ticks_msec()) -> void:
	if not force and now < _next_host_activity_check: return
	_next_host_activity_check = now + HOST_ACTIVITY_POLL_MS
	if is_instance_valid(_host_activity_channel):
		if Launch.matches(_host_activity_host, _host_activity_generation): return
		_close_host_activity()
	elif typeof(_host_activity_channel) != TYPE_NIL:
		_host_activity_channel = null
		_host_activity_sub = ""
		_host_activity_sequence = -1
	elif _host_activity_unsupported:
		if typeof(_host_activity_host) == TYPE_NIL:
			if Launch.host() == null:
				_ensure_web_host_activity(now)
				return
		elif Launch.matches(_host_activity_host, _host_activity_generation):
			_ensure_web_host_activity(now)
			return
		_host_activity_unsupported = false
	var host: Variant = Launch.host()
	var context := Launch.context()
	var generation: Variant = context.get("generation")
	var same_host: bool = (typeof(_host_activity_host) == TYPE_NIL and host == null) or (is_instance_valid(_host_activity_host) and host == _host_activity_host)
	if not same_host or generation != _host_activity_generation:
		_close_host_activity()
		_host_activity_host = host
		_host_activity_generation = generation
		_host_activity_retry_ms = 0
		_host_activity_unsupported = false
	if not is_instance_valid(host) or generation == null:
		_host_activity_unsupported = true
		_ensure_web_host_activity(now)
		return
	var topics: Variant = context.get("event_topics")
	var spec: Variant = topics.get(HOST_ACTIVITY_TOPIC) if topics is Dictionary else null
	if not spec is Dictionary or spec.get("direction") != "host_to_sdk" \
			or spec.get("version") != HOST_ACTIVITY_VERSION or not host.has_method("create_event_channel"):
		_host_activity_unsupported = true
		_ensure_web_host_activity(now)
		return
	if now < _host_activity_retry_ms: return
	_host_activity_retry_ms = now + HOST_ACTIVITY_RETRY_MS
	var channel: Variant = host.call("create_event_channel")
	if not is_instance_valid(channel) or not channel.has_signal("event_received") \
			or not channel.has_method("subscribe") or not channel.has_method("unsubscribe") or not channel.has_method("close"):
		return
	if not Launch.matches(host, generation) or not is_instance_valid(_host_activity_host) or _host_activity_host != host or _host_activity_generation != generation:
		channel.call("close")
		return
	var reply: Variant = channel.call("subscribe", HOST_ACTIVITY_TOPIC, HOST_ACTIVITY_VERSION)
	if not is_instance_valid(channel) or not Launch.matches(host, generation) \
			or not is_instance_valid(_host_activity_host) or _host_activity_host != host or _host_activity_generation != generation \
			or is_instance_valid(_host_activity_channel) \
			or not reply is Dictionary or reply.get("ok") != true \
			or reply.get("version") != HOST_ACTIVITY_VERSION or reply.get("generation") != generation \
			or not reply.get("subscription_id") is String or reply.subscription_id.is_empty() \
			or not _valid_host_sequence(reply.get("sequence")):
		if is_instance_valid(channel): channel.call("close")
		return
	_close_web_host_activity()
	_host_activity_retry_ms = 0
	_host_activity_channel = channel
	_host_activity_sub = reply.subscription_id
	_host_activity_sequence = int(reply.sequence)
	_host_activity_channel.connect("event_received", _on_host_activity_event)

func _default_web_host_bridge() -> GameWaveHostBridge:
	if not OS.has_feature("web") or not WebHost.is_configured():
		return null
	return await GameWave.host_bridge()

func _ensure_web_host_activity(now := Time.get_ticks_msec()) -> void:
	if _web_host_activity_sub > 0:
		if is_instance_valid(_web_host_bridge) and not _web_host_bridge._closed:
			return
		_close_web_host_activity()
	if _web_host_activity_attaching or _web_host_activity_unsupported or not is_inside_tree():
		return
	if now < _web_host_activity_retry_ms:
		return
	if _web_bridge_provider == _default_web_host_bridge and (not OS.has_feature("web") or not WebHost.is_configured()):
		_web_host_activity_unsupported = true
		return
	_attach_web_host_activity()

func _schedule_web_host_activity_retry() -> void:
	_web_host_activity_retry_ms = Time.get_ticks_msec() + _web_host_activity_retry_delay_ms
	_web_host_activity_retry_delay_ms = mini(_web_host_activity_retry_delay_ms * 2, HOST_ACTIVITY_MAX_RETRY_MS)

func _attach_web_host_activity() -> void:
	_web_host_activity_attaching = true
	_web_host_activity_epoch += 1
	var epoch := _web_host_activity_epoch
	var raw: Variant = await _web_bridge_provider.call()
	if epoch != _web_host_activity_epoch or not is_inside_tree() or is_instance_valid(_host_activity_channel):
		if epoch == _web_host_activity_epoch:
			_web_host_activity_attaching = false
		return
	if typeof(_host_activity_host) != TYPE_NIL and not Launch.matches(_host_activity_host, _host_activity_generation):
		_web_host_activity_attaching = false
		return
	var bridge := raw as GameWaveHostBridge
	if not is_instance_valid(bridge) or bridge._closed or bridge.capabilities.get("extensions.host_events") != 1 \
			or (bridge._managed and (not (bridge._web_call.is_valid() and bridge._web_host_events) \
			or not Launch.matches(bridge._native_host, bridge._launch_generation))):
		_web_host_activity_attaching = false
		_web_host_activity_unsupported = true
		return
	# Discover the host event catalog before subscribing so older Web hosts that
	# advertise extensions.host_events without host.user_activity do not retain a
	# queued subscription or keep GameWaveHostBridge._process() spinning.
	var events: Dictionary = await bridge.list_host_events()
	if epoch != _web_host_activity_epoch or not is_inside_tree() or is_instance_valid(_host_activity_channel):
		if epoch == _web_host_activity_epoch:
			_web_host_activity_attaching = false
		return
	_web_host_activity_attaching = false
	if typeof(_host_activity_host) != TYPE_NIL and not Launch.matches(_host_activity_host, _host_activity_generation):
		return
	if not is_instance_valid(bridge) or bridge._closed \
			or (bridge._managed and not Launch.matches(bridge._native_host, bridge._launch_generation)):
		_web_host_activity_unsupported = true
		return
	var supported: bool = events.get(HOST_ACTIVITY_TOPIC) == HOST_ACTIVITY_VERSION \
			or (bridge._event_catalog_known and bridge._event_catalog.get(HOST_ACTIVITY_TOPIC) == HOST_ACTIVITY_VERSION)
	if not supported:
		if bridge._event_catalog_known:
			_web_host_activity_unsupported = true
		else:
			_schedule_web_host_activity_retry()
		return
	var sub := bridge.subscribe(HOST_ACTIVITY_TOPIC, _on_web_host_activity_event, HOST_ACTIVITY_VERSION)
	if sub <= 0:
		if not bridge._closed and (not bridge._event_catalog_known or bridge._event_catalog.get(HOST_ACTIVITY_TOPIC) == HOST_ACTIVITY_VERSION):
			_schedule_web_host_activity_retry()
		else:
			_web_host_activity_unsupported = true
		return
	_web_host_activity_retry_ms = 0
	_web_host_activity_retry_delay_ms = HOST_ACTIVITY_RETRY_MS
	_web_host_bridge = bridge
	_web_host_activity_sub = sub
	_web_host_activity_sequence = 0

func _close_web_host_activity() -> void:
	_web_host_activity_epoch += 1
	_web_host_activity_attaching = false
	_web_host_activity_unsupported = false
	_web_host_activity_retry_ms = 0
	_web_host_activity_retry_delay_ms = HOST_ACTIVITY_RETRY_MS
	var bridge := _web_host_bridge
	var sub := _web_host_activity_sub
	_web_host_bridge = null
	_web_host_activity_sub = 0
	_web_host_activity_sequence = 0
	if sub > 0 and is_instance_valid(bridge):
		bridge.unsubscribe(sub)

func _close_host_activity() -> void:
	_close_web_host_activity()
	var channel: Variant = _host_activity_channel
	var subscription := _host_activity_sub
	_host_activity_channel = null
	_host_activity_host = null
	_host_activity_generation = null
	_host_activity_sub = ""
	_host_activity_sequence = -1
	_host_activity_retry_ms = 0
	_next_host_activity_check = 0
	_host_activity_unsupported = false
	if not is_instance_valid(channel): return
	if channel.is_connected("event_received", _on_host_activity_event):
		channel.disconnect("event_received", _on_host_activity_event)
	if not subscription.is_empty() and channel.has_method("unsubscribe"):
		channel.call("unsubscribe", subscription)
	if channel.has_method("close"):
		channel.call("close")

func _on_host_activity_event(event: Variant) -> void:
	if _host_activity_sub.is_empty() or not event is Dictionary: return
	if event.get("topic") != HOST_ACTIVITY_TOPIC or event.get("version") != HOST_ACTIVITY_VERSION \
			or event.get("generation") != _host_activity_generation \
			or event.get("subscription_id") != _host_activity_sub \
			or not event.get("payload") is Dictionary:
		return
	if not Launch.matches(_host_activity_host, _host_activity_generation):
		_close_host_activity()
		return
	if not _valid_host_sequence(event.get("sequence")): return
	var sequence := int(event.sequence)
	if sequence <= _host_activity_sequence: return
	_host_activity_sequence = sequence
	if event.get("initial", false) == true: return
	_record_host_activity(Time.get_ticks_msec())

func _on_web_host_activity_event(payload: Variant) -> void:
	if _web_host_activity_sub <= 0 or not payload is Dictionary: return
	if not is_instance_valid(_web_host_bridge) or _web_host_bridge._closed:
		_close_web_host_activity()
		return
	if not _valid_host_sequence(payload.get("sequence")): return
	var sequence := int(payload.sequence)
	if sequence <= _web_host_activity_sequence: return
	_web_host_activity_sequence = sequence
	if payload.get("initial", false) == true: return
	_record_host_activity(Time.get_ticks_msec())

func _record_host_activity(now: int) -> void:
	if not _accepts_host_activity(now): return
	_observe_gap(now)
	if expire_if_due() or policy.due(now): return
	if policy.touch(now):
		_dirty = true
		_set_warning(policy.warning(now))
		if is_instance_valid(client): _report(now)

func _clear_input() -> void:
	_pending_input_ms = -1
	_dirty = false
	if _activity_input != null: _activity_input.reset()

func connection_changed() -> void:
	# Keep the inactivity deadline across reconnect/transfer, but fence replies
	# from the previous transport and renegotiate the current server token.
	_token = ""
	_paused_token = ""
	_clear_input()
	_request_token = Crypto.new().generate_random_bytes(16).hex_encode()
	_next_report = 0

func _process(_delta: float) -> void:
	if not is_inside_tree(): return
	if is_instance_valid(_notice_layer) and _notice_layer.visible:
		var viewport := get_viewport()
		if viewport is Window and (viewport as Window).size != _last_notice_window_size:
			_resize_notice()
	var now := Time.get_ticks_msec()
	if not is_instance_valid(client) or policy == null:
		_set_warning(0)
		return
	_observe_frame(now)
	if now >= _next_host_activity_check:
		_ensure_host_activity(false, now)
	# The resident endpoint runs even while the game scene is paused.
	client._poll_world_resume(now)
	_collect_activity(now)
	if not client._can_leave_for_inactivity():
		_set_warning(0)
		return
	if policy.last_activity_ms < 0: return
	if expire_if_due(): return
	_set_warning(policy.warning(now))
	_report(now)

# A provisional positive can admit a real press, but cannot restart a scene.
func verifying_focus() -> bool:
	return _focus == Focus.VERIFYING

func confirm_foreground() -> bool:
	return _focus == Focus.FOREGROUND and (not _uses_window_focus() or _probe_focus(Time.get_ticks_msec(), true))

func _collect_activity(now: int) -> void:
	if _activity_input == null or not is_inside_tree(): return
	# The provider returns the poll time for a held control. During review,
	# consume only a newly admitted event, at its actual admission time.
	if _focus == Focus.VERIFYING and _pending_input_ms < 0: return
	var held_only := _pending_input_ms < 0
	var sample_at := now if held_only else _pending_input_ms
	_pending_input_ms = -1
	var latest: int = _activity_input.take_activity(sample_at)
	if latest < 0 or not _accepts_activity(): return
	# A held control can outlive focus between two periodic probes.
	if held_only and _uses_window_focus() and not _probe_focus(now): return
	if latest >= policy.last_activity_ms and policy.touch(latest):
		_dirty = true

# A replacement Player on the same transport gets a new token. Keep the
# local pause until a fresh report or a successful wake, even on send failure.
func _needs_background_report() -> bool:
	return _paused_token != (_token if _hidden else "")

func _report(now: int, immediate := false) -> void:
	if not client.is_ready() or (not immediate and now < _next_report): return
	if immediate:
		if _pending_input_ms >= 0: _collect_activity(now)
		if policy.expired or policy.due(now): return
	if not _connected() or multiplayer.is_server(): return
	if _token.is_empty():
		_next_report = now + REPORT_INTERVAL_MS
		# Older servers ignore an unknown raw-packet prefix without resolving a new RPC path.
		multiplayer.send_bytes((HELLO_PREFIX + _request_token).to_ascii_buffer(), 1, MultiplayerPeer.TRANSFER_MODE_RELIABLE)
		return
	# Retry age does not imply a frame gap. Only a real gap or identity
	# change invalidates pending input before a successful submission.
	if not _dirty and not _needs_background_report(): return
	_next_report = now + REPORT_INTERVAL_MS
	# Reliable control and activity use the same ordered channel. A failed
	# wake may still be pending when the player immediately switches away.
	# Submit at most one wake, one real input and one pause, in that order.
	if not _paused_token.is_empty() and (not _hidden or _dirty):
		if not _send_background(false): return
	if _dirty:
		if rpc_id(1, &"_activity", _token) != OK: return
		_dirty = false
	if _hidden and _needs_background_report(): _send_background(true)

func _send_background(value: bool) -> bool:
	var wire := (BACKGROUND_PREFIX + _token).to_ascii_buffer()
	wire.append(int(value))
	if multiplayer.send_bytes(wire, 1, MultiplayerPeer.TRANSFER_MODE_RELIABLE) != OK: return false
	_paused_token = _token if value else ""
	if is_instance_valid(client.transport): client.transport._set_peer_background(1, value)
	if not value and not _hidden: client._publication_resumed(Time.get_ticks_msec())
	return true

func expire_if_due() -> bool:
	if policy == null or not is_instance_valid(client) or not policy.due(Time.get_ticks_msec()): return false
	if not policy.expired:
		# A late transport event can outlive a terminal disconnect. Keep its
		# retry action until a session can actually start idle departure.
		if not client._can_leave_for_inactivity(): return false
		policy.expired = true
		_warning = 0
		_notice = "expired"
		_refresh_notice()
		var lifetime := weakref(self)
		var owner := weakref(client)
		client._leave_for_inactivity()
		# Synchronous preference observers may destroy the game while this
		# resident notice survives. A replacement client owns its own notice.
		if lifetime.get_ref() != null and owner.get_ref() == null and not is_instance_valid(client):
			_departure_done = true
			_refresh_notice()
			_focus_action.call_deferred()
	return true

func _set_warning(seconds: int) -> void:
	if _warning == seconds: return
	_warning = seconds
	if _notice != "expired": _notice = "warning" if seconds > 0 else ""
	_refresh_notice()
	if is_instance_valid(client): client.inactivity_warning.emit(seconds)

func _refresh_notice() -> void:
	if not is_inside_tree(): return
	if _notice.is_empty():
		if is_instance_valid(_notice_layer): _notice_layer.hide()
		_sync_input_shield()
		return
	if not is_instance_valid(_banner):
		_notice_layer = CanvasLayer.new()
		add_child(_notice_layer)
		_cover = ColorRect.new()
		_cover.color = GameWaveTheme.INK
		_notice_layer.add_child(_cover)
		_cover.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_notice_center = CenterContainer.new()
		_notice_layer.add_child(_notice_center)
		_notice_center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		GameWaveTheme.apply(_notice_center)
		_notice_base_theme = _notice_center.theme
		_panel = PanelContainer.new()
		_notice_center.add_child(_panel)
		_notice_margin = MarginContainer.new()
		for side: String in ["left", "top", "right", "bottom"]:
			_notice_margin.add_theme_constant_override("margin_" + side, 24)
		_panel.add_child(_notice_margin)
		_notice_content = VBoxContainer.new()
		_notice_content.add_theme_constant_override("separation", 20)
		_notice_margin.add_child(_notice_content)
		_banner = Label.new()
		_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_banner.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_notice_content.add_child(_banner)
		SdkText.bind_layout(_banner)
		SdkText.assign(_banner, "text", func() -> String:
			if _notice != "expired":
				return SdkText.text("sdk.inactivity.warning", "Inactive: disconnecting in {seconds}s. Interact to stay connected.", {"seconds": _warning})
			var message := SdkText.text("sdk.inactivity.reentry_failed", "Could not reopen the game. Please try again.") if _reentry_error else SdkText.text("sdk.inactivity.expired", "Disconnected due to inactivity. Join again when you are ready.")
			if _departure_done and not _departure_confirmed:
				message += "\n" + SdkText.text("sdk.inactivity.unconfirmed", "The server has not confirmed your departure.")
			return message)
		_action = Button.new()
		_action.custom_minimum_size.y = 44
		_notice_content.add_child(_action)
		SdkText.assign(_action, "text", func() -> String:
			if _notice != "expired":
				return SdkText.text("sdk.inactivity.continue", "Keep playing")
			if not _departure_done:
				return SdkText.text("sdk.inactivity.leaving", "Leaving…")
			if _reentering:
				return SdkText.text("sdk.inactivity.reentering", "Re-entering…")
			return SdkText.text("sdk.inactivity.reenter", "Re-enter game"))
		_action.pressed.connect(_activate_notice)
	_bind_notice_viewport()
	# A game's on_failed handler can mount a layer-100 retry screen after us.
	# Keep the terminal action above both that screen and connection UI (110).
	_notice_layer.layer = 111 if _notice == "expired" else 100
	_cover.visible = _notice == "expired"
	_notice_layer.show()
	_action.disabled = _notice == "expired" and (not _departure_done or _reentering)
	# Reapply the binding so the countdown updates without rebuilding controls.
	var binding: Node = _banner.get_meta("_sdk_text_text")
	binding.refresh()
	var action_binding: Node = _action.get_meta("_sdk_text_text")
	action_binding.refresh()
	_resize_notice()
	_sync_input_shield()

func _can_shield_input() -> bool:
	if not is_inside_tree() or _notice.is_empty() or not is_instance_valid(_notice_layer) \
			or not _notice_layer.visible or _notice_layer.is_queued_for_deletion() \
			or not is_instance_valid(_action) or _action.is_queued_for_deletion() \
			or not _action.is_visible_in_tree():
		return false
	var node: Node = self
	while node != null:
		if node.is_queued_for_deletion():
			return false
		node = node.get_parent()
	return true

func _sync_input_shield() -> void:
	var active := _can_shield_input()
	var modal := _notice == "expired"
	var shield_layer := _notice_layer.layer if is_instance_valid(_notice_layer) else (111 if modal else 100)
	NoticeInputShield.sync(get_viewport() if active else null, self, active, shield_layer, modal, _action, _can_shield_input)

func _bind_notice_viewport() -> void:
	var viewport := get_viewport()
	if _notice_viewport == viewport: return
	_unbind_notice_viewport()
	_notice_viewport = viewport
	if not is_instance_valid(_notice_viewport): return
	if not _notice_viewport.size_changed.is_connected(_resize_notice):
		_notice_viewport.size_changed.connect(_resize_notice)
	if _notice_viewport is Window and not (_notice_viewport as Window).dpi_changed.is_connected(_resize_notice):
		(_notice_viewport as Window).dpi_changed.connect(_resize_notice)
	if not i18n.language_changed.is_connected(_resize_notice):
		i18n.language_changed.connect(_resize_notice, CONNECT_DEFERRED)

func _unbind_notice_viewport() -> void:
	if i18n.language_changed.is_connected(_resize_notice):
		i18n.language_changed.disconnect(_resize_notice)
	if not is_instance_valid(_notice_viewport):
		_notice_viewport = null
		return
	if _notice_viewport.size_changed.is_connected(_resize_notice):
		_notice_viewport.size_changed.disconnect(_resize_notice)
	if _notice_viewport is Window and (_notice_viewport as Window).dpi_changed.is_connected(_resize_notice):
		(_notice_viewport as Window).dpi_changed.disconnect(_resize_notice)
	_notice_viewport = null

func _apply_notice_scale(scale: float) -> void:
	if not is_equal_approx(scale, _notice_scale):
		_notice_scale = scale
		if is_instance_valid(_notice_center) and _notice_base_theme != null:
			_notice_center.theme = OverlayScale.scale_theme(_notice_base_theme, scale)
	if is_instance_valid(_notice_margin):
		var inset := roundi(24.0 * scale)
		for side: String in ["left", "top", "right", "bottom"]:
			_notice_margin.add_theme_constant_override("margin_" + side, inset)
	if is_instance_valid(_notice_content):
		_notice_content.add_theme_constant_override("separation", roundi(20.0 * scale))
	if is_instance_valid(_action):
		_action.custom_minimum_size.y = roundi(44.0 * scale)

func _resize_notice() -> void:
	if not is_inside_tree() or not is_instance_valid(_panel): return
	var viewport := get_viewport()
	if viewport == null: return
	if viewport is Window: _last_notice_window_size = (viewport as Window).size
	var viewport_size := viewport.get_visible_rect().size
	var scale := OverlayScale.fit_scale(
		_panel, _banner, _action, 480.0, 48.0, 0.0,
		viewport_size, OverlayScale.resolve(viewport), _apply_notice_scale)
	_panel.custom_minimum_size.x = minf(480.0 * scale, maxf(100.0 * scale, viewport_size.x - 48.0 * scale))

func departure_finished(owner: GameSession, confirmed: bool) -> void:
	if client != owner or _notice != "expired": return
	_departure_done = true
	_departure_confirmed = confirmed
	_refresh_notice()
	_focus_action.call_deferred()

func _focus_action() -> void:
	if _notice == "expired" and _departure_done and not _reentering \
			and is_inside_tree() and is_instance_valid(_action) and _action.is_inside_tree():
		if Input.mouse_mode in [Input.MOUSE_MODE_CAPTURED, Input.MOUSE_MODE_HIDDEN, Input.MOUSE_MODE_CONFINED_HIDDEN]:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		_action.grab_focus()

func _activate_notice() -> void:
	if _notice != "expired":
		var now := Time.get_ticks_msec()
		# UI activation can bypass the Player's normal activity callback.
		if _background or (_uses_window_focus() and not _probe_focus(now, true)): return
		if not expire_if_due() and policy != null:
			if policy.touch(now):
				_dirty = true
			_set_warning(0)
			if is_instance_valid(client): _report(now, true)
		return
	if not _departure_done or _reentering: return
	var binding := _binding
	_reentering = true
	_reentry_error = false
	_refresh_notice()
	_restart_entry.call_deferred(binding)

func _restart_entry(binding: int) -> void:
	# The endpoint outlives the departing client. A new binding supersedes
	# queued clicks even when both entries use the same scene and policy.
	if binding != _binding or not _reentering or _notice != "expired" or not _departure_done or not is_inside_tree(): return
	var tree := get_tree()
	if tree == null: return
	# Restart the game entry scene instead of creating a hidden GameSession:
	# each game's normal startup reattaches its own state and signal handlers.
	# No game-specific callback, scene path, credentials or World ID is needed.
	var scene: Node
	if not _entry_scene.is_empty() and ResourceLoader.exists(_entry_scene, "PackedScene"):
		var packed := load(_entry_scene) as PackedScene
		if packed != null and packed.can_instantiate():
			scene = packed.instantiate()
	if binding != _binding or not _reentering or _notice != "expired" or not _departure_done or not is_inside_tree() or get_tree() != tree:
		if scene != null: scene.free()
		return
	var result := ERR_FILE_NOT_FOUND
	if scene != null:
		ConnectionNotice.arm_retry(scene)
		result = tree.change_scene_to_node(scene)
		if result != OK:
			ConnectionNotice.clear_retry(scene)
			scene.free()
	if binding != _binding:
		return
	if result != OK:
		_reentering = false
		_reentry_error = true
		_refresh_notice()
		return
	# Scene replacement retains SceneTree.pause; the old game's pause menu must
	# not freeze a fresh entry. The SDK dialog itself always remains interactive.
	tree.paused = false
	_notice = ""
	_refresh_notice()

func _connected() -> bool:
	return is_inside_tree() and multiplayer.multiplayer_peer != null and not multiplayer.multiplayer_peer is OfflineMultiplayerPeer and multiplayer.multiplayer_peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED

func publish_policy(peer: int, request_token: String, token: String, timeout_ms: int, warning_ms: int) -> void:
	if _connected() and multiplayer.is_server() and peer in multiplayer.get_peers():
		_configure.rpc_id(peer, request_token, token, timeout_ms, warning_ms)

func expire_peer(peer: int, token: String) -> void:
	if _connected() and multiplayer.is_server() and peer in multiplayer.get_peers():
		_expired.rpc_id(peer, token)

@rpc("any_peer", "call_remote", "reliable")
func _hello(request_token: String) -> void:
	if is_instance_valid(service) and multiplayer.is_server():
		service.hello(multiplayer.get_remote_sender_id(), request_token)

@rpc("authority", "call_remote", "reliable")
func _configure(request_token: String, token: String, timeout_ms: int, warning_ms: int) -> void:
	if not is_instance_valid(client) or not client.is_ready() or policy == null or policy.expired: return
	if request_token != _request_token: return
	if token.length() != 32 or timeout_ms <= 0 or timeout_ms > Policy.TIMEOUT_MS or warning_ms < 0 or warning_ms > mini(timeout_ms, Policy.WARNING_MS): return
	if not _token.is_empty() and _token != token: _clear_input()
	_token = token
	_next_report = 0
	policy.timeout_ms = timeout_ms
	policy.warning_ms = warning_ms

@rpc("any_peer", "call_remote", "reliable")
func _activity(token: String) -> void:
	if is_instance_valid(service) and multiplayer.is_server():
		service.accept_activity(multiplayer.get_remote_sender_id(), token)

@rpc("authority", "call_remote", "reliable")
func _expired(token: String) -> void:
	if not is_instance_valid(client) or policy == null or token != _token or _token.is_empty(): return
	if not client._can_leave_for_inactivity(): return
	policy.last_activity_ms = Time.get_ticks_msec() - policy.timeout_ms
	expire_if_due()

func _enter_tree() -> void:
	if is_node_ready() and not _notice.is_empty():
		_bind_notice_viewport()
		_resize_notice()
		_sync_input_shield()

func _exit_tree() -> void:
	NoticeInputShield.detach(self)
	_close_host_activity()
	if _stop_visibility.is_valid():
		_stop_visibility.call()
		_stop_visibility = Callable()
	if is_instance_valid(_lifecycle_source) and _lifecycle_source.lifecycle_event.is_connected(_on_lifecycle):
		_lifecycle_source.lifecycle_event.disconnect(_on_lifecycle)
	_lifecycle_source = null
	_unbind_notice_viewport()
	if _api != null and _api.peer_packet.is_connected(_receive_hello):
		_api.peer_packet.disconnect(_receive_hello)
	if _pending == self: _pending = null
