# Standalone gesture lab

Run this optional 3D scene to verify SDK camera mapping in stock Godot and
controlled runtimes. It has an editable reference world, a game-owned camera, live
Pan/Magnify/Wheel counters, the last event payload and camera values. No login,
server or GameSession is required. The default session entry remains unchanged.

This example reuses `PlayerCameraInput`, the mapper used by SDK PlayerControls.
It does not attach session controls, fake readiness or normalize DOM input. For a 3D
Player, use the [SDK controls guide](../../addons/gamewave_sdk/docs/character-controls.md#trackpad-pan-and-pinch)
and its public PlayerControls integration.

## Run locally

After preparing and importing the standalone project as described in the root
[README](../../README.md), run:

```bash
"$GODOT_BIN" --path . res://examples/gestures/Main.tscn
```

You can also open `examples/gestures/Main.tscn` in Godot and run the current scene
with F6. Scroll orbit selects the SDK's ORBIT mode when enabled and ZOOM when
disabled. It accepts either Pan or Wheel delivery without changing the project's
input profile or runtime `scroll_as_pan` setting. The template keeps runtime
`scroll_as_pan=false` so unrelated Wheel bindings retain their events. Reset
camera resets the view and counters, retaining the selected SDK mode. Right-drag
works as a mouse fallback; losing focus cancels the drag.
The World template selects standard mouse look. Right-dragging right turns right;
dragging up looks up in either scroll mode.
Right-drag uses logical pixels, independent of viewport stretch and DPR. An
accepted drag continues across HUD buttons; pressing on HUD does not begin one.

Physical scroll direction still follows system and device-driver preferences;
disable any mouse-only scroll reversal before comparing devices.

Stock Godot uses platform-specific event delivery, but the SDK owns the camera
operation in every runtime. A successful editor run verifies mapping of delivered
events; it does not prove browser/OS recognition or identical physical-device
precision across runtimes.

## Verify the controlled runtimes

Use a separate initialized project for this example. Set that copy's
`application/run/main_scene` to `res://examples/gestures/Main.tscn`, then export
and launch it through the current fixed Web and embedded Native toolchains.
Keep the same project settings and record each runtime's version/artifact hash.
A local `gamewave dev` native source client uses stock Godot and is not an
embedded Native Player acceptance run. Web builds with both single-threaded
and threaded runtime variants need their own check.

Place the pointer over the 3D world, outside the status panel:

| Input | Expected result |
| --- | --- |
| Scroll orbit on; horizontal/vertical scroll | Pan or Wheel increases according to delivery; yaw/pitch change; distance stays fixed |
| Pinch in either mode | Magnify increases; distance changes; yaw/pitch stay unchanged; no duplicate Wheel increment |
| Scroll orbit off; wheel or native Pan | Distance changes with the vertical component; yaw/pitch stay fixed |
| Physical Ctrl-wheel | Same magnify/zoom behavior as browser pinch |
| Right mouse drag | Camera rotates without changing distance; right/up motion looks right/up in either scroll mode |
| Reset camera | Initial view and zero counters; selected SDK mode is retained |
| Focus loss during right-drag | Motion alone cannot continue the retired drag |

Wheel delta size does not identify physical hardware. A pixel-scrolling mouse
also follows the selected SDK mode. The switch must not change raw event types
or the displayed runtime setting. On WebKit, check one pinch with its native
gesture stream and ensure synthesized Ctrl-wheel does not produce duplicate
zoom. Repeat after switching modes and after focus loss. These are physical
acceptance steps; injected standard events cannot prove OS/browser delivery.

## Automated scene check

From the imported standalone project:

```bash
"$GODOT_BIN" --headless --path . --script res://tests/gesture_scene_test.gd
```

Require `GESTURE_SCENE_RESULT` with `failures=0` and no script errors. The check
routes injected standard events through the real viewport, verifies camera
rotation versus zoom for both Pan and Wheel, fractional values, invalid/released
input, focus cancellation, the actual mode/reset controls and unchanged settings.
It does not establish physical trackpad or hosted runtime acceptance.
