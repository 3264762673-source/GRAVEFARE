class_name GameWaveTheme
extends RefCounted

const INK := Color("#111218")
const PANEL := Color(0.13, 0.14, 0.19, 0.74)
const FIELD := Color(0.18, 0.19, 0.25, 0.72)
const TEXT := Color("#f2f2ed")
const MUTED := Color("#a3a5af")
## Primary yellow accent aligned with the GameWave client and Web loader.
const ACCENT := Color("#fff45e")
## Legacy alias for the primary accent color.
const ACID := ACCENT
const CYAN := Color("#39d9ff")
const VIOLET := Color("#a94cff")
const LINE := Color(1.0, 1.0, 1.0, 0.14)

const _DARK_DISABLED := Color(0.26, 0.27, 0.32, 0.82)
const _TEXT_DISABLED := Color(0.55, 0.56, 0.61, 1.0)
const _ACCENT_HOVER := Color("#fff785")
const _ACCENT_PRESSED := Color("#ebe047")

## A fresh theme per widget; merging never changes a game's shared resources.
static func apply(control: Control) -> void:
	var inherited: Array[Theme] = []
	var ancestor := control.get_parent()
	while ancestor is Control:
		if ancestor.theme != null: inherited.push_front(ancestor.theme)
		ancestor = ancestor.get_parent()
	var resolved := create_theme()
	for source: Theme in inherited: resolved.merge_with(source)
	if control.theme != null: resolved.merge_with(control.theme)
	control.theme = resolved

