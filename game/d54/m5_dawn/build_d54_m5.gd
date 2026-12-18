extends SceneTree
## Generate D54-M5 "黎明撤离" (res://game/d54/m5_dawn/D54Dawn.tscn, docs/design_d54.md §4 M5).
##   engine-cli check run --project <game> --script <game>/game/d54/m5_dawn/build_d54_m5.gd --headless
## A dawn courtyard (y 0, +X east = the sunrise, -Z north = the way out). Layout in metres:
##   courtyard pad x -22..22, z -22..22, perimeter ashlar walls 8 m. Overlook (俯瞰点, spawn) on the
##   south building, top y 4, x -22..8, z 22..30, spawn (0, 4, 26) facing the north gate; the yard
##   ramp (x 1..5) runs down north to z 10 (yard route, past the fountain pack). The west wing
##   (侧楼) x -22..-14, z -22..22 is a 4 m block whose roof gallery continues the overlook north
##   (wing route, spitters on it); its north landing (x -14..-10, z -22..-18) leads to the wing ramp
##   down south to (-12, 0, -4), beside the boarding platform's west ramp.
##   Evac track (Path3D "Track/Path", rail top y 0.22): x 0 from z -3 north through the north gate
##   (x -3.5..3.5 in the wall z -24..-22), over the moat (z -24..-34) on the drawbridge, curves east
##   to (14, -50) and runs east through a rock cutting (cliffs 20 m) to x 100. The cart waits with
##   its rear at the boarding platform (x -2.5..2.5, z -6.65..-1.5, top y 1.27 = cart deck top;
##   ramps east and west); the core cradle stands on the platform at the cart rear. Bridge-gate
##   lever beside the east gate tower (11, 0, -20.5). Drawbridge hinged at z -24: raised = upright
##   against the gate, lowered = across the moat; its Leaf drops into the moat behind the cart.
##   M1's belfry stands far north-west (-12, 0, -80): seen over the gate from the overlook, hidden
##   by the cutting's north cliff once the cart is inside the cutting.
## Navigation is baked from the static colliders in group `d54m5_nav`, with a temporary slab where
## the lowered bridge lies (the horde paths over it). Rebuilt whole on each run; edit this script,
## not the scene. A --script entry compiles before autoloads exist: game scripts load with load().

const SCENE := "res://game/d54/m5_dawn/D54Dawn.tscn"
const THEME := "res://game/d54/m5_dawn/d54m5_theme.tres"
const NAV_GROUP := &"d54m5_nav"
const RAIL_Y := 0.22
const DECK_Y := 1.27
const WALL_H := 8.0
const M_FLAG := "res://assets/v2_hall/materials/v2_wet_flagstone.tres"
const M_DAIS := "res://assets/v2_hall/materials/v2_dais_stone.tres"
const M_ROAD := "res://game/d54/m5_dawn/materials/d54m5_road.tres"
const M_BALLAST := "res://game/d54/m5_dawn/materials/d54m5_ballast.tres"
const M_ASHLAR := "res://assets/v2_hall/materials/v2_ashlar_wall.tres"
const M_TRIM := "res://assets/v2_hall/materials/v2_stone_trim.tres"
const M_VAULT := "res://assets/v2_hall/materials/v2_vault_stone.tres"
const M_IRON := "res://assets/v2_hall/materials/v2_iron.tres"
const M_CRIMSON := "res://assets/v2_hall/materials/v2_iron_crimson.tres"
const M_WOOD := "res://assets/v2_hall/materials/v2_pew_wood.tres"
const M_SAND := "res://assets/v2_bastion/materials/v2b_sandbag.tres"
const M_ASH := "res://assets/v2_bastion/materials/v2b_ash_ground.tres"
const M_RUBBLE := "res://assets/v2_bastion/materials/v2b_rubble.tres"
const M_ROCK := "res://assets/v2_foundry/materials/v2f_forge_rock.tres"
const M_SKY := "res://game/d54/m5_dawn/materials/d54m5_dawn_sky.tres"
const CART := "res://game/d54/common/TransportCart.tscn"
const LEVER := "res://game/d54/common/LeverSwitch.tscn"
const MOVER := "res://game/d54/common/mover.gd"
const SOCKET := "res://game/d54/m5_dawn/core_socket.gd"
const MISSION := "res://game/d54/m5_dawn/dawn_mission.gd"
const AMMO := "res://game/level/PickupAmmo9.tscn"
const HEALTH := "res://game/level/PickupHealth.tscn"
const SPAWN := Vector3(0.0, 4.0, 26.0)
const GATE_Z := -22.0
const HINGE_Z := -24.0
const BRIDGE_LEN := 10.0
const MOAT_Y := -6.0
const TOWER := Vector3(-12.0, 0.0, -80.0)
const PATH_START_Z := -3.0
const CART_START_M := 7.0
const PADS: Array = [
	["chaingun", "res://game/level/WeaponPickupChaingun.tscn", Vector3(-18.0, 4.0, 2.0)],
	["dbs", "res://game/level/WeaponPickupDbs.tscn", Vector3(8.0, 0.0, 9.0)],
	["rocket", "res://game/level/WeaponPickupRocket.tscn", Vector3(16.0, 0.0, -12.0)],
]

