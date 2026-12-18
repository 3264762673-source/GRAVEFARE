extends SceneTree
## Generate the V2 hall meshes (V2-HALLFIX) into res://assets/v2_hall/meshes/.
##   engine-cli check run --project <game> --script <game>/game/v2/level/modules/build_v2_meshes.gd --headless
## v2_vault_bay: one 3 x 3 m ribbed cloister-vault bay: four webs rising from the cell edges
## (y = 0, the 3.6 m wall top) to a crown RISE above, plus diagonal and edge ribs. Surface 0 = web,
## surface 1 = ribs; both use world-triplanar stone materials, so UVs are planar XZ only.
## v2_chandelier / v2_candelabrum / v2_candle_cluster: iron + wax + flame surfaces per mesh.
## v2_wall_window / v2_wall_blind: one 3 m x 3.6 m Gothic wall bay (front -Z like the classic wall
## modules, origin at the bottom centre of the face): ashlar field, base plinth, string course,
## half pilasters at both edges and a pointed-arch opening recessed WINDOW_DEPTH into the wall;
## the window variant closes it with stained glass, the blind variant with stone.
## D54-HALL: v2_wall_window_tall / v2_wall_blind_tall are the same bay at the raised hall storey
## (TALL_HEIGHT = 1.5 x 3.6 m) with the opening lifted and enlarged (upper window band), and
## v2_wall_upper is a 3 x 1.8 m ashlar band with the top string course that tops a 3.6 m face
## (relay racks, low corridor / alcove mouths) up to the raised storey. Wall stone is world
## triplanar, so the ashlar courses keep their density on the taller faces.

const OUT := "res://assets/v2_hall/meshes/v2_vault_bay.tres"
const WEB_MAT := "res://assets/v2_hall/materials/v2_vault_stone.tres"
const RIB_MAT := "res://assets/v2_hall/materials/v2_stone_trim.tres"
const IRON_MAT := "res://assets/v2_hall/materials/v2_iron.tres"
const WAX_MAT := "res://assets/v2_hall/materials/v2_wax.tres"
const FLAME_MAT := "res://assets/v2_hall/materials/v2_flame.tres"
const HALF := 1.5
const RISE := 1.1
const STEPS := 12
const EXPONENT := 0.55
const RIB_HALF_WIDTH := 0.07
const RIB_DROP := 0.05
const EDGE_RIB_WIDTH := 0.1
const EDGE_RIB_DROP := 0.06
const EDGE_RIB_HEIGHT := 0.18
const WALL_MAT := "res://assets/v2_hall/materials/v2_ashlar_wall.tres"
const GLASS_MAT := "res://assets/v2_hall/materials/v2_glass.tres"
const WALL_HALF := 1.5
const WALL_HEIGHT := 3.6
const WINDOW_HALF := 0.8
const WINDOW_SILL := 0.9
const WINDOW_SPRING := 2.0
const WINDOW_RADIUS := 1.2
const WINDOW_DEPTH := 0.3
const ARC_STEPS := 10
const PILASTER_WIDTH := 0.22
const PILASTER_DEPTH := 0.14
const TALL_HEIGHT := 5.4
const TALL_SILL := 1.2
const TALL_SPRING := 3.0
const TALL_RADIUS := 1.45
const TALL_HALF := 0.95
const UPPER_HEIGHT := 1.8

## Bay parameters used by _window_outline/_wall_bay (set per variant by _set_bay).
var _bay_height: float = WALL_HEIGHT
var _bay_sill: float = WINDOW_SILL
var _bay_spring: float = WINDOW_SPRING
var _bay_radius: float = WINDOW_RADIUS
var _bay_half: float = WINDOW_HALF


func _set_bay(height: float, sill: float, spring: float, radius: float, half: float) -> void:
	_bay_height = height
	_bay_sill = sill
	_bay_spring = spring
	_bay_radius = radius
	_bay_half = half


func _initialize() -> void:
	_run.call_deferred()


func _q(t: float) -> float:
	return pow(maxf(1.0 - absf(t) / HALF, 0.0), EXPONENT)


func _dq(t: float) -> float:
	var x := minf(absf(t), HALF * 0.995)
	return -EXPONENT / HALF * pow(1.0 - x / HALF, EXPONENT - 1.0)


