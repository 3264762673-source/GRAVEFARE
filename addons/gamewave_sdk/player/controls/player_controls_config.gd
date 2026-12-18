## Opt-in local input and camera defaults. This never changes server movement rules.
@tool
class_name PlayerControlsConfig
extends Resource
## How left/right input is used: [code]STRAFE[/code] moves sideways, [code]ORBIT[/code] turns the camera instead.
enum HorizontalMode {
	## Left/right keys move relative to camera heading.
	STRAFE,
	## Left/right keys orbit the camera; forward/backward still move.
	ORBIT,
}
## Camera styles. LEGACY preserves the existing first_person option and mouse behavior.
enum ViewMode {
	## Existing camera and input policy.
	LEGACY,
	## Third-person orbit.
	ORBIT,
	## Captured first-person look.
	FIRST_PERSON,
	## Captured shoulder look.
	SHOULDER,
}
## Vertical mouse look for right-drag and captured first-person or shoulder aiming.
enum MouseLookY {
	## Preserve the previous mouse direction for each camera and scroll mode.
	LEGACY,
	## Moving the mouse up looks up.
	STANDARD,
	## Moving the mouse up looks down.
	INVERTED,
}
## Mouse direction used by this controller. New World projects select standard mouse look.
@export var mouse_look_y: MouseLookY = default_mouse_look_y()

## Returns the project default for mouse look. Projects without an explicit default retain legacy behavior.
static func default_mouse_look_y() -> MouseLookY:
	return MouseLookY.STANDARD if ProjectSettings.get_setting("gamewave/input/standard_mouse_look", false) else MouseLookY.LEGACY

## SDK camera scroll policy, independent of the runtime's delivered event type.
enum ScrollMode {
	## Preserve the host event mapping, including unified-v1 on fixed Web and native hosts.
	EVENTS,
	## Pan and both wheel axes rotate the camera; pinch and Ctrl-scroll zoom.
	ORBIT,
	## Vertical Pan and wheel input zoom; pinch and Ctrl-scroll also zoom.
	ZOOM,
}
## Camera scroll mapping. EVENTS preserves old configurations; explicit modes also work in stock Godot without changing project input settings.
@export var scroll_mode: ScrollMode = ScrollMode.EVENTS
## Opt in to Pan camera look and Wheel zoom on capable input providers. Old providers retain scroll_mode. Native separated delivery also requires gamewave/input/separate_scroll=true in project.godot.
@export var trackpad_orbit := false
## Explicit device support; old configurations remain keyboard-only.
@export var cross_platform_enabled := false
## Camera style; LEGACY honors all old options.
@export var view_mode: ViewMode = ViewMode.LEGACY
## Enable the optional SDK reference overlay on touchscreen devices. Games that
## draw their own controls should leave this disabled.
@export var touch_enabled := false
## Show touch controls on desktop for layout testing.
@export var touch_preview := false
## Show the reference movement pad.
@export var touch_show_movement := true
## Show the reference jump button.
@export var touch_show_jump := true
## Show the reference run button.
@export var touch_show_run := true
## Reference movement pad offsets from the safe area's bottom-left corner.
@export var touch_movement_rect := Rect2(24, -210, 170, 170)
## Reference action grid offsets from the safe area's bottom-right corner.
@export var touch_buttons_rect := Rect2(-230, -180, 210, 160)
## Minimum size of each reference action button.
@export var touch_button_size := Vector2(64, 64)
## Optional shared theme for reference action buttons.
@export var touch_button_theme: Theme
## Optional reference icon for the jump button.
@export var touch_jump_icon: Texture2D
## Optional reference icon for the run button.
@export var touch_run_icon: Texture2D
## Normalized look-start rectangle inside the touch safe area. Buttons take priority
## over this pad. Set Rect2(0.5, 0, 0.5, 1) for the entire right half.
@export var touch_look_rect := Rect2(0.55, 0.15, 0.45, 0.55)
## Radial controller deadzone.
@export_range(0.05, 0.8) var gamepad_deadzone := 0.2
## Controller look radians per second at full deflection.
@export var gamepad_look_speed := 2.5
## Shoulder displacement from the Character anchor, swept before applying.
@export var shoulder_offset := Vector3(0.7, 0.0, 0.0)
## Optional held aim action, resolved through the game's InputMap.
@export var aim_action: StringName = &""
## Optional press-edge shoulder swap action.
@export var shoulder_swap_action: StringName = &""
## Field of view while aiming in shoulder mode.
@export_range(1, 179) var aim_fov := 50.0
## Camera style interpolation response per second.
@export var view_transition_speed := 12.0
## A single replacement for standard input submission. Receives PlayerControlFrame.
var input_submitter: Callable
## Selects the device preset and camera style. Keyboard movement defaults to [code]HorizontalMode.STRAFE[/code]. Set [member horizontal_mode] to [code]HorizontalMode.ORBIT[/code] for A/D turning. The preset leaves the global InputMap untouched.
static func cross_platform(mode: ViewMode = ViewMode.ORBIT) -> PlayerControlsConfig:
	var result := PlayerControlsConfig.new()
	result.cross_platform_enabled = true
	result.touch_enabled = false
	result.view_mode = mode
	result.first_person = mode == ViewMode.FIRST_PERSON
	return result

