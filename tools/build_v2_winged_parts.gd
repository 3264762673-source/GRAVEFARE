extends SceneTree
## D40-WINGFIX: deterministic in-engine split of V2-WINGED.glb into Body / WingL / WingR.
## No Blender on this machine, so the split runs in Godot on the skinned mesh's bind-pose
## surface arrays (the SkinTokens skeleton has 126 unnamed bones and is dropped).
##   engine-cli check run --project <game> --script <game>/tools/build_v2_winged_parts.gd --label WINGED-parts --headless
## Prints V2_WINGED_PARTS_RESULT checks=N failures=M and writes $CHECK_OUT/result.json.
##
## Method (source mesh space; the wingspan runs along X, the head is toward +Z):
## 1. The wing root is the narrowest vertical cross-section between the body and the wings:
##    the |x| bin (4 mm) with the fewest vertices in ROOT_SEARCH, legs excluded (y > LEG_Y).
## 2. A triangle whose three vertices all lie beyond the root on one side is a wing triangle;
##    a triangle that straddles the root belongs to the body AND is copied into the wing as a
##    small overlap, so the joint stays covered while the wing rotates.
## 3. Hinge: pivot = centroid of the straddling triangles' vertices; hinge axis = principal
##    direction of those root vertices (the line the membrane is attached along). Each wing
##    mesh is expressed in a hinge frame (local Z = hinge axis, local X = outward) and saved as
##    its own ArrayMesh with UV, normals, tangents and the shared material; no bones/weights.
## 4. The wrapper V2-WINGED.tscn: root at the body centre facing -Z, `Model` carries the single
##    uniform scale (2.4 m wingspan) and the 180° turn, Body / WingL / WingR under it. WingL is
##    the wrapper's left (-X) wing. `WingL` / `WingR` sit at the pivot in the hinge frame (local
##    X outward, Y up, Z along the root line; WingR's Z is reversed so both frames have Y up).
##    The game rotates their `Flap` child: +rotation.z lifts the tip on both wings;
##    +rotation.y sweeps WingL back and WingR forward (xeno_winged_model.gd mirrors the sign).
## 5. Tear check: both wings at the flap/sweep extremes; the overlap must keep every root-edge
##    vertex within GAP_LIMIT of the body, and no vertex may leave the 1.6 m radius sphere.

const SRC := "res://assets/models/V2-WINGED/V2-WINGED.glb"
const OUT_DIR := "res://assets/models/V2-WINGED/parts"
const WRAPPER := "res://assets/models/V2-WINGED/V2-WINGED.tscn"
const SPAN := 2.4
const ROOT_SEARCH := Vector2(0.06, 0.12)
const LEG_Y := -0.05
const BIN := 0.004
## Wing poses of xeno_winged_model.gd as [Flap rotation.z (tip up +), sweep back (rad)]:
## rest, hover flap top / bottom, dive (swept back) and ground (folded down and back).
const POSES := [[0.0, 0.0], [0.63, 0.0], [-0.47, 0.0], [0.3, 0.6], [-0.55, 0.5]]
## Largest drift of a hinge-ring vertex (scaled m): ring vertices sit inside the body's own
## straddling skin, which stays in place and covers the joint.
const GAP_LIMIT := 0.06

var _checks: int = 0
var _failures: PackedStringArray = []
var _rep: Dictionary = {}


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_failures.append(what)


