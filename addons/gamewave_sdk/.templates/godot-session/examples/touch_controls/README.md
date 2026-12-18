# Game-owned touch controls

This optional 3D example uses the installed SDK's First 3D Player and world as
fixtures. The template's default `scenes/Main.tscn` and neutral Player stay in
place. All touch presentation belongs to this game: no SDK overlay is created.
The two custom actions provide local UI feedback, not synchronized abilities.

## Run an initialized project

Install the SDK through `gamewave init`, then run these commands from the new
project. The setup tool selects this scene, registers its two InputMap actions,
enables the Typed catalog plugin and backs up the original settings. Existing
bindings for either action are preserved. The neutral template registers neither
action, so they do not appear in its settings or affect rebinding. Setup refuses
to overwrite an existing backup.

```bash
python3 tools/setup_touch_demo.py
bash tools/install_webrtc_native.sh
# Import with the editor once, then generate the matching client/server catalog.
"$GODOT_BIN" --editor --path .
"$GODOT_BIN" --headless --path . --script res://addons/gamewave_sdk/simulation/editor/generate_catalog.gd

# Separate terminals: local ENet server and Native client.
"$GODOT_BIN" --headless --path . -- --server --local-direct --port=7654
"$GODOT_BIN" --path . -- --local-direct --port=7654 --local-name=TouchDemo
```

The example enables desktop touch preview. To test a single finger with the
mouse, pass `--emulate-touch` to the setup command. On touch devices use real
touches; use browser device emulation or the regression below for multiple
fingers. Mouse emulation is an explicit project setting, not an SDK requirement.
Restore `.gamewave/touch-demo-project.godot.bak` to `project.godot` to return to
the previous entry and remove action mappings added by setup. Keep any later
project changes before restoring that file.

For Web, use the template's Web export and local WebRTC instructions. Build both
client and server with the same generated catalog; a Web browser cannot connect
to the ENet-only command above. Use the template's COOP/COEP server for threaded
Web exports. Selecting this example does not change export or transport policy.

## Inputs and customization

| Capability | Touch | Keyboard / gamepad |
| --- | --- | --- |
| Analog movement | MOVE joystick | WASD / left stick |
| Jump | JUMP icon | Space / A |
| Run | Optional RUN icon; enable Show run button | Shift / left-stick click |
| Look | Drag an unoccupied part of the right region | Right-drag / right stick |
| Pulse | Hold PULSE, release to increment Pulses | Hold F / X, then release |
| Mark | Press MARK to increment Marks | G / B |

Edit `TouchControls.tscn` to move, resize or hide regions. Icons and
StyleBox resources are exported on each region; replace the SVGs under
`assets/client/touch_controls/` or assign your own textures and styles. The
safe-area parent is positioned from `get_touch_regions().safe_area` and scales
down on narrow viewports. Look uses consecutive screen positions, so UI scaling
does not change sensitivity. RUN is hidden by default. Disable desktop preview
to show the controls only on touch devices. The caller names its six regions
explicitly; deleting regions or the entire touch scene also requires removing
the corresponding node references, bindings and HUD toggles in the caller.

`main.gd` binds `touch_demo_primary` and `touch_demo_secondary` once per controls
lifetime. Their InputMap entries share the same handler across touch, keyboard
and gamepad. `set_virtual_action()` drives the custom actions; movement, run and
jump use `set_virtual_input()`, and dragging uses `add_virtual_look()`. The single
`input_submitter` maps the resulting `PlayerControlFrame` to the fixture's typed
controls and also feeds the diagnostic HUD. Extend this mapping for your own
model instead of submitting a second input writer.

## Ownership and cancellation

Every region claims a finger with `claim_touch()` and checks `owns_touch()` on
drag/release. Another finger cannot replace an occupied region. Movement, look,
jump, run and an action can remain active together. The UI ignores emulated
mouse events and uses `focus_mode=NONE` so a button cannot consume later gamepad
or keyboard gameplay presses.

On OS cancellation, focus loss, backgrounding, viewport resize, suspension or
session teardown, the SDK cancels accepted actions and retires touch ownership.
`touch_canceled` only clears local gesture state. It never sends a synthetic
release: a canceled Pulse does not fire. Before hiding controls or changing the
visible button set, the game requests cancellation through `set_suspended()`
and restores the Pause checkbox's caller-owned state. A hidden pressed region
requests the same cancellation. A menu should retain its own pause state rather
than resuming input unconditionally.

Leave suspends before releasing the UI/session. Join creates fresh controls and
bindings. The diagnostic HUD exposes phases and cancellation counts to make
these transitions visible. Focus recovery and re-entry require a fresh press;
old held fingers never restart an action automatically.

If controls cannot attach, the caller leaves that session and clears its local
references before allowing Join to retry. An unconfirmed departure stays visible;
otherwise the HUD reports `CONTROLS_ATTACH_FAILED`.
Window-close requests are ignored while a departure receipt is pending, so
repeated requests cannot bypass the existing departure wait.

## Regression

Run from either the clean template or an initialized project, without manual setup:

```bash
python3 tests/touch_controls_smoke.py --godot "$GODOT_BIN"
```

The runner materializes a temporary standalone project, selects the demo, installs
the bundled native WebRTC extension, cold-imports resources and generates its Typed
catalog before starting a real local server and viewport-driven client. It copies
the CLI-installed editor input provider into the temporary project. From the SDK
source template, it can also use the repository's test provider. The source
project settings, editor cache and any existing setup backup stay unchanged. Each
invocation uses a fresh copy, including when the source already selects the demo;
the copy is removed after the processes stop, and session logs remain available.

It checks five simultaneous fingers, normalized analog input, look deltas, shared action edges,
OS/focus/resize/hide/suspend cancellation, leave/rejoin and failed-attach recovery. Require
`TOUCH_CONTROLS_RESULT checks=... failures=0` and clean diagnostics. Also inspect
Native/Web layout and test real device backgrounding and safe-area insets before
shipping a mobile game.
