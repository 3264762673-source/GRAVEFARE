extends Node3D
## The tideline is evaluated in film time so pause and backward seek agree.
const TIDE = preload("res://game/induction/south_surf.gdshader")
var _tide := ShaderMaterial.new()
var _shadows: Array[MeshInstance3D] = []


func _ready() -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2(320, 184)
	plane.subdivide_depth = 368
	plane.subdivide_width = 234
	_tide.shader = TIDE
	_tide.set_shader_parameter(&"dune",preload("res://assets/v2_bastion/library/sand/color.jpg"))
	_tide.set_shader_parameter(&"dune_n",preload("res://assets/v2_bastion/library/sand/normal.jpg"))
	_tide.set_shader_parameter(&"dune_r",preload("res://assets/v2_bastion/library/sand/roughness.jpg"))
	_tide.set_shader_parameter(&"chop",preload("res://game/induction/ocean-normal.png"))
	_tide.set_shader_parameter(&"shingle",preload("res://assets/v2_reliquary/library/riverbed/pebble-color.jpg"))
	_tide.set_shader_parameter(&"shingle_n",preload("res://assets/v2_reliquary/library/riverbed/pebble-normal.jpg"))
	_mesh(plane, _tide, Vector3(0,0,-9))
	var steel := StandardMaterial3D.new()
	steel.albedo_color = Color("473e37")
	steel.metallic = 0.04
	steel.roughness = 0.58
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
	var disk := PlaneMesh.new()
	disk.size = Vector2(1.65,1.65)
	var shade := ShaderMaterial.new()
	shade.shader = preload("res://game/induction/contact_patch.gdshader")
	for i in 13:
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
		var actor: Node3D = cast[i] if i < 12 else $"../Ward"
		shadow.visible = actor.visible and actor.position.z > -8.0
		if shadow.visible:
			var down := absf(actor.basis.y.z)
			shadow.position = Vector3(actor.position.x+actor.basis.y.x*0.75,-0.011,actor.position.z+actor.basis.y.z*0.83)
			shadow.scale = Vector3(0.87,1.0,0.75+down*1.12)
