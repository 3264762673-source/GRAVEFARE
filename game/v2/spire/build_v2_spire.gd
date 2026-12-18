extends SceneTree
## Builds res://game/v2/spire/V2Spire.tscn, M5 "异巢尖塔 / The Hive Spire" (docs/design_v2.md §18.1,
## §18.3; docs/execution/D40-M5.md). The generated scene is owned by this script: edit the
## constants / functions here and rebuild (hand edits to the .tscn are overwritten).
##
## Layout (metres; the marine starts south of the tower facing -Z):
##   plaza   y 0, 76 x 76, ruined monastery walls, the Mk.V teaching group in front of the tower;
##   tower   solid core 26 x 26 (x, z in -13..13) rising to the arena at y 23.4;
##   ramp    a 5 m lane around the core (13..18 from the centre): nine straight flights of 2.6 m
##           rise between corner landings L0 (SE, ground) .. L9 (SW, 23.4), open to the sky (the
##           next turn passes 10.4 m above, so flyers keep their 4-6 m band); three segments of
##           three flights, each with its own mixed encounter;
##   arena   the core top plus the west strip (y 23.4), a flesh inlay of radius 12.5, four stone
##           pillars at (+-6, +-6) that the witch's nova breaks, hive ribs on the rim, the burning
##           city all round below.
## Run (writes the scene, bakes navigation):
##   engine-cli check run --project <game> --script <game>/game/v2/spire/build_v2_spire.gd --headless

const SCENE := "res://game/v2/spire/V2Spire.tscn"
const THEME := "res://game/v2/spire/v2s_theme.tres"
const NAV_GROUP := &"v2s_nav"
const CORE := 13.0
const OUTER := 18.0
const LANE := 15.5
const RISE := 2.6
const FLIGHTS := 9
const TOP_Y := 23.4
const M_FLOOR := "res://assets/v2_spire/materials/v2s_creep_floor.tres"
const M_WALL := "res://assets/v2_spire/materials/v2s_creep_wall.tres"
const M_FLESH := "res://assets/v2_spire/materials/v2s_flesh.tres"
const M_POD := "res://assets/v2_spire/materials/v2s_flesh_pod.tres"
const M_SKY := "res://assets/v2_spire/materials/v2s_sky.tres"
const M_TRIM := "res://assets/v2_hall/materials/v2_stone_trim.tres"
const M_ASHLAR := "res://assets/v2_hall/materials/v2_ashlar_wall.tres"
const M_IRON := "res://assets/v2_hall/materials/v2_iron.tres"
const M_CITY := "res://assets/v2_bastion/materials/v2b_city.tres"
const M_ASH := "res://assets/v2_bastion/materials/v2b_ash_ground.tres"
const M_FIRE := "res://assets/v2_bastion/materials/v2b_fire_card.tres"
const PILLAR := "res://game/v2/spire/SpirePillar.tscn"
const AMMO := "res://game/level/PickupAmmo9.tscn"
const HEALTH := "res://game/level/PickupHealth.tscn"
## Scenes loaded on a thread after entry and drawn once (shader warm-up), not part of the level file.
const PRELOAD_SCENES: Array[String] = [
	"res://assets/models/V2-WITCH/V2-WITCH.tscn",
	"res://assets/models/V2-SPITTER/V2-SPITTER.tscn",
	"res://assets/models/V2-BLOATER/V2-BLOATER.tscn",
	"res://game/v2/enemies/XenoWingedModel.tscn",
	"res://assets/models/V2-BRUTE/V2-BRUTE.tscn",
	"res://game/v2/enemies/WitchBolt.tscn",
	"res://game/v2/enemies/WitchNovaRing.tscn",
	"res://game/v2/enemies/XenoWitch.tscn",
	"res://game/v2/enemies/XenoSpitter.tscn",
	"res://game/v2/enemies/XenoBloater.tscn",
	"res://game/v2/enemies/XenoWinged.tscn",
	"res://game/v2/enemies/XenoBrute.tscn",
]
## Landing corners in climbing order (SE, SW, NW, NE).
const CORNERS: Array[Vector2] = [Vector2(1, 1), Vector2(-1, 1), Vector2(-1, -1), Vector2(1, -1)]

