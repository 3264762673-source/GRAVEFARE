extends SceneTree
## Offline casting jig. The gameplay prefab only loads the baked, single-surface mesh.
## Run with -- --write to replace the mesh, otherwise verify the checked-in casting.

enum Part {
	WELL,
	PAINT,
	STEEL,
	BRASS,
	IDLE,
	INWARD,
	LATCH,
	SLOT,
}

const FACE := "res://assets/models/SevenTerminal/PressureFace.res"
const DIAL := Vector2(0.0, 0.067)
const AREA := Vector2(1.08, 0.66)
## The right hand covers the lower-right corner in the field camera.
const TRACK := Vector2(-0.315, -0.376)
const HALF_LENGTH: float = 0.505

var _surface := SurfaceTool.new()
var _failures: int = 0


func _initialize() -> void:
	_surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	_surface.set_smooth_group(-1)
	_housing()
	_register()
	_latch()
	_surface.generate_normals()
	_surface.index()
	var result: ArrayMesh = _surface.commit()
	if "--write" in OS.get_cmdline_user_args():
		_verify(ResourceSaver.save(result, FACE, ResourceSaver.FLAG_COMPRESS) == OK, "cast")
	var baked: ArrayMesh = load(FACE) as ArrayMesh
	if baked != null:
		_verify(baked.get_surface_count() == 1, "single pass")
		var triangles: int = baked.surface_get_array_index_len(0) / 3
		_verify(triangles < 1600, "mobile triangle budget")
		var arrays: Array = baked.surface_get_arrays(0)
		_verify(arrays == result.surface_get_arrays(0), "baked face differs from jig")
		var coords: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		var tags: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var bounds: Dictionary[int, Vector2] = {}
		for at: int in coords.size():
			var part: int = roundi(tags[at].x)
			if part < Part.IDLE:
				continue
			_verify(normals[at].z > 0.99, "lit face winding")
			var extent: Vector2 = bounds.get(part, Vector2(1.0, 0.0))
			bounds[part] = Vector2(minf(extent.x, coords[at].x), maxf(extent.y, coords[at].x))
		_verify(bounds.size() == 4, "independent markings")
		_verify(bounds[Part.SLOT].is_equal_approx(Vector2(0.0, 1.0)), "slot endpoints")
		_verify(bounds[Part.INWARD].is_equal_approx(Vector2(0.0, 1.0)), "inward endpoints")
		print("TERMINAL_CAST triangles=%d vertices=%d" % [triangles, coords.size()])
	else:
		_verify(false, "baked mesh missing")
	print("TERMINAL_CAST_RESULT failures=%d" % _failures)
	quit(_failures)


func _verify(ok: bool, message: String) -> void:
	if not ok:
		_failures += 1
		push_error(message)


