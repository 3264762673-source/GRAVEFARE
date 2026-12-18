extends SceneTree
## Generate M2 "The Reliquary Vaults" (res://game/v2/reliquary/V2Reliquary.tscn) from
## game/v2/reliquary/v2_reliquary.txt (docs/design_v2.md §15.3).
##   engine-cli check run --project <game> --script <game>/game/v2/reliquary/build_v2_reliquary.gd --headless
## Same recipe as the V2 hall (build_v2_hall.gd): the classic LevelBuilder lays floor / vault /
## blind arcade walls / chandeliers, V2 doors and push walls (v2r_modules.tres) and bakes navigation;
## this script then swaps crypt-brick walls into the spokes and pebble pool floors into the water
## vault, cuts the sunken ossuary pit (0.6 m, ramps, altar-slab floor), raises the vault walkway
## (1.2 m, ramp), sets the iron grille that shows the red door from the spawn, dresses shelves,
## landmark and candles, rebakes navigation with all static set pieces, and places the gameplay
## nodes: keys, ambush closets, feeding packs, arena spawns, evac shaft, checkpoints, pickups and
## the Mission controller (reliquary_mission.gd). Rebuilt whole on each run; edit this script.
## A --script entry compiles before autoloads exist: game scripts are loaded with load().

const SCENE := "res://game/v2/reliquary/V2Reliquary.tscn"
const MAP := "res://game/v2/reliquary/v2_reliquary.txt"
const THEME := "res://game/v2/reliquary/v2r_theme.tres"
const CELL := 3.0
const BRICK_WALL := "res://game/v2/reliquary/modules/V2RWallBrick.tscn"
const POOL_FLOOR := "res://game/v2/reliquary/modules/V2RPoolFloor.tscn"
const SHELF := "res://game/v2/reliquary/modules/V2RBookshelf.tscn"
const CANDLES := "res://game/v2/level/modules/V2CandleCluster.tscn"
const CANDELABRUM := "res://game/v2/level/modules/V2Candelabrum.tscn"
const CLOSET := "res://game/level/ClosetTrigger.tscn"
const XENO := "res://game/v2/enemies/Xeno.tscn"
const SHARD := "res://game/v2/reliquary/V2RArmorShard.tscn"
const AMMO := "res://game/level/PickupAmmo9.tscn"
const HEALTH := "res://game/level/PickupHealth.tscn"
const M_TRIM := "res://assets/v2_hall/materials/v2_stone_trim.tres"
const M_DAIS := "res://assets/v2_hall/materials/v2_dais_stone.tres"
const M_IRON := "res://assets/v2_hall/materials/v2_iron.tres"
const M_CRIMSON := "res://assets/v2_hall/materials/v2_iron_crimson.tres"
const M_WATER := "res://assets/v2_reliquary/materials/v2r_crypt_water.tres"
## Sunken ossuary pit: cells 12..14 x 12..14 (x/z 36..45), floor 0.6 m down.
const PIT_MIN := 36.0
const PIT_MAX := 45.0
const PIT_DEPTH := 0.6
## Water-vault walkway on column 2 (x 6..9), rows 9..14 (z 27..45), ramp down to z 51.
const WALK_TOP := 1.2
## Weapon pads (this level's subset): hub, cellar, walkway, two secrets.
const PADS: Array = [
	["mp133", "res://game/level/WeaponPickupShotgun.tscn", Vector3(31.5, 0, 46.5)],
	["chaingun", "res://game/level/WeaponPickupChaingun.tscn", Vector3(76.0, 0, 37.0)],
	["dbs", "res://game/level/WeaponPickupDbs.tscn", Vector3(7.5, WALK_TOP, 40.5)],
	["plasma", "res://game/level/WeaponPickupPlasma.tscn", Vector3(12.0, 0, 19.5)],
	["rocket", "res://game/level/WeaponPickupRocket.tscn", Vector3(72.0, 0, 16.5)],
]


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var level: Node3D = (load("res://game/level/level.gd") as Script).new() as Node3D
	level.name = "V2Reliquary"
	level.set(&"level_id", &"v2_reliquary")
	level.set(&"chapter", 4)
	level.set(&"display_name", "Reliquary")
	level.set(&"par_time", 600.0)
	level.set(&"next_level_path", "")
	var theme: Resource = load(THEME)
	level.set(&"chapter_theme", theme)
	_add_environment(level, theme)
	root.add_child(level)
	var props := _node(level, "Props", level)
	var builder: Object = load("res://game/level/level_builder.gd").new()
	if not builder.parse(FileAccess.get_file_as_string(MAP)):
		_finish(false, { "reason": "map empty" })
		return
	builder.build(level, theme.get("modules"))
	# The spawn faces north through the grille at the red door (Romero: see the red door first).
	(level.get_node("Generated/Anchors/PlayerSpawn") as Node3D).rotation.y = 0.0
	_swap_walls(level)
	_swap_floors(level)
	_build_pit(props, level)
	_build_walkway(props, level)
	_build_grille(props, level)
	_build_stairs(props, level)
	_place_shelves(props, level)
	_move_props_into_nav(level)
	_apply_lamps(level, theme)
	_place_water(level)
	_place_gameplay(level)
	_place_encounters(level)
	_place_pickups(level)
	_place_candles(level)
	_place_lighting(level)
	_place_key_lights(level)
	_place_door_strips(level)
	_fade_lights(level)
	_place_load_stager(level)
	var v2_text_nodes := _set_v2_text_style(level)
	var packed := PackedScene.new()
	var err := packed.pack(level)
	root.remove_child(level)
	level.free()
	if err != OK:
		_finish(false, { "reason": "pack failed %d" % err })
		return
	err = ResourceSaver.save(packed, SCENE)
	var report: Dictionary = builder.get("report")
	var data: Dictionary = report.duplicate()
	data["scene"] = SCENE
	data["v2_text_nodes"] = v2_text_nodes
	_finish(err == OK and int(data.get("nav_polygons", 0)) > 0, data)


