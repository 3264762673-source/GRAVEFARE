## Local GLB preview adapter. One call loads, fits and discovers embedded clips.
## Gameplay can install calibrated SDK actions alongside embedded clips.
class_name GWGlbAvatarView
extends Node3D

## Height in units to which the model is fitted.
const TARGET_HEIGHT := 3.0
## Maximum accepted file size in bytes.
const MAX_FILE_BYTES := 64 * 1024 * 1024
const ALIASES := {
	"idle": ["idle", "standing", "stand"],
	"walk": ["walk", "walking"], "run": ["run", "running"],
	"wave_forward": ["waveforward"], "dance": ["dance", "dancing"],
	"jump": ["jump", "walkjump"], "fall": ["fall", "falling"],
	"death": ["death", "dying", "dead"], "land": ["land", "landing"], "punch": ["punch"],
}

# Process-local decoded resources survive actor replacement. Nodes, skeleton poses
# and animation playback remain per-instance. LRU eviction only releases cache refs.
const CACHE_ENTRIES := 24
const CACHE_BYTES := 256 * 1024 * 1024
class CachedModel extends RefCounted:
	var scene: PackedScene
	var bounds: AABB
	var meshes: int
	var bytes: int
static var _model_cache: Dictionary[String, CachedModel] = {}
static var _cache_order: Array[String] = []
static var _cache_bytes := 0

## Error message of the last failed [method load_glb].
var last_error := ""
## Path of the loaded file, empty when none.
var source_path := ""
## Number of bones in the loaded model.
var bone_count := 0
## Number of meshes in the loaded model.
var mesh_count := 0
## Bounds of the model after fitting.
var fitted_bounds := AABB()
var _model: Node3D
var _clips: Dictionary = {}
var _motion_map: Dictionary = {}
var _active_player: AnimationPlayer
var _active_clip := ""
var _requested_motion := ""
var _movement_speed := -1.0
var _facing: Node3D
var _bones: Dictionary = {}
var _sockets: Dictionary = {}
var _action_rate := 1.0
var _motion_overrides: Dictionary = {}
var _motion_profile: Dictionary = {}
var _jump_variants: Dictionary = {}
var _air_clip := ""
var _air_markers: Dictionary = {}
var _fall_elapsed := 0.0

## Loads, fits and sanitizes the GLB at [param path] and discovers its clips. Returns [constant OK] or an error code ([member last_error] has the message).
func load_glb(path: String) -> Error:
	return _load_glb(path)

func _load_glb(path: String, verified_digest := "") -> Error:
	last_error = ""
	if path.get_extension().to_lower() != "glb":
		return _fail(ERR_FILE_UNRECOGNIZED, "Select a GLB file.")
	var candidate: Node
	var cache_key := ""
	var cached: CachedModel
	var file_bytes := 0
	# Bundled assets use Godot's import cache, including in exported clients.
	if path.begins_with("res://") and ResourceLoader.exists(path, "PackedScene"):
		var packed := ResourceLoader.load(path, "PackedScene") as PackedScene
		if packed != null: candidate = packed.instantiate()
	else:
		var file := FileAccess.open(path, FileAccess.READ)
		if file == null: return _fail(ERR_FILE_CANT_OPEN, "The file could not be opened.")
		if file.get_length() < 20 or file.get_length() > MAX_FILE_BYTES:
			return _fail(ERR_INVALID_DATA, "Empty, corrupt or oversized GLB file.")
		if file.get_32() != 0x46546c67 or file.get_32() != 2:
			return _fail(ERR_FILE_UNRECOGNIZED, "The file is not a glTF 2.0 binary.")
		file_bytes = file.get_length()
		file.close()
		cache_key = verified_digest if not verified_digest.is_empty() else FileAccess.get_sha256(path)
		cached = _get_cached_model(cache_key)
		if cached != null:
			candidate = cached.scene.instantiate()
		else:
			var document := GLTFDocument.new()
			var state := GLTFState.new()
			var error := document.append_from_file(path, state)
			if error != OK: return _fail(error, "GLB import failed: " + error_string(error))
			candidate = document.generate_scene(state)
	if not candidate is Node3D:
		if candidate != null: candidate.free()
		return _fail(ERR_INVALID_DATA, "The model has no 3D scene.")
	var wrapper := Node3D.new()
	var facing := Node3D.new()
	wrapper.add_child(facing)
	facing.add_child(candidate)
	_sanitize(candidate)
	var boxes: Array[AABB] = []
	var has_cached_bounds := cached != null and _has_valid_bounds(cached.bounds)
	var reliable_box := [true]
	if has_cached_bounds:
		boxes.append(cached.bounds)
	else:
		_collect_bounds(wrapper, Transform3D.IDENTITY, boxes, 0, reliable_box)
	if boxes.is_empty():
		wrapper.free()
		return _fail(ERR_INVALID_DATA, "The model has no renderable mesh.")
	var bounds := boxes[0]
	for box in boxes: bounds = bounds.merge(box)
	if not _has_valid_bounds(bounds):
		wrapper.free()
		return _fail(ERR_INVALID_DATA, "Invalid model bounds.")
	var reliable_bounds: bool = has_cached_bounds or reliable_box[0]
	if cached == null and not cache_key.is_empty():
		_remember_model(cache_key, candidate, bounds if reliable_bounds else AABB(), boxes.size() if reliable_bounds else 0, file_bytes)
	elif cached != null and not has_cached_bounds and reliable_bounds:
		cached.bounds = bounds
		cached.meshes = boxes.size()
	return _install_candidate(wrapper, facing, bounds, boxes.size(), cached if has_cached_bounds else null, path)

