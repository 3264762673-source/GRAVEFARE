## Installed Heimdall humanoid. Supplies the standard Character motions and
## attachment slots. Games can subclass it to use a fitted outfit scene.
class_name HeimdallAvatarProvider
extends CharacterSceneProvider

## Stock model ID for the default appearance.
const MODEL_ID := "gw.avatar.default.v1"
const _DEFAULT_ASSET_URL := "https://static-s3.neon-arcade.ai/heimdall/prod/official-avatars/2.wardrobe-20261225-01/6dae967171ef61b08d23/outfit_38.glb"
const _DEFAULT_ASSET_SHA256 := "6dae967171ef61b08d2366f5cb205e55ee455b919a7420ba37b8248370351259"
const _DEFAULT_BROTLI_URL := "https://static-s3.neon-arcade.ai/heimdall/prod/official-avatars/2.wardrobe-20261225-01/6f2b196396fe5e387d25/outfit_38.glb.br"
const _DEFAULT_BROTLI_SHA256 := "6f2b196396fe5e387d25b172dc32ccfad5076fa9334b57bd83634cff42f954b5"
const _DEFAULT_BROTLI_SIZE_BYTES := 1999530
const _DEFAULT_DECODED_BYTES := 3008840
const Parts := preload("res://addons/gamewave_sdk/platform/contracts/profile/avatar_parts.gd")
const Locomotion := preload("res://addons/gamewave_sdk/character/appearance/heimdall/locomotion.gd")
## Authored walk speed in world units per second at normal playback.
const WALK_REFERENCE_SPEED := Locomotion.WALKS_AT
## Authored run speed in world units per second at normal playback.
const RUN_REFERENCE_SPEED := Locomotion.RUNS_AT
## Maximum rendered height allowed by hip-span fitting before scaling down to
## [constant TARGET_VISUAL_HEIGHT]. Keeps short-legged avatars aligned with the
## 3.4-unit player capsule without altering standard proportions below the cap.
const MAX_VISUAL_HEIGHT := 3.55
## Target rendered height, in world units, used when hip-span fitting would
## exceed [constant MAX_VISUAL_HEIGHT].
const TARGET_VISUAL_HEIGHT := 3.5
const SharedMotions := preload("res://addons/gamewave_sdk/character/appearance/heimdall/shared_motions.gd")

const _BONES := {
	"Root": "Hips", "Torso": "Spine2", "Pelvis": "Hips", "Head": "Head",
	"LeftShoulder": "LeftShoulder", "RightShoulder": "RightShoulder",
	"LeftArm": "LeftArm", "RightArm": "RightArm",
	"LeftForearm": "LeftForeArm", "RightForearm": "RightForeArm",
	"LeftHand": "LeftHand", "RightHand": "RightHand",
	"LeftLeg": "LeftUpLeg", "RightLeg": "RightUpLeg",
	"LeftShin": "LeftLeg", "RightShin": "RightLeg",
	"LeftFoot": "LeftFoot", "RightFoot": "RightFoot",
}

var _attachments: Dictionary[String, Node3D] = {}
var _speed := 0.0
var _gait := ""
var _calibrated_gait := false
var _game_definition: CharacterDefinition
# Internal rig data owns per-Character clips; the fitted tracks are read-only
# until copied into this library.
class RigSetup extends RefCounted:
	var skeleton: Skeleton3D
	var library := AnimationLibrary.new()
	var placement: Transform3D
	var previous_scale: Vector3

# Internal detached data for the preparation worker. Gameplay gait fitting also
# supplies the standing origin for shared emotes on official avatars.
class MotionFit extends RefCounted:
	var gait: Locomotion
	var shared: SharedMotions

	func bake() -> AnimationLibrary:
		var result := gait.bake() if gait != null else null
		var locomotion_valid := gait != null and result != null
		if shared != null:
			if result == null:
				result = AnimationLibrary.new()
			shared.fit_into(result)
		if result != null:
			result.set_meta(&"heimdall_locomotion_valid", locomotion_valid)
		return result

# Internal worker result shared only by identical imported geometry.
class FitJob extends RefCounted:
	var captured := false
	var done := false
	var library: AnimationLibrary

