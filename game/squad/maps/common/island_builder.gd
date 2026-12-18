extends RefCounted
## Code-built floating-island geometry for hero-squad maps (SQ-VIS; SQ-MAP reuses it).
## Island spec (Dictionary):
##   id: String, center: Vector2 (world XZ), radius: float, height: float (top level, m),
##   wobble: float (outline noise as a fraction of radius), seed: int, bumps: float (top noise, m),
##   droop: float (edge roll-off, m), depth: float (underside depth below the top, m),
##   flat: Array of [Vector2, float] level discs (landings, node circles, pads),
##   plazas: Array of [Vector2, float], paths: Array of [Vector2, Vector2, float width] (paving mask).
## Meshes are in world space with metre UVs: tops use world XZ, cliffs use edge length x drop, so
## materials tile with uv1_scale = 1 / tile size. Front faces follow Godot's clockwise winding.

const RING_SPACING := 1.2
const ARC_SPACING := 1.25
const CLIFF_ROWS := 7


static func radius_at(spec: Dictionary, angle: float) -> float:
	var seed_value: int = int(spec.get("seed", 1))
	var n: float = 0.0
	for k in range(2, 7):
		var phase: float = fposmod(float(seed_value) * 1.618 * float(k) + float(k * k) * 0.77, TAU)
		n += sin(float(k) * angle + phase) / float(k)
	return float(spec["radius"]) * (1.0 + float(spec.get("wobble", 0.08)) * n)


static func contains(spec: Dictionary, p: Vector2, margin: float = 0.0) -> bool:
	var d: Vector2 = p - (spec["center"] as Vector2)
	return d.length() <= radius_at(spec, atan2(d.y, d.x)) - margin


## Point on the outline toward `toward`, moved `inset` metres inward.
static func edge_point(spec: Dictionary, toward: Vector2, inset: float) -> Vector2:
	var c: Vector2 = spec["center"]
	var dir: Vector2 = (toward - c).normalized()
	return c + dir * (radius_at(spec, atan2(dir.y, dir.x)) - inset)


static func height_at(spec: Dictionary, p: Vector2) -> float:
	var c: Vector2 = spec["center"]
	var d: Vector2 = p - c
	var t: float = d.length() / maxf(radius_at(spec, atan2(d.y, d.x)), 0.01)
	var keep: float = 1.0 - flat_factor(spec, p)
	var bumps: float = float(spec.get("bumps", 0.5)) * _noise(spec).get_noise_2d(p.x, p.y)
	var droop: float = float(spec.get("droop", 0.5)) * smoothstep(0.88, 1.0, t)
	var hills: float = 0.0
	for hill: Array in spec.get("hills", []):
		var k: float = clampf(p.distance_to(hill[0] as Vector2) / float(hill[1]), 0.0, 1.0)
		hills += float(hill[2]) * (0.5 + 0.5 * cos(k * PI))
	return float(spec["height"]) + (bumps + hills - droop) * keep


static func point3(spec: Dictionary, p: Vector2) -> Vector3:
	return Vector3(p.x, height_at(spec, p), p.y)


static func flat_factor(spec: Dictionary, p: Vector2) -> float:
	var f: float = 0.0
	for zone: Array in spec.get("flat", []):
		var r: float = float(zone[1])
		f = maxf(f, 1.0 - smoothstep(r, r + 4.0, p.distance_to(zone[0] as Vector2)))
	return f


static func paving_at(spec: Dictionary, p: Vector2) -> float:
	var m: float = 0.0
	for plaza: Array in spec.get("plazas", []):
		var r: float = float(plaza[1])
		m = maxf(m, 1.0 - smoothstep(r - 0.8, r + 0.8, p.distance_to(plaza[0] as Vector2)))
	for path: Array in spec.get("paths", []):
		var a: Vector2 = path[0]
		var b: Vector2 = path[1]
		var hw: float = float(path[2]) * 0.5
		var dist: float = p.distance_to(Geometry2D.get_closest_point_to_segment(p, a, b))
		m = maxf(m, 1.0 - smoothstep(hw - 0.8, hw + 0.8, dist))
	return m