## Triangle with vertex normals; winding is flipped when needed so the front face looks along
## `facing` (Godot front faces are clockwise as seen by the viewer).
func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, na: Vector3, nb: Vector3, nc: Vector3, facing: Vector3) -> void:
	if (b - a).cross(c - a).dot(facing) > 0.0:
		var t := b
		b = c
		c = t
		var tn := nb
		nb = nc
		nc = tn
	for pair in [[a, na], [b, nb], [c, nc]]:
		var p: Vector3 = pair[0]
		st.set_normal(pair[1])
		st.set_uv(Vector2(p.x, p.z) / 1.5)
		st.add_vertex(p)


func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, n: Vector3) -> void:
	_tri(st, a, b, c, n, n, n, n)
	_tri(st, a, c, d, n, n, n, n)


## Closed cylinder (sides + top cap) standing on `base`.
func _cyl(st: SurfaceTool, base: Vector3, radius: float, height: float, segments: int) -> void:
	var top := base + Vector3.UP * height
	for i in segments:
		var a0 := TAU * i / segments
		var a1 := TAU * (i + 1) / segments
		var d0 := Vector3(cos(a0), 0, sin(a0))
		var d1 := Vector3(cos(a1), 0, sin(a1))
		var n := (d0 + d1).normalized()
		_tri(st, base + d0 * radius, top + d0 * radius, top + d1 * radius, d0, d0, d1, n)
		_tri(st, base + d0 * radius, top + d1 * radius, base + d1 * radius, d0, d1, d1, n)
		_tri(st, top, top + d0 * radius, top + d1 * radius, Vector3.UP, Vector3.UP, Vector3.UP, Vector3.UP)


## Horizontal iron bar between two points (square section).
func _bar(st: SurfaceTool, a: Vector3, b: Vector3, half: float) -> void:
	var dir := (b - a).normalized()
	var side := dir.cross(Vector3.UP)
	if side.length() < 0.01:
		side = Vector3.RIGHT
	side = side.normalized() * half
	var up := side.cross(dir).normalized() * half
	var corners := [side + up, -side + up, -side - up, side - up]
	for i in 4:
		var c0: Vector3 = corners[i]
		var c1: Vector3 = corners[(i + 1) % 4]
		_quad(st, a + c0, b + c0, b + c1, a + c1, (c0 + c1).normalized())


## Flame: a six-sided double cone; UV v runs 1 (base) -> 0 (tip) for the flame gradient.
func _flame(st: SurfaceTool, base: Vector3, radius: float, height: float) -> void:
	var mid := base + Vector3.UP * height * 0.3
	var tip := base + Vector3.UP * height
	for i in 6:
		var a0 := TAU * i / 6.0
		var a1 := TAU * (i + 1) / 6.0
		var p0 := mid + Vector3(cos(a0), 0, sin(a0)) * radius
		var p1 := mid + Vector3(cos(a1), 0, sin(a1)) * radius
		for tri in [[tip, p0, p1, 0.0], [base, p1, p0, 1.0]]:
			var pts: Array = [tri[0], tri[1], tri[2]]
			var facing: Vector3 = ((tri[1] + tri[2]) * 0.5 - mid).normalized()
			if (pts[1] - pts[0]).cross(pts[2] - pts[0]).dot(facing) > 0.0:
				pts = [pts[0], pts[2], pts[1]]
			for p in pts:
				st.set_normal(((p as Vector3) - mid + Vector3.UP * 0.001).normalized())
				st.set_uv(Vector2(0.5, float(tri[3]) if p == pts[0] else 0.55))
				st.add_vertex(p)


func _candles(wax: SurfaceTool, fire: SurfaceTool, centre: Vector3, ring: float, count: int, height: float) -> void:
	for i in count:
		var p := centre + Vector3(cos(TAU * i / count), 0, sin(TAU * i / count)) * ring
		var h := height * (0.8 + 0.4 * fposmod(sin(i * 12.9898) * 43758.5, 1.0))
		_cyl(wax, p, 0.024, h, 8)
		_flame(fire, p + Vector3.UP * (h + 0.005), 0.018, 0.075)


