extends Control
## The housing uses a painted texture. The moving glass follows the exact
## value and holds the lost area separately so a full break is still legible.
## All distances are fractions of the same track, even after a rotation.

enum Kind {
	LIFE,
	PLATE,
	ROUTE,
	CAR,
	BOSS,
}

const MEDALS: Texture2D = preload("res://assets/client/greyline/controls/medallions.png")
const GLASS: Texture2D = preload("res://assets/client/greyline/controls/gauge_glass.png")
const KINDS: Array[Color] = [
	Color("da3a38"),
	Color("b4e2ed"),
	Color("f1cb86"),
	Color("80d4ca"),
	Color("bb262c"),
]
const SHINE: Array[Color] = [
	Color("ff8170"),
	Color("f4f7ee"),
	Color("ffeed4"),
	Color("ceffff"),
	Color("ff6151"),
]
const INK = Color("100f11")
const LOSS = Color("ffe5ad")
const SPENT_PLATE = Color("a36037")
const PLATE_CELLS: int = 4
const RIM: float = 2.0
const CASE = Color("9c7647")
const DARK = Color("151a20")

@export_range(0.0, 1.0, 0.01) var linger: float = 0.225
@export_range(0.5, 8.0, 0.1) var settle: float = 2.7

var kind: Kind
var ratio: float = -1.0
var tail: float
var _hold: float
var _pulse: float
var _divisions: int
var _recover: bool


static func emblem(canvas: Control, slot: int, at: Vector2, diameter: float, tint: Color) -> void:
	var region: Rect2
	match slot:
		0:
			region = Rect2(40, 4, 568, 628)
		1:
			region = Rect2(640, 49, 580, 579)
		2:
			region = Rect2(23, 642, 588, 588)
		_:
			region = Rect2(637, 661, 593, 550)
	var extent: Vector2 = region.size * (diameter / maxf(region.size.x, region.size.y))
	var k: Vector2 = MEDALS.get_size() / Vector2(1254.0, 1254.0)
	canvas.draw_texture_rect_region(
			MEDALS,
			Rect2(at - extent * 0.5, extent),
			Rect2(region.position * k, region.size * k),
			tint
	)


## The break overlay follows the exact same joints as the painted track.
static func plate_joint(width: float, index: int) -> float:
	return roundf(RIM + (width - RIM * 2.0) * float(index) / PLATE_CELLS)


func _process(delta: float) -> void:
	# Keep the tail and the loss caption together through a slow kill.
	if kind in [Kind.LIFE, Kind.PLATE, Kind.BOSS]:
		delta /= maxf(Engine.time_scale, 0.001)
	_pulse = maxf(0.0, _pulse - delta)
	if _hold > 0.0:
		_hold -= delta
	else:
		tail = move_toward(tail, ratio, delta * settle)
	if _pulse <= 0.0 and tail <= ratio:
		set_process(false)
	queue_redraw()


func configure(role: Kind) -> void:
	kind = role
	_divisions = [4, PLATE_CELLS, 0, 5, 10][kind]
	reset()


func reset() -> void:
	ratio = -1.0
	tail = 0.0
	_hold = 0.0
	_pulse = 0.0
	_recover = false
	set_process(false)
	queue_redraw()


func sample(current: float, quiet: bool = false) -> void:
	current = clampf(current, 0.0, 1.0)
	if quiet:
		if current != ratio or _pulse > 0.0 or tail != ratio:
			reset()
		else:
			return
	if current == ratio:
		return
	var initial: bool = ratio < 0.0 or kind == Kind.ROUTE
	if initial or current > ratio:
		tail = current
		_hold = 0.0
		if not initial:
			_recover = true
			_pulse = 0.34
	else:
		# Keep the latest bite intact and, at most, half a notch from the
		# previous one. A long burst must never leave a full amber gauge.
		_hold = linger
		tail = maxf(tail, ratio)
		if kind == Kind.PLATE and current <= 0.0:
			# A break must expose empty cells beneath the fracture immediately.
			tail = 0.0
			_hold = 0.0
		elif kind == Kind.BOSS:
			tail = minf(tail, ratio + 0.05)
			if current <= 0.0:
				tail = ratio
				_hold = minf(0.065, linger)
		_recover = false
		_pulse = 0.23
	ratio = current
	set_process(_pulse > 0.0 or tail > ratio)
	queue_redraw()


