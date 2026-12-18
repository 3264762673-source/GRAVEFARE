extends SceneTree
## Generate the D-38 recruit training room (res://game/v2/training/V2Training.tscn) from
## game/v2/training/v2_training.txt (docs/design_v2.md §13.3).
##   engine-cli check run --project <game> --script <game>/game/v2/training/build_v2_training.gd --headless
## Same monastery modules, materials and lighting recipe as the V2 hall (build_v2_hall.gd): the
## classic LevelBuilder lays floor / vault / blind arcade walls / chandeliers and bakes navigation,
## then this script dresses windows and racks, adds the drill dais and carpet, candles and lights,
## and places the training nodes: Mission (v2_training.gd), drill targets, the melee pen with its
## gate, the exit gate and its console, the world cursor, the guidance overlay and the staging
## camera rig. The whole scene is rebuilt on each run; edit this script (not the .tscn).
## A --script entry compiles before autoloads exist: game scripts are loaded with load().

const SCENE := "res://game/v2/training/V2Training.tscn"
const MAP := "res://game/v2/training/v2_training.txt"
const THEME := "res://game/v2/level/v2_theme.tres"
const CELL := 3.0
const WINDOW := "res://game/v2/level/modules/V2WallWindow.tscn"
const RACK := "res://assets/models/ENV-C2-WALL-RACK/ENV-C2-WALL-RACK.tscn"
const CANDLES := "res://game/v2/level/modules/V2CandleCluster.tscn"
const CANDELABRUM := "res://game/v2/level/modules/V2Candelabrum.tscn"
const PEW := "res://game/v2/level/modules/V2Pew.tscn"
const DAIS_MAT := "res://assets/v2_hall/materials/v2_dais_stone.tres"
const CARPET_MAT := "res://assets/v2_hall/materials/v2_carpet.tres"
const XENO := "res://game/v2/training/TrainingXeno.tscn"
const MARINE := "res://assets/models/V2-MARINE/V2-MARINE.tscn"

## Hall centre line (x) and key positions (metres). Rows: 1 exit alcove ... 11 start.
const MID_X := 9.0
const SPAWN := Vector3(9.0, 0.0, 33.4)
const MOVE_GOAL := Vector3(9.0, 0.0, 25.5)
const TARGETS: Array[Vector3] = [Vector3(5.6, 0, 16.8), Vector3(9.0, 0, 15.6), Vector3(12.4, 0, 16.8)]
const PEN: Array[Vector3] = [Vector3(16.3, 0, 12.9), Vector3(16.3, 0, 14.1), Vector3(17.8, 0, 12.8), Vector3(17.8, 0, 14.2), Vector3(19.5, 0, 13.5)]
const PEN_GATE := Vector3(15.0, 0, 13.5)
## D40-RANGE firing line: a waist-high rail across the hall just in front of the move ring (ring
## z 25.5, radius 1.6). The marine stops at z ~24.8, ~9 m from the middle target; the side targets
## are about 23 degrees off the centre line. Lowered when the melee lesson starts.
const FIRING_RAIL := Vector3(9.0, 0, 24.3)
const EXIT_GATE := Vector3(9.0, 0, 6.15)
const CONSOLE := Vector3(13.2, 0, 7.4)
## Outer-wall faces that get stained glass and the armoury racks (LevelBuilder face names).
const WINDOW_FACES: Array[String] = ["Wall_0_3_2_1", "Wall_0_6_2_1", "Wall_0_9_2_1", "Wall_5_7_0_1", "Wall_5_10_0_1"]
const RACK_FACES: Array[String] = ["Wall_5_6_0_1", "Wall_5_8_0_1"]


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var level: Node3D = (load("res://game/level/level.gd") as Script).new() as Node3D
	level.name = "V2Training"
	level.set(&"level_id", &"v2_training")
	level.set(&"chapter", 4)
	level.set(&"display_name", "新兵训练室")
	level.set(&"par_time", 180.0)
	level.set(&"next_level_path", "")
	var theme: Resource = load(THEME)
	level.set(&"chapter_theme", theme)
	_add_environment(level, theme)
	root.add_child(level)
	var props := _node(level, "Props", level)
	_place_dais(props, level)
	_place_pews(props, level)
	_instance(props, "res://game/v2/training/TrainingConsole.tscn", "ExitConsole", CONSOLE, 0.0, level)
	var builder: Object = load("res://game/level/level_builder.gd").new()
	if not builder.parse(FileAccess.get_file_as_string(MAP)):
		_finish(false, {"reason": "map empty"})
		return
	builder.build(level, theme.get("modules"))
	_dress_walls(level)
	_move_props_into_nav(level)
	_apply_lamps(level, theme)
	var spawn := level.get_node("Generated/Anchors/PlayerSpawn") as Node3D
	spawn.position = SPAWN
	spawn.rotation = Vector3.ZERO
	_place_gameplay(level)
	_place_staging(level)
	_place_candles(level)
	_place_lighting(level)
	# The controller resolves its node paths in _ready: add it after everything it references.
	var mission := Node.new()
	mission.name = "Mission"
	mission.set_script(load("res://game/v2/training/v2_training.gd"))
	_add(level, mission, level)
	var packed := PackedScene.new()
	var err := packed.pack(level)
	root.remove_child(level)
	level.free()
	if err != OK:
		_finish(false, {"reason": "pack failed %d" % err})
		return
	err = ResourceSaver.save(packed, SCENE)
	var report: Dictionary = builder.get("report")
	var data: Dictionary = report.duplicate()
	data["scene"] = SCENE
	_finish(err == OK and int(data.get("nav_polygons", 0)) > 0, data)


