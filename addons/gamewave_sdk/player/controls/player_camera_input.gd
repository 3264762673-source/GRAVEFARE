## Reads camera intent for a custom camera or [PlayerControls]. Reuse one instance per consumer.
class_name PlayerCameraInput
extends RefCounted

const _Runtime = preload("res://addons/gamewave_sdk/platform/adapters/godot/player_input_runtime.gd")
var _mapper: RefCounted
var _resolved := false
var _window: Window

## Logical look pixels from [method handle]. Multiply by the camera's mouse sensitivity.
var look_delta := Vector2.ZERO
## Zoom units from the last accepted event. Apply the camera's zoom step and limits.
var zoom_delta := 0.0

## Supply the camera's Window before input starts so the Player can observe events before viewport transforms.
func _init(window: Window = null) -> void:
	_window = window
	var tree := Engine.get_main_loop() as SceneTree
	if tree != null and not tree.root.is_node_ready():
		tree.root.ready.connect(_resolve, CONNECT_ONE_SHOT)
	else:
		_resolve()

func _resolve() -> void:
	if _resolved: return
	_resolved = true
	_mapper = _Runtime.bind_player_input("camera", null, {"window":_window}) as RefCounted
	_window = null

## Replaces both outputs for one event. Set [param dragging] for an owned right-drag or [param captured] for active pointer aiming.
## Set [param trackpad_orbit] for Pan look and wheel zoom on a capable provider; older providers retain [param mode].
func handle(event: InputEvent, mode: PlayerControlsConfig.ScrollMode = PlayerControlsConfig.ScrollMode.EVENTS, dragging: bool = false, mouse_look_y: PlayerControlsConfig.MouseLookY = PlayerControlsConfig.default_mouse_look_y(), captured: bool = false, trackpad_orbit: bool = false) -> bool:
	return _map(event, mode, dragging, mouse_look_y, captured, 1.0, trackpad_orbit)

func _map(event: InputEvent, mode: PlayerControlsConfig.ScrollMode, dragging: bool, mouse_y: PlayerControlsConfig.MouseLookY, captured: bool, sensitivity: float, trackpad_orbit: bool = false) -> bool:
	if not _resolved: _resolve()
	var handled := false
	if _mapper != null:
		handled = _mapper.handle_trackpad(event, mode, dragging, mouse_y, captured, sensitivity) if trackpad_orbit and _mapper.has_method("handle_trackpad") else _mapper.handle(event, mode, dragging, mouse_y, captured, sensitivity)
	if handled:
		look_delta = _mapper.look_delta
		zoom_delta = _mapper.zoom_delta
		return true
	look_delta = Vector2.ZERO
	zoom_delta = 0.0
	return false
