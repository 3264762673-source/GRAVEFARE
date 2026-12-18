extends SceneTree
## The foundry uses one metre per unit. Rebuild with Godot 4.7 --headless
## --script res://tools/seven/furnace_bake.gd. Each moving part has its own
## local pivot. The baked meshes are single opaque surfaces with no CSG.

const OUT: String = "res://assets/models/SeventhFurnace/"
const X: Vector3 = Vector3.RIGHT
const Y: Vector3 = Vector3.UP
const F: Vector3 = Vector3.FORWARD
const O: Vector3 = Vector3.ZERO

# RGB is sRGB pigment. Alpha above .2 stores the roughness of the finish.
# Glass has four separate circuits, plus the backlit enamel on the dial.
const LOW: Color = Color("ffeec700")
const HIGH: Color = Color("ffeec709")
const LAMP: Color = Color("ffeec713")
const FACE: Color = Color("ffedc91f")
const LINE: Color = Color("b5efff28")
const EDGE: Color = Color("efc28743")
const BRASS: Color = Color("ce8e514e")
const COPPER: Color = Color("b05e3662")
const DARK: Color = Color("66382f89")
const BLUE: Color = Color("26476575")
const PAINT: Color = Color("3b668570")
const RED: Color = Color("be392559")
const WINE: Color = Color("78291873")
const STEEL: Color = Color("77899a60")
const IRON: Color = Color("30374595")
const SEAL: Color = Color("111720b8")
const SOOT: Color = Color("0b0c11ef")

var points: PackedVector3Array
var normals: PackedVector3Array
var pigments: PackedColorArray
var indices: PackedInt32Array
var faces: int = 0
var failures: int = 0


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	_body()
	_save("Regulator")
	_wheel()
	_save("Handwheel")
	_needle()
	_save("Needle")
	_gear()
	_save("Flywheel")
	_platform()
	_save("Catwalk")
	print("FURNACE_BAKE_RESULT triangles=", faces, " failures=", failures)
	quit(1 if failures else 0)


func _save(label: String) -> void:
	var data: Array = []
	data.resize(Mesh.ARRAY_MAX)
	data[Mesh.ARRAY_VERTEX] = points
	data[Mesh.ARRAY_NORMAL] = normals
	data[Mesh.ARRAY_COLOR] = pigments
	data[Mesh.ARRAY_INDEX] = indices
	var part: ArrayMesh = ArrayMesh.new()
	part.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, data)
	part.surface_set_name(0, label)
	var rc: Error = ResourceSaver.save(part, OUT + label + ".res", ResourceSaver.FLAG_COMPRESS)
	print(
			"FURNACE_PART ",
			label,
			" vertices=",
			points.size(),
			" triangles=",
			indices.size() / 3,
			" status=",
			rc
	)
	if rc != OK:
		failures += 1
	faces += indices.size() / 3
	points = PackedVector3Array()
	normals = PackedVector3Array()
	pigments = PackedColorArray()
	indices = PackedInt32Array()


func _v(p: Vector3, n: Vector3, c: Color) -> void:
	points.append(p)
	normals.append(n)
	pigments.append(c)


func _quad(a: int, b: int, c: int, d: int) -> void:
	indices.append_array([a, c, b, b, c, d])


# Turn a stepped or tapering profile from a to b. Direction of travel also
# selects the inside or outside of a bore.
func _band(
		a: Vector3,
		axis: Vector3,
		height: float,
		r0: float,
		r1: float,
		c: Color,
		steps: int = 16
) -> void:
	var dx: Vector3 = (X if absf(axis.x) < 0.95 else Y).slide(axis).normalized()
	var dy: Vector3 = axis.cross(dx)
	var first: int = points.size()
	var slope: Vector2 = Vector2(height, r0 - r1).normalized()
	for i: int in steps:
		var u: float = TAU * float(i) / steps
		var radial: Vector3 = dx * cos(u) + dy * sin(u)
		var normal: Vector3 = radial * slope.x + axis * slope.y
		_v(a + radial * r0, normal, c)
		_v(a + axis * height + radial * r1, normal, c)
		var k: int = first + i * 2
		var j: int = first + ((i + 1) % steps) * 2
		_quad(k, j, k + 1, j + 1)


