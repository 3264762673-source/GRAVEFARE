extends Node

signal _entry_cancelled()

## Game code supplies its entity scene and consumes the public session lifecycle.
@export var player_scene: PackedScene = preload("res://game/Player.tscn")

const _SHADER_WARMUP_SCRIPT := "res://addons/gamewave_sdk/assets/shader_warmup.gd"

var session: GameSession
var _chat_panel: GameChatPanel
var _hud: Control
var _font_script: Script
var _hud_script: Script
var _shader_script: Script
var _storage: Node
var _server: Node
var parameters: GameParameters
var _pending_config: GameConfigSnapshot
var _settings_panel: SettingsPanel
var _console: GameConsole
var _shader_warmup: Node
var _warmup_task: RefCounted
var _join_attempt := 0
var _joining := false
var _play_state := GameWave.PlayState.WAITING
var _server_mode := OS.has_feature("dedicated_server") or "--server" in OS.get_cmdline_user_args()
var _warmup_suspended_3d := false
var _warmup_prev_disable_3d := false
var _warmup_suspended_viewport: Viewport

func _enter_tree() -> void:
	if not _server_mode:
		_play_state = GameWave.PlayState.WAITING
		GameWave.set_play_state(GameWave.PlayState.WAITING)
		load("res://client/ui_fonts.gd").disable_theme_system_fallback(ThemeDB.get_project_theme())
	i18n.language_changed.connect(_apply_locale)
	_apply_locale()

func _apply_locale() -> void:
	var language := i18n.language()
	TranslationServer.set_locale(language if not language.is_empty() else "en")

func _ready() -> void:
	# On cold launch, _enter_tree() can precede the Platform autoload's _ready().
	if not _server_mode:
		GameWave.set_play_state(GameWave.PlayState.WAITING)
		if GameWave.prepare_preview(self, _reveal_preview, _entry_cancelled, _prepare_reveal):
			# Reuse the local boot artwork until the host reveals the World.
			var splash := TextureRect.new()
			splash.name = "PreviewSplash"
			splash.texture = load("res://assets/gamewave-logo.png")
			splash.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			splash.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			splash.mouse_filter = Control.MOUSE_FILTER_IGNORE
			$HudLayer.add_child(splash)
			splash.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			return
	_initialize()

# Keep cold scripts alive across reveal. No UI, shader tasks or network
# access until the host actually releases this client.
func _prepare_reveal() -> bool:
	_font_script = load("res://client/dynamic_bold_font.gd") as Script
	_hud_script = load("res://client/session_hud.gd") as Script
	if _needs_shader_warmup():
		_shader_script = load(_SHADER_WARMUP_SCRIPT) as Script
		if _shader_script == null: return false
	return _font_script != null and _hud_script != null

func _reveal_preview() -> bool:
	$HudLayer/PreviewSplash.free()
	_initialize(true)
	join()
	return _joining or session != null

func _initialize(from_preview := false) -> void:
	parameters = GameParameters.watch(self)
	# Both roles retain the same persistence RPC node and path. The game adapter
	# and concrete authority are needed only by the dedicated-server branch.
	_storage = load("res://server/session_storage.gd").new() if _server_mode else WorldPersistence.new()
	_storage.name = "SessionProgress"
	add_child(_storage)
	get_tree().auto_accept_quit = false
	if _server_mode:
		parameters.changed.connect(_queue_config)
		_server = load("res://addons/gamewave_sdk/session/session_server.gd").start(self, {"player_scene": player_scene, "world_state": _storage, "parameters": true, "preferences": true})
		if _server == null:
			get_tree().quit(1)
			return
		_server.listening.connect(func() -> void: print("SESSION_SERVER_READY"))
		_server.failed.connect(func(error: SessionResult) -> void:
			push_error(error.code + ": " + error.message())
			get_tree().quit(1))
		return
	_console = GameConsole.install(self)
	var bold := ThemeDB.get_project_theme().get_font("font", "Heading") as FontVariation
	if bold != null and bold.has_meta("remote_fonts"):
		var font_script := _font_script if _font_script != null else load("res://client/dynamic_bold_font.gd") as Script
		var font_loader = font_script.new()
		add_child(font_loader)
		font_loader.start.call_deferred(bold)
	var hud_script := _hud_script if _hud_script != null else load("res://client/session_hud.gd") as Script
	_hud = hud_script.new()
	_hud.parameters = parameters
	_hud.join_requested.connect(join)
	_hud.leave_requested.connect(leave)
	_hud.settings_requested.connect(_open_settings)
	$HudLayer.add_child(_hud)
	var preferences := PlayerPreferences.acquire()
	preferences.load_and_apply()
	var layer := CanvasLayer.new()
	layer.layer = 20
	add_child(layer)
	_settings_panel = SettingsPanel.new()
	layer.add_child(_settings_panel)
	_settings_panel.bind(preferences)
	_settings_panel.opened.connect(_on_settings_opened)
	_chat_panel = _hud.chat_panel
	_storage.progress_changed.connect(_hud.show_progress)
	if not from_preview and "--local-direct" in OS.get_cmdline_user_args():
		if _needs_shader_warmup():
			_suspend_3d_for_warmup()
		join.call_deferred()

