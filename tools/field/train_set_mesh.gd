extends SceneTree
## Pack the intermediate per-corner stream into Godot-native indexed surfaces.

func _initialize() -> void:
	var assets: PackedStringArray = OS.get_cmdline_user_args()
	if assets.is_empty():
		assets = PackedStringArray(["Coach", "Signal", "Vault"])
	var built: int = 0
	for asset: String in ["Coach", "Signal", "Vault"]:
		if not assets.has(asset):
			continue
		var stream: FileAccess = FileAccess.open("res://tmp/answer/set/%s.meshbin" % asset, FileAccess.READ)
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
		var path: String = "res://game/induction/last_train/%s.res" % asset
		if ResourceSaver.save(mesh, path, ResourceSaver.FLAG_COMPRESS) != OK:
			printerr("Cannot write " + path)
			quit(1)
			return
		built += 1
	var failed: int = assets.size() - built
	if assets.has("Coach"):
		if not _voice("flood", 4.5, 0.11) or not _voice("escape", 4.7, 0.50):
			failed += 1
	print("LAST_TRAIN_MESH_RESULT surfaces=%d failures=%d" % [built, failed])
	quit(1 if failed > 0 else 0)


## The insert owns a seekable, editable jaw track. Bake from the final mono
## recording including its leading radio delay. No PCM analysis during play.
func _voice(line: String, duration: float, onset: float) -> bool:
	var source: String = "res://audio/rail_english/%s.wav" % line
	var voice: AudioStreamWAV = AudioStreamWAV.load_from_file(source)
	if voice == null or voice.stereo or voice.format != AudioStreamWAV.FORMAT_16_BITS:
		printerr("Expected a mono 16-bit performance at " + source)
		return false
	var pcm: PackedByteArray = voice.data
	var track: Curve = Curve.new()
	var frames: int = ceili(duration * 24.0)
	var aperture: float = 0.0
	for frame: int in frames + 1:
		var u: float = float(frame) / frames
		var mid: int = roundi((u * duration - onset + 0.022) * voice.mix_rate)
		var a: int = maxi(0, mid - roundi(0.022 * voice.mix_rate))
		var b: int = mini(pcm.size() >> 1, mid + roundi(0.022 * voice.mix_rate))
		var energy: float = 0.0
		for sample: int in range(a, b):
			var value: float = pcm.decode_s16(sample * 2) / 32768.0
			energy += value * value
		var db: float = linear_to_db(maxf(0.00001, sqrt(energy / maxi(1, b - a))))
		var opening: float = smoothstep(-35.0, -12.0, db)
		aperture = lerpf(aperture, opening, 0.86 if opening > aperture else 0.66)
		if aperture < 0.025:
			aperture = 0.0
		track.add_point(Vector2(u, aperture), 0, 0, Curve.TANGENT_LINEAR, Curve.TANGENT_LINEAR)
	var path: String = "res://game/induction/last_train/%s.tres" % line
	return ResourceSaver.save(track, path) == OK
