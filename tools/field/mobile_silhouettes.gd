extends SceneTree
## Run headless after baking the original scenery. Only complete disconnected
## fixtures may drop out. Position matching identifies connected faces across
## UV seams, but never welds, moves or rewrites a vertex, normal or UV.
const FIT := "res://assets/client/greyline/fittings/"
const RACK := "res://assets/client/greyline/armory/"
const TARGET := "res://assets/client/greyline/mobile/"
const SETS := [
	["BridgeShoes", "nave/Ribs", "nave/Subway", "nave/TidePost", "nave/Hangers", "nave/Stock",
		"BellGovernors", "BellBrake", "BellRegister"],
	["PressureTrimUpper", "PressureTrimLower", "CoolingSaddles", "hall/Kiln",
		"hall/Clerestory", "hall/Branches", "hall/Valves", "hall/Piers", "hall/Catwalk", "hall/Skirt",
		"hall/Pump", "hall/Tracks", "hall/Derricks", "hall/Gallery"],
	["MailCoach", "MailGear", "Satchel", "MailRails", "PostOffice", "yard/SortingOffice"],
	["ArchiveRack", "RegisterBay", "VoiceStand", "Ledger", "ArchiveCage", "WellGuides",
		"Landing", "ArchiveWheel", "Winders"],
	["SpanCar", "PierLantern", "ClinkerRise", "ClockRow", "StationOrrery", "TractionDrum", "CoachStep",
		"BrakeCase", "SpanBay"],
]


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(TARGET))
	for chapter in range(6):
		var library := MeshLibrary.new()
		var paths: Array[String] = []
		if chapter == 0:
			for folder in DirAccess.get_directories_at(RACK):
				var file := RACK + folder + "/Rack.tres"
				if ResourceLoader.exists(file):
					paths.append(file)
		else:
			for name: String in SETS[chapter - 1]:
				if "/" in name:
					var ext := ".tres" if name.begins_with("yard/") else ".res"
					paths.append("res://game/greyline/" + name + ext)
				else:
					paths.append(FIT + name + ".tres")
		for file in paths:
			var source := load(file) as ArrayMesh
			if not source or source.get_surface_count() != 1:
				push_error(file)
				quit(1)
				return
			# Never replace authored index levels with a single, heavier mesh.
			var surfaces: Array = source.get("_surfaces")
			if surfaces[0].has("lods"):
				continue
			var proxy := _reduce(source, 0.18 if chapter == 0 else 0.95)
			if proxy == null:
				continue
			var id := library.get_last_unused_item_id()
			library.create_item(id)
			library.set_item_name(id, file)
			library.set_item_mesh(id, proxy)
		var out := TARGET + "Distant%d.res" % chapter
		if ResourceSaver.save(library, out, ResourceSaver.FLAG_COMPRESS) != OK:
			quit(1)
			return
	quit()


func _root(sets: PackedInt32Array, index: int) -> int:
	while sets[index] != index:
		sets[index] = sets[sets[index]]
		index = sets[index]
	return index


func _reduce(source: ArrayMesh, cutoff: float) -> ArrayMesh:
	var data := source.surface_get_arrays(0)
	var points: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = data[Mesh.ARRAY_INDEX]
	if indices.is_empty():
		indices = PackedInt32Array(range(points.size()))
	var vertices: Dictionary[Vector3, int] = {}
	var sets := PackedInt32Array()
	for i in points.size():
		var key := points[i].snapped(Vector3.ONE * 0.00001)
		if not vertices.has(key):
			vertices[key] = i
		sets.append(vertices[key])
	for i in range(0, indices.size(), 3):
		var first := _root(sets, indices[i])
		sets[_root(sets, indices[i + 1])] = first
		sets[_root(sets, indices[i + 2])] = first
	var bounds: Dictionary[int, AABB] = {}
	for i in points.size():
		var group := _root(sets, i)
		bounds[group] = bounds.get(group, AABB(points[i], Vector3.ZERO)).expand(points[i])
	var remap: Dictionary[int, int] = {}
	var keep := PackedInt32Array()
	for index in indices:
		if bounds[_root(sets, index)].size.length() >= cutoff:
			if not remap.has(index):
				remap[index] = remap.size()
			keep.append(remap[index])
	if keep.is_empty() or keep.size() > indices.size() * 0.8:
		return null
	for channel in Mesh.ARRAY_INDEX:
		if data[channel] == null:
			continue
		var packed: Variant = data[channel].slice(0, 0)
		var stride: int = data[channel].size() / points.size()
		for index: int in remap:
			for n in stride:
				packed.append(data[channel][index * stride + n])
		data[channel] = packed
	data[Mesh.ARRAY_INDEX] = keep
	var result := ArrayMesh.new()
	result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, data)
	var full := source.get_aabb()
	var reduced := result.get_aabb()
	for axis in 3:
		if reduced.size[axis] < 0.7 * full.size[axis]:
			return null
	print(source.resource_path, " ", indices.size()/3, " -> ", keep.size()/3)
	result.custom_aabb = full
	return result
