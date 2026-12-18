extends RefCounted
## SQ-MAP2 "工业数据港" layout and procedural props (design.md §7 row 2): five concrete quays over a
## cyan data sea, boardwalks between them, container yards as cover and ramps, gantry cranes and
## cooling towers with white steam, warm afternoon light.
##
## The quays themselves are built by island_builder from build_squad_maps.gd, which saves the chunk
## scenes and bakes navigation. This module owns the data-port layout tables and the props/background
## trees. It is called like the arena helper: `build_dataport.gd` -> build_* (b) with the SceneTree
## builder, which exposes child()/mesh_node()/save_res()/add_environment(). Every node is parented
## into the map through `b.child()`, so ownership is assigned the same way map 1 does it.

const IB := preload("res://game/squad/maps/common/island_builder.gd")
const DIR := "res://game/squad/maps/map02_dataport"
## 20 ft container: length x height x width (m).
const CONTAINER := Vector3(6.06, 2.6, 2.44)
const BRIDGE_WIDTH := 7.0
const LANDING_INSET := 4.0
const KILL_Y := -25.0


# ---------------------------------------------------------------- layout data

static func islands() -> Array[Dictionary]:
	var list: Array[Dictionary] = [
		{"id": "main", "center": Vector2(0, 0), "radius": 40.0, "height": 0.0, "wobble": 0.05,
			"seed": 211, "bumps": 0.14, "droop": 0.35, "depth": 26.0, "tip": 0.16,
			"flat": [[Vector2(0, 0), 39.0]],
			"plazas": [[Vector2(0, -8), 8.0]],
			"paths": [[Vector2(-26, 8), Vector2(26, 8), 6.0], [Vector2(-4, 30), Vector2(-4, -28), 5.0]]},
		{"id": "north", "center": Vector2(-28, -74), "radius": 26.0, "height": 1.0, "wobble": 0.06,
			"seed": 221, "bumps": 0.12, "droop": 0.35, "depth": 22.0, "tip": 0.15,
			"flat": [[Vector2(-28, -74), 25.0]],
			"plazas": [[Vector2(-28, -74), 7.0]]},
		{"id": "southeast", "center": Vector2(58, 58), "radius": 26.0, "height": -1.0, "wobble": 0.06,
			"seed": 231, "bumps": 0.12, "droop": 0.35, "depth": 22.0, "tip": 0.15,
			"flat": [[Vector2(58, 58), 25.0]],
			"plazas": [[Vector2(58, 58), 7.0]]},
		{"id": "west_pier", "center": Vector2(-72, -22), "radius": 17.0, "height": 2.0, "wobble": 0.07,
			"seed": 241, "bumps": 0.1, "droop": 0.3, "depth": 16.0, "tip": 0.15,
			"flat": [[Vector2(-72, -22), 16.0]]},
		{"id": "east_pier", "center": Vector2(76, -6), "radius": 16.0, "height": 1.0, "wobble": 0.07,
			"seed": 251, "bumps": 0.1, "droop": 0.3, "depth": 15.0, "tip": 0.15,
			"flat": [[Vector2(76, -6), 15.0]]},
		# Raised container-crane deck (jump-pad route, the map's height-difference path).
		{"id": "crane_deck", "center": Vector2(26, -30), "radius": 9.0, "height": 8.0, "wobble": 0.08,
			"seed": 261, "bumps": 0.06, "droop": 0.2, "depth": 9.0, "tip": 0.7,
			"flat": [[Vector2(26, -30), 8.0]],
			"plazas": [[Vector2(26, -30), 5.0]]},
	]
	for spec in list:
		_edge_band(spec, 3.0, 2.4, 16)
	return list


## Boardwalk pairs (island ids). Every outer quay has two routes (SQ-MAP-COMMON).
static func bridge_pairs() -> Array:
	return [
		["main", "north"], ["main", "southeast"], ["main", "west_pier"], ["main", "east_pier"],
		["north", "west_pier"], ["east_pier", "southeast"],
	]


static func kill_y() -> float:
	return KILL_Y