static var _fitted_motions: Dictionary[String, AnimationLibrary] = {}
var _sdk_clips: Dictionary[String, String] = {}
var _fitted_key := ""
var _cache_fitted_motion := true
var _rig_setup: RigSetup

static func _download_description() -> CharacterDescription:
	return CharacterDescription.from_wire({
		"kind": "glb", "model_id": MODEL_ID,
		"asset": {
			"url": _DEFAULT_ASSET_URL,
			"sha256": _DEFAULT_ASSET_SHA256, "format": "glb",
			"brotli": {
				"url": _DEFAULT_BROTLI_URL,
				"sha256": _DEFAULT_BROTLI_SHA256, "size_bytes": _DEFAULT_BROTLI_SIZE_BYTES, "decoded_bytes": _DEFAULT_DECODED_BYTES,
			},
		},
	})

## Override to return a game-installed visual scene with an optional set of clips.
func model_scene() -> PackedScene:
	return null

## Returns optional bone animations for [method model_scene]. Override with
## a game-owned animation library or return null to use embedded animations.
func model_motion_library() -> AnimationLibrary:
	return SharedMotions.stock()

## Maps public Character action IDs to clip names. Games can extend the default
## mappings with their own action IDs.
func motion_bindings() -> Dictionary[String, String]:
	var bindings: Dictionary[String, String] = {}
	for action: String in CharacterDescription.ACTIONS:
		bindings[action] = action.trim_prefix("gw:")
	return bindings

## Installs the model, available clips and bone attachments. Static models can
## render without clips or sockets. This provider has no network-supplied parameters.
func configure(parameters: Dictionary) -> Error:
	if not parameters.is_empty():
		return ERR_INVALID_PARAMETER
	var scene := model_scene()
	if scene == null:
		return ERR_DOES_NOT_EXIST
	var entry := CharacterRegistration.new()
	entry.scene = scene
	var result := setup(entry, {})
	if result != OK:
		return result
	var default_extension: AnimationLibrary = _game_definition.motion_library if _game_definition != null else null
	var overrides: Dictionary = _game_definition.glb_bindings.get(MODEL_ID, {}) if _game_definition != null else {}
	var source := model_motion_library()
	_configure_rig(source, default_extension, overrides, source != null and source == SharedMotions.stock())
	return OK

func _stage_downloaded(model: Node3D, description: CharacterDescription, definition: CharacterDefinition, cache_fitted_motion := true) -> void:
	_game_definition = definition
	_cache_fitted_motion = cache_fitted_motion
	if description.kind == "parts":
		var geometry := []
		for slot: String in Parts.SLOTS:
			if description.parts.has(slot):
				var part: Dictionary = description.parts[slot]
				geometry.append([slot, part.asset.sha256, part.meshes])
		_fitted_key = JSON.stringify(geometry).sha256_text()
	else:
		_fitted_key = description.asset_sha256
	_scene_root = model
	add_child(model)
	_player = _find_player(model)

func _prepare_downloaded_rig() -> void:
	_rig_setup = _prepare_rig(SharedMotions.stock(), true)

func _fit_downloaded_rig(queue: Node, wanted: Callable, priority: int) -> AnimationLibrary:
	if _rig_setup == null:
		return null
	return await _fit_cached(queue, "official:" + _fitted_key, _capture_fit, wanted, priority, _cache_fitted_motion)

