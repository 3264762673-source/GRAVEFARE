extends SceneTree
## Builds the editable D55-M7 scene from saved Godot geometry.
## Run: engine-cli check run --project <worktree> --script <worktree>/game/d55/m7_silent_arsenal/build_d55_m7.gd --headless

const SCENE_PATH: String = "res://game/d55/m7_silent_arsenal/D55SilentArsenal.tscn"
const LEVEL_SCRIPT: String = "res://game/level/level.gd"
const MISSION_SCRIPT: String = "res://game/d55/m7_silent_arsenal/m7_mission.gd"
const INTERACTABLE_SCRIPT: String = "res://game/d55/m7_silent_arsenal/m7_interactable.gd"
const GATE_SCRIPT: String = "res://game/d55/m7_silent_arsenal/m7_gate.gd"
const EXIT_SCRIPT: String = "res://game/d55/m7_silent_arsenal/m7_exit.gd"
const LOAD_STAGER_SCRIPT: String = "res://game/v2/bastion/load_stager.gd"
const THEME_PATH: String = "res://game/v2/reliquary/v2r_theme.tres"
const FLOOR_MATERIAL: String = "res://assets/v2_hall/materials/v2_wet_flagstone.tres"
const WALL_MATERIAL: String = "res://assets/v2_hall/materials/v2_ashlar_wall.tres"
const IRON_MATERIAL: String = "res://assets/v2_hall/materials/v2_iron.tres"
const TRIM_MATERIAL: String = "res://assets/v2_hall/materials/v2_iron_crimson.tres"
const DBS_PICKUP: String = "res://game/level/WeaponPickupDbs.tscn"
const AMMO12_PICKUP: String = "res://game/level/PickupAmmo12.tscn"

var _level: Node3D
var _counts: Dictionary = { "boxes": 0, "lights": 0 }


func _initialize() -> void:
	_build.call_deferred()


func _build() -> void:
	_level = (load(LEVEL_SCRIPT) as Script).new() as Node3D
	_level.name = "D55SilentArsenal"
	_level.set(&"level_id", &"d55_silent_arsenal")
	_level.set(&"chapter", 4)
	_level.set(&"display_name", "静默兵工库")
	_level.set(&"par_time", 480.0)
	_level.set(&"chapter_theme", load(THEME_PATH))
	root.add_child(_level)
	_add_environment()
	var generated: Node3D = _node(_level, "Generated")
	var nav: NavigationRegion3D = NavigationRegion3D.new()
	nav.name = "Navigation"
	_add(generated, nav)
	var anchors: Node3D = _node(generated, "Anchors")
	var spawn: Marker3D = _marker(anchors, "PlayerSpawn", Vector3(0, 0, 5.4))
	spawn.rotation.y = 0.0
	spawn.add_to_group(&"player_spawn", true)
	var structure: Node3D = _node(nav, "Structure")
	_build_structure(structure)
	_bake(nav)
	_build_landmarks()
	_build_doors()
	_build_interactables()
	_build_utility_nodes()
	_build_pickups()
	_build_lights()
	_place_load_stager()
	var mission: Node = Node.new()
	mission.name = "Mission"
	mission.set_script(load(MISSION_SCRIPT))
	_add(_level, mission)
	var navigation_polygons: int = (nav.navigation_mesh as NavigationMesh).get_polygon_count()
	var packed: PackedScene = PackedScene.new()
	var pack_error: Error = packed.pack(_level)
	root.remove_child(_level)
	_level.free()
	if pack_error != OK:
		_finish(false, { "error": "PackedScene.pack failed: %s" % error_string(pack_error) })
		return
	var save_error: Error = ResourceSaver.save(packed, SCENE_PATH)
	_finish(
			save_error == OK,
			{
				"scene": SCENE_PATH,
				"boxes": _counts["boxes"],
				"lights": _counts["lights"],
				"navigation_polygons": navigation_polygons,
			}
	)


