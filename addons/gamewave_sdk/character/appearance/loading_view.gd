## Internal. Opaque stock avatar used during loading with no equipment sockets.
class_name CharacterLoadingView
extends HeimdallAvatarProvider

const Preparation := preload("res://addons/gamewave_sdk/character/appearance/preparation_queue.gd")
const PartsLoader := preload("res://addons/gamewave_sdk/character/appearance/heimdall/parts_loader.gd")
const _TINT_SHADER := preload("res://addons/gamewave_sdk/character/appearance/heimdall/parts_tint.gdshader")
const _WARMUP_KEY := &"_gamewave_character_loading_drawn"
const _WARMUP_MATERIAL_KEY := &"_gamewave_character_loading_material"
const _WARMUP_DEADLINE_MS := 500
const _PENDING_MOTIONS := [
	"idle", "walk", "run", "jump", "fall", "land",
	"wave_forward", "dance", "punch", "death",
]

var _preparation_priority := 0
var _generation := 0
var _loader: CharacterAssetLoader
var _pinned_path := ""
var _pending_seek := -1.0
var _ready_for_motion := false
var _placeholder_visual: Node3D

static func _prefetch() -> void:
	pass

static func _prefetch_pending() -> bool:
	return false

# Best effort during client entry. The viewport is never composited over
# the game. Only a completed draw counts, and startup does not wait on us.
static func _warmup(host: Node, wanted: Callable) -> bool:
	if not is_instance_valid(host) or not host.is_inside_tree() or not wanted.is_valid() or not wanted.call():
		return false
	if not is_instance_valid(host) or not host.is_inside_tree():
		return false
	var tree := host.get_tree()
	if tree == null:
		return false
	if tree.has_meta(_WARMUP_KEY):
		return tree.get_meta(_WARMUP_KEY) == "drawn"
	tree.set_meta(_WARMUP_KEY, "pending")
	var deadline := Time.get_ticks_msec() + _WARMUP_DEADLINE_MS
	var drawn := false
	var opaque: StandardMaterial3D
	if _can_warmup(wanted, deadline) and is_instance_valid(host) and host.is_inside_tree():
		var viewport := SubViewport.new()
		viewport.name = &"CharacterLoadingWarmup"
		viewport.size = Vector2i(48, 48)
		var warmup_world := World3D.new()
		var host_viewport := host.get_viewport()
		var world := host_viewport.find_world_3d() if host_viewport != null else null
		if world != null:
			warmup_world.environment = world.environment
		viewport.world_3d = warmup_world
		viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
		host.add_child(viewport)
		var light := _warmup_light(host)
		viewport.add_child(light)
		var camera := Camera3D.new()
		camera.position = Vector3(0, 1.5, 5)
		camera.projection = Camera3D.PROJECTION_ORTHOGONAL
		camera.size = 4.0
		viewport.add_child(camera)
		camera.make_current()
		opaque = _add_warmup_material_samples(viewport, light.shadow_enabled)
		_add_warmup_skin_samples(viewport, opaque)
		var skip_retired := func() -> void:
			if is_instance_valid(viewport) and not _can_warmup(wanted, deadline):
				viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
		RenderingServer.frame_pre_draw.connect(skip_retired, CONNECT_ONE_SHOT)
		viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
		while _can_warmup(wanted, deadline) and is_instance_valid(viewport):
			await tree.process_frame
			if not is_instance_valid(viewport):
				break
			drawn = viewport.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME) > 0
			if drawn:
				break
		if RenderingServer.frame_pre_draw.is_connected(skip_retired):
			RenderingServer.frame_pre_draw.disconnect(skip_retired)
		if is_instance_valid(viewport):
			viewport.queue_free()
	if drawn:
		tree.set_meta(_WARMUP_KEY, "drawn")
		# Keep the warmed StandardMaterial shader alive until the tree exits.
		tree.set_meta(_WARMUP_MATERIAL_KEY, opaque)
	else:
		tree.remove_meta(_WARMUP_KEY)
	return drawn

# Match the world lighting where it is already present. Limit the search to
# nearby scene nodes so speculation cannot walk a large map hierarchy.
static func _warmup_light(host: Node) -> DirectionalLight3D:
	var light := DirectionalLight3D.new()
	light.rotation_degrees.x = -50
	var host_viewport := host.get_viewport()
	if host_viewport == null:
		return light
	var scene := host.get_parent()
	if scene == null:
		return light
	var parents: Array[Node] = [scene]
	for child: Node in scene.get_children().slice(0, 32):
		if child is Node3D:
			parents.append(child)
	for parent: Node in parents:
		for child: Node in parent.get_children().slice(0, 32):
			var source := child as DirectionalLight3D
			if source == null or not source.shadow_enabled or not source.is_visible_in_tree() or source.get_viewport() != host_viewport:
				continue
			light.rotation = source.global_rotation
			light.shadow_enabled = true
			light.directional_shadow_mode = source.directional_shadow_mode
			light.directional_shadow_blend_splits = source.directional_shadow_blend_splits
			light.directional_shadow_max_distance = source.directional_shadow_max_distance
			return light
	return light

