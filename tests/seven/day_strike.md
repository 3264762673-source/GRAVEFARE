# Melee contact ownership

[Day strike](day_strike.gd) starts either campaign map and uses its normal
enemy factory. It supplies synthetic outcomes directly to the presentation
subscriber so a rig can return to its pool between the hit and the floor
query. It never posts a hit to the combat bus. [Strike check](strike_check.gd)
uses actual input to exercise a six-target sweep.

The winning live rig owns the single pending deck query and its fading
mark. Hiding or removing that rig retires both immediately. The next
contact gets a fresh floor position before it can show. A final blow
retains the original world-space fade even if its rig disappears. This
change uses the existing mesh and floor query. It adds no scene light.

## Local evidence

Both baseline probes failed six of 20 checks. After the change, each of
the four combinations of chapter 1 or 2 and fixed 30 or 60 Hz passed all
20 checks. Values below are headless shader inputs and event counts.

| Probe | Old chapter 1 at 60 Hz | Old chapter 2 at 30 Hz | New, both chapters |
| --- | ---: | ---: | ---: |
| Floor accents after a same-tick hide and return | 1 | 1 | 0 |
| Floor accents after a queued deletion before the cast | 1 | 1 | 0 |
| Gain directly after recycling a lit rig | 0.3064 | 0.3100 | 0 |
| Live plate gain | 0.3064 | 0.3100 | 0.3064–0.3100 |
| Live soft tissue gain | 0.1779 | 0.1800 | 0.1779–0.1800 |

The input run preserved all six contact receivers and one floor accent
at 30 Hz. With flash and camera strength zero it retained six receivers
and zero floor accents at 60 Hz.

[Receiver rotation](strike_cycle.gd) performed 350 placements including
15 interruptions and five actor replacements on each map. The orphan
count stayed at 62. The original rotation harness requires chapter 1.
The chapter 2 run used a temporary copy with `mission.encounters` in place
of `mission.enemies` for parenting its rigs. Day strike uses the normal
spawn method on both maps. These checks do not establish displayed pixel
brightness, phone performance or human perception.

## Rendered inspection

Use a prepared desktop checkout with `GODOT_BIN` set. Run from the project
root with a fresh output directory. To reproduce only the headless state
checks add `--headless` before `--path`.

```bash
set -e
mkdir -p tmp/seven/day_strike
run_dir=$(mktemp -d "$PWD/tmp/seven/day_strike/inspect.XXXXXX")
for chapter in 1 2; do
    for hz in 30 60; do
        export CHECK_OUT="$run_dir/c${chapter}_$hz"
        mkdir -p "$CHECK_OUT/home"
        HOME="$CHECK_OUT/home" "$GODOT_BIN" --path . --audio-driver Dummy \
            --resolution 844x390 --disable-vsync --fixed-fps "$hz" \
            --script res://tests/seven/day_strike.gd -- --language=en \
            --v2-seed=54 chapter="$chapter" > "$CHECK_OUT/run.log" 2>&1
        grep 'DAY_STRIKE_RESULT checks=20 failures=0' "$CHECK_OUT/run.log"
        if grep -E 'ERROR:|WARNING:' "$CHECK_OUT/run.log"; then exit 1; fi
    done
done
echo "$run_dir"
```

Inspect `recycled.png` for a clean deck. In `paired.png` the plate on the
left should have the only deck mark. In `plate_released.png` it should
already be gone. The weaker mark in `soft.png` belongs on the right.
The short skin response may be fading by the second displayed frame.

## Local contact with flash reduced to zero

The smaller response lands below the legacy crop. At 844 × 390 its centre is
(343.97, 170.57). The crop in [the original check](alloy_walk.py) ends at
row 166. The control with standard flash still has to pass that check. The
[paired test](day_strike_pair.py) adds a second measurement for both settings.
It projects the hit point, the actual receiver and the same offset on a second
creature through the active camera. The scale from the expanded canvas to
the capture is the window size divided by the visible rectangle size. A
first trial using the texture size reported 458 × 212 for an 844 × 390 PNG.
The reader rejected that trial.

Both runs now use the smaller of the two designed contact radii, taken from
the reduced material in the first displayed frame. Comparing the same
screen area excludes the changing edge of the scope control on the right.
The unstruck twin shares the base material. A separate check turns the struck
body to verify the attachment. The two runs must match on camera projection,
unlit pixels within tolerance, quality, timing, size and shake settings.
Pressing the flash slider to zero removes the floor accent. The local metal
response retains its authored 0.17 starting weight and the standard response
starts at 0.85. The first presented frame can already be partway into decay.

Use the [isolated Bash profile](day_valves.md#reproduction) with an imported
project. Each call needs a new directory. The two arguments to the reader
are the normal and reduced runs, in that order.

```bash
for tier in low medium
do
    fps=30
    if test "$tier" = medium
    then
        fps=60
    fi
    study_field "hit-$tier" strike_check "$tier" FIELD_HANDS_DUSK --fixed-fps "$fps" chapter=1 quiet
    study_field "dim-$tier" strike_check "$tier" FIELD_HANDS_DUSK --fixed-fps "$fps" chapter=1 quiet dark
    .venv/bin/python -B tests/seven/day_strike_pair.py "$work/hit-$tier" "$work/dim-$tier"
done
```

For the alternate size replace 844 and 390 with 1024 and 460 throughout
the launcher. The site of impact must follow the new camera projection.
The synthetic local hit is separate from the subsequent real six-target
sweep. The six processes ran on a desktop Apple M2 in Compatibility with
an isolated profile and Dummy audio. Each passed 121 engine checks and
each pair passed ten pixel and configuration checks.

| Resolution and tier | Projected radius | Area in pixels | Changed above 12, normal → reduced | Peak RGB difference, normal → reduced |
| --- | ---: | ---: | ---: | ---: |
| 844 × 390 Low, 30 Hz | 13.42 | 566 | 178 → 13 | 193 → 58 |
| 844 × 390 Medium, 60 Hz | 13.42 | 566 | 138 → 13 | 242 → 113 |
| 1024 × 460 Low, 30 Hz | 15.83 | 792 | 238 → 11 | 213 → 54 |

The matching area on the other actor stayed unchanged in all six captures.
Both original-size standard tests passed all three fixed-crop checks as
well. Negative comparisons failed on a missing response, a full-strength
image substituted into a reduced run, a reference circle over a changing
HUD control, an unmatched projection and a missing marker. The captures
are under `tmp/seven/day24/strikeLens` with suffix pairs `Belfry30` and
`Dark30`, `Belfry60` and `Dark60`, and `Wide` and `WideDark`.