var _level: Node3D
var _counts: Dictionary = {}
var _curve: Curve3D


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var level: Node3D = (load("res://game/level/level.gd") as Script).new() as Node3D
	_level = level
	level.name = "D54Dawn"
	level.set(&"level_id", &"d54_dawn")
	level.set(&"chapter", 4)
	level.set(&"display_name", "Dawn Evacuation")
	level.set(&"par_time", 360.0)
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
	var to_gate := Vector3(0, SPAWN.y, GATE_Z) - SPAWN
	_marker(anchors, "PlayerSpawn", SPAWN, atan2(-to_gate.x, -to_gate.z))
	_build_ground(geo)
	_build_walls(geo)
	_build_overlook_and_wing(geo)
	_build_platform(geo)
	_build_cover(geo)
	_build_outside(geo)
	var track := _build_track(level)
	# Temporary slab where the lowered bridge lies: the horde paths over it (removed after the bake).
	var proxy := _slab(
			geo,
			"BridgeNavProxy",
			Vector3(-2.4, -0.3, HINGE_Z - BRIDGE_LEN - 0.2),
			Vector3(2.4, 0.0, HINGE_Z + 0.2),
			M_WOOD,
			&"",
			true
	)
	_bake(region)
	geo.remove_child(proxy)
	proxy.free()
	_build_bridge(level)
	_build_gates(level)
	_build_backdrop(level)
	_build_belfry(level)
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


## One mesh from many boxes (sleepers, rails, crenels): a single draw call, no MultiMesh (headless
## bakes of MultiMesh lose their instance buffers in 4.7.2, scene contract H4).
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


## Walkable ramp slab from its low end centre to its high end centre (collision).
func _ramp(parent: Node, node_name: String, lo: Vector3, hi: Vector3, width: float) -> void:
	var dir := (hi - lo).normalized()
	var side := dir.cross(Vector3.UP).normalized()
	var up := side.cross(dir).normalized()
	var basis := Basis(side, up, -dir)
	var center := (lo + hi) * 0.5 - up * 0.15
	_box(
			parent,
			node_name,
			Vector3(width, 0.3, lo.distance_to(hi) + 0.4),
			Transform3D(basis, center),
			M_DAIS,
			&"scene_ground",
			true
	)


# ---------- Static layout ----------


func _build_ground(geo: Node3D) -> void:
	var g := _node(geo, "Ground")
	_slab(g, "Yard", Vector3(-22, -0.4, -22), Vector3(22, 0, 22), M_FLAG, &"scene_ground", true)
	_slab(g, "TrackRoad", Vector3(-2.2, 0.0, -22), Vector3(2.2, 0.02, -1.4), M_ROAD, &"scene_ground", false)
	_slab(g, "GateFloor", Vector3(-3.5, -0.4, -24), Vector3(3.5, 0, -22), M_DAIS, &"scene_ground", true)
	# Side-gate passages and alcoves outside the east wall (navigable: squads walk in from there).
	for z in [-6.0, 14.0]:
		_slab(g, "AlcoveFloor_%d" % int(z), Vector3(21.9, -0.4, z - 2.5), Vector3(28, 0, z + 2.5), M_ROAD, &"scene_ground", true)


func _build_walls(geo: Node3D) -> void:
	var w := _node(geo, "Walls")
	var t := 2.0
	# North wall with the gate opening (x -3.5..3.5, 6 m high; lintel above).
	_slab(w, "NorthW", Vector3(-24, 0, -24), Vector3(-3.5, WALL_H, -22), M_ASHLAR, &"scene_surface", true)
	_slab(w, "NorthE", Vector3(3.5, 0, -24), Vector3(24, WALL_H, -22), M_ASHLAR, &"scene_surface", true)
	_slab(w, "GateLintel", Vector3(-3.5, 6.0, -24), Vector3(3.5, WALL_H, -22), M_ASHLAR, &"scene_surface", true)
	# East wall with two side gates (z -8..-4 and z 12..16, 3.6 m high openings).
	for seg in [[-24.0, -8.0], [-4.0, 12.0], [16.0, 31.0]]:
		_slab(w, "East_%d" % int(seg[0]), Vector3(22, 0, seg[0]), Vector3(22 + t, WALL_H, seg[1]), M_ASHLAR, &"scene_surface", true)
	for seg in [[-8.0, -4.0], [12.0, 16.0]]:
		_slab(w, "EastLintel_%d" % int(seg[0]), Vector3(22, 3.6, seg[0]), Vector3(22 + t, WALL_H, seg[1]), M_ASHLAR, &"scene_surface", true)
	_slab(w, "West", Vector3(-22 - t, 0, -24), Vector3(-22, WALL_H, 31), M_ASHLAR, &"scene_surface", true)
	_slab(w, "South", Vector3(-24, 0, 30), Vector3(24, WALL_H, 32), M_ASHLAR, &"scene_surface", true)
	# Gate towers frame the bridge (the courtyard's own landmark) and crenels on the wall tops.
	for x in [-6.0, 6.0]:
		_slab(w, "GateTower_%d" % int(x), Vector3(x - 2.5, 0, -25.5), Vector3(x + 2.5, 12.0, -20.5), M_ASHLAR, &"scene_surface", true)
		_slab(w, "GateTowerCap_%d" % int(x), Vector3(x - 2.8, 12.0, -25.8), Vector3(x + 2.8, 12.6, -20.2), M_TRIM, &"scene_surface", false)
	var crenels: Array = []
	for i in 12:
		var x := -21.0 + float(i) * 3.8
		if absf(x) < 9.0:
			continue
		crenels.append([Vector3(1.6, 1.0, 2.0), Transform3D(Basis(), Vector3(x, WALL_H + 0.5, -23))])
	for i in 14:
		var z := -20.0 + float(i) * 3.6
		crenels.append([Vector3(2.0, 1.0, 1.6), Transform3D(Basis(), Vector3(23, WALL_H + 0.5, z))])
	_merged(w, "Crenels", crenels, M_TRIM, &"scene_surface")


