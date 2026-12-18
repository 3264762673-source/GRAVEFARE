# Cross-platform Character controls

This is an optional client capability. Existing `PlayerControls.attach(session)`
and `PlayerControlsConfig.new()` use keyboard-only input and the `LEGACY` camera
mode by default. First-person switching defaults to off unless the game starts
in first person or explicitly sets `allow_first_person = true`. Installing this
package does not attach controls or change InputMap.

## Standard Character

In the client entry, after starting a GameSession with a Character Player scene:

```gdscript
var options := PlayerControlsConfig.cross_platform(
    PlayerControlsConfig.ViewMode.SHOULDER)
var controls := PlayerControls.attach(session, options)
if controls == null:
    push_error("Invalid Character controls configuration")
    return
```

Both presets sample held movement and buffered jump presses on physics frames.
Each rendered frame applies the accumulated look to the local camera.
With `player-input-bindings-v1`, the Player attaches one input binding to each
controller or UI owner. A custom camera keeps an independent binding. Games
continue to call `PlayerControls.attach()` or `PlayerCameraInput.handle()`.
Player updates preserve the method signatures and result shapes used by released
SDKs, including the original six-script catalog. For stock editor play,
GameWave CLI installs the provider and its scripts in the project's editor cache.

The preset adds left-stick movement, right-stick look, A jump and left-stick-click
run. Keyboard defaults remain WASD/arrows, Shift and Space. Only one active
controller supplies axes; radial deadzones retain analog magnitude. Multiple
device axes do not add movement speed. Both the default configuration and the
`cross_platform()` preset leave `touch_enabled = false`, so game-owned
presentation is the default. Games upgrading from 1.1 must supply their own
touch controls or explicitly enable the optional SDK reference overlay.

### Turn with A/D and walk with W/S

For a third-person plaza where players tap to turn a little, hold to keep
turning, and walk forward along the new heading, attach this client preset:

```gdscript
var options := PlayerControlsConfig.cross_platform()
options.horizontal_mode = PlayerControlsConfig.HorizontalMode.ORBIT
var controls := PlayerControls.attach(session, options)
if controls == null:
    push_error("Invalid Character controls configuration")
    return
```

The preset selects the third-person orbit **view**. Its default keyboard
**movement** is strafe. Setting `horizontal_mode` above gives A/D and the
left/right arrow keys continuous camera rotation. `keyboard_orbit_speed` is
in radians per second and defaults to 1.1 (about 63°/s). At normal sampling
rates a 0.1-second press turns about 6°. Releasing the key holds the new
heading. W/S then move along that heading and the standard motor faces the
direction of travel. The SDK drives both the camera and movement submissions.

On gamepad the left stick still moves and the right stick looks. Touch uses
movement and look controls supplied by the game or the optional SDK overlay.
The keyboard speed setting applies to keyboard input.

### Game-owned touch controls

An initialized `godot-session` project includes a complete optional caller in
`examples/touch_controls/`. Its README and `tools/setup_touch_demo.py` cover
editable icons/layout, movement, jump, optional run, look, two shared
keyboard/gamepad/touch actions, cancellation and leave/rejoin. The default
template entry stays unchanged until the game explicitly selects that demo.

The Player processes input for the controller. To draw the touch UI in your game, keep `touch_enabled =
false`, draw the joystick and action buttons in the game scene, and submit their
state through the same readiness, focus and cancellation gates as device input:

```gdscript
var options := PlayerControlsConfig.cross_platform(PlayerControlsConfig.ViewMode.SHOULDER)
options.touch_enabled = false
var controls := PlayerControls.attach(session, options)
var virtual_move := Vector2.ZERO
var virtual_jump := false

func _on_joystick_changed(value: Vector2) -> void:
	virtual_move = value
	controls.set_virtual_input(virtual_move, false, virtual_jump)

func _on_jump_button_down() -> void:
	virtual_jump = true
	controls.set_virtual_input(virtual_move, false, virtual_jump)

func _on_jump_button_up() -> void:
	virtual_jump = false
	controls.set_virtual_input(virtual_move, false, virtual_jump)

func _on_look_drag(delta_pixels: Vector2) -> void:
	controls.add_virtual_look(delta_pixels * controls.config.mouse_sensitivity)
```