static func segments(spec: Dictionary) -> int:
	return maxi(48, ceili(TAU * float(spec["radius"]) * 1.1 / ARC_SPACING))


## Walkable top: polar rings, smooth normals, vertex colour R = paving mask.
static func top_mesh(spec: Dictionary, material: Material) -> ArrayMesh:
	var c: Vector2 = spec["center"]
	var radius: float = spec["radius"]
	var rings: int = maxi(3, ceili(radius / RING_SPACING))
	var segs: int = segments(spec)
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var cols := PackedColorArray()
	var idx := PackedInt32Array()
	_top_vertex(spec, c, verts, uvs, cols)
	for i in range(1, rings + 1):
		var t: float = float(i) / float(rings)
		for j in segs:
			var ang: float = TAU * float(j) / float(segs)
			_top_vertex(spec, c + Vector2(cos(ang), sin(ang)) * radius_at(spec, ang) * t, verts, uvs, cols)
	for j in segs:
		_tri(idx, verts, 0, 1 + j, 1 + (j + 1) % segs, Vector3.UP)
	for i in range(1, rings):
		var r0: int = 1 + (i - 1) * segs
		var r1: int = 1 + i * segs
		for j in segs:
			var j1: int = (j + 1) % segs
			_tri(idx, verts, r0 + j, r1 + j, r1 + j1, Vector3.UP)
			_tri(idx, verts, r0 + j, r1 + j1, r0 + j1, Vector3.UP)
	return commit(verts, uvs, cols, idx, material, true)


## Rock skirt from the top outline down to an inverted-cone tip.
static func cliff_mesh(spec: Dictionary, material: Material) -> ArrayMesh:
	var c: Vector2 = spec["center"]
	var top_y: float = spec["height"]
	var depth: float = float(spec.get("depth", float(spec["radius"]) * 0.9))
	var tip: float = float(spec.get("tip", 0.12))
	var segs: int = segments(spec)
	var noise: FastNoiseLite = _noise(spec)
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var idx := PackedInt32Array()
	var edge: Array[Vector3] = []
	for j in segs + 1:
		var ang: float = TAU * float(j % segs) / float(segs)
		var p2: Vector2 = c + Vector2(cos(ang), sin(ang)) * radius_at(spec, ang)
		edge.append(Vector3(p2.x, height_at(spec, p2), p2.y))
	var u: float = 0.0
	for j in segs + 1:
		if j > 0:
			u += edge[j].distance_to(edge[j - 1])
		var e: Vector3 = edge[j]
		for k in CLIFF_ROWS + 1:
			var s: float = float(k) / float(CLIFF_ROWS)
			var rf: float = lerpf(1.0, tip, pow(s, 1.5))
			var jitter: float = 0.0 if k == 0 else noise.get_noise_3d(e.x * 0.7, float(k) * 4.0, e.z * 0.7) * 0.2
			var horiz: Vector2 = Vector2(e.x - c.x, e.z - c.y) * rf * (1.0 + jitter)
			var y: float = e.y if k == 0 else e.y - 0.35 - s * depth + jitter * 2.0
			verts.append(Vector3(c.x + horiz.x, y, c.y + horiz.y))
			uvs.append(Vector2(u, e.y - y))
	var tip_index: int = verts.size()
	verts.append(Vector3(c.x, top_y - depth * 1.1, c.y))
	uvs.append(Vector2(u * 0.5, depth * 1.1))
	var rows: int = CLIFF_ROWS + 1
	var axis := Vector3(c.x, top_y + 6.0, c.y)
	for j in segs:
		for k in CLIFF_ROWS:
			var a: int = j * rows + k
			var b: int = (j + 1) * rows + k
			var mid: Vector3 = (verts[a] + verts[b + 1]) * 0.5
			_tri(idx, verts, a, b, b + 1, mid - axis)
			_tri(idx, verts, a, b + 1, a + 1, mid - axis)
		var la: int = j * rows + CLIFF_ROWS
		var lb: int = (j + 1) * rows + CLIFF_ROWS
		_tri(idx, verts, la, lb, tip_index, Vector3.DOWN)
	return commit(verts, uvs, PackedColorArray(), idx, material, true)