var _level: Node3D
var _rng := RandomNumberGenerator.new()
var _counts: Dictionary = {}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_rng.seed = 55
	var level: Node3D = (load("res://game/level/level.gd") as Script).new() as Node3D
	_level = level
	level.name = "V2Spire"
	level.set(&"level_id", &"v2_spire")
	level.set(&"chapter", 4)
	level.set(&"display_name", "The Hive Spire")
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
	_marker(anchors, "PlayerSpawn", Vector3(4.0, 0.0, 33.0), 0.0)
	_build_plaza(geo)
	_build_tower(geo)
	_build_ramp(geo)
	_build_arena(geo, level)
	_bake(region)
	_build_hive(level)
	_build_backdrop(level)
	_place_lighting(level)
	_place_gameplay(level)
	_place_pickups(level)
	_place_prewarm(level)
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


# ---------- Helpers ----------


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
	_counts["boxes"] = int(_counts.get("boxes", 0)) + 1
	return mesh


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


func _blocker(parent: Node, node_name: String, size: Vector3, xform: Transform3D) -> void:
	var body := StaticBody3D.new()
	body.name = node_name
	body.collision_mask = 0
	body.transform = xform
	_add(parent, body)
	var shape := CollisionShape3D.new()
	shape.name = "Shape"
	var bs := BoxShape3D.new()
	bs.size = size
	shape.shape = bs
	_add(body, shape)


## Basis whose X runs from `a` to `b`, Y is the slab's up and Z the horizontal side.
func _run_basis(a: Vector3, b: Vector3) -> Basis:
	var d := (b - a).normalized()
	var w := Vector3(-d.z, 0.0, d.x).normalized()
	var y := w.cross(d).normalized()
	return Basis(d, y, w)


## A sloped walkway whose top surface runs along the centre line a -> b.
func _incline(
		parent: Node,
		node_name: String,
		a: Vector3,
		b: Vector3,
		width: float,
		thickness: float,
		mat_path: String
) -> void:
	var basis := _run_basis(a, b)
	var length := a.distance_to(b) + 0.02
	var centre := (a + b) * 0.5 - basis.y * thickness * 0.5
	_box(
			parent,
			node_name,
			Vector3(length, thickness, width),
			Transform3D(basis, centre),
			mat_path,
			&"scene_ground",
			true
	)


## A 1.1 m stone parapet along a -> b (on the walking surface) with an invisible 3.2 m blocker.
func _parapet(parent: Node, node_name: String, a: Vector3, b: Vector3) -> void:
	var basis := _run_basis(a, b)
	var length := a.distance_to(b) + 0.4
	var mid := (a + b) * 0.5
	_box(
			parent,
			node_name,
			Vector3(length, 1.1, 0.4),
			Transform3D(basis, mid + basis.y * 0.55),
			M_TRIM,
			&"",
			false
	)
	_blocker(
			parent,
			node_name + "Block",
			Vector3(length, 3.2, 0.4),
			Transform3D(basis, mid + basis.y * 1.6)
	)


func _corner(index: int) -> Vector3:
	var c := CORNERS[index % 4]
	return Vector3(c.x * LANE, float(index) * RISE, c.y * LANE)


# ---------- Plaza ----------