func _load_prepared_scene(candidate: Node3D, path: String, cache_key := "", precomputed_bounds := AABB(), precomputed_meshes := 0) -> Error:
	last_error = ""
	if not is_instance_valid(candidate):
		return _fail(ERR_INVALID_DATA, "The model has no 3D scene.")
	var wrapper := Node3D.new()
	var facing := Node3D.new()
	wrapper.add_child(facing)
	facing.add_child(candidate)
	_sanitize(candidate)
	var cached := _get_cached_model(cache_key) if not cache_key.is_empty() else null
	var boxes: Array[AABB] = []
	var has_cached_bounds := cached != null and _has_valid_bounds(cached.bounds)
	var has_precomputed := not has_cached_bounds and _has_valid_bounds(precomputed_bounds) and precomputed_meshes > 0
	var reliable_box := [true]
	if has_cached_bounds:
		boxes.append(cached.bounds)
	elif has_precomputed:
		boxes.append(precomputed_bounds)
	else:
		_collect_bounds(wrapper, Transform3D.IDENTITY, boxes, 0, reliable_box)
	if boxes.is_empty():
		wrapper.free()
		return _fail(ERR_INVALID_DATA, "The model has no renderable mesh.")
	var bounds := boxes[0]
	for box in boxes: bounds = bounds.merge(box)
	if not _has_valid_bounds(bounds):
		wrapper.free()
		return _fail(ERR_INVALID_DATA, "Invalid model bounds.")
	var mesh_total := precomputed_meshes if has_precomputed else boxes.size()
	var reliable_bounds: bool = has_cached_bounds or has_precomputed or reliable_box[0]
	if cached != null and not has_cached_bounds and reliable_bounds:
		cached.bounds = bounds
		cached.meshes = mesh_total
	return _install_candidate(wrapper, facing, bounds, mesh_total, cached if has_cached_bounds else null, path)

static func _has_valid_bounds(bounds: AABB) -> bool:
	return bounds.position.is_finite() and bounds.size.is_finite() and bounds.size.y >= 0.001

static func _capture_bounds_work(candidate: Node3D) -> Dictionary:
	var work := {"static_boxes": [] as Array[AABB], "skinned": [] as Array[Dictionary]}
	if not is_instance_valid(candidate):
		return work
	_sanitize_static(candidate)
	_collect_bounds_work(candidate, Transform3D.IDENTITY, work)
	return work

static func _collect_bounds_work(node: Node, parent_transform: Transform3D, work: Dictionary) -> void:
	var combined := parent_transform
	if node is Node3D: combined *= node.transform
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		var mesh_instance := node as MeshInstance3D
		var skeleton := mesh_instance.get_node_or_null(mesh_instance.skeleton) as Skeleton3D
		if mesh_instance.skin != null and skeleton != null:
			var bind_transforms := _resolve_bind_transforms(mesh_instance, skeleton)
			if not bind_transforms.is_empty():
				var surfaces: Array[Dictionary] = []
				for surface in mesh_instance.mesh.get_surface_count():
					var arrays: Array = mesh_instance.mesh.surface_get_arrays(surface)
					var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
					if vertices.is_empty() or arrays[Mesh.ARRAY_BONES] == null or arrays[Mesh.ARRAY_WEIGHTS] == null:
						continue
					surfaces.append({
						"vertices": vertices,
						"bones": arrays[Mesh.ARRAY_BONES] as PackedInt32Array,
						"weights": arrays[Mesh.ARRAY_WEIGHTS] as PackedFloat32Array,
					})
				if not surfaces.is_empty():
					work.skinned.append({"bind_transforms": bind_transforms, "surfaces": surfaces})
		else:
			work.static_boxes.append(combined * mesh_instance.mesh.get_aabb())
	for child in node.get_children():
		_collect_bounds_work(child, combined, work)

