## Reusable presentation for gameplay, preview and the Debug editor.
class_name Character
extends Node3D

const Preparation := preload("res://addons/gamewave_sdk/character/appearance/preparation_queue.gd")
const PartsLoader := preload("res://addons/gamewave_sdk/character/appearance/heimdall/parts_loader.gd")
## Emitted after a description finished loading and its view replaced the previous one.
signal loaded(description: CharacterDescription)
## Emitted when loading failed; [param code] is the error code (also in [member last_error]).
signal failed(code: String)
## Emitted by [method play] when the current view has no motion for [param action].
signal action_unsupported(action: String)
## Emitted after a new view is installed; [param actions] is the result of [method available_actions].
signal capabilities_changed(actions: PackedStringArray)
signal _entry_presentation_changed
signal _fallback_installed
## Character-local anchor for the default Player3D nameplate. Custom scenes can adjust it to their model.
@export var nameplate_offset := Vector3(0, 4.15, 0)
## [CharacterDefinition] that supplies providers, registrations, motions and asset rules.
var definition: CharacterDefinition = CharacterDefinition.new()
## Deprecated compatibility flag for existing showroom scripts. Stock animations use provider timing.
var preview_mode := false
## Error code of the last failed [method load_description]; empty after a successful call start.
var last_error := ""
var _view: Node3D
var _loader: CharacterAssetLoader
var _generation := 0
var _first_load_failed := false
var _parts_loader: PartsLoader
var _prepared_model: Node3D
var _entry_presentation_held := false
var _preparation_priority := 0
var _loading_queued := false
var _action := "gw:idle"
var _speed := 0.0
var _description: CharacterDescription
## Internal Character policy: first-load failures and GLB downloads stay empty.
var defer_entry_fallback := false

## Ask the owning player to replicate an authoritative action. Standalone previews use play().
func play_action(action: String) -> Error:
	if not _request_action.is_valid(): return ERR_UNAVAILABLE
	return _request_action.call(action)

var _request_action: Callable

## Compatibility setting. Current providers use their native animation rate.
func set_animation_update_rate(hz: float) -> Error:
	if not is_finite(hz) or (hz != 0.0 and (hz < 10.0 or hz > 60.0)):
		return ERR_INVALID_PARAMETER
	return OK

## Returns 0 for native animation cadence.
func get_animation_update_rate() -> float:
	return 0.0

## Installs the local placeholder without cancelling a pending selected GLB.
## This does not emit loaded or change the requested description.
func install_entry_fallback() -> void:
	if not is_instance_valid(_view): show_loading()
	capabilities_changed.emit(available_actions())

## Shows the bundled opaque loading view unless a view is already installed.
## The legacy opacity argument is ignored. The loading view supplies no equipment sockets.
func show_loading(_translucent := true) -> void:
	if is_instance_valid(_view): return
	_replace(CharacterLoadingView.new())
	play(_action, true)
	set_speed(_speed)

func _schedule_remote_loading(update_visibility: Callable) -> void:
	if _loading_queued or not _needs_loading_view():
		return
	_loading_queued = true
	CharacterLoadingView._prefetch()
	while _needs_loading_view() and CharacterLoadingView._prefetch_pending():
		await get_tree().process_frame
	if _needs_loading_view():
		var queue := Preparation.for_tree(get_tree())
		await queue.on_frame(_install_loading_view.bind(update_visibility), _needs_loading_view, 0)
	_loading_queued = false

func _needs_loading_view() -> bool:
	return is_inside_tree() and not is_queued_for_deletion() and not is_instance_valid(_view)

func _install_loading_view(update_visibility: Callable) -> void:
	show_loading()
	if update_visibility.is_valid():
		update_visibility.call()

func _hold_entry_presentation(held: bool) -> void:
	if _entry_presentation_held == held:
		return
	_entry_presentation_held = held
	_entry_presentation_changed.emit()

