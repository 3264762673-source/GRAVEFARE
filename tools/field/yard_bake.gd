extends SceneTree
## Build each object as one indexed surface. The first UV channel carries
## its articulated segment and the second its finish or indicator group.

const ROOT: String = "res://game/induction/yard/"
const CERAMIC := Color("c4d7c7")
const INDIGO := Color("264779")
const BASE := Color("283540")
const TEAL := Color("285761")
const IRON := Color("56636b")
const COPPER := Color("b76337")
const BRASS := Color("e6a759")
const PAPER := Color("d3c4a2")
const MINT := Color("70e6db")
const AMBER := Color("ffab42")
const RED := Color("d34324")
const HOLE := Color("101519")

var _surface := SurfaceTool.new()
var _triangles: int = 0
var _rng := RandomNumberGenerator.new()


func _initialize() -> void:
	var verify: bool = OS.get_cmdline_user_args().has("--verify")
	_rng.seed = 1719
	var jobs: Dictionary[String, Callable] = {
		"Filaments": _reeds,
		"Cargo": _cargo,
		"Chain": _chain,
		"Lamp": _lamp,
		"Valve": _valve,
		"Tread": _tread,
		"Runoff": _runoff,
		"Meter": _meter,
		"Dockets": _papers,
		"Turbine": _turbine,
		"Semaphore": _sign,
		"Beacon": _beacon,
		"Lock": _lock,
	}
	# --units=Lamp,Semaphore updates only the selected files. Build in the
	# original order so downstream props still see the same random sequence.
	var selected := PackedStringArray()
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--units="):
			for unit: String in arg.trim_prefix("--units=").split(","):
				if not jobs.has(unit):
					printerr("Unknown yard unit ", unit)
					quit(1)
					return
				selected.append(unit)
	var finished: int = 0
	for name: String in jobs:
		var mesh: ArrayMesh
		if name == "Filaments":
			# The two levels of detail are indices into one shared surface.
			mesh = _reeds()
		else:
			_surface.clear()
			_surface.begin(Mesh.PRIMITIVE_TRIANGLES)
			jobs[name].call()
		if not selected.is_empty() and not selected.has(name):
			continue
		if mesh == null:
			_surface.index()
			mesh = _surface.commit()
		var count := int(mesh.surface_get_array_index_len(0) / 3.0)
		var path: String = ROOT + name + ".res"
		var ok: bool = count > 0 and _inspect(name, mesh)
		if ok and not verify:
			ok = ResourceSaver.save(mesh, path, ResourceSaver.FLAG_COMPRESS) == OK
		if ok:
			var disk: ArrayMesh = load(path) as ArrayMesh
			ok = disk != null and disk.get_surface_count() == 1 and (
					disk.surface_get_arrays(0) == mesh.surface_get_arrays(0)
			)
		if not ok:
			printerr("Bake failed ", name)
			quit(1)
			return
		_triangles += count
		finished += 1
		print(name, " ", count)
	print("FIELD_YARD_BAKE_RESULT objects=%d triangles=%d failures=0" % [finished, _triangles])
	quit()


func _inspect(label: String, mesh: ArrayMesh) -> bool:
	var arrays: Array = mesh.surface_get_arrays(0)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var ids: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var groups: Dictionary[int, bool] = {}
	for t: int in range(0, indices.size(), 3):
		var a: int = indices[t]
		var b: int = indices[t + 1]
		var c: int = indices[t + 2]
		var n: Vector3 = (points[c] - points[a]).cross(points[b] - points[a])
		if n.length_squared() < 1e-14 or not n.is_finite():
			printerr(label, " empty triangle ", t / 3)
			return false
		for corner: int in [a, b, c]:
			if ids[corner] != ids[a] or n.dot(normals[corner]) <= 0.0:
				printerr(label, " bad winding, normal or part at ", t / 3, " near ", points[a])
				return false
		groups[roundi(ids[a].x)] = true
	if label == "Cargo":
		for part: int in 15:
			if not groups.has(part):
				return false
	return true


func _face(points: PackedVector3Array, paint: Color, part: int, finish: int) -> void:
	var n: Vector3 = (points[1] - points[0]).cross(points[2] - points[0]).normalized()
	for i in range(1, points.size() - 1):
		for j: int in [0, i + 1, i]:
			_surface.set_color(paint)
			_surface.set_uv(Vector2(part, finish))
			_surface.set_normal(n)
			_surface.add_vertex(points[j])


func _box(
		x: float,
		y: float,
		z: float,
		w: float,
		h: float,
		d: float,
		paint: Color,
		part: int = 0,
		finish: int = 0,
		roll: float = 0
) -> void:
	var at := Vector3(x, y, z)
	var frame := Basis(Vector3.BACK, roll)
	var axes: Array[Vector3] = [frame.x * w * 0.5, frame.y * h * 0.5, frame.z * d * 0.5]
	for i in 3:
		for side: int in [-1, 1]:
			var p: Vector3 = at + axes[i] * side
			var a: Vector3 = axes[(i + 1) % 3] * side
			var b: Vector3 = axes[(i + 2) % 3]
			_face([p - a - b, p + a - b, p + a + b, p - a + b], paint, part, finish)


