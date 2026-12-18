extends RefCounted
## The belfry's exposed signal braid. Run yard_bake.gd with --units=Filaments.
## The flexible leaf number and its finish stay in UV, as on the original kit.

const ENAMEL: Array[Color] = [
	Color("10161c"),
	Color("2a3947"),
	Color("5c696e"),
	Color("a95533"),
	Color("d59953"),
	Color("2e5265"),
	Color("9ebda9"),
	Color("225557"),
]
const LEAVES: Array[Color] = [
	Color("ab5732"),
	Color("566a75"),
	Color("bb7842"),
	Color("275561"),
	Color("32716d"),
]
const MINT := Color("6ce0d4")
const FOLD: Array[Vector2] = [
	Vector2(-1, 0),
	Vector2(-0.16, 0.34),
	Vector2(0.16, 0.34),
	Vector2(1, 0),
	Vector2(0, -0.26),
]
const SIMPLE: Array[Vector2] = [Vector2(-1, 0), Vector2(1, 0), Vector2(0, -0.37)]
const STEPS: Array[float] = [0.0, 0.153, 0.32, 0.494, 0.655, 0.797, 0.922]
const FAR: Array[float] = [0.0, 0.32, 0.655, 0.797]

var _points := PackedVector3Array()
var _normals := PackedVector3Array()
var _coats := PackedColorArray()
var _marks := PackedVector2Array()
var _indices := PackedInt32Array()


func cast_braid(rng: RandomNumberGenerator) -> ArrayMesh:
	# Keep all 78 draws in the original order. The same dimensions drive
	# both levels of detail, and the ticket drift still gets the next draw.
	var shapes := PackedVector3Array()
	for i in 26:
		var reach: float = rng.randf_range(0.11, 0.68)
		var rise: float = rng.randf_range(0.49, 0.93) - reach * 0.44
		var width: float = rng.randf_range(0.013, 0.032)
		shapes.append(Vector3(reach, rise, width))
	_form(shapes, true)
	var near: PackedInt32Array = _indices
	_indices = PackedInt32Array()
	_form(shapes, false)
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _points
	arrays[Mesh.ARRAY_NORMAL] = _normals
	arrays[Mesh.ARRAY_TEX_UV] = _marks
	arrays[Mesh.ARRAY_COLOR] = _coats
	arrays[Mesh.ARRAY_INDEX] = near
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], { 0.021: _indices })
	print("Signal braid near=%d far=%d" % [int(near.size() / 3.0), int(_indices.size() / 3.0)])
	return mesh


func _form(shapes: PackedVector3Array, detailed: bool) -> void:
	_socket(detailed)
	for i in shapes.size():
		_strip(i, shapes[i], detailed)


func _panel(
		points: PackedVector3Array,
		tint: Color,
		part: int,
		finish: int,
		first: Vector3 = Vector3.ZERO,
		last: Vector3 = Vector3.ZERO
) -> void:
	if first.is_zero_approx():
		first = (points[1] - points[0]).cross(points[2] - points[0]).normalized()
		if points.size() == 4:
			var end: Vector3 = (points[2] - points[0]).cross(points[3] - points[0]).normalized()
			first = (first + end).normalized()
		last = first
	var start: int = _points.size()
	for i in points.size():
		_points.append(points[i])
		_normals.append(first if i < 2 else last)
		_coats.append(tint)
		_marks.append(Vector2(part, finish))
	_indices.append_array(PackedInt32Array([start, start + 2, start + 1]))
	if points.size() == 4:
		_indices.append_array(PackedInt32Array([start, start + 3, start + 2]))


func _turn(at: Vector3, sections: Array[Vector3], sides: int) -> void:
	# A section specifies radius, height and the coating on the incoming
	# surface. Break the smoothing at each turned land and ceramic lip.
	for i in sides:
		var a: float = TAU * i / sides
		var b: float = TAU * ((i + 1) % sides) / sides
		var left := Vector3(cos(a), 0, sin(a))
		var right := Vector3(cos(b), 0, sin(b))
		for j in range(1, sections.size()):
			var p: Vector3 = sections[j - 1]
			var q: Vector3 = sections[j]
			var lo: Vector3 = at + Vector3.UP * p.y
			var hi: Vector3 = at + Vector3.UP * q.y
			var paint: int = roundi(q.z)
			var tint: Color = ENAMEL[paint]
			var finish: int = 4 if paint in [5, 6] else 0
			var slope := Vector2(q.x - p.x, q.y - p.y).normalized()
			if absf(slope.x * slope.y) > 0.04 and paint != 0:
				tint.a = 0.21
			var vertices := PackedVector3Array(
					[
						lo + left * p.x,
						hi + left * q.x,
						hi + right * q.x,
						lo + right * p.x,
					]
			)
			if sides <= 8:
				_panel(vertices, tint, 0, finish)
			else:
				var n0: Vector3 = left * slope.y - Vector3.UP * slope.x
				var n1: Vector3 = right * slope.y - Vector3.UP * slope.x
				_panel(vertices, tint, 0, finish, n0, n1)
		var cap: Vector3 = sections[-1]
		var hub: Vector3 = at + Vector3.UP * cap.y
		_panel([hub, hub + right * cap.x, hub + left * cap.x], ENAMEL[roundi(cap.z)], 0, 0)


