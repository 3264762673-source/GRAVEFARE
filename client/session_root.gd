extends "res://client/launch.gd"

## Game code supplies its entity scene and consumes the public session lifecycle.
@export var player_scene: PackedScene
@export_file("*.tscn") var session_player_path: String = "res://game/Player.tscn"

const _SHADER_WARMUP_SCRIPT := "res://addons/gamewave_sdk/assets/shader_warmup.gd"

var session: GameSession
# These belong to the optional Main.tscn example, never the campaign launcher.
var parameters: GameParameters
var _storage: Node
var _console: Node
var _chat_panel: GameChatPanel
var _hud: Control
var _server: Node
var _pending_config: GameConfigSnapshot
var _settings_panel: SettingsPanel
var _shader_warmup: Node
var _join_attempt := 0
var _joining := false
var _warmup_suspended_3d := false
var _warmup_prev_disable_3d := false
var _warmup_suspended_viewport: Viewport


var _reported_state := GameWave.PlayState.WAITING


func _enter_tree() -> void:
	if not OS.has_feature("dedicated_server") and "--server" not in OS.get_cmdline_user_args():
		super._enter_tree()


func _ready() -> void:
	var server_mode := OS.has_feature("dedicated_server") or "--server" in OS.get_cmdline_user_args()
	if not server_mode and _single_player_mode():
		await super._ready()
		return
	if not server_mode:
		load("res://client/ui_fonts.gd").disable_theme_system_fallback(ThemeDB.get_project_theme())
	GameText.language_changed.connect(_apply_locale)
	_apply_locale()
	parameters = GameParameters.watch(self)
	# Resolve one matching Player on both network roles.
	if player_scene == null:
		player_scene = load(session_player_path) as PackedScene
		if player_scene == null or not player_scene.can_instantiate():
			push_error("Cannot load the session player")
			get_tree().quit(1)
			return
	if server_mode:
		var storage_script := load("res://server/session_storage.gd") as Script
		if storage_script == null or not storage_script.can_instantiate():
			push_error("Cannot start the dedicated server without session storage")
			get_tree().quit(1)
			return
		_storage = storage_script.new() as Node
		if _storage == null:
			push_error("Cannot create dedicated session storage")
			get_tree().quit(1)
			return
	else:
		_storage = WorldPersistence.new()
	_storage.name = "SessionProgress"
	add_child(_storage)
	get_tree().auto_accept_quit = false
	if server_mode:
		parameters.changed.connect(_queue_config)
		var authority := load("res://addons/gamewave_sdk/session/session_server.gd") as Script
		if authority == null or not authority.can_instantiate() or not authority.has_method("start"):
			push_error("Cannot load the dedicated session service")
			get_tree().quit(1)
			return
		_server = authority.start(self, {"player_scene": player_scene, "world_state": _storage, "parameters": true, "preferences": true})
		if _server == null:
			get_tree().quit(1)
			return
		_server.listening.connect(func() -> void: print("SESSION_SERVER_READY"))
		_server.failed.connect(func(error: SessionResult) -> void:
			push_error(error.code + ": " + error.message())
			get_tree().quit(1))
		return
	if OS.has_feature("gamewave_console") or OS.has_feature("gamewave_internal_test"):
		_console = load("res://addons/gamewave_sdk/console/game_console.gd").install(self)
	if DisplayServer.get_name() != "headless":
		var packs: Node = load("res://game/greyline/quality/field_delivery.gd").install(self)
		if packs != null:
			packs.attach_world_fonts(ThemeDB.get_project_theme())
	var bold := ThemeDB.get_project_theme().get_font("font", "Heading") as FontVariation
	if bold != null and bold.has_meta("remote_fonts"):
		var font_loader = load("res://client/dynamic_bold_font.gd").new()
		add_child(font_loader)
		font_loader.start.call_deferred(bold)
	_hud = load("res://client/session_hud.gd").new()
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
	_chat_panel = _hud.chat_panel
	_storage.progress_changed.connect(_hud.show_progress)
	if "--local-direct" in OS.get_cmdline_user_args():
		if _needs_shader_warmup():
			_suspend_3d_for_warmup()
		join.call_deferred()

## The local single-player game runs when Main is the launched scene. The template session
## client (Join HUD, chat) still runs with --local-direct or --session, and when tests
## instantiate Main.tscn directly under the root (they exercise the session flow).
func _single_player_mode() -> bool:
	var args := OS.get_cmdline_user_args()
	if "--local-direct" in args or "--session" in args:
		return false
	return get_tree().current_scene == self

func _queue_config(snapshot: GameConfigSnapshot) -> void:
	_pending_config = snapshot.copy() if snapshot != null else null

func _report_state(value: GameWave.PlayState) -> void:
	if value != _reported_state:
		_reported_state = value
		GameWave.set_play_state(value)