func _node(parent: Node, node_name: String, owner_node: Node) -> Node3D:
	var n := Node3D.new()
	n.name = node_name
	parent.add_child(n)
	n.owner = owner_node
	return n


func _add(parent: Node, node: Node, owner_node: Node) -> Node:
	parent.add_child(node)
	node.owner = owner_node
	return node


func _instance(
		parent: Node,
		path: String,
		node_name: String,
		pos: Vector3,
		yaw: float,
		owner_node: Node
) -> Node3D:
	var node := (load(path) as PackedScene).instantiate() as Node3D
	node.name = node_name
	node.transform = Transform3D(Basis(Vector3.UP, yaw), pos)
	parent.add_child(node)
	node.owner = owner_node
	return node


func _marker(
		parent: Node,
		node_name: String,
		pos: Vector3,
		owner_node: Node,
		yaw: float = 0.0
) -> Marker3D:
	var m := Marker3D.new()
	m.name = node_name
	m.position = pos
	m.rotation.y = yaw
	_add(parent, m, owner_node)
	return m


static func center(col: int, row: int) -> Vector3:
	return Vector3(col * CELL + CELL * 0.5, 0.0, row * CELL + CELL * 0.5)


## Textured box with optional static collision (layer 1, baked into navigation when under Props).
func _box(
		parent: Node,
		node_name: String,
		size: Vector3,
		xform: Transform3D,
		mat_path: String,
		group: StringName,
		collide: bool,
		owner_node: Node
) -> MeshInstance3D:
	var mesh := MeshInstance3D.new()
	mesh.name = node_name
	var box := BoxMesh.new()
	box.size = size
	mesh.mesh = box
	mesh.material_override = load(mat_path)
	mesh.transform = xform
	_add(parent, mesh, owner_node)
	if group != &"":
		mesh.add_to_group(group, true)
	if collide:
		var body := StaticBody3D.new()
		body.name = "Collision"
		body.collision_mask = 0
		_add(mesh, body, owner_node)
		var shape := CollisionShape3D.new()
		shape.name = "Shape"
		var bs := BoxShape3D.new()
		bs.size = size
		shape.shape = bs
		_add(body, shape, owner_node)
	return mesh


## Ramp whose top surface runs `run` metres horizontally and drops `rise` metres in the direction
## given by `descend_yaw` (0 = toward +Z). `top_center` is the centre of the sloped top surface.
func _ramp(
		parent: Node,
		node_name: String,
		width: float,
		run: float,
		rise: float,
		top_center: Vector3,
		descend_yaw: float,
		mat_path: String,
		owner_node: Node
) -> void:
	var thickness := 0.3
	var length := sqrt(run * run + rise * rise)
	var basis := Basis(Vector3.UP, descend_yaw) * Basis(Vector3.RIGHT, atan2(rise, run))
	var origin := top_center - basis.y * thickness * 0.5
	_box(
			parent,
			node_name,
			Vector3(width, thickness, length),
			Transform3D(basis, origin),
			mat_path,
			&"scene_ground",
			true,
			owner_node
	)


# ---------- Structure swaps ----------

## Spoke walls (book cellar east, water vault west) become soot-dark crypt brick; the hub, the
## vestibule and the seal arena keep the hall's blind Gothic arcade.
func _swap_walls(level: Node3D) -> void:
	var walls := level.get_node("Generated/Navigation/Walls")
	for old in walls.get_children():
		var parts := String(old.name).split("_")
		if parts.size() != 5:
			continue
		var open := Vector2i(int(parts[1]) + int(parts[3]) - 1, int(parts[2]) + int(parts[4]) - 1)
		var spoke := (
				(open.x >= 18 and open.y >= 5 and open.y <= 17)
				or (open.x <= 7 and open.y >= 5 and open.y <= 17)
		)
		if not spoke:
			continue
		_replace(walls, old as Node3D, BRICK_WALL, level)


## Water-vault floor (cols 3..7, rows 9..17) becomes the pebble pool bed; the pit cells lose their
## flagstone tiles (the pit geometry replaces them).
func _swap_floors(level: Node3D) -> void:
	var floors := level.get_node("Generated/Navigation/Floors")
	for old in floors.get_children():
		var parts := String(old.name).split("_")
		var col := int(parts[1])
		var row := int(parts[2])
		if col >= 12 and col <= 14 and row >= 12 and row <= 14:
			floors.remove_child(old)
			old.free()
		elif col >= 3 and col <= 7 and row >= 9 and row <= 17:
			_replace(floors, old as Node3D, POOL_FLOOR, level)


func _replace(parent: Node, old: Node3D, path: String, level: Node3D) -> void:
	var xform := old.transform
	var index := old.get_index()
	var node_name := old.name
	parent.remove_child(old)
	old.free()
	var node := (load(path) as PackedScene).instantiate() as Node3D
	node.name = node_name
	node.transform = xform
	parent.add_child(node)
	parent.move_child(node, index)
	node.owner = level


# ---------- Static set pieces (baked into navigation) ----------

