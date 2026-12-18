extends SceneTree
## D54-M2 "炉心截流" generator (docs/design_d54.md §4 M2, docs/execution/D54-M2.md).
## Writes res://game/d54/m2_foundry/D54Foundry.tscn (level_id d54_foundry). Only the D54-M2 owner
## (or the lead) reruns it; hand edits to the scene are overwritten.
##   engine-cli check run --project <wt> --script <wt>/game/d54/m2_foundry/build_d54_m2.gd --headless --label D54-M2-build
##
## Layout (metres, x east, z south; spawn faces north = -Z). Hall interior x 0..40, z 0..50, roof 16.
##   Entry platform (y 2) x 14..26 z 44..50: ramp north down to the ground, ramp east up to the
##   gallery. From it the marine sees the steam wall across the ground, the folded maintenance deck
##   standing upright against the gallery, the high pipe on the catwalk and the low pipe into the
##   pump house, and the furnace core (orange glow) in the middle.
##   Ground (y 0) x 0..32: south part z 29..50, steam strip z 26..29 (damage + shove until the HIGH
##   valve is shut; nav links across it switch on then), north part z 0..26 with the core tower
##   x 14.5..21.5 z 10.5..17.5 (central maintenance door on its south face, exit inside) and the
##   pump house x 0..9.6 z 0..14.6 (LOW valve).
##   Gallery (y 5) x 32..40 z 0..50 along the east wall; catwalk x 21.5..32 z 12..15 to the core
##   with the HIGH valve landing x 25..29 z 9..12. Railed: no drop from the gallery to the ground.
##   Maintenance deck: an 10.5 m iron ramp hinged on the gallery edge at (32, 5, 22); folded upright
##   until the LOW valve is shut, then it swings down onto the ground (foot x 22.8) = ground north
##   <-> gallery side link.
##   Long way round: a pipe tunnel west of the hall x -6..0 z 5..42 joining the ground south (door
##   z 38..41) and the pump house (door z 6..10). Always open, so neither order can dead-end.

const SCENE := "res://game/d54/m2_foundry/D54Foundry.tscn"
const THEME := "res://game/v2/foundry/v2f_theme.tres"
const MISSION := "res://game/d54/m2_foundry/foundry_cut_mission.gd"
const MOVER := "res://game/d54/common/mover.gd"
const VALVE := "res://game/v2/foundry/FoundryValve.tscn"
const VALVE_SCRIPT := "res://game/d54/m2_foundry/coolant_valve.gd"
const EVAC := "res://game/v2/bastion/BastionEvac.tscn"
const PREWARM := "res://game/v2/foundry/FoundryPrewarm.tscn"
const AMMO := "res://game/level/PickupAmmo9.tscn"
const HEALTH := "res://game/level/PickupHealth.tscn"
const SHARD := "res://game/v2/reliquary/V2RArmorShard.tscn"
const M_FLAG := "res://assets/v2_hall/materials/v2_wet_flagstone.tres"
const M_ASHLAR := "res://assets/v2_hall/materials/v2_ashlar_wall.tres"
const M_VAULT := "res://assets/v2_hall/materials/v2_vault_stone.tres"
const M_TRIM := "res://assets/v2_hall/materials/v2_stone_trim.tres"
const M_DAIS := "res://assets/v2_hall/materials/v2_dais_stone.tres"
const M_IRON := "res://assets/v2_hall/materials/v2_iron.tres"
const M_CRIMSON := "res://assets/v2_hall/materials/v2_iron_crimson.tres"
const M_ROCK := "res://assets/v2_foundry/materials/v2f_forge_rock.tres"
const M_MOLTEN := "res://assets/v2_foundry/materials/v2f_molten.tres"
const M_STEAM := "res://assets/v2_foundry/materials/v2f_steam.tres"
const M_COOLANT := "res://game/d54/m2_foundry/materials/m2_coolant.tres"

const ROOF := 16.0
const GALLERY_Y := 5.0
const DECK_HINGE := Vector3(32.0, 5.0, 22.0)
const DECK_LENGTH := 10.5
const DECK_WIDTH := 4.0

var _level: Node3D
var _counts: Dictionary = {}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var level: Node3D = (load("res://game/level/level.gd") as Script).new() as Node3D
	_level = level
	level.name = "D54Foundry"
	level.set(&"level_id", &"d54_foundry")
	level.set(&"chapter", 4)
	level.set(&"display_name", "Furnace Cut-off")
	level.set(&"par_time", 420.0)
	level.set(&"next_level_path", "")
	var theme: Resource = load(THEME)
	level.set(&"chapter_theme", theme)
	_add_environment(level, theme)
	root.add_child(level)
	var gen := _node(level, "Generated")
	var nav := NavigationRegion3D.new()
	nav.name = "Navigation"
	_add(gen, nav)
	var anchors := _node(gen, "Anchors")
	var spawn := _marker(anchors, "PlayerSpawn", Vector3(20.0, 2.0, 48.0), 0.0)
	spawn.add_to_group(&"player_spawn", true)
	_build_structure(nav)
	_group_by_material(nav.get_node("Structure"))
	var loose := _node(level, "Unbaked")
	_build_unbaked(loose)
	_bake(nav)
	_place_machines(level)
	_place_links(level)
	_place_pipes(level)
	_place_gameplay(level)
	_place_pickups(level)
	_place_lights(level)
	_fade_lights(level)
	_place_load_stager(level)
	var mission := Node.new()
	mission.name = "Mission"
	mission.set_script(load(MISSION))
	_add(level, mission)
	var packed := PackedScene.new()
	var err := packed.pack(level)
	root.remove_child(level)
	level.free()
	if err != OK:
		_finish(false, { "reason": "pack failed %d" % err })
		return
	err = ResourceSaver.save(packed, SCENE)
	_counts["scene"] = SCENE
	_finish(err == OK and int(_counts.get("nav_polygons", 0)) > 0, _counts)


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


