extends SceneTree
## Generates the FX-01 gore textures and low-poly meshes (deterministic, seeded).
## Run once from the project root (headless):
##   engine-cli check run --project <game dir> --script <game dir>/effects/gore/tools/build_gore_assets.gd --label FX-01 --headless
## Writes:
##   effects/gore/textures/blood_splats.png      4 x 2 atlas of 32 px splat cells (decals)
##   effects/gore/textures/screen_splash_<n>.png  96 px screen splash sprites
##   effects/gore/meshes/*.res                    gib, limb, torso and blood-arc meshes
##   effects/gore/meshes/*_shape.res              matching collision shapes
##   effects/gore/gib_set.tres                    GoreGibSet referencing the meshes
##   effects/gore/materials/*.tres, presets/*.tres, palettes/*.tres, meshes/particle_*.tres
##     (written only when missing, so hand tuning in the editor is never overwritten;
##      pass "-- --force-tuning" to regenerate them)
## Vertex color alpha in gib meshes: 1 = use vertex color, 0.5 = palette cloth_top,
## 0 = palette cloth_bottom (see gore_faceted.gdshader). Colors are sRGB.

const SEED := 7400113
const ROOT := "res://effects/gore/"
const CELL := 32

# sRGB palette used for baked colors.
const BLOOD_EDGE := Color8(0x26, 0x02, 0x05)
const BLOOD_DARK := Color8(0x45, 0x04, 0x09)
const BLOOD_MID := Color8(0x6C, 0x07, 0x0F)
const BLOOD_BRIGHT := Color8(0x96, 0x0D, 0x16)
const BLOOD_GLOSS := Color8(0xC4, 0x24, 0x2C)
const FLESH_A := Color8(0x8E, 0x1C, 0x22)
const FLESH_B := Color8(0xB0, 0x2E, 0x32)
const FLESH_C := Color8(0x5A, 0x0C, 0x12)
const BONE := Color8(0xDA, 0xCF, 0xB8)
const SKIN := Color8(0xC2, 0x93, 0x78)
const SHOE := Color8(0x1C, 0x1B, 0x1E)

var _rng := RandomNumberGenerator.new()
var _written: Array[String] = []
var _skipped: Array[String] = []
var _force_tuning: bool = false


func _initialize() -> void:
	_rng.seed = SEED
	_force_tuning = OS.get_cmdline_user_args().has("--force-tuning")
	var ok: bool = true
	ok = ok and _make_dirs()
	ok = ok and _build_splat_atlas()
	ok = ok and _build_screen_splashes()
	ok = ok and _build_meshes()
	ok = ok and _build_tuning()
	var out: String = OS.get_environment("CHECK_OUT")
	if not out.is_empty():
		var f := FileAccess.open(out.path_join("result.json"), FileAccess.WRITE)
		f.store_string(JSON.stringify({"ok": ok, "data": {"written": _written, "kept_existing": _skipped}}, "  "))
		f.close()
	quit()


func _make_dirs() -> bool:
	for sub: String in ["textures", "meshes", "materials", "presets", "palettes"]:
		var err: int = DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(ROOT + sub))
		if err != OK:
			push_error("mkdir failed: %s" % sub)
			return false
	return true


# ------------------------------------------------------------------ textures

class Field:
	var w: int
	var h: int
	var v: PackedFloat32Array

	func _init(width: int, height: int) -> void:
		w = width
		h = height
		v.resize(width * height)

	## Adds a metaball centred at (cx, cy) with radius r (pixels).
	func ball(cx: float, cy: float, r: float) -> void:
		var reach: int = int(ceil(r * 3.0))
		for y: int in range(maxi(0, int(cy) - reach), mini(h, int(cy) + reach + 1)):
			for x: int in range(maxi(0, int(cx) - reach), mini(w, int(cx) + reach + 1)):
				var dx: float = float(x) + 0.5 - cx
				var dy: float = float(y) + 0.5 - cy
				var d2: float = dx * dx + dy * dy
				v[y * w + x] += (r * r) / (d2 + 0.35)

	func at(x: int, y: int) -> float:
		return v[y * w + x]