static func _fit_cached(queue: Node, key: String, capture: Callable, wanted: Callable, priority: int, cache_result := true) -> AnimationLibrary:
	while wanted.is_valid() and wanted.call():
		if _fitted_motions.has(key):
			var cached := _fitted_motions[key]
			_fitted_motions.erase(key)
			_fitted_motions[key] = cached
			return cached
		if not is_instance_valid(queue) or queue._stopping:
			return null
		var job: FitJob
		if cache_result:
			job = queue.motion_flights.get(key) as FitJob
			if job == null:
				job = FitJob.new()
				queue.motion_flights[key] = job
				_bake_fit(queue, key, job, capture, wanted, priority, true)
		else:
			job = FitJob.new()
			_bake_fit(queue, key, job, capture, wanted, priority, false)
		while not job.done and wanted.is_valid() and wanted.call():
			if not is_instance_valid(queue) or queue._stopping:
				break
			var tree := queue.get_tree() if queue.is_inside_tree() else (Engine.get_main_loop() as SceneTree)
			if tree == null:
				break
			await tree.process_frame
			if not is_instance_valid(queue) or not queue.is_inside_tree() or queue._stopping:
				break
		if job.done and job.captured:
			return job.library
		if not is_instance_valid(queue) or not queue.is_inside_tree() or queue._stopping:
			return null
		# The first Character can leave before collecting the snapshot. A
		# remaining Character can start its own capture on the next frame.
	return null

func _capture_fit() -> MotionFit:
	return _capture_motion_fit(_rig_setup)

func _capture_motion_fit(setup: RigSetup) -> MotionFit:
	return capture_gameplay_motions(setup.skeleton, setup.placement, _scene_root)

## Captures the rig and sole measurements used to fit shared gameplay motions.
static func capture_gameplay_motions(skeleton: Skeleton3D, placement: Transform3D, model: Node3D) -> MotionFit:
	var fit := MotionFit.new()
	if skeleton == null:
		return fit
	var stock := SharedMotions.stock()
	if stock != null:
		var shared := SharedMotions.new()
		if shared.capture(skeleton, stock):
			fit.shared = shared
	var gait := Locomotion.new()
	if gait.capture(skeleton, placement, model):
		fit.gait = gait
	return fit

static func _bake_fit(queue: Node, key: String, job: FitJob, capture: Callable, wanted: Callable, priority: int, cache_result := true) -> void:
	var captured: MotionFit = await queue.on_frame(capture, wanted, priority)
	if captured != null:
		var queue_alive: bool = is_instance_valid(queue) and queue.is_inside_tree() and not bool(queue._stopping)
		var needs_bake := captured.gait != null or captured.shared != null
		if needs_bake:
			if queue_alive:
				job.library = await queue.in_background(captured.bake, func() -> bool: return is_instance_valid(queue) and queue.is_inside_tree() and not bool(queue._stopping), priority)
			queue_alive = is_instance_valid(queue) and queue.is_inside_tree() and not bool(queue._stopping)
		if queue_alive and (not needs_bake or job.library != null):
			job.captured = true
			if cache_result:
				if _fitted_motions.size() >= 24:
					_fitted_motions.erase(_fitted_motions.keys()[0])
				_fitted_motions[key] = job.library
	job.done = true
	if cache_result and is_instance_valid(queue) and queue.motion_flights.get(key) == job:
		queue.motion_flights.erase(key)

func _finish_downloaded_rig(description: CharacterDescription, fitted: AnimationLibrary) -> void:
	# Packed scenes share embedded resources; loop modes belong to each player.
	if _player != null:
		for library_name in _player.get_animation_library_list():
			var library := _player.get_animation_library(library_name).duplicate_deep(Resource.DEEP_DUPLICATE_ALL) as AnimationLibrary
			_player.remove_animation_library(library_name)
			_player.add_animation_library(library_name, library)
	if _rig_setup != null:
		_finish_rig(_rig_setup, _game_definition.motion_library, fitted, true)
		_rig_setup = null
	var mappings := description.animation_bindings.duplicate()
	mappings.merge(_game_definition.glb_bindings.get(description.model_id, {}), true)
	_bind_motions(mappings)

func _configure_rig(source: AnimationLibrary, extension: AnimationLibrary, overrides: Dictionary, shared_locomotion: bool) -> void:
	var setup := _prepare_rig(source, shared_locomotion)
	if setup != null:
		var fitted: AnimationLibrary
		if shared_locomotion:
			fitted = _capture_motion_fit(setup).bake()
		_finish_rig(setup, extension, fitted, shared_locomotion)
	_bind_motions(overrides)

