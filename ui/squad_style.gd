extends RefCounted
## Shared theme builder for the two hero-squad HUDs (SQ-HUD).
##
## The classic chapters keep the global `ui/ui_style.gd`; the squad HUD must look different
## (mobile: translucent dark discs, gold rings; PC: the Arknights: Endfield neutral grey terminal),
## so it builds its own Theme from the token tables in `ui/squad_style_mobile.gd` /
## `ui/squad_style_pc.gd` instead of touching the shared style file. SquadHud* scenes apply it to
## their root in `squad_hud.gd:_ready()`.
##
## Token keys mirror `ui_style.gd` where they overlap (text*, accent, hp, sizes, radius) so the two
## tables stay readable next to each other. Extra keys are the squad-only roles (gold ring, skill
## cyan, chip, cut corner, key badge).
##
## Widgets are addressed by theme type / variation:
##   Label: default (bright), HudLabel (muted), HudNum (big number), HudGold (signal), HudCap (tiny)
##   PanelContainer: HudPanel (block plate), HudChip (rounded resource chip), HudCard (soft capsule)
##   ProgressBar: HudHp, HudShield, HudBurst (each owns its groove + fill)
##   Button: Round (skill disc), RoundBig (attack disc), KeyBadge (white keyboard square)

const PILL := 999.0


static func build(t: Dictionary) -> Theme:
	var theme := Theme.new()
	var body: Font = _font(t, "font_body")
	var bold: Font = _font(t, "font_bold")
	var display: Font = _font(t, "font_display")
	# Declare the variations so theme_type_variation resolves even for controls whose class does not
	# advertise them (ProgressBar, Panel, Button, Label).
	for pair in [["HudLabel", "Label"], ["HudNum", "Label"], ["HudGold", "Label"], ["HudCap", "Label"],
			["HudTitle", "Label"], ["HudBadge", "Label"], ["HudPanel", "PanelContainer"],
			["HudChip", "PanelContainer"], ["HudCard", "PanelContainer"], ["HudGhost", "PanelContainer"],
			["HudDisc", "Panel"], ["HudHp", "ProgressBar"], ["HudShield", "ProgressBar"],
			["HudBurst", "ProgressBar"], ["Round", "Button"], ["RoundBig", "Button"], ["KeyBadge", "Button"]]:
		theme.set_type_variation(StringName(pair[0]), StringName(pair[1]))
	_label(theme, "Label", body, int(t["size_body"]), t["text"])
	_label(theme, "HudLabel", body, int(t["size_caption"]), t["text_muted"])
	_label(theme, "HudNum", bold, int(t["size_number"]), t["text"])
	_label(theme, "HudGold", bold, int(t["size_caption"]), t["signal"])
	_label(theme, "HudCap", body, int(t["size_caption"]), t["text_muted"])
	_label(theme, "HudTitle", display, int(t["size_title"]), t["text"])
	_label(theme, "HudBadge", bold, int(t["size_caption"]), t["key_ink"])
	var badge_box := _flat(t["key_block"], 3.0, Color(0, 0, 0, 0), 0.0)
	badge_box.content_margin_left = 4.0
	badge_box.content_margin_right = 4.0
	badge_box.content_margin_top = 1.0
	badge_box.content_margin_bottom = 1.0
	theme.set_stylebox("normal", "HudBadge", badge_box)
	_panel(theme, "PanelContainer", t, "plate")
	_panel(theme, "HudPanel", t, "plate")
	_panel(theme, "HudChip", t, "chip")
	_panel(theme, "HudCard", t, "capsule")
	_panel(theme, "HudGhost", t, "ghost")
	_panel(theme, "HudDisc", t, "disc")
	_bar(theme, "HudHp", t, t["hp"], float(t["bar_height"]))
	_bar(theme, "HudShield", t, t["shield"], float(t["bar_height"]))
	_bar(theme, "HudBurst", t, t["signal"], float(t["bar_height"]))
	_button(theme, "Round", t, float(t["skill_size"]), "disc", "ring", body)
	_button(theme, "RoundBig", t, float(t["attack_size"]), "disc", "gold", bold)
	_button(theme, "KeyBadge", t, float(t["badge_size"]), "key", "none", bold)
	return theme