func _cap(a: Vector3, axis: Vector3, radius: float, c: Color, steps: int) -> void:
	var dx: Vector3 = (X if absf(axis.x) < 0.95 else Y).slide(axis).normalized()
	var dy: Vector3 = axis.cross(dx)
	var first: int = points.size()
	for i: int in steps:
		var u: float = TAU * float(i) / steps
		_v(a + radius * (dx * cos(u) + dy * sin(u)), axis, c)
		if i >= 2:
			indices.append_array([first, first + i, first + i - 1])


func _shaft(a: Vector3, b: Vector3, radius: float, c: Color, steps: int = 12) -> void:
	_band(a, a.direction_to(b), a.distance_to(b), radius, radius, c, steps)


func _disc(a: Vector3, axis: Vector3, h: float, r: float, c: Color, steps: int = 16) -> void:
	_band(a, axis, h, r, r, c, steps)
	_cap(a + h * axis, axis, r, c, steps)
	_cap(a, -axis, r, c, steps)


func _stud(a: Vector3, axis: Vector3, r: float, h: float, c: Color, steps: int = 6) -> void:
	_band(a, axis, h, r, r * 0.78, c, steps)
	_cap(a + h * axis, axis, r * 0.78, c, steps)


func _ring(a: Vector3, r: float, bore: float, depth: float, c: Color, steps: int = 32) -> void:
	# A turned rim catches the windows on the outside and the warm floor
	# in the bore. Use actual thickness so even the shallow gasket closes.
	var cut: float = minf(depth * 0.34, (r - bore) * 0.23)
	var start: Vector3 = a + F * (depth - cut)
	var end: Vector3 = a + F * depth
	_band(a, F, depth - cut, r, r, c, steps)
	_band(start, F, cut, r, r - cut, c, steps)
	_band(end, F, 0.0, r - cut, bore + cut, c, steps)
	_band(end, F, -cut, bore + cut, bore, c, steps)
	_band(start, F, cut - depth, bore, bore, c, steps)
	_band(a, F, 0.0, bore, r, c, steps)


# Short extrusions for lugs, tapered spokes and the floor planks.
func _plate(
		p: Vector3,
		axis: Vector3,
		across: Vector3,
		height: float,
		w0: float,
		w1: float,
		depth: float,
		c: Color
) -> void:
	var u: Vector3 = axis * height * 0.5
	var v: Vector3 = across * 0.5
	var normal: Vector3 = axis.cross(across)
	var z: Vector3 = normal * depth * 0.5
	var corners: PackedVector3Array = [-u - v * w0, u - v * w1, u + v * w1, -u + v * w0]
	var first: int = points.size()
	for q: Vector3 in corners:
		_v(p + q + z, normal, c)
		_v(p + q - z, -normal, c)
	_quad(first, first + 2, first + 6, first + 4)
	_quad(first + 1, first + 7, first + 3, first + 5)
	for i: int in 4:
		var a: Vector3 = p + corners[i]
		var b: Vector3 = p + corners[(i + 1) % 4]
		var n: Vector3 = (b - a).cross(normal).normalized()
		var k: int = points.size()
		_v(a - z, n, c)
		_v(b - z, n, c)
		_v(a + z, n, c)
		_v(b + z, n, c)
		_quad(k, k + 1, k + 2, k + 3)


# Sweep a circular tube along a planar path. One normal ring per path point
# keeps the reflection continuous around the elbow.
func _tube(
		path: PackedVector3Array,
		radius: float,
		c: Color,
		steps: int = 12,
		side: Vector3 = F
) -> void:
	for i: int in path.size():
		var first: int = points.size()
		var tangent: Vector3 = (
				path[mini(i + 1, path.size() - 1)]
				- path[maxi(0, i - 1)]
		).normalized()
		var across: Vector3 = tangent.cross(side)
		for j: int in steps:
			var u: float = TAU * float(j) / steps
			var n: Vector3 = side * cos(u) + across * sin(u)
			_v(path[i] + n * radius, n, c)
			if i:
				var a: int = first + j
				var b: int = first + (j + 1) % steps
				_quad(a - steps, b - steps, a, b)