static func island_by_id(islands: Array[Dictionary], id: String) -> Dictionary:
	for spec in islands:
		if String(spec["id"]) == id:
			return spec
	return {}


## Highest walkable top at XZ over every island whose outline contains it (matches map 1's use).
static func ground_height(islands: Array[Dictionary], p: Vector2) -> float:
	var best: float = -1000.0
	for spec in islands:
		if IB.contains(spec, p):
			best = maxf(best, IB.height_at(spec, p))
	return best


## Appends a hazard band along an island's outline (paving mask -> painted warning stripes).
static func _edge_band(spec: Dictionary, inset: float, width: float, segs: int) -> void:
	var paths: Array = spec.get("paths", [])
	var c: Vector2 = spec["center"]
	var prev: Vector2 = Vector2.ZERO
	for i in segs + 1:
		var ang: float = TAU * float(i) / float(segs)
		var p: Vector2 = c + Vector2(cos(ang), sin(ang)) * maxf(IB.radius_at(spec, ang) - inset, 1.0)
		if i > 0:
			paths.append([prev, p, width])
		prev = p
	spec["paths"] = paths


## Adds landing flats and cargo lanes to the island specs; returns boardwalk polylines.
static func plan_bridges(islands: Array[Dictionary]) -> Array[Dictionary]:
	var bridges: Array[Dictionary] = []
	for pair: Array in bridge_pairs():
		var a: Dictionary = island_by_id(islands, pair[0])
		var b: Dictionary = island_by_id(islands, pair[1])
		var ca: Vector2 = a["center"]
		var cb: Vector2 = b["center"]
		var la: Vector2 = IB.edge_point(a, cb, LANDING_INSET)
		var lb: Vector2 = IB.edge_point(b, ca, LANDING_INSET)
		var ea: Vector2 = IB.edge_point(a, cb, 0.0)
		var eb: Vector2 = IB.edge_point(b, ca, 0.0)
		for item: Array in [[a, la, ca], [b, lb, cb]]:
			var spec: Dictionary = item[0]
			var flat: Array = spec.get("flat", [])
			flat.append([item[1], 5.0])
			spec["flat"] = flat
			var paths: Array = spec.get("paths", [])
			paths.append([item[2], item[1], 6.0])
			spec["paths"] = paths
		bridges.append({"name": "Boardwalk_%s_%s" % [pair[0], pair[1]], "a": a, "b": b,
				"la": la, "lb": lb, "ea": ea, "eb": eb})
	return bridges