## Bridge along a polyline of deck-top centre points (world space, colinear in XZ). Curbs and their
## neon strip run only along the segments in [curb_from, curb_to) (indices into the polyline), so
## the landings on the islands stay open. Returns {"deck", "body", "curb", "trim"} ArrayMeshes
## (deck has metre UVs: x across, y along).
static func bridge_meshes(points: PackedVector3Array, width: float, mats: Dictionary,
		curb_from: int = 1, curb_to: int = 2) -> Dictionary:
	var flat_dir := Vector3(points[points.size() - 1].x - points[0].x, 0.0,
			points[points.size() - 1].z - points[0].z).normalized()
	var side: Vector3 = flat_dir.cross(Vector3.UP)
	var hw: float = width * 0.5
	var thick: float = 0.9
	var deck := _Quads.new()
	var body := _Quads.new()
	var curb := _Quads.new()
	var trim := _Quads.new()
	var along: float = 0.0
	for seg in points.size() - 1:
		var a: Vector3 = points[seg]
		var b: Vector3 = points[seg + 1]
		var length: float = a.distance_to(b)
		var n: int = maxi(1, ceili(length / 1.5))
		var with_curb: bool = seg >= curb_from and seg < curb_to
		for i in n:
			var t0: float = float(i) / float(n)
			var t1: float = float(i + 1) / float(n)
			_bridge_step(a.lerp(b, t0), a.lerp(b, t1), along + length * t0, along + length * t1,
					side, hw, thick, with_curb, deck, body, curb, trim)
		along += length
	return {
		"deck": deck.commit(mats.get("deck") as Material),
		"body": body.commit(mats.get("body") as Material),
		"curb": curb.commit(mats.get("body") as Material),
		"trim": trim.commit(mats.get("trim") as Material),
	}


static func _bridge_step(c0: Vector3, c1: Vector3, v0: float, v1: float, side: Vector3, hw: float,
		thick: float, with_curb: bool, deck: _Quads, body: _Quads, curb: _Quads, trim: _Quads) -> void:
	deck.quad(c0 - side * hw, c1 - side * hw, c1 + side * hw, c0 + side * hw,
			Vector2(-hw, v0), Vector2(-hw, v1), Vector2(hw, v1), Vector2(hw, v0), Vector3.UP)
	var down := Vector3.DOWN * thick
	for sgn: float in [-1.0, 1.0]:
		var o0: Vector3 = c0 + side * hw * sgn
		var o1: Vector3 = c1 + side * hw * sgn
		body.quad(o0, o1, o1 + down, o0 + down, Vector2(v0, 0), Vector2(v1, 0),
				Vector2(v1, thick), Vector2(v0, thick), side * sgn)
	body.quad(c0 - side * hw + down, c1 - side * hw + down, c1 + side * hw + down, c0 + side * hw + down,
			Vector2(-hw, v0), Vector2(-hw, v1), Vector2(hw, v1), Vector2(hw, v0), Vector3.DOWN)
	if not with_curb:
		return
	var k0: Vector3 = c0
	var k1: Vector3 = c1
	var up := Vector3.UP * 0.4
	for sgn: float in [-1.0, 1.0]:
		var outer0: Vector3 = k0 + side * hw * sgn
		var outer1: Vector3 = k1 + side * hw * sgn
		var inner0: Vector3 = k0 + side * (hw - 0.45) * sgn
		var inner1: Vector3 = k1 + side * (hw - 0.45) * sgn
		curb.quad(inner0 + up, inner1 + up, outer1 + up, outer0 + up, Vector2(0, v0), Vector2(0, v1),
				Vector2(0.45, v1), Vector2(0.45, v0), Vector3.UP)
		curb.quad(inner0, inner1, inner1 + up, inner0 + up, Vector2(v0, 0), Vector2(v1, 0),
				Vector2(v1, 0.4), Vector2(v0, 0.4), -side * sgn)
		curb.quad(outer0 + up, outer1 + up, outer1 + down, outer0 + down, Vector2(v0, 0), Vector2(v1, 0),
				Vector2(v1, 1.3), Vector2(v0, 1.3), side * sgn)
		var m0: Vector3 = k0 + side * (hw - 0.225) * sgn + up + Vector3.UP * 0.01
		var m1: Vector3 = k1 + side * (hw - 0.225) * sgn + up + Vector3.UP * 0.01
		trim.quad(m0 - side * 0.07, m1 - side * 0.07, m1 + side * 0.07, m0 + side * 0.07,
				Vector2(0, 0), Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector3.UP)


