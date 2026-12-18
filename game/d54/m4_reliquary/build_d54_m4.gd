extends SceneTree
## D54-M4 "逆取圣芯" generator (docs/design_d54.md §4 M4, docs/execution/D54-M4.md).
## Writes res://game/d54/m4_reliquary/D54Reliquary.tscn (level_id d54_reliquary). Only the D54-M4
## owner (or the lead) reruns it; hand edits to the scene are overwritten.
##   engine-cli check run --project <wt> --script <wt>/game/d54/m4_reliquary/build_d54_m4.gd --headless --label D54-M4-build
##
## Layout (metres, x east, z south, y up). Unit cell 3 m.
##   Entry hall x -7..7, z 13..27, floor y 0, roof 9 (V2 hall flagstone / ashlar). Landmark: tall
##   stained-glass window in the middle of the south wall, the thumbs-up statue in front of it and
##   two candelabra (z 22..23.5). Spawn at (-3, 0, 15.5) facing south (window, statue, candles ahead).
##   A ramp along the east wall climbs to y 5 and a door through the north wall leads to the rim.
##   Well x -10..10, z -10..10, rim y 5, bottom y -5 (10 m deep), roof 9; 3 m ring band along the
##   walls, open void x -7..7 z -7..7 down to the bottom where the relic core glows (the landmark seen
##   from the rim). Double helix of ramps, each segment drops 2.5 m:
##     P0 rim (south band east, y 5) -> R1 east band (5 -> 2.5) -> P1 NE corner (2.5) -> R2 north band
##     (2.5 -> 0) -> P2 = NW corner + west walkway + south walkway (y 0, the hall's level) passing the
##     lift recess and the grate -> SE corner -> R3 east band (0 -> -2.5) -> P3 NE corner (-2.5) ->
##     R4 north band (-2.5 -> -5, D54Mover "LastRamp": slides into the north wall once the core is
##     taken) -> bottom.
##   Lift recess in the south mass x -2.4..2.4, z 10..12.7, y -5..3.6: the cargo lift car parks at
##   the top (y 0), so from P2 the marine looks across it, through the grate (z 12.85, x -1.6..1.6,
##   locked from the inside) into the entry hall at the window / statue. After the core is taken the
##   car descends to the bottom, carries the marine up, the lever beside the grate unlocks; pulling
##   it slides the grate up and the evac ring in the hall centre opens.
##   Wave entrances: alcove A1 (north wall at P1), A2 (west wall at P2), A3 (south wall at P2), the
##   side room behind the bottom side door (west wall, opens with the power), the air over the void
##   (winged) and the lift car itself (brute).

const SCENE := "res://game/d54/m4_reliquary/D54Reliquary.tscn"
const THEME := "res://game/v2/reliquary/v2r_theme.tres"
const MISSION := "res://game/d54/m4_reliquary/reliquary_take_mission.gd"
const MOVER := "res://game/d54/common/mover.gd"
const LEVER := "res://game/d54/common/LeverSwitch.tscn"
const CORE_SCRIPT := "res://game/d54/m4_reliquary/relic_core.gd"
const EVAC := "res://game/v2/bastion/BastionEvac.tscn"
const PREWARM := "res://game/v2/foundry/FoundryPrewarm.tscn"
const WINDOW := "res://game/v2/level/modules/V2WallWindowTall.tscn"
const STATUE := "res://assets/models/PROP-LIKE-STATUE/PROP-LIKE-STATUE.tscn"
const CANDELABRUM := "res://game/v2/level/modules/V2Candelabrum.tscn"
const CANDLES := "res://game/v2/level/modules/V2CandleCluster.tscn"
const CHANDELIER := "res://game/v2/level/modules/V2Chandelier.tscn"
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
const M_BRICK := "res://assets/v2_reliquary/materials/v2r_crypt_brick.tres"
const M_CORE := "res://game/d54/m4_reliquary/materials/m4_relic_core.tres"
const M_BEAM := "res://game/d54/m4_reliquary/materials/m4_core_beam.tres"

const ROOF := 9.0
const RIM_Y := 5.0
const BOTTOM_Y := -5.0

var _level: Node3D
var _counts: Dictionary = {}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var level: Node3D = (load("res://game/level/level.gd") as Script).new() as Node3D
	_level = level
	level.name = "D54Reliquary"
	level.set(&"level_id", &"d54_reliquary")
	level.set(&"chapter", 4)
	level.set(&"display_name", "Reclaim the Holy Core")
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
	# North-west corner facing south-east: window + statue on the right, the ramp up to the rim door
	# rising on the left.
	var spawn := _marker(anchors, "PlayerSpawn", Vector3(-5.5, 0.0, 14.5), atan2(-0.766, -0.643))
	spawn.add_to_group(&"player_spawn", true)
	_build_structure(nav)
	_group_by_material(nav.get_node("Structure"))
	_bake(nav)
	_place_landmark(level)
	_place_machines(level)
	_place_links(level)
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
		collide: bool = true,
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


## Basis whose +Z runs from `a` to `b` and whose +Y is the surface normal (for ramps and rails).
func _run_basis(a: Vector3, b: Vector3) -> Basis:
	var d := (b - a).normalized()
	var xb := Vector3.UP.cross(d).normalized()
	var yb := d.cross(xb).normalized()
	return Basis(xb, yb, d)


## Walkable ramp whose top surface centre line runs from `a` to `b`.
func _ramp(parent: Node, node_name: String, a: Vector3, b: Vector3, width: float, mat_path: String) -> MeshInstance3D:
	var basis := _run_basis(a, b)
	var thick := 0.4
	var length := a.distance_to(b) + 0.3
	var centre := (a + b) * 0.5 - basis.y * thick * 0.5
	return _box(parent, node_name, Vector3(width, thick, length), Transform3D(basis, centre), mat_path, true, &"scene_ground")