## Textured box with an optional static collider (layer 1, parsed by the navmesh bake when it sits
## under Generated/Navigation). Tagged scene_surface unless another group is given (H1/H2).
func _box(
		parent: Node,
		node_name: String,
		size: Vector3,
		xform: Transform3D,
		mat_path: String,
		collide: bool,
		group: StringName = &"scene_surface"
) -> MeshInstance3D:
	var mesh := MeshInstance3D.new()
	mesh.name = node_name
	var box := BoxMesh.new()
	box.size = size
	mesh.mesh = box
	mesh.material_override = load(mat_path)
	mesh.transform = xform
	_add(parent, mesh)
	if group != &"":
		mesh.add_to_group(group, true)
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
		collide: bool,
		group: StringName = &"scene_surface"
) -> MeshInstance3D:
	return _box(
			parent,
			node_name,
			hi - lo,
			Transform3D(Basis(), (lo + hi) * 0.5),
			mat_path,
			collide,
			group
	)


## Walkable ramp whose top surface centre line runs from `foot` to `head`.
func _ramp(
		parent: Node,
		node_name: String,
		foot: Vector3,
		head: Vector3,
		width: float,
		mat_path: String
) -> MeshInstance3D:
	var d := (head - foot).normalized()
	var xb := Vector3.UP.cross(d).normalized()
	var yb := d.cross(xb).normalized()
	var basis := Basis(xb, yb, d)
	var thick := 0.4
	var length := foot.distance_to(head) + 0.3
	var centre := (foot + head) * 0.5 - yb * thick * 0.5
	return _box(
			parent,
			node_name,
			Vector3(width, thick, length),
			Transform3D(basis, centre),
			mat_path,
			true,
			&"scene_ground"
	)


func _cylinder(
		parent: Node,
		node_name: String,
		a: Vector3,
		b: Vector3,
		radius: float,
		mat_path: String,
		group: StringName = &"scene_surface"
) -> MeshInstance3D:
	var mesh := MeshInstance3D.new()
	mesh.name = node_name
	var c := CylinderMesh.new()
	c.top_radius = radius
	c.bottom_radius = radius
	c.height = a.distance_to(b)
	c.radial_segments = 12
	mesh.mesh = c
	mesh.material_override = load(mat_path)
	var up := (b - a).normalized()
	var side := Vector3.FORWARD if absf(up.dot(Vector3.FORWARD)) < 0.9 else Vector3.RIGHT
	var xb := up.cross(side).normalized()
	var zb := xb.cross(up).normalized()
	mesh.transform = Transform3D(Basis(xb, up, zb), (a + b) * 0.5)
	_add(parent, mesh)
	if group != &"":
		mesh.add_to_group(group, true)
	return mesh


func _omni(
		parent: Node,
		node_name: String,
		pos: Vector3,
		color: Color,
		energy: float,
		light_range: float
) -> OmniLight3D:
	var omni := OmniLight3D.new()
	omni.name = node_name
	omni.position = pos
	omni.light_color = color
	omni.light_energy = energy
	omni.omni_range = light_range
	omni.omni_attenuation = 1.1
	_add(parent, omni)
	return omni


# ---------- Structure (baked into the navmesh) ----------


