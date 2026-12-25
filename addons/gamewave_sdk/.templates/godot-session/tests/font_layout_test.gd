extends SceneTree

var _failures := 0

func _initialize() -> void:
	create_timer(10.0).timeout.connect(func() -> void:
		_expect(false, "Timed out waiting for the layout test")
		_finish())
	_run.call_deferred()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var locale := "en"
	if args.size() == 1 and args[0].begins_with("--language="):
		locale = args[0].trim_prefix("--language=")
	elif args.size() == 2 and args[0] == "--language":
		locale = args[1]
	elif not args.is_empty():
		_expect(false, "Expected --language=<code>")
		_finish()
		return
	if locale not in ["en", "zh", "id", "ar"]:
		_expect(false, "Expected en, zh, id or ar")
		_finish()
		return
	var theme := ThemeDB.get_project_theme()
	if theme == null or not theme.default_font is FontVariation:
		_expect(false, "Expected the bundled project font")
		_finish()
		return
	var regular := theme.default_font as FontVariation
	var bold := theme.get_font("font", "Heading") as FontVariation
	if not regular.base_font is FontFile or bold == null or bold == regular:
		_expect(false, "Expected a bundled font file and a separate heading font")
		_finish()
		return
	_expect(regular.base_font.get_font_weight() == 400, "Expected regular weight 400")
	var sources: Variant = bold.get_meta("remote_fonts", [])
	bold.remove_meta("remote_fonts")
	TranslationServer.set_locale("ja")
	var files: Array[FontFile] = [regular.base_font]
	for fallback in regular.fallbacks:
		if fallback is FontVariation and fallback.base_font is FontFile:
			files.append(fallback.base_font)
		elif fallback is FontFile:
			files.append(fallback)
		else:
			_expect(false, "Unexpected bundled fallback font")
	for file in files:
		file.allow_system_fallback = true
	var scene: Node = load("res://scenes/Main.tscn").instantiate()
	root.add_child(scene)
	await process_frame
	await process_frame
	# Arabic is outside the SDK catalog. Check the real entry fallback before
	# exercising Godot's RTL layout on the same controls.
	if locale == "ar":
		_expect(i18n.language().is_empty(), "Unsupported Arabic must use caller defaults")
		_expect(TranslationServer.get_locale() == "en", "Entry must fall back to English")
		TranslationServer.set_locale("ar")
		await process_frame
		await process_frame
	elif not args.is_empty():
		_expect(i18n.language() == locale, "Unexpected SDK language")
	_expect(TranslationServer.get_locale() == locale, "Unexpected layout locale")
	for file in files:
		_expect(not file.allow_system_fallback, "System fallback enabled for " + file.resource_path)
	_expect(_check_hud(scene._hud, regular, bold, locale == "ar"), "HUD checks did not complete")
	scene.queue_free()
	await process_frame

	var local_heading := FontFile.new()
	var local_rich_text := FontFile.new()
	local_heading.load_dynamic_font("res://assets/fonts/generated/NotoSans-400.woff2")
	local_rich_text.load_dynamic_font("res://assets/fonts/generated/NotoSans-400.woff2")
	local_heading.allow_system_fallback = true
	local_rich_text.allow_system_fallback = true
	var previous_rich_text := theme.get_font("bold_font", "RichTextLabel")
	theme.set_font("font", "Heading", local_heading)
	theme.set_font("bold_font", "RichTextLabel", local_rich_text)
	var local_scene: Node = load("res://scenes/Main.tscn").instantiate()
	local_scene.call("_enter_tree")
	_expect(not local_heading.allow_system_fallback, "Disable fallback for local headings")
	_expect(not local_rich_text.allow_system_fallback, "Disable fallback for local rich text")
	local_scene.free()
	theme.set_font("font", "Heading", bold)
	theme.set_font("bold_font", "RichTextLabel", previous_rich_text)
	bold.set_meta("remote_fonts", sources)
	_finish()

func _check_hud(hud: Control, regular: Font, bold: Font, rtl: bool) -> bool:
	_expect(hud._title.theme_type_variation == &"Heading", "Title must use Heading")
	for label: Label in [hud._title, hud._status, hud._count, hud._progress, hud._health, hud._board]:
		_expect(label.get_theme_font("font") == (bold if label == hud._title else regular), "Unexpected HUD font")
		_expect(label.is_layout_rtl() == rtl, "Label direction must match the launch language")
	var actions: Node = hud._join.get_parent()
	_expect(actions is HBoxContainer, "Expected a horizontal action row")
	var previous: Button
	for button: Button in [hud._join, hud._leave, hud._settings]:
		_expect(button.is_layout_rtl() == rtl, "Action direction must match the layout locale")
		_expect(button.get_parent() == actions, "Actions must share a row")
		_expect(button.get_theme_font("font") == regular, "Actions must use the regular font")
		_expect(root.get_visible_rect().encloses(button.get_global_rect()), "Action outside viewport")
		if previous != null:
			var delta := button.global_position.x - previous.global_position.x
			_expect(delta < 0 if rtl else delta > 0, "Incorrect action order")
		previous = button
	return true

func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures += 1
		push_error("FONT_LAYOUT_TEST " + message)

func _finish() -> void:
	print("FONT_LAYOUT_TEST failures=%d" % _failures)
	quit(0 if _failures == 0 else 1)
