extends MeshInstance3D
## One missing piece in Bay1. The film and the protective woven binding share
## these surveyed points. Local coordinates are metres in the camera car.
const PERIMETER := [
	Vector2(-1.994, 1.042),
	Vector2(-2.052, 1.167),
	Vector2(-2.018, 1.211),
	Vector2(-2.069, 1.365),
	Vector2(-1.952, 1.482),
	Vector2(-1.903, 1.472),
	Vector2(-1.731, 1.601),
	Vector2(-1.537, 1.529),
	Vector2(-1.49, 1.547),
	Vector2(-1.396, 1.493),
	Vector2(-1.259, 1.507),
	Vector2(-1.304, 1.419),
	Vector2(-1.079, 1.331),
	Vector2(-1.165, 1.258),
	Vector2(-1.112, 1.104),
	Vector2(-1.389, 1.126),
	Vector2(-1.595, 1.02),
	Vector2(-1.779, 1.086),
]
const FLAT := [-0.020, -0.017, 0.017, 0.020]
var hem := PackedVector3Array()
var fabric := ArrayMesh.new()
var index: PackedInt32Array
var source: Array
var base: PackedVector3Array
var normal: PackedVector3Array
var uv := PackedVector2Array()


func _ready() -> void:
	source = mesh.surface_get_arrays(0)
	index = source[Mesh.ARRAY_INDEX]
	base = source[Mesh.ARRAY_VERTEX]
	normal = source[Mesh.ARRAY_NORMAL]
	uv.resize(base.size())
	hem.resize(64)
	mesh = fabric
	var pane: MeshInstance3D = $"../Pane"
	pane.material_override.set_shader_parameter("shards", PackedVector2Array(PERIMETER))


func sway(seconds: float) -> void:
	for i in 64:
		var span := float(i) / 5.0
		var a := mini(floori(span), 9)
		var v: Vector2 = PERIMETER[a].lerp(PERIMETER[a + 1], clampf(span - a, 0.0, 1.0))
		var w := maxf(0.0, (span - 10.0) / 2.6)
		var phase := seconds * 10.91 - w * 3.16
		var p := Vector3(v.x, v.y, 0.023)
		p.z += 0.0036 * sin(phase * 0.6 + span * 4.0) + 0.0019 * sin(42.0 * seconds + span)
		(
				p
		) += (
				Vector3(
						-0.018 + 0.015 * sin(phase),
						-0.161 + 0.003 * sin(phase * 1.66),
						0.067 + 0.011 * cos(phase)
				)
				* w
		)
		hem[i] = p
	for i in 63:
		for col in 3:
			var a := i * 18 + col * 6
			_tag(a, i, col)
			_tag(a + 1, i + 1, col + 1)
			_tag(a + 2, i, col + 1)
			_tag(a + 4, i + 1, col)
	source[Mesh.ARRAY_VERTEX] = base
	source[Mesh.ARRAY_NORMAL] = normal
	source[Mesh.ARRAY_TEX_UV] = uv
	fabric.clear_surfaces()
	fabric.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, source)


func _tag(slot: int, i: int, col: int) -> void:
	var n := index[slot]
	var axis: Vector3 = hem[mini(i + 1, 63)] - hem[maxi(i - 1, 0)]
	var crosswise := Vector3.BACK.cross(axis).normalized()
	var fold: float = FLAT[col]
	var roll := sin(float(i) * 1.25 + fold * 49.0)
	base[n] = hem[i] - crosswise * fold + Vector3.BACK * (0.002 * roll - 0.003 * absf(fold) * 50.0)
	normal[n] = (Vector3.BACK + 0.22 * crosswise * roll).normalized()
	uv[n] = Vector2(i / 63.0, 0.5 + fold * 25.0)
