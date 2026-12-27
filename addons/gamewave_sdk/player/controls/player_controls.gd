## Local-only optional typed Player controls. Attach once to the owning GameSession.
## Never changes the global InputMap. Device presets own and release requested mouse capture.
##
## Opt-in, client only: a game that does not call [method attach] keeps its own camera and input. A session has one attachment; a repeated [method attach] returns the existing controller and ignores the new options, so call [method detach] first to change the configuration. Options are copied at attachment. To send your own input instead, set [member PlayerControlsConfig.input_enabled] to false and call [method GameSession.set_controls]. Defaults: WASD or arrow keys move relative to the camera, Shift runs, Space jumps, V toggles first/third person when enabled, right-drag orbits, wheel or trackpad zooms (field of view in first person, distance in third person). The view does not recenter while walking. Text-field focus ([LineEdit], [TextEdit]), lost window focus, death, a session that is not ready and leaving the session clear movement input. Camera height and distance are world units. The third-person camera retracts before obstacles on [member PlayerControlsConfig.camera_collision_mask] (see [member PlayerControlsConfig.avoid_obstacles]); first person does not. Camera and controls never change server movement, jump permission or collision.
## The default scroll mode preserves input-profile behavior after SDK updates. Select [member PlayerControlsConfig.scroll_mode] for orbit/zoom mapping in stock Godot and controlled runtimes.
class_name PlayerControls
extends Node
## Whether this controller confirmed ownership of mouse capture.
signal capture_changed(captured: bool)
## Pointer lock was rejected; drag look and ordinary actions remain available.
signal capture_failed()
## Result from the existing interaction operation; UNKNOWN remains UNKNOWN.
signal interaction_completed(result: SessionResult)
## Local input submission error, emitted only when its value changes.
signal input_error(error: Error)
## A game-owned touch was canceled by focus, suspension, resize, detachment or OS cancellation.
signal touch_canceled(control: Control, index: int)
## Metadata key enforcing one controls owner per session.
const OWNER_META := &"gamewave_player_controls"
const _Runtime := preload("res://addons/gamewave_sdk/platform/adapters/godot/player_input_runtime.gd")
## Active configuration (a private copy of the one passed to [method attach]).
var config: PlayerControlsConfig
## Camera created by the controller when [member PlayerControlsConfig.camera_enabled] is set; otherwise null.
var camera: Camera3D
var _camera_arm: SpringArm3D
## Camera yaw in radians; also the heading used to rotate movement input.
var yaw := 0.0:
	get:
		if _input_driver != null: _input_driver.flush_look()
		return yaw
	set(value):
		if _input_driver != null: _input_driver.flush_look()
		yaw = value
## Camera pitch in radians.
var pitch := 0.0:
	get:
		if _input_driver != null: _input_driver.flush_look()
		return pitch
	set(value):
		if _input_driver != null: _input_driver.flush_look()
		pitch = value
## Current third-person camera distance.
var distance := 0.0
## Whether the camera is in first person. Change with [method set_first_person].
var first_person := false
var _session: GameSession
var _actor: Node3D
var _lifecycle: Player3D
var _controls_script: Script
var _previous_camera: Camera3D
var _hidden_actor: Player3D
var _previous_visibility := true
var _input_driver: Node
var _suspended := false
var _detached := false
var _first_fov := 75.0
var _last_sent := false
var _target := Vector3.ZERO
var _target_initialized := false
var _last_input_error: Error = OK
var _safe_shoulder := Vector3.ZERO
var _shoulder_query := PhysicsShapeQueryParameters3D.new()
var _shoulder_sphere: SphereShape3D
var _aiming := false
var _shoulder_side := 1.0
var _view_distance := -1.0
var _third_person_mode := PlayerControlsConfig.ViewMode.ORBIT

