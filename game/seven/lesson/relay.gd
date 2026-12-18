extends RefCounted
## The wrist relay repeats the cutouts on the touch dials. Its brass lamp
## turns mint only when Orders reports a confirmed result.

const CAST = preload("res://game/greyline/dials/Instruction.tres")
const Dial = preload("res://game/greyline/dials/phone_dial.gd")
const GLYPHS: Dictionary[StringName, int] = {
	&"fire": Dial.Glyph.TRIGGER,
	&"aim": Dial.Glyph.SCOPE,
	&"dodge": Dial.Glyph.DASH,
	&"melee": Dial.Glyph.STRIKE,
	&"reload": Dial.Glyph.RELOAD,
	&"interact": Dial.Glyph.USE,
}
const BRASS := Color("ffcb76")
const MINT := Color("8bffd6")
const ICE := Color("a6e6f2")
const INK := Color("06131c")
const PULSE_SECONDS: float = 3.4


static func plate(
		layer: Control,
		box: Rect2,
		action: StringName,
		done: bool,
		age: float,
		low: bool
) -> void:
	var tint: Color = MINT if done else (ICE if action == &"" else BRASS)
	var at := Vector2(box.position.x + 50.0, box.get_center().y)
	var tl: Vector2 = box.position
	layer.draw_style_box(CAST, box)
	# A small glint travels along the top lip, then settles into the dial.
	var seat: float = smoothstep(0.0, 0.34, age)
	var tail: float = lerpf(box.size.x - 51.0, 70.0, seat)
	layer.draw_line(tl + Vector2(50, 2), tl + Vector2(tail, 2), tint, 2.4)
	if not low:
		layer.draw_circle(at, 24.0, Color(tint, 0.10), true, -1, true)
		layer.draw_line(tl + Vector2(50, 4), tl + Vector2(tail, 4), Color(tint, 0.16), 5.0)
	if done:
		_check(layer, at, age, low)
	else:
		layer.draw_circle(at, 19.5, tint, true, -1, true)
		_insignia(layer, at, action)


static func _insignia(layer: Control, at: Vector2, action: StringName) -> void:
	if GLYPHS.has(action):
		Dial.stamp(layer, GLYPHS[action], at, 28.0, INK)
	elif action == &"move":
		layer.draw_circle(at + Vector2(0, 7), 6.0, INK, true, -1, true)
		var point: Vector2 = at + Vector2(0, -11)
		_chevron(layer, point, Vector2.UP)
	elif action == &"swap":
		# Same paired advance marks as the live weapon preview, even if the
		# selected slot is two or more taps away from the requested item.
		for offset: float in [-6.0, 4.0]:
			var tip: Vector2 = at + Vector2(offset + 5.0, 0)
			_chevron(layer, tip, Vector2.RIGHT)
	else:
		# Radio traffic has no specific key. Give the open line its own mark.
		layer.draw_circle(at, 4.0, INK, true, -1, true)
		for angle: float in [0.0, PI]:
			layer.draw_arc(at, 11.0, angle - 0.92, angle + 0.92, 12, INK, 4.5, true)


static func _chevron(layer: Control, tip: Vector2, direction: Vector2) -> void:
	var base: Vector2 = tip - direction * 8.5
	var wing: Vector2 = direction.orthogonal() * 9.0
	layer.draw_polyline(PackedVector2Array([base - wing, tip, base + wing]), INK, 4.5, true)


static func _check(layer: Control, at: Vector2, age: float, low: bool) -> void:
	var impact: float = sin(smoothstep(0.0, 0.24, age) * PI)
	layer.draw_circle(at, 19.5 + impact * 2.0, MINT, true, -1, true)
	var knee: Vector2 = at + Vector2(-3, 8)
	var finish: Vector2 = at + Vector2(11, -8)
	var end: Vector2 = knee.lerp(finish, smoothstep(0.015, 0.14, age))
	layer.draw_polyline(PackedVector2Array([at + Vector2(-11, -1), knee, end]), INK, 5.0, true)
	if not low and age < 0.58:
		var fade: float = smoothstep(0.08, 0.58, age)
		layer.draw_circle(at, 20.5 + 6.0 * fade, Color(MINT, 1.0 - fade), false, 2.5, true)


## An inward stroke is distinct from the controls' clockwise cooldowns. Keep
## the stroke tight to the rim: the adjacent scope and reload are 18 units apart.
static func pulse(layer: Control, center: Vector2, radius: float, age: float, low: bool) -> void:
	# The quieter second contraction starts at rest, with no looping jump.
	var echo: float = smoothstep(0.65, 0.98, age) * (1.0 - smoothstep(0.98, 1.4, age))
	var close: float = smoothstep(0.0, 0.45, age) - 0.48 * echo
	var fade: float = 1.0 - smoothstep(2.0, PULSE_SECONDS, age)
	var base: float = lerpf(1.0, 0.48, smoothstep(0.32, 0.81, age))
	var power: float = (base + 0.27 * echo) * fade
	var rim: float = radius + lerpf(10.0, 4.0, close)
	var tint := Color(BRASS.lerp(Color.WHITE, 0.38 * close), power)
	var span: float = lerpf(0.32, 0.65, close)
	for i: int in 4:
		var angle: float = i * PI * 0.5 + PI * 0.25
		var axis: Vector2 = Vector2.from_angle(angle)
		var edge: Vector2 = center + axis * rim
		var wing: Vector2 = axis.orthogonal() * 7.0
		if not low:
			layer.draw_arc(center, rim, angle - span, angle + span, 18, Color(INK, power), 8, true)
		layer.draw_arc(center, rim, angle - span, angle + span, 14, tint, 4.5, true)
		var tab := PackedVector2Array([edge - wing, edge + axis * 6.0, edge + wing])
		layer.draw_colored_polygon(tab, tint)
