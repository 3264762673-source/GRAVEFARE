extends Control
## The alpine mail route, painted in a 640 × 480 design space.

const CANVAS := Vector2(640, 480)
const PERIOD := 720.0
const DISTANT := [
	Vector2(0, 214), Vector2(27, 199), Vector2(42, 202), Vector2(82, 173),
	Vector2(96, 176), Vector2(120, 151), Vector2(140, 171), Vector2(158, 168),
	Vector2(206, 202), Vector2(230, 191), Vector2(253, 195), Vector2(301, 173),
	Vector2(316, 177), Vector2(341, 155), Vector2(360, 170), Vector2(374, 165),
	Vector2(418, 195), Vector2(448, 181), Vector2(468, 187), Vector2(509, 145),
	Vector2(522, 154), Vector2(534, 148), Vector2(560, 170), Vector2(574, 167),
	Vector2(612, 192), Vector2(636, 181), Vector2(655, 188), Vector2(680, 181),
	Vector2(720, 214),
]
const MASSIF := [
	Vector2(0, 259), Vector2(24, 247), Vector2(37, 250), Vector2(68, 227),
	Vector2(87, 228), Vector2(118, 207), Vector2(132, 209), Vector2(156, 184),
	Vector2(169, 185), Vector2(196, 153), Vector2(203, 155), Vector2(217, 139),
	Vector2(229, 157), Vector2(236, 158), Vector2(250, 179), Vector2(268, 175),
	Vector2(293, 207), Vector2(308, 203), Vector2(344, 230), Vector2(361, 224),
	Vector2(392, 246), Vector2(415, 232), Vector2(438, 237), Vector2(468, 214),
	Vector2(478, 217), Vector2(505, 187), Vector2(518, 191), Vector2(538, 173),
	Vector2(546, 176), Vector2(559, 162), Vector2(584, 187), Vector2(596, 185),
	Vector2(620, 204), Vector2(637, 201), Vector2(669, 229), Vector2(684, 225),
	Vector2(720, 259),
]
const FOOTHILLS := [
	Vector2(0, 318), Vector2(28, 310), Vector2(52, 290), Vector2(65, 291),
	Vector2(92, 271), Vector2(112, 267), Vector2(128, 253), Vector2(139, 255),
	Vector2(151, 251), Vector2(186, 274), Vector2(204, 277), Vector2(224, 294),
	Vector2(244, 297), Vector2(285, 321), Vector2(309, 313), Vector2(340, 318),
	Vector2(366, 307), Vector2(382, 310), Vector2(426, 278), Vector2(456, 271),
	Vector2(478, 249), Vector2(497, 245), Vector2(510, 235), Vector2(526, 243),
	Vector2(540, 239), Vector2(558, 252), Vector2(573, 253), Vector2(607, 277),
	Vector2(620, 276), Vector2(654, 299), Vector2(679, 296), Vector2(720, 318),
]

var _distance := 0.0
var _elapsed := 0.0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func set_view(distance: float, elapsed: float) -> void:
	if distance != _distance or elapsed != _elapsed:
		_distance = distance
		_elapsed = elapsed
		queue_redraw()


func _draw() -> void:
	draw_set_transform(Vector2.ZERO, 0.0, size / CANVAS)
	_gradient_band(0, 124, Color("#78b9cc"), Color("#c2ded5"))
	_gradient_band(124, 248, Color("#c2ded5"), Color("#ffdda9"))
	_gradient_band(248, 480, Color("#ffdda9"), Color("#e4d8b4"))

	var sun := Vector2(491 - 12 * sin(_distance * 0.00012), 115)
	draw_circle(sun, 76, Color("#fff1b91a"), true, -1, true)
	draw_circle(sun, 57, Color("#fff2bb2b"), true, -1, true)
	draw_circle(sun, 37, Color("#fff4c8"), true, -1, true)
	_draw_wisps()
	_draw_range(DISTANT, 0.036, Color("#c0c8b7"), Color("#f5deb4"), 248)
	_draw_range(MASSIF, 0.082, Color("#94b3ad"), Color("#e1d5b1"), 290)
	_draw_alpine_faces()
	_draw_cloud_sea(238, 0.102, Color("#f7e4c2"), Color("#dde1c6"))
	_draw_range(FOOTHILLS, 0.155, Color("#78a7a1"), Color("#c0cfb3"), 348)
	_draw_foothill_details()
	_draw_cableway()
	_draw_cloud_sea(323, 0.185, Color("#d8e2ca"), Color("#9cbfba"))
	_draw_near_ridge()


