extends SceneTree
## Generate D54-M3 "运棺铁轨" (res://game/d54/m3_railyard/D54Railyard.tscn, docs/design_d54.md §4 M3).
##   engine-cli check run --project <game> --script <game>/game/d54/m3_railyard/build_d54_m3.gd --headless
## A night railyard (y 0, +X east, -Z north = the push direction). Layout in metres:
##   yard pad x -30..30, z -44..80; perimeter ashlar walls 6 m; spawn (-3.6, 0, 66) facing the
##   north door. Track (Path3D "Track/Path", rail top y 0.22): straight x 0 from z 70 to 31,
##   switch 1 (frog z 31) -> S-curve east to x 12 at z 11 -> straight to z -11, switch 2 (frog
##   z -11) -> S-curve back west to x 0 at z -31 -> through the thin yard door (z -44) into the lift
##   (platform centre z -51). Unthrown switches lead into dead-end spurs with buffer stops.
##   Shed (货棚, shortcut) x -16..-5, z 32..56, doors on its south and north ends; high platform
##   (高台) east of switch 1 x 8..14, z 24..35 (2.4 m, ramp from the south); loading dock east of
##   the start lane x 4..9, z 44..55 (1.2 m). Lift room behind the north wall x -6.5..6.5,
##   z -44..-60, headframe tower above it (the level's landmark, visible from the spawn).
## The thin door leaves a gap on the spawn -> lift sight line, so the lift lamps show through it on
## entry. Navigation is baked from the static colliders in group `d54m3_nav` (the cart, the door
## leaves and the gate shutters are left out). Rebuilt whole on each run; edit this script, not the
## scene. A --script entry compiles before autoloads exist: game scripts are loaded with load().

const SCENE := "res://game/d54/m3_railyard/D54Railyard.tscn"
const THEME := "res://game/d54/m3_railyard/d54m3_theme.tres"
const NAV_GROUP := &"d54m3_nav"
const RAIL_Y := 0.22
const WALL_H := 6.0
const M_CONCRETE := "res://game/d54/m3_railyard/materials/d54m3_yard_concrete.tres"
const M_BALLAST := "res://game/d54/m3_railyard/materials/d54m3_ballast.tres"
const M_ASHLAR := "res://assets/v2_hall/materials/v2_ashlar_wall.tres"
const M_TRIM := "res://assets/v2_hall/materials/v2_stone_trim.tres"
const M_IRON := "res://assets/v2_hall/materials/v2_iron.tres"
const M_CRIMSON := "res://assets/v2_hall/materials/v2_iron_crimson.tres"
const M_WOOD := "res://assets/v2_hall/materials/v2_pew_wood.tres"
const M_SAND := "res://assets/v2_bastion/materials/v2b_sandbag.tres"
const M_CITY := "res://assets/v2_bastion/materials/v2b_city.tres"
const M_ASH := "res://assets/v2_bastion/materials/v2b_ash_ground.tres"
const M_FIRE := "res://assets/v2_bastion/materials/v2b_fire_card.tres"
const M_SKY := "res://assets/v2_bastion/materials/v2b_night_sky.tres"
const M_ROCK := "res://assets/v2_foundry/materials/v2f_forge_rock.tres"
const CART := "res://game/d54/common/TransportCart.tscn"
const LEVER := "res://game/d54/common/LeverSwitch.tscn"
const MOVER := "res://game/d54/common/mover.gd"
const AMMO := "res://game/level/PickupAmmo9.tscn"
const HEALTH := "res://game/level/PickupHealth.tscn"
const SPAWN := Vector3(-3.4, 0.0, 74.0)
## Lift lamp the spawn sight line aims at (through the door gap).
const LIFT_LAMP := Vector3(0.0, 2.6, -58.6)
const DOOR_Z := -44.0
const DOOR_HALF := 2.8
const DOOR_GAP := 0.9
const PADS: Array = [
	["chaingun", "res://game/level/WeaponPickupChaingun.tscn", Vector3(-10.5, 0.0, 44.0)],
	["dbs", "res://game/level/WeaponPickupDbs.tscn", Vector3(12.5, 2.4, 25.5)],
	["rocket", "res://game/level/WeaponPickupRocket.tscn", Vector3(24.0, 0.0, -2.0)],
]

var _level: Node3D
var _counts: Dictionary = {}
var _curve: Curve3D


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var level: Node3D = (load("res://game/level/level.gd") as Script).new() as Node3D
	_level = level
	level.name = "D54Railyard"
	level.set(&"level_id", &"d54_railyard")
	level.set(&"chapter", 4)
	level.set(&"display_name", "Coffin Rail")
	level.set(&"par_time", 420.0)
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
	var to_lamp := LIFT_LAMP - SPAWN
	_marker(anchors, "PlayerSpawn", SPAWN, atan2(-to_lamp.x, -to_lamp.z))
	_build_ground(geo)
	_build_walls(geo)
	_build_shed(geo)
	_build_platforms(geo)
	_build_yard_cover(geo)
	_build_lift_room(geo)
	var track := _build_track(level)
	_bake(region)
	_build_door(level)
	_build_gates(level)
	_build_backdrop(level)
	_place_lighting(level)
	_place_gameplay(level, track)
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


## Invisible wall (layer 1).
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


## One mesh from many boxes (sleepers, rails): a single draw call, no MultiMesh (headless bakes of
## MultiMesh lose their instance buffers in 4.7.2, scene contract H4).
func _merged(
		parent: Node,
		node_name: String,
		boxes: Array,
		mat_path: String,
		group: StringName
) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for b in boxes:
		var bm := BoxMesh.new()
		bm.size = b[0]
		st.append_from(bm, 0, b[1])
	var mesh := MeshInstance3D.new()
	mesh.name = node_name
	mesh.mesh = st.commit()
	mesh.material_override = load(mat_path)
	_add(parent, mesh)
	mesh.add_to_group(group, true)
	_count("merged")
	return mesh


## Container block (2.6 x 2.6 x 6.0 by default) with ribbed doors on one end; collision.
func _container(parent: Node, node_name: String, base: Vector3, yaw: float, crimson: bool) -> void:
	var size := Vector3(2.5, 2.6, 6.0)
	var holder := _node(parent, node_name, base)
	holder.rotation.y = yaw
	_box(
			holder,
			"Body",
			size,
			Transform3D(Basis(), Vector3(0, 1.3, 0)),
			M_CRIMSON if crimson else M_IRON,
			&"",
			true
	)
	for i in 5:
		var z := -2.4 + 1.2 * float(i)
		_box(
				holder,
				"Rib_%d" % i,
				Vector3(2.6, 0.12, 0.12),
				Transform3D(Basis(), Vector3(0, 2.62, z)),
				M_IRON,
				&"",
				false
		)
	_box(
			holder,
			"DoorBar",
			Vector3(0.08, 2.2, 0.06),
			Transform3D(Basis(), Vector3(0.5, 1.3, 3.02)),
			M_IRON,
			&"",
			false
	)
	_box(
			holder,
			"DoorBar2",
			Vector3(0.08, 2.2, 0.06),
			Transform3D(Basis(), Vector3(-0.5, 1.3, 3.02)),
			M_IRON,
			&"",
			false
	)
	_count("containers")


# ---------- Structure ----------


