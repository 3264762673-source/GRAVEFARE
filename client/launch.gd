extends Node
## Local campaign. The Host supplies identity, language and checkpoint decisions.
@export_file("*.tscn") var single_player_scene_path: String = "res://game/GameRoot.tscn"


func _enter_tree() -> void:
	GameWave.set_play_state(GameWave.PlayState.WAITING)


func _ready() -> void:
	GameWave.set_play_state(GameWave.PlayState.WAITING)
	load("res://client/ui_fonts.gd").disable_theme_system_fallback(ThemeDB.get_project_theme())
	GameText.language_changed.connect(_apply_locale)
	_apply_locale()
	if OS.has_feature("gamewave_console") or OS.has_feature("gamewave_internal_test"):
		load("res://addons/gamewave_sdk/console/game_console.gd").install(self)
	# The campaign observer reports PLAYING only after the first controllable draw.
	load("res://game/greyline/analytics/campaign_metrics.gd").new().watch(self)
	var entry := load("res://game/greyline/quality/mobile_entry.gd") as Script
	await entry.mount(self, single_player_scene_path)


func _apply_locale() -> void:
	var language := GameText.language()
	TranslationServer.set_locale(language if not language.is_empty() else "en")


func _exit_tree() -> void:
	if GameText.language_changed.is_connected(_apply_locale):
		GameText.language_changed.disconnect(_apply_locale)
	GameWave.set_play_state(GameWave.PlayState.PLAYING)