## [name, x, z, yaw degrees, meta] — the same marker contract as map 1 (squad_map.gd).
static func markers() -> Array:
	return [
		["SquadStart_1", 0.0, 30.0, 180.0, {}],
		["SquadStart_2", -70.0, -20.0, 90.0, {}],
		["SquadStart_3", 74.0, -4.0, -90.0, {}],
		["TeleporterSite_1", -28.0, -74.0, 0.0, {}],
		["TeleporterSite_2", 58.0, 58.0, 0.0, {}],
		["TeleporterSite_3", -72.0, -22.0, 0.0, {}],
		["ChestSpot_01", 24.0, 10.0, 0.0, {"kind": "small"}],
		["ChestSpot_02", -6.0, 16.0, 0.0, {"kind": "small"}],
		["ChestSpot_03", -26.0, 4.0, 0.0, {"kind": "small"}],
		["ChestSpot_04", -12.0, -20.0, 0.0, {"kind": "small"}],
		["ChestSpot_05", 16.0, -16.0, 0.0, {"kind": "small"}],
		["ChestSpot_06", -28.0, -60.0, 0.0, {"kind": "small"}],
		["ChestSpot_07", -16.0, -80.0, 0.0, {"kind": "small"}],
		["ChestSpot_08", 46.0, 50.0, 0.0, {"kind": "small"}],
		["ChestSpot_09", 68.0, 66.0, 0.0, {"kind": "small"}],
		["ChestSpot_10", -72.0, -14.0, 0.0, {"kind": "small"}],
		["ChestSpot_11", 76.0, -2.0, 0.0, {"kind": "small"}],
		["ChestSpot_12", 84.0, 4.0, 0.0, {"kind": "small"}],
		["ChestSpot_13", 10.0, -6.0, 0.0, {"kind": "large"}],
		["ChestSpot_14", -28.0, -88.0, 0.0, {"kind": "large"}],
		["ChestSpot_15", 66.0, 44.0, 0.0, {"kind": "large"}],
		["ShrineSpot_1", -20.0, -16.0, 30.0, {"kind": "chance"}],
		["ShrineSpot_2", 48.0, 68.0, -40.0, {"kind": "chance"}],
		["ShrineSpot_3", 22.0, -22.0, 60.0, {"kind": "combat"}],
		["ShrineSpot_4", -80.0, -26.0, -60.0, {"kind": "combat"}],
		["SupplySpot_1", -16.0, 4.0, 0.0, {}],
		["SupplySpot_2", -28.0, -66.0, 0.0, {}],
		["SupplySpot_3", 74.0, 4.0, 0.0, {}],
		["SpawnZone_1", -22.0, 18.0, 0.0, {"radius": 10.0}],
		["SpawnZone_2", 24.0, 22.0, 0.0, {"radius": 9.0}],
		["SpawnZone_3", -24.0, -10.0, 0.0, {"radius": 10.0}],
		["SpawnZone_4", -28.0, -74.0, 0.0, {"radius": 14.0}],
		["SpawnZone_5", 58.0, 58.0, 0.0, {"radius": 14.0}],
		["SpawnZone_6", -72.0, -22.0, 0.0, {"radius": 9.0}],
		["SpawnZone_7", 76.0, -6.0, 0.0, {"radius": 9.0}],
		["SpawnZone_8", 0.0, -30.0, 0.0, {"radius": 9.0}],
	]


## Container yard: [x, z, yaw degrees, stack levels, palette 0..2]. Cover clusters sit next to the
## three teleporter sites and along the quay cargo lanes.
static func container_yard() -> Array:
	return [
		# main quay cargo rows (cover for the centre lane)
		[-22.0, 16.0, 4.0, 1, 0], [-15.6, 16.0, 4.0, 1, 1], [-9.2, 16.0, 4.0, 1, 2],
		[20.0, 18.0, 176.0, 1, 1], [26.4, 18.0, 176.0, 1, 0],
		[-24.0, -4.0, 92.0, 2, 2], [-24.0, -10.6, 92.0, 1, 0], [-24.0, -17.2, 92.0, 1, 1],
		[18.0, -34.0, 8.0, 1, 0], [12.0, -34.0, 8.0, 1, 2],
		[-6.0, -30.0, 90.0, 1, 1], [-6.0, -36.6, 90.0, 1, 0],
		[30.0, 6.0, 2.0, 1, 2], [24.0, 30.0, -12.0, 2, 0],
		[34.0, -14.0, 0.0, 1, 1],
		# north quay (node-fight cover, >= 3 covers)
		[-40.0, -68.0, 20.0, 1, 0], [-40.0, -74.6, 20.0, 1, 2], [-16.0, -66.0, -20.0, 1, 1],
		[-16.0, -72.6, -20.0, 2, 0],
		# southeast quay
		[46.0, 62.0, 100.0, 1, 2], [46.0, 68.6, 100.0, 1, 0], [70.0, 62.0, -80.0, 1, 1],
		[70.0, 68.6, -80.0, 1, 2],
		# west pier
		[-78.0, -14.0, 90.0, 1, 1], [-78.0, -20.6, 90.0, 1, 0],
		# east pier
		[82.0, -12.0, 90.0, 1, 2], [82.0, -5.4, 90.0, 1, 1],
	]


# ---------------------------------------------------------------- props