func _build_ground(geo: Node3D) -> void:
	_slab(
			geo,
			"YardPad",
			Vector3(-30, -0.4, -44),
			Vector3(30, 0.0, 80),
			M_CONCRETE,
			&"scene_ground",
			true
	)
	# Gate alcoves outside the perimeter (enemy entries): floor continues under the openings.
	_slab(
			geo,
			"AlcoveE1",
			Vector3(30, -0.4, 56),
			Vector3(34, 0.0, 62),
			M_CONCRETE,
			&"scene_ground",
			true
	)
	_slab(
			geo,
			"AlcoveE2",
			Vector3(30, -0.4, -10),
			Vector3(34, 0.0, -4),
			M_CONCRETE,
			&"scene_ground",
			true
	)
	_slab(
			geo,
			"AlcoveW1",
			Vector3(-34, -0.4, -26),
			Vector3(-30, 0.0, -20),
			M_CONCRETE,
			&"scene_ground",
			true
	)
	_slab(
			geo,
			"AlcoveN1",
			Vector3(16, -0.4, -48),
			Vector3(22, 0.0, -44),
			M_CONCRETE,
			&"scene_ground",
			true
	)
	# Floor under the yard door opening (the yard pad ends at the wall face, the lift room behind it).
	_slab(geo, "DoorSill", Vector3(-6.5, -0.4, DOOR_Z - 1.0), Vector3(6.5, 0.0, DOOR_Z), M_CONCRETE, &"scene_ground", true)
	# Alcove walls (three outer sides, so nobody walks off the pad once a shutter is up).
	for a in [
		[Vector3(30, 0, 55), Vector3(35, WALL_H, 56)], [Vector3(30, 0, 62), Vector3(35, WALL_H, 63)],
		[Vector3(34, 0, 56), Vector3(35, WALL_H, 62)],
		[Vector3(30, 0, -11), Vector3(35, WALL_H, -10)], [Vector3(30, 0, -4), Vector3(35, WALL_H, -3)],
		[Vector3(34, 0, -10), Vector3(35, WALL_H, -4)],
		[Vector3(-35, 0, -27), Vector3(-30, WALL_H, -26)], [Vector3(-35, 0, -20), Vector3(-30, WALL_H, -19)],
		[Vector3(-35, 0, -26), Vector3(-34, WALL_H, -20)],
		[Vector3(15, 0, -49), Vector3(16, WALL_H, -45)], [Vector3(22, 0, -49), Vector3(23, WALL_H, -45)],
		[Vector3(16, 0, -49), Vector3(22, WALL_H, -48)],
	]:
		_slab(geo, "AlcoveWall_%d" % int(_counts.get("boxes", 0)), a[0], a[1], M_ASHLAR, &"", true)


func _build_walls(geo: Node3D) -> void:
	var walls := _node(geo, "Walls")
	var t := 1.0
	# West wall with the W1 gate (z -26..-20).
	_slab(walls, "W_a", Vector3(-31, 0, -26), Vector3(-30, WALL_H, 80), M_ASHLAR, &"", true)
	_slab(walls, "W_b", Vector3(-31, 0, -45), Vector3(-30, WALL_H, -26), M_ASHLAR, &"", true)
	_hole(walls, "W_gate", Vector3(-31, 0, -26), Vector3(-30, WALL_H, -20))
	# East wall with E1 (z 56..62) and E2 (z -10..-4) gates.
	_slab(walls, "E_a", Vector3(30, 0, 62), Vector3(31, WALL_H, 81), M_ASHLAR, &"", true)
	_slab(walls, "E_b", Vector3(30, 0, -4), Vector3(31, WALL_H, 56), M_ASHLAR, &"", true)
	_slab(walls, "E_c", Vector3(30, 0, -45), Vector3(31, WALL_H, -10), M_ASHLAR, &"", true)
	_hole(walls, "E1_gate", Vector3(30, 0, 56), Vector3(31, WALL_H, 62))
	_hole(walls, "E2_gate", Vector3(30, 0, -10), Vector3(31, WALL_H, -4))
	# South wall behind the depot.
	_slab(walls, "S", Vector3(-31, 0, 80), Vector3(31, WALL_H, 81), M_ASHLAR, &"", true)
	# North wall: the door opening x -2.8..2.8 (lintel above 5.2), the N1 gate x 16..22.
	_slab(
			walls,
			"N_w",
			Vector3(-31, 0, DOOR_Z - t),
			Vector3(-6.5, WALL_H, DOOR_Z),
			M_ASHLAR,
			&"",
			true
	)
	_slab(
			walls,
			"N_dw",
			Vector3(-6.5, 0, DOOR_Z - t),
			Vector3(-DOOR_HALF, WALL_H, DOOR_Z),
			M_ASHLAR,
			&"",
			true
	)
	_slab(
			walls,
			"N_de",
			Vector3(DOOR_HALF, 0, DOOR_Z - t),
			Vector3(6.5, WALL_H, DOOR_Z),
			M_ASHLAR,
			&"",
			true
	)
	_slab(
			walls,
			"N_lintel",
			Vector3(-DOOR_HALF, 5.2, DOOR_Z - t),
			Vector3(DOOR_HALF, WALL_H, DOOR_Z),
			M_ASHLAR,
			&"",
			true
	)
	_slab(
			walls,
			"N_e1",
			Vector3(6.5, 0, DOOR_Z - t),
			Vector3(16, WALL_H, DOOR_Z),
			M_ASHLAR,
			&"",
			true
	)
	_slab(
			walls,
			"N_e2",
			Vector3(22, 0, DOOR_Z - t),
			Vector3(31, WALL_H, DOOR_Z),
			M_ASHLAR,
			&"",
			true
	)
	_hole(walls, "N1_gate", Vector3(16, 0, DOOR_Z - t), Vector3(22, WALL_H, DOOR_Z))
	# Trim caps.
	for cap in [
		[Vector3(-31.1, WALL_H, -45.1), Vector3(-29.9, WALL_H + 0.2, 81.1)],
		[Vector3(29.9, WALL_H, -45.1), Vector3(31.1, WALL_H + 0.2, 81.1)],
		[Vector3(-31.1, WALL_H, 79.9), Vector3(31.1, WALL_H + 0.2, 81.1)],
		[Vector3(-31.1, WALL_H, DOOR_Z - 1.1), Vector3(31.1, WALL_H + 0.2, DOOR_Z + 0.1)],
	]:
		_slab(walls, "Cap_%d" % _counts.get("boxes", 0), cap[0], cap[1], M_TRIM, &"", false)


## Gate frame around an opening (lintel above 3.4 m) in a perimeter wall.
func _hole(parent: Node, node_name: String, lo: Vector3, hi: Vector3) -> void:
	_slab(
			parent,
			node_name + "_Lintel",
			Vector3(lo.x, 3.4, lo.z),
			Vector3(hi.x, WALL_H, hi.z),
			M_ASHLAR,
			&"",
			true
	)
	var along_z := (hi.z - lo.z) > (hi.x - lo.x)
	var post := Vector3(0.0, 0.0, 0.5) if along_z else Vector3(0.5, 0.0, 0.0)
	_slab(
			parent,
			node_name + "_PostA",
			lo - post * 0.0,
			Vector3(hi.x, 3.4, hi.z)
			- (Vector3(0, 0, hi.z - lo.z) if along_z else Vector3(hi.x - lo.x, 0, 0))
			+ post,
			M_TRIM,
			&"",
			true
	)
	_slab(
			parent,
			node_name + "_PostB",
			Vector3(lo.x, 0, lo.z)
			+ (Vector3(0, 0, hi.z - lo.z) if along_z else Vector3(hi.x - lo.x, 0, 0))
			- post,
			Vector3(hi.x, 3.4, hi.z),
			M_TRIM,
			&"",
			true
	)


