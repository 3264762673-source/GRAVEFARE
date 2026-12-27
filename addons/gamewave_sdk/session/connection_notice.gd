## Internal client UI. Only the owning session may show a notice or restart
## the entry scene. A foreground retry uses the same entry as the manual action.
extends CanvasLayer

const NoticeInputShield := preload("../platform/ui/notice_input_shield.gd")
const OverlayScale := preload("../platform/ui/overlay_scale.gd")
const WebHost := preload("../platform/adapters/godot/web_host.gd")
const RESUMABLE := [
	"MULTIPLAYER_DISCONNECTED", "ENGINE_SERVER_DISCONNECTED", "INSTANCE_LOST",
	"RELIABLE_ACK_TIMEOUT", "RELIABLE_RECOVERY_TIMEOUT",
]
# Control loss can also mean authorization changed. Require an explicit choice.
const INTERRUPTED := RESUMABLE + ["WORLD_CONTROL_REENTER_REQUIRED", "LOBBY_CONTROL_RECOVERING",
	"RECOVERY_DEADLINE_MISSED", "SYNC_LIFECYCLE_TIMEOUT"]
const RETRY_FAILURES := [
	# Re-entry can fail obtaining a socket ticket before WebSocket opens.
	"HTTP_REQUEST_FAILED", "HTTP_REQUEST_TIMEOUT", "SOCKET_TICKET_UNAVAILABLE",
	"TIMEOUT", "WEBSOCKET_CLOSED", "WEBSOCKET_CONNECT_FAILED", "WEBSOCKET_CONNECT_TIMEOUT",
	"WEBRTC_CONNECT_TIMEOUT", "TRANSPORT_CONNECT_FAILED", "MULTIPLAYER_REQUEST_TIMEOUT",
	"PEER_NEGOTIATION_TIMEOUT", "CONNECTION_TIMEOUT", "RTC_ATTACH_TIMEOUT",
]

# A single explicit restart belongs to the exact scene instance, never to a
# later launch of the same file or a game that replaces it during startup.
static var _retry_scene: WeakRef
const Policy := preload("./inactivity_policy.gd")
static var _retry_policy: Policy
var _cover: ColorRect
var _center: CenterContainer
var _panel: PanelContainer
var _content: VBoxContainer
var _message: Label
var _action: Button
var _reload := Callable()
var _exit := false
var _reentering := false
var notice_theme: Theme
var _base_theme: Theme
var _applied_scale := 1.0
var _notice_viewport: Viewport
var _last_window_size := Vector2i.ZERO

static func arm_retry(scene: Node, policy: Policy = null) -> void:
	_retry_scene = weakref(scene) if scene != null else null
	_retry_policy = policy

static func clear_retry(scene: Node = null) -> void:
	if scene != null:
		var current: Node = _retry_scene.get_ref() if _retry_scene != null else null
		if current != scene: return
	_retry_scene = null
	_retry_policy = null

static func take_retry(host: Node, session: GameSession) -> void:
	var scene: Node = _retry_scene.get_ref() if _retry_scene != null else null
	if scene == null or (scene != host and not scene.is_ancestor_of(host)): return
	session._notice_retry = true
	session._retry_policy = _retry_policy
	_retry_scene = null
	_retry_policy = null

func _ready() -> void:
	layer = 110
	process_mode = Node.PROCESS_MODE_ALWAYS
	_cover = ColorRect.new()
	_cover.color = GameWaveTheme.INK
	add_child(_cover)
	_cover.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_center = CenterContainer.new()
	_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_center)
	GameWaveTheme.apply(_center)
	if notice_theme != null: _center.theme.merge_with(notice_theme)
	_base_theme = _center.theme
	SdkText.bind_layout(_center)
	_panel = PanelContainer.new()
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_center.add_child(_panel)
	_content = VBoxContainer.new()
	_content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.add_child(_content)
	_message = Label.new()
	_message.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_content.add_child(_message)
	_action = Button.new()
	_action.custom_minimum_size.y = 44
	_action.pressed.connect(_pressed)
	_content.add_child(_action)
	_bind_viewport()
	visibility_changed.connect(_on_visibility_changed)
	_resize()
	_sync_input_shield()
	set_process(visible)

func _enter_tree() -> void:
	if is_node_ready():
		_bind_viewport()
		_resize()
		_sync_input_shield()

func _exit_tree() -> void:
	NoticeInputShield.detach(self)
	_unbind_viewport()

func _notification(what: int) -> void:
	if what in [NOTIFICATION_WM_DPI_CHANGE, NOTIFICATION_WM_SIZE_CHANGED] and is_node_ready():
		_resize()

func _on_visibility_changed() -> void:
	set_process(visible)
	if visible: _resize()
	_sync_input_shield()

func _can_shield_input() -> bool:
	return _owns_action() and is_instance_valid(_cover) and _cover.visible

func _sync_input_shield() -> void:
	var active := _can_shield_input()
	NoticeInputShield.sync(get_viewport() if active else null, self, active, layer, true, _action, _can_shield_input)

