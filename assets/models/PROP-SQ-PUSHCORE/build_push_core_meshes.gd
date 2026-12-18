extends SceneTree
## Builds the bevelled meshes of the D-36 push-forward cores (godot-procedural-asset, code only):
## a chamfered plus (修复芯) and a lightning bolt (超频芯), each a 2D outline extruded with a 45°
## bevel on both faces so the toon band and rim light catch real edges instead of box corners.
## Output: push_cross.res, push_bolt.res next to this script (ArrayMesh, no material; the
## PushCore.tscn surfaces assign the shared toon_body materials).
##   engine-cli check run --project <wt> --script <wt>/assets/models/PROP-SQ-PUSHCORE/build_push_core_meshes.gd --headless
## Prints PUSH_CORE_MESH_RESULT checks=N failures=M with the triangle counts.

const OUT_DIR := "res://assets/models/PROP-SQ-PUSHCORE/"

var _passes: int = 0
var _failures: Array[String] = []
var _data: Dictionary = {}


func _initialize() -> void:
	var cross: ArrayMesh = extrude(cross_outline(0.26, 0.095, 0.035), 0.15, 0.03)
	var bolt: ArrayMesh = extrude(bolt_outline(), 0.12, 0.015)
	_save(cross, "push_cross")
	_save(bolt, "push_bolt")
	var out_dir: String = OS.get_environment("CHECK_OUT")
	if not out_dir.is_empty():
		var f: FileAccess = FileAccess.open(out_dir.path_join("result.json"), FileAccess.WRITE)
		f.store_string(JSON.stringify({ "ok": _failures.is_empty(), "data": _data }))
		f.close()
	print(
			"PUSH_CORE_MESH_RESULT checks=%d failures=%d %s"
			% [_passes + _failures.size(), _failures.size(), str(_data)]
	)
	quit(0 if _failures.is_empty() else 1)


func _check(ok: bool, label: String) -> void:
	if ok:
		_passes += 1
	else:
		_failures.append(label)
		push_error("CHECK FAILED: " + label)