func _housing() -> void:
	var back: PackedVector2Array = _cut(Vector2.ZERO, AREA - Vector2(0.021, 0.021), 0.168)
	var base: PackedVector2Array = _cut(Vector2.ZERO, AREA, 0.18)
	var shoulder: PackedVector2Array = _cut(Vector2.ZERO, Vector2(1.066, 0.646), 0.172)
	var roll: PackedVector2Array = _cut(Vector2.ZERO, Vector2(1.028, 0.608), 0.155)
	var rim: PackedVector2Array = _cut(Vector2.ZERO, AREA - Vector2(0.07, 0.07), 0.145)
	var lip: PackedVector2Array = _cut(Vector2.ZERO, Vector2(0.937, 0.527), 0.106)
	var seat: PackedVector2Array = _cut(Vector2.ZERO, Vector2(0.903, 0.488), 0.087)
	var glass: PackedVector2Array = _cut(Vector2.ZERO, Vector2(0.891, 0.476), 0.080)
	_cap(back, -0.104, Part.STEEL, false)
	_band(back, base, -0.104, -0.083, Part.STEEL)
	_band(base, base, -0.083, 0.029, Part.STEEL)
	_band(base, shoulder, 0.029, 0.055, Part.PAINT, 0.20, 0.34)
	_band(shoulder, roll, 0.055, 0.099, Part.PAINT, 0.34, 0.78)
	_band(roll, rim, 0.099, 0.108, Part.PAINT, 0.78, 1.0)
	_band(rim, lip, 0.108, 0.108, Part.PAINT, 1.0, 0.16)
	_band(lip, seat, 0.108, 0.092, Part.BRASS)
	_band(seat, glass, 0.092, 0.076, Part.WELL)
	_cap(glass, 0.076, Part.WELL)
	for hand: float in [-1.0, 1.0]:
		for up: float in [-1.0, 1.0]:
			_fastener(Vector2(hand * 0.965, up * 0.417), 0.049, 0.092, 0.137, Part.STEEL)
		for row: float in [-0.116, 0.0, 0.116]:
			var hook := Vector2(hand * 0.98, row)
			var shoe: PackedVector2Array = _cut(hook, Vector2(0.096, 0.039), 0.016)
			var knuckle: PackedVector2Array = _cut(hook, Vector2(0.091, 0.035), 0.015)
			var foot: PackedVector2Array = _cut(hook, Vector2(0.079, 0.024), 0.012)
			_band(shoe, knuckle, 0.039, 0.124, Part.BRASS)
			_band(knuckle, foot, 0.124, 0.138, Part.STEEL)
			_cap(foot, 0.138, Part.STEEL)
		var band := Vector2(hand * 0.572, 0.397)
		var trim: PackedVector2Array = _cut(band, Vector2(0.284, 0.054), 0.019)
		var ridge: PackedVector2Array = _cut(band, Vector2(0.274, 0.047), 0.015)
		var tab: PackedVector2Array = _cut(band, Vector2(0.259, 0.036), 0.011)
		_band(trim, ridge, 0.076, 0.107, Part.BRASS)
		_band(ridge, tab, 0.107, 0.118, Part.PAINT, 1.0, 0.0)
		_cap(tab, 0.118, Part.PAINT)
		for lug: int in range(-1, 2):
			var center := band + Vector2(lug * 0.153, 0.0)
			_cap(_cut(center, Vector2(0.052, 0.015), 0.009), 0.121, Part.WELL)


func _fastener(center: Vector2, radius: float, base: float, top: float, metal: Part) -> void:
	# A short hexagonal head with an actual recessed drive and a machined land.
	var shank: PackedVector2Array = _ring(center, radius, 6)
	var head: PackedVector2Array = _ring(center, radius * 0.79, 6)
	var mouth: PackedVector2Array = _ring(center, radius * 0.44, 6)
	var drive: PackedVector2Array = _ring(center, radius * 0.35, 6)
	_band(shank, shank, base, top - radius * 0.22, metal)
	_band(shank, head, top - radius * 0.22, top, metal)
	_band(head, mouth, top, top, Part.BRASS)
	_band(mouth, drive, top, top - radius * 0.32, Part.STEEL)
	_cap(drive, top - radius * 0.32, Part.WELL)