The jump input above feeds the Character control model. For game actions such as
attack that need `PRESSED`, `RELEASED` and `CANCELED` edges, register the action
in InputMap, bind it with `bind_action`, and call `set_virtual_action(action,
true/false)` from the game-owned button. The game-owned button owns its Control
node, texture, theme, cooldown state and placement. Call
`set_virtual_input(Vector2.ZERO, false, false)` and release all virtual actions
when the custom UI closes, a finger is canceled, the app loses focus, or the game
is suspended. The Player binding clears accepted input during those lifecycle
transitions.

Each touch control should claim its initial press through
`controls.claim_touch(control, event)` and use `controls.owns_touch(control,
event.index)` for subsequent events. A second finger must not steal an existing
joystick, look gesture or button. Call `claim_touch` for the matching release;
the Player binding retires the owner on release. Connect `controls.touch_canceled` to clear
the game control when focus, suspension, detach, resize, backgrounding or OS
cancellation interrupts it. Use the accepted finger's consecutive positions
for look deltas; do not reuse another finger's `relative` value. Resize and
orientation changes retire old fingers, so the next touch must start a new
gesture.

The binding clears accepted input before the SDK emits `touch_canceled`. Reset the
control's local finger, joystick and button state in that handler. Virtual
movement, action and look submissions return `ERR_UNAVAILABLE` while
cancellation callbacks run, so they cannot turn cancellation into a normal
release or restore held input. A fresh touch can submit input after cancellation
finishes, provided the session is ready and controls are not suspended.

`set_virtual_input(move, run, jump)` remains a compact compatibility shortcut
for a game-owned virtual pad. Movement must be finite and normalized. For a
game-owned look gesture, use `add_virtual_look(delta_radians)`; positive x turns
right and positive y looks down.

### Optional SDK reference overlay

Games that want a working reference UI can set `touch_enabled = true` (and
`touch_preview = true` for desktop layout QA). Configure `touch_show_movement`,
`touch_show_jump`, `touch_show_run`, `touch_movement_rect`,
`touch_buttons_rect`, `touch_button_size`, `touch_button_theme`,
`touch_jump_icon` and `touch_run_icon` before attachment. The overlay is an
example implementation; it does not define the game's required actions or art.
An action button added by `bind_action(action, handler, label, icon)` uses the
same reference theme and icon path. `get_touch_regions()` reports only visible
reference regions and is not needed by a fully game-owned layout.

### Mobile layout and custom gestures

When enabled, the Player supplies the reference overlay and tracks its fingers.
Game-owned controls claim fingers with `claim_touch` as described
above. Web uses the complete
Godot viewport: the Web DisplayServer fallback describes the canvas, not native
screen cutouts. CSS `safe-area-inset-*` values are not exposed by this overlay;
Web notch avoidance is not guaranteed. Native touchscreen safe areas are mapped
from screen-local pixels into window/viewport coordinates and clipped to the
viewport, including content stretch. Empty/disjoint results fall back to the
viewport. Resize/orientation changes cancel held touch input; press again after
rotation. Rebuild existing games to receive these changes.

The default look-start area remains x=55–100%, y=15–70% of the safe area for
compatibility. To use the entire right half, configure before attachment:

```gdscript
var options := PlayerControlsConfig.cross_platform()
options.touch_look_rect = Rect2(0.5, 0.0, 0.5, 1.0)
var controls := PlayerControls.attach(session, options)
```

The rectangle must be finite, have positive size and fit within 0–1. A finger
belongs to the pad/button that accepted its initial press, until release or
cancellation. Buttons win over the look pad where their rectangles overlap;
an existing look drag may continue outside its start area. Look deltas use that
finger's consecutive positions, avoiding Web multi-touch relative-event jumps. The joystick is fixed:
its displayed center is also the movement origin, including off-center presses.

For HUD avoidance, call `controls.get_touch_regions()` after layout and again
after viewport resizing. The detached `PlayerControls.TouchRegions` result has
`safe_area`, `movement`, `look` and `buttons` rectangles in viewport coordinates.
Hidden/absent movement, look and button regions are empty; `safe_area` remains
available without the reference overlay. `buttons` includes additional bound actions.
The look rectangle describes the start area and can overlap the button grid.
Games retain ownership of HUD styling and gameplay gestures, without copying
SDK offsets. Layout configuration is copied at attachment; detach/reattach to
change it. `touch_preview` displays the overlay but does not enable Godot's
mouse-to-touch emulation or reproduce a physical touchscreen's display metrics.