func _build_shed(geo: Node3D) -> void:
	var shed := _node(geo, "Shed")
	var x0 := -16.0
	var x1 := -5.0
	var z0 := 32.0
	var z1 := 56.0
	var h := 4.6
	# Long walls (west closed, east with two windows facing the track).
	_slab(shed, "WestWall", Vector3(x0 - 0.3, 0, z0), Vector3(x0, h, z1), M_ASHLAR, &"", true)
	_slab(shed, "EastWall_a", Vector3(x1, 0, z0), Vector3(x1 + 0.3, h, 38), M_ASHLAR, &"", true)
	_slab(shed, "EastWall_b", Vector3(x1, 0, 41), Vector3(x1 + 0.3, h, 47), M_ASHLAR, &"", true)
	_slab(shed, "EastWall_c", Vector3(x1, 0, 50), Vector3(x1 + 0.3, h, z1), M_ASHLAR, &"", true)
	for w in [[38.0, 41.0], [47.0, 50.0]]:
		_slab(
				shed,
				"Sill_%d" % int(w[0]),
				Vector3(x1, 0, w[0]),
				Vector3(x1 + 0.3, 1.1, w[1]),
				M_ASHLAR,
				&"",
				true
		)
		_slab(
				shed,
				"Head_%d" % int(w[0]),
				Vector3(x1, 3.0, w[0]),
				Vector3(x1 + 0.3, h, w[1]),
				M_ASHLAR,
				&"",
				true
		)
	# End walls with doors (x -12..-8).
	for z in [z0, z1]:
		var zz: float = z
		var lo := zz - 0.3 if zz == z0 else zz
		_slab(
				shed,
				"End_w_%d" % int(zz),
				Vector3(x0 - 0.3, 0, lo),
				Vector3(-12, h, lo + 0.3),
				M_ASHLAR,
				&"",
				true
		)
		_slab(
				shed,
				"End_e_%d" % int(zz),
				Vector3(-8, 0, lo),
				Vector3(x1 + 0.3, h, lo + 0.3),
				M_ASHLAR,
				&"",
				true
		)
		_slab(
				shed,
				"End_top_%d" % int(zz),
				Vector3(-12, 3.4, lo),
				Vector3(-8, h, lo + 0.3),
				M_ASHLAR,
				&"",
				true
		)
	# Roof (walkable for the spitters, not reachable by the marine).
	_slab(
			shed,
			"Roof",
			Vector3(x0 - 0.5, h, z0 - 0.5),
			Vector3(x1 + 0.5, h + 0.3, z1 + 0.5),
			M_IRON,
			&"",
			true
	)
	_slab(
			shed,
			"RoofLipW",
			Vector3(x0 - 0.5, h + 0.3, z0 - 0.5),
			Vector3(x0 - 0.2, h + 0.9, z1 + 0.5),
			M_CRIMSON,
			&"",
			true
	)
	_slab(
			shed,
			"RoofLipE",
			Vector3(x1 + 0.2, h + 0.3, z0 - 0.5),
			Vector3(x1 + 0.5, h + 0.9, z1 + 0.5),
			M_CRIMSON,
			&"",
			true
	)
	# Interior: crates as cover, a work bench.
	var crates: Array = [
		[Vector3(-14.2, 0, 52.0), 1.4],
		[Vector3(-14.4, 0, 50.4), 1.0],
		[Vector3(-7.0, 0, 36.0), 1.2],
		[Vector3(-14.0, 0, 39.0), 1.3],
		[Vector3(-6.6, 0, 45.2), 1.0],
	]
	for i in crates.size():
		var c: Array = crates[i]
		var s: float = c[1]
		_box(
				shed,
				"Crate_%d" % i,
				Vector3(s, s, s),
				Transform3D(
						Basis(Vector3.UP, 0.2 * float(i)),
						(c[0] as Vector3) + Vector3(0, s * 0.5, 0)
				),
				M_WOOD,
				&"",
				true
		)
	_slab(shed, "Bench", Vector3(-15.6, 0, 43.0), Vector3(-14.6, 0.95, 47.0), M_WOOD, &"", true)


func _build_platforms(geo: Node3D) -> void:
	var plat := _node(geo, "Platforms")
	# High platform east of switch 1 (top 2.4 m), ramp up from the south (z 41.5 -> 35); clears the cart's swept corners.
	var top := 2.4
	_slab(plat, "HighDeck", Vector3(8.0, 0, 24.0), Vector3(14.0, top, 35.0), M_ASHLAR, &"", true)
	_slab(
			plat,
			"HighDeckTop",
			Vector3(7.9, top, 23.9),
			Vector3(14.1, top + 0.08, 35.1),
			M_CONCRETE,
			&"scene_ground",
			true
	)
	_ramp(plat, "HighRamp", Vector3(11.0, 0, 41.5), Vector3(11.0, top, 35.0), 2.6)
	_slab(
			plat,
			"HighRailW",
			Vector3(7.9, top, 24.0),
			Vector3(8.1, top + 1.0, 35.0),
			M_IRON,
			&"",
			false
	)
	_slab(
			plat,
			"HighRailN",
			Vector3(7.9, top, 23.9),
			Vector3(14.1, top + 1.0, 24.1),
			M_IRON,
			&"",
			false
	)
	_blocker(plat, "HighRailBlockW", Vector3(7.9, top, 24.0), Vector3(8.1, top + 1.1, 35.0))
	_blocker(plat, "HighRailBlockN", Vector3(7.9, top, 23.9), Vector3(14.1, top + 1.1, 24.1))
	_slab(
			plat,
			"HighSand",
			Vector3(8.2, top, 28.0),
			Vector3(9.0, top + 0.7, 32.0),
			M_SAND,
			&"",
			true
	)
	# Loading dock east of the start lane (top 1.2 m), ramp from the south.
	var dock := 1.2
	_slab(plat, "Dock", Vector3(4.0, 0, 44.0), Vector3(9.0, dock, 55.0), M_ASHLAR, &"", true)
	_slab(
			plat,
			"DockTop",
			Vector3(3.9, dock, 43.9),
			Vector3(9.1, dock + 0.08, 55.1),
			M_CONCRETE,
			&"scene_ground",
			true
	)
	_ramp(plat, "DockRamp", Vector3(6.5, 0, 59.0), Vector3(6.5, dock, 55.0), 2.4)
	_slab(plat, "DockBumper", Vector3(3.8, 0.3, 44.0), Vector3(4.0, 1.0, 55.0), M_WOOD, &"", false)


## Walkable ramp from `lo` (bottom centre) to `hi` (top centre), `width` metres wide.
func _ramp(parent: Node, node_name: String, lo: Vector3, hi: Vector3, width: float) -> void:
	var run := Vector2(hi.x - lo.x, hi.z - lo.z)
	var length := sqrt(run.length_squared() + (hi.y - lo.y) * (hi.y - lo.y))
	var dir := (hi - lo).normalized()
	var side := dir.cross(Vector3.UP).normalized()
	var up := side.cross(dir).normalized()
	var basis := Basis(side, up, -dir)
	var center := (lo + hi) * 0.5 - up * 0.15
	_box(
			parent,
			node_name,
			Vector3(width, 0.3, length),
			Transform3D(basis, center),
			M_CONCRETE,
			&"scene_ground",
			true
	)