func _paint(img: Image, ox: int, oy: int, field: Field, pad: int, gloss_chance: float,
		palette: Array[Color]) -> void:
	# palette: edge, dark, mid, bright, gloss
	for y: int in field.h:
		for x: int in field.w:
			if x < pad or y < pad or x >= field.w - pad or y >= field.h - pad:
				img.set_pixel(ox + x, oy + y, Color(0, 0, 0, 0))
				continue
			var f: float = field.at(x, y)
			if f < 1.0:
				img.set_pixel(ox + x, oy + y, Color(0, 0, 0, 0))
				continue
			var c: Color
			if f < 1.35:
				c = palette[0]
			elif f < 2.2:
				c = palette[1]
			elif f < 4.5:
				c = palette[2]
			else:
				c = palette[3]
			if f > 1.6 and _rng.randf() < gloss_chance:
				c = palette[4]
			elif f > 1.35 and _rng.randf() < 0.08:
				c = palette[1]
			img.set_pixel(ox + x, oy + y, c)


func _splat_palette() -> Array[Color]:
	return [BLOOD_EDGE, BLOOD_DARK, BLOOD_MID, BLOOD_BRIGHT, BLOOD_GLOSS]


func _build_splat_atlas() -> bool:
	var img := Image.create(CELL * 4, CELL * 2, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for cell: int in 8:
		var field := Field.new(CELL, CELL)
		var c: float = CELL * 0.5
		match cell:
			0: # round splat with satellites
				field.ball(c, c, 6.5)
				field.ball(c + 2.5, c - 1.5, 4.0)
				for i: int in 9:
					var a: float = _rng.randf() * TAU
					var d: float = _rng.randf_range(9.0, 13.5)
					field.ball(c + cos(a) * d, c + sin(a) * d, _rng.randf_range(0.9, 2.4))
			1: # star splat
				field.ball(c, c, 5.0)
				for i: int in 7:
					var a: float = float(i) / 7.0 * TAU + _rng.randf_range(-0.3, 0.3)
					var length: float = _rng.randf_range(8.0, 13.5)
					var steps: int = 5
					for s: int in steps:
						var t: float = float(s + 1) / float(steps)
						field.ball(c + cos(a) * length * t, c + sin(a) * length * t, lerpf(2.6, 0.8, t))
			2: # cluster of drops
				for i: int in 5:
					field.ball(c + _rng.randf_range(-6.0, 6.0), c + _rng.randf_range(-6.0, 6.0), _rng.randf_range(2.6, 4.2))
				for i: int in 8:
					var a: float = _rng.randf() * TAU
					var d: float = _rng.randf_range(8.0, 13.0)
					field.ball(c + cos(a) * d, c + sin(a) * d, _rng.randf_range(0.8, 1.6))
			3: # splash with a ring of droplets
				field.ball(c, c, 5.5)
				for i: int in 16:
					var a: float = _rng.randf() * TAU
					var d: float = _rng.randf_range(9.5, 13.5)
					field.ball(c + cos(a) * d, c + sin(a) * d, _rng.randf_range(0.8, 1.9))
			4: # directional spray toward +U (right)
				field.ball(8.0, c, 5.0)
				for s: int in 7:
					var t: float = float(s + 1) / 7.0
					field.ball(8.0 + t * 15.0, c + _rng.randf_range(-1.5, 1.5), lerpf(3.4, 1.0, t))
				for i: int in 14:
					var a: float = _rng.randf_range(-0.55, 0.55)
					var d: float = _rng.randf_range(8.0, 22.0)
					field.ball(8.0 + cos(a) * d, c + sin(a) * d, _rng.randf_range(0.7, 1.7))
			5: # cone of droplets toward +U
				field.ball(6.0, c, 3.0)
				for i: int in 26:
					var a: float = _rng.randf_range(-0.5, 0.5)
					var d: float = _rng.randf_range(3.0, 24.0)
					field.ball(6.0 + cos(a) * d, c + sin(a) * d, _rng.randf_range(0.7, 2.0) * (1.0 - d / 34.0))
			6: # wall drip: blob with drips running toward +U
				field.ball(8.0, c, 5.5)
				field.ball(10.0, c + 3.0, 3.5)
				for i: int in 4:
					var y0: float = c + _rng.randf_range(-5.0, 5.0)
					var length: float = _rng.randf_range(8.0, 19.0)
					var steps: int = int(length / 1.6)
					for s: int in steps:
						field.ball(9.0 + float(s) * 1.6, y0, 1.15)
					field.ball(9.0 + length, y0, 1.9)
			7: # pool
				field.ball(c, c, 8.0)
				for i: int in 7:
					var a: float = _rng.randf() * TAU
					var d: float = _rng.randf_range(4.0, 8.5)
					field.ball(c + cos(a) * d, c + sin(a) * d, _rng.randf_range(4.0, 6.0))
		var gloss: float = 0.05 if cell == 7 else 0.03
		_paint(img, (cell % 4) * CELL, (cell / 4) * CELL, field, 1, gloss, _splat_palette())
	return _save_png(img, ROOT + "textures/blood_splats.png")


func _build_screen_splashes() -> bool:
	var palette: Array[Color] = [Color8(0x4A, 0x04, 0x0A), Color8(0x7C, 0x08, 0x10),
		Color8(0xA8, 0x10, 0x1A), Color8(0xC8, 0x1A, 0x22), Color8(0xE6, 0x4A, 0x4E)]
	var size: int = 96
	for n: int in 4:
		var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
		img.fill(Color(0, 0, 0, 0))
		var field := Field.new(size, size)
		var c: float = size * 0.5
		field.ball(c, c - 6.0, _rng.randf_range(15.0, 19.0))
		for i: int in 5:
			var a: float = _rng.randf() * TAU
			var d: float = _rng.randf_range(10.0, 20.0)
			field.ball(c + cos(a) * d, c - 6.0 + sin(a) * d, _rng.randf_range(6.0, 10.0))
		for i: int in 14:
			var a: float = _rng.randf() * TAU
			var d: float = _rng.randf_range(26.0, 42.0)
			field.ball(c + cos(a) * d, c - 6.0 + sin(a) * d, _rng.randf_range(1.5, 3.5))
		# drips run down the screen (+Y)
		for i: int in 4:
			var x0: float = c + _rng.randf_range(-16.0, 16.0)
			var length: float = _rng.randf_range(14.0, 34.0)
			var steps: int = int(length / 2.5)
			for s: int in steps:
				field.ball(x0, c + 6.0 + float(s) * 2.5, 2.4)
			field.ball(x0, c + 6.0 + length, 3.8)
		_paint(img, 0, 0, field, 1, 0.04, palette)
		if not _save_png(img, ROOT + "textures/screen_splash_%d.png" % n):
			return false
	return true


func _save_png(img: Image, path: String) -> bool:
	var err: int = img.save_png(path)
	if err != OK:
		push_error("save failed %s (%d)" % [path, err])
		return false
	_written.append(path)
	return true


# ------------------------------------------------------------------ meshes

class MeshBuilder:
	var st := SurfaceTool.new()

	func _init() -> void:
		st.begin(Mesh.PRIMITIVE_TRIANGLES)

	## Flat-shaded triangle; vertices are given counter-clockwise when seen from outside
	## and emitted in Godot's clockwise front-face order.
	func tri(a: Vector3, b: Vector3, c: Vector3, color: Color) -> void:
		var n: Vector3 = (b - a).cross(c - a).normalized()
		st.set_color(color)
		st.set_normal(n)
		st.set_uv(Vector2.ZERO)
		st.add_vertex(a)
		st.add_vertex(c)
		st.add_vertex(b)

	func quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, color: Color) -> void:
		tri(a, b, c, color)
		tri(a, c, d, color)

	## Axis-aligned box from min to max with one color per face (+X,-X,+Y,-Y,+Z,-Z).
	func box(mn: Vector3, mx: Vector3, colors: Array[Color]) -> void:
		var p: Array[Vector3] = [
			Vector3(mn.x, mn.y, mn.z), Vector3(mx.x, mn.y, mn.z), Vector3(mx.x, mx.y, mn.z), Vector3(mn.x, mx.y, mn.z),
			Vector3(mn.x, mn.y, mx.z), Vector3(mx.x, mn.y, mx.z), Vector3(mx.x, mx.y, mx.z), Vector3(mn.x, mx.y, mx.z)]
		corners(p, colors)

	## Hexahedron from 8 corners (bottom ring 0-3 at -Z.., top ring 4-7) like box().
	func corners(p: Array[Vector3], colors: Array[Color]) -> void:
		quad(p[1], p[2], p[6], p[5], colors[0]) # +X
		quad(p[0], p[4], p[7], p[3], colors[1]) # -X
		quad(p[3], p[7], p[6], p[2], colors[2]) # +Y
		quad(p[0], p[1], p[5], p[4], colors[3]) # -Y
		quad(p[4], p[5], p[6], p[7], colors[4]) # +Z
		quad(p[0], p[3], p[2], p[1], colors[5]) # -Z

	func commit() -> ArrayMesh:
		return st.commit()


