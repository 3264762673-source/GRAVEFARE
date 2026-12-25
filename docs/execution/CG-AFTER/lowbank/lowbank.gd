extends SceneTree
## Isolated native stage. Run as an absolute script from engine-cli.
## All angles share a single time sample, cast and meter-scale set.

const Util = preload("res://tests/doom/check_util.gd")
const Player = preload("res://docs/execution/CG-AFTER/lowbank/actor.gd")
const TRACK := "res://game/induction/last_train/LastTrain.tscn"
const BELFRY := "res://game/induction/FieldBelfry.tscn"
const MARKER := "CG_AFTER_ACT_RESULT"
const FRAMES := 408
const START := Vector3(24.94, 0.0, 1.5)
const PIVOT := Vector3(0.0, -0.5865, 0.0)
const CONTACT := -0.46389563

var u := Util.new(self)
var actor := Player.new()
var gauge := preload("res://docs/execution/CG-AFTER/lowbank/gauge.gd").new()
var stage: Node3D
var gate: SubViewport
var lens: Camera3D
var track: Node3D
var coach: MeshInstance3D
var signpost: Node3D
var bell: Node3D
var swing: Node3D
var hammer: MeshInstance3D
var rod: MeshInstance3D
var rod_rest: Transform3D
var ball_rest: Transform3D
var tint: ShaderMaterial
var spill: ShaderMaterial
var cabin: OmniLight3D
var signal_light: OmniLight3D
var depot: Environment
var field: PackedScene
var tail: ShaderMaterial
var take: String
var dest: String
var width: int
var sample_log: FileAccess
var offset: float
var excursion: float
var has_clearance: bool
var preview := [0, 7, 8, 9, 31, 52, 75, 113, 114, 157, 213, 255, 278, 279, 292, 324, 349, 386, 407]


func _initialize() -> void:
	_run.call_deferred()


func _arg(key: String, fallback: String) -> String:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with(key + "="):
			return arg.substr(key.length() + 1)
	return fallback


func _run() -> void:
	seed(122507)
	take = _arg("take", "scout")
	width = _arg("width", "800").to_int()
	dest = ProjectSettings.globalize_path("res://tmp/checks/CG-AFTER-ACT/" + take)
	u.check(
			take.is_valid_identifier() and not DirAccess.dir_exists_absolute(dest),
			"Unique short take ID"
	)
	u.check(width % 32 == 0 and width >= 320, "16:9 frame")
	u.check(DisplayServer.get_name() != "headless", "A real GPU is required")
	if not u.failures.is_empty():
		u.finish(MARKER)
		return
	DirAccess.make_dir_recursive_absolute(dest)
	_build()
	await process_frame
	gauge.configure(dest, lens, actor, swing)
	sample_log = FileAccess.open(dest.path_join("track.csv"), FileAccess.WRITE)
	sample_log.store_line(
			"n,t,mm,cam_x,cam_y,cam_z,head_x,head_y,head_z,muzzle_x,muzzle_y,muzzle_z,"
			+ "stock_x,stock_y,stock_z,clapper,green,train_m,give,rx,ry,rz,sole_r,"
			+ "lx,ly,lz,sole_l,right_wrist,left_wrist,ring_gap,ring_x,ring_y,"
			+ "hips_x,hips_y,hips_z,look,shoulders"
	)
	var ids: Array[int] = []
	if _arg("all", "0") == "1":
		for n: int in FRAMES:
			ids.append(n)
	else:
		for s: String in _arg("ids", "").split(",", false):
			ids.append(s.to_int())
		if ids.is_empty():
			ids.assign(preview)
	var view := _arg("view", "picture")
	for n: int in ids:
		_sample(n, view)
		_record(n)
		gate.render_target_update_mode = SubViewport.UPDATE_ONCE
		await RenderingServer.frame_post_draw
		var frame: Image = gate.get_texture().get_image()
		frame.convert(Image.FORMAT_RGB8)
		u.check(
				frame.get_size() == gate.size
				and frame.save_png(dest.path_join("B%03d.png" % n)) == OK,
				"Film negative %d" % n
		)
		if n % 48 == 0:
			print("LOWBANK ", take, " frame ", n)
		if not u.failures.is_empty():
			break
	sample_log.close()
	gauge.finish()
	u.data["frames"] = ids.size()
	u.data["take"] = take
	u.data["gate"] = [gate.size.x, gate.size.y]
	u.data["bones"] = [actor.rig.get_bone_count(), actor.support.get_bone_count()]
	u.data["tread"] = [actor.floor_group[0].size(), actor.floor_group[1].size()]
	u.data["renderer"] = RenderingServer.get_current_rendering_method()
	u.data["msaa"] = gate.msaa_3d
	gate.queue_free()
	field = null
	tail = null
	actor = null
	depot = null
	tint = null
	spill = null
	for i: int in 5:
		await process_frame
	u.finish(MARKER)