## Iron rail (0.8 m: blocks walking, no jump in V2; low enough to look down into the well over it)
## standing on the surface line from `a` to `b`.
func _rail(parent: Node, node_name: String, a: Vector3, b: Vector3) -> MeshInstance3D:
	var basis := _run_basis(a, b)
	var centre := (a + b) * 0.5 + basis.y * 0.4
	return _box(parent, node_name, Vector3(0.14, 0.8, a.distance_to(b)), Transform3D(basis, centre), M_CRIMSON, true)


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
	c.radial_segments = 16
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


func _omni(parent: Node, node_name: String, pos: Vector3, color: Color, energy: float, light_range: float) -> OmniLight3D:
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
	# --- Entry hall.
	_slab(s, "HallFloor", Vector3(-7, -0.4, 13), Vector3(7, 0, 27), M_FLAG, true, &"scene_ground")
	_slab(s, "HallWallW", Vector3(-8, -0.4, 13), Vector3(-7, ROOF, 28), M_ASHLAR)
	_slab(s, "HallWallE", Vector3(7, -0.4, 13), Vector3(8, ROOF, 28), M_ASHLAR)
	_slab(s, "HallWallS_W", Vector3(-7, -0.4, 27), Vector3(-1.5, ROOF, 28), M_ASHLAR)
	_slab(s, "HallWallS_E", Vector3(1.5, -0.4, 27), Vector3(7, ROOF, 28), M_ASHLAR)
	_slab(s, "HallWallS_Top", Vector3(-1.5, 5.4, 27), Vector3(1.5, ROOF, 28), M_ASHLAR)
	_slab(s, "HallRoof", Vector3(-8, ROOF, 13), Vector3(8, ROOF + 0.4, 28), M_VAULT)
	_slab(s, "WindowBack", Vector3(-1.5, -0.4, 28.3), Vector3(1.5, 5.4, 28.7), M_ASHLAR)
	# Ramp along the east wall up to the rim door (26.6 deg), landing and door corridor.
	_ramp(s, "HallRamp", Vector3(5.5, 0, 24.5), Vector3(5.5, RIM_Y, 15.5), 3.0, M_DAIS)
	_slab(s, "HallLanding", Vector3(4, RIM_Y - 0.4, 13), Vector3(7, RIM_Y, 15.5), M_DAIS, true, &"scene_ground")
	_rail(s, "RailRamp", Vector3(4.05, 0.56, 23.5), Vector3(4.05, RIM_Y, 15.5))
	_rail(s, "RailLanding", Vector3(4.05, RIM_Y, 15.5), Vector3(4.05, RIM_Y, 13.0))
	_slab(s, "DoorFloor", Vector3(4, RIM_Y - 0.4, 10), Vector3(7, RIM_Y, 13), M_DAIS, true, &"scene_ground")
	# --- South mass between the well (z 10) and the hall (z 13).
	_slab(s, "MassW", Vector3(-11, BOTTOM_Y - 1, 10), Vector3(-7, ROOF, 13), M_ASHLAR)
	_slab(s, "MassA3Low", Vector3(-7, BOTTOM_Y - 1, 10), Vector3(-4, 0, 13), M_ASHLAR)
	_slab(s, "MassA3High", Vector3(-7, 3, 10), Vector3(-4, ROOF, 13), M_ASHLAR)
	_slab(s, "MassA3Back", Vector3(-7, 0, 12.5), Vector3(-4, 3, 13), M_BRICK)
	_slab(s, "A3Floor", Vector3(-7, -0.4, 10), Vector3(-4, 0, 12.5), M_DAIS, true, &"scene_ground")
	_slab(s, "MassMidW", Vector3(-4, BOTTOM_Y - 1, 10), Vector3(-2.4, ROOF, 13), M_ASHLAR)
	_slab(s, "MassRecessTop", Vector3(-2.4, 3.6, 10), Vector3(2.4, ROOF, 12.7), M_ASHLAR)
	_slab(s, "GateFrameW", Vector3(-2.4, BOTTOM_Y - 1, 12.7), Vector3(-1.6, ROOF, 13), M_TRIM)
	_slab(s, "GateFrameE", Vector3(1.6, BOTTOM_Y - 1, 12.7), Vector3(2.4, ROOF, 13), M_TRIM)
	_slab(s, "GateSill", Vector3(-1.6, BOTTOM_Y - 1, 12.7), Vector3(1.6, 0, 13), M_TRIM)
	_slab(s, "GateLintel", Vector3(-1.6, 3.4, 12.7), Vector3(1.6, ROOF, 13), M_TRIM)
	_slab(s, "RecessPit", Vector3(-2.4, BOTTOM_Y - 1, 10.6), Vector3(2.4, BOTTOM_Y - 0.3, 12.7), M_IRON, true, &"scene_ground")
	_slab(s, "RecessSill", Vector3(-2.4, BOTTOM_Y - 1, 10), Vector3(2.4, BOTTOM_Y, 10.6), M_TRIM, true, &"scene_ground")
	_slab(s, "LeverCorbel", Vector3(-2.4, -0.4, 10.0), Vector3(-1.6, 0, 12.7), M_TRIM)
	_slab(s, "LedgeE", Vector3(1.6, -0.4, 10.0), Vector3(2.4, 0, 12.7), M_TRIM)
	_slab(s, "MassMidE", Vector3(2.4, BOTTOM_Y - 1, 10), Vector3(4, ROOF, 13), M_ASHLAR)
	_slab(s, "MassDoorLow", Vector3(4, BOTTOM_Y - 1, 10), Vector3(7, RIM_Y - 0.4, 13), M_ASHLAR)
	_slab(s, "MassDoorTop", Vector3(4, 8.5, 10), Vector3(7, ROOF, 13), M_ASHLAR)
	_slab(s, "MassE", Vector3(7, BOTTOM_Y - 1, 10), Vector3(11, ROOF, 13), M_ASHLAR)
	# --- Well walls, roof, bottom.
	_slab(s, "WallE", Vector3(10, BOTTOM_Y - 1, -11), Vector3(11, ROOF, 10), M_BRICK)
	_slab(s, "WallN_W", Vector3(-11, BOTTOM_Y - 1, -11), Vector3(7.5, ROOF, -10), M_BRICK)
	_slab(s, "WallN_E", Vector3(9.5, BOTTOM_Y - 1, -11), Vector3(10, ROOF, -10), M_BRICK)
	_slab(s, "WallN_A4Low", Vector3(7.5, BOTTOM_Y - 1, -11), Vector3(9.5, -2.5, -10), M_BRICK)
	_slab(s, "WallN_Mid", Vector3(7.5, 0.5, -11), Vector3(9.5, 2.5, -10), M_BRICK)
	# Alcove A4 (north wall at P3): the lower seal's wave entrance.
	_slab(s, "A4Floor", Vector3(7.5, -2.9, -12.5), Vector3(9.5, -2.5, -10), M_DAIS, true, &"scene_ground")
	_slab(s, "A4Back", Vector3(7, -2.9, -13), Vector3(10, 2.1, -12.5), M_BRICK)
	_slab(s, "A4SideW", Vector3(7, -2.9, -12.5), Vector3(7.5, 2.1, -11), M_BRICK)
	_slab(s, "A4SideE", Vector3(9.5, -2.9, -12.5), Vector3(10, 2.1, -11), M_BRICK)
	_slab(s, "A4Roof", Vector3(7.5, 0.5, -12.5), Vector3(9.5, 0.9, -11), M_VAULT)
	_slab(s, "WallN_A1High", Vector3(7.5, 5.5, -11), Vector3(9.5, ROOF, -10), M_BRICK)
	_slab(s, "A1Floor", Vector3(7.5, 2.1, -12.5), Vector3(9.5, 2.5, -10), M_DAIS, true, &"scene_ground")
	_slab(s, "A1Back", Vector3(7, 2.1, -13), Vector3(10, 5.9, -12.5), M_BRICK)
	_slab(s, "A1SideW", Vector3(7, 2.1, -12.5), Vector3(7.5, 5.9, -11), M_BRICK)
	_slab(s, "A1SideE", Vector3(9.5, 2.1, -12.5), Vector3(10, 5.9, -11), M_BRICK)
	_slab(s, "A1Roof", Vector3(7, 5.5, -12.5), Vector3(10, 5.9, -11), M_VAULT)
	_slab(s, "WallW_N", Vector3(-11, BOTTOM_Y - 1, -11), Vector3(-10, ROOF, -1.5), M_BRICK)
	_slab(s, "WallW_S", Vector3(-11, BOTTOM_Y - 1, 1.5), Vector3(-10, ROOF, 10), M_BRICK)
	_slab(s, "WallW_Mid", Vector3(-11, -1.5, -1.5), Vector3(-10, 0, 1.5), M_BRICK)
	_slab(s, "WallW_Top", Vector3(-11, 3, -1.5), Vector3(-10, ROOF, 1.5), M_BRICK)
	_slab(s, "A2Floor", Vector3(-12.5, -0.4, -1.5), Vector3(-10, 0, 1.5), M_DAIS, true, &"scene_ground")
	_slab(s, "A2Back", Vector3(-13, -0.4, -2), Vector3(-12.5, 3.4, 2), M_BRICK)
	_slab(s, "A2SideN", Vector3(-12.5, -0.4, -2), Vector3(-11, 3.4, -1.5), M_BRICK)
	_slab(s, "A2SideS", Vector3(-12.5, -0.4, 1.5), Vector3(-11, 3.4, 2), M_BRICK)
	_slab(s, "A2Roof", Vector3(-12.5, 3, -1.5), Vector3(-11, 3.4, 1.5), M_VAULT)
	_slab(s, "WellRoof", Vector3(-11, ROOF, -11), Vector3(11, ROOF + 0.4, 13), M_VAULT)
	_slab(s, "Bottom", Vector3(-10, BOTTOM_Y - 0.4, -10), Vector3(10, BOTTOM_Y, 10), M_FLAG, true, &"scene_ground")
	_slab(s, "EastFill", Vector3(7, BOTTOM_Y, -10), Vector3(10, -2.9, 7), M_BRICK)
	# Side room behind the bottom side door (west wall, z -1.5..1.5).
	_slab(s, "SideFloor", Vector3(-15, BOTTOM_Y - 0.4, -3), Vector3(-10, BOTTOM_Y, 3), M_FLAG, true, &"scene_ground")
	_slab(s, "SideWallN", Vector3(-15.4, BOTTOM_Y, -3.4), Vector3(-11, -1.1, -3), M_BRICK)
	_slab(s, "SideWallS", Vector3(-15.4, BOTTOM_Y, 3), Vector3(-11, -1.1, 3.4), M_BRICK)
	_slab(s, "SideWallW", Vector3(-15.4, BOTTOM_Y, -3), Vector3(-15, -1.1, 3), M_BRICK)
	_slab(s, "SideRoof", Vector3(-15.4, -1.5, -3.4), Vector3(-11, -1.1, 3.4), M_VAULT)
	# --- Ring platforms (y 5 -> -5) and rails on the void edge.
	_slab(s, "P0", Vector3(2, RIM_Y - 0.4, 7), Vector3(10, RIM_Y, 10), M_DAIS, true, &"scene_ground")
	_rail(s, "RailP0", Vector3(2, RIM_Y, 7.05), Vector3(7, RIM_Y, 7.05))
	_rail(s, "RailP0End", Vector3(2.05, RIM_Y, 7.0), Vector3(2.05, RIM_Y, 10.0))
	_ramp(s, "R1", Vector3(8.5, 2.5, -7), Vector3(8.5, RIM_Y, 7), 3.0, M_DAIS)
	_rail(s, "RailR1", Vector3(6.95, RIM_Y, 7), Vector3(6.95, 2.5, -7))
	_slab(s, "P1", Vector3(7, 2.1, -10), Vector3(10, 2.5, -7), M_DAIS, true, &"scene_ground")
	_ramp(s, "R2", Vector3(7, 2.5, -8.5), Vector3(-7, 0, -8.5), 3.0, M_DAIS)
	_rail(s, "RailR2", Vector3(7, 2.5, -6.95), Vector3(-7, 0, -6.95))
	_slab(s, "P2_NW", Vector3(-10, -0.4, -10), Vector3(-7, 0, -7), M_DAIS, true, &"scene_ground")
	_slab(s, "P2_W", Vector3(-10, -0.4, -7), Vector3(-7, 0, 7), M_DAIS, true, &"scene_ground")
	_slab(s, "P2_S", Vector3(-10, -0.4, 7), Vector3(10, 0, 10), M_DAIS, true, &"scene_ground")
	_rail(s, "RailP2W", Vector3(-6.95, 0, -7), Vector3(-6.95, 0, 7))
	_rail(s, "RailP2S", Vector3(-7, 0, 6.95), Vector3(7, 0, 6.95))
	_rail(s, "RailRecess", Vector3(-2.4, 0, 9.93), Vector3(2.4, 0, 9.93))
	_ramp(s, "R3", Vector3(8.5, -2.5, -7), Vector3(8.5, 0, 7), 3.0, M_DAIS)
	_rail(s, "RailR3", Vector3(6.95, 0, 7), Vector3(6.95, -2.5, -7))
	_slab(s, "P3", Vector3(7, -2.9, -10), Vector3(10, -2.5, -7), M_DAIS, true, &"scene_ground")
	# Ring band soffit edges (iron trim under each slab edge on the void side, reads the levels).
	for y in [RIM_Y, 0.0]:
		_slab(s, "Trim_%d" % int(y), Vector3(-7.1, y - 0.6, 6.8), Vector3(7.1, y - 0.4, 7.0), M_IRON, false)