## Builds the map's "Props" node (direct child, group squad_nav_source): container yards, the
## container ramp, gantry cranes, quay cooling towers and the crane-deck jump pad.
static func build_props(b: Object, map: Node3D, islands: Array[Dictionary], mats: Dictionary) -> Node3D:
	var props: Node3D = b.call(&"child", map, Node3D.new(), "Props")
	props.add_to_group(&"squad_nav_source", true)
	var palettes: Array[Material] = [mats["container_orange"], mats["container_teal"], mats["container_blue"]]
	var n: int = 0
	for row: Array in container_yard():
		var p := Vector2(float(row[0]), float(row[1]))
		var base: float = ground_height(islands, p)
		if base < -100.0:
			continue
		for lvl in int(row[3]):
			n += 1
			_container(b, props, palettes[int(row[4])], p, base + float(lvl) * CONTAINER.y, float(row[2]), n)
	# container ramp up to the first stack top near (34, -14)
	_ramp(b, props, mats["steel"], Vector2(30.4, -14.0),
			ground_height(islands, Vector2(30.4, -14.0)), Vector2(3.4, 0.0), CONTAINER.y)
	# gantry cranes (龙门吊)
	var gantry_rows: Array = [[-26.0, -8.0, 0.0], [20.0, -14.0, 0.0], [-28.0, -70.0, 24.0], [58.0, 62.0, -18.0]]
	for i in gantry_rows.size():
		var row: Array = gantry_rows[i]
		_gantry(b, props, mats, Vector2(float(row[0]), float(row[1])),
				ground_height(islands, Vector2(float(row[0]), float(row[1]))), float(row[2]), i + 1)
	# quay cooling towers with white steam
	_cooling_tower(b, props, mats, Vector2(34.0, 26.0), ground_height(islands, Vector2(34.0, 26.0)), 8.0)
	_cooling_tower(b, props, mats, Vector2(-28.0, -86.0), ground_height(islands, Vector2(-28.0, -86.0)), 8.0)
	# jump pad onto the raised crane deck
	var pad_xz := Vector2(16.0, -22.0)
	var pad_y: float = ground_height(islands, pad_xz)
	var pad: Node3D = (load("res://game/squad/maps/common/JumpPad.tscn") as PackedScene).instantiate(PackedScene.GEN_EDIT_STATE_INSTANCE) as Node3D
	pad.name = "JumpPad_CraneDeck"
	pad.position = Vector3(pad_xz.x, pad_y, pad_xz.y)
	var deck: Dictionary = island_by_id(islands, "crane_deck")
	var top_xz := Vector2(24.0, -28.0)
	var top_y: float = IB.height_at(deck, top_xz)
	pad.set(&"target_offset", Vector3(top_xz.x - pad_xz.x, top_y - pad_y, top_xz.y - pad_xz.y))
	props.add_child(pad)
	pad.owner = map
	var link := NavigationLink3D.new()
	link.name = "JumpPadLink"
	link.bidirectional = true
	link.start_position = Vector3(pad_xz.x, pad_y, pad_xz.y)
	link.end_position = Vector3(top_xz.x, top_y, top_xz.y)
	props.add_child(link)
	link.owner = map
	return props


static func _container(b: Object, parent: Node, mat: Material, p: Vector2, bottom_y: float, yaw: float, index: int) -> void:
	var body := StaticBody3D.new()
	b.call(&"child", parent, body, "Container_%02d" % index)
	body.position = Vector3(p.x, bottom_y + CONTAINER.y * 0.5, p.y)
	body.rotation_degrees.y = yaw
	var mesh := BoxMesh.new()
	mesh.size = CONTAINER
	mesh.material = mat
	b.call(&"mesh_node", body, "Mesh", mesh, "")
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = CONTAINER
	col.shape = shape
	b.call(&"child", body, col, "Shape")