static func _font(t: Dictionary, key: String) -> Font:
	var path: String = String(t.get(key, ""))
	if path != "" and ResourceLoader.exists(path):
		var res: Resource = load(path)
		if res is Font:
			return res
	return ThemeDB.fallback_font


static func _flat(color: Color, radius: float, border: Color, border_w: float) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = color
	sb.set_corner_radius_all(int(radius))
	sb.border_color = border
	sb.set_border_width_all(int(border_w))
	sb.anti_aliasing = true
	return sb


static func _label(theme: Theme, type_name: String, font: Font, size: int, color: Color) -> void:
	theme.set_font("font", type_name, font)
	theme.set_font_size("font_size", type_name, size)
	theme.set_color("font_color", type_name, color)
	theme.set_color("font_outline_color", type_name, Color(0, 0, 0, 0.85))
	theme.set_constant("outline_size", type_name, 4)
	theme.set_constant("shadow_offset_x", type_name, 0)


static func _panel(theme: Theme, type_name: String, t: Dictionary, role: String) -> void:
	var sb: StyleBoxFlat
	match role:
		"chip":
			sb = _flat(t["chip"], float(t["chip_radius"]), t["chip_edge"], float(t["hairline"]))
		"capsule":
			sb = _flat(t["capsule"], PILL, t["chip_edge"], float(t["hairline"]))
		"disc":
			sb = _flat(t["disc"], PILL, t["ring"], float(t["ring_width"]))
		"ghost":
			sb = _flat(t["ghost"], float(t["panel_radius"]), Color(0, 0, 0, 0), 0.0)
		_:
			sb = _flat(t["panel"], float(t["panel_radius"]), t["panel_edge"], float(t["hairline"]))
	var pad: float = float(t["panel_pad"])
	sb.content_margin_left = pad
	sb.content_margin_right = pad
	sb.content_margin_top = pad * 0.6
	sb.content_margin_bottom = pad * 0.6
	theme.set_stylebox("panel", type_name, sb)


static func _bar(theme: Theme, type_name: String, t: Dictionary, fill: Color, height: float) -> void:
	var groove := _flat(t["groove"], PILL, t["groove_edge"], float(t["hairline"]))
	groove.content_margin_top = 2.0
	groove.content_margin_bottom = 2.0
	theme.set_stylebox("background", type_name, groove)
	theme.set_stylebox("fill", type_name, _flat(fill, PILL, Color(0, 0, 0, 0), 0.0))
	theme.set_constant("min_height", type_name, int(height))


static func _button(theme: Theme, type_name: String, t: Dictionary, size: float, surface: String, ring: String, font: Font) -> void:
	var bg: Color = t["disc"] if surface == "disc" else t["key_block"]
	var ring_color: Color = Color(0, 0, 0, 0)
	if ring == "gold":
		ring_color = t["gold"]
	elif ring == "ring":
		ring_color = t["ring"]
	var sb := _flat(bg, PILL, ring_color, float(t["ring_width"]))
	var ink: Color = t["key_ink"] if surface == "key" else t["text"]
	theme.set_stylebox("normal", type_name, sb)
	theme.set_stylebox("hover", type_name, _flat(bg.lightened(0.12), PILL, ring_color, float(t["ring_width"])))
	theme.set_stylebox("pressed", type_name, _flat(bg.darkened(0.15), PILL, t["gold"], float(t["ring_width"]) + 1.0))
	theme.set_stylebox("hover_pressed", type_name, _flat(bg.darkened(0.15), PILL, t["gold"], float(t["ring_width"]) + 1.0))
	theme.set_stylebox("disabled", type_name, _flat(bg, PILL, ring_color, float(t["ring_width"])))
	theme.set_stylebox("focus", type_name, StyleBoxEmpty.new())
	theme.set_font("font", type_name, font)
	theme.set_font_size("font_size", type_name, int(t["size_button"]))
	theme.set_color("font_color", type_name, ink)
	theme.set_color("font_hover_color", type_name, ink)
	theme.set_color("font_pressed_color", type_name, ink)
	theme.set_color("font_disabled_color", type_name, ink)
	theme.set_constant("min_width", type_name, int(size))
	theme.set_constant("min_height", type_name, int(size))


## Flat StyleBox usable directly on a node (progress fills, colour bars, key badges).
static func flat(color: Color, radius: float, border := Color(0, 0, 0, 0), border_w := 0.0) -> StyleBoxFlat:
	return _flat(color, radius, border, border_w)
