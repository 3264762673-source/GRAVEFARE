extends SceneTree
## Offline die for Transmit.tscn. Call through an editor check, then copy
## the five measured .res files from CHECK_OUT. All profiles are in mm.
## A positive section is traversed clockwise from outside the casting.

const DIE := 0
const BRASS := 1
const SEAL := 2
const STEEL := 3
const CERAMIC := 4
const WEB := 5
const ROOT := 0.001
var _vertices: PackedVector3Array
var _normals: PackedVector3Array
var _uv: PackedVector2Array
var _zones: PackedVector2Array
var _origin: Transform3D
var _files: Dictionary = {}
var _success: bool = true


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	if OS.get_environment("CHECK_OUT").is_empty() or not OS.has_feature("editor"):
		quit(1)
		return
	_housing()
	_emit("Casing")
	_button()
	_emit("Plunger")
	_ribbon()
	_emit("Webbing")
	_keeper()
	_emit("Keeper")
	_yoke()
	_emit("Yoke")
	var file: FileAccess = FileAccess.open(
			OS.get_environment("CHECK_OUT").path_join("result.json"),
			FileAccess.WRITE
	)
	file.store_string(JSON.stringify({ "ok": _success, "data": _files }))
	file.close()
	print("TRANSMIT_DIE_RESULT ", _files)
	quit(0 if _success else 1)


func _housing() -> void:
	_origin = Transform3D.IDENTITY
	# Underside of the fitting bridges the strap. Keep a true through
	# opening across each ear for the 29 x 4 web.
	_solid(
			[
				Vector4(93, 83, 8, 10),
				Vector4(98, 87, 9, 12),
				Vector4(98, 87, 9, 15),
				Vector4(96, 85, 8, 16),
			],
			STEEL
	)
	_solid([Vector4(95, 84, 8, 16), Vector4(95, 84, 8, 17.6)], SEAL)
	# The upper shell returns down into the slot. The plunger has room
	# to sink in the recess without passing through a hidden top face.
	_loop(
			[
				Vector4(96, 84, 9, 17.6),
				Vector4(102, 90, 12, 20),
				Vector4(102, 90, 12, 26),
				Vector4(99, 87, 11, 29.5),
				Vector4(94, 82, 9, 32),
				Vector4(64, 48, 14, 32),
				Vector4(61, 45, 12.5, 30.5),
				Vector4(61, 45, 12.5, 17.6),
			],
			DIE
	)
	_loop(
			[
				Vector4(67, 51, 16, 32),
				Vector4(66, 50, 15.5, 34),
				Vector4(64, 48, 14.5, 34.8),
				Vector4(60, 44, 12.5, 34.8),
				Vector4(58, 42, 11.5, 33.8),
				Vector4(58, 42, 11.5, 32),
			],
			BRASS
	)
	_loop(
			[
				Vector4(57.8, 41.8, 11.4, 31),
				Vector4(57.8, 41.8, 11.4, 33),
				Vector4(56.4, 40.4, 10.8, 33),
				Vector4(56.4, 40.4, 10.8, 31),
			],
			SEAL
	)
	for side: int in [-1, 1]:
		# A pierced and chamfered yoke over each edge.
		_origin = Transform3D(Basis(Vector3.BACK, -PI * 0.5), Vector3(51 * side, 6.4, 0))
		_loop(
				[
					Vector4(11, 39, 3, -4.4),
					Vector4(12.8, 41, 3.4, -3.2),
					Vector4(12.8, 41, 3.4, 3.2),
					Vector4(11, 39, 3, 4.4),
					Vector4(8.4, 34, 1.8, 4.4),
					Vector4(7.2, 33, 1.4, 3.4),
					Vector4(7.2, 33, 1.4, -3.4),
					Vector4(8.4, 34, 1.8, -4.4),
				],
				STEEL
		)
		_origin = Transform3D(Basis.IDENTITY, Vector3(47.2 * side, 0, 0))
		_solid(
				[
					Vector4(5.5, 37, 2.5, 12.6),
					Vector4(5.5, 37, 2.5, 17.2),
					Vector4(4, 35, 1.5, 18.1),
				],
				DIE
		)
		for row: int in [-1, 1]:
			_origin = Transform3D(Basis(Vector3.UP, 0.41 * row), Vector3(39 * side, 0, 32 * row))
			_loop(
					[
						Vector4(10, 10, 4.9, 32),
						Vector4(9, 9, 4.4, 33),
						Vector4(6.9, 6.9, 3.4, 33),
						Vector4(6.9, 6.9, 3.4, 32),
					],
					SEAL
			)
			_loop(
					[
						Vector4(6.6, 6.6, 3.25, 32),
						Vector4(6.6, 6.6, 3.25, 33.4),
						Vector4(5.8, 5.8, 2.85, 34),
						Vector4(2.6, 2.6, 0.56, 34),
						Vector4(2.6, 2.6, 0.56, 32),
					],
					BRASS
			)
		for index: int in 4:
			_origin = Transform3D(Basis.IDENTITY, Vector3(39 * side, 0, 4.4 * (index - 1.5)))
			_solid([Vector4(10, 3, 1.2, 32), Vector4(9, 2.1, 0.94, 33.2)], DIE)
	# The sling passes under the whole assembly.
	_origin = Transform3D.IDENTITY
	_solid([Vector4(111, 29, 2, 4.4), Vector4(111, 29, 2, 8.4)], WEB)