## Regroup the structure boxes under one holder per material (Structure/M_<name>), so the load
## stager can reveal one new material per frame on the cold first frame.
func _group_by_material(structure: Node3D) -> void:
	var holders: Dictionary = {}
	for child in structure.get_children():
		var mesh := child as MeshInstance3D
		if mesh == null:
			continue
		var key := mesh.material_override.resource_path.get_file().get_basename()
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


# ---------- Landmark (entry hall) ----------


func _place_landmark(level: Node3D) -> void:
	var lm := _node(level, "Landmark")
	var window := _instance(lm, WINDOW, "Window", Vector3(0, 0, 27.0), 0.0)
	window.add_to_group(&"d54m4_landmark", true)
	var statue := _instance(lm, STATUE, "Statue", Vector3(0, 0.12, 23.5), PI)
	statue.add_to_group(&"d54m4_landmark", true)
	_slab(lm, "StatueDais", Vector3(-2.5, 0, 22.2), Vector3(2.5, 0.12, 24.6), M_DAIS, false, &"scene_ground")
	for side in [-1.0, 1.0]:
		var c := _instance(lm, CANDELABRUM, "Candelabrum_%d" % int(side), Vector3(1.9 * side, 0.12, 23.0), 0.0)
		c.add_to_group(&"d54m4_landmark", true)
		_instance(lm, CANDLES, "Candles_%d" % int(side), Vector3(1.0 * side, 0.12, 22.8), side)
	_instance(lm, CHANDELIER, "Chandelier", Vector3(0, 7.2, 19.0), 0.0)
	_slab(lm, "Carpet", Vector3(-1.2, 0, 13.0), Vector3(1.2, 0.02, 22.2), "res://assets/v2_hall/materials/v2_carpet.tres", false, &"scene_ground")


