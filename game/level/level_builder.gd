class_name LevelBuilder
extends RefCounted
## Builds a level scene from a character map (game/levels/<id>.txt, legend in the file header).
## Only the `Generated` child of the level root is rewritten; other nodes under the root (lighting,
## creator additions) are preserved. Run through game/level/build_level_cli.gd.
## Door and secret scenes are configured through set() so this file never names classes that
## depend on autoloads (the CLI entry compiles before autoloads exist).
##
## Grid: 1 cell = 3 m, storey 3.6 m. Cell (col,row) centre = (col*3+1.5, 0, row*3+1.5); row 0 is
## north (-Z). Wall modules have their origin at the bottom centre of the front face, front facing -Z.

const CELL := 3.0
const STOREY := 3.6
const SOLID := "#=W"
const DOORS := "DRB"
const SECRET := "S"
## Decoration symbols: wall-mounted neon signs, office desks, server parts, like statue, lamps.
const DECOR := "kcnox"
## Symbols that only mark structure; everything else walkable gets an anchor marker.
const STRUCTURE := "#=WDRBS."
const DIRS: Array[Vector2i] = [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]

var rows: PackedStringArray
var width: int = 0
var height: int = 0
var modules: ModuleSet
var report: Dictionary = {}
var _root: Node3D
var _wall_count: int = 0
var _decor_seen: Dictionary = {}


## Parse map rows: comment lines start with "# " and blank lines are skipped.
func parse(text: String) -> bool:
	rows = PackedStringArray()
	for line in text.split("\n"):
		var row := line.strip_edges(false, true)
		if row.is_empty() or row.begins_with("# ") or row == "#":
			continue
		rows.append(row)
	height = rows.size()
	width = 0
	for row in rows:
		width = maxi(width, row.length())
	return height > 0 and width > 0


func cell(col: int, row: int) -> String:
	if row < 0 or row >= height or col < 0 or col >= rows[row].length():
		return "#"
	return rows[row][col]


func is_solid(col: int, row: int) -> bool:
	return SOLID.contains(cell(col, row))


## Cells a body can stand in once doors and secrets are open.
func is_open_cell(col: int, row: int) -> bool:
	return not is_solid(col, row)


static func center(col: int, row: int) -> Vector3:
	return Vector3(col * CELL + CELL * 0.5, 0.0, row * CELL + CELL * 0.5)


## Yaw (radians) that turns a module's -Z front toward world direction `dir` (grid step).
static func yaw_facing(dir: Vector2i) -> float:
	if dir == Vector2i(0, -1):
		return 0.0
	if dir == Vector2i(0, 1):
		return PI
	if dir == Vector2i(1, 0):
		return -PI * 0.5
	return PI * 0.5


## Rebuild `Generated` under `level_root` (already inside the scene tree).
func build(level_root: Node3D, module_set: ModuleSet) -> void:
	_root = level_root
	modules = module_set
	_wall_count = 0
	_decor_seen = {}
	var old := level_root.get_node_or_null("Generated")
	if old != null:
		level_root.remove_child(old)
		old.free()
	var gen := _group(level_root, "Generated")
	var nav_region := NavigationRegion3D.new()
	nav_region.name = "Navigation"
	gen.add_child(nav_region)
	nav_region.owner = _root
	var floors := _group(nav_region, "Floors")
	var walls := _group(nav_region, "Walls")
	var secrets := _group(nav_region, "Secrets")
	var ceilings := _group(gen, "Ceilings")
	var doors := _group(gen, "Doors")
	var lights := _group(gen, "Lights")
	var anchors := _group(gen, "Anchors")
	var actors := _group(gen, "Actors")
	var counts := {"floors": 0, "walls": 0, "doors": 0, "secrets": 0, "lights": 0, "anchors": 0, "actors": 0}
	var secret_index := 0
	for row in height:
		for col in width:
			var c := cell(col, row)
			if is_solid(col, row):
				counts.walls += _place_wall_faces(walls, col, row)
				continue
			_place(floors, modules.floor_tile, "Floor_%d_%d" % [col, row], center(col, row), 0.0)
			_place(ceilings, modules.ceiling_tile, "Ceil_%d_%d" % [col, row], center(col, row) + Vector3(0, STOREY, 0), 0.0)
			counts.floors += 1
			if DOORS.contains(c):
				_place_door(doors, col, row, c)
				counts.doors += 1
			elif SECRET.contains(c):
				_place_secret(secrets, col, row, secret_index)
				secret_index += 1
				counts.secrets += 1
			elif not STRUCTURE.contains(c):
				_place_anchor(anchors, actors, col, row, c, counts)
			if modules.ceiling_light != null and modules.light_spacing > 0 \
					and col % modules.light_spacing == modules.light_offset and row % modules.light_spacing == modules.light_offset \
					and not DOORS.contains(c) and not SECRET.contains(c):
				_place(lights, modules.ceiling_light, "Light_%d_%d" % [col, row], center(col, row) + Vector3(0, STOREY, 0), PI * 0.5 if (col + row) % 2 == 0 else 0.0)
				counts.lights += 1
	report = counts
	level_root.set(&"map_rows", rows)
	_bake_navigation(nav_region)