func _build_overlook_and_wing(geo: Node3D) -> void:
	var o := _node(geo, "Overlook")
	# Overlook block (south building), west wing block and its north landing; walkable tops.
	_slab(o, "OverlookBlock", Vector3(-22, 0, 22), Vector3(8, 3.7, 30), M_ASHLAR, &"scene_surface", true)
	_slab(o, "OverlookTop", Vector3(-22, 3.7, 22), Vector3(8, 4.0, 30), M_DAIS, &"scene_ground", true)
	_slab(o, "WingBlock", Vector3(-22, 0, -22), Vector3(-14, 3.7, 22), M_ASHLAR, &"scene_surface", true)
	_slab(o, "WingTop", Vector3(-22, 3.7, -22), Vector3(-14, 4.0, 22), M_DAIS, &"scene_ground", true)
	_slab(o, "LandingBlock", Vector3(-14, 0, -22), Vector3(-10, 3.7, -18), M_ASHLAR, &"scene_surface", true)
	_slab(o, "LandingTop", Vector3(-14, 3.7, -22), Vector3(-10, 4.0, -18), M_DAIS, &"scene_ground", true)
	# Parapets: overlook north edge (gap over the yard ramp), wing east edge (gaps between).
	_slab(o, "ParapetOW", Vector3(-14, 4.0, 22), Vector3(0.8, 5.0, 22.4), M_TRIM, &"scene_surface", true)
	_slab(o, "ParapetOE", Vector3(5.2, 4.0, 22), Vector3(8, 5.0, 22.4), M_TRIM, &"scene_surface", true)
	_slab(o, "ParapetOEast", Vector3(7.6, 4.0, 22), Vector3(8, 5.0, 30), M_TRIM, &"scene_surface", true)
	for seg in [[-18.0, -10.0], [-6.0, 0.0], [4.0, 10.0], [14.0, 20.0]]:
		_slab(o, "ParapetW_%d" % int(seg[0]), Vector3(-14.4, 4.0, seg[0]), Vector3(-14, 5.0, seg[1]), M_TRIM, &"scene_surface", true)
	_slab(o, "ParapetLanding", Vector3(-14, 4.0, -18.4), Vector3(-13.75, 5.0, -18), M_TRIM, &"scene_surface", true)
	# Wing colonnade and roof: the side building reads as an arcade from the yard.
	for z in [-20.0, -12.0, -4.0, 2.0, 12.0, 21.0]:
		_slab(o, "Column_%d" % int(z), Vector3(-14.9, 4.0, z - 0.45), Vector3(-14.0, 8.6, z + 0.45), M_TRIM, &"scene_surface", true)
	_slab(o, "WingRoof", Vector3(-22, 8.6, -22), Vector3(-13.6, 9.2, 22), M_VAULT, &"scene_surface", false)
	_slab(o, "WingBackWall", Vector3(-22, 4.0, -22), Vector3(-21.4, 8.6, 22), M_ASHLAR, &"scene_surface", false)
	# Ramps: overlook -> yard (yard route), wing landing -> yard beside the platform (wing route).
	_ramp(o, "YardRamp", Vector3(3, 0, 10), Vector3(3, 4.0, 22), 4.0)
	_ramp(o, "WingRamp", Vector3(-12, 0, -4), Vector3(-12, 4.0, -18), 3.5)
	_slab(o, "WingRampRail", Vector3(-10.25, 0, -18), Vector3(-10.0, 1.0, -5), M_IRON, &"scene_surface", true)
	_slab(o, "YardRampRailW", Vector3(0.75, 0, 12), Vector3(1.0, 1.0, 22), M_IRON, &"scene_surface", true)


func _build_platform(geo: Node3D) -> void:
	var p := _node(geo, "Platform")
	# The cart rear sits at z = PATH_START_Z - CART_START_M + 3.3 (body 6.6 m long).
	var rear := PATH_START_Z - CART_START_M + 3.3
	# Boarding mound: the deck (x -2.5..2.5, top y DECK_Y) with slopes down to the yard on the west,
	# east and south (14° / 14° / 32°), one convex solid without side edges, so the rear deck can be
	# walked onto from any side of the yard. The north face is the cart side.
	var z0 := rear + 0.05
	var ts := -1.5
	var fs := 0.5
	var t0 := Vector3(-2.5, DECK_Y, z0)
	var t1 := Vector3(2.5, DECK_Y, z0)
	var t2 := Vector3(2.5, DECK_Y, ts)
	var t3 := Vector3(-2.5, DECK_Y, ts)
	var b4 := Vector3(-7.5, 0.0, z0)
	var b5 := Vector3(7.5, 0.0, z0)
	var b6 := Vector3(7.5, 0.0, fs)
	var b7 := Vector3(-7.5, 0.0, fs)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for quad in [
		[t0, t1, t2, t3, Vector3.UP],
		[b4, b7, t3, t0, Vector3(-1, 1, 0)],
		[b5, b6, t2, t1, Vector3(1, 1, 0)],
		[b7, b6, t2, t3, Vector3(0, 1, 1)],
		[b4, b5, t1, t0, Vector3(0, 0, -1)],
	]:
		_tri(st, quad[0], quad[1], quad[2], quad[4])
		_tri(st, quad[0], quad[2], quad[3], quad[4])
	st.generate_tangents()
	var mesh := MeshInstance3D.new()
	mesh.name = "Mound"
	mesh.mesh = st.commit()
	mesh.material_override = load(M_DAIS)
	_add(p, mesh)
	mesh.add_to_group(&"scene_ground", true)
	var body := StaticBody3D.new()
	body.name = "Collision"
	body.collision_mask = 0
	_add(mesh, body)
	var shape := CollisionShape3D.new()
	shape.name = "Shape"
	var hull := ConvexPolygonShape3D.new()
	hull.points = PackedVector3Array([t0, t1, t2, t3, b4, b5, b6, b7])
	shape.shape = hull
	_add(body, shape)
	_count("boxes")
	_counts["cart_rear_z"] = snappedf(rear, 0.01)


## One triangle with an explicit outward normal; Godot front faces wind clockwise.
func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, out: Vector3) -> void:
	var n := (c - a).cross(b - a)
	if n.dot(out) < 0.0:
		var tmp := b
		b = c
		c = tmp
		n = -n
	n = n.normalized()
	for v in [a, b, c]:
		st.set_normal(n)
		st.set_uv(Vector2(v.x, v.z))
		st.add_vertex(v)