func _build_yard_cover(geo: Node3D) -> void:
	var cover := _node(geo, "Cover")
	# Start lane: container wall between the depot and the east yard (behind the dock).
	_container(cover, "C_lane_0", Vector3(12.0, 0, 50.0), 0.0, true)
	_container(cover, "C_lane_1", Vector3(12.0, 2.6, 50.6), 0.05, false)
	_container(cover, "C_lane_2", Vector3(16.0, 0, 66.0), PI * 0.5, false)
	# Depot (south): buffers and a stacked pair west of the spawn.
	_container(cover, "C_depot_0", Vector3(-12.0, 0, 70.0), PI * 0.5, false)
	_container(cover, "C_depot_1", Vector3(-12.0, 2.6, 70.2), PI * 0.5 + 0.04, true)
	_slab(
			cover,
			"DepotBuffer",
			Vector3(-1.4, 0, 72.0),
			Vector3(1.4, 1.2, 73.0),
			M_CRIMSON,
			&"",
			true
	)
	# Middle yard: container stacks (spitter perches), kept off the spawn -> door sight line.
	_container(cover, "C_mid_0", Vector3(22.0, 0, 4.0), 0.0, true)
	_container(cover, "C_mid_1", Vector3(22.0, 2.6, 4.0), 0.0, false)
	_container(cover, "C_mid_2", Vector3(-9.0, 0, -6.0), 0.0, false)
	_container(cover, "C_mid_3", Vector3(-9.0, 2.6, -6.0), 0.0, true)
	_container(cover, "C_mid_4", Vector3(-16.0, 0, 14.0), PI * 0.5, true)
	_container(cover, "C_mid_5", Vector3(24.0, 0, 24.0), PI * 0.5, false)
	_container(cover, "C_mid_6", Vector3(-20.0, 0, -28.0), 0.0, false)
	_container(cover, "C_mid_7", Vector3(24.0, 0, -30.0), PI * 0.5, true)
	# Sandbag lines near switch 2 (cover from the north gate).
	_slab(cover, "Sand_s2a", Vector3(17.0, 0, -22.0), Vector3(21.0, 0.9, -21.2), M_SAND, &"", true)
	_slab(cover, "Sand_s2b", Vector3(2.0, 0, -14.0), Vector3(5.0, 0.9, -13.2), M_SAND, &"", true)
	# Signal box west of switch 2 (low hut, 2.8 m, cover).
	_slab(cover, "SignalBox", Vector3(4.0, 0, -9.0), Vector3(7.0, 2.8, -5.0), M_ASHLAR, &"", true)
	_slab(
			cover,
			"SignalBoxRoof",
			Vector3(3.8, 2.8, -9.2),
			Vector3(7.2, 3.0, -4.8),
			M_IRON,
			&"",
			true
	)


func _build_lift_room(geo: Node3D) -> void:
	var room := _node(geo, "LiftRoom")
	var back := -60.5
	_slab(
			room,
			"Floor",
			Vector3(-6.5, -0.4, back),
			Vector3(6.5, 0.0, DOOR_Z - 1.0),
			M_CONCRETE,
			&"scene_ground",
			true
	)
	_slab(
			room,
			"WallW",
			Vector3(-7.5, 0, back),
			Vector3(-6.5, 7.0, DOOR_Z - 1.0),
			M_ASHLAR,
			&"",
			true
	)
	_slab(
			room,
			"WallE",
			Vector3(6.5, 0, back),
			Vector3(7.5, 7.0, DOOR_Z - 1.0),
			M_ASHLAR,
			&"",
			true
	)
	_slab(
			room,
			"WallBack",
			Vector3(-7.5, 0, back - 1.0),
			Vector3(7.5, 7.0, back),
			M_ASHLAR,
			&"",
			true
	)
	_slab(
			room,
			"Roof",
			Vector3(-7.5, 7.0, back - 1.0),
			Vector3(7.5, 7.4, DOOR_Z - 1.0),
			M_IRON,
			&"",
			true
	)
	# Lift platform (flush iron deck with a hazard rim) and cage posts.
	_slab(
			room,
			"LiftDeck",
			Vector3(-4.4, -0.05, -57.6),
			Vector3(4.4, 0.02, -45.4),
			M_IRON,
			&"scene_ground",
			false
	)
	for x in [-4.6, 4.6]:
		for z in [-45.4, -57.6]:
			_slab(
					room,
					"Post_%d_%d" % [int(x), int(z)],
					Vector3(x - 0.2, 0, z - 0.2),
					Vector3(x + 0.2, 6.8, z + 0.2),
					M_CRIMSON,
					&"",
					true
			)
	_slab(
			room,
			"CageBeamW",
			Vector3(-4.8, 6.4, -57.8),
			Vector3(-4.4, 6.8, -45.2),
			M_IRON,
			&"",
			false
	)
	_slab(room, "CageBeamE", Vector3(4.4, 6.4, -57.8), Vector3(4.8, 6.8, -45.2), M_IRON, &"", false)
	_slab(room, "CageBack", Vector3(-4.4, 0, -59.2), Vector3(4.4, 6.0, -58.9), M_IRON, &"", true)
	# Headframe above the roof (landmark): four legs, cross beams, sheave wheel.
	var hf := _node(room, "Headframe")
	for x in [-5.0, 5.0]:
		for z in [-46.0, -58.0]:
			_slab(
					hf,
					"Leg_%d_%d" % [int(x), int(z)],
					Vector3(x - 0.3, 7.4, z - 0.3),
					Vector3(x + 0.3, 19.0, z + 0.3),
					M_CRIMSON,
					&"",
					false
			)
	for y in [11.0, 15.0, 18.6]:
		_slab(
				hf,
				"BeamN_%d" % int(y),
				Vector3(-5.3, y, -58.3),
				Vector3(5.3, y + 0.4, -57.7),
				M_IRON,
				&"",
				false
		)
		_slab(
				hf,
				"BeamS_%d" % int(y),
				Vector3(-5.3, y, -46.3),
				Vector3(5.3, y + 0.4, -45.7),
				M_IRON,
				&"",
				false
		)
		_slab(
				hf,
				"BeamW_%d" % int(y),
				Vector3(-5.3, y, -58.3),
				Vector3(-4.7, y + 0.4, -45.7),
				M_IRON,
				&"",
				false
		)
		_slab(
				hf,
				"BeamE_%d" % int(y),
				Vector3(4.7, y, -58.3),
				Vector3(5.3, y + 0.4, -45.7),
				M_IRON,
				&"",
				false
		)
	var wheel := MeshInstance3D.new()
	wheel.name = "Sheave"
	var torus := TorusMesh.new()
	torus.inner_radius = 2.0
	torus.outer_radius = 2.4
	torus.rings = 24
	torus.ring_segments = 8
	wheel.mesh = torus
	wheel.material_override = load(M_IRON)
	wheel.transform = Transform3D(Basis(Vector3.FORWARD, PI * 0.5), Vector3(0, 21.4, -52.0))
	_add(hf, wheel)


# ---------- Track ----------


