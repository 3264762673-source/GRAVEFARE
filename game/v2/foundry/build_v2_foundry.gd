extends SceneTree
## Generate M4 "Forge Sanctum" (res://game/v2/foundry/V2Foundry.tscn) from
## game/v2/foundry/v2_foundry.txt (docs/design_v2.md §18.1).
##   engine-cli check run --project <game> --script <game>/game/v2/foundry/build_v2_foundry.gd --headless
## Same recipe as M2 (build_v2_reliquary.gd): the classic LevelBuilder lays floor / vault / blind
## arcade walls / chandeliers, V2 doors and push walls and bakes navigation; this script then raises
## the entrance hall (9 m) and the three furnace rooms (7.2 m), swaps heat-blackened rock walls into
## the furnace rooms, opens the core shaft (molten pit below, exit gallery 10.8 m up), dresses the
## hall landmark (giant furnace + cast-iron statue), the kilns, molten troughs, steam vents and
## gantries, rebakes navigation with every static set piece, and places the gameplay nodes: valves,
## core lift, evac column, room spawn points, feeding packs, checkpoints, pickups, the load stager
## and the Mission controller (foundry_mission.gd). Rebuilt whole on each run; edit this script.
## A --script entry compiles before autoloads exist: game scripts are loaded with load().

const SCENE := "res://game/v2/foundry/V2Foundry.tscn"
const MAP := "res://game/v2/foundry/v2_foundry.txt"
const THEME := "res://game/v2/foundry/v2f_theme.tres"
const CELL := 3.0
const STOREY := 3.6
const ROCK_WALL := "res://game/v2/foundry/modules/V2FWallRock.tscn"
const VALVE := "res://game/v2/foundry/FoundryValve.tscn"
const LIFT := "res://game/v2/foundry/FoundryLift.tscn"
const EVAC := "res://game/v2/bastion/BastionEvac.tscn"
const SHARD := "res://game/v2/reliquary/V2RArmorShard.tscn"
const AMMO := "res://game/level/PickupAmmo9.tscn"
const HEALTH := "res://game/level/PickupHealth.tscn"
const M_ASHLAR := "res://assets/v2_hall/materials/v2_ashlar_wall.tres"
const M_VAULT := "res://assets/v2_hall/materials/v2_vault_stone.tres"
const M_TRIM := "res://assets/v2_hall/materials/v2_stone_trim.tres"
const M_DAIS := "res://assets/v2_hall/materials/v2_dais_stone.tres"
const M_IRON := "res://assets/v2_hall/materials/v2_iron.tres"
const M_CRIMSON := "res://assets/v2_hall/materials/v2_iron_crimson.tres"
const M_ROCK := "res://assets/v2_foundry/materials/v2f_forge_rock.tres"
const M_MOLTEN := "res://assets/v2_foundry/materials/v2f_molten.tres"
const M_STEAM := "res://assets/v2_foundry/materials/v2f_steam.tres"
## Raised zones: [cell rect (col, row, w, h), height, wall material].
const RAISED: Array = [
	[Rect2i(10, 18, 11, 7), 9.0, M_ASHLAR],
	[Rect2i(1, 7, 7, 7), 7.2, M_ROCK],
	[Rect2i(23, 7, 7, 7), 7.2, M_ROCK],
	[Rect2i(12, 1, 7, 5), 7.2, M_ROCK],
]
## Core shaft cells and metres (x 42..51, z 33..42); lift top / exit gallery height.
const SHAFT := Rect2i(14, 11, 3, 3)
const SHAFT_TOP := 14.4
const GALLERY_Y := 10.8
## Door cells kept out of the navmesh (linked by NavigationLink3D when unsealed).
const SEALED_DOORS: Array[Vector2i] = [
	Vector2i(8, 10),
	Vector2i(15, 6),
	Vector2i(22, 10),
	Vector2i(15, 14),
]
const PADS: Array = [
	["chaingun", "res://game/level/WeaponPickupChaingun.tscn", Vector3(21.0, 0, 27.0)],
	["dbs", "res://game/level/WeaponPickupDbs.tscn", Vector3(72.0, 0, 36.0)],
	["rocket", "res://game/level/WeaponPickupRocket.tscn", Vector3(19.5, 0, 61.5)],
	["plasma", "res://game/level/WeaponPickupPlasma.tscn", Vector3(28.5, 0, 10.5)],
]

var _level: Node3D
var _rng := RandomNumberGenerator.new()
var _counts: Dictionary = {}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_rng.seed = 11
	var level: Node3D = (load("res://game/level/level.gd") as Script).new() as Node3D
	_level = level
	level.name = "V2Foundry"
	level.set(&"level_id", &"v2_foundry")
	level.set(&"chapter", 4)
	level.set(&"display_name", "Forge Sanctum")
	level.set(&"par_time", 600.0)
	level.set(&"next_level_path", "")
	var theme: Resource = load(THEME)
	level.set(&"chapter_theme", theme)
	_add_environment(level, theme)
	root.add_child(level)
	var props := _node(level, "Props")
	var builder: Object = load("res://game/level/level_builder.gd").new()
	if not builder.parse(FileAccess.get_file_as_string(MAP)):
		_finish(false, { "reason": "map empty" })
		return
	builder.build(level, theme.get("modules"))
	(level.get_node("Generated/Anchors/PlayerSpawn") as Node3D).rotation.y = 0.0
	_swap_walls(level)
	_raise_zones(level, props)
	_open_shaft(level, props)
	_dress_hall(props)
	_dress_rooms(props)
	_dress_cloister(props)
	_move_props_into_nav(level, props)
	_apply_lamps(level, theme)
	_place_machines(level)
	_place_gameplay(level)
	_place_pickups(level)
	_place_lighting(level)
	_place_key_lights(level)
	_fade_lights(level)
	_place_load_stager(level)
	var packed := PackedScene.new()
	var err := packed.pack(level)
	root.remove_child(level)
	level.free()
	if err != OK:
		_finish(false, { "reason": "pack failed %d" % err })
		return
	err = ResourceSaver.save(packed, SCENE)
	var data: Dictionary = (builder.get("report") as Dictionary).duplicate()
	data.merge(_counts, true)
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


