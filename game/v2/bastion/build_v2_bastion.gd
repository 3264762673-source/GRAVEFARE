extends SceneTree
## Generate M3 "Bastion Gun Line" (res://game/v2/bastion/V2Bastion.tscn, docs/design_v2.md §15.4).
##   engine-cli check run --project <game> --script <game>/game/v2/bastion/build_v2_bastion.gd --headless
## First exterior map: a linear wall-top push at night. Layout in metres (+X east = outside / the
## burning city, -Z north = the push direction):
##   courtyard (y 0) x -14..0, z 100..126, spawn (-7, 0, 123) facing north
##   stairs along the wall's inner face x -4..0, z 120 -> 104 (y 0 -> 4.8), landing z 98..104
##   wall walk (y 4.8) x 0.6..6, z 39..126: outer crenellated parapet (east), inner parapet (west)
##   battery plaza (y 4.8) x -6..24, z 3.2..39: gun (15, 13), terminal (6, 22), evac ring (-1.5, 30)
##   north curtain wall z -5..3.2 (2.7 m above the plaza) with the breach section x 3..11
## No LevelBuilder grid (open sky, no ceilings): every slab, parapet, merlon and blocker is placed
## here, then navigation is baked from the static colliders in group `v2b_nav` (the breach wall is
## left out, so the gap is already on the navmesh when the gun blows it open). Backdrop: ash ground
## 15 m below the walls, burnt city blocks with fire cards and far fire lights to the east, a
## procedural night sky (moon, stars, smoke clouds, fire glow on the east horizon). Rebuilt whole on
## each run; edit this script, not the scene. A --script entry compiles before autoloads exist:
## game scripts are loaded with load().

const SCENE := "res://game/v2/bastion/V2Bastion.tscn"
const THEME := "res://game/v2/bastion/v2b_theme.tres"
const NAV_GROUP := &"v2b_nav"
const WALK_Y := 4.8
const M_FLOOR := "res://assets/v2_hall/materials/v2_wet_flagstone.tres"
const M_ASHLAR := "res://assets/v2_hall/materials/v2_ashlar_wall.tres"
const M_TRIM := "res://assets/v2_hall/materials/v2_stone_trim.tres"
const M_DAIS := "res://assets/v2_hall/materials/v2_dais_stone.tres"
const M_IRON := "res://assets/v2_hall/materials/v2_iron.tres"
const M_CRIMSON := "res://assets/v2_hall/materials/v2_iron_crimson.tres"
const M_SAND := "res://assets/v2_bastion/materials/v2b_sandbag.tres"
const M_CITY := "res://assets/v2_bastion/materials/v2b_city.tres"
const M_ASH := "res://assets/v2_bastion/materials/v2b_ash_ground.tres"
const M_RUBBLE := "res://assets/v2_bastion/materials/v2b_rubble.tres"
const M_FIRE := "res://assets/v2_bastion/materials/v2b_fire_card.tres"
const M_SKY := "res://assets/v2_bastion/materials/v2b_night_sky.tres"
const TERMINAL := "res://game/v2/bastion/BastionTerminal.tscn"
const GUN := "res://game/v2/bastion/BastionGun.tscn"
const EVAC := "res://game/v2/bastion/BastionEvac.tscn"
const AMMO := "res://game/level/PickupAmmo9.tscn"
const HEALTH := "res://game/level/PickupHealth.tscn"
## Weapon pads (design §15.4: rocket, chaingun, rail, double barrel).
const PADS: Array = [
	["rocket", "res://game/level/WeaponPickupRocket.tscn", Vector3(3.6, WALK_Y, 70.0)],
	["chaingun", "res://game/level/WeaponPickupChaingun.tscn", Vector3(3.3, WALK_Y, 42.5)],
	["rail", "res://game/level/WeaponPickupRail.tscn", Vector3(-3.5, WALK_Y, 8.0)],
	["dbs", "res://game/level/WeaponPickupDbs.tscn", Vector3(10.5, WALK_Y, 25.0)],
]

var _level: Node3D
var _rng := RandomNumberGenerator.new()
var _counts: Dictionary = {}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_rng.seed = 7
	var level: Node3D = (load("res://game/level/level.gd") as Script).new() as Node3D
	_level = level
	level.name = "V2Bastion"
	level.set(&"level_id", &"v2_bastion")
	level.set(&"chapter", 4)
	level.set(&"display_name", "Rampart Battery")
	level.set(&"par_time", 600.0)
	level.set(&"next_level_path", "")
	level.set(&"chapter_theme", load(THEME))
	root.add_child(level)
	_add_environment(level)
	var gen := _node(level, "Generated")
	var region := NavigationRegion3D.new()
	region.name = "Navigation"
	_add(gen, region)
	var geo := _node(region, "Geometry")
	geo.add_to_group(NAV_GROUP, true)
	var anchors := _node(gen, "Anchors")
	_marker(anchors, "PlayerSpawn", Vector3(-7.0, 0.0, 123.0), 0.0)
	_build_courtyard(geo)
	_build_wall_walk(geo)
	_build_plaza(geo)
	_build_dressing(geo)
	var battery := _place_battery(level)
	_bake(region)
	_build_backdrop(level)
	_place_lighting(level)
	_place_gameplay(level, battery)
	_place_pickups(level)
	_place_load_stager(level)
	var packed := PackedScene.new()
	var err := packed.pack(level)
	root.remove_child(level)
	level.free()
	if err != OK:
		_finish(false, { "reason": "pack failed %d" % err })
		return
	err = ResourceSaver.save(packed, SCENE)
	var data: Dictionary = _counts.duplicate()
	data["scene"] = SCENE
	_finish(err == OK and int(data.get("nav_polygons", 0)) > 0, data)


# ---------- Node helpers ----------


func _add(parent: Node, node: Node) -> Node:
	parent.add_child(node)
	node.owner = _level
	return node


func _node(parent: Node, node_name: String, pos: Vector3 = Vector3.ZERO) -> Node3D:
	var n := Node3D.new()
	n.name = node_name
	n.position = pos
	_add(parent, n)
	return n


