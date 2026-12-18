# Relay light on the deck

Seven keeps hold of a small signal lamp. Its glass should remain visible when flashes are off. The short handoff should not produce two lights or restart an old effect during a change of settings. After a real landing, the floor can carry a little amber reflection. The original signal owns bounce, timer and scan.

## What changed

- The signal and the hand share the setting present when the player picked up the lamp. Turning the strength down affects a held or airborne signal immediately. Turning it up affects the next one. Dragging to Cancel still darkens the glass. When extra detail or flash strength is off, the settled glass has a steady reading.
- The return uses the same additive material as the existing deck glint on one 0.66 m square mesh. The lamp has its own material instance. There is no extra light, scene copy or global pulse timer. Gain is capped at 0.29 at full strength. Set `Spill.return_gain` to zero to remove the reflection and the four settlement queries.
- The first prototype dropped four vertical rays at the corners. A ray could begin inside a stair or miss a thin divider. Two tests failed. The final rays run from above the real centre to the corners and reject a hit inside another object. They run once per settlement on a sufficiently flat, fixed deck. The full patch is omitted if a ray misses, meets a different object or misses the expected plane by over 1 cm. This is a conservative four-point test. A small hole between samples can still escape it.
- Losing the receiver, moving it, clearing effects or lowering intensity to zero removes the reflection. No code here suppresses the subsequent scan. Existing charge, input ownership and game clock stay in control.

## Inspection

The first entry in each chapter used actual touch input with flash set to zero. Prior to the change, the range of the emitted intensity was 0.096–0.097 on the wrist and 0.749 during flight. Both ranges now read zero. The second throw lands at 0.817 seconds in this setup. Pause at the resting position, switch from full to reduced strength and then to zero, and compare `pool.png` and `quiet.png`. The control test also clears the effects director during a third throw. The scan still completes.

With an imported project, run the following from the project root. Change the tag with each repeat. The 30/60/120 Hz geometry runs use eight placements including an overhang, a stair, a removable panel and a 25 mm divider. Use the three graphical tests to judge the actual exposure. Fixed-clock screenshots measure spatial coverage, not performance.

```bash
function inspect_station_light() {
    local tag="$1" script="$2" hz="$3" marker="$4"
    shift 4
    export CHECK_OUT="$PWD/tmp/seven/day24/$tag"
    mkdir -p "$CHECK_OUT/home"
    HOME="$CHECK_OUT/home" "$GODOT_BIN" --path . --audio-driver Dummy \
        --resolution 844x390 --disable-vsync --fixed-fps "$hz" --quit-after 4200 \
        --script "res://tests/seven/$script.gd" -- --language=en --v2-seed=54 "$@" \
        > "$CHECK_OUT/run.log" 2>&1 || return 1
    grep -E "^${marker} checks=[1-9][0-9]* failures=0" "$CHECK_OUT/run.log" || return 1
    ! grep -E 'ERROR:|WARNING:|leaked at exit' "$CHECK_OUT/run.log"
}
for hz in 30 60 120
do
    inspect_station_light "geometry$hz" day_deck "$hz" DAY_DECK_RESULT
done
inspect_station_light lampA day_lamp 30 DAY_LAMP_RESULT chapter=1 tier=low
inspect_station_light lampB day_lamp 60 DAY_LAMP_RESULT chapter=2 tier=medium
inspect_station_light lampC day_lamp 60 DAY_LAMP_RESULT chapter=1 tier=high width=1280 height=720
```

For distribution, run the [client check](../../tools/field/greyline_pack_check.py) with `--cases feedback --lang en --client both` against the new release. It copies the external test drivers, loads real client data from each pack and validates the test markers and the paused light pair. The Windows, iOS and Android runtimes have not been tested. A Web PCK mounted on desktop needs a separate browser check.

## Across the cloth edge while moving

Use the [fresh profile](day_switch.md#reproduction) at 844 × 390 with a fixed 30 Hz clock and the selected quality in both places. Replace the script with `res://tests/seven/day_seam.gd` and add `side=inside`, `side=seam` or `side=outer` to the user arguments. Keep chapter 1. Add `quiet` for zero flash. Require a clean log and a positive `DAY_SEAM_RESULT` with zero failures.

The [test](day_seam.gd) walks from the entrance with the left thumb and releases the lamp with the right while still moving. The hand follows through after the carried glass disappears. Requiring the whole hand to vanish on release incorrectly rejected the first pilot. The three release thresholds result in a throw wholly on the cloth, one almost exactly on its right edge and one wholly on bare metal. The landing and the scan come from the normal game.

At rest the comparison uses the active gain, zero gain, the former 11 mm height and the restored transform. At the first pulse the control masks just the contact mesh. All restored images matched their initial frames byte for byte. The area counts use a display luminance difference of 0.045 within those matched draws.

| Folder | Surface | Tier | Landing x, m | Prior area | Current area | Pulse contact area |
| --- | --- | --- | ---: | ---: | ---: | ---: |
| edgeWhole | cloth | low | 30.828 | 0 | 1,268 | 22,331 |
| edgeJoin1 | seam | low | 31.301 | 680 | 1,279 | 23,745 |
| edgeBare | metal | low | 32.248 | 1,254 | 1,254 | 22,488 |
| edgeQuiet | seam, flash off | low | 31.301 | — | 0 | 0 |
| edgeMid | seam | medium | 31.301 | 675 | 1,273 | 23,355 |
| edgeHigh | seam | high | 31.301 | 675 | 1,273 | 22,433 |

The six desktop runs passed 191 checks. The bare deck pair was identical. Each scan arrived once, 77 physics ticks after release, and projected a single patch at the resting horizontal coordinates. The receiver and carried light retired normally. Zero flash suppressed the additive area while preserving the scan. Pulse coverage varies with the evolving particles. Its mask is local to each launch. No additional change to the pulse was justified.
