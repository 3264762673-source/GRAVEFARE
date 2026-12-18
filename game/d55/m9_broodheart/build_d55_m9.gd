extends SceneTree
## Bake the two rejoining processional aisles and the three-port chamber as editable nodes.

const DIR := "res://game/d55/m9_broodheart/"
const MAT := "res://assets/v2_hall/materials/v2_%s.tres"
const SHRINE := "res://assets/models/PROP-SQ-SHRINE-COMBAT/PROP-SQ-SHRINE-COMBAT.tscn"
var level: Node3D
var geometry: Node3D
var gates: Node3D
var markers: Node3D
var box_meshes: Dictionary = {}


func _initialize() -> void:
	_build.call_deferred()


func _build() -> void:
	level = (load("res://game/level/level.gd") as Script).new()
	level.name = "D55Broodheart"
	level.set("level_id", &"d55_broodheart")
	level.set("chapter", 4)
	level.set("display_name", "巢心回声")
	level.set("par_time", 480.0)
	# Prebuilt architecture: do not deserialize a different level's procedural kit.
	level.set("chapter_theme", load(DIR + "m9_theme.tres"))
	var anchors := _group(_group(level, "Generated"), "Anchors")
	_put(anchors, Marker3D.new(), "PlayerSpawn", Vector3(0, 0.05, 19))
	geometry = _group(level, "Architecture")
	gates = _group(level, "Gates")
	markers = _group(level, "Markers")
	_group(level, "Encounter")
	_layout()
	_chamber()
	_bake_walkable()
	_gameplay()
	_lighting()
	var mission: Node = (load(DIR + "broodheart_mission.gd") as Script).new()
	_put(level, mission, "Mission")
	var stager: Node = (load("res://game/v2/bastion/load_stager.gd") as Script).new()
	var stages: Array[NodePath] = [^"Core/Icon", ^"Organs/N1/Icon", ^"Organs/N2/Icon", ^"Organs/N3/Icon", ^"Supplies"]
	stager.set("stages", stages)
	_put(level, stager, "LoadStager")
	var packed := PackedScene.new()
	var code := packed.pack(level)
	if code == OK:
		code = ResourceSaver.save(packed, DIR + "D55Broodheart.tscn")
	level.free()
	var file := FileAccess.open(OS.get_environment("CHECK_OUT").path_join("result.json"), FileAccess.WRITE)
	file.store_string(JSON.stringify({"ok": code == OK, "data": {"save_error": code}}))
	file.close()
	print("D55_M9_BUILD save_error=%d" % code)
	quit(0 if code == OK else 1)


func _layout() -> void:
	_slab("WakeCourt", -8, 8, -9, 23, "dais_stone")
	_slab("WestWalk", -28, -8, -9, 23, "wet_flagstone")
	_slab("EastWalk", 8, 28, -9, 23, "wet_flagstone")
	_slab("Choir", -28, 28, -43, -9, "wet_flagstone")
	_wall("WestBoundary", -28, 3, -10, 1, 6, 66)
	_wall("EastBoundary", 28, 3, -10, 1, 6, 66)
	_wall("SouthBoundary", 0, 3, 23, 56, 6, 1)
	_wall("NorthBoundary", 0, 5, -43, 56, 10, 1)
	for sign_x in [-1, 1]:
		var x: float = float(sign_x) * 8
		_wall("AisleSpine%d" % sign_x, x, 2.7, 5, 0.8, 5.4, 12)
		_wall("AisleHeel%d" % sign_x, x, 2.7, 21, 0.8, 5.4, 4)
	# Three separate ports into the transverse aisle: west victory gate, nave grille, east arch.
	_wall("WestSpring", -26, 2.3, 0, 4, 4.6, 0.8)
	_gate("WestTracery", Vector3(-10.5, 2.3, 0), 13, 4.6)
	_gate("EastTracery", Vector3(10.5, 2.3, 0), 13, 4.6)
	_wall("EastSpring", 26, 2.3, 0, 4, 4.6, 0.8)
	_gate("Crossing", Vector3(-20.5, 2, 0), 7, 4)
	_gate("Nave", Vector3(0, 2, 0), 8, 4)
	_gate("Shortcut", Vector3(8, 2, 15), 8, 4, true)
	_wall("OuterEastCover", -13.5, 0.9, 12, 3, 1.8, 4)
	_wall("OuterWestCover", -23, 0.6, 9, 3, 1.2, 2)
	_wall("InnerMagazine", 18, 1.0, 9, 3, 2, 6)
	_wall("EastReliquary", 25, 1.3, 15, 5, 2.6, 1.2)
	for side in [-1, 1]:
		_wall("ChoirScreen%d" % side, 21 * side, 3, -9, 14, 6, 0.9)
		_gate("ChoirTracery%d" % side, Vector3(9 * side, 2.7, -9), 10, 5.4)
	_gate("Choir", Vector3(0, 2.6, -9), 8, 5.2)
	_wall("ChoirLintel", 0, 6, -9, 9, 1.4, 1.3)


