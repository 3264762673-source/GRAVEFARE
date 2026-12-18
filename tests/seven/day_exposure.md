# Six close-ups and the last train

## Repeat the checks

Start in a prepared project per [README](../../README.md). Use a visible
Compatibility renderer, with the project engine in `GODOT_BIN`. These runs
use NumPy and Pillow from the project environment. The timings need a real
uncapped clock. Keep one engine running at a time.

```bash
set -eu
mkdir -p tmp/seven
base=$(mktemp -d "$PWD/tmp/seven/close.XXXXXX")
echo "$base"
run_shot() {
    dir="$base/$1"
    script="$2"
    marker="$3"
    tier="$4"
    shift 4
    mkdir -p "$dir/home"
    args=(--path . --windowed --position 50,60 --resolution 844x390 --disable-vsync
          "$@" --audio-driver Dummy --script "res://$script" -- --language=en --v2-seed=54)
    if test -n "$tier"; then args+=("$tier"); fi
    printf "%s " "${args[@]}" >"$dir/options"
    HOME="$dir/home" CHECK_OUT="$dir" "$GODOT_BIN" "${args[@]}" >"$dir/log" 2>&1
    grep -E "^${marker} checks=[1-9][0-9]* failures=0( |$)" "$dir/log"
    if grep -E 'ERROR:|WARNING:|leaked|CHECK FAILED' "$dir/log"; then exit 1; fi
}
run_shot coach tests/induction/field_driver.gd FIELD_DRIVER_RESULT "" --fixed-fps 60
.venv/bin/python -B tests/seven/day_coach.py "$base/coach"
for tier in low medium high; do
    run_shot "$tier" tests/seven/grade_check.gd SEVEN_GRADE_RESULT "$tier" --fixed-fps 60
    .venv/bin/python -B tests/seven/day_exposure.py "$base/$tier"
done
for tier in low medium; do
    run_shot "cost$tier" tests/seven/day_stage_cost.gd SEVEN_GRADE_RESULT "$tier"
done
```

For two matched runs keep the absolute directories as `old` and `base`.
The old cab should come from the same driver script with the original meshes.
Timing captures require the same camera and actor transforms and tier.

```bash
.venv/bin/python -B tests/seven/day_coach.py "$base/coach" --baseline "$old/coach"
for tier in low medium; do
    .venv/bin/python -B tests/seven/day_exposure.py "$base/cost$tier" --cost-against "$old/cost$tier"
done
```

## Reading the frames

The fixed poses belong to the actual two chapters. Freeze the story clock,
allow two preparatory frames and hold the same time through seven draws.
The first two renders use full lamp power and the former lamp gains. Low
formerly left the projection at full power. The next three show the new
result, the dimmer lamps alone and the restored result. Two more hide the
actor to detect changes to the set. The reader checks the restored pose,
background, signal glass, shadows and contrast. It samples rows 66–272 at
844 × 390, retaining pixels that change by over 10.2 luma codes when the
actor is removed at full light. Luma uses display RGB weighted by
0.2126, 0.7152 and 0.0722. Values are image measurements, not lux.

With the new train present, the Medium dark call has 5,206 subject pixels
under 12, down from 12,322. Its median rises from 19.0 to 26.6. Low escape
has 6,419 such pixels, down from 14,158. Low here has 261 pixels above
234.6, down from 853. Some shadows deepen in this formerly bright shot.
Its median drops from 92.4 to 51.0 and the count below 12 goes from 297
to 743. The reflection on the darker metal averages +4.89 codes versus
the quieter lights alone. The shader follows the animated surface normal
and attenuates the reflection twice with the occlusion mask.

## Train pieces and performance

The cab fixture and the shots with the protagonist are separate views.
The cab script seeks to eight points in each of four inserts, checks
water, camera, mouth, mirror and motion, and repeats a seek after rewinding.
The reader measures circular samples of radius 16 at fixed screen locations.
At 42% of the first shot the three lamps together have 175 pixels above
234.6, down from 1,760. At 16% of departure the sum drops from 1,911 to 422.
The two lamps in the signal retain distinct red and cyan states.

| Mesh | Vertices before → after | Triangles before → after | Inclined triangles before → after |
| --- | ---: | ---: | ---: |
| Coach | 29,160 → 33,592 | 16,332 → 18,576 | 3,394 → 5,018 |
| Signal | 1,176 → 3,552 | 688 → 1,864 | 48 → 1,088 |

Inclined means the absolute Z component of the authored face normal is
between 0.08 and 0.98. The total growth is 3,420 triangles across two
single-surface meshes and 51,810 bytes on disk. Both reflections share
their source mesh. The cab fixture still peaks at 17 draws with 69,990
visible primitives, up from 63,150. Five isolated pieces have positive area,
clockwise faces and paired edges after welding by position.

The driver now uses 109 and 114 keys derived from the two English recordings.
Independent PCM comparisons at 0.11 s and 0.50 s voice delays give peak
absolute errors below 0.00000005 on the normalized jaw opening. The old
curves fail with mean errors of 0.2823 and 0.1683. The curve follows
amplitude, without phoneme recognition. No analysis runs during play.

## Warm timing

Apple M2, macOS, Godot 4.7.2 Compatibility, 844 × 390. Low uses 0.75 render
scale and Medium uses 1.0. Each pose warms for 24 frames and then collects
120 consecutive draw intervals without reading back images. The table
gives P95 in milliseconds for the original, updated lighting alone and
both changes, each captured in a separate client. The last two columns
are the final largest visible draw counts.

| Shot | Low P95 | Medium P95 | Low draws | Medium draws |
| --- | ---: | ---: | ---: | ---: |
| flood | 6.224 → 6.056 → 4.852 | 5.151 → 4.166 → 4.803 | 27 | 26 |
| rising | 6.137 → 6.197 → 6.041 | 5.266 → 4.496 → 4.646 | 30 | 29 |
| escape | 8.960 → 8.859 → 8.979 | 10.244 → 10.288 → 10.335 | 608 | 756 |
| dark | 5.165 → 5.054 → 5.272 | 5.415 → 5.332 → 5.459 | 20 | 20 |
| here | 4.977 → 5.607 → 5.433 | 4.102 → 4.427 → 4.325 | 27 | 27 |
| ticket | 5.127 → 6.026 → 6.049 | 4.698 → 6.237 → 4.683 | 52 | 52 |

All peaks in the draw count stayed the same. The most expensive shot,
escape, adds 6,840 visible primitives on each tier. The other two train
views add 5,664 each. The final escape maximum was 9.082 ms on Low and
10.818 ms on Medium. Timing varied even for identical geometry. In
particular Medium ticket moved by 1.54 ms in opposite directions across
the three clients.

The lighting-only cross-check alternated baseline and current lighting
in eight blocks per view, ordered A B B A B A A B in one client per tier.
Each block had ten warm frames followed by 80 measured intervals. Across
7,680 intervals the largest increase in median block P95 was 0.376 ms on
Low rising and 0.989 ms on Medium ticket. Keep this margin visible in
device testing. These are warm desktop draw intervals. They do not measure
mobile performance, cold shader stalls or GPU time.