# ---------- Machines ----------


func _mover_body(parent: Node, node_name: String, xform: Transform3D) -> AnimatableBody3D:
	var body := AnimatableBody3D.new()
	body.name = node_name
	body.transform = xform
	body.set_script(load(MOVER))
	_add(parent, body)
	return body


func _shape(parent: Node, node_name: String, size: Vector3, pos: Vector3) -> void:
	var shape := CollisionShape3D.new()
	shape.name = node_name
	var bs := BoxShape3D.new()
	bs.size = size
	shape.shape = bs
	shape.position = pos
	_add(parent, shape)


func _place_machines(level: Node3D) -> void:
	var m := _node(level, "Machines")
	# Relic core on its plinth at the bottom centre (E to take) + the light column through the well.
	var core := StaticBody3D.new()
	core.name = "RelicCore"
	core.position = Vector3(0, BOTTOM_Y, 0)
	core.set_script(load(CORE_SCRIPT))
	_add(m, core)
	_shape(core, "Shape", Vector3(1.6, 2.4, 1.6), Vector3(0, 1.2, 0))
	_box(core, "Plinth", Vector3(1.8, 1.0, 1.8), Transform3D(Basis(), Vector3(0, 0.5, 0)), M_TRIM, false)
	_box(core, "Cap", Vector3(1.2, 0.2, 1.2), Transform3D(Basis(), Vector3(0, 1.1, 0)), M_IRON, false)
	var crystal := _node(core, "Crystal", Vector3(0, 1.7, 0))
	var gem := MeshInstance3D.new()
	gem.name = "Gem"
	var prism := CylinderMesh.new()
	prism.top_radius = 0.0
	prism.bottom_radius = 0.38
	prism.height = 0.7
	prism.radial_segments = 6
	prism.rings = 1
	gem.mesh = prism
	gem.material_override = load(M_CORE)
	gem.position = Vector3(0, 0.35, 0)
	_add(crystal, gem)
	gem.add_to_group(&"scene_surface_exempt", true)
	var gem2 := gem.duplicate() as MeshInstance3D
	gem2.name = "GemLow"
	gem2.rotation = Vector3(PI, 0, 0)
	gem2.position = Vector3(0, -0.35, 0)
	_add(crystal, gem2)
	var glow := _omni(core, "Glow", Vector3(0, 1.7, 0), Color(1.0, 0.72, 0.3), 3.0, 7.0)
	glow.name = "Glow"
	var beam := _cylinder(m, "CoreBeam", Vector3(0, BOTTOM_Y + 2.2, 0), Vector3(0, ROOF, 0), 0.7, M_BEAM, &"scene_surface_exempt")
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Last ramp R4 (north band, -2.5 -> -5), hinged at its top end on P3. Closed pose = deployed
	# (sloping down to the bottom); open pose = swung up level, the foot 2.5 m above the floor
	# (stowed) once the core is taken.
	var tilt := atan2(RIM_Y * 0.5, 14.0)
	var r4len := Vector2(14.0, RIM_Y * 0.5).length()
	var ramp := _mover_body(m, "LastRamp", Transform3D(Basis(Vector3.BACK, tilt), Vector3(7, -2.5, -8.5)))
	ramp.set(&"open_rotation_degrees", Vector3(0, 0, -rad_to_deg(tilt)))
	_shape(ramp, "Shape", Vector3(r4len + 0.3, 0.4, 3.0), Vector3(-r4len * 0.5, -0.2, 0))
	_box(ramp, "Plate", Vector3(r4len + 0.3, 0.4, 3.0), Transform3D(Basis(), Vector3(-r4len * 0.5, -0.2, 0)), M_IRON, false, &"scene_ground")
	# Void-side rail: local +Z is world south (the void at z -7).
	# No rail: the last ramp is the way down; stepping off its side drops at most 2.5 m to the bottom.
	# Cargo lift car: closed pose = parked at the top (y 0, behind the recess rail); open = bottom.
	# Deck z 10.6..12.6: the 0.6 m gap to the recess rail keeps a rider clear of the rail and the
	# walkway soffit while it rises.
	var car := _mover_body(m, "LiftCar", Transform3D(Basis(), Vector3(0, 0, 11.6)))
	car.set(&"open_offset", Vector3(0, BOTTOM_Y, 0))
	car.set(&"ease_amount", 0.6)
	_shape(car, "Shape", Vector3(3.1, 0.3, 2.0), Vector3(0, -0.15, 0))
	_box(car, "Deck", Vector3(3.1, 0.3, 2.0), Transform3D(Basis(), Vector3(0, -0.15, 0)), M_IRON, false, &"scene_ground")
	for side in [-1.0, 1.0]:
		_box(car, "Beam_%d" % int(side), Vector3(0.18, 3.2, 0.18), Transform3D(Basis(), Vector3(1.45 * side, 1.6, 0.85)), M_CRIMSON, false)
	_box(car, "Header", Vector3(3.1, 0.25, 0.25), Transform3D(Basis(), Vector3(0, 3.2, 0.85)), M_CRIMSON, false)
	# Side rails keep a rider inside x +-1 (clear of the lever corbel and ledge while rising).
	for side in [-1.0, 1.0]:
		_shape(car, "RailShape_%d" % int(side), Vector3(0.1, 1.1, 2.0), Vector3(1.45 * side, 0.55, 0))
		_box(car, "Rail_%d" % int(side), Vector3(0.1, 1.1, 2.0), Transform3D(Basis(), Vector3(1.45 * side, 0.55, 0)), M_CRIMSON, false)
	var lamp := _omni(car, "Lamp", Vector3(0, 2.9, 0.5), Color(1.0, 0.45, 0.15), 1.2, 5.0)
	lamp.name = "Lamp"
	# Grate gate (bars, each its own collider so view rays pass between them); slides up 3.6 m.
	var grate := _mover_body(m, "Grate", Transform3D(Basis(), Vector3(0, 0, 12.85)))
	grate.set(&"open_offset", Vector3(0, 3.6, 0))
	var bars := 10  # even: no bar on the centre line, so the view axis through the gate stays open
	for i in bars:
		var x := -1.45 + 2.9 * float(i) / float(bars - 1)
		_shape(grate, "BarShape_%d" % i, Vector3(0.07, 3.4, 0.07), Vector3(x, 1.7, 0))
		_box(grate, "Bar_%d" % i, Vector3(0.07, 3.4, 0.07), Transform3D(Basis(), Vector3(x, 1.7, 0)), M_IRON, false)
	for k in 4:
		var y: float = [0.12, 1.15, 2.35, 3.3][k]
		_shape(grate, "RodShape_%d" % k, Vector3(3.2, 0.07, 0.09), Vector3(0, y, 0))
		_box(grate, "Rod_%d" % k, Vector3(3.2, 0.07, 0.09), Transform3D(Basis(), Vector3(0, y, 0)), M_IRON, false)
	_box(grate, "Bolt", Vector3(0.3, 0.22, 0.2), Transform3D(Basis(), Vector3(0, 1.15, 0.12)), M_CRIMSON, false)
	# Combat seals (arena locks): iron portcullis at the head of R2 (on P1) and at the head of R3 (SE
	# corner of the grate walkway); they slide up once the wave in front of them is cleared. Red lamp
	# while locked, green when open (the mission recolours "Lamp").
	_seal(m, "SealR2", Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(6.9, 2.5, -8.5)))
	_seal(m, "SealR3", Transform3D(Basis(), Vector3(8.5, 0.0, 6.9)))
	_seal(m, "SealR4", Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(6.85, -2.5, -8.5)))
	# Lever on the corbel beside the grate (inside, reachable from the lift car only); locked until the
	# car arrives at the top.
	var lever := _instance(m, LEVER, "GateLever", Vector3(-2.0, 0, 11.7), PI * 0.5)
	lever.set(&"enabled", false)
	lever.set(&"prompt_key", "d54.m4.prompt.lever")
	lever.set(&"prompt_default", "Pull gate lever")
	# Side door at the bottom of the west wall (sinks into the floor with the power).
	var door := _mover_body(m, "SideDoor", Transform3D(Basis(), Vector3(-10.5, BOTTOM_Y, 0)))
	door.set(&"open_offset", Vector3(0, -3.6, 0))
	_shape(door, "Shape", Vector3(0.3, 3.5, 3.0), Vector3(0, 1.75, 0))
	_box(door, "Leaf", Vector3(0.3, 3.5, 3.0), Transform3D(Basis(), Vector3(0, 1.75, 0)), M_CRIMSON, false)
	# Carried core: follows the marine (behind his back) once taken; hidden until then.
	var carried := _node(m, "CarriedCore", Vector3(0, -30, 0))
	var cg := gem.duplicate() as MeshInstance3D
	cg.name = "Gem"
	cg.scale = Vector3(0.6, 0.6, 0.6)
	cg.position = Vector3.ZERO
	_add(carried, cg)
	var cl := _omni(carried, "Glow", Vector3.ZERO, Color(1.0, 0.72, 0.3), 1.6, 4.5)
	cl.name = "Glow"
	carried.visible = false
	# Core badge (level-owned HUD element, shown while the marine carries the core).
	var hud := CanvasLayer.new()
	hud.name = "CoreHud"
	hud.layer = 6
	hud.visible = false
	_add(level, hud)
	var badge := Label.new()
	badge.name = "Badge"
	badge.text = "◆ 圣芯"
	badge.anchor_left = 0.5
	badge.anchor_right = 0.5
	badge.offset_left = -80
	badge.offset_right = 80
	badge.offset_top = 92
	badge.offset_bottom = 124
	badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	badge.add_theme_font_size_override(&"font_size", 22)
	badge.add_theme_color_override(&"font_color", Color(1.0, 0.8, 0.35))
	badge.add_theme_color_override(&"font_outline_color", Color(0.1, 0.05, 0.0))
	badge.add_theme_constant_override(&"outline_size", 6)
	_add(hud, badge)
	# Evac ring in the entry hall centre.
	var exit := _instance(m, EVAC, "Evac", Vector3(0, 0.05, 18.5), 0.0)
	exit.add_to_group(&"d54m4_exit", true)
	# Spawn cues (two lights moved to wave entrances ~1 s before enemies step in) and sounds.
	for i in 2:
		var cue := _omni(m, "CueLight_%d" % i, Vector3(0, -30, 0), Color(1.0, 0.35, 0.15), 3.0, 9.0)
		cue.visible = false
		var cue_sound := AudioStreamPlayer3D.new()
		cue_sound.name = "CueSound_%d" % i
		cue_sound.stream = load("res://audio/sfx/world/door_open_01.wav")
		cue_sound.bus = &"SFX"
		cue_sound.unit_size = 8.0
		_add(m, cue_sound)
	var event := AudioStreamPlayer3D.new()
	event.name = "EventSound"
	event.bus = &"SFX"
	event.unit_size = 14.0
	_add(m, event)
	var lift_sound := AudioStreamPlayer3D.new()
	lift_sound.name = "LiftSound"
	lift_sound.stream = load("res://audio/sfx/world/elevator_01.wav")
	lift_sound.bus = &"SFX"
	lift_sound.unit_size = 10.0
	_add(car, lift_sound)


