@tool
extends Control
## Difficulty gauge for the hero-squad HUDs (SQ-UIART, HUD downgrade 2 and the PC difficulty chips).
##
## BAR (mobile target, SQ-HUD2): one thin continuous gradient bar (green / orange / red) with a
## marker over the current tier and a skull + tier label under each third; the current one is orange.
## CHIPS (PC target): three small labelled chips, the current tier filled in the countdown orange.
## Tier 3 (runaway) lights all three and shows its own name on the last segment.
## SquadHudBinder calls set_tier(tier, names) with the localized tier names.

enum Style { BAR, CHIPS }

@export var style: Style = Style.BAR
@export var skull: Texture2D
@export var colors: Array[Color] = [Color("#57ba13"), Color("#f5913a"), Color("#e2442f")]
@export var active_chip: Color = Color("#fc6c00")
@export var label_size: int = 15
@export var gap: float = 6.0
@export var bar_height: float = 6.0
@export var marker_size: float = 7.0
@export var marker_color: Color = Color("#fc8a1c")
## BAR style: light purple strip between the timer banner and the gradient bar.
@export var strip_color: Color = Color("#b298ca")
@export var strip_height: float = 3.0
## BAR style: dark backing behind strip + bar, matching the timer banner fill.
@export var backing_color: Color = Color(0.067, 0.063, 0.09, 0.72)
## D36-READ: small caption before the tiers (「威胁」), so the threat tiers are not read as the run
## difficulty picked on the hero select screen. CHIPS: a left column inside the rect (the chips
## shrink). BAR: drawn just left of the rect so the bar keeps joining the timer banner at full
## width. Empty: no caption.
@export var caption: String = ""
@export var caption_color: Color = Color(0.85, 0.87, 0.9, 0.8)
@export var caption_gap: float = 6.0

var tier: int = 0
var names: PackedStringArray = ["Normal", "Hard", "Nightmare", "Runaway"]


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func set_tier(value: int, tier_names: PackedStringArray = PackedStringArray()) -> void:
	var changed: bool = value != tier
	if tier_names.size() >= 3 and tier_names != names:
		names = tier_names
		changed = true
	tier = value
	if changed:
		queue_redraw()


func set_caption(text: String) -> void:
	if text == caption:
		return
	caption = text
	queue_redraw()


## Width (px) of the caption including its gap; 0 without a caption.
func caption_width() -> float:
	if caption == "":
		return 0.0
	var font: Font = get_theme_font(&"font", &"Label")
	if font == null:
		return 0.0
	return font.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, label_size).x + caption_gap


## Caption rectangle in global canvas coordinates (checks: inside the viewport), or an empty rect.
func caption_rect() -> Rect2:
	var cap: float = caption_width()
	if cap <= 0.0:
		return Rect2()
	var x: float = 0.0 if style == Style.CHIPS else -cap
	var h: float = float(label_size) + 4.0
	var local := Rect2(x, _caption_center_y() - h * 0.5, cap - caption_gap, h)
	return get_global_transform() * local


## Index of the highlighted segment (0..2).
func lit_segment() -> int:
	return clampi(tier, 0, 2)


func segment_label(i: int) -> String:
	if i == 2 and tier >= 3 and names.size() > 3:
		return names[3]
	return names[i] if i < names.size() else ""


func _draw() -> void:
	var font: Font = get_theme_font(&"font", &"Label")
	var cap: float = caption_width()
	if cap > 0.0 and font != null:
		_draw_caption(font)
	if style == Style.BAR:
		_draw_bar(font, size.x)
		return
	if cap > 0.0:
		draw_set_transform(Vector2(cap, 0.0))
	var seg_w: float = (size.x - cap - gap * 2.0) / 3.0
	for i in 3:
		var x: float = i * (seg_w + gap)
		_draw_chip(font, i, Rect2(x, 0, seg_w, size.y), i == lit_segment(), i < tier)
	# PT-D36B: the three chips read as a difficulty picker. A thin meter strip under them (filled up
	# to the current tier, in the countdown orange) makes the row read as a level that rises.
	var total_w: float = seg_w * 3.0 + gap * 2.0
	var strip_y: float = size.y - 2.0
	draw_rect(Rect2(0.0, strip_y, total_w, 2.0), Color(1, 1, 1, 0.18))
	var filled: float = (float(clampi(tier, 0, 2)) + 1.0) * (seg_w + gap) - gap
	draw_rect(Rect2(0.0, strip_y, minf(filled, total_w), 2.0), active_chip)


func _draw_caption(font: Font) -> void:
	var x: float = 0.0 if style == Style.CHIPS else -caption_width()
	var pos := Vector2(x, _caption_center_y() + font.get_ascent(label_size) * 0.5 - 1.0)
	draw_string_outline(font, pos, caption, HORIZONTAL_ALIGNMENT_LEFT, -1, label_size, 4, Color(0, 0, 0, 0.85))
	draw_string(font, pos, caption, HORIZONTAL_ALIGNMENT_LEFT, -1, label_size, caption_color)


func _caption_center_y() -> float:
	return size.y * 0.5


