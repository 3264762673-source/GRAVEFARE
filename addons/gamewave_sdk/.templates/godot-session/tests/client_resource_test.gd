extends SceneTree

## Run from source or as an external script against the exported native client.
var _failures := 0
var _checks := 0

func _initialize() -> void:
	_run.call_deferred()

func _check(value: bool, label: String) -> void:
	_checks += 1
	if not value:
		_failures += 1
		push_error("CLIENT_RESOURCE_TEST " + label)

func _run() -> void:
	_check(not OS.has_feature("dedicated_server"), "client has no dedicated-server feature")
	var console_font := load("res://addons/gamewave_sdk/console/fonts/RobotoMono.ttf") as Font
	_check(console_font != null and console_font.has_char(65), "client retains the SDK console font")
	var theme := ThemeDB.get_project_theme()
	if theme == null or theme.default_font == null:
		_check(false, "client retains the project theme and font")
		quit(1)
		return
	var regular := theme.default_font as FontVariation
	var bold := theme.get_font("font", "Heading") as FontVariation
	_check(regular != null and bold != null, "client keeps regular and heading fonts")
	if regular == null or bold == null:
		quit(1)
		return
	# This local check exercises the bundled font, without a remote 700 download.
	bold.remove_meta("remote_fonts")
	var scene := load("res://scenes/Main.tscn").instantiate() as Node
	root.add_child(scene)
	await process_frame
	await process_frame
	_check(ResourceLoader.has_cached("res://client/session_hud.gd"), "client loads its HUD")
	_check(ResourceLoader.has_cached("res://client/ui_fonts.gd"), "client configures bundled fonts")
	_check(not regular.base_font.allow_system_fallback, "client does not fall back to system fonts")
	_check(regular.base_font.get_font_weight() == 400, "bundled regular font is preserved")
	for character: String in "GameWave session 0123456789":
		_check(regular.has_char(character.unicode_at(0)), "bundled font covers " + character)
	_check(scene._hud != null and scene._hud.is_inside_tree(), "HUD is attached")
	_check(scene._hud._title.get_theme_font("font") == bold, "heading retains the project font")
	scene.queue_free()
	await process_frame
	print("CLIENT_RESOURCE_RESULT checks=%d failures=%d" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)
