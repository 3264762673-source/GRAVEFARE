extends Node3D
## The tideline is evaluated in film time so pause and backward seek agree.
const TIDE = preload("res://game/induction/south_surf.gdshader")
var _tide := ShaderMaterial.new()
var _shadows: Array[MeshInstance3D] = []


func _ready() -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2(88, 40)
	plane.subdivide_depth = 88
	plane.subdivide_width = 48
	_tide.shader = TIDE
	_mesh(plane, _tide, Vector3(0,0,-9))
	var steel := StandardMaterial3D.new()
	steel.albedo_color = Color("473e37")
	steel.metallic = 0.62
	var ember := StandardMaterial3D.new()
	ember.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ember.albedo_color = Color(3.6,0.87,0.14)
	var box := BoxMesh.new()
	for side: float in [-1.0,1.0]:
		for i in 6:
			var p := Vector3(side*(5.1+i*1.95), 0.43, -3.7-fmod(3.7*i,7.1))
			for j in 3:
				var beam := _mesh(box,steel,p)
				beam.scale = Vector3(0.17,2.1,0.17)
				beam.rotation = Vector3(1.42 if j == 2 else 0.0, side*(0.23+0.37*i), -0.73+j*1.46)
			var post := _mesh(box,steel,p+Vector3(0,0.51,-0.9))
			post.scale = Vector3(0.086,1.93,0.086)
			_mesh(box,ember,post.position+Vector3.UP).scale = Vector3(0.10,0.15,0.10)
	var rng := RandomNumberGenerator.new()
	rng.seed = 213
	var rock := SphereMesh.new()
	rock.radial_segments = 6
	rock.rings = 3
	for i in 62:
		var p := Vector3(rng.randf_range(-6.8,6.8),-0.03,rng.randf_range(-6.5,0.2))
		var pebble := _mesh(rock,steel,p)
		pebble.scale = Vector3(1.6,0.52,1.0)*rng.randf_range(0.04,0.26)
		pebble.rotation.y = rng.randf_range(-PI,PI)
	var disk := CylinderMesh.new()
	disk.top_radius = 0.56
	disk.bottom_radius = 0.56
	disk.height = 0.002
	disk.radial_segments = 14
	var shade := StandardMaterial3D.new()
	shade.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	shade.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	shade.albedo_color = Color("090e18ab")
	for i in 12:
		_shadows.append(_mesh(disk,shade,Vector3.ZERO))


func _mesh(shape: Mesh, material: Material, point: Vector3) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	part.mesh = shape
	part.material_override = material
	part.position = point
	part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(part)
	return part


func frame(seconds: float, flare: float, cast: Array[Node3D]) -> void:
	_tide.set_shader_parameter(&"clock",seconds)
	_tide.set_shader_parameter(&"flash",flare)
	for i in _shadows.size():
		var shadow := _shadows[i]
		shadow.visible = i < cast.size() and cast[i].visible and cast[i].position.z > -7.0
		if shadow.visible:
			var actor := cast[i]
			var down := absf(actor.basis.y.z)
			shadow.position = Vector3(actor.position.x+actor.basis.y.x*0.75,-0.011,actor.position.z+actor.basis.y.z*0.83)
			shadow.scale = Vector3(0.87,1.0,0.75+down*1.12)