func _prepare_rig(source: AnimationLibrary, shared_locomotion: bool) -> RigSetup:
	var presentation := _scene_root.find_child("FrontPresentation", true, false) as Node3D
	if _scene_root.name == &"FrontPresentation":
		presentation = _scene_root
	if presentation != null:
		presentation.rotation = Vector3.ZERO
	var skeleton := _find_skeleton(_scene_root)
	if skeleton == null:
		return null
	var setup := RigSetup.new()
	setup.skeleton = skeleton
	if _compatible_rest(skeleton, source):
		var model_scale: Variant = source.get_meta(&"heimdall_model_scale", 1.0)
		if _valid_motion_scale(model_scale):
			if not shared_locomotion or source != SharedMotions.stock():
				_copy_tracks(source, setup.library, skeleton)
			_scene_root.scale *= float(model_scale)
			_calibrated_gait = source.has_meta(&"heimdall_bone_rest")
	setup.previous_scale = _scene_root.scale
	if shared_locomotion:
		setup.placement = _rig_placement(skeleton)
		if not _calibrated_gait:
			var hips := _find_bone(skeleton, "Hips")
			var toe := _find_bone(skeleton, "LeftToeBase")
			if hips >= 0 and toe >= 0:
				var hips_height := (setup.placement * skeleton.get_bone_global_rest(hips).origin).y
				var toe_height := (setup.placement * skeleton.get_bone_global_rest(toe).origin).y
				var span := hips_height - toe_height
				if span >= 0.10:
					var fit := clampf(1.43 / span, 0.25, 5.0)
					# Short-legged avatars would be overscaled by hip-span fitting
					# alone. Cap tall results smoothly to the player capsule height.
					var visual_height := _rest_visual_height(skeleton, setup.placement)
					if visual_height >= 0.25 and visual_height * fit > MAX_VISUAL_HEIGHT:
						fit = clampf(TARGET_VISUAL_HEIGHT / visual_height, 0.001, 5.0)
					_scene_root.scale *= fit
					setup.placement = _rig_placement(skeleton)
	return setup

# Height of the skinned meshes in their rest pose, in provider space. When the
# skeleton rest matches the skin bind pose (the usual glTF case) every bind maps
# the mesh by the same transform, so the mesh AABB gives the exact extent.
# Other rigs evaluate every vertex with the GLB view's tested skinning helper.
func _rest_visual_height(skeleton: Skeleton3D, placement: Transform3D) -> float:
	var bounds := AABB()
	var found := false
	for mesh: MeshInstance3D in _scene_root.find_children("*", "MeshInstance3D", true, false):
		if mesh.mesh == null or mesh.skin == null or mesh.get_node_or_null(mesh.skeleton) != skeleton:
			continue
		var box := _skinned_rest_bounds(mesh, skeleton, placement)
		if box.size.y <= 0.0:
			continue
		bounds = bounds.merge(box) if found else box
		found = true
	return bounds.size.y if found else 0.0

static func _skinned_rest_bounds(mesh: MeshInstance3D, skeleton: Skeleton3D, placement: Transform3D) -> AABB:
	var skin := mesh.skin
	var binds: Array[Transform3D] = []
	for bind in skin.get_bind_count():
		var bone := skin.get_bind_bone(bind)
		var bone_name := skin.get_bind_name(bind)
		if not bone_name.is_empty():
			bone = skeleton.find_bone(bone_name)
		if bone < 0 or bone >= skeleton.get_bone_count():
			return AABB()
		binds.append(placement * skeleton.get_bone_global_rest(bone) * skin.get_bind_pose(bind))
	if binds.is_empty():
		return AABB()
	if _uniform_axis_aligned(binds):
		return binds[0] * mesh.mesh.get_aabb()
	var surfaces: Array[Dictionary] = []
	for surface in mesh.mesh.get_surface_count():
		var arrays := mesh.mesh.surface_get_arrays(surface)
		if arrays.is_empty() or not arrays[Mesh.ARRAY_BONES] is PackedInt32Array or not arrays[Mesh.ARRAY_WEIGHTS] is PackedFloat32Array:
			continue
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		if vertices.is_empty():
			continue
		surfaces.append({"vertices": vertices, "bones": arrays[Mesh.ARRAY_BONES], "weights": arrays[Mesh.ARRAY_WEIGHTS]})
	var evaluated := GWGlbAvatarView._eval_skinned_surfaces(surfaces, binds, 0)
	return evaluated.bounds if evaluated.has_point and not evaluated.invalid else AABB()

