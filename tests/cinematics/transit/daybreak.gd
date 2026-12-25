extends "res://tests/cinematics/transit/unit.gd"
## Only the observer moves. The damaged pane and the bandage retain their
## original world coordinates in both views of Bay1.

const START := Vector3(2.71, 5.0, 9.345)
const ANGLE := -1.256
const FRAME := Vector3(-1.819, 1.355, 0.399)
const GALLERY := Vector3(-4.56, 10.35, 13.14)
const OFFSET := FRAME - GALLERY
const CLOCK := Vector3(-0.22, 12.04, -24.0) + OFFSET
var enamel: MeshInstance3D
var hood: Node3D
var coach: Node3D
var pane: ShaderMaterial
var cloth: MeshInstance3D
var hem: PackedVector3Array
var flag: FileAccess
var cloud: ShaderMaterial
var bridge: Node3D
var leaf: Transform3D
var motion: float
var tip: Vector3
var drift := 0.0
var near_glass := INF
# Keep both original scene resources until the camera viewport is returned.
# Dropping the coach resource during setup leaks two GL textures on 4.7.2.
var passenger_set: PackedScene


func set_up(stage: Node3D, camera: Camera3D, part: int, folder: String) -> void:
	super(stage, camera, part, folder)
	if part == 0:
		_approach()
	else:
		_window()


func _approach() -> void:
	mount("well")
	player = WARD.new()
	player.start(root, START, ANGLE, out.path_join("crest.csv"))
	# The bolter remains attached to the same stock pad. Private lens 20
	# separates that foreground and its fitted gloves from the helmet.
	# The proof lens restores it without changing any bone or material.
	var out_of_focus: Array[String] = []
	eye.set_cull_mask_value(20, false)
	for piece: Node in player.gun.find_children("*", "GeometryInstance3D", true, false):
		piece.layers = 1 << 19
		out_of_focus.append(str(player.gun.get_path_to(piece)))
	marks["foreground"] = out_of_focus
	hood = player.rig.get_node("Helm/Head")
	enamel = hood.get_node("Enamel")
	var to_world := Basis(Vector3.UP, ANGLE)
	var right := to_world.x
	for item: Node in player.ward.find_children("*", "GeometryInstance3D", true, false):
		item.layers = 1 << 18
	var along := -to_world.z
	# Three stationary pools under the existing eaves. Keep the enamel
	# finish and its own constant strip gain throughout the follow.
	for s: float in [0.0, 2.85, 5.96]:
		_pool(START + along * s + Vector3.UP * 2.71 + right * 0.88, Color("7dc5ed"), 0.73, 2.54)
		_pool(START + along * s + Vector3.UP * 2.32 - right * 1.24, Color("f1a65f"), 0.64, 2.5)
	_pool(START + along * 6.78 + Vector3.UP * 2.32 + right * 0.2, Color("bbebff"), 0.82, 1.67)
	marks["surface"] = enamel.material_override.resource_path
	marks["path_start"] = str(START)


func _pool(position: Vector3, tint: Color, power: float, range_m: float) -> void:
	var lamp := fill(position, tint, power, range_m)
	lamp.light_cull_mask = (1 << 18) | (1 << 19)
	var warm := tint.r > tint.b
	lamp.light_energy = power * (0.48 if warm else 0.84)
	lamp.light_specular = 0.18 if warm else (0.16 if range_m < 2.0 else 0.35)


