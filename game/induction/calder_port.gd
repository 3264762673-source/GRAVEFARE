extends Node3D
## Three staggered districts behind an open railway bridge.
const PLATES: Texture2D = preload("res://assets/v2_hall/textures/v2_iron_albedo.png")
const STONE: Texture2D = preload("res://assets/v2_hall/textures/v2_ashlar_albedo.png")

var _blocks: Array[Transform3D] = []
var _iron: Array[Transform3D] = []
var _gold: Array[Transform3D] = []
var _red: Array[Transform3D] = []
var _fires: Array[ShaderMaterial] = []


func _box(batch: Array[Transform3D], at: Vector3, size: Vector3, angle: float = 0.0) -> void:
	batch.append(Transform3D(Basis(Vector3.BACK,angle).scaled_local(size),at))


func _batch(items: Array[Transform3D], label: StringName, tint: Color) -> void:
	var group := MultiMeshInstance3D.new()
	group.name = label
	var m := MultiMesh.new()
	m.transform_format = MultiMesh.TRANSFORM_3D
	m.mesh = BoxMesh.new()
	m.instance_count = items.size()
	for i in items.size():
		m.set_instance_transform(i,items[i])
	group.multimesh = m
	group.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if label == &"Districts":
		var facade := ShaderMaterial.new()
		facade.shader = preload("res://game/induction/calder_windows.gdshader")
		facade.set_shader_parameter(&"surface_texture", STONE)
		group.material_override = facade
	else:
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = tint
		if label == &"Trusses":
			mat.albedo_texture = PLATES
			mat.uv1_triplanar = true
			mat.uv1_world_triplanar = true
			mat.uv1_scale = Vector3.ONE * 0.64
			mat.albedo_color = tint / Color(0.2884, 0.2702, 0.2607)
		else:
			# Sub-pixel, self-lit harbour markers and clock graduations.
			group.add_to_group(&"scene_surface_exempt")
		group.material_override = mat
	add_child(group)