# Use lightweight procedural skinned triangles for the common opaque and tinted
# variants. No bundled or downloaded avatar is needed to compile their shaders.
static func _add_warmup_material_samples(viewport: SubViewport, shadows: bool) -> StandardMaterial3D:
	var image := Image.create(2, 2, false, Image.FORMAT_RGBA8)
	image.fill(Color.WHITE)
	var sample_texture := ImageTexture.create_from_image(image)
	var opaque := StandardMaterial3D.new()
	opaque.cull_mode = BaseMaterial3D.CULL_DISABLED
	opaque.roughness = 0.8
	opaque.albedo_texture = sample_texture
	var tint := ShaderMaterial.new()
	tint.shader = _TINT_SHADER
	tint.set_shader_parameter("source_texture", sample_texture)
	var skeleton := Skeleton3D.new()
	skeleton.add_bone("Sample")
	viewport.add_child(skeleton)
	var skin := Skin.new()
	skin.add_bind(0, Transform3D.IDENTITY)
	for i in 2:
		var instance := MeshInstance3D.new()
		instance.mesh = _warmup_skin_triangle(false)
		instance.position = Vector3(-0.6 if i == 0 else 0.6, 1.35, 0.5)
		instance.skin = skin
		instance.skeleton = NodePath("..")
		instance.material_override = opaque if i == 0 else tint
		if shadows:
			instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		skeleton.add_child(instance)
	return opaque

# Compatibility compiles separate skinning shaders for eight weights and for
# blend shapes. A triangle exercises each layout without copying an avatar.
static func _add_warmup_skin_samples(viewport: SubViewport, material: Material) -> void:
	var skeleton := Skeleton3D.new()
	skeleton.add_bone("Sample")
	viewport.add_child(skeleton)
	var skin := Skin.new()
	skin.add_bind(0, Transform3D.IDENTITY)
	for with_blend_shape: bool in [false, true]:
		var instance := MeshInstance3D.new()
		instance.mesh = _warmup_skin_triangle(with_blend_shape)
		instance.position = Vector3(0.4 if with_blend_shape else -0.4, 2.85, 0.5)
		instance.skin = skin
		instance.skeleton = NodePath("..")
		instance.material_override = material
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		skeleton.add_child(instance)

static func _warmup_skin_triangle(with_blend_shape: bool) -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3.ZERO, Vector3(0, 0.3, 0), Vector3(0.3, 0, 0)])
	arrays[Mesh.ARRAY_NORMAL] = PackedVector3Array([Vector3.BACK, Vector3.BACK, Vector3.BACK])
	arrays[Mesh.ARRAY_TANGENT] = PackedFloat32Array([1, 0, 0, 1, 1, 0, 0, 1, 1, 0, 0, 1])
	var mesh := ArrayMesh.new()
	var shapes: Array[Array] = []
	if with_blend_shape:
		mesh.add_blend_shape(&"Sample")
		shapes.append(arrays.duplicate())
	arrays[Mesh.ARRAY_TEX_UV] = PackedVector2Array([Vector2.ZERO, Vector2(0, 1), Vector2(1, 0)])
	var bones := PackedInt32Array()
	var weights := PackedFloat32Array()
	bones.resize(24)
	weights.resize(24)
	for vertex in 3:
		weights[vertex * 8] = 1.0
	arrays[Mesh.ARRAY_BONES] = bones
	arrays[Mesh.ARRAY_WEIGHTS] = weights
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, shapes, {}, Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS)
	return mesh

static func _can_warmup(wanted: Callable, deadline: int) -> bool:
	return wanted.is_valid() and wanted.call() and Time.get_ticks_msec() < deadline

func _ready() -> void:
	_install_placeholder_visual()
	_load_cdn_default()

func _exit_tree() -> void:
	_generation += 1
	if is_instance_valid(_loader):
		_loader.cancel()
	if not _pinned_path.is_empty():
		var p := _pinned_path
		_pinned_path = ""
		CharacterAssetLoader._unpin_cache_file(p)