func _build_structure(nav: Node3D) -> void:
	var s := _node(nav, "Structure")
	# Floors (the steam strip z 26..29 is NOT here: see _build_unbaked).
	_slab(s, "FloorNorth", Vector3(0, -0.5, 0), Vector3(32, 0, 26), M_FLAG, true, &"scene_ground")
	_slab(s, "FloorSouth", Vector3(0, -0.5, 29), Vector3(32, 0, 50), M_FLAG, true, &"scene_ground")
	_slab(s, "FloorTunnel", Vector3(-6, -0.5, 5), Vector3(0, 0, 42), M_FLAG, true, &"scene_ground")
	# Outer walls (west wall has the two tunnel doors).
	_slab(s, "WallNorth", Vector3(-1, 0, -1), Vector3(41, ROOF, 0), M_ASHLAR, true)
	_slab(s, "WallSouth", Vector3(-1, 0, 50), Vector3(41, ROOF, 51), M_ASHLAR, true)
	_slab(s, "WallEast", Vector3(40, 0, 0), Vector3(41, ROOF, 50), M_ASHLAR, true)
	_slab(s, "WallWest_0", Vector3(-1, 0, 0), Vector3(0, ROOF, 6), M_ASHLAR, true)
	_slab(s, "WallWest_1", Vector3(-1, 0, 10), Vector3(0, ROOF, 38), M_ASHLAR, true)
	_slab(s, "WallWest_2", Vector3(-1, 0, 41), Vector3(0, ROOF, 50), M_ASHLAR, true)
	_slab(s, "LintelPump", Vector3(-1, 3.2, 6), Vector3(0, ROOF, 10), M_ASHLAR, true)
	_slab(s, "LintelSouth", Vector3(-1, 3.2, 38), Vector3(0, ROOF, 41), M_ASHLAR, true)
	_slab(s, "Roof", Vector3(-1, ROOF, -1), Vector3(41, ROOF + 0.5, 51), M_VAULT, true)
	# Pipe tunnel (the long way round).
	_slab(s, "TunnelWall", Vector3(-7, 0, 4), Vector3(-6, 3.6, 43), M_ROCK, true)
	_slab(s, "TunnelEndN", Vector3(-7, 0, 4), Vector3(-1, 3.6, 5), M_ROCK, true)
	_slab(s, "TunnelEndS", Vector3(-7, 0, 42), Vector3(-1, 3.6, 43), M_ROCK, true)
	_slab(s, "TunnelRoof", Vector3(-7, 3.6, 4), Vector3(-1, 4.0, 43), M_VAULT, true)
	# Gallery block along the east wall, iron deck on top.
	_slab(s, "GalleryBlock", Vector3(32, 0, 0), Vector3(40, GALLERY_Y - 0.2, 50), M_ASHLAR, true)
	_slab(
			s,
			"GalleryDeck",
			Vector3(32, GALLERY_Y - 0.2, 0),
			Vector3(40, GALLERY_Y, 50),
			M_IRON,
			true,
			&"scene_ground"
	)
	# Entry platform and its two ramps.
	_slab(
			s,
			"EntryPlatform",
			Vector3(14, 0, 44),
			Vector3(26, 2.0, 50),
			M_DAIS,
			true,
			&"scene_ground"
	)
	_ramp(s, "EntryRampDown", Vector3(20, 0, 38.6), Vector3(20, 2.0, 44.0), 8.0, M_DAIS)
	_ramp(s, "GalleryRamp", Vector3(26, 2.0, 46), Vector3(32.0, GALLERY_Y, 46), 6.0, M_IRON)
	# Solid sides under the gallery ramp (no fall off its edges) with a rail-height lip.
	_slab(
			s,
			"GalleryRampSideN",
			Vector3(26, 0, 42.6),
			Vector3(32, GALLERY_Y + 1.1, 43.0),
			M_ASHLAR,
			true
	)
	_slab(
			s,
			"GalleryRampSideS",
			Vector3(26, 0, 49.0),
			Vector3(32, GALLERY_Y + 1.1, 49.4),
			M_ASHLAR,
			true
	)
	# Catwalk (high trestle) from the gallery to the core, with the high-valve landing.
	_slab(
			s,
			"Catwalk",
			Vector3(21.5, GALLERY_Y - 0.2, 12),
			Vector3(32, GALLERY_Y, 15),
			M_IRON,
			true,
			&"scene_ground"
	)
	_slab(
			s,
			"ValveLanding",
			Vector3(25, GALLERY_Y - 0.2, 9),
			Vector3(29, GALLERY_Y, 12),
			M_IRON,
			true,
			&"scene_ground"
	)
	# Rails (1.1 m, collide): no drop from the high level to the ground north of the steam.
	var rh := Vector2(GALLERY_Y, GALLERY_Y + 1.1)
	var rails: Array = [
		["RailGal_0", Vector3(31.8, rh.x, 0), Vector3(32, rh.y, 12)],
		["RailGal_1", Vector3(31.8, rh.x, 15), Vector3(32, rh.y, 20)],
		["RailGal_2", Vector3(31.8, rh.x, 24), Vector3(32, rh.y, 42.6)],
		["RailCatS", Vector3(21.5, rh.x, 15), Vector3(32, rh.y, 15.2)],
		["RailCatN_0", Vector3(21.5, rh.x, 11.8), Vector3(25, rh.y, 12)],
		["RailCatN_1", Vector3(29, rh.x, 11.8), Vector3(31.8, rh.y, 12)],
		["RailLandN", Vector3(25, rh.x, 8.8), Vector3(29, rh.y, 9)],
		["RailLandW", Vector3(24.8, rh.x, 8.8), Vector3(25, rh.y, 12)],
		["RailLandE", Vector3(29, rh.x, 8.8), Vector3(29.2, rh.y, 12)],
	]
	for r in rails:
		_slab(s, String(r[0]), r[1], r[2], M_CRIMSON, true)
	# Catwalk trestle legs (decor + perch silhouettes).
	for x in [23.0, 27.0, 31.0]:
		_slab(
				s,
				"Trestle_%d" % int(x),
				Vector3(x - 0.25, 0, 12.2),
				Vector3(x + 0.25, GALLERY_Y - 0.2, 12.7),
				M_IRON,
				true
		)
		_slab(
				s,
				"TrestleS_%d" % int(x),
				Vector3(x - 0.25, 0, 14.3),
				Vector3(x + 0.25, GALLERY_Y - 0.2, 14.8),
				M_IRON,
				true
		)
	# Furnace core tower: iron corner posts, iron panels with molten slits, door gap south.
	var core := _node(s, "Core")
	var c0 := Vector2(14.5, 10.5)
	var c1 := Vector2(21.5, 17.5)
	for i in 4:
		var cx: float = c0.x if i % 2 == 0 else c1.x - 1.0
		var cz: float = c0.y if i < 2 else c1.y - 1.0
		_slab(
				core,
				"Post_%d" % i,
				Vector3(cx, 0, cz),
				Vector3(cx + 1.0, ROOF, cz + 1.0),
				M_IRON,
				true
		)
	_slab(core, "PanelN", Vector3(15.5, 0, 10.5), Vector3(20.5, ROOF, 11.1), M_IRON, true)
	_slab(core, "PanelW", Vector3(14.5, 0, 11.5), Vector3(15.1, ROOF, 16.5), M_IRON, true)
	_slab(core, "PanelE", Vector3(20.9, 0, 11.5), Vector3(21.5, ROOF, 16.5), M_IRON, true)
	_slab(core, "PanelS_0", Vector3(15.5, 0, 16.9), Vector3(16.8, ROOF, 17.5), M_IRON, true)
	_slab(core, "PanelS_1", Vector3(19.2, 0, 16.9), Vector3(20.5, ROOF, 17.5), M_IRON, true)
	_slab(core, "Lintel", Vector3(16.8, 3.2, 16.9), Vector3(19.2, ROOF, 17.5), M_IRON, true)
	_slab(
			core,
			"ChamberFloor",
			Vector3(15.1, 0.0, 11.1),
			Vector3(20.9, 0.05, 16.9),
			M_DAIS,
			false,
			&"scene_ground"
	)
	# Pump house (low room) in the north-west corner.
	_slab(s, "PumpWallS", Vector3(0, 0, 14), Vector3(9.6, 4.5, 14.6), M_ROCK, true)
	_slab(s, "PumpWallE_0", Vector3(9, 0, 0), Vector3(9.6, 4.5, 5), M_ROCK, true)
	_slab(s, "PumpWallE_1", Vector3(9, 0, 9), Vector3(9.6, 4.5, 14), M_ROCK, true)
	_slab(s, "PumpLintel", Vector3(9, 3.2, 5), Vector3(9.6, 4.5, 9), M_ROCK, true)
	_slab(s, "PumpRoof", Vector3(0, 4.5, 0), Vector3(9.6, 4.9, 14.6), M_IRON, true)
	# Cover pillars on the ground (break spitter sight lines from the gallery).
	for p in [Vector2(8, 34), Vector2(26, 34), Vector2(6, 21), Vector2(26, 17.5), Vector2(12, 41)]:
		_slab(
				s,
				"Pillar_%d_%d" % [int(p.x), int(p.y)],
				Vector3(p.x - 0.7, 0, p.y - 0.7),
				Vector3(p.x + 0.7, ROOF, p.y + 0.7),
				M_ASHLAR,
				true
		)
	# Gallery cover: iron crates on the deck (spitter perches the marine can break sight with).
	for z in [8.0, 30.0, 38.0]:
		_slab(
				s,
				"GalleryCrate_%d" % int(z),
				Vector3(37.0, GALLERY_Y, z - 0.8),
				Vector3(39.0, GALLERY_Y + 1.6, z + 0.8),
				M_CRIMSON,
				true
		)