func _read_bell(state: SceneState, from_base: bool) -> void:
	# Only bind the authored visible props. Instantiating the whole level
	# from a standalone film would also initialise unrelated gameplay nodes.
	for i: int in state.get_node_count():
		var path := String(state.get_node_path(i)).trim_prefix("./")
		if path == "WorldEnvironment" and not from_base:
			for j: int in state.get_node_property_count(i):
				if state.get_node_property_name(i, j) == &"environment":
					depot = state.get_node_property_value(i, j)
		if path != "Belfry/Bell" and not path.begins_with("Belfry/Bell/Swing"):
			continue
		var node: Node3D
		if from_base:
			if path == "Belfry/Bell":
				bell = Node3D.new()
				stage.add_child(bell)
				node = bell
			else:
				(
						node
				) = (
						MeshInstance3D.new() if state.get_node_type(i) == &"MeshInstance3D"
						else Node3D.new()
				)
				var owner_path := path.get_base_dir().trim_prefix("Belfry/Bell").trim_prefix("/")
				var parent: Node3D = bell if owner_path.is_empty() else bell.get_node(owner_path)
				parent.add_child(node)
			node.name = path.get_file()
		else:
			(
					node
			) = bell if path == "Belfry/Bell" else bell.get_node(path.trim_prefix("Belfry/Bell/"))
		for j: int in state.get_node_property_count(i):
			var key: StringName = state.get_node_property_name(i, j)
			if (
					key
					in [
						&"transform",
						&"scale",
						&"position",
						&"visible",
						&"mesh",
						&"material_override",
						&"cast_shadow",
					]
			):
				node.set(key, state.get_node_property_value(i, j))


func _local(where: Vector3, rgb: Color, power: float, radius: float) -> OmniLight3D:
	var lamp := OmniLight3D.new()
	lamp.position = where
	lamp.light_color = rgb
	lamp.light_energy = power
	lamp.omni_range = radius
	lamp.omni_attenuation = 0.72
	stage.add_child(lamp)
	return lamp


