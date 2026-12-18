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
