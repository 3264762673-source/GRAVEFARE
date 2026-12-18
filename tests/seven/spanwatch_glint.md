# Spanwatch first-person glint

The Field chapters use a narrow amber and blue-white flash at the view
model and a separate side trace. Both respond to the existing flash
strength setting. At zero the two sources and their short light stay
off. The effect slots restore the original profiles when the pool serves
other views or campaigns.

During chapter entry, two small hidden surfaces use the existing
`MonsterPrewarm` viewport on separate title frames. Each submits one
material to the renderer and hides after that draw. Neither sample
requires player input, a combat event, audio or a light.

## Reproduction

Run in a fresh process on an imported checkout. Use a separate output
directory for each pass and change the resolution to repeat at 1280x720.

```bash
export CHECK_OUT="$PWD/tmp/seven/pulse/review"
mkdir -p "$CHECK_OUT/home"
HOME="$CHECK_OUT/home" "$GODOT_BIN" --path . --resolution 844x390 \
    --audio-driver Dummy --disable-vsync --max-fps 60 \
    --script res://tests/seven/spanwatch_glint.gd -- \
    --v2-seed=54 --language=en high timed
```

Require `SPANWATCH_GLINT_RESULT checks=45 failures=0` and no engine
errors. Headless mode runs the 11 pool and material checks only.

Chapter two runs first. The script enters each chapter, lets the change
of equipment and lens settle, then pauses gameplay. It triggers the
two live visual pools at the active view anchor and records 12 intervals
between scene draws without screen readback. The first interval includes
the first on-screen use. The subsequent 11 intervals show repeat use.
Each set of four screenshots follows the timing run. The comparison
uses the same viewpoint and variation with strength set to zero, one
quarter, full and the previous profile.

## Desktop observations

Godot 4.7.2 Compatibility on Apple M2 produced the following results for
the first chapter loaded, chapter two. Each row starts a fresh process.
The baseline was recorded with the same timing fixture before adding
the two title samples. Its 41 checks predate the four warmup assertions.

| Sample | Window | First draw | Median of next 11 | Slowest of next 11 |
| --- | --- | ---: | ---: | ---: |
| Baseline | 844 × 390 | 115.54 ms | 17.43 ms | 19.16 ms |
| Prewarmed | 844 × 390 | 15.63 ms | 16.64 ms | 18.05 ms |
| Prewarmed repeat | 844 × 390 | 16.39 ms | 16.47 ms | 24.72 ms |
| Prewarmed wide | 1280 × 720 | 16.73 ms | 22.55 ms | 24.44 ms |

The 844 × 390 prewarmed run measured 12,997 summed brightness units
for the original shape, 606 for the new full setting and 273 for the
quarter setting. The fixture adds pixel luminance gain above a 0.04
threshold relative to the muted image. These units depend on resolution
and framing. Draw intervals include frame pacing. This test isolates
first-person visual playback. Gameplay, equipment changes, device
thermals and GPU duration require separate measurement.
