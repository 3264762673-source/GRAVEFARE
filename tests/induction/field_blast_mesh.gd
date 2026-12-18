extends SceneTree
## Rebuild the three editable pressure-release meshes only with "-- bake".
## One UV chart per plume. UV2 stores the part id, seed and elevation.
## Static mesh data is shared by the three slots in each chapter.

const DIR: String = "res://effects/grey_blast/"
const QUADS: Dictionary = {
	"Low": [12, 1, 5, 3, 4, 8],
	"Medium": [18, 1, 7, 5, 7, 14],
	"High": [24, 1, 11, 8, 12, 24],
}
const CORNERS: Array[Vector2] = [
	Vector2(-1, -1),
	Vector2(1, -1),
	Vector2(1, 1),
	Vector2(-1, 1),
]
const INDICES: Array[int] = [0, 1, 2, 0, 2, 3]

var _errors: int
var _checks: int


func _initialize() -> void:
	for tier: String in QUADS:
		var path: String = DIR + tier + ".res"
		var expected: ArrayMesh = _build(QUADS[tier])
		if OS.get_cmdline_user_args().has("bake"):
			_check(ResourceSaver.save(expected, path, ResourceSaver.FLAG_COMPRESS) == OK, path)
		var saved: ArrayMesh = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
		if saved == null:
			_check(false, "missing " + tier)
			continue
		_check(saved.get_surface_count() == 1, "one draw per eruption")
		var arrays: Array = saved.surface_get_arrays(0)
		for stream: int in [
			Mesh.ARRAY_VERTEX,
			Mesh.ARRAY_TEX_UV,
			Mesh.ARRAY_TEX_UV2,
			Mesh.ARRAY_INDEX,
		]:
			_check(arrays[stream] == expected.surface_get_arrays(0)[stream], "repeatable data")
		_check(saved.custom_aabb == expected.custom_aabb, "directions remain visible off centre")
	print("FIELD_BLAST_MESH_RESULT checks=%d failures=%d" % [_checks, _errors])
	quit(0 if _errors == 0 else 1)


func _check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		push_error(what)
		_errors += 1


func _build(parts: Array) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = 245517
	var points := PackedVector3Array()
	var coords := PackedVector2Array()
	var knobs := PackedVector2Array()
	var indices := PackedInt32Array()
	for part: int in parts.size():
		var count: int = parts[part]
		for i: int in count:
			var seed_value: float = rng.randf_range(0.05, 0.95)
			var rise: float = rng.randf()
			var start: int = points.size()
			for uv: Vector2 in CORNERS:
				var bearing: float = float(i) + seed_value
				if part == 0:
					# Neighbouring cells of the wave share their end angles.
					bearing = float(i) + (uv.x + 1.0) * 0.5
					seed_value = 0.5
					rise = bearing / float(count)
				var angle: float = TAU * bearing / float(count)
				var position := Vector3(cos(angle), 0.0, sin(angle))
				# Non-degenerate triangles before the vertex shader unfolds them.
				points.append(position + Vector3(uv.x, uv.y, 0.0) * 0.03125)
				coords.append(uv)
				knobs.append(Vector2(float(part) + seed_value, rise))
			for corner: int in INDICES:
				indices.append(start + corner)
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_TEX_UV] = coords
	arrays[Mesh.ARRAY_TEX_UV2] = knobs
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	# The largest ripple has a radius of six metres. The cooling chips
	# descend only 0.7 metres and their highest possible arc is below 3 m.
	mesh.custom_aabb = AABB(Vector3(-7, -1.6, -7), Vector3(14, 5.4, 14))
	return mesh
