extends SceneTree
## D-41 hero armour builder. Produces:
##   assets/models/V2-MARINE/materials/*.tres   (editable materials)
##   assets/models/V2-MARINE/materials/v2_marine_grunge.png (triplanar wear map)
##   assets/models/V2-MARINE/V2-MARINE-armor.tscn (pieces authored in skeleton rest space, cm)
## Run: engine-cli check run --project <game> --script res://tools/build_v2_marine_armor.gd \
##        --headless --label D41-ARMOR-BUILD
## Pieces are primitive-built in T-pose skeleton space: 1 unit = 1 cm, +Y up, +Z forward,
## +X character-left. The silhouette follows the D41 target: high gorget framing a helmet,
## layered slab pauldrons, barrel chest + waisted abdomen, heavy thighs/greaves/sabaton boots,
## twin-exhaust backpack. Steel edging, rivets and originality-safe relics add the detail pass.
## No GW insignia: the chest relic is an original brass wing-and-cross.

const MODEL := "res://assets/models/V2-MARINE/V2-MARINE.glb"
const MAT_DIR := "res://assets/models/V2-MARINE/materials"
const OUT := "res://assets/models/V2-MARINE/V2-MARINE-armor.res"
const GRUNGE := "res://assets/models/V2-MARINE/materials/v2_marine_grunge.png"
const GRUNGE_TRES := "res://assets/models/V2-MARINE/materials/v2_marine_grunge.tres"

var mat: Dictionary = {}
var parts: Array[Dictionary] = []
var skeleton: Skeleton3D


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(MAT_DIR))
	_make_materials()
	var glb := (load(MODEL) as PackedScene).instantiate() as Node3D
	root.add_child(glb)
	await process_frame
	skeleton = glb.find_child("Skeleton3D", true, false) as Skeleton3D
	if skeleton == null:
		push_error("D41 armor: no Skeleton3D")
		quit(1)
		return
	_build_parts()
	_save_armor()
	print("D41_ARMOR_BUILD parts=%d" % parts.size())
	glb.queue_free()
	await process_frame
	quit()


# ---------------------------------------------------------------- materials

func _make_materials() -> void:
	var grunge := _make_grunge()
	# Dark, desaturated armour paint; four responses under one light:
	# gunmetal paint (soft broad specular), oxblood crimson paint (low metallic, warm-tinted),
	# bright steel edge (tight hot specular), black rubber (no specular). Albedos stay low so the
	# menu's warm candles cannot turn the red plates gold.
	mat["gunmetal"] = _mat("gunmetal", Color(0.160, 0.170, 0.190), 0.18, 0.42, grunge)
	mat["gunmetal_dark"] = _mat("gunmetal_dark", Color(0.085, 0.090, 0.102), 0.14, 0.55, grunge)
	mat["crimson"] = _mat("crimson", Color(0.235, 0.032, 0.038), 0.06, 0.46, grunge)
	mat["crimson_dark"] = _mat("crimson_dark", Color(0.125, 0.018, 0.022), 0.06, 0.55, grunge)
	mat["steel"] = _mat("steel", Color(0.430, 0.455, 0.500), 0.62, 0.24, grunge)
	mat["brass"] = _mat("brass", Color(0.640, 0.450, 0.150), 0.55, 0.32, grunge)
	mat["rubber"] = _mat("rubber", Color(0.014, 0.014, 0.017), 0.0, 0.93)
	mat["parchment"] = _mat("parchment", Color(0.46, 0.40, 0.28), 0.0, 0.95)
	mat["wax"] = _mat("wax", Color(0.22, 0.015, 0.015), 0.05, 0.58)
	# Emission must be set before _mat() saves the .tres: the packed .res references
	# these external resources, so anything assigned after the save never reaches it.
	mat["visor"] = _mat("visor", Color(0.30, 0.020, 0.018), 0.35, 0.20, null,
			Color(1.0, 0.06, 0.02), 0.5)
	mat["lamp"] = _mat("lamp", Color(0.85, 0.62, 0.28), 0.3, 0.3, null,
			Color(1.0, 0.62, 0.22), 1.5)


## Deterministic grey wear map. StandardMaterial3D multiplies it over albedo with triplanar
## mapping, so the primitive meshes (which carry no UVs) still get surface break-up.
func _make_grunge() -> ImageTexture:
	var noise := FastNoiseLite.new()
	noise.seed = 4114
	noise.frequency = 0.035
	noise.fractal_octaves = 4
	var img := Image.create(128, 128, false, Image.FORMAT_RGB8)
	for y in 128:
		for x in 128:
			var n := noise.get_noise_2d(float(x), float(y)) * 0.5 + 0.5
			var v := 0.66 + 0.34 * n
			img.set_pixel(x, y, Color(v, v, v))
	var tex := ImageTexture.create_from_image(img)
	tex.resource_name = "v2_marine_grunge"
	var err := ResourceSaver.save(tex, GRUNGE_TRES)
	tex.take_over_path(GRUNGE_TRES)
	print("D41_ARMOR_GRUNGE err=%d" % err)
	return tex