func _build_cover(geo: Node3D) -> void:
	var c := _node(geo, "Cover")
	# Broken fountain in the middle of the yard (the yard pack feeds around it).
	var rim: Array = []
	for i in 8:
		var a := float(i) * TAU / 8.0
		var p := Vector3(2.0 + cos(a) * 2.6, 0.45, 4.0 + sin(a) * 2.6)
		rim.append([Vector3(2.2, 0.9, 0.5), Transform3D(Basis(Vector3.UP, -a + PI * 0.5), p)])
	_merged(c, "FountainRim", rim, M_TRIM, &"scene_surface")
	_blocker(c, "FountainBlock", Vector3(-0.7, 0, 1.3), Vector3(4.7, 0.9, 6.7))
	_slab(c, "FountainColumn", Vector3(1.5, 0, 3.5), Vector3(2.5, 2.8, 4.5), M_ASHLAR, &"scene_surface", true)
	_slab(c, "FountainBasin", Vector3(1.0, 2.8, 3.0), Vector3(3.0, 3.1, 5.0), M_TRIM, &"scene_surface", false)
	# Pillars / broken statues to strafe between; sandbags by the lever; crates.
	for p in [Vector3(-7, 0, 12), Vector3(12, 0, 14), Vector3(-6, 0, -12), Vector3(13, 0, -4), Vector3(-7, 0, 3)]:
		_slab(c, "Pillar_%d_%d" % [int(p.x), int(p.z)], p + Vector3(-0.7, 0, -0.7), p + Vector3(0.7, 3.2, 0.7), M_ASHLAR, &"scene_surface", true)
	_slab(c, "SandbagsLever", Vector3(13.0, 0, -17.0), Vector3(17.5, 1.0, -16.0), M_SAND, &"scene_surface", true)
	_slab(c, "SandbagsEast", Vector3(16.0, 0, 3.0), Vector3(17.0, 1.0, 7.5), M_SAND, &"scene_surface", true)
	for p in [Vector3(18, 0, -11), Vector3(19.4, 0, -9.6), Vector3(-5, 0, 17), Vector3(8, 0, -13)]:
		_slab(c, "Crate_%d_%d" % [int(p.x), int(p.z)], p + Vector3(-0.6, 0, -0.6), p + Vector3(0.6, 1.2, 0.6), M_WOOD, &"scene_surface", true)


func _build_outside(geo: Node3D) -> void:
	var o := _node(geo, "Outside")
	# Moat below the bridge (z -24..-34), 6 m deep; ground beyond it and the cutting.
	_slab(o, "MoatFloor", Vector3(-40, MOAT_Y - 0.4, -34), Vector3(40, MOAT_Y, -24), M_RUBBLE, &"scene_ground", true)
	_slab(o, "MoatWallN", Vector3(-40, MOAT_Y, -34.6), Vector3(40, 0.0, -34), M_ASHLAR, &"scene_surface", true)
	_slab(o, "MoatWallS", Vector3(-40, MOAT_Y, -24.6), Vector3(40, 0.0, -24.0), M_ASHLAR, &"scene_surface", false)
	_slab(o, "FarGround", Vector3(-40, -0.4, -80), Vector3(104, 0.0, -34.6), M_ASH, &"scene_ground", true)
	_slab(o, "CuttingRoad", Vector3(-3, 0.0, -56), Vector3(104, 0.02, -44), M_ROAD, &"scene_ground", false)
	# Rock cutting the cart drives into (20 m cliffs); the north cliff hides the belfry from inside.
	_slab(o, "CliffN", Vector3(12, -0.4, -66), Vector3(104, 20.0, -55.5), M_ROCK, &"scene_surface", true)
	_slab(o, "CliffS", Vector3(18, -0.4, -44.5), Vector3(104, 20.0, -36), M_ROCK, &"scene_surface", true)
	_slab(o, "CliffNW", Vector3(-40, -0.4, -66), Vector3(-16, 9.0, -58), M_ROCK, &"scene_surface", true)
	_blocker(o, "BoundW", Vector3(-41, 0, -80), Vector3(-40, 12, -34))
	_blocker(o, "BoundN", Vector3(-40, 0, -67), Vector3(104, 12, -66))
	_blocker(o, "BoundE", Vector3(104, 0, -80), Vector3(105, 12, -34))
	_blocker(o, "BoundSE", Vector3(40, 0, -36), Vector3(104, 12, -34.6))


