extends "res://tests/cinematics/transit/unit.gd"
## A low, cold platform. The reveal follows a single falling bead,
## then the black band becomes the interrupted line of fire on the kiln.

const RIM := Vector3(12.5, 3.4, 7.692)
const RELEASE := 187.0
const SOLE := Vector3(4.16, 0.225, -10.34)
var water: ShaderMaterial
var heat: ShaderMaterial
var iron: ShaderMaterial
var bead: MeshInstance3D
var drop_source: Vector3
var drift: float
var radius := 0.0
var camera_trace: FileAccess


func set_up(stage: Node3D, camera: Camera3D, part: int, folder: String) -> void:
	super(stage, camera, part, folder)
	if part == 0:
		mount("station")
		_platform()
	else:
		mount("works")
		if part == 1:
			_condensation()


func _platform() -> void:
	field.call(&"frame", eye, 12, 1.0)
	var coach: Node3D = field.get_node("Coach")
	marks["train_z"] = coach.position.z
	if absf(coach.position.z - field.initial_travel - field.exit_travel) > 0.001:
		issues.append("Expected a departed train")
	coach.hide()
	field.get_node("Cloud").hide()
	field.get_node("Vapor").hide()
	water = field.get_node("Water").material_override
	marks["water_y"] = field.get_node("Water").position.y
	player = WARD.new()
	player.start(root, SOLE, PI, out.path_join("walk.csv"))
	var sky := WorldEnvironment.new()
	var night := Environment.new()
	night.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	night.ambient_light_color = Color("7595a9")
	night.ambient_light_energy = 0.21
	night.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	night.tonemap_exposure = 1.0
	night.glow_enabled = true
	night.glow_hdr_threshold = 1.10
	night.glow_bloom = 0.009
	sky.environment = night
	root.add_child(sky)
	var rim := DirectionalLight3D.new()
	root.add_child(rim)
	rim.look_at_from_position(SOLE + Vector3(-1.24, 2.65, 0.82), SOLE)
	rim.light_color = Color("b8dafa")
	rim.light_energy = 0.63
	rim.shadow_enabled = false
	fill(Vector3(4.9, 2.9, -7.72), Color("ffa15f"), 3.7, 4.8)
	fill(Vector3(2.53, 2.7, -10.65), Color("66cce1"), 1.36, 4.6)
	fill(Vector3(2.44, 1.65, -5.95), Color("829fb2"), 0.8, 4.4)


