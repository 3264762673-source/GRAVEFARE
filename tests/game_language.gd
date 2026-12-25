extends SceneTree
## Run with g2-test game_language in an isolated user directory.
var checks := 0
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("GAME_LANGUAGE_FAIL ", label)


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	for arg in args:
		if arg.begins_with("--expect="):
			check(GameText.language() == arg.trim_prefix("--expect="), "launch " + arg)
			_finish()
			return
	if FileAccess.file_exists(GameText.PREFS):
		printerr("Use a clean test profile")
		quit(2)
		return
	if args.has("legacy-preference") or args.has("early-overlay"):
		var seed := ConfigFile.new()
		seed.set_value("ui", "language", "zh-TW")
		seed.set_value("future", "untouched", 17)
		check(seed.save(GameText.PREFS) == OK, "seed language preference")
		i18n._receive_language("id")
		if args.has("early-overlay"):
			check(i18n.set_language("ja"), "early overlay accepted")
			check(GameText.language() == "ja" and GameText.preference == "ja", "early overlay wins")
		else:
			check(GameText.language() == "zh-hant" and GameText.preference == "zh-hant", "legacy preference")
		GameText.select("")
		check(GameText.language() == "id" and GameText.preference.is_empty(), "restore following")
		check(seed.load(GameText.PREFS) == OK and seed.get_value("future", "untouched") == 17, "keep other fields")
		_finish()
		return
	i18n._receive_language("id")
	check(GameText.language() == "id" and GameText.preference == "", "initial host")
	for raw: String in ["zh", "zh-TW", "zh_CN", "zh-Hant", "", "fil", "unknown"]:
		check(GameText.match_host(raw) == "en", raw)
	for code: String in ["ro", "tr", "th", "nl", "pt"]:
		check(GameText.match_host(" " + code.to_upper() + "_" + code + " ") == code, code)
	var placeholder := RegEx.create_from_string("\\{[a-zA-Z0-9_]+\\}")
	var main = load("res://game/v2/menu/V2MainMenu.tscn").instantiate()
	root.add_child(main)
	var pause_menu := preload("res://game/hud/pause_menu.gd").new()
	root.add_child(pause_menu)
	var settings := GameSettings.new()
	pause_menu.bind(settings)
	pause_menu.open_settings()
	await process_frame
	var picker: OptionButton = pause_menu._controls[&"language"]
	var manifest: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://manifest.json")).game
	check(manifest.supported_languages.size() == 16 and not manifest.supported_languages.has("ru"), "World languages")
	check(picker.item_count == manifest.supported_languages.size() + 1 and picker.selected == 0, "default picker")
	var messages: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://localization/messages.json")).messages
	for index in range(1, picker.item_count):
		var code: String = picker.get_item_metadata(index)
		picker.item_selected.emit(index)
		await process_frame
		check(GameText.language() == code and picker.selected == index, "selected " + code)
		check(picker.get_item_text(0) == messages["settings.follow"].translations[code], "follow " + code)
		check(main.settings_button.text == messages["v2.menu.settings"].translations[code], "main " + code)
		check(pause_menu._captions[&"settings"].text == messages["settings.title"].translations[code], "pause " + code)
		check(pause_menu.settings_open(), "settings retained " + code)
		for key: String in messages:
			var value: String = messages[key].translations.get(code, "")
			var source: String = messages[key].translations.en
			check(not value.strip_edges().is_empty() and GameText.text(key, "") == value, key + "/" + code)
			if "{" in source or "{" in value:
				check(_tokens(placeholder, value) == _tokens(placeholder, source), "tokens " + key + "/" + code)
	GameText.select("th")
	i18n._receive_language("ja")
	check(GameText.language() == "th", "manual survives host change")
	var saved := ConfigFile.new()
	check(saved.load(GameText.PREFS) == OK and saved.get_value("ui","language") == "th", "saved manual")
	GameText.select("ja")
	GameText.select("")
	check(saved.load(GameText.PREFS) == OK and saved.get_value("ui","language") == "", "same language follow")
	for pair: Array in [["id","id"], ["zh-TW","en"], ["ja","ja"], ["fil","en"], ["fr","fr"]]:
		i18n._receive_language(pair[0])
		check(GameText.language() == pair[1] and picker.selected == 0, "follow " + pair[0])
	# Exercise the same host-only entry point used by the native floating window.
	for code: String in manifest.supported_languages:
		check(manifest.translations.has(code) and GameText.OPTIONS.has(code), "listed " + code)
		check(i18n.set_language(code) and GameText.language() == code, "overlay " + code)
		check(picker.get_item_metadata(picker.selected) == code, "picker follows " + code)
		check(main.settings_button.text == messages["settings.title"].translations[code], "live menu " + code)
	GameText.select("")
	i18n._receive_language("zh")
	check(GameText.language() == "en", "Chinese in follow mode")
	var changes: Array[int] = [0]
	var update_counter := func() -> void: changes[0] += 1
	GameText.language_changed.connect(update_counter)
	check(i18n.set_language("zh") and GameText.language() == "zh", "explicit same-code Chinese")
	check(changes[0] == 1, "same-code choice refreshes once")
	check(i18n.set_language("zh") and changes[0] == 1, "duplicate choice does not refresh")
	GameText.language_changed.disconnect(update_counter)
	check(i18n.set_language("zh-TW") and GameText.language() == "zh-hant", "traditional alias")
	picker.item_selected.emit(GameText.OPTIONS.keys().find("ja"))
	check(i18n.language() == "ja" and GameText.language() == "ja", "game wins")
	i18n._receive_language("id")
	check(i18n.language() == "ja", "passive context preserves manual language")
	check(i18n.set_language("ko") and GameText.preference == "ko", "overlay wins")
	check(saved.load(GameText.PREFS) == OK and saved.get_value("ui", "language") == "ko", "overlay persisted")
	check(not i18n.set_language("not-a-language") and GameText.preference == "ko", "invalid overlay ignored")
	check(not i18n.set_language("") and GameText.preference == "ko", "empty overlay ignored")
	GameText.select("")
	check(GameText.language() == "id" and picker.selected == 0, "return to latest host")
	i18n._receive_language("fr")
	var labels: Dictionary = GameText._messages["world.join"].translations
	var old: String = labels.fr
	labels.fr = ""
	check(GameText.text("world.join", "wrong") == "Join" and GameText.language() == "fr", "single fallback")
	labels.fr = old
	GameText._available.erase("th")
	GameText.select("th")
	check(GameText.language() == "en" and GameText.preference == "th", "missing pack")
	GameText._available.th = true
	GameText.select("")
	main.queue_free()
	pause_menu.queue_free()
	settings.free()
	await process_frame
	_finish()


func _finish() -> void:
	print("GAME_LANGUAGE_RESULT checks=%d failures=%d" % [checks, failures])
	quit(0 if failures == 0 else 1)

func _tokens(pattern: RegEx, value: String) -> Array[String]:
	var tokens: Array[String] = []
	for found: RegExMatch in pattern.search_all(value):
		tokens.append(found.get_string())
	tokens.sort()
	return tokens