func _seal(m: Node3D, node_name: String, xform: Transform3D) -> void:
	var seal := _mover_body(m, node_name, xform)
	seal.set(&"open_offset", Vector3(0, 3.3, 0))
	for i in 8:
		var x := -1.4 + 2.8 * float(i) / 7.0
		_shape(seal, "BarShape_%d" % i, Vector3(0.08, 3.2, 0.08), Vector3(x, 1.6, 0))
		_box(seal, "Bar_%d" % i, Vector3(0.08, 3.2, 0.08), Transform3D(Basis(), Vector3(x, 1.6, 0)), M_IRON, false)
	for k in 3:
		var y: float = [0.15, 1.6, 3.05][k]
		_shape(seal, "RodShape_%d" % k, Vector3(3.0, 0.08, 0.1), Vector3(0, y, 0))
		_box(seal, "Rod_%d" % k, Vector3(3.0, 0.08, 0.1), Transform3D(Basis(), Vector3(0, y, 0)), M_CRIMSON, false)
	var lamp_mesh := MeshInstance3D.new()
	lamp_mesh.name = "LampMesh"
	var sphere := SphereMesh.new()
	sphere.radius = 0.14
	sphere.height = 0.28
	lamp_mesh.mesh = sphere
	var mat := StandardMaterial3D.new()
	mat.resource_local_to_scene = true
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(1.0, 0.2, 0.1)
	lamp_mesh.material_override = mat
	lamp_mesh.position = Vector3(0, 3.35, 0.1)
	_add(seal, lamp_mesh)
	lamp_mesh.add_to_group(&"scene_surface_exempt", true)
	var lamp := _omni(seal, "Lamp", Vector3(0, 3.0, 0.6), Color(1.0, 0.2, 0.1), 1.4, 6.0)
	lamp.name = "Lamp"