static func _compute_bounds_work(work: Dictionary) -> Dictionary:
	var boxes: Array[AABB] = []
	for box: AABB in work.get("static_boxes", []):
		boxes.append(box)
	for item: Dictionary in work.get("skinned", []):
		var computed := _eval_skinned_surfaces(item.surfaces, item.bind_transforms, 0)
		if computed.has_point:
			boxes.append(computed.bounds)
	if boxes.is_empty():
		return {"ok": false, "bounds": AABB(), "meshes": 0}
	var bounds := boxes[0]
	for box in boxes:
		bounds = bounds.merge(box)
	if not _has_valid_bounds(bounds):
		return {"ok": false, "bounds": AABB(), "meshes": 0}
	return {"ok": true, "bounds": bounds, "meshes": boxes.size()}

static func _sanitize_static(node: Node) -> void:
	for child in node.get_children():
		if child is Camera3D or child is Light3D:
			node.remove_child(child)
			child.free()
		else:
			if child is CollisionObject3D:
				child.collision_layer = 0
				child.collision_mask = 0
			_sanitize_static(child)

func _install_candidate(wrapper: Node3D, facing: Node3D, bounds: AABB, mesh_total: int, cached: CachedModel, path: String) -> Error:
	var fit := TARGET_HEIGHT / bounds.size.y
	facing.scale = Vector3.ONE * fit
	facing.position = -Vector3(bounds.get_center().x, bounds.position.y, bounds.get_center().z) * fit
	# Commit only after validation. A bad replacement leaves the old model usable.
	clear()
	_model = wrapper
	_facing = facing
	add_child(_model)
	source_path = path
	mesh_count = cached.meshes if cached != null else mesh_total
	fitted_bounds = AABB(Vector3(-bounds.size.x * fit / 2, 0, -bounds.size.z * fit / 2), bounds.size * fit)
	_discover(_model)
	var names := {}
	for clip: String in _clips:
		var short_name := clip.get_slice("/", clip.get_slice_count("/") - 1)
		var normalized := short_name.to_lower().replace("_", "").replace("-", "").replace(" ", "")
		if not names.has(normalized) or clip == short_name:
			names[normalized] = clip
	for motion: String in ALIASES:
		if _clips.has(motion):
			_motion_map[motion] = motion
			continue
		for alias: String in ALIASES[motion]:
			if names.has(alias):
				_motion_map[motion] = names[alias]
				break
	play_motion("idle")
	return OK

## Binds standard humanoid attachment sockets when the model exposes matching bones
## without overriding any game-configured sockets already bound on this view.
func attach_standard_humanoid_sockets() -> void:
	for slot: String in HeimdallAvatarProvider._BONES:
		if _sockets.has(slot):
			continue
		var bone_name: String = HeimdallAvatarProvider._BONES[slot]
		if _bones.has("mixamorig_" + bone_name):
			bind_socket(slot, "mixamorig_" + bone_name, Transform3D.IDENTITY)
		elif _bones.has(bone_name):
			bind_socket(slot, bone_name, Transform3D.IDENTITY)

func _capture_shared_motions() -> HeimdallAvatarProvider.MotionFit:
	var skeleton := HeimdallAvatarProvider._find_skeleton(_model)
	var placement := Transform3D.IDENTITY
	var node: Node3D = skeleton
	while node != null and node != self:
		placement = node.transform * placement
		node = node.get_parent_node_3d()
	return HeimdallAvatarProvider.capture_gameplay_motions(skeleton, placement, _model)

func _install_shared_motions(motions: AnimationLibrary, extension: AnimationLibrary) -> void:
	var skeleton := HeimdallAvatarProvider._find_skeleton(_model)
	if skeleton == null:
		return
	var local := AnimationLibrary.new()
	if motions != null:
		HeimdallAvatarProvider._copy_tracks(motions, local, skeleton)
	if HeimdallAvatarProvider._compatible_rest(skeleton, extension):
		HeimdallAvatarProvider._copy_tracks(extension, local, skeleton)
	if local.get_animation_list().is_empty():
		return
	var native_idle: Animation
	if _motion_map.has("idle"):
		var native_name := String(_motion_map.idle)
		native_idle = (_clips[native_name] as AnimationPlayer).get_animation(native_name)
	if motions != null:
		var players := _model.find_children("*", "AnimationPlayer", true, false)
		HeimdallAvatarProvider.SharedMotions.align_hip_origins(skeleton, local, ^".", players, native_idle)
	var player := AnimationPlayer.new()
	skeleton.add_child(player)
	player.add_animation_library(&"__sdk", local)
	for clip in local.get_animation_list():
		var key := "__sdk/" + String(clip)
		_clips[key] = player
		if not _motion_map.has(clip):
			_motion_map[clip] = key
	_requested_motion = ""
	play_motion("idle")