func _build_structure(parent: Node3D) -> void:
	_box(
			parent,
			"ArsenalFloor",
			Vector3(52, 0.4, 36),
			Vector3(0, -0.2, -2.5),
			FLOOR_MATERIAL,
			&"scene_ground"
	)
	_box(
			parent,
			"ArsenalCeiling",
			Vector3(52, 0.5, 36),
			Vector3(0, 7.7, -2.5),
			WALL_MATERIAL,
			&"scene_surface"
	)
	_box(
			parent,
			"OuterWest",
			Vector3(0.6, 8, 36),
			Vector3(-26, 3.6, -2.5),
			WALL_MATERIAL,
			&"scene_surface"
	)
	_box(
			parent,
			"OuterEast",
			Vector3(0.6, 8, 36),
			Vector3(26, 3.6, -2.5),
			WALL_MATERIAL,
			&"scene_surface"
	)
	_box(
			parent,
			"OuterNorth",
			Vector3(52, 8, 0.6),
			Vector3(0, 3.6, -20.5),
			WALL_MATERIAL,
			&"scene_surface"
	)
	_box(
			parent,
			"OuterSouth",
			Vector3(52, 8, 0.6),
			Vector3(0, 3.6, 15.5),
			WALL_MATERIAL,
			&"scene_surface"
	)
	# Hub perimeter; the left/right apertures are the two wing entrances and return loops.
	_wall_x_segments(parent, "HubWest", -10.0, -8.0, 8.0, [-2.0, 2.0, 4.8, 8.0])
	_wall_x_segments(parent, "HubEast", 10.0, -8.0, 8.0, [-2.0, 2.0, 4.8, 8.0])
	_wall_z(parent, "HubNorthWest", -8.0, -10.0, -3.0)
	_wall_z(parent, "HubNorthEast", -8.0, 3.0, 10.0)
	_box(
			parent,
			"HubSouth",
			Vector3(20, 7.2, 0.6),
			Vector3(0, 3.6, 8.0),
			WALL_MATERIAL,
			&"scene_surface"
	)
	# West wing divider and pressure pocket.
	_box(
			parent,
			"PowerOuterNorth",
			Vector3(16, 7.2, 0.6),
			Vector3(-18, 3.6, -8.0),
			WALL_MATERIAL,
			&"scene_surface"
	)
	_box(
			parent,
			"PowerOuterSouth",
			Vector3(16, 7.2, 0.6),
			Vector3(-18, 3.6, 8.0),
			WALL_MATERIAL,
			&"scene_surface"
	)
	_wall_x_segments(parent, "PowerBulkhead", -16.0, -8.0, 8.0, [-2.0, 2.0, 4.8, 8.0])
	# East wing mirrors the service run; its inner pocket is the key room.
	_box(
			parent,
			"KeyOuterNorth",
			Vector3(16, 7.2, 0.6),
			Vector3(18, 3.6, -8.0),
			WALL_MATERIAL,
			&"scene_surface"
	)
	_box(
			parent,
			"KeyOuterSouth",
			Vector3(16, 7.2, 0.6),
			Vector3(18, 3.6, 8.0),
			WALL_MATERIAL,
			&"scene_surface"
	)
	_wall_x_segments(parent, "KeyBulkhead", 16.0, -8.0, 8.0, [-2.0, 2.0, 4.8, 8.0])
	# Central exit channel and blast-door frame.
	_box(
			parent,
			"ExitHallWest",
			Vector3(0.6, 7.2, 12),
			Vector3(-3.3, 3.6, -14.0),
			WALL_MATERIAL,
			&"scene_surface"
	)
	_box(
			parent,
			"ExitHallEast",
			Vector3(0.6, 7.2, 12),
			Vector3(3.3, 3.6, -14.0),
			WALL_MATERIAL,
			&"scene_surface"
	)
	_box(
			parent,
			"DoorFrameLeft",
			Vector3(0.7, 6.8, 1.0),
			Vector3(-3.35, 3.4, -8.0),
			TRIM_MATERIAL,
			&"scene_surface"
	)
	_box(
			parent,
			"DoorFrameRight",
			Vector3(0.7, 6.8, 1.0),
			Vector3(3.35, 3.4, -8.0),
			TRIM_MATERIAL,
			&"scene_surface"
	)
	_box(
			parent,
			"DoorFrameLintel",
			Vector3(6.0, 0.7, 1.0),
			Vector3(0, 6.65, -8.0),
			TRIM_MATERIAL,
			&"scene_surface"
	)
	# Modular structural ribs make the wing mouths and cross-return gate easy to read.
	for side in [-1.0, 1.0]:
		var x: float = side * 10.0
		for z in [-2.0, 2.0, 4.8, 8.0]:
			_box(
					parent,
					"WingRib_%s_%s" % [str(side), str(z)],
					Vector3(0.5, 6.6, 0.5),
					Vector3(x, 3.3, z),
					TRIM_MATERIAL,
					&"scene_surface"
			)
	# A short cross-cover pocket breaks the long view without blocking either wing loop.
	_box(
			parent,
			"PowerCover",
			Vector3(1.0, 1.4, 3.2),
			Vector3(-20.0, 0.7, 1.8),
			IRON_MATERIAL,
			&"scene_surface"
	)
	_box(
			parent,
			"KeyCover",
			Vector3(1.0, 1.4, 3.2),
			Vector3(20.0, 0.7, 1.8),
			IRON_MATERIAL,
			&"scene_surface"
	)
	# Optional side alcove is recessed into the hub wall, clear of both wing and exit routes.
	_box(
			parent,
			"SecretAlcoveWest",
			Vector3(0.6, 4.2, 4.6),
			Vector3(-9.2, 2.1, -5.4),
			WALL_MATERIAL,
			&"scene_surface"
	)
	_box(
			parent,
			"SecretAlcoveNorth",
			Vector3(3.1, 4.2, 0.6),
			Vector3(-7.65, 2.1, -7.7),
			WALL_MATERIAL,
			&"scene_surface"
	)
	_box(
			parent,
			"SecretAlcoveSouth",
			Vector3(3.1, 4.2, 0.6),
			Vector3(-7.65, 2.1, -3.1),
			WALL_MATERIAL,
			&"scene_surface"
	)


