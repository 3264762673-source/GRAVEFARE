extends Control
## Armour is the segmented exterior of the instrument. Health is the
## uninterrupted inner band. Both consume the existing loss timers.

const Ink = preload("res://game/hud/visor/visor_ink.gd")
const Meter = preload("res://game/greyline/dials/meter.gd")
const DEFAULT_ARC := deg_to_rad(40.0)
const TOUCH_WIDTH := 296.0
const CREST_SPACE := 32.0
const CELLS := Meter.PLATE_CELLS
const JOINT := 0.0085
const SHIELD := Color("83e4f8")
const LIFE := Color("ebfafb")
const HOUSING := Color("030e19ce")
const MASK_RADIUS := 54.0

@export_range(240.0, 520.0, 2.0) var desktop_height := 436.0

@onready var _hud: Control = $"../.."
var _alarm := false
var _center := Vector2.ZERO
var _sweep := DEFAULT_ARC
var _start: float:
	get:
		return PI - _sweep * 0.5
var _readout_offset := 0.0
var _radius := 0.0
var _spacing := 60.0
var _bottom := false


var _film := false
var _film_plate := 1.0
var _film_life := 1.0


func film_place(span: Vector2) -> void:
	_film = true
	_bottom = false
	_sweep = DEFAULT_ARC
	_readout_offset = 0.0
	_spacing = 42.0
	_radius = 194.0 / sin(_sweep * 0.5)
	_center = Vector2(_radius + 18.0, 208.0)
	position = Vector2(20.0,span.y*.5-208.0)
	size = Vector2(138.0,452.0)
	queue_redraw()


func film_damage(at: float) -> void:
	# Visual-only gauges. No writes to the player's life, armour or inputs.
	_film_plate = 1.0 - smoothstep(11.91,12.16,at)
	_film_life = 1.0 - .76*smoothstep(11.94,12.38,at)
	_alarm = _film_life < .3
	queue_redraw()


func place(insets: Vector4, touch: bool) -> void:
	_bottom = touch
	var multiplier: float = _hud.interface_scale()
	_spacing = roundf((44.0 if touch else 60.0) * multiplier)
	var box: BoxContainer = _hud._vitals_box
	for label: Label in [_hud._armor_label, _hud._health_label]:
		label.custom_minimum_size.x = _spacing - 1.0
		label.add_theme_font_size_override(&"font_size", roundi((21 if touch else 24) * multiplier))
		label.add_theme_constant_override(&"outline_size", 4 if touch else 3)
		label.queue_redraw()
	if touch:
		# The gap between the two readouts holds both icons and tracks.
		# Keep the whole instrument between swap and throw, above the gesture inset.
		_radius = 0.0
		box.add_theme_constant_override(&"separation", roundi(TOUCH_WIDTH - 2.0 * _spacing))
		size = Vector2(TOUCH_WIDTH, maxf(36.0, box.get_combined_minimum_size().y))
		position = Vector2((_hud.size.x - size.x) * 0.5, _hud.size.y - insets.w - size.y - 10.0).round()
		_center = (size * 0.5).round()
		box.size = size
		box.position = position
	else:
		_place_arc(box, insets)
	get_node(^"../Canopy").queue_redraw()
	for i in 2:
		_hud._gauges[i].queue_redraw()
	queue_redraw()


func _place_arc(box: BoxContainer, insets: Vector4) -> void:
	var mid: float = _hud.size.y * 0.5
	_sweep = DEFAULT_ARC
	var left := insets.x + 45.0
	_readout_offset = 0.0
	# Keep the instrument height independent of the bend. Both ends stay
	# equally far from the reticle even when only one inset is occupied.
	var room := mid - maxf(insets.y, insets.w) - 102.0
	var half_height := minf(desktop_height * 0.5, maxf(62.0, room))
	_radius = half_height / sin(_sweep * 0.5)
	var c := Vector2(left + _radius, mid)
	var tip := c + Vector2.from_angle(_start) * _radius
	position = Vector2(left - 12.0, mid - half_height - 12.0)
	size = Vector2(tip.x - left + _spacing + 24.0, half_height * 2.0 + 58.0)
	_center = c - position
	# One column per rail. Keep the underlying meter controls for the
	# campaign bindings, with enough space for the outer number.
	box.add_theme_constant_override(&"separation", 0)
	var height_px := box.get_combined_minimum_size().y
	box.size = Vector2(2.0 * _spacing, height_px)
	box.position = Vector2(left + _readout_offset - _spacing * 0.5, mid - height_px * 0.5 - 1.0).round()


func update_alarm(low: bool) -> void:
	if _alarm != low:
		_alarm = low
		_hud._health_label.add_theme_color_override(&"font_color", Ink.ALERT if low else LIFE)
		queue_redraw()