static func _get_cached_model(key: String) -> CachedModel:
	var cached := _model_cache.get(key) as CachedModel
	if cached != null:
		_cache_order.erase(key)
		_cache_order.append(key)
	return cached

static func _remember_model(key: String, model: Node, bounds: AABB, meshes: int, file_bytes: int) -> PackedScene:
	# Include encoded/animation overhead and decoded texture mip chains rather than
	# bounding only compressed download size. This is an estimate, not an RSS cap.
	var estimated := file_bytes * 4 + _texture_bytes(model, {})
	var entry := CachedModel.new()
	entry.scene = PackedScene.new()
	_own_children(model, model)
	if entry.scene.pack(model) != OK: return null
	if estimated > CACHE_BYTES: return entry.scene
	entry.bounds = bounds
	entry.meshes = meshes
	entry.bytes = estimated
	if _model_cache.has(key):
		_cache_bytes -= _model_cache[key].bytes
		_model_cache.erase(key)
		_cache_order.erase(key)
	while not _cache_order.is_empty() and (_cache_order.size() >= CACHE_ENTRIES or _cache_bytes + estimated > CACHE_BYTES):
		var oldest: String = _cache_order.pop_front()
		var old_entry: CachedModel = _model_cache.get(oldest)
		if old_entry != null:
			_cache_bytes -= old_entry.bytes
		_model_cache.erase(oldest)
	_model_cache[key] = entry
	_cache_order.append(key)
	_cache_bytes += estimated
	return entry.scene

static func _own_children(node: Node, scene_root: Node) -> void:
	for child in node.get_children():
		child.owner = scene_root
		_own_children(child, scene_root)

static func _texture_bytes(node: Node, seen: Dictionary) -> int:
	var total := 0
	if node is MeshInstance3D and node.mesh != null:
		for surface in node.mesh.get_surface_count():
			var material: Material = node.get_active_material(surface)
			if material is BaseMaterial3D:
				for slot in BaseMaterial3D.TEXTURE_MAX:
					var texture: Texture2D = material.get_texture(slot)
					if texture != null and not seen.has(texture.get_instance_id()):
						seen[texture.get_instance_id()] = true
						total += texture.get_width() * texture.get_height() * 6
	for child in node.get_children(): total += _texture_bytes(child, seen)
	return total

## Removes the loaded model and resets all state.
func clear() -> void:
	_active_player = null
	_active_clip = ""
	_requested_motion = ""
	_clips.clear()
	_motion_map.clear()
	_motion_overrides.clear()
	_motion_profile.clear()
	_jump_variants.clear()
	_air_clip = ""
	_air_markers.clear()
	_bones.clear()
	_sockets.clear()
	_action_rate = 1.0
	bone_count = 0
	mesh_count = 0
	source_path = ""
	_movement_speed = -1.0
	if _model != null:
		remove_child(_model)
		_model.queue_free()
	_model = null
	_facing = null

## Returns the names of the embedded clips.
func get_animation_names() -> Array[String]:
	var result: Array[String] = []
	for key: String in _clips:
		if not key.begins_with("__locomotion/") and not key.begins_with("__sdk/"): result.append(key)
	return result

## Returns whether [param motion] resolves to a clip or configured action.
func has_motion(motion: String) -> bool:
	return _motion_overrides.has(motion) or _motion_map.has(motion) or not get_action_config(motion).is_empty()

## Returns a copy of the profile entry for [param motion], empty if none.
func get_action_config(motion: String) -> Dictionary:
	return _motion_profile.get("actions", {}).get(motion, {}).duplicate(true)

## Equipment/state-specific clips, leaving the file's original motion map intact.
func set_motion_overrides(mapping: Dictionary) -> void:
	_motion_overrides.clear()
	for motion: String in mapping:
		var clip := String(mapping[motion])
		if _clips.has(clip):
			_motion_overrides[motion] = clip
		elif _clips.has("__sdk/" + clip):
			_motion_overrides[motion] = "__sdk/" + clip
	var previous := _requested_motion
	_requested_motion = ""
	if not previous.is_empty(): play_motion(previous)