func _marker(parent: Node, node_name: String, pos: Vector3, yaw: float = 0.0) -> Marker3D:
	var m := Marker3D.new()
	m.name = node_name
	m.position = pos
	m.rotation.y = yaw
	_add(parent, m)
	return m


func _instance(parent: Node, path: String, node_name: String, pos: Vector3, yaw: float) -> Node3D:
	var node := (load(path) as PackedScene).instantiate() as Node3D
	node.name = node_name
	node.transform = Transform3D(Basis(Vector3.UP, yaw), pos)
	_add(parent, node)
	return node


func _count(key: String) -> void:
	_counts[key] = int(_counts.get(key, 0)) + 1


## Textured box by transform; optional static collider (layer 1) as a child.
func _box(
		parent: Node,
		node_name: String,
		size: Vector3,
		xform: Transform3D,
		mat_path: String,
		group: StringName,
		collide: bool
) -> MeshInstance3D:
	var mesh := MeshInstance3D.new()
	mesh.name = node_name
	var box := BoxMesh.new()
	box.size = size
	mesh.mesh = box
	mesh.material_override = load(mat_path)
	mesh.transform = xform
	_add(parent, mesh)
	# Every textured solid in this level is a scene surface unless it is ground (H1/H2 coverage).
	mesh.add_to_group(group if group != &"" else &"scene_surface", true)
	if collide:
		var body := StaticBody3D.new()
		body.name = "Collision"
		body.collision_mask = 0
		_add(mesh, body)
		var shape := CollisionShape3D.new()
		shape.name = "Shape"
		var bs := BoxShape3D.new()
		bs.size = size
		shape.shape = bs
		_add(body, shape)
	_count("boxes")
	return mesh


## Axis-aligned textured box from its min / max corners.
func _slab(
		parent: Node,
		node_name: String,
		lo: Vector3,
		hi: Vector3,
		mat_path: String,
		group: StringName,
		collide: bool
) -> MeshInstance3D:
	return _box(
			parent,
			node_name,
			hi - lo,
			Transform3D(Basis(), (lo + hi) * 0.5),
			mat_path,
			group,
			collide
	)


## Invisible wall (layer 1): parapet tops, map edges.
func _blocker(parent: Node, node_name: String, lo: Vector3, hi: Vector3) -> void:
	var body := StaticBody3D.new()
	body.name = node_name
	body.collision_mask = 0
	body.position = (lo + hi) * 0.5
	_add(parent, body)
	var shape := CollisionShape3D.new()
	shape.name = "Shape"
	var bs := BoxShape3D.new()
	bs.size = hi - lo
	shape.shape = bs
	_add(body, shape)


## Crenellated parapet on the walk level along an axis-aligned strip (x0..x1, z0..z1): a 1.1 m
## breastwork with a trim cap, merlons every `pitch` metres along the long axis (when `merlons`),
## and an invisible blocker up to 3.2 m so nobody steps or dodges over it.
func _parapet(
		parent: Node,
		node_name: String,
		x0: float,
		x1: float,
		z0: float,
		z1: float,
		merlons: bool,
		pitch: float = 2.6
) -> void:
	var holder := _node(parent, node_name)
	var top := WALK_Y + 1.1
	_slab(
			holder,
			"Breast",
			Vector3(x0, WALK_Y - 0.1, z0),
			Vector3(x1, top, z1),
			M_ASHLAR,
			&"scene_surface",
			true
	)
	_slab(
			holder,
			"Cap",
			Vector3(x0 - 0.06, top, z0 - 0.06),
			Vector3(x1 + 0.06, top + 0.12, z1 + 0.06),
			M_TRIM,
			&"",
			false
	)
	_blocker(holder, "Block", Vector3(x0, top, z0), Vector3(x1, WALK_Y + 3.2, z1))
	if not merlons:
		return
	var along_z := (z1 - z0) > (x1 - x0)
	var length := (z1 - z0) if along_z else (x1 - x0)
	var n := int(floor(length / pitch))
	for i in n:
		var c := (z0 if along_z else x0) + pitch * (float(i) + 0.5)
		var lo := (
				Vector3(x0, top + 0.12, c - 0.55) if along_z
				else Vector3(c - 0.55, top + 0.12, z0)
		)
		var hi := Vector3(x1, top + 1.0, c + 0.55) if along_z else Vector3(c + 0.55, top + 1.0, z1)
		_slab(holder, "Merlon_%d" % i, lo, hi, M_ASHLAR, &"scene_surface", false)
		_slab(
				holder,
				"MerlonCap_%d" % i,
				Vector3(lo.x - 0.05, hi.y, lo.z - 0.05),
				Vector3(hi.x + 0.05, hi.y + 0.1, hi.z + 0.05),
				M_TRIM,
				&"",
				false
		)


# ---------- Structure ----------


