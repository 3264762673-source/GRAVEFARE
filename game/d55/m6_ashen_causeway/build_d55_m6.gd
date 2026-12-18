extends SceneTree
## Build the editable D55-M6 static level scene. Layout measurements are metres.

const SCENE := "res://game/d55/m6_ashen_causeway/D55AshenCauseway.tscn"
const LEVEL_SCRIPT := "res://game/level/level.gd"
const MISSION_SCRIPT := "res://game/d55/m6_ashen_causeway/causeway_mission.gd"
const RELAY_SCRIPT := "res://game/d55/m6_ashen_causeway/causeway_relay.gd"
const THEME := "res://game/d54/m5_dawn/d54m5_theme.tres"
const MAT_FLAG := "res://assets/v2_hall/materials/v2_wet_flagstone.tres"
const MAT_DAIS := "res://assets/v2_hall/materials/v2_dais_stone.tres"
const MAT_WALL := "res://assets/v2_hall/materials/v2_ashlar_wall.tres"
const MAT_IRON := "res://assets/v2_hall/materials/v2_iron.tres"
const MAT_SAND := "res://assets/v2_bastion/materials/v2b_sandbag.tres"
const MAT_ASH := "res://assets/v2_bastion/materials/v2b_ash_ground.tres"
const MAT_SKY := "res://game/d54/m5_dawn/materials/d54m5_dawn_sky.tres"

var _level: Node3D


func _initialize() -> void:
	_build.call_deferred()


func _build() -> void:
	_level = (load(LEVEL_SCRIPT) as Script).new() as Node3D
	_level.name = "D55AshenCauseway"
	_level.set(&"level_id", &"d55_ashen_causeway")
	_level.set(&"chapter", 4)
	_level.set(&"display_name", "灰烬堤道")
	_level.set(&"par_time", 420.0)
	_level.set(&"next_level_path", "")
	_level.set(&"chapter_theme", load(THEME))

	_add_environment()
	_build_layout()
	_build_towers_and_gates()
	_build_interactions()
	var combat_scene := load("res://game/d55/m6_ashen_causeway/CausewayCombat.tscn") as PackedScene
	var combat := combat_scene.instantiate()
	_level.add_child(combat)
	combat.owner = _level
	if not _build_markers():
		_release_level()
		quit(1)
		return

	var packed := PackedScene.new()
	var pack_error := packed.pack(_level)
	if pack_error != OK:
		push_error("D55_M6_BUILD_RESULT pack_error=%d" % pack_error)
		_record_result(false, {"pack_error": pack_error})
		_release_level()
		quit(1)
		return
	var save_error := ResourceSaver.save(packed, SCENE)
	if save_error != OK:
		push_error("D55_M6_BUILD_RESULT save_error=%d" % save_error)
		_record_result(false, {"save_error": save_error})
		packed = null
		_release_level()
		quit(1)
		return
	print("D55_M6_BUILD_RESULT ok=true scene=%s" % SCENE)
	_record_result(true, {"scene": SCENE})
	packed = null
	_release_level()
	quit()


func _record_result(ok: bool, data: Dictionary) -> void:
	var out_dir: String = OS.get_environment("CHECK_OUT")
	if out_dir.is_empty():
		return
	DirAccess.make_dir_recursive_absolute(out_dir)
	var result_file := FileAccess.open(out_dir.path_join("result.json"), FileAccess.WRITE)
	if result_file == null:
		push_error("D55_M6_BUILD_RESULT could_not_write_check_result")
		return
	result_file.store_string(JSON.stringify({"ok": ok, "data": data}))
	result_file.close()


func _release_level() -> void:
	if is_instance_valid(_level):
		_level.free()
	_level = null


