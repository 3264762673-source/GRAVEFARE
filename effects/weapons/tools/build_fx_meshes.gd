extends SceneTree
## FX-03 tool: builds the small procedural meshes used by weapon, explosion and laser-axe
## effects and saves them as .res next to their effects. Safe to re-run (overwrites meshes only).
##   engine-cli check run --project <game> --script <game>/effects/weapons/tools/build_fx_meshes.gd --label FX-03 --headless


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var saved: Array[String] = []
	saved.append(_save(_tongue(), "res://effects/weapons/meshes/flame_tongue.res"))
	saved.append(_save(_shell(0.0042, 0.019, Color(0.86, 0.66, 0.28), Color(0.86, 0.66, 0.28), 0.0), "res://effects/weapons/meshes/shell_9mm.res"))
	saved.append(_save(_shell(0.0047, 0.039, Color(0.82, 0.6, 0.26), Color(0.82, 0.6, 0.26), 0.0), "res://effects/weapons/meshes/shell_545.res"))
	saved.append(_save(_shell(0.0105, 0.068, Color(0.72, 0.07, 0.06), Color(0.9, 0.72, 0.32), 0.22), "res://effects/weapons/meshes/shell_12ga.res"))
	saved.append(_save(_arc_strip(14), "res://effects/explosion/meshes/arc_strip.res"))
	saved.append(_save(_fan(28, 4), "res://effects/laser_axe/meshes/fan_sector.res"))
	saved.append(_save(_ring(48, 0.8), "res://effects/explosion/meshes/shock_ring.res"))
	var out := OS.get_environment("CHECK_OUT")
	if not out.is_empty():
		var f := FileAccess.open(out.path_join("result.json"), FileAccess.WRITE)
		f.store_string(JSON.stringify({"ok": true, "data": {"saved": saved}}))
	print("FX03_BUILD_MESHES_RESULT saved=%d" % saved.size())
	quit()


func _save(mesh: Mesh, path: String) -> String:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path.get_base_dir()))
	var err := ResourceSaver.save(mesh, path)
	return "%s:%d" % [path, err]


## Two crossed quads from z = 0 (UV.y = 1) to z = -1 (UV.y = 0), width 1 (x / y in [-0.5, 0.5]).
func _tongue() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for axis in 2:
		var side := Vector3(1, 0, 0) if axis == 0 else Vector3(0, 1, 0)
		var a := -side * 0.5
		var b := side * 0.5
		var c := side * 0.5 + Vector3(0, 0, -1)
		var d := -side * 0.5 + Vector3(0, 0, -1)
		var verts := [a, b, c, a, c, d]
		var uvs := [Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 1), Vector2(1, 0), Vector2(0, 0)]
		for i in 6:
			st.set_normal(Vector3(0, 0, 1))
			st.set_uv(uvs[i])
			st.add_vertex(verts[i])
	return st.commit()


