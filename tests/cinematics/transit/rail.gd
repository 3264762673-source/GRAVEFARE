extends "res://tests/cinematics/transit/coach_set.gd"
## The passenger train is never brought into the yard. Its empty window and
## the original broken rail hand off to another world and a smaller vehicle.

var lane: ShaderMaterial
var cart: Node3D
var start: Transform3D
var lamp_positions: Array[Vector3] = []
var drop: Vector2


func set_up(stage: Node3D, camera: Camera3D, part: int, folder: String) -> void:
	super(stage, camera, part, folder)
	if part == 0:
		load_coach("F11", 89, false)
		_single_run()
	elif part == 1:
		load_coach("F10", 119, true)
		_ash()
		_exposed_steel()
	else:
		mount("yard")


func _exposed_steel() -> void:
	# The two ends at z 70 are the original worn railheads of MailRails.
	# The crossing LeafRail and the pipe barrier share the same material,
	# so isolate this casting before changing its reflected sky response.
	var bars: MeshInstance3D = field.get_node("Plant/Yard/MailRails")
	var silver := bars.material_override.duplicate() as ShaderMaterial
	var finish: ShaderInclude = load(
			"res://assets/client/greyline/fittings/cast_enamel.gdshaderinc"
	)
	var source := silver.shader.code
	var include_line := '#include "res://assets/client/greyline/fittings/cast_enamel.gdshaderinc"'
	var splice := "ALBEDO = paint * recess;"
	var entry := "void vertex() {"
	if (
			not source.contains(include_line)
			or not finish.code.contains(splice)
			or not finish.code.contains(entry)
	):
		issues.append("Unknown original rail finish")
		return
	var tip := """
	float end_lip=smoothstep(69.702,69.985,railpoint.z);
	end_lip*=smoothstep(.175,.193,railpoint.y);
	end_lip*=1.-smoothstep(.049,.057,abs(abs(railpoint.x)-.72));
	float bounce=smoothstep(.06,.44,outside.y)*(.39+.17*clarity+.21*cold);
	polish+=vec3(.42,.588,.723)*end_lip*bounce;
	"""
	var railshape := """
	varying vec3 railpoint;
	void vertex() {
		railpoint = VERTEX;
	"""
	var adapted := finish.code.replace(entry, railshape).replace(splice, tip + splice)
	var touched := Shader.new()
	touched.code = source.replace(include_line, adapted)
	silver.shader = touched
	bars.material_override = silver
	var caps: Array[String] = []
	for x: float in [-0.72, 0.72]:
		caps.append(str(bars.to_global(Vector3(x, 0.22, 70.0))))
	marks["crowns"] = caps


func _verify_crowns() -> void:
	# Raycast the exposed top of both crowns against the visible Plant meshes.
	# The depth-of-field lens and atmospheric pass are outside this geometry.
	var plant: Node3D = field.get_node("Plant")
	var bars: MeshInstance3D = plant.get_node("Yard/MailRails")
	var camera := eye.global_position
	var samples: Array[Dictionary] = []
	for side: float in [-0.72, 0.72]:
		var centre := bars.to_global(Vector3(side, 0.22, 69.962))
		var pixel := eye.unproject_position(centre)
		var end := camera + eye.project_ray_normal(pixel) * 8.0
		var front := ""
		var depth := INF
		var local := Vector3.ZERO
		for n: Node in plant.find_children("*", "MeshInstance3D", true, false):
			var mesh := n as MeshInstance3D
			if (
					not mesh.is_visible_in_tree()
					or not (mesh.layers & eye.cull_mask)
					or mesh.mesh == null
			):
				continue
			var a := mesh.to_local(camera)
			var b := mesh.to_local(end)
			if mesh.get_aabb().grow(0.002).intersects_segment(a, b) == null:
				continue
			var tris := mesh.mesh.get_faces()
			for i: int in range(0, tris.size(), 3):
				var hit: Variant = Geometry3D.segment_intersects_triangle(
						a,
						b,
						tris[i],
						tris[i + 1],
						tris[i + 2]
				)
				if hit == null:
					continue
				var distance := mesh.to_global(hit).distance_to(camera)
				if distance < depth:
					front = str(field.get_path_to(mesh))
					depth = distance
					local = hit
		if (
				front != "Plant/Yard/MailRails"
				or local.distance_to(Vector3(side, 0.22, 69.962)) > 0.001
		):
			issues.append("Occluded mail rail at " + str(pixel) + ": " + front + " " + str(local))
		samples.append(
				{ "pixel": str(pixel), "front": front, "metres": depth, "local": str(local) }
		)
	marks["exposed_F479"] = samples


