extends SceneTree
## Repack the local coach build streams as single-surface native resources.

const SOURCE: String = "res://tmp/answer/seat/mesh/"
const OUTPUT: String = "res://game/greyline/coach/"


func _initialize() -> void:
	var source: String = SOURCE
	if OS.get_cmdline_user_args().has("riders"):
		source = "res://tmp/answer/riders/mesh/"
	var total: int = 0
	var built: int = 0
	var failed: int = 0
	for file: String in DirAccess.get_files_at(source):
		if not file.ends_with(".hall"):
			continue
		var stream: FileAccess = FileAccess.open(source + file, FileAccess.READ)
		var n: int = stream.get_32()
		var m: int = stream.get_32()
		var arrays: Array = []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = stream.get_buffer(n * 12).to_vector3_array()
		arrays[Mesh.ARRAY_NORMAL] = stream.get_buffer(n * 12).to_vector3_array()
		arrays[Mesh.ARRAY_COLOR] = stream.get_buffer(n * 16).to_color_array()
		arrays[Mesh.ARRAY_TEX_UV] = stream.get_buffer(n * 8).to_vector2_array()
		arrays[Mesh.ARRAY_TEX_UV2] = stream.get_buffer(n * 8).to_vector2_array()
		arrays[Mesh.ARRAY_INDEX] = stream.get_buffer(m * 4).to_int32_array()
		var out: ArrayMesh = ArrayMesh.new()
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		var path: String = OUTPUT + file.get_basename() + ".res"
		if (
				out.get_surface_count() != 1
				or ResourceSaver.save(out, path, ResourceSaver.FLAG_COMPRESS) != OK
		):
			failed += 1
			printerr("Cannot save ", path)
		else:
			total += m / 3
			built += 1
	print("SEAT_BAKE_RESULT surfaces=%d triangles=%d failures=%d" % [built, total, failed])
	quit(1 if failed > 0 or total == 0 else 0)