## Low-poly hexagonal casing along local Z. head_share > 0 adds a brass head of that length share.
func _shell(radius: float, length: float, body: Color, head: Color, head_share: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var sides := 6
	var z0 := -length * 0.5
	var z1 := length * 0.5
	var zh := z0 + length * head_share
	var bands: Array = []
	if head_share > 0.0:
		bands = [[z0, zh, head, 1.08], [zh, z1, body, 1.0]]
	else:
		bands = [[z0, z1, body, 1.0]]
	for band: Array in bands:
		var r: float = radius * float(band[3])
		st.set_color(band[2])
		for i in sides:
			var a0 := TAU * i / sides
			var a1 := TAU * (i + 1) / sides
			var p0 := Vector3(cos(a0) * r, sin(a0) * r, 0)
			var p1 := Vector3(cos(a1) * r, sin(a1) * r, 0)
			var n := Vector3(cos((a0 + a1) * 0.5), sin((a0 + a1) * 0.5), 0)
			var za: float = band[0]
			var zb: float = band[1]
			for v in [p0 + Vector3(0, 0, za), p1 + Vector3(0, 0, za), p1 + Vector3(0, 0, zb), p0 + Vector3(0, 0, za), p1 + Vector3(0, 0, zb), p0 + Vector3(0, 0, zb)]:
				st.set_normal(n)
				st.add_vertex(v)
	# End caps.
	for cap in 2:
		var z := z0 if cap == 0 else z1
		var n := Vector3(0, 0, -1 if cap == 0 else 1)
		st.set_color(head if cap == 0 and head_share > 0.0 else body.darkened(0.35) if cap == 1 and head_share > 0.0 else body)
		var r := radius * (1.08 if cap == 0 and head_share > 0.0 else 1.0)
		for i in sides:
			var a0 := TAU * i / sides
			var a1 := TAU * (i + 1) / sides
			var tri := [Vector3(0, 0, z), Vector3(cos(a0) * r, sin(a0) * r, z), Vector3(cos(a1) * r, sin(a1) * r, z)]
			if cap == 0:
				tri = [tri[0], tri[2], tri[1]]
			for v in tri:
				st.set_normal(n)
				st.add_vertex(v)
	return st.commit()


## Crossed ribbon along +Y from 0 to 1 for electric arcs; UV.y = position along, COLOR.r = segment.
func _arc_strip(segments: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for axis in 2:
		var side := Vector3(0.5, 0, 0) if axis == 0 else Vector3(0, 0, 0.5)
		for i in segments:
			var y0 := float(i) / segments
			var y1 := float(i + 1) / segments
			var quad := [
				[-side + Vector3(0, y0, 0), Vector2(0, y0)], [side + Vector3(0, y0, 0), Vector2(1, y0)],
				[side + Vector3(0, y1, 0), Vector2(1, y1)], [-side + Vector3(0, y0, 0), Vector2(0, y0)],
				[side + Vector3(0, y1, 0), Vector2(1, y1)], [-side + Vector3(0, y1, 0), Vector2(0, y1)],
			]
			for q: Array in quad:
				st.set_uv(q[1])
				st.set_normal(Vector3(0, 0, 1))
				st.add_vertex(q[0])
	return st.commit()


## Annular sector in the XZ plane facing -Z: angle -1..1 maps to UV.x 0..1, radius 0..1 to UV.y.
## The real angle span and radii are set by the shader (vertex-driven), so one mesh serves all.
func _fan(angular: int, radial: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in angular:
		for j in radial:
			var u0 := float(i) / angular
			var u1 := float(i + 1) / angular
			var v0 := float(j) / radial
			var v1 := float(j + 1) / radial
			var pts := [Vector2(u0, v0), Vector2(u1, v0), Vector2(u1, v1), Vector2(u0, v0), Vector2(u1, v1), Vector2(u0, v1)]
			for p: Vector2 in pts:
				st.set_uv(p)
				st.set_normal(Vector3(0, 1, 0))
				# Placeholder positions; the fan shader rebuilds them from UV.
				st.add_vertex(Vector3(p.x - 0.5, 0, -p.y))
	return st.commit()


## Flat annulus in the XZ plane, outer radius 1, inner radius `inner`; UV.x across the band
## (0 inner, 1 outer), UV.y around the ring.
func _ring(segments: int, inner: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in segments:
		var a0 := TAU * i / segments
		var a1 := TAU * (i + 1) / segments
		var d0 := Vector3(cos(a0), 0, sin(a0))
		var d1 := Vector3(cos(a1), 0, sin(a1))
		var v0 := float(i) / segments
		var v1 := float(i + 1) / segments
		var quad := [[d0 * inner, Vector2(0, v0)], [d0, Vector2(1, v0)], [d1, Vector2(1, v1)], [d0 * inner, Vector2(0, v0)], [d1, Vector2(1, v1)], [d1 * inner, Vector2(0, v1)]]
		for q: Array in quad:
			st.set_uv(q[1])
			st.set_normal(Vector3.UP)
			st.add_vertex(q[0])
	return st.commit()