## Sunken ossuary pit: altar-slab floor 0.6 m down (a height change with a material change), a
## dressed-stone rim with four ramps in the middle of each side, the sarcophagus landmark on a
## plinth, and four unlit iron candle-trees on the rim corners (off the spawn sight line).
func _build_pit(props: Node, level: Node3D) -> void:
	var pit := _node(props, "Pit", level)
	var mid := (PIT_MIN + PIT_MAX) * 0.5
	var span := PIT_MAX - PIT_MIN
	_box(
			pit,
			"PitFloor",
			Vector3(span, 0.1, span),
			Transform3D(Basis(), Vector3(mid, -PIT_DEPTH - 0.05, mid)),
			M_DAIS,
			&"scene_ground",
			true,
			level
	)
	var rim := 1.5
	var y := -PIT_DEPTH * 0.5
	var ledge := Vector3(3.0, PIT_DEPTH, rim)
	var index := 0
	for z in [PIT_MIN + rim * 0.5, PIT_MAX - rim * 0.5]:
		for x in [PIT_MIN + 1.5, PIT_MAX - 1.5]:
			_box(
					pit,
					"Rim_%d" % index,
					ledge,
					Transform3D(Basis(), Vector3(x, y, z)),
					M_TRIM,
					&"scene_ground",
					true,
					level
			)
			index += 1
	for x in [PIT_MIN + rim * 0.5, PIT_MAX - rim * 0.5]:
		for z in [PIT_MIN + rim + 0.75, PIT_MAX - rim - 0.75]:
			_box(
					pit,
					"Rim_%d" % index,
					Vector3(rim, PIT_DEPTH, 1.5),
					Transform3D(Basis(), Vector3(x, y, z)),
					M_TRIM,
					&"scene_ground",
					true,
					level
			)
			index += 1
	_ramp(
			pit,
			"RampN",
			3.0,
			rim,
			PIT_DEPTH,
			Vector3(mid, y, PIT_MIN + rim * 0.5),
			0.0,
			M_TRIM,
			level
	)
	_ramp(
			pit,
			"RampS",
			3.0,
			rim,
			PIT_DEPTH,
			Vector3(mid, y, PIT_MAX - rim * 0.5),
			PI,
			M_TRIM,
			level
	)
	_ramp(
			pit,
			"RampW",
			3.0,
			rim,
			PIT_DEPTH,
			Vector3(PIT_MIN + rim * 0.5, y, mid),
			PI * 0.5,
			M_TRIM,
			level
	)
	_ramp(
			pit,
			"RampE",
			3.0,
			rim,
			PIT_DEPTH,
			Vector3(PIT_MAX - rim * 0.5, y, mid),
			-PI * 0.5,
			M_TRIM,
			level
	)
	# Landmark: sarcophagus on a plinth (low, so the spawn still sees the red door over it).
	var landmark := _node(pit, "Landmark", level)
	landmark.position = Vector3(mid, -PIT_DEPTH, mid)
	_box(
			landmark,
			"Plinth",
			Vector3(3.4, 0.3, 2.0),
			Transform3D(Basis(), Vector3(0, 0.15, 0)),
			M_TRIM,
			&"scene_surface",
			true,
			level
	)
	_box(
			landmark,
			"Coffin",
			Vector3(2.4, 0.7, 1.1),
			Transform3D(Basis(), Vector3(0, 0.65, 0)),
			M_DAIS,
			&"scene_surface",
			true,
			level
	)
	_box(
			landmark,
			"Lid",
			Vector3(2.6, 0.12, 1.3),
			Transform3D(Basis(), Vector3(0, 1.06, 0)),
			M_TRIM,
			&"",
			false,
			level
	)
	_box(
			landmark,
			"Band",
			Vector3(2.44, 0.1, 1.14),
			Transform3D(Basis(), Vector3(0, 0.82, 0)),
			M_CRIMSON,
			&"",
			false,
			level
	)
	for corner in [
		Vector3(PIT_MIN + 0.75, 0, PIT_MIN + 0.75),
		Vector3(PIT_MAX - 0.75, 0, PIT_MIN + 0.75),
		Vector3(PIT_MIN + 0.75, 0, PIT_MAX - 0.75),
		Vector3(PIT_MAX - 0.75, 0, PIT_MAX - 0.75),
	]:
		var tree := _instance(
				pit,
				CANDELABRUM,
				"CandleTree_%d" % index,
				corner,
				float(index),
				level
		)
		tree.scale = Vector3(1.4, 1.4, 1.4)
		index += 1


## Raised walkway along the vault's west wall (col 2, z 27..45) with a ramp at its south end and an
## iron rail on its open edge. The red key waits at its north end.
func _build_walkway(props: Node, level: Node3D) -> void:
	var walk := _node(props, "Walkway", level)
	_box(
			walk,
			"Deck",
			Vector3(3.0, WALK_TOP, 18.0),
			Transform3D(Basis(), Vector3(7.5, WALK_TOP * 0.5, 36.0)),
			M_DAIS,
			&"scene_ground",
			true,
			level
	)
	_ramp(walk, "Ramp", 3.0, 6.0, WALK_TOP, Vector3(7.5, WALK_TOP * 0.5, 48.0), 0.0, M_TRIM, level)
	_box(
			walk,
			"Rail",
			Vector3(0.12, 0.1, 18.0),
			Transform3D(Basis(), Vector3(8.9, WALK_TOP + 1.0, 36.0)),
			M_IRON,
			&"",
			false,
			level
	)
	_box(
			walk,
			"RailGuard",
			Vector3(0.1, 1.0, 18.0),
			Transform3D(Basis(), Vector3(8.9, WALK_TOP + 0.5, 36.0)),
			M_IRON,
			&"",
			true,
			level
	)
	(walk.get_node("RailGuard") as MeshInstance3D).visible = false
	for i in 7:
		_box(
				walk,
				"Post_%d" % i,
				Vector3(0.1, 1.0, 0.1),
				Transform3D(Basis(), Vector3(8.9, WALK_TOP + 0.5, 27.3 + float(i) * 2.9)),
				M_IRON,
				&"",
				false,
				level
		)


