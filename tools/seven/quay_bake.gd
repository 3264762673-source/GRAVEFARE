extends SceneTree
## Author the maintenance walk in metres. Run with Godot 4.7 --headless --script
## res://tools/seven/quay_bake.gd. Only single-surface resources are shipped.
## The signal pivots and the whole walk remain editable in Quay.tscn.

const OUTPUT: String = "res://assets/models/SeventhQuay/"
const U: Vector3 = Vector3.UP
const X: Vector3 = Vector3.RIGHT
const Z: Vector3 = Vector3.BACK
# Alpha is the finish. The first two values identify the lamp glasses.
const FIRE := Color("ffcf7100")
const ICE := Color("a8f3ff0a")
const GILT := Color("f4c98f37")
const BRASS := Color("bc80424e")
const BUS := Color("b8593359")
const ROSE := Color("8b402c78")
const STEEL := Color("84a3b84d")
const NAVY := Color("28436079")
const PAINT := Color("3559746f")
const RED := Color("96443781")
const MILK := Color("eacda489")
const RUST := Color("66362c9c")
const IRON := Color("222a36aa")
const SEAL := Color("141a24ce")
const SLATE := Color("53484bfb")
const PLATE := Color("4c4c54fb")
const DECK_Z: float = -4.8
const LENGTH: float = 16.2
const PITCH: float = 2.7

var _verts: PackedVector3Array
var _normals: PackedVector3Array
var _colors: PackedColorArray
var _indices: PackedInt32Array
var _total: int = 0
var _errors: int = 0


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT))
	_walk()
	_save("SolePlates")
	_fence()
	_save("Conduit")
	_relay()
	_save("Relay")
	_lever()
	_save("Semaphore")
	_sheave()
	_save("Sheave")
	_pier()
	_save("Suspension")
	print("QUAY_BAKE_RESULT faces=", _total, " failures=", _errors)
	quit(1 if _errors else 0)


func _save(label: String) -> void:
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _verts
	arrays[Mesh.ARRAY_NORMAL] = _normals
	arrays[Mesh.ARRAY_COLOR] = _colors
	arrays[Mesh.ARRAY_INDEX] = _indices
	var mesh: ArrayMesh = ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_name(0, label)
	var error: Error = ResourceSaver.save(
			mesh,
			OUTPUT + label + ".res",
			ResourceSaver.FLAG_COMPRESS
	)
	print(
			"QUAY_PART ",
			label,
			" points=",
			_verts.size(),
			" faces=",
			_indices.size() / 3,
			" error=",
			error
	)
	if error != OK:
		_errors += 1
	_total += _indices.size() / 3
	_verts = PackedVector3Array()
	_normals = PackedVector3Array()
	_colors = PackedColorArray()
	_indices = PackedInt32Array()


func _vertex(p: Vector3, n: Vector3, c: Color) -> void:
	_verts.append(p)
	_normals.append(n)
	_colors.append(c)


func _quad(i: int, j: int, k: int, l: int) -> void:
	_indices.append_array(PackedInt32Array([i, k, j, j, k, l]))


func _flat(a: Vector3, b: Vector3, c: Vector3, d: Vector3, paint: Color) -> void:
	var n: Vector3 = (b - a).cross(c - a).normalized()
	var i: int = _verts.size()
	for at: Vector3 in [a, b, c, d]:
		_vertex(at, n, paint)
	_quad(i, i + 1, i + 2, i + 3)


func _end(ring: PackedVector3Array, n: Vector3, paint: Color) -> void:
	var base: int = _verts.size()
	for v: Vector3 in ring:
		_vertex(v, n, paint)
	for i: int in range(2, ring.size()):
		_indices.append_array(PackedInt32Array([base, base + i, base + i - 1]))


func _tangent(axis: Vector3) -> Vector3:
	var up: Vector3 = Z if absf(axis.y) > 0.9 else U
	return up.cross(axis).normalized()


