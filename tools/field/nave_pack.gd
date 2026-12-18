extends SceneTree
## Pack the intermediate per-corner stream into Godot-native indexed surfaces.


func _initialize() -> void:
	var names: Array[String] = ["Ribs", "West", "East", "Hangers", "Stock", "Casting"]
	if OS.get_cmdline_user_args().has("iron"):
		names.assign(["TidePost", "Subway", "Lock"])
	var directory: String = "res://game/greyline/nave/"
	if OS.get_cmdline_user_args().has("quay"):
		names.assign(["Railings"])
		directory = "res://game/greyline/quay/"
	for asset: String in names:
		var stream: FileAccess = FileAccess.open(
				"res://tmp/answer/nave/%s.meshbin" % asset,
				FileAccess.READ
		)
		var vertices: int = stream.get_32()
		var indices: int = stream.get_32()
		var source: PackedFloat32Array = stream.get_buffer(vertices * 44).to_float32_array()
		var xyz: PackedVector3Array
		var normals: PackedVector3Array
		var paint: PackedColorArray
		var metadata: PackedVector2Array
		for i in vertices:
			var n: int = i * 11
			xyz.append(Vector3(source[n], source[n + 1], source[n + 2]))
			normals.append(Vector3(source[n + 3], source[n + 4], source[n + 5]))
			paint.append(Color(source[n + 6], source[n + 7], source[n + 8]))
			metadata.append(Vector2(source[n + 9], source[n + 10]))
		var arrays: Array = []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = xyz
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_COLOR] = paint
		arrays[Mesh.ARRAY_TEX_UV] = metadata
		arrays[Mesh.ARRAY_INDEX] = stream.get_buffer(indices * 4).to_int32_array()
		var mesh: ArrayMesh = ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		var path: String = directory + asset + ".res"
		if ResourceSaver.save(mesh, path, ResourceSaver.FLAG_COMPRESS) != OK:
			printerr("Cannot write " + path)
			quit(1)
			return
	print("NAVE_PACK_RESULT surfaces=", names.size(), " failures=0")
	quit()