func _build_track(level: Node3D) -> Node3D:
	var track := _node(level, "Track")
	var path := Path3D.new()
	path.name = "Path"
	_curve = Curve3D.new()
	_curve.bake_interval = 0.2
	_curve.add_point(Vector3(0, RAIL_Y, PATH_START_Z))
	_curve.add_point(Vector3(0, RAIL_Y, -40), Vector3.ZERO, Vector3(0, 0, -7))
	_curve.add_point(Vector3(14, RAIL_Y, -50), Vector3(-7, 0, 0), Vector3.ZERO)
	_curve.add_point(Vector3(100, RAIL_Y, -50))
	path.curve = _curve
	_add(track, path)
	var length := _curve.get_baked_length()
	_counts["track_length"] = snappedf(length, 0.01)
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
		# The bridge carries its own deck: no bed over the moat.
		var over_moat := mid.z < HINGE_Z + 0.2 and mid.z > HINGE_Z - BRIDGE_LEN - 0.4 and absf(mid.x) < 3.0
		if dir.length() > 0.001 and not over_moat:
			var basis := Basis.looking_at(dir.normalized(), Vector3.UP)
			var seg := dir.length() + 0.04
			sleepers.append([Vector3(2.4, 0.12, 0.24), Transform3D(basis, Vector3(mid.x, 0.06, mid.z))])
			for side in [0.72, -0.72]:
				rails.append(
						[
							Vector3(0.1, 0.12, seg),
							Transform3D(basis, Vector3(mid.x, 0.16, mid.z) + basis.x * float(side)),
						]
				)
			ballast.append([Vector3(3.2, 0.06, seg + 0.1), Transform3D(basis, Vector3(mid.x, 0.03, mid.z))])
		d += 1.0
	_merged(bed, "Ballast", ballast, M_BALLAST, &"scene_ground")
	_merged(bed, "Sleepers", sleepers, M_WOOD, &"scene_surface")
	_merged(bed, "Rails", rails, M_IRON, &"scene_surface")
	var cart := _instance(track, CART, "Cart", Vector3(0, RAIL_Y, PATH_START_Z - CART_START_M), 0.0)
	cart.set(&"path_node", NodePath("../Path"))
	cart.set(&"start_progress_m", CART_START_M)
	cart.set(&"speed", 4.5)
	cart.set(&"acceleration", 0.9)
	cart.set(&"obstacle_wait", false)
	# Boarding marker on the rear deck (moves with the cart) and the headlights (off until the core
	# is aboard; the mission switches them on - the cart becomes the new landmark).
	_marker(cart, "BoardPoint", Vector3(0, 1.05, 2.9))
	var lights := _node(cart, "Headlights")
	lights.visible = false
	var head := SpotLight3D.new()
	head.name = "Beam"
	head.position = Vector3(0, 1.4, -3.5)
	head.rotation.x = deg_to_rad(-6.0)
	head.light_color = Color(1.0, 0.9, 0.7)
	head.light_energy = 4.0
	head.spot_range = 24.0
	head.spot_angle = 30.0
	head.distance_fade_enabled = true
	head.distance_fade_begin = 30.0
	head.distance_fade_length = 6.0
	_add(lights, head)
	var lamp := OmniLight3D.new()
	lamp.name = "DeckLamp"
	lamp.position = Vector3(0, 3.2, 1.5)
	lamp.light_color = Color(1.0, 0.75, 0.35)
	lamp.light_energy = 1.6
	lamp.omni_range = 6.0
	lamp.distance_fade_enabled = true
	lamp.distance_fade_begin = 24.0
	lamp.distance_fade_length = 6.0
	_add(lights, lamp)
	# Event markers with their track distance (metres from the path start).
	var fall := _track_marker(track, "BridgeFall", _curve.get_closest_offset(Vector3(0, RAIL_Y, HINGE_Z - BRIDGE_LEN)) + 4.6)
	var exit := _track_marker(track, "Exit", _curve.get_closest_offset(Vector3(54, RAIL_Y, -50)))
	_counts["bridge_fall_m"] = snappedf(float(fall.get_meta(&"progress_m")), 0.01)
	_counts["exit_m"] = snappedf(float(exit.get_meta(&"progress_m")), 0.01)
	return track


func _track_marker(track: Node3D, node_name: String, progress_m: float) -> Marker3D:
	var m := _marker(track, node_name, _curve.sample_baked(progress_m, true))
	m.set_meta(&"progress_m", progress_m)
	return m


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


# ---------- Bridge, gates ----------

## Drawbridge: `Bridge` (D54Mover on a Node3D at the hinge) is raised (+90° about X: the leaf stands
## against the gate) until the lever lowers it (open = flat across the moat). Its child `Leaf`
## (AnimatableBody3D + D54Mover) carries deck, rails and collision and swings down into the moat
## (open = -38°, its tip on the moat floor) once the cart is across.
func _build_bridge(level: Node3D) -> void:
	var bridge := _node(level, "Bridge", Vector3(0, 0, HINGE_Z))
	bridge.rotation.x = PI * 0.5
	bridge.set_script(load(MOVER))
	bridge.set(&"open_rotation_degrees", Vector3(-90, 0, 0))
	var leaf := AnimatableBody3D.new()
	leaf.name = "Leaf"
	leaf.collision_mask = 0
	# sync_to_physics follows only local transform changes; the leaf must also follow its parent
	# (the lowering hinge), so it teleports with every global change instead.
	leaf.sync_to_physics = false
	_add(bridge, leaf)
	leaf.set_script(load(MOVER))
	leaf.set(&"open_rotation_degrees", Vector3(-38, 0, 0))
	var half := BRIDGE_LEN * 0.5
	_box(leaf, "Deck", Vector3(5.0, 0.3, BRIDGE_LEN), Transform3D(Basis(), Vector3(0, -0.15, -half)), M_WOOD, &"scene_ground", false)
	for x in [-2.45, 2.45]:
		_box(leaf, "Beam_%d" % int(x * 10), Vector3(0.3, 0.5, BRIDGE_LEN), Transform3D(Basis(), Vector3(x, -0.45, -half)), M_IRON, &"scene_surface", false)
		_box(leaf, "Rail_%d" % int(x * 10), Vector3(0.12, 1.1, BRIDGE_LEN), Transform3D(Basis(), Vector3(x, 0.55, -half)), M_IRON, &"scene_surface", false)
	for i in 4:
		_box(leaf, "Strap_%d" % i, Vector3(4.8, 0.04, 0.3), Transform3D(Basis(), Vector3(0, 0.02, -1.0 - float(i) * 2.6)), M_IRON, &"scene_surface", false)
	for spec in [
		[Vector3(5.0, 0.3, BRIDGE_LEN), Vector3(0, -0.15, -half)],
		[Vector3(0.2, 1.3, BRIDGE_LEN), Vector3(-2.45, 0.65, -half)],
		[Vector3(0.2, 1.3, BRIDGE_LEN), Vector3(2.45, 0.65, -half)],
	]:
		var shape := CollisionShape3D.new()
		shape.name = "Shape_%d" % leaf.get_child_count()
		var bs := BoxShape3D.new()
		bs.size = spec[0]
		shape.shape = bs
		shape.position = spec[1]
		_add(leaf, shape)
	# Courtyard-side guards beside the hinge so nobody steps into the moat around the leaf.
	_blocker(level, "MoatGuardW", Vector3(-24, 0, -24.6), Vector3(-2.6, 2.0, -24.0))
	_blocker(level, "MoatGuardE", Vector3(2.6, 0, -24.6), Vector3(24, 2.0, -24.0))
	_count("bridge")


