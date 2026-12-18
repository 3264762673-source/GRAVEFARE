extends Node3D
class_name SquadMap
## Root of every hero-squad map scene (plan.md "地图根场景约定"; SQ-VIS defines it, SQ-MAP reuses it).
## Children: Terrain, Props, NavigationRegion3D (heroes, layer 1), NavigationRegionBoss (radius 4 m,
## layer 2), Markers, WorldEnvironment, Sun, Background.
## Markers: SquadStart_1..3, TeleporterSite_1..3, ChestSpot_* (meta kind: small/large),
## ShrineSpot_* (meta kind: chance/combat), SupplySpot_*, SpawnZone_* (meta radius), KillZ (meta kill_y).
## Read-only helpers; gameplay owners (SQ-RUN, SQ-ENEMY) decide what to spawn where.
##
## Staged reveal (load measurement, SQ-VIS-2): the Compatibility renderer compiles each material's
## shaders the first time it is drawn, which put the whole map's compile cost (about 1 s) into the
## first frame. Whoever adds a map to the tree for play calls `stage_reveal()` right after
## add_child (before the first draw): the heavy parts are hidden and shown again one rendered frame
## at a time (sun, props, each terrain chunk, each background group). Loading covers stay up until
## `reveal_finished` / `is_revealed()`. Only parts that were visible are hidden and they are restored
## exactly; collision and navigation are unaffected (visibility only). The saved scene stays fully
## visible, so editors, checks and direct instancing see the whole map.

## Emitted once every staged part has been drawn.
signal reveal_finished

@export var map_id: StringName = &"map01_neon"
@export var theme: StringName = &"neon"
## Localisation key and source text of the map name.
@export var display_key: String = "squad.map01"
@export var display_default: String = "Neon Net City"
## `stage_reveal()` order, one step per rendered frame: each `reveal_steps` node is one step; for
## the `reveal_by_child` entries each visible direct child is its own step.
@export var reveal_steps: Array[NodePath] = [^"Sun", ^"Props"]
@export var reveal_by_child: Array[NodePath] = [^"Terrain", ^"Background"]

var _revealed: bool = true


## Spread first-draw shader compilation over several frames (see the header). Call once, right
## after the map entered the tree; does nothing headless or when already staging.
func stage_reveal() -> void:
	if not _revealed or not is_inside_tree() or DisplayServer.get_name() == "headless":
		return
	var steps: Array[Node3D] = []
	for path in reveal_steps:
		var node: Node3D = get_node_or_null(path) as Node3D
		if node != null and node.visible:
			steps.append(node)
	for path in reveal_by_child:
		var group: Node = get_node_or_null(path)
		if group == null:
			continue
		for child in group.get_children():
			if child is Node3D and (child as Node3D).visible:
				steps.append(child as Node3D)
	for node in steps:
		node.visible = false
	_revealed = false
	_reveal(steps)


## False only while `stage_reveal()` is still showing parts.
func is_revealed() -> bool:
	return _revealed


func _reveal(steps: Array[Node3D]) -> void:
	await RenderingServer.frame_post_draw
	for node in steps:
		if not is_inside_tree():
			return
		if is_instance_valid(node):
			node.visible = true
		await RenderingServer.frame_post_draw
	_revealed = true
	reveal_finished.emit()


func markers() -> Node3D:
	return get_node_or_null(^"Markers") as Node3D


func squad_starts() -> Array[Marker3D]:
	return _markers(&"SquadStart_")


func teleporter_sites() -> Array[Marker3D]:
	return _markers(&"TeleporterSite_")


## `kind` filters by meta "kind" (small/large); empty returns all.
func chest_spots(kind: StringName = &"") -> Array[Marker3D]:
	return _markers(&"ChestSpot_", kind)


## `kind` filters by meta "kind" (chance/combat); empty returns all.
func shrine_spots(kind: StringName = &"") -> Array[Marker3D]:
	return _markers(&"ShrineSpot_", kind)


func supply_spots() -> Array[Marker3D]:
	return _markers(&"SupplySpot_")


func spawn_zones() -> Array[Marker3D]:
	return _markers(&"SpawnZone_")


## Height below which a fallen hero is returned to the map (SQ-RUN owns the return).
func kill_y() -> float:
	var marker: Node = get_node_or_null(^"Markers/KillZ")
	if marker == null:
		return -30.0
	return float(marker.get_meta(&"kill_y", -30.0))


func start_transform(index: int) -> Transform3D:
	var starts: Array[Marker3D] = squad_starts()
	if starts.is_empty():
		return global_transform
	return starts[clampi(index, 0, starts.size() - 1)].global_transform


func navigation_region(boss: bool = false) -> NavigationRegion3D:
	return get_node_or_null(^"NavigationRegionBoss" if boss else ^"NavigationRegion3D") as NavigationRegion3D


func _markers(prefix: StringName, kind: StringName = &"") -> Array[Marker3D]:
	var found: Array[Marker3D] = []
	var root: Node = markers()
	if root == null:
		return found
	for child in root.get_children():
		if child is Marker3D and String(child.name).begins_with(prefix):
			if kind == &"" or StringName(str(child.get_meta(&"kind", ""))) == kind:
				found.append(child as Marker3D)
	found.sort_custom(func(a: Marker3D, b: Marker3D) -> bool:
		return String(a.name).naturalnocasecmp_to(String(b.name)) < 0)
	return found