func _wheel() -> void:
	# The hand grip is interrupted by bright ferrules on five swept spokes.
	var path: PackedVector3Array
	for i: int in range(81):
		path.append(0.419 * X.rotated(F, float(i) * TAU / 80.0))
	_tube(path, 0.044, RED, 16)
	for i: int in 5:
		var radial: Vector3 = X.rotated(F, float(i) * TAU / 5.0)
		var tangent: Vector3 = F.cross(radial)
		var start: Vector3 = radial * 0.065 + tangent * 0.047
		var end: Vector3 = radial * 0.407
		var bar: Vector3 = start.direction_to(end)
		var mid: Vector3 = (start + end) / 2.0
		_plate(mid, bar, F.cross(bar), start.distance_to(end), 0.084, 0.050, 0.048, WINE)
		_plate(mid + F * 0.028, bar, F.cross(bar), 0.317, 0.060, 0.035, 0.024, RED)
		_plate(mid + F * 0.042, bar, F.cross(bar), 0.196, 0.014, 0.010, 0.007, BRASS)
		var rim: Vector3 = radial * 0.418
		_disc(rim - tangent * 0.047, tangent, 0.094, 0.052, BRASS, 12)
		# The rolled ends of each ferrule cover the joint in the red grip.
		for sign_index: int in [-1, 1]:
			var along: Vector3 = tangent * sign_index
			_band(rim + along * 0.047, along, 0.007, 0.052, 0.042, EDGE, 12)
		_stud(rim + F * 0.048, F, 0.020, 0.010, SEAL)
		_stud(rim + F * 0.058, F, 0.010, 0.003, STEEL)
		if i == 0:
			_disc(rim + F * 0.035, F, 0.09, 0.027, STEEL)
			_band(rim + F * 0.109, F, 0.088, 0.041, 0.052, SEAL)
			_stud(rim + F * 0.197, F, 0.054, 0.027, EDGE, 12)
			_stud(rim + F * 0.223, F, 0.032, 0.006, BLUE, 12)
			_stud(rim + F * 0.229, F, 0.016, 0.004, BRASS, 6)
	_disc(-F * 0.073, F, 0.105, 0.132, WINE, 24)
	_band(F * 0.032, F, 0.023, 0.132, 0.114, RED, 24)
	_disc(F * 0.054, F, 0.014, 0.116, BRASS, 24)
	_ring(F * 0.067, 0.113, 0.095, 0.010, DARK, 28)
	_ring(F * 0.075, 0.109, 0.103, 0.004, EDGE, 28)
	_stud(F * 0.068, F, 0.087, 0.049, STEEL)
	_stud(F * 0.117, F, 0.045, 0.012, SEAL)
	_plate(F * 0.130, Y, X, 0.053, 0.012, 0.012, 0.005, EDGE)


func _gear() -> void:
	_ring(O, 0.527, 0.437, 0.074, BRASS, 48)
	_ring(F * 0.071, 0.505, 0.468, 0.008, DARK, 48)
	for i: int in 32:
		var radial: Vector3 = Y.rotated(F, float(i) * TAU / 32.0)
		var tangent: Vector3 = F.cross(radial)
		_plate(radial * 0.546 + F * 0.036, radial, tangent, 0.055, 0.066, 0.039, 0.067, BRASS)
		_plate(radial * 0.557 + F * 0.071, radial, tangent, 0.026, 0.041, 0.028, 0.005, EDGE)
		if i % 4 == 0:
			_plate(radial * 0.316 + F * 0.042, radial, tangent, 0.306, 0.088, 0.051, 0.038, COPPER)
			_stud(radial * 0.486 + F * 0.077, F, 0.015, 0.006, EDGE)
	_ring(O, 0.208, 0.136, 0.077, BRASS, 20)


func _needle() -> void:
	_plate(Y * 0.071, Y, X, 0.217, 0.028, 0.005, 0.008, WINE)
	_plate(Y * 0.085 + F * 0.005, Y, X, 0.171, 0.020, 0.005, 0.004, RED)
	_stud(-Y * 0.056, F, 0.024, 0.008, DARK, 12)
	_stud(F * 0.006, F, 0.026, 0.005, SEAL, 12)
	_stud(F * 0.011, F, 0.014, 0.007, EDGE, 10)