func _window() -> void:
	scene = load(SETS.tower)
	# Transfer the original window, its glass and its binding as a unit.
	# No second world, cabin reflection, passenger, freight or mill backdrop.
	passenger_set = load(SETS.coach)
	var parked: Node3D = passenger_set.instantiate()
	coach = Node3D.new()
	for path: String in ["Bay1", "Pane", "Binding", "Spill"]:
		var element: Node = parked.get_node(path)
		parked.remove_child(element)
		element.owner = null
		coach.add_child(element)
	parked.free()
	root.add_child(coach)
	var window: MeshInstance3D = coach.get_node("Pane")
	pane = window.material_override
	pane.set_shader_parameter(&"outside", false)
	pane.set_shader_parameter(&"silver", 0.0)
	pane.set_shader_parameter(&"clock", 89.0 / 30.0 - 3.7)
	cloth = coach.get_node("Binding")
	cloth.call(&"sway", 89.0 / 30.0)
	marks["pane_origin"] = str(window.global_position)
	marks["binding"] = str(cloth.global_position)
	marks["sample"] = "Coach F08 f89"
	if (
			absf(window.global_position.z - 0.014) > 0.0001
			or not cloth.global_position.is_zero_approx()
	):
		issues.append("Shifted coach coordinates")
	fill(Vector3(-1.87, 1.74, 0.81), Color("ecc696"), 0.78, 1.65).light_cull_mask = 16
	hem = cloth.get("hem").duplicate()
	if hem.size() != 64 or not cloth.visible:
		issues.append("Expected the existing Bay1 binding")
	flag = FileAccess.open(out.path_join("window%d.csv" % shot), FileAccess.WRITE)
	flag.store_line("f,hem_x,hem_y,hem_z,pin_drift_mm,eye_gap_m")
	marks["pins"] = 51
	marks["perimeter"] = cloth.get_script().get_script_constant_map()["PERIMETER"].size()
	marks["cut_eye"] = str(FRAME)
	marks["end_hem"] = str(hem[63])
	# Translate the complete Dawn set as a rigid unit behind the opening.
	field = scene.instantiate()
	field.get_node("Orders/HudLayer/Minimap").free()
	field.position = OFFSET
	marks["dawn_datum"] = str(OFFSET)
	root.add_child(field)
	bridge = field.get_node("Bridge")
	var mission: Node = field.get_node("Mission")
	marks["initial"] = [mission.lever_pulled, mission.bridge_down, mission.departed]
	eye.make_current()


