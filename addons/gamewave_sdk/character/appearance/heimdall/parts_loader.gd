extends Node
## Internal. Builds the visual from verified assets on a single skeleton.

const Preparation := preload("res://addons/gamewave_sdk/character/appearance/preparation_queue.gd")
const PreparedGlb := preload("res://addons/gamewave_sdk/character/appearance/glb/prepared_glb.gd")
const Slots := preload("res://addons/gamewave_sdk/platform/contracts/profile/avatar_parts.gd")
const Tint := preload("res://addons/gamewave_sdk/character/appearance/heimdall/parts_tint.gdshader")
const INITIAL_HAIR_WAIT_MS := 15000
const MAX_TOTAL_BYTES := 48 * 1024 * 1024

class ModelFlight extends RefCounted:
	var scene: PackedScene
	var done := false
	var consumers: Array[Callable] = []

	func wanted() -> bool:
		for consumer in consumers:
			if consumer.is_valid() and consumer.call():
				return true
		return false

var _catalog_assets := false
var _downloads: Dictionary = {}
var _models: Dictionary[String, PackedScene] = {}
var _finished: Dictionary[String, bool] = {}
var _total_bytes := 0
signal _base_failed

var progressive := false
var wait_for_initial_hair := false
var _hair_pending := false
var _footwear_mounted := false
var _background_tasks := 0
var _base_complete := false
var _base_assets: Dictionary[String, bool] = {}
var _pending := 0
var _download_error := ""
var _staged: Node3D
var _pinned_paths: Array[String] = []
var priority := 0

func is_footwear_mounted() -> bool:
	return _footwear_mounted

func _still_needed() -> bool:
	return is_inside_tree() and not is_queued_for_deletion()

func _start_background_task() -> void:
	_background_tasks += 1

func _finish_background_task() -> void:
	_background_tasks = maxi(0, _background_tasks - 1)
	_maybe_auto_free()

func _maybe_auto_free() -> void:
	if progressive and _base_complete and _background_tasks == 0 and _pending == 0 and _still_needed():
		queue_free()

func _exit_tree() -> void:
	if is_instance_valid(_staged):
		_staged.free()
	var pinned := _pinned_paths.duplicate()
	_pinned_paths.clear()
	for path: String in pinned:
		CharacterAssetLoader._unpin_cache_file(path)

func build(description: CharacterDescription, definition: CharacterDefinition) -> Node3D:
	_catalog_assets = description._has_catalog_assets()
	if progressive:
		return await _build_base(description, definition)
	for part: Dictionary in description.parts.values():
		_begin(part.asset, definition)
	for key: String in ["skin_mask", "mouth_mask", "hair_reference", "expression_texture"]:
		if description.style.has(key):
			_begin(description.style[key], definition)
	for asset: Dictionary in description.style.get("material_textures", {}).values():
		_begin(asset, definition)
	while _still_needed() and _pending > 0:
		await get_tree().process_frame
	if not _still_needed():
		return null
	var total := 0
	for path: String in _downloads.values():
		if path.is_empty():
			push_warning("Character part download failed (%s)" % _download_error)
			return null
		var file := FileAccess.open(path, FileAccess.READ)
		if file == null:
			return null
		total += file.get_length()
	if total > MAX_TOTAL_BYTES:
		return null
	var queue := Preparation.for_tree(get_tree())
	var wanted := _still_needed
	# Prepare independent parts together under the scheduler's shared limit.
	# Mount them in catalog order once their own preparation has completed.
	var started: Dictionary[String, bool] = {}
	for slot: String in Slots.SLOTS:
		if not description.parts.has(slot):
			continue
		var asset: Dictionary = description.parts[slot].asset
		if not started.has(asset.sha256):
			started[asset.sha256] = true
			_prepare_part(queue, asset, wanted)
	var body_scene := await _part_ready(description.parts.body.asset.sha256)
	if not _still_needed() or body_scene == null:
		return null
	var model: Node3D = await queue.on_frame(_stage_body.bind(body_scene, description.style), wanted, priority)
	if not _still_needed() or model == null:
		return null
	var skeleton := _skeleton(model)
	for slot: String in Slots.SLOTS:
		if slot == "body" or not description.parts.has(slot):
			continue
		var part: Dictionary = description.parts[slot]
		var part_scene := await _part_ready(part.asset.sha256)
		if not _still_needed() or part_scene == null:
			return null
		var mounted: Variant = await queue.on_frame(_stage_part.bind(part_scene, model, skeleton, part, slot, description.style), wanted, priority)
		if not _still_needed() or mounted != true:
			return null
		if slot == "footwear":
			_footwear_mounted = true
	_staged = null
	return model