func _save(mesh: ArrayMesh, mesh_name: String) -> void:
	var tris: int = 0
	for s in mesh.get_surface_count():
		tris += (mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() / 3
	_data[mesh_name + "_triangles"] = tris
	_check(tris > 0 and tris < 400, "%s has 1..399 triangles (%d)" % [mesh_name, tris])
	var err: Error = ResourceSaver.save(mesh, OUT_DIR + mesh_name + ".res")
	_check(err == OK, "%s saved (%s)" % [mesh_name, error_string(err)])


## Plus sign with chamfered arm ends, counter-clockwise (x right, y up). arm: half length,
## half_width: half arm width, chamfer: corner cut.
static func cross_outline(arm: float, half_width: float, chamfer: float) -> PackedVector2Array:
	var w: float = half_width
	var l: float = arm
	var c: float = chamfer
	return PackedVector2Array(
			[
				Vector2(w - c, -l),
				Vector2(w, -l + c),
				Vector2(w, -w),
				Vector2(l - c, -w),
				Vector2(l, -w + c),
				Vector2(l, w - c),
				Vector2(l - c, w),
				Vector2(w, w),
				Vector2(w, l - c),
				Vector2(w - c, l),
				Vector2(-w + c, l),
				Vector2(-w, l - c),
				Vector2(-w, w),
				Vector2(-l + c, w),
				Vector2(-l, w - c),
				Vector2(-l, -w + c),
				Vector2(-l + c, -w),
				Vector2(-w, -w),
				Vector2(-w, -l + c),
				Vector2(-w + c, -l),
			]
	)


## Lightning bolt, counter-clockwise, about 0.64 m tall. Every tip is blunt (>= 60° or a short
## flat) so the bevel inset never crosses itself.
static func bolt_outline() -> PackedVector2Array:
	var pts := PackedVector2Array(
			[
				Vector2(0.04, 0.32),
				Vector2(-0.13, 0.0),
				Vector2(-0.015, 0.0),
				Vector2(-0.085, -0.31),
				Vector2(-0.05, -0.325),
				Vector2(0.14, 0.05),
				Vector2(0.02, 0.05),
				Vector2(0.10, 0.32),
			]
	)
	if _signed_area(pts) < 0.0:
		pts.reverse()
	return pts


static func _signed_area(pts: PackedVector2Array) -> float:
	var a: float = 0.0
	for i in pts.size():
		var p: Vector2 = pts[i]
		var q: Vector2 = pts[(i + 1) % pts.size()]
		a += p.x * q.y - q.x * p.y
	return a * 0.5


## Outline moved inward by `d` with mitred corners (same vertex count and order).
static func inset(pts: PackedVector2Array, d: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	var n: int = pts.size()
	for i in n:
		var p0: Vector2 = pts[(i - 1 + n) % n]
		var p1: Vector2 = pts[i]
		var p2: Vector2 = pts[(i + 1) % n]
		# Outward normals of a CCW outline point to the right of each edge.
		var e1: Vector2 = (p1 - p0).normalized()
		var e2: Vector2 = (p2 - p1).normalized()
		var n1: Vector2 = Vector2(e1.y, -e1.x)
		var n2: Vector2 = Vector2(e2.y, -e2.x)
		var m: Vector2 = n1 + n2
		var k: float = 1.0 + n1.dot(n2)
		var offset: Vector2 = m / k if k > 0.05 else n1
		out.append(p1 - offset * d)
	return out


## Extrude a CCW outline along Z (depth) with a 45° bevel of size `bevel` on both faces.
## Flat-shaded faces (per-face normals) for crisp toon bands.
static func extrude(outline: PackedVector2Array, depth: float, bevel: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var inner: PackedVector2Array = inset(outline, bevel)
	var zf: float = depth * 0.5
	var zs: float = depth * 0.5 - bevel
	var tris: PackedInt32Array = Geometry2D.triangulate_polygon(inner)
	# Front (+Z) and back (-Z) caps.
	for t in range(0, tris.size(), 3):
		var a: Vector2 = inner[tris[t]]
		var b: Vector2 = inner[tris[t + 1]]
		var c: Vector2 = inner[tris[t + 2]]
		if (b - a).cross(c - a) < 0.0:
			var swap: Vector2 = b
			b = c
			c = swap
		# a, b, c is now counter-clockwise seen from +Z.
		_tri(st, Vector3(a.x, a.y, zf), Vector3(c.x, c.y, zf), Vector3(b.x, b.y, zf))
		_tri(st, Vector3(a.x, a.y, -zf), Vector3(b.x, b.y, -zf), Vector3(c.x, c.y, -zf))
	var n: int = outline.size()
	for i in n:
		var j: int = (i + 1) % n
		var o0: Vector2 = outline[i]
		var o1: Vector2 = outline[j]
		var i0: Vector2 = inner[i]
		var i1: Vector2 = inner[j]
		# Front bevel, side wall, back bevel.
		_quad(
				st,
				Vector3(i0.x, i0.y, zf),
				Vector3(o0.x, o0.y, zs),
				Vector3(o1.x, o1.y, zs),
				Vector3(i1.x, i1.y, zf)
		)
		_quad(
				st,
				Vector3(o0.x, o0.y, zs),
				Vector3(o0.x, o0.y, -zs),
				Vector3(o1.x, o1.y, -zs),
				Vector3(o1.x, o1.y, zs)
		)
		_quad(
				st,
				Vector3(o0.x, o0.y, -zs),
				Vector3(i0.x, i0.y, -zf),
				Vector3(i1.x, i1.y, -zf),
				Vector3(o1.x, o1.y, -zs)
		)
	return st.commit()


## Godot front faces wind clockwise seen from the front; normals from the winding.
static func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3) -> void:
	var nrm: Vector3 = (c - a).cross(b - a).normalized()
	for v: Vector3 in [a, b, c]:
		st.set_normal(nrm)
		st.set_uv(Vector2(0.5, 0.5 - v.y))
		st.add_vertex(v)


## Quad a-b-c-d listed counter-clockwise seen from outside.
static func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	_tri(st, a, c, b)
	_tri(st, a, d, c)