func _save_props(iron: SurfaceTool, wax: SurfaceTool, fire: SurfaceTool, path: String) -> bool:
	var mesh := ArrayMesh.new()
	var mats := [IRON_MAT, WAX_MAT, FLAME_MAT]
	var tools := [iron, wax, fire]
	for i in 3:
		var st: SurfaceTool = tools[i]
		st.generate_tangents()
		st.commit(mesh)
		mesh.surface_set_material(i, load(mats[i]))
	return ResourceSaver.save(mesh, path) == OK


func _begin() -> SurfaceTool:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	return st


## Opening outline (counter-clockwise from the sill's left corner, XY metres on the face plane).
func _window_outline() -> PackedVector2Array:
	var pts := PackedVector2Array()
	pts.append(Vector2(-_bay_half, _bay_sill))
	pts.append(Vector2(_bay_half, _bay_sill))
	var off := _bay_radius - _bay_half
	var apex_angle := acos(off / _bay_radius)
	# Right arc: centred at (-off, spring), from angle 0 up to the apex.
	for i in ARC_STEPS + 1:
		var a := apex_angle * float(i) / ARC_STEPS
		pts.append(Vector2(-off + cos(a) * _bay_radius, _bay_spring + sin(a) * _bay_radius))
	# Left arc: centred at (off, spring), from the apex down to angle PI (skip the shared apex).
	for i in range(1, ARC_STEPS + 1):
		var a := PI - apex_angle * (1.0 - float(i) / ARC_STEPS)
		pts.append(Vector2(off + cos(a) * _bay_radius, _bay_spring + sin(a) * _bay_radius))
	return pts


func _flat_polygon(st: SurfaceTool, poly: PackedVector2Array, z: float, facing: Vector3, uv_box: Rect2) -> void:
	var idx := Geometry2D.triangulate_polygon(poly)
	for t in range(0, idx.size(), 3):
		var a := poly[idx[t]]
		var b := poly[idx[t + 1]]
		var c := poly[idx[t + 2]]
		var pa := Vector3(a.x, a.y, z)
		var pb := Vector3(b.x, b.y, z)
		var pc := Vector3(c.x, c.y, z)
		if (pb - pa).cross(pc - pa).dot(facing) > 0.0:
			var tmp := pb
			pb = pc
			pc = tmp
		for p in [pa, pb, pc]:
			var q: Vector3 = p
			st.set_normal(facing)
			st.set_uv(Vector2((q.x - uv_box.position.x) / uv_box.size.x, 1.0 - (q.y - uv_box.position.y) / uv_box.size.y))
			st.add_vertex(q)


func _box_faces(st: SurfaceTool, lo: Vector3, hi: Vector3, faces: String) -> void:
	# faces: any of "f" (front -Z), "t" (top), "b" (bottom), "l" (-X side), "r" (+X side)
	if faces.contains("f"):
		_quad(st, Vector3(lo.x, lo.y, lo.z), Vector3(hi.x, lo.y, lo.z), Vector3(hi.x, hi.y, lo.z), Vector3(lo.x, hi.y, lo.z), Vector3.FORWARD)
	if faces.contains("t"):
		_quad(st, Vector3(lo.x, hi.y, lo.z), Vector3(hi.x, hi.y, lo.z), Vector3(hi.x, hi.y, hi.z), Vector3(lo.x, hi.y, hi.z), Vector3.UP)
	if faces.contains("b"):
		_quad(st, Vector3(lo.x, lo.y, lo.z), Vector3(hi.x, lo.y, lo.z), Vector3(hi.x, lo.y, hi.z), Vector3(lo.x, lo.y, hi.z), Vector3.DOWN)
	if faces.contains("l"):
		_quad(st, Vector3(lo.x, lo.y, lo.z), Vector3(lo.x, hi.y, lo.z), Vector3(lo.x, hi.y, hi.z), Vector3(lo.x, lo.y, hi.z), Vector3.LEFT)
	if faces.contains("r"):
		_quad(st, Vector3(hi.x, lo.y, lo.z), Vector3(hi.x, hi.y, lo.z), Vector3(hi.x, hi.y, hi.z), Vector3(hi.x, lo.y, hi.z), Vector3.RIGHT)