func settle() -> void:
	super()
	if shot == 0:
		var upper: MeshInstance3D = field.get_node(
				"Generated/Navigation/Structure/M_v2_dais_stone/P0"
		)
		var slab := upper.global_transform * upper.get_aabb()
		marks["platform"] = str(slab)
		var lamps: Dictionary = {}
		for item: Node in field.find_children("*", "Light3D", true, false):
			var stage_lamp := item as Light3D
			stage_lamp.light_cull_mask = stage_lamp.light_cull_mask & ((1 << 18) - 1)
			if stage_lamp is OmniLight3D and stage_lamp.is_visible_in_tree():
				var d := Vector3(8.479, 7.0, 7.47).distance_to(stage_lamp.global_position)
				if d < stage_lamp.omni_range + 2.0:
					(
							lamps[str(field.get_path_to(stage_lamp))]
					) = [
						d,
						stage_lamp.omni_range,
						stage_lamp.light_energy,
						str(stage_lamp.light_color),
					]
		marks["field_lights"] = lamps
		if absf(slab.end.y - START.y) > 0.003:
			issues.append("Incorrect walking platform")
		return
	leaf = bridge.global_transform
	if (
			marks["initial"] != [false, false, false]
			or absf(bridge.global_basis.z.normalized().y) < 0.99
	):
		issues.append("Expected the raised bridge before departure")
	marks["upright"] = str(leaf)
	if shot == 2:
		# Keep the original sky, key direction and cubemap on the field. Pitch
		# only the painted panorama up to clear the train on its viaduct.
		var location: WorldEnvironment = field.get_node("WorldEnvironment")
		var atmosphere := location.environment.duplicate() as Environment
		var sky := atmosphere.sky.duplicate() as Sky
		var paint := sky.sky_material.duplicate() as ShaderMaterial
		var arm := Shader.new()
		var map_line := "vec2(0.55 - azimuth / 3.60, 0.406 - asin("
		if not paint.shader.code.contains(map_line):
			issues.append("Unrecognised dawn map")
		arm.code = paint.shader.code.replace(map_line, "vec2(0.607 - azimuth / 3.60, 0.255 - asin(")
		paint.shader = arm
		sky.sky_material = paint
		atmosphere.sky = sky
		location.environment = atmosphere
		marks["sky_map_center"] = [0.607, 0.255]
	var wind: ShaderMaterial = field.get_node("Suspension").material_override
	var live_air := Shader.new()
	(
			live_air.code
	) = (
			wind
			.shader
			.code
			.replace("void vertex()", "uniform vec3 dawn_offset;\nvoid vertex()")
			.replace(
					"origin = CAMERA_POSITION_WORLD;",
					"origin = CAMERA_POSITION_WORLD-dawn_offset;"
			)
	)
	wind.shader = live_air
	wind.set_shader_parameter(&"dawn_offset", OFFSET)
	var bank: MultiMeshInstance3D = field.get_node("SignalHouse/Vapour")
	cloud = bank.multimesh.mesh.surface_get_material(0).duplicate() as ShaderMaterial
	var haze := Shader.new()
	var time_code := """
	uniform float lift;
	varying float strength;
	void vertex() {
		vec3 base=MODEL_MATRIX[3].xyz;
		strength=(1.-smoothstep(6.,15.,abs(base.x-2.81)))*(1.-smoothstep(12.,24.,abs(base.z+36.737)))*(1.-step(0.,base.y));
	"""
	var source := cloud.shader.code.replace("void vertex() {", time_code)
	source = source.replace("TIME", "(1.25+strength*lift)")
	(
			source
	) = source.replace("ALPHA = smoke.a", "ALPHA = (.31+.68*strength+.385*strength*lift)*smoke.a")
	haze.code = source
	cloud.shader = haze
	bank.material_override = cloud
	var jets: Array[String] = []
	for i: int in bank.multimesh.instance_count:
		jets.append(str(bank.multimesh.get_instance_transform(i).origin))
	marks["haze_sources"] = jets
	if shot == 2:
		_cue()
		marks["roof"] = _ray(Vector2(647.0, 13.0))
	# The two original cinder clocks reside on mesh surfaces, outside the
	# per-instance material pass in Unit. Hold their former chimney phase.
	for name: String in ["Ruin/Scatter/EastCinders", "Ruin/Scatter/WestCinders"]:
		var source_mesh: MeshInstance3D = field.get_node(name)
		var stone: ShaderMaterial = source_mesh.get_active_material(0).duplicate()
		if not stone.shader.resource_path.ends_with("flue.gdshader"):
			issues.append("Unexpected cinder material")
			continue
		var ash := Shader.new()
		ash.code = stone.shader.code.replace("TIME", "(1.25)")
		stone.shader = ash
		source_mesh.set_surface_override_material(0, stone)
		marks["fixed_clocks"].append(name)


func _cue() -> void:
	var saved := eye.global_transform
	camera_at(OFFSET + GALLERY, OFFSET + Vector3(0.0, 10.77, -24.0), 35.0)
	marks["survey"] = _ray(Vector2(470.0, 469.0))
	eye.global_transform = saved
	marks["skyline"] = _ray(Vector2(48.0, 232.0))
	(
			marks["sky_texture"]
	) = (
			field
			.get_node("WorldEnvironment")
			.environment
			.sky
			.sky_material
			.get_shader_parameter(&"city")
			.resource_path
	)


func _ray(pixel: Vector2) -> Dictionary:
	var a := eye.global_position
	var b := a + eye.project_ray_normal(pixel) * 110.0
	var hits: Dictionary = {}
	for node: Node in field.find_children("*", "MeshInstance3D", true, false):
		var piece := node as MeshInstance3D
		if not piece.is_visible_in_tree() or not piece.mesh:
			continue
		var u := piece.to_local(a)
		var v := piece.to_local(b)
		if piece.get_aabb().grow(0.001).intersects_segment(u, v) == null:
			continue
		var points := piece.mesh.get_faces()
		var nearest := INF
		for i: int in range(0, points.size(), 3):
			var q: Variant = Geometry3D.segment_intersects_triangle(
					u,
					v,
					points[i],
					points[i + 1],
					points[i + 2]
			)
			if q != null:
				nearest = minf(nearest, a.distance_to(piece.to_global(q)))
		if nearest < INF:
			hits[str(field.get_path_to(piece))] = nearest
	return hits