## Attaches local controls to [param session] and returns the controller. Client only; each frame it uses [method GameSession.set_controls] for the game-owned typed model, and drives the camera for the local game-owned Player (an appearance is optional). An existing controller on the session is returned unchanged; detach it first to use a different configuration.
## Returns null when the session is not in the tree, terminal or queued for deletion, on a dedicated-server build, or when [param options] fails [method PlayerControlsConfig.is_valid]. A null [param options] uses defaults.
static func attach(session: GameSession, options: PlayerControlsConfig = null) -> PlayerControls:
	if not is_instance_valid(session) or not session.is_inside_tree() or session.is_queued_for_deletion() or session.is_terminal() \
		or OS.has_feature("dedicated_server"):
		return null
	if session.has_meta(OWNER_META):
		var existing: Variant = session.get_meta(OWNER_META)
		if is_instance_valid(existing) and existing is PlayerControls and not existing._detached:
			return existing
	var settings := options if options != null else PlayerControlsConfig.new()
	if not settings.is_valid(): return null
	var controller := PlayerControls.new()
	controller._session = session
	controller.config = settings.duplicate(true)
	# Callable is runtime-only and Resource.duplicate copies stored properties.
	controller.config.input_submitter = settings.input_submitter
	controller._input_driver = _Runtime.bind_player_input("controls", controller, controller._binding_options(session.get_window())) as Node
	if controller._input_driver == null:
		controller.free()
		push_error("Player input is unavailable. Use a compatible GameWave Player or install this project's editor input runtime with the GameWave CLI.")
		return null
	session.set_meta(OWNER_META, controller)
	session.add_child(controller)
	return controller

# The host owns device and gesture state. These callbacks apply its results to this
# attachment. Earlier providers use only the window and the original controller ABI.
func _binding_options(window: Window) -> Dictionary:
	return {
		"window": window,
		"config": config,
		"can_control": _can_control,
		"invalidate": _clear_input,
		"heading": _heading,
		"pitch": func() -> float: return pitch,
		"look": _apply_look,
		"orbit_yaw": func(delta: float) -> void: yaw = wrapf(yaw + delta, -PI, PI),
		"zoom": zoom,
		"toggle_view": func() -> void: set_first_person(not first_person),
		"aim": func(held: bool) -> void: _aiming = held,
		"swap_shoulder": func() -> void: _shoulder_side *= -1.0,
		"action": _dispatch_action,
		"capture_changed": capture_changed.emit,
		"capture_failed": capture_failed.emit,
		"touch_canceled": touch_canceled.emit,
		"touch_text": _touch_text,
		"assign_touch_text": _assign_touch_text,
	}

func _ready() -> void:
	# Run after Character presentation, so camera and body use the same frame.
	process_priority = 100
	yaw = wrapf(deg_to_rad(config.initial_yaw_degrees), -PI, PI)
	pitch = deg_to_rad(config.pitch_degrees)
	distance = config.distance
	first_person = config._starts_in_first_person()
	if config.view_mode == PlayerControlsConfig.ViewMode.SHOULDER: _third_person_mode = config.view_mode
	_first_fov = config.first_person_fov
	if config.camera_enabled:
		var viewport := get_viewport()
		_previous_camera = viewport.get_camera_3d() if viewport != null else null
		_camera_arm = SpringArm3D.new()
		_camera_arm.name = "CameraArm"
		var sphere := SphereShape3D.new()
		sphere.radius = config.camera_collision_radius
		_camera_arm.shape = sphere
		_camera_arm.margin = config.camera_collision_margin
		add_child(_camera_arm)
		camera = Camera3D.new()
		camera.name = "CharacterCamera"
		camera.fov = config.third_person_fov
		camera.near = 0.05
		_camera_arm.add_child(camera)
		camera.clear_current(false)
		if is_instance_valid(_previous_camera): _previous_camera.make_current()
	# Do not take the viewport until a local Character is ready.

## Pauses or resumes keyboard/mouse control, for example while a game menu is open. Held input is released when suspended; session sync continues.
func set_suspended(value: bool) -> void:
	_suspended = value
	_input_driver.refresh_visibility()
	if value: _clear_input()

## Request pointer capture from a game-owned Resume button. On Web, call in a
## fresh user gesture. True means requested; capture_changed confirms ownership.
## No action is fired. Suspension, unready entry and non-FPS views reject it.
func request_mouse_capture() -> bool:
	if not _can_control() or not config.camera_enabled or config.view_mode not in [
			PlayerControlsConfig.ViewMode.FIRST_PERSON, PlayerControlsConfig.ViewMode.SHOULDER]:
		return false
	return _Runtime.request_mouse_capture(_input_driver)