# Install a clothed body first. The assembly remains owned by this description
# while optional slots and styling finish on the same skeleton.
func _build_base(description: CharacterDescription, definition: CharacterDefinition) -> Node3D:
	var queue := Preparation.for_tree(get_tree())
	for slot: String in ["body", "top", "bottom"]:
		if description.parts.has(slot):
			_base_assets[description.parts[slot].asset.sha256] = true
			_begin(description.parts[slot].asset, definition)
	var body_scene := await _scene_for(description.parts.body.asset, definition)
	if body_scene == null or not _still_needed(): return null
	var model: Node3D = await queue.on_frame(_stage_body.bind(body_scene, {}), _still_needed, priority)
	if model == null or not _still_needed(): return null
	var body_meshes := model.find_children("*", "MeshInstance3D", true, false)
	var skeleton := _skeleton(model)
	for slot: String in ["top", "bottom"]:
		if description.parts.has(slot) and not await _attach_slot(slot, description, definition, model, skeleton):
			return null
	if description.parts.has("hair"):
		_attach_hair(description, definition, model, skeleton)
	for slot: String in ["footwear", "accessory"]:
		if description.parts.has(slot):
			_attach_background_slot(slot, description, definition, model, skeleton)
	_finish_face(body_meshes, description.style, definition)
	if wait_for_initial_hair and _hair_pending:
		var deadline := Time.get_ticks_msec() + INITIAL_HAIR_WAIT_MS
		while _still_needed() and _hair_pending and Time.get_ticks_msec() < deadline:
			await get_tree().process_frame
	if not _still_needed(): return null
	_staged = null
	_base_complete = true
	_maybe_auto_free()
	return model

func _attach_hair(description: CharacterDescription, definition: CharacterDefinition, model: Node3D, skeleton: Skeleton3D) -> void:
	_start_background_task()
	_hair_pending = true
	await _attach_slot("hair", description, definition, model, skeleton)
	_hair_pending = false
	_finish_background_task()

func _attach_background_slot(slot: String, description: CharacterDescription, definition: CharacterDefinition, model: Node3D, skeleton: Skeleton3D) -> void:
	_start_background_task()
	var mounted := await _attach_slot(slot, description, definition, model, skeleton)
	if slot == "footwear" and mounted:
		_footwear_mounted = true
	_finish_background_task()

func _scene_for(asset: Dictionary, definition: CharacterDefinition) -> PackedScene:
	var path := await _asset_path(asset, definition)
	if path.is_empty() or not _still_needed(): return null
	return await _prepare_model(Preparation.for_tree(get_tree()), path, false, asset.sha256, _still_needed, priority)

func _asset_path(asset: Dictionary, definition: CharacterDefinition) -> String:
	_begin(asset, definition)
	var key: String = asset.sha256 + "." + asset.format
	while _still_needed() and not _finished.has(key):
		await get_tree().process_frame
	return _path(asset) if _still_needed() else ""

func _attach_slot(slot: String, description: CharacterDescription, definition: CharacterDefinition, model: Node3D, skeleton: Skeleton3D) -> bool:
	var part: Dictionary = description.parts[slot]
	var scene := await _scene_for(part.asset, definition)
	if scene == null or not _still_needed() or not is_instance_valid(model) or not is_instance_valid(skeleton): return false
	var queue := Preparation.for_tree(get_tree())
	var mounted: Node3D = await queue.on_frame(_attach_mesh.bind(scene, model, skeleton, part), _still_needed, priority)
	if not is_instance_valid(mounted): return false
	if slot == "hair" and description.style.has("hair_reference"):
		var path := await _asset_path(description.style.hair_reference, definition)
		if not path.is_empty() and _still_needed() and is_instance_valid(mounted):
			await queue.on_frame(_apply_hair.bind(mounted, description.style, part.asset.sha256), _still_needed, priority)
	return true

func _finish_face(meshes: Array[Node], style: Dictionary, definition: CharacterDefinition) -> void:
	_start_background_task()
	var refs: Array = style.get("material_textures", {}).values()
	for key: String in ["skin_mask", "mouth_mask", "expression_texture"]:
		if style.has(key): refs.append(style[key])
	for asset: Dictionary in refs:
		_begin(asset, definition)
	for asset: Dictionary in refs:
		if (await _asset_path(asset, definition)).is_empty():
			_finish_background_task()
			return
	if _still_needed():
		await Preparation.for_tree(get_tree()).on_frame(_apply_face_meshes.bind(meshes, style), _still_needed, priority)
	_finish_background_task()