func _build_courtyard(geo: Node3D) -> void:
	var yard := _node(geo, "Courtyard")
	_slab(yard, "Floor", Vector3(-14, -0.5, 99), Vector3(0, 0, 126), M_FLOOR, &"scene_ground", true)
	# West range (monastery outbuilding), north low wall (the battery shows above it), south tower.
	_slab(
			yard,
			"WestRange",
			Vector3(-20, 0, 96),
			Vector3(-14, 9, 132),
			M_ASHLAR,
			&"scene_surface",
			true
	)
	_slab(
			yard,
			"WestRoof",
			Vector3(-20.4, 9, 95.6),
			Vector3(-13.6, 9.5, 132.4),
			M_CRIMSON,
			&"",
			false
	)
	_slab(
			yard,
			"NorthWall",
			Vector3(-14, 0, 98.4),
			Vector3(-4, 3.0, 99.4),
			M_ASHLAR,
			&"scene_surface",
			true
	)
	_slab(yard, "NorthCap", Vector3(-14.1, 3.0, 98.3), Vector3(-4, 3.15, 99.5), M_TRIM, &"", false)
	_slab(
			yard,
			"SouthTower",
			Vector3(-14, 0, 126),
			Vector3(8, 11, 134),
			M_ASHLAR,
			&"scene_surface",
			true
	)
	_slab(
			yard,
			"SouthTowerCap",
			Vector3(-14.3, 11, 125.7),
			Vector3(8.3, 11.4, 134.3),
			M_TRIM,
			&"",
			false
	)
	for i in 7:
		var x := -12.0 + float(i) * 3.2
		_slab(
				yard,
				"TowerMerlon_%d" % i,
				Vector3(x, 11.4, 125.7),
				Vector3(x + 1.4, 12.4, 126.6),
				M_ASHLAR,
				&"",
				false
		)
	# Stairs up the wall's inner face: 24 solid masonry steps (visual) over one collision ramp.
	var stairs := _node(yard, "Stairs")
	var run := 16.0
	var steps := 24
	for i in steps:
		var z_hi := 120.0 - run * float(i) / float(steps)
		var z_lo := 120.0 - run * float(i + 1) / float(steps)
		var top := WALK_Y * float(i + 1) / float(steps)
		_slab(
				stairs,
				"Step_%d" % i,
				Vector3(-4, 0, z_lo),
				Vector3(0, top, z_hi),
				M_DAIS,
				&"scene_ground",
				false
		)
	var slope := atan2(WALK_Y, run)
	var length := sqrt(run * run + WALK_Y * WALK_Y)
	var ramp_basis := Basis(Vector3.RIGHT, slope)
	var ramp := StaticBody3D.new()
	ramp.name = "Ramp"
	ramp.collision_mask = 0
	(
			ramp.transform
	) = Transform3D(ramp_basis, Vector3(-2.0, WALK_Y * 0.5, 112.0) - ramp_basis.y * 0.15)
	_add(stairs, ramp)
	var rs := CollisionShape3D.new()
	rs.name = "Shape"
	var rb := BoxShape3D.new()
	rb.size = Vector3(4.0, 0.3, length)
	rs.shape = rb
	_add(ramp, rs)
	_slab(
			stairs,
			"Landing",
			Vector3(-4, 0, 98),
			Vector3(0, WALK_Y, 104),
			M_DAIS,
			&"scene_ground",
			true
	)
	_slab(
			stairs,
			"Curb",
			Vector3(-4.4, 0, 98),
			Vector3(-4, WALK_Y + 0.9, 104),
			M_ASHLAR,
			&"scene_surface",
			true
	)
	_blocker(stairs, "CurbBlock", Vector3(-4.4, WALK_Y + 0.9, 98), Vector3(-4, WALK_Y + 3.2, 104))
	_parapet(stairs, "LandingParapet", -4.4, 0.0, 97.4, 98.0, false)


func _build_wall_walk(geo: Node3D) -> void:
	var walk := _node(geo, "WallWalk")
	# Wall mass from the outer ash ground (15 m down) to the walk; the courtyard sees its inner face.
	_slab(
			walk,
			"Mass",
			Vector3(0, -15, 39),
			Vector3(7, WALK_Y - 0.1, 126),
			M_ASHLAR,
			&"scene_surface",
			true
	)
	_slab(
			walk,
			"Floor",
			Vector3(0, WALK_Y - 0.1, 39),
			Vector3(6, WALK_Y, 126),
			M_FLOOR,
			&"scene_ground",
			true
	)
	_slab(
			walk,
			"Plinth",
			Vector3(7, -15, 39),
			Vector3(8.2, -11, 126),
			M_ASHLAR,
			&"scene_surface",
			false
	)
	_parapet(walk, "OuterParapet", 6.0, 6.8, 39.8, 126.0, true)
	_parapet(walk, "InnerParapetN", 0.0, 0.6, 39.8, 98.0, false)
	_parapet(walk, "InnerParapetS", 0.0, 0.6, 104.0, 126.0, false)
	# Buttress towers on the outer face every 22 m (silhouette rhythm seen from the plaza).
	for i in 4:
		var z := 50.0 + float(i) * 22.0
		_slab(
				walk,
				"Buttress_%d" % i,
				Vector3(6.8, -15, z - 2.2),
				Vector3(9.4, WALK_Y + 0.4, z + 2.2),
				M_ASHLAR,
				&"scene_surface",
				false
		)
		_slab(
				walk,
				"ButtressCap_%d" % i,
				Vector3(6.7, WALK_Y + 0.4, z - 2.3),
				Vector3(9.5, WALK_Y + 0.6, z + 2.3),
				M_TRIM,
				&"",
				false
		)