func readout(plate: bool) -> Rect2:
	var label: Label = _hud._armor_label if plate else _hud._health_label
	return label.get_global_rect()


func outline(plate: bool, fraction: float) -> Vector2:
	if _bottom:
		return _center + Vector2((fraction - 0.5) * live_length(), -7.0 if plate else 4.0)
	var r := _radius if plate else _radius - _spacing
	return _center + Vector2.from_angle(_start + _sweep * fraction) * r


func crest(plate: bool) -> Vector2:
	if _bottom:
		return _center + Vector2.LEFT * (live_length() + CREST_SPACE) * (0.5 if plate else -0.5)
	var baseline := outline(true, 0.0).y + 22.0
	return Vector2(outline(plate, 0.0).x, baseline).round()


func live_length() -> float:
	if _bottom:
		return size.x - 2.0 * (_spacing + CREST_SPACE)
	return _radius * _sweep


func _mask(y: float) -> float:
	return lerpf(0.115, 1.0, smoothstep(10.0, MASK_RADIUS, absf(y)))


func _draw_touch_marks() -> void:
	# The open corners use the same fine strokes as the visor and touch buttons.
	var marks := Ink.Batch.new()
	for plate: bool in [true, false]:
		var edge := Vector2(0.0 if plate else size.x, size.y - 2.0)
		var inside := Vector2.RIGHT if plate else Vector2.LEFT
		var tint := Ink.ALERT if _alarm and not plate else Ink.ICE
		marks.stroke(PackedVector2Array([edge + Vector2.UP * 10.0, edge + inside * 10.0,
				edge + inside * 32.0]), Color(tint, 0.82), 2.0)
		marks.rail(outline(plate, 0.0), outline(plate, 1.0), Color("30485c"), 6.0 if plate else 10.0)
	marks.submit(self)


func _draw() -> void:
	if _bottom:
		_draw_touch_marks()
		var notch := outline(false, 0.30) + Vector2.DOWN * 7.0
		draw_colored_polygon(PackedVector2Array([notch, notch + Vector2(-4, 5), notch + Vector2(4, 5)]),
				Ink.ALERT if _alarm else Color(LIFE, 0.65))
		return
	if _radius < 1.0:
		return
	if _film:
		for j in CELLS:
			var lo := j / float(CELLS)
			var hi := minf(_film_plate,(j+1) / float(CELLS))
			if hi > lo+JOINT:
				_arc(self,_center,_radius,lo,hi-JOINT,7.,SHIELD)
		_arc(self,_center,_radius-_spacing,0.,_film_life,5.,Ink.ALERT if _alarm else LIFE)
		var middle := _center - Vector2(_radius,0)
		Ink.caption(self,Ink.FIGURES,"07",middle+Vector2(20,-23),24,LIFE,3)
		var pulse := PackedVector2Array()
		for p in [Vector2(-6,0),Vector2(7,0),Vector2(14,-7),Vector2(20,9),Vector2(26,-15),Vector2(31,0),Vector2(47,0)]:
			pulse.append(middle+Vector2(0,24)+p)
		draw_polyline(pulse,Ink.ALERT if _alarm else SHIELD,2.4,true)
	for plate: bool in [true, false]:
		var r := _radius if plate else _radius - _spacing
		var width := 8.0 if plate else 5.0
		var c := SHIELD if plate else (Ink.ALERT if _alarm else LIFE)
		_arc(self, _center, r, 0.0, 1.0, width + 5.0, HOUSING)
		_arc(self, _center, r, 0.0, 1.0, width + 1.0, Color(c, 0.13))
		var start := outline(plate, 0.0)
		var end := outline(plate, 1.0)
		var cap := Vector2.from_angle(_start + _sweep) * (width * 0.5 + 2.0)
		draw_line(end - cap, end + cap, Color(c, 0.96), 2.3, true)
		var foot := Vector2.from_angle(_start) * cap.length()
		draw_line(start - foot, start + foot, Color(c, 0.96), 2.3, true)
	# One short divider makes the two independent readings unambiguous.
	var split := _center - Vector2(_radius - _spacing * 0.5 - _readout_offset, 0)
	draw_line(split + Vector2(-2, 8), split + Vector2(2, -8), Color("badfe88c"), 1.6, true)
	for i in 21:
		var f := i / 20.0
		if i == 10:
			continue
		var ray := Vector2.from_angle(_start + _sweep * f)
		var point := _center + ray * (_radius - 9.0)
		var fade := _mask(point.y - _center.y)
		var length := 7.0 if i % 5 == 0 else 3.0
		var ink := Color("c4f1fecc") if i % 5 == 0 else Color("99c8dc88")
		draw_line(point, point - ray * length, Color(Ink.INK, 0.42 * fade), 3.2, true)
		draw_line(point, point - ray * length, Color(ink, ink.a * fade), 1.6, true)
	var ray := Vector2.from_angle(_start + _sweep * 0.30)
	var notch := outline(false, 0.30) - ray * 6.0
	var offset := ray.orthogonal() * 4.0
	draw_colored_polygon(PackedVector2Array([notch, notch - ray * 6.0 + offset, notch - ray * 6.0 - offset]),
			Ink.ALERT if _alarm else Color(LIFE, 0.65))