## Iron grille across row 18 (x 36..45 at the hub's south edge): the spawn sees the hub and the red
## door through it, bodies cannot pass. Its collider is in group `see_through` (sight-line checks).
func _build_grille(props: Node, level: Node3D) -> void:
	var grille := _node(props, "Grille", level)
	var z := 54.15
	for i in 30:
		_box(
				grille,
				"Bar_%d" % i,
				Vector3(0.07, 3.6, 0.07),
				Transform3D(Basis(), Vector3(36.15 + float(i) * 0.3, 1.8, z)),
				M_IRON,
				&"",
				false,
				level
		)
	for y in [0.3, 1.9, 3.3]:
		_box(
				grille,
				"Rail_%d" % int(y * 10.0),
				Vector3(9.0, 0.1, 0.12),
				Transform3D(Basis(), Vector3(40.5, y, z)),
				M_IRON,
				&"",
				false,
				level
		)
	var body := StaticBody3D.new()
	body.name = "Collision"
	body.collision_mask = 0
	_add(grille, body, level)
	body.add_to_group(&"see_through", true)
	var shape := CollisionShape3D.new()
	shape.name = "Shape"
	var bs := BoxShape3D.new()
	bs.size = Vector3(9.0, 3.6, 0.14)
	shape.shape = bs
	shape.position = Vector3(40.5, 1.8, z)
	_add(body, shape, level)


## The stair the marine came down (south of the spawn), rising into the vault.
func _build_stairs(props: Node, level: Node3D) -> void:
	var stairs := _node(props, "EntryStairs", level)
	for i in 6:
		var h := 0.35 * float(i + 1)
		_box(
				stairs,
				"Step_%d" % i,
				Vector3(3.0, h, 0.8),
				Transform3D(Basis(), Vector3(40.5, h * 0.5, 67.6 + 0.8 * float(i))),
				M_TRIM,
				&"scene_ground",
				true,
				level
		)


## Book-cellar shelves (corridor and arena walls) and the blue-key altar.
func _place_shelves(props: Node, level: Node3D) -> void:
	var shelves := _node(props, "Shelves", level)
	var spots: Array = [
		[Vector3(58.5, 0, 39.3), 0.0],
		[Vector3(64.5, 0, 45.3), 0.0],
		[Vector3(63.0, 0, 47.7), PI],
		[Vector3(64.5, 0, 24.3), 0.0],
		[Vector3(67.5, 0, 24.3), 0.0],
		[Vector3(76.5, 0, 24.3), 0.0],
		[Vector3(64.5, 0, 38.7), PI],
		[Vector3(67.5, 0, 38.7), PI],
		[Vector3(76.5, 0, 38.7), PI],
		[Vector3(77.7, 0, 28.5), -PI * 0.5],
		[Vector3(77.7, 0, 34.5), -PI * 0.5],
		[Vector3(63.3, 0, 27.0), PI * 0.5],
		[Vector3(63.3, 0, 36.0), PI * 0.5],
	]
	for i in spots.size():
		_instance(shelves, SHELF, "Shelf_%d" % i, spots[i][0], spots[i][1], level)
	var altar := _node(props, "Altar", level)
	altar.position = Vector3(70.5, 0, 26.0)
	_box(
			altar,
			"Base",
			Vector3(2.0, 0.9, 0.9),
			Transform3D(Basis(), Vector3(0, 0.45, 0)),
			M_DAIS,
			&"scene_surface",
			true,
			level
	)
	_box(
			altar,
			"Top",
			Vector3(2.2, 0.1, 1.0),
			Transform3D(Basis(), Vector3(0, 0.95, 0)),
			M_TRIM,
			&"",
			false,
			level
	)


func _move_props_into_nav(level: Node3D) -> void:
	var region := level.get_node("Generated/Navigation") as NavigationRegion3D
	var props := level.get_node("Props")
	level.remove_child(props)
	region.add_child(props)
	_reown(props, level)
	# Push walls stay out of the bake (like doors, which live outside the region): once a secret
	# slides open, its reward room is already on the navmesh, and the marine's paths stay valid.
	# Their collision layer is lifted for the bake only (reparenting would drop the builder-owned
	# Face children of the SecretWall instances).
	var blocks := region.get_node("Secrets").find_children("Block", "AnimatableBody3D", true, false)
	for block in blocks:
		(block as CollisionObject3D).collision_layer = 0
	region.bake_navigation_mesh(false)
	for block in blocks:
		(block as CollisionObject3D).collision_layer = 1


func _reown(node: Node, owner_node: Node) -> void:
	node.owner = owner_node
	if not node.scene_file_path.is_empty():
		return
	for child in node.get_children():
		_reown(child, owner_node)


## Shallow water sheet over the vault pool (separate transparent surface, no collision).
func _place_water(level: Node3D) -> void:
	var water := MeshInstance3D.new()
	water.name = "VaultWater"
	var plane := PlaneMesh.new()
	plane.size = Vector2(15.0, 27.0)
	water.mesh = plane
	water.material_override = load(M_WATER)
	water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	water.position = Vector3(16.5, 0.1, 40.5)
	_add(level, water, level)
	water.add_to_group(&"scene_surface_exempt", true)


# ---------- Gameplay nodes ----------