func _build_plaza(geo: Node3D) -> void:
	var plaza := _node(geo, "Plaza")
	_slab(
			plaza,
			"Ground",
			Vector3(-38, -0.5, -38),
			Vector3(38, 0, 38),
			M_FLOOR,
			&"scene_ground",
			true
	)
	# Ruined monastery walls round the plaza (broken heights), with blockers to 6 m.
	var walls: Array = [
		[Vector3(-39, 0, 38), Vector3(39, 5.5, 39.5)],
		[Vector3(-39, 0, -39.5), Vector3(39, 4.5, -38)],
		[Vector3(-39.5, 0, -39), Vector3(-38, 5.0, 39)],
		[Vector3(38, 0, -39), Vector3(39.5, 6.0, 39)],
	]
	for i in walls.size():
		var lo: Vector3 = walls[i][0]
		var hi: Vector3 = walls[i][1]
		_slab(plaza, "Wall_%d" % i, lo, hi, M_WALL, &"", true)
		_blocker(
				plaza,
				"WallBlock_%d" % i,
				Vector3(hi.x - lo.x, 6.0, hi.z - lo.z),
				Transform3D(Basis(), Vector3((lo.x + hi.x) * 0.5, 3.0, (lo.z + hi.z) * 0.5))
		)
	# Broken buttresses and fallen blocks for cover in front of the tower.
	var blocks: Array = [
		[Vector3(-9, 0, 25), Vector3(2.4, 2.2, 1.6), 0.3],
		[Vector3(10, 0, 27), Vector3(1.8, 1.4, 2.6), -0.5],
		[Vector3(-20, 0, 10), Vector3(2.0, 3.0, 2.0), 0.1],
		[Vector3(24, 0, 4), Vector3(3.0, 1.6, 1.8), 0.7],
		[Vector3(-4, 0, 22), Vector3(1.2, 0.9, 1.2), 0.0],
	]
	for i in blocks.size():
		var b: Array = blocks[i]
		var size: Vector3 = b[1]
		_box(
				plaza,
				"Block_%d" % i,
				size,
				Transform3D(
						Basis(Vector3.UP, float(b[2])),
						Vector3(b[0]) + Vector3(0, size.y * 0.5, 0)
				),
				M_ASHLAR,
				&"",
				true
		)
	# Keep the plaza out of the lane's ground footprint except the ramp entry (SE corner L0).
	var keep: Array = [
		[Vector3(-OUTER - 0.4, 0, OUTER), Vector3(CORE, 3.0, OUTER + 0.4)],
		[Vector3(-OUTER - 0.4, 0, -OUTER - 0.4), Vector3(-OUTER, 3.0, OUTER + 0.4)],
		[Vector3(-OUTER - 0.4, 0, -OUTER - 0.4), Vector3(OUTER + 0.4, 3.0, -OUTER)],
		[Vector3(OUTER, 0, -OUTER - 0.4), Vector3(OUTER + 0.4, 3.0, CORE)],
		[Vector3(CORE, 0, CORE - 0.4), Vector3(OUTER, 3.0, CORE)],
	]
	for i in keep.size():
		var lo: Vector3 = keep[i][0]
		var hi: Vector3 = keep[i][1]
		_blocker(plaza, "LaneKeep_%d" % i, hi - lo, Transform3D(Basis(), (lo + hi) * 0.5))


# ---------- Tower core ----------


func _build_tower(geo: Node3D) -> void:
	var tower := _node(geo, "Tower")
	_slab(
			tower,
			"Core",
			Vector3(-CORE, 0, -CORE),
			Vector3(CORE, TOP_Y - 0.5, CORE),
			M_WALL,
			&"",
			true
	)
	# Corner columns carrying the stacked landings (visual; the parapets own collision there).
	for i in 4:
		var c := CORNERS[i]
		var top := 0.0
		for k in range(FLIGHTS + 1):
			if k % 4 == i:
				top = float(k) * RISE
		var x := c.x * (OUTER - 0.45)
		var z := c.y * (OUTER - 0.45)
		_slab(
				tower,
				"Column_%d" % i,
				Vector3(x - 0.45, 0, z - 0.45),
				Vector3(x + 0.45, top + 1.4, z + 0.45),
				M_ASHLAR,
				&"",
				false
		)


# ---------- Spiral ramp ----------