func _build_gates(level: Node3D) -> void:
	var gates := _node(level, "Gates")
	var list: Array = [
		["GateE", Vector3(22.5, 0, -6.0), PI * 0.5, Vector3(25.5, 0, -6.0)],
		["GateSE", Vector3(22.5, 0, 14.0), PI * 0.5, Vector3(25.5, 0, 14.0)],
	]
	for g in list:
		var gate := _node(gates, String(g[0]), g[1])
		gate.rotation.y = g[2]
		var shutter := _node(gate, "Shutter")
		shutter.set_script(load(MOVER))
		shutter.set(&"open_offset", Vector3(0, 3.1, 0))
		_box(shutter, "Panel", Vector3(3.8, 3.4, 0.2), Transform3D(Basis(), Vector3(0, 1.7, 0)), M_IRON, &"scene_surface", false)
		for y in [0.8, 1.7, 2.6]:
			_box(shutter, "Slat_%d" % int(y * 10), Vector3(3.8, 0.1, 0.26), Transform3D(Basis(), Vector3(0, y, 0)), M_CRIMSON, &"scene_surface", false)
		var body := StaticBody3D.new()
		body.name = "Body"
		body.collision_mask = 0
		_add(shutter, body)
		var shape := CollisionShape3D.new()
		shape.name = "Shape"
		var bs := BoxShape3D.new()
		bs.size = Vector3(3.8, 3.4, 0.3)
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
		lamp.position = Vector3(0, 3.8, -0.6)
		_add(gate, lamp)
		lamp.add_to_group(&"scene_surface_exempt", true)
		var inward: Vector3 = (g[3] as Vector3) - (g[1] as Vector3)
		_marker(gate, "Spawn", Basis(Vector3.UP, -float(g[2])) * inward)
	# Alcoves behind the side gates (spawn rooms outside the east wall).
	for z in [-6.0, 14.0]:
		_slab(gates, "AlcoveWallN_%d" % int(z), Vector3(24, 0, z - 2.9), Vector3(28.4, 4.2, z - 2.5), M_ASHLAR, &"scene_surface", true)
		_slab(gates, "AlcoveWallS_%d" % int(z), Vector3(24, 0, z + 2.5), Vector3(28.4, 4.2, z + 2.9), M_ASHLAR, &"scene_surface", true)
		_slab(gates, "AlcoveWallE_%d" % int(z), Vector3(28, 0, z - 2.5), Vector3(28.4, 4.2, z + 2.5), M_ASHLAR, &"scene_surface", true)
		_slab(gates, "AlcoveRoof_%d" % int(z), Vector3(24, 3.8, z - 2.9), Vector3(28.4, 4.2, z + 2.9), M_VAULT, &"scene_surface", false)


# ---------- Backdrop, belfry, lighting, environment ----------


func _build_backdrop(level: Node3D) -> void:
	var back := _node(level, "Backdrop")
	_slab(back, "AshGround", Vector3(-160, -1.2, -200), Vector3(160, -0.4, 200), M_ASH, &"scene_ground", false)
	# Ruined town blocks east (the sunrise side) and west; rocky hills behind the belfry.
	var rng := RandomNumberGenerator.new()
	rng.seed = 545
	for i in 12:
		var p := Vector3(rng.randf_range(34.0, 90.0), 0, rng.randf_range(-20.0, 70.0))
		if i % 2 == 1:
			p.x = -p.x
		var size := Vector3(rng.randf_range(8, 16), rng.randf_range(6, 18), rng.randf_range(8, 16))
		_box(back, "Block_%d" % i, size, Transform3D(Basis(Vector3.UP, rng.randf_range(-0.4, 0.4)), p + Vector3(0, size.y * 0.5 - 1.0, 0)), M_RUBBLE, &"scene_surface", false)
	for i in 6:
		var p := Vector3(rng.randf_range(-70.0, 30.0), 0, rng.randf_range(-104.0, -92.0))
		var size := Vector3(rng.randf_range(16, 30), rng.randf_range(6, 14), rng.randf_range(10, 18))
		_box(back, "Hill_%d" % i, size, Transform3D(Basis(Vector3.UP, rng.randf_range(-0.6, 0.6)), p + Vector3(0, size.y * 0.5 - 1.5, 0)), M_ROCK, &"scene_surface", false)