# The twelve edge strips and the eight corner triangles have separate normals.
# Coating coverage is carried in vertex alpha. It never drives transparency.
func _chamfer(
		x: float, y: float, z: float, w: float, h: float, d: float, bevel: float,
		paint: Color, part: int = 0, finish: int = 0, roll: float = 0.0
) -> void:
	var at: Vector3 = Vector3(x, y, z)
	var axes: Basis = Basis(Vector3.BACK, roll)
	var half_size: Vector3 = Vector3(w, h, d) * 0.5
	var cut: float = minf(bevel, 0.94 * half_size[half_size.min_axis_index()])
	var inset: Vector3 = half_size - Vector3.ONE * cut
	var fresh: Color = Color(paint, 0.0)
	for i: int in 3:
		var j: int = (i + 1) % 3
		var k: int = (i + 2) % 3
		for side: int in [-1, 1]:
			var face: Vector3 = at + axes[i] * half_size[i] * side
			var u: Vector3 = axes[j] * inset[j] * side
			var v: Vector3 = axes[k] * inset[k]
			_face([face - u - v, face + u - v, face + u + v, face - u + v], paint, part, finish)
			for other: int in [-1, 1]:
				var a: Vector3 = axes[j] * side
				var b: Vector3 = axes[k] * other
				var center: Vector3 = at + a * inset[j] + b * inset[k]
				var span: Vector3 = axes[i] * inset[i] * side * other
				var left: Vector3 = center + a * cut
				var right: Vector3 = center + b * cut
				_face([left - span, right - span, right + span, left + span], fresh, part, finish)
	for sx: int in [-1, 1]:
		for sy: int in [-1, 1]:
			for sz: int in [-1, 1]:
				var p: Vector3 = at + axes * (inset * Vector3(sx, sy, sz))
				var tri: PackedVector3Array = PackedVector3Array([
					p + axes.x * sx * cut, p + axes.y * sy * cut, p + axes.z * sz * cut
				])
				if sx * sy * sz < 0:
					tri.reverse()
				_face(tri, fresh, part, finish)


# A profile point is (radius, axial distance). Repeat the first point to
# make a hollow rim. Split normals across the cuts, smooth along each arc.
func _turned(
		at: Vector3, profile: Array[Vector2], paint: Color, part: int, finish: int,
		vertical: bool, count: int, capped: bool
) -> void:
	var axis: Vector3 = Vector3.DOWN if vertical else Vector3.BACK
	var across: Vector3 = Vector3.BACK if vertical else Vector3.UP
	var radial: PackedVector3Array = PackedVector3Array()
	for i: int in count:
		var angle: float = TAU * i / count
		radial.append(cos(angle) * Vector3.RIGHT + sin(angle) * across)
	for i: int in count:
		var a: Vector3 = radial[i]
		var b: Vector3 = radial[(i + 1) % count]
		if capped:
			var rear: Vector3 = at + axis * profile[0].y
			var front: Vector3 = at + axis * profile[-1].y
			_face([rear, rear + b * profile[0].x, rear + a * profile[0].x], paint, part, finish)
			_face([front, front + a * profile[-1].x, front + b * profile[-1].x], paint, part, finish)
		for j: int in range(1, profile.size()):
			var start: Vector2 = profile[j - 1]
			var end: Vector2 = profile[j]
			var slope: Vector2 = (end - start).normalized()
			var bevel: bool = absf(slope.x * slope.y) > 0.001
			var colour: Color = Color(paint, 0.0) if bevel else paint
			var p: Vector3 = at + axis * start.y
			var q: Vector3 = at + axis * end.y
			var ring: PackedVector3Array = PackedVector3Array([
				p + a * start.x, p + b * start.x, q + b * end.x, q + a * end.x
			])
			if count < 10:
				_face(ring, colour, part, finish)
				continue
			_surface.set_color(colour)
			_surface.set_uv(Vector2(part, finish))
			for corner: int in [0, 2, 1, 0, 3, 2]:
				var normal: Vector3 = a if corner == 0 or corner == 3 else b
				_surface.set_normal(normal * slope.y - axis * slope.x)
				_surface.add_vertex(ring[corner])


func _drum(
		x: float, y: float, z: float, radius: float, depth: float, paint: Color,
		part: int = 0, finish: int = 0, vertical: bool = false, count: int = 12
) -> void:
	var lip: float = minf(0.018, minf(radius * 0.14, depth * 0.20))
	var h: float = depth * 0.5
	_turned(Vector3(x, y, z), [
		Vector2(radius - lip, -h), Vector2(radius, lip - h),
		Vector2(radius, h - lip), Vector2(radius - lip, h),
	], paint, part, finish, vertical, count, true)


func _rim(
		y: float, z: float, radius: float, width: float, paint: Color,
		part: int, count: int = 32, depth: float = 0.0
) -> void:
	var outer: float = radius + width * 0.5
	var inner: float = radius - width * 0.5
	var h: float = (depth if depth > 0.0 else width) * 0.5
	var lip: float = minf(h * 0.54, width * 0.23)
	_turned(Vector3(0, y, z), [
		Vector2(outer - lip, -h), Vector2(outer, -h + lip),
		Vector2(outer, h - lip), Vector2(outer - lip, h),
		Vector2(inner + lip, h), Vector2(inner, h - lip),
		Vector2(inner, -h + lip), Vector2(inner + lip, -h), Vector2(outer - lip, -h),
	], paint, part, 0, false, count, false)


