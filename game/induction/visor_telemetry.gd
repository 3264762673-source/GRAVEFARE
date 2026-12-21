extends Control
## The visor is sampled in scene time. It has no input, no timer and does
## not create a widget or an animation for each status line.

const UiKit = preload("res://ui/ui_kit.gd")
const ROSTER := ["REED", "PRICE", "MASON", "HAYES", "BELL", "WALSH", "WARD"]
const PAPER := Color("e0e9e7")
const ALERT := Color("ff947c")
const LINK := Color("8cf8cf")
const BRASS := Color("ffd28c")
const DARK := Color("031017db")

var _key := ""
var _time := 0.0
var _fraction := 0.0
var _inset: Vector4
@onready var _font: Font = UiKit.font("bold")


func _ready() -> void:
	GameText.language_changed.connect(queue_redraw)


func sample(key: String, at: float, t: float, inset: Vector4) -> void:
	_key = key
	_time = at
	_fraction = t
	_inset = inset
	queue_redraw()


func clear() -> void:
	_key = ""
	queue_redraw()


func _draw() -> void:
	if _key.is_empty():
		return
	if _time >= 11.91 and _time < 39.50:
		_fracture()
	var area := size - Vector2(_inset.x + _inset.z, _inset.y + _inset.w)
	var center := Vector2(_inset.x, _inset.y) + area * Vector2(0.5, 0.438)
	var zoom := minf(1.25, minf(area.x / 820.0, area.y / 720.0))
	draw_set_transform(center, 0.0, Vector2.ONE * zoom)
	if _time < 13.8:
		var fade := smoothstep(0.1, 0.45, _time) * (1.0 - smoothstep(3.5, 5.0, _time))
		var place := GameText.text("field.front", "PORT CALDER   /   DAY 213   /   SOUTH BANK", {})
		_line(place, Vector2(0, -144), BRASS, fade, 23)
		return
	if _key == "vitals":
		_roster()
	elif _key == "link" or _key == "lost":
		var channel := GameText.text("field.link", "COMMAND  /  LINK FAILED", {}) if _key == "link" else GameText.text("field.depot", "MERCER DEPOT  /  NO SIGNAL", {})
		_channel(channel, ALERT)
	elif _key == "call":
		_channel(GameText.text("field.incoming", "CIVIL EMERGENCY  /  INCOMING", {}), LINK)
	elif _key == "knockback":
		var seconds := _fraction * 4.9
		if seconds > 3.64:
			var fade := smoothstep(3.64, 3.82, seconds) * (1.0 - smoothstep(4.74, 4.90, seconds))
			_line(GameText.text("field.reply", "ELLIE   Nat! He tapped twice!", {}), Vector2(0, -94), LINK, fade, 25)
		for hit: float in [2.58, 3.59]:
			var age := seconds - hit
			if age >= 0.0 and age < 0.32:
				var u := age / 0.32
				draw_arc(Vector2.ZERO, 9.0 + u * 23.0, 0.0, TAU, 40, Color(LINK, 0.72 * (1.0 - u)), 2.0, true)


func _line(copy: String, at: Vector2, tone: Color, fade: float, px: int) -> void:
	px = _fit(copy, px, 770.0)
	var pos := at - Vector2(385.0, 0.0)
	draw_string_outline(_font, pos, copy, HORIZONTAL_ALIGNMENT_CENTER, 770, px, 5, Color(DARK, fade))
	draw_string(_font, pos, copy, HORIZONTAL_ALIGNMENT_CENTER, 770, px, Color(tone, fade))