## Releases input, restores the local appearance and previous camera, and removes the controller from the session.
##
## Also releases held input and restores the previous local body visibility.
func detach() -> void:
	if _detached: return
	_detached = true
	_clear_input()
	_restore_appearance()
	_release_camera()
	if is_instance_valid(_session) and _session.has_meta(OWNER_META) and _session.get_meta(OWNER_META) == self:
		_session.remove_meta(OWNER_META)
	set_process(false)
	set_physics_process(false)
	_input_driver.stop_listening()
	queue_free()

func _exit_tree() -> void:
	_detached = true
	_clear_input()
	if _input_driver != null: _input_driver.shutdown()
	_restore_appearance()
	_release_camera()
	if is_instance_valid(_session) and _session.has_meta(OWNER_META) and _session.get_meta(OWNER_META) == self:
		_session.remove_meta(OWNER_META)

func _process(delta: float) -> void:
	if _detached: return
	if not is_instance_valid(_session) or _session.is_terminal():
		detach()
		return
	if not _session.is_ready():
		_clear_input()
		_set_actor(null)
		_release_camera()
		return
	_set_actor(MoveSync.mine() as Node3D)
	_input_driver.refresh_visibility()
	if not is_instance_valid(_actor):
		_clear_input()
		_release_camera()
		return
	if not _can_control(): _clear_input()
	if not config.input_enabled and _last_sent: _clear_input()
	_input_driver.before_render(delta)
	if config.camera_enabled and is_instance_valid(camera) and _actor.is_inside_tree():
		camera.make_current()
		_update_camera(delta)
	elif not config.camera_enabled:
		_restore_appearance()
		_release_camera()

# Simulation samples held movement and buffered jump edges once per physics tick.
func _sample_controls(delta: float) -> void:
	var values: Dictionary = _input_driver.sample_physics(delta)
	if not values.is_empty():
		var error := _send_input(values)
		_last_sent = error == OK
		if error != _last_input_error:
			_last_input_error = error
			input_error.emit(error)

func _set_actor(value: Node3D) -> void:
	if value == _actor: return
	_clear_input()
	_restore_appearance()
	_actor = value
	_lifecycle = (value as Player3D)
	_controls_script = null
	_bind_controls()
	_target_initialized = false
	if is_instance_valid(_camera_arm):
		_camera_arm.clear_excluded_objects()
		if is_instance_valid(_actor) and _actor is CollisionObject3D:
			_camera_arm.add_excluded_object(_actor.get_rid())

func _can_control() -> bool:
	if _detached or _suspended or not is_instance_valid(_session) \
		or not _session.is_ready() or not is_instance_valid(_actor):
		return false
	if is_instance_valid(_lifecycle) and (_lifecycle.dead or not _lifecycle.is_gameplay_ready()): return false
	return _input_driver != null and _input_driver.accepts_focus()

func _heading() -> float:
	if not config.camera_enabled:
		var viewport := get_viewport()
		var active := viewport.get_camera_3d() if viewport != null else null
		if is_instance_valid(active): return active.global_rotation.y
	return yaw

func _bind_controls() -> void:
	var binding := EntitySync.find_on(_actor) if is_instance_valid(_actor) else null
	if binding != null and binding._kind != null and binding._kind.controls_schema != null:
		_controls_script = binding._kind.controls_schema.record_script

func _send_input(values: Dictionary) -> Error:
	if config.input_submitter.is_valid():
		return config.input_submitter.call(_control_frame(values))
	# Retain only the input type until replacement. A retired visual must not
	# prevent releasing previously submitted intent through the session.
	if _controls_script == null: _bind_controls()
	if _controls_script == null: return ERR_UNAVAILABLE
	var controls := _controls_script.new() as PlayerMotion3D.Controls
	if controls == null: return ERR_INVALID_DATA
	if controls is PlayerAimMotion.Controls: controls.look = Vector2(yaw, -pitch)
	controls.move = values.get("move", Vector2.ZERO)
	controls.run = values.get("run", false)
	controls.jump = values.get("jump", false)
	return _session.set_controls(controls)