func _queue_config(snapshot: GameConfigSnapshot) -> void:
	_pending_config = snapshot.copy() if snapshot != null else null

func _process(_delta: float) -> void:
	if session != null and session.is_ready():
		var blocked := gameplay_input_blocked()
		if blocked:
			session.set_input(neutral_input())
		if not _local_player_ready():
			_report_play_state(GameWave.PlayState.WAITING)
		elif not blocked:
			_report_play_state(GameWave.PlayState.PLAYING)
		elif _play_state == GameWave.PlayState.PLAYING:
			_report_play_state(GameWave.PlayState.INPUT_BLOCKED)
	if _pending_config == null: return
	var revision := _pending_config.revision
	_pending_config = null
	# Storage reads the current interval at this process boundary. This receipt
	# reports server application, not receipt by every connected client.
	if is_instance_valid(_server): _server.parameters_applied(revision)

func _local_player_ready() -> bool:
	if player_scene == null:
		return true
	var player := MoveSync.mine()
	if player is Player3D:
		# The server can activate the local Character after session READY.
		return player.is_gameplay_ready() and not player.dead
	return player != null

func _report_play_state(state: GameWave.PlayState) -> void:
	if _play_state != state:
		_play_state = state
		GameWave.set_play_state(state)

func join() -> void:
	if _hud == null or session != null or _joining:
		return
	if not _needs_shader_warmup():
		_restore_3d_after_warmup()
		_start_session()
		return
	_join_attempt += 1
	var attempt := _join_attempt
	_joining = true
	_suspend_3d_for_warmup()
	_hud.show_status("joining", true)
	var warmup := _ensure_shader_warmup()
	var request: RefCounted = _build_shader_warmup_request(warmup)
	var task: RefCounted = warmup.call("prepare_shaders", request)
	_warmup_task = task
	var start_when_ready := func() -> void:
		if attempt == _join_attempt and session == null:
			_start_session()
	if bool(task.call("is_session_start_ready")):
		start_when_ready.call()
	else:
		task.connect("session_start_ready", start_when_ready, CONNECT_ONE_SHOT)
	var result: RefCounted = await task.call("wait")
	if _warmup_task == task:
		_warmup_task = null
	if attempt != _join_attempt:
		return
	_joining = false
	_restore_3d_after_warmup()
	if bool(result.get("cancelled")):
		if session != null:
			await leave()
		else:
			_entry_cancelled.emit()
			if is_instance_valid(_hud):
				_hud.show_status("offline", false)
		return
	if session == null:
		_start_session()

func _start_session() -> GameSession:
	if session != null:
		return session
	session = GameSession.start(self, {"player_scene": player_scene, "preferences": PlayerPreferences.acquire()})
	if session == null:
		_cancel_entry()
		_hud.show_failure(GameSession.last_start_error(), false)
		return null
	_chat_panel.bind(session.chat)
	_hud.clear_notices()
	session.on_ready.connect(func(_context: GameSessionContext) -> void:
		_hud.show_status("ready", true)
		_hud.show_sync_health(session.sync_health(), session.sync_health_details())
		_storage.request_progress())
	session.on_failed.connect(func(error: SessionResult) -> void:
		_report_play_state(GameWave.PlayState.WAITING)
		_cancel_entry()
		_storage.clear_progress()
		if error.code == "INACTIVITY_TIMEOUT":
			session = null
			_chat_panel.bind(null)
			_hud.show_status("offline", false)
			if not error.details.get("departure_confirmed", false):
				_hud.show_failure(str(error.details.get("departure_code", "LEAVE_FAILED")), false)
			return
		push_warning(error.code + ": " + error.message())
		if session.has_failure_notice():
			return
		_hud.show_failure(error.code, true))
	session.online_count_changed.connect(_hud.show_count)
	session.member_joined.connect(_hud.member_joined)
	session.member_left.connect(_hud.member_left)
	session.sync_health_changed.connect(_on_sync_health_changed)
	_hud.show_status("joining", true)
	return session

