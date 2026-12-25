# Touch layout and Relay validation

## In the game

Open **Settings → Controls → Touch layout** from the main menu or an active chapter's pause menu. Drag the stick or a circular action. Choose its size and opacity with the adjacent controls. **Show thumbs** overlays current contact centers, approximate thumb shadows, the safe area and a central clear circle. Apply to keep a layout on this device. Cancel discards the draft. Reset then Apply restores the original field layout and turns off the trace. A new profile uses the defaults.

**Phone vibration**, **Flash intensity**, **Extra impact and scan effects** and **Camera feedback strength** are independent settings. The field controls share the existing local game settings file and change signal. The SDK settings widget covers key bindings and volume. The editable touch geometry uses the game's settings modal because the SDK has no equivalent. There is no additional input owner or network payload.

The field chapters share one layout. Classic mode keeps the original positions, sizes, visibility and input handling.

## Input contract

| Input | Held | Lift and interruption |
| --- | --- | --- |
| Left side | Move relative to the first touch. The stick limits magnitude even after the thumb crosses the centerline. | Release only that movement contact. |
| Empty right zone | Turn by the difference between neighboring touch positions. Crossing an action never presses it. | New contact starts with a fresh reference. |
| Primary | Press once, then hold and drag. Finishers use the melee button when the prompt appears. | A release never adds an extra shot. |
| Aim | Last Light raises its iron sights. Far Beacon uses its optic. Tap once to aim and again to exit, or select Hold under Gameplay. Both modes allow dragging to track. | Toggle survives a normal lift. Hold ends on lift. A cancelled press, weapon change, focus loss, pause or handoff clears aim. |
| Phone gyroscope | Under Controls, choose Off (default), When aiming or Always on. Adjust sensitivity and pitch inversion independently from touch sensitivity. | Only a live landscape touch player can move the camera with the device. Desktop tests feed synthetic samples. Verify both phone orientations and the rest dead zone on native hardware. |
| Quick melee | One edge at press and continuous turning. Confirm an offered finisher with this button. | Crossing the trigger does not arm it. |
| Relay | Hold to preview. Aim with sideways drags. Slide toward the separate cancel circle to suspend turning and display an X outside the reticle. | A normal lift commits once. Lifting over Cancel, losing focus, changing equipment, rotating or entering a menu discards the preview. The instrument controls recharge. |

| Tuning | Previous field behavior | Current behavior |
| --- | --- | --- |
| Look | Canvas pixels times the configured sensitivity and the integrated ramp | Convert displacement to the equivalent fraction of a 1280-unit safe width before the same ramp. A missed frame or a new cutout does not change swipe distance. |
| Main control | Lower right of the original grid | Right thumb trigger, 214 canvas units from the safe right edge and 326 above the safe bottom. The left trigger sits above the stick. Both have a diameter of 144 canvas units. |
| Right side | Two utility rows above the trigger | Aim above the trigger, melee outside, dash below melee, reload below fire. Use appears above and inside the trigger when available. |
| Equipment | Swap and Relay in the upper row | Swap left of the magazine and Relay right, each 214 units from screen centre and 64 above the safe bottom. Slide toward the cancel target during preview. The ECHO panel and hint strip yield to that target. |
| Stick | Floating after press | Rest at 15% of safe width and 202 units above the bottom. Keep the floating origin. Beyond the deadzone, steer at half sprint speed. |
| Safety | Reserved instrument area | Place mobile instructions 132 units above the safe bottom. Preserve the existing normalized save format, editor controls, cancel semantics and desktop layout. |
| Vibration | One request per actual hit subject to a 94 or 155 ms delay | The first shot in a burst and the first contact of a sweep each make one request. Pick the [highest priority in this update](day_buzz.md), including physics and process events. Suppress further requests for 100 ms. Disabling vibration cancels pending feedback. A control reset requires a fresh press. |

## Settings regression

Use `tests/seven/settings_pages.gd` for touch and mouse tabs, keyboard switching, persistence and constrained scrolling. It loads a non-default fixture to exercise the controls. Run `tests/seven/aim_controls.gd` with a separate clean profile to verify the default, hold mode, both optical paths, focus and gyro input. These scripts use the same flags as the rendered check below.

## Reproduction

Use the prepared project editor and an isolated HOME. Run one rendered client at a time. Inspect the final result marker as well as the shader and script logs. The geometry probe is headless. The live checks require a rendered client because the dummy renderer reports a MultiMesh buffer mismatch when loading the campaign.

```sh
export CHECK_OUT="$PWD/tmp/seven/bestiary/recheck"
export HOME="$CHECK_OUT/home"
mkdir -p "$HOME"
"$GODOT_BIN" --headless --path . --script res://tests/seven/spanwatch_grip_sizes.gd
"$GODOT_BIN" --path . --resolution 844x390 --audio-driver Dummy --disable-vsync \
    --fixed-fps 60 --script res://tests/seven/spanwatch_grip.gd -- \
    --language=en width=844 height=390 chapter=1
```

Repeat with 640×360 and 915×412, chapter 2 and `--language=zh`. For the optional five-second silent visual study, use the same command with `spanwatch_grip_replay.gd` and a fresh output directory. It captures 300 consecutive frames from an actual viewport, driven by touch packets with the thumb trace on. It is not a measurement of display latency, physical vibration, audio or a native phone's performance.

`tests/induction/field_phone.gd` exercises packet splitting, owner handoff and interrupted contacts. `field_bearing.gd` sweeps the directional indicator past every button at three viewport sizes. `field_touch.gd` covers progress after portrait transitions. Keep these tests with the new Relay path when changing the field controls.
