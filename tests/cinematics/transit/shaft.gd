extends "res://tests/cinematics/transit/unit.gd"
## The same wet sorting lane leads to a separate, already occupied cage.
## The only live subject at the archive is the existing third copper span.

const FOOTING = preload("res://tests/cinematics/transit/footing.gd")
const TRACK = Vector3(-1.918, 0.0, 52.5)
const LAMP = Vector3(-8.0, 4.861, -43.719)
const CELL_EYE = Vector3(-8.54, 4.418, -42.62)
const ANCHOR = Vector3(-2.9, 0.02, -51.0)
var actor: FOOTING
var plate: ShaderMaterial
var wire: MeshInstance3D
var lowpoint: Vector3


func set_up(stage: Node3D, camera: Camera3D, part: int, folder: String) -> void:
	super(stage, camera, part, folder)
	if part == 2:
		mount("well")
		return
	mount("yard")
	actor = FOOTING.new()
	player = actor
	if part == 0:
		actor.on_track(root, TRACK, out)
		fill(TRACK + Vector3(0.42, 1.1, -0.66), Color("b6cce6"), 0.49, 1.72)
		fill(TRACK + Vector3(-0.83, 0.41, 0.64), Color("e69e60"), 0.65, 1.7)
		fill(TRACK + Vector3(0.76, 0.41, 0.18), Color("c2d4e7"), 0.51, 0.61)
	else:
		actor.start(root, ANCHOR, 0.0, out.path_join("deck.csv"))
		fill(ANCHOR + Vector3(0.88, 2.21, 0.95), Color("acdaee"), 1.74, 3.3)
		fill(ANCHOR + Vector3(-0.98, 2.42, -0.18), Color("f49d50"), 1.77, 3.24)


func settle() -> void:
	super()
	if shot == 0:
		_rings()
	elif shot == 1:
		_cage()
	else:
		_span()


func _rings() -> void:
	var ground: MeshInstance3D = field.get_node("Generated/Navigation/Geometry/YardPad")
	plate = ground.material_override.duplicate()
	var r := Shader.new()
	var front := """
	uniform vec2 ring_center;
	uniform vec2 boot;
	uniform float release_time;
	uniform float weight;
	"""
	var surface := """
	vec2 d=p-ring_center;
	float r=length(d);
	float delay=release_time-r/.362;
	float soot=texture(runoff,p*1.41).r;
	float pool_mask=1.-smoothstep(.31,1.72,r);
	float w=exp(-max(.0,delay)*.94)*smoothstep(0.,.154,delay);
	w*=pool_mask*exp(-r*.73);
	float detail=texture(runoff,p*4.176).r;
	float crest=sin(delay*21.7+1.16*soot+.78*detail)*w;
	float after_wave=sin(delay*38.2+1.91*soot+.74*detail)*w;
	vec2 c=(p-boot)*vec2(6.5,3.58);
	float occlusion=weight*(1.-smoothstep(.63,1.41,length(c)));
	vec3 bias=mat3(VIEW_MATRIX)*vec3(d.x,0.,d.y)/max(.02,r);
	NORMAL=normalize(NORMAL+.104*(crest+.31*after_wave)*bias);
	float stain=clamp(.38+.29*wear.x+.26*soot+.26*wet,.0,1.)*pool_mask;
	float clearance=p.x-ring_center.x+.066+.218*d.y;
	float track=clearance+.044*crest+.016*after_wave+.052*grit.x+.011*detail;
	float ripple=(1.-smoothstep(.004,.037,abs(track)))*(.28+.58*soot+.17*detail);
	EMISSION+=vec3(.69,.36,.096)*ripple*stain*(.84+.23*after_wave);
	EMISSION+=vec3(.052,.154,.216)*stain*pow(max(0.,crest),3.)*(.38+detail);
	EMISSION*=1.-.92*occlusion;
	ALBEDO*=1.-.86*occlusion;
	ROUGHNESS=mix(ROUGHNESS,.17,.43*stain);
	}
	"""
	var original := plate.shader.code
	(
			r.code
	) = (
			original.left(original.rfind("}")).replace("void vertex()", front + "void vertex()")
			+ surface
	)
	plate.shader = r
	plate.set_shader_parameter(&"ring_center", Vector2(actor.toe_ref.x, actor.toe_ref.z))
	ground.material_override = plate
	marks["sole"] = str(actor.toe_ref)
	marks["heel"] = str(actor.heel_ref)
	marks["ripple_start"] = 30
	_survey(eye.global_position, eye.project_position(Vector2(49.0, 251.0), 6.0), "pale_corner")
	_survey(eye.global_position, eye.project_position(Vector2(71.0, 462.0), 6.0), "steel")


