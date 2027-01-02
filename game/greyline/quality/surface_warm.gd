extends SubViewport
## Isolated Compatibility draws. Borrow the chapter's live materials so the
## program, uniforms and texture handles survive removal of the samples.
## The offline sweep adds one sample outside the point light. No actors,
## scene cameras, scripts or audio sources run in this world.

@export var sample_mesh: QuadMesh
var _plain: Array[Material] = []
var _instanced: Array[Material] = []
var _seen: Array[Dictionary] = [{}, {}]
var _batch: Array[Node] = []
var _canvas: Array[ShaderMaterial] = []
var _skies: Array[ShaderMaterial] = []
static var _files: Array[String] = []
var canvas_draws := 0
var sky_draws := 0
var cached := 0
var pending := 0
var _multi: MultiMesh
var draws := 0
var variants := 0
## Full two-light coverage remains available to the offline shader sweep.
var compact := false
static var _warmed: Dictionary[String, int] = {}
static var _profile := ""
static var _resident: Dictionary[String, Shader] = {}
static var _templates: Dictionary[String, BaseMaterial3D] = {}
static var _staged: Dictionary[String, bool] = {}
var _submitted: Dictionary = {}

const COMPACT_FOLDER := "res://game/greyline/quality/programs"
const FieldShaders := preload("res://game/greyline/quality/field_shaders.gd")


## Pin a file-backed program without holding any chapter ShaderMaterial.
## Runtime shaders and programs carrying default samplers stay transient.
static func _retain(shader: Shader) -> bool:
	var path := shader.resource_path
	if not path.begins_with("res://") or not path.ends_with(".gdshader"):
		return false
	if _resident.get(path) == shader:
		return true
	var rid := shader.get_rid()
	for parameter: Dictionary in RenderingServer.get_shader_parameter_list(rid):
		if parameter.type == TYPE_OBJECT and shader.get_default_texture_parameter(parameter.name) != null:
			return false
	_resident[path] = shader
	_warmed.erase(path)
	return true


func _include(material: Material, instanced: bool) -> void:
	while material != null:
		_queue_surface(material, instanced)
		material = material.next_pass


func _queue_surface(material: Material, instanced: bool) -> void:
	if material == null:
		return
	# Standard materials generate their shader from feature flags. Keep
	# each distinct source rather than guessing keys from texture names.
	var source: Resource = material
	if material is ShaderMaterial and material.shader != null:
		source = material.shader
	if compact and source is Shader and _retain(source):
		if int(_warmed.get(source.resource_path, 0)) & (1 << int(instanced)):
			return
		_submitted[source] = int(_submitted.get(source, 0)) | (1 << int(instanced))
	var group := _seen[int(instanced)]
	if group.has(source):
		return
	group[source] = true
	if instanced:
		_instanced.append(material)
	else:
		_plain.append(material)
	variants += 1


static func _index(folder: String) -> void:
	for name in ResourceLoader.list_directory(folder):
		if name.begins_with("."):
			continue
		var path := folder.path_join(name)
		if name.ends_with("/"):
			_index(path)
		elif name.ends_with(".gdshader"):
			_files.append(path)


func begin_chapter(tier: StringName) -> void:
	compact = true
	var profile := "%s/%s/%s" % [RenderingServer.get_current_rendering_method(), tier, msaa_3d]
	if profile != _profile:
		_profile = profile
		_warmed.clear()


## Include the admitted chapter plus resident HUD and runtime effects.
## Never open a scene or hold its textures to warm a program.
func collect_cached(chapter: int = 0) -> void:
	# Streamed builds retain original shader paths. A resident Shader alone
	# has not submitted either the plain or the MultiMesh render pipeline.
	var planned := {}
	if chapter > 0:
		for chapters: String in FieldShaders.CHAPTERS:
			if str(chapter) in chapters:
				for path: String in FieldShaders.CHAPTERS[chapters]:
					planned[path] = true
		for path: String in planned:
			var shader := load(path) as Shader
			if shader == null:
				pending += 1
				push_error("Missing chapter %d shader %s" % [chapter, path])
				continue
			_queue_shader(shader)
	if _files.is_empty():
		if ResourceLoader.exists(COMPACT_FOLDER + "/interface.gdshader"):
			# The export groups every sky and canvas program in this folder.
			# Avoid enumerating the entire virtual filesystem on first entry.
			_index(COMPACT_FOLDER)
		else:
			for path in ["res://game", "res://effects", "res://assets"]:
				_index(path)
	for path in _files:
		if planned.has(path):
			continue
		var shader := ResourceLoader.get_cached_ref(path) as Shader
		if shader == null or _resident.get(path) == shader:
			continue
		if OS.is_debug_build() and chapter > 0:
			print("FIELD_SHADER_EXTRA ", chapter, " ", path)
		_queue_shader(shader)