func _draw() -> void:
	if ratio < 0.0 or size.x < 12.0 or size.y < 5.0:
		return
	var thick: bool = kind in [Kind.LIFE, Kind.PLATE, Kind.BOSS]
	var pad: float = RIM if thick else 1.0
	var band := Rect2(Vector2.ZERO, size)
	var well: Rect2 = band.grow(-pad)
	var line: float = well.position.x + well.size.x * ratio
	var filled := Rect2(well.position, Vector2(well.size.x * ratio, well.size.y))
	var flash: float = smoothstep(0.0, 0.34 if _recover else 0.23, _pulse)
	var light: Color = SHINE[kind]
	var metal: Color = CASE if kind != Kind.PLATE else Color("78878e")
	draw_rect(band, metal.lerp(LOSS, 0.46 * flash) if thick else DARK)
	draw_rect(well, Color("2c1a1a") if kind in [Kind.LIFE, Kind.BOSS] else Color("1c2a32"))
	if tail > ratio:
		var spent: Color = SPENT_PLATE if kind == Kind.PLATE else LOSS
		draw_rect(Rect2(line, pad, well.size.x * (tail - ratio), well.size.y), spent)
	if filled.size.x > 0.01:
		var base: Color = KINDS[kind].lerp(light, flash * (0.67 if _recover else 0.25))
		draw_rect(filled, base)
		if thick:
			draw_rect(Rect2(pad, pad, filled.size.x, 2.0), light)
			draw_rect(Rect2(pad, well.end.y - 2.5, filled.size.x, 2.5), base.darkened(0.42))
			draw_rect(Rect2(pad, pad + 2, filled.size.x, well.size.y * 0.24), Color(light, 0.29))
			_glaze(filled, flash)
	if _divisions > 1:
		for i in range(1, _divisions):
			if kind == Kind.PLATE:
				var x: float = plate_joint(size.x, i)
				draw_rect(Rect2(x - 2.0, 0, 4.0, size.y), INK)
				draw_rect(Rect2(x + 2.0, 2, 1.0, well.size.y), metal)
			else:
				var x: float = roundf(pad + float(i) * well.size.x / _divisions)
				var tick: float = well.size.y * 0.48 if kind == Kind.LIFE else well.size.y
				draw_rect(Rect2(x - 1.1, pad, 2.2, tick), Color(INK, 0.92))
				if kind == Kind.BOSS and i == 5:
					draw_rect(Rect2(x - 2.1, 0, 4.2, size.y), CASE)
	if ratio > 0.0 and ratio < 1.0 and (thick or flash > 0.0):
		var glint: float = minf(2.5, filled.size.x)
		draw_rect(Rect2(line - glint, pad, glint, well.size.y), Color(light, 0.92))


## Cut the painted strip at the live liquid edge. Both widths carry the
## same fraction, keeping the highlights fixed to the housing. Each row
## has an inset to keep the adjacent enamel out of the phone mip levels.
func _glaze(filled: Rect2, flash: float) -> void:
	var atlas: Vector2 = GLASS.get_size()
	var row: int = 1 if kind == Kind.PLATE else (2 if kind == Kind.BOSS else 0)
	var strip: float = atlas.y / 3.0
	var from: float = (row + 0.066) * strip
	var source := Rect2(0.0, from, atlas.x * ratio, strip * 0.842)
	var strength: float = 0.55 if kind == Kind.BOSS else 0.61
	var coat := Color(1.0, 1.0, 1.0, strength * (1.0 - flash * 0.59))
	draw_texture_rect_region(GLASS, filled, source, coat)
