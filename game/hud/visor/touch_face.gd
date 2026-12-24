extends RefCounted
## Index ownership and the collision circles live in field_controls. A touch
## target can occupy a full thumb width without painting that width opaque.

const Batch = preload("res://game/hud/visor/stroke_batch.gd")
const Ink = preload("res://game/hud/visor/visor_ink.gd")
const WeaponMark = preload("res://game/hud/visor/weapon_mark.gd")


static func paint(b: Button, center: Vector2, radius: float) -> void:
	var lines := Batch.new()
	var key: StringName = b._field_icon_name
	var status: StringName = b._field_status
	var primary: bool = b.primary
	var held: bool = b._pressed_visual and not b.disabled
	var hot: bool = status == &"execute" or status == &"low"
	var disabled: bool = b.disabled or b.dimmed or status == &"idle"
	var cool: bool = b.cooldown_ratio > 0.001 or status == &"loading"
	var offer: bool = key == &"hand" or status == &"execute"
	var charge: float = b._field_fill if status == &"loading" else 1.0 - b.cooldown_ratio
	var emphasis: float = 1.0 if held else float(b._field_pulse)
	var rgb := Ink.AMBER if hot else Ink.ICE
	var color := Color(Ink.LIGHT, 0.91)
	if disabled or cool:
		color = Color(Ink.LIGHT, 0.48 if b.disabled or b.dimmed else 0.65)
	elif primary or offer or hot or status == &"focused" or held:
		color = rgb if hot or offer or held else Ink.LIGHT
	var r: float = radius * (0.78 if primary else 0.72)
	if offer:
		r = radius * 0.87
	if key == &"pause":
		r = radius * 0.88
	var rim := Color(rgb, 0.70 if primary or status == &"focused" or hot else 0.48)
	if disabled:
		rim.a = 0.18
	if emphasis > 0.0:
		rim.a = lerpf(rim.a, 1.0, emphasis)
	if cool:
		# Keep the full radius for progress, including a short tap during a reload.
		var track := radius - 4.0
		lines.arc(center, track, 0, TAU, Color(Ink.INK, 0.60), 6.0)
		if charge > 0.0:
			lines.arc(center, track, -PI * 0.5, TAU * charge - PI * 0.5, Ink.ICE, 4.5)
	else:
		var gap := 0.14 if primary else 0.58
		var turns := 4 if primary else 2
		for i in turns:
			var start := i * TAU / turns
			lines.arc(center, r, start + gap, start + TAU / turns - gap, rim, 2.7 if primary else 2.1)
		if primary or offer or emphasis > 0.0 or status == &"focused":
			for side: float in [-1.0, 1.0]:
				var a: float = side * PI * 0.5
				lines.arc(center, r + 4, a - 0.34, a + 0.34, Color(rgb, 0.9), 3.0)
	var label: String = b.label_text if offer or status == &"low" else ""
	var origin := center - Vector2(0.0, 0.25 * r if not label.is_empty() else 0.0)
	var unit := r / 40.0 * (0.90 if held else 1.0) * (0.81 if not label.is_empty() else 1.0)
	lines.origin = origin
	lines.scale = unit
	glyph(b, lines, key, color, primary, b._preview)
	lines.submit(b)
	if not label.is_empty():
		var px := clampi(roundi(radius * 0.39), 15, 23)
		while px > 14 and Ink.BODY.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x > r * 1.78:
			px -= 1
		Ink.caption(b, Ink.BODY, label, center + Vector2.DOWN * r * 0.44, px, color)


