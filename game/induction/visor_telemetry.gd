extends Control
## All transitions are sampled on the same clock as the shutter and radio.
const Front = preload("res://game/induction/front_line.gd")
const UiKit = preload("res://ui/ui_kit.gd")
const HEADS = preload("res://game/induction/RelayHeads.res")
const ROSTER := ["REED", "PRICE", "MASON", "HAYES", "BELL", "FINN WALSH"]
const PAPER := Color("e0e9e7")
const ALERT := Color("ff785f")
const LINK := Color("8cf8cf")
const BRASS := Color("ffd28c")
const DARK := Color("031017db")
const IDENTIFY := 45.7
const SQUAD_ON := 16.82
const SQUAD_OFF := 59.6
const INCOMING := 43.66

var _key := ""
var _time := 0.0
var _inset: Vector4
@onready var _font: Font = UiKit.font("bold")
@onready var _flight: Control = $FlightInstruments


func sample(key: String, at: float, inset: Vector4, lens: Camera3D) -> void:
	_key = key
	_time = at
	_inset = inset
	var edge := 43.0 * (1.0 - smoothstep(61.6,63.65,at))
	var span := size - Vector2(0, edge * 2.0)
	var power := smoothstep(Front.HELMET,5.74,at)*(1.-smoothstep(12.02,12.53,at))
	power += smoothstep(14.36,15.18,at)*(1.-smoothstep(61.8,63.61,at))
	_flight.visible = power > 0.0 and span.y > 1.0
	if _flight.visible:
		_flight.modulate.a = power
		_flight.film_frame(lens, Rect2(Vector2(0, edge), span), at, inset)
	queue_redraw()


func clear() -> void:
	_key = ""
	_flight.hide()
	queue_redraw()


func _roster_scale(area: Vector2) -> float:
	# Keep the top of the squad list below Skip, even on a short landscape
	# viewport. The radio panel and the last reply extend 505 units below it.
	return minf(1.10, minf(area.x / 1250.0, (area.y - 142.0) / 541.0))


func caption_margin() -> float:
	if _key.is_empty() or _time < SQUAD_ON or _time >= SQUAD_OFF:
		return 0.0
	var area := size - Vector2(_inset.x + _inset.z, _inset.y + _inset.w)
	return 356.0 * _roster_scale(area) + 12.0


func _draw() -> void:
	if _key.is_empty():
		return
	if _time >= Front.HIT and _time < 59.5:
		_fracture()
	var area := size - Vector2(_inset.x + _inset.z, _inset.y + _inset.w)
	var zoom := minf(area.x/1160.0,area.y/720.0)
	if _time < Front.HELMET:
		var center := Vector2(_inset.x, _inset.y) + area * Vector2(0.5, 0.438)
		draw_set_transform(center,0.,Vector2.ONE*zoom)
		var fade := smoothstep(0.1,0.45,_time)*(1.-smoothstep(3.5,5.,_time))
		_line(GameText.text("field.front","PORT CALDER   /   DAY 213   /   SOUTH BANK",{}),Vector2(0,-144),BRASS,fade,23)
		return
	var anchor := Vector2(size.x-_inset.z-356*zoom,_inset.y+area.y*.23)
	draw_set_transform(anchor,0.,Vector2.ONE*zoom)
	if _time < 12.14:
		var fade := smoothstep(8.45,8.81,_time)*(1.-smoothstep(11.94,12.14,_time))
		if fade > 0.:
			_head(3,0,0.,LINK,fade*.84)
			_head(5,45,0.,LINK,fade*.84)
	elif _time >= SQUAD_ON and _time < SQUAD_OFF:
		# Keep the squad in place even while an outside channel is open.
		var k := _roster_scale(area)
		anchor = Vector2(size.x - _inset.z - 356.0 * k, _inset.y + 122.0 + 36.0 * k)
		draw_set_transform(anchor,0.,Vector2.ONE*k)
		_roster()
		if (Front.PTT[0][0] <= _time and _time < 42.4) or _time >= INCOMING:
			draw_set_transform(anchor+Vector2(0,363*k),0.,Vector2.ONE*k)
			_channel()