func _gauge(p: Vector3) -> void:
	_disc(p - F * 0.19, F, 0.143, 0.254, BLUE, 36)
	_band(p - F * 0.05, F, 0.033, 0.254, 0.272, BRASS, 40)
	_ring(p - F * 0.018, 0.272, 0.228, 0.042, COPPER, 40)
	_ring(p + F * 0.024, 0.260, 0.240, 0.007, EDGE, 40)
	_cap(p, F, 0.235, FACE, 40)
	_ring(p, 0.230, 0.217, 0.005, SEAL, 40)
	for i: int in 37:
		var radial: Vector3 = Y.rotated(F, deg_to_rad(-126.0 + 7.0 * i))
		var tangent: Vector3 = F.cross(radial)
		var r: float = 0.046 if i % 3 == 0 else 0.022
		var w: float = 0.012 if i % 3 == 0 else 0.007
		var ink: Color = SOOT if i < 28 else RED
		_plate(p + radial * (0.202 - r * 0.5) + F * 0.005, radial, tangent, r, w, w, 0.005, ink)
		if i < 9 or i > 27:
			_plate(
					p + radial * 0.210 + F * 0.006,
					radial,
					tangent,
					0.015,
					0.027,
					0.027,
					0.006,
					PAINT if i < 9 else RED
			)
	for i: int in 8:
		var radial: Vector3 = X.rotated(F, TAU * float(i) / 8.0)
		_stud(p + radial * 0.248 + F * 0.030, F, 0.012, 0.006, DARK)
	# Paired vanes, matching the visor stamp.
	for i: int in [-1, 1]:
		var tilt: Vector3 = Y.rotated(F, 0.42)
		_plate(
				p + X * i * 0.021 - Y * 0.125 + F * 0.004,
				tilt,
				F.cross(tilt),
				0.055,
				0.015,
				0.022,
				0.004,
				IRON
		)


func _flange(p: Vector3, axis: Vector3, r: float, steps: int = 14) -> void:
	_disc(p - axis * r * 0.51, axis, r * 1.02, 1.15 * r, SEAL, steps)
	for end: int in [-1, 1]:
		var dir: Vector3 = axis * end
		_disc(p + dir * r * 0.09, dir, r * 0.24, r * 1.39, BRASS, steps)
		_band(p + dir * r * 0.33, dir, r * 0.30, r * 1.20, r, BLUE, steps)


func _branch(side: int) -> void:
	# Paired return pipes go around the casing. The high return crosses the
	# lintel. The low one dives beneath the walk.
	var x: Vector3 = X * side
	var back: Vector3 = -F * 0.279
	var c: Color = HIGH if side > 0 else LOW
	var main: PackedVector3Array = [back, back + x * 0.60]
	for i: int in range(1, 7):
		var theta: float = float(i) * PI / 12.0
		main.append(back + x * (0.60 + sin(theta) * 0.210) + Y * (1.0 - cos(theta)) * 0.21 * side)
	var elbow: Vector3 = main[-1]
	main.append(elbow + Y * side * 0.28)
	_tube(main, 0.132, COPPER)
	_flange(back + x * 0.46, x, 0.132)
	var port: Vector3 = back + x * 0.81
	var up: Vector3 = Y * side
	_shaft(port + up * 0.39, port + up * 0.99, 0.109, c, 16)
	for s: int in [-1, 1]:
		_shaft(
				port + up * 0.455 + X * s * 0.115,
				port + up * 0.949 + X * s * 0.115,
				0.022,
				BRASS,
				8
		)
	for h: float in [0.458, 0.93]:
		_flange(port + up * h, up, 0.137)
	if side > 0:
		var bend: PackedVector3Array = [port + Y * 0.969, port + Y * 1.16]
		for i: int in range(1, 8):
			var a: float = float(i) * PI / 14.0
			bend.append(port + Y * (1.16 + sin(a) * 0.37) + X * (1.0 - cos(a)) * 0.37)
		bend.append(port + Y * 1.53 + X * 5.0)
		_tube(bend, 0.138, COPPER, 16)
		_flange(port + Y * 1.53 + X * 0.70, X, 0.138)
	else:
		_shaft(port - Y * 0.95, port - Y * 2.0, 0.134, DARK)
		_disc(port - Y * 1.61, Y, 0.102, 0.216, BLUE)
		_band(port - Y * 1.508, Y, 0.047, 0.207, 0.149, BRASS)
		_flange(port - Y * 1.27, Y, 0.133)
	# Vertical bypass mounted parallel to the ceramic sight glass.
	var leg: Vector3 = port - x * 0.075 + F * 0.029
	_shaft(leg + up * 0.082, leg - up * 0.757, 0.058, BRASS)
	_shaft(leg - up * 0.754, leg - up * 1.044, 0.05, LOW if side > 0 else HIGH)
	_flange(leg - up * 0.753, up, 0.062)
	_flange(leg - up * 1.04, up, 0.062)
	var link: PackedVector3Array = [leg - up * 1.055, leg - up * 1.079]
	for i: int in range(1, 7):
		var a: float = float(i) * PI / 12.0
		link.append(leg - up * (1.079 + sin(a) * 0.122) - x * (1.0 - cos(a)) * 0.122)
	link.append(link[-1] - x * 1.414)
	_tube(link, 0.055, COPPER, 10)
	_flange(leg - up * 0.204, up, 0.068)
	_flange(link[-1] + x * 0.219, x, 0.068)
	_flange(link[-1] + x * 0.997, x, 0.067)
	for stripe: float in [0.404, 0.441, 0.478]:
		_disc(leg - up * stripe, up, 0.021, 0.063, BLUE)
	# Webbing and exposed locknuts across each split flange.
	for stripe: float in [0.46, 0.93]:
		for i: int in 4:
			var normal: Vector3 = F.rotated(Y, float(i) * TAU / 4.0)
			var seat: Vector3 = port + normal * 0.168 + up * stripe
			_disc(seat - up * 0.056, up, 0.112, 0.018, STEEL, 6)
	for h: float in [0.55, 0.852]:
		_disc(port + up * h, up, 0.015, 0.114, DARK, 16)
	for i: int in 2:
		_shaft(
				port + up * 0.505 + F * 0.119 + X * 0.049 * (2 * i - 1),
				port + up * 0.869 + F * 0.119 + X * 0.049 * (2 * i - 1),
				0.008,
				BRASS,
				6
		)