func _insulator(y: float, r: float) -> void:
	_drum(0, y, 0, r, 0.113, INDIGO, 0, 4, true, 16)
	for side: int in [-1, 1]:
		_drum(0, y + side * 0.042, 0, r * 1.09, 0.043, CERAMIC, 0, 4, true, 16)


func _plinth(tall: float) -> void:
	_drum(0, 0.046, 0, 0.273, 0.088, BASE, 0, 0, true, 12)
	_drum(0, 0.112, 0, 0.198, 0.055, COPPER, 0, 0, true, 16)
	_drum(0, tall * 0.5, 0, 0.085, tall, IRON, 0, 0, true, 12)
	# Anchor the casting below the porcelain collars with a square bolt pattern.
	for sx: int in [-1, 1]:
		for sz: int in [-1, 1]:
			_drum(sx * 0.16, 0.102, sz * 0.16, 0.023, 0.028, BRASS, 0, 0, true, 6)
		_chamfer(sx * 0.093, tall * 0.46, 0.0, 0.044, tall * 0.69, 0.051, 0.009, TEAL)
	_insulator(tall * 0.51, 0.139)
	for n: float in [0.23, 0.71]:
		_drum(0, tall * n, 0, 0.137, 0.053, BRASS, 0, 0, true, 12)


func _reeds() -> ArrayMesh:
	return preload("res://tools/field/filament_press.gd").new().cast_braid(_rng)


func _cargo() -> void:
	# Only the pallet and runners are static. The plank, post and lid IDs
	# match the fourteen local pivots in yard.gdshader.
	_chamfer(0, 0.09, 0, 0.974, 0.06, 0.804, 0.014, BASE)
	for side: int in [-1, 1]:
		_chamfer(0.315 * side, 0.03, 0, 0.17, 0.06, 0.744, 0.012, IRON)
		var first: int = 1 if side > 0 else 2
		for row: int in 3:
			var y: float = 0.218 + 0.198 * row
			var part: int = first + 2 * row
			_chamfer(0, y, 0.366 * side, 0.728, 0.196, 0.068, 0.012, TEAL, part, 3)

		# The kick strip, winged brass seal and latch each occupy one plank.
		_chamfer(0, 0.206, 0.409 * side, 0.628, 0.075, 0.018, 0.007, BASE, first)
		for mark: int in range(-1, 2):
			_box(0.052 * mark, 0.206, 0.420 * side, 0.024, 0.042, 0.004, CERAMIC,
					first, 4, -0.36 * side)
		_cargo_seal(side, first + 2)
		_cargo_latch(side, first + 4)

		# The side grip folds flat against the panel. Its outermost edge
		# stays within 66 mm of the pivot when the fragment turns over.
		var flank: int = first + 6
		_chamfer(0.425 * side, 0.416, 0, 0.078, 0.592, 0.638, 0.014, BASE, flank)
		_chamfer(0.470 * side, 0.416, 0, 0.012, 0.502, 0.552, 0.005, TEAL, flank, 3)
		_chamfer(0.480 * side, 0.505, 0, 0.008, 0.148, 0.334, 0.003, HOLE, flank)
		_chamfer(0.4875 * side, 0.544, 0, 0.007, 0.043, 0.282, 0.003, IRON, flank)

		for end: int in [-1, 1]:
			_cargo_post(side, end, first + (8 if end > 0 else 10))

		# Neither the pressed lid nor its scuffed rail bridges the split.
		var lid: int = first + 12
		_chamfer(0.233 * side, 0.750, 0, 0.46, 0.076, 0.786, 0.014, IRON, lid)
		_chamfer(0.233 * side, 0.796, 0, 0.383, 0.016, 0.702, 0.006, TEAL, lid)
		_cargo_runner(0.337 * side, lid)


func _cargo_post(side: int, end: int, part: int) -> void:
	# Both guards replace sections of the post. The hex heads seat directly
	# on their outward flats and finish 61 mm from the pivot.
	_chamfer(0.414 * side, 0.416, 0.366 * end, 0.10, 0.376, 0.094, 0.011, BASE, part)
	for y: float in [0.174, 0.658]:
		_chamfer(0.422 * side, y, 0.366 * end, 0.116, 0.108, 0.094, 0.015, BRASS, part)
		_drum(0.422 * side, y, 0.420 * end, 0.029, 0.014, BASE, part, 0, false, 6)


func _cargo_latch(side: int, part: int) -> void:
	_chamfer(0, 0.614, 0.412 * side, 0.442, 0.142, 0.024, 0.010, BASE, part)
	_chamfer(0, 0.614, 0.432 * side, 0.224, 0.047, 0.016, 0.006, AMBER, part, 1)
	for hand: int in [-1, 1]:
		var x: float = 0.164 * hand
		_chamfer(x, 0.614, 0.433 * side, 0.066, 0.105, 0.018, 0.007, CERAMIC, part, 4)
		_drum(x, 0.632, 0.448 * side, 0.018, 0.012, BRASS, part, 0, false, 6)