## Mobile target structure (SQ-HUD2 round 3): the gauge continues the timer banner as one block.
## From the top: a dark backing that joins the banner's lower edge, a light purple strip, then the
## green -> orange -> red gradient bar with no gap; an orange horned skull about the bar's height
## rides the bar at the current tier; three small skull + tier labels sit under it.
func _draw_bar(font: Font, width: float) -> void:
	var top: float = strip_height
	var bar := Rect2(0.0, top, width, bar_height)
	var backing := StyleBoxFlat.new()
	backing.bg_color = backing_color
	backing.corner_radius_bottom_left = 6
	backing.corner_radius_bottom_right = 6
	backing.anti_aliasing = true
	draw_style_box(backing, Rect2(-2.0, 0.0, width + 4.0, bar.end.y + 2.0))
	draw_rect(Rect2(0.0, 0.0, width, strip_height), strip_color)
	var steps: int = 48
	var w: float = bar.size.x / float(steps)
	for k in steps:
		var t: float = (float(k) + 0.5) / float(steps)
		var c: Color = _gradient(t)
		var seg: int = mini(int(t * 3.0), 2)
		var a: float = 1.0 if seg <= tier else 0.45
		draw_rect(Rect2(bar.position.x + k * w, bar.position.y, w + 0.6, bar.size.y), Color(c.darkened(0.15), a))
		draw_rect(Rect2(bar.position.x + k * w, bar.position.y, w + 0.6, bar.size.y * 0.4), Color(c.lightened(0.25), a))
	draw_rect(Rect2(bar.position.x, bar.end.y - 1.0, bar.size.x, 1.0), Color(0, 0, 0, 0.35))
	var third: float = width / 3.0
	var mx: float = third * (float(lit_segment()) + 0.5)
	_draw_marker(Vector2(mx, top + bar_height * 0.5))
	var row_y: float = maxf(bar.end.y + 4.0, top + bar_height * 0.5 + marker_size + 1.0)
	var icon_side: float = clampf(size.y - row_y - 1.0, 10.0, 18.0)
	for i in 3:
		var current: bool = i == lit_segment()
		var text: String = segment_label(i)
		var tw: float = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, label_size).x if font != null else 0.0
		var total: float = icon_side + 2.0 + tw
		var x: float = third * (float(i) + 0.5) - total * 0.5
		var ink: Color = active_chip if current else Color(0.85, 0.87, 0.9, 0.75 if i <= tier else 0.5)
		if skull != null:
			draw_texture_rect(skull, Rect2(x, row_y, icon_side, icon_side), false, ink if current else Color(1, 1, 1, 0.55))
		if font != null:
			var pos := Vector2(x + icon_side + 2.0, row_y + icon_side * 0.5 + font.get_ascent(label_size) * 0.5 - 1.0)
			draw_string_outline(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, label_size, 4, Color(0, 0, 0, 0.85))
			draw_string(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, label_size, ink)


## Current-tier marker: the atlas skull tinted orange on a dark disc, centred on the bar
## (SQ-HUD2 round 2: the target shows an orange horned skull riding the gauge). Falls back to a
## white triangle when no skull texture is set.
func _draw_marker(at: Vector2) -> void:
	if skull == null:
		draw_colored_polygon(PackedVector2Array([at + Vector2(-5, -at.y), at + Vector2(5, -at.y), at]), Color.WHITE)
		return
	var side: float = marker_size * 2.0
	# Dark silhouette one pixel larger as an outline, then the orange skull.
	draw_texture_rect(skull, Rect2(at - Vector2(side + 3.0, side + 3.0) * 0.5 + Vector2(0, 1), Vector2(side + 3.0, side + 3.0)), false, Color(0.05, 0.03, 0.02, 0.9))
	draw_texture_rect(skull, Rect2(at - Vector2(side, side) * 0.5, Vector2(side, side)), false, marker_color)


func _gradient(t: float) -> Color:
	var a: Color = colors[0] if colors.size() > 0 else Color.GREEN
	var b: Color = colors[1] if colors.size() > 1 else Color.ORANGE
	var c: Color = colors[2] if colors.size() > 2 else Color.RED
	if t < 0.5:
		return a.lerp(b, t * 2.0)
	return b.lerp(c, (t - 0.5) * 2.0)


## X of the current-tier marker in local coordinates (BAR style).
func marker_x() -> float:
	return size.x / 3.0 * (float(lit_segment()) + 0.5)


func _draw_chip(font: Font, i: int, r: Rect2, current: bool, past: bool) -> void:
	var fill: Color = active_chip if current else (Color(1, 1, 1, 0.16) if past else Color(0.08, 0.08, 0.08, 0.45))
	# Leave room for the meter strip; no button outline on inactive chips (PT-D36B).
	var body := Rect2(r.position, Vector2(r.size.x, r.size.y - 4.0))
	draw_rect(body, fill)
	r = body
	var text: String = segment_label(i)
	var x0: float = r.position.x
	if current and skull != null:
		var s: float = r.size.y - 6.0
		draw_texture_rect(skull, Rect2(r.position.x + 3.0, r.position.y + 3.0, s, s), false, Color(0.08, 0.08, 0.08))
		x0 += s + 2.0
	if font != null:
		var tw: float = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, label_size).x
		var cx: float = (x0 + r.end.x) * 0.5
		var pos := Vector2(cx - tw * 0.5, r.get_center().y + font.get_ascent(label_size) * 0.5 - 1.0)
		var ink: Color = Color("#141414") if current else Color(0.95, 0.95, 0.95, 0.85 if past else 0.6)
		draw_string(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, label_size, ink)