func _build_track(level: Node3D) -> Node3D:
	var track := _node(level, "Track")
	var path := Path3D.new()
	path.name = "Path"
	_curve = Curve3D.new()
	_curve.bake_interval = 0.2
	_curve.add_point(Vector3(0, RAIL_Y, 70))
	_curve.add_point(Vector3(0, RAIL_Y, 31), Vector3.ZERO, Vector3(0, 0, -9))
	_curve.add_point(Vector3(12, RAIL_Y, 11), Vector3(0, 0, 9), Vector3.ZERO)
	_curve.add_point(Vector3(12, RAIL_Y, -11), Vector3.ZERO, Vector3(0, 0, -9))
	_curve.add_point(Vector3(0, RAIL_Y, -31), Vector3(0, 0, 9), Vector3.ZERO)
	_curve.add_point(Vector3(0, RAIL_Y, -51))
	path.curve = _curve
	_add(track, path)
	var length := _curve.get_baked_length()
	_counts["track_length"] = snappedf(length, 0.01)
	# Rails, sleepers and ballast along the main line, then the two dead-end spurs.
	var bed := _node(track, "Bed")
	var sleepers: Array = []
	var rails: Array = []
	var ballast: Array = []
	var d := 0.0
	while d < length:
		var a := _curve.sample_baked(d, true)
		var b := _curve.sample_baked(minf(d + 1.0, length), true)
		var mid := (a + b) * 0.5
		var dir := b - a
		dir.y = 0.0
		if dir.length() > 0.001:
			var basis := Basis.looking_at(dir.normalized(), Vector3.UP)
			var seg := dir.length() + 0.04
			sleepers.append(
					[Vector3(2.4, 0.12, 0.24), Transform3D(basis, Vector3(mid.x, 0.06, mid.z))]
			)
			rails.append(
					[
						Vector3(0.1, 0.12, seg),
						Transform3D(basis, Vector3(mid.x, 0.16, mid.z) + basis.x * 0.72),
					]
			)
			rails.append(
					[
						Vector3(0.1, 0.12, seg),
						Transform3D(basis, Vector3(mid.x, 0.16, mid.z) - basis.x * 0.72),
					]
			)
			ballast.append(
					[Vector3(3.2, 0.06, seg + 0.1), Transform3D(basis, Vector3(mid.x, 0.02, mid.z))]
			)
		d += 1.0
	for spur in [
		[Vector3(0, 0, 31), Vector3(0, 0, 21)],
		[Vector3(12, 0, -11), Vector3(12, 0, -21)],
	]:
		var p0: Vector3 = spur[0]
		var p1: Vector3 = spur[1]
		var n := int(p0.distance_to(p1))
		for i in n:
			var c := p0.lerp(p1, (float(i) + 0.5) / float(n))
			sleepers.append(
					[Vector3(2.4, 0.12, 0.24), Transform3D(Basis(), Vector3(c.x, 0.06, c.z))]
			)
			rails.append(
					[Vector3(0.1, 0.12, 1.04), Transform3D(Basis(), Vector3(c.x + 0.72, 0.16, c.z))]
			)
			rails.append(
					[Vector3(0.1, 0.12, 1.04), Transform3D(Basis(), Vector3(c.x - 0.72, 0.16, c.z))]
			)
			ballast.append([Vector3(3.2, 0.06, 1.1), Transform3D(Basis(), Vector3(c.x, 0.02, c.z))])
		_slab(
				bed,
				"Buffer_%d" % int(p1.z),
				Vector3(p1.x - 1.4, 0, p1.z - 0.8),
				Vector3(p1.x + 1.4, 1.1, p1.z),
				M_CRIMSON,
				&"",
				true
		)
		_slab(
				bed,
				"BufferBeam_%d" % int(p1.z),
				Vector3(p1.x - 1.6, 0.7, p1.z),
				Vector3(p1.x + 1.6, 1.0, p1.z + 0.3),
				M_IRON,
				&"",
				false
		)
	_merged(bed, "Ballast", ballast, M_BALLAST, &"scene_ground")
	_merged(bed, "Sleepers", sleepers, M_WOOD, &"scene_surface")
	_merged(bed, "Rails", rails, M_IRON, &"scene_surface")
	# Switch points: a blade pair that swings from the straight (spur) to the diverging line.
	_points(track, "PointsS1", Vector3(0, 0, 31))
	_points(track, "PointsS2", Vector3(12, 0, -11))
	# The cart: rides the path (its own script samples the curve).
	var cart := _instance(track, CART, "Cart", Vector3(0, RAIL_Y, 66), 0.0)
	cart.set(&"path_node", NodePath("../Path"))
	cart.set(&"start_progress_m", 4.0)
	cart.set(&"speed", 1.2)
	cart.set(&"max_health", 180.0)
	# Stop / event markers with their track distance (metres from the path start).
	var s1 := _track_marker(
			track,
			"StopS1",
			_curve.get_closest_offset(Vector3(0, RAIL_Y, 31)) - 4.9
	)
	var s2 := _track_marker(
			track,
			"StopS2",
			_curve.get_closest_offset(Vector3(12, RAIL_Y, -11)) - 4.9
	)
	var brk := _track_marker(
			track,
			"DoorBreak",
			_curve.get_closest_offset(Vector3(0, RAIL_Y, DOOR_Z + 0.6)) - 3.4
	)
	_track_marker(track, "LaneWave", 8.0)
	_track_marker(track, "YardRaid", float(s1.get_meta(&"progress_m")) + 10.0)
	_counts["stop_s1_m"] = snappedf(float(s1.get_meta(&"progress_m")), 0.01)
	_counts["stop_s2_m"] = snappedf(float(s2.get_meta(&"progress_m")), 0.01)
	_counts["door_break_m"] = snappedf(float(brk.get_meta(&"progress_m")), 0.01)
	return track


func _track_marker(track: Node3D, node_name: String, progress_m: float) -> Marker3D:
	var m := _marker(track, node_name, _curve.sample_baked(progress_m, true))
	m.set_meta(&"progress_m", progress_m)
	return m


## Points blade pair at a frog: pivots at the heel (4 m south of the frog); the mission swings it.
func _points(track: Node3D, node_name: String, frog: Vector3) -> void:
	var holder := _node(track, node_name, frog + Vector3(0, 0, 4.0))
	var blade := _node(holder, "Blades")
	for side in [-0.72, 0.72]:
		_box(
				blade,
				"Blade_%d" % int(side * 10),
				Vector3(0.09, 0.1, 4.0),
				Transform3D(Basis(), Vector3(side, 0.17, -2.0)),
				M_IRON,
				&"scene_surface",
				false
		)
	_box(
			holder,
			"Tie",
			Vector3(2.0, 0.08, 0.2),
			Transform3D(Basis(), Vector3(0, 0.14, -3.8)),
			M_CRIMSON,
			&"scene_surface",
			false
	)
	# Signal: red (locked to the spur) / green (thrown) head on a post beside the frog.
	var sig := _node(holder, "Signal", Vector3(-2.2, 0, -4.5))
	_box(
			sig,
			"Post",
			Vector3(0.14, 3.2, 0.14),
			Transform3D(Basis(), Vector3(0, 1.6, 0)),
			M_IRON,
			&"",
			false
	)
	_box(
			sig,
			"Head",
			Vector3(0.5, 0.8, 0.3),
			Transform3D(Basis(), Vector3(0, 3.3, 0)),
			M_IRON,
			&"",
			false
	)
	var lamp := MeshInstance3D.new()
	lamp.name = "Lamp"
	var sphere := SphereMesh.new()
	sphere.radius = 0.16
	sphere.height = 0.32
	sphere.radial_segments = 10
	sphere.rings = 5
	lamp.mesh = sphere
	var mat := StandardMaterial3D.new()
	mat.resource_local_to_scene = true
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(1.0, 0.18, 0.1)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.18, 0.1)
	mat.emission_energy_multiplier = 3.0
	lamp.material_override = mat
	lamp.position = Vector3(0, 3.35, 0.18)
	lamp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_add(sig, lamp)
	lamp.add_to_group(&"scene_surface_exempt", true)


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
	nav.geometry_source_geometry_mode = NavigationMesh.SOURCE_GEOMETRY_GROUPS_WITH_CHILDREN
	nav.geometry_source_group_name = NAV_GROUP
	region.navigation_mesh = nav
	region.bake_navigation_mesh(false)
	_counts["nav_polygons"] = nav.get_polygon_count()