func _arc(canvas: Control, center: Vector2, radius: float, a: float, b: float, width: float, ink: Color) -> void:
	if b - a <= 0.0001:
		return
	# Keep the full angular range for health, damage tails and armour
	# recovery. Fade only the portion of each stroke behind the digits.
	if b <= 0.32 or a >= 0.68:
		canvas.draw_arc(center, radius, _start + a * _sweep, _start + b * _sweep,
				maxi(3, ceili((b - a) * 48.0)), ink, width, true)
		return
	var steps := maxi(2, ceili((b - a) * 64.0))
	var path := PackedVector2Array()
	var colors := PackedColorArray()
	for i in steps + 1:
		var t := lerpf(a, b, float(i) / steps)
		var offset := Vector2.from_angle(_start + _sweep * t) * radius
		path.append(center + offset)
		colors.append(Color(ink, ink.a * _mask(offset.y)))
	canvas.draw_polyline_colors(path, colors, width, true)


func _stroke(canvas: Control, center: Vector2, plate: bool, a: float, b: float,
		width: float, ink: Color, lift := 0.0) -> void:
	if _bottom:
		if b > a:
			var offset := center - _center - Vector2.DOWN * lift
			canvas.draw_line(offset + outline(plate, a), offset + outline(plate, b), ink, width)
		return
	_arc(canvas, center, (_radius if plate else _radius - _spacing) + lift, a, b, width, ink)


func paint(canvas: Control) -> void:
	if (not _bottom and _radius <= 0.0) or canvas.ratio < 0.0:
		return
	var center := global_position - canvas.global_position + _center
	var shield: bool = canvas.kind == Meter.Kind.PLATE
	var width := 7.2 if shield else 4.7
	if _bottom:
		width = 6.0 if shield else 10.0
	var ink := Color(SHIELD if shield else (Ink.ALERT if canvas.ratio <= 0.30 else LIFE), 0.97)
	var cells := CELLS if shield else 1
	for i in cells:
		var a := float(i) / cells + (JOINT if shield else 0.0)
		var b := float(i + 1) / cells - (JOINT if shield else 0.0)
		if not _bottom:
			_stroke(canvas, center, shield, a, b, width + 1.0, Color("2c435444"))
		if canvas.tail > canvas.ratio:
			_stroke(canvas, center, shield, maxf(a, canvas.ratio), minf(b, canvas.tail),
					width, Color("ff9e81"))
		if canvas.ratio <= a:
			continue
		var end := minf(b, canvas.ratio)
		_stroke(canvas, center, shield, a, end, width, ink)
		if shield:
			_stroke(canvas, center, shield, a, end, 1.6, Color("ddffff8c"), width * 0.31)
	if shield and canvas.ratio == 0.0:
		for i in CELLS:
			var fraction := (float(i) + 0.5) / CELLS
			var angle := _start + _sweep * fraction
			var point := center - _center + outline(true, fraction)
			var slash := Vector2(3, -4) if _bottom else Vector2.from_angle(angle + 0.47) * 5.0
			canvas.draw_line(point - slash, point + slash, Color("fa8775"), 2.5, true)


func gain(overlay: Control, amount: int, start: float, end: float, alpha: float, animate: bool) -> void:
	var center := global_position - overlay.global_position + _center
	if animate:
		for i in CELLS:
			var a := maxf(start, float(i) / CELLS + JOINT)
			var b := minf(end, float(i + 1) / CELLS - JOINT)
			_stroke(overlay, center, true, a, b, 8.0, Color(LIFE, alpha))
	var at := readout(true).get_center() - Vector2(0, 32 if _bottom else 43) - overlay.global_position
	Ink.change(overlay, "+%d" % amount, at, Color(SHIELD, alpha))


func fracture(layer: Control, amount: float) -> void:
	var center := global_position - layer.global_position + _center
	for i in range(1, CELLS):
		var f := float(i) / CELLS
		if not _bottom and is_equal_approx(f, 0.5):
			continue
		var ray := Vector2.UP if _bottom else Vector2.from_angle(_start + _sweep * f)
		var side := ray.orthogonal() * amount * 4.0
		var a := center - _center + outline(true, f)
		var split := PackedVector2Array([a + ray * 9.0, a + side, a - side - ray * 3.0, a - ray * 8.0])
		layer.draw_polyline(split, Color(Ink.LIGHT, amount), 2.2, true)
