extends SceneTree
## Run after deep_forge.py. Keep one indexed surface per material.


func _initialize() -> void:
	for asset: String in ["Breakwater", "Operculum", "Bladders"]:
		if not _pack(asset):
			printerr("Missing source or unwritable resource for ", asset)
			quit(1)
			return
	print("DEEP_PACK_RESULT surfaces=3 failures=0")
	quit()


func _pack(asset: String) -> bool:
	var path: String = "res://tmp/answer/deep/%s.meshbin" % asset
	var stream: FileAccess = FileAccess.open(path, FileAccess.READ)
	if stream == null:
		return false
	var vertices: int = stream.get_32()
	var indices: int = stream.get_32()
	if stream.get_length() != 8 + vertices * 40 + indices * 4:
		return false
	var data: PackedFloat32Array = stream.get_buffer(vertices * 40).to_float32_array()
	var xyz: PackedVector3Array
	var normals: PackedVector3Array
	var pigment: PackedVector2Array
	var flex: PackedVector2Array
	for i in vertices:
		var j: int = i * 10
		xyz.append(Vector3(data[j], data[j + 1], data[j + 2]))
		normals.append(Vector3(data[j + 3], data[j + 4], data[j + 5]))
		pigment.append(Vector2(data[j + 6], data[j + 7]))
		flex.append(Vector2(data[j + 8], data[j + 9]))
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = xyz
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = pigment
	arrays[Mesh.ARRAY_TEX_UV2] = flex
	arrays[Mesh.ARRAY_INDEX] = stream.get_buffer(indices * 4).to_int32_array()
	var mesh: ArrayMesh = ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return (
			ResourceSaver.save(
					mesh,
					"res://game/induction/creatures/deep/%s.res" % asset,
					ResourceSaver.FLAG_COMPRESS
			)
			== OK
	)