func _prepare_part(queue: Node, asset: Dictionary, wanted: Callable) -> void:
	var digest: String = asset.sha256
	# Presence in this table means the asynchronous result has arrived.
	_models[digest] = await _prepare_model(queue, _path(asset), false, digest, wanted, priority)

func _part_ready(digest: String) -> PackedScene:
	while _still_needed() and not _models.has(digest):
		await get_tree().process_frame
	return _models.get(digest)

func _stage_body(scene: PackedScene, style: Dictionary) -> Node3D:
	_staged = scene.instantiate() as Node3D
	if _staged != null and _skeleton(_staged) != null and _apply_face(_staged, style):
		return _staged
	return null

func _stage_part(scene: PackedScene, model: Node3D, skeleton: Skeleton3D, part: Dictionary, slot: String, style: Dictionary) -> bool:
	var mounted := _attach_mesh(scene, model, skeleton, part)
	return mounted != null and (slot != "hair" or _apply_hair(mounted, style, part.asset.sha256))

func _attach_mesh(scene: PackedScene, model: Variant, skeleton: Variant, part: Dictionary) -> Node3D:
	if not is_instance_valid(model) or not model is Node3D or not is_instance_valid(skeleton) or not skeleton is Skeleton3D:
		return null
	var source := scene.instantiate() as Node3D
	if source == null:
		return null
	var mounted := _mount(source, model as Node3D, skeleton as Skeleton3D, part.meshes)
	source.free()
	if mounted == null:
		push_warning("Character part does not match the shared skeleton")
	return mounted

static func _prepare_model(queue: Node, path: String, animations: bool, digest: String, wanted: Callable, priority: int) -> PackedScene:
	if not is_instance_valid(queue) or queue._stopping:
		return null
	var key := "official:%s:%s" % [str(animations), digest]
	var cached := GWGlbAvatarView._get_cached_model(key)
	if cached != null:
		return cached.scene
	var flight := queue.model_flights.get(key) as ModelFlight
	if flight == null or not flight.wanted():
		flight = ModelFlight.new()
		queue.model_flights[key] = flight
		flight.consumers.append(wanted)
		queue.build_model(_build_model.bind(queue, key, path, animations, digest, priority, flight),
			_model_wanted.bind(queue, key, flight), priority)
	else:
		flight.consumers.append(wanted)
	while not flight.done and wanted.is_valid() and wanted.call():
		if not is_instance_valid(queue) or queue._stopping:
			break
		var tree := queue.get_tree() if queue.is_inside_tree() else (Engine.get_main_loop() as SceneTree)
		if tree == null:
			break
		await tree.process_frame
		if not is_instance_valid(queue) or not queue.is_inside_tree() or queue._stopping:
			break
	flight.consumers.erase(wanted)
	return flight.scene if wanted.is_valid() and wanted.call() else null

static func _model_wanted(queue: Node, key: String, flight: ModelFlight) -> bool:
	if flight.wanted():
		return true
	_complete_model(queue, key, flight)
	return false

static func _build_model(queue: Node, key: String, path: String, animations: bool, digest: String, priority: int, flight: ModelFlight) -> void:
	var wanted := flight.wanted
	var decoded: PreparedGlb.ImageSet = await queue.in_background(PreparedGlb.decode.bind(path, digest), wanted, priority)
	if decoded != null:
		var textures: Array[Texture2D] = []
		for i in decoded.images.size():
			var texture: Texture2D = await queue.on_frame(_upload_image.bind(decoded.images[i]), wanted, priority)
			if texture == null:
				break
			texture.resource_name = decoded.images[i].resource_name
			textures.append(texture)
			decoded.images[i] = null
		if textures.size() == decoded.images.size():
			var has_embedded := animations and decoded.has_animations
			var model := await _generate_import(queue, decoded, textures, has_embedded, wanted, priority)
			var file_bytes := decoded.bytes.size()
			decoded = null
			if model != null:
				flight.scene = await queue.on_frame(_pack_model.bind(model, key, file_bytes), wanted, priority, true)
				model.free()
	_complete_model(queue, key, flight)

static func _generate_import(queue: Node, decoded: PreparedGlb.ImageSet, textures: Array[Texture2D], animations: bool, wanted: Callable, priority: int) -> Node3D:
	var parse := PreparedGlb.begin_import.bind(decoded.bytes, textures, animations)
	var prepared: PreparedGlb.Import
	if decoded.worker_safe:
		prepared = await queue.in_background(parse, wanted, priority)
	else:
		prepared = await queue.on_frame(parse, wanted, priority)
	if prepared == null:
		return null
	for mesh: GLTFMesh in prepared.state.get_meshes():
		if not wanted.call():
			return null
		if mesh.mesh != null:
			await queue.on_frame(mesh.mesh.get_mesh, wanted, priority)
	return await queue.on_frame(_generate_model.bind(prepared), wanted, priority)

