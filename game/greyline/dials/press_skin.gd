extends RefCounted
## Each face is an illustration in a lossless sheet. Labels stay live so the
## same physical plate can take either language without changing its shape.

const RESTORE: StringName = &"_greyline_appearance"
const OVERRIDES: Array[StringName] = [
	&"theme_override_styles/normal",
	&"theme_override_styles/hover",
	&"theme_override_styles/pressed",
	&"theme_override_styles/disabled",
	&"theme_override_styles/hover_pressed",
	&"theme_override_styles/focus",
	&"theme_override_fonts/font",
	&"theme_override_colors/font_color",
	&"theme_override_colors/font_focus_color",
	&"theme_override_colors/font_hover_color",
	&"theme_override_colors/font_pressed_color",
	&"theme_override_colors/font_disabled_color",
	&"theme_override_colors/font_outline_color",
	&"theme_override_constants/outline_size",
	&"texture_filter",
]
const SWITCHES: Texture2D = preload("res://assets/client/greyline/controls/plates.png")
const WINDOWS: Array[Rect2] = [
	Rect2(24, 83, 1055, 255), Rect2(1093, 83, 1057, 255),
	Rect2(24, 382, 1055, 256), Rect2(1093, 382, 1057, 256),
]
const PLATES: Texture2D = preload("res://assets/client/greyline/controls/nameplates.png")
const TOP: Array[int] = [26, 222, 413, 601, 791]
const INK = Color("fff1d2")
const BRASS = Color("ffd488")
const UiKit = preload("res://ui/ui_kit.gd")


static func face(row: int, compact: bool = false, inset: float = 0.0) -> StyleBoxTexture:
	var skin := StyleBoxTexture.new()
	if compact:
		var region: Rect2 = WINDOWS[row if row < 4 else 0]
		var scale: Vector2 = SWITCHES.get_size() / Vector2(2172, 724)
		skin.texture = SWITCHES
		skin.region_rect = Rect2(region.position * scale, region.size * scale)
		if row == 4:
			skin.modulate_color = Color("8a8e92")
	else:
		skin.texture = PLATES
		var ratio := PLATES.get_size() / Vector2(1621, 970)
		skin.region_rect = Rect2(Vector2(27, TOP[row]) * ratio, Vector2(1566, 167) * ratio)
	skin.expand_margin_top = -inset
	skin.expand_margin_bottom = -inset
	skin.texture_margin_left = 0
	skin.texture_margin_right = 0
	skin.texture_margin_top = 0
	skin.texture_margin_bottom = 0
	skin.content_margin_left = 22
	skin.content_margin_right = 22
	skin.content_margin_top = 5
	skin.content_margin_bottom = 5
	return skin


## Shared pause controls return to their exact pre-campaign theme. A missing
## override is stored as null, so the parent theme can change while we play.
static func reset(button: Button) -> void:
	if not button.has_meta(RESTORE):
		return
	var kept: Dictionary = button.get_meta(RESTORE)
	for field: StringName in OVERRIDES:
		button.set(field, kept[field])
	button.remove_meta(RESTORE)


static func fit(
		button: Button, primary: bool = false, compact: bool = false, inset: float = 0.0
) -> void:
	if not button.has_meta(RESTORE):
		var kept: Dictionary = {}
		for field: StringName in OVERRIDES:
			kept[field] = button.get(field)
		button.set_meta(RESTORE, kept)
	button.add_theme_stylebox_override(&"normal", face(2 if primary else 0, compact, inset))
	button.add_theme_stylebox_override(&"hover", face(1, compact, inset))
	button.add_theme_stylebox_override(&"pressed", face(3, compact, inset))
	button.add_theme_stylebox_override(&"disabled", face(4, compact, inset))
	button.add_theme_stylebox_override(&"hover_pressed", face(3, compact, inset))
	button.add_theme_stylebox_override(&"focus", StyleBoxEmpty.new())
	button.add_theme_font_override(&"font", UiKit.font("bold"))
	button.add_theme_color_override(&"font_color", INK)
	button.add_theme_color_override(&"font_focus_color", BRASS)
	button.add_theme_color_override(&"font_hover_color", Color.WHITE)
	button.add_theme_color_override(&"font_pressed_color", BRASS)
	button.add_theme_color_override(&"font_disabled_color", Color("a6acae"))
	button.add_theme_color_override(&"font_outline_color", Color("0e141a"))
	button.add_theme_constant_override(&"outline_size", 5)
	button.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
