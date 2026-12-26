extends SceneTree

var _failures := 0

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var theme := ThemeDB.get_project_theme()
	if theme == null or theme.default_font == null:
		_expect(false, "项目必须提供随包字体主题")
		quit(1)
		return
	# The project bundles Noto Sans SC as a variable font whose file default is
	# Thin (100), so a raw FontFile does not guarantee 400 body text. The gate
	# checks the effective instance weight for FontFile and FontVariation alike.
	var regular: Font = theme.default_font
	var heading: Font = theme.get_font("font", "Heading")
	var rich_bold: Font = theme.get_font("bold_font", "RichTextLabel")
	_expect(_effective_weight(regular) == 400, "默认字体必须为静态 400")
	_expect(heading != null, "标题必须提供粗体主题")
	_expect(rich_bold != null, "富文本必须提供粗体主题")
	if heading == null or rich_bold == null or _root_font(regular) == null:
		print("FONT_LAYOUT_TEST failures=%d" % _failures)
		quit(1)
		return
	_expect(heading != regular, "标题必须使用独立字体资源")
	_expect(_effective_weight(heading) >= 700, "标题必须为 700 字重")
	_expect(_root_font(heading).resource_path.begins_with("res://assets/fonts/"), "标题必须使用随包字体")
	for face: Font in [regular, heading]:
		for fallback: Font in face.fallbacks:
			var file: String = _root_font(fallback).resource_path
			if file.contains("/notosanskr/") or file.contains("/notosansthai/"):
				_expect(_effective_weight(fallback) == _effective_weight(face), "Fallback weight " + file)
	var sources: Variant = heading.get_meta("remote_fonts", [])
	var had_remote_sources: bool = heading.has_meta("remote_fonts")
	if had_remote_sources:
		heading.remove_meta("remote_fonts")
	var previous_locale := TranslationServer.get_locale()
	var previous_setting: Variant = ProjectSettings.get_setting("gamewave/ui_locale", "en")
	var previous_host_language: String = i18n.language()
	var regional_faces := {
		"ja": "NotoSansJP-400.woff2", "zh-hant": "NotoSansTC-400.woff2",
		"ko": "notosanskr/font.ttf", "th": "notosansthai/font.ttf",
	}
	for host: String in ["en", "ar", "fil", "ja", "zh-hant", "th", "ko", "en"]:
		var locale := "en" if host in ["ar", "fil"] else host
		ProjectSettings.set_setting("gamewave/ui_locale", locale)
		# The entry follows the SDK host language, not ProjectSettings alone.
		i18n._receive_language(host)
		# 1.5.30 rejects ar and retains the last valid context. Filipino is
		# valid for the SDK but deliberately falls back in this game's UI.
		var effective_host := i18n.language()
		_expect(effective_host == ("en" if host == "ar" else host), "SDK context " + host)
		# Use a fixed LTR fixture independently of the SDK-selected font.
		TranslationServer.set_locale("ja")
		var fixture_locale := TranslationServer.get_locale()
		_root_font(regular).allow_system_fallback = true
		var scene: Node = load("res://scenes/Main.tscn").instantiate()
		root.add_child(scene)
		await process_frame
		await process_frame
		_expect(TranslationServer.get_locale() == fixture_locale, "入口不得改动引擎全局语言 " + host)
		_expect(GameText.language() == effective_host, "文本语言必须跟随 SDK " + host)
		_expect(not _root_font(regular).allow_system_fallback, "入口必须关闭系统字体兜底")
		_expect(not _root_font(heading).allow_system_fallback, "入口必须关闭标题系统兜底")
		var client := scene.get_node_or_null("Client")
		if client == null:
			client = scene
		var current_regular := theme.default_font
		var current_heading := theme.get_font("font", "Heading")
		if regional_faces.has(host):
			var path: String = regional_faces[host]
			for face: Font in [current_regular, current_heading]:
				_expect(_root_font(face).resource_path.ends_with(path), "Regional face " + host)
				_expect(not _root_font(face).allow_system_fallback, "Bundled face " + host)
			_expect(current_regular.fallbacks == [regular], "No nested fallback " + host)
		else:
			_expect(current_regular == regular and current_heading == heading, "Restore theme " + host)
		var labels := client.find_children("*", "Label", true, false)
		var headings := 0
		for node in labels:
			var label := node as Label
			var font := label.get_theme_font("font")
			_expect(font == current_regular or font == current_heading, "控件必须使用项目主题字体")
			if label.theme_type_variation == &"Heading":
				headings += 1
				_expect(font == current_heading, "标题必须使用可更新的粗体资源")
			_expect(_effective_weight(font) >= 400, "控件字体必须至少为常规字重")
			_expect(not label.is_layout_rtl(), "The resolved Host locales in this fixture are LTR")
		_expect(headings == 1, "必须有一个使用粗体主题的标题")
		var buttons := client.find_children("*", "Button", true, false)
		# The template HUD has join and leave; this project adds a settings button
		# in the same action row, so require the row rather than an exact count.
		_expect(buttons.size() >= 2, "必须保留两个操作按钮")
		var actions: HBoxContainer = null
		for node in buttons:
			var parent := (node as Button).get_parent()
			if parent is HBoxContainer and parent.get_child_count() >= 2:
				actions = parent
				break
		_expect(actions != null, "操作按钮必须由同一个容器布局")
		if actions != null:
			var first := actions.get_child(0) as Button
			var second := actions.get_child(1) as Button
			_expect(first != null and second != null, "操作按钮必须是同一容器的按钮")
			if first != null and second != null:
				_expect(first.global_position.x < second.global_position.x, "LTR action order")
				for button: Button in [first, second]:
					_expect(button.get_theme_font("font") == current_regular, "按钮必须使用随包常规字体")
					_expect(Rect2(Vector2.ZERO, root.get_visible_rect().size).encloses(button.get_global_rect()), "按钮必须保持在视口内")
		if host == "ar":
			# As in the 1.5.30 template, exercise actual RTL layout separately
			# from unsupported-language fallback. No fake SDK locale is needed.
			TranslationServer.set_locale("ar")
			await process_frame
			await process_frame
			var hud: Control = client._hud
			_expect(hud._title.is_layout_rtl(), "RTL title")
			var previous: Button = null
			for action: Button in [hud._join, hud._leave, hud._settings]:
				_expect(action.is_layout_rtl(), "RTL action")
				_expect(root.get_visible_rect().encloses(action.get_global_rect()), "RTL bounds")
				if previous != null:
					_expect(previous.global_position.x > action.global_position.x, "RTL action order")
				previous = action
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
	_expect(not local_heading.allow_system_fallback, "独立本地标题字体必须关闭系统兜底")
	_expect(not local_rich_text.allow_system_fallback, "独立本地富文本粗体必须关闭系统兜底")
	local_scene.free()
	theme.set_font("font", "Heading", heading)
	theme.set_font("bold_font", "RichTextLabel", previous_rich_text)
	if had_remote_sources:
		heading.set_meta("remote_fonts", sources)
	TranslationServer.set_locale(previous_locale)
	ProjectSettings.set_setting("gamewave/ui_locale", previous_setting)
	i18n._receive_language(previous_host_language)
	print("FONT_LAYOUT_TEST failures=%d" % _failures)
	var output := OS.get_environment("CHECK_OUT")
	if not output.is_empty():
		var file := FileAccess.open(output.path_join("result.json"), FileAccess.WRITE)
		file.store_string(JSON.stringify({"ok": _failures == 0, "failures": _failures}))
		file.close()
	quit(0 if _failures == 0 else 1)

## Walks a FontVariation wrapper chain down to the bundled font file.
func _root_font(font: Font) -> Font:
	var current := font
	while current is FontVariation:
		current = current.base_font
	return current

## Resolves the weight the theme actually renders, including OpenType variation
## instances. A raw variable FontFile reports its file default (Thin for Noto
## Sans SC) instead of the intended 400/700 instance.
func _effective_weight(font: Font) -> int:
	if font == null:
		return 0
	if font is FontVariation:
		var weight := _effective_weight(font.base_font)
		var variation: Dictionary = font.variation_opentype
		var weight_tag: int = TextServerManager.get_primary_interface().name_to_tag("wght")
		if variation.has("weight"):
			weight = int(variation["weight"])
		elif variation.has(weight_tag):
			weight = int(variation[weight_tag])
		return weight
	return font.get_font_weight()

func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures += 1
		push_error("FONT_LAYOUT_TEST " + message)