static func _complete_model(queue: Node, key: String, flight: ModelFlight) -> void:
	flight.done = true
	if queue.model_flights.get(key) == flight:
		queue.model_flights.erase(key)

static func _upload_image(image: Image) -> Texture2D:
	return ImageTexture.create_from_image(image)

static func _generate_model(prepared: PreparedGlb.Import) -> Node3D:
	var root := prepared.document.generate_scene(prepared.state)
	if not root is Node3D:
		if root != null:
			root.free()
		return null
	for type: String in ["Camera3D", "Light3D"]:
		for node: Node in root.find_children("*", type, true, false):
			node.free()
	var presentation := root.find_child("FrontPresentation", true, false) as Node3D
	if presentation != null:
		presentation.rotation = Vector3.ZERO
	return root as Node3D

static func _pack_model(model: Node3D, key: String, file_bytes: int) -> PackedScene:
	return GWGlbAvatarView._remember_model(key, model, AABB(), 0, file_bytes)

func _begin(asset: Dictionary, definition: CharacterDefinition) -> void:
	var key: String = asset.sha256 + "." + asset.format
	if _downloads.has(key):
		return
	_downloads[key] = ""
	_pending += 1
	_fetch(asset, definition, key)

func _fetch(asset: Dictionary, definition: CharacterDefinition, key: String) -> void:
	var loader := CharacterAssetLoader.new()
	loader._priority = priority
	loader._retry_transient = progressive
	if _base_assets.has(asset.sha256):
		loader._first_attempt_failed.connect(_base_failed.emit, CONNECT_ONE_SHOT)
	add_child(loader)
	_downloads[key] = await loader._fetch_reference(asset.url, asset.sha256, asset.format, definition, asset.get("brotli", {}), _catalog_assets)
	if not _downloads[key].is_empty():
		var file := FileAccess.open(_downloads[key], FileAccess.READ)
		if file != null: _total_bytes += file.get_length()
		if file == null or _total_bytes > MAX_TOTAL_BYTES:
			_downloads[key] = ""
		elif _still_needed():
			CharacterAssetLoader._pin_cache_file(_downloads[key])
			_pinned_paths.append(_downloads[key])
	loader._release_held_pin()
	_finished[key] = true
	if not loader.last_error.is_empty():
		_download_error = loader.last_error
	_pending -= 1
	loader.queue_free()
	_maybe_auto_free()

func _path(asset: Dictionary) -> String:
	return _downloads.get(asset.sha256 + "." + asset.format, "")

static func _skeleton(root: Node3D) -> Skeleton3D:
	if root is Skeleton3D:
		return root
	var skeletons := root.find_children("*", "Skeleton3D", true, false)
	return skeletons[0] as Skeleton3D if skeletons.size() == 1 else null

func _mount(source: Node3D, body: Node3D, target: Skeleton3D, names: Array) -> Node3D:
	var mounted := Node3D.new()
	body.add_child(mounted)
	if not _mount_meshes(source, mounted, target, names):
		mounted.free()
		return null
	return mounted

func _mount_meshes(source: Node3D, mounted: Node3D, target: Skeleton3D, names: Array) -> bool:
	var attached := 0
	var expected := {}
	for name: String in names:
		expected[name.replace("-", "_")] = true
	for node: Node in source.find_children("*", "MeshInstance3D", true, false):
		var mesh := node as MeshInstance3D
		if mesh.mesh == null or (not names.is_empty() and not expected.has(String(mesh.name).replace("-", "_"))):
			continue
		var original := mesh.get_node_or_null(mesh.skeleton) as Skeleton3D
		if mesh.skin == null or original == null:
			return false
		var skin := mesh.skin.duplicate() as Skin
		for i in skin.get_bind_count():
			var bone := original.find_bone(skin.get_bind_name(i))
			if bone < 0:
				bone = skin.get_bind_bone(i)
			if bone < 0 or bone >= original.get_bone_count():
				return false
			var name := original.get_bone_name(bone)
			var index := target.find_bone(name)
			if index < 0:
				return false
			skin.set_bind_name(i, name)
			skin.set_bind_bone(i, index)
		var placement := mesh.transform
		var ancestor := mesh.get_parent_node_3d()
		while ancestor != null and ancestor != source:
			placement = ancestor.transform * placement
			ancestor = ancestor.get_parent_node_3d()
		mesh.owner = null
		mesh.reparent(mounted, false)
		mesh.transform = placement
		mesh.skin = skin
		mesh.skeleton = mesh.get_path_to(target)
		attached += 1
	return attached > 0 and (names.is_empty() or attached == names.size())

