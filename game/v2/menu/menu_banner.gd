@tool
extends Control
## Selection banner of the V2 main menu (docs/art/v2_menu_target_01.png): a separate oxblood plate
## with a shallow left point and a chamfered right point, framed by two aged brass lines (thick
## outer, thin inner, a dark groove between), with a thickness edge, a top highlight, inner shading
## and a drop shadow; a single cream chevron sits over its left end. It is drawn at `banner_rect`
## (local coordinates; the plate starts `plate_left` in from its left edge, the chevron sits in that
## gap); the menu tweens banner_rect to the focused row so the banner slides with the selection.
## D40-MENUSKIN replaced the fading ribbon with this plate after the first ui_review round.

## Plate body colours, sampled from the target (#3b1510 lit centre, #22100c ends and lower edge).
@export var fill_color: Color = Color("#42170f")
@export var fill_dark: Color = Color("#2a110d")
## Thickness edge under the plate and the drop shadow.
@export var depth_color: Color = Color("#100504")
@export var depth: float = 3.0
@export var shadow_color: Color = Color(0.0, 0.0, 0.0, 0.6)
@export var shadow_offset: Vector2 = Vector2(3.0, 5.0)
## Outer brass frame, lit top to shaded bottom (target #9e8462..#c7a880 lit, #5a4c38 bottom).
@export var brass_light: Color = Color("#b8986f")
@export var brass_dark: Color = Color("#634a33")
@export var groove_color: Color = Color("#0e0604")
## Thin inner brass line.
@export var inner_brass: Color = Color("#9c7e5a")
## One-pixel highlight on the top edges.
@export var highlight_color: Color = Color(1.0, 0.9, 0.7, 0.7)
## Inner shadow under the top frame, fading downwards.
@export var inner_shadow: Color = Color(0.0, 0.0, 0.0, 0.5)
## Single chevron: lit upper arm, shaded lower arm (target #fcf2ca / #cba677).
@export var chevron_color: Color = Color("#f2e6c8")
@export var chevron_shade: Color = Color("#c4a577")
@export var chevron_size: Vector2 = Vector2(24.0, 36.0)
## Chevron stroke thickness, measured along x.
@export var chevron_stroke: float = 7.0
## The plate starts this far right of banner_rect's left edge; the chevron overlaps that edge.
@export var plate_left: float = 11.0
## Length of the shallow left point (mostly under the chevron), in UI units.
@export var left_tip: float = 8.0
## Length of the chamfered right point, in UI units (target about 33).
@export var tip: float = 30.0
## Frame widths: outer brass, dark groove, inner brass.
@export var outer_frame: float = 2.5
@export var groove: float = 1.5
@export var inner_frame: float = 1.0
## Grime multiplied into the body and the brass (mottled ageing); null builds a noise texture.
## The tile is not repeated: it spans the widest banner.
@export var grime_texture: Texture2D
## Size of the grime tile, in UI units.
@export var grime_tile: Vector2 = Vector2(640.0, 80.0)
@export var banner_rect: Rect2 = Rect2(0, 0, 380, 56):
	set(value):
		banner_rect = value
		queue_redraw()

static var _noise_cache: Texture2D