func _process(_delta: float) -> void:
	var viewport := get_viewport()
	if viewport is Window and (viewport as Window).size != _last_window_size:
		_resize()

func _bind_viewport() -> void:
	var viewport := get_viewport()
	if _notice_viewport == viewport: return
	_unbind_viewport()
	_notice_viewport = viewport
	if not is_instance_valid(_notice_viewport): return
	if not _notice_viewport.size_changed.is_connected(_resize):
		_notice_viewport.size_changed.connect(_resize)
	if _notice_viewport is Window and not (_notice_viewport as Window).dpi_changed.is_connected(_resize):
		(_notice_viewport as Window).dpi_changed.connect(_resize)
	if not i18n.language_changed.is_connected(_resize):
		i18n.language_changed.connect(_resize, CONNECT_DEFERRED)

func _unbind_viewport() -> void:
	if i18n.language_changed.is_connected(_resize):
		i18n.language_changed.disconnect(_resize)
	if not is_instance_valid(_notice_viewport):
		_notice_viewport = null
		return
	if _notice_viewport.size_changed.is_connected(_resize):
		_notice_viewport.size_changed.disconnect(_resize)
	if _notice_viewport is Window and (_notice_viewport as Window).dpi_changed.is_connected(_resize):
		(_notice_viewport as Window).dpi_changed.disconnect(_resize)
	_notice_viewport = null

func _apply_scale(scale: float) -> void:
	if not is_equal_approx(scale, _applied_scale):
		_applied_scale = scale
		_center.theme = OverlayScale.scale_theme(_base_theme, scale)
	if is_instance_valid(_content):
		var base_sep := _base_theme.get_constant("separation", "VBoxContainer") if _base_theme != null and _base_theme.has_constant("separation", "VBoxContainer") else 12
		if scale > 1.001 and base_sep > 0:
			_content.add_theme_constant_override("separation", maxi(1, OverlayScale.scale_int(base_sep, 12, scale)))
		else:
			_content.remove_theme_constant_override("separation")
	_action.custom_minimum_size.y = roundi(44.0 * scale)

func _resize() -> void:
	if not is_inside_tree() or get_viewport() == null or not is_instance_valid(_panel): return
	var viewport := get_viewport()
	if viewport is Window: _last_window_size = (viewport as Window).size
	var viewport_size := viewport.get_visible_rect().size
	var base_panel_width := 440.0 if _cover.visible else 260.0
	var top_inset_base := 0.0 if _cover.visible else 12.0
	var scale := OverlayScale.fit_scale(
		_panel, _message, _action, base_panel_width, 32.0, top_inset_base,
		viewport_size, OverlayScale.resolve(viewport), _apply_scale)
	if not _cover.visible:
		var top_inset := roundf(12.0 * scale)
		_center.offset_top = top_inset
		_center.offset_bottom = top_inset
	_panel.custom_minimum_size.x = minf(base_panel_width * scale, maxf(100.0 * scale, viewport_size.x - 32.0 * scale))

func present(ended: bool, web_retry: bool, entry_failure := "") -> void:
	var relaunch := entry_failure == "CLIENT_RELAUNCH_REQUIRED"
	if relaunch: ended = true
	# A Host owns package replacement. Until it takes over, offer ordinary exit
	# instead of retrying the same retired package.
	_exit = relaunch and not WebHost.standalone_page_reload().is_valid()
	_reentering = false
	_cover.visible = ended
	_action.visible = ended
	_action.disabled = false
	_center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT if ended else Control.PRESET_TOP_WIDE)
	_reload = Callable()
	if relaunch:
		if not _exit:
			_refresh_hint(WebHost.standalone_page_reload())
		else:
			SdkText.assign(_message, "text", func() -> String:
				return SdkText.text("sdk.connection.relaunch", "This game has been updated. Exit and reopen it to play."))
			_bind_action()
	elif not ended:
		SdkText.assign(_message, "text", func() -> String:
			return SdkText.text("sdk.connection.recovering", "Reconnecting…"))
	elif entry_failure == "WORLD_VISIT_CLOSING":
		SdkText.assign(_message, "text", func() -> String:
			return SdkText.text("sdk.connection.visit_closing", "Your previous game is still closing. Please try again shortly."))
		_bind_action()
	elif entry_failure == "WORLD_NOT_JOINABLE":
		SdkText.assign(_message, "text", func() -> String:
			return SdkText.text("sdk.connection.world_unavailable", "This world is unavailable right now. Please try again later."))
		_bind_action()
	elif web_retry:
		_refresh_hint(WebHost.standalone_page_reload())
	else:
		SdkText.assign(_message, "text", func() -> String:
			return SdkText.text("sdk.world_control_reenter_required", "Game connection was interrupted. Please re-enter the game."))
		_bind_action()
	_resize()
	show()
	_sync_input_shield()
	if ended: _focus_action.call_deferred()