func _fit(copy: String, px: int, room: float) -> int:
	var extent: float = _font.get_string_size(copy, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	return clampi(floori(px * room / maxf(extent, 1.0)), 18, px)


func _roster() -> void:
	var fade := smoothstep(0.29, 0.37, _fraction) * (1.0 - smoothstep(0.85, 0.97, _fraction))
	var head := GameText.text("field.check", "7TH HEAVY SQUAD   /   VITALS", {})
	_line(head, Vector2(0, -135), BRASS, fade, 23)
	var kia := GameText.text("field.kia", "KIA", {})
	var alive := GameText.text("field.online", "ONLINE", {})
	var status_size: int = mini(_fit(kia, 20, 115), _fit(alive, 20, 115))
	for i in ROSTER.size():
		var on := i == 6
		var reveal := smoothstep(0.33 + 0.052 * i, 0.39 + 0.052 * i, _fraction)
		var y := -111.0 + 36.0 * i
		var tint := LINK if on else ALERT
		var alpha := fade * reveal
		draw_rect(Rect2(-209, y - 4, 418, 33), Color(DARK, fade * 0.75))
		draw_rect(Rect2(-209, y - 4, 3, 33), Color(tint, alpha))
		draw_string(_font, Vector2(-192, y + 20), "%02d" % (i + 1), HORIZONTAL_ALIGNMENT_LEFT, 40, 18, Color(BRASS, fade))
		draw_string(_font, Vector2(-147, y + 20), ROSTER[i], HORIZONTAL_ALIGNMENT_LEFT, 128, 21, Color(PAPER, fade))
		draw_string(_font, Vector2(74, y + 20), alive if on else kia, HORIZONTAL_ALIGNMENT_RIGHT, 115, status_size, Color(tint, alpha))
		if on:
			var pulse := PackedVector2Array()
			for x in 47:
				var dt := fposmod(float(x) * 0.02 - _time * 1.18, 0.94)
				var beat := -12.0 * maxf(0.0, 1.0 - absf(dt - 0.47) / 0.045)
				beat += 6.0 * maxf(0.0, 1.0 - absf(dt - 0.52) / 0.06)
				pulse.append(Vector2(-30 + x * 2, y + 12 + beat))
			draw_polyline(pulse, Color(tint, alpha), 2.3, true)
		else:
			draw_line(Vector2(-30, y + 12), Vector2(62, y + 12), Color(tint, alpha * 0.63), 1.6)


func _channel(copy: String, tint: Color) -> void:
	var fade := smoothstep(0.0, 0.09, _fraction) * (1.0 - smoothstep(0.87, 1.0, _fraction))
	_line(copy, Vector2(0, -82), tint, fade, 24)
	for i in 33:
		var wave := absf(sin(_time * 10.8 + i * 0.85) * cos(_time * 4.4 - i * 0.41))
		var gain := 1.0 if _key == "call" else 1.0 - smoothstep(0.1, 0.35, _fraction)
		var high := 1.0 + wave * 15.0 * gain
		draw_rect(Rect2((i - 16) * 7 - 2, -43 - high, 4, 2 * high), Color(tint, fade * 0.8))


func _fracture() -> void:
	# The same corner stays chipped after the blink. No full-screen flash.
	var age := _time - 11.91
	var close := 1.0 - smoothstep(0.47,0.91,age)
	var open := smoothstep(14.1,15.6,_time)*(1.0-smoothstep(37.0,39.5,_time))
	var fade := clampf(close + 0.45*open,0.0,1.0)
	var anchor := size * Vector2(0.982,0.28)
	var scale_xy := size.y / 720.0
	draw_set_transform(anchor,0.0,Vector2.ONE*scale_xy)
	for i in 7:
		var ray := Vector2.from_angle(i*0.97+0.24*sin(i*3.7))
		var side := ray.orthogonal()
		var span := 65.0 + 32.0 * (i%4)
		var path := PackedVector2Array([Vector2.ZERO,ray*16+side*3,ray*34-side*7,
				ray*43-side*4,ray*span+side*4])
		draw_polyline(path,Color(DARK,fade*0.78),2.6,true)
		draw_polyline(path,Color(PAPER,fade*0.68),1.1,true)
		draw_line(path[2],path[2]+ray*19-side*20,Color(PAPER,fade*0.58),1.0,true)
	draw_set_transform(Vector2.ZERO)
	if close > 0.0:
		var red := Color(0.65,0.035,0.005,0.6*close)
		var clear := Color(red,0.0)
		draw_polygon(PackedVector2Array([Vector2.ZERO,Vector2(size.x,0),size,Vector2(0,size.y)]),
				PackedColorArray([clear,red,red,clear]))