func _single_run() -> void:
	# Keep the source fine beads and wiped ellipse. Replace repeating streams
	# by one rivulet on the right, moving strictly down on the glass.
	var code := pane.shader.code
	var slip := """
	uniform vec2 path;
	uniform float blue;
	"""
	var crest := """
	vec2 delta=uv-path;
	float stream=exp(-150.*abs(delta.x))*smoothstep(0.,.015,delta.y)*(1.-smoothstep(.031,.114,delta.y));
	float run=stream*.26;
	float tail=1.;
	float bead=1.-smoothstep(.003,.011,length(delta*vec2(1.49,.76)));
	"""
	var key_light := """
	float flare=1.-smoothstep(.01,.096,abs(uv.y-1.382-.13*uv.x));
	col+=vec3(.069,.236,.334)*blue*flare*(.48+.52*veil);
	col+=vec3(.18,.41,.53)*bead*(.65+.35*blue);
	col+=vec3(.52,.57,.60)*(1.-smoothstep(.0003,.0021,length(delta-vec2(-.002,.0021))));
	"""
	code = code.left(code.find("vec2 stripe=")) + crest + code.substr(code.find("vec3 wet="))
	code = code.replace("void vertex(){", slip + "void vertex(){")
	code = code.replace("ALBEDO=proof?", key_light + "ALBEDO=proof?")
	var rain := Shader.new()
	rain.code = code
	pane.shader = rain
	pane.set_shader_parameter(&"outside", false)
	pane.set_shader_parameter(&"silver", 0.0)
	marks["intact"] = "Bay0"
	marks["seat"] = str(field.get_node("Seat0").get_aabb())


func _ash() -> void:
	# A handful of cinders fall through the existing volumetric pass.
	# Project each centre onto the camera ray, clipped to first geometry.
	var hot := """
	float mote=0.;
	for (int i=0;i<7;i++){
		float g=float(i);
		float t=max(0.,seconds-4.09-.35*g);
		vec3 c=vec3(3.15+.14*g,1.02-.46*t-.079*t*t,-1.69-.68*sin(4.02*g));
		c.x+=.077*sin(2.61*t+g);
		c.z+=.067*sin(t*3.618+g);
		vec3 delta=c-origin;
		float eye=dot(delta,ray);
		float edge=length(delta-eye*ray);
		float sun=(1.-smoothstep(.36,1.61,t)) * smoothstep(0.,.31,t);
		mote+=sun*step(eye,stop)*(1.-smoothstep(.002,.0075,edge));
	}
	ALBEDO=mix(ALBEDO,vec3(.56,.43,.39),mote);
	ALPHA=max(alpha,.76*mote);
	"""
	var ash := Shader.new()
	ash.code = steam.shader.code.replace("ALPHA = alpha;", hot)
	steam.shader = ash
	optic.set_shader_parameter(&"mm", 0.040)
	optic.set_shader_parameter(&"aperture", 2.38)


