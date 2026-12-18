class_name HintIcon
extends Control
## Small vector glyphs for tutorial steps, context notices and objective markers.
## Everything is drawn with CanvasItem primitives so the icons stay editable in the scene and
## need no bitmap assets. Normal guidance uses the calm low-cyan palette; danger is reserved for
## refused interactions and failures.

const CYAN := Color("#74d7e3")
const CYAN_DIM := Color("#3f8f9b")
const CYAN_DARK := Color("#0a171c")
const DANGER := Color("#e85663")
const INK := Color("#d9f4f6")
const SOFT_VIOLET := Color("#a99ae8")
const SOFT_GOLD := Color("#c7ab70")

@export var kind: StringName = &"info"
@export var tint: Color = CYAN
@export var line_width: float = 2.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(queue_redraw)


func set_kind(value: StringName) -> void:
	if kind == value:
		return
	kind = value
	queue_redraw()


func set_tint(value: Color) -> void:
	if tint == value:
		return
	tint = value
	queue_redraw()


func _draw() -> void:
	var span: float = minf(size.x, size.y)
	if span <= 1.0:
		return
	paint(self, size * 0.5, span, kind, tint, line_width)


## Notice glyph type. This is also the visual family used by the push card.
static func notice_kind(key: StringName) -> StringName:
	var text := String(key)
	if text.begins_with("secret"):
		return &"secret"
	if text.begins_with("key."):
		return &"token"
	if text.begins_with("weapon."):
		return &"weapon"
	if text.begins_with("flow."):
		return &"overclock"
	if text == "door.denied" or text == "hint.locked":
		return &"locked"
	match text:
		"hint.execute":
			return &"execute"
		"hint.reload":
			return &"reload"
		"hint.keyboard":
			return &"keyboard"
		"hint.colossus":
			return &"colossus"
		"hint.secret":
			return &"secret"
		"hint.powerbox":
			return &"powerbox"
		"hint.close_kill":
			return &"health"
		"hint.overclock":
			return &"overclock"
	return &"info"


## Objective glyph type derived from the authoritative step id, never from a copied label.
static func objective_kind(step_id: StringName) -> StringName:
	var text := String(step_id)
	if text == "open_door":
		return &"door"
	if text == "clear":
		return &"enemy"
	if text == "rift_wave":
		return &"enemy"
	if text in ["rift_cache", "rift_treasure"]:
		return &"token"
	if text == "rift_return":
		return &"exit"
	if text.begins_with("find_"):
		return &"token"
	if text.begins_with("open_"):
		return &"locked"
	if text == "exit":
		return &"exit"
	# D-38 training room steps.
	if text in ["train_shoot", "train_melee", "train_armor", "train_parry", "train_dodge"]:
		return &"enemy"
	if text == "train_gate":
		return &"door"
	if text == "train_exit":
		return &"exit"
	return &"info"


static func type_color(kind_value: StringName) -> Color:
	match kind_value:
		&"secret":
			return SOFT_VIOLET
		&"token":
			return CYAN
		&"weapon":
			return SOFT_GOLD
		&"locked":
			return DANGER
		&"enemy", &"execute", &"colossus", &"health":
			return DANGER if kind_value == &"execute" else Color("#c7a6a9")
		&"powerbox", &"overclock":
			return SOFT_GOLD if kind_value == &"powerbox" else Color("#b7e7ef")
	return CYAN