func _bind_action() -> void:
	SdkText.assign(_action, "text", func() -> String:
		if _exit: return SdkText.text("sdk.connection.exit", "Exit game")
		if _reload.is_valid(): return SdkText.text("sdk.connection.refresh", "Refresh page")
		if _reentering: return SdkText.text("sdk.inactivity.reentering", "Re-entering…")
		return SdkText.text("sdk.inactivity.reenter", "Re-enter game"))

func _set_reentering(active: bool) -> void:
	_reentering = active
	_action.disabled = active
	_bind_action()
	_resize()
	_sync_input_shield()

func _refresh_hint(reload_page: Callable) -> void:
	_reload = reload_page
	SdkText.assign(_message, "text", func() -> String:
		return SdkText.text("sdk.connection.refresh_hint", "Can't rejoin right now. Refresh the page and try again."))
	_bind_action()

func _owns_action() -> bool:
	if not is_inside_tree() or not visible or not _action.visible: return false
	var session := GameSession.instance()
	if session == null or session != get_parent() or session.state() != GameSession.STATE_FAILED: return false
	# queue_free() leaves an outgoing scene in the tree through deferred calls.
	var node: Node = self
	while node != null:
		if node.is_queued_for_deletion(): return false
		node = node.get_parent()
	return true

func _focus_action() -> void:
	if not _owns_action() or _action.disabled: return
	if Input.mouse_mode in [Input.MOUSE_MODE_CAPTURED, Input.MOUSE_MODE_HIDDEN, Input.MOUSE_MODE_CONFINED_HIDDEN]:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_action.grab_focus()

func _pressed() -> void:
	if not _owns_action() or _action.disabled: return
	if _exit or _reload.is_valid():
		_action.disabled = true
		_sync_input_shield()
	else:
		_set_reentering(true)
	_restart.call_deferred()

func resume_world(policy: Policy) -> bool:
	if not _owns_action() or _action.disabled or _reload.is_valid() or _exit: return false
	_set_reentering(true)
	_restart.call_deferred(policy)
	return true

func _restart(policy: Policy = null) -> void:
	if not _owns_action() or not _action.disabled: return
	if _exit:
		GameWave.request_exit()
		return
	if policy != null and not get_parent()._consume_world_resume(policy):
		_set_reentering(false)
		return
	if _reload.is_valid():
		_reload.call()
		_action.disabled = false
		_sync_input_shield()
		return
	# The normal game entry owns its own bindings, just as after idle expiry.
	var path := str(ProjectSettings.get_setting("application/run/main_scene", ""))
	var tree := get_tree()
	var current := tree.current_scene
	var can_reload := current != null and current.is_ancestor_of(get_parent()) and not path.is_empty() and ResourceLoader.exists(path, "PackedScene")
	if can_reload and get_parent() is GameSession and get_parent()._needs_reenter_leave():
		_restart_after_leave(weakref(self), weakref(get_parent()), policy, tree, weakref(current), path)
		return
	_finish_restart(policy, tree, current, path, can_reload, false)

static func _restart_after_leave(notice_ref: WeakRef, session_ref: WeakRef, policy: Policy, tree: SceneTree, current_ref: WeakRef, path: String) -> void:
	await GameSession._leave_before_reenter_static(session_ref)
	var notice: Variant = notice_ref.get_ref()
	var expected: Variant = current_ref.get_ref()
	if not is_instance_valid(notice) or not is_instance_valid(expected):
		return
	notice._finish_restart(policy, tree, expected, path, true, true)

func _finish_restart(policy: Policy, tree: SceneTree, current: Variant, path: String, can_reload: bool, recheck_resume: bool) -> void:
	if not _owns_action() or not _action.disabled or (current != null and not is_instance_valid(current)) or tree.current_scene != current:
		return
	if recheck_resume and policy != null and get_parent() is GameSession and not get_parent()._world_resume_still_eligible(policy):
		_set_reentering(false)
		return
	var scene: Node
	if can_reload:
		var packed := load(path) as PackedScene
		if packed != null and packed.can_instantiate(): scene = packed.instantiate()
	if not _owns_action() or (current != null and not is_instance_valid(current)) or tree.current_scene != current:
		if scene != null: scene.free()
		return
	if scene != null:
		_retry_scene = weakref(scene)
		_retry_policy = policy
		if tree.change_scene_to_node(scene) == OK:
			tree.paused = false
			return
		_retry_scene = null
		_retry_policy = null
	if scene != null: scene.free()
	# A game with no loadable main scene retains its own retry/exit controls.
	_reentering = false
	if OS.has_feature("web"):
		_refresh_hint(WebHost.standalone_page_reload())
	else:
		SdkText.assign(_message, "text", func() -> String:
			return SdkText.text("sdk.inactivity.reentry_failed", "Could not reopen the game. Please try again."))
	_action.disabled = false
	if not _reload.is_valid():
		SdkText.assign(_action, "text", func() -> String: return SdkText.text("sdk.close", "Close"))
		_action.pressed.disconnect(_pressed)
		_action.pressed.connect(hide)
	_resize()
	_sync_input_shield()
	_focus_action()