For a game-owned look gesture, submit `controls.add_virtual_look(delta_radians)`.
Positive x turns right and positive y looks down. For pixel drags, multiply the
relative delta by `controls.config.mouse_sensitivity`. This adds one delta through
the same readiness, focus, suspension and camera-enabled gates as SDK touch look;
it returns `ERR_UNAVAILABLE` when blocked and `ERR_INVALID_PARAMETER` for nonfinite
values. It does not require movement input to be enabled. Do not also forward the
same gesture to the built-in look pad. Touch-emulated mouse events are ignored
before camera/action fallback so the same physical touch cannot rotate twice.

Named `*_action` fields reuse the game's InputMap. Register actions before attach
and load PlayerPreferences afterward only if it has not already been loaded.
Keep existing action names and settings namespaces. Secondary mouse/controller
bindings remain game-owned; this release does not add controller rebinding UI.

## Actions

Register `attack` in project.godot with the desired keyboard, mouse and controller
buttons. Bind once, even when on_ready repeats after travel:

```gdscript
var error := controls.bind_action(&"attack", _attack, "Attack")
if error != OK:
    push_error("Attack binding failed: %d" % error)
```

`_attack(event: PlayerActionInput)` receives PRESSED, RELEASED and CANCELED.
Use a fresh PRESSED to invoke the game's existing request or typed queue_action.
A CANCELED charge must never fire as if normally released. The optional label
and icon create a button only when the SDK reference overlay is enabled; supply
game-localized text and an optional game-owned texture. Duplicate bindings return
ERR_ALREADY_EXISTS; unknown actions and invalid callbacks return
ERR_INVALID_PARAMETER. Binding requires the cross-platform preset.

The event freezes camera look and a presentation aim ray. Neither is hit authority.
The server still checks current Player/Character, phase, health, cooldown, ammo,
range and occlusion. This does not grant custom RPCs receipt or retry semantics.
Automatic weapons retain game cadence; do not send a new action every render frame.

For object interactions, enable interactions on both session endpoints and call
`controls.bind_interaction(&"interact", localized_label)`. Subscribe to
`interaction_completed(result)` for feedback. It freezes the current offer and
uses the existing one-in-flight operation and receipt mechanism. UNKNOWN remains
UNKNOWN and does not create a new request. Old-body completions are suppressed.
See [interaction results](interactions.md). Revive/menu/spectator UI that works
while dead should remain outside the alive gameplay input gate.

## Camera styles

Legacy, orbit and shoulder cameras start with first-person switching disabled.
To keep V, right-stick click or a named view action available after upgrading,
set `options.allow_first_person = true` before `PlayerControls.attach()`.
Starting in first person with `PlayerControlsConfig.cross_platform(PlayerControlsConfig.ViewMode.FIRST_PERSON)` or a
legacy config with `first_person = true` also opts in. An explicit
`allow_first_person = false` conflicts with a first-person start and rejects attachment.

`set_view_mode` selects ORBIT, FIRST_PERSON or SHOULDER. Existing first-person
fields and `set_first_person` remain available; old configuration defaults use
LEGACY. Shoulder mode supports `shoulder_offset`, held `aim_action`,
`shoulder_swap_action` and `aim_fov`. Named actions must exist before attach.
The named view, aim and shoulder actions accept keyboard, controller button and
controller axis bindings. Axis direction and `gamepad_deadzone` select activation;
view and shoulder changes occur once per accepted press, not on every axis packet.
Aim stays held until its last accepted source releases. Camera actions remain
available with `input_enabled = false` when the camera itself is enabled.
After cancellation, an axis must return to its deadzone before it can activate again.
The camera sweeps the shoulder displacement before the rear SpringArm sweep.
Transitions interpolate height, distance and FOV while respecting the last
physics-safe length. Match eye height, collision layers and near plane to the map
and model; arbitrary embedded eye positions cannot be made safe automatically.

FPS/shoulder request mouse capture from a fresh canvas click. That click never
fires an action. Web verifies actual pointer lock; rejection falls back to
ordinary mouse look while the canvas is focused; cursor travel is then limited by
the canvas edges. Right-drag remains available. Esc pauses mouse look; a fresh
canvas click resumes it without firing an action. The Player waits for a new capture gesture after rejection. Focus loss, menus and detach clear look intent
and release controller-owned capture.
`capture_changed` reports confirmed capture, not merely a requested mouse mode.
`capture_failed` reports rejection; once look is active, later clicks reach action
bindings normally. These signals report actual capture even during fallback.
Suspend controls for game-owned menus with `set_suspended(true)`; resume requires
fresh input. Text editing, death, session/Character replacement and leave also
cancel held actions and neutralize movement. Session synchronization continues.