func _wall_x_segments(
		parent: Node3D,
		base: String,
		x: float,
		low_z: float,
		high_z: float,
		openings: Array
) -> void:
	var sorted_openings: Array = openings.duplicate()
	sorted_openings.sort()
	var cursor: float = low_z
	var segment: int = 0
	for i in range(0, sorted_openings.size(), 2):
		var open_low: float = float(sorted_openings[i])
		var open_high: float = float(sorted_openings[i + 1])
		if open_low > cursor:
			var length: float = open_low - cursor
			_box(
					parent,
					"%s_%d" % [base, segment],
					Vector3(0.6, 7.2, length),
					Vector3(x, 3.6, (cursor + open_low) * 0.5),
					WALL_MATERIAL,
					&"scene_surface"
			)
			segment += 1
		cursor = open_high
	if cursor < high_z:
		_box(
				parent,
				"%s_%d" % [base, segment],
				Vector3(0.6, 7.2, high_z - cursor),
				Vector3(x, 3.6, (cursor + high_z) * 0.5),
				WALL_MATERIAL,
				&"scene_surface"
		)


func _wall_z(parent: Node3D, base: String, z: float, low_x: float, high_x: float) -> void:
	_box(
			parent,
			base,
			Vector3(high_x - low_x, 7.2, 0.6),
			Vector3((low_x + high_x) * 0.5, 3.6, z),
			WALL_MATERIAL,
			&"scene_surface"
	)


func _build_landmarks() -> void:
	var landmarks: Node3D = _node(_level, "Landmarks")
	_box(
			landmarks,
			"CentralDoorHeader",
			Vector3(5.0, 0.35, 0.25),
			Vector3(0, 6.9, -7.25),
			TRIM_MATERIAL,
			&""
	)
	_box(
			landmarks,
			"PowerFeeder",
			Vector3(0.4, 4.8, 0.4),
			Vector3(-22.2, 2.4, -4.4),
			TRIM_MATERIAL,
			&""
	)
	_box(
			landmarks,
			"FeederCrossbar",
			Vector3(4.4, 0.22, 0.22),
			Vector3(-22.2, 3.8, -4.4),
			TRIM_MATERIAL,
			&""
	)
	_box(
			landmarks,
			"ArmoryKeyPlinth",
			Vector3(1.0, 0.8, 1.0),
			Vector3(22.2, 0.4, -4.4),
			IRON_MATERIAL,
			&""
	)
	_box(landmarks, "HubSigil", Vector3(3.2, 0.08, 0.4), Vector3(0, 0.02, 1.4), TRIM_MATERIAL, &"")