func _mat(id: String, color: Color, metallic: float, roughness: float, grunge: ImageTexture = null,
		emission: Color = Color(0, 0, 0), emission_energy: float = 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.resource_name = "v2_marine_" + id
	m.albedo_color = color
	m.metallic = metallic
	m.roughness = roughness
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
	if emission_energy > 0.0:
		m.emission_enabled = true
		m.emission = emission
		m.emission_energy_multiplier = emission_energy
	if grunge != null:
		m.albedo_texture = grunge
		m.uv1_triplanar = true
		m.uv1_scale = Vector3(1.7, 1.7, 1.7)
		m.uv1_triplanar_sharpness = 8.0
		m.texture_repeat = true
	var mat_path := MAT_DIR.path_join("v2_marine_%s.tres" % id)
	ResourceSaver.save(m, mat_path)
	m.take_over_path(mat_path)
	return m


# ---------------------------------------------------------------- primitive mesh helper

## Superellipsoid rounded box: p=1 sphere, p->0 sharp box. Flat outward normals.
func _rbox(size: Vector3, roundness: float, rings: int = 7, segs: int = 12) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var half := size * 0.5
	var e: float = clampf(roundness, 0.05, 1.0)
	var rows: Array = []
	for i in range(rings + 1):
		var theta := PI * float(i) / float(rings)
		var row: Array[Vector3] = []
		for j in range(segs):
			var phi := TAU * float(j) / float(segs)
			var d := Vector3(sin(theta) * cos(phi), cos(theta), sin(theta) * sin(phi))
			row.append(Vector3(
				signf(d.x) * pow(absf(d.x), e) * half.x,
				signf(d.y) * pow(absf(d.y), e) * half.y,
				signf(d.z) * pow(absf(d.z), e) * half.z
			))
		rows.append(row)
	for i in range(rings):
		for j in range(segs):
			var j2 := (j + 1) % segs
			var a: Vector3 = rows[i][j]
			var b: Vector3 = rows[i][j2]
			var c: Vector3 = rows[i + 1][j2]
			var d: Vector3 = rows[i + 1][j]
			_tri(st, a, b, c, Vector3.ZERO)
			_tri(st, a, c, d, Vector3.ZERO)
	return st.commit()


func _ellipsoid(radii: Vector3, rings: int = 9, segs: int = 16) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(rings):
		var t0 := PI * float(i) / float(rings)
		var t1 := PI * float(i + 1) / float(rings)
		for j in range(segs):
			var p0 := TAU * float(j) / float(segs)
			var p1 := TAU * float(j + 1) / float(segs)
			var a := Vector3(sin(t0) * cos(p0), cos(t0), sin(t0) * sin(p0)) * radii
			var b := Vector3(sin(t0) * cos(p1), cos(t0), sin(t0) * sin(p1)) * radii
			var c := Vector3(sin(t1) * cos(p1), cos(t1), sin(t1) * sin(p1)) * radii
			var d := Vector3(sin(t1) * cos(p0), cos(t1), sin(t1) * sin(p0)) * radii
			_tri_n(st, a, b, c, Vector3.ZERO, true)
			_tri_n(st, a, c, d, Vector3.ZERO, true)
	return st.commit()


func _dome(radii: Vector3, rings: int = 7, segs: int = 18) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(rings):
		var t0 := (PI * 0.5) * float(i) / float(rings)
		var t1 := (PI * 0.5) * float(i + 1) / float(rings)
		for j in range(segs):
			var p0 := TAU * float(j) / float(segs)
			var p1 := TAU * float(j + 1) / float(segs)
			var a := Vector3(sin(t0) * cos(p0), cos(t0), sin(t0) * sin(p0)) * radii
			var b := Vector3(sin(t0) * cos(p1), cos(t0), sin(t0) * sin(p1)) * radii
			var c := Vector3(sin(t1) * cos(p1), cos(t1), sin(t1) * sin(p1)) * radii
			var d := Vector3(sin(t1) * cos(p0), cos(t1), sin(t1) * sin(p0)) * radii
			_tri_n(st, a, b, c, Vector3.ZERO, true)
			_tri_n(st, a, c, d, Vector3.ZERO, true)
	return st.commit()


func _cylinder(a: Vector3, b: Vector3, r0: float, r1: float, segs: int = 10) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var axis := (b - a).normalized()
	var up := Vector3.UP if absf(axis.dot(Vector3.UP)) < 0.95 else Vector3.RIGHT
	var ex := up.cross(axis).normalized()
	var ez := axis.cross(ex).normalized()
	var mid := (a + b) * 0.5
	for j in range(segs):
		var p0 := TAU * float(j) / float(segs)
		var p1 := TAU * float(j + 1) / float(segs)
		var d0 := ex * cos(p0) + ez * sin(p0)
		var d1 := ex * cos(p1) + ez * sin(p1)
		_tri_n(st, a + d0 * r0, a + d1 * r0, b + d1 * r1, mid, true)
		_tri_n(st, a + d0 * r0, b + d1 * r1, b + d0 * r1, mid, true)
		_tri_n(st, a, a + d1 * r0, a + d0 * r0, mid, false)
		_tri_n(st, b, b + d0 * r1, b + d1 * r1, mid, false)
	return st.commit()


func _torus(center: Vector3, major: float, minor: float, axis: Vector3 = Vector3.UP, major_segs: int = 18, minor_segs: int = 7) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var ax := axis.normalized()
	var up := Vector3.UP if absf(ax.dot(Vector3.UP)) < 0.95 else Vector3.RIGHT
	var ex := up.cross(ax).normalized()
	var ez := ax.cross(ex).normalized()
	for i in range(major_segs):
		var u0 := TAU * float(i) / float(major_segs)
		var u1 := TAU * float(i + 1) / float(major_segs)
		for j in range(minor_segs):
			var v0 := TAU * float(j) / float(minor_segs)
			var v1 := TAU * float(j + 1) / float(minor_segs)
			var p := func(u: float, v: float) -> Vector3:
				var radial := ex * cos(u) + ez * sin(u)
				return radial * (major + minor * cos(v)) + ax * (minor * sin(v))
			_tri_n(st, p.call(u0, v0), p.call(u1, v0), p.call(u1, v1), center, true)
			_tri_n(st, p.call(u0, v0), p.call(u1, v1), p.call(u0, v1), center, true)
	return st.commit()


func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, center: Vector3) -> void:
	_tri_n(st, a, b, c, center, false)


func _tri_n(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, center: Vector3, smooth: bool) -> void:
	var n := (b - a).cross(c - a)
	if n.length_squared() < 0.0000001:
		return
	n = n.normalized()
	var centroid := (a + b + c) / 3.0
	if n.dot(centroid - center) < 0.0:
		n = -n
	if smooth:
		for p: Vector3 in [a, b, c]:
			var pn: Vector3 = p - center
			if pn.length_squared() > 0.000001:
				pn = pn.normalized()
			else:
				pn = n
			if pn.dot(n) < 0.0:
				pn = -pn
			st.set_normal(pn)
			st.add_vertex(p)
	else:
		for p: Vector3 in [a, b, c]:
			st.set_normal(n)
			st.add_vertex(p)


# ---------------------------------------------------------------- arc-band primitives (D42-HERO2)

## Flat-shaded triangle whose normal is forced to point away from `ref` (a point inside the solid).
func _tri_away(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, ref: Vector3) -> void:
	var n := (b - a).cross(c - a)
	if n.length_squared() < 0.0000001:
		return
	n = n.normalized()
	if n.dot((a + b + c) / 3.0 - ref) < 0.0:
		n = -n
	for p: Vector3 in [a, b, c]:
		st.set_normal(n)
		st.add_vertex(p)


func _quad_away(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, ref: Vector3) -> void:
	_tri_away(st, a, b, c, ref)
	_tri_away(st, a, c, d, ref)