func _group(parent: Node, group_name: String) -> Node3D:
	var node := Node3D.new()
	node.name = group_name
	parent.add_child(node)
	node.owner = _root
	return node


func _place(parent: Node, scene: PackedScene, node_name: String, pos: Vector3, yaw: float) -> Node3D:
	if scene == null:
		return null
	var node := scene.instantiate() as Node3D
	node.name = node_name
	node.transform = Transform3D(Basis(Vector3.UP, yaw), pos)
	parent.add_child(node)
	node.owner = _root
	return node


func _place_wall_faces(parent: Node, col: int, row: int) -> int:
	var placed := 0
	var c := cell(col, row)
	for dir in DIRS:
		var n := Vector2i(col, row) + dir
		if is_solid(n.x, n.y):
			continue
		# Face sits on the shared edge, front toward the open neighbour.
		var edge := center(n.x, n.y) - Vector3(dir.x, 0, dir.y) * CELL * 0.5
		var scene := _wall_scene(c, col, row, dir)
		_place(parent, scene, "Wall_%d_%d_%d_%d" % [col, row, dir.x + 1, dir.y + 1], edge, yaw_facing(dir))
		placed += 1
	return placed


func _wall_scene(c: String, col: int, row: int, dir: Vector2i) -> PackedScene:
	if c == "W" and modules.wall_window != null:
		return modules.wall_window
	if c == "=" and modules.wall_crt != null:
		return modules.wall_crt
	_wall_count += 1
	# Deterministic variety: a stable hash of the face picks the alternate panel.
	if modules.wall_alt != null and modules.wall_alt_every > 0:
		var h: int = absi(col * 73856093 ^ row * 19349663 ^ (dir.x + 2) * 83492791 ^ (dir.y + 2) * 2654435)
		if h % modules.wall_alt_every == 0:
			return modules.wall_alt
	return modules.wall


## Door cells hold a two-sided frame across the cell middle and a sliding leaf in its slot.
func _place_door(parent: Node, col: int, row: int, c: String) -> void:
	# Passage runs between the two open neighbours; the frame spans the wall line across it.
	var passage_x := is_open_cell(col - 1, row) or is_open_cell(col + 1, row)
	var front_dir := Vector2i(1, 0) if passage_x else Vector2i(0, 1)
	var yaw := yaw_facing(-front_dir)
	var door := (load("res://game/level/Door.tscn") as PackedScene).instantiate() as Node3D
	door.name = "Door_%d_%d" % [col, row]
	door.transform = Transform3D(Basis(Vector3.UP, yaw), center(col, row))
	parent.add_child(door)
	door.owner = _root
	var frame := _place(door, modules.door_frame, "Frame", Vector3(0, 0, -0.3), 0.0)
	var leaf_scene: PackedScene = modules.door
	if c == "R":
		leaf_scene = modules.door_red
		door.set(&"required_key", &"red")
	elif c == "B":
		leaf_scene = modules.door_blue
		door.set(&"required_key", &"blue")
	_place(door, leaf_scene, "Leaf", Vector3.ZERO, 0.0)
	# Slide toward whichever side along the wall line is solid (both normally are).
	var local_x := Vector3(1, 0, 0).rotated(Vector3.UP, yaw)
	var side := Vector2i(roundi(local_x.x), roundi(local_x.z))
	door.set(&"slide_sign", 1.0 if is_solid(col + side.x, row + side.y) else -1.0)
	door.set_meta(&"cell", Vector2i(col, row))
	if frame == null:
		push_warning("LevelBuilder: no door frame module")