## Trackpad pan and pinch

Use a GameWave Player that supplies its input runtime. For a stock Godot editor,
initialize or update the project with a compatible GameWave CLI before running
the game. The CLI installs the same runtime into the local editor cache. A
game that uses its own input system can continue to omit PlayerControls.

Choose camera scroll operations in the controller configuration. With
`PlayerControls.attach(session, options)`, the Player applies that configuration
to accepted device input. The SDK submits camera-relative movement, held run and
jump through the session on each physics tick. A jump tapped and released between
ticks reaches the next tick. The camera applies accumulated look before rendering
or reading yaw and pitch. View toggles and shoulder swaps take effect once per
accepted press. Aim stays active while any accepted aim binding is held. A bound
game action receives each press, release or cancellation with the aim at that edge.

```gdscript
var options := PlayerControlsConfig.cross_platform()
options.scroll_mode = PlayerControlsConfig.ScrollMode.ORBIT
options.mouse_look_y = PlayerControlsConfig.MouseLookY.STANDARD
var controls := PlayerControls.attach(session, options)
# Switch the attached controller's private configuration from a settings handler.
controls.config.scroll_mode = PlayerControlsConfig.ScrollMode.ZOOM
```

`ORBIT` rotates on both scroll axes without zooming. `ZOOM` uses the vertical
component for continuous zoom without rotating. Pinch and Ctrl-scroll zoom in
either mode. Both use the camera's existing sensitivity, zoom step and limits.
Wheel releases do not repeat an operation. These explicit modes do not require
an input-profile setting and never write ProjectSettings or the global InputMap.
Set `mouse_look_y` to `PlayerControlsConfig.MouseLookY.STANDARD` for up-to-look-up or
`PlayerControlsConfig.MouseLookY.INVERTED` for up-to-look-down, for both right-drag and captured aim.
Scroll, pinch, touch and gamepad mappings are independent of this setting.
New World templates set `gamewave/input/standard_mouse_look=true`. Existing
projects default to `PlayerControlsConfig.MouseLookY.LEGACY`: only uncaptured right-drag in ORBIT and
ZOOM inverts Y. To migrate, select STANDARD before removing game-owned scroll
handling, or set the project default for all newly created controllers.
Mouse look uses logical pixels (CSS pixels, macOS points or Windows DIPs), independent of
window size and `canvas_items` stretch. The default `mouse_sensitivity = 0.0035`
therefore turns about 20.1 degrees for 100 logical pixels in both right-drag and
captured first-person/shoulder look. It shares the logical-pixel basis of scroll
orbit; increasing sensitivity to compensate for a large or Retina window is no
longer necessary. Games that previously compensated should retune that setting.
The Player preserves unscaled motion before viewport transforms for events without `screen_relative`, and accounts for physical-pixel stock/legacy
versus logical-pixel controlled input. A profile setting alone does not change
stock Godot's event units. Ordinary Web uses the active canvas/CSS ratio on each
axis, including custom sizing and disabled HiDPI. Controlled Web hosts own a
full-window canvas. The official Player caches both canvas-to-CSS scale factors
for camera motion, and fixed unified input is already logical.
No DOM object access is needed on either controlled path. Ordinary Web never
infers logical input from a page-global capture library: that library may belong
to another canvas or may not be attached at all.
Ordinary Windows pointer look uses the originating native Window's DPI, including
secondary Windows. Captured Windows look retains the engine's captured units:
raw device counts normally, or client pixels if raw input registration fails.
Godot does not expose the active backend to GDScript, so the editor input
provider preserves captured units. GameWave Native injects logical
pixels directly and is independent of this ordinary-engine fallback.

Right-drag starts only on an unhandled right-button press outside GUI. Once
accepted, motion continues across HUD buttons before GUI filtering, without
applying a second rotation. Release, lost focus and suspension retire the drag;
a press on HUD does not start it. Captured mouse look follows the same focus and
suspension gates before GUI filtering.

Physical wheel and trackpad scroll direction still follows OS and device-driver preferences;
disable a device-specific scroll reversal when comparing their physical motion.