func _lamp(p: Vector3) -> void:
	_shaft(p - Y * 0.46, p, 0.056, COPPER)
	_disc(p - Y * 0.047, Y, 0.066, 0.123, BLUE)
	_disc(p + Y * 0.018, Y, 0.034, 0.136, BRASS)
	_band(p + Y * 0.052, Y, 0.182, 0.099, 0.087, LAMP)
	_band(p + Y * 0.234, Y, 0.046, 0.087, 0.044, LAMP)
	# Match the rolled cap on the working lamps at the entrance.
	_band(p + Y * 0.265, Y, 0.013, 0.087, 0.121, DARK, 20)
	_band(p + Y * 0.278, Y, 0.009, 0.121, 0.115, EDGE, 20)
	_band(p + Y * 0.287, Y, 0.017, 0.115, 0.071, BLUE, 20)
	_cap(p + Y * 0.304, Y, 0.071, BLUE, 20)
	_stud(p + Y * 0.303, Y, 0.075, 0.023, BRASS)
	for i: int in 6:
		var u: Vector3 = X.rotated(Y, TAU * i / 6.0)
		_shaft(p + u * 0.113 + Y * 0.042, p + u * 0.093 + Y * 0.272, 0.010, SEAL, 6)
	_disc(p + Y * 0.129, Y, 0.014, 0.117, IRON)


func _body() -> void:
	# The cast column feeds the shaft. Its collar and fasteners stand proud
	# of the pipes so the two layers separate at grazing angles.
	var back: Vector3 = -F * 0.28
	_disc(back - Y * 1.67, Y, 0.319, 0.355, IRON)
	_disc(back - Y * 1.68, Y, 0.127, 0.409, BLUE)
	_band(back - Y * 1.553, Y, 0.024, 0.397, 0.355, COPPER)
	_disc(back - Y * 1.393, Y, 0.069, 0.37, BRASS)
	_band(back - Y * 1.335, Y, 1.233, 0.268, 0.193, BLUE)
	for i: int in 6:
		var radial: Vector3 = F.rotated(Y, float(i) * TAU / 6.0)
		_shaft(back - Y * 1.33 + radial * 0.267, back - Y * 0.304 + radial * 0.206, 0.024, BRASS, 8)
	_flange(back - Y * 0.67, Y, 0.24)
	_disc(back - F * 0.222, F, 0.337, 0.450, BLUE, 32)
	_band(back + F * 0.115, F, 0.081, 0.45, 0.402, PAINT, 32)
	_disc(-F * 0.088, F, 0.042, 0.427, BRASS, 32)
	_disc(-F * 0.046, F, 0.037, 0.387, IRON, 32)
	_ring(-F * 0.009, 0.348, 0.308, 0.011, BRASS)
	_ring(-F * 0.006, 0.304, 0.293, 0.011, LAMP)
	for i: int in 16:
		var v: Vector3 = X.rotated(F, TAU * float(i) / 16.0)
		_stud(-F * 0.048 + v * 0.403, F, 0.021, 0.026, STEEL)
	_disc(-F * 0.021, F, 0.174, 0.148, PAINT, 24)
	_disc(F * 0.149, F, 0.043, 0.162, BRASS, 24)
	_disc(F * 0.192, F, 0.105, 0.078, STEEL, 16)
	for i: int in 4:
		_disc(F * (0.202 + 0.021 * i), F, 0.010, 0.086, SEAL)
	for side: int in [-1, 1]:
		_branch(side)
	var gauge: Vector3 = Vector3(0.496, 0.585, -0.35)
	_shaft(back + X * 0.334 + Y * 0.062, gauge - F * 0.174, 0.116, PAINT)
	_gauge(gauge)
	_lamp(Vector3(-0.496, 0.407, 0.26))


