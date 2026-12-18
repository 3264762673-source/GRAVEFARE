extends "res://tools/seven/helm_pack.gd"
## Build alternate fittings off-line. Keep the base rig, skin and its original
## vertex colours intact. Alpha stores material roughness on the moving pieces.

const OUT: String = "res://assets/models/Spanwatch"
const STAGING: String = "res://tmp/seven/span/data"
const HARNESSES: Array[String] = ["SeventhHarness/Fittings", "SeventhHarness/ReachFittings"]
const REFINISH: Array[String] = [
	"SeventhHelm/Head",
	"SeventhHelm/Gorget",
	"SeventhHarness/Glove",
]

# The heavily exposed steel on the plate edges has worn back to light nickel.
const PIGMENT: Dictionary[String, String] = {
	"344d61": "174649",
	"456072": "356065",
	"8293a1": "98adae",
	"803f37": "174649",
	"875232": "494050",
	"d49752": "a8aca2",
	"ffdb9e": "e4d9bf",
	"ffb049": "ffb465",
	"1c2938": "192c32",
	"784126": "494050",
	"d39a55": "9fa8a7",
	"ffdf98": "d3cbb6",
	"efe2bf": "e4d9bf",
	"7593a5": "8b9fa2",
	"4a657a": "3b5f65",
}


func _initialize() -> void:
	var ok: bool = DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT)) == OK
	var chest: Array = _bellows()
	var narrow: bool = OS.get_cmdline_user_args().has("harness")
	if chest.is_empty():
		push_error("Run tools/seven/air_chest.py before packing the harness")
		print("SPANWATCH_PACK_RESULT surfaces=0 failures=1")
		quit(1)
		return
	for path: String in HARNESSES:
		ok = _coat(path, chest) and ok
	if not narrow:
		for id: String in ["Bridge", "Rivet", "Stamp"]:
			ok = _pack(id, STAGING, OUT) and ok
		for path: String in REFINISH:
			ok = _coat(path) and ok
	print("SPANWATCH_PACK_RESULT surfaces=", 2 if narrow else 8, " failures=", int(not ok))
	quit(int(not ok))


func _bellows() -> Array:
	# Same uncompressed streams as harness.write_mesh. Stage just the extra
	# casting so a rebuild always starts from the unchanged limb meshes.
	var blob: FileAccess = FileAccess.open(STAGING.path_join("Bellows.bin"), FileAccess.READ)
	if not blob:
		return []
	var n: int = blob.get_32()
	var k: int = blob.get_32()
	if n < 3 or k < 3 or k % 3 != 0 or blob.get_length() != 8 + n * 80 + k * 4:
		return []
	var data: Array = []
	data.resize(Mesh.ARRAY_MAX)
	data[Mesh.ARRAY_VERTEX] = blob.get_buffer(n * 12).to_vector3_array()
	data[Mesh.ARRAY_NORMAL] = blob.get_buffer(n * 12).to_vector3_array()
	data[Mesh.ARRAY_COLOR] = blob.get_buffer(n * 16).to_color_array()
	data[Mesh.ARRAY_TEX_UV] = blob.get_buffer(n * 8).to_vector2_array()
	data[Mesh.ARRAY_BONES] = blob.get_buffer(n * 16).to_int32_array()
	data[Mesh.ARRAY_WEIGHTS] = blob.get_buffer(n * 16).to_float32_array()
	data[Mesh.ARRAY_INDEX] = blob.get_buffer(k * 4).to_int32_array()
	blob.close()
	return data


func _join_harness(arrays: Array, chest: Array) -> bool:
	# An identical prefix on both variants keeps the reach mesh's final
	# cuff stitches at the tail and preserves the original palm remapping.
	var prefix: Array = chest.duplicate()
	var count: int = chest[Mesh.ARRAY_VERTEX].size()
	if arrays[Mesh.ARRAY_TANGENT] != null:
		var tangents := PackedFloat32Array()
		for normal: Vector3 in chest[Mesh.ARRAY_NORMAL]:
			var axis: Vector3 = Vector3.RIGHT if absf(normal.y) > 0.96 else Vector3.UP
			var tangent: Vector3 = axis.cross(normal).normalized()
			tangents.append_array(PackedFloat32Array([tangent.x, tangent.y, tangent.z, 1.0]))
		prefix[Mesh.ARRAY_TANGENT] = tangents
	for field: int in Mesh.ARRAY_INDEX:
		if typeof(arrays[field]) != typeof(prefix[field]):
			return false
		if arrays[field] == null:
			continue
		var joined: Variant = prefix[field].duplicate()
		joined.append_array(arrays[field])
		arrays[field] = joined
	var indices: PackedInt32Array = prefix[Mesh.ARRAY_INDEX].duplicate()
	var original: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	for index: int in original:
		indices.append(count + index)
	arrays[Mesh.ARRAY_INDEX] = indices
	return indices.size() <= 16000 * 3


func _coat(path: String, chest: Array = []) -> bool:
	var source: ArrayMesh = load("res://assets/models/" + path + ".res")
	if source.get_surface_count() != 1:
		return false
	var arrays: Array = source.surface_get_arrays(0)
	var paint: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	var changes: int = 0
	for i: int in paint.size():
		var key: String = paint[i].to_html(false)
		if not PIGMENT.has(key):
			continue
		paint[i] = Color(Color.html(PIGMENT[key]), paint[i].a)
		changes += 1
	arrays[Mesh.ARRAY_COLOR] = paint
	if not chest.is_empty() and not _join_harness(arrays, chest):
		push_error("Unable to merge the compressor fittings into " + path)
		return false
	var target: ArrayMesh = ArrayMesh.new()
	target.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	target.surface_set_name(0, "Spanwatch " + path.get_file())
	var result: Error = ResourceSaver.save(
			target,
			OUT.path_join(path.get_file() + ".res"),
			ResourceSaver.FLAG_COMPRESS
	)
	print("SPANWATCH_PAINT ", path, " vertices=", changes, " error=", result)
	return (
			result == OK
			and changes > 0
			and arrays[Mesh.ARRAY_COLOR].size() == target.surface_get_array_len(0)
	)