## Override in 3D games to declare extra PackedScenes, nodes, materials,
## shaders, environments, or a HostCore plan_id on the PrepareRequest.
func _configure_shader_warmup(_request: RefCounted) -> void:
	pass

func _needs_shader_warmup() -> bool:
	return _has_3d_scene_geometry(self)

func _has_3d_scene_geometry(root: Node) -> bool:
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		if node == _shader_warmup:
			continue
		if node is Node3D and not (node as Node3D).visible:
			continue
		if node is GeometryInstance3D:
			return true
		for child: Node in node.get_children():
			stack.append(child)
	return false

func _ensure_shader_warmup() -> Node:
	if not is_instance_valid(_shader_warmup):
		var warmup_script := _shader_script if _shader_script != null else load(_SHADER_WARMUP_SCRIPT) as Script
		var instance: Node = warmup_script.new()
		instance.name = "ShaderWarmup"
		add_child(instance)
		_shader_warmup = instance
	return _shader_warmup

func _build_shader_warmup_request(warmup: Node) -> RefCounted:
	var warmup_script := warmup.get_script() as Script
	var request_class: Variant = warmup_script.get("PrepareRequest")
	var request: RefCounted = request_class.new()
	request.set("scope", "entry")
	var default_nodes: Array[Node] = [self]
	request.set("nodes", default_nodes)
	_configure_shader_warmup(request)
	return request

## Block gameplay input while the main viewport skips cold 3D draws.
func _suspend_3d_for_warmup() -> void:
	if _warmup_suspended_3d:
		return
	var vp := get_viewport()
	if vp == null:
		return
	_warmup_suspended_viewport = vp
	_warmup_prev_disable_3d = vp.disable_3d
	_warmup_suspended_3d = true
	vp.disable_3d = true

func _restore_3d_after_warmup() -> void:
	if not _warmup_suspended_3d:
		return
	_warmup_suspended_3d = false
	var vp := _warmup_suspended_viewport
	_warmup_suspended_viewport = null
	if is_instance_valid(vp):
		vp.disable_3d = _warmup_prev_disable_3d

func _cancel_entry() -> void:
	_join_attempt += 1
	if session == null:
		_entry_cancelled.emit()
	_joining = false
	_restore_3d_after_warmup()
	var task := _warmup_task
	_warmup_task = null
	if task != null:
		task.call("cancel")
	if is_instance_valid(_shader_warmup):
		_shader_warmup.call("cancel")

func _on_sync_health_changed(_previous: String, current: String, details: SessionSyncHealth) -> void:
	_hud.show_sync_health(current, details)


func submit_input(values: Dictionary) -> Error:
	return session.set_input(neutral_input() if gameplay_input_blocked() else values) if session != null else ERR_UNAVAILABLE

## Use the same gate in discrete gameplay callbacks added by the game.
func gameplay_input_blocked() -> bool:
	var focus := get_viewport().gui_get_focus_owner()
	return _warmup_suspended_3d \
		or (_settings_panel != null and _settings_panel.blocks_gameplay_input) \
		or (_console != null and _console.blocks_gameplay_input) \
		or focus is LineEdit or focus is TextEdit

## Extend this when the game adds attack, skill or interaction input fields.
func neutral_input() -> Dictionary:
	return {"move": Vector2.ZERO}

func _open_settings() -> void:
	_settings_panel.open()

func _on_settings_opened() -> void:
	# The panel can open after _process() but before this frame is drawn.
	if _play_state == GameWave.PlayState.PLAYING:
		_report_play_state(GameWave.PlayState.INPUT_BLOCKED)

func leave() -> void:
	var was_joining := _joining
	_cancel_entry()
	if session == null:
		if was_joining and _hud != null:
			_hud.show_status("offline", false)
		return
	var retiring := session
	_storage.clear_progress()
	_hud.show_status("leaving", true)
	var operation := retiring.leave()
	# Start departure first so the last play interval ends as stopped.
	_report_play_state(GameWave.PlayState.WAITING)
	if not operation.is_done():
		await operation.completed
	if session != retiring:
		return
	var result := operation.result()
	session = null
	_chat_panel.bind(null)
	if result.ok:
		_hud.show_status("offline", false)
	else:
		push_warning(result.code + ": " + result.message())
		_hud.show_failure(result.code, false)

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		if is_instance_valid(_server):
			_server.stop()
			if not await _storage.flush():
				print("SESSION_STORAGE_SHUTDOWN_UNCONFIRMED")
		else:
			await leave()
		get_tree().quit()

func _exit_tree() -> void:
	_cancel_entry()
	if is_instance_valid(session):
		session.close()
	if not _server_mode and _hud != null:
		GameWave.set_play_state(GameWave.PlayState.PLAYING)
