extends SceneTree
## Author the strike receiver in one surface. Channel U identifies the pin,
## flying trails and three rolled metal leaves. The flight shader deforms
## the physical fold, so the long edge can catch the light during a tumble.

const OUT: String = "res://effects/seven_strike/Filings.tres"

var _points: PackedVector3Array
var _uv: PackedVector2Array
var _faces: PackedInt32Array


func _initialize() -> void:
	for piece: int in 7:
		var sections: int = 1 if piece < 4 else 2
		for column: int in range(sections + 1):
			var u: float = float(column) / float(sections)
			for row: int in 2:
				var v := float(row)
				_uv.append(Vector2(2.0 * piece + u, v))
				_points.append(Vector3((u - 0.5) * 0.55, (v - 0.5) * 0.46, 0.0))
			if column > 0:
				var a: int = _points.size() - 4
				_faces.append_array(PackedInt32Array([a, a + 3, a + 2, a, a + 1, a + 3]))
	var mesh: ArrayMesh = ArrayMesh.new()
	var surface: Array = []
	surface.resize(Mesh.ARRAY_MAX)
	surface[Mesh.ARRAY_VERTEX] = _points
	surface[Mesh.ARRAY_TEX_UV] = _uv
	surface[Mesh.ARRAY_INDEX] = _faces
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, surface)
	# Include the full arc even when an impact is at the very edge of view.
	mesh.custom_aabb = AABB(Vector3(-0.86, -0.86, -0.55), Vector3(1.72, 1.72, 1.48))
	var ok: bool = _points.size() == 34 and _faces.size() == 60
	if ok:
		ok = ResourceSaver.save(mesh, OUT) == OK
	print("FORGE_FILINGS_RESULT checks=3 failures=", int(not ok))
	quit(0 if ok else 1)