## Left/right behavior; see [enum HorizontalMode].
@export var horizontal_mode: HorizontalMode = HorizontalMode.STRAFE
## Keyboard turn rate in radians per second (1.1 is about 63 degrees per second) when [member horizontal_mode] is [code]HorizontalMode.ORBIT[/code].
@export var keyboard_orbit_speed := 1.1
## Limits vertical camera follow speed; [code]0[/code] follows height immediately.
@export var vertical_follow_speed := 3.0
## Independent of [member camera_enabled].
@export var input_enabled := true
## When false, [PlayerControls] does not drive a camera or handle look, zoom and view-toggle input, and movement is relative to the active scene camera instead.
@export var camera_enabled := true
## Whether the third-person camera retracts before obstacles on [member camera_collision_mask] and restores the zoom distance when the path clears. False keeps unobstructed orbit behaviour. First person never uses it.
@export var avoid_obstacles := true
## Physics layers the camera avoids; default layer 1. The current Character's collider is excluded.
@export_flags_3d_physics var camera_collision_mask: int = 1
## Radius of the sphere swept from the target to the camera; protects a small camera volume, not every near-plane and field-of-view setting.
@export_range(0.01, 1.0) var camera_collision_radius := 0.2
## Gap kept between the camera and a hit obstacle.
@export_range(0.0, 1.0) var camera_collision_margin := 0.05
# Store the override itself so copies and saved resources can still infer permission when unset.
@export_storage var _first_person_permission: Variant = null
## Enables first-person controls. Defaults to off unless the game starts in first person.
@export_custom(PROPERTY_HINT_NONE, "", PROPERTY_USAGE_EDITOR) var allow_first_person: bool:
	get:
		if _first_person_permission != null:
			return _first_person_permission
		return _starts_in_first_person()
	set(value):
		_first_person_permission = value
## Whether the camera starts in first person; requires [member allow_first_person].
@export var first_person := false
## Initial camera yaw in degrees.
@export var initial_yaw_degrees := 0.0
## Initial camera pitch in degrees; must lie between [member min_pitch_degrees] and [member max_pitch_degrees].
@export_range(-80, 80) var pitch_degrees := 16.0
## Lowest camera pitch in degrees reached by mouse look.
@export_range(-85, 85) var min_pitch_degrees := -35.0
## Highest camera pitch in degrees reached by mouse look.
@export_range(-85, 85) var max_pitch_degrees := 75.0
## Defaults: [member distance] 8.5, [member min_distance] 2.0, [member max_distance] 18.0, [member pitch_degrees] 16.0.
@export var distance := 8.5
## Smallest third-person camera distance reachable by zoom.
@export var min_distance := 2.0
## Largest third-person camera distance reachable by zoom.
@export var max_distance := 18.0
## Tune [member target_height] and [member eye_height] for your model.
@export var target_height := 2.6
## Height above the actor origin where the first-person camera sits.
@export var eye_height := 3.0
## Third-person camera field of view in degrees.
@export_range(1, 179) var third_person_fov := 70.0
## Initial first-person field of view in degrees.
@export_range(1, 179) var first_person_fov := 75.0
## Smallest first-person field of view reachable by zoom.
@export_range(1, 179) var min_first_person_fov := 45.0
## Largest first-person field of view reachable by zoom.
@export_range(1, 179) var max_first_person_fov := 85.0
## Radians of camera rotation per logical mouse pixel (or ordinary Windows captured engine unit), independent of viewport stretch.
@export var mouse_sensitivity := 0.0035
## Third-person distance change per unit of the amount passed to [method PlayerControls.zoom].
@export var zoom_step := 1.0
## Optional InputMap action names. A nonempty action replaces the corresponding
## key array and must exist before attachment. Legacy consumes keyboard events;
## device presets also accept controller events. The game owns InputMap registration.
@export var forward_action: StringName = &""
## Optional backward keyboard action.
@export var backward_action: StringName = &""
## Optional left/keyboard-orbit action.
@export var left_action: StringName = &""
## Optional right/keyboard-orbit action.
@export var right_action: StringName = &""
## Optional held jump action; jump edge handling remains in the movement model.
@export var jump_action: StringName = &""
## Optional held run action.
@export var run_action: StringName = &""
## Optional press-edge first/third-person toggle action.
@export var view_action: StringName = &""
## Fallback keys when the corresponding action is empty. Never modifies InputMap.
@export var forward_keys: Array[Key] = [KEY_W, KEY_UP]
## Keys that move backward.
@export var backward_keys: Array[Key] = [KEY_S, KEY_DOWN]
## Keys that move left (or orbit the camera left in [code]ORBIT[/code] mode).
@export var left_keys: Array[Key] = [KEY_A, KEY_LEFT]
## Keys that move right (or orbit the camera right in [code]ORBIT[/code] mode).
@export var right_keys: Array[Key] = [KEY_D, KEY_RIGHT]
## Keys that request a jump.
@export var jump_keys: Array[Key] = [KEY_SPACE]
## Keys that request running while held.
@export var run_keys: Array[Key] = [KEY_SHIFT]
## Keys that toggle first person when [member allow_first_person] is true.
@export var view_keys: Array[Key] = [KEY_V]