## Draw one glyph into any CanvasItem during its _draw pass.
static func paint(ci: CanvasItem, center: Vector2, span: float, kind_value: StringName,
		color: Color, width: float = 2.0) -> void:
	if span <= 1.0:
		return
	var u: float = span / 24.0
	var o: Vector2 = center - Vector2(12.0, 12.0) * u
	match kind_value:
		&"move":
			_line(ci, o, u, 12, 3, 12, 21, color, width)
			_line(ci, o, u, 3, 12, 21, 12, color, width)
			_shape(ci, o, u, [Vector2(9.4, 6.6), Vector2(12, 3.4), Vector2(14.6, 6.6)], color, false, width)
			_shape(ci, o, u, [Vector2(9.4, 17.4), Vector2(12, 20.6), Vector2(14.6, 17.4)], color, false, width)
			_shape(ci, o, u, [Vector2(6.6, 9.4), Vector2(3.4, 12), Vector2(6.6, 14.6)], color, false, width)
			_shape(ci, o, u, [Vector2(17.4, 9.4), Vector2(20.6, 12), Vector2(17.4, 14.6)], color, false, width)
			_arc(ci, o, u, 12, 12, 2.1, color, width)
		&"look":
			_shape(ci, o, u, [Vector2(2.8, 12), Vector2(6.4, 8), Vector2(12, 6.4), Vector2(17.6, 8),
				Vector2(21.2, 12), Vector2(17.6, 16), Vector2(12, 17.6), Vector2(6.4, 16), Vector2(2.8, 12)],
				color, false, width)
			_arc(ci, o, u, 12, 12, 3.2, color, width)
			_fill_circle(ci, o, u, 12, 12, 1.3, color)
		&"door":
			_shape(ci, o, u, [Vector2(5.5, 21), Vector2(5.5, 3), Vector2(15.5, 3), Vector2(15.5, 21)],
				color, false, width)
			_fill_circle(ci, o, u, 12.8, 12.8, 1.0, color)
			_line(ci, o, u, 17.2, 12, 21.2, 12, color, width)
			_shape(ci, o, u, [Vector2(18.6, 9.4), Vector2(21.2, 12), Vector2(18.6, 14.6)], color, false, width)
		&"fire", &"crosshair":
			_arc(ci, o, u, 12, 12, 6.4, color, width)
			_line(ci, o, u, 12, 1.8, 12, 5.0, color, width)
			_line(ci, o, u, 12, 19.0, 12, 22.2, color, width)
			_line(ci, o, u, 1.8, 12, 5.0, 12, color, width)
			_line(ci, o, u, 19.0, 12, 22.2, 12, color, width)
			if kind_value == &"fire":
				_fill_circle(ci, o, u, 12, 12, 1.4, color)
		&"reload":
			ci.draw_arc(o + Vector2(11, 10) * u, 6.6 * u, 0.55, 5.7, 24, color, width, true)
			_shape(ci, o, u, [Vector2(16.4, 5.4), Vector2(20.2, 4.2), Vector2(18.6, 7.8)], color, false, width)
			_shape(ci, o, u, [Vector2(14.6, 15.0), Vector2(18.6, 15.0), Vector2(18.6, 21.0), Vector2(14.6, 21.0)],
				color, false, width)
			_line(ci, o, u, 16.6, 17.2, 16.6, 19.0, color, width)
		&"melee":
			_line(ci, o, u, 6.2, 21.2, 14.2, 8.6, color, width)
			_shape(ci, o, u, [Vector2(10.8, 3.4), Vector2(20.2, 5.6), Vector2(18.8, 13.0), Vector2(10.8, 10.6),
				Vector2(10.8, 3.4)], color, false, width)
			_shape(ci, o, u, [Vector2(11.8, 4.8), Vector2(18.8, 6.4), Vector2(17.8, 11.4), Vector2(11.8, 9.6)],
				Color(color, 0.22), true, width)
		&"overclock":
			_shape(ci, o, u, [Vector2(13.4, 2.2), Vector2(5.8, 13.4), Vector2(10.8, 13.4), Vector2(9.2, 21.8),
				Vector2(18.2, 10.2), Vector2(13.2, 10.2), Vector2(13.4, 2.2)], color, true, width)
		&"token":
			_shape(ci, o, u, [Vector2(3, 6), Vector2(21, 6), Vector2(21, 18), Vector2(3, 18), Vector2(3, 6)],
				color, false, width)
			_line(ci, o, u, 3, 10, 21, 10, color, width)
			_shape(ci, o, u, [Vector2(6, 13), Vector2(11, 13), Vector2(11, 16), Vector2(6, 16), Vector2(6, 13)],
				color, false, maxf(1.0, width * 0.8))
			_line(ci, o, u, 14, 13.5, 18.5, 13.5, color, maxf(1.0, width * 0.8))
			_line(ci, o, u, 14, 16.0, 18.5, 16.0, color, maxf(1.0, width * 0.8))
		&"enemy":
			_shape(ci, o, u, [Vector2(7, 5), Vector2(17, 5), Vector2(20, 10), Vector2(18, 18), Vector2(14, 21),
				Vector2(10, 21), Vector2(6, 18), Vector2(4, 10), Vector2(7, 5)], color, false, width)
			_line(ci, o, u, 7.6, 10.2, 10.8, 10.2, color, width)
			_line(ci, o, u, 13.2, 10.2, 16.4, 10.2, color, width)
			_line(ci, o, u, 9.4, 15.4, 14.6, 15.4, color, maxf(1.0, width * 0.8))
			_line(ci, o, u, 12, 5, 12, 2.2, color, maxf(1.0, width * 0.8))
			_line(ci, o, u, 16.2, 3.2, 20.2, 3.2, color, maxf(1.0, width * 0.8))
		&"exit":
			_shape(ci, o, u, [Vector2(4, 21), Vector2(4, 3), Vector2(20, 3), Vector2(20, 21), Vector2(4, 21)],
				color, false, width)
			_line(ci, o, u, 12, 3, 12, 21, Color(color, 0.55), maxf(1.0, width * 0.8))
			_line(ci, o, u, 12, 18, 12, 9.4, color, width)
			_shape(ci, o, u, [Vector2(9.2, 12.2), Vector2(12, 9.2), Vector2(14.8, 12.2)], color, false, width)
		&"secret":
			_shape(ci, o, u, [Vector2(3, 5), Vector2(21, 5), Vector2(21, 19), Vector2(3, 19), Vector2(3, 5)],
				color, false, width)
			_line(ci, o, u, 3, 10, 21, 10, Color(color, 0.55), 1.0)
			_line(ci, o, u, 3, 14.5, 21, 14.5, Color(color, 0.55), 1.0)
			_line(ci, o, u, 8, 5, 8, 10, Color(color, 0.55), 1.0)
			_line(ci, o, u, 15, 10, 15, 14.5, Color(color, 0.55), 1.0)
			_line(ci, o, u, 7, 19, 9, 15, color, width)
			_shape(ci, o, u, [Vector2(16, 11.4), Vector2(17, 13.6), Vector2(19.4, 14.6), Vector2(17, 15.6),
				Vector2(16, 17.8), Vector2(15, 15.6), Vector2(12.6, 14.6), Vector2(15, 13.6), Vector2(16, 11.4)],
				color, true, 1.0)
		&"powerbox":
			_shape(ci, o, u, [Vector2(4, 5), Vector2(20, 5), Vector2(20, 21), Vector2(4, 21), Vector2(4, 5)],
				color, false, width)
			_line(ci, o, u, 7, 2.2, 7, 5, color, width)
			_line(ci, o, u, 17, 2.2, 17, 5, color, width)
			_shape(ci, o, u, [Vector2(13.4, 7.2), Vector2(8, 13.4), Vector2(11.4, 13.4), Vector2(10.4, 19),
				Vector2(16.6, 12.2), Vector2(13.2, 12.2), Vector2(13.4, 7.2)], color, true, 1.0)
		&"locked":
			ci.draw_arc(o + Vector2(12, 11) * u, 4.2 * u, PI, TAU, 20, color, width, true)
			_shape(ci, o, u, [Vector2(6, 11), Vector2(18, 11), Vector2(18, 21), Vector2(6, 21), Vector2(6, 11)],
				color, false, width)
			_fill_circle(ci, o, u, 12, 15.2, 1.4, color)
			_line(ci, o, u, 12, 16.4, 12, 18.6, color, width)
		&"execute":
			ci.draw_arc(o + Vector2(12, 10) * u, 6.6 * u, 0, TAU, 28, color, width, true)
			_shape(ci, o, u, [Vector2(9, 16), Vector2(15, 16), Vector2(15, 20), Vector2(9, 20), Vector2(9, 16)],
				color, false, width)
			_fill_circle(ci, o, u, 9.4, 9.8, 1.3, color)
			_fill_circle(ci, o, u, 14.6, 9.8, 1.3, color)
			_line(ci, o, u, 12, 11, 12, 13.6, color, maxf(1.0, width * 0.8))
			_line(ci, o, u, 10.6, 18, 10.6, 20, color, 1.0)
			_line(ci, o, u, 13.4, 18, 13.4, 20, color, 1.0)
		&"keyboard":
			_shape(ci, o, u, [Vector2(3, 8), Vector2(21, 8), Vector2(21, 17), Vector2(3, 17), Vector2(3, 8)],
				color, false, width)
			for x in [6.0, 9.0, 12.0, 15.0, 18.0]:
				_fill_circle(ci, o, u, x, 11.0, 0.75, color)
				_fill_circle(ci, o, u, x, 14.0, 0.75, color)
			_line(ci, o, u, 13, 8, 11, 12, color, width)
			_line(ci, o, u, 11, 12, 14, 15, color, width)
		&"colossus":
			_shape(ci, o, u, [Vector2(9, 3), Vector2(15, 3), Vector2(15, 7), Vector2(9, 7), Vector2(9, 3)],
				color, false, width)
			_shape(ci, o, u, [Vector2(6, 8), Vector2(18, 8), Vector2(18, 19), Vector2(6, 19), Vector2(6, 8)],
				color, false, width)
			_shape(ci, o, u, [Vector2(2, 9), Vector2(6, 9), Vector2(6, 17), Vector2(2, 17), Vector2(2, 9)],
				color, false, width)
			_shape(ci, o, u, [Vector2(18, 9), Vector2(22, 9), Vector2(22, 17), Vector2(18, 17), Vector2(18, 9)],
				color, false, width)
			_line(ci, o, u, 9, 11, 11, 11, color, 1.2)
			_line(ci, o, u, 13, 11, 15, 11, color, 1.2)
			_line(ci, o, u, 10, 15, 14, 15, color, 1.0)
		&"health":
			_shape(ci, o, u, [Vector2(12, 20), Vector2(4.6, 13.2), Vector2(3.6, 9), Vector2(5.6, 6.4),
				Vector2(8.6, 6), Vector2(12, 9), Vector2(15.4, 6), Vector2(18.4, 6.4), Vector2(20.4, 9),
				Vector2(19.4, 13.2), Vector2(12, 20)], color, true, width)
		&"weapon":
			_shape(ci, o, u, [Vector2(1.8, 10), Vector2(15.4, 10), Vector2(17.4, 8), Vector2(22, 8),
				Vector2(22, 10.2), Vector2(19, 11.2), Vector2(18, 13), Vector2(13.8, 13), Vector2(13, 16.4),
				Vector2(10.2, 16.4), Vector2(11, 13), Vector2(7.8, 13), Vector2(6.8, 18.2), Vector2(4, 18.2),
				Vector2(5, 13), Vector2(1.8, 12)], color, true, width)
		&"info":
			_arc(ci, o, u, 12, 12, 8.4, color, width)
			_fill_circle(ci, o, u, 12, 7.8, 1.2, color)
			_line(ci, o, u, 12, 11, 12, 17, color, width)
		&"warning":
			_shape(ci, o, u, [Vector2(12, 2.6), Vector2(21.6, 20.8), Vector2(2.4, 20.8), Vector2(12, 2.6)],
				color, false, width)
			_line(ci, o, u, 12, 8.6, 12, 14.6, color, width)
			_fill_circle(ci, o, u, 12, 17.8, 1.15, color)
		&"mouse_left", &"mouse_right":
			_shape(ci, o, u, [Vector2(7, 3.2), Vector2(17, 3.2), Vector2(18.4, 7), Vector2(18.4, 17),
				Vector2(16.6, 21), Vector2(7.4, 21), Vector2(5.6, 17), Vector2(5.6, 7), Vector2(7, 3.2)],
				color, false, width)
			_line(ci, o, u, 12, 3.2, 12, 10, color, maxf(1.0, width * 0.8))
			_line(ci, o, u, 5.6, 10, 18.4, 10, color, maxf(1.0, width * 0.8))
			if kind_value == &"mouse_left":
				_shape(ci, o, u, [Vector2(7, 3.6), Vector2(12, 3.6), Vector2(12, 9.6), Vector2(6.2, 9.6)], color, true, 1.0)
			else:
				_shape(ci, o, u, [Vector2(12, 3.6), Vector2(17, 3.6), Vector2(17.8, 9.6), Vector2(12, 9.6)], color, true, 1.0)
		&"joystick":
			_arc(ci, o, u, 12, 16, 7.2, color, width)
			_arc(ci, o, u, 12, 9, 3.4, color, width)
			_line(ci, o, u, 12, 12.4, 12, 16, color, width)
		&"drag":
			_shape(ci, o, u, [Vector2(6, 8), Vector2(9.4, 5.6), Vector2(14.6, 5.6), Vector2(18, 8),
				Vector2(14.6, 10.4), Vector2(9.4, 10.4), Vector2(6, 8)], color, false, maxf(1.0, width * 0.8))
			_fill_circle(ci, o, u, 12, 8, 1.1, color)
			_line(ci, o, u, 3, 17, 21, 17, color, width)
			_shape(ci, o, u, [Vector2(6, 14.6), Vector2(3, 17), Vector2(6, 19.4)], color, false, width)
			_shape(ci, o, u, [Vector2(18, 14.6), Vector2(21, 17), Vector2(18, 19.4)], color, false, width)
		&"hand":
			_shape(ci, o, u, [Vector2(7, 21), Vector2(7, 13), Vector2(5, 11), Vector2(5, 8), Vector2(7, 7.6),
				Vector2(8.4, 10), Vector2(8.4, 4), Vector2(10.2, 3.8), Vector2(10.2, 10.6), Vector2(11.4, 3),
				Vector2(13.2, 3.2), Vector2(13.2, 10.8), Vector2(14.4, 5), Vector2(16.2, 5.2),
				Vector2(16.4, 12), Vector2(17.4, 9.4), Vector2(19, 9.8), Vector2(19, 14.4), Vector2(17, 21),
				Vector2(7, 21)], color, false, width)
		&"dot":
			_fill_circle(ci, o, u, 12, 12, 7.0, color)
		_:
			_arc(ci, o, u, 12, 12, 8.2, color, width)
			_fill_circle(ci, o, u, 12, 7.8, 1.1, color)
			_line(ci, o, u, 12, 10.4, 12, 17, color, width)