# A turned profile with optional taper. Flat faces are split at the creases.
func _turn(
		a: Vector3,
		b: Vector3,
		ra: float,
		rb: float,
		paint: Color,
		sides: int = 12,
		caps: bool = false
) -> void:
	var direction: Vector3 = (b - a).normalized()
	var along: Vector3 = _tangent(direction)
	var across: Vector3 = direction.cross(along)
	var slope: float = (ra - rb) / a.distance_to(b)
	var start: int = _verts.size()
	var back: PackedVector3Array
	var front: PackedVector3Array
	for i: int in sides:
		var theta: float = TAU * i / sides
		var r: Vector3 = along * cos(theta) + across * sin(theta)
		var n: Vector3 = (r + slope * direction).normalized()
		_vertex(a + r * ra, n, paint)
		_vertex(b + r * rb, n, paint)
		if caps:
			back.append(a + r * ra)
			front.append(b + r * rb)
		var k: int = start + i * 2
		var j: int = start + ((i + 1) % sides) * 2
		_quad(k, j, k + 1, j + 1)
	if caps:
		back.reverse()
		_end(back, -direction, paint)
		_end(front, direction, paint)


func _pipe(a: Vector3, b: Vector3, r: float, paint: Color, sides: int = 10) -> void:
	_turn(a, b, r, r, paint, sides)


func _boss(
		p: Vector3,
		normal: Vector3,
		r: float,
		depth: float,
		paint: Color,
		sides: int = 8
) -> void:
	_turn(p, p + normal * depth, r, r * 0.72, paint, sides, true)


func _panel(
		p: Vector3,
		normal: Vector3,
		size: Vector3,
		cut: float,
		color: Color,
		width_axis: Vector3 = X
) -> void:
	var x: Vector3 = width_axis * (size.x * 0.5)
	var y: Vector3 = normal.cross(width_axis) * (size.y * 0.5)
	var z: Vector3 = normal * (size.z * 0.5)
	var dx: Vector3 = width_axis * cut
	var dy: Vector3 = normal.cross(width_axis) * cut
	var ring: PackedVector3Array
	if cut > 0:
		(
				ring
		) = [
			-x - y + dx,
			x - y - dx,
			x - y + dy,
			x + y - dy,
			x + y - dx,
			-x + y + dx,
			-x + y - dy,
			-x - y + dy,
		]
	else:
		ring = [-x - y, x - y, x + y, -x + y]
	var front: PackedVector3Array
	var back: PackedVector3Array
	for i: int in ring.size():
		var a: Vector3 = p + ring[i]
		var b: Vector3 = p + ring[(i + 1) % ring.size()]
		_flat(a - z, b - z, a + z, b + z, color)
		front.append(a + z)
		back.append(a - z)
	back.reverse()
	_end(back, -normal, color)
	_end(front, normal, color)


func _sag(a: Vector3, b: Vector3, slack: float, r: float, paint: Color, steps: int = 10) -> void:
	var prev: Vector3 = a
	for k: int in range(1, steps + 1):
		var t: float = float(k) / steps
		var next: Vector3 = a.lerp(b, t) - U * (4.0 * t * (1.0 - t) * slack)
		_pipe(prev, next, r, paint, 6)
		prev = next


func _walk() -> void:
	var middle: Vector3 = Z * (DECK_Z + LENGTH * 0.5)
	_panel(middle - U * 0.17, U, Vector3(3.68, LENGTH, 0.19), 0.0, SEAL)
	for i: int in 12:
		var origin: Vector3 = Z * (DECK_Z + (i + 0.5) * PITCH * 0.5)
		_panel(origin - U * 0.045, U, Vector3(2.25, 1.32, 0.09), 0.082, PLATE if i % 3 else SLATE)
		for side: int in [-1, 1]:
			var edge: Vector3 = origin + X * side * 1.415
			_panel(edge - U * 0.05, U, Vector3(0.534, 1.32, 0.1), 0.045, SLATE)
			_panel(
					edge - X * side * 0.18 + U * 0.002,
					U,
					Vector3(0.065, 1.289, 0.004),
					0.01,
					BRASS if i % 3 else ROSE
			)
			for z: float in [-0.565, 0.565]:
				_boss(origin + X * side * 1.01 + Z * z, U, 0.037, 0.012, STEEL, 6)
			# Shallow slots and short brass tread marks survive even a grazing shot.
			for j: int in 7:
				var p: Vector3 = edge + Z * (j - 3) * 0.15 + X * side * 0.053
				_panel(
						p + U * 0.004,
						U,
						Vector3(0.25, 0.049, 0.008),
						0.0,
						IRON,
						X.rotated(U, 0.26 * side)
				)
			for j: int in 3:
				_panel(
						origin + X * side * (0.7 - j * 0.23) + U * 0.001,
						U,
						Vector3(0.077, 0.043, 0.002),
						0.0,
						RUST
				)
	for side: int in [-1, 1]:
		var curb: Vector3 = middle + X * side * 1.77
		_panel(curb - U * 0.05, U, Vector3(0.17, LENGTH, 0.24), 0.0, NAVY)
		_panel(curb + U * 0.07, U, Vector3(0.19, LENGTH, 0.023), 0.0, STEEL)