The default `PlayerControlsConfig.ScrollMode.EVENTS` preserves existing games:
with `gamewave/input/profile="unified-v1"`, fixed Web hosts and native platforms
keep Pan look (`delta / 0.03`) and fractional vertical wheel zoom. Native retains
its historical SDK mapping even when the engine itself does not implement that
profile. Certified standard Web builds preserve these unified semantics through
Builder's external input adapter and its trusted `official-standard-v1` marker.
Current fixed and certified standard unified Web adapters deliver browser scroll
as Wheel/Magnify regardless of `input_devices/pointing/scroll_as_pan`. EVENTS
accepts vertical wheel zoom; explicit ORBIT maps both axes to look. Genuine Pan
events retain the unified mapping. Ctrl-scroll remains magnify/zoom.
The Player reads the project's current input profile for EVENTS. Explicit modes
use the selected camera operation independently of that setting.

For a game-owned camera, disable `camera_enabled` before attaching PlayerControls
and reuse one `PlayerCameraInput` instance in that camera's input handler:

```gdscript
@onready var camera_input := PlayerCameraInput.new(get_window())
var scroll_mode := PlayerControlsConfig.ScrollMode.ORBIT

func _unhandled_input(event: InputEvent) -> void:
	if not camera_input.handle(event, scroll_mode): return
	# Apply look pixels and zoom units using this camera's sensitivity and limits.
	apply_look(camera_input.look_delta)
	apply_zoom(camera_input.zoom_delta)
	get_viewport().set_input_as_handled()
```

`apply_look` and `apply_zoom` are game-owned camera operations, not SDK methods.
The shipped standalone gesture lab demonstrates a complete caller without a
GameSession. The mapper reads camera intent for the delivered Godot event. Supplying the Window retains
original gesture identity before viewport copies, preventing stock Godot's
duplicate gesture dispatch from applying camera intent twice. Distinct identical
gestures in the same frame remain independent. EVENTS retains historical behavior.
For a game-owned right-drag, pass its active state as the third argument to
`camera_input.handle(event, scroll_mode, dragging)` and apply the same look output. The optional fourth argument overrides the project mouse direction. A custom
camera with active pointer capture can pass `true` as the fifth argument.
Captured aim and right-drag share the configured sensitivity. Positive look Y looks down.
Handle an owned drag in `_input` and mark its motion handled; keep its initial
press in `_unhandled_input` so HUD clicks retain priority. Observe right-button
releases even when UI consumes them, and clear dragging on focus loss, as shown
in the standalone lab. Supply the Window before input starts for events that omit `screen_relative`. Ancestor Windows are observed before
embedded-window transforms, including when the mapper is created before mounting
the Window. The mapper does not own button state.

The registered new-project template selects standard input (`legacy` in the build
contract) and keeps `input_devices/pointing/scroll_as_pan=false`. Moving an existing
game to an official export is a separate runtime migration that requires deliberate
standard-input selection and control validation; an SDK update alone does not
change a pinned engine or rewrite game settings.
ORBIT/ZOOM accept native Pan, Wheel and Magnify events without hardware guessing.
Godot and the browser own delivered event precision. Physical trackpad, IME and
mobile behavior still require device acceptance in addition to editor checks.

### Separate trackpad look and wheel zoom

Set `options.trackpad_orbit = true` before `PlayerControls.attach(session, options)`
to rotate with Pan gestures while retaining wheel and pinch zoom. The default is
`false`, so updating the SDK alone does not change existing cameras. On a capable
provider, Pan inertia is consumed without moving the camera. Pointer drag/capture
retains the selected `scroll_mode` and `mouse_look_y` behavior. An older provider
ignores this option and continues using the existing `scroll_mode`.

Native game releases also opt in to separated delivery in `project.godot`:

```ini
[gamewave]
input/separate_scroll=true
```

This is independent of `input/profile` and does not change that setting. A capable
Native Player and Host negotiate the scroll channel; unsupported clients retain
their existing WebView capture. The initial native adapter supports macOS.
Windows and Web retain their current scroll delivery until a capable native
adapter is available. Browser Wheel events do not reliably identify physical
devices; they continue to zoom in this mode. Precision alone is not trackpad
identity. Existing published pinned input bundles need a deliberate rebuild with
the new input provider; changing the installed Client or SDK alone does not
replace those scripts.