func _wall_bay(with_glass: bool, path: String) -> bool:
	var wall := _begin()
	var trim := _begin()
	var glass := _begin()
	var outline := _window_outline()
	var apex := outline[ARC_STEPS + 2]
	# Face: left and right halves around the opening, each a simple polygon.
	var right_half := PackedVector2Array([Vector2(0, 0), Vector2(WALL_HALF, 0), Vector2(WALL_HALF, _bay_height), Vector2(0, _bay_height), apex])
	for i in range(ARC_STEPS + 1, 0, -1):
		right_half.append(outline[i])
	right_half.append(Vector2(0, _bay_sill))
	var left_half := PackedVector2Array()
	for p in right_half:
		left_half.append(Vector2(-p.x, p.y))
	var face_box := Rect2(-WALL_HALF, 0, WALL_HALF * 2, _bay_height)
	_flat_polygon(wall, right_half, 0.0, Vector3.FORWARD, face_box)
	_flat_polygon(wall, left_half, 0.0, Vector3.FORWARD, face_box)
	# Jambs, sill and arch soffit (dressed trim stone), normals toward the opening centre.
	for i in outline.size():
		var a := outline[i]
		var b := outline[(i + 1) % outline.size()]
		var mid := (a + b) * 0.5
		var edge := (b - a).normalized()
		var n2 := Vector2(-edge.y, edge.x)
		if n2.dot(Vector2(0, (_bay_sill + apex.y) * 0.5) - mid) < 0.0:
			n2 = -n2
		var n := Vector3(n2.x, n2.y, 0)
		_quad(trim, Vector3(a.x, a.y, 0), Vector3(b.x, b.y, 0), Vector3(b.x, b.y, WINDOW_DEPTH), Vector3(a.x, a.y, WINDOW_DEPTH), n)
	var window_box := Rect2(-_bay_half, _bay_sill, _bay_half * 2, apex.y - _bay_sill)
	_flat_polygon(glass if with_glass else wall, outline, WINDOW_DEPTH, Vector3.FORWARD, window_box)
	# Projecting sill ledge under the opening.
	_box_faces(trim, Vector3(-_bay_half - 0.08, _bay_sill - 0.1, -0.08), Vector3(_bay_half + 0.08, _bay_sill, 0), "ftblr")
	# Base plinth and string course between the pilasters.
	var inner := WALL_HALF - PILASTER_WIDTH
	_box_faces(trim, Vector3(-inner, 0, -0.07), Vector3(inner, 0.35, 0), "ft")
	_box_faces(trim, Vector3(-inner, _bay_height - 0.32, -0.09), Vector3(inner, _bay_height - 0.18, 0), "ftb")
	# Half pilasters at both edges (the neighbouring bay supplies the other half).
	# Both sides and the top are closed so outer (pier) corners show no open slit.
	_box_faces(trim, Vector3(-WALL_HALF, 0, -PILASTER_DEPTH), Vector3(-inner, _bay_height, 0), "flrt")
	_box_faces(trim, Vector3(inner, 0, -PILASTER_DEPTH), Vector3(WALL_HALF, _bay_height, 0), "flrt")
	var mesh := ArrayMesh.new()
	var parts := [[wall, WALL_MAT], [trim, RIB_MAT]]
	if with_glass:
		parts.append([glass, GLASS_MAT])
	for i in parts.size():
		var st: SurfaceTool = parts[i][0]
		st.generate_tangents()
		st.commit(mesh)
		mesh.surface_set_material(i, load(parts[i][1]))
	return ResourceSaver.save(mesh, path) == OK


## D54-HALL: 3 x UPPER_HEIGHT ashlar band (front -Z, origin at its bottom centre) that tops a
## 3.6 m face up to TALL_HEIGHT: ashlar field, the raised top string course and half pilasters.
func _wall_upper(path: String) -> bool:
	var wall := _begin()
	var trim := _begin()
	_box_faces(wall, Vector3(-WALL_HALF, 0, 0), Vector3(WALL_HALF, UPPER_HEIGHT, 0), "f")
	# Back face (seen from a low corridor looking out into the raised hall).
	_quad(wall, Vector3(-WALL_HALF, 0, 0.02), Vector3(WALL_HALF, 0, 0.02), Vector3(WALL_HALF, UPPER_HEIGHT, 0.02), Vector3(-WALL_HALF, UPPER_HEIGHT, 0.02), Vector3.BACK)
	var inner := WALL_HALF - PILASTER_WIDTH
	_box_faces(trim, Vector3(-inner, UPPER_HEIGHT - 0.32, -0.09), Vector3(inner, UPPER_HEIGHT - 0.18, 0), "ftb")
	_box_faces(trim, Vector3(-inner, 0, -0.05), Vector3(inner, 0.08, 0), "ftb")
	_box_faces(trim, Vector3(-WALL_HALF, 0, -PILASTER_DEPTH), Vector3(-inner, UPPER_HEIGHT, 0), "flrt")
	_box_faces(trim, Vector3(inner, 0, -PILASTER_DEPTH), Vector3(WALL_HALF, UPPER_HEIGHT, 0), "flrt")
	var mesh := ArrayMesh.new()
	var parts := [[wall, WALL_MAT], [trim, RIB_MAT]]
	for i in parts.size():
		var st: SurfaceTool = parts[i][0]
		st.generate_tangents()
		st.commit(mesh)
		mesh.surface_set_material(i, load(parts[i][1]))
	return ResourceSaver.save(mesh, path) == OK


