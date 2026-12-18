extends SceneTree
## Build the editable D55-M8 level scene from fixed, authored layout data.

const SCENE_PATH := "res://game/d55/m8_siege_lift/D55SiegeLift.tscn"
const LEVEL_SCRIPT := "res://game/level/level.gd"
const MISSION_SCRIPT := "res://game/d55/m8_siege_lift/siege_lift_mission.gd"
const THEME_PATH := "res://game/d55/m8_siege_lift/m8_theme.tres"
const LEVER_SCENE := "res://game/d54/common/LeverSwitch.tscn"
const EXIT_SCENE := "res://game/level/ExitElevator.tscn"
const LOAD_STAGER := "res://game/v2/bastion/load_stager.gd"
const M_GROUND := "res://assets/v2_hall/materials/v2_wet_flagstone.tres"
const M_STONE := "res://assets/v2_hall/materials/v2_ashlar_wall.tres"
const M_TRIM := "res://assets/v2_hall/materials/v2_stone_trim.tres"
const M_IRON := "res://assets/v2_hall/materials/v2_iron.tres"
const M_CRIMSON := "res://assets/v2_hall/materials/v2_iron_crimson.tres"
const M_ROUTE := "res://game/d55/m8_siege_lift/m8_route_enamel.tres"
const M_SKY := "res://assets/v2_bastion/materials/v2b_night_sky.tres"

var _level: Node3D


func _initialize() -> void:
	_build.call_deferred()


func _build() -> void:
	_level = (load(LEVEL_SCRIPT) as Script).new() as Node3D
	_level.name = "D55SiegeLift"
	_level.set(&"level_id", &"d55_siege_lift")
	_level.set(&"chapter", 4)
	_level.set(&"display_name", "逆向攻城梯")
	_level.set(&"par_time", 480.0)
	_level.set(&"chapter_theme", load(THEME_PATH))
	root.add_child(_level)
	_add_environment()
	_add_layout()
	_add_gameplay()
	_add_encounter_layout()
	_add_mission()
	_add_load_stager()
	var packed := PackedScene.new()
	var pack_result: Error = packed.pack(_level)
	root.remove_child(_level)
	_level.free()
	if pack_result != OK:
		_finish(false, "pack failed: %d" % pack_result)
		return
	var save_result: Error = ResourceSaver.save(packed, SCENE_PATH)
	_finish(save_result == OK, "scene saved: %s" % SCENE_PATH)


func _add_environment() -> void:
	var world := WorldEnvironment.new()
	world.name = "WorldEnvironment"
	var environment := Environment.new()
	var sky := Sky.new()
	sky.sky_material = load(M_SKY) as Material
	sky.radiance_size = Sky.RADIANCE_SIZE_32
	sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL
	environment.background_mode = Environment.BG_SKY
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.2, 0.24, 0.34)
	environment.ambient_light_energy = 0.7
	# Wet stone receives the local lamps' specular response. No sky convolution on entry.
	environment.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	environment.glow_enabled = false
	world.environment = environment
	_attach(_level, world)
	var sun := DirectionalLight3D.new()
	sun.name = "ColdMoonlight"
	sun.rotation_degrees = Vector3(-48.0, -24.0, 0.0)
	sun.light_color = Color(0.48, 0.58, 0.78)
	sun.light_energy = 0.72
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_max_distance = 48.0
	_attach(_level, sun)


