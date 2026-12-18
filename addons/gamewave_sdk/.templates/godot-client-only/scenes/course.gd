extends Node2D
## One-way viaduct decks. Feet are swept against every crossed deck, including
## during a dash, so both keyboard and touch follow the same collision rules.

signal cue(event: String)
signal delivered
const FINISH_X := 6240.0
const SPAWN := Vector2(64, 336)
const CHECKPOINTS := [1720.0, 3290.0, 4820.0]
# Each vector holds a deck's left edge, right edge and walking surface.
const DECKS := [
	Vector3(0,560,336), Vector3(640,1050,336), Vector3(1152,1550,336),
	Vector3(1638,2030,336), Vector3(2140,2530,336), Vector3(2640,3020,336),
	Vector3(3104,3540,336), Vector3(3630,4042,336), Vector3(4142,4528,336),
	Vector3(4630,5076,336), Vector3(5180,5590,336), Vector3(5692,6400,336),
	Vector3(835,920,269), Vector3(958,1340,216), Vector3(1550,1980,216),
	Vector3(3800,3895,269), Vector3(3930,4330,216), Vector3(4540,5100,216),
]
const INK := Color("#123c46")
const DARK := Color("#204a51")
const GOLD := Color("#ffd67f")
const TEAL := Color("#75ebd3")
var phase := "ready"
var foot := SPAWN
var velocity := Vector2.ZERO
var camera_x := 0.0
var grounded := true
var can_dash := true
var windy := false
var checkpoint := 0
var facing := 1
var direction := 0
var dash_time := 0.0
var grace := 0.0
var buffer := 0.0
var elapsed := 0.0
var started_at := 0
var run_ms := 0
var flash := 0.0
var flash_origin := SPAWN
var gait := 0.0
var landing := 0.0
var ghost_positions: Array[Vector2] = []
var ghost_tick := 0.0
var jump_held := false

func start() -> void:
	phase = "running"
	checkpoint = 0
	run_ms = 0
	started_at = Time.get_ticks_msec()
	facing = 1
	_respawn()
	flash = 0.0
	cue.emit("start")

func _respawn() -> void:
	foot = Vector2(CHECKPOINTS[checkpoint - 1], 336) if checkpoint else SPAWN
	velocity = Vector2.ZERO
	camera_x = maxf(0, foot.x - 166)
	grounded = true
	windy = false
	can_dash = true
	dash_time = 0
	buffer = 0
	grace = 0.10
	ghost_positions.clear()
	flash = 1
	flash_origin = foot

func jump(pressed: bool) -> void:
	jump_held = pressed
	if phase != "running": return
	if pressed:
		buffer = 0.13
	elif velocity.y < -172:
		velocity.y = -172

func dash() -> void:
	if phase != "running" or grounded or not can_dash: return
	can_dash = false
	dash_time = 0.17
	if direction: facing = direction
	velocity = Vector2(facing * 490, 0)
	cue.emit("dash")

func _physics_process(dt: float) -> void:
	elapsed += dt
	flash = move_toward(flash, 0, 2.6 * dt)
	landing = move_toward(landing, 0, dt * 6)
	if phase == "running":
		run_ms = maxi(1, Time.get_ticks_msec() - started_at)
		_move(dt)
	if ghost_tick <= 0:
		ghost_tick = 0.033
		if dash_time > 0: ghost_positions.push_front(foot)
		elif not ghost_positions.is_empty(): ghost_positions.pop_back()
		if ghost_positions.size() > 4: ghost_positions.pop_back()
	ghost_tick -= dt
	queue_redraw()

func _move(dt: float) -> void:
	if grounded: grace = 0.10
	else: grace = maxf(0, grace - dt)
	if grace > 0 and buffer > 0:
		velocity.y = -440 if jump_held else -210
		buffer = 0
		grace = 0
		grounded = false
		cue.emit("jump")
	buffer = maxf(0, buffer - dt)
	if dash_time > 0:
		dash_time = maxf(0, dash_time - dt)
	else:
		if direction: facing = direction
		var speed := 295 if windy else 220
		velocity.x = move_toward(velocity.x, direction * speed, 1350 * dt)
		velocity.y = minf(700, velocity.y + 1100 * dt)
	var prior_y := foot.y
	var was_grounded := grounded
	foot += velocity * dt
	foot.x = clampf(foot.x, 12, FINISH_X + 16)
	grounded = false
	if velocity.y >= 0:
		var floor_y := INF
		for deck: Vector3 in DECKS:
			if foot.x < deck.x - 4 or foot.x > deck.y + 4: continue
			if prior_y <= deck.z + 0.1 and foot.y >= deck.z:
				floor_y = minf(floor_y, deck.z)
		if floor_y != INF:
			foot.y = floor_y
			velocity.y = 0
			grounded = true
			windy = floor_y < 336
			can_dash = true
			if not was_grounded:
				landing = 1
				cue.emit("land")
	if grounded: gait += absf(velocity.x) * dt * 0.12
	if foot.y > 510:
		cue.emit("fall")
		_respawn()
	if checkpoint < CHECKPOINTS.size() and foot.x >= CHECKPOINTS[checkpoint]:
		checkpoint += 1
		flash = 0.7
		flash_origin = Vector2(CHECKPOINTS[checkpoint - 1],277)
		cue.emit("checkpoint")
	camera_x = lerpf(camera_x, maxf(0, foot.x - 165), 1.0 - exp(-9.0 * dt))
	if foot.x >= FINISH_X:
		phase = "finished"
		cue.emit("finish")
		delivered.emit()

