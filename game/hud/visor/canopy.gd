extends Control
## The inside edge of Seven's faceplate. A pair of mirrored, open cut
## profiles surrounds a completely clear central sight. Cache the geometry
## on the canvas, without a scene texture, full-screen pass or second copy.

const GASKET := Color("060c17")
const SLATE := Color("182936")
const STEEL := Color("496271")
const GLINT := Color("bce8ef")
const LENS := Color("67d7f8")

@export_range(0.0, 1.0, 0.01) var glass_density := 0.19
@export_range(0.0, 1.0, 0.01) var shell_density := 0.46
var _panel := Vector2.ZERO
var _map_rect := Rect2()
var _map: Control
@onready var _hud: Control = $"../.."
@onready var _hull: Control = $"../Hull"


func _ready() -> void:
	resized.connect(queue_redraw)
	if get_parent().cinematic:
		return
	CombatEvents.level_started.connect(_bind_map.unbind(2))
	_bind_map()


# The visor survives level changes. Watch only the active level's map.
# No map script needs to know about the visor or its reload state.
func _bind_map() -> void:
	var level: Node = _hud.objective.level if is_instance_valid(_hud.objective) else null
	var next: Control = level.get_node_or_null(^"Orders/HudLayer/Minimap") if is_instance_valid(level) else null
	if is_instance_valid(_map) and _map != next:
		_map.item_rect_changed.disconnect(_sync_map)
		_map.visibility_changed.disconnect(_sync_map)
		_map.tree_exited.disconnect(_sync_map)
	if next != null and _map != next:
		next.item_rect_changed.connect(_sync_map)
		next.visibility_changed.connect(_sync_map)
		next.tree_exited.connect(_sync_map)
	_map = next
	_sync_map()


func _sync_map() -> void:
	var area := Rect2()
	if is_instance_valid(_map) and _map.is_inside_tree() and _map.is_visible_in_tree():
		area = _map.get_global_rect()
	if _map_rect != area:
		_map_rect = area
		queue_redraw()


func _panel_face(points: PackedVector2Array, upper: Color, lower: Color) -> void:
	var colors := PackedColorArray()
	var top := INF
	var bottom := -INF
	for p: Vector2 in points:
		top = minf(p.y, top)
		bottom = maxf(p.y, bottom)
	for p: Vector2 in points:
		colors.append(upper.lerp(lower, smoothstep(top, bottom, p.y)))
	draw_polygon(points, colors)


func _strip(a: PackedVector2Array, b: PackedVector2Array, outside: Color, inside: Color) -> void:
	var band := PackedVector2Array()
	var colors := PackedColorArray()
	for p: Vector2 in a:
		band.append(p)
		colors.append(outside)
	for i in range(b.size() - 1, -1, -1):
		band.append(b[i])
		colors.append(inside)
	draw_polygon(band, colors)


func _rim(profile: PackedVector2Array, power: float, weight: float = 1.0) -> void:
	draw_polyline(profile, Color(GASKET, power * 0.62), 4.0 * weight, true)
	draw_polyline(profile, Color(GLINT, power), 1.42 * weight, true)


func _draw() -> void:
	if size.x < 360 or size.y < 220:
		return
	var scale_factor := clampf(minf(size.y / 720.0, size.x / 1240.0), 0.58, 1.35)
	var k := Vector2(scale_factor, size.y / 720.0)
	_panel = size / k
	for mirror in 2:
		var flip := 1.0 if mirror == 0 else -1.0
		draw_set_transform(Vector2(0 if mirror == 0 else size.x, 0), 0, Vector2(k.x * flip, k.y))
		if mirror == 0 or not _map_rect.has_area():
			_brow()
		if mirror == 1:
			_hinge()
		_chin()
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	if is_instance_valid(_hull) and _hull._radius > 0.0:
		_instrument_seal()
	if _map_rect.has_area():
		_map_seal()