# True when every bind carries the same transform and that transform only
# permutes, scales and translates axes, so transforming an AABB stays exact.
static func _uniform_axis_aligned(binds: Array[Transform3D]) -> bool:
	var first := binds[0]
	var scale := first.basis.get_scale().length()
	for bind in binds:
		var turn := (bind.basis.x - first.basis.x).length() + (bind.basis.y - first.basis.y).length() \
			+ (bind.basis.z - first.basis.z).length()
		if turn > scale * 0.0001 or bind.origin.distance_to(first.origin) > 0.0005:
			return false
	for column: Vector3 in [first.basis.x, first.basis.y, first.basis.z]:
		var largest := maxf(absf(column.x), maxf(absf(column.y), absf(column.z)))
		if largest <= 0.0 or absf(column.x) + absf(column.y) + absf(column.z) > largest * 1.0001:
			return false
	return true

static func _find_skeleton(model: Node3D) -> Skeleton3D:
	if model is Skeleton3D:
		return model
	var matches := model.find_children("*", "Skeleton3D", true, false)
	return matches[0] as Skeleton3D if matches.size() == 1 else null

static func _valid_motion_scale(value: Variant) -> bool:
	return (value is float or value is int) and is_finite(value) and value > 0.0

func _bind_motions(overrides: Dictionary) -> void:
	if _player == null:
		return
	_apply_bindings(motion_bindings())
	if _game_definition != null:
		for action: String in _game_definition.action_durations:
			var clip := action.trim_prefix("gw:")
			if not _animations.has(clip) and _player.has_animation(clip):
				_animations[clip] = clip
		_apply_bindings(_game_definition.motion_bindings)
	_apply_bindings(overrides)

func _apply_bindings(bindings: Dictionary) -> void:
	for action: String in bindings:
		var clip := String(bindings[action])
		if _player.has_animation(clip):
			_animations[action.trim_prefix("gw:")] = clip
		elif _sdk_clips.has(clip):
			_animations[action.trim_prefix("gw:")] = _sdk_clips[clip]

func _finish_rig(setup: RigSetup, extension: AnimationLibrary, fitted: AnimationLibrary, shared_locomotion: bool) -> void:
	var skeleton := setup.skeleton
	if fitted != null:
		_calibrated_gait = true
	elif shared_locomotion:
		_scene_root.scale = setup.previous_scale
	_attach_sockets(skeleton)
	var fallback := fitted if fitted != null else setup.library
	_install_supplement(skeleton, fallback, extension)

func _install_supplement(skeleton: Skeleton3D, fallback: AnimationLibrary, extension: AnimationLibrary) -> void:
	var local := AnimationLibrary.new()
	var skeleton_path := NodePath(".")
	if _player != null:
		skeleton_path = _player.get_node(_player.root_node).get_path_to(skeleton)
	if fallback != null:
		_copy_tracks(fallback, local, skeleton, skeleton_path)
	if _compatible_rest(skeleton, extension):
		_copy_tracks(extension, local, skeleton, skeleton_path)
	if local.get_animation_list().is_empty():
		return
	if _player == null:
		_player = AnimationPlayer.new()
		skeleton.add_child(_player)
		_player.add_animation_library(&"", local)
		return
	# Preserve the authored player and all its node, facial and bone tracks.
	var native_idle := _player.get_animation(&"idle") if _player.has_animation(&"idle") else null
	if fallback != null and fallback.has_animation(&"idle"):
		SharedMotions.align_hip_origins(skeleton, local, skeleton_path, [_player], native_idle)
	var library_name := "__sdk"
	while _player.has_animation_library(library_name):
		library_name += "_"
	_player.add_animation_library(library_name, local)
	for clip in local.get_animation_list():
		var key := String(clip)
		var qualified := library_name + "/" + key
		_sdk_clips[key] = qualified
		if not _player.has_animation(clip):
			_animations[key] = qualified