# ---------- Door, gates ----------

## Thin yard door: two leaves leave a gap on the spawn -> lift-lamp sight line (seen on entry).
## Each leaf is a D54Mover (closed = upright, open = fallen inward); its StaticBody is turned off by
## the mission when the cart smashes the door.
func _build_door(level: Node3D) -> void:
	var door := _node(level, "YardDoor")
	var t := (DOOR_Z - SPAWN.z) / (LIFT_LAMP.z - SPAWN.z)
	var gap_x := SPAWN.x + (LIFT_LAMP.x - SPAWN.x) * t
	_counts["door_gap_x"] = snappedf(gap_x, 0.01)
	var leaves: Array = [
		[
			"LeafW",
			-DOOR_HALF + 0.05,
			gap_x - DOOR_GAP * 0.5,
			Vector3(-0.4, 0.1, -1.2),
			Vector3(-86, 14, 0),
		],
		[
			"LeafE",
			gap_x + DOOR_GAP * 0.5,
			DOOR_HALF - 0.05,
			Vector3(0.5, 0.1, -1.6),
			Vector3(-84, -18, 0),
		],
	]
	for l in leaves:
		var x0: float = l[1]
		var x1: float = l[2]
		var w := x1 - x0
		var leaf := _node(door, String(l[0]), Vector3((x0 + x1) * 0.5, 0.0, DOOR_Z - 0.5))
		leaf.set_script(load(MOVER))
		leaf.set(&"open_offset", l[3])
		leaf.set(&"open_rotation_degrees", l[4])
		leaf.set(&"ease_amount", 0.4)
		_box(
				leaf,
				"Plank",
				Vector3(w, 4.0, 0.14),
				Transform3D(Basis(), Vector3(0, 2.0, 0)),
				M_WOOD,
				&"scene_surface",
				false
		)
		for y in [0.6, 2.0, 3.4]:
			_box(
					leaf,
					"Band_%d" % int(y * 10),
					Vector3(w + 0.04, 0.22, 0.18),
					Transform3D(Basis(), Vector3(0, y, 0.0)),
					M_IRON,
					&"scene_surface",
					false
			)
		var body := StaticBody3D.new()
		body.name = "Body"
		body.collision_mask = 0
		_add(leaf, body)
		var shape := CollisionShape3D.new()
		shape.name = "Shape"
		var bs := BoxShape3D.new()
		bs.size = Vector3(w, 4.0, 0.3)
		shape.shape = bs
		shape.position = Vector3(0, 2.0, 0)
		_add(body, shape)
	# Gap guard: the marine cannot squeeze through the gap (invisible, removed with the leaves).
	var guard := StaticBody3D.new()
	guard.name = "GapGuard"
	guard.collision_mask = 0
	guard.position = Vector3(gap_x, 2.0, DOOR_Z - 0.5)
	_add(door, guard)
	var gs := CollisionShape3D.new()
	gs.name = "Shape"
	var gb := BoxShape3D.new()
	gb.size = Vector3(DOOR_GAP + 0.1, 4.0, 0.3)
	gs.shape = gb
	_add(guard, gs)
	# Splinter burst when the cart hits (textured smoke puffs + plank chips, one shot).
	var dust := CPUParticles3D.new()
	dust.name = "Dust"
	dust.position = Vector3(0, 1.5, DOOR_Z - 0.4)
	dust.emitting = false
	dust.one_shot = true
	dust.amount = 26
	dust.lifetime = 1.8
	dust.explosiveness = 0.85
	dust.local_coords = false
	var puff := QuadMesh.new()
	puff.size = Vector2(1.1, 1.1)
	var smat := ShaderMaterial.new()
	smat.shader = load("res://effects/weapons/shaders/fx_flat.gdshader")
	smat.set_shader_parameter(&"dither_alpha", true)
	smat.set_shader_parameter(&"billboard", true)
	smat.set_shader_parameter(&"blob_pixels", 8.0)
	puff.material = smat
	dust.mesh = puff
	dust.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	dust.emission_box_extents = Vector3(2.4, 1.6, 0.3)
	dust.direction = Vector3(0, 0.3, -1)
	dust.spread = 50.0
	dust.gravity = Vector3(0, -1.0, 0)
	dust.initial_velocity_min = 2.0
	dust.initial_velocity_max = 5.0
	dust.damping_min = 1.5
	dust.damping_max = 2.5
	dust.scale_amount_min = 0.6
	dust.scale_amount_max = 1.6
	var ramp := Gradient.new()
	ramp.set_color(0, Color(0.45, 0.4, 0.34, 0.9))
	ramp.set_color(1, Color(0.3, 0.28, 0.26, 0.0))
	dust.color_ramp = ramp
	dust.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_add(door, dust)
	var chips := CPUParticles3D.new()
	chips.name = "Chips"
	chips.position = Vector3(0, 1.8, DOOR_Z - 0.4)
	chips.emitting = false
	chips.one_shot = true
	chips.amount = 18
	chips.lifetime = 1.4
	chips.explosiveness = 0.95
	chips.local_coords = false
	var chip := BoxMesh.new()
	chip.size = Vector3(0.5, 0.08, 0.14)
	chip.material = load(M_WOOD)
	chips.mesh = chip
	chips.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	chips.emission_box_extents = Vector3(2.0, 1.4, 0.2)
	chips.direction = Vector3(0, 0.5, -1)
	chips.spread = 40.0
	chips.gravity = Vector3(0, -12.0, 0)
	chips.initial_velocity_min = 4.0
	chips.initial_velocity_max = 8.0
	chips.angular_velocity_min = -540.0
	chips.angular_velocity_max = 540.0
	chips.particle_flag_rotate_y = true
	_add(door, chips)


