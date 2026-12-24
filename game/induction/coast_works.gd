extends Node3D
## Fixed shoreline construction in Defence coordinates. One draw per finish
## and primitive, shared across the entire frontage.
enum Finish { STEEL, BRASS, BASALT, COPING, RUBBER, GLASS, HALO, PAINT, MASONRY, STOP, CONTACT }
var _groups: Dictionary = {}
var _materials: Array[Material] = []


func _metal(tint: Color, metal: float, rough: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = tint
	m.metallic = metal
	m.roughness = rough
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return m


func _fitting(tint: Color, metal: float, rough: float) -> StandardMaterial3D:
	# The centre of a single sheet contains oxidation and scoring without
	# plate joints across the small nuts, brass collars and ladder treads.
	var finish: StandardMaterial3D = _metal(tint / Color(0.2991, 0.2564, 0.2293), metal, rough)
	finish.albedo_texture = preload("res://assets/v2_hall/textures/v2_iron_albedo.png")
	finish.uv1_offset = Vector3(0.0625, 0.0625, 0)
	finish.uv1_scale = Vector3(0.375, 0.375, 1)
	return finish


func _ready() -> void:
	var steel := _metal(Color("c0cbd2"),.64,.47)
	steel.albedo_texture = preload("res://assets/v2_hall/textures/v2_iron_albedo.png")
	steel.normal_enabled = true
	steel.normal_texture = preload("res://assets/v2_hall/textures/v2_iron_normal.png")
	steel.normal_scale = .55
	steel.uv1_triplanar = true
	steel.uv1_world_triplanar = true
	steel.uv1_scale = Vector3.ONE*.64
	var stone := _metal(Color("acb4c2"),.0,.85)
	stone.albedo_texture = preload("res://assets/v2_hall/textures/v2_ashlar_albedo.png")
	stone.normal_texture = preload("res://assets/v2_hall/textures/v2_ashlar_normal.png")
	stone.normal_enabled = true
	stone.uv1_triplanar = true
	stone.uv1_world_triplanar = true
	stone.uv1_scale = Vector3.ONE*.285
	var coping := _metal(Color("c8c6be"),.0,.71)
	coping.albedo_texture = preload("res://assets/v2_foundry/library/rock/color.jpg")
	coping.normal_enabled = true
	coping.normal_texture = preload("res://assets/v2_foundry/library/rock/normal.jpg")
	coping.uv1_triplanar = true
	coping.uv1_world_triplanar = true
	var lens := ShaderMaterial.new()
	lens.shader = preload("res://game/induction/harbour_lens.gdshader")
	var halo := ShaderMaterial.new()
	halo.shader = preload("res://game/induction/harbour_halo.gdshader")
	var wall := ShaderMaterial.new()
	wall.shader = preload("res://game/induction/quay_masonry.gdshader")
	wall.set_shader_parameter(&"blocks",stone.albedo_texture)
	wall.set_shader_parameter(&"joints",stone.normal_texture)
	wall.set_shader_parameter(&"grit",coping.albedo_texture)
	var red := _metal(Color("fa2e12"),.26,.2)
	red.emission_enabled = true
	red.emission = Color(1,.016,.002)
	red.emission_energy_multiplier = 2.6
	var patch := ShaderMaterial.new()
	patch.shader = preload("res://game/induction/contact_patch.gdshader")
	_materials = [
		steel, _fitting(Color("bd8245"), 0.7, 0.35), stone, coping,
		_metal(Color("20232a"), 0.18, 0.76), lens, halo,
		_fitting(Color("ca862e"), 0.34, 0.57), wall, red, patch
	]
	for side: float in [-1.,1.]:
		for i in 7:
			var pos := Vector3(side*(5.46+i*2.48),.56,-4.38-fmod(3.7*i,5.1))
			_cross(pos,side*(.22+sin(i*3.71)*.39),i)
			if i%2 == 0:
				_lantern(pos+Vector3(side*.81,-.6,.41),1.45+.16*cos(i*2.3))
		_wall(side)
		_stop_signal(side)
	for k: int in _groups:
		_pack(k,_groups[k])
	_groups.clear()


func _part(m: int, p: Vector3, size: Vector3, rot: Basis = Basis.IDENTITY, round_part: bool = false) -> void:
	var key := m + (16 if round_part else 0)
	if not _groups.has(key):
		_groups[key] = []
	_groups[key].append(Transform3D(rot.scaled_local(size),p))


func _pack(k: int, parts: Array) -> void:
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	if k >= 16:
		var drum := CylinderMesh.new()
		drum.top_radius = .5
		drum.bottom_radius = .5
		drum.height = 1.
		drum.radial_segments = 16
		drum.rings = 0
		batch.mesh = drum
	elif k == Finish.HALO:
		var card := QuadMesh.new()
		card.size = Vector2(1.65,1.65)
		batch.mesh = card
	elif k == Finish.CONTACT:
		var patch := PlaneMesh.new()
		patch.size = Vector2.ONE
		batch.mesh = patch
	else:
		batch.mesh = BoxMesh.new()
	batch.instance_count = parts.size()
	for i in parts.size():
		batch.set_instance_transform(i,parts[i])
	var group := MultiMeshInstance3D.new()
	group.multimesh = batch
	group.material_override = _materials[k%16]
	if k%16 in [Finish.GLASS,Finish.HALO,Finish.CONTACT,Finish.STOP]:
		group.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(group)


func _cross(at: Vector3, yaw: float, index: int) -> void:
	_part(Finish.CONTACT,Vector3(at.x,-.014,at.z),Vector3(2.43,1,1.35),Basis(Vector3.UP,yaw))
	var axis := Basis(Vector3.UP,yaw)*Basis(Vector3.FORWARD,.09*sin(index*2.))
	# Flanged rails with a riveted gusset on either side of the junction.
	for i in 3:
		var b := axis*Basis(Vector3.BACK,-.78 if i == 0 else .78)
		if i == 2:
			b = axis*Basis(Vector3.RIGHT,1.24)
		var length := 2.13+.15*sin(index*2.12+i)
		_part(Finish.STEEL,at,Vector3(.15,length,.043),b)
		for sign_y: float in [-1.,1.]:
			_part(Finish.STEEL,at+b.x*.087*sign_y,Vector3(.028,length,.17),b)
			if i < 2:
				_part(Finish.STEEL,at+b.y*sign_y*length*.49,Vector3(.2,.042,.17),b)
		if i < 2 and index%3 != 2:
			for j in 2:
				_part(Finish.PAINT,at+b.y*(length*.5-.12-j*.107),Vector3(.204,.044,.174),b)
	for face: float in [-1.,1.]:
		var center := at+axis.z*face*.115
		_part(Finish.STEEL,center,Vector3(.45,.37,.056),axis)
		for x: float in [-.15,.15]:
			for y: float in [-.114,.114]:
				_part(Finish.BRASS,center+axis*Vector3(x,y,face*.038),Vector3(.052,.038,.052),axis*Basis(Vector3.RIGHT,PI*.5),true)


func _ring(p: Vector3, y: float, d: float, h: float, finish: int) -> void:
	_part(finish,p+Vector3.UP*y,Vector3(d,h,d),Basis.IDENTITY,true)


func _lantern(p: Vector3, h: float) -> void:
	if p.y<.0:
		_part(Finish.CONTACT,Vector3(p.x,-.012,p.z),Vector3(1.26,1,1.21))
	_ring(p,.04,.54,.4,Finish.BASALT)
	_ring(p,.25,.43,.065,Finish.STEEL)
	_ring(p,h*.5,.134,h,Finish.STEEL)
	_ring(p,.43,.23,.34,Finish.STEEL)
	for y: float in [.3,.62,h-.31,h-.18]:
		_ring(p,y,.245 if y<.7 else .177,.038,Finish.BRASS)
	_ring(p,h-.135,.305,.11,Finish.STEEL)
	_ring(p,h+.035,.226,.26,Finish.GLASS)
	for i in 6:
		var a := TAU*i/6.
		_part(Finish.STEEL,p+Vector3(sin(a)*.133,h+.04,cos(a)*.133),Vector3(.017,.29,.017))
	for y: float in [-.079,.056,.161]:
		_ring(p,h+y,.278,.017,Finish.BRASS)
	_ring(p,h+.20,.36,.065,Finish.STEEL)
	_ring(p,h+.255,.245,.056,Finish.STEEL)
	_ring(p,h+.292,.105,.044,Finish.BRASS)
	_part(Finish.HALO,p+Vector3.UP*(h+.04),Vector3.ONE)


func _wall(side: float) -> void:
	for i in 16:
		var x := side*(7.37+3.46*i)
		_part(Finish.MASONRY,Vector3(x,1.28,15.8),Vector3(3.44,3.15,1.35))
		_part(Finish.COPING,Vector3(x,2.93,15.77),Vector3(3.43,.24,1.64))
		_part(Finish.COPING,Vector3(x,.23,14.97),Vector3(3.45,.66,.7))
		_part(Finish.STEEL,Vector3(x,3.52,15.7),Vector3(3.47,.058,.062))
		_part(Finish.STEEL,Vector3(x,3.94,15.7),Vector3(3.47,.08,.08))
		for dx: float in [-1.66,0.]:
			_part(Finish.STEEL,Vector3(x+dx,3.48,15.7),Vector3(.085,.98,.085))
		var rib := Vector3(x-side*1.51,1.36,14.72)
		_part(Finish.COPING,rib,Vector3(.53,3.21,.75),Basis(Vector3.RIGHT,.18))
		_part(Finish.STEEL,rib+Vector3(0,.14,-.41),Vector3(.28,2.58,.09),Basis(Vector3.RIGHT,.18))
		for y: float in [.76,1.23,2.16]:
			_part(Finish.BRASS,Vector3(rib.x,y,14.23+.18*(y-1.36)),Vector3(.12,.09,.12),Basis(Vector3.RIGHT,PI*.5),true)
		if i%4 == 1:
			for offset: float in [-.31,.31]:
				_part(Finish.STEEL,Vector3(x+offset,1.93,14.43),Vector3(.07,3.7,.09))
			for j in 12:
				_part(Finish.PAINT,Vector3(x,.29+j*.294,14.42),Vector3(.66,.058,.06))
		if i%2 == 0:
			_lantern(Vector3(x,2.36,14.73),.87)
			_part(Finish.STEEL,Vector3(x,2.34,14.89),Vector3(.65,.16,.94))


func _stop_signal(side: float) -> void:
	var root := Vector3(3.21*side,0,13.9)
	_ring(root,.20,.66,.55,Finish.BASALT)
	_ring(root,1.7,.17,3.15,Finish.STEEL)
	for y: float in [.5,.67,2.56]:
		_ring(root,y,.26,.085,Finish.BRASS)
	var plate := root+Vector3(0,3.12,-.12)
	_part(Finish.RUBBER,plate,Vector3(.63,1.19,.19))
	var axis := Basis(Vector3.RIGHT,PI*.5)
	for j in 2:
		var hub := plate+Vector3(0,.277-.56*j,-.124)
		_part(Finish.STEEL,hub,Vector3(.54,.114,.54),axis,true)
		_part(Finish.BRASS,hub+Vector3.FORWARD*.066,Vector3(.445,.041,.445),axis,true)
		_part(Finish.STOP if j == 0 else Finish.RUBBER,hub+Vector3.FORWARD*.1,Vector3(.37,.06,.37),axis,true)
		for k in 10:
			var a := PI*(k+.5)/10.
			_part(Finish.STEEL,hub+Vector3(.26*cos(a),.26*sin(a),-.18),Vector3(.034,.09,.35),Basis(Vector3.BACK,a))