## Nav link down the last ramp (the ramp is a mover outside the bake); off once it is stowed.
func _place_links(level: Node3D) -> void:
	var links := _node(level, "NavLinks")
	var l := NavigationLink3D.new()
	l.name = "RampLink"
	l.start_position = Vector3(8.5, -2.5, -8.5)
	l.end_position = Vector3(-8.5, BOTTOM_Y, -8.5)
	l.bidirectional = true
	l.enabled = true
	_add(links, l)


# ---------- Gameplay markers ----------


func _place_gameplay(level: Node3D) -> void:
	var way := _node(level, "Waypoints")
	# Ring route (objective targets in order while descending).
	var route: Array = [
		["W0_Rim", Vector3(5.5, RIM_Y, 8.5)],
		["W1_P1", Vector3(8.5, 2.5, -8.5)],
		["W2_NW", Vector3(-8.5, 0, -8.5)],
		["W3_Grate", Vector3(0, 0, 8.6)],
		["W4_SE", Vector3(8.5, 0, 8.5)],
		["W5_P3", Vector3(8.5, -2.5, -8.5)],
		["W6_Bottom", Vector3(-8.5, BOTTOM_Y, -8.5)],
	]
	for i in route.size():
		var mk := _marker(way, String(route[i][0]), route[i][1])
		mk.add_to_group(&"d54m4_route", true)
		mk.set_meta(&"index", i)
	var cps := _node(level, "Checkpoints")
	_marker(cps, "CP_grate", Vector3(0, 0, 8.4), PI)
	_marker(cps, "CP_core", Vector3(0, BOTTOM_Y, 3.2), 0.0)
	_marker(cps, "CP_top", Vector3(0, 0.05, 11.0), PI)
	var spawns := _node(level, "SpawnPoints")
	var points: Dictionary = {
		"a1": [Vector3(8.5, 2.5, -11.6), Vector3(8.0, 2.5, -12.0), Vector3(9.0, 2.5, -11.2)],
		"a2": [Vector3(-11.6, 0, -0.7), Vector3(-11.6, 0, 0.7), Vector3(-12.0, 0, 0.0)],
		"a3": [Vector3(-5.5, 0, 11.5), Vector3(-6.3, 0, 11.8), Vector3(-4.7, 0, 11.2)],
		"feed": [Vector3(3.0, BOTTOM_Y, 3.0), Vector3(-3.0, BOTTOM_Y, 3.5), Vector3(-3.5, BOTTOM_Y, -3.0), Vector3(3.5, BOTTOM_Y, -2.5)],
		"side": [Vector3(-13.0, BOTTOM_Y, -1.5), Vector3(-13.0, BOTTOM_Y, 1.5), Vector3(-14.0, BOTTOM_Y, 0.0), Vector3(-12.0, BOTTOM_Y, 0.0)],
		"air": [Vector3(-3.0, 6.5, 0.0), Vector3(3.0, 6.5, 1.0)],
		"lift": [Vector3(0, BOTTOM_Y + 0.1, 9.2)],
		"feed_up": [Vector3(8.5, 3.4, -2.0), Vector3(8.2, 2.9, -5.0), Vector3(8.8, 2.5, -8.0)],
		"p1": [Vector3(9.2, 2.5, -9.3)],
		"rim": [Vector3(5.5, RIM_Y, 11.8), Vector3(5.0, RIM_Y, 12.4)],
		"pit": [Vector3(-1.0, BOTTOM_Y, 10.3), Vector3(1.0, BOTTOM_Y, 10.3)],
		"p3": [Vector3(9.2, -2.5, -9.3)],
		"a4": [Vector3(8.5, -2.5, -11.6), Vector3(8.0, -2.5, -12.0), Vector3(9.0, -2.5, -11.2)],
		"door": [Vector3(5.5, RIM_Y, 11.8), Vector3(5.0, RIM_Y, 12.6), Vector3(6.0, RIM_Y, 12.2)],
		"landing": [Vector3(5.5, RIM_Y, 14.2)],
	}
	for room in points:
		var list: Array = points[room]
		for i in list.size():
			var mk := _marker(spawns, "%s_%d" % [room, i], list[i])
			mk.add_to_group(&"d54m4_spawn", true)
			mk.set_meta(&"room", StringName(room))
	_node(level, "Encounters")
	var prewarm := _instance(level, PREWARM, "MonsterPrewarm", Vector3(0, 0, 20.0), 0.0)
	var paths := PackedStringArray()
	for n in [
		"Xeno",
		"XenoSpitter",
		"XenoWinged",
		"XenoBrute",
		"XenoAcid",
		"XenoAcidPuddle",
		"XenoCorpse",
		"XenoSpitterCorpse",
		"XenoWingedCorpse",
		"XenoBruteCorpse",
	]:
		paths.append("res://game/v2/enemies/%s.tscn" % n)
	prewarm.set(&"scene_paths", paths)