func _build_plaza(geo: Node3D) -> void:
	var plaza := _node(geo, "Plaza")
	_slab(
			plaza,
			"Mass",
			Vector3(-6.6, -15, -5),
			Vector3(25.5, WALK_Y - 0.1, 39.8),
			M_ASHLAR,
			&"scene_surface",
			true
	)
	_slab(
			plaza,
			"Floor",
			Vector3(-6, WALK_Y - 0.1, 3.2),
			Vector3(24, WALK_Y, 39.8),
			M_FLOOR,
			&"scene_ground",
			true
	)
	_slab(
			plaza,
			"BreachFloor",
			Vector3(3, WALK_Y - 0.1, -5),
			Vector3(11, WALK_Y, 3.2),
			M_DAIS,
			&"scene_ground",
			true
	)
	_parapet(plaza, "EastParapet", 24.0, 24.8, 3.2, 39.8, true)
	_parapet(plaza, "WestParapet", -6.6, -6.0, 3.2, 39.8, false)
	_parapet(plaza, "SouthParapetW", -6.6, 0.0, 39.8, 40.4, false)
	_parapet(plaza, "SouthParapetE", 6.0, 24.8, 39.8, 40.4, true)
	# North curtain: 2.7 m above the plaza, 8 m thick, cut by the breach section (x 3..11).
	var top := WALK_Y + 2.7
	_slab(
			plaza,
			"NorthWallW",
			Vector3(-6.6, WALK_Y - 0.1, -5),
			Vector3(3, top, 3.2),
			M_ASHLAR,
			&"scene_surface",
			true
	)
	_slab(
			plaza,
			"NorthWallE",
			Vector3(11, WALK_Y - 0.1, -5),
			Vector3(24.8, top, 3.2),
			M_ASHLAR,
			&"scene_surface",
			true
	)
	_slab(
			plaza,
			"NorthCapW",
			Vector3(-6.7, top, -5.1),
			Vector3(3, top + 0.15, 3.3),
			M_TRIM,
			&"",
			false
	)
	_slab(
			plaza,
			"NorthCapE",
			Vector3(11, top, -5.1),
			Vector3(24.9, top + 0.15, 3.3),
			M_TRIM,
			&"",
			false
	)
	for i in 11:
		var x := -6.0 + float(i) * 2.9
		if x > 2.0 and x < 11.0:
			continue
		_slab(
				plaza,
				"NorthMerlon_%d" % i,
				Vector3(x, top + 0.15, -5.0),
				Vector3(x + 1.2, top + 1.1, -4.0),
				M_ASHLAR,
				&"",
				false
		)
	_blocker(plaza, "NorthBlock", Vector3(-6.6, top, -5), Vector3(24.8, top + 3.0, 3.2))
	_blocker(plaza, "BreachEdge", Vector3(3, WALK_Y, -5.6), Vector3(11, WALK_Y + 6.0, -5.0))
	# Corner towers at the plaza's outer corners.
	_slab(
			plaza,
			"TowerNE",
			Vector3(22, -15, -7),
			Vector3(28, top + 2.0, -1),
			M_ASHLAR,
			&"scene_surface",
			true
	)
	_slab(
			plaza,
			"TowerNECap",
			Vector3(21.8, top + 2.0, -7.2),
			Vector3(28.2, top + 2.3, -0.8),
			M_TRIM,
			&"",
			false
	)
	_slab(
			plaza,
			"TowerSE",
			Vector3(24.8, -15, 37),
			Vector3(29, WALK_Y + 2.2, 43),
			M_ASHLAR,
			&"scene_surface",
			false
	)
	_slab(
			plaza,
			"TowerSECap",
			Vector3(24.6, WALK_Y + 2.2, 36.8),
			Vector3(29.2, WALK_Y + 2.5, 43.2),
			M_TRIM,
			&"",
			false
	)


## Cover and dressing that the swarm paths around (all in the nav bake).
func _build_dressing(geo: Node3D) -> void:
	var dress := _node(geo, "Dressing")
	# Sandbag lines on the wall walk (alternate sides, a slalom of low cover).
	var walk_bags: Array = [
		[Vector3(4.2, WALK_Y, 88.0), 0.0],
		[Vector3(2.4, WALK_Y, 76.0), 0.0],
		[Vector3(4.4, WALK_Y, 60.0), 0.0],
		[Vector3(2.2, WALK_Y, 50.0), 0.0],
	]
	for i in walk_bags.size():
		_sandbags(dress, "WalkBags_%d" % i, walk_bags[i][0], float(walk_bags[i][1]), 2.4)
	# Plaza: a broken ring of sandbags around the terminal, two lines by the parapets.
	var plaza_bags: Array = [
		[Vector3(6.0, WALK_Y, 18.6), 0.0, 3.0],
		[Vector3(2.4, WALK_Y, 22.0), PI * 0.5, 2.6],
		[Vector3(9.6, WALK_Y, 22.0), PI * 0.5, 2.6],
		[Vector3(20.0, WALK_Y, 30.0), PI * 0.5, 3.0],
		[Vector3(-2.5, WALK_Y, 18.0), PI * 0.5, 3.0],
		[Vector3(15.0, WALK_Y, 33.0), 0.0, 3.0],
	]
	for i in plaza_bags.size():
		_sandbags(
				dress,
				"PlazaBags_%d" % i,
				plaza_bags[i][0],
				float(plaza_bags[i][1]),
				float(plaza_bags[i][2])
		)
	# Iron scaffold towers against the inner parapet / plaza corners.
	_scaffold(dress, "ScaffoldWalk_0", Vector3(1.9, WALK_Y, 82.0))
	_scaffold(dress, "ScaffoldWalk_1", Vector3(1.9, WALK_Y, 56.0))
	_scaffold(dress, "ScaffoldPlaza_0", Vector3(-3.8, WALK_Y, 36.0))
	_scaffold(dress, "ScaffoldPlaza_1", Vector3(21.5, WALK_Y, 6.5))
	# Ammunition crates (iron) by the gun and the walk.
	var crates: Array = [
		Vector3(19.5, WALK_Y, 18.5),
		Vector3(20.6, WALK_Y, 19.4),
		Vector3(10.0, WALK_Y, 7.0),
		Vector3(4.6, WALK_Y, 96.0),
		Vector3(1.6, WALK_Y, 66.0),
	]
	for i in crates.size():
		var c: Vector3 = crates[i]
		var size := Vector3(1.2, 0.9, 0.9)
		var yaw := _rng.randf_range(-0.4, 0.4)
		_box(
				dress,
				"Crate_%d" % i,
				size,
				Transform3D(Basis(Vector3.UP, yaw), c + Vector3(0, size.y * 0.5, 0)),
				M_CRIMSON,
				&"",
				true
		)


## Low sandbag wall: three courses of flattened bags along local X (length `length`), one collider.
func _sandbags(parent: Node, node_name: String, base: Vector3, yaw: float, length: float) -> void:
	var holder := _node(parent, node_name, base)
	holder.rotation.y = yaw
	var bag := CapsuleMesh.new()
	bag.radius = 0.24
	bag.height = 0.9
	bag.radial_segments = 10
	bag.rings = 2
	var per_row := maxi(2, int(round(length / 0.8)))
	for row in 3:
		var shift := 0.4 if row % 2 == 1 else 0.0
		var count := per_row - (row % 2)
		for i in count:
			var mesh := MeshInstance3D.new()
			mesh.name = "Bag_%d_%d" % [row, i]
			mesh.mesh = bag
			mesh.material_override = load(M_SAND)
			var x := -length * 0.5 + 0.4 + shift + float(i) * 0.8
			# Capsule axis along local X, flattened vertically, a little random yaw per bag.
			var tilt := (
					Basis(Vector3.UP, _rng.randf_range(-0.15, 0.15))
					* Basis(Vector3.FORWARD, PI * 0.5)
			)
			(
					mesh.transform
			) = Transform3D(
					tilt.scaled(Vector3(1.0, 0.62, 1.0)),
					Vector3(x, 0.17 + float(row) * 0.27, 0)
			)
			_add(holder, mesh)
	var body := StaticBody3D.new()
	body.name = "Collision"
	body.collision_mask = 0
	_add(holder, body)
	var shape := CollisionShape3D.new()
	shape.name = "Shape"
	var bs := BoxShape3D.new()
	bs.size = Vector3(length, 0.9, 0.6)
	shape.shape = bs
	shape.position = Vector3(0, 0.45, 0)
	_add(body, shape)
	_count("sandbag_lines")