## Enemy gates: a shutter (D54Mover, rises 3.2 m) and a warning lamp in each perimeter opening.
func _build_gates(level: Node3D) -> void:
	var gates := _node(level, "Gates")
	var list: Array = [
		["GateE1", Vector3(30.5, 0, 59.0), PI * 0.5, Vector3(32.6, 0, 59.0)],
		["GateE2", Vector3(30.5, 0, -7.0), PI * 0.5, Vector3(32.6, 0, -7.0)],
		["GateW1", Vector3(-30.5, 0, -23.0), PI * 0.5, Vector3(-32.6, 0, -23.0)],
		["GateN1", Vector3(19.0, 0, DOOR_Z - 0.5), 0.0, Vector3(19.0, 0, DOOR_Z - 2.6)],
	]
	for g in list:
		var gate := _node(gates, String(g[0]), g[1])
		gate.rotation.y = g[2]
		var shutter := _node(gate, "Shutter")
		shutter.set_script(load(MOVER))
		shutter.set(&"open_offset", Vector3(0, 3.1, 0))
		_box(
				shutter,
				"Panel",
				Vector3(5.8, 3.4, 0.2),
				Transform3D(Basis(), Vector3(0, 1.7, 0)),
				M_IRON,
				&"scene_surface",
				false
		)
		for y in [0.8, 1.7, 2.6]:
			_box(
					shutter,
					"Slat_%d" % int(y * 10),
					Vector3(5.8, 0.1, 0.26),
					Transform3D(Basis(), Vector3(0, y, 0)),
					M_CRIMSON,
					&"scene_surface",
					false
			)
		var body := StaticBody3D.new()
		body.name = "Body"
		body.collision_mask = 0
		_add(shutter, body)
		var shape := CollisionShape3D.new()
		shape.name = "Shape"
		var bs := BoxShape3D.new()
		bs.size = Vector3(5.8, 3.4, 0.3)
		shape.shape = bs
		shape.position = Vector3(0, 1.7, 0)
		_add(body, shape)
		var lamp := MeshInstance3D.new()
		lamp.name = "Lamp"
		var lm := BoxMesh.new()
		lm.size = Vector3(0.6, 0.25, 0.25)
		lamp.mesh = lm
		var mat := StandardMaterial3D.new()
		mat.resource_local_to_scene = true
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = Color(0.25, 0.08, 0.05)
		mat.emission_enabled = true
		mat.emission = Color(0.25, 0.08, 0.05)
		mat.emission_energy_multiplier = 1.0
		lamp.material_override = mat
		lamp.position = Vector3(0, 3.7, 0.4)
		_add(gate, lamp)
		lamp.add_to_group(&"scene_surface_exempt", true)
		# Spawn point in the alcove behind the shutter (it steps out once the shutter is up).
		var inward: Vector3 = (g[3] as Vector3) - (g[1] as Vector3)
		_marker(gate, "Spawn", Basis(Vector3.UP, -float(g[2])) * inward)


# ---------- Backdrop, lighting, environment ----------


func _build_backdrop(level: Node3D) -> void:
	var back := _node(level, "Backdrop")
	_slab(
			back,
			"AshGround",
			Vector3(-160, -1.2, -200),
			Vector3(160, -0.4, 200),
			M_ASH,
			&"scene_ground",
			false
	)
	# Burnt industrial blocks beyond the walls (silhouettes), fires on the east horizon.
	var rng := RandomNumberGenerator.new()
	rng.seed = 54
	var blocks: Array = []
	for i in 14:
		blocks.append(Vector3(rng.randf_range(44.0, 110.0), 0, rng.randf_range(-120.0, 120.0)))
		blocks.append(Vector3(rng.randf_range(-110.0, -44.0), 0, rng.randf_range(-120.0, 120.0)))
	for i in 8:
		blocks.append(Vector3(rng.randf_range(-90.0, 90.0), 0, rng.randf_range(-150.0, -80.0)))
	for i in blocks.size():
		var p: Vector3 = blocks[i]
		var size := Vector3(rng.randf_range(8, 20), rng.randf_range(8, 30), rng.randf_range(8, 20))
		_box(
				back,
				"Block_%d" % i,
				size,
				Transform3D(
						Basis(Vector3.UP, rng.randf_range(-0.4, 0.4)),
						p + Vector3(0, size.y * 0.5 - 1.0, 0)
				),
				M_CITY,
				&"scene_surface",
				false
		)
	for i in 6:
		var p := Vector3(rng.randf_range(50.0, 100.0), -1.0, rng.randf_range(-80.0, 60.0))
		var card := MeshInstance3D.new()
		card.name = "Fire_%d" % i
		var quad := QuadMesh.new()
		quad.size = Vector2(6.0, 8.0)
		card.mesh = quad
		card.material_override = load(M_FIRE)
		card.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		card.position = p + Vector3(0, 4.0, 0)
		_add(back, card)
		card.add_to_group(&"scene_surface_exempt", true)
	# Cooling tower far to the north-east (industrial district landmark). Its GLB meshes are tagged
	# scene_surface at run time by the wrapper (instanced nodes cannot carry saved groups).
	var holder := _node(back, "CoolingTower")
	holder.set_script(load("res://game/d54/m3_railyard/backdrop_surfaces.gd"))
	var tower := _instance(holder, "res://assets/models/PROP-C4-COOLING-TOWER/PROP-C4-COOLING-TOWER.tscn", "Model", Vector3(70.0, -1.0, -110.0), 0.3)
	tower.scale = Vector3.ONE * 1.4


func _place_lighting(level: Node3D) -> void:
	var lights := _node(level, "Lights")
	var moon := DirectionalLight3D.new()
	moon.name = "Moon"
	var toward := Vector3(-0.42, 0.62, 0.5).normalized()
	moon.transform = Transform3D(Basis.looking_at(-toward, Vector3.UP), Vector3(0, 40, 0))
	moon.light_color = Color(0.62, 0.72, 1.0)
	moon.light_energy = 0.55
	moon.shadow_enabled = true
	moon.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	moon.directional_shadow_max_distance = 70.0
	_add(lights, moon)
	# Cold yard floodlights on posts (fade 16 m), warm work lamps at the levers / shed / dock.
	var floods: Array = [
		Vector3(-4.0, 0, 74.0),
		Vector3(10.0, 0, 58.0),
		Vector3(-4.0, 0, 40.0),
		Vector3(15.0, 0, 30.0),
		Vector3(18.0, 0, 8.0),
		Vector3(6.0, 0, -14.0),
		Vector3(-6.0, 0, -32.0),
		Vector3(26.0, 0, -18.0),
		Vector3(-24.0, 0, 20.0),
		Vector3(26.0, 0, 44.0),
	]
	for i in floods.size():
		_floodlight(lights, "Flood_%d" % i, floods[i])
	var warm: Array = [
		Vector3(-5.6, 2.6, 26.0),
		Vector3(15.8, 2.6, -15.0),
		Vector3(-10.5, 3.8, 44.0),
	]
	for i in warm.size():
		var omni := OmniLight3D.new()
		omni.name = "Work_%d" % i
		omni.position = warm[i]
		omni.light_color = Color(1.0, 0.55, 0.22)
		omni.light_energy = 1.6
		omni.omni_range = 7.0
		omni.omni_attenuation = 1.2
		omni.distance_fade_enabled = true
		omni.distance_fade_begin = 12.0
		omni.distance_fade_length = 3.0
		_add(lights, omni)
	# Lift lamps (amber while locked, green once it is the exit; the mission recolours them).
	for i in 2:
		var omni := OmniLight3D.new()
		omni.name = "Lift_%d" % i
		omni.position = Vector3(-3.0 + 6.0 * float(i), 4.6, -52.0)
		omni.light_color = Color(1.0, 0.6, 0.15)
		omni.light_energy = 2.6
		omni.omni_range = 10.0
		omni.distance_fade_enabled = true
		omni.distance_fade_begin = 16.0
		omni.distance_fade_length = 4.0
		_add(lights, omni)
	var strip := MeshInstance3D.new()
	strip.name = "LiftLampStrip"
	var sm := BoxMesh.new()
	sm.size = Vector3(6.0, 0.4, 0.12)
	strip.mesh = sm
	var mat := StandardMaterial3D.new()
	mat.resource_local_to_scene = true
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(1.0, 0.6, 0.15)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.6, 0.15)
	mat.emission_energy_multiplier = 4.0
	strip.material_override = mat
	strip.position = LIFT_LAMP
	strip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_add(lights, strip)
	strip.add_to_group(&"scene_surface_exempt", true)
	var beacon := MeshInstance3D.new()
	beacon.name = "HeadframeBeacon"
	var bm := SphereMesh.new()
	bm.radius = 0.6
	bm.height = 1.2
	beacon.mesh = bm
	beacon.material_override = mat
	beacon.position = Vector3(0, 19.8, -52.0)
	beacon.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_add(lights, beacon)
	beacon.add_to_group(&"scene_surface_exempt", true)


