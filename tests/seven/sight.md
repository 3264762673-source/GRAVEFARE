# Field damage cues on phones

## What the HUD shows

The two field missions use the existing HudLayer, crosshair, vitality tracks and touch controls. The chapter controller still owns the action and its outcome. The presentation reads the local player's confirmed armor and health losses from the existing contact event.

| Event | Reading |
| --- | --- |
| Armor holds | A cyan bridge on the bearing and the actual armor loss. No red health edge. |
| Armor reaches zero | Empty armor cells immediately go dark. A pair of short cyan cracks flank the incoming sector for 260 ms. The warm split tooth remains visible against its dark outline. |
| Damage passes through armor | Separate loss amounts sit beside the armor and health tracks. Only health loss drives the red edge. |
| A follow-up hits the same side | The sector refreshes. The original fracture keeps its remaining time. A hit from another side cannot borrow it. |
| Source direction is unknown | The loss stays on the track. No directional cue is invented. |

The original three-sector limit, 25-degree merge, rear notch and live turn response still apply. The bearing radius uses the nearest action on the right and the padded stick envelope on the left. A 4:3 tablet with a left cutout previously let the rear notch reach the stick margin near 138 degrees. The clearance correction changes radius while retaining the source angle. Brightness and shake preferences do not alter the damage direction.

The loss column uses the themed heading weight to match the adjacent numbers. It reserves two three-digit rows together and moves above the measured guidance panel when needed. On the 640 × 360 layout a two-digit amount previously intersected that panel by 16 × 10 canvas units. Both cutout orientations now leave a five-unit gutter.

Scan marks reserve the reticle, safe area, buttons, resting stick, cancel target, vitality blocks, objective, guidance panel, active loss labels and the same 82-unit radius used by the thumb diagnostic. The marker may move 24 or 48 canvas units up the same vertical line. If there is no clear space it is withheld until the view clears. The player still receives the same scan result.

## Presentation controls

* `Extra impact and scan effects` controls the added fracture, loss flags and scan marks. The older bearing and current low-health warning remain.
* `Flash intensity` scales the field flash, temporary grain, edge tint, hit grade and transient red edge. Setting it to zero clears these immediately. The steady grade, low-health warning, fracture and actual loss flags stay readable.
* The four transient edge profiles retain their colors and narrow as intensity drops. Scanlines, row displacement and chromatic separation are disabled for the field missions. Lowering the original tear probability alone still let occasional full-width bands shift the target.
* `V2PostFX.field_break_light` defaults to 0.25. On a plate break, active decorative envelopes drop to a quarter. Later pulses in that presentation frame start at the same reduced weight. This leaves the incoming direction and health-loss edge intact. The world-space Relay is independent of this screen treatment.
* Hiding the HUD, pausing, losing focus, suspending the app, death or a new chapter retires transient HUD and screen effects. A live finisher pauses with its target and camera. Resuming it produces one settlement. An orphaned execution grade is cleared.

The field stack adds no screen pass or light. The non-field post profile and classic direction arcs retain their previous behavior.

## Reproduction

Set `GODOT_BIN` to the project engine. From the repository root, run the following in Bash. Use `--headless` for the logic pass. Rendered runs capture the same live HUD before and during impact and record measurements in each output directory.

```bash
export QA="$PWD/tmp/seven/sight"
export HOME="$QA/home"
mkdir -p "$HOME"
for chapter in 1 2; do
    width=844
    height=390
    if [ "$chapter" = 2 ]; then width=640; height=360; fi
    export CHECK_OUT="$QA/field_$chapter"
    mkdir -p "$CHECK_OUT"
    "$GODOT_BIN" --path . --audio-driver Dummy --rendering-method gl_compatibility \
        --resolution "${width}x${height}" --disable-vsync --fixed-fps 60 \
        --script res://tests/seven/sight_check.gd -- \
        chapter="$chapter" width="$width" height="$height" quality=low
done
```

The fixture checks both cutout orientations with full and zero flash. It triggers an actual Relay scan and local damage. Additional flash, grain and glitch envelopes exercise both event orders without manufacturing a kill. The test also drives two simultaneous viewport contacts, a two-second firing turn, a finisher interrupted by pause, death and a second entry into the chapter. It rejects a stale edge shader even when the node has been hidden.

The headless run requires `SPANWATCH_SIGHT_RESULT` with zero failures and clean engine logs. Rendered runs measure both fracture flanks, the rear tooth and each amount separately in the first presented frame of a break. Each region needs at least three colored pixels and a linear luminance range above 0.15. At 45 percent simulated linear output, the range must stay above 0.08.

Checks during held fire sample all four reticle arms and sixteen radial sections of the primary button. Each arm must retain a peak channel over 0.5. At least twelve sections need a local luminance range over 0.10. These measurements use desktop Compatibility rendering. They do not establish physical panel brightness, glare, grip comfort, heat or battery life on a phone.

## Local verification

Godot 4.7.2 on Apple M2, Compatibility, fixed simulation clock. Each profile ran 216 headless checks and 280 rendered checks. The table reports the smallest measured range across both fracture flanks, the tooth and both numbers, including the held turn. The last column measures the weakest reticle arm across all captures.

| Chapter | Tier | Rendered viewport | Normal range | Dim range | Arm peak |
| --- | --- | --- | ---: | ---: | ---: |
| 1 | Low | 844 × 390 | 0.446 | 0.201 | 0.808 |
| 2 | Low | 640 × 360 | 0.439 | 0.198 | 0.808 |
| 1 | Medium | 1024 × 768 | 0.447 | 0.201 | 0.824 |
| 2 | High | 914 × 412 | 0.447 | 0.201 | 0.812 |

The high run requested 915 × 412. The rendered window reported 914 × 412. All sixteen primary-button sectors were distinguishable in each sample. The two-second drag delivered fourteen shots in each profile. The resumed finisher delivered exactly one finish and consumed no ammunition. Chapter 1 re-entered with the right cutout, chapter 2 with the left.

On the two low profiles, switching to the existing heading weight at 24 canvas units increased mean colored pixels inside the loss glyph regions from 48.0 to 74.9 and from 41.1 to 74.5. The count excludes the leading color strip and describes raster coverage.

Additional rendered regressions passed for bearings (46), Relay (40), finisher interruption (69) and campaign post effects (152). Additional headless passes covered touch (90), phone gestures (36), actions (50), phone action buffering (57) and grip editing (136). These are repeated scenario checks across layouts. The fixed clock provides no real-time performance estimate.