## Replaces the view with one built from [param value]; a newer call supersedes an older one. Awaitable: remote GLB files are fetched and verified.
## Returns [constant OK] when installed, [constant ERR_SKIP] when superseded or removed from the tree, otherwise [constant ERR_UNAVAILABLE] after emitting [signal failed]. Standalone previews may install a failure placeholder. Managed profile observers keep the loading view until the server activates the Character.
func load_description(value: CharacterDescription) -> Error:
	last_error=""
	_first_load_failed = false
	_generation += 1
	var generation := _generation
	_discard_prepared()
	if _loader == null:
		_loader = CharacterAssetLoader.new()
		add_child(_loader)
		_loader._first_attempt_failed.connect(_use_first_failure_fallback)
	_loader.cancel()
	_loader._priority = _preparation_priority
	_loader._retry_transient = defer_entry_fallback and definition.appearance_source == CharacterDefinition.AppearanceSource.USER_PROFILE
	if is_instance_valid(_parts_loader):
		_parts_loader.queue_free()
		_parts_loader = null
	if value == null or value.copy() == null: return _failed("DESCRIPTION_INVALID")
	var requested := value.copy()
	var d := requested.copy()
	_description = requested
	var registration: CharacterRegistration
	var provider_script: Script
	if d.kind == "factory":
		if definition.appearances.has(d.model_id) and definition.providers.has(d.model_id):
			return _fallback("MODEL_REGISTRATION_CONFLICT")
		registration = definition.appearance_registration(d.model_id)
		if registration != null and registration.kind == CharacterRegistration.Kind.GLB:
			if not d.parameters.is_empty(): return _fallback("MODEL_PARAMETERS_INVALID")
			d = CharacterDescription.from_wire(registration.glb_description)
			if d == null: return _fallback("MODEL_REGISTRATION_INVALID")
		elif registration == null or registration.kind == CharacterRegistration.Kind.PROVIDER:
			provider_script = registration.provider_script if registration != null else definition.providers.get(d.model_id)
			if provider_script == HeimdallAvatarProvider:
				if not d.parameters.is_empty(): return _fallback("MODEL_PARAMETERS_INVALID")
				if not ResourceLoader.exists(HeimdallAvatarProvider._BUNDLED_MODEL_PATH):
					# Embedded viewers can explicitly omit the bundled model.
					d = HeimdallAvatarProvider._download_description()
	var candidate: Node3D
	match d.kind:
		"factory":
			if registration != null and registration.kind == CharacterRegistration.Kind.SCENE:
				if registration.scene == null or not registration.scene.can_instantiate(): return _fallback("MODEL_REGISTRATION_INVALID")
				var adapter := CharacterSceneProvider.new()
				var setup_error := adapter.setup(registration, d.parameters)
				if setup_error != OK:
					adapter.free()
					return _fallback("MODEL_PARAMETERS_INVALID" if setup_error == ERR_INVALID_PARAMETER else "MODEL_SCENE_INVALID")
				candidate = adapter
			else:
				if provider_script == null or not provider_script.can_instantiate(): return _fallback("MODEL_UNSUPPORTED")
				var provider: Variant = provider_script.new()
				if not provider is CharacterProvider:
					if provider is Node: provider.free()
					return _fallback("MODEL_PROVIDER_INVALID")
				if provider is HeimdallAvatarProvider:
					provider._game_definition = definition
				if provider.configure(d.parameters.duplicate(true)) != OK:
					provider.free()
					return _fallback("MODEL_PARAMETERS_INVALID")
				candidate = provider
		"parts":
			var assembly := PartsLoader.new()
			assembly.priority = _preparation_priority
			assembly.progressive = _loader._retry_transient
			assembly.wait_for_initial_hair = not is_instance_valid(_view) or _view is CharacterLoadingView
			assembly._base_failed.connect(_use_first_failure_fallback.bind(generation), CONNECT_ONE_SHOT)
			_parts_loader = assembly
			add_child(assembly)
			var model := await assembly.build(d, definition)
			if generation != _generation or not is_inside_tree():
				if model != null:
					model.free()
				return ERR_SKIP
			if model == null or not assembly.progressive:
				assembly.queue_free()
				_parts_loader = null
			if model == null:
				return _failed("PARTS_LOAD_FAILED")
			candidate = await _prepare_official(d, generation, model)
		"glb":
			# Keep a previously loaded appearance until the new asset is ready.
			# Fixed first loads wait without an unrelated provisional model.
			if not defer_entry_fallback and definition.appearance_source != CharacterDefinition.AppearanceSource.FIXED:
				show_loading(true)
			var path := await _loader.fetch(d, definition)
			if generation != _generation or not is_inside_tree(): return ERR_SKIP
			if path.is_empty(): return _failed(_loader.last_error)
			var queue := Preparation.for_tree(get_tree())
			var wanted := _preparation_current.bind(generation)
			if d.model_id == HeimdallAvatarProvider.MODEL_ID:
				var scene := await PartsLoader._prepare_model(queue, path, true, d.asset_sha256, wanted, _preparation_priority)
				if not _preparation_current(generation): return ERR_SKIP
				if scene != null:
					candidate = await _prepare_official(d, generation, null, scene)
			else:
				candidate = await queue.on_frame(_prepare_glb.bind(path, d), wanted, _preparation_priority)
				if candidate != null and _preparation_current(generation):
					var glb := candidate as GWGlbAvatarView
					_prepared_model = glb
					var motions := await HeimdallAvatarProvider._fit_cached(queue, "glb:" + d.asset_sha256, glb._capture_shared_motions, wanted, _preparation_priority)
					if not _preparation_current(generation):
						return ERR_SKIP
					glb._install_shared_motions(motions, definition.motion_library)
					_bind_glb_motions(glb, d)
					_prepared_model = null
	if not _preparation_current(generation):
		if candidate != null:
			candidate.free()
		return ERR_SKIP
	if candidate == null:
		return _failed("ASSET_IMPORT_FAILED")
	if _entry_presentation_held:
		# Keep the candidate detached so the queued loading view can still appear.
		_prepared_model = candidate
		while _entry_presentation_held and _preparation_current(generation):
			await _entry_presentation_changed
		if not _preparation_current(generation):
			return ERR_SKIP
		_prepared_model = null
	_replace(candidate)
	play(_action, true)
	set_speed(_speed)
	capabilities_changed.emit(available_actions())
	loaded.emit(requested.copy())
	return OK

