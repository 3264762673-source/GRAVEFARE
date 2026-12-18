# Pressure hall art checks

The second Grey Line map instances `game/greyline/hall/PressureHall.tscn` at its own origin. The D54 campaign still loads `D54Foundry.tscn` directly. Keep the hall, map and machinery coordinate systems aligned.

## Editing the room

The room is a regular Godot scene with native mesh batches for the kiln sections, gauge wheels, needles, lamp cages, blind castings, walking surfaces, rib vault, suspension gear and plumbing. The shared cast and floor materials are local to each instance. Edit their shader parameters, the pump fill and the visibility ranges in the scene. All geometry and occlusion baking happens offline.

The mission remains responsible for interactions, pathing, steam logic, the door, valves, deck, checkpoints and collision. The hall reads those states and tracks the authored moving nodes. Its drawing code mutes the legacy furnace faces and a high pipe which used to run through the gauge. It applies damp cladding to compatible box instances. Detaching the hall restores the old materials and visibility flags. The mission continues to own both flow holders.

The entry arrows point to the service tunnel and upper gallery. Each route ring goes cyan and stops pointing after its own valve closes. The low route brings up the lift. A travelling line follows the deck as it rises. The high route clears the steam. The central casting and the reflected light both follow the actual cooling clock. Double-check the two nozzles on each side of the grate against SteamVeil whenever the shell moves.

## Rebuilding the meshes

The checked-in compressed meshes work without Python. Rebuild only to change their shapes. The offline sculpting environment used Python 3.13, NumPy 2.5.5 and embreex 4.4.0.post1. Keep those packages outside the project or under ignored scratch storage. In an already prepared and imported checkout run the following from the project root with that environment active.

```sh
python3 tools/field/hall_foundry.py
"$GODOT_BIN" --headless --path . --script res://tools/field/hall_pack.gd
```

The first stage writes temporary geometry streams under `tmp/answer/hall/bake/`. Start with an empty bake folder when removing or renaming parts. A selective rebuild accepts space-separated surface names such as `Pump RoofPump`. Use the same names after `--` on the pack command to select those streams in the folder. The packer writes directly to `game/greyline/hall/`. A full build should print `HALL_BAKE_RESULT surfaces=24 triangles=131755 failures=0`. The two handwheels, two gauge pointers and two rotors share mesh resources by design.

| File in tools/field | Responsibility |
| --- | --- |
| hall_form.py | Indexed geometry, tangent pipe bends, deterministic near-field visibility rays and vertex channels |
| hall_parts.py | Collars, cage lights, bezels and arched windows |
| hall_foundry.py | Dispatch, inner furnace, armoured casing, latch and exhaust stack |
| hall_landing.py | Station transfer lift, sliding shutters, cabin glass, lamp arc and rail crest |
| hall_routes.py | Inspection lift, pressure trunks, tunnel, gauges and route plates |
| hall_bays.py | Pier bays, roof lattice, glazing and suspended ladles |
| hall_service.py | Pump houses, upper deck, cover and return hatch |
| hall_pack.gd | Creation and compression of native ArrayMesh resources |

UV2.x contains the visibility integral and UV2.y selects a surface treatment. The ladle vertices use offsets of 32 and 64 for the two pivot groups. Repositioning either derrick also requires updating its pivot in `cast.gdshader`. A more extensive floor plan change needs matching edits to the floor shader's contact masks and the west wall door coordinates in `pressure_hall.gd`.

## Rendered comparison

Use a rendered Compatibility build with its own user directory. The test is a camera and material fixture. For full route acceptance also run the independent chapter journey and checkpoint suites. The example below assumes that the main checkout has already completed the shared import.

```sh
export CHECK_OUT="$PWD/tmp/answer/hall/review"
mkdir -p "$CHECK_OUT" "$CHECK_OUT/home"
HOME="$CHECK_OUT/home" "$GODOT_BIN" --path . --fixed-fps 60 \
  --resolution 844x390 --audio-driver Dummy \
  --script res://tests/induction/field_hall_check.gd -- --language=zh
```

Require the test's own `FIELD_HALL_RESULT` line, zero failures and a clean Godot log. The fixture saves PNG files and a result.json report. It starts the selected chapter three times through GameRoot. It freezes the opening lens and moves it to repeatable positions, feeds partial and completed states to the real valves and advances the existing machine timer. The second pass removes only the pressure hall on a fresh entry. It verifies restoration of the old panels, the high pipe and the original material overrides before capturing the control views. The third run skips the arrival cut, renders the player camera with touch controls and checks each projected navigation ring against the active touch buttons with and without the inset override.