func _draw() -> void:
	draw_set_transform(Vector2(-camera_x, 0))
	for deck: Vector3 in DECKS:
		if deck.y < camera_x - 45 or deck.x > camera_x + 690: continue
		_bridge(deck)
	_station(48, false)
	_station(FINISH_X, true)
	for i: int in CHECKPOINTS.size():
		if absf(CHECKPOINTS[i] - camera_x - 300) < 400:
			_beacon(CHECKPOINTS[i], i < checkpoint)
	for i: int in ghost_positions.size():
		var ghost := ghost_positions[i]
		draw_line(ghost + Vector2(-facing * (22 + i * 6), -17), ghost + Vector2(0,-18), Color(0.66,1,0.89,0.55 - i * 0.10), 3, true)
	if flash > 0:
		var aura := GOLD
		aura.a = flash * 0.8
		draw_arc(flash_origin, 10.0 + (1.0 - flash) * 28.0, 0, TAU, 32, aura, 2, true)
	if landing > 0:
		for side: int in [-1, 1]:
			var kick := Vector2(side * (3.0 + (1.0 - landing) * 18.0), -5.0 * sin(landing * PI))
			draw_line(foot + kick, foot + kick + Vector2(side * 4, -2), Color(1, 0.87, 0.67, landing), 2, true)
	_courier()

func _bridge(deck: Vector3) -> void:
	var left := deck.x
	var right := deck.y
	var y := deck.z
	var upper := y < 336
	var trim := TEAL if upper else GOLD
	if not upper:
		# Structural braces, truss rivets and slender pylons under the deck.
		for p: int in range(int(left) + 26, int(right) - 10, 145):
			if p < camera_x - 136 or p > camera_x + 650: continue
			draw_colored_polygon(PackedVector2Array([Vector2(p,y+11),Vector2(p+15,y+11),Vector2(p+11,490),Vector2(p+3,490)]), DARK)
			draw_line(Vector2(p+9,y+60),Vector2(minf(p+62,right-4),y+13),DARK,7,true)
			draw_line(Vector2(p+5,y+18),Vector2(p+5,490),Color("#4d7974"),2)
			draw_circle(Vector2(p+8,y+13),2.1,trim)
		draw_rect(Rect2(left,y+2,right-left,14),INK)
		draw_rect(Rect2(left,y+13,right-left,4),Color("#437a78"))
		# Expansion plates and fluttering pennants mark the approach to a gap.
		var joint := left + 63
		draw_rect(Rect2(joint,y+5,38,7),Color("#36646a"))
		for n in 3:
			draw_line(Vector2(joint+6+n*10,y+6),Vector2(joint+3+n*10,y+10),Color("#9bbab0"),1.5)
		if right < FINISH_X:
			for n in 3:
				var edge := right - 12 - n * 7
				draw_line(Vector2(edge,y+5),Vector2(edge-4,y+11),Color("#d1a16c"),2,true)
			var knot := Vector2(right-13,y+17)
			draw_line(knot,knot+Vector2(0,10),INK,1)
			var flutter := 2.0 * sin(elapsed*3+right)
			draw_colored_polygon(PackedVector2Array([knot+Vector2(0,7),knot+Vector2(11,11+flutter),knot+Vector2(0,15)]),Color("#d17e59"))
	else:
		draw_line(Vector2(left+2,y+7),Vector2(right-2,y+7),INK,5)
		for p: int in range(int(left)+16,int(right)-12,36):
			if p < camera_x - 20 or p > camera_x + 650: continue
			draw_polyline(PackedVector2Array([Vector2(p,y-12),Vector2(p+5,y-8),Vector2(p,y-4)]),Color("#aff9d6"),2.0,true)
	draw_rect(Rect2(left,y,right-left,4),trim)
	for end: float in [left + 2, right - 5]:
		draw_rect(Rect2(end,y+3,3,8),trim.darkened(0.18))