func _motion_clip(motion: String) -> String:
	var configured: Dictionary = get_action_config(motion)
	return _motion_overrides.get(motion, configured.get("clip", _motion_map.get(motion, _motion_map.get("idle", ""))))

## Plays [param motion] (without the [code]gw:[/code] prefix); unmapped motions are ignored.
func play_motion(motion: String) -> void:
	if motion == _requested_motion: return
	_action_rate = 1.0
	_requested_motion = motion
	if motion == "land" and not _air_clip.is_empty():
		_play_landing()
		return
	_air_clip = ""
	if motion in ["walk", "run"] and _select_gait(): return
	var clip := _motion_clip(motion)
	if not clip.is_empty():
		_play(clip, motion in ["idle", "walk", "run", "dance", "fall"])

## Plays the embedded clip [param clip] directly.
func play_animation(clip: String, loop: bool = true) -> void:
	_action_rate = 1.0
	_air_clip = ""
	_requested_motion = ""
	_play(clip, loop)

## Named attachment contract; rig-specific configuration lives outside this loader.
func bind_socket(slot: String, bone: String, offset: Transform3D) -> Node3D:
	if not _bones.has(bone): return null
	if _sockets.has(slot): return _sockets[slot]
	var skeleton: Skeleton3D = _bones[bone]
	var attachment := BoneAttachment3D.new()
	attachment.bone_name = bone
	skeleton.add_child(attachment)
	var socket := Node3D.new()
	socket.name = slot
	socket.transform = offset
	attachment.add_child(socket)
	_sockets[slot] = socket
	skeleton.force_update_all_bone_transforms()
	return socket

## Returns the socket bound to [param slot], or null.
func get_socket(slot: String) -> Node3D:
	return _sockets.get(slot)

## Returns the transform of [param bone] relative to this view, identity if unknown.
func get_bone_transform(bone: String) -> Transform3D:
	if not _bones.has(bone): return Transform3D.IDENTITY
	var skeleton: Skeleton3D = _bones[bone]
	skeleton.force_update_all_bone_transforms()
	return global_transform.affine_inverse() * skeleton.global_transform * skeleton.get_bone_global_pose(skeleton.find_bone(bone))

## Returns whether the model has a bone named [param bone].
func has_bone(bone: String) -> bool:
	return _bones.has(bone)

## Plays [param motion] once, scaled to last [param duration] seconds. Returns false if the motion is missing or the duration is not positive.
func play_action(motion: String, duration: float) -> bool:
	if not has_motion(motion) or duration <= 0: return false
	_air_clip = ""
	_requested_motion = motion
	var clip := _motion_clip(motion)
	_play(clip, false)
	_active_player.seek(0, true)
	_action_rate = _active_player.get_animation(clip).length / duration
	_update_playback_speed()
	return true

## Pauses the current animation.
func hold_pose() -> void:
	if _active_player!=null: _active_player.pause()

## Seeks the current clip to [param seconds], wrapping for looping clips.
func seek_motion(seconds: float) -> void:
	if _active_player==null or _active_clip.is_empty(): return
	var clip:=_active_player.get_animation(_active_clip)
	var at:=maxf(0,seconds)*_action_rate
	if clip.loop_mode==Animation.LOOP_LINEAR and clip.length>0: at=fmod(at,clip.length)
	else: at=minf(at,clip.length)
	_active_player.seek(at,true)

## Sets the travel speed that scales walk and run playback.
func set_movement_speed(speed: float) -> void:
	_movement_speed = speed
	if _requested_motion in ["walk", "run"]: _select_gait()
	_update_playback_speed()

## Rotates the model about the vertical axis to [param degrees].
func set_facing_degrees(degrees: float) -> void:
	# Rotate the normalized wrapper, preserving its centered feet origin.
	if _model != null: _model.rotation_degrees.y = degrees

func _play(clip: String, loop: bool) -> void:
	if not _clips.has(clip): return
	var player: AnimationPlayer = _clips[clip]
	if _active_player != null and _active_player != player: _active_player.stop()
	var animation := player.get_animation(clip)
	animation.loop_mode = Animation.LOOP_LINEAR if loop else Animation.LOOP_NONE
	_active_player = player
	_active_clip = clip
	player.play(clip, 0.16)
	_update_playback_speed()