## Hard-edged armour arc band: a section of a thick-walled, chamfered tube swept about the local
## X axis (the arm axis). Local angle 0 = +Y (up), positive angles rotate toward +Z (front).
## The cross-section is a rectangle with the two lateral outer corners cut by `chamfer`, so the
## top face is a bevelled flat, never a round tube. `hw0`/`hw1` (half width along X) and the X
## centre (`x0`/`x1`) taper along the arc, which lets a rim strip track the plate's lateral edge.
## Every face is flat shaded: the band reads as forged plate with corners.
func _arc_band(ri: float, ro: float, hw0: float, hw1: float, x0: float, x1: float,
		arc0: float, arc1: float, segs: int = 18, chamfer: float = 2.0,
		hw_mid: float = -1.0, x_mid: float = -999.0, end_thickness: float = 1.0) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rings: Array = []
	for i in range(segs + 1):
		var t := float(i) / float(segs)
		var a: float = lerpf(arc0, arc1, t)
		var hw: float = lerpf(hw0, hw1, t)
		var xc: float = lerpf(x0, x1, t)
		if hw_mid > 0.0:
			hw = lerpf(hw0, hw_mid, t * 2.0) if t < 0.5 else lerpf(hw_mid, hw1, (t - 0.5) * 2.0)
		if x_mid > -998.0:
			xc = lerpf(x0, x_mid, t * 2.0) if t < 0.5 else lerpf(x_mid, x1, (t - 0.5) * 2.0)
		var ch: float = minf(chamfer, hw * 0.55)
		# The plate is thick over the crown and thins to a rim lip at the cut ends, so the ends read
		# as a thin forged edge instead of a flat tube cross-section.
		var thick: float = (ro - ri) * lerpf(end_thickness, 1.0, sin(PI * t))
		var ri_t: float = ro - maxf(thick, 0.35)
		var d := Vector3(0, cos(a), sin(a))
		var profile: Array[Vector2] = [
			Vector2(xc - hw, ri_t), Vector2(xc - hw, ro - ch), Vector2(xc - hw + ch, ro),
			Vector2(xc + hw - ch, ro), Vector2(xc + hw, ro - ch), Vector2(xc + hw, ri_t),
		]
		var ring: Array[Vector3] = []
		for q: Vector2 in profile:
			ring.append(d * q.y + Vector3(q.x, 0, 0))
		rings.append(ring)
	# Six longitudinal faces: inner, two chamfers, top, two lateral faces.
	for i in range(segs):
		var t := (float(i) + 0.5) / float(segs)
		var a: float = lerpf(arc0, arc1, t)
		var rm: float = (rings[i][0].length() + rings[i][2].length()) * 0.5
		var ref := Vector3(0, cos(a), sin(a)) * rm
		for k in 6:
			var k2 := (k + 1) % 6
			_quad_away(st, rings[i][k], rings[i][k2], rings[i + 1][k2], rings[i + 1][k], ref)
	# Cut ends at both arc limits (the plate's hard front/back edges).
	for cap in [[0, arc0], [segs, arc1]]:
		var ring: Array = rings[cap[0]]
		var a: float = cap[1]
		var rr0: Vector3 = ring[0]
		var rr2: Vector3 = ring[2]
		var ref := Vector3(0, cos(a), sin(a)) * ((rr0.length() + rr2.length()) * 0.5)
		for k in range(1, 5):
			_tri_away(st, ring[0], ring[k + 1], ring[k], ref)
	return st.commit()


## Shoulder pivot shared by every arc plate of one side: on the arm axis, outboard of the chest,
## tipped so the outboard end of the plate drops. Matches the old slab tilt (-side * 0.12 rad).
func _shoulder_xform(side: float) -> Transform3D:
	var b := Basis.from_euler(Vector3(0, 0, -side * 0.12))
	return Transform3D(b, Vector3(side * 36.0, 147.0, 8.0))


## A point on a shoulder-centred arc, in skeleton rest space.
func _arc_point(xf: Transform3D, a: float, radius: float, x: float) -> Vector3:
	return xf * (Vector3(0, cos(a), sin(a)) * radius + Vector3(x, 0, 0))


## Rivets that follow an arc band's outer surface instead of a straight line.
func _arc_bolt_row(bone: StringName, xf: Transform3D, a0: float, a1: float, radius: float,
		x: float, count: int, r: float = 0.65) -> void:
	for i in count:
		var t := (float(i) + 0.5) / float(count)
		var a: float = lerpf(a0, a1, t)
		var p := _arc_point(xf, a, radius, x)
		var n := (xf.basis * Vector3(0, cos(a), sin(a))).normalized()
		_rivet(bone, p, n, r)


# ---------------------------------------------------------------- part authoring

func _add(bone: StringName, mesh: ArrayMesh, xform: Transform3D, material: StringName, part_name: String) -> void:
	parts.append({
		"bone": bone,
		"mesh": mesh,
		"xform": xform,
		"material": material,
		"name": part_name,
	})


## Add a rounded box centred at `pos`, optionally rotated by `basis` and with per-axis size.
func _box(bone: StringName, pos: Vector3, size: Vector3, material: StringName, part_name: String, rot: Vector3 = Vector3.ZERO, roundness: float = 0.28, rings: int = 8, segs: int = 16) -> void:
	var b := Basis.from_euler(rot)
	_add(bone, _rbox(size, roundness, rings, segs), Transform3D(b, pos), material, part_name)


func _cyl(bone: StringName, a: Vector3, b: Vector3, r0: float, r1: float, material: StringName, part_name: String, segs: int = 10) -> void:
	var mid := (a + b) * 0.5
	_add(bone, _cylinder(a - mid, b - mid, r0, r1, segs), Transform3D(Basis(), mid), material, part_name)


func _torus_part(bone: StringName, center: Vector3, major: float, minor: float, material: StringName, part_name: String, axis: Vector3 = Vector3.UP, major_segs: int = 22, minor_segs: int = 7) -> void:
	_add(bone, _torus(center, major, minor, axis, major_segs, minor_segs), Transform3D(Basis(), center), material, part_name)


func _rivet(bone: StringName, pos: Vector3, normal: Vector3, r: float, material: StringName = &"steel") -> void:
	var n := normal.normalized()
	_cyl(bone, pos - n * 0.2, pos + n * r * 1.5, r, r * 0.66, material, "rivet", 6)


func _bolt_row(bone: StringName, from: Vector3, to: Vector3, normal: Vector3, count: int, r: float = 0.7) -> void:
	for i in count:
		var t := (float(i) + 0.5) / float(count)
		_rivet(bone, from.lerp(to, t), normal, r)


## A plate with a proud steel edge strip along its lower rim; the D41 signature detail.
func _edge_plate(bone: StringName, pos: Vector3, size: Vector3, material: StringName, part_name: String,
		rot: Vector3 = Vector3.ZERO, roundness: float = 0.28, trim: float = 2.2) -> void:
	_box(bone, pos, size, material, part_name, rot, roundness, 8, 18)
	var b := Basis.from_euler(rot)
	var low := pos + b * Vector3(0, -size.y * 0.5 + trim * 0.6, size.z * 0.5 * 0.55)
	_box(bone, low, Vector3(size.x * 1.02, trim, size.z * 0.30), &"steel", part_name + "_edge", rot, 0.2, 5, 8)


