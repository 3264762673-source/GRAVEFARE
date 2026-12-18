## Internal resident inactivity endpoint, shared by client and server packs.
## Uses verified Player incarnations and server-issued tokens; heartbeats and
## neutral synchronization packets are deliberately unrelated to activity.
extends Node

const Policy := preload("./inactivity_policy.gd")
const NODE_NAME := "GameWaveInactivity"
const SCRIPT_PATH := "res://addons/gamewave_sdk/session/inactivity_channel.gd"
const REPORT_INTERVAL_MS := 1000
const HELLO_PREFIX := "GWIH1\n"
const BACKGROUND_PREFIX := "GWIB1\n"
const RESUME_WINDOW_MS := 10000
const MISSED_FOCUS_GAP_MS := 6000
const VISIBILITY_DISPATCH_MS := 1000
const FOCUS_CHECK_MS := 250
const WebVisibility := preload("../platform/adapters/godot/web_visibility.gd")
var _foreground_check: Callable = _window_focused
var _verify_loss_until := -1
var _pending_input_ms := -1
var _next_focus_check := 0
var _background := false
var _web_blurred := false
var _paused_token := ""
var _resume_until := -1
var _resume_eligible := false
var _last_ready_frame := -1
var _gap_until := -1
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
var _notice_root: Control
const PlayerInputRuntime := preload("res://addons/gamewave_sdk/platform/adapters/godot/player_input_runtime.gd")
var _activity_input: Node
var _notice := ""
var _action: Button
var _panel: PanelContainer
var _entry_scene := ""
var _departure_done := false
var _reentering := false
var _reentry_error := false
var _api: MultiplayerAPI

func _ready() -> void:
	_api = multiplayer
	_api.peer_packet.connect(_receive_hello)
	# The platform also observes browser visibility generations between frames.
	var platform := get_node_or_null("/root/Platform")
	if platform != null and "application" in platform and is_instance_valid(platform.application) and platform.application.has_signal("lifecycle_event"):
		platform.application.lifecycle_event.connect(_on_lifecycle)
		if "is_background" in platform and platform.is_background: _background = true

func _uses_window_focus() -> bool:
	return OS.has_feature("web") or not OS.has_feature("mobile")

func _on_lifecycle(event: String, _details: Dictionary) -> void:
	# Native mobile pause and resume are handled by the OS notifications.
	if not _uses_window_focus(): return
	match event:
		"app_background": _focus_changed(false)
		"app_foreground": _focus_changed(true)

func _notification(what: int) -> void:
	# Send synchronously: the next animation frame may only run on return.
	match what:
		NOTIFICATION_APPLICATION_PAUSED: _set_background(true)
		NOTIFICATION_APPLICATION_RESUMED:
			if OS.has_feature("web"): _focus_changed(true)
			else: _set_background(false)
		NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_WM_WINDOW_FOCUS_OUT:
			if _uses_window_focus(): _window_focus_lost()
		NOTIFICATION_APPLICATION_FOCUS_IN, NOTIFICATION_WM_WINDOW_FOCUS_IN:
			if _uses_window_focus():
				_web_blurred = false
				_focus_changed(true)

func _window_focus_lost() -> void:
	# During a genuine blur the window snapshot can still report focus until
	# this callback returns. Only a recent frame gap permits replay filtering.
	var now := Time.get_ticks_msec()
	_observe_gap(now)
	if not _background and now <= _focus_replay_until and _foreground_confirmed():
		# Neither this callback nor the next frame proves the snapshot is
		# current. Keep the binding but freeze held-only samples until stable.
		_verify_loss_until = now + VISIBILITY_DISPATCH_MS
		_next_focus_check = now
		_web_blurred = OS.has_feature("web")
		# This may be the last callback before another long interruption.
		_flush_before_pause(now)
		return
	# Web can report a focused Window even after its canvas lost focus.
	# A host visibility update alone cannot contradict that blur.
	_web_blurred = OS.has_feature("web")
	_set_background(true, now)