## Iron scaffold tower 2 x 2 m, 3.6 m tall, with a plank deck and cross braces.
func _scaffold(parent: Node, node_name: String, base: Vector3) -> void:
	var holder := _node(parent, node_name, base)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_box(
					holder,
					"Post_%d_%d" % [int(sx), int(sz)],
					Vector3(0.14, 3.6, 0.14),
					Transform3D(Basis(), Vector3(sx * 0.93, 1.8, sz * 0.93)),
					M_IRON,
					&"",
					false
			)
	_box(
			holder,
			"Deck",
			Vector3(2.1, 0.12, 2.1),
			Transform3D(Basis(), Vector3(0, 2.4, 0)),
			M_IRON,
			&"",
			false
	)
	_box(
			holder,
			"Top",
			Vector3(2.1, 0.1, 2.1),
			Transform3D(Basis(), Vector3(0, 3.6, 0)),
			M_IRON,
			&"",
			false
	)
	for side in [-1.0, 1.0]:
		var brace := Basis(Vector3.FORWARD, 0.86 * side)
		_box(
				holder,
				"BraceX_%d" % int(side),
				Vector3(0.08, 2.9, 0.08),
				Transform3D(brace, Vector3(0, 1.2, side * 0.93)),
				M_IRON,
				&"",
				false
		)
	var body := StaticBody3D.new()
	body.name = "Collision"
	body.collision_mask = 0
	body.position = Vector3(0, 1.8, 0)
	_add(holder, body)
	var shape := CollisionShape3D.new()
	shape.name = "Shape"
	var bs := BoxShape3D.new()
	bs.size = Vector3(2.0, 3.6, 2.0)
	shape.shape = bs
	_add(body, shape)


# ---------- Battery: gun, terminal, evac, breach ----------


func _place_battery(level: Node3D) -> Node3D:
	var battery := _node(level, "Battery")
	var gun := _instance(battery, GUN, "Gun", Vector3(15.0, WALK_Y, 13.0), 0.0)
	gun.add_to_group(NAV_GROUP, true)
	var terminal := _instance(battery, TERMINAL, "Terminal", Vector3(6.0, WALK_Y, 22.0), 0.0)
	terminal.add_to_group(NAV_GROUP, true)
	_instance(battery, EVAC, "Evac", Vector3(-1.5, WALK_Y, 30.0), 0.0)
	# Intact breach section (outside the nav bake; the mission lifts its collision when blown).
	var wall := _node(battery, "BreachWall")
	var top := WALK_Y + 2.7
	_slab(
			wall,
			"Face",
			Vector3(3, WALK_Y - 0.1, 1.6),
			Vector3(11, top, 3.2),
			M_ASHLAR,
			&"scene_surface",
			true
	)
	_slab(wall, "Cap", Vector3(3, top, 1.5), Vector3(11, top + 0.15, 3.3), M_TRIM, &"", false)
	_slab(
			wall,
			"Back",
			Vector3(3, WALK_Y - 0.1, -5),
			Vector3(11, top, -4.0),
			M_ASHLAR,
			&"scene_surface",
			true
	)
	# Broken version: jagged stubs at both edges, scorched rubble heaps against the sides.
	var rubble := _node(battery, "BreachRubble")
	rubble.visible = false
	var chunks: Array = [
		[Vector3(3.6, WALK_Y + 1.5, 2.2), Vector3(1.2, 3.0, 1.6), Vector3(0.1, 0.2, 0.25)],
		[Vector3(3.4, WALK_Y + 0.6, -0.5), Vector3(1.0, 1.4, 2.0), Vector3(-0.2, 0.4, 0.1)],
		[Vector3(10.4, WALK_Y + 1.2, 2.0), Vector3(1.2, 2.4, 1.6), Vector3(0.15, -0.3, -0.2)],
		[Vector3(10.6, WALK_Y + 0.5, -1.0), Vector3(1.0, 1.2, 2.2), Vector3(0.0, 0.5, 0.3)],
		[Vector3(4.6, WALK_Y + 0.25, 3.8), Vector3(0.9, 0.5, 0.7), Vector3(0.3, 0.6, 0.2)],
		[Vector3(9.2, WALK_Y + 0.3, 4.4), Vector3(1.0, 0.6, 0.8), Vector3(-0.2, 1.1, 0.1)],
		[Vector3(8.0, WALK_Y + 0.2, 6.0), Vector3(0.6, 0.4, 0.5), Vector3(0.4, 0.2, 0.5)],
		[Vector3(5.6, WALK_Y + 0.2, 5.6), Vector3(0.7, 0.35, 0.6), Vector3(0.1, 2.0, 0.3)],
	]
	for i in chunks.size():
		var c: Array = chunks[i]
		var rot: Vector3 = c[2]
		_box(
				rubble,
				"Chunk_%d" % i,
				c[1],
				Transform3D(Basis.from_euler(rot), c[0]),
				M_RUBBLE,
				&"",
				false
		)
	var smoke := OmniLight3D.new()
	smoke.name = "Embers"
	smoke.position = Vector3(7.0, WALK_Y + 1.0, 1.0)
	smoke.light_color = Color(1.0, 0.45, 0.15)
	smoke.light_energy = 2.5
	smoke.omni_range = 8.0
	_add(rubble, smoke)
	for i in 3:
		_fire_card(
				rubble,
				"Fire_%d" % i,
				Vector3(4.2 + float(i) * 2.8, WALK_Y, 2.4 - float(i % 2)),
				Vector2(1.2, 1.6)
		)
	return battery