static func glyph(b: CanvasItem, lines: Batch, key: StringName, color: Color, primary: bool, preview: WeaponMark) -> void:
	match key:
		&"fire":
			# Separate the projectile, case and rim even at the smallest thumb scale.
			var tilt := Transform2D(PI * 0.25, Vector2.ONE * lines.scale, 0.0, lines.origin)
			var tip := PackedVector2Array([Vector2(0, -28), Vector2(4, -22), Vector2(6, -15),
					Vector2(6, -10), Vector2(-6, -10), Vector2(-6, -15), Vector2(-4, -22)])
			var shell := PackedVector2Array([Vector2(-6, -7), Vector2(6, -7), Vector2(6, -4),
					Vector2(9, 0), Vector2(9, 16), Vector2(-9, 16), Vector2(-9, 0), Vector2(-6, -4)])
			for part: PackedVector2Array in [tip, shell]:
				var path := tilt * part
				path.append(path[0])
				b.draw_polyline(path, Color(Batch.EDGE, color.a * 0.8), 2.0, true)
				b.draw_colored_polygon(tilt * part, color)
			var axis := Transform2D(PI * 0.25, Vector2.ZERO)
			lines.rail(axis * Vector2(-9, 21), axis * Vector2(9, 21), color, 4.5)
		&"aim":
			for i in 4:
				var rot := Transform2D(i * PI * 0.5, Vector2.ZERO)
				lines.stroke(rot * PackedVector2Array([Vector2(5, -18), Vector2(18, -18), Vector2(18, -5)]), color, 3.6)
			lines.arc(Vector2.ZERO, 9, 0, TAU, color, 3.0)
			b.draw_circle(lines.origin, 2.2 * lines.scale, color, true, -1.0, true)
		&"jump":
			for dx: float in [-10.0, 6.0]:
				lines.stroke(PackedVector2Array([Vector2(dx - 8, -16), Vector2(dx + 8, 0), Vector2(dx - 8, 16)]), color, 6.0)
		&"swap":
			if preview != null:
				preview.paint(lines, color)
			for side: float in [-1.0, 1.0]:
				var tip := Vector2(18, -14) * side
				lines.stroke(PackedVector2Array([Vector2(-17, -14) * side, tip, Vector2(10, -22) * side]), color, 3.6)
		&"reload":
			lines.arc(Vector2.ZERO, 19, -0.10, TAU - 0.95, color, 4.0)
			lines.stroke(PackedVector2Array([Vector2(10, -25), Vector2(14, -13), Vector2(2, -12)]), color, 3.8)
			lines.stroke(PackedVector2Array([Vector2(-4, 9), Vector2(-4, -4), Vector2(0, -10),
					Vector2(4, -4), Vector2(4, 9), Vector2(-4, 9)]), color, 2.5)
		&"wpn_axe":
			var blade := PackedVector2Array([Vector2(-10, 5), Vector2(10, -15), Vector2(22, -21),
					Vector2(17, -7), Vector2(-2, 11)])
			b.draw_colored_polygon(Transform2D(0.0, Vector2.ONE * lines.scale, 0.0, lines.origin) * blade, color)
			lines.rail(Vector2(-16, 1), Vector2(0, 17), color, 3.4)
			lines.rail(Vector2(-10, 11), Vector2(-19, 20), color, 5)
			if primary:
				lines.arc(Vector2(4, 4), 28, PI * 1.03, PI * 1.54, color, 2.5)
		&"wpn_chainsaw":
			# Break the rear blade at the crossing so reduced opacity is
			# preserved even where the two silhouettes meet.
			lines.rail(Vector2(15, -16), Vector2(-16, 16), color, 5)
			lines.rail(Vector2(-15, -16), Vector2(-4, -5), color, 5)
			lines.rail(Vector2(4, 4), Vector2(16, 16), color, 5)
			for side: float in [-1.0, 1.0]:
				lines.rail(Vector2(-16 * side, 5), Vector2(-5 * side, 16), color, 4)
		&"wpn_grenade":
			for angle: float in [0.0, PI]:
				for reach: float in [13.0, 23.0]:
					lines.arc(Vector2.ZERO, reach, angle - 0.72, angle + 0.72, color, 3.2)
			b.draw_circle(lines.origin, 5 * lines.scale, color, true, -1.0, true)
			lines.rail(Vector2(0, 5.5), Vector2(0, 21), color, 3.4)
		&"hand":
			lines.stroke(PackedVector2Array([Vector2(0, -21), Vector2(21, 0), Vector2(0, 21),
					Vector2(-21, 0), Vector2(0, -21)]), color, 3.6)
			b.draw_rect(Rect2(lines.origin - Vector2.ONE * 4.0 * lines.scale, Vector2.ONE * 8.0 * lines.scale), color)
		&"pause":
			for side: float in [-1.0, 1.0]:
				lines.rail(Vector2(7 * side, -14), Vector2(7 * side, 14), color, 6)