func _place_pickups(level: Node3D) -> void:
	var holder := _node(level, "Pickups")
	var items: Array = [
		[AMMO, Vector3(9.0, RIM_Y, 9.0)],
		[HEALTH, Vector3(9.2, 2.5, -9.2)],
		[SHARD, Vector3(-9.0, 0.0, -9.0)],
		[AMMO, Vector3(-8.5, 0.0, 3.0)],
		[AMMO, Vector3(5.0, 0.0, 9.2)],
		[HEALTH, Vector3(9.2, -2.5, -9.2)],
		[AMMO, Vector3(-6.0, BOTTOM_Y, 6.0)],
		[HEALTH, Vector3(5.5, BOTTOM_Y, 6.5)],
		[SHARD, Vector3(-8.5, BOTTOM_Y, -4.0)],
	]
	for i in items.size():
		_instance(holder, String(items[i][0]), "Item_%d" % i, items[i][1], 0.0)


func _place_lights(level: Node3D) -> void:
	var lights := _node(level, "Lights")
	var warm := Color(1.0, 0.58, 0.28)
	var cold := Color(0.45, 0.6, 1.0)
	var gold := Color(1.0, 0.72, 0.3)
	# Entry hall.
	_omni(lights, "HallWindow", Vector3(0, 3.0, 25.6), cold, 1.6, 8.0)
	_omni(lights, "HallCandles", Vector3(0, 1.6, 22.0), warm, 1.8, 7.0)
	_omni(lights, "HallNorth", Vector3(-3.0, 4.0, 15.0), warm, 1.0, 9.0)
	_omni(lights, "HallRampTop", Vector3(5.5, 7.6, 14.2), warm, 1.2, 7.0)
	_omni(lights, "OutsideWindow", Vector3(0, 3.0, 28.0), cold, 2.0, 3.0)
	# Well: core glow lights the shaft so the core reads from the rim.
	_omni(lights, "CoreLow", Vector3(0, BOTTOM_Y + 1.5, 0), gold, 2.8, 9.0)
	_omni(lights, "CoreHigh", Vector3(0, 2.5, 0), gold, 1.6, 10.0)
	_omni(lights, "RimLamp", Vector3(6.0, 7.6, 8.6), warm, 1.3, 8.0)
	_omni(lights, "P1Lamp", Vector3(8.6, 5.0, -8.6), warm, 1.2, 7.0)
	_omni(lights, "NWLamp", Vector3(-8.6, 2.6, -8.6), warm, 1.0, 7.0)
	_omni(lights, "WLamp", Vector3(-9.6, 2.6, 2.5), warm, 1.0, 7.0)
	_omni(lights, "SLamp", Vector3(-4.5, 2.6, 9.6), warm, 1.0, 7.0)
	_omni(lights, "RecessLamp", Vector3(0, 3.2, 10.6), warm, 1.0, 6.0)
	_omni(lights, "SELamp", Vector3(8.6, 2.4, 8.6), warm, 1.0, 7.0)
	_omni(lights, "P3Lamp", Vector3(8.6, 0.0, -8.6), warm, 1.0, 7.0)
	_omni(lights, "A1Lamp", Vector3(8.5, 4.6, -11.8), Color(0.9, 0.3, 0.2), 0.7, 4.0)
	_omni(lights, "A2Lamp", Vector3(-11.8, 2.4, 0), Color(0.9, 0.3, 0.2), 0.7, 4.0)
	_omni(lights, "A3Lamp", Vector3(-5.5, 2.4, 11.8), Color(0.9, 0.3, 0.2), 0.7, 4.0)
	_omni(lights, "A4Lamp", Vector3(8.5, 0.0, -11.8), Color(0.9, 0.3, 0.2), 0.7, 4.0)
	# Bottom: dim amber before the power, cold electric white after (the mission recolours "Power_*").
	for i in 4:
		var x: float = [-6.0, 4.5, -6.0, 4.5][i]
		var z: float = [-5.0, -5.0, 6.0, 6.0][i]
		_omni(lights, "Power_%d" % i, Vector3(x, BOTTOM_Y + 3.6, z), Color(0.7, 0.32, 0.12), 0.5, 8.0)
	_omni(lights, "SideRoom", Vector3(-13.0, -2.4, 0), Color(0.9, 0.3, 0.2), 0.8, 5.0)