func _add_environment() -> void:
	var world := WorldEnvironment.new()
	world.name = "WorldEnvironment"
	var sky := Sky.new()
	sky.sky_material = load(MAT_SKY) as Material
	var environment := Environment.new()
	environment.background_mode = Environment.BG_SKY
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.46, 0.43, 0.42)
	environment.ambient_light_energy = 0.6
	environment.reflected_light_source = Environment.REFLECTION_SOURCE_BG
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	environment.glow_enabled = true
	environment.glow_intensity = 0.35
	environment.fog_enabled = true
	environment.fog_light_color = Color(0.58, 0.47, 0.42)
	environment.fog_density = 0.003
	world.environment = environment
	_level.add_child(world)
	world.owner = _level

	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.rotation_degrees = Vector3(-42.0, -28.0, 0.0)
	sun.light_color = Color(1.0, 0.73, 0.54)
	sun.light_energy = 1.15
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_max_distance = 90.0
	_level.add_child(sun)
	sun.owner = _level


func _build_layout() -> void:
	var geometry := Node3D.new()
	geometry.name = "Geometry"
	_level.add_child(geometry)
	geometry.owner = _level

	# Broken overlook, with enough width to choose either route before combat.
	_box(geometry, "Overlook", Vector3(0.0, -0.25, 14.0), Vector3(26.0, 0.5, 16.0), MAT_DAIS, &"scene_ground")
	# Elevated west catwalk: two broad ramps meet the 3 m deck without a jump.
	_ramp(geometry, "HighRampUp", Vector3(-7.0, 1.285, 6.0), Vector3(4.2, 0.45, 10.0), deg_to_rad(17.45))
	_box(geometry, "HighCatwalk", Vector3(-7.0, 2.75, -6.5), Vector3(4.2, 0.5, 15.0), MAT_FLAG, &"scene_ground")
	_ramp(geometry, "HighRampDown", Vector3(-7.0, 1.285, -19.0), Vector3(4.2, 0.45, 10.0), deg_to_rad(-17.45))
	for z in [-2.0, -8.0]:
		_box(geometry, "CatwalkCoverL_%d" % int(z), Vector3(-8.65, 3.5, z), Vector3(0.65, 1.5, 2.3), MAT_SAND, &"scene_surface")
		_box(geometry, "CatwalkCoverR_%d" % int(z), Vector3(-5.35, 3.5, z - 2.0), Vector3(0.65, 1.5, 2.3), MAT_SAND, &"scene_surface")
	_box(geometry, "CatwalkRailL", Vector3(-9.25, 3.5, -6.0), Vector3(0.25, 1.0, 15.0), MAT_WALL, &"scene_surface")
	_box(geometry, "CatwalkRailR", Vector3(-4.75, 3.5, -6.0), Vector3(0.25, 1.0, 15.0), MAT_WALL, &"scene_surface")

	# Lower trench: 4.4 m clear width, with wider pockets at bends.
	_box(geometry, "TrenchFloor", Vector3(4.0, -1.25, -4.0), Vector3(4.4, 0.5, 24.0), MAT_ASH, &"scene_ground")
	_box(geometry, "TrenchPocketA", Vector3(4.0, -1.25, 2.0), Vector3(7.0, 0.5, 5.0), MAT_ASH, &"scene_ground")
	_box(geometry, "TrenchPocketB", Vector3(4.0, -1.25, -8.0), Vector3(7.0, 0.5, 5.0), MAT_ASH, &"scene_ground")
	for x in [1.65, 6.35]:
		_box(geometry, "TrenchWall_%d" % int(x), Vector3(x, 0.0, -4.0), Vector3(0.55, 2.5, 24.0), MAT_WALL, &"scene_surface")
	_ramp(geometry, "TrenchRampUp", Vector3(4.0, -0.74, -17.0), Vector3(4.4, 0.45, 3.0), deg_to_rad(26.565))

	# Both branches land on the same relay terrace.
	_box(geometry, "RelayTerrace", Vector3(0.0, -0.25, -23.0), Vector3(25.0, 0.5, 10.0), MAT_DAIS, &"scene_ground")
	# First gate opens onto a roofed service passage, then a distinct open firing yard.
	_box(geometry, "ServiceFloor", Vector3(0.0, -0.25, -37.0), Vector3(8.0, 0.5, 20.0), MAT_FLAG, &"scene_ground")
	_box(geometry, "ServiceWallL", Vector3(-4.5, 2.0, -37.0), Vector3(0.5, 4.0, 20.0), MAT_WALL, &"scene_surface")
	_box(geometry, "ServiceWallR", Vector3(4.5, 2.0, -37.0), Vector3(0.5, 4.0, 20.0), MAT_WALL, &"scene_surface")
	_box(geometry, "ServiceRoof", Vector3(0.0, 4.25, -37.0), Vector3(9.0, 0.5, 20.0), MAT_WALL, &"scene_surface")
	_box(geometry, "YardFloor", Vector3(0.0, -0.25, -55.0), Vector3(30.0, 0.5, 18.0), MAT_FLAG, &"scene_ground")
	# Perpendicular cover leaves left/right firing lanes open.
	_box(geometry, "YardCoverWest", Vector3(-8.5, 0.8, -51.0), Vector3(10.0, 1.6, 0.8), MAT_SAND, &"scene_surface")
	_box(geometry, "YardCoverEast", Vector3(8.5, 0.8, -57.0), Vector3(10.0, 1.6, 0.8), MAT_SAND, &"scene_surface")
	_box(geometry, "YardCoverNorth", Vector3(0.0, 0.8, -60.0), Vector3(7.0, 1.6, 0.8), MAT_SAND, &"scene_surface")

	# The second breach loops around central cover rather than returning through the trench.
	_box(geometry, "TowerBApproach", Vector3(0.0, -0.25, -69.0), Vector3(24.0, 0.5, 12.0), MAT_DAIS, &"scene_ground")
	_box(geometry, "BApproachCover", Vector3(0.0, 0.9, -68.0), Vector3(4.0, 1.8, 3.0), MAT_SAND, &"scene_surface")
	_box(geometry, "ExitFloor", Vector3(0.0, -0.25, -83.0), Vector3(9.0, 0.5, 18.0), MAT_FLAG, &"scene_ground")

	# Ash embankments frame the playable causeway and keep the route legible.
	for x in [-22.0, 22.0]:
		_box(geometry, "Rampart_%d" % int(x), Vector3(x, 4.0, -34.0), Vector3(1.2, 8.0, 112.0), MAT_WALL, &"scene_surface")
	for z in [-31.0, -43.0]:
		for x in [-3.5, 3.5]:
			_box(
				geometry,
				"PassageButtress_%d_%d" % [int(z), int(x)],
				Vector3(x, 2.3, z),
				Vector3(1.4, 4.6, 0.5),
				MAT_WALL,
				&"scene_surface"
			)

	_add_guide_light(geometry, "GuideA", Vector3(-7.0, 3.4, -8.0))
	_add_guide_light(geometry, "GuideTrench", Vector3(4.0, 0.0, -9.0))
	_add_guide_light(geometry, "GuidePassage", Vector3(0.0, 3.2, -38.0))
	_add_guide_light(geometry, "GuideYard", Vector3(0.0, 2.0, -56.0))