func _build_ramp(geo: Node3D) -> void:
	var ramp := _node(geo, "Ramp")
	for k in range(1, FLIGHTS + 1):
		var a := _corner(k - 1)
		var b := _corner(k)
		var dir := Vector3(b.x - a.x, 0, b.z - a.z).normalized()
		var start := Vector3(a.x, a.y, a.z) + dir * 2.5
		var stop := Vector3(b.x, b.y, b.z) - dir * 2.5
		_incline(ramp, "Flight_%d" % k, start, stop, 5.0, 0.5, M_FLOOR)
		var mid := (a + b) * 0.5
		var outward := Vector3(
				signf(mid.x) if absf(mid.x) > 1.0 else 0.0,
				0,
				signf(mid.z) if absf(mid.z) > 1.0 else 0.0
		)
		_parapet(ramp, "FlightRail_%d" % k, start + outward * 2.3, stop + outward * 2.3)
	for i in range(1, FLIGHTS + 1):
		var c := _corner(i)
		_slab(
				ramp,
				"Landing_%d" % i,
				Vector3(c.x - 2.5, c.y - 0.5, c.z - 2.5),
				Vector3(c.x + 2.5, c.y, c.z + 2.5),
				M_FLOOR,
				&"scene_ground",
				true
		)
		var sx := signf(c.x)
		var sz := signf(c.z)
		var edge_x := c.x + sx * 2.3
		var edge_z := c.z + sz * 2.3
		_parapet(
				ramp,
				"LandingRailX_%d" % i,
				Vector3(edge_x, c.y, c.z - 2.5),
				Vector3(edge_x, c.y, c.z + 2.5)
		)
		_parapet(
				ramp,
				"LandingRailZ_%d" % i,
				Vector3(c.x - 2.5, c.y, edge_z),
				Vector3(c.x + 2.5, c.y, edge_z)
		)


# ---------- Arena ----------


func _build_arena(geo: Node3D, level: Node3D) -> void:
	var arena := _node(geo, "Arena")
	_slab(
			arena,
			"Floor",
			Vector3(-CORE, TOP_Y - 0.5, -CORE),
			Vector3(CORE, TOP_Y, CORE),
			M_FLOOR,
			&"scene_ground",
			true
	)
	_slab(
			arena,
			"WestStrip",
			Vector3(-OUTER, TOP_Y - 0.5, -CORE),
			Vector3(-CORE, TOP_Y, CORE),
			M_FLOOR,
			&"scene_ground",
			true
	)
	var inlay := MeshInstance3D.new()
	inlay.name = "FleshInlay"
	var disc := CylinderMesh.new()
	disc.top_radius = 12.5
	disc.bottom_radius = 12.5
	disc.height = 0.06
	disc.radial_segments = 48
	inlay.mesh = disc
	inlay.material_override = load(M_FLESH)
	inlay.position = Vector3(0, TOP_Y + 0.02, 0)
	_add(arena, inlay)
	inlay.add_to_group(&"scene_ground", true)
	var y := TOP_Y
	# Rim parapets: north, east and south of the core top; the west strip's outer and north edges.
	_parapet(arena, "RimN", Vector3(-CORE - 5.0, y, -CORE + 0.2), Vector3(CORE, y, -CORE + 0.2))
	_parapet(arena, "RimE", Vector3(CORE - 0.2, y, -CORE), Vector3(CORE - 0.2, y, CORE))
	_parapet(arena, "RimS", Vector3(-CORE + 0.2, y, CORE - 0.2), Vector3(CORE, y, CORE - 0.2))
	_parapet(arena, "RimW", Vector3(-OUTER + 0.2, y, -CORE), Vector3(-OUTER + 0.2, y, CORE))
	var pillars := _node(level, "Pillars")
	for i in 4:
		var c := CORNERS[i]
		var p := _instance(pillars, PILLAR, "Pillar_%d" % i, Vector3(c.x * 6.0, y, c.y * 6.0), 0.0)
		p.add_to_group(NAV_GROUP, true)
	# A broken spire stub in the NE corner (outside the fighting circle).
	_box(
			arena,
			"SpireStub",
			Vector3(3.0, 11.0, 3.0),
			Transform3D(
					Basis(Vector3(0.3, 1, 0.1).normalized(), 0.12),
					Vector3(10.5, y + 5.3, -10.5)
			),
			M_ASHLAR,
			&"",
			true
	)