func _condensation() -> void:
	# Only the original steel clamp moves. Its bronze gasket and barrel
	# retain the authored transforms. Survey the lower edge on the mesh.
	var tube: MeshInstance3D = field.get_node("PressureHall/Branches")
	var points: PackedVector3Array = tube.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var low := INF
	for p: Vector3 in points:
		if absf(p.x - RIM.x) < 0.08 and absf(p.z - RIM.z) < 0.041:
			low = minf(low, p.y)
	if absf(low - 2.990) > 0.017:
		issues.append("Unexpected rim height %.5f" % low)
		low = 2.990
	drop_source = Vector3(RIM.x, low, RIM.z)
	marks["lip"] = str(drop_source)
	iron = tube.material_override.duplicate()
	iron.resource_local_to_scene = true
	var ripple := Shader.new()
	var source := iron.shader.code
	var vertex := """
	uniform float tremor = 0.;
	uniform vec3 center;
	void vertex(){
		vec3 d = VERTEX - center;
		if (abs(d.z)<.042 && length(d.xy)>.38 && length(d.xy)<.42) VERTEX.y += tremor;
	"""
	var kiln_return := "EMISSION=ambient*.76+sheen+air;"
	if not source.contains(kiln_return) or not source.contains("void vertex(){"):
		issues.append("Unexpected PressureHall branch shader")
		return
	marks["kiln_lip"] = str(RIM)
	var bounced := """
	// Reflected strip on the original cast lip only, masked to the
	// front-facing part above the bead's neck and modulated by existing wear.
	vec3 local_lip=p-center;
	float lip_radius=length(local_lip.xy);
	float lip_edge=smoothstep(.031,.037,local_lip.z)*(1.-smoothstep(.048,.053,local_lip.z));
	lip_edge*=smoothstep(.363,.377,lip_radius)*(1.-smoothstep(.389,.403,lip_radius));
	lip_edge*=smoothstep(-.382,-.343,local_lip.y);
	float return_light=pow(sat(dot(n,normalize(v+normalize(from_kiln)))),16.)*(.79+.21*hot);
	float polish=(.26+.55*streak+.32*rough)*(.57+.43*ao);
	sheen+=furnace*vec3(.415,.491,.43)*lip_edge*return_light*polish;
	"""
	ripple.code = source.replace("void vertex(){", vertex).replace(
			kiln_return,
			bounced + kiln_return
	)

	iron.shader = ripple
	iron.set_shader_parameter(&"center", RIM)
	tube.material_override = iron
	tube.custom_aabb = tube.mesh.get_aabb().grow(0.003)
	# Reuse the game's seep finish on a private closed droplet. A single
	# attachment and ballistic release replace its repeating shower.
	var original: Shader = load("res://effects/grey_drip/seep.gdshader")
	var local := Shader.new()
	var vs := """
	uniform sampler2D room : hint_screen_texture, repeat_disable, filter_linear;
	uniform float bond=1.;
	void vertex(){
		vec3 q=VERTEX;
		q.xz*=.92-.41*q.y*bond;
		uv=vec2(.29*q.x,q.y);
		NORMAL=normalize(MODELVIEW_NORMAL_MATRIX*vec3(NORMAL.x,NORMAL.y+.21*bond,NORMAL.z));
		VERTEX=(MODELVIEW_MATRIX*vec4(q,1.)).xyz;
		stage=0.; phase=0.; fade=1.; wetting=vec2(0.);
		release=0.; noise_key=.64;
	}
	"""
	# The closed mesh supplies a real front face. Bend the visible dark
	# wall through the bead, picking up a cold skylight and a warm edge.
	var finish := """
		vec3 n=normalize(NORMAL);
		float rim=pow(1.-clamp(dot(n,VIEW),0.,1.),1.63);
		vec3 room_color=texture(room,SCREEN_UV-n.xy*vec2(.019,.032)).rgb;
		float light=pow(max(0.,dot(n,normalize(vec3(-.64,.59,.54)))),28.);
		float amber=pow(max(0.,dot(n,normalize(vec3(.84,-.26,.49)))),12.);
		shade=room_color*.67+reflection.rgb*(.12+.75*rim+.15*glint);
		shade+=vec3(.68,.8,.81)*light+vec3(.46,.21,.10)*amber;
		alpha=.93;
	"""
	local.code = (
			original
			.code
			.left(original.code.find("void vertex()"))
			.replace("cull_disabled", "cull_back")
			+ vs
			+ original
			.code
			.substr(original.code.find("void fragment()"))
			.replace(
					"alpha = glint*(.776+.168*noise_key);",
					finish
			)
	)
	var wet := ShaderMaterial.new()
	wet.resource_local_to_scene = true
	wet.shader = local
	wet.set_shader_parameter(&"reflection", Color("7ed3ec"))
	wet.set_shader_parameter(&"grain", load("res://assets/client/greyline/breakage/Scale.res"))
	var drop := SphereMesh.new()
	drop.radius = 1.0
	drop.height = 2.0
	drop.radial_segments = 24
	drop.rings = 16
	bead = MeshInstance3D.new()
	bead.mesh = drop
	bead.custom_aabb = AABB(Vector3(-1.4, -1.1, -1.4), Vector3(2.8, 2.2, 2.8))
	bead.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	bead.material_override = wet
	root.add_child(bead)