func _clear_input() -> void:
	if _input_driver != null: _input_driver.reset_inputs()
	if _last_sent and is_instance_valid(_session) and _session.is_ready():
		_send_input({"move": Vector2.ZERO, "run": false, "jump": false})
	_last_sent = false

## Zooms the camera by [param amount]: changes the field of view in first person, the camera distance otherwise (clamped to the configured limits). Ignored if the camera is disabled or [param amount] is not finite.
func zoom(amount: float) -> void:
	if not config.camera_enabled or not is_finite(amount): return
	if first_person:
		_first_fov = clampf(_first_fov + amount * 3.0, config.min_first_person_fov, config.max_first_person_fov)
	else:
		distance = clampf(distance + amount * config.zoom_step, config.min_distance, config.max_distance)

## Switches between first and third person. Ignored if the camera is disabled or [param value] is true while [member PlayerControlsConfig.allow_first_person] is false.
func set_first_person(value: bool) -> void:
	if not config.camera_enabled or (value and not config.allow_first_person): return
	first_person = value
	if config.view_mode != PlayerControlsConfig.ViewMode.LEGACY:
		config.view_mode = PlayerControlsConfig.ViewMode.FIRST_PERSON if value else _third_person_mode
		if config.view_mode == PlayerControlsConfig.ViewMode.ORBIT:
			_input_driver.release_capture()
	if not value: _restore_appearance()

func _update_camera(delta: float = 0.016667) -> void:
	if config.view_mode != PlayerControlsConfig.ViewMode.LEGACY:
		_update_modern_camera(delta)
		return
	# SpringArm performs its shape sweep on physics frames; no queries from render callbacks.
	_camera_arm.rotation = Vector3(-pitch, yaw, 0.0)
	camera.rotation = Vector3.ZERO
	if first_person:
		if _hidden_actor != _lifecycle:
			_restore_appearance()
			_hidden_actor = _lifecycle
			if is_instance_valid(_lifecycle): _previous_visibility = _lifecycle._local_visual_visible
		if is_instance_valid(_lifecycle): _lifecycle.set_local_appearance_visible(false)
		camera.fov = _first_fov
		_camera_arm.collision_mask = 0
		_camera_arm.spring_length = 0.0
		_camera_arm.global_position = _actor.global_position + Vector3.UP * config.eye_height
		camera.position = Vector3.ZERO
	else:
		_restore_appearance()
		camera.fov = config.third_person_fov
		var target := _actor.global_position + Vector3.UP * config.target_height
		if not _target_initialized or config.vertical_follow_speed == 0:
			_target = target
			_target_initialized = true
		_target.x = target.x
		_target.z = target.z
		_target.y = lerpf(_target.y, target.y, 1.0 - exp(-config.vertical_follow_speed * minf(delta, 0.05)))
		_camera_arm.global_position = _target + _safe_shoulder
		_camera_arm.collision_mask = config.camera_collision_mask if config.avoid_obstacles else 0
		_camera_arm.spring_length = distance
		# Retain the last physics-safe length until the next sweep, including zoom/view changes.
		var safe_length := minf(distance, maxf(0.0, _camera_arm.get_hit_length())) if config.avoid_obstacles else distance
		camera.position = Vector3(0.0, 0.0, safe_length)

func _restore_appearance() -> void:
	if is_instance_valid(_hidden_actor): _hidden_actor.set_local_appearance_visible(_previous_visibility)
	_hidden_actor = null

func _release_camera() -> void:
	if is_instance_valid(camera) and camera.current:
		camera.clear_current(false)
		if is_instance_valid(_previous_camera) and _previous_camera.is_inside_tree(): _previous_camera.make_current()

## Bind one InputMap action to frozen press/release/cancel edges. Optional label and
## icon expose a button only in the optional SDK reference overlay. Returns
## ERR_ALREADY_EXISTS for duplicate owners.
func bind_action(action: StringName, handler: Callable, touch_label: String = "", touch_icon: Texture2D = null) -> Error:
	return _input_driver.bind_action(action, handler, touch_label, touch_icon)

## Bind the existing interaction capability. No target or receipt protocol is duplicated.
func bind_interaction(action: StringName, touch_label: String = "", touch_icon: Texture2D = null) -> Error:
	if _session.interactions == null: return ERR_UNAVAILABLE
	return bind_action(action, _interact, touch_label, touch_icon)