func _update_playback_speed() -> void:
	if _active_player == null: return
	if not _air_clip.is_empty() and _requested_motion in ["jump", "fall"]:
		_active_player.speed_scale = 0.0
		return
	if _requested_motion in ["walk", "run"] and _movement_speed >= 0 and not _motion_overrides.has(_requested_motion):
		for gait: Dictionary in _motion_profile.get("gaits", []):
			if gait.clip == _active_clip:
				_active_player.speed_scale = clampf(_movement_speed / float(gait.reference_speed), 0.15, 4.0)
				return
	var reference_speed := 0.0
	if _active_clip.begins_with("__sdk/") and _requested_motion in ["walk", "run"]:
		reference_speed = HeimdallAvatarProvider.WALK_REFERENCE_SPEED if _requested_motion == "walk" else HeimdallAvatarProvider.RUN_REFERENCE_SPEED
	elif _requested_motion == "walk": reference_speed = 9.0
	elif _requested_motion == "run": reference_speed = 12.5
	_active_player.speed_scale = clampf(_movement_speed / reference_speed, 0.2, 1.8) if reference_speed > 0 and _movement_speed >= 0 else _action_rate

## Asset-authored metadata; the loader has no knowledge of model names or hashes.
## Speeds use normalized avatar units/second. Preview always plays original clips.
func configure_motion_profile(profile: Dictionary) -> bool:
	if not _motion_profile.is_empty(): return false # Configure once per load.
	if int(profile.get("schema_version", 0)) != 1: return false
	if not is_equal_approx(float(profile.get("reference_height", 0)), TARGET_HEIGHT): return false
	for duration in ["fall_pose_seconds", "landing_seconds"]:
		if float(profile.get(duration, 0.18)) <= 0: return false
	for action: Dictionary in profile.get("actions", {}).values():
		if not _clips.has(action.get("clip", "")) or float(action.get("duration", 0)) <= 0: return false
	var last_threshold := -1.0
	for gait: Dictionary in profile.get("gaits", []):
		if not _clips.has(gait.get("clip", "")) or float(gait.get("reference_speed", 0)) <= 0:
			return false
		var threshold := float(gait.get("min_speed", 0))
		if threshold < last_threshold: return false
		last_threshold = threshold
	for key: String in profile.get("jumps", {}):
		var jump: Dictionary = profile.jumps[key]
		if not _clips.has(jump.get("clip", "")): return false
		var animation: Animation = _clips[jump.clip].get_animation(jump.clip)
		var previous := -1.0
		for marker in ["takeoff", "apex", "touchdown", "recovered"]:
			var time := float(jump.get(marker, -1))
			if time < 0 or time <= previous or time > animation.length: return false
			previous = time
		var bone := String(jump.get("root_bone", ""))
		if not _bones.has(bone): return false
		var skeleton: Skeleton3D = _bones[bone]
		# Translation removal currently supports a skeleton root, not an animated parent chain.
		if skeleton.get_bone_parent(skeleton.find_bone(bone)) != -1: return false
		var found_track := false
		for track in animation.get_track_count():
			var path := animation.track_get_path(track)
			if animation.track_get_type(track) == Animation.TYPE_POSITION_3D and path.get_subname_count() == 1 and String(path.get_subname(0)) == bone:
				found_track = true
		if not found_track: return false
	_motion_profile = profile.duplicate(true)
	for key: String in _motion_profile.get("jumps", {}):
		_jump_variants[key] = _make_in_place_jump(_motion_profile.jumps[key], key)
	return true

func _select_gait() -> bool:
	if _movement_speed < 0 or _motion_overrides.has(_requested_motion): return false
	var selected := ""
	for gait: Dictionary in _motion_profile.get("gaits", []):
		if selected.is_empty() or _movement_speed >= float(gait.get("min_speed", 0)):
			selected = gait.clip
	if selected.is_empty(): return false
	# Walk/run inputs can use the same gait without restarting its foot phase.
	if _active_clip != selected: _play(selected, true)
	_update_playback_speed()
	return true

## Returns whether airborne motion metadata is configured.
func has_air_motion_profile() -> bool:
	return _jump_variants.has("stationary")