## Builds an indexed mesh with accumulated normals and tangents. `weld` averages normals of
## vertices that share a position (cliff seams).
static func commit(verts: PackedVector3Array, uvs: PackedVector2Array, cols: PackedColorArray,
		idx: PackedInt32Array, material: Material, weld: bool = false, into: ArrayMesh = null) -> ArrayMesh:
	var normals := PackedVector3Array()
	normals.resize(verts.size())
	for k in range(0, idx.size(), 3):
		var ia: int = idx[k]
		var ib: int = idx[k + 1]
		var ic: int = idx[k + 2]
		var n: Vector3 = (verts[ic] - verts[ia]).cross(verts[ib] - verts[ia])
		normals[ia] += n
		normals[ib] += n
		normals[ic] += n
	if weld:
		var shared: Dictionary = {}
		for k in verts.size():
			var key := Vector3i((verts[k] * 1000.0).round())
			shared[key] = (shared.get(key, Vector3.ZERO) as Vector3) + normals[k]
		for k in verts.size():
			normals[k] = shared[Vector3i((verts[k] * 1000.0).round())]
	for k in normals.size():
		normals[k] = normals[k].normalized() if normals[k].length_squared() > 0.0 else Vector3.UP
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	if not cols.is_empty():
		arrays[Mesh.ARRAY_COLOR] = cols
	arrays[Mesh.ARRAY_INDEX] = idx
	var st := SurfaceTool.new()
	st.create_from_arrays(arrays)
	st.generate_tangents()
	st.set_material(material)
	return st.commit(into) if into != null else st.commit()