func _place_gameplay(level: Node3D) -> void:
	var keys := _node(level, "KeySpots", level)
	_marker(keys, "KeySpot_blue", Vector3(70.5, 0, 28.0), level)
	_marker(keys, "KeySpot_red", Vector3(7.5, WALK_TOP, 28.5), level)
	_instance(keys, "res://game/level/KeyBlue.tscn", "Key_blue", Vector3(70.5, 0, 28.0), 0.0, level)
	_instance(
			keys,
			"res://game/level/KeyRed.tscn",
			"Key_red",
			Vector3(7.5, WALK_TOP, 28.5),
			0.0,
			level
	)
	var checkpoints := _node(level, "Checkpoints", level)
	_marker(checkpoints, "Checkpoint_blue", Vector3(70.5, 0, 33.0), level, PI * 0.5)
	_marker(checkpoints, "Checkpoint_red", Vector3(7.5, WALK_TOP, 31.5), level, PI)
	_marker(level, "ArenaCenter", Vector3(40.5, 0, 15.0), level)
	var spawns := _node(level, "ArenaSpawns", level)
	var points: Array[Vector3] = [
		Vector3(30.5, 0, 9.5),
		Vector3(50.5, 0, 9.5),
		Vector3(30.5, 0, 20.5),
		Vector3(50.5, 0, 20.5),
		Vector3(36.0, 0, 8.0),
		Vector3(45.0, 0, 8.0),
	]
	for i in points.size():
		_marker(spawns, "Spawn_%d" % i, points[i], level).add_to_group(&"v2r_arena_spawn", true)
	for i in 2:
		var brute := _marker(
				spawns,
				"Brute_%d" % i,
				Vector3(33.0 if i == 0 else 48.0, 0, 13.5),
				level
		)
		brute.add_to_group(&"v2_brute_spawn", true)
		brute.set_meta(&"boss", false)
	_instance(
			level,
			"res://game/v2/reliquary/V2REvac.tscn",
			"Evac",
			Vector3(40.5, 0, 4.5),
			0.0,
			level
	)
	_node(level, "Encounters", level)
	var mission := Node.new()
	mission.name = "Mission"
	mission.set_script(load("res://game/v2/reliquary/reliquary_mission.gd"))
	_add(level, mission, level)


## Feeding packs (spawned by the mission at these markers) and ambush closets.
func _place_encounters(level: Node3D) -> void:
	var enc := level.get_node("Encounters")
	var packs: Array = [
		["PackVestibule", Vector3(31.5, 0, 61.5), 2, 8.0, Vector2(0.8, 1.0)],
		["PackHub", Vector3(40.5, 0, 32.0), 5, 11.0, Vector2(2.5, 1.5)],
		["PackCorridor", Vector3(61.0, 0, 46.5), 3, 8.0, Vector2(1.5, 0.6)],
		["PackCellar", Vector3(72.0, 0, 31.0), 4, 9.0, Vector2(2.5, 2.0)],
		["PackVault", Vector3(16.5, 0, 36.0), 5, 11.0, Vector2(3.0, 3.0)],
		["PackWalkway", Vector3(7.5, WALK_TOP, 36.0), 2, 7.0, Vector2(0.3, 4.0)],
	]
	for p in packs:
		var m := _marker(enc, String(p[0]), p[1], level)
		m.add_to_group(&"v2r_pack", true)
		m.set_meta(&"count", p[2])
		m.set_meta(&"wake", p[3])
		m.set_meta(&"spread", p[4])
	var xeno: PackedScene = load(XENO)
	# 1. Taking the blue key: both shelf walls of the cellar open (design: key ambush).
	_closet(
			enc,
			"AmbushBlueKey",
			Vector3(70.5, 0, 31.5),
			1,
			&"blue",
			0.0,
			xeno,
			[
				Vector2(-6, -5),
				Vector2(-6, 5),
				Vector2(6, -2),
				Vector2(6, 3),
				Vector2(-5, 1),
				Vector2(5, 6),
			],
			level
	)
	# 2. Walking into the cellar arena from the corridor (walk-in trigger).
	_closet(
			enc,
			"AmbushCellarEntry",
			Vector3(70.5, 0, 36.5),
			4,
			&"",
			3.2,
			xeno,
			[Vector2(-5, -9), Vector2(4, -9), Vector2(-2, -10), Vector2(6, -7)],
			level
	)
	# 3. Taking the red key: the way back through the vault floods with xenos behind the blue door.
	_closet(
			enc,
			"AmbushRedKey",
			Vector3(15.0, 0, 49.5),
			1,
			&"red",
			0.0,
			xeno,
			[
				Vector2(-3, 0),
				Vector2(0, 3),
				Vector2(3, 0),
				Vector2(6, 3),
				Vector2(-1, -3),
				Vector2(4, -3),
			],
			level
	)
	# 4. Back in the hub with the red key: the first elite (armed by the mission on the red key).
	_closet(
			enc,
			"HubElite",
			Vector3(31.5, 0, 40.5),
			4,
			&"",
			4.0,
			xeno,
			[Vector2(9, -9), Vector2(14, -6), Vector2(14, 6), Vector2(5, 8), Vector2(5, -8)],
			level
	)


func _closet(
		parent: Node,
		node_name: String,
		pos: Vector3,
		kind: int,
		key: StringName,
		radius: float,
		scene: PackedScene,
		offsets: Array,
		level: Node3D
) -> void:
	var closet := _instance(parent, CLOSET, node_name, pos, 0.0, level)
	closet.set(&"trigger_kind", kind)
	closet.set(&"key_color", key)
	if radius > 0.0:
		closet.set(&"zone_radius", radius)
	var scenes: Array[PackedScene] = []
	var offs: Array[Vector2] = []
	for o in offsets:
		scenes.append(scene)
		offs.append(o as Vector2)
	closet.set(&"scenes", scenes)
	closet.set(&"offsets", offs)
	closet.set(&"stagger", 0.22)