func _cage() -> void:
	# Place the two detached leaves at their authored post-break transforms.
	# This is static set dressing in an isolated insert. No mission is run.
	for name_id: String in ["LeafW", "LeafE"]:
		var leaf: Node3D = field.get_node("YardDoor/" + name_id)
		leaf.global_transform = leaf.call(&"open_global_transform")
	var floor_node: MeshInstance3D = field.get_node(
			"Generated/Navigation/Geometry/LiftRoom/LiftDeck"
	)
	var top := floor_node.to_global(floor_node.get_aabb().end)
	if absf(top.y - ANCHOR.y) > 0.001:
		issues.append("LiftDeck datum")
	marks["deck_y"] = top.y
	_contacts(floor_node)
	marks["origin"] = str(ANCHOR)
	marks["cell"] = str(LAMP)
	marks["lamp_geometry"] = field.get_node("NightStation/SortingOffice").visible
	_survey(Vector3(-8.0, 4.33, -40.42), Vector3(-8.0, 4.33, -43.76), "lens")
	_survey(Vector3(-2.36, 1.55, -41.7), Vector3(-2.7, 3.45, -59.2), "envelope")
	_survey(Vector3(-2.36, 1.55, -41.7), Vector3(-5.8, 1.8, -45.32), "post")
	_survey(CELL_EYE, LAMP - Vector3.BACK * 0.04, "upper")
	# Only the private lift camera loses these surfaces. Leave the geometry
	# in place for triangle probes. The field state and lift lamp never change.
	(
			marks["masked"]
	) = ["NightStation/MailTerminal/Returns", "NightStation/MailTerminal/Cage", "Register/Body"]
	for side: String in ["LeafW", "LeafE"]:
		for part: String in ["Plank", "Band_6", "Band_20", "Band_34"]:
			marks["masked"].append("YardDoor/" + side + "/" + part)
	marks["stopped"] = 227
	eye.set_cull_mask_value(20, false)
	for node_path: String in marks["masked"]:
		field.get_node(node_path).layers = 1 << 19


func _occlusion(f: int) -> void:
	# Check the old surface in front and the actual wall or ground beyond.
	var path := "YardDoor/LeafW/"
	var a := eye.global_position
	var ratio := Vector2(eye.get_viewport().size) / Vector2(854.0, 480.0)
	if f == 0:
		var ray := eye.project_ray_normal(Vector2(468.52, 357.41) * ratio)
		_before_after(f, "front", a + ray * 10.0)
		var far_corner := eye.project_ray_normal(Vector2(572.0, 314.0) * ratio)
		_before_after(f, "corner", a + far_corner * 10.0)
	var ring: String = { 0: "Band_34", 45: "Band_20", 60: "Band_6" }.get(f, "")
	if not ring.is_empty():
		var band: MeshInstance3D = field.get_node(path + ring)
		var center := band.to_global(band.get_aabb().get_center())
		_before_after(f, ring, center)
	if f == 80:
		var leaf: MeshInstance3D = field.get_node(path + "Plank")
		var box := leaf.get_aabb()
		var point := leaf.to_global(
				Vector3(box.end.x - 0.02, box.position.y + 0.02, box.get_center().z)
		)
		_before_after(f, "Plank", point)
		var uv := Vector2(473.0, 250.0) * ratio
		_before_after(f, "register", a + eye.project_ray_normal(uv) * 10.0)
	if f in [58, 64]:
		_before_after(f, "helmet", actor.joint(&"Head"))