static func create_theme(overrides: Theme = null) -> Theme:
	var theme := Theme.new()
	theme.default_font_size = 16
	theme.set_constant("separation", "VBoxContainer", 12)
	theme.set_constant("separation", "HBoxContainer", 8)
	for type_name: String in ["HFlowContainer", "VFlowContainer"]:
		theme.set_constant("h_separation", type_name, 8)
		theme.set_constant("v_separation", type_name, 12)
	for edge: String in ["left", "top", "right", "bottom"]:
		theme.set_constant("margin_" + edge, "MarginContainer", 16)
	theme.set_type_variation("Heading", "Label")
	theme.set_type_variation("GameWaveHeading", "Heading")
	theme.set_type_variation("GameWaveTitle", "Heading")
	theme.set_type_variation("GameWaveCaption", "Label")
	theme.set_type_variation("GameWaveMuted", "Label")
	theme.set_type_variation("GameWaveInfo", "Label")
	theme.set_type_variation("GameWaveError", "Label")
	theme.set_font_size("font_size", "GameWaveHeading", 24)
	theme.set_font_size("font_size", "GameWaveTitle", 32)
	theme.set_font_size("font_size", "GameWaveCaption", 12)
	theme.set_color("font_color", "GameWaveMuted", MUTED)
	theme.set_color("font_color", "GameWaveCaption", MUTED)
	theme.set_color("font_color", "GameWaveInfo", CYAN)
	theme.set_color("font_color", "GameWaveError", VIOLET)
	theme.set_color("accent", "GameWaveUI", ACCENT)
	theme.set_color("info", "GameWaveUI", CYAN)
	theme.set_color("muted", "GameWaveUI", MUTED)
	for type_name: String in ["GameWaveBackdrop", "GameWaveOverlay"]:
		theme.set_type_variation(type_name, "PanelContainer")
		var background := panel_style(INK if type_name == "GameWaveBackdrop" else Color(0, 0, 0, 0.78), Color.TRANSPARENT, 0, 0)
		background.shadow_size = 0
		theme.set_stylebox("panel", type_name, background)
	theme.set_color("font_color", "Label", TEXT)
	theme.set_color("font_color", "RichTextLabel", TEXT)
	theme.set_color("default_color", "RichTextLabel", TEXT)
	theme.set_color("font_color", "LineEdit", TEXT)
	theme.set_color("font_placeholder_color", "LineEdit", MUTED)
	theme.set_color("font_uneditable_color", "LineEdit", _TEXT_DISABLED)
	theme.set_stylebox("normal", "LineEdit", panel_style(FIELD, LINE, 12, 12))
	theme.set_stylebox("focus", "LineEdit", panel_style(FIELD, ACCENT, 12, 12))
	theme.set_stylebox("read_only", "LineEdit", panel_style(_DARK_DISABLED, LINE, 12, 12))
	theme.set_stylebox("normal", "RichTextLabel", panel_style(Color(0.08, 0.09, 0.12, 0.52), LINE, 16, 14))
	theme.set_stylebox("focus", "RichTextLabel", panel_style(Color(0.08, 0.09, 0.12, 0.52), ACCENT, 16, 14))
	theme.set_stylebox("panel", "PanelContainer", panel_style())
	theme.set_stylebox("focus", "ScrollContainer", _focus_style(12, 0))
	theme.set_type_variation("GameWaveAvatar", "PanelContainer")
	theme.set_stylebox("panel", "GameWaveAvatar", panel_style(FIELD, LINE, 10, 6))
	theme.set_stylebox("panel", "PopupMenu", panel_style())
	theme.set_color("font_color", "PopupMenu", TEXT)
	theme.set_color("font_hover_color", "PopupMenu", TEXT)
	theme.set_stylebox("hover", "PopupMenu", panel_style(FIELD, ACCENT, 10, 8))
	_register_item_list(theme)
	_register_window(theme)
	_register_button(theme, "Button", FIELD, LINE, TEXT)
	theme.set_type_variation("AccentButton", "Button")
	theme.set_type_variation("QuietButton", "Button")
	theme.set_type_variation("DangerButton", "Button")
	theme.set_type_variation("GameWaveChatTab", "QuietButton")
	theme.set_type_variation("GameWaveChatLog", "RichTextLabel")
	_register_button(theme, "AccentButton", ACCENT, ACCENT, INK)
	_register_button(theme, "QuietButton", Color(1.0, 1.0, 1.0, 0.08), LINE, TEXT)
	_register_button(theme, "DangerButton", VIOLET, VIOLET, TEXT)
	theme.set_stylebox("normal", "GameWaveChatLog", StyleBoxEmpty.new())
	theme.set_stylebox("focus", "GameWaveChatLog", _focus_style(12, 4))
	theme.set_stylebox("pressed", "GameWaveChatTab", panel_style(Color(ACCENT.r, ACCENT.g, ACCENT.b, 0.12), ACCENT, 10, 8))
	theme.set_stylebox("hover_pressed", "GameWaveChatTab", panel_style(Color(ACCENT.r, ACCENT.g, ACCENT.b, 0.18), ACCENT, 10, 8))
	theme.set_color("font_pressed_color", "GameWaveChatTab", ACCENT)
	theme.set_color("font_hover_pressed_color", "GameWaveChatTab", ACCENT)
	_register_button(theme, "OptionButton", FIELD, LINE, TEXT)
	var track := panel_style(FIELD, LINE, 4, 0)
	track.shadow_size = 0
	track.content_margin_top = 3
	track.content_margin_bottom = 3
	theme.set_stylebox("slider", "HSlider", track)
	var filled := track.duplicate() as StyleBoxFlat
	filled.bg_color = ACCENT
	theme.set_stylebox("grabber_area", "HSlider", filled)
	theme.set_stylebox("grabber_area_highlight", "HSlider", filled)
	var project_theme := ThemeDB.get_project_theme()
	if project_theme != null: theme.merge_with(project_theme)
	if overrides != null: theme.merge_with(overrides)
	return theme

static func panel_style(background: Color = PANEL, border: Color = LINE, radius: int = 20, padding: int = 20) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = background
	style.border_color = border
	style.set_border_width_all(1)
	style.corner_radius_top_left = radius
	style.corner_radius_top_right = radius
	style.corner_radius_bottom_left = radius
	style.corner_radius_bottom_right = radius
	style.content_margin_left = padding
	style.content_margin_top = padding
	style.content_margin_right = padding
	style.content_margin_bottom = padding
	style.shadow_color = Color(0.0, 0.0, 0.0, 0.26)
	style.shadow_size = 12
	style.shadow_offset = Vector2(0, 6)
	return style