## Small flat wing blade (three feathers) used by the original chest relic.
func _wing(bone: StringName, base_x: float, y: float, z: float, side: float, step: float, length: float, rise: float) -> void:
	_box(bone, Vector3(side * (base_x + step * 3.6), y + rise, z), Vector3(length, 2.0, 1.4), &"brass", "crest_feather", Vector3(0, 0, side * (0.10 + step * 0.07)), 0.2, 5, 8)


func _build_parts() -> void:
	# ============================================================ pelvis / belt / tassets
	_box(&"Hips", Vector3(0, 101, 13), Vector3(44, 22, 34), &"gunmetal_dark", "pelvis", Vector3.ZERO, 0.26, 8, 18)
	_box(&"Hips", Vector3(0, 95, 29), Vector3(19, 17, 8), &"crimson", "codpiece", Vector3(0.06, 0, 0), 0.3)
	_box(&"Hips", Vector3(0, 86, 29), Vector3(20, 3, 8), &"steel", "codpiece_edge", Vector3.ZERO, 0.2, 5, 8)
	_box(&"Hips", Vector3(0, 108, 13), Vector3(46, 9, 35), &"rubber", "belt", Vector3.ZERO, 0.3, 7, 16)
	_box(&"Hips", Vector3(0, 112.5, 13), Vector3(45, 2.6, 34), &"steel", "belt_rim", Vector3.ZERO, 0.18, 5, 10)
	_box(&"Hips", Vector3(0, 108, 31), Vector3(15, 8, 5), &"brass", "buckle", Vector3.ZERO, 0.22)
	_box(&"Hips", Vector3(0, 108, 33.6), Vector3(5, 4, 2.4), &"visor", "buckle_gem", Vector3.ZERO, 0.2, 5, 8)
	for side in [-1.0, 1.0]:
		var x: float = float(side)
		# Front tassets: layered plates flaring over the thigh.
		_edge_plate(&"Hips", Vector3(x * 15.5, 93, 27.5), Vector3(16, 25, 6), &"crimson", "tasset_front",
			Vector3(0, x * -0.12, x * 0.05), 0.3, 2.6)
		_box(&"Hips", Vector3(x * 15.5, 103, 27.8), Vector3(16.5, 3.2, 6.4), &"steel", "tasset_top", Vector3(0, x * -0.12, x * 0.05), 0.2, 5, 8)
		_bolt_row(&"Hips", Vector3(x * 9.6, 101, 31.2), Vector3(x * 21.4, 101, 31.2), Vector3.BACK, 3, 0.55)
		# Side tassets: bigger, angled outward, hide the hip joint.
		_edge_plate(&"Hips", Vector3(x * 24.5, 93, 11), Vector3(8, 23, 28), &"crimson", "tasset_side",
			Vector3(0, 0, x * 0.10), 0.3, 2.6)
		_box(&"Hips", Vector3(x * 24.5, 104, 11), Vector3(8.6, 3, 29), &"steel", "tasset_side_top", Vector3(0, 0, x * 0.10), 0.2, 5, 8)
		_bolt_row(&"Hips", Vector3(x * 22.4, 84, 22), Vector3(x * 22.4, 84, 0), Vector3.RIGHT * x, 3, 0.55)
	# ============================================================ abdomen (waisted)
	_box(&"Spine02", Vector3(0, 116, 13), Vector3(36, 17, 31), &"rubber", "abdomen", Vector3.ZERO, 0.34, 8, 18)
	for i in 4:
		var h := 108.5 + i * 4.6
		var w := 34.0 - absf(float(i) - 1.2) * 2.2
		_box(&"Spine02", Vector3(0, h, 14 + i * 0.35), Vector3(w, 3.6, 29), &"gunmetal_dark", "ab_rib", Vector3.ZERO, 0.2, 5, 12)
	# Side cinch straps at the waist.
	for side in [-1.0, 1.0]:
		_box(&"Spine02", Vector3(float(side) * 17.5, 115, 13), Vector3(5, 16, 27), &"gunmetal_dark", "waist_side", Vector3.ZERO, 0.25)
		_box(&"Spine02", Vector3(float(side) * 18.6, 115, 13), Vector3(2, 3, 25), &"steel", "waist_band", Vector3.ZERO, 0.2, 5, 8)
	# ============================================================ chest (barrel + gorget)
	_box(&"Spine", Vector3(0, 135.5, 12), Vector3(62, 37, 45), &"gunmetal", "chest", Vector3.ZERO, 0.34, 10, 22)
	_box(&"Spine", Vector3(0, 150, 12), Vector3(53, 15, 41), &"gunmetal", "upper_chest", Vector3.ZERO, 0.32)
	# Angled pectoral slabs that read as separate armour, not one tube.
	for side in [-1.0, 1.0]:
		var x: float = float(side)
		_box(&"Spine", Vector3(x * 15.5, 141, 31), Vector3(25, 22, 9), &"gunmetal_dark", "pectoral",
			Vector3(0, x * 0.10, x * 0.10), 0.28, 8, 18)
		_box(&"Spine", Vector3(x * 15.5, 152.5, 29.5), Vector3(26, 4.6, 10), &"steel", "pectoral_collar",
			Vector3(0, x * 0.10, x * 0.16), 0.2, 5, 8)
		_bolt_row(&"Spine", Vector3(x * 6, 131, 35.4), Vector3(x * 25, 131, 33.4), Vector3.BACK, 4, 0.6)
		_box(&"Spine", Vector3(x * 31, 136, 12), Vector3(5, 32, 34), &"gunmetal_dark", "rib_side", Vector3(0, 0, x * 0.10), 0.3)
		_bolt_row(&"Spine", Vector3(x * 33.2, 150, 27), Vector3(x * 33.2, 150, -3), Vector3.RIGHT * x, 4, 0.6)
	# Central plastron.
	_box(&"Spine", Vector3(0, 136, 34.5), Vector3(31, 27, 7), &"gunmetal_dark", "plastron", Vector3.ZERO, 0.24, 8, 18)
	_box(&"Spine", Vector3(0, 149.5, 34.5), Vector3(33, 3.4, 8), &"steel", "plastron_top", Vector3.ZERO, 0.2, 5, 8)
	_box(&"Spine", Vector3(0, 123, 34.5), Vector3(31, 3, 8), &"steel", "plastron_bottom", Vector3.ZERO, 0.2, 5, 8)
	# Original relic on a recessed black backing (no GW aquila): a bright brass cross flanked by
	# three-feather wings, lit by a glowing gem. The dark plate behind it is what makes the brass
	# read as a separate object at menu distance instead of mud on the plastron.
	_box(&"Spine", Vector3(0, 138.5, 38.2), Vector3(27, 23, 1.8), &"rubber", "crest_backing", Vector3.ZERO, 0.16, 5, 10)
	_box(&"Spine", Vector3(0, 138, 39.8), Vector3(4.6, 20.5, 2.4), &"brass", "crest_cross_v", Vector3.ZERO, 0.2, 5, 8)
	_box(&"Spine", Vector3(0, 143.4, 40.2), Vector3(7.2, 3.8, 2.6), &"brass", "crest_cross_h", Vector3.ZERO, 0.2, 5, 8)
	for side in [-1.0, 1.0]:
		var s: float = float(side)
		_wing(&"Spine", 9, 141.5, 39.6, s, 0.0, 9, 0.0)
		_wing(&"Spine", 9, 141.5, 39.6, s, 1.0, 10.5, -2.4)
		_wing(&"Spine", 9, 141.5, 39.6, s, 2.0, 11.5, -4.8)
		_box(&"Spine", Vector3(s * 24.5, 135.5, 39.8), Vector3(4.4, 2.2, 1.6), &"steel", "crest_wing_tip",
			Vector3(0, 0, s * 0.26), 0.2, 5, 8)
		_bolt_row(&"Spine", Vector3(s * 3, 148.6, 39.6), Vector3(s * 12, 148.6, 39.6), Vector3.BACK, 2, 0.55)
	_box(&"Spine", Vector3(0, 132.6, 40.2), Vector3(5.8, 5.8, 2.8), &"visor", "crest_gem", Vector3.ZERO, 0.22, 6, 10)
	# Purity seals (three on the chest's right side).
	for i in 3:
		var sx := -8.0 + i * 3.2
		var sy := 128.5 - float(i) * 2.6
		_box(&"Spine", Vector3(sx, sy, 40.4), Vector3(3.0, 11, 0.9), &"parchment", "purity_seal",
			Vector3(0, 0, 0.10 - i * 0.03), 0.15, 5, 8)
		_cyl(&"Spine", Vector3(sx, sy + 5.2, 41.0), Vector3(sx, sy + 5.2, 42.4), 2.0, 1.7, &"wax", "seal", 8)
	# High gorget: a raised armoured collar that frames the helmet.
	_box(&"Spine", Vector3(0, 156, 4), Vector3(40, 17, 16), &"gunmetal", "collar_back", Vector3.ZERO, 0.30, 8, 18)
	_box(&"Spine", Vector3(0, 164.2, 4), Vector3(38, 3.4, 15), &"steel", "collar_top", Vector3.ZERO, 0.2, 5, 10)
	for side in [-1.0, 1.0]:
		var xc: float = float(side)
		_box(&"Spine", Vector3(xc * 17.5, 156.5, 11), Vector3(10, 16, 22), &"gunmetal_dark", "collar_wing",
			Vector3(0, 0, xc * 0.24), 0.30, 8, 18)
		_box(&"Spine", Vector3(xc * 19.8, 163, 11), Vector3(8, 2.8, 23), &"steel", "collar_wing_top",
			Vector3(0, 0, xc * 0.24), 0.2, 5, 8)
		_bolt_row(&"Spine", Vector3(xc * 14, 159, 22), Vector3(xc * 26, 159, 22), Vector3.BACK, 3, 0.6)
		# Neck seal ring segments.
		_box(&"Spine", Vector3(xc * 15, 151, 20), Vector3(10, 6, 8), &"steel", "gorget_front", Vector3(0, 0, xc * 0.3), 0.3)
	_torus_part(&"Spine", Vector3(0, 150, 12), 16.5, 3.4, &"steel", "gorget_ring", Vector3.UP, 26, 8)
	_cyl(&"Spine", Vector3(0, 142, 11), Vector3(0, 151.5, 11), 9.0, 8.2, &"rubber", "neck_seal", 14)
	for i in 6:
		var a := TAU * float(i) / 6.0
		_rivet(&"Spine", Vector3(cos(a) * 16.5, 150, 12 + sin(a) * 16.5), Vector3(0, 0.4, sin(a)), 0.55)
	# ============================================================ backpack (twin stacks)
	_edge_plate(&"Spine", Vector3(0, 136, -13), Vector3(50, 45, 26), &"gunmetal_dark", "backpack",
		Vector3.ZERO, 0.30, 2.4)
	_box(&"Spine", Vector3(0, 160, -13), Vector3(45, 8, 23), &"steel", "backpack_top", Vector3.ZERO, 0.24)
	_box(&"Spine", Vector3(0, 115, -13), Vector3(44, 6, 24), &"gunmetal", "backpack_bottom", Vector3.ZERO, 0.24)
	for side in [-1.0, 1.0]:
		var x: float = float(side)
		_cyl(&"Spine", Vector3(x * 15, 158, -13), Vector3(x * 15, 180, -13), 7.0, 6.4, &"gunmetal", "exhaust", 12)
		_cyl(&"Spine", Vector3(x * 15, 179.4, -13), Vector3(x * 15, 184, -13), 6.6, 5.6, &"steel", "exhaust_cap", 12)
		_cyl(&"Spine", Vector3(x * 15, 184.0, -13), Vector3(x * 15, 184.6, -13), 5.4, 4.6, &"rubber", "exhaust_mouth", 12)
		_torus_part(&"Spine", Vector3(x * 15, 173, -13), 6.3, 1.5, &"brass", "exhaust_ring", Vector3.UP, 16, 6)
		_torus_part(&"Spine", Vector3(x * 15, 163, -13), 6.4, 1.3, &"steel", "exhaust_ring_low", Vector3.UP, 16, 6)
		_box(&"Spine", Vector3(x * 25, 136, -13), Vector3(5, 32, 19), &"rubber", "pack_vent", Vector3.ZERO, 0.25)
		for i in 3:
			_box(&"Spine", Vector3(x * 27.2, 127 + i * 8, -13), Vector3(2.2, 2.2, 17), &"steel", "vent_fin", Vector3.ZERO, 0.2, 5, 8)
		_cyl(&"Spine", Vector3(x * 21, 152, -10), Vector3(x * 12, 149, 3), 2.2, 2.2, &"rubber", "hose", 8)
		_cyl(&"Spine", Vector3(x * 21, 120, -10), Vector3(x * 15, 114, 3), 2.5, 2.5, &"rubber", "hose_low", 8)
	# ============================================================ helmet (cradled in the gorget)
	_add(&"Head", _ellipsoid(Vector3(15.2, 17.0, 16.4), 12, 24), Transform3D(Basis(), Vector3(0, 180, 19)), &"gunmetal", "helm_dome")
	_box(&"Head", Vector3(0, 176, 9), Vector3(27, 24, 22), &"gunmetal_dark", "helm_back", Vector3.ZERO, 0.4, 8, 18)
	# Faceplate: broad jaw under a heavy brow; a black recessed eye band separates the two planes
	# so the red lenses read from across the menu instead of blending into a grey face.
	_box(&"Head", Vector3(0, 172.5, 30.5), Vector3(23.5, 21.5, 8), &"gunmetal", "faceplate", Vector3.ZERO, 0.24, 8, 18)
	_box(&"Head", Vector3(0, 181.4, 31.6), Vector3(29, 6.2, 11), &"steel", "brow", Vector3(-0.13, 0, 0), 0.20, 6, 12)
	_box(&"Head", Vector3(0, 177.8, 35.4), Vector3(22, 2.0, 2.2), &"steel", "brow_lip", Vector3(-0.06, 0, 0), 0.18, 5, 8)
	_box(&"Head", Vector3(0, 175.6, 35.2), Vector3(19, 5.6, 2.4), &"rubber", "eye_recess", Vector3.ZERO, 0.18, 5, 10)
	for side in [-1.0, 1.0]:
		var x: float = float(side)
		# A05: two narrow slits (pair spans ~0.11 m, 0.02 m tall), not one wide red bar.
		_box(&"Head", Vector3(x * 3.4, 175.7, 36.0), Vector3(5.2, 2.0, 1.6), &"visor", "eye_lens",
			Vector3(0, x * -0.10, x * 0.05), 0.18, 5, 10)
		_box(&"Head", Vector3(x * 9.4, 181.0, 33.6), Vector3(5.4, 2.0, 2.8), &"steel", "brow_rivet", Vector3.ZERO, 0.2, 5, 8)
		_box(&"Head", Vector3(x * 11.8, 168.5, 24.5), Vector3(7.2, 13, 14), &"gunmetal_dark", "cheek",
			Vector3(0, 0, x * 0.06), 0.3, 7, 14)
		# Temple trim: a proud steel line from the brow to the ear vent.
		_box(&"Head", Vector3(x * 12.6, 177.2, 28.4), Vector3(2.2, 11, 2.4), &"steel", "temple_trim",
			Vector3(0, 0, x * 0.12), 0.2, 5, 8)
		_cyl(&"Head", Vector3(x * 13.6, 173.2, 20), Vector3(x * 17.2, 173.2, 20), 4.6, 4.6, &"steel", "ear_vent", 10)
		_cyl(&"Head", Vector3(x * 17.1, 173.2, 20), Vector3(x * 17.5, 173.2, 20), 3.0, 2.6, &"rubber", "ear_vent_hole", 10)
		_torus_part(&"Head", Vector3(x * 16.4, 173.2, 20), 3.4, 1.0, &"brass", "ear_ring", Vector3.RIGHT, 12, 5)
		_cyl(&"Head", Vector3(x * 14.6, 167.4, 23.6), Vector3(x * 16.6, 171.6, 20.6), 1.6, 1.6, &"rubber", "cheek_pipe", 8)
	# Grille / mouth vents between steel side pillars.
	_box(&"Head", Vector3(0, 166.8, 33.6), Vector3(15, 10.5, 4.4), &"rubber", "grille", Vector3.ZERO, 0.25, 6, 12)
	for i in 4:
		_box(&"Head", Vector3(0, 162.9 + i * 2.6, 35.9), Vector3(13.5, 1.1, 1.0), &"steel", "grille_bar", Vector3.ZERO, 0.2, 4, 8)
	_box(&"Head", Vector3(0, 161.6, 33.4), Vector3(16, 2.6, 4.6), &"steel", "jaw_rim", Vector3.ZERO, 0.2, 5, 10)
	_box(&"Head", Vector3(0, 173.6, 34.8), Vector3(3.2, 11, 2.2), &"steel", "nasal", Vector3.ZERO, 0.2, 5, 8)
	# Crest: a three-piece dorsal fin over the crown (no chapter badge).
	_box(&"Head", Vector3(0, 191.8, 19), Vector3(4.8, 7.2, 18), &"gunmetal_dark", "crest_fin", Vector3(0.28, 0, 0), 0.2, 6, 12)
	_box(&"Head", Vector3(0, 188.2, 31.4), Vector3(5.4, 5.0, 9), &"steel", "crest_fin_front", Vector3(0.55, 0, 0), 0.2, 5, 10)
	_box(&"Head", Vector3(0, 194.2, 12.4), Vector3(4.0, 5.6, 10), &"gunmetal_dark", "crest_fin_rear", Vector3(-0.22, 0, 0), 0.22, 5, 10)
	_bolt_row(&"Head", Vector3(-13, 186.4, 27), Vector3(13, 186.4, 27), Vector3.BACK, 5, 0.55)
	# ============================================================ pauldrons (two concentric arc plates)
	# D42-HERO2: hard-edged arc bands swept about the shoulder axis replace the slab. A dark shoulder
	# socket fills the inside so the plates read as armour laid over the joint, not as an open tube.
	# The big outer lame tapers toward its cut front/back ends, a smaller inner lame steps out below
	# it, a 2 cm bright steel rim follows the outboard lateral edge, and a 1-2 cm shadow slot is left
	# between the inner plate and the socket. Chamfered lateral edges cut the top face flat; every
	# face is flat shaded, so the corners stay hard. Rivets, lamp and purity seal ride on the arcs.
	for side in [-1.0, 1.0]:
		var x: float = float(side)
		var bone: StringName = &"LeftShoulder" if x > 0 else &"RightShoulder"
		var arm_bone: StringName = &"LeftArm" if x > 0 else &"RightArm"
		var xf := _shoulder_xform(x)
		# Under-riser connects the plates to the gorget and hides the joint.
		_box(bone, Vector3(x * 26, 155.5, 9), Vector3(13, 15, 28), &"gunmetal_dark", "pauldron_riser",
			Vector3(0, 0, -x * 0.12), 0.35)
		# Dark shoulder socket inside the arc: the shadow gap between it and the inner plate is what
		# separates the pauldron from the upper arm instead of an open hollow tube.
		_add(bone, _ellipsoid(Vector3(15.5, 18.0, 19.0), 9, 16),
			Transform3D(Basis(), Vector3(x * 34.0, 148.0, 8.0)), &"gunmetal_dark", "pauldron_socket")
		# Inner (lower) lame: smaller radius but a wider sweep so its cut ends step out under the big
		# plate; its lateral width tapers toward those ends.
		_add(bone, _arc_band(17.0, 21.8, 11.0, 11.0, 0, 0, -2.30, 2.30, 22, 1.5, 16.0, -999.0, 0.30),
			xf, &"crimson_dark", "pauldron_lower")
		# Bright steel lip on the exposed lower edge of the inner lame, front and back.
		_add(bone, _arc_band(21.6, 22.4, 11.5, 11.5, 0, 0, 1.72, 2.34, 8, 0.4),
			xf, &"steel", "pauldron_lower_lip_front")
		_add(bone, _arc_band(21.6, 22.4, 11.5, 11.5, 0, 0, -2.34, -1.72, 8, 0.4),
			xf, &"steel", "pauldron_lower_lip_back")
		# Outer (big) lame: wraps from below the arm, over the crown, to below the arm on the other
		# side, so the cut ends face down into shadow and the front shows the curved plate. Widest
		# over the crown, cut back toward the front/back ends.
		_add(bone, _arc_band(19.0, 26.0, 12.5, 12.5, 0, 0, -1.95, 1.95, 24, 2.4, 17.5, -999.0, 0.22),
			xf, &"crimson", "pauldron_shell")
		# One 2 cm bright steel rim wrapping the outboard lateral edge, tracking the plate taper.
		_add(bone, _arc_band(18.8, 26.2, 1.2, 1.2, x * 11.3, x * 11.3, -1.95, 1.95, 24, 0.6,
			1.2, x * 16.3, 0.35),
			xf, &"steel", "pauldron_rim")
		# Rivet rows follow the arc: one high on the crown, one along the outboard shoulder.
		_arc_bolt_row(bone, xf, -0.85, 1.00, 26.2, x * 6.0, 5, 0.7)
		_arc_bolt_row(bone, xf, -1.50, 1.50, 26.2, x * 10.5, 6, 0.6)
		# Shoulder lamp (character right) / purity seal (character left).
		if x < 0:
			_cyl(bone, Vector3(x * 54.0, 169, 14), Vector3(x * 59.5, 169, 14), 4.4, 4.0, &"steel", "lamp_housing", 10)
			_cyl(bone, Vector3(x * 59.1, 169, 14), Vector3(x * 59.8, 169, 14), 3.4, 3.0, &"lamp", "lamp_lens", 10)
		else:
			_box(bone, Vector3(x * 42, 165.0, 30.0), Vector3(3.4, 12.5, 1.2), &"parchment", "pauldron_seal",
				Vector3(0, 0, 0.14), 0.15, 5, 8)
			_cyl(bone, Vector3(x * 42, 170.9, 30.6), Vector3(x * 42, 170.9, 32.0), 2.0, 1.7, &"wax", "pauldron_wax", 8)
		# -------------------------------------------------------- upper arm / elbow
		_cyl(arm_bone, Vector3(x * 28, 146, 8), Vector3(x * 39, 146, 8), 10.0, 9.0, &"rubber", "shoulder_joint", 12)
		_box(arm_bone, Vector3(x * 45, 146, 8), Vector3(23, 25, 27), &"crimson", "upper_arm", Vector3(0, 0, x * 0.04), 0.42, 8, 18)
		_box(arm_bone, Vector3(x * 51.5, 146, 8), Vector3(5, 26, 28), &"steel", "upper_arm_band", Vector3.ZERO, 0.24)
		_bolt_row(arm_bone, Vector3(x * 40, 157, 18), Vector3(x * 49, 157, 18), Vector3.BACK, 3, 0.6)
		var fb: StringName = &"LeftForeArm" if x > 0 else &"RightForeArm"
		_cyl(fb, Vector3(x * 55, 142, 8), Vector3(x * 61, 139, 8), 8.4, 8.2, &"rubber", "elbow_joint", 12)
		_box(fb, Vector3(x * 59, 139, 9), Vector3(11, 14, 19), &"steel", "elbow_cop", Vector3(0, 0, x * -0.2), 0.4)
		# -------------------------------------------------------- vambrace / gauntlet
		_edge_plate(fb, Vector3(x * 69, 136.5, 8), Vector3(31, 24, 29), &"gunmetal", "vambrace", Vector3(0, 0, x * -0.06), 0.36, 2.6)
		_box(fb, Vector3(x * 69, 139, 22.4), Vector3(21, 9, 4), &"crimson", "vambrace_plate", Vector3(0, 0, x * -0.06), 0.28)
		_box(fb, Vector3(x * 69, 143, 22.4), Vector3(21.5, 2.2, 4.4), &"steel", "vambrace_plate_rim", Vector3(0, 0, x * -0.06), 0.2, 5, 8)
		_cyl(fb, Vector3(x * 55, 137, 8), Vector3(x * 61, 136.5, 8), 8.6, 8.2, &"steel", "vambrace_ring", 12)
		_bolt_row(fb, Vector3(x * 62, 146, 19), Vector3(x * 79, 146, 19), Vector3.BACK, 3, 0.6)
		var hb: StringName = &"LeftHand" if x > 0 else &"RightHand"
		_cyl(hb, Vector3(x * 82, 135, 9), Vector3(x * 85.6, 134.7, 9.4), 7.0, 6.4, &"rubber", "wrist", 12)
		# D42: proud steel wrist ring + rivets break the single-box hand read.
		_torus_part(hb, Vector3(x * 84.4, 134.9, 9.2), 7.0, 1.5, &"steel", "wrist_ring", Vector3.RIGHT, 16, 6)
		_bolt_row(hb, Vector3(x * 84.4, 140.4, 9.2), Vector3(x * 84.4, 129.4, 9.2), Vector3.RIGHT * x, 3, 0.5)
		# Palm block and a separate, smaller knuckle block: a taper instead of one big cube.
		_box(hb, Vector3(x * 91, 134.2, 9.8), Vector3(14, 17, 20), &"gunmetal", "palm", Vector3(0, 0, x * 0.06), 0.40, 7, 16)
		_box(hb, Vector3(x * 97, 135.2, 10.6), Vector3(12, 14, 18), &"gunmetal_dark", "knuckle_block", Vector3(0, 0, x * 0.10), 0.34, 6, 14)
		# Back-of-hand armour plate with a steel cap; finger ridges below it.
		_box(hb, Vector3(x * 93.5, 142.4, 14), Vector3(13, 3.2, 17), &"steel", "hand_back_plate", Vector3(0, 0, x * 0.14), 0.22, 5, 10)
		_box(hb, Vector3(x * 98.6, 142.0, 14.4), Vector3(4.4, 2.6, 15), &"crimson", "hand_plate_tip", Vector3(0, 0, x * 0.14), 0.2, 5, 8)
		for i in 3:
			_box(hb, Vector3(x * 100, 131.6 + i * 2.4, 14.4), Vector3(5.2, 1.6, 6.4), &"steel", "finger_plate", Vector3.ZERO, 0.2, 5, 8)
	# ============================================================ legs (heavy)
	for side in [-1.0, 1.0]:
		var x: float = float(side)
		var thigh: StringName = &"LeftUpLeg" if x > 0 else &"RightUpLeg"
		var shin: StringName = &"LeftLeg" if x > 0 else &"RightLeg"
		var foot: StringName = &"LeftFoot" if x > 0 else &"RightFoot"
		_add(thigh, _ellipsoid(Vector3(10.5, 10.5, 10.5), 9, 14), Transform3D(Basis(), Vector3(x * 13, 97, 14)), &"rubber", "hip_joint")
		_edge_plate(thigh, Vector3(x * 17, 79, 17), Vector3(31, 44, 35), &"gunmetal", "thigh",
			Vector3(0, x * 0.05, x * -0.04), 0.40, 2.8)
		_box(thigh, Vector3(x * 17, 80, 35.4), Vector3(22, 31, 5.5), &"crimson", "thigh_plate",
			Vector3(0, x * 0.04, x * -0.04), 0.3)
		_box(thigh, Vector3(x * 17, 66, 35.8), Vector3(23, 2.6, 5.8), &"steel", "thigh_plate_edge", Vector3.ZERO, 0.2, 5, 8)
		_box(thigh, Vector3(x * 31.5, 80, 16), Vector3(8, 34, 28), &"crimson_dark", "thigh_side",
			Vector3(0, 0, x * -0.10), 0.35)
		_box(thigh, Vector3(x * 17, 96, 18), Vector3(22, 5, 24), &"steel", "thigh_band", Vector3.ZERO, 0.24)
		_bolt_row(thigh, Vector3(x * 7, 62, 33), Vector3(x * 27, 62, 33), Vector3.BACK, 4, 0.6)
		# Knee cop over the joint.
		_add(shin, _ellipsoid(Vector3(9.5, 9.5, 9.5), 9, 14), Transform3D(Basis(), Vector3(x * 21, 59, 22)), &"rubber", "knee_joint")
		_box(shin, Vector3(x * 21, 58.5, 32), Vector3(21, 16, 9), &"crimson", "knee_cop", Vector3(0, 0, x * -0.04), 0.32)
		_box(shin, Vector3(x * 21, 65, 32.6), Vector3(17, 3.2, 8), &"steel", "knee_trim", Vector3.ZERO, 0.2, 5, 8)
		_bolt_row(shin, Vector3(x * 13, 54, 35.4), Vector3(x * 29, 54, 35.4), Vector3.BACK, 3, 0.55)
		_box(shin, Vector3(x * 31, 59, 22), Vector3(6, 12, 19), &"steel", "knee_side", Vector3.ZERO, 0.3)
		# Greave: front plate over a dark shell, with a thick steel ankle rim.
		_edge_plate(shin, Vector3(x * 22.5, 37, 19), Vector3(29, 40, 33), &"gunmetal", "greave",
			Vector3.ZERO, 0.38, 2.8)
		_box(shin, Vector3(x * 22.5, 38, 36.4), Vector3(21, 31, 5.5), &"crimson", "greave_plate", Vector3.ZERO, 0.3)
		_box(shin, Vector3(x * 22.5, 23, 36.8), Vector3(22, 2.6, 5.8), &"steel", "greave_plate_edge", Vector3.ZERO, 0.2, 5, 8)
		_box(shin, Vector3(x * 22, 53, 31), Vector3(19, 4, 8), &"steel", "greave_top", Vector3.ZERO, 0.24)
		_bolt_row(shin, Vector3(x * 13, 27, 34.6), Vector3(x * 32, 27, 34.6), Vector3.BACK, 3, 0.55)
		# Sabaton boot: big, square toe, separate sole and heel.
		_cyl(foot, Vector3(x * 24, 21, 18), Vector3(x * 24, 13, 18), 7.6, 8.2, &"rubber", "ankle", 12)
		_edge_plate(foot, Vector3(x * 24, 9.5, 29), Vector3(33, 21, 43), &"gunmetal", "boot", Vector3.ZERO, 0.30, 2.4)
		_box(foot, Vector3(x * 24, 9, 46), Vector3(28, 14, 18), &"gunmetal_dark", "toe_cap", Vector3.ZERO, 0.28)
		_box(foot, Vector3(x * 24, 13, 52.6), Vector3(27, 3.2, 5), &"steel", "toe_trim", Vector3.ZERO, 0.2, 5, 8)
		_box(foot, Vector3(x * 24, 2, 31), Vector3(35, 4.4, 48), &"rubber", "sole", Vector3.ZERO, 0.2, 6, 12)
		_box(foot, Vector3(x * 24, 0.6, 31), Vector3(35.4, 1.6, 48.4), &"gunmetal_dark", "sole_rim", Vector3.ZERO, 0.18, 5, 10)
		_bolt_row(foot, Vector3(x * 14, 13, 44.8), Vector3(x * 34, 13, 44.8), Vector3.BACK, 3, 0.55)