## Regroup the structure boxes under one holder per material (Structure/M_<name>), so the load
## stager can reveal one new material per frame on the cold first frame. Transforms are unchanged
## (every holder sits at the origin).
func _group_by_material(structure: Node3D) -> void:
	var holders: Dictionary = {}
	for child in structure.get_children():
		var mesh := child as MeshInstance3D
		var key := "Mixed"
		if mesh == null:
			# Sub-holders (Core): keep, but name them by their first material.
			continue
		key = mesh.material_override.resource_path.get_file().get_basename()
		if not holders.has(key):
			holders[key] = _node(structure, "M_" + key)
		var holder: Node3D = holders[key]
		structure.remove_child(mesh)
		holder.add_child(mesh)
		_reown(mesh)
	_counts["structure_holders"] = holders.keys()


func _reown(node: Node) -> void:
	node.owner = _level
	for c in node.get_children():
		_reown(c)


## Geometry outside the navmesh bake: the steam strip floor (its nav links switch on later) and the
## steam vents.
func _build_unbaked(parent: Node3D) -> void:
	_slab(
			parent,
			"FloorSteam",
			Vector3(0, -0.5, 26),
			Vector3(32, 0, 29),
			M_FLAG,
			true,
			&"scene_ground"
	)
	for i in 8:
		var x0 := 0.5 + 4.0 * float(i)
		_slab(
				parent,
				"VentGrate_%d" % i,
				Vector3(x0, 0.0, 27.0),
				Vector3(x0 + 3.0, 0.06, 28.0),
				M_IRON,
				false
		)


func _bake(region: NavigationRegion3D) -> void:
	var nav := NavigationMesh.new()
	nav.agent_radius = 0.5
	nav.agent_height = 2.0
	nav.agent_max_climb = 0.25
	nav.agent_max_slope = 40.0
	nav.cell_size = 0.25
	nav.cell_height = 0.25
	nav.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	nav.geometry_collision_mask = 1
	region.navigation_mesh = nav
	region.bake_navigation_mesh(false)
	_counts["nav_polygons"] = nav.get_polygon_count()