## Inclined slab from `from_xz` rising `rise` metres along `dir` (XZ), 3 m wide, 4 m run.
static func _ramp(b: Object, parent: Node, mat: Material, from_xz: Vector2, ground_y: float, dir: Vector2, rise: float) -> void:
	var run: float = 4.0
	var length: float = sqrt(run * run + rise * rise)
	var body := StaticBody3D.new()
	b.call(&"child", parent, body, "ContainerRamp")
	var yaw: float = atan2(dir.y, dir.x)
	var pitch: float = atan2(rise, run)
	body.rotation = Vector3(0.0, -yaw, pitch)
	body.position = Vector3(from_xz.x + dir.x * run * 0.5, ground_y + rise * 0.5, from_xz.y + dir.y * run * 0.5)
	var mesh := BoxMesh.new()
	mesh.size = Vector3(length, 0.4, 3.0)
	mesh.material = mat
	b.call(&"mesh_node", body, "Mesh", mesh, "")
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(length, 0.4, 3.0)
	col.shape = shape
	b.call(&"child", body, col, "Shape")


## Portal gantry crane: four legs, two top girders, a trolley and a hanging spreader.
static func _gantry(b: Object, parent: Node, mats: Dictionary, center: Vector2, ground_y: float, yaw: float, index: int) -> void:
	var root := Node3D.new()
	b.call(&"child", parent, root, "GantryCrane_%02d" % index)
	root.position = Vector3(center.x, ground_y, center.y)
	root.rotation_degrees.y = yaw
	var steel: Material = mats["steel"]
	var hazard: Material = mats["hazard"]
	var leg_h: float = 14.0
	var span: float = 24.0
	var k: int = 0
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			k += 1
			_box(b, root, steel, Vector3(sx * span * 0.5, leg_h * 0.5, sz * 3.0), Vector3(1.4, leg_h, 1.4), "Leg_%d" % k)
	_box(b, root, hazard, Vector3(0.0, leg_h + 0.9, -3.0), Vector3(span + 3.0, 1.8, 1.6), "Girder_Front")
	_box(b, root, hazard, Vector3(0.0, leg_h + 0.9, 3.0), Vector3(span + 3.0, 1.8, 1.6), "Girder_Back")
	_box(b, root, steel, Vector3(2.0, leg_h + 0.9, 0.0), Vector3(3.0, 2.0, 7.0), "Trolley")
	_box(b, root, steel, Vector3(2.0, leg_h - 2.5, 0.0), Vector3(2.4, 3.0, 2.4), "Spreader")
	_box(b, root, hazard, Vector3(2.0, leg_h - 5.5, 0.0), Vector3(2.0, 3.0, 2.0), "Container")


## Hyperboloid-ish concrete cooling tower with drifting white steam above it.
static func _cooling_tower(b: Object, parent: Node, mats: Dictionary, center: Vector2, ground_y: float, height: float) -> void:
	var root := Node3D.new()
	b.call(&"child", parent, root, "CoolingTower_%d_%d" % [int(center.x), int(center.y)])
	root.position = Vector3(center.x, ground_y, center.y)
	var shell := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 6.0
	cyl.bottom_radius = 9.0
	cyl.height = height
	cyl.radial_segments = 24
	cyl.rings = 1
	shell.mesh = cyl
	shell.material_override = mats["concrete"]
	shell.position = Vector3(0.0, height * 0.5, 0.0)
	b.call(&"child", root, shell, "Shell")
	shell.add_to_group(&"scene_surface", true)
	var rim := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 5.6
	torus.outer_radius = 6.4
	rim.mesh = torus
	rim.material_override = mats["concrete"]
	rim.position = Vector3(0.0, height, 0.0)
	b.call(&"child", root, rim, "Rim")
	_steam(b, root, mats, height, 6.0, 3.4)


## Drifting white steam puffs above a structure (presentation only).
static func _steam(b: Object, parent: Node, mats: Dictionary, base_y: float, spacing: float, radius: float) -> void:
	var steam := Node3D.new()
	b.call(&"child", parent, steam, "Steam")
	steam.set_script(load("res://game/squad/maps/common/drift.gd"))
	var sphere := SphereMesh.new()
	sphere.radius = radius
	sphere.height = radius * 2.0
	for i in 3:
		var puff := MeshInstance3D.new()
		puff.mesh = sphere
		puff.material_override = mats["steam"]
		puff.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		puff.position = Vector3(-spacing * 0.35 + float(i) * spacing * 0.4, base_y + 3.0 + float(i) * 1.5, -spacing * 0.15 + float(i) * spacing * 0.18)
		puff.scale = Vector3.ONE * (1.0 + float(i) * 0.2)
		b.call(&"child", steam, puff, "Puff_%d" % (i + 1))