func _chamber() -> void:
	# Side chapels run to the apse behind the two long cover fins.
	_wall("WestFin", -8, 1.25, -20, 1.1, 2.5, 10)
	_wall("EastFin", 8, 1.25, -20, 1.1, 2.5, 10)
	_wall("WestButtress", -23, 2, -19, 10, 4, 1)
	_wall("EastButtress", 23, 2, -19, 10, 4, 1)
	_gate("WestLane", Vector3(-13, 1.8, -19), 10, 3.6)
	_gate("EastLane", Vector3(13, 1.8, -19), 10, 3.6)
	_wall("NorthSpine", 0, 3, -36, 10, 6, 1)
	_wall("NorthWest", -21, 3, -36, 14, 6, 1)
	_wall("NorthEast", 21, 3, -36, 14, 6, 1)
	_wall("CryptDivider", 0, 3, -39.5, 1, 6, 7)
	_gate("Vault", Vector3(-9.5, 2, -36), 9, 4)
	_gate("Evac", Vector3(9.5, 2, -36), 9, 4)
	var organs := _group(level, "Organs")
	var points := [Vector3(-12, 1.55, -16), Vector3(0, 2.35, -32), Vector3(12, 1.65, -24)]
	for i in 3:
		var body: StaticBody3D = (load(DIR + "organ_socket.gd") as Script).new()
		_put(organs, body, "N%d" % (i + 1), points[i])
		body.add_to_group(&"damageable", true)
		_shape(body, Vector3(1.8, 2.0, 1.6))
		_instance(body, SHRINE, "Icon", Vector3(0, -1, 0))
		_mesh(body, "Pulse", Vector3(1.15, 0.3, 1.85), Vector3(0, 0.12, 0.04), "flame")
		_lamp(body, "Light", Vector3(0, 0.4, 1), Color(1, 0.24, 0.05))
	var core := _group(level, "Core")
	core.position = Vector3(-3.4, 0, -27)
	var icon := _instance(core, SHRINE, "Icon", Vector3.ZERO)
	icon.scale = Vector3.ONE * 2.6
	# A split light crown above the core leaves the central node's firing line free on either side.
	var pulse := _group(core, "Pulse")
	for i in 6:
		var angle := i * TAU / 6.0
		var rib := _mesh(pulse, "Filament%d" % i, Vector3(0.22, 2.3, 0.32),
				Vector3(1.3 * cos(angle), 4.2, 1.3 * sin(angle)), "flame")
		rib.rotation.z = 0.2 * cos(angle)
	_lamp(core, "Glow", Vector3(0, 3, 0), Color(1, 0.21, 0.06))


func _bake_walkable() -> void:
	# Bake only permanent collision, offline. Doors retain their real collision at runtime.
	var source := NavigationMeshSourceGeometryData3D.new()
	for wall: StaticBody3D in geometry.get_children():
		var visual: MeshInstance3D = wall.get_node("Stone")
		source.add_mesh(visual.mesh, wall.transform)
	var nav := NavigationMesh.new()
	nav.agent_radius = 0.6
	nav.agent_height = 2.0
	nav.agent_max_climb = 0.25
	nav.filter_walkable_low_height_spans = true
	NavigationServer3D.bake_from_source_geometry_data(nav, source)
	var region := NavigationRegion3D.new()
	region.navigation_mesh = nav
	_put(level, region, "Navigation")


func _gameplay() -> void:
	var triggers := _group(level, "Triggers")
	var pos := {"Outer": Vector2(-16, 16), "Inner": Vector2(20, 1), "Rejoin": Vector2(3, 15),
		"Evac": Vector2(9.5, -40), "Crossing": Vector2(-20, -3), "West": Vector2(-11, -14),
		"Apse": Vector2(-4, -31), "East": Vector2(11, -26), "Vault": Vector2(6, -33),
		"OuterHeavy": Vector2(-20, 3), "OuterGun": Vector2(-26, 4), "OuterSideA": Vector2(-26, 17),
		"OuterSideB": Vector2(-26, 20), "InnerGun": Vector2(23, 18), "InnerSide": Vector2(26, 8),
		"InnerRear": Vector2(16, 17), "Guardian": Vector2(-9, -39)}
	for key: String in pos:
		var p: Vector2 = pos[key]
		_put(markers, Marker3D.new(), key, Vector3(p.x, 0.06, p.y))
	_area(triggers, "Outer", Vector3(-18, 1.5, 11), Vector3(19, 3, 24))
	_area(triggers, "Inner", Vector3(18, 1.5, 9), Vector3(19, 3, 23))
	_area(triggers, "Rejoin", Vector3(3, 1.5, 15), Vector3(8, 3, 7.5))
	_area(triggers, "Evac", Vector3(9.5, 1.5, -40), Vector3(7, 3, 4))
	var supplies := _group(level, "Supplies")
	for spec in [["WeaponPickupShotgun", -10, 16], ["PickupAmmo12", -11, 17], ["PickupHealth", 24, 19],
		["PickupAmmo12", 23, 19], ["PickupHealth", 11, -12], ["PickupAmmo9", -5, -12]]:
		_instance(supplies, "res://game/level/%s.tscn" % spec[0], "%s_%s" % [spec[0], spec[1]],
				Vector3(spec[1], 0.02, spec[2]))
	var cues := _group(level, "Cues")
	for spec in [["Outer", -26, 18], ["Inner", 24, 16]]:
		var cue := _group(cues, spec[0])
		cue.position = Vector3(spec[1], 0, spec[2])
		_mesh(cue, "Signal", Vector3(2.4, 0.4, 0.5), Vector3(0, 3, 0), "flame")
		_lamp(cue, "Lamp", Vector3(0, 2.5, 0), Color(1, 0.3, 0.08))