func _bake(region: NavigationRegion3D) -> void:
	var nav := NavigationMesh.new()
	nav.agent_radius = 0.5
	nav.agent_height = 2.0
	nav.agent_max_climb = 0.3
	nav.cell_size = 0.25
	nav.cell_height = 0.25
	nav.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	nav.geometry_collision_mask = 1
	nav.geometry_source_geometry_mode = NavigationMesh.SOURCE_GEOMETRY_GROUPS_WITH_CHILDREN
	nav.geometry_source_group_name = NAV_GROUP
	region.navigation_mesh = nav
	region.bake_navigation_mesh(false)
	_counts["nav_polygons"] = nav.get_polygon_count()


# ---------- Hive layer ----------


func _blob(
		parent: Node,
		node_name: String,
		pos: Vector3,
		scale: Vector3,
		mat_path: String
) -> MeshInstance3D:
	var mesh := MeshInstance3D.new()
	mesh.name = node_name
	var sphere := SphereMesh.new()
	sphere.radius = 0.5
	sphere.height = 1.0
	sphere.radial_segments = 14
	sphere.rings = 7
	mesh.mesh = sphere
	mesh.material_override = load(mat_path)
	(
			mesh.transform
	) = Transform3D(Basis.from_scale(scale).rotated(Vector3.UP, _rng.randf() * TAU), pos)
	_add(parent, mesh)
	mesh.add_to_group(&"scene_surface", true)
	return mesh


func _build_hive(level: Node3D) -> void:
	var hive := _node(level, "Hive")
	# Flesh tendrils climbing the core faces.
	for i in 28:
		var side := i % 4
		var along := _rng.randf_range(-11.0, 11.0)
		var h := _rng.randf_range(6.0, 20.0)
		var w := _rng.randf_range(0.8, 1.8)
		var pos := Vector3.ZERO
		var size := Vector3(w, h, 0.5)
		match side:
			0:
				pos = Vector3(along, h * 0.5, CORE + 0.2)
			1:
				pos = Vector3(along, h * 0.5, -CORE - 0.2)
			2:
				pos = Vector3(CORE + 0.2, h * 0.5, along)
				size = Vector3(0.5, h, w)
			3:
				pos = Vector3(-CORE - 0.2, h * 0.5, along)
				size = Vector3(0.5, h, w)
		pos.y += _rng.randf_range(0.0, TOP_Y - h)
		_box(
				hive,
				"Tendril_%d" % i,
				size,
				Transform3D(Basis(Vector3.FORWARD, _rng.randf_range(-0.12, 0.12)), pos),
				M_FLESH,
				&"",
				false
		)
	# Fleshy growths on landings' inner corners and pustule clusters (small self-lit accents).
	for i in range(1, FLIGHTS + 1):
		var c := Vector3(CORNERS[i % 4].x * LANE, float(i) * RISE, CORNERS[i % 4].y * LANE)
		var inner := Vector3(signf(c.x) * (CORE + 0.6), c.y, signf(c.z) * (CORE + 0.6))
		_blob(hive, "Growth_%d" % i, inner + Vector3(0, 0.6, 0), Vector3(1.6, 1.6, 1.3), M_FLESH)
		for j in 3:
			var off := Vector3(
					_rng.randf_range(-0.8, 0.8),
					_rng.randf_range(0.9, 2.2),
					_rng.randf_range(-0.8, 0.8)
			)
			_blob(
					hive,
					"Pod_%d_%d" % [i, j],
					inner + off,
					Vector3.ONE * _rng.randf_range(0.25, 0.45),
					M_POD
			)
	# Hive ribs arching inward over the arena rim (the "hive wall" ring of §18.3).
	for i in 10:
		var ang := TAU * float(i) / 10.0 + 0.2
		var r := 13.6
		var base := Vector3(cos(ang) * r, TOP_Y, sin(ang) * r)
		if base.x < -CORE + 1.0 and absf(base.z) < CORE:
			base.x = -OUTER + 0.6
		var tilt := Basis(Vector3(-sin(ang), 0, cos(ang)), -0.32)
		_box(
				hive,
				"Rib_%d" % i,
				Vector3(0.9, 7.5, 0.9),
				Transform3D(tilt, base + tilt.y * 3.6),
				M_FLESH,
				&"",
				false
		)
		_blob(hive, "RibPod_%d" % i, base + Vector3(0, 0.5, 0), Vector3(1.2, 0.8, 1.2), M_FLESH)
	# Plaza: flesh mounds against the walls and the tower foot.
	for i in 10:
		var ang := TAU * float(i) / 10.0
		var pos := Vector3(cos(ang) * 33.0, 0.2, sin(ang) * 33.0)
		_blob(
				hive,
				"Mound_%d" % i,
				pos,
				Vector3(_rng.randf_range(3.0, 5.0), 1.6, _rng.randf_range(2.5, 4.0)),
				M_FLESH
		)