## Doom resource points (ammo / health), secret rewards and weapon pads; outside the nav bake.
func _place_pickups(level: Node3D) -> void:
	var holder := _node(level, "Pickups", level)
	var items: Array = [
		[AMMO, Vector3(46.5, 0, 61.0)],
		[AMMO, Vector3(31.5, 0, 30.5)],
		[AMMO, Vector3(51.0, 0, 50.0)],
		[HEALTH, Vector3(49.5, 0, 30.5)],
		[AMMO, Vector3(76.0, 0, 26.0)],
		[AMMO, Vector3(21.0, 0, 52.0)],
		[HEALTH, Vector3(22.0, 0, 28.5)],
		[AMMO, Vector3(28.5, 0, 7.5)],
		[AMMO, Vector3(52.5, 0, 7.5)],
		[HEALTH, Vector3(52.5, 0, 22.5)],
		# Secret rewards: vestibule west (armour), vault north (plasma pad + ammo), cellar north
		# (rocket pad + ammo), hub south-east (armour + ammo).
		[SHARD, Vector3(22.5, 0, 61.5)],
		[AMMO, Vector3(25.0, 0, 61.5)],
		[AMMO, Vector3(13.5, 0, 22.5)],
		[AMMO, Vector3(74.5, 0, 19.0)],
		[SHARD, Vector3(58.5, 0, 52.5)],
		[AMMO, Vector3(61.5, 0, 52.5)],
	]
	for i in items.size():
		_instance(holder, String(items[i][0]), "Item_%d" % i, items[i][1], 0.0, level)
	for pad in PADS:
		_instance(holder, String(pad[1]), "Pickup_%s" % String(pad[0]), pad[2], 0.0, level)


# ---------- Lighting ----------

## Candle clusters: secret clues beside each push wall, pit rim, altar, walkway key and vestibule.
func _place_candles(level: Node3D) -> void:
	var decor := _node(level, "Decor", level)
	var spots: Array[Vector3] = [
		Vector3(30.7, 0, 62.6),
		Vector3(14.6, 0, 27.6),
		Vector3(73.5, 0, 24.7),
		Vector3(53.4, 0, 49.6),
		Vector3(68.6, 0, 25.0),
		Vector3(72.4, 0, 25.0),
		Vector3(6.6, WALK_TOP, 27.6),
		Vector3(34.6, 0, 59.6),
		Vector3(46.4, 0, 59.6),
	]
	for i in spots.size():
		_instance(decor, CANDLES, "Candles_%d" % i, spots[i], float(i) * 1.3, level)


func _place_lighting(level: Node3D) -> void:
	var lights := _node(level, "V2Lights", level)
	# [name, position, colour, energy, range]
	var warm := Color(1.0, 0.55, 0.22)
	var cold := Color(0.32, 0.5, 1.0)
	var red := Color(1.0, 0.18, 0.1)
	var spec: Array = [
		["VestibuleL", Vector3(34.5, 1.0, 60.5), warm, 1.5, 6.0],
		["VestibuleR", Vector3(46.5, 1.0, 60.5), warm, 1.5, 6.0],
		["RedDoor", Vector3(40.5, 2.8, 28.4), red, 4.0, 9.0],
		["RedDoorL", Vector3(36.6, 1.6, 28.6), red, 1.8, 5.0],
		["RedDoorR", Vector3(44.4, 1.6, 28.6), red, 1.8, 5.0],
		["Grille", Vector3(40.5, 2.4, 55.5), warm, 1.2, 5.0],
		["BlueDoor", Vector3(28.4, 2.6, 40.5), cold, 1.6, 5.5],
		["PitShaft", Vector3(40.5, 3.2, 40.5), cold, 1.3, 7.5],
		["PitNW", Vector3(36.8, 1.4, 36.8), warm, 1.2, 5.0],
		["PitNE", Vector3(44.2, 1.4, 36.8), warm, 1.2, 5.0],
		["PitSW", Vector3(36.8, 1.4, 44.2), warm, 1.2, 5.0],
		["PitSE", Vector3(44.2, 1.4, 44.2), warm, 1.2, 5.0],
		["Corridor", Vector3(61.5, 1.2, 46.5), warm, 1.3, 6.0],
		["Altar", Vector3(70.5, 1.4, 25.8), warm, 1.8, 6.0],
		["CellarSE", Vector3(75.0, 1.2, 36.0), warm, 1.3, 6.0],
		["CellarSW", Vector3(66.0, 1.2, 36.0), warm, 1.0, 5.0],
		["VaultLowN", Vector3(16.5, 0.5, 30.0), cold, 1.5, 8.0],
		["VaultLowS", Vector3(19.5, 0.5, 46.5), cold, 1.5, 8.0],
		["VaultLowW", Vector3(12.0, 0.5, 39.0), cold, 1.2, 7.0],
		["VaultKey", Vector3(7.5, 2.6, 29.0), warm, 1.5, 5.0],
		["ArenaNW", Vector3(31.5, 3.0, 10.5), red, 1.7, 8.0],
		["ArenaNE", Vector3(49.5, 3.0, 10.5), red, 1.7, 8.0],
		["ArenaSW", Vector3(31.5, 3.0, 20.5), red, 1.4, 7.0],
		["ArenaSE", Vector3(49.5, 3.0, 20.5), red, 1.4, 7.0],
		["SecretVestibule", Vector3(23.5, 1.2, 61.5), warm, 0.9, 4.0],
		["SecretVault", Vector3(12.5, 1.2, 20.5), cold, 0.9, 4.0],
		["SecretCellar", Vector3(73.0, 1.2, 17.0), warm, 0.9, 4.0],
		["SecretHub", Vector3(59.5, 1.2, 52.0), warm, 0.9, 4.0],
	]
	for s in spec:
		var omni := OmniLight3D.new()
		omni.name = String(s[0])
		omni.position = s[1]
		omni.light_color = s[2]
		omni.light_energy = float(s[3])
		omni.omni_range = float(s[4])
		omni.omni_attenuation = 1.3
		_add(lights, omni, level)