## Floor cluster of five candles of mixed height (placed at pillar bases).
func _candle_cluster() -> bool:
	var iron := _begin()
	var wax := _begin()
	var fire := _begin()
	_cyl(iron, Vector3.ZERO, 0.24, 0.02, 12)
	var spots := [Vector3(0, 0, 0), Vector3(0.12, 0, 0.06), Vector3(-0.11, 0, 0.08), Vector3(0.05, 0, -0.13), Vector3(-0.08, 0, -0.1)]
	var heights := [0.42, 0.26, 0.31, 0.18, 0.22]
	for i in spots.size():
		var p: Vector3 = spots[i] + Vector3.UP * 0.02
		var h: float = heights[i]
		_cyl(wax, p, 0.035 if i == 0 else 0.028, h, 8)
		_flame(fire, p + Vector3.UP * (h + 0.005), 0.02, 0.08)
	return _save_props(iron, wax, fire, "res://assets/v2_hall/meshes/v2_candle_cluster.tres")


## Hanging iron ring with six candles; origin = ceiling attach point (3.6 m), crown chain above.
func _chandelier() -> bool:
	var iron := _begin()
	var wax := _begin()
	var fire := _begin()
	var ring_y := -0.85
	_bar(iron, Vector3(0, RISE, 0), Vector3(0, ring_y + 0.1, 0), 0.015)
	var r := 0.42
	for i in 16:
		var a0 := TAU * i / 16.0
		var a1 := TAU * (i + 1) / 16.0
		_bar(iron, Vector3(cos(a0) * r, ring_y, sin(a0) * r), Vector3(cos(a1) * r, ring_y, sin(a1) * r), 0.02)
	for i in 3:
		var a := TAU * i / 3.0
		_bar(iron, Vector3(0, ring_y + 0.1, 0), Vector3(cos(a) * r, ring_y, sin(a) * r), 0.012)
	_candles(wax, fire, Vector3(0, ring_y + 0.02, 0), r, 6, 0.13)
	return _save_props(iron, wax, fire, "res://assets/v2_hall/meshes/v2_chandelier.tres")


## Floor candelabrum: base, shaft, drip tray and five candles (flames at about 1.7 m).
func _candelabrum() -> bool:
	var iron := _begin()
	var wax := _begin()
	var fire := _begin()
	_cyl(iron, Vector3.ZERO, 0.2, 0.05, 12)
	_cyl(iron, Vector3(0, 0.05, 0), 0.07, 0.12, 10)
	_cyl(iron, Vector3(0, 0.17, 0), 0.03, 1.33, 8)
	_cyl(iron, Vector3(0, 1.5, 0), 0.26, 0.03, 16)
	_candles(wax, fire, Vector3(0, 1.53, 0), 0.17, 4, 0.16)
	_cyl(wax, Vector3(0, 1.53, 0), 0.03, 0.24, 8)
	_flame(fire, Vector3(0, 1.775, 0), 0.022, 0.09)
	return _save_props(iron, wax, fire, "res://assets/v2_hall/meshes/v2_candelabrum.tres")