func _queue_shader(shader: Shader) -> void:
	cached += 1
	var material := ShaderMaterial.new()
	material.shader = shader
	if shader.get_mode() == Shader.MODE_SPATIAL:
		_include(material, false)
		if shader.resource_path in FieldShaders.INSTANCED:
			_include(material, true)
		return
	if compact and _retain(shader):
		if _warmed.get(shader.resource_path, 0) & 1:
			return
		_submitted[shader] = 1
	match shader.get_mode():
		Shader.MODE_CANVAS_ITEM:
			_canvas.append(material)
		Shader.MODE_SKY:
			_skies.append(material)
		_:
			pending += 1
			return
	variants += 1


func collect_level(branch: Node) -> void:
	_visit_materials(branch, _collect_live)


func _collect_live(material: Material, instanced: bool) -> void:
	while material != null:
		if material is ShaderMaterial:
			_queue_surface(material, instanced)
		material = material.next_pass


func collect(branch: Node) -> void:
	_visit_materials(branch, _include)


## The stager and story cameras draw the chapter independently of the
## weapon proxies. Keep their generated programs alive without resubmitting
## geometry. The SDK key ignores colors, sampler contents and instance IDs.
static func retain_chapter(branch: Node, tier: StringName) -> void:
	var key := "%s/%s" % [branch.scene_file_path, tier]
	if _staged.has(key):
		return
	var materials := {}
	_visit_materials(branch, _collect_base.bind(materials))
	var plan := load("res://addons/gamewave_sdk/assets/shader_warmup_plan.gd") as Script
	var rd := RenderingServer.get_current_rendering_method() != "gl_compatibility"
	for material: BaseMaterial3D in materials:
		var signature: String = plan.material_signature(material, rd)
		if not _templates.has(signature):
			var template: BaseMaterial3D = plan.clone_texture_free_base_material(material, rd)
			template.get_rid()
			_templates[signature] = template
	_staged[key] = true


static func _collect_base(material: Material, _instanced: bool, materials: Dictionary) -> void:
	while material != null:
		if material is BaseMaterial3D:
			materials[material] = true
		material = material.next_pass


static func _visit_materials(branch: Node, visit: Callable) -> void:
	for node: GeometryInstance3D in branch.find_children("*", "GeometryInstance3D", true, false):
		var mesh: Mesh
		var multi := node is MultiMeshInstance3D or node is CPUParticles3D or node is GPUParticles3D
		if node is MeshInstance3D:
			mesh = node.mesh
		elif node is MultiMeshInstance3D and node.multimesh != null:
			mesh = node.multimesh.mesh
		elif node is CPUParticles3D:
			mesh = node.mesh
		visit.call(node.material_overlay, multi)
		if node.material_override != null:
			visit.call(node.material_override, multi)
		elif mesh != null:
			for i in mesh.get_surface_count():
				visit.call(node.get_active_material(i) if node is MeshInstance3D else mesh.surface_get_material(i), multi)
		elif node is GPUParticles3D:
			for i in node.draw_passes:
				var pass_mesh: Mesh = node.get_draw_pass_mesh(i)
				if pass_mesh != null:
					for surface in pass_mesh.get_surface_count():
						visit.call(pass_mesh.surface_get_material(surface), true)


func _place(material: Material, instanced: bool) -> void:
	for depth: float in ([-1.0] if compact else [-1.0, -2.0]):
		var sample: GeometryInstance3D
		if instanced:
			var group := MultiMeshInstance3D.new()
			group.multimesh = _multi
			sample = group
		else:
			var single := MeshInstance3D.new()
			single.mesh = sample_mesh
			sample = single
		sample.material_override = material
		sample.position.z = depth
		add_child(sample)
		_batch.append(sample)


