# Forearm response with the camera quiet

Both field chapters use the same gauntlet skeleton. This check replays
alternating cuts in a separate copy of that rig. The fixture routes the
actual camera through a zero-strength feedback director and advances the
clips manually. It emits synthetic contact outcomes on the real crossing
tick. The floor's metal tag stands in for a plate. The untagged case uses
the existing soft fallback. This isolates the pose from hit selection,
sound, camera movement and light.

## Why the motion changed

In the baseline at `c8e0dd1b`, the contact check moved the wrist for about
35 ms. At the same instant the wrist constraint replaced the earlier
forearm reaction with a fixed angle. With camera movement disabled, the
forearm matched an empty sweep through the first 100 ms. The wrist also
kept a contact weight of 0.293 at 30 Hz and 0.417 at 60 Hz on the first
sample after cancellation.

The existing contact now steers the forearm around the wrist as the grip
releases. A soft surface takes 42% of the arm bend. A plate also moves
the wrist slightly against the direction of travel. The initial trial
reached 10° and moved the hand mostly in depth. The retained motion peaks
under 7°, with a lateral and upward component that separates the two
materials in the view. The first wrist position and the 35 ms check
are unchanged. The added bend has settled by the first sample at or after
100 ms in the ordinary contact comparison.

Only the first batch of matching accepted contacts loads the arm. The
first material sets the response, with the strongest result in that
batch setting its initial weight. A later event in the same sweep cannot
restart it. The interval uses the preceding simulation rate. Cancelling
the swing drops contact weight to zero on the next pose. Turning off
additional impact detail drops the added motion and keeps the original
base response. The relay hand, camera, gameplay clock and hit rules stay
with their existing owners.

## Results

Godot 4.7.2, headless, 844 × 390. Each row compares matching poses 33 ms
after the first contact sample. Distances are from the same empty sweep in
camera space. The last column is the distance between the soft and plated
wrist projections. It is a geometric estimate before drawing.

| Rate and direction | Earlier wrist, soft / plate | Current wrist, soft / plate | Current forearm, soft / plate | Projected difference |
| --- | ---: | ---: | ---: | ---: |
| 30 Hz rising | 4.9 / 5.0 mm | 4.9 / 16.6 mm | 2.62° / 6.27° | 7.65 px |
| 30 Hz reverse | 16.6 / 16.6 mm | 16.6 / 25.9 mm | 2.55° / 6.06° | 4.89 px |
| 60 Hz rising | 6.0 / 6.2 mm | 6.0 / 17.0 mm | 2.62° / 6.27° | 7.60 px |
| 60 Hz reverse | 10.0 / 10.0 mm | 10.0 / 20.6 mm | 2.55° / 6.06° | 4.96 px |

Nine separate processes covered 24, 27, 30, 45, 48, 60, 90, 120 and
144 Hz with 25,580 checks. Completed sweeps resolved on tick 9 and ended
on tick 26 at 60 physics ticks per second. Six same-frame reports and a
separate delayed report matched the single plate wrist path within 0.1 mm.
An unrelated kick left the empty swing untouched. The fixture also checks
interruption, reducing detail during contact and a one-frame rate change.
The camera stayed still throughout.

The existing `weight.gd` mixed-rate checks passed at 24, 30, 45, 60, 90,
120 and 144 Hz. The `edge_clock.gd` checks passed at 30, 60 and 120 Hz.
Local summaries are under `tmp/seven/day_motion` in `before-*`, `final-*`,
`weightFinal-*` and `edgeFinal-*`. These tests establish rig movement.
Rendered silhouette review and physical phone evaluation remain separate.

## Replay

Use the prepared project and editor host from the root README. Keep the
manual rate and fixed display rate equal. Run each rate in its own output
directory. Require `DAY_MOTION_RESULT` with positive checks, zero failures
and a clean engine log.

```sh
export MOTION_FPS=30
export CHECK_OUT="$PWD/tmp/seven/day_motion/review-$MOTION_FPS"
mkdir -p "$CHECK_OUT/home"
HOME="$CHECK_OUT/home" "$GODOT_BIN" --headless --audio-driver Dummy --path . \
  --rendering-method gl_compatibility --fixed-fps "$MOTION_FPS" \
  --resolution 844x390 --quit-after 4500 --script res://tests/seven/day_motion.gd \
  -- --v2-seed=54 --language=en
```

For a rendered comparison, replace `--headless` with `--disable-vsync` and
append `record` after `--language=en`. At 30 or 60 Hz compare the 24 frames
for `cut` and `reverse` at 0, 33, 67 and 100 ms. Check the wrist and elbow
against the same empty stroke. The blade should cross once and clear the
centre on the return. Repeat the live [six-target check](weight.md) with
`quiet` to confirm the result in the hall.