func _run() -> void:
	var web := SurfaceTool.new()
	web.begin(Mesh.PRIMITIVE_TRIANGLES)
	var ribs := SurfaceTool.new()
	ribs.begin(Mesh.PRIMITIVE_TRIANGLES)
	for side in 4:
		var e := Vector3(1, 0, 0).rotated(Vector3.UP, side * PI * 0.5)
		var l := Vector3(0, 0, 1).rotated(Vector3.UP, side * PI * 0.5)
		for i in STEPS:
			var d0 := HALF * float(i) / STEPS
			var d1 := HALF * float(i + 1) / STEPS
			var y0 := RISE * _q(d0)
			var y1 := RISE * _q(d1)
			var n0 := (e * RISE * _dq(d0) - Vector3.UP).normalized()
			var n1 := (e * RISE * _dq(d1) - Vector3.UP).normalized()
			var a := e * d0 - l * d0 + Vector3.UP * y0
			var b := e * d0 + l * d0 + Vector3.UP * y0
			var c := e * d1 + l * d1 + Vector3.UP * y1
			var dd := e * d1 - l * d1 + Vector3.UP * y1
			var mid := (n0 + n1).normalized()
			if i > 0:
				_tri(web, a, b, c, n0, n0, n1, mid)
			_tri(web, a, c, dd, n0, n1, n1, mid)
		# Diagonal rib from this edge's left corner to the crown (a strip under the crease).
		var diag := (e + l).normalized()
		var perp := Vector3(-diag.z, 0, diag.x)
		for i in STEPS:
			var s0 := HALF * float(i) / STEPS
			var s1 := HALF * float(i + 1) / STEPS
			var p0 := (e + l) * s0 + Vector3.UP * (RISE * _q(s0) - RIB_DROP)
			var p1 := (e + l) * s1 + Vector3.UP * (RISE * _q(s1) - RIB_DROP)
			_quad(ribs, p0 - perp * RIB_HALF_WIDTH, p0 + perp * RIB_HALF_WIDTH, p1 + perp * RIB_HALF_WIDTH, p1 - perp * RIB_HALF_WIDTH, Vector3.DOWN)
			for sgn in [-1.0, 1.0]:
				var o: Vector3 = perp * RIB_HALF_WIDTH * sgn
				_quad(ribs, p0 + o, p1 + o, p1 + o + Vector3.UP * RIB_DROP * 1.6, p0 + o + Vector3.UP * RIB_DROP * 1.6, (perp * sgn).normalized())
		# Edge (transverse/wall) rib: half of a 0.2 m rib along this bay edge; the neighbour bay
		# supplies the other half.
		var outer := e * HALF
		var inner := e * (HALF - EDGE_RIB_WIDTH)
		var down := Vector3.UP * -EDGE_RIB_DROP
		_quad(ribs, outer - l * HALF + down, outer + l * HALF + down, inner + l * HALF + down, inner - l * HALF + down, Vector3.DOWN)
		var up := Vector3.UP * EDGE_RIB_HEIGHT
		_quad(ribs, inner - l * HALF + down, inner + l * HALF + down, inner + l * HALF + up, inner - l * HALF + up, -e)
	web.generate_tangents()
	ribs.generate_tangents()
	var mesh := web.commit()
	ribs.commit(mesh)
	mesh.surface_set_material(0, load(WEB_MAT))
	mesh.surface_set_material(1, load(RIB_MAT))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT.get_base_dir()))
	var err := ResourceSaver.save(mesh, OUT)
	var props_ok := _chandelier() and _candelabrum() and _candle_cluster()
	props_ok = props_ok and _wall_bay(true, "res://assets/v2_hall/meshes/v2_wall_window.tres")
	props_ok = props_ok and _wall_bay(false, "res://assets/v2_hall/meshes/v2_wall_blind.tres")
	_set_bay(TALL_HEIGHT, TALL_SILL, TALL_SPRING, TALL_RADIUS, TALL_HALF)
	props_ok = props_ok and _wall_bay(true, "res://assets/v2_hall/meshes/v2_wall_window_tall.tres")
	props_ok = props_ok and _wall_bay(false, "res://assets/v2_hall/meshes/v2_wall_blind_tall.tres")
	_set_bay(WALL_HEIGHT, WINDOW_SILL, WINDOW_SPRING, WINDOW_RADIUS, WINDOW_HALF)
	props_ok = props_ok and _wall_upper("res://assets/v2_hall/meshes/v2_wall_upper.tres")
	print("V2_MESHES_RESULT ok=%s surfaces=%d aabb=%s" % [err == OK and props_ok, mesh.get_surface_count(), mesh.get_aabb()])
	quit()