func _node(parent: Node, node_name: String, owner_node: Node) -> Node3D:
	var n := Node3D.new()
	n.name = node_name
	parent.add_child(n)
	n.owner = owner_node
	return n


func _add(parent: Node, node: Node, owner_node: Node) -> Node:
	parent.add_child(node)
	node.owner = owner_node
	return node


func _instance(parent: Node, path: String, node_name: String, pos: Vector3, yaw: float, owner_node: Node) -> Node:
	var node := (load(path) as PackedScene).instantiate()
	node.name = node_name
	if node is Node3D:
		(node as Node3D).transform = Transform3D(Basis(Vector3.UP, yaw), pos)
	parent.add_child(node)
	node.owner = owner_node
	return node


func _marker(parent: Node, node_name: String, pos: Vector3, owner_node: Node) -> Marker3D:
	var m := Marker3D.new()
	m.name = node_name
	m.position = pos
	_add(parent, m, owner_node)
	return m


# ---------- Static set pieces ----------

## Drill dais under the targets (worn altar stone) and a crimson runner from the start to the gate.
func _place_dais(parent: Node, owner_node: Node) -> void:
	var dais := MeshInstance3D.new()
	dais.name = "DrillDais"
	var box := BoxMesh.new()
	box.size = Vector3(10.4, 0.06, 3.6)
	dais.mesh = box
	dais.material_override = load(DAIS_MAT)
	dais.position = Vector3(MID_X, 0.03, 16.2)
	_add(parent, dais, owner_node)
	dais.add_to_group(&"scene_surface", true)
	var carpet := MeshInstance3D.new()
	carpet.name = "Carpet"
	var carpet_box := BoxMesh.new()
	carpet_box.size = Vector3(2.2, 0.02, 15.0)
	carpet.mesh = carpet_box
	carpet.material_override = load(CARPET_MAT)
	carpet.position = Vector3(MID_X, 0.012, 27.6)
	_add(parent, carpet, owner_node)
	carpet.add_to_group(&"scene_ground", true)


## Two pews against the west wall of the start area (dressing; keeps the centre lane clear).
func _place_pews(parent: Node, owner_node: Node) -> void:
	var index := 0
	for z in [28.5, 31.5]:
		_instance(parent, PEW, "Pew_%d" % index, Vector3(3.55, 0, z), 0.0, owner_node)
		index += 1


## Swap chosen generated wall faces for stained glass and armoury racks (same collision box).
func _dress_walls(level: Node3D) -> void:
	var walls := level.get_node("Generated/Navigation/Walls")
	var swaps := {}
	for face in WINDOW_FACES:
		swaps[face] = WINDOW
	for face in RACK_FACES:
		swaps[face] = RACK
	for face_name in swaps:
		var old := walls.get_node_or_null(NodePath(face_name)) as Node3D
		if old == null:
			push_warning("V2 training: wall face %s not found" % face_name)
			continue
		var xform := old.transform
		var index := old.get_index()
		walls.remove_child(old)
		old.free()
		var node := (load(swaps[face_name]) as PackedScene).instantiate() as Node3D
		node.name = face_name
		node.transform = xform
		walls.add_child(node)
		walls.move_child(node, index)
		node.owner = level


func _move_props_into_nav(level: Node3D) -> void:
	var region := level.get_node("Generated/Navigation") as NavigationRegion3D
	var props := level.get_node("Props")
	level.remove_child(props)
	region.add_child(props)
	_reown(props, level)
	region.bake_navigation_mesh(false)


func _reown(node: Node, owner_node: Node) -> void:
	node.owner = owner_node
	if not node.scene_file_path.is_empty():
		return
	for child in node.get_children():
		_reown(child, owner_node)