func _fence() -> void:
	# Each bay carries a copper line below the enamel handrail.
	var a: Vector3 = Z * DECK_Z
	var b: Vector3 = a + Z * (LENGTH - 0.15)
	_pipe(a + U * 1.03, b + U * 1.03, 0.062, NAVY, 14)
	_pipe(a + U * 1.081, b + U * 1.081, 0.021, BRASS, 8)
	_pipe(a + U * 0.615, b + U * 0.615, 0.043, BUS)
	_pipe(a + U * 0.51, b + U * 0.51, 0.028, ROSE)
	_pipe(a + U * 0.18, b + U * 0.18, 0.043, IRON)
	for i: int in 7:
		var p: Vector3 = a + Z * (i * PITCH + 0.81) if i < 6 else b
		_panel(p + U * 0.136, U, Vector3(0.239, 0.32, 0.19), 0.048, IRON)
		_panel(p + U * 0.226, U, Vector3(0.245, 0.299, 0.036), 0.043, BRASS)
		_turn(p + U * 0.234, p + U * 0.965, 0.107, 0.084, PAINT, 8)
		_turn(p + U * 0.503, p + U * 0.68, 0.117, 0.119, NAVY, 8, true)
		for h: float in [0.487, 0.674, 0.925]:
			_turn(p + U * h, p + U * (h + 0.024), 0.12, 0.115, BRASS, 8, true)
		_turn(p + U * 0.95, p + U * 1.122, 0.099, 0.12, NAVY, 10, true)
		_boss(p + U * 1.12, U, 0.122, 0.037, STEEL)
		_boss(p + U * 1.156, U, 0.081, 0.028, BRASS)
		for h: float in [0.6, 1.032]:
			_boss(p + U * h - Z * 0.086, -Z, 0.052, 0.04, BRASS, 8)
			_boss(p + U * h - Z * 0.124, -Z, 0.029, 0.014, GILT, 6)
		for dz: float in [0.135, -0.135]:
			_turn(
					p + U * 0.615 + Z * (dz - 0.04),
					p + U * 0.615 + Z * (dz + 0.04),
					0.059,
					0.059,
					BRASS,
					8,
					true
			)
		if i < 6:
			var bay: float = minf(PITCH, b.z - p.z)
			var lug: Vector3 = p + X * 0.094 + U * 0.866
			_sag(lug, lug + Z * bay, 0.56 + 0.06 * (i % 2), 0.018, SEAL)
			_sag(lug + X * 0.009, lug + X * 0.009 + Z * bay, 0.46, 0.01, ROSE)
		if i in [1, 2, 3]:
			_joints(p)