## D40-LIGHT readability: local key lights instead of a global lift. Spot lights on the red door
## (the spawn's sight line through the grille), the sarcophagus landmark and the vestibule floor;
## iron wall sconces with a flame plate around the hub walls (flanking the red door, along the
## west and east walls).
func _place_key_lights(level: Node3D) -> void:
	var keys := _node(level, "KeyLights", level)
	_spot(keys, "RedDoorSpot", Vector3(40.5, 3.3, 35.0), Vector3(40.5, 1.6, 27.2), Color(1.0, 0.5, 0.4), 6.0, 12.0, 28.0, level)
	_spot(keys, "SarcophagusSpot", Vector3(45.0, 3.3, 45.5), Vector3(40.5, -0.2, 40.5), Color(0.72, 0.82, 1.0), 6.0, 12.0, 30.0, level)
	_spot(keys, "VestibuleSpot", Vector3(40.5, 3.3, 62.0), Vector3(40.5, 0.0, 56.0), Color(1.0, 0.75, 0.5), 4.0, 11.0, 38.0, level)
	var sconces: Array = [
		[Vector3(34.5, 2.5, 27.25), 0.0],
		[Vector3(46.5, 2.5, 27.25), 0.0],
		[Vector3(27.25, 2.5, 33.0), PI * 0.5],
		[Vector3(27.25, 2.5, 48.0), PI * 0.5],
		[Vector3(53.75, 2.5, 37.5), -PI * 0.5],
		[Vector3(53.75, 2.5, 48.0), -PI * 0.5],
		[Vector3(34.5, 2.5, 53.75), PI],
		[Vector3(46.5, 2.5, 53.75), PI],
	]
	for i in sconces.size():
		_sconce(keys, "Sconce_%d" % i, sconces[i][0], float(sconces[i][1]), level)


## Landmark key light: an OmniLight placed 35 % of the way from the aim point back toward `from`
## (spot lights would add a Compatibility shader variant to every lit material on the cold first
## frame: measured 890 ms). `angle` only widens the range a little.
func _spot(parent: Node, node_name: String, from: Vector3, at: Vector3, color: Color, energy: float, spot_range: float, angle: float, owner_node: Node) -> void:
	var omni := OmniLight3D.new()
	omni.name = node_name
	omni.position = at.lerp(from, 0.35)
	omni.light_color = color
	omni.light_energy = energy * 0.55
	omni.omni_range = minf(spot_range * 0.6, 4.0 + angle * 0.12)
	omni.omni_attenuation = 0.9
	_add(parent, omni, owner_node)


## Wall sconce: iron bracket and back plate, an emissive flame plate and a warm OmniLight. `yaw`
## turns the local +Z (the side facing the room) toward the room.
func _sconce(parent: Node, node_name: String, pos: Vector3, yaw: float, owner_node: Node3D) -> void:
	var holder := _node(parent, node_name, owner_node)
	holder.position = pos
	holder.rotation.y = yaw
	_box(holder, "Plate", Vector3(0.5, 0.8, 0.08), Transform3D(), M_IRON, &"scene_surface", false, owner_node)
	_box(holder, "Arm", Vector3(0.1, 0.1, 0.4), Transform3D(Basis(), Vector3(0, -0.15, 0.2)), M_IRON, &"scene_surface", false, owner_node)
	_box(holder, "Cup", Vector3(0.3, 0.12, 0.3), Transform3D(Basis(), Vector3(0, -0.2, 0.42)), M_IRON, &"scene_surface", false, owner_node)
	var flame := MeshInstance3D.new()
	flame.name = "Flame"
	var quad := QuadMesh.new()
	quad.size = Vector2(0.28, 0.42)
	flame.mesh = quad
	flame.material_override = load("res://assets/v2_hall/materials/v2_flame.tres")
	flame.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	flame.position = Vector3(0, 0.07, 0.42)
	_add(holder, flame, owner_node)
	flame.add_to_group(&"scene_surface_exempt", true)
	var omni := OmniLight3D.new()
	omni.name = "Light"
	omni.position = Vector3(0, 0.2, 0.7)
	omni.light_color = Color(1.0, 0.58, 0.26)
	omni.light_energy = 2.0
	omni.omni_range = 7.0
	omni.omni_attenuation = 1.1
	_add(holder, omni, owner_node)


## Compatibility draws at most rendering/limits/opengl/max_renderable_lights (32) positional
## lights per view; this level has ~107, ~70-100 of them inside the review frusta, so near lights
## were dropped (D40-LIGHT measured centre grey 10-16). Every positional light owned by the level
## fades out with distance so only the nearby ones take slots; key spots fade farther.
func _fade_lights(level: Node3D) -> void:
	for node in level.find_children("*", "Light3D", true, false):
		var light := node as Light3D
		if light is DirectionalLight3D:
			continue
		# Lights inside instanced scenes (pickup glows, key beams, chandeliers): make the instance
		# chain editable so the fade is saved as an override in this scene.
		var chain := light.owner
		while chain != null and chain != level:
			level.set_editable_instance(chain, true)
			chain = chain.owner
		if chain != level:
			continue
		light.distance_fade_enabled = true
		light.distance_fade_begin = 16.0 if String(light.get_parent().name) == "KeyLights" else 11.0
		light.distance_fade_length = 4.0