static func center(col: int, row: int) -> Vector3:
	return Vector3(col * CELL + CELL * 0.5, 0.0, row * CELL + CELL * 0.5)


## Textured mesh (box by default) with an optional static collider; tagged scene_surface unless a
## group is given (H1/H2 coverage).
func _box(
		parent: Node,
		node_name: String,
		size: Vector3,
		xform: Transform3D,
		mat_path: String,
		collide: bool,
		group: StringName = &"scene_surface",
		mesh_res: Mesh = null
) -> MeshInstance3D:
	var mesh := MeshInstance3D.new()
	mesh.name = node_name
	if mesh_res == null:
		var box := BoxMesh.new()
		box.size = size
		mesh_res = box
	mesh.mesh = mesh_res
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


func _cyl(top: float, bottom: float, height: float, segments: int = 16) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = top
	c.bottom_radius = bottom
	c.height = height
	c.radial_segments = segments
	return c


func _cells_in(rect: Rect2i, col: int, row: int) -> bool:
	return (
			col >= rect.position.x
			and col < rect.end.x
			and row >= rect.position.y
			and row < rect.end.y
	)


# ---------- Structure ----------

## Furnace-room walls (faces whose open side lies in a furnace room) become heat-blackened rock.
func _swap_walls(level: Node3D) -> void:
	var walls := level.get_node("Generated/Navigation/Walls")
	for old in walls.get_children():
		var parts := String(old.name).split("_")
		if parts.size() != 5:
			continue
		var open := Vector2i(int(parts[1]) + int(parts[3]) - 1, int(parts[2]) + int(parts[4]) - 1)
		var furnace := false
		for i in range(1, RAISED.size()):
			if _cells_in(RAISED[i][0], open.x, open.y):
				furnace = true
		if not furnace:
			continue
		var xform := (old as Node3D).transform
		var index := old.get_index()
		var node_name := old.name
		walls.remove_child(old)
		old.free()
		var node := (load(ROCK_WALL) as PackedScene).instantiate() as Node3D
		node.name = node_name
		node.transform = xform
		walls.add_child(node)
		walls.move_child(node, index)
		node.owner = level
		_counts["rock_walls"] = int(_counts.get("rock_walls", 0)) + 1


## Raised zones: drop the 3.6 m vault tiles, add perimeter walls from 3.6 m to the zone height
## (outside the zone edge, like the wall modules) and a vault-stone ceiling slab; chandeliers in
## the zone hang from the new ceiling.
func _raise_zones(level: Node3D, props: Node3D) -> void:
	var ceilings := level.get_node("Generated/Ceilings")
	var lights := level.get_node("Generated/Lights")
	var holder := _node(props, "Raised")
	for zi in RAISED.size():
		var rect: Rect2i = RAISED[zi][0]
		var h: float = RAISED[zi][1]
		var mat: String = RAISED[zi][2]
		for c in ceilings.get_children():
			var p := String(c.name).split("_")
			if _cells_in(rect, int(p[1]), int(p[2])):
				ceilings.remove_child(c)
				c.free()
		for l in lights.get_children():
			var p := String(l.name).split("_")
			if _cells_in(rect, int(p[1]), int(p[2])):
				(l as Node3D).position.y = h
		var x0 := rect.position.x * CELL
		var x1 := rect.end.x * CELL
		var z0 := rect.position.y * CELL
		var z1 := rect.end.y * CELL
		var zone := _node(holder, "Zone_%d" % zi)
		_slab(
				zone,
				"WallN",
				Vector3(x0 - 0.6, STOREY, z0 - 0.6),
				Vector3(x1 + 0.6, h, z0),
				mat,
				false
		)
		_slab(
				zone,
				"WallS",
				Vector3(x0 - 0.6, STOREY, z1),
				Vector3(x1 + 0.6, h, z1 + 0.6),
				mat,
				false
		)
		_slab(zone, "WallW", Vector3(x0 - 0.6, STOREY, z0), Vector3(x0, h, z1), mat, false)
		_slab(zone, "WallE", Vector3(x1, STOREY, z0), Vector3(x1 + 0.6, h, z1), mat, false)
		_slab(
				zone,
				"Ceiling",
				Vector3(x0 - 0.6, h, z0 - 0.6),
				Vector3(x1 + 0.6, h + 0.4, z1 + 0.6),
				M_VAULT,
				true
		)
		# A trim course where the old storey line was and iron ribs across the ceiling.
		_slab(
				zone,
				"TrimN",
				Vector3(x0, STOREY - 0.05, z0),
				Vector3(x1, STOREY + 0.25, z0 + 0.15),
				M_TRIM,
				false
		)
		_slab(
				zone,
				"TrimS",
				Vector3(x0, STOREY - 0.05, z1 - 0.15),
				Vector3(x1, STOREY + 0.25, z1),
				M_TRIM,
				false
		)
		var ribs := int((x1 - x0) / 6.0)
		for i in ribs:
			var x := x0 + (x1 - x0) * (float(i) + 0.5) / float(ribs)
			_slab(
					zone,
					"Rib_%d" % i,
					Vector3(x - 0.25, h - 0.5, z0),
					Vector3(x + 0.25, h, z1),
					M_IRON,
					false
			)