# ---------- Backdrop: the burning city ----------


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
	_slab(
			back,
			"Lowland",
			Vector3(-260, -1.2, -260),
			Vector3(260, -0.15, 260),
			M_ASH,
			&"scene_ground",
			false
	)
	for i in 54:
		var ang := TAU * float(i) / 54.0 + _rng.randf_range(-0.04, 0.04)
		var r := _rng.randf_range(70.0, 170.0)
		var w := _rng.randf_range(10.0, 26.0)
		var h := _rng.randf_range(10.0, 48.0)
		var pos := Vector3(cos(ang) * r, h * 0.5 - 0.2, sin(ang) * r)
		_box(
				back,
				"Block_%d" % i,
				Vector3(w, h, _rng.randf_range(10.0, 24.0)),
				Transform3D(Basis(Vector3.UP, -ang), pos),
				M_CITY,
				&"",
				false
		)
		if i % 3 == 0:
			var card := _fire_card(
					back,
					"Fire_%d" % i,
					Vector3(pos.x, h - 0.3, pos.z) * 0.98,
					Vector2(w * 0.8, w * 0.6)
			)
			card.rotation.y = -ang + PI * 0.5
	for i in 8:
		var ang := TAU * float(i) / 8.0 + 0.3
		var omni := OmniLight3D.new()
		omni.name = "CityGlow_%d" % i
		omni.position = Vector3(cos(ang) * 95.0, 18.0, sin(ang) * 95.0)
		omni.light_color = Color(1.0, 0.45, 0.15)
		omni.light_energy = 3.0
		omni.omni_range = 60.0
		omni.shadow_enabled = false
		_add(back, omni)


# ---------- Lighting / environment ----------


func _place_lighting(level: Node3D) -> void:
	var lights := _node(level, "V2Lights")
	var moon := DirectionalLight3D.new()
	moon.name = "Moon"
	var toward := Vector3(0.35, 0.6, 0.72).normalized()
	moon.transform = Transform3D(Basis.looking_at(-toward, Vector3.UP), Vector3(0, 60, 0))
	moon.light_color = Color(0.7, 0.66, 1.0)
	moon.light_energy = 0.5
	moon.shadow_enabled = true
	moon.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	moon.directional_shadow_max_distance = 80.0
	_add(lights, moon)
	var braziers: Array[Vector3] = [Vector3(-6, 0, 28), Vector3(14, 0, 26), Vector3(-24, 0, 24)]
	for i in range(1, FLIGHTS + 1):
		var c := _corner(i)
		braziers.append(Vector3(c.x - signf(c.x) * 1.6, c.y, c.z - signf(c.z) * 1.6))
	for i in braziers.size():
		_brazier(lights, "Brazier_%d" % i, braziers[i])
	# Cold violet hive light from the pustules (arena rim and mid-tower).
	var hive_lights: Array[Vector3] = [
		Vector3(-11, TOP_Y + 1.5, 11),
		Vector3(11, TOP_Y + 1.5, -11),
		Vector3(11, TOP_Y + 1.5, 11),
		Vector3(-14, TOP_Y + 1.5, -10),
		Vector3(0, 12, CORE + 1.5),
		Vector3(CORE + 1.5, 8, 0),
	]
	# Readability (D-40b brightness pass, M1 / M3 grey mean ~33-37): a violet hive glow over the
	# middle of every flight so the ramp lane never falls into the dark between corner braziers.
	for k in range(1, FLIGHTS + 1):
		var mid := (_corner(k - 1) + _corner(k)) * 0.5
		hive_lights.append(Vector3(mid.x * 0.92, mid.y + 3.2, mid.z * 0.92))
	for i in hive_lights.size():
		var omni := OmniLight3D.new()
		omni.name = "HiveGlow_%d" % i
		omni.position = hive_lights[i]
		omni.light_color = Color(0.85, 0.3, 0.95)
		omni.light_energy = 1.6
		omni.omni_range = 10.0
		_add(lights, omni)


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
	env.ambient_light_color = Color(0.26, 0.2, 0.32)
	env.ambient_light_energy = 0.55
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.glow_enabled = true
	env.glow_intensity = 0.7
	env.glow_bloom = 0.05
	env.glow_hdr_threshold = 0.9
	env.fog_enabled = true
	env.fog_light_color = Color(0.14, 0.08, 0.13)
	env.fog_density = 0.004
	env.fog_sky_affect = 0.0
	world_env.environment = env
	_add(level, world_env)