func _joints(p: Vector3) -> void:
	# Removable split clamps sit either side of the solid cast uprights.
	for h: float in [0.867, 1.028]:
		var centre: Vector3 = p + U * h
		var radius: float = 0.124 if h > 1.0 else 0.101
		_turn(centre - U * 0.029, centre + U * 0.029, radius, radius * 1.014, ROSE, 12, true)
		for side: int in [-1, 1]:
			var axis: Vector3 = X * side
			var rivet: Vector3 = centre + axis * (radius - 0.007)
			_boss(rivet, axis, 0.034, 0.018, BRASS, 8)
			_boss(rivet + axis * 0.017, axis, 0.021, 0.013, STEEL, 6)
	for side: int in [-1, 1]:
		var direction: Vector3 = Z * side
		var socket: Vector3 = p + U * 1.03
		_turn(socket + direction * 0.081, socket + direction * 0.123, 0.099, 0.077, PAINT, 12)
		_pipe(socket + direction * 0.12, socket + direction * 0.144, 0.081, GILT, 12)
		_turn(socket + direction * 0.144, socket + direction * 0.166, 0.081, 0.062, BRASS, 12)
		_pipe(socket + direction * 0.204, socket + direction * 0.226, 0.065, STEEL, 12)
		_pipe(socket + direction * 0.229, socket + direction * 0.235, 0.067, IRON, 12)
		var seat: Vector3 = p + X * side * 0.095 + U * 0.76
		_panel(seat, X * side, Vector3(0.09, 0.19, 0.022), 0.032, NAVY, Z)
		_boss(seat + X * side * 0.009, X * side, 0.028, 0.017, BRASS, 6)


# A clockkeeper's signal. The lens sits proud of the twin vanes.
# The hub is local zero in both meshes.
func _relay() -> void:
	var stem: Vector3 = Z * 0.15
	_turn(stem - U * 0.81, stem - U * 0.537, 0.146, 0.105, IRON, 12, true)
	_turn(stem - U * 0.563, stem - U * 0.064, 0.088, 0.07, PAINT, 12, true)
	for h: float in [-0.71, -0.563, -0.532, -0.24]:
		_turn(stem + U * h, stem + U * (h + 0.029), 0.12, 0.118, BRASS, 14, true)
		_turn(stem + U * (h + 0.028), stem + U * (h + 0.04), 0.118, 0.094, GILT, 14)
	# Service plate and countersunk catches between the uprights.
	_panel(stem - U * 0.363 - Z * 0.078, Z, Vector3(0.142, 0.218, 0.023), 0.041, GILT)
	_panel(stem - U * 0.363 - Z * 0.092, Z, Vector3(0.127, 0.201, 0.018), 0.038, NAVY)
	for i: int in 4:
		var slit: Vector3 = stem - U * (0.316 + 0.028 * i) - Z * 0.1
		_panel(slit, Z, Vector3(0.071, 0.014, 0.014), 0.005, STEEL)
	for h: float in [-0.283, -0.438]:
		_boss(stem + U * h - Z * 0.101, -Z, 0.012, 0.009, GILT, 6)
	for side: int in [-1, 1]:
		var feed: Vector3 = stem + X * side * 0.102
		_pipe(feed - U * 0.59, feed, 0.021, BUS)
		_pipe(feed - U * 0.59, stem - U * 0.632, 0.021, BUS)
		_panel(feed - U * 0.445, Z, Vector3(0.037, 0.125, 0.072), 0.012, GILT, X.rotated(Z, 0.45))
	_sag(stem - U * 0.55, stem + Z * 2.7 - U * 0.7, 0.49, 0.022, IRON)
	_turn(Z * 0.29, Z * 0.069, 0.175, 0.221, NAVY, 24, true)
	_turn(Z * 0.081, Z * 0.053, 0.233, 0.246, BRASS, 24, true)
	_turn(Z * 0.054, Z * 0.042, 0.226, 0.211, IRON, 24, true)
	_turn(Z * 0.052, -Z * 0.066, 0.156, 0.161, PAINT, 24, true)
	_turn(-Z * 0.066, -Z * 0.105, 0.171, 0.164, GILT, 24, true)
	_turn(-Z * 0.105, -Z * 0.128, 0.15, 0.14, ROSE, 24, true)
	_turn(-Z * 0.128, -Z * 0.165, 0.13, 0.126, SEAL, 24, true)
	_turn(-Z * 0.16, -Z * 0.186, 0.12, 0.099, BRASS, 24, true)
	_turn(-Z * 0.186, -Z * 0.204, 0.089, 0.087, FIRE, 32)
	_turn(-Z * 0.204, -Z * 0.217, 0.087, 0.062, FIRE, 32)
	_boss(-Z * 0.217, -Z, 0.062, 0.01, FIRE, 32)
	# Split top hood shields the Fresnel lens from rain.
	for k: int in 14:
		var axis: Vector3 = U.rotated(Z, (k - 6.5) * 0.163)
		var tangent: Vector3 = axis.cross(Z)
		_panel(axis * 0.147 - Z * 0.174, axis, Vector3(0.027, 0.111, 0.013), 0.0, NAVY, tangent)
	for i: int in 20:
		var axis: Vector3 = U.rotated(Z, TAU * i / 20.0)
		_panel(
				axis * 0.187 - Z * 0.004,
				-Z,
				Vector3(0.017, 0.037, 0.095),
				0.0,
				BRASS if i % 5 else GILT,
				axis.cross(Z)
		)
	for i: int in 8:
		var axis: Vector3 = U.rotated(Z, TAU * i / 8.0)
		_boss(axis * 0.142 - Z * 0.125, -Z, 0.01, 0.008, STEEL, 6)