## Core shaft: no floor or vault tiles; molten pit below (lift parked inside), shaft walls up to the
## exit gallery and a ceiling over both.
func _open_shaft(level: Node3D, props: Node3D) -> void:
	for group_path in ["Generated/Navigation/Floors", "Generated/Ceilings", "Generated/Lights"]:
		var holder := level.get_node(group_path)
		for c in holder.get_children():
			var p := String(c.name).split("_")
			if p.size() >= 3 and _cells_in(SHAFT, int(p[1]), int(p[2])):
				holder.remove_child(c)
				c.free()
	var shaft := _node(props, "Shaft")
	var x0 := SHAFT.position.x * CELL
	var x1 := SHAFT.end.x * CELL
	var z0 := SHAFT.position.y * CELL
	var z1 := SHAFT.end.y * CELL
	# Pit: rock walls down to the molten pool (collides, so nothing falls forever).
	_slab(shaft, "PitN", Vector3(x0, -3.4, z0 - 0.6), Vector3(x1, 0, z0), M_ROCK, true)
	_slab(shaft, "PitS", Vector3(x0, -3.4, z1), Vector3(x1, 0, z1 + 0.6), M_ROCK, true)
	_slab(shaft, "PitW", Vector3(x0 - 0.6, -3.4, z0), Vector3(x0, 0, z1), M_ROCK, true)
	_slab(shaft, "PitE", Vector3(x1, -3.4, z0), Vector3(x1 + 0.6, 0, z1), M_ROCK, true)
	_slab(
			shaft,
			"MoltenPool",
			Vector3(x0, -3.4, z0),
			Vector3(x1, -3.0, z1),
			M_MOLTEN,
			true,
			&"scene_ground"
	)
	# Upper shaft (above the 3.6 m core walls) with the gallery opening on the north side.
	_slab(
			shaft,
			"UpS",
			Vector3(x0 - 0.6, STOREY, z1),
			Vector3(x1 + 0.6, SHAFT_TOP, z1 + 0.6),
			M_ROCK,
			false
	)
	_slab(
			shaft,
			"UpW",
			Vector3(x0 - 0.6, STOREY, z0 - 6.6),
			Vector3(x0, SHAFT_TOP, z1),
			M_ROCK,
			true
	)
	_slab(
			shaft,
			"UpE",
			Vector3(x1, STOREY, z0 - 6.6),
			Vector3(x1 + 0.6, SHAFT_TOP, z1),
			M_ROCK,
			true
	)
	_slab(
			shaft,
			"UpN",
			Vector3(x0, STOREY, z0 - 0.6),
			Vector3(x1, GALLERY_Y - 0.3, z0),
			M_ROCK,
			true
	)
	# Exit gallery: floor at the lift top, back wall, ceiling over gallery and shaft.
	_slab(
			shaft,
			"GalleryFloor",
			Vector3(x0, GALLERY_Y - 0.3, z0 - 6.0),
			Vector3(x1, GALLERY_Y, z0),
			M_DAIS,
			true,
			&"scene_ground"
	)
	_slab(
			shaft,
			"GalleryBack",
			Vector3(x0 - 0.6, GALLERY_Y - 0.3, z0 - 6.6),
			Vector3(x1 + 0.6, SHAFT_TOP, z0 - 6.0),
			M_ASHLAR,
			true
	)
	_slab(
			shaft,
			"ShaftCeiling",
			Vector3(x0 - 0.6, SHAFT_TOP, z0 - 6.6),
			Vector3(x1 + 0.6, SHAFT_TOP + 0.4, z1 + 0.6),
			M_VAULT,
			true
	)
	_slab(
			shaft,
			"GalleryLip",
			Vector3(x0, GALLERY_Y - 0.6, z0 - 0.2),
			Vector3(x1, GALLERY_Y + 0.02, z0 + 0.05),
			M_TRIM,
			false
	)
	for i in 3:
		var y := 1.2 + float(i) * 4.0
		_slab(
				shaft,
				"BandW_%d" % i,
				Vector3(x0 - 0.1, y, z0),
				Vector3(x0, y + 0.3, z1),
				M_IRON,
				false
		)
		_slab(
				shaft,
				"BandE_%d" % i,
				Vector3(x1, y, z0),
				Vector3(x1 + 0.1, y + 0.3, z1),
				M_IRON,
				false
		)


## Kiln: a brick furnace mass against a wall with a glowing mouth, iron bands and a chimney stack.
## `face` is the direction its mouth faces (unit X or Z vector).
func _kiln(
		parent: Node,
		node_name: String,
		base: Vector3,
		face: Vector3,
		width: float,
		height: float,
		top: float
) -> void:
	var holder := _node(parent, node_name, base)
	holder.rotation.y = atan2(-face.x, -face.z) + PI
	var depth := 3.0
	_box(
			holder,
			"Body",
			Vector3(width, height, depth),
			Transform3D(Basis(), Vector3(0, height * 0.5, 0)),
			M_ROCK,
			true
	)
	_box(
			holder,
			"Cap",
			Vector3(width + 0.4, 0.4, depth + 0.4),
			Transform3D(Basis(), Vector3(0, height + 0.2, 0)),
			M_TRIM,
			false
	)
	_box(
			holder,
			"Chimney",
			Vector3(width * 0.4, top - height - 0.4, depth * 0.6),
			Transform3D(Basis(), Vector3(0, (top + height + 0.4) * 0.5, -0.4)),
			M_ASHLAR,
			false
	)
	for i in 3:
		var y := 0.9 + float(i) * (height - 1.2) / 2.0
		_box(
				holder,
				"Band_%d" % i,
				Vector3(width + 0.1, 0.22, depth + 0.1),
				Transform3D(Basis(), Vector3(0, y, 0)),
				M_IRON,
				false
		)
	var mouth_w := width * 0.5
	_box(
			holder,
			"MouthFrame",
			Vector3(mouth_w + 0.6, 2.6, 0.3),
			Transform3D(Basis(), Vector3(0, 1.6, depth * 0.5 + 0.1)),
			M_CRIMSON,
			false
	)
	_box(
			holder,
			"Mouth",
			Vector3(mouth_w, 1.9, 0.1),
			Transform3D(Basis(), Vector3(0, 1.5, depth * 0.5 + 0.22)),
			M_MOLTEN,
			false,
			&"scene_surface"
	)
	var light := OmniLight3D.new()
	light.name = "MouthLight"
	light.position = Vector3(0, 1.6, depth * 0.5 + 1.6)
	light.light_color = Color(1.0, 0.45, 0.15)
	light.light_energy = 3.0
	light.omni_range = 11.0
	light.omni_attenuation = 1.1
	_add(holder, light)