func _cargo_seal(side: int, part: int) -> void:
	_chamfer(0, 0.416, 0.409 * side, 0.108, 0.108, 0.018, 0.007, BRASS, part, 0, PI / 4)
	_chamfer(0, 0.416, 0.424 * side, 0.060, 0.060, 0.012, 0.005, COPPER, part, 0, PI / 4)
	for wing: int in [-1, 1]:
		for row: int in 3:
			# Taper each feather to a clipped tip. The copper edge is the
			# thickness of the stamping, with the back on the enamel.
			var y: float = 0.455 - 0.046 * row
			var reach: float = 0.311 - 0.053 * row
			var root_x: float = 0.087 if row == 1 else 0.069
			var front: PackedVector3Array = PackedVector3Array()
			for p: Vector2 in [
				Vector2(root_x, y - 0.014), Vector2(reach - 0.027, y - 0.002),
				Vector2(reach, y + 0.027), Vector2(root_x + 0.016, y + 0.014),
			]:
				front.append(Vector3(p.x * wing, p.y, 0.413 * side))
			if wing != side:
				front.reverse()
			_face(front, BRASS, part, 0)
			var depth: Vector3 = Vector3.BACK * (0.013 * side)
			for i: int in front.size():
				var a: Vector3 = front[i]
				var b: Vector3 = front[(i + 1) % front.size()]
				_face([a - depth, b - depth, b, a], COPPER, part, 0)


func _cargo_runner(x: float, part: int) -> void:
	# Extrude a notched wear strip along the lid. The three V cuts expose
	# dark metal on one flank and catch the key light on the other.
	var profile: PackedVector2Array = PackedVector2Array([
		Vector2(-0.316, 0.810), Vector2(-0.298, 0.825),
		Vector2(0.123, 0.825), Vector2(0.136, 0.813), Vector2(0.144, 0.825),
		Vector2(0.169, 0.825), Vector2(0.182, 0.813), Vector2(0.190, 0.825),
		Vector2(0.215, 0.825), Vector2(0.228, 0.813), Vector2(0.236, 0.825),
		Vector2(0.298, 0.825), Vector2(0.316, 0.810),
	])
	var span: Vector3 = Vector3.RIGHT * 0.065
	for i: int in range(profile.size() - 1):
		var p: Vector2 = profile[i]
		var q: Vector2 = profile[i + 1]
		var a: Vector3 = Vector3(x - 0.0325, p.y, p.x)
		var b: Vector3 = Vector3(x - 0.0325, q.y, q.x)
		var foot_a: Vector3 = Vector3(a.x, 0.804, a.z)
		var foot_b: Vector3 = Vector3(b.x, 0.804, b.z)
		var paint: Color = CERAMIC if p.y == q.y else (BASE if p.y > q.y else IRON)
		_face([a, b, b + span, a + span], paint, part, 4 if p.y == q.y else 0)
		_face([foot_a, foot_b, b, a], IRON, part, 0)
		_face([foot_a + span, a + span, b + span, foot_b + span], IRON, part, 0)
		if i == 0:
			_face([foot_a, a, a + span, foot_a + span], IRON, part, 0)
		if i == profile.size() - 2:
			_face([foot_b, foot_b + span, b + span, b], IRON, part, 0)


func _chain() -> void:
	# Leave 10 mm above the first crown, with the two flanges carrying the pin.
	_chamfer(0, 3.772, 0, 0.35, 0.118, 0.28, 0.020, IRON)
	_chamfer(0, 3.79, -0.323, 0.171, 0.116, 0.766, 0.016, BASE)
	_chamfer(0, 3.75, -0.704, 0.281, 0.53, 0.09, 0.015, COPPER)
	# The fixed axle coincides with the swing pivot in yard.gdshader.
	_drum(0, 3.63, 0, 0.039, 0.256, BRASS, 0, 0, false, 8)
	for side: int in [-1, 1]:
		_drum(0, 3.63, 0.081 * side, 0.094, 0.05, INDIGO, 0, 4, false, 8)
		_drum(0, 3.63, 0.111 * side, 0.072, 0.018, CERAMIC, 0, 4, false, 8)

	# Opposite inner crowns touch at twice the clear half-length. A slight
	# turn around the vertical lets both alternating planes read from +Z.
	var clear_half: float = 0.045 + 0.055 - 0.017
	var bearing: float = 3.63 + 0.039
	for link: int in 14:
		var coat: Color = COPPER if link % 4 == 1 else IRON
		var yaw: float = 0.32 + (link % 2) * PI * 0.5
		_chain_link(bearing - clear_half, yaw, 0.045, 0.055, 0.017, coat)
		bearing -= 2.0 * clear_half

	# The heavier terminal eye seats in the top of the illuminated ferrule.
	_chain_link(bearing - 0.0655, 0.32, 0.0295, 0.056, 0.020, BRASS)
	_chamfer(0, 1.18, 0, 0.186, 0.108, 0.108, 0.018, BRASS, 1)
	_chamfer(0, 1.18, 0, 0.197, 0.042, 0.119, 0.007, AMBER, 1, 1)
	_chain_hook()


