# Seven's Spanwatch suit

The plate is a curved part of the suit. The elevated short span on the wearer's
right ends above the lower, longer span. A single amber pin runs between them.
Two small shutters in the recess travel around it when the radio opens. The
gap between the two decks should still be visible when the pin is dark. The
shoulder retains Seven's raised number. The cloth uses the same stagger with a
woven amber patch in place of glass.

| Finish | sRGB | Placement |
| --- | --- | --- |
| Oxidised porcelain | `#174649` | Breastplate, shoulders and wrist shell |
| Tempered steel | `#494050` | Recesses, side plates and catches |
| Bone china | `#e4d9bf` | Signal decks and number |
| Amber | `#ffb465` | Receiver lens |
| Glass | `#77e8f4` | Sight line |

## Geometry and light

[The builder](../../tools/seven/spanwatch.py) maps 40 × 18 drawing units onto
the curved torso in centimetres. The lamp centre at (17, 8.5) sits three
centimetres to one side of the sternum. The two cut ends have parallel bevels.
The mesh at the old camera anchor `Plate/Belltower` now contains only the
rivet. The camera tracks the actual lamp as Seven leans. Leave the node name
alone so the performance and staging clips still find it.

The first-person stamp is the same cut in shallow relief. It uses the existing
view-layer enamel shader and pigmented cuff. The stamp follows its old
attachment path so switching and teardown still share a single owner.

The base paint uses the original body texture as intensity and wear masks.
The same opaque shader handles both fixed and articulated hands. A local
material adds baked occlusion in the cutscenes and arrival report. A reset
restores the shared paint. The older rig, animation clips, fittings and body
texture remain unchanged in their original asset folders.

## Rebuild after changing the source fittings

Use the project's normal preparation and import first. The meshes, skin and
occlusion are included and do not require a player-side build. Rebuild after
[the glove](harness.md) and [the helmet](../../tools/seven/helm.py). Use Python
with NumPy, and the project's Godot 4.7 executable.

```sh
python3 tools/seven/spanwatch.py
"$GODOT_BIN" --headless --path . --script res://tools/seven/spanwatch_pack.gd
"$GODOT_BIN" --headless --path . --script res://tests/seven/contact_bake.gd -- bake_contact
"$GODOT_BIN" --headless --path . --script res://tests/seven/spanwatch.gd
```

If you move the pin or change its bevel, copy the printed receiver transform
onto the Shutters node in [Answer](../../effects/seven_signal/Answer.tscn).
Check the animated annulus against the ivory bevel and the hand near the last
line. Inspect output for errors and require the `SPANWATCH_PACK_RESULT`,
`SEVEN_CONTACT_BAKE_RESULT` and `SPANWATCH_RESULT` markers with zero failures.

[The structural check](spanwatch.gd) loads the four real actors as scene
resources. It verifies mesh assignments, paint slots, livery, surface counts
and alignment. Use the rendered fixtures for appearance, contact and motion.
Run one window at a time with a separate CHECK_OUT for each fixture.

```sh
export CHECK_OUT="$PWD/tmp/seven/span/review"
mkdir -p "$CHECK_OUT/home"
HOME="$CHECK_OUT/home" "$GODOT_BIN" --path . --resolution 844x390 \
  --audio-driver Dummy --disable-vsync --fixed-fps 60 \
  --script res://tests/seven/coverage.gd -- --language=en all_frames
```

Use the same command with `signal_check.gd`, `grade_check.gd`, `contact_check.gd`
and `arrival.gd`. The [hand clearance check](harness.md#dialogue-glove) measures
crossings in sampled poses. Verify the [menu](../induction/field_portrait.gd),
[the close-up](../induction/field_closeup_check.gd) and the
[view relief](../induction/field_gilt.gd) separately.

## Local verification

The Apple M2 Compatibility window used fixed simulation steps and a dummy
audio driver. These samples address the actor and its screen coverage.
They do not measure handheld performance or audio timing.

| Fixture | Observation |
| --- | --- |
| Four scene resources, original rig | 55 checks including the first-person stamp and the smallest radial clearance around the moving shutters |
| Head, plate and collar | 13,534 triangles across three opaque surfaces, 74 checks including eight posed clips |
| Two chapters at 1280 × 720 | 126 frame pairs covering 40 takes and six gesture peaks, 437 checks, smallest change after hiding the actor 5.88% |
| Six contact shots at 844 × 390 | 84 checks, no additional draws and no changed control pixels above 3/255 |
| Seven radio shots at 844 × 390 | 137 checks, at least 21 pixels of visible emission per selected shot |
| Rig and glove | 525 arm samples and 966 hand samples without proper triangle crossings in the tested regions |
| First-person stamp at 844 × 390 | 350 triangles and one draw, 18 checks including a return to the original campaign |
| Two chapters at 844 × 390 | 126 frame pairs, 437 checks, smallest change after hiding the actor 4.84% |
| Four close-up motions at 844 × 390 | 1,536 checks with five samples per motion |
| Menu at 896 × 414 and arrival report at 1024 × 576 | 18 and 46 checks respectively |