func _bake(region: NavigationRegion3D) -> void:
	var nav := NavigationMesh.new()
	nav.agent_radius = 0.5
	nav.agent_height = 2.0
	nav.agent_max_climb = 0.25
	nav.cell_size = 0.25
	nav.cell_height = 0.25
	nav.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	nav.geometry_collision_mask = 1
	nav.geometry_source_geometry_mode = NavigationMesh.SOURCE_GEOMETRY_GROUPS_WITH_CHILDREN
	nav.geometry_source_group_name = NAV_GROUP
	region.navigation_mesh = nav
	region.bake_navigation_mesh(false)
	_counts["nav_polygons"] = nav.get_polygon_count()
	_counts["nav_vertices"] = nav.get_vertices().size()


# ---------- Backdrop ----------


func _fire_card(parent: Node, node_name: String, base: Vector3, size: Vector2) -> MeshInstance3D:
	var mesh := MeshInstance3D.new()
	mesh.name = node_name
	var quad := QuadMesh.new()
	quad.size = size
	mesh.mesh = quad
	mesh.material_override = load(M_FIRE)
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mesh.position = base + Vector3(0, size.y * 0.5, 0)
	_add(parent, mesh)
	return mesh


func _build_backdrop(level: Node3D) -> void:
	var back := _node(level, "Backdrop")
	# Ash plain 15 m below the walls (outside) and the inner bailey ground (west, y 0).
	_slab(
			back,
			"AshPlain",
			Vector3(-60, -16, -420),
			Vector3(700, -15, 520),
			M_ASH,
			&"scene_ground",
			false
	)
	_slab(
			back,
			"Bailey",
			Vector3(-90, -15, -60),
			Vector3(-6.6, 0, 99),
			M_ASH,
			&"scene_ground",
			false
	)
	_slab(
			back,
			"BaileyInner",
			Vector3(-6.6, -15, 39.8),
			Vector3(0, 0, 98.4),
			M_ASH,
			&"scene_ground",
			false
	)
	_slab(
			back,
			"BaileySouth",
			Vector3(-90, -15, 99),
			Vector3(-20, 0, 160),
			M_ASH,
			&"scene_ground",
			false
	)
	# Monastery blocks on the bailey (west skyline) and a bell tower.
	var blocks: Array = [
		[Vector3(-46, 0, 10), Vector3(16, 12, 30)],
		[Vector3(-30, 0, 60), Vector3(12, 8, 22)],
		[Vector3(-52, 0, 88), Vector3(20, 10, 18)],
		[Vector3(-26, 0, -30), Vector3(14, 9, 16)],
	]
	for i in blocks.size():
		var b: Array = blocks[i]
		var pos: Vector3 = b[0]
		var size: Vector3 = b[1]
		_slab(
				back,
				"Cloister_%d" % i,
				pos - Vector3(size.x * 0.5, 0, size.z * 0.5),
				pos + Vector3(size.x * 0.5, size.y, size.z * 0.5),
				M_ASHLAR,
				&"scene_surface",
				false
		)
		var roof := MeshInstance3D.new()
		roof.name = "CloisterRoof_%d" % i
		var prism := PrismMesh.new()
		prism.size = Vector3(size.x + 0.8, size.x * 0.35, size.z + 0.8)
		roof.mesh = prism
		roof.material_override = load(M_CRIMSON)
		roof.position = pos + Vector3(0, size.y + size.x * 0.175, 0)
		_add(back, roof)
		roof.add_to_group(&"scene_surface", true)
		_count("boxes")
	_slab(
			back,
			"BellTower",
			Vector3(-38, 0, 34),
			Vector3(-31, 30, 41),
			M_ASHLAR,
			&"scene_surface",
			false
	)
	var spire := MeshInstance3D.new()
	spire.name = "BellSpire"
	var cone := CylinderMesh.new()
	cone.top_radius = 0.0
	cone.bottom_radius = 5.2
	cone.height = 12.0
	cone.radial_segments = 4
	spire.mesh = cone
	spire.material_override = load(M_CRIMSON)
	spire.position = Vector3(-34.5, 36.0, 37.5)
	spire.rotation.y = PI * 0.25
	_add(back, spire)
	spire.add_to_group(&"scene_surface", true)
	# Burning city to the east: charred blocks, fire cards at their feet, a few far fire lights.
	var city := _node(back, "City")
	for i in 46:
		var x := _rng.randf_range(170.0, 460.0)
		var z := _rng.randf_range(-260.0, 300.0)
		var w := _rng.randf_range(14.0, 34.0)
		var d := _rng.randf_range(14.0, 34.0)
		var h := _rng.randf_range(10.0, 58.0) * (1.0 - absf(z - 20.0) / 700.0)
		var lean := Basis(Vector3.UP, _rng.randf_range(-0.5, 0.5))
		if i % 7 == 3:
			lean = lean * Basis(Vector3.FORWARD, _rng.randf_range(-0.12, 0.12))
		_box(
				city,
				"Block_%d" % i,
				Vector3(w, h, d),
				Transform3D(lean, Vector3(x, -15.0 + h * 0.5, z)),
				M_CITY,
				&"scene_surface",
				false
		)
		if i % 2 == 0:
			var fw := _rng.randf_range(10.0, 26.0)
			_fire_card(
					city,
					"Fire_%d" % i,
					Vector3(x - w * 0.6, -15.0, z + _rng.randf_range(-6.0, 6.0)),
					Vector2(fw, fw * 0.9)
			)
	# Mid-ground: burning wrecks and debris fires on the ash plain.
	var mid := _node(back, "MidFires")
	var mids: Array = [
		Vector3(48, -15, 20),
		Vector3(70, -15, 72),
		Vector3(95, -15, -18),
		Vector3(120, -15, 110),
		Vector3(60, -15, -60),
		Vector3(135, -15, 30),
		Vector3(85, -15, 150),
		Vector3(40, -15, 118),
	]
	for i in mids.size():
		var p: Vector3 = mids[i]
		_box(
				mid,
				"Wreck_%d" % i,
				Vector3(5.0, 2.2, 3.0),
				Transform3D(
						Basis(Vector3.UP, float(i) * 0.9) * Basis(Vector3.FORWARD, 0.15),
						p + Vector3(0, 1.0, 0)
				),
				M_IRON,
				&"",
				false
		)
		_fire_card(
				mid,
				"Fire_%d" % i,
				p + Vector3(-1.5, 0.5, 0),
				Vector2(4.0 + float(i % 3) * 2.0, 4.0 + float(i % 3) * 2.0)
		)
	var glow := _node(back, "FireLights")
	var glows: Array = [
		Vector3(200, 10, -60),
		Vector3(210, 14, 60),
		Vector3(230, 10, 170),
		Vector3(80, -8, 60),
	]
	for i in glows.size():
		var omni := OmniLight3D.new()
		omni.name = "FireGlow_%d" % i
		omni.position = glows[i]
		omni.light_color = Color(1.0, 0.42, 0.14)
		omni.light_energy = 7.0 if i < 3 else 3.0
		omni.omni_range = 150.0 if i < 3 else 70.0
		omni.omni_attenuation = 0.7
		_add(glow, omni)
	var blasts := _node(back, "BlastPoints")
	_marker(blasts, "Blast_0", Vector3(260, 18, 10))
	_marker(blasts, "Blast_1", Vector3(300, 26, -70))
	_marker(blasts, "Blast_2", Vector3(240, 14, 90))