func _draw() -> void:
	var plate := Rect2(banner_rect.position + Vector2(plate_left, 0.0), banner_rect.size - Vector2(plate_left, 0.0))
	if plate.size.x <= tip + left_tip + 8.0 or plate.size.y <= 12.0:
		return
	var grime := grime_texture if grime_texture != null else _noise()
	# Drop shadow (soft outer pass, then the core), then the thickness edge under the plate.
	var soft := Color(shadow_color, shadow_color.a * 0.35)
	_fill(_outline(plate, -2.0), soft, soft, shadow_offset * 1.7)
	_fill(_outline(plate, 0.0), shadow_color, shadow_color, shadow_offset)
	_fill(_outline(plate, 0.0), depth_color, depth_color, Vector2(0.0, depth))
	# Outer brass, groove, inner brass line, body.
	_fill(_outline(plate, 0.0), brass_light, brass_dark, Vector2.ZERO, grime, Vector2(0.0, 0.2))
	var d := outer_frame
	_fill(_outline(plate, d), groove_color, groove_color)
	d += groove
	_fill(_outline(plate, d), inner_brass, inner_brass.darkened(0.35))
	d += inner_frame
	var body := _outline(plate, d)
	_fill(body, fill_dark, fill_dark.darkened(0.2), Vector2.ZERO, grime)
	_body_glow(plate, d, grime)
	# Inner shadow under the top frame and along the slanted left end.
	var top_in := plate.position.y + d
	var shade_h := minf(8.0, plate.size.y * 0.2)
	var clear := Color(inner_shadow, 0.0)
	draw_polygon(
			PackedVector2Array([
				Vector2(_left_x(plate, d, top_in), top_in), Vector2(_right_x(plate, d, top_in), top_in),
				Vector2(_right_x(plate, d, top_in + shade_h), top_in + shade_h),
				Vector2(_left_x(plate, d, top_in + shade_h), top_in + shade_h),
			]),
			PackedColorArray([inner_shadow, inner_shadow, clear, clear])
	)
	# One-pixel highlights on the outer and inner top edges.
	var y0 := plate.position.y + 0.5
	draw_line(Vector2(_left_x(plate, 0.0, y0) + 1.0, y0), Vector2(_right_x(plate, 0.0, y0) - 1.0, y0), highlight_color, 1.0)
	var y1 := plate.position.y + outer_frame + groove + 0.5
	draw_line(
			Vector2(_left_x(plate, outer_frame + groove, y1) + 1.0, y1),
			Vector2(_right_x(plate, outer_frame + groove, y1) - 1.0, y1),
			Color(highlight_color, highlight_color.a * 0.45),
			1.0
	)
	# Layered inner chevron line at the right point.
	var e := d + 5.0
	var mid := plate.get_center().y
	var ty := plate.position.y + e + 3.0
	var by := plate.end.y - e - 3.0
	draw_polyline(
			PackedVector2Array([
				Vector2(_right_x(plate, e, ty), ty), Vector2(_right_x(plate, e, mid), mid), Vector2(_right_x(plate, e, by), by),
			]),
			Color(inner_brass, 0.75),
			1.5,
			true
	)
	_draw_chevron(Vector2(banner_rect.position.x, mid))


## Plate polygon inset by `d` (negative grows it): shallow left point, flat top and bottom, a
## chamfered point on the right.
func _outline(plate: Rect2, d: float) -> PackedVector2Array:
	var top := plate.position.y + d
	var bottom := plate.end.y - d
	var mid := plate.get_center().y
	return PackedVector2Array([
		Vector2(_left_x(plate, d, top), top),
		Vector2(_right_x(plate, d, top), top),
		Vector2(_right_x(plate, d, mid), mid),
		Vector2(_right_x(plate, d, bottom), bottom),
		Vector2(_left_x(plate, d, bottom), bottom),
		Vector2(_left_x(plate, d, mid), mid),
	])


## X of the shallow left point at height y, moved inwards by d.
func _left_x(plate: Rect2, d: float, y: float) -> float:
	var hh := plate.size.y * 0.5
	var k := sqrt(1.0 + pow(left_tip / hh, 2.0))
	return plate.position.x + left_tip * absf(y - plate.get_center().y) / hh + d * k


## X of the chamfered right point at height y, moved inwards by d.
func _right_x(plate: Rect2, d: float, y: float) -> float:
	var hh := plate.size.y * 0.5
	var k := sqrt(1.0 + pow(tip / hh, 2.0))
	return plate.end.x - tip * absf(y - plate.get_center().y) / hh - d * k


## Polygon with a vertical colour ramp (top colour on the upper vertices), optionally textured with
## the grime tile; `uv_shift` moves the tile so the frame and the body do not share blotches.
func _fill(
		points: PackedVector2Array, top: Color, bottom: Color, offset: Vector2 = Vector2.ZERO,
		texture: Texture2D = null, uv_shift: Vector2 = Vector2.ZERO
) -> void:
	var y_min := INF
	var y_max := -INF
	for p in points:
		y_min = minf(y_min, p.y)
		y_max = maxf(y_max, p.y)
	var colors := PackedColorArray()
	var uvs := PackedVector2Array()
	var moved := PackedVector2Array()
	for p in points:
		colors.append(top.lerp(bottom, (p.y - y_min) / maxf(y_max - y_min, 0.001)))
		uvs.append((p - banner_rect.position) / grime_tile + uv_shift)
		moved.append(p + offset)
	if texture != null:
		draw_polygon(moved, colors, uvs, texture)
	else:
		draw_polygon(moved, colors)