func _button() -> void:
	_origin = Transform3D.IDENTITY
	_solid([Vector4(47, 31, 8, -18), Vector4(52, 36, 9, -15), Vector4(52, 36, 9, -6)], SEAL)
	_solid(
			[
				Vector4(53, 36, 10, -6),
				Vector4(55, 38, 11, -5),
				Vector4(55, 38, 11, -2.3),
				Vector4(51, 34, 9, -0.8),
			],
			BRASS
	)
	_solid([Vector4(46.5, 30, 8, -0.8), Vector4(45, 28.5, 7, 0)], CERAMIC)


func _keeper() -> void:
	# The shoulder web folds over the rearmost bar. Both rings retain
	# the 29 x 4 web through a real 32 x 5 channel.
	_origin = Transform3D(Basis(Vector3.BACK, -PI * 0.5), Vector3.ZERO)
	_loop(
			[
				Vector4(10, 37, 3, 10),
				Vector4(12, 39, 3.5, 11.3),
				Vector4(12, 39, 3.5, 19.6),
				Vector4(10.4, 37, 3, 20.8),
				Vector4(6.5, 33, 2, 20.8),
				Vector4(5, 32, 1.7, 19.9),
				Vector4(5, 32, 1.7, 11.1),
				Vector4(6.5, 33, 2, 10),
			],
			BRASS
	)
	_loop(
			[
				Vector4(10.5, 37, 3.5, 22.7),
				Vector4(13, 41, 4.1, 24.4),
				Vector4(13, 41, 4.1, 36.4),
				Vector4(10, 37, 3, 37.6),
				Vector4(6.6, 33.2, 2, 37.6),
				Vector4(5, 32, 1.7, 36.5),
				Vector4(5, 32, 1.7, 23.7),
				Vector4(6.6, 33.2, 2.0, 22.7),
			],
			STEEL
	)


# Split breastplate with sloping pectorals. X points towards the neck,
# Y out from the chest, Z towards the left shoulder. All sizes in mm.
func _yoke() -> void:
	_origin = Transform3D(Basis.IDENTITY, Vector3(1, 0, -63))
	_solid([Vector4(511, 686, 140, -56), Vector4(521, 690, 144, -29), Vector4(506, 684, 145, -18)], SEAL)
	for side: int in [-1, 1]:
		var wing := -63.0 + 163.0 * side
		_origin = Transform3D(Basis.IDENTITY, Vector3(65, 0, wing))
		_solid([Vector4(310, 324, 71, -22), Vector4(306, 322, 65, -12), Vector4(298, 316, 64, -8)], STEEL)
		_solid([Vector4(292, 310, 62, -8), Vector4(282, 303, 64, -0.8)], DIE)
		for row: int in 2:
			_origin = Transform3D(Basis.IDENTITY, Vector3(-124 - 89 * row, 0, wing))
			_solid([Vector4(98, 306, 28, -22), Vector4(95, 303, 26, -9), Vector4(87, 294, 24, -2)], DIE)
		var strap := -63.0 + 65.0 * side
		_origin = Transform3D(Basis.IDENTITY, Vector3(0, 0, strap))
		_solid([Vector4(448, 55, 22, -12), Vector4(444, 53, 21, -1), Vector4(438, 49, 19, 2)], SEAL)
		if side < 0:
			_solid([Vector4(434, 33, 16, 2), Vector4(432, 31, 15, 5)], WEB)
			_solid([Vector4(35, 46, 6, 4), Vector4(31, 43, 5, 12)], STEEL)
			_solid([Vector4(18, 30, 5, 12), Vector4(17, 28, 4, 13)], SEAL)
		for stud: int in [-1, 1]:
			_origin = Transform3D(Basis.IDENTITY, Vector3(39 * stud, 0, strap + side * 68))
			_solid([Vector4(11, 11, 5, -1), Vector4(9, 9, 4, 2)], STEEL, 3)
			_solid([Vector4(5, 2, 0.4, 2), Vector4(5, 2, 0.4, 2.1)], SEAL, 1)
		_origin = Transform3D(Basis.IDENTITY, Vector3(0, 0, strap + side * 113))
		_solid([Vector4(127, 59, 13, -1), Vector4(118, 48, 11, 4.5)], STEEL)
		_solid([Vector4(116, 46, 10, 4.5), Vector4(113, 43, 9, 5.8)], DIE)
		for j: int in 4:
			_origin = Transform3D(Basis.IDENTITY, Vector3(-36 + j * 24, 0, strap + side * 113))
			_solid([Vector4(8, 36, 3, 5.8), Vector4(5, 33, 2, 7.5)], SEAL, 2)
	# Turn the shell down the torso and away around both ribs.
	for i: int in _vertices.size():
		var p: Vector3 = _vertices[i]
		var rib := signf(p.z + 0.063) * maxf(0.0, absf(p.z + 0.063) - 0.105)
		var belly := minf(0.0, p.x + 0.080)
		_vertices[i].y -= rib * rib * 1.25 + belly * belly * 3.8
		var n: Vector3 = _normals[i]
		_normals[i] = Vector3(n.x + 7.6 * belly * n.y, n.y, n.z + 2.5 * rib * n.y).normalized()