func _hem(phase: float) -> void:
	# The original F08 hem has 51 fixed centres through perimeter point 10.
	# Bend only its 13 free rows around that final stitch. The same frayed
	# edge indexing and fold normals are recalculated on the native mesh.
	var live: PackedVector3Array = cloth.get("hem")
	motion = 0.176 * sin(phase + 0.59) + 0.041 * sin(phase * 2.0 - 0.73)
	for row: int in range(51, 64):
		var w := float(row - 50) / 13.0
		var bend := Basis(Vector3.RIGHT, -motion * w) * Basis(Vector3.BACK, 0.48 * motion * w)
		live[row] = hem[50] + bend * (hem[row] - hem[50])
	for row: int in 51:
		drift = maxf(drift, live[row].distance_to(hem[row]))
	for i: int in range(49, 63):
		for j: int in 3:
			var k := i * 18 + j * 6
			cloth.call(&"_tag", k, i, j)
			cloth.call(&"_tag", k + 1, i + 1, j + 1)
			cloth.call(&"_tag", k + 2, i, j + 1)
			cloth.call(&"_tag", k + 4, i + 1, j)
	var arrays: Array = cloth.get("source")
	arrays[Mesh.ARRAY_VERTEX] = cloth.get("base")
	arrays[Mesh.ARRAY_NORMAL] = cloth.get("normal")
	arrays[Mesh.ARRAY_TEX_UV] = cloth.get("uv")
	var material := cloth.mesh as ArrayMesh
	material.clear_surfaces()
	material.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	tip = live[63]


func _follow(seconds: float) -> void:
	player.walk(seconds)
	var forward := -player.basis.z
	var side := player.basis.x
	var progress := seconds / 8.0
	var head := player.rig.get_bone_global_pose(player.rig.find_bone(&"Head"))
	var axes := player.rig.global_transform * head * hood.transform
	measured = axes * enamel.get_aabb().get_center()
	var anchor := player.ward.global_position + Vector3.UP * 2.006 + forward * 0.126
	var sight := anchor + Vector3.UP * 0.009 + forward * (0.243 - 0.048 * progress) + side * 0.019
	var eye_at := (
			anchor
			+ forward * lerpf(1.29, 1.12, progress)
			+ side * lerpf(1.048, 0.967, progress)
			+ Vector3.UP * 0.183
	)
	camera_at(eye_at, sight, 70.0)
	key = "helmet"
	loop = player.step_id


func frame(f: int) -> void:
	super(f)
	var t := float(f) / 30.0
	if shot == 0:
		_follow(t)
		return
	_hem(loop)
	if shot == 1:
		var slide := 0.116 * t / 8.0 + 0.884 * smoothstep(0.03, 7.96, t)
		var centre := Vector3(-1.775 + 0.216 * slide, 1.31, 0.014)
		camera_at(centre + Vector3(0.428, -0.884, 1.662), centre, 55.0)
		measured = tip
		key = "hem"
	else:
		if f <= 120 or not marks.get("locked", false):
			var pull := pow(1.0 - minf(t / 4.0, 1.0), 2.12)
			camera_at(FRAME + Vector3(-0.018, 0.0, 0.049) * pull, CLOCK, 35.0)
			marks["locked"] = f >= 120
		measured = CLOCK
		key = "clock"
	if cloud:
		cloud.set_shader_parameter(&"lift", sin(loop) + 0.17 * cos(2.0 * loop))
		if leaf != bridge.global_transform and issues.is_empty():
			issues.append("Bridge moved")
	var gap := eye.global_position.z - 0.014
	near_glass = minf(near_glass, gap)
	if cloud:
		flag.store_line(
				"%d,%.7f,%.7f,%.7f,%.6f,%.6f"
				% [240 * shot + f, tip.x, tip.y, tip.z, drift * 1000.0, gap]
		)


func done() -> Dictionary:
	if flag:
		flag.close()
		marks["pinned_mm"] = drift * 1000.0
		marks["minimum_gap"] = near_glass
		if drift > 0.00001 or near_glass < 0.05:
			issues.append("Damaged opening moved or camera crossed the glass")
	return super()