func _process(_delta: float) -> void:
	if session != null and session.is_ready():
		var blocked := gameplay_input_blocked() or _warmup_suspended_3d
		if blocked:
			session.set_input(neutral_input())
		if MoveSync.mine() == null:
			_report_state(GameWave.PlayState.WAITING)
		elif not blocked:
			_report_state(GameWave.PlayState.PLAYING)
		elif _reported_state == GameWave.PlayState.PLAYING:
			_report_state(GameWave.PlayState.INPUT_BLOCKED)
	if _pending_config == null: return
	var revision := _pending_config.revision
	_pending_config = null
	# Storage reads the current interval at this process boundary. This receipt
	# reports server application, not receipt by every connected client.
	if is_instance_valid(_server): _server.parameters_applied(revision)

func join() -> void:
	if session != null or _joining:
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
	if warmup == null:
		_joining = false
		_restore_3d_after_warmup()
		_start_session()
		return
	var options: RefCounted = _build_shader_warmup_options(warmup)
	var start_state := {"attempted": false}
	options.set("start_session", func() -> GameSession:
		if attempt != _join_attempt:
			return null
		start_state["attempted"] = true
		return _start_session())
	await warmup.call("coordinate_entry", options)
	if attempt == _join_attempt:
		_joining = false
		_restore_3d_after_warmup()
		if session == null and not bool(start_state["attempted"]) and is_instance_valid(_hud):
			_hud.show_status("offline", false)

func _start_session() -> GameSession:
	if session != null:
		return session
	session = GameSession.start(self, {"player_scene": player_scene, "preferences": PlayerPreferences.acquire()})
	if session == null:
		_restore_3d_after_warmup()
		if is_instance_valid(_shader_warmup):
			_shader_warmup.call("cancel")
		_hud.show_failure(GameSession.last_start_error(), false)
		return null
	var active := session.get_instance_id()
	_chat_panel.bind(session.chat)
	_hud.clear_notices()
	session.on_ready.connect(func(_context: GameSessionContext) -> void:
		if not is_instance_valid(session) or active != session.get_instance_id():
			return
		_hud.show_status("ready", true)
		_hud.show_sync_health(session.sync_health(), session.sync_health_details())
		_storage.request_progress())
	session.on_failed.connect(func(error: SessionResult) -> void:
		if not is_instance_valid(session) or active != session.get_instance_id():
			return
		_report_state(GameWave.PlayState.WAITING)
		_storage.clear_progress()
		if error.code == "INACTIVITY_TIMEOUT":
			_restore_3d_after_warmup()
			if is_instance_valid(_shader_warmup):
				_shader_warmup.call("cancel")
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

## Override in 3D games to add spawn cameras, dynamic FX whitelists, or quality tiers.
func _configure_shader_warmup(options: RefCounted) -> void:
	options.set("scene_root", self)
	options.set("cache_key", "gravefare-session-spawn-v1")
	var camera := get_viewport().get_camera_3d()
	if camera != null:
		var cameras: Array[Camera3D] = [camera]
		options.set("cameras", cameras)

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
		var warmup_script := load(_SHADER_WARMUP_SCRIPT) as Script
		if warmup_script == null or not warmup_script.can_instantiate():
			push_warning("3D entry preparation is unavailable")
			return null
		var instance: Node = warmup_script.new()
		instance.name = "ShaderWarmup"
		add_child(instance)
		_shader_warmup = instance
	return _shader_warmup

func _build_shader_warmup_options(warmup: Node) -> RefCounted:
	var warmup_script := warmup.get_script() as Script
	var options_class: Variant = warmup_script.get("Options")
	var options: RefCounted = options_class.new()
	_configure_shader_warmup(options)
	return options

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

func _on_sync_health_changed(_previous: String, current: String, details: SessionSyncHealth) -> void:
	_hud.show_sync_health(current, details)


func submit_input(values: Dictionary) -> Error:
	return session.set_input(neutral_input() if gameplay_input_blocked() else values) if session != null and session.is_ready() else ERR_UNAVAILABLE

## Use the same gate in discrete gameplay callbacks added by the game.
func gameplay_input_blocked() -> bool:
	var focus := get_viewport().gui_get_focus_owner()
	return (_settings_panel != null and _settings_panel.blocks_gameplay_input) \
		or (_console != null and _console.blocks_gameplay_input) \
		or focus is LineEdit or focus is TextEdit

## Match Player._move_input(). Campaign-only actions stay in the local game.
func neutral_input() -> Dictionary:
	return {"move": Vector2.ZERO}

func _open_settings() -> void:
	_settings_panel.open()

func leave() -> void:
	var was_joining := _joining
	_join_attempt += 1
	_joining = false
	_restore_3d_after_warmup()
	if is_instance_valid(_shader_warmup):
		_shader_warmup.call("cancel")
	if session == null:
		if was_joining and _hud != null:
			_hud.show_status("offline", false)
		return
	var retiring := session
	_storage.clear_progress()
	_hud.show_status("leaving", true)
	var operation := retiring.leave()
	_report_state(GameWave.PlayState.WAITING)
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
	_join_attempt += 1
	_joining = false
	_restore_3d_after_warmup()
	if is_instance_valid(_shader_warmup):
		_shader_warmup.call("cancel")
	if is_instance_valid(session):
		session.close()
	if not OS.has_feature("dedicated_server") and "--server" not in OS.get_cmdline_user_args():
		super._exit_tree()
	elif GameText.language_changed.is_connected(_apply_locale):
		GameText.language_changed.disconnect(_apply_locale)