func _platform() -> void:
	for i: int in range(-3, 7):
		var p: Vector3 = -F * (float(i) + 0.5) * 1.45
		_plate(p - Y * 0.079, -F, X, 1.438, 3.44, 3.44, 0.158, IRON)
		for side: int in [-1, 1]:
			var edge: Vector3 = p + X * side * 1.56
			_plate(edge - Y * 0.019, -F, X, 1.422, 0.235, 0.235, 0.051, BLUE)
			_plate(edge - X * side * 0.149 + Y * 0.004, -F, X, 1.367, 0.046, 0.046, 0.007, BRASS)
			for h: float in [-0.59, 0.59]:
				_stud(edge + F * h + Y * 0.007, Y, 0.036, 0.021, STEEL)
	for side: int in [-1, 1]:
		var origin: Vector3 = X * side * 1.723
		_plate(origin - F * 2.9 - Y * 0.052, -F, X, 14.5, 0.321, 0.321, 0.101, BLUE)
		_shaft(origin + F * 4.35 + Y * 0.568, origin - F * 10.15 + Y * 0.568, 0.037, COPPER)
		_shaft(origin + F * 4.35 + Y * 0.945, origin - F * 10.15 + Y * 0.945, 0.056, PAINT)
		_shaft(origin + F * 4.35 + Y * 0.997, origin - F * 10.15 + Y * 0.997, 0.018, BRASS, 8)
		for i: int in range(-1, 4):
			var post: Vector3 = origin - F * (i * 2.9 - 0.42)
			_disc(post, Y, 0.21, 0.146, BLUE, 8)
			_band(post + Y * 0.2, Y, 0.652, 0.087, 0.063, IRON, 8)
			_flange(post + Y * 0.246, Y, 0.087, 8)
			_disc(post + Y * 0.822, Y, 0.187, 0.097, BLUE, 8)
			_stud(post + Y * 1.009, Y, 0.103, 0.039, BRASS, 8)
			_stud(post + Y * 0.953 + F * 0.086, F, 0.043, 0.023, LINE, 8)
			_disc(post + Y * 0.858, Y, 0.029, 0.102, BRASS, 8)
			for offset: int in [-1, 1]:
				var band: Vector3 = post + Y * 0.946 + F * offset * 0.129
				_disc(band - F * 0.018, F, 0.036, 0.081, DARK, 10)
				_disc(band - F * 0.012, F, 0.024, 0.087, BRASS, 10)
		for i: int in range(-3, 7):
			var p: Vector3 = origin - F * (float(i) + 0.5) * 1.45
			for j: int in 4:
				var mark: Vector3 = p + F * (0.105 * j - 0.157) - X * side * 0.388 + Y * 0.002
				_plate(
						mark,
						Y.cross(X).rotated(Y, side * 0.57),
						X.rotated(Y, side * 0.57),
						0.046,
						0.137,
						0.137,
						0.004,
						DARK
				)
	# The walkway ends at a service barrier.
	var rear: Vector3 = -F * 9.719
	for h: float in [0.568, 0.945]:
		_shaft(rear - X * 1.722 + Y * h, rear + X * 1.722 + Y * h, 0.043, BLUE)
	for side: int in [-1, 1]:
		var p: Vector3 = rear + X * 1.723 * side
		_disc(p, Y, 1.15, 0.087, IRON, 8)
		_disc(p + Y * 1.15, Y, 0.10, 0.073, LINE, 10)
		_stud(p + Y * 1.25, Y, 0.093, 0.039, BRASS, 10)