## A steel/painted box with its own collision body.
static func _box(b: Object, parent: Node, mat: Material, at: Vector3, size: Vector3, name: String) -> void:
	var body := StaticBody3D.new()
	b.call(&"child", parent, body, name)
	body.position = at
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh.material = mat
	b.call(&"mesh_node", body, "Mesh", mesh, "")
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	col.shape = shape
	b.call(&"child", body, col, "Shape")


# ---------------------------------------------------------------- background

## Builds the map's "Background" node (direct child): the cyan data sea, drifting containers, far
## quays, far gantry cranes and distant cooling towers.
static func build_background(b: Object, islands: Array[Dictionary], mats: Dictionary) -> Node3D:
	# Saved as its own scene: build detached so every descendant ends up owned by the Background root.
	var bg := Node3D.new()
	bg.name = "Background"
	var rng := RandomNumberGenerator.new()
	rng.seed = 90210
	var palettes: Array[Material] = [mats["container_orange"], mats["container_teal"], mats["container_blue"]]
	var sea_y: float = -2.5
	# ---- sea: independent water mesh, metre UVs + depth in UV2, drift axis in vertex colour
	var sea: Node3D = b.call(&"child", bg, Node3D.new(), "Sea")
	var water: ArrayMesh = _water_mesh(900.0, 90, sea_y, 9.0)
	water = b.call(&"save_res", water, DIR + "/chunks/meshes/sea.res") as ArrayMesh
	var sea_inst := MeshInstance3D.new()
	sea_inst.mesh = water
	sea_inst.material_override = mats["sea"]
	sea_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	b.call(&"child", sea, sea_inst, "Surface")
	# ---- drifting containers on the sea
	var drift: Node3D = b.call(&"child", bg, Node3D.new(), "DriftingCargo")
	drift.set_script(load("res://game/squad/maps/common/drift.gd"))
	for i in 10:
		var ang: float = rng.randf_range(0.0, TAU)
		var p2 := Vector2(cos(ang), sin(ang)) * rng.randf_range(70.0, 190.0)
		if ground_height(islands, p2) > -100.0:
			p2 *= 1.7
		var inst := MeshInstance3D.new()
		var mesh := BoxMesh.new()
		mesh.size = CONTAINER
		mesh.material = palettes[i % palettes.size()]
		inst.mesh = mesh
		inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		inst.position = Vector3(p2.x, sea_y + 1.0, p2.y)
		inst.rotation.y = rng.randf_range(0.0, PI)
		b.call(&"child", drift, inst, "Cargo_%02d" % (i + 1))
	# ---- far quays with container rows
	var far: Node3D = b.call(&"child", bg, Node3D.new(), "FarQuays")
	for i in 6:
		var ang: float = TAU * (float(i) + 0.35) / 6.0
		var center := Vector2(cos(ang), sin(ang)) * rng.randf_range(130.0, 210.0)
		var slab := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(rng.randf_range(40.0, 70.0), 3.0, rng.randf_range(24.0, 40.0))
		slab.mesh = box
		slab.material_override = mats["concrete"]
		slab.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		slab.position = Vector3(center.x, sea_y + 1.5, center.y)
		slab.rotation.y = rng.randf_range(0.0, PI)
		b.call(&"child", far, slab, "Quay_%02d" % (i + 1))
		slab.add_to_group(&"scene_surface", true)
		for j in 5:
			var c := MeshInstance3D.new()
			var cm := BoxMesh.new()
			cm.size = CONTAINER
			cm.material = palettes[(i + j) % palettes.size()]
			c.mesh = cm
			c.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			c.position = Vector3(center.x + rng.randf_range(-18.0, 18.0), sea_y + 4.3,
					center.y + rng.randf_range(-10.0, 10.0))
			c.rotation.y = slab.rotation.y
			b.call(&"child", far, c, "Quay_%02d_Cargo_%02d" % [i + 1, j + 1])
	# ---- far gantry crane silhouettes
	var cranes: Node3D = b.call(&"child", bg, Node3D.new(), "FarCranes")
	for i in 3:
		var ang: float = TAU * (float(i) + 0.7) / 3.0 + 0.4
		var center := Vector2(cos(ang), sin(ang)) * rng.randf_range(150.0, 200.0)
		var crate := Node3D.new()
		b.call(&"child", cranes, crate, "Crane_%02d" % (i + 1))
		crate.position = Vector3(center.x, sea_y + 3.0, center.y)
		crate.rotation_degrees.y = rng.randf_range(0.0, 180.0)
		var h: float = 22.0
		var s: float = 36.0
		var k: int = 0
		for sx: float in [-1.0, 1.0]:
			for sz: float in [-1.0, 1.0]:
				k += 1
				var leg := MeshInstance3D.new()
				var lm := BoxMesh.new()
				lm.size = Vector3(1.6, h, 1.6)
				leg.mesh = lm
				leg.material_override = mats["steel"]
				leg.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				leg.position = Vector3(sx * s * 0.5, h * 0.5, sz * 4.0)
				b.call(&"child", crate, leg, "Leg_%d" % k)
		var beam := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(s + 4.0, 2.2, 2.0)
		beam.mesh = bm
		beam.material_override = mats["hazard"]
		beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		beam.position = Vector3(0.0, h + 1.0, 0.0)
		b.call(&"child", crate, beam, "Beam")
	# ---- distant cooling towers with steam
	var towers: Node3D = b.call(&"child", bg, Node3D.new(), "CoolingTowers")
	for i in 3:
		var ang: float = TAU * (float(i) + 0.15) / 3.0 - 0.5
		var center := Vector2(cos(ang), sin(ang)) * rng.randf_range(120.0, 170.0)
		_tower_silhouette(b, towers, mats, center, sea_y, rng.randf_range(16.0, 24.0), i)
	return bg