## M1's belfry seen from afar (same silhouette as the D54-M1 bell tower: square ashlar shaft, open
## bell chamber on four piers, trim bands, pyramid roof, the bronze bell hanging inside).
func _build_belfry(level: Node3D) -> void:
	var b := _node(level, "Belfry", TOWER)
	_box(b, "Plinth", Vector3(11, 4, 11), Transform3D(Basis(), Vector3(0, 1.0, 0)), M_ASHLAR, &"scene_surface", false)
	_box(b, "Shaft", Vector3(8, 22, 8), Transform3D(Basis(), Vector3(0, 13.0, 0)), M_ASHLAR, &"scene_surface", false)
	_box(b, "BandLow", Vector3(8.8, 0.8, 8.8), Transform3D(Basis(), Vector3(0, 24.4, 0)), M_TRIM, &"scene_surface", false)
	for c in [Vector2(-3.4, -3.4), Vector2(3.4, -3.4), Vector2(-3.4, 3.4), Vector2(3.4, 3.4)]:
		_box(b, "Pier_%d_%d" % [int(c.x), int(c.y)], Vector3(1.2, 7.0, 1.2), Transform3D(Basis(), Vector3(c.x, 28.3, c.y)), M_ASHLAR, &"scene_surface", false)
	_box(b, "BandHigh", Vector3(8.8, 1.0, 8.8), Transform3D(Basis(), Vector3(0, 32.3, 0)), M_TRIM, &"scene_surface", false)
	var roof := MeshInstance3D.new()
	roof.name = "Roof"
	var cone := CylinderMesh.new()
	cone.top_radius = 0.05
	cone.bottom_radius = 6.2
	cone.height = 9.0
	cone.radial_segments = 4
	roof.mesh = cone
	roof.material_override = load(M_IRON)
	roof.transform = Transform3D(Basis(Vector3.UP, PI * 0.25), Vector3(0, 37.3, 0))
	_add(b, roof)
	roof.add_to_group(&"scene_surface", true)
	var bell := MeshInstance3D.new()
	bell.name = "Bell"
	var bm := CylinderMesh.new()
	bm.top_radius = 1.0
	bm.bottom_radius = 2.0
	bm.height = 3.0
	bm.radial_segments = 12
	bell.mesh = bm
	var bronze := StandardMaterial3D.new()
	bronze.albedo_color = Color(0.62, 0.42, 0.2)
	bronze.albedo_texture = load("res://assets/v2_hall/textures/v2_iron_albedo.png")
	bronze.metallic = 0.8
	bronze.roughness = 0.45
	bronze.uv1_triplanar = true
	bell.material_override = bronze
	bell.position = Vector3(0, 28.6, 0)
	_add(b, bell)
	bell.add_to_group(&"scene_surface", true)
	_box(b, "BellBeam", Vector3(7.0, 0.5, 0.5), Transform3D(Basis(), Vector3(0, 30.6, 0)), M_WOOD, &"scene_surface", false)
	_marker(b, "Top", Vector3(0, 30.0, 0))
	_count("belfry")


func _place_lighting(level: Node3D) -> void:
	var lights := _node(level, "Lights")
	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	# Low dawn sun in the east (+X), slightly south: long warm shadows across the yard.
	var toward := Vector3(0.82, 0.34, 0.2).normalized()
	sun.transform = Transform3D(Basis.looking_at(-toward, Vector3.UP), Vector3(0, 40, 0))
	sun.light_color = Color(1.0, 0.74, 0.52)
	sun.light_energy = 1.25
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_max_distance = 80.0
	_add(lights, sun)
	# Warm braziers on the overlook, the wing landing, by the lever, the platform and the east yard.
	var warm: Array = [
		Vector3(-6.0, 5.2, 23.0),
		Vector3(-12.0, 5.2, -20.5),
		Vector3(13.0, 1.8, -18.5),
		Vector3(-3.6, 2.8, -2.0),
		Vector3(17.0, 2.0, 9.0),
	]
	for i in warm.size():
		var omni := OmniLight3D.new()
		omni.name = "Brazier_%d" % i
		omni.position = warm[i]
		omni.light_color = Color(1.0, 0.58, 0.25)
		omni.light_energy = 1.4
		omni.omni_range = 7.0
		omni.omni_attenuation = 1.2
		omni.distance_fade_enabled = true
		omni.distance_fade_begin = 14.0
		omni.distance_fade_length = 3.0
		_add(lights, omni)
	var gate_lamp := OmniLight3D.new()
	gate_lamp.name = "GateLamp"
	gate_lamp.position = Vector3(0, 5.2, -20.6)
	gate_lamp.light_color = Color(0.7, 0.8, 1.0)
	gate_lamp.light_energy = 1.2
	gate_lamp.omni_range = 9.0
	gate_lamp.distance_fade_enabled = true
	gate_lamp.distance_fade_begin = 16.0
	gate_lamp.distance_fade_length = 4.0
	_add(lights, gate_lamp)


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
	env.ambient_light_color = Color(0.46, 0.5, 0.62)
	env.ambient_light_energy = 0.75
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.glow_enabled = true
	env.glow_intensity = 0.5
	env.glow_bloom = 0.04
	env.glow_hdr_threshold = 1.0
	env.fog_enabled = true
	env.fog_light_color = Color(0.66, 0.62, 0.66)
	env.fog_density = 0.005
	env.fog_sky_affect = 0.0
	world_env.environment = env
	_add(level, world_env)


# ---------- Gameplay nodes ----------