func _build_towers_and_gates() -> void:
	var towers := Node3D.new()
	towers.name = "Towers"
	_level.add_child(towers)
	towers.owner = _level
	_build_tower(towers, "TowerA", Vector3(0.0, 0.0, -22.5))
	_build_tower(towers, "TowerB", Vector3(0.0, 0.0, -69.0))
	_add_gate("GateA", -29.0)
	_add_gate("GateB", -77.0)


func _build_tower(parent: Node3D, tower_name: String, position: Vector3) -> void:
	var tower := Node3D.new()
	tower.name = tower_name
	tower.position = position
	parent.add_child(tower)
	tower.owner = _level
	for x in [-1.4, 1.4]:
		for z in [-1.4, 1.4]:
			_box(tower, "Pillar_%s_%s" % [str(x), str(z)], Vector3(x, 3.0, z), Vector3(0.7, 6.0, 0.7), MAT_WALL, &"scene_surface")
	_box(tower, "Crown", Vector3(0.0, 6.1, 0.0), Vector3(3.8, 0.8, 3.8), MAT_IRON, &"scene_surface")
	var beacon := MeshInstance3D.new()
	beacon.name = "Beacon"
	var beam := CylinderMesh.new()
	beam.top_radius = 0.12
	beam.bottom_radius = 0.12
	beam.height = 7.0
	beacon.mesh = beam
	beacon.position = Vector3(0.0, 9.6, 0.0)
	var beam_material := StandardMaterial3D.new()
	beam_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	beam_material.albedo_color = Color(1.0, 0.55, 0.2)
	beam_material.emission_enabled = true
	beam_material.emission = Color(1.0, 0.35, 0.08)
	beam_material.emission_energy_multiplier = 2.5
	beacon.material_override = beam_material
	beacon.add_to_group(&"scene_surface_exempt", true)
	tower.add_child(beacon)
	beacon.owner = _level