## Molten trough: stone kerbs (0.5 m, blocking) around a narrow molten channel.
func _trough(parent: Node, node_name: String, lo: Vector3, hi: Vector3) -> void:
	var holder := _node(parent, node_name)
	var along_x := (hi.x - lo.x) > (hi.z - lo.z)
	_slab(holder, "Bed", Vector3(lo.x, 0.0, lo.z), Vector3(hi.x, 0.5, hi.z), M_DAIS, true)
	if along_x:
		_slab(
				holder,
				"Melt",
				Vector3(lo.x + 0.4, 0.5, lo.z + 0.45),
				Vector3(hi.x - 0.4, 0.53, hi.z - 0.45),
				M_MOLTEN,
				false,
				&"scene_surface"
		)
	else:
		_slab(
				holder,
				"Melt",
				Vector3(lo.x + 0.45, 0.5, lo.z + 0.4),
				Vector3(hi.x - 0.45, 0.53, hi.z - 0.4),
				M_MOLTEN,
				false,
				&"scene_surface"
		)
	var light := OmniLight3D.new()
	light.name = "Glow"
	light.position = (lo + hi) * 0.5 + Vector3(0, 1.2, 0)
	light.light_color = Color(1.0, 0.42, 0.12)
	light.light_energy = 1.6
	light.omni_range = 7.0
	_add(holder, light)


## Cold steam vent: iron grate with a looping CPU particle plume (Compatibility-safe).
func _vent(parent: Node, node_name: String, pos: Vector3) -> void:
	var holder := _node(parent, node_name, pos)
	_box(
			holder,
			"Grate",
			Vector3(1.2, 0.08, 1.2),
			Transform3D(Basis(), Vector3(0, 0.04, 0)),
			M_IRON,
			false
	)
	var p := CPUParticles3D.new()
	p.name = "Steam"
	p.amount = 14
	p.lifetime = 2.4
	var quad := QuadMesh.new()
	quad.size = Vector2(1.0, 1.0)
	quad.material = load(M_STEAM)
	p.mesh = quad
	p.direction = Vector3.UP
	p.spread = 12.0
	p.initial_velocity_min = 1.2
	p.initial_velocity_max = 2.0
	p.gravity = Vector3(0, 0.3, 0)
	p.scale_amount_min = 0.8
	p.scale_amount_max = 2.4
	var ramp := Gradient.new()
	(
			ramp.colors
	) = PackedColorArray(
			[Color(0.6, 0.75, 0.95, 0.0), Color(0.6, 0.75, 0.95, 0.4), Color(0.6, 0.75, 0.95, 0.0)]
	)
	ramp.offsets = PackedFloat32Array([0.0, 0.25, 1.0])
	p.color_ramp = ramp
	p.position = Vector3(0, 0.1, 0)
	_add(holder, p)
	var light := OmniLight3D.new()
	light.name = "Cold"
	light.position = Vector3(0, 1.8, 0)
	light.light_color = Color(0.4, 0.62, 1.0)
	light.light_energy = 1.1
	light.omni_range = 6.0
	_add(holder, light)


## Iron gantry: two posts and a crossbeam under a raised ceiling (a perch line for winged xenos).
func _gantry(parent: Node, node_name: String, a: Vector3, b: Vector3, h: float) -> void:
	var holder := _node(parent, node_name)
	for i in 2:
		var p: Vector3 = a if i == 0 else b
		_box(
				holder,
				"Post_%d" % i,
				Vector3(0.5, h, 0.5),
				Transform3D(Basis(), p + Vector3(0, h * 0.5, 0)),
				M_IRON,
				true
		)
	var mid := (a + b) * 0.5
	var span := a.distance_to(b)
	var yaw := atan2(b.x - a.x, b.z - a.z)
	_box(
			holder,
			"Beam",
			Vector3(0.5, 0.6, span + 0.5),
			Transform3D(Basis(Vector3.UP, yaw), mid + Vector3(0, h - 0.3, 0)),
			M_CRIMSON,
			false
	)


func _dress_hall(props: Node3D) -> void:
	var hall := _node(props, "Landmarks")
	# Giant furnace in the north-east of the entrance hall (seen from the spawn).
	_kiln(hall, "HallFurnace", Vector3(57.0, 0, 56.1), Vector3(0, 0, 1), 9.0, 6.6, 9.0)
	# Cast-iron statue of a hooded smith with a hammer on a plinth, north-west.
	var statue := _node(hall, "Statue", Vector3(36.0, 0, 58.0))
	_box(
			statue,
			"Plinth",
			Vector3(5.0, 1.2, 5.0),
			Transform3D(Basis(), Vector3(0, 0.6, 0)),
			M_DAIS,
			true
	)
	_box(
			statue,
			"PlinthCap",
			Vector3(5.4, 0.2, 5.4),
			Transform3D(Basis(), Vector3(0, 1.3, 0)),
			M_TRIM,
			false
	)
	_box(
			statue,
			"Robe",
			Vector3.ZERO,
			Transform3D(Basis(), Vector3(0, 3.5, 0)),
			M_IRON,
			false,
			&"scene_surface",
			_cyl(0.9, 1.6, 4.2, 12)
	)
	_box(
			statue,
			"Shoulders",
			Vector3(2.8, 0.9, 1.4),
			Transform3D(Basis(), Vector3(0, 5.9, 0)),
			M_IRON,
			false
	)
	var hood := SphereMesh.new()
	hood.radius = 0.7
	hood.height = 1.5
	_box(
			statue,
			"Hood",
			Vector3.ZERO,
			Transform3D(Basis(), Vector3(0, 6.9, 0.05)),
			M_CRIMSON,
			false,
			&"scene_surface",
			hood
	)
	_box(
			statue,
			"ArmL",
			Vector3(0.5, 2.2, 0.5),
			Transform3D(Basis(Vector3.RIGHT, -0.5), Vector3(-1.2, 5.0, 0.6)),
			M_IRON,
			false
	)
	_box(
			statue,
			"ArmR",
			Vector3(0.5, 2.2, 0.5),
			Transform3D(Basis(Vector3.RIGHT, -0.5), Vector3(1.2, 5.0, 0.6)),
			M_IRON,
			false
	)
	_box(
			statue,
			"Haft",
			Vector3(0.25, 4.4, 0.25),
			Transform3D(Basis(), Vector3(0, 3.6, 1.3)),
			M_IRON,
			false
	)
	_box(
			statue,
			"HammerHead",
			Vector3(1.6, 0.8, 0.8),
			Transform3D(Basis(), Vector3(0, 1.8, 1.3)),
			M_CRIMSON,
			false
	)
	_trough(hall, "HallTrough", Vector3(51.0, 0, 61.2), Vector3(63.0, 0, 62.8))
	_vent(hall, "HallVent_0", Vector3(33.5, 0, 72.0))
	_vent(hall, "HallVent_1", Vector3(59.5, 0, 72.0))
	for i in 4:
		var x := 33.0 + float(i) * 9.0
		_box(
				hall,
				"Pillar_%d" % i,
				Vector3(1.0, 9.0, 1.0),
				Transform3D(Basis(), Vector3(x + 1.5, 4.5, 74.2)),
				M_ASHLAR,
				true
		)