func _floodlight(parent: Node, node_name: String, base: Vector3) -> void:
	var holder := _node(parent, node_name, base)
	_box(
			holder,
			"Post",
			Vector3(0.18, 5.0, 0.18),
			Transform3D(Basis(), Vector3(0, 2.5, 0)),
			M_IRON,
			&"",
			false
	)
	_box(
			holder,
			"Head",
			Vector3(0.8, 0.45, 0.45),
			Transform3D(Basis(), Vector3(0, 5.1, 0)),
			M_IRON,
			&"",
			false
	)
	var omni := OmniLight3D.new()
	omni.name = "Light"
	omni.position = Vector3(0, 4.8, 0)
	omni.light_color = Color(0.6, 0.72, 1.0)
	omni.light_energy = 2.0
	omni.omni_range = 15.0
	omni.omni_attenuation = 1.1
	omni.distance_fade_enabled = true
	omni.distance_fade_begin = 16.0
	omni.distance_fade_length = 4.0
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
	env.ambient_light_color = Color(0.22, 0.25, 0.36)
	env.ambient_light_energy = 0.8
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.glow_enabled = true
	env.glow_intensity = 0.6
	env.glow_bloom = 0.05
	env.glow_hdr_threshold = 0.9
	env.fog_enabled = true
	env.fog_light_color = Color(0.09, 0.1, 0.15)
	env.fog_density = 0.004
	env.fog_sky_affect = 0.0
	world_env.environment = env
	_add(level, world_env)


# ---------- Gameplay nodes ----------


func _place_gameplay(level: Node3D, track: Node3D) -> void:
	var switches := _node(level, "Switches")
	for l in [
		["LeverS1", Vector3(-4.6, 0, 27.5), PI * 0.5],
		["LeverS2", Vector3(15.8, 0, -15.0), -PI * 0.5],
	]:
		var lever := _instance(switches, LEVER, String(l[0]), l[1], l[2])
		lever.set(&"prompt_key", "d54.m3.prompt.switch")
		lever.set(&"prompt_default", "Throw switch")
	var way := _node(level, "Waypoints")
	_marker(way, "LiftStand", Vector3(-2.9, 0, -51.0))
	_marker(way, "LiftCenter", Vector3(0, 0, -51.0))
	# Two cart-nose viewpoints (design: one per route): the loading dock (follow) and the high
	# platform (shed shortcut).
	_marker(way, "VantageFollow", Vector3(5.5, 1.2, 50.0), 0.0)
	_marker(way, "VantageShed", Vector3(9.0, 2.4, 26.0), PI)
	_marker(way, "ShedSouth", Vector3(-10.0, 0, 57.5))
	_marker(way, "ShedNorth", Vector3(-10.0, 0, 30.5))
	var cps := _node(level, "Checkpoints")
	_marker(cps, "CP_S1", Vector3(-6.0, 0, 26.0), 0.0)
	_marker(cps, "CP_S2", Vector3(18.5, 0, -12.0), PI * 0.5)
	var spawns := _node(level, "SpawnPoints")
	# Feeding pack at switch 1 (melee them clear), spitters on the shed roof.
	for p in [
		Vector3(-7.0, 0, 24.0),
		Vector3(-9.0, 0, 25.5),
		Vector3(-6.4, 0, 28.6),
		Vector3(-8.2, 0, 27.6),
	]:
		_marker(
				spawns,
				"S1Pack_%d" % _counts.get("s1pack", 0),
				p
		).add_to_group(&"d54m3_s1_pack", true)
		_count("s1pack")
	for p in [Vector3(-9.0, 4.9, 38.0), Vector3(-12.0, 4.9, 49.0)]:
		_marker(spawns, "ShedRoof_%d" % _counts.get("roof", 0), p).add_to_group(&"d54m3_roof", true)
		_count("roof")
	# Switch 2: one brute plus a small pack; spitters on the middle-yard stacks.
	_marker(spawns, "S2Brute", Vector3(17.5, 0, -19.0)).add_to_group(&"d54m3_s2_brute", true)
	for p in [Vector3(14.0, 0, -18.0), Vector3(19.5, 0, -16.5), Vector3(13.5, 0, -14.0)]:
		_marker(
				spawns,
				"S2Pack_%d" % _counts.get("s2pack", 0),
				p
		).add_to_group(&"d54m3_s2_pack", true)
		_count("s2pack")
	for p in [Vector3(22.0, 5.3, 4.0), Vector3(-9.0, 5.3, -6.0)]:
		_marker(spawns, "Stack_%d" % _counts.get("stack", 0), p).add_to_group(&"d54m3_stack", true)
		_count("stack")
	_node(level, "Encounters")
	var mission := Node.new()
	mission.name = "Mission"
	mission.set_script(load("res://game/d54/m3_railyard/railyard_mission.gd"))
	_add(level, mission)


func _place_pickups(level: Node3D) -> void:
	var holder := _node(level, "Pickups")
	var items: Array = [
		[AMMO, Vector3(-6.0, 0, 62.0)],
		[AMMO, Vector3(-13.6, 0, 46.0)],
		[HEALTH, Vector3(-7.0, 0, 34.0)],
		[AMMO, Vector3(6.0, 1.2, 46.0)],
		[HEALTH, Vector3(12.0, 2.4, 33.0)],
		[AMMO, Vector3(4.6, 0, 8.0)],
		[HEALTH, Vector3(20.0, 0, -2.0)],
		[AMMO, Vector3(8.0, 0, -20.0)],
		[AMMO, Vector3(-4.0, 0, -36.0)],
		[HEALTH, Vector3(-6.0, 0, -12.0)],
	]
	for i in items.size():
		_instance(holder, String(items[i][0]), "Item_%d" % i, items[i][1], 0.0)
	for pad in PADS:
		_instance(holder, String(pad[1]), "Pickup_%s" % String(pad[0]), pad[2], 0.0)


## Load stager: the cart, levers and pickups are revealed one per frame after the mission starts.
func _place_load_stager(level: Node3D) -> void:
	var stager := Node.new()
	stager.name = "LoadStager"
	stager.set_script(load("res://game/v2/bastion/load_stager.gd"))
	# First frame: yard pad, perimeter walls and sky only (cold first frame <= 500 ms); everything
	# else appears one node per rendered frame (visibility only, collisions stay).
	var stages: Array[NodePath] = [
		NodePath("Track/Bed"),
		NodePath("Track/Cart"),
		NodePath("YardDoor"),
		NodePath("Generated/Navigation/Geometry/LiftRoom"),
		NodePath("Generated/Navigation/Geometry/Shed"),
		NodePath("Generated/Navigation/Geometry/Platforms"),
		NodePath("Generated/Navigation/Geometry/Cover"),
		NodePath("Track/PointsS1"),
		NodePath("Track/PointsS2"),
		NodePath("Switches/LeverS1"),
		NodePath("Switches/LeverS2"),
		NodePath("Gates"),
		NodePath("Backdrop"),
	]
	for child in level.get_node("Lights").get_children():
		if not child is DirectionalLight3D:
			stages.append(NodePath("Lights/" + String(child.name)))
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
	print("D54_M3_BUILD_RESULT ok=%s data=%s" % [ok, JSON.stringify(data)])
	quit()
