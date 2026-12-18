extends SceneTree
## Convert hall_form.py streams to single-surface Godot meshes.
## No import plugin or geometry generation runs on the player.

const SRC: String = "res://tmp/answer/hall/bake/"
const DST: String = "res://game/greyline/hall/"


func _initialize() -> void:
	var total: int = 0
	var built: int = 0
	var failed: int = 0
	var names: PackedStringArray = OS.get_cmdline_user_args()
	for name: String in DirAccess.get_files_at(SRC):
		if not names.is_empty() and not names.has(name.get_basename()):
			continue
		if not name.ends_with(".hall"):
			continue
		var stream: FileAccess = FileAccess.open(SRC + name, FileAccess.READ)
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
		var path: String = DST + name.get_basename() + ".res"
		if (
				out.get_surface_count() != 1
				or ResourceSaver.save(out, path, ResourceSaver.FLAG_COMPRESS) != OK
		):
			failed += 1
			printerr("Unable to bake " + path)
		else:
			total += m / 3
			built += 1
	print("HALL_BAKE_RESULT surfaces=%d triangles=%d failures=%d" % [built, total, failed])
	quit(1 if failed > 0 or total == 0 else 0)