func _before_after(frame_id: int, site: String, point: Vector3) -> void:
	var origin := eye.global_position
	var label := "F%d_" % (frame_id + 240) + site
	var uv := eye.unproject_position(point)
	marks[label + "_pixel"] = str(uv)
	_survey(origin, origin + origin.direction_to(point) * 40.0, label)
	var best := INF
	var front := ""
	for hit: String in marks[label]:
		var distance: float = marks[label][hit]
		if not marks["masked"].has(hit) and distance < best:
			front = hit
			best = distance
	marks[label + "_exposed"] = front
	if site != "helmet" and front.is_empty():
		issues.append("No original surface retained at " + label)


func _contacts(deck: MeshInstance3D) -> void:
	# A soft contact term on the original iron, at the surveyed soles.
	var pose := actor.measure(root)
	var iron := deck.get_active_material(0).duplicate() as Material
	var contact := ShaderMaterial.new()
	var shade := Shader.new()
	shade.code = """
	shader_type spatial;
	render_mode unshaded,depth_draw_never;
	uniform vec2 foot_r;
	uniform vec2 foot_l;
	varying vec2 pos;
	void vertex(){
		pos=(MODEL_MATRIX*vec4(VERTEX,1.)).xz;
	}
	void fragment(){
		vec2 spread=vec2(2.59,1.54);
		float sole=min(length((pos-foot_r)*spread), length((pos-foot_l)*spread));
		float cast=length((pos-(foot_r+foot_l)*.5-vec2(0.,.17))*vec2(.99,.81));
		float weight=(1.-smoothstep(.32,.93,sole))*.67+(1.-smoothstep(.22,1.25,cast))*.31;
		ALBEDO=vec3(.001,.002,.006);
		ALPHA=weight;
	}
	"""
	contact.shader = shade
	contact.set_shader_parameter(&"foot_r", Vector2(pose[0], pose[2]))
	contact.set_shader_parameter(&"foot_l", Vector2(pose[4], pose[6]))
	iron.next_pass = contact
	deck.material_override = iron
	(
			marks["sole_centres"]
	) = [str(contact.get_shader_parameter(&"foot_r")), str(contact.get_shader_parameter(&"foot_l"))]


func _survey(a: Vector3, b: Vector3, tag: String) -> void:
	var hits: Dictionary = {}
	for node: Node in field.find_children("*", "MeshInstance3D", true, false):
		var box := node as MeshInstance3D
		if box.mesh == null or not box.is_visible_in_tree():
			continue
		var u := box.to_local(a)
		var v := box.to_local(b)
		if box.get_aabb().grow(0.01).intersects_segment(u, v) == null:
			continue
		var tris := box.mesh.get_faces()
		var nearest := INF
		for i: int in range(0, tris.size(), 3):
			var h: Variant = Geometry3D.segment_intersects_triangle(
					u,
					v,
					tris[i],
					tris[i + 1],
					tris[i + 2]
			)
			if h != null:
				nearest = minf(nearest, box.to_global(h).distance_to(a))
		if nearest < INF:
			hits[str(field.get_path_to(box))] = nearest
	marks[tag] = hits