func _expose() -> void:
	# The existing station is unshaded and disables world fog. Work on this
	# take's two local instances, including their reflected pass below water.
	var source: String = track._solid.shader.code
	var exposure := Shader.new()
	var finish := """
		vec3 cool = vec3(0.040, 0.084, 0.118);
		float distance_stop = smoothstep(5.0, 37.0, depth);
		float lamp = step(0.76, tint.r) * (1.0 - step(0.36, tint.g));
		bool car = MODEL_MATRIX[3].z > 19.0;
		if (!car) {
			col *= vec3(0.59,0.66,0.64) - 0.21 * smoothstep(1.5,5.5,abs(pos.x));
			col = mix(col,cool,0.96*distance_stop);
		} else {
			col = mix(col,cool,0.29+0.53*distance_stop);
			col += vec3(0.34, 0.16, 0.055) * (mirror ? 0.45 : 1.0)
				* smoothstep(0.56,0.84,tint.r) * (1.0 - 0.44*distance_stop);
			if (pos.z < -17.45) {
				col += lamp * vec3(0.43, 0.135, 0.012) * (mirror ? 0.37 : 1.0);
			}
		}
		ALBEDO = col;
	"""
	u.check(source.contains("ALBEDO = col;"), "Original railway colour exit")
	exposure.code = source.replace("ALBEDO = col;", finish)
	track._solid.shader = exposure
	track._reflection.shader = exposure
	track._reflection.set_shader_parameter(&"mirror", true)
	track.get_node("Cloud").position = Vector3(-0.37, 0.72, 10.65)
	track.get_node("Vapor").position = Vector3(0.35, 1.18, 26.0)
	track.get_node("Vapor").scale = Vector3(1.7, 2.55, 1.0)
	track._steam.set_shader_parameter(&"shade", Color(0.28, 0.43, 0.56, 0.21))
	tail = coach.get_node("LastLeft").material_override.duplicate()
	for lamp: String in ["LastLeft", "LastRight"]:
		coach.get_node(lamp).material_override = tail
		coach.get_node(lamp).scale = Vector3.ONE * 1.46
		coach.get_node(lamp).position.z = -17.99


func _build() -> void:
	gate = SubViewport.new()
	gate.own_world_3d = true
	gate.size = Vector2i(width, width * 9 / 16)
	gate.msaa_3d = Viewport.MSAA_4X
	gate.render_target_update_mode = SubViewport.UPDATE_DISABLED
	root.add_child(gate)
	stage = Node3D.new()
	gate.add_child(stage)
	lens = Camera3D.new()
	lens.near = 0.024
	lens.far = 135.0
	stage.add_child(lens)
	lens.make_current()
	# Extract existing belfry props while the playable map is outside the tree.
	# No mission, HUD, combat, active camera, transmission or player is started.
	field = load(BELFRY)
	var base: PackedScene = field.get_state().get_node_instance(0)
	_read_bell(base.get_state(), true)
	_read_bell(field.get_state(), false)
	signpost = load("res://effects/cg_belfry/Departure.tscn").instantiate()
	signpost.set_script(null)
	stage.add_child(signpost)
	track = load(TRACK).instantiate()
	stage.add_child(track)
	track.position = Vector3(30.0, 0.0, 0.0)
	track.get_node("Signal").hide()
	coach = track.get_node("Coach")
	_expose()
	print("TRACK ", track.get_node("Nave").get_aabb(), " COACH ", coach.get_aabb())
	# Expose the existing clapper's arc broadside with its original hinge.
	bell.rotation.y = -1.32
	bell.position.z = 6.5
	swing = bell.get_node("Swing")
	hammer = swing.get_node("ClapperBall")
	rod = swing.get_node("ClapperRod")
	rod_rest = rod.transform
	ball_rest = hammer.transform
	var surface := _survey_floor(START)
	print("SLAB ", surface, " BELL ", swing.get_node("BellBody").get_aabb())
	actor.place(stage, START + Vector3.UP * surface)
	signpost.position = Vector3.ZERO
	var signal_foot := START + Vector3(1.40, surface, -1.25)
	signpost.get_node("Signal").position = signal_foot
	for corner: Vector3 in [
		Vector3(-0.28, 0.0, -0.28),
		Vector3(-0.28, 0.0, 0.28),
		Vector3(0.28, 0.0, -0.28),
		Vector3(0.28, 0.0, 0.28),
	]:
		u.check(absf(_survey_floor(signal_foot + corner) - surface) < 0.001, "Signal on stone")
	for x: float in [-0.41, 0.41]:
		for z: float in [-0.55, 0.55]:
			u.check(
					absf(_survey_floor(START + Vector3(x, 0.0, z)) - surface) < 0.001,
					"Tread on stone"
			)
	signpost.get_node("Wash").position = START + Vector3(1.44, surface + 0.008, -0.86)
	signpost.get_node("Wash").show()
	tint = signpost.get_node("Signal").material_override
	spill = signpost.get_node("Wash").material_override
	var world := WorldEnvironment.new()
	depot.glow_enabled = true
	depot.ambient_light_color = Color("7196a1")
	depot.ambient_light_energy = 0.21
	depot.fog_density = 0.008
	depot.fog_light_color = Color("1d3c49")
	depot.glow_hdr_threshold = 1.1
	depot.glow_bloom = 0.01
	depot.tonemap_exposure = 1.0
	depot.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	world.environment = depot
	stage.add_child(world)
	var moon := DirectionalLight3D.new()
	stage.add_child(moon)
	moon.look_at_from_position(START + Vector3(-1.24, 2.65, -0.82), START)
	moon.light_color = Color("b8dafa")
	moon.light_energy = 0.54
	moon.shadow_enabled = true
	moon.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	moon.directional_shadow_max_distance = 16.0
	moon.shadow_blur = 1.7
	moon.shadow_normal_bias = 1.3
	moon.shadow_bias = 0.036
	cabin = _local(START + Vector3(1.7, 2.15, 0.1), Color("ffa15f"), 4.4, 5.65)
	(
			signal_light
	) = _local(
			signpost.get_node("Signal").position + Vector3(0, 1.42, -0.29),
			Color("ff502e"),
			0.75,
			2.75
	)
	_local(START + Vector3(-0.88, 2.85, 1.29), Color("62bcce"), 1.29, 3.95)
	_local(START + Vector3(0.65, 1.5, -1.5), Color("b3dbe1"), 0.46, 2.85)
	_local(START + Vector3(0.75, 0.78, -1.57), Color("ffad70"), 1.28, 1.14)