func _cloth(top: bool, shade: float) -> Color:
	# RGB carries a brightness factor for the palette cloth color; alpha selects the slot.
	var v: float = clampf(shade, 0.0, 1.0)
	return Color(v, v, v, 0.5 if top else 0.0)


func _flesh() -> Color:
	var r: float = _rng.randf()
	if r < 0.45:
		return FLESH_A
	if r < 0.8:
		return FLESH_B
	return FLESH_C


func _jitter(v: Vector3, amount: float) -> Vector3:
	return v + Vector3(_rng.randf_range(-amount, amount), _rng.randf_range(-amount, amount), _rng.randf_range(-amount, amount))


func _build_meshes() -> bool:
	var gib_set: GoreGibSet = load(ROOT + "gore_gib_set.gd").new()
	# Chunks: jittered hexahedra, mostly flesh, some with cloth outside and bone.
	for i: int in 6:
		var sx: float = _rng.randf_range(0.07, 0.15)
		var sy: float = _rng.randf_range(0.06, 0.13)
		var sz: float = _rng.randf_range(0.06, 0.14)
		var p: Array[Vector3] = []
		for corner: Vector3 in [Vector3(-1, -1, -1), Vector3(1, -1, -1), Vector3(1, 1, -1), Vector3(-1, 1, -1),
				Vector3(-1, -1, 1), Vector3(1, -1, 1), Vector3(1, 1, 1), Vector3(-1, 1, 1)]:
			p.append(_jitter(Vector3(corner.x * sx, corner.y * sy, corner.z * sz) * 0.5, 0.022))
		var colors: Array[Color] = []
		for f: int in 6:
			colors.append(_flesh())
		if i % 2 == 0:
			colors[2] = _cloth(i % 4 == 0, 0.9)
			colors[4] = _cloth(i % 4 == 0, 0.75)
		if i % 3 == 1:
			colors[0] = BONE
		var mb := MeshBuilder.new()
		mb.corners(p, colors)
		var mesh: ArrayMesh = mb.commit()
		var shape := ConvexPolygonShape3D.new()
		shape.points = PackedVector3Array(p)
		if not _save_res(mesh, ROOT + "meshes/gib_chunk_%d.res" % i) or not _save_res(shape, ROOT + "meshes/gib_chunk_%d_shape.res" % i):
			return false
		gib_set.chunk_meshes.append(load(ROOT + "meshes/gib_chunk_%d.res" % i))
		gib_set.chunk_shapes.append(load(ROOT + "meshes/gib_chunk_%d_shape.res" % i))
	# Arm: shoulder stump (+Y) to hand (-Y), centred on its middle.
	var arm := MeshBuilder.new()
	var sleeve: Array[Color] = [_cloth(true, 0.85), _cloth(true, 0.7), FLESH_B, _cloth(true, 0.6), _cloth(true, 0.95), _cloth(true, 0.8)]
	arm.box(Vector3(-0.07, 0.02, -0.07), Vector3(0.07, 0.34, 0.07), sleeve)
	var fore: Array[Color] = [_cloth(true, 0.8), _cloth(true, 0.65), _cloth(true, 0.7), _cloth(true, 0.55), _cloth(true, 0.9), _cloth(true, 0.75)]
	arm.box(Vector3(-0.06, -0.26, -0.06), Vector3(0.06, 0.02, 0.06), fore)
	var hand: Array[Color] = [SKIN, SKIN.darkened(0.15), SKIN, SKIN.darkened(0.25), SKIN.lightened(0.05), SKIN.darkened(0.1)]
	arm.box(Vector3(-0.045, -0.37, -0.03), Vector3(0.045, -0.26, 0.035), hand)
	arm.box(Vector3(-0.022, 0.34, -0.022), Vector3(0.022, 0.4, 0.022), [BONE, BONE, BONE, BONE, BONE, BONE])
	arm.box(Vector3(-0.065, 0.335, -0.065), Vector3(0.065, 0.36, 0.065), [FLESH_A, FLESH_C, FLESH_B, FLESH_C, FLESH_A, FLESH_A])
	var arm_shape := BoxShape3D.new()
	arm_shape.size = Vector3(0.13, 0.74, 0.13)
	# Leg: hip stump (+Y) to shoe (-Y).
	var leg := MeshBuilder.new()
	var thigh: Array[Color] = [_cloth(false, 0.85), _cloth(false, 0.7), FLESH_B, _cloth(false, 0.6), _cloth(false, 0.95), _cloth(false, 0.8)]
	leg.box(Vector3(-0.09, 0.0, -0.09), Vector3(0.09, 0.44, 0.09), thigh)
	var shin: Array[Color] = [_cloth(false, 0.8), _cloth(false, 0.65), _cloth(false, 0.7), _cloth(false, 0.55), _cloth(false, 0.9), _cloth(false, 0.75)]
	leg.box(Vector3(-0.075, -0.4, -0.075), Vector3(0.075, 0.0, 0.075), shin)
	leg.box(Vector3(-0.065, -0.49, -0.07), Vector3(0.065, -0.4, 0.2), [SHOE, SHOE.darkened(0.2), SHOE.lightened(0.15), SHOE.darkened(0.4), SHOE.lightened(0.05), SHOE])
	leg.box(Vector3(-0.028, 0.44, -0.028), Vector3(0.028, 0.51, 0.028), [BONE, BONE, BONE, BONE, BONE, BONE])
	leg.box(Vector3(-0.085, 0.435, -0.085), Vector3(0.085, 0.46, 0.085), [FLESH_A, FLESH_C, FLESH_B, FLESH_C, FLESH_A, FLESH_A])
	var leg_shape := BoxShape3D.new()
	leg_shape.size = Vector3(0.18, 0.98, 0.2)
	# Torso: blocky chest with ragged flesh at the neck and waist.
	var torso := MeshBuilder.new()
	var tp: Array[Vector3] = [
		Vector3(-0.23, -0.2, -0.13), Vector3(0.23, -0.2, -0.13), Vector3(0.24, 0.2, -0.14), Vector3(-0.24, 0.2, -0.14),
		Vector3(-0.23, -0.2, 0.13), Vector3(0.23, -0.2, 0.13), Vector3(0.24, 0.2, 0.14), Vector3(-0.24, 0.2, 0.14)]
	torso.corners(tp, [_cloth(true, 0.75), _cloth(true, 0.65), FLESH_A, FLESH_B, _cloth(true, 0.9), _cloth(true, 0.8)])
	# Ragged neck stump and spine stub on top, torn flesh lumps at the waist.
	torso.box(Vector3(-0.07, 0.2, -0.06), Vector3(0.07, 0.26, 0.06), [FLESH_B, FLESH_C, FLESH_A, FLESH_C, FLESH_B, FLESH_A])
	torso.box(Vector3(-0.025, 0.26, -0.02), Vector3(0.025, 0.31, 0.03), [BONE, BONE, BONE, BONE, BONE, BONE])
	for i: int in 4:
		var x0: float = -0.18 + float(i) * 0.12
		torso.box(Vector3(x0, -0.25, -0.1), Vector3(x0 + 0.1, -0.2, 0.1), [FLESH_A, FLESH_C, FLESH_B, FLESH_C, FLESH_A, FLESH_B])
	var torso_shape := BoxShape3D.new()
	torso_shape.size = Vector3(0.48, 0.46, 0.28)
	if not (_save_res(arm.commit(), ROOT + "meshes/gib_arm.res") and _save_res(arm_shape, ROOT + "meshes/gib_arm_shape.res")
			and _save_res(leg.commit(), ROOT + "meshes/gib_leg.res") and _save_res(leg_shape, ROOT + "meshes/gib_leg_shape.res")
			and _save_res(torso.commit(), ROOT + "meshes/gib_torso.res") and _save_res(torso_shape, ROOT + "meshes/gib_torso_shape.res")):
		return false
	gib_set.arm_mesh = load(ROOT + "meshes/gib_arm.res")
	gib_set.arm_shape = load(ROOT + "meshes/gib_arm_shape.res")
	gib_set.leg_mesh = load(ROOT + "meshes/gib_leg.res")
	gib_set.leg_shape = load(ROOT + "meshes/gib_leg_shape.res")
	gib_set.torso_mesh = load(ROOT + "meshes/gib_torso.res")
	gib_set.torso_shape = load(ROOT + "meshes/gib_torso_shape.res")
	if not _save_res(gib_set, ROOT + "gib_set.tres"):
		return false
	return _save_res(_arc_mesh(), ROOT + "meshes/blood_arc.res")