func _install_placeholder_visual() -> void:
	if is_instance_valid(_placeholder_visual) or _scene_root != null:
		return
	var visual := Node3D.new()
	visual.name = &"ProceduralPlaceholder"
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.76, 0.81, 0.86, 1.0)
	material.roughness = 0.85
	material.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	# Simple grounded humanoid silhouette (~2.9 units tall, no sockets).
	var parts := [
		["Head", SphereMesh.new(), Vector3(0.32, 0.34, 0.32), Vector3(0.0, 2.48, 0.0)],
		["Torso", CapsuleMesh.new(), Vector3(0.42, 0.56, 0.28), Vector3(0.0, 1.66, 0.0)],
		["LeftArm", CapsuleMesh.new(), Vector3(0.14, 0.48, 0.14), Vector3(-0.56, 1.64, 0.0)],
		["RightArm", CapsuleMesh.new(), Vector3(0.14, 0.48, 0.14), Vector3(0.56, 1.64, 0.0)],
		["LeftLeg", CapsuleMesh.new(), Vector3(0.17, 0.54, 0.17), Vector3(-0.20, 0.56, 0.0)],
		["RightLeg", CapsuleMesh.new(), Vector3(0.17, 0.54, 0.17), Vector3(0.20, 0.56, 0.0)],
	]
	for spec: Array in parts:
		var mesh_instance := MeshInstance3D.new()
		mesh_instance.name = StringName(spec[0])
		var mesh: PrimitiveMesh = spec[1]
		var size: Vector3 = spec[2]
		if mesh is SphereMesh:
			mesh.radius = size.x
			mesh.height = size.y * 2.0
		elif mesh is CapsuleMesh:
			mesh.radius = size.x
			mesh.height = size.y * 2.0
		mesh_instance.mesh = mesh
		mesh_instance.position = spec[3]
		mesh_instance.material_override = material
		visual.add_child(mesh_instance)
	_placeholder_visual = visual
	add_child(visual)

func _remove_placeholder_visual() -> void:
	if is_instance_valid(_placeholder_visual):
		if _placeholder_visual.get_parent() == self:
			remove_child(_placeholder_visual)
		_placeholder_visual.free()
	_placeholder_visual = null

func supports_motion(motion: String) -> bool:
	if not _ready_for_motion:
		return motion in _PENDING_MOTIONS
	return super.supports_motion(motion)

func play_motion(action: String) -> void:
	_gait = action.trim_prefix("gw:")
	if not _ready_for_motion or _player == null or not _animations.has(_gait):
		return
	super.play_motion(action)

func seek_motion(seconds: float) -> void:
	_pending_seek = seconds
	if not _ready_for_motion or _player == null:
		return
	super.seek_motion(seconds)

func _current_load(generation: int) -> bool:
	return generation == _generation and is_inside_tree() and not is_queued_for_deletion()

func _load_cdn_default() -> void:
	_generation += 1
	var generation := _generation
	var description := _download_description()
	if description == null:
		return
	var def := _game_definition if _game_definition != null else CharacterDefinition.new()
	var queue := Preparation.for_tree(get_tree())
	var wanted := _current_load.bind(generation)
	# Always route through CharacterAssetLoader so runtime host/allowlist authorization
	# is enforced consistently before reusing any decoded process cache entry.
	_loader = CharacterAssetLoader.new()
	_loader._priority = _preparation_priority
	_loader._retry_transient = true
	add_child(_loader)
	var path := await _loader.fetch(description, def)
	if _current_load(generation) and not path.is_empty():
		_pinned_path = path
		CharacterAssetLoader._pin_cache_file(path)
	if is_instance_valid(_loader):
		_loader._release_held_pin()
		_loader.queue_free()
		_loader = null
	if not _current_load(generation) or path.is_empty():
		return
	var scene := await PartsLoader._prepare_model(queue, path, true, description.asset_sha256, wanted, _preparation_priority)
	if _pinned_path == path:
		_pinned_path = ""
		CharacterAssetLoader._unpin_cache_file(path)
	if not _current_load(generation) or scene == null:
		return
	var model := await queue.on_frame(func() -> Node3D: return scene.instantiate() as Node3D, wanted, _preparation_priority) as Node3D
	if not _current_load(generation) or model == null:
		if model != null:
			model.free()
		return
	_stage_downloaded(model, description, def)
	if _scene_root != null:
		_scene_root.visible = false
	_prepare_downloaded_rig()
	var fitted := await _fit_downloaded_rig(queue, wanted, _preparation_priority)
	if not _current_load(generation):
		return
	await queue.on_frame(_finish_loading_rig.bind(description, fitted), wanted, _preparation_priority)

func _attach_sockets(_skeleton: Skeleton3D) -> void:
	# CharacterLoadingView never exposes equipment sockets; skip creating unused BoneAttachment3D nodes.
	pass

func _finish_loading_rig(description: CharacterDescription, fitted: AnimationLibrary) -> void:
	_remove_placeholder_visual()
	_finish_downloaded_rig(description, fitted)
	if _scene_root != null:
		_scene_root.visible = true
	# CharacterLoadingView never exposes equipment sockets.
	_attachments.clear()
	_ready_for_motion = true
	if not _gait.is_empty() and supports_motion(_gait):
		play_motion(_gait)
		if _pending_seek >= 0.0:
			super.seek_motion(_pending_seek)
	elif _animations.has("idle"):
		play_motion("idle")
	set_movement_speed(_speed)