func _brow() -> void:
	var mid := _panel.x * 0.5
	var run := mid * 0.55
	var a := shell_density
	var b := glass_density
	var outer := PackedVector2Array([Vector2(-8, 203), Vector2(-8, -8), Vector2(mid + 1, -8)])
	var sill := PackedVector2Array([Vector2(-8, 203), Vector2(21, 111), Vector2(74, 47),
			Vector2(135, 36), Vector2(run - 42, 25), Vector2(run, 9),
			Vector2(mid * 0.87, 4), Vector2(mid + 1, 4)])
	var seal := PackedVector2Array([Vector2(-8, 234), Vector2(29, 114), Vector2(81, 55),
			Vector2(141, 43), Vector2(run - 39, 32), Vector2(run + 2, 14),
			Vector2(mid * 0.87, 8), Vector2(mid + 1, 8)])
	var gleam := PackedVector2Array([Vector2(-8, 282), Vector2(42, 120), Vector2(95, 67),
			Vector2(168, 55), Vector2(run - 30, 43), Vector2(run + 20, 22),
			Vector2(mid * 0.87, 10), Vector2(mid + 1, 10)])
	outer[0] = Vector2(-12, 208)
	_strip(outer, sill, Color(GASKET, minf(1.0, a * 1.45)), Color(SLATE, a))
	_strip(sill, seal, Color(GASKET, a), Color(STEEL, b))
	_strip(seal, gleam, Color(LENS, b * 0.74), Color(LENS, 0.0))
	_rim(seal.slice(1, 6), 0.46)
	_panel_face(PackedVector2Array([Vector2(-5, -4), Vector2(170, -4), Vector2(143, 13),
			Vector2(70, 32), Vector2(13, 90), Vector2(-5, 89)]),
			Color(STEEL, 0.4), Color(GASKET, 0.45))
	# A recess in the brow, with light along the glass-facing lip only.
	var brace := PackedVector2Array([Vector2(-2, 50), Vector2(38, 8), Vector2(91, 3),
			Vector2(73, 16), Vector2(41, 24), Vector2(-2, 71)])
	draw_colored_polygon(brace, Color(GASKET, 0.64))
	draw_line(Vector2(4, 68), Vector2(42, 26), Color(STEEL, 0.84), 3.0, true)
	draw_line(Vector2(37, 105), Vector2(73, 64), Color(LENS, 0.24), 7.0, true)
	draw_line(Vector2(37, 105), Vector2(73, 64), Color(GLINT, 0.72), 2.2, true)
	var lip := PackedVector2Array([Vector2(108, 39), Vector2(run - 50, 24), Vector2(run - 13, 10)])
	draw_polyline(lip, Color(GASKET, 0.66), 5.5, true)
	draw_line(Vector2(166, 34), Vector2(run - 50, 25), Color(LENS, 0.57), 2.2, true)


func _hinge() -> void:
	var a := shell_density
	var b := glass_density
	var seam := PackedVector2Array([Vector2(-6, 140), Vector2(9, 163), Vector2(18, 231),
			Vector2(13, 279), Vector2(13, 444), Vector2(26, 492), Vector2(18, 555), Vector2(-6, 590)])
	var inside := PackedVector2Array([Vector2(-2, 109), Vector2(24, 163), Vector2(34, 231),
			Vector2(28, 286), Vector2(28, 438), Vector2(39, 493), Vector2(30, 561), Vector2(-2, 607)])
	_panel_face(seam, Color(SLATE, a), Color(GASKET, a))
	_strip(seam, inside, Color(STEEL, b), Color(LENS, 0.0))
	_rim(seam.slice(1, 7), 0.40)
	draw_line(Vector2(5, 303), Vector2(5, 418), Color(GASKET, 0.49), 5.0, true)
	draw_line(Vector2(11, 307), Vector2(11, 411), Color(LENS, 0.48), 1.7, true)
	draw_line(Vector2(19, 472), Vector2(25, 493), Color(GLINT, 0.65), 2.2, true)


func _chin() -> void:
	var mid := _panel.x * 0.5
	var elbow := mid * 0.39
	var under := PackedVector2Array([Vector2(-10, 538), Vector2(-10, 733), Vector2(mid + 1, 733)])
	var chin := PackedVector2Array([Vector2(-5, 538), Vector2(41, 634), Vector2(107, 681),
			Vector2(elbow, 686), Vector2(elbow + 34, 699), Vector2(mid - 92, 712), Vector2(mid + 1, 712)])
	var rim := PackedVector2Array([Vector2(-4, 509), Vector2(46, 628), Vector2(111, 672),
			Vector2(elbow + 2, 679), Vector2(elbow + 36, 694), Vector2(mid - 91, 708), Vector2(mid + 1, 708)])
	var reflection := PackedVector2Array([Vector2(-4, 485), Vector2(62, 612), Vector2(113, 647),
			Vector2(elbow + 16, 662), Vector2(elbow + 55, 687), Vector2(mid - 86, 704), Vector2(mid + 1, 704)])
	_strip(under, chin, Color(GASKET, shell_density * 1.5), Color(SLATE, shell_density * 0.72))
	_strip(chin, rim, Color(GASKET, 0.42), Color(STEEL, 0.24))
	_strip(rim, reflection, Color(LENS, glass_density * 0.84), Color(LENS, 0.0))
	_rim(rim.slice(0, 6), 0.45)
	_panel_face(PackedVector2Array([Vector2(-5, 599), Vector2(44, 659), Vector2(92, 693),
			Vector2(elbow - 24, 702), Vector2(elbow, 723), Vector2(-5, 723)]),
			Color(STEEL, 0.29), Color(GASKET, 0.53))
	draw_line(Vector2(129, 688), Vector2(elbow - 20, 692), Color(LENS, 0.46), 2.5, true)
	draw_line(Vector2(elbow + 42, 701), Vector2(mid - 195, 709), Color(GLINT, 0.48), 1.65, true)
	# Recessed acoustic vents flank the lower seal.
	for i in 4:
		var p := Vector2(57 + i * 13, 708)
		draw_line(p, p + Vector2(11, 14), Color(GASKET, 0.70), 7.0, true)
		draw_line(p + Vector2(4, 0), p + Vector2(14, 13), Color(STEEL, 0.57), 1.8, true)