# ---------- Gameplay nodes ----------

func _place_gameplay(level: Node3D) -> void:
	_instance(level, "res://game/v2/level/EvacDoor.tscn", "ExitGate", EXIT_GATE, 0.0, level)
	# Pen gate across the pen mouth (x = 15), bars facing the hall (-X).
	_instance(level, "res://game/v2/training/TrainingGate.tscn", "PenGate", PEN_GATE, PI * 0.5, level)
	# Outside the navigation region on purpose: the rail blocks the marine, not the baked navmesh.
	_instance(level, "res://game/v2/training/TrainingRail.tscn", "FiringRail", FIRING_RAIL, 0.0, level)
	_marker(level, "MoveGoal", MOVE_GOAL, level)
	_marker(level, "PenSpawn", Vector3(19.6, 0, 13.5), level)
	var enemies := _node(level, "Enemies", level)
	var targets := _node(enemies, "Targets", level)
	var index := 0
	for pos in TARGETS:
		var xeno := _instance(targets, XENO, "Target_%d" % index, pos, PI, level)
		xeno.set(&"stationary", true)
		_target_marks(xeno as Node3D, level)
		index += 1
	var pen := _node(enemies, "Pen", level)
	index = 0
	for pos in PEN:
		var xeno := _instance(pen, XENO, "Pen_%d" % index, pos, PI * 0.5, level)
		xeno.set(&"held", true)
		index += 1
	_instance(level, "res://game/v2/training/WorldCursor.tscn", "WorldCursor", MOVE_GOAL, 0.0, level)
	_instance(level, "res://game/v2/training/TrainingOverlay.tscn", "Overlay", Vector3.ZERO, 0.0, level)


## D40-HUDHIT: what tells a drill target apart from the pen xenos — a "训练靶" billboard label over
## the head (fixed pixel size, text set by training_target_label.gd through i18n) and a red/white
## target ring on the floor. Children of the target, so they follow and vanish with it.
func _target_marks(target: Node3D, owner_node: Node) -> void:
	var label := Label3D.new()
	label.name = "TargetLabel"
	label.set_script(load("res://game/v2/training/training_target_label.gd"))
	label.text = "Training target"
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.fixed_size = true
	label.pixel_size = 0.0011
	label.font_size = 30
	label.outline_size = 10
	label.modulate = Color(1.0, 0.86, 0.36)
	label.outline_modulate = Color(0.05, 0.03, 0.02, 0.95)
	label.no_depth_test = false
	label.position = Vector3(0, 2.35, 0)
	target.add_child(label)
	label.owner = owner_node
	var ring := MeshInstance3D.new()
	ring.name = "TargetRing"
	var torus := TorusMesh.new()
	torus.inner_radius = 0.78
	torus.outer_radius = 0.92
	torus.rings = 40
	torus.ring_segments = 4
	ring.mesh = torus
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(1.0, 0.3, 0.18)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.25, 0.12)
	mat.emission_energy_multiplier = 1.6
	ring.material_override = mat
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ring.scale = Vector3(1.0, 0.25, 1.0)
	ring.position = Vector3(0, 0.03, 0)
	# Small emissive guide mark, not a scene surface (surface check exempt group documented in the card).
	ring.add_to_group(&"scene_surface_exempt", true)
	target.add_child(ring)
	ring.owner = owner_node
	var dot := MeshInstance3D.new()
	dot.name = "TargetDot"
	var inner := TorusMesh.new()
	inner.inner_radius = 0.34
	inner.outer_radius = 0.44
	inner.rings = 32
	inner.ring_segments = 4
	dot.mesh = inner
	var mat2 := mat.duplicate() as StandardMaterial3D
	mat2.albedo_color = Color(0.95, 0.93, 0.88)
	mat2.emission = Color(0.9, 0.88, 0.8)
	dot.material_override = mat2
	dot.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	dot.scale = Vector3(1.0, 0.25, 1.0)
	dot.position = Vector3(0, 0.03, 0)
	dot.add_to_group(&"scene_surface_exempt", true)
	target.add_child(dot)
	dot.owner = owner_node
	# D40-AIMREAD: health bar under the label, shown by training_xeno.gd while wounded and alive.
	var bar := MeshInstance3D.new()
	bar.name = "TargetHealthBar"
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	bar.mesh = quad
	var bar_mat := ShaderMaterial.new()
	bar_mat.shader = load("res://game/v2/training/target_health_bar.gdshader") as Shader
	bar.material_override = bar_mat
	bar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	bar.extra_cull_margin = 2.0
	bar.position = Vector3(0, 2.35, 0)
	bar.visible = false
	bar.add_to_group(&"scene_surface_exempt", true)
	target.add_child(bar)
	bar.owner = owner_node