func _lighting() -> void:
	var world := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = Sky.new()
	env.sky.sky_material = load("res://assets/v2_bastion/materials/v2b_night_sky.tres")
	env.sky.radiance_size = Sky.RADIANCE_SIZE_32
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.54, 0.61, 0.74)
	env.ambient_light_energy = 0.85
	world.environment = env
	_put(level, world, "WorldEnvironment")
	var moon := DirectionalLight3D.new()
	moon.rotation_degrees = Vector3(-56, -29, 0)
	moon.light_color = Color(0.8, 0.86, 1.0)
	moon.light_energy = 1.05
	_put(level, moon, "Moon")
	_lamp(level, "RejoinBeacon", Vector3(6, 2.5, 15), Color(0.3, 0.75, 1))
	_lamp(level, "EvacBeacon", Vector3(9.5, 2.5, -40), Color(0.2, 1, 0.69))


func _slab(id: String, x1: float, x2: float, z1: float, z2: float, material: String) -> void:
	_solid(id, Vector3((x1+x2)/2, -0.3, (z1+z2)/2), Vector3(x2-x1, 0.6, z2-z1), material, &"scene_ground")


func _wall(id: String, x: float, y: float, z: float, w: float, h: float, d: float) -> void:
	_solid(id, Vector3(x,y,z), Vector3(w,h,d), "ashlar_wall", &"scene_surface")


func _solid(id: String, pos: Vector3, size: Vector3, mat: String, group: StringName) -> void:
	var body := StaticBody3D.new()
	_put(geometry, body, id, pos)
	_shape(body, size)
	_mesh(body, "Stone", size, Vector3.ZERO, mat).add_to_group(group, true)


func _gate(id: String, pos: Vector3, width: float, height: float, rotated := false) -> void:
	var body := StaticBody3D.new()
	_put(gates, body, id, pos)
	if rotated:
		body.rotation.y = PI / 2
	_shape(body, Vector3(width, height, 0.44))
	var count := ceili(width / 1.1)
	for i in count:
		_mesh(body, "Pale%d" % i, Vector3(0.13, height, 0.25),
				Vector3(width * ((i + 0.5) / count - 0.5), 0, 0), "iron_crimson")
	_mesh(body, "Rail", Vector3(width, 0.18, 0.3), Vector3(0,height*0.3,0), "iron")


func _area(parent: Node, id: String, pos: Vector3, size: Vector3) -> void:
	var area := Area3D.new()
	area.collision_layer = 0
	area.collision_mask = 2
	_put(parent, area, id, pos)
	_shape(area, size)


func _shape(parent: Node, size: Vector3) -> void:
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	_put(parent, shape, "Shape")


func _mesh(parent: Node, id: String, size: Vector3, pos: Vector3, material: String) -> MeshInstance3D:
	var visual := MeshInstance3D.new()
	if not box_meshes.has(size):
		var box := BoxMesh.new()
		box.size = size
		box_meshes[size] = box
	visual.mesh = box_meshes[size]
	visual.material_override = load(MAT % material)
	_put(parent, visual, id, pos)
	return visual


func _lamp(parent: Node, id: String, pos: Vector3, color: Color) -> void:
	var lamp := OmniLight3D.new()
	lamp.light_color = color
	lamp.light_energy = 2.0
	lamp.omni_range = 7.0
	lamp.distance_fade_enabled = true
	lamp.distance_fade_begin = 12.0
	lamp.distance_fade_length = 4.0
	_put(parent, lamp, id, pos)


func _instance(parent: Node, path: String, id: String, pos: Vector3) -> Node3D:
	var node: Node3D = (load(path) as PackedScene).instantiate()
	_put(parent, node, id, pos)
	return node


func _group(parent: Node, id: String) -> Node3D:
	var node := Node3D.new()
	_put(parent, node, id)
	return node


func _put(parent: Node, node: Node, id: String, pos := Vector3.ZERO) -> void:
	node.name = id
	parent.add_child(node)
	node.owner = level
	if node is Node3D:
		(node as Node3D).position = pos