Review entry, hero, high and low against their matching control images. Compare entry_economy with entry for retained route cues. Inspect the tunnel mouth, both route bends and the rear wall for clipped geometry. Check deck, deck_lifting, deck_raised and ramp_raised in order. Confirm that core, core_quenching and core_cold change colour while the gate remains closed until cooling completes.

The test uses the shared V2 light probe's Rec.601 grey values and frustum sphere counts. It reports each viewport's visible draw calls and primitives, plus separate wall times for the chapter entry call and its first rendered frame. These measurements depend on the full checkout and other processes. A fixed simulation rate cannot measure sustained frame rate on a phone.

## Development baseline, 14 December 2026

The Apple M2 desktop Compatibility runs at 844×390 and 1280×720 each reported `FIELD_HALL_RESULT checks=174 failures=0`. Each run recorded 31 fixed-camera comparisons and two actual player-camera views. The two indicator rings stayed inside the frame and clear of touch buttons at the default layout and with simulated insets of 68 units on the sides and 24 at the bottom. The inspector camera used a 63 degree vertical lens for the navigation shots, and narrower lenses for close views.

| Render size | Entry mean grey, control | High | Low | Entry draws, high / low | Entry primitives, high / low | Peak visible lights in fixed views / player entry |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 844×390 | 14.3 | 49.3 | 44.9 | 145 / 142 | 106319 / 96263 | 14 / 15 |
| 1280×720 | 15.0 | 50.4 | 45.5 | 143 / 140 | 106305 / 96249 | 14 / 15 |

The 844×390 first load of chapter two took 452.8 ms in the synchronous call plus 544.0 ms to the first draw. The warm repeat took 45.0 ms plus 9.1 ms. The 1280×720 run reported 450.9 ms plus 518.8 ms and then 43.6 ms plus 10.0 ms. These figures include loading the entire chapter and the opening film in a shared development workspace. They are diagnostic observations only. The same fixture does not exercise a full battle, a native phone, a browser or a release pack.

## Valve wheel revision

The two valve assemblies share the same 5,876-triangle turned part. The
outer band carries 72 intervals with continuous radial normals. Crisp
breaks separate adjacent cuts, the brass track, shoulder, hub, oil seal
and grip collars. All eight spokes, the wheel axis and its offset crank
still follow the original machine. The normal and visibility channels
are baked into the existing surface. Rebuild this piece alone with
`python3 tools/field/hall_foundry.py --rays 12 Wheel` and
`"$GODOT_BIN" --headless --path . --script res://tools/field/hall_pack.gd -- Wheel`.
Expect `HALL_BAKE_RESULT surfaces=1 triangles=5876 failures=0`. Include
both wheel instances when comparing against the whole room's triangle
limit.

## Fixed housings and dial faces

Rebuild the two stationary castings as a single part with
`python3 tools/field/hall_foundry.py --rays 12 Valves` followed by
`"$GODOT_BIN" --headless --path . --script res://tools/field/hall_pack.gd -- Valves`.
Expect `HALL_BAKE_RESULT surfaces=1 triangles=8756 failures=0`. The moving
wheels and needles stay separate. The [fixed camera comparison](../seven/day_valves.md)
checks the two completion signals, dial positions, glare and frame intervals.

## Transfer lift revision

The Grey Line instance overrides the presentation of the old extraction node. The original cylinder, radius of two metres, once-only signal and player checks still come from BastionEvac. The window shutters slide with the outer hatch, using the same progress during play, a camera insert or a checkpoint restoration. Before the outer hatch moves, Chamber is culled. Its 10,484 triangles share the existing casting shader. The arc and arrows lie in the floor. A projected warm window image is masked by the iron bars and broken up by the roughness map. There is no second camera or screen copy.

To rebuild only this casting, run `python3 tools/field/hall_foundry.py --rays 16 Inner` and then `"$GODOT_BIN" --headless --path . --script res://tools/field/hall_pack.gd -- Inner`. The other 23 meshes stay unchanged. The entry fixture now awaits the end of the preparation sequence and then waits on rendered frames for machine feedback. The earlier fixed wait could expire after six rendered frames on a cold launch. The 844×390 real-time run recorded `FIELD_HALL_RESULT checks=190 failures=0`, including the ring radius, door travel, below-cap lighting, floor and column visibility, and pre-opening culling.