func _run() -> void:
	var src: Node3D = (load(SRC) as PackedScene).instantiate()
	root.add_child(src)
	await process_frame
	var mi := src.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	var to_src: Transform3D = src.global_transform.affine_inverse() * mi.global_transform
	var arr: Array = mi.mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	for i in verts.size():
		verts[i] = to_src * verts[i]
	var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	var bb := AABB(verts[0], Vector3.ZERO)
	for p: Vector3 in verts:
		bb = bb.expand(p)
	var c: Vector3 = bb.get_center()
	_rep["source_aabb"] = [_v(bb.position), _v(bb.size)]
	_rep["source_triangles"] = idx.size() / 3
	# 1. Wing root: narrowest cross-section (legs excluded).
	var best_x := ROOT_SEARCH.x
	var best_n := 1 << 30
	var x := ROOT_SEARCH.x
	while x < ROOT_SEARCH.y:
		var n := 0
		for p: Vector3 in verts:
			var ax := absf(p.x - c.x)
			if ax >= x and ax < x + BIN and p.y > LEG_Y:
				n += 1
		if n < best_n:
			best_n = n
			best_x = x
		x += BIN
	var t: float = best_x + BIN * 0.5
	_rep["root_half_width"] = snappedf(t, 0.0001)
	_rep["root_section_vertices"] = best_n
	# 2. Classify triangles.
	var body_tris: Array[int] = []
	var wing_tris := { 1.0: [] as Array[int], -1.0: [] as Array[int] }
	var root_pts := { 1.0: [] as Array[Vector3], -1.0: [] as Array[Vector3] }
	var strip_outer := { 1.0: 0.0, -1.0: 0.0 }
	for f in idx.size() / 3:
		var beyond := 0
		var side := 0.0
		for k in 3:
			var dx: float = verts[idx[f * 3 + k]].x - c.x
			if absf(dx) > t:
				beyond += 1
				side = signf(dx)
		if beyond == 3:
			(wing_tris[side] as Array[int]).append(f)
		else:
			body_tris.append(f)
			if beyond > 0:
				(wing_tris[side] as Array[int]).append(f)
				for k in 3:
					var rp: Vector3 = verts[idx[f * 3 + k]]
					if absf(rp.x - c.x) <= t:
						(root_pts[side] as Array[Vector3]).append(rp)
					else:
						strip_outer[side] = maxf(float(strip_outer[side]), absf(rp.x - c.x))
	(
			_rep["strip_outer_x"]
	) = [snappedf(float(strip_outer[1.0]), 0.0001), snappedf(float(strip_outer[-1.0]), 0.0001)]
	var pivots := {}
	var frames := {}
	for side: float in [1.0, -1.0]:
		var pts: Array[Vector3] = root_pts[side]
		var sum := Vector3.ZERO
		for p: Vector3 in pts:
			sum += p
		var centre: Vector3 = sum / maxf(pts.size(), 1.0)
		var ybox := Vector2(INF, -INF)
		var zbox := Vector2(INF, -INF)
		for p: Vector3 in pts:
			ybox = Vector2(minf(ybox.x, p.y), maxf(ybox.y, p.y))
			zbox = Vector2(minf(zbox.x, p.z), maxf(zbox.y, p.z))
		(
				_rep["root_box_%s" % ("pos_x" if side > 0.0 else "neg_x")]
		) = [_v(centre), snappedf(ybox.y - ybox.x, 0.0001), snappedf(zbox.y - zbox.x, 0.0001)]
		# Pivot on the root plane (|x| = t) at the centre of the root cross-section.
		pivots[side] = Vector3(c.x + side * t, (ybox.x + ybox.y) * 0.5, (zbox.x + zbox.y) * 0.5)
		_check(pts.size() >= 3, "wing root found on side %+d (%d points)" % [int(side), pts.size()])
		frames[side] = _hinge_frame(pts, pivots[side], side)
		(
				_rep["hinge_axis_src_%s" % ("pos_x" if side > 0.0 else "neg_x")]
		) = _v((frames[side] as Basis).z)
	_rep["body_triangles"] = body_tris.size()
	_rep["wing_triangles_src_pos_x"] = (wing_tris[1.0] as Array).size()
	_rep["wing_triangles_src_neg_x"] = (wing_tris[-1.0] as Array).size()
	_check(
			(wing_tris[1.0] as Array).size() > 200 and (wing_tris[-1.0] as Array).size() > 200,
			"both wings have membranes"
	)
	var lr := (
			absf((wing_tris[1.0] as Array).size() - (wing_tris[-1.0] as Array).size())
			/ float((wing_tris[1.0] as Array).size())
	)
	_rep["wing_triangle_asymmetry"] = snappedf(lr, 0.001)
	_check(lr < 0.25, "wings split symmetrically (%.2f)" % lr)
	# 3. Material + meshes.
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	var mat := (mi.mesh.surface_get_material(0) as Material).duplicate() as Material
	ResourceSaver.save(mat, OUT_DIR.path_join("v2_winged_mat.tres"))
	mat = load(OUT_DIR.path_join("v2_winged_mat.tres")) as Material
	var body := _sub_mesh(arr, verts, idx, body_tris, Vector3.ZERO, mat)
	var wing_l := _sub_mesh(arr, verts, idx, wing_tris[1.0], pivots[1.0], mat, frames[1.0])
	var wing_r := _sub_mesh(arr, verts, idx, wing_tris[-1.0], pivots[-1.0], mat, frames[-1.0])
	_check(ResourceSaver.save(body, OUT_DIR.path_join("body.res")) == OK, "body.res saved")
	_check(ResourceSaver.save(wing_l, OUT_DIR.path_join("wing_l.res")) == OK, "wing_l.res saved")
	_check(ResourceSaver.save(wing_r, OUT_DIR.path_join("wing_r.res")) == OK, "wing_r.res saved")
	# 4. Wrapper.
	var s: float = SPAN / bb.size.x
	_rep["scale"] = snappedf(s, 0.0001)
	var rb := Basis(Vector3.UP, PI)
	var model_xf := Transform3D(rb.scaled(Vector3.ONE * s), -(rb * c) * s)
	var wr := Node3D.new()
	wr.name = "V2Winged"
	var model := Node3D.new()
	model.name = "Model"
	wr.add_child(model)
	model.owner = wr
	model.transform = model_xf
	var body_node := MeshInstance3D.new()
	body_node.name = "Body"
	body_node.mesh = load(OUT_DIR.path_join("body.res"))
	model.add_child(body_node)
	body_node.owner = wr
	for part: Array in [["WingL", "wing_l.res", 1.0], ["WingR", "wing_r.res", -1.0]]:
		var hinge := Node3D.new()
		hinge.name = part[0]
		hinge.transform = Transform3D(frames[part[2]], pivots[part[2]])
		model.add_child(hinge)
		hinge.owner = wr
		var flap := Node3D.new()
		flap.name = "Flap"
		hinge.add_child(flap)
		flap.owner = wr
		var mesh_node := MeshInstance3D.new()
		mesh_node.name = "Mesh"
		mesh_node.mesh = load(OUT_DIR.path_join(part[1]))
		flap.add_child(mesh_node)
		mesh_node.owner = wr
	var packed := PackedScene.new()
	packed.pack(wr)
	_check(ResourceSaver.save(packed, WRAPPER) == OK, "wrapper saved")
	# Measurements in wrapper space.
	var pw := {}
	for side: float in [1.0, -1.0]:
		pw[side] = model_xf * (pivots[side] as Vector3)
	_rep["pivot_wrapper_left"] = _v(pw[1.0])
	_rep["pivot_wrapper_right"] = _v(pw[-1.0])
	var head_z := INF
	var tail_z := -INF
	for p: Vector3 in verts:
		var q := model_xf * p
		head_z = minf(head_z, q.z)
		tail_z = maxf(tail_z, q.z)
	_rep["wingspan_m"] = snappedf(bb.size.x * s, 0.001)
	_rep["body_length_m"] = snappedf(tail_z - head_z, 0.001)
	_rep["height_m"] = snappedf(bb.size.y * s, 0.001)
	_rep["head_z"] = snappedf(head_z, 0.001)
	_check(absf(bb.size.x * s - SPAN) < 0.01, "wingspan 2.4 m")
	_check(head_z < -0.5, "head toward -Z (%.2f)" % head_z)
	_check(
			_v(pw[1.0])[0] < 0.0 and _v(pw[-1.0])[0] > 0.0,
			"WingL on the left (-X), WingR on the right"
	)
	# 5. Tear check at the pose extremes, in each hinge frame (same angles on both wings).
	var worst_gap := 0.0
	var worst_r := 0.0
	var per_pose := []
	for pose: Array in POSES:
		var pose_gap := 0.0
		for side: float in [1.0, -1.0]:
			var fr: Basis = frames[side]
			var rot: Basis = (
					fr
					* Basis.from_euler(Vector3(0.0, float(pose[1]) * side, float(pose[0])))
					* fr.inverse()
			)
			var pivot: Vector3 = pivots[side]
			for f: int in wing_tris[side]:
				for j in 3:
					var p: Vector3 = verts[idx[f * 3 + j]]
					var moved: Vector3 = pivot + rot * (p - pivot)
					worst_r = maxf(worst_r, (model_xf * moved).length())
					if absf(p.x - c.x) <= t:
						# Root-ring vertex (inner end of the overlap strip, inside the body's
						# own straddling skin): how far it drifts from its rest.
						pose_gap = maxf(pose_gap, (moved - p).length() * s)
		per_pose.append([pose[0], pose[1], snappedf(pose_gap, 0.0001)])
		worst_gap = maxf(worst_gap, pose_gap)
	_rep["root_drift_per_pose"] = per_pose
	_rep["root_edge_max_drift_m"] = snappedf(worst_gap, 0.0001)
	_rep["max_vertex_radius_m"] = snappedf(worst_r, 0.001)
	_check(worst_gap < GAP_LIMIT, "root edge stays covered (max drift %.3f m)" % worst_gap)
	_check(worst_r < 1.6, "no vertex flies off at the extremes (%.2f m)" % worst_r)
	wr.free()
	src.queue_free()
	await process_frame
	_finish()