func _texture(asset: Dictionary) -> Texture2D:
	if asset.is_empty():
		return null
	var image := Image.load_from_file(_path(asset))
	if image == null or image.is_empty():
		return null
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)

func _apply_face(model: Node3D, style: Dictionary) -> bool:
	return _apply_face_meshes(model.find_children("*", "MeshInstance3D", true, false), style)

func _apply_face_meshes(meshes: Array[Node], style: Dictionary) -> bool:
	var weights: Dictionary = style.get("weights", {})
	var found := {}
	var skin_mask := _texture(style.get("skin_mask", {}))
	var mouth_mask := _texture(style.get("mouth_mask", {}))
	var face_image := _texture(style.get("expression_texture", {}))
	var replacements := {}
	for key: String in style.get("material_textures", {}):
		replacements[key] = _texture(style.material_textures[key])
	if (style.has("skin_mask") and skin_mask == null) or (style.has("mouth_mask") and mouth_mask == null) \
			or (style.has("expression_texture") and face_image == null) or replacements.values().has(null):
		return false
	for node: Node in meshes:
		if not is_instance_valid(node):
			continue
		var mesh := node as MeshInstance3D
		if mesh == null or mesh.mesh == null:
			continue
		for i in mesh.get_blend_shape_count():
			mesh.set_blend_shape_value(i, 0)
		for name: String in weights:
			var index := mesh.find_blend_shape_by_name(name)
			if index >= 0:
				mesh.set_blend_shape_value(index, weights[name])
				found[name] = true
		for i in mesh.mesh.get_surface_count():
			var material := mesh.get_active_material(i) as BaseMaterial3D
			if material == null or material.albedo_texture == null:
				continue
			var replacement: Texture2D = replacements.get(String(material.resource_name), null)
			if replacement == null and not String(material.resource_name).contains("eye"):
				replacement = face_image
			if skin_mask != null or mouth_mask != null:
				var tinted := ShaderMaterial.new()
				tinted.shader = Tint
				tinted.set_shader_parameter("source_texture", replacement if replacement != null else material.albedo_texture)
				if skin_mask != null:
					tinted.set_shader_parameter("skin_mask", skin_mask)
					tinted.set_shader_parameter("skin_color", _rgb(style.skin_color))
					tinted.set_shader_parameter("skin_reference", _rgb(style.skin_reference))
				if mouth_mask != null:
					tinted.set_shader_parameter("mouth_mask", mouth_mask)
					tinted.set_shader_parameter("mouth_strength", style.mouth_strength)
				if String(material.resource_name).contains("eye"):
					if replacement == null:
						continue
				else:
					mesh.set_surface_override_material(i, tinted)
					continue
			if replacement != null:
				var copy := material.duplicate() as BaseMaterial3D
				copy.albedo_texture = replacement
				mesh.set_surface_override_material(i, copy)
	for name: String in weights:
		if weights[name] != 0 and not found.has(name):
			return false
	return true

func _apply_hair(hair: Variant, style: Dictionary, digest: String) -> bool:
	if not is_instance_valid(hair) or not hair is Node3D:
		return false
	if not style.has("hair_color"):
		return true
	var reference: Variant = JSON.parse_string(FileAccess.get_file_as_string(_path(style.hair_reference)))
	if not reference is Dictionary or not reference.get("assets") is Dictionary:
		return false
	for asset: Variant in reference.assets.values():
		if asset is Dictionary and asset.get("source_sha256") == digest and asset.get("reference_color") is String:
			for node: Node in (hair as Node3D).find_children("*", "MeshInstance3D", true, false):
				var mesh := node as MeshInstance3D
				if mesh == null or mesh.mesh == null:
					continue
				for i in mesh.mesh.get_surface_count():
					var original := mesh.get_active_material(i) as BaseMaterial3D
					if original == null or original.albedo_texture == null:
						continue
					var material := ShaderMaterial.new()
					material.shader = Tint
					material.set_shader_parameter("source_texture", original.albedo_texture)
					material.set_shader_parameter("hair_color", _rgb(style.hair_color))
					material.set_shader_parameter("hair_reference", _rgb(asset.reference_color))
					mesh.set_surface_override_material(i, material)
			return true
	return false

func _rgb(value: String) -> Vector3:
	var color := Color.from_string(value, Color.WHITE)
	return Vector3(color.r, color.g, color.b)