static func _tower_silhouette(b: Object, parent: Node, mats: Dictionary, center: Vector2, sea_y: float, height: float, index: int) -> void:
	var root := Node3D.new()
	b.call(&"child", parent, root, "Tower_%02d" % (index + 1))
	root.position = Vector3(center.x, sea_y, center.y)
	var shell := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = height * 0.42
	cyl.bottom_radius = height * 0.62
	cyl.height = height
	cyl.radial_segments = 20
	shell.mesh = cyl
	shell.material_override = mats["concrete"]
	shell.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	shell.position = Vector3(0.0, height * 0.5, 0.0)
	b.call(&"child", root, shell, "Shell")
	shell.add_to_group(&"scene_surface", true)
	_steam(b, root, mats, height, height * 0.5, height * 0.34)


## Horizontal water grid: UV = world XZ metres, UV2.x = depth (m), colour rg = drift axis (+Z).
static func _water_mesh(size: float, cells: int, y: float, depth: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var step: float = size / float(cells)
	var half: float = size * 0.5
	for iz in cells + 1:
		for ix in cells + 1:
			var x: float = -half + float(ix) * step
			var z: float = -half + float(iz) * step
			st.set_uv(Vector2(x, z))
			st.set_uv2(Vector2(depth, 0.0))
			st.set_color(Color(0.5, 1.0, 0.0, 1.0))
			st.set_normal(Vector3.UP)
			st.add_vertex(Vector3(x, y, z))
	for iz in cells:
		for ix in cells:
			var a: int = iz * (cells + 1) + ix
			var b: int = a + 1
			var c: int = a + cells + 1
			var d: int = c + 1
			st.add_index(a)
			st.add_index(b)
			st.add_index(c)
			st.add_index(b)
			st.add_index(c)
			st.add_index(d)
	st.generate_tangents()
	return st.commit()
