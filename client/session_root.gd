extends Node

## Game code supplies its entity scene and consumes the public session lifecycle.
@export var player_scene: PackedScene = preload("res://game/Player.tscn")
## Single-player entry (docs/plan.md D-09). Loaded only by the client single-player branch, so
## the dedicated server never parses client game content.
@export_file("*.tscn") var single_player_scene_path: String = "res://game/GameRoot.tscn"

var session: GameSession
var _chat_panel: GameChatPanel
var _hud: Control
var _storage: Node
var _server: Node
var parameters: GameParameters
var _pending_config: GameConfigSnapshot
var _settings_panel: SettingsPanel
var _console: GameConsole
var _single_player: Node

func _enter_tree() -> void:
	if not (OS.has_feature("dedicated_server") or "--server" in OS.get_cmdline_user_args()):
		load("res://client/ui_fonts.gd").disable_theme_system_fallback(ThemeDB.get_project_theme())
	GameText.language_changed.connect(_apply_locale)
	_apply_locale()

func _apply_locale() -> void:
	var language := GameText.language()
	TranslationServer.set_locale(language if not language.is_empty() else "en")

func _ready() -> void:
	parameters = GameParameters.watch(self)
	# Both roles retain the same persistence RPC node and path. The game adapter
	# and concrete authority are needed only by the dedicated-server branch.
	var server_mode := OS.has_feature("dedicated_server") or "--server" in OS.get_cmdline_user_args()
	_storage = load("res://server/session_storage.gd").new() if server_mode else WorldPersistence.new()
	_storage.name = "SessionProgress"
	add_child(_storage)
	get_tree().auto_accept_quit = false
	if server_mode:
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
	if _single_player_mode():
		var entry: Script = load("res://game/greyline/quality/mobile_entry.gd")
		var scene: PackedScene
		var cover: CanvasLayer
		if entry.enabled() and DisplayServer.get_name() != "headless":
			Engine.max_fps = 30
			cover = load("res://game/v2/menu/BootVeil.tscn").instantiate()
			add_child(cover)
			await RenderingServer.frame_post_draw
			if not is_inside_tree():
				return
			scene = await entry.read(get_tree(), single_player_scene_path, func(value: float) -> void:
				if is_instance_valid(cover):
					cover.set_progress(value * 0.45))
			if not is_inside_tree():
				return
			cover.queue_free()
		else:
			scene = load(single_player_scene_path)
		if scene == null:
			push_error("Cannot load single-player scene " + single_player_scene_path)
			get_tree().quit(1)
			return
		_single_player = scene.instantiate()
		add_child(_single_player)
		return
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

func _process(_delta: float) -> void:
	if gameplay_input_blocked() and session != null and session.is_ready():
		session.set_input(neutral_input())
	if _pending_config == null: return
	var revision := _pending_config.revision
	_pending_config = null
	# Storage reads the current interval at this process boundary. This receipt
	# reports server application, not receipt by every connected client.
	if is_instance_valid(_server): _server.parameters_applied(revision)

func join() -> void:
	if session != null:
		return
	session = GameSession.start(self, {"player_scene": player_scene, "preferences": PlayerPreferences.acquire()})
	if session == null:
		_hud.show_failure(GameSession.last_start_error(), false)
		return
	_chat_panel.bind(session.chat)
	_hud.clear_notices()
	session.on_ready.connect(func(_context: GameSessionContext) -> void:
		_hud.show_status("ready", true)
		_hud.show_sync_health(session.sync_health(), session.sync_health_details())
		_storage.request_progress())
	session.on_failed.connect(func(error: SessionResult) -> void:
		_storage.clear_progress()
		if error.code == "INACTIVITY_TIMEOUT":
			session = null
			_chat_panel.bind(null)
			_hud.show_status("offline", false)
			if not error.details.get("departure_confirmed", false):
				_hud.show_failure(str(error.details.get("departure_code", "LEAVE_FAILED")), false)
			return
		push_warning(error.code + ": " + error.message())
		_hud.show_failure(error.code, true))
	session.online_count_changed.connect(_hud.show_count)
	session.member_joined.connect(_hud.member_joined)
	session.member_left.connect(_hud.member_left)
	session.sync_health_changed.connect(_on_sync_health_changed)
	_hud.show_status("joining", true)

func _on_sync_health_changed(_previous: String, current: String, details: SessionSyncHealth) -> void:
	_hud.show_sync_health(current, details)


func submit_input(values: Dictionary) -> Error:
	return session.set_input(neutral_input() if gameplay_input_blocked() else values) if session != null else ERR_UNAVAILABLE

## Use the same gate in discrete gameplay callbacks added by the game.
func gameplay_input_blocked() -> bool:
	var focus := get_viewport().gui_get_focus_owner()
	return (_settings_panel != null and _settings_panel.blocks_gameplay_input) \
		or (_console != null and _console.blocks_gameplay_input) \
		or focus is LineEdit or focus is TextEdit

## Extend this when the game adds attack, skill or interaction input fields.
func neutral_input() -> Dictionary:
	return {"move": Vector2.ZERO, "tutorial_skip": false, "capsule": false}

func _open_settings() -> void:
	_settings_panel.open()

func leave() -> void:
	if session == null:
		return
	var retiring := session
	_storage.clear_progress()
	_hud.show_status("leaving", true)
	var operation := retiring.leave()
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
	if is_instance_valid(session):
		session.close()