func _touch_text(key: String, fallback: String) -> String:
	return SdkText.text(key, fallback)

func _assign_touch_text(button: Button, label: Variant) -> void:
	SdkText.assign(button, "text", label)

func _dispatch_action(handler: Callable, action: StringName, phase: int) -> void:
	var event := PlayerActionInput.new()
	var frame := _control_frame()
	event.action = action
	event.phase = phase
	event.look = frame.look
	event.aim_origin = frame.aim_origin
	event.aim_direction = frame.aim_direction
	handler.call(event)

func _interact(event: PlayerActionInput) -> void:
	if event.phase != PlayerActionInput.Phase.PRESSED: return
	var client := _session.interactions
	if client == null or client.is_busy(): return
	var offer := client.current_offer
	if offer == null or not offer.enabled: return
	var body := _actor
	var result := await client.request(offer).wait_for_result()
	if result != null and not _detached and is_instance_valid(body) and body == _actor: interaction_completed.emit(result)

## Select a camera style without changing movement authority or input schema.
func set_view_mode(mode: PlayerControlsConfig.ViewMode) -> Error:
	if not config.cross_platform_enabled and mode != PlayerControlsConfig.ViewMode.LEGACY: return ERR_UNAVAILABLE
	if not config.camera_enabled or mode not in PlayerControlsConfig.ViewMode.values(): return ERR_INVALID_PARAMETER
	if mode == PlayerControlsConfig.ViewMode.FIRST_PERSON and not config.allow_first_person: return ERR_UNAVAILABLE
	_input_driver.reset_view()
	config.view_mode = mode
	if mode in [PlayerControlsConfig.ViewMode.ORBIT, PlayerControlsConfig.ViewMode.SHOULDER]: _third_person_mode = mode
	first_person = mode == PlayerControlsConfig.ViewMode.FIRST_PERSON
	_safe_shoulder = Vector3.ZERO
	if not first_person: _restore_appearance()
	return OK

func _apply_look(horizontal: float, vertical: float) -> void:
	yaw = wrapf(yaw - horizontal, -PI, PI)
	pitch = vertical


func _control_frame(values: Dictionary = {}) -> PlayerControlFrame:
	var frame := PlayerControlFrame.new()
	frame.blocked = not _can_control()
	frame.move = values.get("move", Vector2.ZERO)
	frame.run = values.get("run", false)
	frame.jump = values.get("jump", false)
	frame.look = Vector2(yaw, -pitch)
	if is_instance_valid(camera) and camera.is_inside_tree():
		frame.aim_origin = camera.global_position
		frame.aim_direction = -Basis.from_euler(Vector3(-pitch, yaw, 0.0)).z if config.camera_enabled else -camera.global_basis.z
	return frame

func _physics_process(_delta: float) -> void:
	if _detached: return
	if is_instance_valid(_session) and _session.is_ready() and is_instance_valid(_actor):
		if not _can_control(): _clear_input()
		_sample_controls(_delta)
	if not config.camera_enabled or not is_instance_valid(_actor) or config.view_mode != PlayerControlsConfig.ViewMode.SHOULDER:
		_safe_shoulder = Vector3.ZERO
		return
	var offset := Basis(Vector3.UP, yaw) * (config.shoulder_offset * Vector3(_shoulder_side, 1.0, 1.0))
	if not config.avoid_obstacles or not _actor.is_inside_tree():
		_safe_shoulder = offset
		return
	var world := _actor.get_world_3d()
	if world == null or world.direct_space_state == null:
		_safe_shoulder = offset
		return
	if _shoulder_sphere == null: _shoulder_sphere = SphereShape3D.new()
	_shoulder_sphere.radius = config.camera_collision_radius
	_shoulder_query.shape = _shoulder_sphere
	_shoulder_query.transform = Transform3D(Basis.IDENTITY, _actor.global_position + Vector3.UP * config.target_height)
	_shoulder_query.motion = offset
	_shoulder_query.collision_mask = config.camera_collision_mask
	_shoulder_query.margin = config.camera_collision_margin
	_shoulder_query.exclude = [_actor.get_rid()] if _actor is CollisionObject3D else []
	var fractions := world.direct_space_state.cast_motion(_shoulder_query)
	_safe_shoulder = offset * fractions[0]