func _focus_changed(entering: bool) -> void:
	# A delayed loss can arrive after the first resumed button press.
	# Conversely, a visible page can still be in an unfocused window.
	if not _foreground_confirmed(): _set_background(true)
	elif entering: _set_background(false)

func cancel_resume() -> void:
	_resume_eligible = false
	_resume_until = -1
	_last_ready_frame = -1
	_gap_until = -1
	_focus_replay_until = -1

func _window_focused() -> bool:
	if DisplayServer.get_name() == "headless" or not is_inside_tree(): return false
	var window := get_window()
	if window == null or window.mode == Window.MODE_MINIMIZED: return false
	if not window.has_focus():
		# A backend that actually observes the loss can also prove the
		# next return without a matching focus-in notification.
		_web_blurred = false
		return false
	return true

func _foreground_confirmed() -> bool:
	if not _foreground_check.call(): return false
	if OS.has_feature("web") and not WebVisibility.page_in_foreground(_web_blurred): return false
	_web_blurred = false
	return true

# End the old input sample exactly once. The first meaningful event may run
# before the first resumed frame. The provider invokes us before storing it.
func _observe_gap(now: int) -> void:
	if _last_ready_frame < 0 or now - _last_ready_frame < MISSED_FOCUS_GAP_MS: return
	_last_ready_frame = now
	# Several signal sources can replay the same interruption. Consuming
	# the one retry opportunity must not invalidate their shared deadline.
	_focus_replay_until = now + VISIBILITY_DISPATCH_MS
	if not _background: _gap_until = _focus_replay_until
	_clear_input()

func _observe_frame(now: int) -> void:
	# Recheck on the first frame, periodically, and once at or after the
	# deadline even if frames stopped again. A positive first frame can lag.
	if _verify_loss_until >= 0 and (now >= _next_focus_check or now >= _verify_loss_until):
		_next_focus_check = now + FOCUS_CHECK_MS
		if not _foreground_confirmed(): _set_background(true, now)
		elif now >= _verify_loss_until: _verify_loss_until = -1
	# Only desktop and Web can recover missed gains from window evidence.
	if _background and _uses_window_focus() and now >= _next_focus_check:
		_next_focus_check = now + FOCUS_CHECK_MS
		if _foreground_confirmed(): _set_background(false, now)
	# A Web visibility generation can arrive on the next platform poll after
	# multiplayer already signalled failure. A frame gap alone never retries.
	_observe_gap(now)
	if client.is_ready():
		if _background and _last_ready_frame < 0: _resume_eligible = client._can_resume_world()
		_last_ready_frame = now
	else:
		_last_ready_frame = -1

func _set_background(value: bool, now: int = -1) -> void:
	if now < 0: now = Time.get_ticks_msec()
	# Either a single focus-in or a delayed background/foreground pair can
	# consume this gap once, before or just after the first resumed frame.
	_observe_gap(now)
	var missed := not _background and now <= _gap_until
	if _background == value and not missed: return
	# Only events admitted since the previous sample belong to this edge.
	# A duplicate notification must never sample a held control again.
	if _pending_input_ms >= 0: _collect_activity(now)
	if value: _verify_loss_until = -1
	_background = value
	_next_focus_check = now + FOCUS_CHECK_MS
	_gap_until = -1
	if not is_instance_valid(client) or policy == null: return
	# A pause may be the last callback before processing stops completely.
	_last_ready_frame = now if client.is_ready() else -1
	if missed or (value and client.is_ready()): _resume_eligible = client._can_resume_world()
	if value:
		_resume_until = -1
		if _activity_input != null: _activity_input.reset()
	else:
		_resume_until = now + RESUME_WINDOW_MS
	if not client.is_ready() or policy.expired or policy.due(now): return
	_next_report = 0
	_report(now)