## Secret cells look like wall from every open side; the faces slide along the wall line into a
## solid neighbour when found.
func _place_secret(parent: Node, col: int, row: int, index: int) -> void:
	var secret := (load("res://game/level/SecretWall.tscn") as PackedScene).instantiate() as Node3D
	secret.name = "Secret_%d_%d" % [col, row]
	secret.position = center(col, row)
	secret.set(&"secret_index", index)
	parent.add_child(secret)
	secret.owner = _root
	var open_dirs: Array[Vector2i] = []
	for dir in DIRS:
		if is_open_cell(col + dir.x, row + dir.y):
			open_dirs.append(dir)
			var edge := Vector3(dir.x, 0, dir.y) * CELL * 0.5
			_place(secret, modules.secret_wall, "Face_%d_%d" % [dir.x + 1, dir.y + 1], edge, yaw_facing(dir))
	# Slide perpendicular to the passage, toward a solid neighbour.
	var slide := Vector2i(1, 0)
	if not open_dirs.is_empty():
		var across := Vector2i(open_dirs[0].y, open_dirs[0].x)
		slide = across if is_solid(col + across.x, row + across.y) else -across
	secret.set(&"slide_offset", Vector3(slide.x, 0, slide.y) * (CELL + 0.2))
	secret.set_meta(&"cell", Vector2i(col, row))


func _place_anchor(anchors: Node, actors: Node, col: int, row: int, c: String, counts: Dictionary) -> void:
	var marker := Marker3D.new()
	marker.name = ("PlayerSpawn" if c == "P" else "%s_%d_%d" % [_symbol_name(c), col, row])
	marker.position = center(col, row)
	if c == "P":
		# The legend says the spawn faces north, but the start room's north side is a wall right
		# in front of the player; face the nearest door (the first objective) instead.
		marker.rotation.y = _yaw_to_nearest_door(col, row)
	marker.set_meta(&"symbol", c)
	marker.set_meta(&"cell", Vector2i(col, row))
	anchors.add_child(marker)
	marker.owner = _root
	counts.anchors += 1
	if DECOR.contains(c):
		_place_decor(actors, col, row, c, counts)
		return
	var scene: PackedScene = modules.actor_scene(c)
	if c == "L":
		scene = modules.flicker_light if modules.flicker_light != null else modules.ceiling_light
		if scene != null:
			var lamp := _place(actors, scene, "%s_%d_%d" % [_symbol_name(c), col, row], center(col, row) + Vector3(0, STOREY, 0), 0.0)
			lamp.set_meta(&"symbol", c)
			counts.actors += 1
		return
	if scene != null:
		var yaw := 0.0
		if c == "E":
			# The elevator's back is against the nearest wall and its open front faces the room.
			var open_dir := _nearest_open_dir(col, row)
			yaw = yaw_facing(open_dir)
		var actor := _place(actors, scene, "%s_%d_%d" % [_symbol_name(c), col, row], center(col, row), yaw)
		actor.set_meta(&"symbol", c)
		counts.actors += 1


## Place a decoration against the nearest wall (or on the ceiling for 'c'). All wall pieces sit
## at the cell edge facing the room, so they leave the centre lane and door cells clear.
func _place_decor(parent: Node, col: int, row: int, c: String, counts: Dictionary) -> void:
	var scene: PackedScene = modules.actor_scene(c)
	if scene == null:
		return
	var wall_dir := _nearest_wall_dir(col, row)
	var pos := center(col, row)
	var yaw := yaw_facing(-wall_dir)
	match c:
		"c":
			pos += Vector3(0, STOREY, 0)
			yaw = 0.0
		"n":
			pos += Vector3(wall_dir.x, 0, wall_dir.y) * (CELL * 0.5) + Vector3(0, 2.05, 0)
		"k":
			pos += Vector3(wall_dir.x, 0, wall_dir.y) * 0.95
		"o", "x":
			pos += Vector3(wall_dir.x, 0, wall_dir.y) * 0.95
	var node_name := "%s_%d_%d" % [_symbol_name(c), col, row]
	var decor := _place(parent, scene, node_name, pos, yaw)
	if decor == null:
		return
	decor.set_meta(&"symbol", c)
	decor.set_meta(&"wall_dir", Vector2i(wall_dir.x, wall_dir.y))
	decor.set_meta(&"cell", Vector2i(col, row))
	_apply_decor_variant(decor, c, col, row)
	counts.actors += 1


