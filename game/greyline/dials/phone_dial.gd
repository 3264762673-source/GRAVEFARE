extends RefCounted
## All Grey Line switch faces, pressed states and ivory inserts are sampled
## from the imported paintings. The labels and cooldown stay independent.

enum Face { STEEL, BRASS, COPPER, CERAMIC, HOT, MUTED, CYAN, ALERT }
enum Glyph {
	TRIGGER = 8, SCOPE, DASH, RELOAD, STRIKE, USE, FINISH, SWING,
	RELAY, PAUSE, SETTINGS, BOOK, EYE, SKIP, SWAP, LOCK
}

const STICK_RIM: float = 1.04
const STICK_CAP: float = 0.4
const INSTRUMENTS: Texture2D = preload("res://assets/client/greyline/controls/instruments.png")
const CHARGE_GLASS := Rect2(46, 25, 550, 558)
const AMBER_GLASS := Rect2(650, 25, 550, 558)
const BEZEL := Rect2(32, 610, 574, 590)
const KNOB := Rect2(637, 616, 571, 585)
const SHELLS: Texture2D = preload("res://assets/client/greyline/controls/call_buttons.png")
const GLYPHS: Texture2D = preload("res://assets/client/greyline/controls/inlays.png")
const EQUIPMENT: Texture2D = preload("res://assets/client/greyline/controls/arsenal.png")
const METAL: Array[int] = [3, 1, 0, 4, 7, 8, 5, 2]
const GLASS: Array[Rect2] = [
	Rect2(37, 57, 265, 269), Rect2(349, 74, 238, 240), Rect2(653, 93, 257, 199),
	Rect2(972, 75, 233, 235), Rect2(56, 355, 235, 270), Rect2(340, 353, 236, 278),
	Rect2(657, 366, 237, 259), Rect2(953, 366, 276, 262), Rect2(79, 652, 178, 287),
	Rect2(374, 692, 185, 212), Rect2(642, 666, 267, 265), Rect2(942, 694, 301, 212),
	Rect2(29, 1006, 273, 173), Rect2(347, 995, 239, 184), Rect2(650, 978, 246, 217),
	Rect2(976, 955, 222, 250),
]
const SLOTS: Dictionary[String, Rect2] = {
	"wpn_rifle": Rect2(50, 39, 525, 163),
	"wpn_rail": Rect2(644, 24, 592, 167),
	"wpn_chainsaw": Rect2(30, 204, 578, 177),
	"wpn_chaingun": Rect2(647, 199, 558, 190),
	"wpn_pistol": Rect2(125, 396, 373, 179),
	"wpn_revolver": Rect2(652, 397, 555, 179),
	"wpn_shotgun": Rect2(46, 578, 546, 170),
	"wpn_dbs": Rect2(676, 579, 518, 163),
	"wpn_axe": Rect2(53, 754, 530, 164),
	"wpn_plasma": Rect2(684, 742, 512, 167),
	"wpn_rocket": Rect2(47, 918, 546, 175),
	"wpn_grenade": Rect2(667, 909, 504, 158),
	"wpn_rivet": Rect2(45, 1105, 531, 138),
}
static var _offers: Dictionary[String, AtlasTexture] = {}


# Art is authored in source pixels. Sample each sheet in its imported space.
static func glyph_region(symbol: int) -> Rect2:
	return _source_rect(GLYPHS, GLASS[symbol - Glyph.TRIGGER])


static func _source_rect(sheet: Texture2D, crop: Rect2) -> Rect2:
	var design := Vector2(1266, 1243) if sheet == GLYPHS else Vector2(1254, 1254)
	var ratio := sheet.get_size() / design
	return Rect2(crop.position * ratio, crop.size * ratio)


static func offer(key: String) -> Texture2D:
	if not _offers.has(key):
		var insert := AtlasTexture.new()
		insert.atlas = EQUIPMENT if SLOTS.has(key) else GLYPHS
		insert.region = _source_rect(insert.atlas, SLOTS.get(key, GLASS[Glyph.SWAP - Glyph.TRIGGER]))
		insert.filter_clip = true
		_offers[key] = insert
	return _offers[key]


static func _disk(cell: int) -> Rect2:
	return Rect2(15 + 416 * (cell % 3), 17 + 416 * floori(cell / 3.0), 390, 390)


static func stamp(target: CanvasItem, index: int, center: Vector2, diameter: float, color: Color) -> void:
	var side: Vector2 = Vector2.ONE * diameter
	var source: Texture2D = SHELLS
	var crop: Rect2
	if index < Glyph.TRIGGER:
		crop = _disk(METAL[index])
	else:
		source = GLYPHS
		crop = GLASS[index - Glyph.TRIGGER]
		side = crop.size * diameter / maxf(crop.size.x, crop.size.y)
	target.draw_texture_rect_region(source, Rect2(center - side * 0.5, side), _source_rect(source, crop), color)


static func response(target: CanvasItem, center: Vector2, radius: float, warm: bool, strength: float) -> void:
	var pressed: Rect2 = _disk(2 if warm else 5)
	target.draw_texture_rect_region(SHELLS, Rect2(center - Vector2.ONE * radius, Vector2.ONE * radius * 2.0), _source_rect(SHELLS, pressed), Color(1, 1, 1, strength))


static func stick(target: CanvasItem, center: Vector2, axis: Vector2, radius: float, active: bool) -> void:
	var reach: float = radius * (STICK_RIM if active else 0.76)
	var face := Rect2(center - Vector2.ONE * reach, Vector2.ONE * reach * 2.0)
	target.draw_texture_rect_region(INSTRUMENTS, face, _source_rect(INSTRUMENTS, BEZEL), Color(1, 1, 1, 0.88 if active else 0.59))
	if active and axis.length() > 0.88:
		target.draw_texture_rect_region(INSTRUMENTS, face, _source_rect(INSTRUMENTS, AMBER_GLASS), Color(1, 1, 1, 0.73))
	var cap: float = radius * (STICK_CAP if active else 0.31)
	var at: Vector2 = center + axis * radius
	var thumb := Rect2(at - Vector2.ONE * cap, Vector2.ONE * cap * 2.0)
	target.draw_texture_rect_region(INSTRUMENTS, thumb, _source_rect(INSTRUMENTS, KNOB), Color(1, 1, 1, 0.97 if active else 0.68))


## Reveal the lit glass clockwise. Every visible pixel comes from the
## painted ring. The sector is only a clip for the remaining cooldown.
static func charge(target: CanvasItem, center: Vector2, radius: float, progress: float) -> void:
	if progress <= 0.001:
		return
	var extent: float = (radius - 4.0) * 1.13
	var texture_size := Vector2(1254, 1254)
	if progress > 0.998:
		var face := Rect2(center - Vector2.ONE * extent, Vector2.ONE * extent * 2.0)
		target.draw_texture_rect_region(INSTRUMENTS, face, _source_rect(INSTRUMENTS, CHARGE_GLASS))
		return
	var steps: int = maxi(2, ceili(progress * 44.0))
	var polygon := PackedVector2Array([center])
	var uv := PackedVector2Array([CHARGE_GLASS.get_center() / texture_size])
	for i in steps + 1:
		var direction: Vector2 = Vector2.UP.rotated(TAU * progress * i / steps)
		polygon.append(center + direction * extent)
		uv.append((CHARGE_GLASS.get_center() + direction * CHARGE_GLASS.size * 0.5) / texture_size)
	target.draw_colored_polygon(polygon, Color.WHITE, uv, INSTRUMENTS)