func _dress_rooms(props: Node3D) -> void:
	var rooms := _node(props, "FurnaceRooms")
	# West room (x 3..24, z 21..42): kiln on the west wall, trough toward the valve.
	_kiln(rooms, "KilnWest", Vector3(4.6, 0, 31.5), Vector3(1, 0, 0), 9.0, 5.4, 7.2)
	_trough(rooms, "TroughWest", Vector3(6.2, 0, 23.0), Vector3(16.0, 0, 24.6))
	_trough(rooms, "TroughWestS", Vector3(6.2, 0, 38.4), Vector3(11.0, 0, 40.0))
	_vent(rooms, "VentWest_0", Vector3(19.5, 0, 24.0))
	_vent(rooms, "VentWest_1", Vector3(19.5, 0, 39.0))
	_gantry(rooms, "GantryWest", Vector3(16.5, 0, 22.0), Vector3(16.5, 0, 41.0), 7.2)
	# East room (x 69..90): mirrored.
	_kiln(rooms, "KilnEast", Vector3(88.4, 0, 31.5), Vector3(-1, 0, 0), 9.0, 5.4, 7.2)
	_trough(rooms, "TroughEast", Vector3(77.0, 0, 23.0), Vector3(86.8, 0, 24.6))
	_trough(rooms, "TroughEastS", Vector3(82.0, 0, 38.4), Vector3(86.8, 0, 40.0))
	_vent(rooms, "VentEast_0", Vector3(73.5, 0, 24.0))
	_vent(rooms, "VentEast_1", Vector3(73.5, 0, 39.0))
	_gantry(rooms, "GantryEast", Vector3(76.5, 0, 22.0), Vector3(76.5, 0, 41.0), 7.2)
	# North room (x 36..57, z 3..18): kiln on the north wall, troughs each side.
	_kiln(rooms, "KilnNorth", Vector3(46.5, 0, 4.6), Vector3(0, 0, 1), 9.0, 5.4, 7.2)
	_trough(rooms, "TroughNorthW", Vector3(39.0, 0, 6.5), Vector3(40.6, 0, 12.0))
	_trough(rooms, "TroughNorthE", Vector3(52.4, 0, 6.5), Vector3(54.0, 0, 12.0))
	_vent(rooms, "VentNorth_0", Vector3(40.5, 0, 16.5))
	_vent(rooms, "VentNorth_1", Vector3(52.5, 0, 16.5))
	_gantry(rooms, "GantryNorth", Vector3(37.0, 0, 15.0), Vector3(56.0, 0, 15.0), 7.2)


func _dress_cloister(props: Node3D) -> void:
	var c := _node(props, "Cloister")
	# Ore carts and crates in the ring corners (cover; the ring stays two cells wide).
	# Against the ring's side walls, clear of the corridor junctions (corners connect to the ways).
	var crates: Array = [
		[Vector3(33.7, 0, 36.0), PI * 0.5],
		[Vector3(59.3, 0, 39.0), PI * 0.5],
		[Vector3(42.0, 0, 24.7), 0.0],
		[Vector3(40.0, 0, 50.3), 0.0],
	]
	for i in crates.size():
		var yaw: float = float(crates[i][1]) + _rng.randf_range(-0.12, 0.12)
		_box(
				c,
				"Crate_%d" % i,
				Vector3(1.4, 1.0, 1.0),
				Transform3D(Basis(Vector3.UP, yaw), (crates[i][0] as Vector3) + Vector3(0, 0.5, 0)),
				M_CRIMSON,
				true
		)
	# Molten gutters along the core's outer walls (glow in the low cloister).
	_slab(c, "GutterW", Vector3(38.4, 0.0, 31.0), Vector3(38.9, 0.06, 44.0), M_MOLTEN, false)
	_slab(c, "GutterE", Vector3(54.1, 0.0, 31.0), Vector3(54.6, 0.06, 44.0), M_MOLTEN, false)