# ---------- Machines ----------


func _place_machines(level: Node3D) -> void:
	var m := _node(level, "Machines")
	var specs: Array = [
		["high", "high valve", Vector3(27.0, GALLERY_Y, 9.9), 0.0],
		["low", "low valve", Vector3(4.5, 0.0, 1.6), 0.0],
	]
	for sp in specs:
		var v := _instance(m, VALVE, "Valve_%s" % sp[0], sp[2], sp[3])
		v.set_script(load(VALVE_SCRIPT))
		v.set(&"room_id", StringName(sp[0]))
		v.set(&"display_name", sp[1])
		v.set(&"hold_radius", 4.2)
	# Maintenance deck: iron ramp hinged on the gallery edge, folded upright (closed).
	var deck := AnimatableBody3D.new()
	deck.name = "MaintDeck"
	deck.position = DECK_HINGE
	deck.rotation = Vector3(0, 0, -PI * 0.5)
	deck.set_script(load(MOVER))
	var open_deg := 90.0 + rad_to_deg(asin(GALLERY_Y / DECK_LENGTH))
	deck.set(&"open_rotation_degrees", Vector3(0, 0, open_deg))
	_add(m, deck)
	var shape := CollisionShape3D.new()
	shape.name = "Shape"
	var bs := BoxShape3D.new()
	bs.size = Vector3(DECK_LENGTH, 0.3, DECK_WIDTH)
	shape.shape = bs
	shape.position = Vector3(-DECK_LENGTH * 0.5, -0.15, 0)
	_add(deck, shape)
	_box(
			deck,
			"Plate",
			Vector3(DECK_LENGTH, 0.3, DECK_WIDTH),
			Transform3D(Basis(), Vector3(-DECK_LENGTH * 0.5, -0.15, 0)),
			M_IRON,
			false,
			&"scene_ground"
	)
	for side in [-1.0, 1.0]:
		_box(
				deck,
				"Rail_%d" % int(side),
				Vector3(DECK_LENGTH, 0.5, 0.15),
				Transform3D(
						Basis(),
						Vector3(-DECK_LENGTH * 0.5, 0.25, side * (DECK_WIDTH * 0.5 - 0.1))
				),
				M_CRIMSON,
				false
		)
	_counts["deck_open_deg"] = snappedf(open_deg, 0.01)
	# Hinge housing on the gallery edge.
	_slab(
			m,
			"DeckHinge",
			Vector3(31.6, GALLERY_Y - 0.6, 19.6),
			Vector3(32.4, GALLERY_Y, 24.4),
			M_CRIMSON,
			false
	)
	# Central maintenance door on the core's south face (slides up) and the exit inside.
	var door := AnimatableBody3D.new()
	door.name = "CoreDoor"
	door.position = Vector3(18.0, 1.6, 17.2)
	door.set_script(load(MOVER))
	door.set(&"open_offset", Vector3(0, 3.3, 0))
	_add(m, door)
	var dshape := CollisionShape3D.new()
	dshape.name = "Shape"
	var dbs := BoxShape3D.new()
	dbs.size = Vector3(2.4, 3.2, 0.3)
	dshape.shape = dbs
	_add(door, dshape)
	_box(door, "Leaf", Vector3(2.4, 3.2, 0.3), Transform3D(), M_CRIMSON, false)
	var exit := _instance(m, EVAC, "Exit", Vector3(18.0, 0.05, 14.0), 0.0)
	exit.add_to_group(&"d54m2_exit", true)
	# Steam wall: damage + shove zone across the ground (player layer 2), with vent plumes.
	var steam := Area3D.new()
	steam.name = "SteamWall"
	steam.position = Vector3(16.0, 2.25, 27.5)
	steam.collision_layer = 0
	steam.collision_mask = 2
	_add(m, steam)
	var sshape := CollisionShape3D.new()
	sshape.name = "Shape"
	var sbs := BoxShape3D.new()
	sbs.size = Vector3(32.0, 4.5, 3.0)
	sshape.shape = sbs
	_add(steam, sshape)
	for i in 4:
		var p := CPUParticles3D.new()
		p.name = "Plume_%d" % i
		p.position = Vector3(-12.0 + 8.0 * float(i), -2.2, 0.0)
		p.amount = 36
		p.lifetime = 2.2
		var quad := QuadMesh.new()
		quad.size = Vector2(1.6, 1.6)
		quad.material = load(M_STEAM)
		p.mesh = quad
		p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
		p.emission_box_extents = Vector3(4.0, 0.1, 0.6)
		p.direction = Vector3.UP
		p.spread = 8.0
		p.initial_velocity_min = 2.2
		p.initial_velocity_max = 3.4
		p.gravity = Vector3(0, 0.2, 0)
		p.scale_amount_min = 1.0
		p.scale_amount_max = 2.6
		var ramp := Gradient.new()
		(
				ramp.colors
		) = PackedColorArray(
				[
					Color(0.8, 0.88, 1.0, 0.0),
					Color(0.8, 0.88, 1.0, 0.55),
					Color(0.8, 0.88, 1.0, 0.0),
				]
		)
		ramp.offsets = PackedFloat32Array([0.0, 0.2, 1.0])
		p.color_ramp = ramp
		_add(steam, p)
	var cold := _omni(steam, "Light", Vector3(0, 0.8, 0), Color(0.55, 0.72, 1.0), 1.6, 14.0)
	cold.name = "Light"
	# Core plume (bursts when the coolant reaches the core).
	var burst := CPUParticles3D.new()
	burst.name = "CorePlume"
	burst.position = Vector3(18.0, ROOF - 1.0, 14.0)
	burst.emitting = false
	burst.amount = 48
	burst.lifetime = 2.6
	var bquad := QuadMesh.new()
	bquad.size = Vector2(2.4, 2.4)
	bquad.material = load(M_STEAM)
	burst.mesh = bquad
	burst.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	burst.emission_box_extents = Vector3(3.0, 0.2, 3.0)
	burst.direction = Vector3.DOWN
	burst.spread = 40.0
	burst.initial_velocity_min = 2.0
	burst.initial_velocity_max = 4.0
	burst.gravity = Vector3(0, -0.5, 0)
	burst.scale_amount_min = 1.2
	burst.scale_amount_max = 3.0
	_add(m, burst)
	# Core glow: molten slits on the four outer faces + molten pool inside (the landmark; the mission
	# swaps them to the cold material when both coolant flows arrive).
	var glow := _node(m, "CoreGlow", Vector3(18.0, 0.0, 14.0))
	for i in 4:
		var yaw := PI * 0.5 * float(i)
		var basis := Basis(Vector3.UP, yaw)
		var out := basis * Vector3(0, 0, 3.62)
		for k in 2:
			var off := basis * Vector3(-1.2 + 2.4 * float(k), 0, 0)
			if i == 0:
				# South face: slits flank the door frame (outside the 2.4 m door gap).
				off = basis * Vector3(-2.35 + 4.7 * float(k), 0, 0)
			_box(
					glow,
					"Slit_%d_%d" % [i, k],
					Vector3(0.5, 9.0, 0.1),
					Transform3D(basis, out + off + Vector3(0, 7.5, 0)),
					M_MOLTEN,
					false
			)
	_box(
			glow,
			"Pool",
			Vector3(5.6, 0.1, 5.6),
			Transform3D(Basis(), Vector3(0, 0.08, 0)),
			M_MOLTEN,
			false
	)
	_box(
			glow,
			"Crown",
			Vector3(7.2, 0.6, 7.2),
			Transform3D(Basis(), Vector3(0, ROOF - 0.6, 0)),
			M_MOLTEN,
			false
	)
	# Spawn cue (light + sound moved to the wave's entry point ~1 s before enemies step in).
	var cue := _omni(m, "CueLight", Vector3(0, -20, 0), Color(1.0, 0.35, 0.15), 3.0, 9.0)
	cue.visible = false
	var cue_sound := AudioStreamPlayer3D.new()
	cue_sound.name = "CueSound"
	cue_sound.stream = load("res://audio/sfx/world/door_open_01.wav")
	cue_sound.bus = &"SFX"
	cue_sound.unit_size = 8.0
	_add(m, cue_sound)
	var event := AudioStreamPlayer3D.new()
	event.name = "EventSound"
	event.bus = &"SFX"
	event.unit_size = 14.0
	_add(m, event)