func _apply_decor_variant(decor: Node3D, c: String, col: int, row: int) -> void:
	match c:
		"n":
			var order: int = int(_decor_seen.get(&"n", 0))
			_decor_seen[&"n"] = order + 1
			var variant := order % 3
			decor.set(&"variant", variant)
			if decor.has_method(&"apply_variant"):
				decor.call(&"apply_variant")
		"x":
			var variant := absi(col * 31 + row * 17) % 3
			decor.set(&"variant", variant)
			if decor.has_method(&"apply_variant"):
				decor.call(&"apply_variant")


## Adjacent solid cell direction, or the dominant axis toward the nearest solid cell.
func _nearest_wall_dir(col: int, row: int) -> Vector2i:
	for dir in DIRS:
		if is_solid(col + dir.x, row + dir.y):
			return dir
	var best := Vector2i(0, -1)
	var best_dist := INF
	for r in height:
		for cc in width:
			if not is_solid(cc, r):
				continue
			var d := Vector2(cc - col, r - row)
			var dist := d.length()
			if dist < best_dist and dist > 0.0:
				best_dist = dist
				if absf(d.x) >= absf(d.y):
					best = Vector2i(signi(roundi(d.x)), 0)
				else:
					best = Vector2i(0, signi(roundi(d.y)))
	return best


## Direction from this cell toward an adjacent open (walkable) cell, used to face the exit.
func _nearest_open_dir(col: int, row: int) -> Vector2i:
	for dir in DIRS:
		if is_open_cell(col + dir.x, row + dir.y):
			return dir
	return Vector2i(0, -1)


## Node-name-safe label for a map symbol ("$" and digits are not great node names).
static func _symbol_name(c: String) -> String:
	match c:
		"$":
			return "Treasure"
		"1":
			return "Scroller"
		"2":
			return "KeyboardWarrior"
		"3":
			return "Colossus"
		"P":
			return "PlayerSpawn"
		"E":
			return "Exit"
		"r":
			return "KeyRed"
		"b":
			return "KeyBlue"
		"h":
			return "Health"
		"a":
			return "Ammo"
		"X":
			return "PowerBox"
		"n":
			return "DecorNeon"
		"o":
			return "DecorOffice"
		"x":
			return "DecorRack"
		"k":
			return "DecorSign"
		"c":
			return "DecorLamp"
		"L":
			return "DecorFlicker"
		"g":
			return "WeaponGlock"
		"s":
			return "WeaponShotgun"
		"f":
			return "WeaponRifle"
	return "Anchor%s" % c.unicode_at(0)


## Yaw that points a node's -Z at the closest door cell (straight-line); 0 (north) when none.
func _yaw_to_nearest_door(col: int, row: int) -> float:
	var best := Vector2.ZERO
	var best_dist := INF
	for r in height:
		for cc in width:
			if DOORS.contains(cell(cc, r)):
				var d := Vector2(cc - col, r - row)
				if d.length() < best_dist:
					best_dist = d.length()
					best = d
	if best_dist == INF:
		return 0.0
	return atan2(-best.x, -best.y)


func _bake_navigation(region: NavigationRegion3D) -> void:
	var nav := NavigationMesh.new()
	nav.agent_radius = 0.5
	nav.agent_height = 2.0
	nav.agent_max_climb = 0.25
	nav.cell_size = 0.25
	nav.cell_height = 0.25
	nav.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	nav.geometry_collision_mask = 1
	region.navigation_mesh = nav
	region.bake_navigation_mesh(false)
	report["nav_polygons"] = nav.get_polygon_count()
	report["nav_vertices"] = nav.get_vertices().size()