func _move_props_into_nav(level: Node3D, props: Node3D) -> void:
	var region := level.get_node("Generated/Navigation") as NavigationRegion3D
	level.remove_child(props)
	region.add_child(props)
	_reown(props)
	# Temporary shaft floor at the lift's cloister height so paths reach the lift deck.
	var temp := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(SHAFT.size.x * CELL, 0.1, SHAFT.size.y * CELL)
	shape.shape = bs
	temp.add_child(shape)
	region.add_child(temp)
	temp.position = center(SHAFT.position.x + 1, SHAFT.position.y + 1) + Vector3(0, -0.05, 0)
	# Sealed doors (three shortcuts, the core) stay out of the navmesh; NavigationLink3D nodes
	# (disabled until the mission unseals the door) carry paths through them, so routes really get
	# shorter when a shortcut opens and enemies never path into a sealed door.
	var door_blocks: Array[Node] = []
	for cell in SEALED_DOORS:
		var b := StaticBody3D.new()
		var bshape := CollisionShape3D.new()
		var bbox := BoxShape3D.new()
		bbox.size = Vector3(CELL, 3.0, CELL)
		bshape.shape = bbox
		b.add_child(bshape)
		region.add_child(b)
		b.position = center(cell.x, cell.y) + Vector3(0, 1.5, 0)
		door_blocks.append(b)
	var blocks := region.get_node("Secrets").find_children("Block", "AnimatableBody3D", true, false)
	for block in blocks:
		(block as CollisionObject3D).collision_layer = 0
	region.bake_navigation_mesh(false)
	for block in blocks:
		(block as CollisionObject3D).collision_layer = 1
	region.remove_child(temp)
	temp.free()
	for b in door_blocks:
		region.remove_child(b)
		b.free()
	var links := _node(_level, "NavLinks")
	for cell in SEALED_DOORS:
		var link := NavigationLink3D.new()
		link.name = "Link_%d_%d" % [cell.x, cell.y]
		var across := (
				Vector3(1, 0, 0) if _level.call(&"map_char", cell + Vector2i(1, 0)) != "#"
				else Vector3(0, 0, 1)
		)
		var c := center(cell.x, cell.y)
		link.start_position = c - across * 2.6
		link.end_position = c + across * 2.6
		link.bidirectional = true
		link.enabled = false
		_add(links, link)
	_counts["nav_polygons"] = region.navigation_mesh.get_polygon_count()


func _reown(node: Node) -> void:
	node.owner = _level
	if not node.scene_file_path.is_empty():
		return
	for child in node.get_children():
		_reown(child)


# ---------- Gameplay ----------


func _place_machines(level: Node3D) -> void:
	var m := _node(level, "Machines")
	var specs: Array = [
		["west", "西熔炉", Vector3(10.5, 0, 31.5), PI * 0.5],
		["north", "北熔炉", Vector3(46.5, 0, 10.0), 0.0],
		["east", "东熔炉", Vector3(82.5, 0, 31.5), -PI * 0.5],
	]
	for s in specs:
		var v := _instance(m, VALVE, "Valve_%s" % s[0], s[2], s[3])
		v.set(&"room_id", StringName(s[0]))
		v.set(&"display_name", s[1])
	var c := center(SHAFT.position.x + 1, SHAFT.position.y + 1)
	_instance(m, LIFT, "Lift", Vector3(c.x, -2.0, c.z), 0.0)
	_instance(m, EVAC, "Evac", Vector3(c.x, GALLERY_Y, SHAFT.position.y * CELL - 3.0), 0.0)


func _place_gameplay(level: Node3D) -> void:
	var way := _node(level, "Waypoints")
	_marker(way, "CoreFace", Vector3(46.5, 0, 46.0))
	var cps := _node(level, "Checkpoints")
	_marker(cps, "CP_west", Vector3(21.0, 0, 31.5), -PI * 0.5)
	_marker(cps, "CP_east", Vector3(72.0, 0, 31.5), PI * 0.5)
	_marker(cps, "CP_north", Vector3(46.5, 0, 15.5), PI)
	_marker(cps, "CP_lift", Vector3(46.5, 0, 48.5), 0.0)
	var rooms := _node(level, "Rooms")
	var rects: Array = [
		["west", Rect2(3, 21, 21, 21)],
		["east", Rect2(69, 21, 21, 21)],
		["north", Rect2(36, 3, 21, 15)],
	]
	for r in rects:
		var marker := _marker(
				rooms,
				"Room_%s" % r[0],
				Vector3((r[1] as Rect2).get_center().x, 0, (r[1] as Rect2).get_center().y)
		)
		marker.add_to_group(&"v2f_room", true)
		marker.set_meta(&"room", StringName(r[0]))
		marker.set_meta(&"rect", r[1])
	var spawns := _node(level, "SpawnPoints")
	var points: Dictionary = {
		"west": [
			Vector3(21.5, 0, 22.5),
			Vector3(21.5, 0, 40.5),
			Vector3(8.0, 0, 26.0),
			Vector3(8.0, 0, 37.0),
			Vector3(19.0, 0, 31.5),
			Vector3(4.5, 0, 39.5),
		],
		"east": [
			Vector3(71.5, 0, 22.5),
			Vector3(71.5, 0, 40.5),
			Vector3(85.0, 0, 26.0),
			Vector3(85.0, 0, 37.0),
			Vector3(74.0, 0, 31.5),
			Vector3(88.5, 0, 39.5),
		],
		"north": [
			Vector3(40.0, 0, 4.5),
			Vector3(53.0, 0, 4.5),
			Vector3(41.5, 0, 13.0),
			Vector3(51.5, 0, 13.0),
			Vector3(37.8, 0, 16.8),
			Vector3(55.2, 0, 16.8),
		],
	}
	for room in points:
		var list: Array = points[room]
		for i in list.size():
			var m := _marker(spawns, "%s_%d" % [room, i], list[i])
			m.add_to_group(&"v2f_spawn", true)
			m.set_meta(&"room", StringName(room))
	var enc := _node(level, "Encounters")
	var packs: Array = [
		["PackRingN", Vector3(46.5, 0, 27.0), 4, 9.0],
		["PackRingW", Vector3(34.5, 0, 37.5), 3, 8.0],
		["PackRingE", Vector3(58.5, 0, 37.5), 3, 8.0],
		["PackWestWay", Vector3(19.5, 0, 49.5), 2, 7.0],
		["PackEastWay", Vector3(73.5, 0, 49.5), 2, 7.0],
		["PackNorthWay", Vector3(61.5, 0, 15.0), 2, 7.0],
	]
	for p in packs:
		var mk := _marker(enc, String(p[0]), p[1])
		mk.add_to_group(&"v2f_pack", true)
		mk.set_meta(&"count", p[2])
		mk.set_meta(&"wake", p[3])
	# Offscreen first-use prewarm of the monster scenes (after the load stager).
	var prewarm := _instance(
			level,
			"res://game/v2/foundry/FoundryPrewarm.tscn",
			"MonsterPrewarm",
			Vector3(46.5, 0, 37.5),
			0.0
	)
	var paths := PackedStringArray()
	for n in [
		"Xeno",
		"XenoWinged",
		"XenoSpitter",
		"XenoBloater",
		"XenoBrute",
		"XenoAcid",
		"XenoAcidPuddle",
		"XenoCorpse",
		"XenoWingedCorpse",
		"XenoSpitterCorpse",
		"XenoBruteCorpse",
	]:
		paths.append("res://game/v2/enemies/%s.tscn" % n)
	prewarm.set(&"scene_paths", paths)
	var mission := Node.new()
	mission.name = "Mission"
	mission.set_script(load("res://game/v2/foundry/foundry_mission.gd"))
	_add(level, mission)