For a custom camera, pass `true` as the sixth argument to
`PlayerCameraInput.handle(event, scroll_mode, dragging, mouse_look_y, captured, true)`.
Use the existing look/zoom outputs and GUI ownership rules. Old providers receive
the original five camera arguments and selected mode. Do not add DOM probes or
infer devices from delta size, and remove old camera patches only after verifying
the same controls with a mouse and a trackpad on each supported platform.

## Existing custom movement and aiming

For a custom typed input (for example a combat model with look fields), set
`options.input_submitter = _submit_controls` before attach. The callback receives
one PlayerControlFrame and returns the Error from session.set_controls or
set_input. It is the sole submitter, including neutral frames while blocked.
Map frame.move/run/jump/look into the existing type. Look is yaw/pitch in radians,
positive pitch up. `input_error` reports a changed local submission error.
Do not reset look to zero when blocked and do not submit again in another loop.

Camera style and body facing are separate choices. ORBIT, FIRST_PERSON and
SHOULDER position the camera; they do not select how the body turns.
Choose the motion helper in the game's player model:

| Intended behavior | Helper | Walking backward with a fixed third-person camera |
| --- | --- | --- |
| Ordinary exploration: face the movement direction | `PlayerMotion3D` | The character turns toward the camera and walks toward it. |
| Aiming: keep facing the camera's viewing direction | `PlayerAimMotion` | The character walks backward without turning, still showing its back. |

Prefer PlayerMotion3D for ordinary third-person walking. Orbiting the camera while
idle does not turn the body. PlayerAimMotion is opt-in for aiming or strafing: it
overrides movement-facing orientation every simulation step, including while idle.
Do not choose it merely because the game uses an orbit or shoulder camera.

For aim-facing movement, extend `PlayerAimMotion.State` and
`PlayerAimMotion.Controls` in the game's model and delegate its simulation to
`PlayerAimMotion`. Attach that model to the game Player's `EntitySync`.
PlayerControls derives the input type from that binding; the standard
PlayerMotion3D.Controls schema stays unchanged. Rebuild
both endpoints when selecting them. A model mismatch must fail admission rather
than silently discard look. Typed games should generate their catalog as described
in [typed simulation](simulation.md).

For shoulder shooting the server derives its legal origin and verifies direction.
A camera looking around a wall does not permit the weapon to shoot through it.
Weapons, recoil effects, rate of fire and spectator targets remain game-owned.

## Upgrade and verify

Updating the SDK changes project dependencies, not published game releases.
Re-export all selected platforms and the matching server before publication.
Remove old device/capture handlers when adopting the preset so inputs have one
owner. Custom cameras can keep `camera_enabled = false`; camera-only integrations
can keep `input_enabled = false`. Repeated attach returns the existing config;
detach first when replacing a preset. Retain PlayerPreferences action names.

Verify old calls, saved settings, dual-source press/release, action cancellation,
short taps, pad disconnect/recenter, multi-touch, GUI focus, Web capture rejection,
wall/shoulder collision, rejoin/respawn and map transfer. Actual controller and
mobile-browser acceptance is separate from injected InputEvent tests. Pair
client/server versions for new aim schemas and retain the old lock and artifacts
for rollback. No database or platform service API change is required by controls.

Crouch and prone are not built-in movement states in this version. Action binding
can route a game-owned stance intent, but a complete stance also requires
server-owned speed/collider changes, head-clearance checks, camera height and
matching model animations.

### Keyboard layout comparison on Web

Web does not expose Godot's physical-to-logical keyboard layout conversion.
PlayerPreferences compares physical positions with other physical bindings,
and compares layout-independent special keys (such as arrows) across both
representations. It does not assume that printable physical positions equal
logical characters. Use physical keyboard primaries consistently for gameplay
actions when cross-action conflict detection is required on Web. Native layout
conversion and headless behavior are unchanged; saved bindings are not rewritten.

A game-owned Resume button may call `controls.request_mouse_capture()` after
resuming controls. On Web, call it directly in a fresh user gesture; browser
policy still applies. A true return acknowledges the request, while
`capture_changed(true)` confirms actual lock. It never fires a weapon. Suspended,
unready, detached and orbit-only controllers return false. Existing canvas-click
activation and rejection fallback remain unchanged. Do not retry from every frame;
after rejection, offer a deliberate user retry. Native games may request once
when resuming a ready FPS view. Menus, focus loss and detach retain SDK-owned
capture release and input cancellation.
