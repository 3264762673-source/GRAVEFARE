extends Node
## World launch router. Only the network route needs the 2D Player, session
## transport, chat or settings panels. The paid edition has its own entry.

const SESSION_SCENE := "res://scenes/Main.tscn"
@export_file("*.tscn") var single_player_scene_path: String = "res://game/GameRoot.tscn"

var parameters: GameParameters
var _storage: Node
var _console: Node
var _single_player: Node


func _wait_for_entry() -> void:
	if not OS.has_feature("dedicated_server") and "--server" not in OS.get_cmdline_user_args():
		GameWave.set_play_state(GameWave.PlayState.WAITING)


func _enter_tree() -> void:
	_wait_for_entry()


func _ready() -> void:
	_wait_for_entry()
	var args := OS.get_cmdline_user_args()
	if (
			OS.has_feature("dedicated_server")
			or "--server" in args
			or "--session" in args
			or "--local-direct" in args
	):
		# Finish attaching this root before selecting the original World scene.
		# Both network roles then use the exact same node paths as before.
		_open_world.call_deferred()
		return
	_prepare_locale()
	await _enter_campaign()


func _open_world() -> void:
	var tree := get_tree()
	if tree.change_scene_to_file(SESSION_SCENE) != OK:
		push_error("Cannot load the World entry scene")
		tree.quit(1)


func _prepare_locale() -> void:
	if not (OS.has_feature("dedicated_server") or "--server" in OS.get_cmdline_user_args()):
		load("res://client/ui_fonts.gd").disable_theme_system_fallback(ThemeDB.get_project_theme())
	GameText.language_changed.connect(_apply_locale)
	_apply_locale()


func _apply_locale() -> void:
	var language := GameText.language()
	TranslationServer.set_locale(language if not language.is_empty() else "en")


func _bind_progress() -> void:
	_storage.name = "SessionProgress"
	add_child(_storage)


func _install_client_console() -> void:
	# The console decides access. Skip compiling it on untagged clients,
	# where the public installer is a no-op.
	if OS.has_feature("gamewave_console") or OS.has_feature("gamewave_internal_test"):
		_console = load("res://addons/gamewave_sdk/console/game_console.gd").install(self)


func _enter_campaign() -> void:
	GameWave.set_play_state(GameWave.PlayState.WAITING)
	parameters = GameParameters.watch(self)
	_storage = WorldPersistence.new()
	_bind_progress()
	_install_client_console()
	load("res://game/greyline/analytics/campaign_metrics.gd").new().watch(self)
	var entry := load("res://game/greyline/quality/mobile_entry.gd") as Script
	_single_player = await entry.mount(self, single_player_scene_path)
