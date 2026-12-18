extends SceneTree
## Build the four opaque one-surface masks from spanwatch_masks.py.

const SOURCE: String = "res://tmp/seven/bestiary/"
const DESTINATION: String = "res://assets/models/SpanwatchMasks/"


func _initialize() -> void:
	for asset: String in ["Crook", "Siphon", "Bellows", "Lockjaw"]:
		if not _pack(asset):
			printerr("Mask source or destination error for ", asset)
			quit(1)
			return
	print("SPANWATCH_PACK_RESULT surfaces=4 failures=0")
	quit()


func _pack(asset: String) -> bool:
	var file: FileAccess = FileAccess.open(SOURCE + asset + ".bin", FileAccess.READ)
	if file == null:
		return false
	var count: int = file.get_32()
	var indices: int = file.get_32()
	if file.get_length() != 8 + 56 * count + 4 * indices:
		return false
	var src: PackedFloat32Array = file.get_buffer(56 * count).to_float32_array()
	var points: PackedVector3Array
	var normals: PackedVector3Array
	var paint: PackedColorArray
	var flex: PackedVector2Array
	var pivots: PackedVector2Array
	for i: int in count:
		var j: int = i * 14
		points.append(Vector3(src[j], src[j + 1], src[j + 2]))
		normals.append(Vector3(src[j + 3], src[j + 4], src[j + 5]))
		paint.append(Color(src[j + 6], src[j + 7], src[j + 8], src[j + 9]))
		flex.append(Vector2(src[j + 10], src[j + 11]))
		pivots.append(Vector2(src[j + 12], src[j + 13]))
	var geometry: Array = []
	geometry.resize(Mesh.ARRAY_MAX)
	geometry[Mesh.ARRAY_VERTEX] = points
	geometry[Mesh.ARRAY_NORMAL] = normals
	geometry[Mesh.ARRAY_COLOR] = paint
	geometry[Mesh.ARRAY_TEX_UV] = flex
	geometry[Mesh.ARRAY_TEX_UV2] = pivots
	geometry[Mesh.ARRAY_INDEX] = file.get_buffer(indices * 4).to_int32_array()
	var mesh: ArrayMesh = ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, geometry)
	return ResourceSaver.save(mesh, DESTINATION + asset + ".res", ResourceSaver.FLAG_COMPRESS) == OK