## Curved band for the melee blood arc: radius 0.85 m around the origin in the XZ plane,
## spanning +-65 degrees around -Z, 0.16 m tall. UV.x runs along the arc, UV.y across.
func _arc_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var segments: int = 20
	var radius: float = 0.85
	var half_height: float = 0.14
	var span: float = deg_to_rad(65.0)
	for s: int in segments:
		var t0: float = float(s) / float(segments)
		var t1: float = float(s + 1) / float(segments)
		var a0: float = lerpf(-span, span, t0)
		var a1: float = lerpf(-span, span, t1)
		# Thicker in the middle, thinner at the ends.
		var h0: float = half_height * (0.45 + 0.55 * sin(t0 * PI))
		var h1: float = half_height * (0.45 + 0.55 * sin(t1 * PI))
		var p0 := Vector3(sin(a0) * radius, 0.0, -cos(a0) * radius)
		var p1 := Vector3(sin(a1) * radius, 0.0, -cos(a1) * radius)
		var n0 := -p0.normalized()
		var n1 := -p1.normalized()
		var v: Array[Vector3] = [p0 + Vector3(0, -h0, 0), p1 + Vector3(0, -h1, 0), p1 + Vector3(0, h1, 0), p0 + Vector3(0, h0, 0)]
		var uv: Array[Vector2] = [Vector2(t0, 1.0), Vector2(t1, 1.0), Vector2(t1, 0.0), Vector2(t0, 0.0)]
		var n: Array[Vector3] = [n0, n1, n1, n0]
		for idx: int in [0, 2, 1, 0, 3, 2]:
			st.set_normal(n[idx])
			st.set_uv(uv[idx])
			st.set_color(Color.WHITE)
			st.add_vertex(v[idx])
	return st.commit()