func _ready() -> void:
	# Suspension cables belong to the full bridge, not this short approach.
	$Access/Suspension.hide()
	var finish: ShaderMaterial = $Access/SolePlates.material_override as ShaderMaterial
	finish.set_shader_parameter(&"surface_texture", PLATES)
	finish.set_shader_parameter(&"shore_plates", true)
	$Access/SolePlates.add_to_group(&"scene_ground")
	$Access/Port.add_to_group(&"scene_surface")
	$Access/Starboard.add_to_group(&"scene_surface")
	var rng := RandomNumberGenerator.new()
	rng.seed = 7213
	for layer in 3:
		var radius := 62.0+layer*33.0
		for i in range(-24-layer*12,25+layer*12):
			var a := i*6.1/radius + layer*.033
			if absf(a)>1.18:
				continue
			var axis := Vector3(sin(a),0,-cos(a))
			var ground := axis*(radius+rng.randf_range(-3,3))
			var w := rng.randf_range(3.8,7.2)
			var h := rng.randf_range(3,13)+layer*rng.randf_range(1,10)
			if i%7 == 2:
				h *= 1.6
			h *= .55+.45*smoothstep(.02,.38,absf(a))
			_box(_blocks,ground+Vector3.UP*(h*.5-1.),Vector3(w,h+2,w))
			for j in 2:
				w *= .68
				_box(_blocks,ground+Vector3.UP*(h+.77),Vector3(w,1.55,w))
				h += 1.55
			if i%3 == 0:
				_box(_iron,ground+Vector3.UP*(h+1.6),Vector3(.14,3.2,.14))
				_box(_red,ground+Vector3.UP*(h+3.2),Vector3.ONE*.24)
	for side: float in [-1.,1.]:
		for i in 12:
			var x := side*(9.+i*5.)
			_box(_iron,Vector3(x,2.2,-44),Vector3(.9,6,1.6))
			_box(_iron,Vector3(x+side*2.5,4.8,-44),Vector3(5.1,.65,1.6))
			_box(_gold,Vector3(x,5.33,-43.5),Vector3(.34,.22,.28))
			for j in 2:
				_box(_iron,Vector3(x+side*1.25,3.62,-44+j*.33),Vector3(3.15,.23,.17),side*.65)
		var foot := Vector3(9*side,5,-44)
		_box(_iron,foot+Vector3.UP*2.75,Vector3(.38,6,.5))
		_box(_red,foot+Vector3.UP*5.85,Vector3.ONE*.52)
		for j in 2:
			_box(_iron,foot+Vector3(-3*side,2.15+j*.56,.1),Vector3(7.6,.26,1),-.625*side)
		for j in 10:
			_box(_gold,foot+Vector3(-.62*j*side,1.+j*.445,.66),Vector3(.18,.14,.1))
	# Breakwater, sheltered freight sheds and steel arch at the approach.
	for side: float in [-1.,1.]:
		for i in 15:
			var x := (6.8+3.45*i)*side
			if i%3 == 0:
				_box(_blocks,Vector3(x+side*3.5,2.7,-23-rng.randf_range(0,4)),Vector3(9,5.5,8))
		_box(_iron,Vector3(5.74*side,2.52,-20.6),Vector3(.72,5.4,.86))
		_box(_gold,Vector3(5.74*side,2.85,-20.1),Vector3(.11,4.4,.12))
		for j in 16:
			var a := (j+.5)*PI/32.
			var arc := Vector3(side*cos(a),sin(a),0)
			_box(_iron,Vector3(0,5,-20.6)+arc*5.75,Vector3(.78,.64,.9),a*side)
			_box(_gold,Vector3(0,5,-20.08)+arc*5.73,Vector3(.10,.48,.11),a*side)
	# Brass clock dial and four pinnacles on the western relay tower.
	var base := Vector3(-24,0,-50)
	_box(_blocks,base+Vector3.UP*9,Vector3(4.8,19,4.8))
	for side: float in [-1.,1.]:
		_box(_iron,base+Vector3(2.34*side,11,2.4),Vector3(.46,22,.45))
		_box(_gold,base+Vector3(2.34*side,12,2.68),Vector3(.085,15,.07))
	for j in 12:
		_box(_iron,base+Vector3.UP*(19+j*.63),Vector3(4.6-j*.38,.68,4.6-j*.38))
	var center := base+Vector3(0,16,2.6)
	_box(_iron,center,Vector3(4.45,4.5,.18))
	for j in 60:
		var a := TAU*j/60.
		_box(_gold,center+Vector3(sin(a)*1.83,cos(a)*1.83,.15),Vector3(.16,.48 if j%5 == 0 else .14,.09),-a)
	_box(_gold,center+Vector3(.54,.48,.2),Vector3(1.55,.15,.1),.72)
	_box(_gold,center+Vector3(-.46,.16,.2),Vector3(1.,.19,.1),-.35)
	for source: Vector3 in [Vector3(-45,0,-31),Vector3(-16,0,-53),Vector3(12,0,-49),Vector3(39,0,-35),Vector3(51,0,-17)]:
		var plume := MeshInstance3D.new()
		plume.name = "Smoke%d" % (_fires.size() + 1)
		plume.add_to_group(&"scene_surface_exempt")
		var smoke := ShaderMaterial.new()
		smoke.shader = preload("res://game/induction/harbour_smoke.gdshader")
		smoke.set_shader_parameter(&"seed",source.x)
		_fires.append(smoke)
		var card := QuadMesh.new()
		var height := 19.0+9.0*sin(source.x)
		card.size = Vector2(height*.84,height)
		card.material = smoke
		plume.mesh = card
		plume.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		plume.position = source + Vector3(-height*.11,height*.5+1.6,0)
		plume.rotation.y = atan2(-source.x,-source.z)
		add_child(plume)
	_batch(_blocks, &"Districts", Color.WHITE)
	_batch(_iron, &"Trusses", Color("152338"))
	_batch(_gold, &"DialLights", Color(1.45, 0.75, 0.26))
	_batch(_red, &"AviationLights", Color(4, 0.045, 0.015))


func frame(t: float) -> void:
	$Access.frame(&"call", fposmod(t,3.2)/3.2,false)
	for smoke in _fires:
		smoke.set_shader_parameter(&"clock",t)