func _gradient_band(top: float, bottom: float, light: Color, shade: Color) -> void:
	draw_polygon(PackedVector2Array([Vector2(0, top), Vector2(640, top),
		Vector2(640, bottom), Vector2(0, bottom)]),
		PackedColorArray([light, light, shade, shade]))


func _draw_wisps() -> void:
	for tile in range(-1, 2):
		var x := tile * PERIOD - fposmod(_distance * 0.022 + _elapsed * 1.4, PERIOD)
		_wisp(Vector2(x + 78, 87), 79, 7, Color("#f4efe17d"))
		_wisp(Vector2(x + 117, 94), 47, 3, Color("#fff3d978"))
		_wisp(Vector2(x + 335, 66), 68, 5, Color("#f1eee17a"))
		_wisp(Vector2(x + 515, 132), 92, 5, Color("#fff0cfa6"))
		var birds := Vector2(x + 284, 132)
		for i in range(3):
			var p := birds + Vector2(i * 13, -sin(i * 1.7) * 4)
			draw_polyline(PackedVector2Array([p, p + Vector2(3, 1.7), p + Vector2(6, -0.8)]), Color("#658c918c"), 0.9, true)


func _wisp(at: Vector2, width: float, height: float, tint: Color) -> void:
	draw_colored_polygon(PackedVector2Array([
		at, at + Vector2(width * 0.17, -height * 0.27), at + Vector2(width * 0.38, -height * 0.3),
		at + Vector2(width * 0.51, -height * 0.8), at + Vector2(width * 0.62, -height),
		at + Vector2(width * 0.76, -height * 0.85), at + Vector2(width * 0.84, -height * 0.37),
		at + Vector2(width, -height * 0.17), at + Vector2(width * 0.77, height * 0.11),
		at + Vector2(width * 0.21, height * 0.14),
	]), tint)


func _draw_range(ridge: Array, rate: float, light: Color, base: Color, base_y: float) -> void:
	for tile in range(2):
		var x := tile * PERIOD - fposmod(_distance * rate, PERIOD)
		var outline := PackedVector2Array()
		var colors := PackedColorArray()
		for point: Vector2 in ridge:
			outline.append(Vector2(point.x + x, point.y))
			colors.append(light.lerp(base, clampf((point.y - base_y + 100) / 100, 0, 1) * 0.75))
		outline.append(Vector2(x + PERIOD, 480))
		outline.append(Vector2(x, 480))
		colors.append(base)
		colors.append(base)
		draw_polygon(outline, colors)


func _draw_alpine_faces() -> void:
	for tile in range(2):
		var x := tile * PERIOD - fposmod(_distance * 0.082, PERIOD)
		# The snowline breaks along actual ridges, with warmer east-facing rock.
		_face(x, [
			Vector2(217, 139), Vector2(229, 157), Vector2(236, 158), Vector2(250, 179),
			Vector2(268, 175), Vector2(293, 207), Vector2(308, 203), Vector2(344, 230),
			Vector2(293, 215), Vector2(270, 195), Vector2(252, 192), Vector2(237, 168),
			Vector2(233, 168),
		], Color("#e9d6af"))
		_face(x, [
			Vector2(169, 185), Vector2(196, 153), Vector2(203, 155), Vector2(217, 139),
			Vector2(229, 157), Vector2(236, 158), Vector2(241, 167), Vector2(227, 161),
			Vector2(222, 152), Vector2(218, 155), Vector2(216, 149), Vector2(204, 166),
			Vector2(202, 160), Vector2(189, 172), Vector2(191, 166),
		], Color("#f4ebcf"))
		_face(x, [
			Vector2(216, 151), Vector2(208, 175), Vector2(202, 179), Vector2(192, 194),
			Vector2(199, 178), Vector2(204, 175),
		], Color("#7eaaa7"))
		_face(x, [
			Vector2(559, 162), Vector2(584, 187), Vector2(596, 185), Vector2(620, 204),
			Vector2(609, 200), Vector2(590, 194), Vector2(582, 195), Vector2(568, 178),
		], Color("#e4d3b1"))
		_face(x, [
			Vector2(523, 188), Vector2(538, 173), Vector2(546, 176), Vector2(559, 162),
			Vector2(573, 176), Vector2(561, 170), Vector2(557, 170), Vector2(546, 185),
			Vector2(545, 180), Vector2(539, 179),
		], Color("#f0e5c9"))


func _face(x: float, points: Array, color: Color) -> void:
	var vertices := PackedVector2Array()
	for point: Vector2 in points:
		vertices.append(point + Vector2(x, 0))
	draw_colored_polygon(vertices, color)