func _update_modern_camera(delta: float) -> void:
	_camera_arm.rotation = Vector3(-pitch, yaw, 0)
	camera.rotation = Vector3.ZERO
	var response := 1.0 - exp(-config.view_transition_speed * minf(delta, 0.05))
	var desired := 0.0 if first_person else distance
	if _view_distance < 0: _view_distance = desired
	_view_distance = lerpf(_view_distance, desired, response)
	var height := config.eye_height if first_person else config.target_height
	var target := _actor.global_position + Vector3.UP * height
	if not _target_initialized:
		_target = target
		_target_initialized = true
	_target.x = target.x
	_target.z = target.z
	_target.y = lerpf(_target.y, target.y, response)
	_camera_arm.global_position = _target + (_safe_shoulder if not first_person else Vector3.ZERO)
	_camera_arm.collision_mask = config.camera_collision_mask if config.avoid_obstacles else 0
	_camera_arm.spring_length = _view_distance
	var safe := minf(_view_distance, maxf(0.0, _camera_arm.get_hit_length())) if config.avoid_obstacles else _view_distance
	camera.position = Vector3(0, 0, safe)
	var fov := config.aim_fov if _aiming else (_first_fov if first_person else config.third_person_fov)
	camera.fov = lerpf(camera.fov, fov, response)
	if first_person or _view_distance < 0.5:
		if _hidden_actor != _lifecycle:
			_restore_appearance()
			_hidden_actor = _lifecycle
			if is_instance_valid(_lifecycle): _previous_visibility = _lifecycle._local_visual_visible
		if is_instance_valid(_lifecycle): _lifecycle.set_local_appearance_visible(false)
	else:
		_restore_appearance()

## Submit an optional game-owned virtual pad through the same focus gates as devices.
## Values must be finite and normalized. Reset on UI hide or finger cancellation.
func set_virtual_input(move: Vector2, run: bool = false, jump: bool = false) -> Error:
	return _input_driver.set_virtual_input(move, run, jump)

## Submit a game-owned action edge without creating an SDK widget. The action must
## be registered in InputMap before attachment. Releasing or invalidating the
## controller emits RELEASED or CANCELED through the normal action ledger.
func set_virtual_action(action: StringName, pressed: bool) -> Error:
	return _input_driver.set_virtual_action(action, pressed)

## Claims one finger for a game-owned Control. Call this for the initial press
## and its matching release; a claimed finger cannot be claimed by another Control.
## Cancellation is delivered through [signal touch_canceled].
func claim_touch(control: Control, event: InputEventScreenTouch) -> bool:
	return _input_driver.claim_touch(control, event)

## Returns whether the game-owned Control currently owns the finger index.
func owns_touch(control: Control, index: int) -> bool:
	return _input_driver.owns_touch(control, index)

## Adds relative camera rotation in radians (positive x turns right, positive y
## looks down). Shares device focus/readiness/camera gates; no movement input is
## changed. Invalid values are rejected. This is a delta, not a held input.
func add_virtual_look(delta: Vector2) -> Error:
	if not delta.is_finite(): return ERR_INVALID_PARAMETER
	if not config.camera_enabled or not _can_control(): return ERR_UNAVAILABLE
	_input_driver.queue_look(delta)
	return OK

## Detached viewport safe area and visible SDK touch regions. Re-query after
## resize/orientation changes. Hidden/absent movement, look and buttons are empty.
class TouchRegions extends RefCounted:
	## Viewport safe area, available even without the reference overlay.
	var safe_area := Rect2()
	## Movement pad hit rectangle (including its visual stick).
	var movement := Rect2()
	## Look-start rectangle; button controls have input priority in overlaps.
	var look := Rect2()
	## Button grid hit rectangle, including game-bound action buttons.
	var buttons := Rect2()

## Returns current touch geometry for HUD avoidance without copying SDK offsets.
func get_touch_regions() -> TouchRegions:
	var result := TouchRegions.new()
	_input_driver.fill_touch_regions(result)
	return result