func _add_layout() -> void:
	var generated := _node(_level, "Generated")
	var anchors := _node(generated, "Anchors")
	_marker(anchors, "PlayerSpawn", Vector3(0.0, 0.0, 30.0), 0.0)
	var navigation := NavigationRegion3D.new()
	navigation.name = "Navigation"
	_attach(generated, navigation)
	var geometry := _node(navigation, "Geometry")
	_add_box(
			geometry,
			"LowerYard",
			Vector3(46.0, 0.5, 86.0),
			Vector3(0.0, -0.25, 0.0),
			Vector3.ZERO,
			M_GROUND,
			&"scene_ground",
			true
	)
	_add_box(
			geometry,
			"WestPerimeter",
			Vector3(0.8, 18.0, 86.0),
			Vector3(-22.6, 9.0, 0.0),
			Vector3.ZERO,
			M_STONE,
			&"scene_surface",
			true
	)
	_add_box(
			geometry,
			"EastPerimeter",
			Vector3(0.8, 18.0, 86.0),
			Vector3(22.6, 9.0, 0.0),
			Vector3.ZERO,
			M_STONE,
			&"scene_surface",
			true
	)
	_add_box(
			geometry,
			"RampartWest",
			Vector3(14.0, 15.0, 1.4),
			Vector3(-12.0, 7.5, -42.8),
			Vector3.ZERO,
			M_STONE,
			&"scene_surface",
			true
	)
	_add_box(
			geometry,
			"RampartEast",
			Vector3(14.0, 15.0, 1.4),
			Vector3(12.0, 7.5, -42.8),
			Vector3.ZERO,
			M_STONE,
			&"scene_surface",
			true
	)
	_add_box(
			geometry,
			"RampartGateLintel",
			Vector3(10.0, 4.0, 1.4),
			Vector3(0.0, 15.0, -42.8),
			Vector3.ZERO,
			M_TRIM,
			&"scene_surface",
			true
	)
	_add_box(
			geometry,
			"UpperRampart",
			Vector3(12.0, 0.5, 26.0),
			Vector3(0.0, 13.25, -21.0),
			Vector3.ZERO,
			M_GROUND,
			&"scene_ground",
			true
	)
	_add_box(
			geometry,
			"ExitLanding",
			Vector3(10.0, 0.5, 8.0),
			Vector3(0.0, 13.25, -36.0),
			Vector3.ZERO,
			M_GROUND,
			&"scene_ground",
			true
	)
	_add_box(
			geometry,
			"LowerApproachRamp",
			Vector3(4.0, 0.35, 3.0),
			Vector3(0.0, 0.07745, 3.5),
			Vector3(deg_to_rad(9.5941), 0.0, 0.0),
			M_GROUND,
			&"scene_ground",
			true
	)
	_add_box(
			geometry,
			"WestYardCover",
			Vector3(4.0, 1.2, 0.9),
			Vector3(-9.0, 0.6, 12.5),
			Vector3.ZERO,
			M_TRIM,
			&"scene_surface",
			true
	)
	_add_box(
			geometry,
			"EastYardCover",
			Vector3(4.0, 1.2, 0.9),
			Vector3(9.0, 0.6, 12.5),
			Vector3.ZERO,
			M_TRIM,
			&"scene_surface",
			true
	)
	_add_box(
			geometry,
			"WestGallery",
			Vector3(4.6, 0.5, 8.0),
			Vector3(-6.5, 5.45, -1.0),
			Vector3.ZERO,
			M_GROUND,
			&"scene_ground",
			true
	)
	_add_box(
			geometry,
			"WestGalleryPillarA",
			Vector3(0.6, 5.2, 0.6),
			Vector3(-6.5, 2.6, -3.4),
			Vector3.ZERO,
			M_TRIM,
			&"scene_surface",
			true
	)
	_add_box(
			geometry,
			"WestGalleryPillarB",
			Vector3(0.6, 5.2, 0.6),
			Vector3(-6.5, 2.6, 1.4),
			Vector3.ZERO,
			M_TRIM,
			&"scene_surface",
			true
	)
	_add_box(
			geometry,
			"EastGallery",
			Vector3(4.6, 0.5, 8.0),
			Vector3(6.5, 12.45, -1.0),
			Vector3.ZERO,
			M_GROUND,
			&"scene_ground",
			true
	)
	_add_box(
			geometry,
			"EastGalleryPillarA",
			Vector3(0.6, 12.2, 0.6),
			Vector3(6.5, 6.1, -3.4),
			Vector3.ZERO,
			M_TRIM,
			&"scene_surface",
			true
	)
	_add_box(
			geometry,
			"EastGalleryPillarB",
			Vector3(0.6, 12.2, 0.6),
			Vector3(6.5, 6.1, 1.4),
			Vector3.ZERO,
			M_TRIM,
			&"scene_surface",
			true
	)
	for side in [-1.0, 1.0]:
		_add_box(
				geometry,
				"LiftGuide%dLowerPanel" % int(side),
				Vector3(0.45, 6.0, 10.0),
				Vector3(side * 3.75, 3.0, -2.0),
				Vector3.ZERO,
				M_IRON,
				&"scene_surface",
				true
		)
		_add_box(
				geometry,
				"LiftGuide%dMidPanel" % int(side),
				Vector3(0.45, 5.4, 10.0),
				Vector3(side * 3.75, 10.3, -2.0),
				Vector3.ZERO,
				M_IRON,
				&"scene_surface",
				true
		)
		_add_box(
				geometry,
				"ShaftPillar%d" % int(side),
				Vector3(0.9, 16.0, 1.0),
				Vector3(side * 4.3, 8.0, -7.0),
				Vector3.ZERO,
				M_TRIM,
				&"scene_surface",
				true
		)


