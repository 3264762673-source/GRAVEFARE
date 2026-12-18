class_name GameLevel
extends Node3D
## Root of a generated level scene (game/levels/<ID>.tscn). The generator rewrites only the
## `Generated` child; everything else under the root belongs to the creator and is preserved.

@export var level_id: StringName = &"c1_m1"
@export var chapter: int = 1
@export var display_name: String = "信息茧房"
## Par time in seconds for the results screen (design.md: C1M1 4:00).
@export var par_time: float = 240.0
## The character map this level was generated from (written by LevelBuilder). Systems that reason
## about rooms (objectives, guidance) read it instead of re-parsing the text file.
@export var map_rows: PackedStringArray
## Presentation preset of this level's chapter (HUD layout, colours, environment).
@export var chapter_theme: ChapterTheme
## Level started by "next map" on the results screen; empty for the last map.
@export_file("*.tscn") var next_level_path: String = ""

const CELL := 3.0


func cell_of(world: Vector3) -> Vector2i:
	var local := to_local(world)
	return Vector2i(floori(local.x / CELL), floori(local.z / CELL))


func map_char(c: Vector2i) -> String:
	if c.y < 0 or c.y >= map_rows.size() or c.x < 0 or c.x >= map_rows[c.y].length():
		return "#"
	return map_rows[c.y][c.x]


## Cells reachable from `start` without passing walls, doors or secret walls (one room).
func room_cells(start: Vector2i) -> Dictionary:
	var room := {}
	var stack: Array[Vector2i] = [start]
	while not stack.is_empty():
		var c: Vector2i = stack.pop_back()
		if room.has(c) or "#=WDRBS".contains(map_char(c)):
			continue
		room[c] = true
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			stack.append(c + d)
	return room


func spawn_transform() -> Transform3D:
	var spawn := get_node_or_null("Generated/Anchors/PlayerSpawn") as Node3D
	if spawn == null:
		push_warning("Level %s has no PlayerSpawn anchor" % level_id)
		return Transform3D.IDENTITY
	return spawn.global_transform


## Nodes of a group that belong to this level (enemies, pickups, doors, secrets...).
func members(group: StringName) -> Array[Node]:
	var result: Array[Node] = []
	for node in get_tree().get_nodes_in_group(group):
		if is_ancestor_of(node):
			result.append(node)
	return result


## Anchor markers of one map symbol, for example "r" (red token) or "E" (exit).
func anchors(symbol: String) -> Array[Node3D]:
	var result: Array[Node3D] = []
	var holder := get_node_or_null("Generated/Anchors")
	if holder == null:
		return result
	for child in holder.get_children():
		if child is Node3D and str(child.get_meta(&"symbol", "")) == symbol:
			result.append(child)
	return result
