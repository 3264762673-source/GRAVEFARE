# CG-TRANSIT · Camera references

All 15 photographs are unmodified 1920 × 1080 PNGs from one rendered Godot run. Each file matched its viewport output byte for byte. Visual review found no people, hands, HUD, pointers or titles. The test camera uses an isolated 3D world, project lighting and a zero canvas mask. Normal play retains its HUD.

## Locations and limits

- **I** `res://game/induction/last_train/LastTrain.tscn` supplied both views. The parked coach uses `frame(eye, 0, 0.0)`. The empty view uses `frame(eye, 12, 1.0)` after departure. The visible rails are submerged. There is no evidence here for a dry walkway.
- **II** `res://game/greyline/foundry/FieldFoundry.tscn` retained a hot core and empty valve order. The adjacent braces support the furnace. A physical joint between the sleeve and those braces is unverified.
- **III** `res://game/greyline/yard/FieldRailyard.tscn` had both switches unthrown and the mail vehicle stationary at its configured 4 m starting distance. Its lamps were already on. The two vehicles were photographed in different scenes. These views establish neither a shared yard nor the switch positions after the escort. The exterior wall beside LiftRoom has fixed amber lights on uprights. This angle excludes the gate and movable lift signal. It shows no freestanding handrail.
- **IV** `res://game/greyline/archive/FieldReliquary.tscn` was at `descend` with zero lift travel. The camera stayed on the upper landing side of the guard.
- **V** `res://game/greyline/dawn/FieldDawn.tscn` showed the vertical bridge leaf under the clock, with a narrow gap beside it. The lever was untouched, the bridge was up and departure had not begun. Both cameras were outdoors. No carriage-window sightline was tested.

## Camera positions

Coordinates are world-space metres in XYZ order. The last numeric column is vertical field of view in degrees.

| PNG | Eye | Look at | FOV | Observed detail |
| --- | --- | --- | ---: | --- |
| [lowbank-steel](lowbank-steel.png) | (5.41, 1.8, -2.35) | (2.6, 1.64, -11.9) | 43 | I • Flooded track bed and the near steel post after the coach clears the shot. |
| [greyline-coach](greyline-coach.png) | (-4.8, 1.6, -21.7) | (-0.38, 2.2, -14.9) | 40 | I • Separate passenger coach reference. Warm windows, tall body and round rear lights. |
| [mercer-kiln](mercer-kiln.png) | (23.2, 1.05, 24.0) | (18.0, 8.5, 14.0) | 52 | II • Warm furnace shell beneath cold skylights. |
| [mercer-pipe](mercer-pipe.png) | (10.9, 2.5, 8.5) | (12.5, 3.35, 6.8) | 35 | II • Copper pipe and cyan-banded sleeve against a dark wall and steelwork. |
| [mercer-brace](mercer-brace.png) | (10.54, 2.44, 5.34) | (12.9, 3.33, 7.66) | 40 | II • Opposite side of the sleeve, with the furnace and diagonal braces behind it. |
| [yard-mail](yard-mail.png) | (-4.87, 1.11, 58.91) | (0.1, 1.8, 65.28) | 40 | III • Stationary mail vehicle, letter badge and low bed. |
| [yard-apron](yard-apron.png) | (3.7, 0.44, 60.0) | (0.0, 1.0, 63.4) | 36 | III • Low front plate, flanged wheels and reflections beside the track. |
| [yard-points](yard-points.png) | (-1.3, 0.55, 36.75) | (0.0, 0.21, 34.1) | 32 | III • First turnout seen from the approach. |
| [yard-tip](yard-tip.png) | (1.5, 0.78, 32.32) | (-0.22, 0.22, 34.9) | 26 | III • Opposite view of the blade for material and texture only. |
| [yard-wall](yard-wall.png) | (-6.8, 1.37, -37.0) | (-11.08, 2.6, -44.5) | 41 | III • West exterior beside LiftRoom, fixed amber cells in the steel uprights. |
| [archive-wall](archive-wall.png) | (6.43, 6.25, 8.4) | (0.32, 5.46, 6.7) | 31 | IV • Upper guard, dark brick, amber bands and the cable run. |
| [archive-wire](archive-wire.png) | (6.44, 6.42, 8.73) | (0.1, 5.5, 5.8) | 28 | IV • Same corner seen over the iron edge, cable and overhead support. |
| [archive-approach](archive-approach.png) | (5.67, 6.56, 11.48) | (2.97, 6.24, 5.13) | 37 | IV • Upper landing, looking towards the suspended assembly. |
| [dawn-bridge](dawn-bridge.png) | (-3.25, 10.35, 1.9) | (0.0, 10.66, -24.0) | 46.5 | V • Front elevation of the clock and twin piers over the upright leaf. |
| [dawn-leaf](dawn-leaf.png) | (2.85, 2.1, -13.78) | (0.0, 4.85, -24.0) | 56 | V • Closer view of the upright track, hinge end and right-hand gap. |

## Reproduction and evidence

Use the root of a fresh local verification copy as the working directory. These commands use the existing Godot imports and bundled WebRTC archive. The outer window is 960 × 540. The script saves the separate 1080p viewport after 18 draws per pose.

```sh
bash tools/install_webrtc_native.sh
engine-cli code check --project "$PWD" --file tests/seven/transit_plates.gd --json
engine-cli check scripts --project "$PWD" --timeout 300
engine-cli check run --project "$PWD" --script "$PWD/tests/seven/transit_plates.gd" --label transit-plates-selected --resolution 960x540 --timeout 300
```

Godot 4.7.2 ran the Compatibility renderer on Apple M2. The APFS verification copy used the local `main` files at `ea388bf5` plus the test. Both byte comparisons covered all 11,574 copied files outside `.godot` and found zero differences against the corresponding working files. The copy included `examples/rooms`, required by `tests/room_fault_game.gd`. It excluded unrelated examples, repository history, docs and build outputs.

- Script check `20261226-011335-scripts-34c2` compiled 1,906 scripts with zero failures.
- Render check `20261226-011403-transit-plates-selected-da3d` passed with `TRANSIT_PLATES_RESULT shots=15 failures=0`. Both checks returned `project_changed=false`.
- Format and lint passed. The offline API check remains incomplete because the native WebRTC extension lacks class metadata. The standalone minimap emitted an empty host-language warning. No localized interface was in frame.
- Earlier main-checkout trials reported changing project files during import. The first yard check assumed 0 m and rejected the initial 4 m pose. The final check reads the authored starting distance and also verifies zero speed.

Checks used disposable profiles. The verification copy and its processes were cleared. The original preview remained running. These stills cover geometry and initial state only. Motion, gameplay, device performance, exports and narrative continuity need separate review.