func _flush_before_pause(now: int) -> void:
	if not _accepts_activity(): return
	if _pending_input_ms >= 0: _collect_activity(now)
	if not _dirty or policy.due(now): return
	_next_report = 0
	_report(now)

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
	client = owner
	_entry_scene = str(ProjectSettings.get_setting("application/run/main_scene", ""))
	_departure_done = false
	_reentering = false
	_reentry_error = false
	cancel_resume()
	policy = owner._retry_policy if owner._retry_policy != null else Policy.new()
	connection_changed()
	_warning = 0
	if _activity_input == null:
		_activity_input = PlayerInputRuntime.bind_player_input("activity", self, {"active":_accepts_input}) as Node
	_notice = ""
	_refresh_notice()

func _accepts_input() -> bool:
	# The input provider asks before recording a meaningful event. Recover
	# first so reset() cannot discard the first real input after a missed edge.
	if _verify_loss_until >= 0 and not _foreground_confirmed():
		_set_background(true)
		return false
	if _background and _uses_window_focus() and is_instance_valid(client) and client.is_ready() and _foreground_confirmed():
		_set_background(false)
	if not _accepts_activity(): return false
	var now := Time.get_ticks_msec()
	_observe_gap(now)
	_pending_input_ms = now
	return true

func _accepts_activity() -> bool:
	return not _background and is_instance_valid(client) and client.is_ready() and policy != null and policy.last_activity_ms >= 0 and not policy.expired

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
	var now := Time.get_ticks_msec()
	if not is_instance_valid(client) or policy == null:
		_set_warning(0)
		return
	_observe_frame(now)
	if _resume_eligible and not _background:
		if now > _resume_until and not client._recovering:
			_resume_eligible = false
		elif client.state() == GameSession.STATE_FAILED:
			if policy.expired or policy.due(now) or not client._retry_after_background():
				_resume_eligible = false
			return
	_collect_activity(now)
	if client.state() not in [GameSession.STATE_READY, GameSession.STATE_SUSPENDED]:
		_set_warning(0)
		return
	if policy.last_activity_ms < 0:
		if not client.is_ready(): return
		policy.start(now)
	if expire_if_due(): return
	_set_warning(policy.warning(now))
	_report(now)

# Called by the owning notice immediately before the deferred scene restart.
# Losing focus while queued must leave the one attempt available on return.
func consume_resume() -> bool:
	if not _resume_eligible or _background: return false
	if _uses_window_focus() and not _foreground_confirmed():
		_set_background(true)
		return false
	_resume_eligible = false
	return not policy.expired and not policy.due(Time.get_ticks_msec())

func _collect_activity(now: int) -> void:
	if _activity_input == null: return
	# The provider returns the poll time for a held control. During review,
	# consume only a newly admitted event, at its actual admission time.
	if _verify_loss_until >= 0 and _pending_input_ms < 0: return
	var sample_at := _pending_input_ms if _pending_input_ms >= 0 else now
	_pending_input_ms = -1
	var latest: int = _activity_input.take_activity(sample_at)
	if latest >= 0 and _accepts_activity() and latest >= policy.last_activity_ms and policy.touch(latest):
		_dirty = true

# A replacement Player on the same transport gets a new token. Keep the
# local pause until a fresh report or a successful wake, even on send failure.
func _needs_background_report() -> bool:
	return _paused_token != (_token if _background else "")

func _report(now: int) -> void:
	if not client.is_ready() or not _connected() or multiplayer.is_server() or now < _next_report: return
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
	if not _paused_token.is_empty() and (not _background or _dirty):
		if not _send_background(false): return
	if _dirty:
		if rpc_id(1, &"_activity", _token) != OK: return
		_dirty = false
	if _background and _needs_background_report(): _send_background(true)

func _send_background(value: bool) -> bool:
	var wire := (BACKGROUND_PREFIX + _token).to_ascii_buffer()
	wire.append(int(value))
	if multiplayer.send_bytes(wire, 1, MultiplayerPeer.TRANSFER_MODE_RELIABLE) != OK: return false
	_paused_token = _token if value else ""
	if is_instance_valid(client.transport): client.transport._set_peer_background(1, value)
	return true