func _beacon(x: float, lit: bool) -> void:
	var top := Vector2(x,277)
	draw_line(Vector2(x,335),top,INK,4,true)
	draw_line(Vector2(x+2,335),top+Vector2(2,0),GOLD,1)
	var glow := 9.0 + sin(elapsed*3+x)*1.4
	draw_circle(top,glow+5,Color(1,0.82,0.38,0.14))
	draw_circle(top,glow,Color(1,0.8,0.4,0.25))
	draw_colored_polygon(PackedVector2Array([top+Vector2(0,-8),top+Vector2(5,0),top+Vector2(0,8),top+Vector2(-5,0)]),TEAL if lit else GOLD)
	draw_line(top+Vector2(0,15),top+Vector2(14,17),INK,2)
	draw_colored_polygon(PackedVector2Array([top+Vector2(2,14),top+Vector2(17,17),top+Vector2(2,23)]),Color("#df7f52"))

func _station(x: float, finish: bool) -> void:
	if x < camera_x - 80 or x > camera_x + 690: return
	var left := x - 36
	draw_rect(Rect2(left,274,6,62),INK)
	draw_rect(Rect2(left+53,265,5,71),INK)
	draw_colored_polygon(PackedVector2Array([Vector2(left-9,274),Vector2(left+9,262),Vector2(left+56,257),Vector2(left+67,265),Vector2(left+41,270)]),INK)
	draw_line(Vector2(left-9,273),Vector2(left+56,258),GOLD,3,true)
	draw_rect(Rect2(left+9,283,33,20),Color("#28625f"))
	draw_rect(Rect2(left+14,288,22,10),GOLD if finish else Color("#f4e3b5"))
	draw_polyline(PackedVector2Array([Vector2(left+14,288),Vector2(left+25,295),Vector2(left+36,288)]),INK,1.5,true)
	if finish: _beacon(x+32,false)

func _courier() -> void:
	var bob := absf(sin(gait)) * 1.8 if grounded else 0.0
	draw_set_transform(foot-Vector2(camera_x,bob),0,Vector2(facing,1))
	if grounded:
		draw_set_transform(foot-Vector2(camera_x,0),0,Vector2(facing,1))
		draw_circle(Vector2.ZERO,1.5,INK)
		draw_set_transform(foot-Vector2(camera_x,bob),0,Vector2(facing,1))
	var stride := sin(gait)*8 if grounded else -6.0
	var drop := landing*2
	# Animated boots, wind scarf, cream jacket and a red cap with a gold pin.
	draw_line(Vector2(-1,-11+drop),Vector2(-stride,-2),Color("#295563"),4.5,true)
	draw_line(Vector2(-stride,-2),Vector2(-stride+4,-2),INK,3,true)
	draw_line(Vector2(2,-12+drop),Vector2(stride,-2),INK,4.3,true)
	draw_line(Vector2(stride,-2),Vector2(stride+4,-2),Color("#824d37"),3,true)
	draw_colored_polygon(PackedVector2Array([Vector2(-3,-24+drop),Vector2(-12,-23+drop),Vector2(-19,-26+sin(elapsed*13)*2),Vector2(-13,-19+drop),Vector2(-3,-21+drop)]),Color("#d76446"))
	draw_colored_polygon(PackedVector2Array([Vector2(-5,-25+drop),Vector2(3,-25+drop),Vector2(7,-12+drop),Vector2(-6,-11+drop)]),Color("#ffe1a5"))
	draw_line(Vector2(-3,-23+drop),Vector2(5,-14+drop),Color("#8c513d"),2.2,true)
	draw_rect(Rect2(-9,-19+drop,8,8),Color("#bd6e43"))
	draw_rect(Rect2(-9,-19+drop,8,2),GOLD)
	draw_circle(Vector2(2,-29+drop),5.2,Color("#ad6a4b"))
	draw_circle(Vector2(3.5,-28+drop),4.2,Color("#f7bd87"))
	draw_circle(Vector2(5,-29+drop),0.9,INK)
	draw_circle(Vector2(1,-32+drop),5,Color("#b84836"))
	draw_line(Vector2(-4,-31+drop),Vector2(9,-31+drop),Color("#ea7450"),2.8,true)
	draw_circle(Vector2(2,-33+drop),1.3,GOLD)
	draw_set_transform(Vector2.ZERO,0)