# ---------- Lighting ----------


func _place_lighting(level: Node3D) -> void:
	var lights := _node(level, "V2Lights")
	var moon := DirectionalLight3D.new()
	moon.name = "Moon"
	var toward := Vector3(-0.42, 0.62, -0.66).normalized()
	moon.transform = Transform3D(Basis.looking_at(-toward, Vector3.UP), Vector3(0, 40, 0))
	moon.light_color = Color(0.62, 0.72, 1.0)
	moon.light_energy = 0.45
	moon.shadow_enabled = true
	moon.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	moon.directional_shadow_max_distance = 70.0
	_add(lights, moon)
	# Braziers along the walk and around the plaza (warm), floodlights on the plaza (cold).
	var braziers: Array = [
		Vector3(-1.0, 0.0, 114.0),
		Vector3(5.2, WALK_Y, 100.0),
		Vector3(1.4, WALK_Y, 90.0),
		Vector3(5.2, WALK_Y, 78.0),
		Vector3(1.4, WALK_Y, 64.0),
		Vector3(5.2, WALK_Y, 52.0),
		Vector3(-5.0, WALK_Y, 38.6),
		Vector3(23.0, WALK_Y, 38.6),
		Vector3(23.0, WALK_Y, 4.4),
		Vector3(-5.0, WALK_Y, 4.4),
	]
	for i in braziers.size():
		_brazier(lights, "Brazier_%d" % i, braziers[i])
	var floods: Array = [
		Vector3(-5.2, WALK_Y, 21.0),
		Vector3(23.2, WALK_Y, 21.0),
		Vector3(12.0, WALK_Y, 38.8),
	]
	for i in floods.size():
		_floodlight(lights, "Flood_%d" % i, floods[i])


func _brazier(parent: Node, node_name: String, base: Vector3) -> void:
	var holder := _node(parent, node_name, base)
	_box(
			holder,
			"Stand",
			Vector3(0.16, 1.0, 0.16),
			Transform3D(Basis(), Vector3(0, 0.5, 0)),
			M_IRON,
			&"",
			false
	)
	var bowl := MeshInstance3D.new()
	bowl.name = "Bowl"
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.45
	cyl.bottom_radius = 0.25
	cyl.height = 0.35
	cyl.radial_segments = 10
	bowl.mesh = cyl
	bowl.material_override = load(M_IRON)
	bowl.position = Vector3(0, 1.15, 0)
	_add(holder, bowl)
	_fire_card(holder, "Flame", Vector3(0, 1.2, 0), Vector2(0.8, 1.0))
	var omni := OmniLight3D.new()
	omni.name = "Light"
	omni.position = Vector3(0, 1.9, 0)
	omni.light_color = Color(1.0, 0.52, 0.2)
	omni.light_energy = 1.8
	omni.omni_range = 8.0
	omni.omni_attenuation = 1.2
	_add(holder, omni)


func _floodlight(parent: Node, node_name: String, base: Vector3) -> void:
	var holder := _node(parent, node_name, base)
	_box(
			holder,
			"Post",
			Vector3(0.18, 4.2, 0.18),
			Transform3D(Basis(), Vector3(0, 2.1, 0)),
			M_IRON,
			&"",
			false
	)
	_box(
			holder,
			"Head",
			Vector3(0.7, 0.45, 0.45),
			Transform3D(Basis(), Vector3(0, 4.3, 0)),
			M_IRON,
			&"",
			false
	)
	var omni := OmniLight3D.new()
	omni.name = "Light"
	omni.position = Vector3(0, 4.0, 0)
	omni.light_color = Color(0.55, 0.7, 1.0)
	omni.light_energy = 2.2
	omni.omni_range = 16.0
	omni.omni_attenuation = 1.1
	_add(holder, omni)


func _add_environment(level: Node3D) -> void:
	var world_env := WorldEnvironment.new()
	world_env.name = "WorldEnvironment"
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	sky.sky_material = load(M_SKY)
	sky.process_mode = Sky.PROCESS_MODE_REALTIME
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.2, 0.24, 0.36)
	env.ambient_light_energy = 0.55
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.glow_enabled = true
	env.glow_intensity = 0.6
	env.glow_bloom = 0.05
	env.glow_hdr_threshold = 0.9
	env.fog_enabled = true
	env.fog_light_color = Color(0.09, 0.1, 0.15)
	env.fog_density = 0.0045
	env.fog_sky_affect = 0.0
	world_env.environment = env
	_add(level, world_env)


# ---------- Gameplay nodes ----------


