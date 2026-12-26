extends RefCounted

static func disable_theme_system_fallback(theme: Theme) -> void:
	disable_system_fallback(theme.default_font)
	disable_system_fallback(theme.get_font("font", "Heading"))
	disable_system_fallback(theme.get_font("bold_font", "RichTextLabel"))

static func disable_system_fallback(font: Font) -> void:
	if font == null:
		return
	if font is FontFile:
		font.allow_system_fallback = false
	if font is FontVariation:
		disable_system_fallback(font.base_font)
	for fallback: Font in font.fallbacks:
		disable_system_fallback(fallback)


# Always start from the authored fonts so repeated switches cannot grow fallback chains.
static func _local_font(original: Font, bold: bool) -> Font:
	if original.has_meta(&"authored_face"):
		original = original.get_meta(&"authored_face")
	var face: Font
	match GameText.language():
		"ja": face = preload("res://assets/fonts/generated/NotoSansJP-400.woff2")
		"zh-hant": face = preload("res://assets/fonts/generated/NotoSansTC-400.woff2")
		"ko": face = preload("res://assets/fonts/notosanskr/font.ttf")
		"th": face = preload("res://assets/fonts/notosansthai/font.ttf")
		_: return original
	var font := FontVariation.new()
	font.set_meta(&"authored_face", original)
	font.base_font = face
	font.fallbacks = [original]
	if GameText.language() in ["th", "ko"]:
		font.variation_opentype = {2003265652: 700 if bold else 400}
	elif bold:
		font.variation_embolden = 0.4
	disable_system_fallback(font)
	return font


static func bind_locale() -> void:
	var refresh := refresh_theme
	if not GameText.language_changed.is_connected(refresh):
		GameText.language_changed.connect(refresh)
	refresh_theme()


static func refresh_theme() -> void:
	var theme := ThemeDB.get_project_theme()
	theme.default_font = _local_font(theme.default_font, false)
	theme.set_font("font", "Heading", _local_font(theme.get_font("font", "Heading"), true))
	theme.set_font("bold_font", "RichTextLabel", _local_font(theme.get_font("bold_font", "RichTextLabel"), true))
	disable_theme_system_fallback(theme)


static func refresh_menu(theme: Theme) -> void:
	for type: StringName in theme.get_font_type_list():
		if not theme.has_font("font", type):
			continue
		var font := _local_font(theme.get_font("font", type), type != &"V2KeyCapLabel")
		disable_system_fallback(font)
		theme.set_font("font", type, font)
