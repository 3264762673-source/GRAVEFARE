extends SceneTree
## Offline bake. Every lane uses the eight real floor vents of the second Grey
## Line map. Each live effect is one surface with UV2 = (emitter + seed, phase).
## This keeps movement procedural without updating a MultiMesh on the CPU.

enum Jet {
	WALL,
	STEM,
	MIST,
	PORT,
	DROPS,
	CINDERS,
	VALVE,
}

const DIR: String = "res://effects/grey_steam/"
const SLOTS: int = 8
const PORTS: Array[Vector3] = [
	Vector3(14.5, 3.6, 18.75),
	Vector3(21.5, 3.6, 18.75),
	Vector3(14.5, 7.5, 18.75),
	Vector3(21.5, 7.5, 18.75),
]

var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _points: PackedVector3Array
var _uv: PackedVector2Array
var _args: PackedVector2Array
var _indices: PackedInt32Array
var _errors: int
var _faces: int


func _initialize() -> void:
	_rng.seed = 107470
	_noise()
	_drains()
	for detail in 2:
		_wall(detail)
	_ports()
	_emit_drops()
	_embers()
	_valve()
	print("STEAM_BAKE_RESULT faces=%d failures=%d" % [_faces, _errors])
	quit(0 if _errors == 0 else 1)


func _store(asset: Resource, name: String) -> void:
	var code: Error = ResourceSaver.save(asset, DIR + name + ".res", ResourceSaver.FLAG_COMPRESS)
	if code != OK:
		push_error(error_string(code))
		_errors += 1


func _noise() -> void:
	var noise: FastNoiseLite = FastNoiseLite.new()
	noise.seed = 842
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = 0.037
	noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	noise.fractal_octaves = 5
	noise.fractal_gain = 0.61
	noise.domain_warp_enabled = true
	noise.domain_warp_amplitude = 8.8
	noise.domain_warp_frequency = 0.038
	noise.domain_warp_fractal_octaves = 3
	var field: Image = noise.get_seamless_image(256, 256, false, false, 0.18)
	field.generate_mipmaps()
	_store(ImageTexture.create_from_image(field), "Swirl")


func _save(name: String, bounds: AABB) -> void:
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _points
	arrays[Mesh.ARRAY_TEX_UV] = _uv
	arrays[Mesh.ARRAY_TEX_UV2] = _args
	arrays[Mesh.ARRAY_INDEX] = _indices
	var mesh: ArrayMesh = ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.custom_aabb = bounds
	_store(mesh, name)
	_faces += _indices.size() / 3
	_points.clear()
	_uv.clear()
	_args.clear()
	_indices.clear()


func _plate(x: float, y: float, z: float, w: float, d: float, kind: int, skew: float = 0.0) -> void:
	var start: int = _points.size()
	for corner: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
		_points.append(
				Vector3(x + (corner.x * w + corner.y * skew) * 0.5, y, z + corner.y * d * 0.5)
		)
		_uv.append(corner)
		_args.append(Vector2(kind, x))
	for idx: int in [0, 2, 1, 0, 3, 2]:
		_indices.append(start + idx)


func _drains() -> void:
	# Two pressure indicator rails coincide with both edges of the unsafe strip.
	for i in SLOTS:
		var x: float = 2.0 + i * 4.0
		for sign_z: float in [-1.0, 1.0]:
			_plate(x, 0.009, 27.5 + sign_z * 1.36, 3.92, 0.235, 0)
			_plate(x, 0.012, 27.5 + sign_z * 1.446, 3.84, 0.035, 2)
			for j in 12:
				var pos: float = (j - 5.5) * 0.318
				_plate(
						x + pos,
						0.013,
						27.5 + sign_z * 1.336,
						0.142,
						0.14,
						3,
						-0.117 * sign_z * signf(pos)
				)
		_plate(x, 0.064, 27.5, 2.94, 0.947, 1)
		_plate(x, 0.067, 27.5, 2.78, 0.82, 0)
		_plate(x, 0.069, 27.5, 2.73, 0.283, 4)
		for j in 18:
			_plate(x + (j - 8.5) * 0.156, 0.074, 27.5, 0.086, 0.867, 1)
		for sign_x: float in [-1.0, 1.0]:
			for sign_z: float in [-1.0, 1.0]:
				_plate(x + sign_x * 1.423, 0.075, 27.5 + sign_z * 0.4, 0.076, 0.075, 5)
	_save("Drain", AABB(Vector3(0, 0, 26), Vector3(32, 0.1, 3)))


func _card(at: Vector3, kind: Jet, phase: float, sides: int = 8) -> void:
	var start: int = _points.size()
	var key: Vector2 = Vector2(float(kind) + _rng.randf_range(0.005, 0.994), phase)
	for j in sides:
		var corner: Vector2 = Vector2.from_angle(TAU * (float(j) + 0.5) / sides) / cos(PI / sides)
		# Non-degenerate source triangles even before the vertex displacement.
		_points.append(at + Vector3(corner.x, corner.y, 0.0) * 0.03125)
		_uv.append(corner)
		_args.append(key)
	for j in range(1, sides - 1):
		for idx: int in [0, j, j + 1]:
			_indices.append(start + idx)


func _wall(detail: int) -> void:
	for i in SLOTS:
		var x: float = 2.0 + i * 4.0
		for j in 5:
			var at: Vector3 = Vector3(x + (j - 2) * 0.52, 0.08, 27.5 + _rng.randf_range(-0.1, 0.1))
			if detail == 0:
				_card(at, Jet.STEM, _rng.randf())
				_card(at, Jet.WALL, (float(j) + _rng.randf()) / 5.0)
			else:
				_card(at, Jet.MIST, (float(j) + _rng.randf()) / 5.0)
	_save("Vent" if detail == 0 else "Eddies", AABB(Vector3(-3, -1, 23.5), Vector3(38, 8.5, 8)))


func _ports() -> void:
	for anchor: Vector3 in PORTS:
		for j in 9:
			_card(anchor, Jet.PORT, (j + _rng.randf_range(0.05, 0.73)) / 9.0)
	_save("Purge", AABB(Vector3(8, 1, 16), Vector3(20, 13, 9)))


func _emit_drops() -> void:
	for anchor: Vector3 in PORTS:
		for j in 36:
			_card(anchor, Jet.DROPS, (j + _rng.randf()) / 36.0, 4)
	_save("Spray", AABB(Vector3(5, 0, 15), Vector3(26, 10, 13)))


func _embers() -> void:
	for j in 58:
		_card(
				Vector3(18 + _rng.randf_range(-1.52, 1.52), 4.3, _rng.randf_range(19.5, 20.0)),
				Jet.CINDERS,
				(j + _rng.randf()) / 58.0,
				4
		)
	_save("Cinders", AABB(Vector3(13, 4, 17), Vector3(10, 9, 6)))


func _valve() -> void:
	# The overhead inlet obscures the original valve emitter. Both lateral
	# seals vent from their actual end flanges, clear of the interaction wheel.
	for j in 16:
		var out: float = -1.0 if j % 2 == 0 else 1.0
		_card(Vector3(0.95 * out, 1.3, -0.3), Jet.VALVE, (j + _rng.randf_range(0.0, 0.38)) / 16.0)
	_save("Breath", AABB(Vector3(-3, 0.6, -2), Vector3(6, 4.9, 4)))