func _chain_link(
		y: float, yaw: float, straight: float, bend: float, stock: float, coat: Color
) -> void:
	# The radial frame is continuous across both tangencies and the closing seam.
	var across: Vector3 = Vector3(cos(yaw), 0, sin(yaw))
	var axis: Vector3 = across.cross(Vector3.UP)
	var path: PackedVector3Array = PackedVector3Array()
	var radial: PackedVector3Array = PackedVector3Array()
	for half: int in 2:
		var offset: float = straight if half == 0 else -straight
		for step: int in 7:
			var a: float = PI * (half + float(step) / 6.0)
			var outwards: Vector3 = across * cos(a) + Vector3.UP * sin(a)
			path.append(Vector3.UP * (y + offset) + outwards * bend)
			radial.append(outwards)

	# Six faces across the stock with continuous normals along the bends.
	# Worn patches belong only on the inside of the two load-bearing crowns.
	var polished: Color = coat.lerp(PAPER, 0.31)
	_surface.set_uv(Vector2(1, 0))
	for i: int in path.size():
		var k: int = (i + 1) % path.size()
		for j: int in 6:
			var a: float = TAU * j / 6.0
			var b: float = TAU * ((j + 1) % 6) / 6.0
			var contact: bool = i % 7 in [2, 3] and j in [2, 3]
			_surface.set_color(polished if contact else coat)
			var normals: PackedVector3Array = PackedVector3Array([
				radial[i] * cos(a) + axis * sin(a),
				radial[k] * cos(a) + axis * sin(a),
				radial[k] * cos(b) + axis * sin(b),
				radial[i] * cos(b) + axis * sin(b),
			])
			for corner: int in [0, 2, 1, 0, 3, 2]:
				var center: Vector3 = path[k] if corner == 1 or corner == 2 else path[i]
				_surface.set_normal(normals[corner])
				_surface.add_vertex(center + normals[corner] * stock)


func _chain_hook() -> void:
	# Stations specify centre X, centre Y, stock radius and outward angle.
	# The curved heel has a broad bearing surface and the bill tapers to brass.
	var profile: Array[Vector4] = [
		Vector4(0, 1.146, 0.030, PI),
		Vector4(0, 1.113, 0.030, 2.81),
		Vector4(-0.028, 1.082, 0.031, 2.40),
		Vector4(-0.055, 1.050, 0.032, 2.70),
	]
	for i: int in 9:
		var a: float = PI + PI * i / 8.0
		var radius: float = 0.034 - 0.013 * pow(maxf(cos(a), 0.0), 2)
		profile.append(Vector4(0.014 + 0.075 * cos(a), 1.014 + 0.075 * sin(a), radius, a))
	profile.append(Vector4(0.092, 1.038, 0.016, -0.26))
	profile.append(Vector4(0.103, 1.057, 0.008, -0.52))

	var previous: PackedVector3Array = PackedVector3Array()
	for i: int in profile.size():
		var station: Vector4 = profile[i]
		var center: Vector3 = Vector3(station.x, station.y, 0)
		var outward: Vector3 = Vector3(cos(station.w), sin(station.w), 0)
		var ring: PackedVector3Array = PackedVector3Array()
		for j: int in 8:
			var turn: float = TAU * j / 8.0
			ring.append(center + station.z * (outward * cos(turn) + Vector3.BACK * sin(turn)))
		if i > 0:
			for j: int in 8:
				var k: int = (j + 1) % 8
				var coat: Color = BRASS if i >= 12 else COPPER
				_face([previous[j], ring[j], ring[k], previous[k]], coat, 1, 0)
		previous = ring
	previous.reverse()
	_face(previous, BRASS, 1, 0)


func _street_column(top: float) -> void:
	# The footing rests on the paving. Negative profile distances are
	# heights because the vertical lathe advances down its axis.
	_turned(Vector3.ZERO, [
		Vector2(0.247, -0.096), Vector2(0.273, -0.074), Vector2(0.273, -0.022),
		Vector2(0.26, -0.012), Vector2(0.26, 0.0),
	], BASE, 0, 0, true, 12, true)
	_drum(0, 0.11, 0, 0.178, 0.044, COPPER, 0, 0, true, 12)
	for x: float in [-0.15, 0.15]:
		for z: float in [-0.15, 0.15]:
			_drum(x, 0.109, z, 0.026, 0.036, BRASS, 0, 0, true, 6)
	_turned(Vector3.ZERO, [
		Vector2(0.105, -0.251), Vector2(0.124, -0.222), Vector2(0.15, -0.204),
		Vector2(0.15, -0.14), Vector2(0.163, -0.128),
	], IRON, 0, 0, true, 12, false)
	var span: float = top - 0.175
	var mid: float = top - span * 0.5
	_drum(0, mid, 0, 0.102, span, BASE, 0, 0, true, 12)
	# Bury the ends of the flutes inside the brass bands. Nothing may
	# protrude through the tapered bottom casting or the fork saddle.
	var rib_mid: float = (0.276 + top - 0.116) * 0.5
	var rib_height: float = top - 0.116 - 0.276
	for side: int in [-1, 1]:
		_chamfer(side * 0.093, rib_mid, 0, 0.047, rib_height, 0.084, 0.012, TEAL)
		_chamfer(0, rib_mid, side * 0.094, 0.083, rib_height, 0.041, 0.012, IRON)
	# Two porcelain lips shelter the recessed blue belt. Long flutes
	# continue below the collar rather than ending in front of it.
	_insulator(mid, 0.133)
	for side: int in [-1, 1]:
		_drum(0, mid + side * 0.084, 0, 0.129, 0.044, COPPER, 0, 0, true, 12)
	for y: float in [0.276, top - 0.116]:
		_drum(0, y, 0, 0.146, 0.063, BRASS, 0, 0, true, 12)