# ---------- Gameplay nodes ----------


func _place_gameplay(level: Node3D) -> void:
	var way := _node(level, "Waypoints")
	_marker(way, "TowerFoot", Vector3(LANE, 0.0, LANE + 1.0))
	for i in range(1, FLIGHTS + 1):
		_marker(way, "L%d" % i, _corner(i))
	_marker(way, "ArenaCenter", Vector3(0, TOP_Y, 0))
	var cps := _node(level, "Checkpoints")
	_marker(cps, "CP1", _corner(3) + Vector3(0, 0.05, 0), PI * 0.5)
	_marker(cps, "CP2", _corner(6) + Vector3(0, 0.05, 0), PI)
	_marker(cps, "CP3", Vector3(-LANE, TOP_Y + 0.05, 9.0), -PI * 0.5)
	var spawns := _node(level, "SpawnPoints")
	var plaza: Array[Vector3] = [
		Vector3(-6, 0, 18.5),
		Vector3(-2, 0, 19.5),
		Vector3(2, 0, 19.0),
		Vector3(6, 0, 18.5),
		Vector3(-10, 0, 21),
		Vector3(10, 0, 21),
	]
	for i in plaza.size():
		_marker(spawns, "Plaza_%d" % i, plaza[i]).add_to_group(&"v2s_plaza_spawn", true)
	# Ramp segments: [name, position, kind, segment].
	var ramp: Array = [
		["S1_X0", _corner(2) + Vector3(0, 0.1, 1.5), &"xeno", 1],
		["S1_X1", _corner(2) + Vector3(1.0, 0.1, -1.0), &"xeno", 1],
		["S1_X2", _corner(2) + Vector3(-1.0, 0.1, 0.0), &"xeno", 1],
		["S1_X3", _corner(1) + Vector3(0, 0.1, -1.5), &"xeno", 1],
		["S1_S0", _corner(3) + Vector3(0.8, 0.1, 0.8), &"spitter", 1],
		["S1_S1", _corner(3) + Vector3(-0.8, 0.1, 0.8), &"spitter", 1],
		["S2_B0", _corner(6) + Vector3(0.5, 0.1, 0.5), &"bloater", 2],
		["S2_B1", _corner(6) + Vector3(-0.5, 0.1, 1.5), &"bloater", 2],
		["S2_X0", _corner(5) + Vector3(0, 0.1, -1.0), &"xeno", 2],
		["S2_X1", _corner(5) + Vector3(1.0, 0.1, 0.5), &"xeno", 2],
		["S2_X2", _corner(4) + Vector3(-1.0, 0.1, 0.0), &"xeno", 2],
		["S2_W0", Vector3(-OUTER - 3.0, 16.0, 0.0), &"winged", 2],
		["S3_E0", _corner(8) + Vector3(0, 0.1, 0), &"elite", 3],
		["S3_W0", Vector3(OUTER + 3.0, 22.0, -4.0), &"winged", 3],
		["S3_W1", Vector3(OUTER + 3.0, 24.0, 6.0), &"winged", 3],
		["S3_S0", Vector3(-9.0, TOP_Y + 0.1, 10.5), &"spitter", 3],
		["S3_S1", Vector3(-4.0, TOP_Y + 0.1, 10.5), &"spitter", 3],
		["S3_X0", _corner(7) + Vector3(0, 0.1, 1.0), &"xeno", 3],
		["S3_X1", _corner(7) + Vector3(-1.0, 0.1, -0.5), &"xeno", 3],
	]
	for r in ramp:
		var m := _marker(spawns, String(r[0]), r[1])
		m.add_to_group(&"v2s_ramp_spawn", true)
		m.set_meta(&"kind", r[2])
		m.set_meta(&"segment", r[3])
	for i in 8:
		var ang := TAU * float(i) / 8.0 + 0.39
		_marker(
				spawns,
				"Ring_%d" % i,
				Vector3(cos(ang) * 10.5, TOP_Y + 0.1, sin(ang) * 10.5)
		).add_to_group(&"v2s_ring_spawn", true)
	_marker(spawns, "Witch", Vector3(0, TOP_Y, -4.0))
	_node(level, "Encounters")
	var mission := Node.new()
	mission.name = "Mission"
	mission.set_script(load("res://game/v2/spire/spire_mission.gd"))
	_add(level, mission)