## Staging rig: one camera, the intro flight (exit gate -> marine at the spawn), the push-in start
## behind the helmet, the exit drift toward the gate, and the marine stand-in for the intro.
func _place_staging(level: Node3D) -> void:
	var staging := _node(level, "Staging", level)
	var cam := Camera3D.new()
	cam.name = "Camera"
	cam.fov = 55.0
	# Same cull mask as the V2 intro camera: no first-person view-model layer (2).
	cam.cull_mask = 1048573
	cam.position = Vector3(MID_X, 2.8, 9.0)
	_add(staging, cam, level)
	_marker(staging, "IntroFrom", Vector3(MID_X + 0.6, 2.9, 9.0), level)
	_marker(staging, "IntroTo", Vector3(MID_X - 0.8, 2.1, 28.6), level)
	var push := _marker(staging, "PushFrom", SPAWN + Vector3(0.55, 2.5, 1.9), level)
	push.rotation = Vector3(deg_to_rad(-10.0), 0.0, 0.0)
	_marker(staging, "ExitFrom", Vector3(12.0, 2.3, 13.5), level)
	_marker(staging, "ExitTo", Vector3(9.8, 2.0, 10.2), level)
	var marine := _instance(staging, MARINE, "Marine", SPAWN, 0.0, level) as Node3D
	marine.visible = false


# ---------- Lighting ----------

func _place_candles(level: Node3D) -> void:
	var decor := _node(level, "Decor", level)
	var index := 0
	for z in [11.0, 21.0, 30.0]:
		for x in [3.6, 14.4]:
			_instance(decor, CANDLES, "Candles_%d" % index, Vector3(x, 0, z), float(index) * 1.3, level)
			index += 1
	_instance(decor, CANDELABRUM, "CandelabrumL", Vector3(6.4, 0.0, 7.2), 0.0, level)
	_instance(decor, CANDELABRUM, "CandelabrumR", Vector3(11.0, 0.0, 7.2), 0.0, level)


func _place_lighting(level: Node3D) -> void:
	var lights := _node(level, "V2Lights", level)
	var moon := DirectionalLight3D.new()
	moon.name = "Moon"
	moon.light_color = Color(0.55, 0.68, 1.0)
	moon.light_energy = 0.35
	moon.shadow_enabled = true
	moon.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	moon.directional_shadow_max_distance = 40.0
	moon.rotation_degrees = Vector3(-55.0, -35.0, 0.0)
	_add(lights, moon, level)
	var index := 0
	for z in [11.0, 21.0, 30.0]:
		for x in [3.9, 14.1]:
			var omni := OmniLight3D.new()
			omni.name = "Candle_%d" % index
			omni.light_color = Color(1.0, 0.55, 0.22)
			omni.light_energy = 1.6
			omni.omni_range = 5.5
			omni.omni_attenuation = 1.4
			omni.position = Vector3(x, 0.9, z)
			_add(lights, omni, level)
			index += 1
	# Red warning light over the pen, warm light on the drill dais, cold light at the windows.
	var red := OmniLight3D.new()
	red.name = "PenRed"
	red.light_color = Color(1.0, 0.25, 0.15)
	red.light_energy = 1.4
	red.omni_range = 6.0
	red.position = Vector3(18.0, 2.6, 13.5)
	_add(lights, red, level)
	var dais := OmniLight3D.new()
	dais.name = "DrillLight"
	dais.light_color = Color(1.0, 0.72, 0.45)
	dais.light_energy = 1.3
	dais.omni_range = 7.0
	dais.position = Vector3(MID_X, 3.0, 17.0)
	_add(lights, dais, level)
	for z in [10.5, 19.5, 28.5]:
		var blue := OmniLight3D.new()
		blue.name = "Window_%d" % int(z)
		blue.light_color = Color(0.32, 0.5, 1.0)
		blue.light_energy = 1.3
		blue.omni_range = 7.0
		blue.position = Vector3(4.0, 2.6, z)
		_add(lights, blue, level)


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
	env.glow_bloom = 0.05
	env.glow_hdr_threshold = float(theme.get("glow_hdr_threshold"))
	env.fog_enabled = true
	env.fog_light_color = Color(0.18, 0.2, 0.28)
	env.fog_density = 0.012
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
		light.light_energy = float(theme.get("lamp_energy"))
		light.omni_range = float(theme.get("lamp_range"))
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
		file.store_string(JSON.stringify({"ok": ok, "data": data}))
		file.close()
	print("V2_TRAINING_BUILD_RESULT ok=%s data=%s" % [ok, JSON.stringify(data)])
	quit()
