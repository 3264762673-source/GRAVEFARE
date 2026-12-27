extends SceneTree

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 2 or args[0] != "--text-file" or not FileAccess.file_exists(args[1]):
		push_error("FONT_CHECK: pass --text-file with a UTF-8 file containing the complete UI text")
		quit(2)
		return
	var file := FileAccess.open(args[1], FileAccess.READ)
	if file == null:
		push_error("FONT_CHECK: failed to read text file")
		quit(2)
		return
	var text := file.get_as_text()
	if text.strip_edges().is_empty():
		push_error("FONT_CHECK: text file must not be empty")
		quit(2)
		return
	var theme := ThemeDB.get_project_theme()
	if theme == null or theme.default_font == null:
		push_error("FONT_CHECK: project theme or default font failed to load; prepare fonts and import the project first")
		quit(2)
		return
	var label := Label.new()
	root.add_child(label)
	var font := label.get_theme_font("font", "Label")
	preload("res://client/ui_fonts.gd").disable_system_fallback(font)
	var missing: Dictionary = {}
	for index in text.length():
		var codepoint := text.unicode_at(index)
		# Layout control characters have no visible glyph and are excluded from missing-glyph checks.
		if codepoint in [9, 10, 13] or (codepoint >= 0x200B and codepoint <= 0x200F) or (codepoint >= 0x202A and codepoint <= 0x202E) or (codepoint >= 0x2066 and codepoint <= 0x2069):
			continue
		if not font.has_char(codepoint):
			missing[codepoint] = true
	for codepoint: int in missing:
		push_error("FONT_CHECK: missing U+%04X %s" % [codepoint, String.chr(codepoint)])
	print("FONT_CHECK missing=%d checked=%d" % [missing.size(), text.length()])
	quit(0 if missing.is_empty() else 1)