func _span() -> void:
	var mission: Node = field.get_node("Mission")
	var cage: Node3D = field.get_node("Machines/LiftCar")
	if mission.stage != &"descend" or not is_zero_approx(cage.progress()):
		issues.append("Expected upper landing")
	wire = field.get_node("Ruin/Power")
	var geo := wire.mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = geo[Mesh.ARRAY_VERTEX]
	var colors: PackedVector2Array = geo[Mesh.ARRAY_TEX_UV]
	var matched: int = 0
	var corners: int = 0
	var delta := INF
	for i: int in vertices.size():
		var p := vertices[i]
		if absf(colors[i].x - 15.0) > 0.01 or p.y < -2.1:
			continue
		matched += 1
		if p.x < 0.12 or p.x > 7.3:
			corners += 1
		if absf(p.x - 3.715) < delta:
			delta = absf(p.x - 3.715)
			lowpoint = p
	if matched == 0 or corners < 2:
		issues.append("Unidentified copper span")
	marks["copper_vertices"] = matched
	marks["pin_vertices"] = corners
	marks["cable"] = str(wire.to_global(lowpoint))
	plate = wire.material_override.duplicate()
	var reel := Shader.new()
	var copper := """
	uniform float wind;
	void vertex() {
		if(abs(UV.x-15.)<.01 && VERTEX.y>-2.1){
			float s=clamp((VERTEX.x-.12)/7.18,0.,1.);
			float v=wind*sin(s*3.14159265)*step(.121,VERTEX.x)*(1.-step(7.3,VERTEX.x));
			VERTEX.z+=v;
			VERTEX.y+=.48*v;
		}
	"""
	reel.code = plate.shader.code.replace("void vertex() {", copper)
	plate.shader = reel
	wire.material_override = plate
	wire.custom_aabb = wire.mesh.get_aabb().grow(0.151)
	fill(wire.to_global(lowpoint) + Vector3(0.85, 0.97, 1.01), Color("f1b875"), 0.48, 3.58)


func frame(f: int) -> void:
	super(f)
	var t := float(f) / 30.0
	if shot == 0:
		camera_at(Vector3(0.093, 0.607, 51.91), Vector3(-1.918, 0.124, 52.584), 55.0)
		actor.push(root, f)
		measured = actor.toe
		key = "right_toe"
		loop = actor.foot_angle
		if plate != null:
			var contact: Vector3 = actor.toe.lerp(actor.heel, 0.51)
			plate.set_shader_parameter(&"boot", Vector2(contact.x, contact.z))
			plate.set_shader_parameter(&"weight", 1.0 - smoothstep(17.0, 33.0, float(f)))
			plate.set_shader_parameter(&"release_time", t - 1.0)
	elif shot == 1:
		var pass_wall := smoothstep(0.97, 7.54, t)
		var near := Vector3(-2.473, 3.68, -43.53)
		var far := CELL_EYE
		var eye_at := near.lerp(far, pass_wall)
		eye_at.z += 2.77 * smoothstep(0.64, 2.87, t) * (1.0 - smoothstep(4.18, 7.51, t))
		var weight := smoothstep(3.03, 7.32, t)
		var toward := Vector3(
				-3.64,
				0.52 - 0.44 * (eye_at.z - near.z),
				-51.0
		).lerp(LAMP + Vector3(0.127, -0.094, 0.0), weight)
		camera_at(eye_at, toward, 35.0)
		actor.settle_deck(f)
		if marks.has("masked") and f in [0, 45, 58, 60, 64, 80]:
			_occlusion(f)
		measured = actor.joint(&"Head") if t < 3.5 else LAMP
		key = "visor" if t < 3.5 else "cell"
		loop = pass_wall
	else:
		if f <= 120 or not marks.get("locked", false):
			var pan := 1.0 - pow(1.0 - minf(t / 4.0, 1.0), 2.0)
			camera_at(Vector3(5.82, 6.24, 8.21), Vector3(-0.72, 5.83 - 0.38 * pan, 6.93), 32.0)
			marks["locked"] = f >= 120
		if plate != null:
			var arc := 0.092 * sin(loop + 0.036)
			plate.set_shader_parameter(&"wind", arc)
			measured = wire.to_global(lowpoint + Vector3(0.0, 0.48 * arc, arc))
			key = "wire"
