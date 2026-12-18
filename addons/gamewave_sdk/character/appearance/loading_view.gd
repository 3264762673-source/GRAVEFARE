## Internal. Opaque stock avatar used during loading with no equipment sockets.
class_name CharacterLoadingView
extends HeimdallAvatarProvider

const _TINT_SHADER := preload("res://addons/gamewave_sdk/character/appearance/heimdall/parts_tint.gdshader")
const _WARMUP_KEY := &"_gamewave_character_loading_drawn"
const _WARMUP_MATERIAL_KEY := &"_gamewave_character_loading_material"
const _WARMUP_DEADLINE_MS := 500
static var _packed_model: PackedScene
static var _prefetching := false

static func _prefetch() -> void:
	if _packed_model == null and not _prefetching and OS.has_feature("threads") and ResourceLoader.exists(_BUNDLED_MODEL_PATH):
		_prefetching = ResourceLoader.load_threaded_request(_BUNDLED_MODEL_PATH, "PackedScene") == OK

static func _prefetch_pending() -> bool:
	if not _prefetching:
		return false
	match ResourceLoader.load_threaded_get_status(_BUNDLED_MODEL_PATH):
		ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			return true
		ResourceLoader.THREAD_LOAD_LOADED:
			_packed_model = ResourceLoader.load_threaded_get(_BUNDLED_MODEL_PATH) as PackedScene
	_prefetching = false
	return false

# Best effort during client entry. The viewport is never composited over
# the game. Only a completed draw counts, and startup does not wait on us.
static func _warmup(host: Node, wanted: Callable) -> bool:
	if not is_instance_valid(host) or not host.is_inside_tree() or not wanted.is_valid() or not wanted.call():
		return false
	var tree := host.get_tree()
	if tree.has_meta(_WARMUP_KEY):
		return tree.get_meta(_WARMUP_KEY) == "drawn"
	tree.set_meta(_WARMUP_KEY, "pending")
	var deadline := Time.get_ticks_msec() + _WARMUP_DEADLINE_MS
	_prefetch()
	while _prefetch_pending() and _can_warmup(wanted, deadline):
		await tree.process_frame
	var drawn := false
	var opaque: StandardMaterial3D
	if _can_warmup(wanted, deadline) and ResourceLoader.exists(_BUNDLED_MODEL_PATH):
		var viewport := SubViewport.new()
		viewport.name = &"CharacterLoadingWarmup"
		viewport.size = Vector2i(48, 48)
		var warmup_world := World3D.new()
		var world := host.get_viewport().find_world_3d()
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
		var placeholder := CharacterLoadingView.new()
		viewport.add_child(placeholder)
		if is_instance_valid(placeholder._scene_root):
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
			if source == null or not source.shadow_enabled or not source.is_visible_in_tree() or source.get_viewport() != host.get_viewport():
				continue
			light.rotation = source.global_rotation
			light.shadow_enabled = true
			light.directional_shadow_mode = source.directional_shadow_mode
			light.directional_shadow_blend_splits = source.directional_shadow_blend_splits
			light.directional_shadow_max_distance = source.directional_shadow_max_distance
			return light
	return light

# Use the same small skinned mesh for the common opaque and tinted variants.
# No downloaded appearance is needed to exercise their first draw.
static func _add_warmup_material_samples(viewport: SubViewport, shadows: bool) -> StandardMaterial3D:
	var opaque := StandardMaterial3D.new()
	opaque.cull_mode = BaseMaterial3D.CULL_DISABLED
	opaque.roughness = 0.8
	var tint := ShaderMaterial.new()
	tint.shader = _TINT_SHADER
	for i in 2:
		var sample := CharacterLoadingView.new()
		sample.position.x = -1.1 if i == 0 else 1.1
		viewport.add_child(sample)
		for mesh: MeshInstance3D in sample._scene_root.find_children("*", "MeshInstance3D", true, false):
			var base := mesh.mesh.surface_get_material(0) as StandardMaterial3D
			if shadows:
				mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			if i == 0:
				opaque.albedo_texture = base.albedo_texture
				mesh.material_override = opaque
			else:
				tint.set_shader_parameter("source_texture", base.albedo_texture)
				mesh.material_override = tint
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
	# The preview export can exclude the gameplay-only model.
	if _packed_model == null:
		if not ResourceLoader.exists(_BUNDLED_MODEL_PATH): return
		_packed_model = load(_BUNDLED_MODEL_PATH) as PackedScene
		if _packed_model == null: return
	_scene_root = _packed_model.instantiate() as Node3D
	_player = _find_player(_scene_root)
	if _player == null:
		_scene_root.free()
		_scene_root = null
		return
	_calibrated_gait = true
	for action: String in CharacterDescription.ACTIONS:
		var clip := action.trim_prefix("gw:")
		if _player.has_animation(clip):
			_animations[clip] = clip
	add_child(_scene_root)