func _lamp() -> void:
	_street_column(1.455)
	_turned(Vector3.ZERO, [
		Vector2(0.211, -1.566), Vector2(0.241, -1.535), Vector2(0.265, -1.523),
		Vector2(0.265, -1.498), Vector2(0.216, -1.484), Vector2(0.143, -1.412),
		Vector2(0.124, -1.412),
	], IRON, 0, 0, true, 16, true)
	_drum(0, 1.517, 0, 0.263, 0.039, COPPER, 0, 0, true, 16)
	# Retain the exact amber glass and its original live flicker group.
	_drum(0, 1.78, 0, 0.189, 0.48, AMBER, 0, 1, true, 20)
	for i: int in 8:
		var a: float = (i + 0.5) * PI / 4
		var w: float = 0.034 if i % 2 == 0 else 0.023
		_chamfer(0.212 * cos(a), 1.79, 0.212 * sin(a), w, 0.515, w, 0.007, BASE)
	for y: float in [1.648, 1.912]:
		_drum(0, y, 0, 0.219, 0.018, BASE, 0, 0, true, 16)
	for y: float in [1.564, 2.008]:
		_drum(0, y, 0, 0.234, 0.031, BRASS, 0, 0, true, 16)
	# A pitched rain cap overhangs the cage. Its raised edge shelters a
	# narrow dark strip above the same glass cylinder.
	_turned(Vector3.ZERO, [
		Vector2(0.067, -2.167), Vector2(0.115, -2.141), Vector2(0.158, -2.13),
		Vector2(0.246, -2.081), Vector2(0.265, -2.073), Vector2(0.265, -2.043),
		Vector2(0.239, -2.043), Vector2(0.227, -2.016),
	], COPPER, 0, 0, true, 16, true)
	_drum(0, 2.031, 0, 0.232, 0.031, BASE, 0, 0, true, 16)
	_drum(0, 2.159, 0, 0.085, 0.037, IRON, 0, 0, true, 10)


func _valve() -> void:
	_plinth(1.01)
	_drum(0, 0.89, 0, 0.175, 0.333, COPPER, 0, 0, false, 20)
	_drum(0, 0.89, 0.15, 0.089, 0.232, IRON)
	_rim(0.89, 0.28, 0.322, 0.052, RED, 1, 36)
	for n: int in 3:
		_chamfer(0, 0.89, 0.28, 0.656, 0.042, 0.052, 0.009, COPPER, 1, 0, n * PI / 3)
	_drum(0, 0.89, 0.316, 0.069, 0.065, BRASS, 1)
	_drum(0, 0.89, 0.358, 0.034, 0.030, BASE, 1, 0, false, 6)
	_drum(0, 1.172, 0, 0.117, 0.26, BASE, 0, 0, true)
	_drum(0, 1.31, 0, 0.165, 0.092, BRASS, 0, 0, true, 16)
	_drum(0, 1.356, 0, 0.13, 0.012, HOLE, 0, 0, true, 16)
	for y: float in [1.14, 1.225]:
		_drum(0, y, 0, 0.136, 0.028, COPPER, 0, 0, true, 16)


func _tread() -> void:
	_chamfer(0, 0.028, 0, 1.92, 0.04, 0.85, 0.009, HOLE)
	for side: int in [-1, 1]:
		_chamfer(0.91 * side, 0.063, 0, 0.124, 0.041, 0.85, 0.010, COPPER)
		_chamfer(0, 0.059, 0.394 * side, 1.87, 0.047, 0.053, 0.011, IRON)
		for i: int in 5:
			_box(0.91 * side, 0.09, -0.3 + 0.15 * i, 0.081, 0.016, 0.082, AMBER, 0, 2)
	for i: int in 14:
		_chamfer(-0.78 + 0.12 * i, 0.081, 0.0, 0.082, 0.054, 0.714, 0.011, IRON, 1)
		_box(-0.8 + 0.12 * i, 0.111, 0.0, 0.012, 0.009, 0.633, BASE, 1)


func _runoff() -> void:
	for n in 30:
		var pool: Array[Vector3] = [Vector3.UP * 0.033]
		for j in 2:
			var a: float = TAU * (n + j) / 30
			var r: float = 1.0 + 0.12 * sin(a * 3.0) + 0.07 * cos(a * 7.0)
			pool.append(Vector3(sin(a) * r * 1.41, 0.033, cos(a) * r * 0.89))
		_face(pool, TEAL, 0, 3)