static func _pt(o: Vector2, u: float, x: float, y: float) -> Vector2:
	return o + Vector2(x, y) * u


static func _line(ci: CanvasItem, o: Vector2, u: float, x1: float, y1: float, x2: float, y2: float,
		color: Color, width: float) -> void:
	ci.draw_line(_pt(o, u, x1, y1), _pt(o, u, x2, y2), color, maxf(0.6, width), true)


static func _shape(ci: CanvasItem, o: Vector2, u: float, points: Array, color: Color,
		filled: bool, width: float) -> void:
	var packed := PackedVector2Array()
	for point: Vector2 in points:
		packed.append(o + point * u)
	if filled:
		ci.draw_colored_polygon(packed, color)
	else:
		ci.draw_polyline(packed, color, maxf(0.6, width), true)


static func _arc(ci: CanvasItem, o: Vector2, u: float, x: float, y: float, radius: float,
		color: Color, width: float) -> void:
	ci.draw_arc(o + Vector2(x, y) * u, radius * u, 0.0, TAU, 28, color, maxf(0.6, width), true)


static func _fill_circle(ci: CanvasItem, o: Vector2, u: float, x: float, y: float, radius: float,
		color: Color) -> void:
	ci.draw_circle(o + Vector2(x, y) * u, radius * u, color, true, -1.0, true)