func _add_gameplay() -> void:
	var pieces := _node(_level, "SetPieces")
	var lift := AnimatableBody3D.new()
	lift.name = "SiegeLift"
	lift.position = Vector3(0.0, 0.25, -2.0)
	lift.collision_layer = 1
	lift.collision_mask = 0
	lift.sync_to_physics = true
	_attach(pieces, lift)
	var deck_shape := BoxShape3D.new()
	deck_shape.size = Vector3(6.0, 0.5, 8.0)
	var deck_collision := CollisionShape3D.new()
	deck_collision.name = "DeckCollision"
	deck_collision.shape = deck_shape
	_attach(lift, deck_collision)
	_add_mesh(
			lift,
			"Deck",
			Vector3(6.0, 0.5, 8.0),
			Vector3.ZERO,
			Vector3.ZERO,
			M_IRON,
			&"scene_ground"
	)
	for side in [-1.0, 1.0]:
		_add_box(
				lift,
				"DeckRim%d" % int(side),
				Vector3(0.22, 0.6, 8.0),
				Vector3(side * 2.95, 0.2, 0.0),
				Vector3.ZERO,
				M_ROUTE,
				&"scene_surface",
				true
		)
	var boarding := Area3D.new()
	boarding.name = "BoardingArea"
	boarding.position = Vector3(0.0, 1.35, 0.0)
	boarding.collision_layer = 0
	boarding.collision_mask = 2
	boarding.monitorable = false
	_attach(lift, boarding)
	var board_shape := BoxShape3D.new()
	board_shape.size = Vector3(5.4, 2.5, 7.0)
	var board_collision := CollisionShape3D.new()
	board_collision.shape = board_shape
	_attach(boarding, board_collision)
	var port_west := Marker3D.new()
	port_west.name = "PortWestSpawn"
	port_west.position = Vector3(-2.0, 0.25, 0.6)
	_attach(lift, port_west)
	var port_east := Marker3D.new()
	port_east.name = "PortEastSpawn"
	port_east.position = Vector3(2.0, 0.25, 0.6)
	_attach(lift, port_east)

	var clamps := _node(pieces, "ClampFrames")
	for side in [-1.0, 1.0]:
		var clamp_name := "ClampLeft" if side < 0.0 else "ClampRight"
		var clamp_visual := _node(clamps, clamp_name)
		clamp_visual.position = Vector3(side * 2.2, 13.5, -4.3)
		_add_box(
				clamp_visual,
				"ClampBody",
				Vector3(1.2, 2.6, 1.1),
				Vector3(0.0, 1.3, 0.0),
				Vector3.ZERO,
				M_CRIMSON,
				&"scene_surface",
				true
		)
		_add_box(
				clamp_visual,
				"ClampCap",
				Vector3(1.8, 0.35, 1.5),
				Vector3(0.0, 2.7, 0.0),
				Vector3.ZERO,
				M_ROUTE,
				&"scene_surface",
				true
		)

	var bridge := AnimatableBody3D.new()
	bridge.name = "Bridge"
	bridge.position = Vector3(0.0, 13.5, -8.0)
	bridge.rotation.x = PI * 0.5
	bridge.collision_layer = 1
	bridge.collision_mask = 0
	bridge.sync_to_physics = true
	_attach(pieces, bridge)
	var bridge_shape := BoxShape3D.new()
	bridge_shape.size = Vector3(6.0, 0.42, 8.0)
	var bridge_collision := CollisionShape3D.new()
	bridge_collision.position = Vector3(0.0, -0.21, 4.0)
	bridge_collision.shape = bridge_shape
	_attach(bridge, bridge_collision)
	_add_mesh(
			bridge,
			"BridgeDeck",
			Vector3(6.0, 0.42, 8.0),
			Vector3(0.0, -0.21, 4.0),
			Vector3.ZERO,
			M_IRON,
			&"scene_ground"
	)
	for side in [-1, 1]:
		_add_mesh(bridge, "LaneEdge%d" % side, Vector3(0.15, 0.03, 8.0),
				Vector3(side * 2.83, 0.0, 4.0), Vector3.ZERO, M_ROUTE, &"scene_surface")
	var exit_instance := (load(EXIT_SCENE) as PackedScene).instantiate() as Node3D
	exit_instance.name = "ExitElevator"
	exit_instance.position = Vector3(0.0, 13.5, -35.0)
	# The approach comes from the southern rampart (+Z); the shared exit opens along -Z by default.
	exit_instance.rotation.y = PI
	_attach(pieces, exit_instance)

	var switches := _node(_level, "Switches")
	_add_lever(switches, "AnchorLeft", Vector3(-5.0, 0.0, 15.0), "Release the left anchor brake")
	_add_lever(switches, "AnchorRight", Vector3(5.0, 0.0, 15.0), "Release the right anchor brake")
	_add_lever(switches, "ClampLeft", Vector3(-2.2, 13.5, -2.8), "Remove the left clamp")
	_add_lever(switches, "ClampRight", Vector3(2.2, 13.5, -2.8), "Remove the right clamp")

	var lights := _node(_level, "Lights")
	_add_light(
			lights,
			"AnchorLeftLight",
			Vector3(-5.0, 2.2, 15.0),
			Color(1.0, 0.24, 0.1),
			1.1,
			10.0
	)
	_add_light(
			lights,
			"AnchorRightLight",
			Vector3(5.0, 2.2, 15.0),
			Color(1.0, 0.24, 0.1),
			1.1,
			10.0
	)
	_add_light(lights, "LiftGlow", Vector3(0.0, 8.0, -2.0), Color(0.36, 0.58, 1.0), 1.5, 12.0)
	_add_light(lights, "RampartGlow", Vector3(0.0, 15.8, -17.0), Color(1.0, 0.42, 0.15), 1.4, 12.0)


