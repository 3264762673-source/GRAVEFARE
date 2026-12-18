extends SceneTree
## Convert indexed brass fittings from the authoring tool into compressed Godot
## meshes. The material is a scene resource, never a baked material copy.

const DEST: String = "res://assets/models/SeventhHelm"
const INPUT: String = "res://tmp/seven/helm/data"


func _initialize() -> void:
	var success: bool = true
	for id: String in ["Head", "Chest", "Gorget"]:
		if not _pack(id):
			success = false
	if success:
		print("HELM_PACK_RESULT meshes=3 failures=0")
	quit(0 if success else 1)


func _pack(id: String, folder: String = INPUT, output: String = DEST) -> bool:
	var blob: FileAccess = FileAccess.open(folder.path_join(id + ".bin"), FileAccess.READ)
	if not blob:
		return false
	var n: int = blob.get_32()
	var m: int = blob.get_32()
	var skinned: bool = id == "Gorget"
	var stride: int = 76 if skinned else 44
	if n < 3 or m < 3 or m % 3 != 0 or blob.get_length() != 8 + n * stride + m * 4:
		return false
	var vertices: PackedVector3Array = blob.get_buffer(n * 12).to_vector3_array()
	var normals: PackedVector3Array = blob.get_buffer(n * 12).to_vector3_array()
	var uv: PackedVector2Array = blob.get_buffer(n * 8).to_vector2_array()
	var uv2: PackedVector2Array = blob.get_buffer(n * 8).to_vector2_array()
	var colors: PackedColorArray = []
	for i: int in n:
		var r: int = blob.get_8()
		var g: int = blob.get_8()
		var b: int = blob.get_8()
		var a: int = blob.get_8()
		colors.append(Color8(r, g, b, a))
	var indices: PackedInt32Array = blob.get_buffer(m * 4).to_int32_array()
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_TEX_UV2] = uv2
	arrays[Mesh.ARRAY_INDEX] = indices
	if skinned:
		arrays[Mesh.ARRAY_BONES] = blob.get_buffer(n * 16).to_int32_array()
		arrays[Mesh.ARRAY_WEIGHTS] = blob.get_buffer(n * 16).to_float32_array()
		var actor: Node = load("res://assets/models/V2-MARINE/V2-MARINE.tscn").instantiate()
		var body: MeshInstance3D = actor.get_node("Model/Armature/Skeleton3D/char1")
		var skin: Skin = body.skin.duplicate() as Skin
		actor.free()
		var skin_path: String = output.path_join("CollarSkin.res")
		if ResourceSaver.save(skin, skin_path, ResourceSaver.FLAG_COMPRESS) != OK:
			return false
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_name(0, "Seventh" + id)
	var file: String = output.path_join(id + ".res")
	var error: Error = ResourceSaver.save(mesh, file, ResourceSaver.FLAG_COMPRESS)
	print("HELM_PACK mesh=%s vertices=%d triangles=%d error=%s" % [id, n, m / 3, error])
	return error == OK