# Extend the left visor wall to the actual inner rail. The end facets join
# the brow and chin, and both bevels use the same animated glass material.
func _instrument_seal() -> void:
	var rim := PackedVector2Array()
	var inner := PackedVector2Array()
	var edge := PackedVector2Array()
	var side := PackedVector2Array()
	var origin := _hull.position
	for i in 37:
		var t := 1.0 - i / 36.0
		var p: Vector2 = origin + _hull.outline(false, t)
		var q: Vector2 = origin + _hull.outline(true, t)
		rim.append(p + Vector2(16, 0))
		inner.append(p + Vector2(23, 0))
		edge.append(Vector2(maxf(0.0, q.x - 15.0), q.y))
		side.append(Vector2(-3, p.y))
	_strip(side, edge, Color(GASKET, 0.77), Color(STEEL, 0.29))
	_strip(edge, rim, Color(SLATE, 0.68), Color(GASKET, 0.32))
	_strip(rim, inner, Color(LENS, 0.16), Color(STEEL, 0.03))
	_rim(edge, 0.38)
	_rim(rim, 0.38)
	_rim(inner, 0.13, 0.78)
	for top: bool in [true, false]:
		var index := 0 if top else rim.size() - 1
		var p := rim[index]
		var joint := Vector2(43, 118 if top else size.y - 92)
		var lip := PackedVector2Array([p])
		if top:
			lip.append(p + Vector2(-20, -30))
		else:
			# Carry the bevel around both crests before joining the chin.
			var lower: Vector2 = origin + _hull.crest(false)
			lip.append(Vector2(p.x + 2.0, lower.y + 6.0))
			lip.append(Vector2(p.x - 16.0, lower.y + 23.0))
		lip.append(joint)
		var end := lip.duplicate()
		end.insert(0, side[index])
		end.append(Vector2(-3.0, joint.y))
		_panel_face(end, Color(GASKET, 0.46), Color(SLATE, 0.61))
		_rim(lip, 0.50)
		var mark := 0 if top else 1
		draw_line(lip[mark].lerp(lip[mark + 1], 0.25), lip[mark].lerp(lip[mark + 1], 0.85),
				Color(LENS, 0.74), 2.4, true)
	# Shade the numeric baseline with a feathered edge on both sides.
	var mid := size.y * 0.5
	var reach := rim[18].x + 26.0
	for dir: float in [-1.0, 1.0]:
		var core := PackedVector2Array([Vector2(0, mid), Vector2(reach - 22, mid), Vector2(reach, mid)])
		var fade := PackedVector2Array([Vector2(0, mid + dir * 34), Vector2(reach - 22, mid + dir * 32),
				Vector2(reach, mid + dir * 16)])
		_strip(core, fade, Color(GASKET, 0.58), Color(GASKET, 0.0))


# Continue both lips of the brow below the map. On phones the short return
# on the right also leaves a clear recess for the pause control.
func _map_seal() -> void:
	var a := _map_rect.position
	var b := _map_rect.end
	var lead := Vector2(maxf(size.x * 0.5 + 8.0, a.x - 56.0), a.y + 7.0)
	var lip := PackedVector2Array([
		Vector2(size.x * 0.5 - 1, 8), Vector2(lead.x - 26, 10), lead,
		Vector2(a.x - 8, a.y + 23), Vector2(a.x - 8, b.y - 14),
		Vector2(a.x + 14, b.y + 8), Vector2(b.x - 21, b.y + 8),
		Vector2(b.x + 6, b.y - 19)])
	if size.x - b.x > 64.0:
		# Rise along the map's side before crossing over the pause circle.
		lip.append(Vector2(b.x + 6, a.y + 67))
		lip.append(Vector2(b.x + 27, a.y + 46))
		lip.append(Vector2(size.x + 1, a.y + 46))
	else:
		lip.append(Vector2(size.x + 1, b.y - 40))
	var second := PackedVector2Array()
	for i in lip.size():
		var normal := Vector2.DOWN
		if i == 3 or i == 4:
			normal = Vector2(-1, 0.5)
		elif i == 5:
			normal = Vector2(-0.5, 1)
		elif i == 6 or i == 7:
			normal = Vector2(0.7, 1.0)
		elif i == 8:
			normal = Vector2(1.0, 0.5)
		second.append(lip[i] + normal * 5.0)
	var face := lip.duplicate()
	face.append(Vector2(size.x + 1, -2))
	face.append(Vector2(size.x * 0.5 - 1, -2))
	_panel_face(face, Color(GASKET, 0.76), Color(SLATE, 0.46))
	_strip(lip, second, Color(STEEL, 0.42), Color(LENS, 0.04))
	_rim(lip, 0.56)
	_rim(second, 0.20, 0.85)
	draw_line(lip[1], lip[2], Color(LENS, 0.7), 2.0, true)
	draw_line(lip[4], lip[5], Color(GLINT, 0.76), 2.1, true)
	draw_line(lip[6], lip[7], Color(LENS, 0.67), 2.1, true)