func _lever() -> void:
	for side: int in [-1, 1]:
		var length: float = 0.475 if side > 0 else 0.365
		var arm: Vector3 = (U * 0.36 + X * 0.93295) * side
		var p: Vector3 = arm * (length - 0.105)
		_panel(p, Z, Vector3(length, 0.142, 0.042), 0.048, BRASS, arm)
		_panel(p - Z * 0.024, Z, Vector3(length - 0.021, 0.111, 0.017), 0.036, RED, arm)
		_panel(
				p - Z * 0.035 + arm * (length * 0.5 - 0.107),
				Z,
				Vector3(0.067, 0.114, 0.009),
				0.0,
				MILK,
				arm
		)
		var tab: Vector3 = p + arm * (length * 0.5 - 0.041)
		_boss(tab - Z * 0.032, -Z, 0.021, 0.011, GILT, 8)
		_boss(tab - Z * 0.042, -Z, 0.014, 0.007, IRON, 6)
		for i: int in [-1, 1]:
			var fillet: Vector3 = p - Z * 0.038 + Z.cross(arm) * i * 0.049
			_panel(fillet, Z, Vector3(length - 0.117, 0.008, 0.009), 0.0, BRASS, arm)
		for n: int in 3:
			var pin: Vector3 = p + arm * (length * 0.5 - 0.167 - 0.035 * n) - Z * 0.036
			_panel(pin, Z, Vector3(0.016, 0.064, 0.016), 0.007, ROSE, arm)
			_boss(pin - Z * 0.007, -Z, 0.01, 0.007, BRASS, 6)
	# A short second blade shares the pivot and repeats the helmet chevrons.
	var vane: Vector3 = U * 0.36 + X * 0.93295
	var tail: Vector3 = vane * 0.341 + Z.cross(vane) * 0.127
	_panel(tail, Z, Vector3(0.332, 0.062, 0.031), 0.028, BRASS, vane)
	_panel(tail - Z * 0.015, Z, Vector3(0.287, 0.036, 0.009), 0.014, NAVY, vane)
	_panel(vane * 0.246, Z, Vector3(0.24, 0.027, 0.031), 0.01, BRASS, U)


func _sheave() -> void:
	# Three stepped rims, an open centre and a pair of counterweighted spokes.
	for k: int in 32:
		var axis: Vector3 = U.rotated(Z, k * TAU / 32.0)
		var tangent: Vector3 = axis.cross(Z)
		_panel(axis * 0.503, -Z, Vector3(0.112, 0.074, 0.134), 0.0, NAVY, tangent)
		_panel(axis * 0.523 - Z * 0.07, -Z, Vector3(0.107, 0.012, 0.012), 0.0, BRASS, tangent)
		if k % 2 == 0:
			_boss(axis * 0.489 - Z * 0.067, -Z, 0.015, 0.014, GILT, 6)
		if k % 4 == 0:
			_panel(axis * 0.315, -Z, Vector3(0.059, 0.368, 0.077), 0.016, PAINT, tangent)
			_panel(axis * 0.304 - Z * 0.04, -Z, Vector3(0.014, 0.311, 0.011), 0.004, STEEL, tangent)
			_panel(axis * 0.447, -Z, Vector3(0.114, 0.078, 0.101), 0.026, IRON, tangent)
			_boss(axis * 0.445 - Z * 0.047, -Z, 0.023, 0.02, BRASS, 6)
		if k in [0, 1, 2, 3]:
			_panel(axis * 0.388, -Z, Vector3(0.098, 0.16, 0.104), 0.0, ROSE, tangent)
	_turn(Z * 0.21, -Z * 0.077, 0.142, 0.162, ROSE, 20, true)
	_turn(-Z * 0.077, -Z * 0.112, 0.143, 0.121, BRASS, 20, true)
	_boss(-Z * 0.112, -Z, 0.104, 0.051, SEAL, 16)
	_boss(-Z * 0.16, -Z, 0.062, 0.031, STEEL, 8)