func _draw_cloud_sea(level: float, rate: float, rim: Color, base: Color) -> void:
	var shift := _distance * rate + _elapsed * 1.7
	var outline := PackedVector2Array()
	var colors := PackedColorArray()
	for i in range(85):
		var x := (i - 2) * 8.0
		var t := x + shift
		var height := level + 7 * sin(t * 0.016) - 9 * absf(sin(t * 0.034 + sin(t * 0.011))) - 2 * cos(t * 0.083)
		outline.append(Vector2(x, height))
		colors.append(rim)
	outline.append(Vector2(656, 480))
	outline.append(Vector2(-16, 480))
	colors.append(base)
	colors.append(base)
	draw_polygon(outline, colors)
	for i in range(5):
		var x := fposmod(i * 151.0 - shift - 67, 760) - 60
		_wisp(Vector2(x, level + 8 + sin(i * 2.1) * 6), 70 + 23 * sin(i), 2, Color("#ffffed54"))


func _draw_foothill_details() -> void:
	for tile in range(2):
		var x := tile * PERIOD - fposmod(_distance * 0.155, PERIOD)
		_face(x, [
			Vector2(151, 251), Vector2(186, 274), Vector2(204, 277), Vector2(224, 294),
			Vector2(244, 297), Vector2(266, 311), Vector2(240, 304), Vector2(222, 304),
			Vector2(197, 288), Vector2(181, 285), Vector2(171, 273),
		], Color("#9ab6a5"))
		_face(x, [
			Vector2(510, 235), Vector2(526, 243), Vector2(540, 239), Vector2(558, 252),
			Vector2(573, 253), Vector2(607, 277), Vector2(590, 270), Vector2(566, 265),
			Vector2(545, 252), Vector2(532, 252), Vector2(519, 246),
		], Color("#9cb7a7"))
		for n in range(1, FOOTHILLS.size() - 1):
			var start: Vector2 = FOOTHILLS[n]
			var end: Vector2 = FOOTHILLS[n + 1]
			for j in range(2):
				var p := start.lerp(end, 0.24 + j * 0.4) + Vector2(x, 1)
				if p.x >= -3 and p.x <= CANVAS.x + 3:
					var h := 2.7 + 1.5 * sin(n * 7.0 + j * 1.5)
					draw_colored_polygon(PackedVector2Array([p + Vector2(-1.1, 0), p - Vector2(0, h), p + Vector2(1.3, 0)]), Color("#80aaa0"))


func _draw_cableway() -> void:
	var span := 320.0
	var shift := fposmod(_distance * 0.172, span * 2)
	var steel := Color("#719995")
	for i in range(-1, 5):
		var left := Vector2(72 + i * span - shift, 256 if posmod(i, 2) == 0 else 237)
		var right := Vector2(left.x + span, 237 if posmod(i, 2) == 0 else 256)
		if left.x > 650 or right.x < -10:
			continue
		var cable := PackedVector2Array()
		for j in range(21):
			var t := j / 20.0
			cable.append(left.lerp(right, t) + Vector2(0, 80 * t * (1 - t)))
		draw_polyline(cable, steel, 1.1, true)
		draw_line(left - Vector2(6, 0), left + Vector2(6, 0), steel, 2)
		draw_line(left + Vector2(0, 1), left + Vector2(-3.8, 72), steel, 1.4, true)
		draw_line(left + Vector2(0, 1), left + Vector2(3.8, 72), steel, 1.4, true)
		for j in range(4):
			draw_line(left + Vector2(-0.9 - j * 0.64, 15 + j * 13),
				left + Vector2(1.5 + j * 0.64, 28 + j * 13), steel, 0.9, true)
		if posmod(i, 2) == 0:
			var t := 0.5 + 0.46 * sin(_elapsed * 0.032)
			var hanger := left.lerp(right, t) + Vector2(0, 80 * t * (1 - t))
			draw_line(hanger, hanger + Vector2(0, 5), steel, 1, true)
			draw_rect(Rect2(hanger + Vector2(-4.5, 5), Vector2(9, 5)), Color("#b38e70"))
			draw_rect(Rect2(hanger + Vector2(-3.5, 5.5), Vector2(7, 2)), Color("#e5d6ae"))


func _draw_near_ridge() -> void:
	var points := PackedVector2Array()
	var colors := PackedColorArray()
	for i in range(68):
		var x := (i - 1) * 10.0
		var t := x + _distance * 0.27
		var y := 409 + 28 * sin(t * 0.011) + 11 * sin(t * 0.027 + 2) + 3 * cos(t * 0.082)
		points.append(Vector2(x, y))
		colors.append(Color("#90b5a9"))
	points.append(Vector2(660, 480))
	points.append(Vector2(-10, 480))
	colors.append(Color("#689e99"))
	colors.append(Color("#689e99"))
	draw_polygon(points, colors)