func _place_gameplay(level: Node3D, _battery: Node3D) -> void:
	var way := _node(level, "Waypoints")
	_marker(way, "WallTop", Vector3(-2.0, WALK_Y, 101.0))
	_marker(way, "PlazaGate", Vector3(3.3, WALK_Y, 38.0))
	_marker(way, "PlazaCenter", Vector3(9.0, WALK_Y, 22.0))
	_marker(way, "BreachPoint", Vector3(7.0, WALK_Y, 1.0))
	var cps := _node(level, "Checkpoints")
	_marker(cps, "CP1", Vector3(3.0, WALK_Y, 99.0), 0.0)
	_marker(cps, "CP2", Vector3(3.3, WALK_Y, 45.0), 0.0)
	_marker(cps, "CP3", Vector3(6.0, WALK_Y, 28.0), 0.0)
	var spawns := _node(level, "SpawnPoints")
	# Wall-walk climbers: they drop over the outer parapet (spawned above the walk's east edge).
	var waves: Array = [
		["WaveA", Vector3(5.0, WALK_Y + 1.6, 82.0), 4, 3.0, 97.0, false],
		["WaveB", Vector3(5.0, WALK_Y + 1.6, 62.0), 5, 4.0, 80.0, false],
		["WaveC", Vector3(5.0, WALK_Y + 1.6, 45.0), 6, 4.0, 62.0, true],
	]
	for w in waves:
		var m := _marker(spawns, String(w[0]), w[1])
		m.add_to_group(&"v2b_wave", true)
		m.set_meta(&"count", w[2])
		m.set_meta(&"spread", w[3])
		m.set_meta(&"trigger_z", w[4])
		m.set_meta(&"elite", w[5])
	var plaza_points: Array[Vector3] = []
	for z in [8.0, 16.0, 26.0, 35.0]:
		plaza_points.append(Vector3(22.8, WALK_Y + 1.4, z))
		plaza_points.append(Vector3(-4.8, WALK_Y + 1.4, z))
	for i in plaza_points.size():
		_marker(spawns, "Plaza_%d" % i, plaza_points[i]).add_to_group(&"v2b_plaza_spawn", true)
	var breach_points: Array[Vector3] = [
		Vector3(5.5, WALK_Y + 0.1, -2.5),
		Vector3(8.5, WALK_Y + 0.1, -2.5),
		Vector3(7.0, WALK_Y + 0.1, -3.6),
	]
	for i in breach_points.size():
		_marker(spawns, "Breach_%d" % i, breach_points[i]).add_to_group(&"v2b_breach_spawn", true)
	var boss := _marker(spawns, "Boss", Vector3(7.0, WALK_Y + 0.1, -1.0))
	boss.add_to_group(&"v2_brute_spawn", true)
	boss.set_meta(&"boss", true)
	_node(level, "Encounters")
	# Full-screen flash for the gun set piece (driven by the mission; hidden otherwise).
	# D40-FX: drawn under the HUD (layer 0 < HudLayer 1) and at half strength (modulate), so the
	# mission's flash curve no longer washes the HUD out; the curve itself is unchanged.
	var layer := CanvasLayer.new()
	layer.name = "FlashLayer"
	layer.layer = 0
	_add(level, layer)
	var flash := ColorRect.new()
	flash.name = "Flash"
	flash.color = Color(1.0, 0.93, 0.82, 0.0)
	flash.modulate = Color(1.0, 1.0, 1.0, 0.5)
	flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	flash.set_anchors_preset(Control.PRESET_FULL_RECT)
	flash.visible = false
	_add(layer, flash)
	var mission := Node.new()
	mission.name = "Mission"
	mission.set_script(load("res://game/v2/bastion/bastion_mission.gd"))
	_add(level, mission)


func _place_pickups(level: Node3D) -> void:
	var holder := _node(level, "Pickups")
	var items: Array = [
		[AMMO, Vector3(-9.0, 0, 116.0)],
		[AMMO, Vector3(4.6, WALK_Y, 86.0)],
		[HEALTH, Vector3(1.4, WALK_Y, 74.0)],
		[AMMO, Vector3(4.8, WALK_Y, 56.0)],
		[AMMO, Vector3(1.2, WALK_Y, 47.0)],
		[HEALTH, Vector3(-4.0, WALK_Y, 30.0)],
		[AMMO, Vector3(22.0, WALK_Y, 36.0)],
		[AMMO, Vector3(19.0, WALK_Y, 21.0)],
		[HEALTH, Vector3(21.5, WALK_Y, 10.0)],
		[AMMO, Vector3(-4.0, WALK_Y, 12.0)],
		[AMMO, Vector3(6.0, WALK_Y, 16.0)],
		[HEALTH, Vector3(12.0, WALK_Y, 30.0)],
	]
	for i in items.size():
		_instance(holder, String(items[i][0]), "Item_%d" % i, items[i][1], 0.0)
	for pad in PADS:
		_instance(holder, String(pad[1]), "Pickup_%s" % String(pad[0]), pad[2], 0.0)


## Load stager (performance.md 加载实测): the first draw of the battery and the pickup models costs
## ~300 ms on a cold entry; these nodes are revealed one per frame after the mission starts.
func _place_load_stager(level: Node3D) -> void:
	var stager := Node.new()
	stager.name = "LoadStager"
	stager.set_script(load("res://game/v2/bastion/load_stager.gd"))
	var stages: Array[NodePath] = [
		NodePath("Battery/Terminal"),
		NodePath("Battery/Gun"),
		NodePath("Battery/Evac"),
	]
	for child in level.get_node("Pickups").get_children():
		stages.append(NodePath("Pickups/" + String(child.name)))
	stager.set(&"stages", stages)
	_add(level, stager)


func _finish(ok: bool, data: Dictionary) -> void:
	var out := OS.get_environment("CHECK_OUT")
	if not out.is_empty():
		var file := FileAccess.open(out.path_join("result.json"), FileAccess.WRITE)
		file.store_string(JSON.stringify({ "ok": ok, "data": data }))
		file.close()
	print("V2_BASTION_BUILD_RESULT ok=%s data=%s" % [ok, JSON.stringify(data)])
	quit()