func _save_res(res: Resource, path: String) -> bool:
	var err: int = ResourceSaver.save(res, path)
	if err != OK:
		push_error("save failed %s (%d)" % [path, err])
		return false
	res.take_over_path(path)
	_written.append(path)
	return true


## Saves a hand-tunable resource only when it does not exist yet (or with --force-tuning).
func _save_tuning(res: Resource, path: String) -> bool:
	if not _force_tuning and FileAccess.file_exists(path):
		_skipped.append(path)
		return true
	return _save_res(res, path)


# ------------------------------------------------------------------ tuning resources

func _gradient(colors: Array[Color]) -> Gradient:
	var g := Gradient.new()
	var offsets := PackedFloat32Array()
	var packed := PackedColorArray()
	for i: int in colors.size():
		offsets.append(float(i) / float(maxi(colors.size() - 1, 1)))
		packed.append(colors[i])
	g.offsets = offsets
	g.colors = packed
	return g


func _curve(points: Array[Vector2]) -> Curve:
	var c := Curve.new()
	for p: Vector2 in points:
		c.add_point(p)
	return c


func _preset(values: Dictionary) -> GoreSprayPreset:
	var p: GoreSprayPreset = load(ROOT + "gore_spray_preset.gd").new()
	for key: String in values.keys():
		p.set(key, values[key])
	return p