## Called from the controller after movement. Pose follows the real ascent/descent;
## animations never move the collision body or determine gameplay speed.
func update_airborne(vertical_speed: float, launch_speed: float, delta: float) -> void:
	if not has_air_motion_profile(): return
	if _air_clip.is_empty() or _requested_motion not in ["jump", "fall"]:
		var kind := "moving" if _movement_speed > 0.5 and _jump_variants.has("moving") else "stationary"
		_air_clip = _jump_variants[kind]
		_air_markers = _motion_profile.jumps[kind]
		_fall_elapsed = 0.0
		_requested_motion = "jump"
		_play(_air_clip, false)
		_active_player.play(_air_clip, 0.0)
	var sample_time: float
	if vertical_speed > 0:
		_requested_motion = "jump"
		var progress := clampf(1.0 - vertical_speed / maxf(launch_speed, 0.01), 0, 1)
		sample_time = lerpf(_air_markers.takeoff, _air_markers.apex, progress)
	else:
		_requested_motion = "fall"
		_fall_elapsed += delta
		var progress := clampf(_fall_elapsed / float(_motion_profile.get("fall_pose_seconds", 0.24)), 0, 0.98)
		sample_time = lerpf(_air_markers.apex, _air_markers.touchdown, progress)
	_active_player.speed_scale = 0.0
	_active_player.seek(sample_time, true)

func _play_landing() -> void:
	var duration := float(_motion_profile.get("landing_seconds", 0.18))
	_action_rate = (_air_markers.recovered - _air_markers.touchdown) / maxf(duration, 0.01)
	_active_player.speed_scale = _action_rate
	_active_player.play_section(_air_clip, _air_markers.touchdown, _air_markers.recovered, 0.06)
	_active_player.seek(_air_markers.touchdown, true)

func _make_in_place_jump(jump: Dictionary, name: String) -> String:
	var player: AnimationPlayer = _clips[jump.clip]
	var animation: Animation = player.get_animation(jump.clip).duplicate(true)
	animation.loop_mode = Animation.LOOP_NONE
	var skeleton: Skeleton3D = _bones[jump.root_bone]
	# Bone position keys are in skeleton space (which may be rotated/scaled).
	# Convert to avatar space before removing horizontal travel / upward root arc.
	var space := global_transform.affine_inverse() * skeleton.global_transform
	var inverse := space.affine_inverse()
	for track in animation.get_track_count():
		if animation.track_get_type(track) != Animation.TYPE_POSITION_3D: continue
		var path := animation.track_get_path(track)
		if path.get_subname_count() != 1 or String(path.get_subname(0)) != jump.root_bone: continue
		var reference := space * animation.position_track_interpolate(track, jump.takeoff)
		for key in animation.track_get_key_count(track):
			var at: Vector3 = space * Vector3(animation.track_get_key_value(track, key))
			at.x = reference.x
			at.z = reference.z
			# Preserve the landing crouch, but remove the authored upward trajectory.
			at.y = minf(at.y, reference.y)
			animation.track_set_key_value(track, key, inverse * at)
	var library: AnimationLibrary
	if player.has_animation_library("__locomotion"):
		library = player.get_animation_library("__locomotion")
	else:
		library = AnimationLibrary.new()
		player.add_animation_library("__locomotion", library)
	library.add_animation(name, animation)
	var full_name := "__locomotion/" + name
	_clips[full_name] = player
	return full_name

func _discover(node: Node) -> void:
	if node is Skeleton3D:
		bone_count += node.get_bone_count()
		for index in node.get_bone_count():
			_bones[node.get_bone_name(index)] = node
	if node is AnimationPlayer:
		node.stop()
		# Never change shared imported animation resources across avatar instances.
		for library_name in node.get_animation_library_list():
			var original: AnimationLibrary = node.get_animation_library(library_name)
			var library := AnimationLibrary.new()
			for clip_name in original.get_animation_list():
				library.add_animation(clip_name, original.get_animation(clip_name).duplicate(true))
			node.remove_animation_library(library_name)
			node.add_animation_library(library_name, library)
		for clip in node.get_animation_list():
			if clip != "RESET" and not _clips.has(String(clip)): _clips[String(clip)] = node
	for child in node.get_children(): _discover(child)

func _sanitize(node: Node) -> void:
	# The stage owns lighting, camera and gameplay collision.
	for child in node.get_children():
		if child is Camera3D or child is Light3D:
			node.remove_child(child)
			child.free()
		else:
			if child is CollisionObject3D:
				child.collision_layer = 0
				child.collision_mask = 0
			_sanitize(child)

static func _collect_bounds(node: Node, parent_transform: Transform3D, boxes: Array[AABB], samples_per_surface := 0, reliable_box: Array = []) -> void:
	var combined := parent_transform
	if node is Node3D: combined *= node.transform
	if node is MeshInstance3D and node.mesh != null:
		var skeleton := node.get_node_or_null(node.skeleton) as Skeleton3D
		if node.skin != null and skeleton != null:
			_collect_skinned_bounds(node, skeleton, boxes, samples_per_surface, reliable_box)
		else:
			boxes.append(combined * node.mesh.get_aabb())
	for child in node.get_children(): _collect_bounds(child, combined, boxes, samples_per_surface, reliable_box)