func _add_gate(gate_name: String, z: float) -> void:
	var gates := _level.get_node_or_null("Gates") as Node3D
	if gates == null:
		gates = Node3D.new()
		gates.name = "Gates"
		_level.add_child(gates)
		gates.owner = _level
	var gate := Node3D.new()
	gate.name = gate_name
	gate.position.z = z
	gates.add_child(gate)
	gate.owner = _level
	_box(gate, "Barrier", Vector3(0.0, 1.5, 0.0), Vector3(7.4, 3.0, 0.7), MAT_IRON, &"scene_surface")
	var barrier := gate.get_node("Barrier") as StaticBody3D
	(barrier.get_node("Mesh") as MeshInstance3D).name = "Mesh"
	(barrier.get_node("Collision") as CollisionShape3D).name = "Collision"


func _build_interactions() -> void:
	var interact := Node3D.new()
	interact.name = "Interact"
	_level.add_child(interact)
	interact.owner = _level
	_add_relay(interact, "TowerARelay", Vector3(0.0, 0.0, -24.0), "d55.m6.prompt.tower_a", "关闭第一座塔的中继")
	_add_relay(interact, "TowerBRelay", Vector3(0.0, 0.0, -70.0), "d55.m6.prompt.tower_b", "Shut down the second relay")

	var exit := Node3D.new()
	exit.name = "Exit"
	exit.position.z = -88.0
	_level.add_child(exit)
	exit.owner = _level
	_box(exit, "ExitPostL", Vector3(-3.5, 2.0, 0.0), Vector3(0.6, 4.0, 0.7), MAT_WALL, &"scene_surface")
	_box(exit, "ExitPostR", Vector3(3.5, 2.0, 0.0), Vector3(0.6, 4.0, 0.7), MAT_WALL, &"scene_surface")
	_box(exit, "ExitLintel", Vector3(0.0, 4.0, 0.0), Vector3(7.6, 0.7, 0.8), MAT_IRON, &"scene_surface")
	var trigger := Area3D.new()
	trigger.name = "Trigger"
	trigger.position = Vector3(0.0, 1.0, 0.0)
	trigger.collision_layer = 0
	trigger.collision_mask = 2
	exit.add_child(trigger)
	trigger.owner = _level
	var shape := CollisionShape3D.new()
	shape.name = "Collision"
	var box := BoxShape3D.new()
	box.size = Vector3(6.0, 2.4, 2.0)
	shape.shape = box
	trigger.add_child(shape)
	shape.owner = _level


func _add_relay(parent: Node3D, node_name: String, position: Vector3, key: String, prompt: String) -> void:
	var relay := StaticBody3D.new()
	relay.name = node_name
	relay.position = position
	relay.set_script(load(RELAY_SCRIPT))
	relay.set(&"prompt_key", key)
	relay.set(&"prompt_default", prompt)
	parent.add_child(relay)
	relay.owner = _level
	var collision := CollisionShape3D.new()
	collision.name = "Collision"
	var shape := BoxShape3D.new()
	shape.size = Vector3(0.9, 1.6, 0.9)
	collision.shape = shape
	collision.position.y = 0.8
	relay.add_child(collision)
	collision.owner = _level
	var visual := Node3D.new()
	visual.name = "Visual"
	relay.add_child(visual)
	visual.owner = _level
	_box(visual, "Pedestal", Vector3(0.0, 0.55, 0.0), Vector3(1.1, 1.1, 1.1), MAT_IRON, &"scene_surface")
	var beam := MeshInstance3D.new()
	beam.name = "Beam"
	var cylinder := CylinderMesh.new()
	cylinder.top_radius = 0.14
	cylinder.bottom_radius = 0.14
	cylinder.height = 8.0
	beam.mesh = cylinder
	beam.position.y = 6.0
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = Color(1.0, 0.55, 0.2)
	material.emission_enabled = true
	material.emission = Color(1.0, 0.35, 0.08)
	material.emission_energy_multiplier = 2.5
	beam.material_override = material
	beam.add_to_group(&"scene_surface_exempt", true)
	visual.add_child(beam)
	beam.owner = _level
	var light := SpotLight3D.new()
	light.name = "Light"
	light.position.y = 10.0
	light.rotation.x = -PI * 0.5
	light.light_color = Color(1.0, 0.52, 0.22)
	light.light_energy = 2.0
	light.spot_range = 22.0
	light.spot_angle = 24.0
	light.distance_fade_enabled = true
	light.distance_fade_begin = 24.0
	light.distance_fade_length = 6.0
	visual.add_child(light)
	light.owner = _level