# ---------------------------------------------------------------- scene output

## One MeshInstance3D per bone, one surface per material. Keeps the draw-call budget low while
## every piece is still rigidly attached to the same bone, so the silhouette and the follow
## behaviour are identical. (206 loose pieces -> ~20 nodes / ~60 surfaces.)
func _save_armor() -> void:
	var by_bone: Dictionary = {}
	for p in parts:
		var bone: StringName = p["bone"]
		if not by_bone.has(bone):
			by_bone[bone] = {}
		var mats: Dictionary = by_bone[bone]
		var mkey: StringName = p["material"]
		if not mats.has(mkey):
			mats[mkey] = []
		(mats[mkey] as Array).append(p)
	var scene_root := Node3D.new()
	scene_root.name = "V2MarineArmor"
	var total_surfaces := 0
	var bone_names: Array = by_bone.keys()
	bone_names.sort()
	for bone: StringName in bone_names:
		var mats: Dictionary = by_bone[bone]
		var merged := ArrayMesh.new()
		merged.resource_name = "v2_marine_%s" % String(bone)
		var mat_keys: Array = mats.keys()
		mat_keys.sort()
		for mkey: StringName in mat_keys:
			var st := SurfaceTool.new()
			st.begin(Mesh.PRIMITIVE_TRIANGLES)
			for p: Dictionary in mats[mkey]:
				st.append_from(p["mesh"] as Mesh, 0, p["xform"] as Transform3D)
			var surface_mesh := st.commit()
			if surface_mesh == null:
				continue
			for si in surface_mesh.get_surface_count():
				merged.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, surface_mesh.surface_get_arrays(si))
				merged.surface_set_material(merged.get_surface_count() - 1, mat[String(mkey)])
				total_surfaces += 1
		var mi := MeshInstance3D.new()
		mi.name = "Armor_" + String(bone)
		mi.mesh = merged
		mi.set_meta(&"bone", bone)
		var count := 0
		for mkey: StringName in mats:
			count += (mats[mkey] as Array).size()
		mi.set_meta(&"d41_piece_count", count)
		scene_root.add_child(mi)
		mi.owner = scene_root
	var packed := PackedScene.new()
	var err := packed.pack(scene_root)
	if err != OK:
		push_error("D41 armor: pack failed %d" % err)
		scene_root.free()
		return
	var save_err := ResourceSaver.save(packed, OUT, ResourceSaver.FLAG_COMPRESS)
	print("D41_ARMOR_SAVE err=%d nodes=%d surfaces=%d pieces=%d" % [
		save_err, scene_root.get_child_count(), total_surfaces, parts.size()])
	scene_root.free()