func _survey_floor(point: Vector3) -> float:
	var hall: MeshInstance3D = track.get_node("Nave")
	var faces: PackedVector3Array = hall.mesh.get_faces()
	var p := hall.to_local(point)
	var hit_y := -99.0
	for i: int in range(0, faces.size(), 3):
		var hit: Variant = Geometry3D.ray_intersects_triangle(
				p + Vector3.UP * 1.3,
				Vector3.DOWN,
				faces[i],
				faces[i + 1],
				faces[i + 2]
		)
		if hit is Vector3:
			hit_y = maxf(hit_y, hit.y)
	return hit_y if hit_y > -0.2 else 0.0


func _sample(n: int, view: String) -> void:
	var f := float(n) + 0.5
	var t := f / 30.0
	var travel := maxf(0.0, (f - 8.5) / 30.0)
	var age := (f - 8.5) / 30.0
	offset = 29.9 + 0.295 * travel * travel
	coach.position.z = offset
	tail.set_shader_parameter(
			&"shade",
			Color(1.0, 0.46, 0.126, 0.72 * (1.0 - smoothstep(53.7, 57.5, offset)))
	)
	track.get_node("Water").position.y = 0.027
	has_clearance = n >= 8
	for material: ShaderMaterial in [track._solid, track._reflection, track._surface, track._steam]:
		material.set_shader_parameter(&"clock", 7.8 + t)
		material.set_shader_parameter(&"go", 1.0 if has_clearance else 0.0)
		material.set_shader_parameter(&"water", 0.027)
		material.set_shader_parameter(&"distance_run", offset - 29.9)
	track._surface.set_shader_parameter(&"nose", offset)
	tint.set_shader_parameter(&"clearance", has_clearance)
	spill.set_shader_parameter(&"clearance", has_clearance)
	spill.set_shader_parameter(&"passage", Vector2(t, 1.0 - smoothstep(1.8, 3.28, t)))
	signal_light.light_color = Color("4affb2") if has_clearance else Color("ff502e")
	signal_light.light_energy = 0.48 - 0.35 * smoothstep(2.6, 4.3, t)
	cabin.position.z = 2.15 + minf(5.15, 0.154 * (offset - 29.9))
	cabin.light_energy = 2.55 * (1.0 - smoothstep(2.65, 8.65, t))
	var progress := f / 8.5
	(
			excursion
	) = (
			CONTACT * progress * (0.72 + 0.28 * progress) if n <= 8
			else CONTACT * exp(-1.55 * age) * cos(5.16 * age) * (1.0 - smoothstep(2.0, 2.75, age))
	)
	var hinge := Transform3D(Basis(Vector3.RIGHT, excursion), PIVOT)
	hinge.origin -= hinge.basis * PIVOT
	rod.transform = hinge * rod_rest
	hammer.transform = hinge * ball_rest
	swing.rotation.x = 0.093 * sin(1.93 * t) * exp(-0.44 * t)
	actor.sample(f)
	_camera(f, view)