## Nav links switched by the mission: three across the steam strip (high valve) and one up the
## maintenance deck (low valve). Disabled in the saved scene.
func _place_links(level: Node3D) -> void:
	var links := _node(level, "NavLinks")
	for i in 3:
		var x: float = [5.0, 13.0, 25.0][i]
		var l := NavigationLink3D.new()
		l.name = "SteamLink_%d" % i
		l.start_position = Vector3(x, 0.0, 30.4)
		l.end_position = Vector3(x, 0.0, 24.6)
		l.bidirectional = true
		l.enabled = false
		_add(links, l)
	var d := NavigationLink3D.new()
	d.name = "DeckLink"
	(
			d.start_position
	) = Vector3(
			DECK_HINGE.x - DECK_LENGTH * cos(asin(GALLERY_Y / DECK_LENGTH)) - 0.8,
			0.0,
			DECK_HINGE.z
	)
	d.end_position = Vector3(DECK_HINGE.x + 1.0, GALLERY_Y, DECK_HINGE.z)
	d.bidirectional = true
	d.enabled = false
	_add(links, d)


## The two coolant lines (readable from the entry) and their flow sleeves (hidden until shut).
func _place_pipes(level: Node3D) -> void:
	var pipes := _node(level, "Pipes")
	# High line: east wall -> along the catwalk at 7.4 m -> into the core's east face.
	var high: Array[Vector3] = [
		Vector3(39.6, 12.0, 10.4),
		Vector3(39.6, 7.4, 10.4),
		Vector3(27.0, 7.4, 10.4),
		Vector3(27.0, 7.4, 13.5),
		Vector3(21.5, 7.4, 13.5),
	]
	# Low line: pump valve -> up to 3.4 m -> along the north floor -> into the core's west face.
	var low: Array[Vector3] = [
		Vector3(4.5, 0.6, 0.6),
		Vector3(4.5, 3.4, 0.6),
		Vector3(12.5, 3.4, 0.6),
		Vector3(12.5, 3.4, 13.0),
		Vector3(14.5, 3.4, 13.0),
	]
	for line in [["High", high], ["Low", low]]:
		var pts: Array[Vector3] = line[1]
		var holder := _node(pipes, String(line[0]))
		var sleeve := _node(holder, "Flow")
		sleeve.visible = false
		for i in pts.size() - 1:
			_cylinder(holder, "Seg_%d" % i, pts[i], pts[i + 1], 0.32, M_IRON)
			var flow := _cylinder(sleeve, "Flow_%d" % i, pts[i], pts[i + 1], 0.36, M_COOLANT)
			flow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