func _place_gameplay(level: Node3D, _track: Node3D) -> void:
	var interact := _node(level, "Interact")
	var lever := _instance(interact, LEVER, "BridgeLever", Vector3(11.0, 0, -20.4), 0.0)
	lever.set(&"prompt_key", "d54.m5.prompt.bridge")
	lever.set(&"prompt_default", "拉下桥闸")
	lever.set(&"enabled", false)
	# Core cradle on the platform, at the cart rear (west side, the deck stays free to step on).
	var rear := PATH_START_Z - CART_START_M + 3.3
	var socket := StaticBody3D.new()
	socket.name = "CoreSocket"
	socket.collision_mask = 0
	socket.position = Vector3(-1.95, DECK_Y, rear + 0.5)
	_add(interact, socket)
	socket.set_script(load(SOCKET))
	_box(socket, "Pedestal", Vector3(0.6, 0.9, 0.6), Transform3D(Basis(), Vector3(0, 0.45, 0)), M_IRON, &"scene_surface", false)
	var glow := _box(socket, "Glow", Vector3(0.44, 0.12, 0.44), Transform3D(Basis(), Vector3(0, 0.96, 0)), M_IRON, &"scene_surface_exempt", false)
	var gm := StandardMaterial3D.new()
	gm.resource_local_to_scene = true
	gm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	gm.albedo_color = Color(0.35, 0.9, 1.0)
	gm.emission_enabled = true
	gm.emission = Color(0.35, 0.9, 1.0)
	gm.emission_energy_multiplier = 3.0
	glow.material_override = gm
	var sshape := CollisionShape3D.new()
	sshape.name = "Shape"
	var sbs := BoxShape3D.new()
	sbs.size = Vector3(0.6, 1.0, 0.6)
	sshape.shape = sbs
	sshape.position = Vector3(0, 0.5, 0)
	_add(socket, sshape)
	var sl := OmniLight3D.new()
	sl.name = "Light"
	sl.position = Vector3(0, 1.4, 0)
	sl.light_color = Color(0.35, 0.9, 1.0)
	sl.light_energy = 1.0
	sl.omni_range = 4.0
	sl.distance_fade_enabled = true
	sl.distance_fade_begin = 14.0
	sl.distance_fade_length = 3.0
	_add(socket, sl)
	var way := _node(level, "Waypoints")
	_marker(way, "Vantage", SPAWN, 0.0)
	_marker(way, "WingTop", Vector3(-18.0, 4.0, 14.0))
	_marker(way, "WingLanding", Vector3(-12.0, 4.0, -20.0))
	_marker(way, "WingFoot", Vector3(-12.0, 0.0, -2.5))
	_marker(way, "PlatformTop", Vector3(0.6, DECK_Y, -4.2))
	var cps := _node(level, "Checkpoints")
	_marker(cps, "CP_Core", Vector3(-9.0, 0, -1.0), PI)
	_marker(cps, "CP_Bridge", Vector3(13.0, 0, -14.5), PI * 0.75)
	var spawns := _node(level, "SpawnPoints")
	var i := 0
	# Yard pack feeding around the fountain (yard route).
	for p in [Vector3(-1.6, 0, 7.2), Vector3(5.8, 0, 6.4), Vector3(5.4, 0, 0.6), Vector3(-1.4, 0, 0.8), Vector3(1.6, 0, 8.4), Vector3(7.2, 0, 3.0)]:
		_marker(spawns, "YardPack_%d" % i, p).add_to_group(&"d54m5_yard_pack", true)
		i += 1
	# High enemies on the wing gallery (spitters) and a winged one circling above it.
	i = 0
	for p in [Vector3(-16.0, 4.0, 6.0), Vector3(-16.5, 4.0, -4.0), Vector3(-17.0, 4.0, -14.0)]:
		_marker(spawns, "WingSpitter_%d" % i, p, -PI * 0.5).add_to_group(&"d54m5_wing_spitter", true)
		i += 1
	_marker(spawns, "WingFlyer", Vector3(-12.0, 8.0, 0.0)).add_to_group(&"d54m5_wing_flyer", true)
	# The horde beyond the moat (walks over the lowered bridge); its brute last.
	i = 0
	for p in [Vector3(-3, 0, -38), Vector3(0, 0, -39), Vector3(3, 0, -38), Vector3(-4, 0, -41), Vector3(0, 0, -42), Vector3(4, 0, -41), Vector3(-2, 0, -45), Vector3(2, 0, -45)]:
		_marker(spawns, "Horde_%d" % i, p).add_to_group(&"d54m5_horde", true)
		i += 1
	for p in [Vector3(-5, 0, -44), Vector3(5, 0, -44)]:
		_marker(spawns, "HordeBloater_%d" % int(p.x), p).add_to_group(&"d54m5_horde_bloater", true)
	_marker(spawns, "HordeBrute", Vector3(0, 0, -48)).add_to_group(&"d54m5_horde_brute", true)
	_node(level, "Encounters")
	var mission := Node.new()
	mission.name = "Mission"
	mission.set_script(load(MISSION))
	_add(level, mission)


func _place_pickups(level: Node3D) -> void:
	var holder := _node(level, "Pickups")
	var items: Array = [
		[AMMO, Vector3(-4.0, 4.0, 27.0)],
		[AMMO, Vector3(-18.0, 4.0, 18.0)],
		[HEALTH, Vector3(-19.0, 4.0, -8.0)],
		[AMMO, Vector3(-12.0, 4.0, -21.0)],
		[HEALTH, Vector3(9.0, 0, 16.0)],
		[AMMO, Vector3(-5.0, 0, 8.0)],
		[AMMO, Vector3(17.0, 0, -14.0)],
		[HEALTH, Vector3(19.0, 0, 1.0)],
		[AMMO, Vector3(-6.0, 0, -8.0)],
		[HEALTH, Vector3(6.0, 0, -9.0)],
	]
	for i in items.size():
		_instance(holder, String(items[i][0]), "Item_%d" % i, items[i][1], 0.0)
	for pad in PADS:
		_instance(holder, String(pad[1]), "Pickup_%s" % String(pad[0]), pad[2], 0.0)


## Load stager: heavy set pieces are revealed one per frame after the mission starts.
func _place_load_stager(level: Node3D) -> void:
	var stager := Node.new()
	stager.name = "LoadStager"
	stager.set_script(load("res://game/v2/bastion/load_stager.gd"))
	# First frame: sky only; ground, walls and buildings follow one per frame.
	var stages: Array[NodePath] = [
		NodePath("Generated/Navigation/Geometry/Ground"),
		NodePath("Generated/Navigation/Geometry/Walls"),
		NodePath("Generated/Navigation/Geometry/Overlook"),
		NodePath("Track/Bed"),
		NodePath("Track/Cart"),
		NodePath("Bridge"),
		NodePath("Generated/Navigation/Geometry/Cover"),
		NodePath("Generated/Navigation/Geometry/Platform"),
		NodePath("Generated/Navigation/Geometry/Outside"),
		NodePath("Interact/BridgeLever"),
		NodePath("Interact/CoreSocket"),
		NodePath("Gates"),
		NodePath("Belfry"),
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
	print("D54_M5_BUILD_RESULT ok=%s data=%s" % [ok, JSON.stringify(data)])
	quit()