func _camera(f: float, view: String) -> void:
	var eye: Vector3
	var point: Vector3
	var mm: float
	var base := actor.origin
	if f < 114.0:
		var u1 := f / 114.0
		eye = base + Vector3(0.36 + u1 * 0.02, 0.76 + 0.20 * u1, -6.15 + 2.58 * u1)
		point = base + Vector3(1.55 - 0.76 * u1, 2.43 - 0.96 * u1, 0.0)
		mm = 32.0
	elif f < 279.0:
		var u2 := (f - 114.0) / 165.0
		eye = base + Vector3(0.52 - 0.012 * u2, 1.52 - 0.20 * u2, -2.61 + 0.17 * u2)
		point = eye + Vector3(0.053 - 0.059 * u2, -0.026 + 0.060 * u2, 1.0)
		mm = 45.0
	else:
		var u3 := (f - 279.0) / 129.0
		var lift := smoothstep(0.31, 0.93, u3)
		eye = base + Vector3(1.38 - 0.89 * lift, 0.91 + 0.58 * lift, -2.95 + 0.02 * u3)
		point = base + Vector3(0.35 - 0.25 * lift, 1.23 + 0.30 * lift, -0.78 + 0.41 * lift)
		mm = 65.0
	if view == "front" or view == "side":
		point = base + Vector3.UP * 1.14
		eye = point + (Vector3.RIGHT if view == "side" else Vector3.FORWARD) * 4.2
		mm = 34.0
	elif view == "toll":
		point = bell.position + Vector3.DOWN * 3.0
		eye = point + Vector3(-0.1, -1.6, -4.4)
		mm = 38.0
	lens.fov = rad_to_deg(2.0 * atan(10.125 / mm))
	lens.look_at_from_position(eye, point, Vector3.UP)


func _record(n: int) -> void:
	var c := lens.position
	var h := actor.joint(&"Head")
	var m: Vector3 = actor.gun.get_node("Muzzle").global_position
	var st := actor.stock
	var mm := 10.125 / tan(deg_to_rad(lens.fov * 0.5))
	var values := PackedFloat64Array(
			[
				n,
				(n + 0.5) / 30.0,
				mm,
				c.x,
				c.y,
				c.z,
				h.x,
				h.y,
				h.z,
				m.x,
				m.y,
				m.z,
				st.x,
				st.y,
				st.z,
				excursion,
				1 if has_clearance else 0,
				offset,
				actor.give,
			]
	)
	var fit := actor.measure(stage)
	values.append_array(fit)
	values.append_array(gauge.record(actor, n))
	var feet_ok := absf(fit[3]) <= 0.01 and absf(fit[7]) <= 0.01
	u.check(feet_ok and maxf(fit[8], fit[9]) <= 0.003, "Boot and wrist %d" % n)
	var hit := absf(gauge.clapper_gap) < 0.003
	u.check(hit == (n == 8) and gauge.clapper_gap > -0.003, "Single strike %d" % n)
	var firm := true
	for i: int in gauge.current.size():
		if i != 4 and i != 11 and gauge.current[i] >= 0.003:
			firm = false
	u.check(firm and gauge.current[11] > 0.003, "Weight bearing, index off %d" % n)
	var line := PackedStringArray()
	for value: float in values:
		line.append("%.8f" % value)
	sample_log.store_line(",".join(line))