# ---------- Gameplay markers ----------


func _place_gameplay(level: Node3D) -> void:
	var way := _node(level, "Waypoints")
	_marker(way, "CoreFace", Vector3(18.0, 0.0, 19.0))
	var cps := _node(level, "Checkpoints")
	_marker(cps, "CP_high", Vector3(27.0, GALLERY_Y, 13.5), PI * 0.5)
	_marker(cps, "CP_low", Vector3(5.0, 0.0, 9.0), -PI * 0.5)
	# Route zones (area labels for the order-comparison check); priority = list order.
	var zones := _node(level, "Zones")
	var specs: Array = [
		["core", Rect2(14.5, 10.5, 7.0, 7.0), -1.0, 3.0],
		["deck", Rect2(22.0, 19.5, 10.0, 5.0), 0.4, 4.6],
		["gallery", Rect2(21.0, 0.0, 19.0, 50.0), 4.3, 9.0],
		["entry", Rect2(14.0, 39.0, 18.0, 11.0), 0.8, 4.3],
		["low_pass", Rect2(0.0, 25.0, 32.0, 5.0), -1.0, 3.0],
		["pump", Rect2(0.0, 0.0, 9.6, 14.6), -1.0, 3.0],
		["tunnel", Rect2(-7.0, 4.0, 7.0, 39.0), -1.0, 3.0],
		["ground_north", Rect2(0.0, 0.0, 32.0, 25.0), -1.0, 3.0],
		["ground_south", Rect2(0.0, 30.0, 32.0, 20.0), -1.0, 3.0],
	]
	for z in specs:
		var r: Rect2 = z[1]
		var mk := _marker(zones, "Zone_%s" % z[0], Vector3(r.get_center().x, 0, r.get_center().y))
		mk.add_to_group(&"d54m2_zone", true)
		mk.set_meta(&"zone", StringName(z[0]))
		mk.set_meta(&"rect", r)
		mk.set_meta(&"y_range", Vector2(float(z[2]), float(z[3])))
	var spawns := _node(level, "SpawnPoints")
	var points: Dictionary = {
		# Gallery spitters (perches behind crates, catwalk).
		"gallery": [
			Vector3(38.0, GALLERY_Y, 28.0),
			Vector3(38.0, GALLERY_Y, 36.0),
			Vector3(36.0, GALLERY_Y, 18.0),
			Vector3(30.0, GALLERY_Y, 13.5),
		],
		# Ground crowd north of the steam (comes out of the dark around the core).
		"ground": [
			Vector3(6.0, 0, 23.0),
			Vector3(16.0, 0, 21.5),
			Vector3(26.0, 0, 23.0),
			Vector3(10.0, 0, 18.0),
			Vector3(24.0, 0, 8.0),
		],
		# Ground south (first contact below the entry).
		"south": [Vector3(6.0, 0, 33.0), Vector3(28.0, 0, 33.0), Vector3(4.0, 0, 46.0)],
		# Pump house and the tunnel.
		"pump": [
			Vector3(7.0, 0, 11.0),
			Vector3(2.0, 0, 12.0),
			Vector3(7.5, 0, 3.0),
			Vector3(-3.5, 0, 9.0),
		],
		"tunnel": [Vector3(-3.5, 0, 20.0), Vector3(-3.5, 0, 30.0)],
		# High valve landing guards (arrive from the gallery and up the catwalk).
		"high": [
			Vector3(31.0, GALLERY_Y, 13.5),
			Vector3(36.0, GALLERY_Y, 6.0),
			Vector3(36.0, GALLERY_Y, 20.0),
			Vector3(23.0, GALLERY_Y, 13.5),
		],
	}
	for room in points:
		var list: Array = points[room]
		for i in list.size():
			var mk := _marker(spawns, "%s_%d" % [room, i], list[i])
			mk.add_to_group(&"d54m2_spawn", true)
			mk.set_meta(&"room", StringName(room))
	_node(level, "Encounters")
	var prewarm := _instance(level, PREWARM, "MonsterPrewarm", Vector3(20.0, 0, 30.0), 0.0)
	var paths := PackedStringArray()
	for n in [
		"Xeno",
		"XenoSpitter",
		"XenoBloater",
		"XenoBrute",
		"XenoAcid",
		"XenoAcidPuddle",
		"XenoCorpse",
		"XenoSpitterCorpse",
		"XenoBruteCorpse",
	]:
		paths.append("res://game/v2/enemies/%s.tscn" % n)
	prewarm.set(&"scene_paths", paths)