func _text(copy: String, x: float, y: float, px: int, ink: Color, width: float) -> void:
	var fit := mini(px,floori(px*width/maxf(1.,_font.get_string_size(copy,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x)))
	draw_string(_font,Vector2(x,y),copy,HORIZONTAL_ALIGNMENT_LEFT,width,fit,ink)


func _plate(y: float, height: float, ink: Color, fade: float) -> void:
	draw_colored_polygon(PackedVector2Array([Vector2(0,y+9),Vector2(9,y),Vector2(292,y),
			Vector2(292,y+height-9),Vector2(283,y+height),Vector2(0,y+height)]),Color(DARK,.86*fade))
	draw_rect(Rect2(289,y,3,height-9),Color(ink,fade))
	draw_rect(Rect2(10,y,282,1),Color(ink,.32*fade))


func _head(i: int, y: float, focus: float, ink: Color, fade: float) -> void:
	var side := 36.+14.*focus
	_plate(y,side+6,ink,fade)
	var box := Rect2(6,y+3,side,side)
	var cell := HEADS.get_size() / Vector2(6, 1)
	draw_texture_rect_region(HEADS, box, Rect2(Vector2(i * cell.x, 0), cell), Color(PAPER, fade))
	draw_rect(box,Color(ink,fade*.61),false,1.)
	var x := side+17.
	_text("%02d" % (i+1),x,y+27,15,Color(ink,fade),25)
	_text(ROSTER[i],x+31,y+28,18,Color(PAPER,fade),151)
	if focus > .5:
		var failed := ink == ALERT
		var label := GameText.text("visor.fail","LINK FAILED",{}) if failed else GameText.text("visor.try","CONNECTING",{})
		_text(label,x,y+47,15,Color(ink,fade),145)
		var c := Vector2(262,y+36)
		if failed:
			draw_rect(box,Color(DARK,.58*fade))
			for sign_x in [-1.,1.]:
				var axis := Vector2(sign_x*6,6)
				draw_line(c-axis,c+axis,Color(ink,fade),2.2,true)
		else:
			var phase := _time*(4.8+.34*i)+i*1.6
			draw_arc(c,8,phase,phase+4.4,24,Color(ink,fade),2.3,true)
			draw_rect(Rect2(6,y+3+fposmod(_time*47+i*13,side),side,2),Color(ink,.54*fade))
	else:
		for j in 4:
			draw_rect(Rect2(249+6*j,y+26-j*3,3,4+j*3),Color(ink,fade*.78))


func _roster() -> void:
	var fade := smoothstep(SQUAD_ON,17.31,_time)*(1.-smoothstep(SQUAD_OFF-.4,SQUAD_OFF,_time))
	var header := ALERT if _time >= Front.FAILURES.back() else BRASS
	_plate(-36,33,header,fade)
	_text(GameText.text("visor.squad","SQUAD COMMS",{}),15,-13,18,Color(header,fade),220)
	for i in ROSTER.size():
		var age: float = _time-Front.FAILURES[i]
		var ink := ALERT if age>=0. else BRASS
		var level := 1.-.22*smoothstep(.36,.86,age)
		_head(i,i*59.,1.,ink,fade*level)


func _channel() -> void:
	var call := _time >= INCOMING
	var command: bool = _time < Front.PTT[1][0]
	var edges: Array = Front.PTT[0 if command else 1]
	var start: float = INCOMING if call else edges[0]
	var end: float = SQUAD_OFF if call else Front.PTT[1][0] if command else 42.4
	var fade := smoothstep(start,start+.09,_time)*(1.-smoothstep(end-.19,end,_time))
	var failed: bool = _time >= edges[2]
	var sending: bool = _time < edges[1]
	var ink := ALERT if failed else LINK if sending else BRASS
	var channel := GameText.text("visor.command","COMMAND",{}) if command else GameText.text("visor.depot","MERCER DEPOT",{})
	var status := GameText.text("visor.listen","NO RESPONSE",{})
	if sending:
		status = GameText.text("visor.tx","TRANSMITTING",{})
	elif not failed:
		status = GameText.text("visor.rx","LISTENING",{})
	if call:
		ink = LINK if _time >= 44.16 else BRASS
		channel = GameText.text("visor.unknown","UNKNOWN SIGNAL",{}) if _time < IDENTIFY else GameText.text("visor.line","GREY LINE",{})
		if _time < 43.92:
			status = GameText.text("visor.incoming","INCOMING",{})
		elif _time < 44.16:
			status = GameText.text("visor.patch","OPENING CHANNEL",{})
		elif _time < IDENTIFY:
			status = GameText.text("visor.open","CONNECTED",{})
		else:
			status = GameText.text("visor.driver","NAT SHAW  /  DRIVER",{})
	_plate(0,94,ink,fade)
	for r in [9.,16.,23.]:
		for a in [0.,PI]:
			draw_arc(Vector2(42,46),r,a-.8,a+.8,16,Color(ink,fade*.85),2.,true)
	draw_circle(Vector2(42,46),3.5,Color(ink,fade))
	_text(channel,81,28,20,Color(PAPER,fade),194)
	_text(status,81,53,17,Color(ink,fade),194)
	for i in 38:
		var level := absf(sin(_time*10.8+i*.85)*cos(_time*4.4-i*.41))
		var h := 1. if not sending and not call else 1.+level*9.
		draw_rect(Rect2(81+i*5,73-h,3,h*2),Color(ink,.84*fade))
	if _key == "knockback":
		for hit: float in [53.68,54.69]:
			var age := (_time-hit)/.32
			if age>=0. and age<1.:
				draw_arc(Vector2(42,46),20.+age*17.,0.,TAU,40,Color(LINK,.94*(1.-age)),2.,true)
		if _time > 54.74:
			var alpha := smoothstep(54.74,54.92,_time)*(1.-smoothstep(55.84,56.0,_time))
			_plate(98.,44.,LINK,alpha)
			_text(GameText.text("field.reply","ELLIE   Nat! He tapped twice!",{}),12,127,18,Color(LINK,alpha),266)


func _line(copy: String, at: Vector2, tone: Color, fade: float, px: int) -> void:
	var pos := at - Vector2(385.0, 0.0)
	draw_string_outline(_font, pos, copy, HORIZONTAL_ALIGNMENT_CENTER, 770, px, 5, Color(DARK, fade))
	draw_string(_font, pos, copy, HORIZONTAL_ALIGNMENT_CENTER, 770, px, Color(tone, fade))


func _fracture() -> void:
	# A single grazing nick at the projected lens contact. The reference
	# frame is level, just before the existing camera roll starts.
	var age: float = _time - Front.HIT
	var close: float = 1.0 - smoothstep(0.47, 0.86, age)
	var open: float = smoothstep(14.1, 15.6, _time) * (1.0 - smoothstep(57.0, 59.5, _time))
	var fade: float = close + 0.45 * open
	if fade <= 0.0:
		return
	var tip: Vector3 = Front.Sweep.CONTACT
	var offset: Vector2 = Vector2(tip.x, -tip.y) / (-2.0 * tip.z * tan(deg_to_rad(36.0)))
	var anchor: Vector2 = size * 0.5 + offset * size.y
	anchor.x = minf(anchor.x, size.x - size.y * 0.024)
	draw_set_transform(anchor, 0.0, Vector2.ONE * (size.y / 720.0))
	# Broken silver lip, with one dark wall inside the groove. Keep the
	# descending hairlines clear of the two live callsigns and the reticle.
	_scratch(PackedVector2Array([Vector2(-61,35),Vector2(-34,16),Vector2(-30,16),
			Vector2(-15,6),Vector2(-13,7),Vector2.ZERO,Vector2(6,-1),
			Vector2(22,-10),Vector2(56,-25)]), fade)
	_scratch(PackedVector2Array([Vector2(-14,6),Vector2(-17,-4),Vector2(-15,-8),
			Vector2(-20,-12),Vector2(-24,-29)]), fade * 0.64)
	_scratch(PackedVector2Array([Vector2(5,-1),Vector2(13,9),Vector2(12,16),
			Vector2(25,27),Vector2(30,44)]), fade * 0.72)
	draw_set_transform(Vector2.ZERO)


func _scratch(line: PackedVector2Array, strength: float) -> void:
	draw_polyline(line, Color(DARK, strength * 0.82), 2.2, true)
	for i: int in line.size() - 1:
		var glint: float = 0.38 if i % 3 == 0 else 0.76
		draw_line(line[i] + Vector2.UP, line[i+1] + Vector2.UP, Color(PAPER, strength * glint), 0.93, true)