## Annular-sector floor tile (arena): flat top at `top_y` (world XZ UVs, metres) plus side walls and
## underside as a second surface. Angles in radians around +Y, measured like atan2(z, x).
static func sector_mesh(r0: float, r1: float, a0: float, a1: float, top_y: float, thick: float,
		top_mat: Material, side_mat: Material) -> ArrayMesh:
	var radial: int = maxi(1, ceili((r1 - r0) / 1.5))
	var arc: int = maxi(2, ceili((a1 - a0) * r1 / 1.5))
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var idx := PackedInt32Array()
	for i in radial + 1:
		var r: float = lerpf(r0, r1, float(i) / float(radial))
		for j in arc + 1:
			var ang: float = lerpf(a0, a1, float(j) / float(arc))
			var p := Vector2(cos(ang), sin(ang)) * r
			verts.append(Vector3(p.x, top_y, p.y))
			uvs.append(p)
	for i in radial:
		for j in arc:
			var a: int = i * (arc + 1) + j
			var b: int = (i + 1) * (arc + 1) + j
			_tri(idx, verts, a, b, b + 1, Vector3.UP)
			_tri(idx, verts, a, b + 1, a + 1, Vector3.UP)
	var mesh: ArrayMesh = commit(verts, uvs, PackedColorArray(), idx, top_mat)
	var sides := _Quads.new()
	var down := Vector3.DOWN * thick
	for j in arc:
		var ang0: float = lerpf(a0, a1, float(j) / float(arc))
		var ang1: float = lerpf(a0, a1, float(j + 1) / float(arc))
		var d0 := Vector3(cos(ang0), 0.0, sin(ang0))
		var d1 := Vector3(cos(ang1), 0.0, sin(ang1))
		var y := Vector3.UP * top_y
		var o0: Vector3 = d0 * r1 + y
		var o1: Vector3 = d1 * r1 + y
		var w: float = r1 * (ang1 - ang0)
		var u0: float = r1 * (ang0 - a0)
		sides.quad(o0, o1, o1 + down, o0 + down, Vector2(u0, 0), Vector2(u0 + w, 0),
				Vector2(u0 + w, thick), Vector2(u0, thick), (d0 + d1) * 0.5)
		var i0: Vector3 = d0 * r0 + y
		var i1: Vector3 = d1 * r0 + y
		if r0 > 0.01:
			sides.quad(i0, i1, i1 + down, i0 + down, Vector2(u0, 0), Vector2(u0 + w, 0),
					Vector2(u0 + w, thick), Vector2(u0, thick), -(d0 + d1) * 0.5)
		sides.quad(i0 + down, i1 + down, o1 + down, o0 + down, Vector2(0, 0), Vector2(1, 0),
				Vector2(1, 1), Vector2(0, 1), Vector3.DOWN)
	for edge: Array in [[a0, -1.0], [a1, 1.0]]:
		var ang: float = edge[0]
		var d := Vector3(cos(ang), 0.0, sin(ang))
		var facing: Vector3 = Vector3(-sin(ang), 0.0, cos(ang)) * float(edge[1])
		var y2 := Vector3.UP * top_y
		sides.quad(d * r0 + y2, d * r1 + y2, d * r1 + y2 + down, d * r0 + y2 + down,
				Vector2(r0, 0), Vector2(r1, 0), Vector2(r1, thick), Vector2(r0, thick), facing)
	commit(sides.verts, sides.uvs, PackedColorArray(), sides.idx, side_mat, false, mesh)
	return mesh


static func _top_vertex(spec: Dictionary, p: Vector2, verts: PackedVector3Array,
		uvs: PackedVector2Array, cols: PackedColorArray) -> void:
	verts.append(Vector3(p.x, height_at(spec, p), p.y))
	uvs.append(p)
	cols.append(Color(paving_at(spec, p), 0.0, 0.0, 1.0))


## Appends a triangle whose visible side faces `ref` (Godot front faces are clockwise).
static func _tri(idx: PackedInt32Array, verts: PackedVector3Array, a: int, b: int, c: int, ref: Vector3) -> void:
	var n: Vector3 = (verts[c] - verts[a]).cross(verts[b] - verts[a])
	if n.dot(ref) < 0.0:
		idx.append_array([a, c, b])
	else:
		idx.append_array([a, b, c])


static func _noise(spec: Dictionary) -> FastNoiseLite:
	if spec.has("_noise"):
		return spec["_noise"] as FastNoiseLite
	var noise := FastNoiseLite.new()
	noise.seed = int(spec.get("seed", 1))
	noise.frequency = float(spec.get("bump_frequency", 0.03))
	noise.fractal_octaves = 3
	spec["_noise"] = noise
	return noise


## Small helper that collects flat-shaded quads (four own vertices each).
class _Quads:
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var idx := PackedInt32Array()

	func quad(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, u0: Vector2, u1: Vector2,
			u2: Vector2, u3: Vector2, facing: Vector3) -> void:
		var base: int = verts.size()
		verts.append_array([p0, p1, p2, p3])
		uvs.append_array([u0, u1, u2, u3])
		var n: Vector3 = (p2 - p0).cross(p1 - p0)
		if n.dot(facing) < 0.0:
			idx.append_array([base, base + 2, base + 1, base, base + 3, base + 2])
		else:
			idx.append_array([base, base + 1, base + 2, base, base + 2, base + 3])

	func commit(material: Material) -> ArrayMesh:
		if verts.is_empty():
			return null
		var builder: GDScript = load("res://game/squad/maps/common/island_builder.gd") as GDScript
		return builder.call(&"commit", verts, uvs, PackedColorArray(), idx, material, false) as ArrayMesh