func _place_pickups(level: Node3D) -> void:
	var holder := _node(level, "Pickups")
	var items: Array = [
		[AMMO, Vector3(17.0, 2.0, 46.5)],
		[HEALTH, Vector3(23.0, 2.0, 46.5)],
		[AMMO, Vector3(-3.5, 0.0, 24.0)],
		[HEALTH, Vector3(-3.5, 0.0, 36.0)],
		[SHARD, Vector3(36.0, GALLERY_Y, 44.0)],
		[AMMO, Vector3(38.0, GALLERY_Y, 14.0)],
		[AMMO, Vector3(2.0, 0.0, 6.0)],
		[HEALTH, Vector3(28.0, 0.0, 4.0)],
		[SHARD, Vector3(10.0, 0.0, 24.0)],
	]
	for i in items.size():
		_instance(holder, String(items[i][0]), "Item_%d" % i, items[i][1], 0.0)


func _place_lights(level: Node3D) -> void:
	var lights := _node(level, "Lights")
	var warm := Color(1.0, 0.55, 0.25)
	var cold := Color(0.45, 0.62, 1.0)
	var core := Color(1.0, 0.4, 0.1)
	_omni(lights, "CoreGlow", Vector3(18.0, 3.0, 19.5), core, 3.2, 11.0)
	_omni(lights, "CoreHigh", Vector3(18.0, 9.0, 19.5), core, 2.4, 12.0)
	_omni(lights, "CoreNorth", Vector3(18.0, 4.0, 8.5), core, 2.0, 8.0)
	_omni(lights, "Entry", Vector3(20.0, 5.5, 46.0), warm, 1.6, 10.0)
	_omni(lights, "SouthW", Vector3(7.0, 4.0, 38.0), warm, 1.3, 9.0)
	_omni(lights, "SouthE", Vector3(26.0, 4.0, 37.0), warm, 1.3, 9.0)
	_omni(lights, "NorthW", Vector3(5.0, 4.0, 20.0), warm, 1.2, 9.0)
	_omni(lights, "NorthE", Vector3(27.0, 3.5, 6.0), warm, 1.2, 9.0)
	_omni(lights, "Pump", Vector3(4.5, 3.6, 7.0), warm, 1.6, 8.0)
	_omni(lights, "TunnelS", Vector3(-3.5, 2.8, 34.0), cold, 1.2, 8.0)
	_omni(lights, "TunnelN", Vector3(-3.5, 2.8, 15.0), cold, 1.2, 8.0)
	_omni(lights, "GallerySouth", Vector3(36.0, 8.0, 42.0), warm, 1.4, 10.0)
	_omni(lights, "GalleryMid", Vector3(36.0, 8.0, 26.0), warm, 1.4, 10.0)
	_omni(lights, "GalleryNorth", Vector3(36.0, 8.0, 10.0), warm, 1.4, 10.0)
	_omni(lights, "ValveLanding", Vector3(27.0, 7.5, 11.0), warm, 1.6, 8.0)
	_omni(lights, "DeckFoot", Vector3(24.0, 3.0, 22.0), cold, 1.0, 7.0)


## Compatibility draws at most 32 positional lights per view: every level light fades with distance
## (key core lights farther). Lights inside instanced scenes are left to their scene.
func _fade_lights(level: Node3D) -> void:
	var faded := 0
	for node in level.find_children("*", "Light3D", true, false):
		var light := node as Light3D
		if light is DirectionalLight3D or light.owner != level:
			continue
		var key := String(light.name).begins_with("Core")
		light.distance_fade_enabled = true
		light.distance_fade_begin = 22.0 if key else 14.0
		light.distance_fade_length = 4.0
		faded += 1
	_counts["faded_lights"] = faded


func _place_load_stager(level: Node3D) -> void:
	var stager := Node.new()
	stager.name = "LoadStager"
	stager.set_script(load("res://game/v2/bastion/load_stager.gd"))
	var stages: Array[NodePath] = []
	for child in level.get_node("Machines").get_children():
		if child is Node3D:
			stages.append(NodePath("Machines/" + String(child.name)))
	stages.append(NodePath("Pipes"))
	# Structure materials beyond the floor and the outer walls, one holder per frame.
	for child in level.get_node("Generated/Navigation/Structure").get_children():
		var n := String(child.name)
		if n in ["M_v2_wet_flagstone", "M_v2_ashlar_wall"]:
			continue
		stages.append(NodePath("Generated/Navigation/Structure/" + n))
	stages.append(NodePath("Unbaked"))
	for child in level.get_node("Pickups").get_children():
		stages.append(NodePath("Pickups/" + String(child.name)))
	stager.set(&"stages", stages)
	_add(level, stager)
	_counts["staged"] = stages.size()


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
	env.glow_bloom = 0.06
	env.glow_hdr_threshold = float(theme.get("glow_hdr_threshold"))
	env.fog_enabled = true
	env.fog_light_color = Color(0.16, 0.1, 0.08)
	env.fog_density = 0.009
	world_env.environment = env
	level.add_child(world_env)
	world_env.owner = level


func _finish(ok: bool, data: Dictionary) -> void:
	var out := OS.get_environment("CHECK_OUT")
	if not out.is_empty():
		var file := FileAccess.open(out.path_join("result.json"), FileAccess.WRITE)
		file.store_string(JSON.stringify({ "ok": ok, "data": data }))
		file.close()
	print("D54_M2_BUILD_RESULT ok=%s data=%s" % [ok, JSON.stringify(data)])
	quit()