func _meter() -> void:
	_plinth(1.334)
	_drum(0, 1.33, 0, 0.42, 0.212, COPPER, 0, 0, false, 40)
	_rim(1.33, 0.134, 0.381, 0.060, BRASS, 0, 40, 0.074)
	_drum(0, 1.33, 0.122, 0.355, 0.042, BASE, 0, 0, false, 40)
	_drum(0, 1.33, 0.142, 0.222, 0.011, HOLE, 0, 0, false, 28)
	for bolt: int in 4:
		var turn: float = PI / 4 + PI * bolt / 2
		_drum(0.381 * cos(turn), 1.33 + 0.381 * sin(turn), 0.177, 0.017, 0.015, IRON, 0, 0, false, 6)
	for n: int in 17:
		var a: float = 2.22 - 4.44 * n / 16
		var major: bool = n % 4 == 0
		var r: float = 0.287 if major else 0.305
		_box(
				-r * sin(a), 1.33 + r * cos(a), 0.151,
				0.023 if major else 0.016, 0.088 if major else 0.051,
				0.018, RED if n > 12 else MINT, 0, 1, a
		)
	# The counterweight and pointer both pivot about the live pressure shaft.
	_chamfer(0, 1.458, 0.181, 0.033, 0.345, 0.021, 0.005, AMBER, 1, 1)
	_chamfer(0, 1.255, 0.181, 0.061, 0.095, 0.031, 0.009, COPPER, 1)
	_drum(0, 1.33, 0.188, 0.059, 0.082, BRASS, 0, 0, false, 16)
	_drum(0, 1.33, 0.235, 0.031, 0.019, IRON, 0, 0, false, 6)
	_chamfer(0, 1.107, 0.15, 0.236, 0.09, 0.024, 0.011, COPPER)
	_box(0, 1.107, 0.17, 0.182, 0.053, 0.018, AMBER, 0, 2)


func _papers() -> void:
	for n in 7:
		var p := Vector3(
				_rng.randf_range(-0.65, 0.65),
				0.036 + n * 0.005,
				_rng.randf_range(-0.37, 0.37)
		)
		_box(p.x, p.y, p.z, 0.191, 0.003, 0.288, PAPER, n + 1)
		_box(p.x - 0.021, p.y + 0.003, p.z - 0.089, 0.106, 0.002, 0.04, RED, n + 1)
		for j in 3:
			_box(p.x, p.y + 0.003, p.z + j * 0.028, 0.122, 0.002, 0.01, BASE, n + 1)


func _turbine() -> void:
	# The west conduit ends 148 mm in front of the mounting plane.
	# Its pipes meet the rear can. Nothing penetrates the impeller well.
	_drum(0, 1.68, 0.115, 0.896, 0.19, BASE, 0, 0, false, 40)
	_rim(1.68, 0.278, 0.831, 0.113, IRON, 0, 48, 0.171)
	_rim(1.68, 0.365, 0.832, 0.037, BRASS, 0, 48, 0.024)
	_drum(0, 1.68, 0.215, 0.779, 0.022, HOLE, 0, 0, false, 40)
	for i: int in 7:
		_vane(TAU * i / 7)
	_drum(0, 1.68, 0.286, 0.205, 0.118, COPPER, 1, 0, false, 20)
	_drum(0, 1.68, 0.349, 0.139, 0.038, BRASS, 1, 0, false, 20)
	_drum(0, 1.68, 0.373, 0.111, 0.028, AMBER, 1, 2, false, 20)
	for i: int in 3:
		_chamfer(0, 1.68, 0.41, 1.69, 0.032, 0.045, 0.009, IRON, 0, 0, i * PI / 3)
	_drum(0, 1.68, 0.415, 0.048, 0.06, BRASS, 0, 0, false, 6)
	for i: int in 6:
		var a: float = i * PI / 3
		_drum(0.832 * cos(a), 1.68 + 0.832 * sin(a), 0.405, 0.041, 0.064, BASE, 0, 0, false, 8)
		_drum(0.832 * cos(a), 1.68 + 0.832 * sin(a), 0.442, 0.027, 0.019, BRASS, 0, 0, false, 6)


func _vane(phase: float) -> void:
	# A pitched blade sweeps back and gains chord towards its copper tip.
	# Its entire cross section must stay inside the stationary safety ring.
	var previous: PackedVector3Array = PackedVector3Array()
	var stations: Array[float] = [0.148, 0.28, 0.48, 0.658, 0.708]
	for i: int in stations.size():
		var r: float = stations[i]
		var a: float = phase + 0.54 * r * r
		var width: float = 0.034 + 0.198 * r
		var edge: Vector3 = Vector3(cos(a), sin(a), 0)
		var center: Vector3 = Vector3(-sin(a) * r, 1.68 + cos(a) * r, 0.288)
		var ring: PackedVector3Array = PackedVector3Array()
		for p: Vector2 in [
			Vector2(-1, -0.022), Vector2(0.89, 0.006), Vector2(1, 0.018),
			Vector2(0.95, 0.028), Vector2(0, 0.017), Vector2(-0.94, -0.005),
		]:
			ring.append(center + edge * width * p.x + Vector3.BACK * p.y)
		if i == 0:
			_face(ring, TEAL, 1, 0)
		else:
			for j: int in ring.size():
				var k: int = (j + 1) % ring.size()
				var surface: Color = BRASS if i == stations.size() - 1 else TEAL
				if j == 2:
					surface = Color(IRON, 0.0)
				_face([previous[j], ring[j], ring[k], previous[k]], surface, 1, 0)
		previous = ring
	previous.reverse()
	_face(previous, BRASS, 1, 0)