## Compatibility draws at most 32 positional lights per view: every level light fades with distance
## (core and power lights farther). Lights inside instanced scenes are left to their scene.
func _fade_lights(level: Node3D) -> void:
	var faded := 0
	for node in level.find_children("*", "Light3D", true, false):
		var light := node as Light3D
		if light is DirectionalLight3D or light.owner != level:
			continue
		var n := String(light.name)
		# Hall landmark lights stay on for the look through the grate from the far walkway (~19 m).
		var key := n.begins_with("Core") or n == "Glow" or n.begins_with("Hall") or n.begins_with("Outside")
		light.distance_fade_enabled = true
		light.distance_fade_begin = 22.0 if key else (16.0 if n.begins_with("Power") else 12.0)
		light.distance_fade_length = 4.0
		faded += 1
	_counts["faded_lights"] = faded


func _place_load_stager(level: Node3D) -> void:
	var stager := Node.new()
	stager.name = "LoadStager"
	stager.set_script(load("res://game/v2/bastion/load_stager.gd"))
	var stages: Array[NodePath] = []
	for child in level.get_node("Machines").get_children():
		if child is Node3D and not String(child.name).begins_with("Cue"):
			stages.append(NodePath("Machines/" + String(child.name)))
	for child in level.get_node("Generated/Navigation/Structure").get_children():
		var n := String(child.name)
		if n in ["M_v2_wet_flagstone", "M_v2_ashlar_wall"]:
			continue
		stages.append(NodePath("Generated/Navigation/Structure/" + n))
	for child in level.get_node("Pickups").get_children():
		stages.append(NodePath("Pickups/" + String(child.name)))
	# Landmark pieces last but one per frame (statue model, window, candelabra, chandelier).
	for child in level.get_node("Landmark").get_children():
		stages.append(NodePath("Landmark/" + String(child.name)))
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
	env.fog_light_color = Color(0.08, 0.08, 0.11)
	env.fog_density = 0.008
	world_env.environment = env
	level.add_child(world_env)
	world_env.owner = level


func _finish(ok: bool, data: Dictionary) -> void:
	var out := OS.get_environment("CHECK_OUT")
	if not out.is_empty():
		var file := FileAccess.open(out.path_join("result.json"), FileAccess.WRITE)
		file.store_string(JSON.stringify({ "ok": ok, "data": data }))
		file.close()
	print("D54_M4_BUILD_RESULT ok=%s data=%s" % [ok, JSON.stringify(data)])
	quit()