func _build_doors() -> void:
	var doors: Node3D = _node(_level, "Doors")
	_gate(doors, "CentralBlastDoor", Vector3(0, 0, -8.0), Vector3(5.7, 6.1, 0.5))
	_gate(doors, "PowerReturnGate", Vector3(-10.0, 0, 6.4), Vector3(0.5, 5.2, 3.0))
	_gate(doors, "KeyReturnGate", Vector3(10.0, 0, 6.4), Vector3(0.5, 5.2, 3.0))
	_gate(doors, "SecretResupplyGate", Vector3(-6.1, 0, -5.4), Vector3(0.5, 4.2, 3.4))


func _gate(parent: Node3D, gate_name: String, at: Vector3, size: Vector3) -> D55M7Gate:
	var gate_node: AnimatableBody3D = AnimatableBody3D.new()
	gate_node.name = gate_name
	gate_node.set_script(load(GATE_SCRIPT))
	gate_node.position = at
	gate_node.set(&"travel_height", size.y + 0.7)
	_add(parent, gate_node)
	var gate: D55M7Gate = gate_node as D55M7Gate
	var collider: CollisionShape3D = CollisionShape3D.new()
	collider.name = "CollisionShape3D"
	var shape: BoxShape3D = BoxShape3D.new()
	shape.size = size
	collider.shape = shape
	_add(gate, collider)
	var mesh: MeshInstance3D = MeshInstance3D.new()
	mesh.name = "GateLeaf"
	var box: BoxMesh = BoxMesh.new()
	box.size = size
	mesh.mesh = box
	mesh.material_override = load(TRIM_MATERIAL)
	_add(gate, mesh)
	mesh.add_to_group(&"scene_surface", true)
	return gate


func _build_interactables() -> void:
	var interactables: Node3D = _node(_level, "Interactables")
	_interactable(
			interactables,
			"PowerRelay",
			&"power_relay",
			Vector3(-22.0, 0, -1.6),
			"d55.m7.prompt.power",
			"Shut down the power relay",
			"",
			""
	)
	_interactable(
			interactables,
			"ArmoryKey",
			&"armory_key",
			Vector3(22.0, 0, -4.4),
			"d55.m7.prompt.key",
			"Pick up the key",
			"",
			"",
			true
	)
	_interactable(
			interactables,
			"CentralPanel",
			&"central_panel",
			Vector3(0, 0, -5.8),
			"d55.m7.prompt.central",
			"Open the central gate",
			"d55.m7.prompt.central_locked",
			"Shut down the relay and get the key first"
	)
	_interactable(
			interactables,
			"SecretPanel",
			&"secret_resupply",
			Vector3(-5.2, 0, -5.4),
			"d55.m7.prompt.secret",
			"Open the hidden supply door",
			"",
			""
	)


func _interactable(
		parent: Node3D,
		node_name: String,
		action: StringName,
		at: Vector3,
		key: String,
		prompt: String,
		locked_key: String,
		locked_text: String,
		has_item: bool = false
) -> D55M7Interactable:
	var node_body: StaticBody3D = StaticBody3D.new()
	node_body.name = node_name
	node_body.set_script(load(INTERACTABLE_SCRIPT))
	node_body.set(&"action", action)
	node_body.set(&"prompt_key", key)
	node_body.set(&"prompt_default", prompt)
	node_body.set(&"locked_prompt_key", locked_key)
	node_body.set(&"locked_prompt_default", locked_text)
	node_body.set(&"enabled", action != &"central_panel")
	node_body.position = at
	_add(parent, node_body)
	var node: D55M7Interactable = node_body as D55M7Interactable
	var body_shape: CollisionShape3D = CollisionShape3D.new()
	var box_shape: BoxShape3D = BoxShape3D.new()
	box_shape.size = Vector3(1.2, 1.8, 0.8)
	body_shape.shape = box_shape
	body_shape.position = Vector3(0, 0.9, 0)
	_add(node, body_shape)
	var body_mesh: MeshInstance3D = MeshInstance3D.new()
	body_mesh.name = "Console"
	var box_mesh: BoxMesh = BoxMesh.new()
	box_mesh.size = Vector3(1.2, 1.8, 0.8)
	body_mesh.mesh = box_mesh
	body_mesh.position = Vector3(0, 0.9, 0)
	body_mesh.material_override = load(IRON_MATERIAL)
	_add(node, body_mesh)
	var indicator: MeshInstance3D = MeshInstance3D.new()
	indicator.name = "Indicator"
	var indicator_mesh: BoxMesh = BoxMesh.new()
	indicator_mesh.size = Vector3(0.58, 0.22, 0.07)
	indicator.mesh = indicator_mesh
	indicator.position = Vector3(0, 1.25, -0.44)
	var indicator_material: StandardMaterial3D = StandardMaterial3D.new()
	indicator_material.albedo_color = Color(1.0, 0.45, 0.13)
	indicator_material.emission_enabled = true
	indicator_material.emission = indicator_material.albedo_color
	indicator.material_override = indicator_material
	_add(node, indicator)
	if has_item:
		var item: MeshInstance3D = MeshInstance3D.new()
		item.name = "PhysicalItem"
		var key_mesh: BoxMesh = BoxMesh.new()
		key_mesh.size = Vector3(0.7, 0.12, 0.12)
		item.mesh = key_mesh
		item.position = Vector3(0, 2.0, 0)
		item.material_override = load(TRIM_MATERIAL)
		_add(node, item)
	return node