func _add_mission() -> void:
	var mission := (load(MISSION_SCRIPT) as Script).new() as Node
	mission.name = "Mission"
	_attach(_level, mission)


func _add_encounter_layout() -> void:
	_node(_level, "Encounters")
	var markers := _node(_level, "Markers")
	_marker(markers, "YardWestSpawn", Vector3(-9.0, 0.0, 18.0), 0.0)
	_marker(markers, "YardEastSpawn", Vector3(9.0, 0.0, 18.0), 0.0)
	_marker(markers, "YardSpitterSpawn", Vector3(0.0, 0.0, 12.0), 0.0)
	_marker(markers, "WestGallerySpawn", Vector3(-6.5, 5.7, -1.0), 0.0)
	_marker(markers, "EastGallerySpawn", Vector3(6.5, 12.7, -1.0), 0.0)
	var cues := _node(_level, "Cues")
	_add_cue(cues, "YardWestCue", Vector3(-9.0, 1.6, 18.0))
	_add_cue(cues, "YardEastCue", Vector3(9.0, 1.6, 18.0))
	_add_cue(cues, "AscentWestCue", Vector3(-6.5, 4.4, -1.0))
	_add_cue(cues, "AscentEastCue", Vector3(6.5, 9.4, -1.0))
	var lift := _level.get_node("SetPieces/SiegeLift") as Node3D
	_add_cue(lift, "LiftEastCue", Vector3(2.0, 1.35, 0.6))


func _add_cue(parent: Node, node_name: String, at: Vector3) -> Node3D:
	var cue := _node(parent, node_name)
	cue.position = at
	cue.visible = false
	var beacon := MeshInstance3D.new()
	beacon.name = "Beacon"
	var mesh := SphereMesh.new()
	mesh.radius = 0.28
	mesh.height = 0.56
	mesh.radial_segments = 10
	mesh.rings = 6
	beacon.mesh = mesh
	beacon.material_override = load(M_CRIMSON) as Material
	_attach(cue, beacon)
	var light := OmniLight3D.new()
	light.name = "Light"
	light.light_color = Color(1.0, 0.2, 0.08)
	light.light_energy = 0.0
	light.omni_range = 8.0
	light.distance_fade_enabled = true
	light.distance_fade_begin = 10.0
	light.distance_fade_length = 4.0
	_attach(cue, light)
	return cue