func _build_tuning() -> bool:
	var faceted: Shader = load(ROOT + "shaders/gore_faceted.gdshader")
	var decal_shader: Shader = load(ROOT + "shaders/blood_decal.gdshader")
	var arc_shader: Shader = load(ROOT + "shaders/blood_arc.gdshader")
	var screen_shader: Shader = load(ROOT + "shaders/screen_blood.gdshader")
	# Materials. Particles use vertex color (particle color) through gore_faceted.
	var particle_mat := ShaderMaterial.new()
	particle_mat.shader = faceted
	particle_mat.set_shader_parameter(&"gloss", 0.25)
	particle_mat.set_shader_parameter(&"shade_min", 0.55)
	var gib_mat := ShaderMaterial.new()
	gib_mat.shader = faceted
	var decal_mat := ShaderMaterial.new()
	decal_mat.shader = decal_shader
	decal_mat.set_shader_parameter(&"atlas", load(ROOT + "textures/blood_splats.png"))
	var arc_mat := ShaderMaterial.new()
	arc_mat.shader = arc_shader
	var screen_mat := ShaderMaterial.new()
	screen_mat.shader = screen_shader
	# Particle meshes: unit-ish boxes scaled by the preset size range.
	var cube := BoxMesh.new()
	cube.size = Vector3(0.05, 0.05, 0.05)
	var streak := BoxMesh.new()
	streak.size = Vector3(0.028, 0.11, 0.028)
	var chip := BoxMesh.new()
	chip.size = Vector3(0.075, 0.022, 0.06)
	# Decal quad: 1 m square in the XZ plane facing +Y (scaled per instance).
	var quad := PlaneMesh.new()
	quad.size = Vector2(1.0, 1.0)
	var ok: bool = (_save_tuning(particle_mat, ROOT + "materials/gore_particle.tres")
		and _save_tuning(gib_mat, ROOT + "materials/gore_gib.tres")
		and _save_tuning(decal_mat, ROOT + "materials/blood_decal.tres")
		and _save_tuning(arc_mat, ROOT + "materials/blood_arc.tres")
		and _save_tuning(screen_mat, ROOT + "materials/screen_blood.tres")
		and _save_tuning(cube, ROOT + "meshes/particle_cube.tres")
		and _save_tuning(streak, ROOT + "meshes/particle_streak.tres")
		and _save_tuning(chip, ROOT + "meshes/particle_chip.tres")
		and _save_tuning(quad, ROOT + "meshes/decal_quad.tres"))
	if not ok:
		return false
	# Chapter palettes (sRGB; reds sampled from the target-image crops, see FX-01 results).
	var c1 := load(ROOT + "gore_palette.gd").new() as GorePalette
	c1.blood_variation = _gradient([Color8(0x3A, 0x02, 0x08), Color8(0x6E, 0x05, 0x10), Color8(0x9E, 0x0B, 0x18), Color8(0xD0, 0x1C, 0x26)])
	c1.blood_variation_bright = _gradient([Color8(0x8A, 0x06, 0x14), Color8(0xC8, 0x10, 0x22), Color8(0xF0, 0x2A, 0x3A), Color8(0xFF, 0x5A, 0x62)])
	c1.glitch_variation = _gradient([Color8(0x2C, 0xF2, 0xFF), Color8(0x6F, 0xF8, 0xFF), Color8(0xF6, 0x2C, 0xD8), Color8(0xFF, 0x7A, 0xEC)])
	c1.cloth_top = Color8(0x2A, 0x2B, 0x33)
	c1.cloth_bottom = Color8(0x16, 0x17, 0x1C)
	c1.pool_brightness = 0.85
	var c2 := load(ROOT + "gore_palette.gd").new() as GorePalette
	c2.blood_variation = _gradient([Color8(0x40, 0x04, 0x02), Color8(0x78, 0x08, 0x04), Color8(0xA6, 0x12, 0x08), Color8(0xD4, 0x24, 0x12)])
	c2.blood_variation_bright = _gradient([Color8(0x96, 0x0C, 0x06), Color8(0xD0, 0x18, 0x0C), Color8(0xF4, 0x34, 0x1C), Color8(0xFF, 0x66, 0x40)])
	c2.glitch_variation = _gradient([Color8(0x6A, 0xD8, 0x3A), Color8(0x9C, 0xF2, 0x5E), Color8(0xC9, 0xF8, 0x85), Color8(0x4C, 0xB0, 0x2A)])
	c2.cloth_top = Color8(0xC8, 0xC2, 0xB4)
	c2.cloth_bottom = Color8(0x1E, 0x1C, 0x1A)
	c2.decal_tint = Color(1.02, 0.98, 0.92, 1)
	c2.pool_brightness = 0.9
	ok = _save_tuning(c1, ROOT + "palettes/chapter1.tres") and _save_tuning(c2, ROOT + "palettes/chapter2.tres")
	if not ok:
		return false
	var shrink := _curve([Vector2(0.0, 1.0), Vector2(0.7, 0.85), Vector2(1.0, 0.0)])
	var puff := _curve([Vector2(0.0, 0.55), Vector2(0.25, 1.0), Vector2(1.0, 0.0)])
	var presets: Dictionary = {
		# T1: restrained. Small mist puff toward the shooter plus a few exit drops.
		"t1_mist": _preset({"amount": 14, "lifetime": 0.36, "aim": GoreSprayPreset.Aim.SURFACE_NORMAL,
			"aim_up_bias": 0.25, "spread_degrees": 60.0, "velocity_min": 0.8, "velocity_max": 2.2,
			"gravity_scale": 0.25, "damping_min": 2.0, "damping_max": 4.0, "size_min": 1.1, "size_max": 2.2,
			"emission_radius": 0.05, "scale_curve": puff}),
		"t1_drops": _preset({"amount": 7, "lifetime": 0.55, "aim": GoreSprayPreset.Aim.ATTACK_DIRECTION,
			"aim_up_bias": 0.35, "spread_degrees": 28.0, "velocity_min": 1.6, "velocity_max": 3.4,
			"gravity_scale": 1.0, "size_min": 0.55, "size_max": 1.0, "shape": GoreSprayPreset.Shape.STREAK,
			"scale_curve": shrink}),
		# T2: big mist, directional exit spray, a short wound spurt that follows the target.
		"t2_mist": _preset({"amount": 26, "lifetime": 0.5, "aim": GoreSprayPreset.Aim.SURFACE_NORMAL,
			"aim_up_bias": 0.3, "spread_degrees": 75.0, "velocity_min": 0.9, "velocity_max": 2.8,
			"gravity_scale": 0.3, "damping_min": 2.0, "damping_max": 3.5, "size_min": 1.3, "size_max": 2.6,
			"emission_radius": 0.08, "scale_curve": puff}),
		"t2_exit": _preset({"amount": 26, "lifetime": 0.7, "aim": GoreSprayPreset.Aim.ATTACK_DIRECTION,
			"aim_up_bias": 0.25, "spread_degrees": 22.0, "velocity_min": 3.0, "velocity_max": 6.5,
			"gravity_scale": 1.0, "size_min": 0.7, "size_max": 1.4, "shape": GoreSprayPreset.Shape.STREAK,
			"scale_curve": shrink}),
		"t2_spurt": _preset({"amount": 18, "lifetime": 0.45, "explosiveness": 0.15,
			"aim": GoreSprayPreset.Aim.SURFACE_NORMAL, "aim_up_bias": 0.9, "spread_degrees": 12.0,
			"velocity_min": 1.8, "velocity_max": 3.2, "gravity_scale": 1.0, "size_min": 0.6, "size_max": 1.1,
			"shape": GoreSprayPreset.Shape.STREAK, "follow_target": true, "scale_curve": shrink}),
		# T3: kill. Heavy spray in the fall direction plus mist.
		"t3_spray": _preset({"amount": 48, "lifetime": 0.85, "aim": GoreSprayPreset.Aim.ATTACK_DIRECTION,
			"aim_up_bias": 0.35, "spread_degrees": 30.0, "velocity_min": 2.8, "velocity_max": 7.5,
			"gravity_scale": 1.0, "size_min": 0.8, "size_max": 1.7, "shape": GoreSprayPreset.Shape.STREAK,
			"scale_curve": shrink}),
		"t3_mist": _preset({"amount": 36, "lifetime": 0.6, "aim": GoreSprayPreset.Aim.SPHERE,
			"aim_up_bias": 0.0, "spread_degrees": 180.0, "velocity_min": 0.9, "velocity_max": 2.8,
			"gravity_scale": 0.3, "damping_min": 1.5, "damping_max": 3.0, "size_min": 1.6, "size_max": 3.2,
			"emission_radius": 0.18, "scale_curve": puff}),
		# T4/T5: whole-body burst (target image amount).
		"t4_mist": _preset({"amount": 70, "lifetime": 0.8, "aim": GoreSprayPreset.Aim.SPHERE,
			"spread_degrees": 180.0, "velocity_min": 1.5, "velocity_max": 5.0, "gravity_scale": 0.35,
			"damping_min": 1.2, "damping_max": 2.6, "size_min": 1.4, "size_max": 3.0, "emission_radius": 0.35,
			"scale_curve": puff}),
		"t4_chunks": _preset({"amount": 90, "lifetime": 1.25, "aim": GoreSprayPreset.Aim.ATTACK_DIRECTION,
			"aim_up_bias": 0.6, "spread_degrees": 80.0, "velocity_min": 3.0, "velocity_max": 9.5,
			"gravity_scale": 1.0, "size_min": 0.9, "size_max": 2.2, "emission_radius": 0.3,
			"shape": GoreSprayPreset.Shape.CHIP, "scale_curve": shrink}),
		"t4_limb": _preset({"amount": 24, "lifetime": 0.6, "explosiveness": 0.2,
			"aim": GoreSprayPreset.Aim.ATTACK_DIRECTION, "aim_up_bias": 0.4, "spread_degrees": 15.0,
			"velocity_min": 2.5, "velocity_max": 4.5, "gravity_scale": 1.0, "size_min": 0.7, "size_max": 1.3,
			"shape": GoreSprayPreset.Shape.STREAK, "scale_curve": shrink}),
		"t4_glitch": _preset({"amount": 36, "lifetime": 0.9, "aim": GoreSprayPreset.Aim.SPHERE,
			"spread_degrees": 180.0, "velocity_min": 2.0, "velocity_max": 6.0, "gravity_scale": 0.15,
			"damping_min": 1.0, "damping_max": 2.0, "size_min": 0.8, "size_max": 1.6, "emission_radius": 0.3,
			"shape": GoreSprayPreset.Shape.CUBE, "color_role": GoreSprayPreset.ColorRole.GLITCH,
			"rotate_randomly": false, "scale_curve": shrink}),
	}
	for key: String in presets.keys():
		if not _save_tuning(presets[key], ROOT + "presets/%s.tres" % key):
			return false
	return true