func _pier() -> void:
	# The right tensioning block carries two catenaries. Their upper runs
	# leave the picture to the right, keeping the clock tower unobstructed.
	var spindle: Vector3 = -2.48 * X + 1.18 * U + 1.73 * Z
	var foot: Vector3 = spindle - U * 1.26
	_panel(foot + X * 0.354, U, Vector3(1.34, 0.564, 0.196), 0.091, IRON)
	_panel(foot + U * 0.066, U, Vector3(0.492, 0.48, 0.124), 0.074, STEEL)
	_turn(foot, spindle, 0.172, 0.097, PAINT, 8, true)
	_turn(spindle - U * 0.329, spindle - U * 0.164, 0.147, 0.151, ROSE, 8, true)
	_turn(spindle - Z * 0.286, spindle + Z * 0.191, 0.111, 0.132, IRON, 12, true)
	for i: int in 2:
		var p: Vector3 = spindle + Vector3(-0.27, 0.436, -0.29 + i * 0.063)
		_sag(p, p + Vector3(-5.6, 2.63, 1.38), 0.27, 0.031, IRON)
		_sag(
				spindle + X * 0.491 - Z * (0.29 - i * 0.063),
				foot + Vector3(0.744, 0.197, -3.02),
				0.38,
				0.026,
				SEAL
		)
	for s: int in [-1, 1]:
		var mark: Vector3 = 2.038 * s * X + 8.43 * Z
		var crown: Vector3 = mark + U * 1.724
		_panel(mark - U * 0.141, U, Vector3(0.887, 0.536, 0.28), 0.112, IRON)
		_turn(mark, crown, 0.20, 0.093, NAVY, 8, true)
		_boss(crown - U * 0.18, U, 0.166, 0.244, IRON)
		_turn(crown - U * 0.153, crown - U * 0.065, 0.162, 0.151, ICE, 8)
		_boss(crown + U * 0.06, U, 0.164, 0.085, BRASS, 8)
		for i: int in 2:
			var delta: Vector3 = U * (i * 0.204 + 0.21)
			_sag(
					crown - delta,
					crown + Vector3(20.0 * s, 1.85 - i * 0.88, 4.85),
					1.317 + i * 0.07,
					0.033,
					IRON,
					18
			)
		_sag(crown - U * 0.252, Vector3(1.77 * s, 1.029, 4.11), 0.56, 0.038, IRON)
	# The walk ends at the edge of a raised span. A low link and two
	# keeper lamps keep the broken track readable against open water.
	var end: Vector3 = Z * 11.28
	_panel(end - U * 0.053, U, Vector3(3.73, 0.42, 0.194), 0.051, NAVY)
	_panel(end + U * 0.045, U, Vector3(3.55, 0.036, 0.011), 0.0, GILT)
	for side: int in [-1, 1]:
		var fin: Vector3 = end + X * side * 1.376
		_turn(fin, fin + U * 0.664, 0.177, 0.091, IRON, 8, true)
		_turn(fin + U * 0.519, fin + U * 0.608, 0.111, 0.108, ICE, 8)
		_boss(fin + U * 0.644, U, 0.125, 0.114, STEEL, 8)
		_sag(fin + U * 0.47, fin + Vector3(side * 0.394, 1.03, -0.03), 0.234, 0.03, SEAL)
	_sag(end + Vector3(-1.376, 0.42, 0.0), end + Vector3(1.376, 0.42, 0.0), 0.215, 0.031, IRON)
