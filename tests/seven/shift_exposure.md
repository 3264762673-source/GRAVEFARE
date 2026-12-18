# Night service • Short light on the arm and at contact

[Shift exposure](shift_exposure.gd) presents the field HUD with touch
controls. A fresh tap fires. The next tap accepts a real execution offer.
The fixture isolates the encounter by stopping the mission director,
spawning each test actor, and lowering the elite's initial health. Normal
hit resolution, the two finisher paths, post effects, input and camera stay
live. Preserve the chapter, seed, view size and frame rate between runs.

Use a prepared desktop checkout and the project's Godot 4.7.2 build.
Run with a fresh output directory for each combination of arguments. The
optional `record` flag saves twelve small JPEGs for visual review. The
numbers come from the framebuffer before JPEG compression.

```bash
set -eu
mkdir -p tmp/seven/returns
export CHECK_OUT="$(mktemp -d "$PWD/tmp/seven/returns/draw.XXXXXX")"
mkdir -p "$CHECK_OUT/home"
HOME="$CHECK_OUT/home" GREYLINE_EDITION=seven "$GODOT_BIN" --path . \
    --windowed --resolution 844x390 --fixed-fps 60 --disable-vsync \
    --audio-driver Dummy --script res://tests/seven/shift_exposure.gd \
    -- --language=en --v2-seed=54 chapter=1 tier=medium record \
    > "$CHECK_OUT/run.log" 2>&1
grep -E '^SHIFT_EXPOSURE_RESULT checks=[1-9][0-9]* failures=0' "$CHECK_OUT/run.log"
if grep -E 'ERROR:|WARNING:|leaked' "$CHECK_OUT/run.log"; then exit 1; fi
```

## What to compare

- `clear_00` shows the first discharge without a nearby actor. The white
  fraction counts pixels with luma above 0.94 in a disc at the projected
  socket. Its radius is 5.4% of display height. Warm pixels have red over
  0.70 and red minus blue above 0.22.
- `light` and `plate` show light and armoured targets. Suffix `_end` marks
  the confirmed hit at the return of control. The cinematic contact may
  resolve inside a process callback after a temporary speed change. Compare
  the second draw's lamp energy with its own first draw on both paths.
  `quarter` repeats with 25% flash. `muted` keeps the regular action
  feedback and drops the airborne pin, fan and lamp.
- Every run samples the centre disc at 4.8% of display height. The complete
  composition includes the reticle, target and HUD. A control sector passes
  if its rim has more than 0.10 luma contrast. The button stays in position.
  The separate [isolation test](edge_pixels.gd) holds the pose fixed to
  compare the emitting surface alone.

## Local measurements

Godot Compatibility on Apple M2 at 844 × 390 gave the following readings.
Each row sampled 36 frames and all 16 sectors passed in every frame.

| Chapter | Preset and fixed rate | White at socket | Warm at socket | Peak white in centre | Second draw / first after execution |
| --- | --- | ---: | ---: | ---: | ---: |
| Belfry | Medium, 60 Hz | 6.60% | 35.05% | 0.09% | 63.08% |
| Belfry | Low, 24 Hz | 4.42% | 36.77% | 0.09% | 23.58% |
| Foundry | High, 30 Hz | 13.93% | 36.24% | 1.33% | 34.63% |

Before the highlight adjustment, the isolated opening shot in Belfry had
17.56% white on Medium and 16.04% on Low. The original Low test waited
13 draws after hitting the small target. At 24 Hz that was 542 ms and the
offer had already expired. The current test responds after five draws and
measures the longer tail after control returns. No action window changed.

These are rendered desktop observations using simulated touch packets.
They do not measure panel luminance, actual mobile frame rate or finger
comfort. Use [Shift quench](shift_quench.gd) to interrupt the layers in one
draw and check that reusing the same effect slots restores the campaign.