func _ribbon() -> void:
	# Straight neutral section. The installed vertex skin follows the
	# two fixed endpoints and a single constrained fold in fitting space.
	_origin = Transform3D(Basis(Vector3.BACK, -PI * 0.5), Vector3.ZERO)
	var rows: Array[Vector4] = []
	for i: int in 33:
		rows.append(Vector4(4, 29, 1.2, 1000.0 * float(i) / 32.0))
	_solid(rows, WEB, 2)


func _ring(spec: Vector4, steps: int) -> PackedVector3Array:
	var points: PackedVector3Array
	var radius: float = spec.z
	for k: int in 4:
		var cx: float = (spec.x * 0.5 - radius) * (1 if k == 0 or k == 3 else -1)
		var cz: float = (spec.y * 0.5 - radius) * (1 if k < 2 else -1)
		for i: int in steps + 1:
			var angle: float = (k + float(i) / steps) * PI * 0.5
			var point := Vector3(cx + radius * cos(angle), spec.w, cz + radius * sin(angle))
			points.append((_origin * point) * ROOT)
	return points


func _loop(specs: Array[Vector4], part: int) -> void:
	_surface(specs, part, true, 6)


func _solid(specs: Array[Vector4], part: int, steps: int = 5) -> void:
	_surface(specs, part, false, steps)


func _surface(rows: Array[Vector4], part: int, hollow: bool, steps: int) -> void:
	var first: PackedVector3Array = _ring(rows[0], steps)
	var previous: PackedVector3Array = first
	for j: int in range(1, rows.size() + (1 if hollow else 0)):
		var next: PackedVector3Array = first if j == rows.size() else _ring(rows[j], steps)
		for i: int in previous.size():
			var k: int = (i + 1) % previous.size()
			_triangle(previous[i], previous[k], next[k], part, true)
			_triangle(previous[i], next[k], next[i], part, true)
		previous = next
	if not hollow:
		var bottom: Vector3 = (_origin * Vector3(0, rows[0].w, 0)) * ROOT
		var top: Vector3 = (_origin * Vector3(0, rows[-1].w, 0)) * ROOT
		for i: int in first.size():
			var k: int = (i + 1) % first.size()
			_triangle(bottom, first[k], first[i], part, false)
			_triangle(top, previous[i], previous[k], part, false)


func _triangle(a: Vector3, b: Vector3, c: Vector3, part: int, rim: bool) -> void:
	var normal: Vector3 = (c - a).cross(b - a).normalized()
	var edge: float = 0.09
	if rim:
		edge = 0.2 if absf(normal.y) > 0.982 else 0.55 if absf(normal.y) < 0.02 else 0.96
	for p: Vector3 in [a, b, c]:
		_vertices.append(p)
		_normals.append(normal)
		var uv := Vector2(p.x, p.z)
		if absf(normal.y) < 0.68:
			uv = Vector2(p.z, p.y) if absf(normal.x) > absf(normal.z) else Vector2(p.x, p.y)
		_uv.append(uv)
		_zones.append(Vector2(float(part), edge))


func _emit(label: String) -> void:
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _vertices
	arrays[Mesh.ARRAY_NORMAL] = _normals
	arrays[Mesh.ARRAY_TEX_UV] = _uv
	arrays[Mesh.ARRAY_TEX_UV2] = _zones
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_files[label] = _vertices.size() / 3
	var path: String = OS.get_environment("CHECK_OUT").path_join(label + ".res")
	_success = ResourceSaver.save(mesh, path, ResourceSaver.FLAG_COMPRESS) == OK and _success
	_vertices.clear()
	_normals.clear()
	_uv.clear()
	_zones.clear()