func _place_pickups(level: Node3D) -> void:
	var holder := _node(level, "Pickups")
	var items: Array = [
		[AMMO, Vector3(-12, 0, 30)],
		[HEALTH, Vector3(18, 0, 30)],
		[AMMO, _corner(2) + Vector3(1.2, 0, 1.2)],
		[HEALTH, _corner(3) + Vector3(-1.2, 0, 1.2)],
		[AMMO, _corner(5) + Vector3(1.2, 0, -1.2)],
		[HEALTH, _corner(6) + Vector3(1.2, 0, 1.2)],
		[AMMO, _corner(7) + Vector3(-1.2, 0, 1.2)],
		[HEALTH, _corner(8) + Vector3(-1.2, 0, -1.2)],
		[AMMO, Vector3(-LANE, TOP_Y, 4.0)],
		[HEALTH, Vector3(-LANE, TOP_Y, -6.0)],
	]
	for i in items.size():
		_instance(holder, String(items[i][0]), "Item_%d" % i, items[i][1], 0.0)


## Warm-up spot inside the tower core, south face: in view from the spawn but behind the wall.
func _place_prewarm(level: Node3D) -> void:
	_marker(level, "Prewarm", Vector3(0.0, 1.0, CORE - 2.0))


func _place_load_stager(level: Node3D) -> void:
	var stager := Node.new()
	stager.name = "LoadStager"
	stager.set_script(load("res://game/v2/spire/spire_load_stager.gd"))
	# The ramp flights and the arena are out of view from the spawn: revealed first (collision and
	# navigation are unaffected, visibility only), then the hive dressing, pillars and backdrop.
	var stages: Array[NodePath] = [
		NodePath("Generated/Navigation/Geometry/Ramp"),
		NodePath("Generated/Navigation/Geometry/Arena"),
		NodePath("Hive"),
		NodePath("Pillars"),
		NodePath("Backdrop"),
	]
	for child in level.get_node("Pickups").get_children():
		stages.append(NodePath("Pickups/" + String(child.name)))
	stager.set(&"stages", stages)
	stager.set(&"prewarm", NodePath("Prewarm"))
	stager.set(&"preload_paths", PackedStringArray(PRELOAD_SCENES))
	_add(level, stager)


func _finish(ok: bool, data: Dictionary) -> void:
	var out := OS.get_environment("CHECK_OUT")
	if not out.is_empty():
		var file := FileAccess.open(out.path_join("result.json"), FileAccess.WRITE)
		file.store_string(JSON.stringify({ "ok": ok, "data": data }))
		file.close()
	print("V2_SPIRE_BUILD_RESULT ok=%s data=%s" % [ok, JSON.stringify(data)])
	quit()
