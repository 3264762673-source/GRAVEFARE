extends SceneTree
## Extract the two closed shoulder assemblies of the gatekeeper. Both the
## original hinges and mineral coordinates are part of the surface contract.
## Run with the imported source meshes before the release copy is made.

const ROOT: String = "res://assets/client/field_shards/"


func _initialize() -> void:
	var ok: bool = _separate("Mantle", "res://assets/client/dusk_creatures/arch_mantle.obj")
	ok = ok and _separate("Keel", "res://game/induction/creatures/deep/Breakwater.res")
	print("SPLIT_KEEL_RESULT checks=4 failures=", int(not ok))
	quit(0 if ok else 1)


func _separate(part: String, source: String) -> bool:
	var resource: ArrayMesh = load(source) as ArrayMesh
	if resource == null or resource.get_surface_count() != 1:
		return false
	var surface: Array = resource.surface_get_arrays(0)
	var points: PackedVector3Array = surface[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = surface[Mesh.ARRAY_INDEX]
	var used: int = 0
	for side: int in [-1, 1]:
		var lookup: Dictionary[int, int] = {}
		var maps: PackedInt32Array
		for i in range(0, indices.size(), 3):
			if side * points[indices[i]].x < 0.0:
				continue
			for c in 3:
				var old: int = indices[i + c]
				if side * points[old].x <= 0.0:
					push_error("Found a face spanning the shoulder seam in " + source)
					return false
				if not lookup.has(old):
					lookup[old] = lookup.size()
				maps.append(lookup[old])
		if maps.is_empty():
			return false
		var arrays: Array = []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_INDEX] = maps
		for slot: int in [
			Mesh.ARRAY_VERTEX,
			Mesh.ARRAY_NORMAL,
			Mesh.ARRAY_TEX_UV,
			Mesh.ARRAY_TEX_UV2,
		]:
			if surface[slot] == null:
				continue
			var channel: Variant = surface[slot].slice(0, 0)
			channel.resize(lookup.size())
			for old: int in lookup:
				channel[lookup[old]] = surface[slot][old]
			arrays[slot] = channel
		var mesh: ArrayMesh = ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		var path: String = ROOT + part + ("Port.res" if side < 0 else "Starboard.res")
		print(path, " vertices=", lookup.size(), " triangles=", maps.size() / 3)
		if ResourceSaver.save(mesh, path, ResourceSaver.FLAG_COMPRESS) != OK:
			return false
		used += maps.size()
	return used == indices.size()