func _build_utility_nodes() -> void:
	var checkpoints: Node3D = _node(_level, "Checkpoints")
	_marker(checkpoints, "AfterPower", Vector3(-21.0, 0, 2.6))
	_marker(checkpoints, "AfterKey", Vector3(21.0, 0, 2.6))
	var encounters: Node3D = _node(_level, "Encounters")
	var triggers: Node3D = _node(_level, "EncounterTriggers")
	_trigger(triggers, "PowerWing", Vector3(-17.0, 1.0, 0.0), Vector3(1.6, 2.4, 15.2))
	_trigger(triggers, "KeyWing", Vector3(17.0, 1.0, 0.0), Vector3(1.6, 2.4, 15.2))
	_trigger(triggers, "FinalPocket", Vector3(0.0, 1.0, -11.0), Vector3(5.8, 2.4, 1.6))
	var exit_root: Node3D = _node(_level, "Exit", Vector3(0, 0, -18.2))
	exit_root.set_script(load(EXIT_SCRIPT))
	exit_root.add_to_group(&"exit", true)
	var marker: Marker3D = _marker(exit_root, "Marker", Vector3.ZERO)
	var trigger: Area3D = Area3D.new()
	trigger.name = "Trigger"
	trigger.position = Vector3(0, 1.0, 0)
	trigger.collision_layer = 0
	trigger.collision_mask = 2
	_add(exit_root, trigger)
	var trigger_shape: CollisionShape3D = CollisionShape3D.new()
	var exit_box: BoxShape3D = BoxShape3D.new()
	exit_box.size = Vector3(4.8, 2.0, 2.4)
	trigger_shape.shape = exit_box
	_add(trigger, trigger_shape)


func _build_pickups() -> void:
	var pickups: Node3D = _node(_level, "Pickups")
	# Keep the PackedScene boundary. Its nested model, light and collider belong
	# to the pickup, not to the level that places it.
	var pickup: Node3D = (load(DBS_PICKUP) as PackedScene).instantiate(PackedScene.GEN_EDIT_STATE_INSTANCE) as Node3D
	pickup.name = "OptionalDbsPickup"
	pickup.position = Vector3(-5.2, 0, 0.6)
	_add(pickups, pickup)
	var secret_ammo: Node3D = (load(AMMO12_PICKUP) as PackedScene).instantiate(PackedScene.GEN_EDIT_STATE_INSTANCE) as Node3D
	secret_ammo.name = "SecretShotgunAmmo"
	secret_ammo.position = Vector3(-8.1, 0, -5.4)
	_add(pickups, secret_ammo)