static func _resolve_bind_transforms(instance: MeshInstance3D, skeleton: Skeleton3D) -> Array[Transform3D]:
	var skeleton_transform := Transform3D.IDENTITY
	var ancestor: Node = skeleton
	while ancestor != null:
		if ancestor is Node3D: skeleton_transform = ancestor.transform * skeleton_transform
		ancestor = ancestor.get_parent()
	var bind_transforms: Array[Transform3D] = []
	for index in instance.skin.get_bind_count():
		var bone := instance.skin.get_bind_bone(index)
		var bone_name := instance.skin.get_bind_name(index)
		if not bone_name.is_empty(): bone = skeleton.find_bone(bone_name)
		if bone < 0 or bone >= skeleton.get_bone_count(): return []
		bind_transforms.append(skeleton_transform * skeleton.get_bone_global_pose(bone) * instance.skin.get_bind_pose(index))
	return bind_transforms

static func _eval_skinned_surfaces(surfaces: Array[Dictionary], bind_transforms: Array[Transform3D], samples_per_surface: int, phase_offset := 0) -> Dictionary:
	var has_point := false
	var bounds := AABB()
	var downsampled := false
	var processed_vertices := 0
	for item: Dictionary in surfaces:
		var vertices: PackedVector3Array = item.vertices
		if vertices.is_empty(): continue
		var bones: PackedInt32Array = item.bones
		var weights: PackedFloat32Array = item.weights
		var influence_count := bones.size() / vertices.size()
		if influence_count not in [4, 8] or weights.size() != bones.size():
			return {"has_point": false, "bounds": AABB(), "downsampled": false, "invalid": true, "processed_vertices": processed_vertices}
		var stride := ceili(float(vertices.size()) / samples_per_surface) if samples_per_surface > 0 else 1
		if stride > 1:
			downsampled = true
		var start := mini(phase_offset, stride - 1) if phase_offset > 0 and stride > 1 else 0
		for vertex in range(start, vertices.size(), stride):
			processed_vertices += 1
			var raw_vertex := vertices[vertex]
			var point := Vector3.ZERO
			for influence in influence_count:
				var offset := vertex * influence_count + influence
				if weights[offset] <= 0.0: continue
				var bind := bones[offset]
				if bind < 0 or bind >= bind_transforms.size():
					return {"has_point": false, "bounds": AABB(), "downsampled": false, "invalid": true, "processed_vertices": processed_vertices}
				point += (bind_transforms[bind] * raw_vertex) * weights[offset]
			if not point.is_finite():
				return {"has_point": false, "bounds": AABB(), "downsampled": false, "invalid": true, "processed_vertices": processed_vertices}
			if not has_point:
				bounds = AABB(point, Vector3.ZERO)
				has_point = true
			else:
				bounds = bounds.expand(point)
	return {"has_point": has_point, "bounds": bounds, "downsampled": downsampled, "invalid": false, "processed_vertices": processed_vertices}

static func _collect_skinned_bounds(instance: MeshInstance3D, skeleton: Skeleton3D, boxes: Array[AABB], samples_per_surface: int, reliable_box: Array = []) -> void:
	# Skin binds map mesh vertices into bone space. A skinned mesh's node
	# transform alone is not its rendered transform (e.g. centimetre rigs).
	# Evaluate once, before animation starts, without requiring a renderer/tree.
	var bind_transforms := _resolve_bind_transforms(instance, skeleton)
	if bind_transforms.is_empty():
		return
	var surfaces: Array[Dictionary] = []
	for surface in instance.mesh.get_surface_count():
		var arrays := instance.mesh.surface_get_arrays(surface)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		if vertices.is_empty(): continue
		if arrays[Mesh.ARRAY_BONES] == null or arrays[Mesh.ARRAY_WEIGHTS] == null: continue
		surfaces.append({
			"vertices": vertices,
			"bones": arrays[Mesh.ARRAY_BONES] as PackedInt32Array,
			"weights": arrays[Mesh.ARRAY_WEIGHTS] as PackedFloat32Array,
		})
	if surfaces.is_empty():
		return
	var evaluated := _eval_skinned_surfaces(surfaces, bind_transforms, samples_per_surface)
	if evaluated.invalid:
		return
	# Any downsampled preview estimate is never marked reliable for shared caching.
	if evaluated.downsampled and not reliable_box.is_empty():
		reliable_box[0] = false
	if evaluated.has_point:
		boxes.append(evaluated.bounds)

func _fail(code: Error, message: String) -> Error:
	last_error = message
	return code
