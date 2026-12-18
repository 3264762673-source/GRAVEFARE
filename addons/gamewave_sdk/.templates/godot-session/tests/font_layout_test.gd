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
	var regular := theme.default_font as FontVariation
	_expect(regular != null and regular.base_font.get_font_weight() == 400, "默认字体必须为静态 400")
	var bold := theme.get_font("font", "Heading") as FontVariation
	_expect(bold != null, "标题必须提供粗体主题")
	var sources: Variant = bold.get_meta("remote_fonts", [])
	bold.remove_meta("remote_fonts")
	var previous_locale := TranslationServer.get_locale()
	var previous_setting: Variant = ProjectSettings.get_setting("gamewave/ui_locale", "en")
	for locale: String in ["en", "ar"]:
		ProjectSettings.set_setting("gamewave/ui_locale", locale)
		TranslationServer.set_locale("ja")
		regular.base_font.allow_system_fallback = true
		var scene: Node = load("res://scenes/Main.tscn").instantiate()
		root.add_child(scene)
		await process_frame
		await process_frame
		_expect(TranslationServer.get_locale() == locale, "入口必须采用生成语种")
		_expect(not regular.base_font.allow_system_fallback, "入口必须关闭系统字体兜底")
		var client := scene.get_node_or_null("Client")
		if client == null:
			client = scene
		var labels := client.find_children("*", "Label", true, false)
		var headings := 0
		for node in labels:
			var label := node as Label
			var font := label.get_theme_font("font")
			_expect(font == regular or font == bold, "控件必须使用项目主题字体")
			if label.theme_type_variation == &"Heading":
				headings += 1
				_expect(font == bold, "标题必须使用可更新的粗体资源")
			_expect(label.is_layout_rtl() == (locale == "ar"), "文本方向必须匹配生成语种")
		_expect(headings == 1, "必须有一个使用粗体主题的标题")
		var buttons := client.find_children("*", "Button", true, false)
		_expect(buttons.size() == 2, "必须保留两个操作按钮")
		if buttons.size() == 2:
			var first := buttons[0] as Button
			var second := buttons[1] as Button
			_expect(first.get_parent() is HBoxContainer and first.get_parent() == second.get_parent(), "操作按钮必须由同一个容器布局")
			_expect(first.global_position.x > second.global_position.x if locale == "ar" else first.global_position.x < second.global_position.x, "按钮顺序必须随文本方向切换")
			for node in buttons:
				var button := node as Button
				_expect(button.get_theme_font("font") == regular, "按钮必须使用随包常规字体")
				_expect(Rect2(Vector2.ZERO, root.get_visible_rect().size).encloses(button.get_global_rect()), "按钮必须保持在视口内")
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
	theme.set_font("font", "Heading", bold)
	theme.set_font("bold_font", "RichTextLabel", previous_rich_text)
	bold.set_meta("remote_fonts", sources)
	TranslationServer.set_locale(previous_locale)
	ProjectSettings.set_setting("gamewave/ui_locale", previous_setting)
	print("FONT_LAYOUT_TEST failures=%d" % _failures)
	quit(0 if _failures == 0 else 1)

func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures += 1
		push_error("FONT_LAYOUT_TEST " + message)