func _street_axle() -> void:
	# The spindle sits on the actual shader pivot. No other part of
	# the stationary fork enters the swept cylinder of the display.
	var left := Vector3(-0.733, 1.57, 0)
	var right := Vector3(0.733, 1.57, 0)
	for i: int in 10:
		var a: float = TAU * i / 10
		var b: float = TAU * (i + 1) / 10
		var u := Vector3(0, cos(a), sin(a)) * 0.036
		var v := Vector3(0, cos(b), sin(b)) * 0.036
		_face([left + u, left + v, right + v, right + u], IRON, 0, 0)
		_face([left, left + v, left + u], BASE, 0, 0)
		_face([right, right + u, right + v], BASE, 0, 0)


func _sign() -> void:
	_street_column(1.211)
	_chamfer(0, 1.209, 0, 1.44, 0.106, 0.142, 0.023, BASE)
	_chamfer(0, 1.18, 0, 0.321, 0.17, 0.228, 0.022, TEAL)
	_street_axle()
	for side: int in [-1, 1]:
		_chamfer(0.258 * side, 1.078, 0, 0.495, 0.075, 0.087, 0.017, IRON, 0, 0, side * 0.41)
		_chamfer(0.681 * side, 1.401, 0, 0.068, 0.411, 0.134, 0.017, COPPER)
		_chamfer(0.682 * side, 1.254, 0, 0.103, 0.116, 0.156, 0.016, IRON)
		_chamfer(0.688 * side, 1.57, 0, 0.082, 0.144, 0.136, 0.018, CERAMIC, 0, 4)
		for face: int in [-1, 1]:
			_drum(0.69 * side, 1.57, face * 0.069, 0.032, 0.029, IRON, 0, 0, false, 6)
			_chamfer(0.385 * side, 1.214, face * 0.071, 0.478, 0.029, 0.016, 0.006, COPPER)
	# Both faces sit on a stiffened, moving tray. Only the original
	# warning paint and the three reversed arrows carry the signal code.
	_chamfer(0, 1.57, 0, 1.27, 0.46, 0.126, 0.019, COPPER, 1)
	_chamfer(0, 1.57, 0, 1.21, 0.389, 0.147, 0.012, BASE, 1)
	for face: int in [-1, 1]:
		for side: int in [-1, 1]:
			_chamfer(0, 1.57 + side * 0.205, face * 0.064, 1.174, 0.031, 0.026, 0.007, BRASS, 1)
			_chamfer(side * 0.586, 1.57, face * 0.069, 0.057, 0.41, 0.027, 0.008, IRON, 1)
			for y: float in [1.402, 1.738]:
				_drum(side * 0.586, y, face * 0.083, 0.019, 0.019, BRASS, 1, 0, false, 6)
	for i: int in 7:
		_box(-0.448 + 0.149 * i, 1.57, 0.082, 0.066, 0.235, 0.018, AMBER, 1, 2, -0.43)
	for i in 3:
		for side: int in [-1, 1]:
			_box(
					-0.284 + i * 0.283,
					1.57 + 0.068 * side,
					-0.082,
					0.207,
					0.058,
					0.018,
					MINT,
					2,
					2,
					side * 0.72
			)


func _beacon() -> void:
	_plinth(1.331)
	_drum(0, 1.54, 0, 0.224, 0.44, BASE, 1, 0, true, 20)
	for side: int in [-1, 1]:
		_chamfer(0, 1.54, side * 0.184, 0.295, 0.266, 0.119, 0.024, RED, 1, 1)
		_rim(1.54, side * 0.254, 0.11, 0.022, IRON, 1, 16)
		_drum(0, 1.54, side * 0.249, 0.101, 0.041, AMBER, 1, 1, false, 16)
	for y: float in [1.302, 1.773]:
		_drum(0, y, 0, 0.325, 0.084, COPPER, 0, 0, true, 20)
	_drum(0, 1.826, 0, 0.163, 0.062, IRON, 0, 0, true)


func _lock() -> void:
	_drum(0, 0.079, 0, 0.392, 0.112, COPPER, 0, 0, true, 20)
	_drum(0, 0.146, 0, 0.338, 0.076, HOLE, 0, 0, true, 20)
	_drum(0, 0.647, 0, 0.281, 0.954, IRON, 1, 0, true, 20)
	for y: float in [0.363, 0.74, 0.95]:
		_drum(0, y, 0, 0.294, 0.068, AMBER, 1, 2, true, 20)
	_drum(0, 1.134, 0, 0.306, 0.096, BASE, 1, 0, true, 20)
	_drum(0, 1.185, 0, 0.19, 0.022, COPPER, 1, 0, true, 16)
	_drum(0, 1.199, 0, 0.105, 0.019, BASE, 1, 0, true, 8)