func _starts_in_first_person() -> bool:
	return first_person or view_mode == ViewMode.FIRST_PERSON

## Returns whether all named actions exist and numeric values are finite and consistent (ordered distance/pitch/FOV limits, positive speeds and steps, and not starting in first person when it is disallowed).
func is_valid() -> bool:
	for action: StringName in [forward_action, backward_action, left_action,
			right_action, jump_action, run_action, view_action, aim_action, shoulder_swap_action]:
		if not action.is_empty() and not InputMap.has_action(action): return false
	for value: float in [keyboard_orbit_speed, vertical_follow_speed, initial_yaw_degrees, pitch_degrees, min_pitch_degrees,
		max_pitch_degrees, distance, min_distance, max_distance, target_height,
		eye_height, third_person_fov, first_person_fov, min_first_person_fov,
		max_first_person_fov, mouse_sensitivity, zoom_step, camera_collision_radius, camera_collision_margin]:
		if not is_finite(value): return false
	if not is_finite(aim_fov) or aim_fov <= 0 or aim_fov >= 180 or not is_finite(view_transition_speed) or view_transition_speed <= 0: return false
	if not shoulder_offset.is_finite() or not is_finite(gamepad_deadzone) or not is_finite(gamepad_look_speed): return false
	if gamepad_deadzone < 0.05 or gamepad_deadzone > 0.8 or gamepad_look_speed < 0: return false
	if not touch_look_rect.position.is_finite() or not touch_look_rect.size.is_finite(): return false
	if not touch_look_rect.has_area() or not Rect2(0, 0, 1, 1).encloses(touch_look_rect): return false
	if not touch_movement_rect.position.is_finite() or not touch_movement_rect.size.is_finite() or touch_movement_rect.size.x <= 0 or touch_movement_rect.size.y <= 0: return false
	if not touch_buttons_rect.position.is_finite() or not touch_buttons_rect.size.is_finite() or touch_buttons_rect.size.x <= 0 or touch_buttons_rect.size.y <= 0: return false
	if not touch_button_size.is_finite() or touch_button_size.x <= 0 or touch_button_size.y <= 0: return false
	if view_mode not in ViewMode.values(): return false
	if scroll_mode not in ScrollMode.values() or mouse_look_y not in MouseLookY.values(): return false
	return horizontal_mode in [HorizontalMode.STRAFE, HorizontalMode.ORBIT] \
		and keyboard_orbit_speed >= 0 and vertical_follow_speed >= 0 \
		and min_distance > 0 and max_distance >= min_distance \
		and distance >= min_distance and distance <= max_distance \
		and min_pitch_degrees > -90 and max_pitch_degrees < 90 \
		and min_pitch_degrees <= pitch_degrees and pitch_degrees <= max_pitch_degrees \
		and target_height >= 0 and eye_height >= 0 \
		and third_person_fov > 0 and third_person_fov < 180 \
		and min_first_person_fov > 0 and max_first_person_fov < 180 \
		and min_first_person_fov <= first_person_fov \
		and first_person_fov <= max_first_person_fov \
		and mouse_sensitivity >= 0 and zoom_step > 0 \
		and camera_collision_mask >= 0 and camera_collision_mask <= 0xffffffff \
		and camera_collision_radius > 0 and camera_collision_margin >= 0 \
		and (allow_first_person or not _starts_in_first_person())
