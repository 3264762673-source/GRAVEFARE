extends SceneTree
## Schema v2 accepts .res, but not .ogv. Store the original bytes without
## transcoding. Build inside the private release project only.

func _initialize() -> void:
	var root := "res://assets/client/greyline/cinema/"
	var target := "res://assets/client/greyline/reels/"
	if DirAccess.make_dir_recursive_absolute(target) != OK:
		quit(1)
		return
	var count := 0
	var sources: Array[Dictionary] = [
		{"path": root, "prefix": ""},
		{"path": "res://assets/client/greyline/cinema_packs/high/", "prefix": ""},
		{"path": "res://assets/client/greyline/cinema_packs/low/", "prefix": ""},
		{"path": "res://assets/video/", "prefix": ""},
	]
	for source: Dictionary in sources:
		var folder: String = source.path
		var prefix: String = source.prefix
		for name: String in DirAccess.get_files_at(folder):
			if not name.ends_with(".ogv"):
				continue
			var file := FileAccess.open(folder + name, FileAccess.READ)
			if file == null or file.get_buffer(4).get_string_from_ascii() != "OggS":
				quit(2)
				return
			file.seek(0)
			var index := 0
			while file.get_position() < file.get_length():
				var data := Resource.new()
				var size := mini(6 * 1024 * 1024, file.get_length() - file.get_position())
				var bytes := file.get_buffer(size)
				data.set_meta("frames", bytes)
				data.set_meta("total", file.get_length())
				var part := target + "%s%s_%02d.res" % [prefix, name.get_basename(), index]
				if bytes.size() != size or ResourceSaver.save(data, part) != OK:
					quit(3)
					return
				index += 1
			count += 1
	print("REELS_OK ", count)
	quit(0 if count > 0 else 4)