static func _register_button(theme: Theme, type_name: String, background: Color, border: Color, font: Color) -> void:
	var hover_bg := _ACCENT_HOVER if type_name == "AccentButton" else background.lightened(0.08)
	var pressed_bg := _ACCENT_PRESSED if type_name == "AccentButton" else background.darkened(0.08)
	theme.set_color("font_color", type_name, font)
	theme.set_color("font_hover_color", type_name, font)
	theme.set_color("font_pressed_color", type_name, font)
	theme.set_color("font_hover_pressed_color", type_name, font)
	theme.set_color("font_focus_color", type_name, font)
	theme.set_color("font_disabled_color", type_name, _TEXT_DISABLED)
	theme.set_stylebox("normal", type_name, panel_style(background, border, 14, 10))
	theme.set_stylebox("hover", type_name, panel_style(hover_bg, ACCENT, 14, 10))
	theme.set_stylebox("pressed", type_name, panel_style(pressed_bg, ACCENT, 14, 10))
	theme.set_stylebox("hover_pressed", type_name, panel_style(pressed_bg.lightened(0.04), ACCENT, 14, 10))
	theme.set_stylebox("focus", type_name, _focus_style(14, 10))
	theme.set_stylebox("disabled", type_name, panel_style(_DARK_DISABLED, LINE, 14, 10))

static func _register_item_list(theme: Theme) -> void:
	var selected := Color(ACCENT.r, ACCENT.g, ACCENT.b, 0.20)
	var hovered := Color(ACCENT.r, ACCENT.g, ACCENT.b, 0.12)
	theme.set_color("font_color", "ItemList", TEXT)
	theme.set_color("font_hovered_color", "ItemList", TEXT)
	theme.set_color("font_selected_color", "ItemList", TEXT)
	theme.set_color("font_hovered_selected_color", "ItemList", TEXT)
	theme.set_color("font_disabled_color", "ItemList", _TEXT_DISABLED)
	theme.set_color("guide_color", "ItemList", Color.TRANSPARENT)
	theme.set_stylebox("panel", "ItemList", panel_style(Color(0.08, 0.09, 0.12, 0.44), LINE, 16, 12))
	theme.set_stylebox("focus", "ItemList", _focus_style(16, 4))
	theme.set_stylebox("hovered", "ItemList", panel_style(hovered, ACCENT, 10, 8))
	theme.set_stylebox("selected", "ItemList", panel_style(selected, ACCENT, 10, 8))
	theme.set_stylebox("selected_focus", "ItemList", panel_style(selected, ACCENT, 10, 8))
	theme.set_stylebox("hovered_selected", "ItemList", panel_style(Color(ACCENT.r, ACCENT.g, ACCENT.b, 0.26), ACCENT, 10, 8))

static func _register_window(theme: Theme) -> void:
	var dialog_panel := panel_style(Color(0.10, 0.11, 0.15, 0.96), LINE, 20, 18)
	theme.set_stylebox("panel", "AcceptDialog", dialog_panel)
	theme.set_stylebox("panel", "ConfirmationDialog", dialog_panel)
	theme.set_stylebox("embedded_border", "Window", dialog_panel)
	theme.set_stylebox("embedded_border", "AcceptDialog", dialog_panel)
	theme.set_stylebox("embedded_border", "ConfirmationDialog", dialog_panel)
	theme.set_color("title_color", "Window", TEXT)
	theme.set_color("title_color", "AcceptDialog", TEXT)
	theme.set_color("title_color", "ConfirmationDialog", TEXT)
	theme.set_color("font_color", "AcceptDialog", TEXT)
	theme.set_color("font_color", "ConfirmationDialog", TEXT)

static func _focus_style(radius: int, padding: int) -> StyleBoxFlat:
	var style := panel_style(Color.TRANSPARENT, ACCENT, radius, padding)
	style.shadow_color = Color.TRANSPARENT
	style.shadow_size = 0
	return style