func _register() -> void:
	var base: PackedVector2Array = _cut(TRACK, Vector2(HALF_LENGTH + 0.076, 0.122), 0.035)
	var lip: PackedVector2Array = _cut(TRACK, Vector2(HALF_LENGTH + 0.055, 0.104), 0.026)
	var ledge: PackedVector2Array = _cut(TRACK, Vector2(HALF_LENGTH + 0.034, 0.088), 0.022)
	var channel: PackedVector2Array = _cut(TRACK, Vector2(HALF_LENGTH, 0.061), 0.015)
	_band(base, lip, 0.076, 0.133, Part.PAINT, 0.0, 0.96)
	_band(lip, ledge, 0.133, 0.133, Part.STEEL)
	_band(ledge, channel, 0.133, 0.099, Part.STEEL)
	_cap(channel, 0.099, Part.SLOT)
	for n: int in range(-4, 5):
		var tick := TRACK + Vector2(float(n) * HALF_LENGTH / 5.0, 0.132)
		var height: float = 0.041 if n == 0 else 0.024
		# Taper the marks into the housing so they stay attached at grazing angles.
		var root_loop := PackedVector2Array()
		var tip_loop := PackedVector2Array()
		for corner: Vector2 in [Vector2.ONE, Vector2(-1, 1), -Vector2.ONE, Vector2(1, -1)]:
			root_loop.append(tick + corner * Vector2(0.018, height + 0.006))
			tip_loop.append(tick + corner * Vector2(0.013, height))
		_band(root_loop, tip_loop, 0.076, 0.138, Part.BRASS)
		_cap(tip_loop, 0.138, Part.BRASS)
	# A ribbed service cover occupies the blind corner next to the readout.
	var block := Vector2(0.582, TRACK.y)
	var shell: PackedVector2Array = _cut(block, Vector2(0.288, 0.126), 0.048)
	var edge: PackedVector2Array = _cut(block, Vector2(0.271, 0.112), 0.042)
	var lid: PackedVector2Array = _cut(block, Vector2(0.251, 0.092), 0.037)
	_band(shell, edge, 0.076, 0.127, Part.PAINT, 0.04, 0.65)
	_band(edge, lid, 0.127, 0.142, Part.PAINT, 0.65, 1.0)
	_cap(lid, 0.142, Part.STEEL)
	for n: int in range(-1, 2):
		var groove := block + Vector2(n * 0.073, 0.0)
		var collar: PackedVector2Array = _cut(groove, Vector2(0.024, 0.067), 0.016)
		var inset: PackedVector2Array = _cut(groove, Vector2(0.017, 0.06), 0.012)
		_band(collar, inset, 0.142, 0.15, Part.STEEL)
		_cap(inset, 0.15, Part.WELL)
	for hand: float in [-1.0, 1.0]:
		var stud := block + Vector2(hand * 0.18, 0.0)
		_fastener(stud, 0.04, 0.142, 0.164, Part.BRASS)


func _latch() -> void:
	# Smooth around the spindle, keeping each change of tool angle crisp.
	const SIDES: int = 32
	var dish: PackedVector2Array = _ring(DIAL, 0.341, SIDES)
	var shoulder: PackedVector2Array = _ring(DIAL, 0.333, SIDES)
	var rim: PackedVector2Array = _ring(DIAL, 0.319, SIDES)
	var land: PackedVector2Array = _ring(DIAL, 0.301, SIDES)
	var seat: PackedVector2Array = _ring(DIAL, 0.282, SIDES)
	var drum: PackedVector2Array = _ring(DIAL, 0.271, SIDES)
	_surface.set_smooth_group(1)
	_band(dish, shoulder, 0.076, 0.104, Part.STEEL)
	_surface.set_smooth_group(2)
	_band(shoulder, rim, 0.104, 0.117, Part.STEEL)
	_surface.set_smooth_group(3)
	_band(rim, land, 0.117, 0.117, Part.BRASS)
	_surface.set_smooth_group(4)
	_band(land, seat, 0.117, 0.106, Part.BRASS)
	_surface.set_smooth_group(5)
	_band(seat, drum, 0.106, 0.097, Part.WELL)
	_surface.set_smooth_group(-1)
	_cap(drum, 0.097, Part.WELL)
	_socket(_cut(DIAL, Vector2(0.257, 0.066), 0.026), DIAL, Part.IDLE)
	var crown := PackedVector2Array(
			[
				Vector2(-0.22, 0.406),
				Vector2(-0.164, 0.461),
				Vector2(0.164, 0.461),
				Vector2(0.22, 0.406),
				Vector2(0.22, 0.324),
				Vector2(0.088, 0.324),
				Vector2(0.088, 0.195),
				Vector2(-0.088, 0.195),
				Vector2(-0.088, 0.324),
				Vector2(-0.22, 0.324),
			]
	)
	_socket(crown, Vector2(0.0, 0.36), Part.LATCH)
	for side: float in [-1.0, 1.0]:
		var vane := PackedVector2Array()
		for corner: Vector2 in [
			Vector2(0.846, -0.130),
			Vector2(0.540, -0.130),
			Vector2(0.316, 0.067),
			Vector2(0.540, 0.264),
			Vector2(0.846, 0.264),
			Vector2(0.649, 0.067),
		]:
			vane.append(corner * Vector2(side, 1.0))
		_socket(vane, Vector2(0.548 * side, DIAL.y), Part.INWARD)