func _socket(detailed: bool) -> void:
	var shell: Array[Vector3] = [
		Vector3(0.305, 0.002, 0),
		Vector3(0.325, 0.012, 1),
		Vector3(0.325, 0.031, 1),
		Vector3(0.313, 0.046, 2),
		Vector3(0.269, 0.046, 1),
		Vector3(0.252, 0.063, 3),
		Vector3(0.251, 0.098, 5),
		Vector3(0.266, 0.117, 6),
		Vector3(0.252, 0.143, 3),
		Vector3(0.213, 0.143, 4),
		Vector3(0.199, 0.12, 0),
	]
	if not detailed:
		_turn(Vector3.ZERO, shell, 12)
		return
	_turn(
			Vector3.ZERO,
			[
				shell[0],
				shell[1],
				shell[2],
				shell[3],
				shell[4],
				Vector3(0.263, 0.052, 4),
				Vector3(0.253, 0.053, 3),
				Vector3(0.25, 0.062, 0),
				Vector3(0.259, 0.069, 6),
				Vector3(0.251, 0.077, 6),
				Vector3(0.248, 0.08, 5),
				shell[6],
				Vector3(0.259, 0.105, 6),
				shell[7],
				Vector3(0.263, 0.126, 6),
				Vector3(0.252, 0.131, 3),
				shell[8],
				Vector3(0.242, 0.149, 4),
				Vector3(0.222, 0.149, 3),
				shell[9],
				Vector3(0.209, 0.131, 2),
				shell[10],
			],
			20
	)
	for i in 6:
		var a: float = i * TAU / 6
		var axis := Vector3(cos(a), 0, sin(a))
		_turn(
				axis * 0.291,
				[
					Vector3(0.021, 0.044, 0),
					Vector3(0.021, 0.051, 0),
					Vector3(0.017, 0.052, 3),
					Vector3(0.016, 0.067, 4),
					Vector3(0.012, 0.071, 2),
				],
				6
		)


func _section(i: int, shape: Vector3, t: float, profile: Array[Vector2]) -> PackedVector3Array:
	var a: float = i * 2.399
	var radial := Vector3(cos(a), 0, sin(a))
	var side := Vector3(-sin(a), 0, cos(a))
	var drift: float = 0.027 * sin(1.91 * i)
	var base: Vector3 = radial * (0.235 + 0.765 * t * t) * shape.x
	base += Vector3.UP * (0.091 + shape.y * sin(1.42 * t)) + side * drift * sin(PI * t)
	if t >= 1.0:
		return PackedVector3Array([base])
	var tangent: Vector3 = radial * (1.53 * shape.x * t) + side * drift * PI * cos(PI * t)
	tangent += Vector3.UP * (shape.y * 1.42 * cos(1.42 * t))
	var crown: Vector3 = side.cross(tangent).normalized()
	var wide: Vector3 = tangent.cross(crown).normalized()
	var twist: float = 0.38 * t * sin(a + 3.8 * t)
	var span: Vector3 = wide * cos(twist) + crown * sin(twist)
	var ridge: Vector3 = crown * cos(twist) - wide * sin(twist)
	var width: float = shape.z * (0.69 + 0.48 * sin(3.84 * t))
	var rim := PackedVector3Array()
	for point: Vector2 in profile:
		rim.append(base + (span * point.x + ridge * point.y) * width)
	return rim


func _strip(i: int, shape: Vector3, detailed: bool) -> void:
	var path: Array[float] = STEPS if detailed else FAR
	var profile: Array[Vector2] = FOLD if detailed else SIMPLE
	var root: PackedVector3Array = _section(i, shape, 0, profile)
	var coat: Color = LEAVES[i % LEAVES.size()]
	for j in range(1, path.size() + 1):
		var t: float = path[j] if j < path.size() else 1.0
		var edge: PackedVector3Array = _section(i, shape, t, profile)
		for k in profile.size():
			var next: int = (k + 1) % profile.size()
			var lit: bool = i % 4 == 0 and t > 0.80
			var top: bool = k < (3 if detailed else 1)
			var tint: Color = coat if top else coat.darkened(0.28)
			if detailed and k == 1:
				tint = tint.lerp(ENAMEL[4], 0.49)
				tint.a = 0.32
			if j == 1:
				tint = tint.darkened(0.31)
			if lit:
				tint = MINT
			var points := PackedVector3Array([root[k], root[next]])
			if edge.size() > 1:
				points.append(edge[next])
				points.append(edge[k])
			else:
				points.append(edge[0])
			_panel(points, tint, i + 1, 1 if lit else 0)
		root = edge