func _add_load_stager() -> void:
	var stager := Node.new()
	stager.name = "LoadStager"
	stager.set_script(load(LOAD_STAGER))
	var stages: Array[NodePath] = [
		NodePath("SetPieces/ClampFrames/ClampLeft/ClampBody"),
		NodePath("SetPieces/ClampFrames/ClampRight/ClampBody"),
		NodePath("SetPieces/Bridge"),
		NodePath("SetPieces/ExitElevator"),
		NodePath("Switches/ClampLeft"),
		NodePath("Switches/ClampRight"),
		NodePath("Generated/Navigation/Geometry/WestYardCover"),
		NodePath("Generated/Navigation/Geometry/EastYardCover"),
		NodePath("Generated/Navigation/Geometry/WestGallery"),
		NodePath("Generated/Navigation/Geometry/WestGalleryPillarA"),
		NodePath("Generated/Navigation/Geometry/WestGalleryPillarB"),
		NodePath("Generated/Navigation/Geometry/EastGallery"),
		NodePath("Generated/Navigation/Geometry/EastGalleryPillarA"),
		NodePath("Generated/Navigation/Geometry/EastGalleryPillarB"),
		NodePath("Generated/Navigation/Geometry/LiftGuide-1LowerPanel"),
		NodePath("Generated/Navigation/Geometry/LiftGuide-1MidPanel"),
		NodePath("Generated/Navigation/Geometry/ShaftPillar-1"),
		NodePath("Generated/Navigation/Geometry/LiftGuide1LowerPanel"),
		NodePath("Generated/Navigation/Geometry/LiftGuide1MidPanel"),
		NodePath("Generated/Navigation/Geometry/ShaftPillar1"),
	]
	stager.set(&"stages", stages)
	_attach(_level, stager)


func _add_lever(parent: Node, node_name: String, at: Vector3, default_prompt: String) -> void:
	var lever := (load(LEVER_SCENE) as PackedScene).instantiate() as Node3D
	lever.name = node_name
	lever.position = at
	lever.set(&"prompt_key", "d55.m8.prompt.%s" % node_name.to_snake_case())
	lever.set(&"prompt_default", default_prompt)
	lever.set(&"locked_prompt_key", "d55.m8.prompt.locked")
	lever.set(&"locked_prompt_default", "Reach the marked position first")
	_attach(parent, lever)


func _add_box(
		parent: Node,
		node_name: String,
		size: Vector3,
		at: Vector3,
		angles: Vector3,
		material_path: String,
		surface_group: StringName,
		collide: bool
) -> MeshInstance3D:
	var mesh_instance := _add_mesh(
			parent,
			node_name,
			size,
			at,
			angles,
			material_path,
			surface_group
	)
	if collide:
		var body := StaticBody3D.new()
		body.name = "Collision"
		body.collision_layer = 1
		body.collision_mask = 0
		_attach(mesh_instance, body)
		var shape := BoxShape3D.new()
		shape.size = size
		var collision := CollisionShape3D.new()
		collision.name = "Shape"
		collision.shape = shape
		_attach(body, collision)
	return mesh_instance


func _add_mesh(
		parent: Node,
		node_name: String,
		size: Vector3,
		at: Vector3,
		angles: Vector3,
		material_path: String,
		surface_group: StringName
) -> MeshInstance3D:
	var mesh_instance := MeshInstance3D.new()
	mesh_instance.name = node_name
	var box := BoxMesh.new()
	box.size = size
	mesh_instance.mesh = box
	mesh_instance.material_override = load(material_path) as Material
	mesh_instance.position = at
	mesh_instance.rotation = angles
	if surface_group != &"":
		mesh_instance.add_to_group(surface_group, true)
	_attach(parent, mesh_instance)
	return mesh_instance


func _add_light(
		parent: Node,
		node_name: String,
		at: Vector3,
		color: Color,
		energy: float,
		radius: float
) -> void:
	var light := OmniLight3D.new()
	light.name = node_name
	light.position = at
	light.light_color = color
	light.light_energy = energy
	light.omni_range = radius
	light.distance_fade_enabled = true
	light.distance_fade_begin = 12.0
	light.distance_fade_length = 4.0
	_attach(parent, light)


func _marker(parent: Node, node_name: String, at: Vector3, yaw: float) -> Marker3D:
	var marker := Marker3D.new()
	marker.name = node_name
	marker.position = at
	marker.rotation.y = yaw
	_attach(parent, marker)
	return marker


func _node(parent: Node, node_name: String) -> Node3D:
	var child := Node3D.new()
	child.name = node_name
	_attach(parent, child)
	return child


func _attach(parent: Node, child: Node) -> void:
	parent.add_child(child)
	child.owner = _level


func _finish(ok: bool, message: String) -> void:
	var output := OS.get_environment("CHECK_OUT")
	if not output.is_empty():
		var file := FileAccess.open(output.path_join("result.json"), FileAccess.WRITE)
		file.store_string(JSON.stringify({ "ok": ok, "message": message }))
		file.close()
	print("D55_M8_BUILD_RESULT ok=%s %s" % [ok, message])
	quit()
