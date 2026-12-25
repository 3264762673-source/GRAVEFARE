## Internal client UI. Only the owning session may show a notice or restart
## the entry scene. A foreground retry uses the same entry as the manual action.
extends CanvasLayer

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
var _message: Label
var _action: Button
var _reload := Callable()
var _exit := false
var notice_theme: Theme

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
	SdkText.bind_layout(_center)
	_panel = PanelContainer.new()
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_center.add_child(_panel)
	var content := VBoxContainer.new()
	content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.add_child(content)
	_message = Label.new()
	_message.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	content.add_child(_message)
	_action = Button.new()
	_action.custom_minimum_size.y = 44
	_action.pressed.connect(_pressed)
	content.add_child(_action)
	get_viewport().size_changed.connect(_resize)

func _resize() -> void:
	var width := get_viewport().get_visible_rect().size.x
	_panel.custom_minimum_size.x = minf(440.0 if _cover.visible else 260.0, maxf(100.0, width - 32.0))

func present(ended: bool, web_retry: bool, entry_failure := "") -> void:
	var relaunch := entry_failure == "CLIENT_RELAUNCH_REQUIRED"
	if relaunch: ended = true
	# A Host owns package replacement. Until it takes over, offer ordinary exit
	# instead of retrying the same retired package.
	_exit = relaunch and not WebHost.standalone_page_reload().is_valid()
	_cover.visible = ended
	_action.visible = ended
	_action.disabled = false
	_center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT if ended else Control.PRESET_TOP_WIDE)
	if not ended: _center.offset_top = 12.0
	_resize()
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
	show()
	if ended: _focus_action.call_deferred()

func _bind_action() -> void:
	SdkText.assign(_action, "text", func() -> String:
		if _exit: return SdkText.text("sdk.connection.exit", "Exit game")
		if _reload.is_valid(): return SdkText.text("sdk.connection.refresh", "Refresh page")
		return SdkText.text("sdk.inactivity.reenter", "Re-enter game"))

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
	_action.disabled = true
	_restart.call_deferred()

func resume_world(policy: Policy) -> bool:
	if not _owns_action() or _action.disabled or _reload.is_valid() or _exit: return false
	_action.disabled = true
	_restart.call_deferred(policy)
	return true

func _restart(policy: Policy = null) -> void:
	if not _owns_action() or not _action.disabled: return
	if _exit:
		GameWave.request_exit()
		return
	if policy != null and not get_parent()._consume_world_resume(policy):
		_action.disabled = false
		return
	if _reload.is_valid():
		_reload.call()
		_action.disabled = false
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
		_action.disabled = false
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
	_focus_action()