func _build_lights() -> void:
	var lights: Node3D = _node(_level, "Lights")
	var positions: Array[Vector3] = [
		Vector3(0, 6.4, 1),
		Vector3(0, 6.4, -6),
		Vector3(-8, 6.3, 0),
		Vector3(8, 6.3, 0),
		Vector3(-20, 6.3, 0),
		Vector3(-22, 6.1, -5),
		Vector3(20, 6.3, 0),
		Vector3(22, 6.1, -5),
		Vector3(0, 6.3, -14),
	]
	for i in positions.size():
		var lamp: OmniLight3D = OmniLight3D.new()
		lamp.name = "Lamp_%02d" % i
		lamp.position = positions[i]
		lamp.light_color = Color(1.0, 0.52, 0.25)
		lamp.light_energy = 1.5
		lamp.omni_range = 10.0
		lamp.distance_fade_enabled = true
		lamp.distance_fade_begin = 10.0
		lamp.distance_fade_length = 5.0
		_add(lights, lamp)
		_counts["lights"] = int(_counts["lights"]) + 1


func _place_load_stager() -> void:
	var stager: Node = Node.new()
	stager.name = "LoadStager"
	stager.set_script(load(LOAD_STAGER_SCRIPT))
	var stages: Array[NodePath] = [
		NodePath("Pickups/OptionalDbsPickup"),
		NodePath("Pickups/SecretShotgunAmmo"),
		NodePath("Interactables/PowerRelay"),
		NodePath("Interactables/ArmoryKey"),
		NodePath("Interactables/SecretPanel"),
	]
	stager.set(&"stages", stages)
	_add(_level, stager)


func _add_environment() -> void:
	var world: WorldEnvironment = WorldEnvironment.new()
	world.name = "WorldEnvironment"
	var environment: Environment = Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color(0.015, 0.016, 0.022)
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.19, 0.2, 0.25)
	environment.ambient_light_energy = 0.5
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	environment.glow_enabled = true
	environment.glow_intensity = 0.45
	environment.glow_bloom = 0.04
	environment.glow_hdr_threshold = 1.0
	world.environment = environment
	_add(_level, world)


func _box(
		parent: Node3D,
		node_name: String,
		size: Vector3,
		at: Vector3,
		material_path: String,
		group: StringName
) -> void:
	var mesh_instance: MeshInstance3D = MeshInstance3D.new()
	mesh_instance.name = node_name
	var mesh: BoxMesh = BoxMesh.new()
	mesh.size = size
	mesh_instance.mesh = mesh
	mesh_instance.position = at
	mesh_instance.material_override = load(material_path)
	_add(parent, mesh_instance)
	if group != &"":
		mesh_instance.add_to_group(group, true)
	var body: StaticBody3D = StaticBody3D.new()
	body.name = "%s_Collision" % node_name
	body.position = at
	body.collision_layer = 1
	body.collision_mask = 0
	_add(parent, body)
	var collision: CollisionShape3D = CollisionShape3D.new()
	var shape: BoxShape3D = BoxShape3D.new()
	shape.size = size
	collision.shape = shape
	_add(body, collision)
	_counts["boxes"] = int(_counts["boxes"]) + 1


func _bake(region: NavigationRegion3D) -> void:
	var nav: NavigationMesh = NavigationMesh.new()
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


func _node(parent: Node, node_name: String, at: Vector3 = Vector3.ZERO) -> Node3D:
	var node: Node3D = Node3D.new()
	node.name = node_name
	node.position = at
	_add(parent, node)
	return node


func _marker(parent: Node, node_name: String, at: Vector3) -> Marker3D:
	var marker: Marker3D = Marker3D.new()
	marker.name = node_name
	marker.position = at
	_add(parent, marker)
	return marker


func _trigger(parent: Node, node_name: String, at: Vector3, size: Vector3) -> Area3D:
	var trigger: Area3D = Area3D.new()
	trigger.name = node_name
	trigger.position = at
	trigger.collision_layer = 0
	trigger.collision_mask = 2
	trigger.monitorable = false
	_add(parent, trigger)
	var shape: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = size
	shape.shape = box
	_add(trigger, shape)
	return trigger


func _add(parent: Node, child: Node) -> Node:
	parent.add_child(child)
	child.owner = _level
	return child


func _finish(ok: bool, details: Dictionary) -> void:
	var out: String = OS.get_environment("CHECK_OUT")
	if not out.is_empty():
		var file: FileAccess = FileAccess.open(out.path_join("result.json"), FileAccess.WRITE)
		file.store_string(JSON.stringify({ "ok": ok, "data": details }))
		file.close()
	print("D55_M7_BUILD_RESULT ok=%s data=%s" % [str(ok), JSON.stringify(details)])
	quit(0 if ok else 1)