## Hinge frame: Z along the root line (principal axis of the root cross-section in the YZ plane,
## pointing to the head), X outward (source ±X).
func _hinge_frame(pts: Array[Vector3], centre: Vector3, side: float) -> Basis:
	var cov := [0.0, 0.0, 0.0] # yy zz yz
	for p: Vector3 in pts:
		var d := p - centre
		cov[0] += d.y * d.y
		cov[1] += d.z * d.z
		cov[2] += d.y * d.z
	var axis := Vector2(0, 1)
	for i in 32: # power iteration
		(
				axis
		) = Vector2(
				cov[0] * axis.x + cov[2] * axis.y,
				cov[2] * axis.x + cov[1] * axis.y
		).normalized()
	if axis.y * side < 0.0:
		axis = -axis
	var z := Vector3(0.0, axis.x, axis.y)
	var x := Vector3(side, 0, 0)
	var y := z.cross(x).normalized()
	return Basis(x, y, z)


func _sub_mesh(
		arr: Array,
		verts: PackedVector3Array,
		idx: PackedInt32Array,
		tris: Array,
		origin: Vector3,
		mat: Material,
		frame: Basis = Basis()
) -> ArrayMesh:
	var inv := frame.inverse()
	var normals: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
	var tangents: Variant = arr[Mesh.ARRAY_TANGENT]
	var uvs: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
	var remap := {}
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var tg := PackedFloat32Array()
	var uv := PackedVector2Array()
	var out_idx := PackedInt32Array()
	for f: int in tris:
		for k in 3:
			var old: int = idx[f * 3 + k]
			if not remap.has(old):
				remap[old] = v.size()
				v.append(inv * (verts[old] - origin))
				n.append((inv * normals[old]).normalized())
				uv.append(uvs[old])
				if (
						tangents is PackedFloat32Array
						and (tangents as PackedFloat32Array).size() >= (old + 1) * 4
				):
					var tf := tangents as PackedFloat32Array
					var tv := (
							inv
							* Vector3(tf[old * 4], tf[old * 4 + 1], tf[old * 4 + 2])
					).normalized()
					tg.append_array([tv.x, tv.y, tv.z, tf[old * 4 + 3]])
			out_idx.append(int(remap[old]))
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = v
	a[Mesh.ARRAY_NORMAL] = n
	a[Mesh.ARRAY_TEX_UV] = uv
	if tg.size() == v.size() * 4:
		a[Mesh.ARRAY_TANGENT] = tg
	a[Mesh.ARRAY_INDEX] = out_idx
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
	m.surface_set_material(0, mat)
	return m


func _v(p: Vector3) -> Array:
	return [snappedf(p.x, 0.0001), snappedf(p.y, 0.0001), snappedf(p.z, 0.0001)]


func _finish() -> void:
	_rep["failures"] = _failures
	print("V2_WINGED_PARTS ", JSON.stringify(_rep))
	print("V2_WINGED_PARTS_RESULT checks=%d failures=%d" % [_checks, _failures.size()])
	for f: String in _failures:
		print("  FAIL: ", f)
	var out_dir: String = OS.get_environment("CHECK_OUT")
	if not out_dir.is_empty():
		var file := FileAccess.open(out_dir.path_join("result.json"), FileAccess.WRITE)
		if file != null:
			file.store_string(JSON.stringify({ "ok": _failures.is_empty(), "data": _rep }))
			file.close()
	quit(0 if _failures.is_empty() else 1)