func expire_if_due() -> bool:
	if policy == null or not is_instance_valid(client) or not policy.due(Time.get_ticks_msec()): return false
	if not policy.expired:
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
		if is_instance_valid(_notice_root): _notice_root.hide()
		return
	if not is_instance_valid(_banner):
		var layer := CanvasLayer.new()
		layer.layer = 100
		add_child(layer)
		var center := CenterContainer.new()
		layer.add_child(center)
		center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_notice_root = center
		GameWaveTheme.apply(center)
		_panel = PanelContainer.new()
		center.add_child(_panel)
		var margin := MarginContainer.new()
		for side: String in ["left", "top", "right", "bottom"]:
			margin.add_theme_constant_override("margin_" + side, 24)
		_panel.add_child(margin)
		var content := VBoxContainer.new()
		content.add_theme_constant_override("separation", 20)
		margin.add_child(content)
		_banner = Label.new()
		_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_banner.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
		content.add_child(_banner)
		SdkText.bind_layout(_banner)
		SdkText.assign(_banner, "text", func() -> String:
			if _reentry_error: return SdkText.text("sdk.inactivity.reentry_failed", "Could not reopen the game. Please try again.")
			return SdkText.text("sdk.inactivity.expired", "Disconnected due to inactivity. Join again when you are ready.") if _notice == "expired" else SdkText.text("sdk.inactivity.warning", "Inactive: disconnecting in {seconds}s. Interact to stay connected.", {"seconds": _warning}))
		_action = Button.new()
		_action.custom_minimum_size.y = 44
		content.add_child(_action)
		SdkText.assign(_action, "text", func() -> String:
			return SdkText.text("sdk.inactivity.reenter", "Re-enter game") if _notice == "expired" else SdkText.text("sdk.inactivity.continue", "Keep playing"))
		_action.pressed.connect(_activate_notice)
		get_viewport().size_changed.connect(_resize_notice)
		_resize_notice()
	_notice_root.show()
	_action.disabled = _notice == "expired" and (not _departure_done or _reentering)
	# Reapply the binding so the countdown updates without rebuilding controls.
	var binding: Node = _banner.get_meta("_sdk_text_text")
	binding.refresh()
	var action_binding: Node = _action.get_meta("_sdk_text_text")
	action_binding.refresh()

func _resize_notice() -> void:
	_panel.custom_minimum_size.x = minf(480.0, maxf(100.0, get_viewport().get_visible_rect().size.x - 48.0))

func departure_finished(owner: GameSession) -> void:
	if client != owner or _notice != "expired": return
	_departure_done = true
	_refresh_notice()
	_focus_action.call_deferred()

func _focus_action() -> void:
	if _notice == "expired" and _departure_done and not _reentering:
		_action.grab_focus()

func _activate_notice() -> void:
	if _notice != "expired":
		if not _background and not expire_if_due() and policy != null:
			_dirty = policy.touch(Time.get_ticks_msec())
			_set_warning(0)
		return
	if not _departure_done or _reentering: return
	_reentering = true
	_reentry_error = false
	_refresh_notice()
	_restart_entry.call_deferred()

func _restart_entry() -> void:
	# Restart the game entry scene instead of creating a hidden GameSession:
	# each game's normal startup reattaches its own state and signal handlers.
	# No game-specific callback, scene path, credentials or World ID is needed.
	var result := get_tree().change_scene_to_file(_entry_scene) if not _entry_scene.is_empty() else ERR_FILE_NOT_FOUND
	if result != OK:
		_reentering = false
		_reentry_error = true
		_refresh_notice()
		return
	# Scene replacement retains SceneTree.pause; the old game's pause menu must
	# not freeze a fresh entry. The SDK dialog itself always remains interactive.
	get_tree().paused = false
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
	policy.last_activity_ms = Time.get_ticks_msec() - policy.timeout_ms
	expire_if_due()

func _exit_tree() -> void:
	if _api != null and _api.peer_packet.is_connected(_receive_hello):
		_api.peer_packet.disconnect(_receive_hello)
	if _pending == self: _pending = null