func _rig_placement(skeleton: Skeleton3D) -> Transform3D:
	var placement := Transform3D.IDENTITY
	var node: Node3D = skeleton
	while node != self:
		placement = node.transform * placement
		node = node.get_parent_node_3d()
	return placement


static func _compatible_rest(skeleton: Skeleton3D, source: AnimationLibrary) -> bool:
	if source == null:
		return false
	var rest: Variant = source.get_meta(&"heimdall_bone_rest", {})
	if not rest is Dictionary:
		return false
	for bone: Variant in rest:
		if not (bone is String or bone is StringName) or not rest[bone] is Transform3D:
			return false
		var index := skeleton.find_bone(StringName(bone))
		if index < 0 or not skeleton.get_bone_rest(index).is_equal_approx(rest[bone]):
			return false
	return true

static func _copy_tracks(source: AnimationLibrary, target: AnimationLibrary, skeleton: Skeleton3D, skeleton_path := NodePath(".")) -> void:
	for name: StringName in source.get_animation_list():
		var original := source.get_animation(name)
		if not _matches_motion_tracks(original, skeleton):
			continue
		var clip := original.duplicate() as Animation
		for track in clip.get_track_count():
			clip.track_set_path(track, NodePath(String(skeleton_path) + ":" + String(clip.track_get_path(track).get_subname(0))))
		if target.has_animation(name):
			target.remove_animation(name)
		target.add_animation(name, clip)

static func _matches_motion_tracks(clip: Animation, skeleton: Skeleton3D) -> bool:
	if clip.get_track_count() == 0:
		return false
	for track in clip.get_track_count():
		if clip.track_get_type(track) not in [Animation.TYPE_POSITION_3D, Animation.TYPE_ROTATION_3D, Animation.TYPE_SCALE_3D]:
			return false
		var path := clip.track_get_path(track)
		if path.get_subname_count() != 1 or skeleton.find_bone(path.get_subname(0)) < 0:
			return false
	return true

func _attach_sockets(skeleton: Skeleton3D) -> void:
	# Preserve world-unit equipment sizing on centimeter-scale bones.
	var rig_scale := _relative_scale(skeleton)
	for slot: String in _BONES:
		var index := _find_bone(skeleton, _BONES[slot])
		if index < 0:
			continue
		var socket := BoneAttachment3D.new()
		socket.name = slot + "Socket"
		socket.bone_name = skeleton.get_bone_name(index)
		skeleton.add_child(socket)
		var anchor := Node3D.new()
		anchor.name = "EquipmentOrigin"
		anchor.scale = Vector3.ONE / rig_scale
		socket.add_child(anchor)
		_attachments[slot] = anchor

func _find_bone(skeleton: Skeleton3D, suffix: String) -> int:
	for i in skeleton.get_bone_count():
		var bone := String(skeleton.get_bone_name(i))
		if bone == suffix or bone == "mixamorig_" + suffix or bone == "mixamorig:" + suffix:
			return i
	return -1

func _relative_scale(node: Node3D) -> float:
	var scale_factor := 1.0
	while node != self:
		scale_factor *= absf(node.scale.x)
		node = node.get_parent_node_3d()
	return maxf(scale_factor, 0.0001)

## Returns the animated attachment point for a standard equipment slot.
func get_socket(slot: String) -> Node3D:
	return _attachments.get(slot)

## Plays a mapped default or emote.
func play_motion(action: String) -> void:
	_gait = action.trim_prefix("gw:")
	super.play_motion(action)
	_update_speed()

## Scales the gait as horizontal travel changes. Timed actions use their
## authored duration.
func set_movement_speed(speed: float) -> void:
	_speed = speed
	_update_speed()

func _update_speed() -> void:
	if _player == null:
		return
	var reference := 0.0
	if _calibrated_gait:
		reference = WALK_REFERENCE_SPEED if _gait == "walk" else RUN_REFERENCE_SPEED if _gait == "run" else 0.0
	_player.speed_scale = clampf(_speed / reference, 0.0, 1.5) if reference > 0.0 and _speed > 0.0 else 1.0