func draw_sky(material: ShaderMaterial) -> void:
	var camera: Camera3D = $Camera
	camera.set_perspective(85.0, 0.05, 4.0)
	var sky := Sky.new()
	sky.radiance_size = Sky.RADIANCE_SIZE_32
	sky.sky_material = material
	camera.environment = Environment.new()
	camera.environment.sky = sky
	camera.environment.background_mode = Environment.BG_SKY
	render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	sky_draws += 1


func place_canvas(material: ShaderMaterial) -> void:
	var plane := ColorRect.new()
	plane.size = size
	plane.material = material
	plane.draw.connect(_draw_visor_shapes.bind(plane))
	add_child(plane)
	_batch.append(plane)


# The first helmet overlay uses both indexed polygons and line primitives.
# A ColorRect alone binds neither GLES3 canvas specialization.
func _draw_visor_shapes(plane: ColorRect) -> void:
	var points := PackedVector2Array([Vector2.ZERO, Vector2(2, 0), Vector2(0, 2)])
	var colors := PackedColorArray([Color.WHITE, Color.WHITE, Color.WHITE])
	plane.draw_polygon(points, colors)
	plane.draw_primitive(points, colors, PackedVector2Array())


func _remaining() -> int:
	return _plain.size() + _instanced.size() + _skies.size() + _canvas.size()


func run(cover: CanvasLayer) -> void:
	_multi = MultiMesh.new()
	_multi.transform_format = MultiMesh.TRANSFORM_3D
	_multi.mesh = sample_mesh
	_multi.instance_count = 1
	_multi.set_instance_transform(0, Transform3D.IDENTITY)
	var film := get_tree().get_first_node_in_group(&"transit_load_budget")
	var mobile := preload("res://game/greyline/quality/mobile_entry.gd").enabled()
	var batch_size := 2 if mobile else 3
	while _remaining() > _skies.size():
		while is_instance_valid(film) and not film.take_load_slice():
			await get_tree().process_frame
			if not is_inside_tree():
				return
		var start := Time.get_ticks_usec()
		var count := 1 if is_instance_valid(film) and film.running else batch_size
		for i in count:
			if not _plain.is_empty():
				_place(_plain.pop_back(), false)
			elif not _instanced.is_empty():
				_place(_instanced.pop_back(), true)
			elif not _canvas.is_empty():
				place_canvas(_canvas.pop_back())
			else:
				break
		render_target_update_mode = SubViewport.UPDATE_ONCE
		await RenderingServer.frame_post_draw
		if not is_inside_tree():
			return
		draws += get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME)
		canvas_draws += get_render_info(Viewport.RENDER_INFO_TYPE_CANVAS, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME)
		if is_instance_valid(cover):
			cover.set_surface_progress(1.0 - float(_remaining()) / variants, variants - _remaining(), variants)
		for sample in _batch:
			sample.free()
		_batch.clear()
		var took := Time.get_ticks_usec() - start
		if mobile:
			# Avoid bouncing straight from a slow cold draw to another large
			# batch. Cached submissions can grow again within a 30 Hz frame.
			if took > 58000:
				batch_size = maxi(1, batch_size / 2)
			elif took < 38000:
				batch_size = mini(6, batch_size + 1)
		else:
			batch_size = 2 if took > 125000 else mini(12, batch_size + 2)
	# Change lens only after geometry samples have been retired.
	while not _skies.is_empty():
		while is_instance_valid(film) and not film.take_load_slice():
			await get_tree().process_frame
			if not is_inside_tree():
				return
		await draw_sky(_skies.pop_back())
		if not is_inside_tree():
			return
		if is_instance_valid(cover):
			cover.set_surface_progress(1.0 - float(_remaining()) / variants, variants - _remaining(), variants)
	# Retain program objects only. Release all borrowed chapter textures.
	if compact:
		for shader: Shader in _submitted:
			var path := shader.resource_path
			if _resident.get(path) == shader:
				_warmed[path] = int(_warmed.get(path, 0)) | int(_submitted[shader])