func _build_markers() -> bool:
	var mission_script := load(MISSION_SCRIPT) as Script
	if mission_script == null:
		push_error("D55_M6_BUILD_RESULT mission_script_load_failed=%s" % MISSION_SCRIPT)
		_record_result(false, {"script_load_failed": MISSION_SCRIPT})
		return false
	var generated := Node3D.new()
	generated.name = "Generated"
	_level.add_child(generated)
	generated.owner = _level
	var anchors := Node3D.new()
	anchors.name = "Anchors"
	generated.add_child(anchors)
	anchors.owner = _level
	_marker(anchors, "PlayerSpawn", Vector3(0.0, 0.2, 14.0), 0.0)
	_marker(anchors, "ExitMarker", Vector3(0.0, 0.0, -88.0), 0.0)
	var checkpoints := Node3D.new()
	checkpoints.name = "Checkpoints"
	_level.add_child(checkpoints)
	checkpoints.owner = _level
	_marker(checkpoints, "CheckpointA", Vector3(0.0, 0.2, -25.8), PI)
	_marker(checkpoints, "CheckpointB", Vector3(0.0, 0.2, -72.0), PI)
	var mission := Node.new()
	mission.name = "Mission"
	mission.set_script(mission_script)
	_level.add_child(mission)
	mission.owner = _level
	return true


func _marker(parent: Node3D, node_name: String, position: Vector3, yaw: float) -> Marker3D:
	var marker := Marker3D.new()
	marker.name = node_name
	marker.position = position
	marker.rotation.y = yaw
	parent.add_child(marker)
	marker.owner = _level
	return marker


func _add_guide_light(parent: Node3D, node_name: String, position: Vector3) -> void:
	var light := OmniLight3D.new()
	light.name = node_name
	light.position = position
	light.light_color = Color(1.0, 0.52, 0.2)
	light.light_energy = 0.65
	light.omni_range = 7.0
	light.distance_fade_enabled = true
	light.distance_fade_begin = 18.0
	light.distance_fade_length = 5.0
	parent.add_child(light)
	light.owner = _level


func _ramp(parent: Node3D, node_name: String, position: Vector3, size: Vector3, angle: float) -> void:
	_box(parent, node_name, position, size, MAT_FLAG, &"scene_ground", angle)


func _box(
	parent: Node3D,
	node_name: String,
	position: Vector3,
	size: Vector3,
	material_path: String,
	group: StringName,
	rotation_x: float = 0.0
) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = node_name
	body.position = position
	body.rotation.x = rotation_x
	parent.add_child(body)
	body.owner = _level
	var mesh_instance := MeshInstance3D.new()
	mesh_instance.name = "Mesh"
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh_instance.mesh = mesh
	mesh_instance.material_override = load(material_path) as Material
	mesh_instance.add_to_group(group, true)
	mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	body.add_child(mesh_instance)
	mesh_instance.owner = _level
	var collision := CollisionShape3D.new()
	collision.name = "Collision"
	var shape := BoxShape3D.new()
	shape.size = size
	collision.shape = shape
	body.add_child(collision)
	collision.owner = _level
	return body