func _place_pickups(level: Node3D) -> void:
	var holder := _node(level, "Pickups")
	var items: Array = [
		[AMMO, Vector3(40.5, 0, 66.0)],
		[HEALTH, Vector3(52.5, 0, 66.0)],
		[AMMO, Vector3(34.5, 0, 30.0)],
		[AMMO, Vector3(58.5, 0, 45.0)],
		[AMMO, Vector3(13.5, 0, 47.5)],
		[HEALTH, Vector3(20.0, 0, 36.0)],
		[AMMO, Vector3(79.5, 0, 47.5)],
		[HEALTH, Vector3(73.0, 0, 27.0)],
		[AMMO, Vector3(61.5, 0, 9.0)],
		[HEALTH, Vector3(43.5, 0, 16.5)],
		[AMMO, Vector3(46.5, 0, 50.0)],
		# Secret rewards: hall west closet (armour + rocket pad), north closet (armour + plasma pad).
		[SHARD, Vector3(22.5, 0, 61.5)],
		[AMMO, Vector3(25.0, 0, 61.5)],
		[SHARD, Vector3(31.0, 0, 10.5)],
	]
	for i in items.size():
		_instance(holder, String(items[i][0]), "Item_%d" % i, items[i][1], 0.0)
	for pad in PADS:
		_instance(holder, String(pad[1]), "Pickup_%s" % String(pad[0]), pad[2], 0.0)


func _place_lighting(level: Node3D) -> void:
	var lights := _node(level, "V2Lights")
	var warm := Color(1.0, 0.5, 0.2)
	var cold := Color(0.38, 0.58, 1.0)
	var spec: Array = [
		["HallStatue", Vector3(36.0, 2.0, 62.5), cold, 2.4, 10.0],
		["StatueKey", Vector3(39.0, 3.2, 63.5), cold, 3.2, 8.0],
		["FurnaceKey", Vector3(53.0, 3.0, 62.5), warm, 2.6, 9.0],
		["HallDoor", Vector3(46.5, 2.6, 55.0), warm, 1.4, 7.0],
		["CoreDoor", Vector3(46.5, 2.8, 46.0), Color(1.0, 0.3, 0.12), 2.2, 7.0],
		["RingNW", Vector3(34.5, 2.6, 25.5), warm, 1.2, 7.0],
		["RingNE", Vector3(58.5, 2.6, 25.5), warm, 1.2, 7.0],
		["RingSW", Vector3(34.5, 2.6, 49.5), warm, 1.2, 7.0],
		["RingSE", Vector3(58.5, 2.6, 49.5), warm, 1.2, 7.0],
		["WestWay", Vector3(19.5, 2.6, 49.5), cold, 1.1, 7.0],
		["EastWay", Vector3(73.5, 2.6, 49.5), cold, 1.1, 7.0],
		["NorthWay", Vector3(61.5, 2.6, 15.0), cold, 1.1, 7.0],
		["WestHigh", Vector3(13.5, 6.0, 31.5), warm, 1.3, 13.0],
		["EastHigh", Vector3(79.5, 6.0, 31.5), warm, 1.3, 13.0],
		["NorthHigh", Vector3(46.5, 6.0, 10.5), warm, 1.3, 12.0],
		["ShaftPit", Vector3(46.5, -1.5, 37.5), Color(1.0, 0.4, 0.1), 3.0, 9.0],
		["ShaftMid", Vector3(46.5, 7.0, 37.5), cold, 1.0, 9.0],
		["Gallery", Vector3(46.5, 13.0, 30.0), cold, 1.4, 8.0],
		["SecretHall", Vector3(22.5, 1.4, 61.5), warm, 0.9, 4.0],
		["SecretNorth", Vector3(30.0, 1.4, 10.5), warm, 0.9, 4.0],
	]
	for s in spec:
		var omni := OmniLight3D.new()
		omni.name = String(s[0])
		omni.position = s[1]
		omni.light_color = s[2]
		omni.light_energy = float(s[3])
		omni.omni_range = float(s[4])
		omni.omni_attenuation = 1.2
		_add(lights, omni)


## Load stager (M3 recipe, performance.md 加载实测): machines, landmarks, kilns and pickups are
## revealed one per frame after the mission starts instead of all in the first frame.