func _prepare_glb(path: String, d: CharacterDescription) -> Node3D:
	var glb := GWGlbAvatarView.new()
	if glb._load_glb(path, d.asset_sha256) != OK:
		glb.free()
		return null
	for slot: String in definition.glb_sockets.get(d.model_id, {}):
		var binding: Dictionary = definition.glb_sockets[d.model_id][slot]
		glb.bind_socket(slot, binding.bone, binding.get("transform", Transform3D.IDENTITY))
	_apply_placement(glb, d)
	return glb

func _bind_glb_motions(glb: GWGlbAvatarView, d: CharacterDescription) -> void:
	var mapping := {}
	for key: String in definition.motion_bindings:
		mapping[key.trim_prefix("gw:")] = definition.motion_bindings[key]
	for key: String in d.animation_bindings:
		mapping[key.trim_prefix("gw:")] = d.animation_bindings[key]
	var overrides: Dictionary = definition.glb_bindings.get(d.model_id, {})
	for key: String in overrides:
		mapping[key.trim_prefix("gw:")] = overrides[key]
	glb.set_motion_overrides(mapping)

func _prepare_official(d: CharacterDescription, generation: int, model: Node3D, scene: PackedScene = null) -> Node3D:
	_prepared_model = model
	var queue := Preparation.for_tree(get_tree())
	var wanted := _preparation_current.bind(generation)
	var avatar: HeimdallAvatarProvider = await queue.on_frame(_stage_official.bind(d, model, scene), wanted, _preparation_priority)
	if not _preparation_current(generation) or avatar == null:
		return null
	var fitted := await avatar._fit_downloaded_rig(queue, wanted, _preparation_priority)
	if not _preparation_current(generation):
		return null
	return await queue.on_frame(_finish_official.bind(d, avatar, fitted), wanted, _preparation_priority)

func _stage_official(d: CharacterDescription, model: Node3D, scene: PackedScene) -> HeimdallAvatarProvider:
	if scene != null:
		model = scene.instantiate() as Node3D
	if model == null:
		return null
	var avatar := HeimdallAvatarProvider.new()
	_prepared_model = avatar
	avatar._stage_downloaded(model, d, definition)
	avatar._prepare_downloaded_rig()
	return avatar