func settle() -> void:
	super()
	if shot > 0:
		var hall: Node3D = field.get_node("PressureHall")
		var mission: Node = field.get_node("Mission")
		if not mission.shut_order.is_empty() or mission.core_state != &"hot":
			issues.append("Expected an unquenched chamber")
		marks["hot"] = mission.core_state
		marks["valves"] = mission.shut_order.size()
		field.get_node("Suspension").hide()
		field.get_node("SteamVeil").hide()
		if shot == 2:
			var kiln: MeshInstance3D = hall.get_node("Kiln")
			heat = kiln.material_override.duplicate()
			heat.resource_local_to_scene = true
			kiln.material_override = heat
		if hall.has_method("_refresh_view"):
			hall.call(&"_refresh_view")


func frame(f: int) -> void:
	super(f)
	var t := f / 30.0
	if shot == 0:
		var drift_z := minf(t / 5.35, 1.0)
		var travel := 2.76 * (drift_z * 1.41 - pow(drift_z, 3.44) * 0.41)
		var at := Vector3(2.60, 1.975, -7.10 + travel)
		var tilt := lerpf(-0.095, -0.072, smoothstep(2.15, 4.63, t))
		tilt += 0.084 * smoothstep(4.24, 6.57, t)
		camera_at(at, at + Vector3(0.53, tilt, -0.848), 35)
		player.walk(t)
		water.set_shader_parameter(&"clock", 14.5 + t)
		key = "head"
		measured = player.joint(&"Head")
		loop = travel
	elif shot == 1:
		var travel := 0.14 * (t / 8.0) + 0.86 * smoothstep(0.0, 8.0, t)
		camera_at(
				Vector3(10.56, 2.07, 9.07).lerp(Vector3(10.85, 2.11, 9.29), travel),
				Vector3(12.5, 3.149, 7.33).lerp(Vector3(12.5, 3.052, 7.48), travel),
				65
		)
		if iron != null:
			_drip(f)
	else:
		var travel := 1.0 - pow(1.0 - minf(t / 4.0, 1.0), 2.0)
		camera_at(
				Vector3(22.94, 2.5, 22.82).lerp(Vector3(23.47, 1.28, 25.08), travel),
				Vector3(17.2, 7.16, 14.0).lerp(Vector3(16.9, 8.03, 14.0), travel),
				40
		)
		if heat != null:
			# One local material changes. The rest of the cast, the lamps,
			# the cable suspension and the iron shutters are still.
			var tide := 0.10 * sin(loop + 0.17) + 0.027 * sin(2.0 * loop + 0.32)
			heat.set_shader_parameter(&"clock", 1.33 + tide)
		key = "kiln"
		measured = Vector3(20.52, 5.4, 18.17)


func _drip(f: int) -> void:
	var fraction := smoothstep(0.0, RELEASE, float(f))
	var final := smoothstep(RELEASE - 20.0, RELEASE, float(f))
	var time := maxf(0.0, (float(f) - RELEASE) / 30.0)
	var tremor := 0.00135 * sin(f * 1.082) * sin(PI * smoothstep(66.0, 192.0, float(f)))
	iron.set_shader_parameter(&"tremor", tremor)
	radius = 0.006 + 0.014 * fraction
	var stretch := 1.04 + 0.33 * fraction + 0.89 * final
	var free := smoothstep(0.0, 0.128, time)
	var scale_y := lerpf(stretch, 1.135, free)
	bead.material_override.set_shader_parameter(&"bond", 1.0 - free)
	var height := radius * scale_y
	var width := radius / sqrt(scale_y) * 1.26
	var offset := radius * stretch - 0.002 + time * 0.07 + 4.905 * time * time - tremor
	bead.position = drop_source - Vector3.UP * offset
	bead.scale = Vector3(width, height, width)
	bead.visible = time < 0.61
	measured = bead.position
	key = "drop"
	loop = tremor
	if f == int(RELEASE):
		marks["release"] = 240 + f