## D40-LIGHT readability: local key lights instead of a global lift. Spot lights on the hall
## landmarks (statue cold, furnace warm), iron wall sconces with a flame plate along the cloister
## (on the core's outer faces, flanking the core door) and along the three room approaches.
func _place_key_lights(level: Node3D) -> void:
	var keys := _node(level, "KeyLights")
	_spot(keys, "StatueSpot", Vector3(43.0, 8.4, 67.0), Vector3(36.0, 4.0, 58.0), Color(0.72, 0.82, 1.0), 8.0, 18.0, 26.0)
	_spot(keys, "StatueFace", Vector3(38.0, 4.0, 64.0), Vector3(36.0, 6.0, 58.5), Color(0.7, 0.8, 1.0), 6.0, 12.0, 20.0)
	_spot(keys, "FurnaceSpot", Vector3(50.0, 8.4, 67.0), Vector3(57.0, 3.2, 57.8), Color(1.0, 0.62, 0.32), 7.0, 18.0, 30.0)
	_spot(keys, "NorthWallWash", Vector3(46.5, 7.0, 64.0), Vector3(46.5, 4.0, 55.5), Color(1.0, 0.66, 0.4), 9.0, 16.0, 45.0)
	_spot(keys, "HallFloorSpot", Vector3(46.5, 8.6, 70.0), Vector3(46.5, 0.0, 60.0), Color(1.0, 0.78, 0.55), 6.0, 16.0, 45.0)
	_spot(keys, "HallFloorNear", Vector3(47.0, 6.0, 72.0), Vector3(47.0, 0.0, 66.0), Color(1.0, 0.72, 0.5), 5.0, 14.0, 45.0)
	var sconces: Array = [
		# Core outer faces (cloister ring), flame toward the ring.
		[Vector3(38.75, 2.5, 34.5), -PI * 0.5],
		[Vector3(38.75, 2.5, 40.5), -PI * 0.5],
		[Vector3(54.25, 2.5, 34.5), PI * 0.5],
		[Vector3(54.25, 2.5, 40.5), PI * 0.5],
		[Vector3(42.0, 2.5, 29.75), PI],
		[Vector3(51.0, 2.5, 29.75), PI],
		[Vector3(43.5, 2.5, 45.25), 0.0],
		[Vector3(49.5, 2.5, 45.25), 0.0],
		# Room approaches (south corridor and the north column).
		[Vector3(25.5, 2.5, 50.75), PI],
		[Vector3(67.5, 2.5, 50.75), PI],
		[Vector3(62.75, 2.5, 18.0), -PI * 0.5],
	]
	for i in sconces.size():
		_sconce(keys, "Sconce_%d" % i, sconces[i][0], float(sconces[i][1]))


## Landmark key light: an OmniLight placed 35 % of the way from the aim point back toward `from`
## (spot lights would add a Compatibility shader variant to every lit material on the cold first
## frame: measured 890 ms). `angle` only widens the range a little.
func _spot(parent: Node, node_name: String, from: Vector3, at: Vector3, color: Color, energy: float, spot_range: float, angle: float) -> void:
	var omni := OmniLight3D.new()
	omni.name = node_name
	omni.position = at.lerp(from, 0.35)
	omni.light_color = color
	omni.light_energy = energy * 0.55
	omni.omni_range = minf(spot_range * 0.6, 4.0 + angle * 0.12)
	omni.omni_attenuation = 0.9
	_add(parent, omni)


## Wall sconce: iron bracket and back plate, an emissive flame plate and a warm OmniLight. `yaw`
## turns the local +Z (the side facing the walkway) toward the room.
func _sconce(parent: Node, node_name: String, pos: Vector3, yaw: float) -> void:
	var holder := _node(parent, node_name, pos)
	holder.rotation.y = yaw
	_box(holder, "Plate", Vector3(0.5, 0.8, 0.08), Transform3D(Basis(), Vector3(0, 0, 0.0)), M_IRON, false)
	_box(holder, "Arm", Vector3(0.1, 0.1, 0.4), Transform3D(Basis(), Vector3(0, -0.15, 0.2)), M_IRON, false)
	_box(holder, "Cup", Vector3(0.3, 0.12, 0.3), Transform3D(Basis(), Vector3(0, -0.2, 0.42)), M_IRON, false)
	var flame := MeshInstance3D.new()
	flame.name = "Flame"
	var quad := QuadMesh.new()
	quad.size = Vector2(0.28, 0.42)
	flame.mesh = quad
	flame.material_override = load("res://assets/v2_hall/materials/v2_flame.tres")
	flame.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	flame.position = Vector3(0, 0.07, 0.42)
	_add(holder, flame)
	flame.add_to_group(&"scene_surface_exempt", true)
	var omni := OmniLight3D.new()
	omni.name = "Light"
	omni.position = Vector3(0, 0.2, 0.7)
	omni.light_color = Color(1.0, 0.58, 0.26)
	omni.light_energy = 2.2
	omni.omni_range = 7.5
	omni.omni_attenuation = 1.1
	_add(holder, omni)


## Compatibility draws at most rendering/limits/opengl/max_renderable_lights (32) positional
## lights per view; this level has ~110, ~100 of them inside the review frusta, so near lights
## were dropped (D40-LIGHT measured centre grey 5-8). Every positional light owned by the level
## fades out with distance so only the nearby ones take slots; key spots fade farther.
func _fade_lights(level: Node3D) -> void:
	var faded := 0
	for node in level.find_children("*", "Light3D", true, false):
		var light := node as Light3D
		if light is DirectionalLight3D:
			continue
		# Lights inside instanced scenes (pickup glows, valve gauges): make the instance chain
		# editable so the fade is saved as an override in this scene.
		var chain := light.owner
		while chain != null and chain != level:
			level.set_editable_instance(chain, true)
			chain = chain.owner
		if chain != level:
			continue
		var key := String(light.get_parent().name) in ["KeyLights", "Landmarks", "HallFurnace"]
		light.distance_fade_enabled = true
		light.distance_fade_begin = 16.0 if key else 10.0
		light.distance_fade_length = 3.0
		faded += 1
	_counts["faded_lights"] = faded
func _place_load_stager(level: Node3D) -> void:
	var stager := Node.new()
	stager.name = "LoadStager"
	stager.set_script(load("res://game/v2/foundry/load_stager.gd"))
	var stages: Array[NodePath] = []
	for child in level.get_node("Machines").get_children():
		stages.append(NodePath("Machines/" + String(child.name)))
	for holder in ["Landmarks", "FurnaceRooms"]:
		for child in level.get_node("Generated/Navigation/Props/" + holder).get_children():
			stages.append(
					NodePath("Generated/Navigation/Props/%s/%s" % [holder, String(child.name)])
			)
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
	env.fog_density = 0.011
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
		# D40-LIGHT: chandeliers hung under the raised 7.2 / 9 m ceilings reach the floor.
		var extra := maxf(0.0, (lamp as Node3D).position.y - STOREY)
		light.light_energy = float(theme.get("lamp_energy")) * (1.0 + extra * 0.12)
		light.omni_range = float(theme.get("lamp_range")) + extra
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
	print("V2_FOUNDRY_BUILD_RESULT ok=%s data=%s" % [ok, JSON.stringify(data)])
	quit()