func settle() -> void:
	super()
	if shot != 2:
		return
	var mission: Node = field.get_node("Mission")
	cart = field.get_node("Track/Cart")
	start = cart.global_transform
	if (
			mission.s1_thrown
			or mission.s2_thrown
			or cart.is_running()
			or not is_zero_approx(cart.current_speed)
	):
		issues.append("The stopped mail car must precede both switches")
	if not is_equal_approx(cart.progress_m, 4.0):
		issues.append("Unexpected initial track distance")
	marks["mail_progress_m"] = cart.progress_m
	marks["speed_m_s"] = cart.current_speed
	marks["switches"] = [mission.s1_thrown, mission.s2_thrown]
	for id: String in ["LampL", "LampR"]:
		var lamp: MeshInstance3D = cart.get_node(id)
		lamp_positions.append(lamp.global_transform * lamp.get_aabb().get_center())
		marks[id] = str(lamp_positions.back())
		if not lamp.is_visible_in_tree():
			issues.append("Lamp absent")
	var ground: MeshInstance3D = field.get_node("Generated/Navigation/Geometry/YardPad")
	lane = ground.material_override.duplicate()
	lane.resource_local_to_scene = true
	var pavement := Shader.new()
	var light := """
	uniform vec3 bulb_a;
	uniform vec3 bulb_b;
	uniform float phase;
	float mirror_light(vec3 ray,vec3 bulb,float grit,vec3 cam,vec3 floor_pos){
		vec3 q=bulb;
		q.y=-q.y;
		vec3 direction=normalize(q-cam);
		vec3 delta=ray-direction;
		float y=delta.y;
		float x=dot(delta.xz,vec2(direction.z,-direction.x));
		float band=sin(phase+14.*floor_pos.z+3.5*floor_pos.x);
		x+=grit*.021+.0028*band+.0011*sin(2.*phase+31.*floor_pos.x);
		float glint=exp(-3200.*x*x-62.*y*y);
		return glint*(.83+.17*band);
	}
	"""
	var reflected := """
		float glint=mirror_light(ray,bulb_a,grit.x,CAMERA_POSITION_WORLD,world)
			+mirror_light(ray,bulb_b,grit.y,CAMERA_POSITION_WORLD,world);
		EMISSION+=vec3(.94,.453,.142)*glint*wet*distance_gain*grazing;
	}
	"""
	var original := lane.shader.code
	(
			pavement.code
	) = (
			original.left(original.rfind("}")).replace("void vertex()", light + "void vertex()")
			+ reflected
	)
	lane.shader = pavement
	lane.set_shader_parameter(&"bulb_a", lamp_positions[0])
	lane.set_shader_parameter(&"bulb_b", lamp_positions[1])
	ground.material_override = lane


func frame(f: int) -> void:
	super(f)
	var t := f / 30.0
	if shot == 0:
		var rise := 0.08 * t / 8.0 + 0.92 * smoothstep(0.32, 7.82, t)
		var near := Vector3(0.211, 0.853, 1.832)
		var far := Vector3(0.038, 1.12, 1.414)
		var focus := Vector3(0.21, 0.794, 0.254).lerp(Vector3(0.028, 1.094, 0.014), rise)
		camera_at(near.lerp(far, rise), focus, 50.0)
		var fall := smoothstep(3.51, 7.69, t)
		drop = Vector2(0.151 + 0.0035 * sin(8.4 * fall), 1.326 - 0.266 * fall)
		pane.set_shader_parameter(&"path", drop)
		pane.set_shader_parameter(&"blue", 1.0 - 0.94 * smoothstep(4.7, 7.8, t))
		key = "bead"
		measured = Vector3(drop.x, drop.y, 0.014)
		loop = fall
	elif shot == 1:
		var slide := smoothstep(0.0, 6.25, t)
		camera_at(
				Vector3(-1.86, 1.553, -2.536).lerp(Vector3(1.57, 1.352, -0.77), slide),
				Vector3(3.31, 0.726, -3.006).lerp(Vector3(4.81, -0.482, -2.1), slide),
				40.0
		)
		optic.set_shader_parameter(&"focus", lerpf(5.98, 5.2, smoothstep(0.91, 4.18, t)))
		steam.set_shader_parameter(&"seconds", t)
		key = "cut"
		measured = Vector3(4.47, 0.017, -2.705)
		loop = slide
		if f == 239:
			_verify_crowns()
	else:
		if f <= 120 or marks.get("locked", false) == false:
			var raise_by := 1.0 - pow(1.0 - minf(t / 4.0, 1.0), 2.16)
			camera_at(
					Vector3(-2.48, 0.61, 59.66).lerp(Vector3(-4.155, 0.863, 56.72), raise_by),
					Vector3(-0.32, -0.057, 62.44).lerp(Vector3(0.11, 1.49, 65.12), raise_by),
					28.0
			)
			marks["locked"] = f >= 120
		if lane != null:
			if start != cart.global_transform and issues.is_empty():
				issues.append("The mail car shifted")
			lane.set_shader_parameter(&"phase", loop)
			key = "lamp"
			measured = lamp_positions[0]
