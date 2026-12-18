# Foundry gauge and Belfry relay checks

## Foundry hardware

Each valve now rests on a stepped flange with two outboard shoes.
The tread and bolt seats have cut corners, returns and recesses.
Five recessed lenses cover 0.06106 m² of the base instead of the
earlier 0.19176 m² strip. They follow the original amber to cyan
transition over the last 15% of a turn. Only these lenses use
material codes 26 and 27. The two route signs keep codes 13 and 14.

The turned bezel casts a dark rim over the enamel. A derivative filter
fades the inner rule as it approaches a pixel. Twenty-one raised,
tapered marks run from 1.22π to −0.22π to coincide with the moving
needle at both stops. The previous end mark was 7.2 degrees off.
The new dial geometry alone washed out the face under the old shader.
With its own local coordinates and a lower backlight, the moving
needle stands out against the warm face even on the upper deck.

Rebuild the [fixed assembly](../induction/field_hall.md#fixed-housings-and-dial-faces)
and the shared hall shader together. One surface changes from 3,264 to
8,756 triangles. Bounds, live controls, collision and mission state
stay unchanged. No additional positional lights or draw calls are needed.

## Reproduction

Use a prepared, imported project, Python with Pillow and NumPy, and a
rendered Compatibility viewport. This shell profile uses Bash on macOS. Pick
a fresh tag for each pass. The comparison needs only two reference
resources under the ignored scratch directory. Keep existing local
studies intact. Check the reference bytes before reusing them.

```sh
set -eu
python3 -IB tests/seven/day_valve_mesh.py
work="$PWD/tmp/seven/day24"
base="$work/shadeStudies"
mkdir -p "$base"
reference() {
    if test -f "$base/$2"
    then
        git show "6d8f6352:game/greyline/hall/$1" | cmp - "$base/$2"
    else
        git show "6d8f6352:game/greyline/hall/$1" >"$base/$2"
    fi
}
reference Valves.res Base.res
reference cast.gdshader base.gdshader

study_field() (
    set -eu
    export CHECK_OUT="$work/$1"
    mkdir "$CHECK_OUT"
    export HOME="$CHECK_OUT/home"
    script="$2"
    quality="$3"
    marker="$4"
    shift 4
    profile="$HOME/Library/Application Support/Godot/app_userdata/脑腐清除计划 BRAINROT.EXE"
    mkdir -p "$HOME"
    if test "$script" != day_relay_entry
    then
        mkdir -p "$profile"
        printf '[meta]\nversion=1\n\n[graphics]\nquality="%s"\n' "$quality" > "$profile/brainrot_settings.cfg"
    fi
    "$GODOT_BIN" --path . --windowed --resolution 844x390 --disable-vsync \
        --audio-driver Dummy --quit-after 16000 --script "res://tests/seven/$script.gd" \
        "$1" "$2" -- --language=en --v2-seed=54 width=844 height=390 \
        tier="$quality" "${@:3}" >"$CHECK_OUT/run.log" 2>&1
    grep -E "^(${marker})_RESULT checks=[1-9][0-9]* failures=0$" "$CHECK_OUT/run.log"
    if grep -E 'ERROR:|WARNING:|leak|CHECK FAILED' "$CHECK_OUT/run.log"
    then
        exit 1
    fi
)

for quality in low medium
do
    study_field "gauge-$quality" day_valves "$quality" DAY_VALVES --fixed-fps 60 chapter=2 images
    python3 -B tests/seven/day_valves.py "$work/gauge-$quality"
    study_field "pier-$quality" day_shelter "$quality" DAY_SHELTER --fixed-fps 60 chapter=1
    python3 -B tests/seven/day_shelter.py "$work/pier-$quality"
done
for quality in low medium high
do
    study_field "cost-$quality" day_valves "$quality" DAY_VALVES --max-fps 0 chapter=2
done
```

The static test checks clockwise faces, normal alignment, lamp area,
scale spacing, and conservative separation around the moving parts.
It measures 13 mm at the needle, at least 14 mm at the reader and at
least 26 mm between the crank sweep and flanges.

The eight views per tier hold camera, wheel and needle still. The
fixture selects 0%, 46% and 100% through the real machine's state
methods. The shared shader changes on every hall part and the fixed
mesh changes on both valves. The HUD, grading and glow stay off.
The water and steam may move independently. Each image run needs
114 engine checks and 18 region checks. A separate live checkpoint
test covers the player's interaction with both stations.

Medium, 844 × 390, Godot 4.7.2, Apple M2. Luma uses encoded RGB and
weights of 0.2126, 0.7152 and 0.0722. The central dial crop measures
58 × 63 pixels. The left base crop measures 115 × 45 pixels. Peaks
count pixels with any channel above 249.

| Deck | Dial median before / now | Base p99 before / now | Base peaks before / now |
| --- | ---: | ---: | ---: |
| Lower | 204.0 / 166.1 | 218.1 / 177.5 | 1,525 / 0 |
| Upper | 206.6 / 165.2 | 239.1 / 192.7 | 1,483 / 0 |

The timing runs use old, new, new, old order at each fixed view.
Each block warms 18 draws and measures 120 uncapped post-draw
intervals with no image reads. Each tier passes 210 checks. Below
are the **largest block statistics** in milliseconds across each
set of 16 blocks. GPU timings were unavailable. These are desktop
host intervals under a fixed pose. Mobile frame pacing, moving
combat and thermal performance require separate tests.

| Quality | Median before / now | p95 before / now | p99 before / now | Peak before / now |
| --- | ---: | ---: | ---: | ---: |
| Low | 2.55 / 2.53 | 5.97 / 6.31 | 6.74 / 6.70 | 6.99 / 6.99 |
| Medium | 3.72 / 3.38 | 6.52 / 6.48 | 10.17 / 7.13 | 11.60 / 7.37 |
| High | 3.33 / 3.44 | 5.93 / 6.38 | 7.46 / 7.21 | 8.71 / 8.37 |

## Backlight and the warning

The shelter fixture moves the player to a point 2.57 m in front of
Bellows. It pauses a stationary pose for each set of lighting passes,
then runs the live swelling state to 60% of the windup. The poses
under the window and behind the pier share the same lateral coordinate.
A third pose checks Foundry's strip of light. Retire the warning ring
before bringing up the next pose. This fixture deliberately starts
the windup. The relay pilot below exercises natural encounters.

Require 99 engine checks and 36 region checks per tier. Pixel masks use
the interior of the black and white receiver passes, with differences
above 200 in every channel. The test compares the direct contribution
and a real aperture toggle. The column should remove both responses
while leaving visible variation across the metal and skin. A separate
crop checks the lit chest during the warning. It excludes the floor ring.

## Belfry relay

When the scout and the elite reach the far side of the room, their
materials lose their local lights. Draw each frozen stand-in a second
time, without these lights, during the eighth and ninth covered
monster draws. The fixture checks the shutter, paused state, camera
offset and exclusion from live enemy queries. The position and
silhouette light must return before either stand-in retires. Foundry
continues to sample its own scout with its original outline.

Use the same shell function as above. Leave the saved quality file
absent on this particular pilot to match the cold runs. Set the tier
through the pilot. The title and mission logs go to a separate
directory. Use a fresh process and a fresh tag every time.

```sh
for mode in on off on
do
    tag="relay-${mode}-$RANDOM"
    test ! -e "tmp/oath/endurance/$tag"
    study_field "$tag" day_relay_entry low FIELD_ENDURANCE --max-fps 30 \
        chapter=1 tag="$tag" attempts=1 seed=7311 skip=1 far="$mode"
done
```

Check 36 assertions with the two samples and 26 without. Compare
`tmp/oath/endurance/<tag>/result.json` under `data.field` for the
maximum host interval in each ±100 ms window. Use `arrival_0.json`
for the covered frames and `attempts.jsonl` for the full mission.
An unpaired outlier near 20.15 s disappeared on a second original
run. It is excluded from the two repeatable savings below.

| Low, 30 Hz | 18.983 s | 36.917 s | Covered frames | Covered total | Maximum play interval |
| --- | ---: | ---: | ---: | ---: | ---: |
| Both samples A | 35.54 ms | 35.36 ms | 15 | 5,801 ms | 79.48 ms |
| Neither | 101.86 ms | 88.63 ms | 15 | 5,605 ms | 101.89 ms |
| Both samples B | 35.74 ms | 33.80 ms | 15 | 5,749 ms | 68.27 ms |

All three pilots won. The new title covered the two extra positions
in the same number of frames. Its measured cost grew by 144–196 ms
on these runs. The longest play intervals with both samples were
at the first handoff. Further repeatable intervals above 50 ms at
3.12 s and 3.45 s still merit inspection.