## Lit band across the body: brightest left of centre (behind the text), fading to the ends.
func _body_glow(plate: Rect2, d: float, texture: Texture2D) -> void:
	var top := plate.position.y + d
	var bottom := plate.end.y - d
	var x0 := _left_x(plate, d, bottom)
	var x2 := _right_x(plate, d, top)
	var x1 := lerpf(x0, x2, 0.45)
	var lit := fill_color.lightened(0.06)
	var lit_low := fill_color.darkened(0.12)
	var clear := Color(fill_color, 0.0)
	for half in 2:
		var xa := x0 if half == 0 else x1
		var xb := x1 if half == 0 else x2
		var ca := clear if half == 0 else lit
		var cb := lit if half == 0 else clear
		var ca_low := clear if half == 0 else lit_low
		var cb_low := lit_low if half == 0 else clear
		var quad := PackedVector2Array([Vector2(xa, top), Vector2(xb, top), Vector2(xb, bottom), Vector2(xa, bottom)])
		var uvs := PackedVector2Array()
		for p in quad:
			uvs.append((p - banner_rect.position) / grime_tile)
		draw_polygon(quad, PackedColorArray([ca, cb, cb_low, ca_low]), uvs, texture)


## Single solid chevron (">") with a lit upper arm, a shaded lower arm, a dark rim and a small
## shadow; `at` is its left end on the plate's centre line.
func _draw_chevron(at: Vector2) -> void:
	var w := chevron_size.x
	var h := chevron_size.y * 0.5
	var t := chevron_stroke
	var upper := PackedVector2Array([
		at + Vector2(0.0, -h), at + Vector2(t, -h), at + Vector2(w, 0.0), at + Vector2(w - t, 0.0),
	])
	var lower := PackedVector2Array([
		at + Vector2(w - t, 0.0), at + Vector2(w, 0.0), at + Vector2(t, h), at + Vector2(0.0, h),
	])
	var rim := PackedVector2Array([
		at + Vector2(0.0, -h), at + Vector2(t, -h), at + Vector2(w, 0.0), at + Vector2(t, h),
		at + Vector2(0.0, h), at + Vector2(w - t, 0.0), at + Vector2(0.0, -h),
	])
	var shadow := PackedVector2Array()
	for p in rim:
		shadow.append(p + Vector2(1.5, 2.5))
	draw_polyline(shadow, Color(0.0, 0.0, 0.0, 0.55), 2.5, true)
	draw_colored_polygon(upper, chevron_color)
	draw_colored_polygon(lower, chevron_shade)
	draw_polyline(rim, Color("#2a1a0e"), 1.0, true)
	draw_line(at + Vector2(0.6, -h + 0.5), at + Vector2(t - 0.6, -h + 0.5), Color(1.0, 1.0, 0.95, 0.9), 1.0)


## Mottled grime tile (light greys, multiplied into the colours), built once per run.
static func _noise() -> Texture2D:
	if _noise_cache != null:
		return _noise_cache
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = 0.07
	noise.fractal_octaves = 4
	noise.seed = 38
	var image := noise.get_image(320, 48)
	image.convert(Image.FORMAT_RGBA8)
	for y in image.get_height():
		for x in image.get_width():
			var v := image.get_pixel(x, y).r
			# Mottled blotches plus faint diagonal scratches.
			var g := lerpf(0.5, 1.0, smoothstep(0.2, 0.72, v)) * (0.93 + 0.07 * sin(float(x + y) * 1.4))
			image.set_pixel(x, y, Color(g, g, g, 1.0))
	_noise_cache = ImageTexture.create_from_image(image)
	return _noise_cache