## Load stager (the M3/M4 recipe, performance.md 加载实测): cold entry measured 700-885 ms in the
## first frame; pickups, weapon pads, keys and the dressing groups are revealed one per frame after
## the mission starts (visibility only; collisions and gameplay are unaffected).
func _place_load_stager(level: Node3D) -> void:
	var stager := Node.new()
	stager.name = "LoadStager"
	stager.set_script(load("res://game/v2/foundry/load_stager.gd"))
	var stages: Array[NodePath] = []
	for holder in ["Pickups", "KeySpots", "Decor", "KeyLights"]:
		var node := level.get_node_or_null(holder)
		if node == null:
			continue
		for child in node.get_children():
			if child is Node3D:
				stages.append(NodePath("%s/%s" % [holder, String(child.name)]))
	for path in ["Evac", "VaultWater", "DoorStrips"]:
		if level.get_node_or_null(path) != null:
			stages.append(NodePath(path))
	stager.set(&"stages", stages)
	_add(level, stager, level)


## Emissive warning strips around the locked doorways on their hub faces (red: seal arena, seen
## from the spawn through the grille; blue: water vault). Small unshaded trims (exempt group).
func _place_door_strips(level: Node3D) -> void:
	var holder := _node(level, "DoorStrips", level)
	var doors: Array = [["Red", Color(1.0, 0.1, 0.06), Vector3(40.5, 0, 27.04), 0.0], ["Blue", Color(0.2, 0.5, 1.0), Vector3(27.04, 0, 40.5), PI * 0.5]]
	for d in doors:
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = d[1]
		mat.emission_enabled = true
		mat.emission = d[1]
		mat.emission_energy_multiplier = 2.2
		var basis := Basis(Vector3.UP, float(d[3]))
		var base: Vector3 = d[2]
		var parts: Array = [[Vector3(-1.62, 1.7, 0), Vector3(0.12, 3.4, 0.06)], [Vector3(1.62, 1.7, 0), Vector3(0.12, 3.4, 0.06)], [Vector3(0, 3.42, 0), Vector3(3.36, 0.12, 0.06)]]
		for i in parts.size():
			var mesh := MeshInstance3D.new()
			mesh.name = "%s_%d" % [d[0], i]
			var box := BoxMesh.new()
			box.size = parts[i][1]
			mesh.mesh = box
			mesh.material_override = mat
			mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mesh.transform = Transform3D(basis, base + basis * (parts[i][0] as Vector3))
			_add(holder, mesh, level)
			mesh.add_to_group(&"scene_surface_exempt", true)


func _add_environment(level: Node3D, theme: Resource) -> void:
	var world_env := WorldEnvironment.new()
	world_env.name = "WorldEnvironment"
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = theme.get("background_color")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = theme.get("ambient_color")
	env.ambient_light_energy = float(theme.get("ambient_energy"))
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.glow_enabled = true
	env.glow_intensity = float(theme.get("glow_intensity"))
	env.glow_bloom = 0.05
	env.glow_hdr_threshold = float(theme.get("glow_hdr_threshold"))
	env.fog_enabled = true
	env.fog_light_color = Color(0.1, 0.12, 0.18)
	env.fog_density = 0.02
	world_env.environment = env
	level.add_child(world_env)
	world_env.owner = level


## Same lamp handling as build_v2_hall.gd: owned chapter glow lights, module glow hidden.
func _apply_lamps(level: Node, theme: Resource) -> void:
	var lights := level.get_node_or_null("Generated/Lights")
	if lights == null:
		return
	for lamp in lights.get_children():
		var glow := lamp.get_node_or_null("Glow") as OmniLight3D
		var light := OmniLight3D.new()
		light.name = "ChapterGlow"
		light.position = glow.position if glow != null else Vector3(0, -0.45, 0)
		light.light_color = theme.get("lamp_color")
		light.light_energy = float(theme.get("lamp_energy"))
		light.omni_range = float(theme.get("lamp_range"))
		light.omni_attenuation = 1.0
		lamp.add_child(light)
		light.owner = level
		if glow != null:
			level.set_editable_instance(lamp, true)
			glow.visible = false


func _finish(ok: bool, data: Dictionary) -> void:
	var out := OS.get_environment("CHECK_OUT")
	if not out.is_empty():
		var file := FileAccess.open(out.path_join("result.json"), FileAccess.WRITE)
		file.store_string(JSON.stringify({ "ok": ok, "data": data }))
		file.close()
	print("V2_RELIQUARY_BUILD_RESULT ok=%s data=%s" % [ok, JSON.stringify(data)])
	quit()


## D40-TEXT: V2 wording on this level's keys and locked doors (sigils and seal doors instead of
## the classic access tokens / security doors). Every node with `text_style` and either a key
## colour or a required key gets &"v2". Returns how many nodes were set.
func _set_v2_text_style(level: Node3D) -> int:
	var count := 0
	for node in level.find_children("*", "", true, false):
		if not (&"text_style" in node):
			continue
		var is_key: bool = &"color_id" in node
		var is_locked_door: bool = &"required_key" in node and StringName(node.get(&"required_key")) != &""
		if is_key or is_locked_door:
			node.set(&"text_style", &"v2")
			count += 1
	return count