func _socket(face: PackedVector2Array, center: Vector2, part: Part) -> void:
	var rim := PackedVector2Array()
	var land := PackedVector2Array()
	var edge := PackedVector2Array()
	for vertex: Vector2 in face:
		rim.append(center + (vertex - center) * 1.10)
		land.append(center + (vertex - center) * 1.16)
		edge.append(center + (vertex - center) * 1.21)
	_band(edge, land, 0.076, 0.132, Part.PAINT, 0.0, 0.58)
	_band(land, rim, 0.132, 0.143, Part.PAINT, 0.58, 1.0)
	_band(rim, face, 0.143, 0.122, Part.STEEL)
	_cap(face, 0.122, part)


func _cut(center: Vector2, half: Vector2, radius: float) -> PackedVector2Array:
	var result := PackedVector2Array()
	for sign_pair: Vector2 in [Vector2.ONE, Vector2(-1, 1), -Vector2.ONE, Vector2(1, -1)]:
		var first := Vector2(radius, 0)
		var second := Vector2(0, radius)
		if sign_pair.x == sign_pair.y:
			first = Vector2(0, radius)
			second = Vector2(radius, 0)
		result.append(center + (half - first) * sign_pair)
		result.append(center + (half - second) * sign_pair)
	return result


func _ring(center: Vector2, radius: float, count: int) -> PackedVector2Array:
	var result := PackedVector2Array()
	for n: int in count:
		result.append(center + Vector2.from_angle(TAU * float(n) / float(count)) * radius)
	return result


func _band(
		outer: PackedVector2Array,
		inner: PackedVector2Array,
		back: float,
		front: float,
		part: Part,
		edge_a: float = 0.0,
		edge_b: float = 0.0
) -> void:
	var clockwise: bool = Geometry2D.is_polygon_clockwise(outer)
	for n: int in outer.size():
		var next: int = wrapi(n + (-1 if clockwise else 1), 0, outer.size())
		_corner(outer[n], back, part, edge_a)
		_corner(inner[next], front, part, edge_b)
		_corner(outer[next], back, part, edge_a)
		_corner(outer[n], back, part, edge_a)
		_corner(inner[n], front, part, edge_b)
		_corner(inner[next], front, part, edge_b)


func _cap(loop: PackedVector2Array, depth: float, part: Part, front: bool = true) -> void:
	var tris: PackedInt32Array = Geometry2D.triangulate_polygon(loop)
	_verify(tris.size() == (loop.size() - 2) * 3, "triangulation")
	for index: int in range(0, tris.size(), 3):
		_corner(loop[tris[index]], depth, part)
		_corner(loop[tris[index + (2 if front else 1)]], depth, part)
		_corner(loop[tris[index + (1 if front else 2)]], depth, part)


func _corner(p: Vector2, depth: float, part: Part, edge: float = 0.0) -> void:
	var u: float = (p.x - TRACK.x + HALF_LENGTH) / (2.0 * HALF_LENGTH)
	if part == Part.INWARD:
		u = inverse_lerp(0.846, 0.316, absf(p.x))
	# Authored contact patches punched through the coating at the latch and lower lip.
	var wear: float = 0.15
	for chip: Vector2 in [
		Vector2(-0.865, -0.590),
		Vector2(1.02, 0.48),
		Vector2(0.80, -0.29),
		Vector2(-0.248, 0.417),
		Vector2(0.285, 0.067),
		Vector2(-0.527, -0.185),
	]:
		wear = maxf(wear, 1.0 - p.distance_to(chip) * 5.5)
	_surface.set_uv(Vector2(clampf(u, 0.0, 1.0), wear))
	_surface.set_uv2(Vector2(float(part), edge))
	_surface.add_vertex(Vector3(p.x, p.y, depth))
