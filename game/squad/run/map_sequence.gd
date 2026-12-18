class_name SquadMapSequence
extends Resource
## The four maps and the final arena of one run, by path so a missing scene falls back to the
## test field instead of failing to load. Live sequence: game/squad/data/run/map_sequence.tres.

@export var map_paths: PackedStringArray
@export var map_ids: PackedStringArray
@export var arena_path: String = ""
@export var arena_id: StringName = &"arena_core"
## Used for any map or arena whose scene does not exist yet.
@export var fallback_path: String = ""


func map_count() -> int:
	return map_paths.size()


## Path for a 1-based map index; index map_count() + 1 is the arena.
func path_for(index: int) -> String:
	var path: String = arena_path if index > map_count() else map_paths[clampi(index - 1, 0, map_count() - 1)]
	if path != "" and ResourceLoader.exists(path):
		return path
	return fallback_path


func id_for(index: int) -> StringName:
	if index > map_count():
		return arena_id
	if index - 1 < map_ids.size():
		return StringName(map_ids[index - 1])
	return StringName("map_%d" % index)


func uses_fallback(index: int) -> bool:
	var path: String = arena_path if index > map_count() else map_paths[clampi(index - 1, 0, map_count() - 1)]
	return path == "" or not ResourceLoader.exists(path)