func _apply_placement(candidate: Node3D, d: CharacterDescription) -> void:
	candidate.scale = Vector3.ONE * d.visual_scale
	candidate.rotation_degrees = d.visual_rotation
	candidate.position = d.visual_offset

func _finish_official(d: CharacterDescription, avatar: HeimdallAvatarProvider, fitted: AnimationLibrary) -> Node3D:
	avatar._finish_downloaded_rig(d, fitted)
	if d.kind == "glb":
		_apply_placement(avatar, d)
	_prepared_model = null
	return avatar

func _preparation_current(generation: int) -> bool:
	return generation == _generation and is_inside_tree() and not is_queued_for_deletion()

func _discard_prepared() -> void:
	if is_instance_valid(_prepared_model):
		_prepared_model.free()
	_prepared_model = null
	_entry_presentation_changed.emit()

func _replace(candidate: Node3D) -> void:
	if is_instance_valid(_view):
		remove_child(_view)
		_view.queue_free()
	_view = candidate
	add_child(_view)
func _fallback(code: String) -> Error:
	if not defer_entry_fallback and not is_instance_valid(_view):
		show_loading()
		capabilities_changed.emit(available_actions())
	return _failed(code)
func _use_first_failure_fallback(generation := -1) -> void:
	if generation >= 0 and not _preparation_current(generation): return
	if not defer_entry_fallback or definition.appearance_source != CharacterDefinition.AppearanceSource.USER_PROFILE:
		return
	if is_instance_valid(_view) or not is_inside_tree() or is_queued_for_deletion(): return
	_first_load_failed = true
	install_entry_fallback()
	_fallback_installed.emit()

func _failed(code: String) -> Error:
	last_error=code
	_use_first_failure_fallback()
	if not is_instance_valid(_view) and not defer_entry_fallback: show_loading()
	failed.emit(code)
	return ERR_UNAVAILABLE
## Plays [param action] on the view (e.g. [code]gw:walk[/code]). With [param restart] false an unchanged action is ignored. Emits [signal action_unsupported] when the view lacks the motion.
func play(action: String, restart := false) -> void:
	if action == _action and not restart: return
	_action = action
	if not is_instance_valid(_view): return
	var motion := action.trim_prefix("gw:")
	if not _supports_motion(motion):
		action_unsupported.emit(action)
		if action == "gw:death" and _view is GWGlbAvatarView: _view.hold_pose()
		return
	_view.play_motion(motion)
	if restart and _view.has_method("seek_motion"): _view.seek_motion(0.0)
## Seeks the current motion to [param seconds] if the view supports seeking.
func seek(seconds: float) -> void:
	if is_instance_valid(_view) and _view.has_method("seek_motion"): _view.seek_motion(seconds)
## Sets the travel speed in units per second that drives gait cadence; negative values are clamped to 0.
func set_speed(speed: float) -> void:
	_speed = maxf(0.0,speed)
	if is_instance_valid(_view) and _view.has_method("set_movement_speed"):
		_view.set_movement_speed(_speed)
## Returns the Node3D attachment point named [param slot] on the current view, or null.
func socket(slot: String) -> Node3D:
	return _view.get_socket(slot) if is_instance_valid(_view) and not _view is CharacterLoadingView else null
func _exit_tree() -> void:
	_generation += 1
	if is_instance_valid(_loader): _loader.cancel()
	_discard_prepared()

## Returns the action IDs the current view can play.
func available_actions() -> PackedStringArray:
	var result:=PackedStringArray()
	if not is_instance_valid(_view) or _view is CharacterLoadingView: return result
	for action: String in CharacterDescription.ACTIONS+definition.action_durations.keys()+definition.block_motions.keys():
		if action in result: continue
		if _supports_motion(action.trim_prefix("gw:")): result.append(action)
	return result

func _supports_motion(motion: String) -> bool:
	if _view is GWGlbAvatarView: return _view.has_motion(motion)
	if _view is CharacterProvider: return _view.supports_motion(motion)
	return false
