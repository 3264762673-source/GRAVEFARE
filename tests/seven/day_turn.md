# First turn in the Belfry

The first lateral swipe crosses the service gallery, a scan and a side hit. Turning down the scan to hide a hitch would make the scene less legible. The first test therefore keeps both effects intact and changes their relative timing only in the external rehearsal.

## Reproduce

Run from a prepared checkout with the editor binary in `GODOT_BIN`. Supply fresh output names each time and keep the window visible. These tests use real time without screenshots. Wait for the previous process to exit before starting another one.

```bash
function run_gallery_turn() {
    local tag="$1" tier="$2" cap="$3"
    shift 3
    .venv/bin/python tools/field/seven_steady.py "$GODOT_BIN" "$tag" \
        --tier "$tier" --fps "$cap" --size 844x390 --rounds 2 "$@"
}
run_gallery_turn regular medium 60
run_gallery_turn early medium 60 --fracture-offset -20
run_gallery_turn late medium 60 --fracture-offset 20
run_gallery_turn earlierSwipe medium 60 --turn-offset -8
run_gallery_turn economy low 30
run_gallery_turn full high 60
```

Require a clean log, `SPANWATCH_RIDE_RESULT` with zero failures and the final `SPANWATCH_STEADY_RESULT`. In the matching rows of `tmp/seven/steady/<tag>/displays.jsonl` and `rounds.jsonl`, take the maximum of `gaps[markers["pan"]:markers["return"]]`. The range starts with the first moving touch packet and stops before the next action. Include every late draw. Offsets below are display samples counted from that first moving packet. The fixture uses 52 packets with unchanged total displacement. Only their timing or the scripted damage tick changes. Physics remains at 60 Hz.

## Diagnosis

Apple M2, Godot 4.7.2 Compatibility, medium at a 60 Hz cap. The host initially selected high during the title and the rehearsal applied medium afterwards. Each row began in a separate process and home directory. OS caches were left alone. The table uses the first pass of two.

| Run | Fracture offset from pan | Pulse offset from pan | Gap at +30 in ms | Gap at +35 in ms |
| --- | ---: | ---: | ---: | ---: |
| waveFull | 21 | 22 | 37.58 | 35.74 |
| wavePre | 1 | 22 | 41.09 | 38.88 |
| wavePost | 41 | 22 | 37.70 | 36.61 |
| waveTurn | 29 | 30 | 33.49 | 34.87 |

The two peaks follow the turn. Changing the break tick by 20 in either direction leaves both peaks at the same points. Starting the turn eight ticks earlier moves both peaks eight samples earlier. A separate captured inspection in `tmp/seven/day24/angleA` shows the yard impeller and the corner of the gallery entering the view near 33.5° and 40°. That inspection is excluded from timing.

The following single-pass removals were confined to a test process. Removing the yard left the second peak. Removing the impeller and gallery cleared both. Removing the lifting hook and corner left the first. Removing the lifting hook, impeller and threshold left the second. The local logs are `yardMute` and `angleB` through `angleD`. No runtime scene is hidden during play.

## Single covered draw

The Belfry scene now assigns `Orders.first_turn_degrees` to 49°. The eleventh of the existing sixteen covered draws looks along the side passage from the starting position with a 36 m far plane. The next draw returns to the original forward view. The player camera and map are untouched. The setting defaults to zero, including in the Foundry.

The earlier film insert has a closer eye. Rotating that camera by 62° or 34° on frame six left both peaks. The actual player position on frame eleven with only 24° of yaw left the second peak. The 49° pass kept both surfaces in view and removed the repeated peaks. The matching inspection files are `lensA`, `lensB`, `lensNarrow` and `lensHall` in `tmp/seven/day24`. The first two trial scripts `turnTry` and `turnTryB` changed the lens too early. The director overwrote that change before the draw, so the logged pose matches the original and both trials are excluded.

## Validation

Comparisons below use the production path and a new process per case. All eight two-round runs passed 42 checks each and each produced one draw per update. The first two numeric columns track the two suspect offsets, at +15 and +17 for 30 Hz or +30 and +35 for 60 Hz. The full-turn column includes the fracture. The last column covers both complete rounds. Values are milliseconds before → after.

| Cap and quality | First offset | Second offset | First turn maximum | Both rounds P95 |
| --- | ---: | ---: | ---: | ---: |
| 30 low | 64.91 → 35.08 | 42.82 → 32.58 | 64.91 → 50.28 | 35.42 → 36.38 |
| 60 medium | 37.58 → 18.15 | 35.74 → 16.17 | 37.58 → 19.78 | 18.79 → 18.46 |
| 60 high | 36.85 → 16.79 | 34.37 → 17.51 | 36.85 → 21.83 | 18.09 → 20.87 |
| 60 medium, early pan | 33.49 → 14.84 | 34.87 → 18.34 | 34.87 → 23.02 | 18.38 → 21.36 |

The test folders are `waveBeforeLow` / `waveLow`, `waveFull` / `waveNew`, `waveBeforeHigh` / `waveHigh` and `waveTurn` / `waveEarlier`. Both suspect intervals fell in all four comparisons. Longer-run pacing needs its own test. The remaining low-tier peak falls on the first fracture, five displayed samples before the former turn peak. The unrelated high second-round interval near sample 64 also remains. The rare 380 ms first pulse in the previous package is still open.

The [entry check](../induction/field_entry.gd) requires both targets inside the covered film camera on frame eleven and an unchanged player transform on frame twelve. At 844 × 390 medium, it failed both target checks before the change and passed all 38 after it. Both runs used 16 opaque draws. The first actor appeared at 7.478 s before and 7.562 s after. The first control sample following the scripted skip was 9.304 s before and 9.412 s after. This test intentionally waits until 1.92 s into the scene to skip. A single pair does not determine the average cost. See `tmp/oath/entry/angleBefore` and `angleAfter`. These desktop runs cannot establish phone performance or package acceptance.

The subsequent low 844 × 390 and high 1280 × 720 entry checks also passed all 38 checks. The two matched frames at ticks 354 and 359 have unchanged camera yaw of 33.499° and 40.001°. Compare `tmp/seven/day24/angleA` with `angleFinal` for the moving shot. These captures use a fixed clock solely for visual inspection.

## Reopening with a saved quality setting

The automatic Mac start and a player who first selects low quality exercise different materials behind the seal. To isolate the latter on this host, start a new process with an empty temporary home. The game uses its normal preference loader. The script below writes only into the new temporary folder. Set the last argument to `sheet` or `lighting` solely for diagnostic comparisons.

```bash
function compare_saved_quality() {
    local initial="$1" live="$2" profile="$3"
    local folder settings
    mkdir -p "$PWD/tmp/seven/day24" || return 1
    folder=$(mktemp -d "$PWD/tmp/seven/day24/tier.XXXXXX") || return 1
    settings="$folder/home/Library/Application Support/Godot/app_userdata/脑腐清除计划 BRAINROT.EXE"
    mkdir -p "$settings" || return 1
    printf '[meta]\nversion=1\n\n[graphics]\nquality="%s"\n' "$initial" > "$settings/brainrot_settings.cfg"
    HOME="$folder/home" CHECK_OUT="$folder" "$GODOT_BIN" --path . \
        --resolution 844x390 --disable-vsync --audio-driver Dummy --max-fps 60 \
        --script res://tests/seven/steady.gd -- --language=en --v2-seed=54 \
        width=844 height=390 rounds=2 tier="$live" isolate="$profile" \
        >"$folder/run.log" 2>&1 || return 1
    echo "$folder"
    grep -E '^SPANWATCH_RIDE_RESULT checks=[1-9][0-9]* failures=0' "$folder/run.log" || return 1
    ! grep -E 'ERROR:|WARNING:|leaked at exit' "$folder/run.log"
}
compare_saved_quality medium medium full
compare_saved_quality low medium full
compare_saved_quality low medium sheet
compare_saved_quality low medium lighting
```

In the measurements below an external copy of the driver also logged the actual title tier and yaw to `launch.json` under `tmp/seven/day24/<tag>`. None of these runs requested a camera override. Each passed 44 checks with all sixteen draws fully covered and one draw per recorded update. The values are the worst interval in the first three draws following the actual pulse marker.

| Tag | Startup → live | Test | First pulse, ms | Second pulse, ms |
| --- | --- | --- | ---: | ---: |
| entryMM | medium → medium | Full | 17.12 | 16.51 |
| entryLM | low → medium | Full | 133.45 | 20.02 |
| entryLMSheet | low → medium | Sheet omitted | 18.36 | 17.97 |
| entryLMLight | low → medium | Light disabled | 127.72 | 16.55 |
| entryLMFull | low → medium | Full repeat | 132.65 | 18.33 |

This identifies a repeatable delay associated with the first depth-aware sheet after raising quality. It does not establish the cause of the earlier 380 ms interval in the shipping archive. Hiding the sheet is strictly a diagnostic control. Keep the cloud, ground return, damage timing and existing lower-cost path on low. The next comparison should measure the cost of preparing that first display as well as its effect on the next action.

The shell recipe above also ran with the standard driver and no title logging in `tmp/seven/day24/tier.vl5xCe`. It passed 42 checks with one draw per update. The first and second pulse maxima were 129.74 and 17.27 ms. This is the simplest control for further tests.

## West approach after the second contact

The opening camera and the player see different combinations of lights
on the relay reader and the left rack. When the player turns at the end
of the first room, the far wall enters the frustum just after the second
kill. Two intervals consistently exceeded 50 ms on the test host.

To reproduce the entry guard, run the rendered
`tests/induction/field_entry.gd` at 844 × 390 with a 30 Hz cap,
`--language=en --v2-seed=54 tier=low`, a new tag and an isolated home.
Require a clean log and a positive `FIELD_ENTRY_RESULT` check count
with zero failures. In addition to the glove and actor, this check
observes the actual two lamps at pre-draw. The override must occur
exactly once while the game is paused behind the opaque shutter.
The original camera must point forward and the two fades must end
at 18.5 m again before gameplay.

For the moving trial use the first 4.9 s of the live Belfry pilot,
seed 7311, from a fresh profile. Apply Low before entering.
Skip the opening after 0.28 s. Require both kills, the player alive
and at least 130 samples. Take the largest wall intervals within
98 ms of 3.117 and 3.450 s of gameplay. Measure the first handoff
separately. The local diagnostic driver is under
`tmp/seven/day24/brakeStudy/pendants.gd`, with `probe=live` for the
unaltered game. All local runs use separate homes and keep the
real-time cap. Do not record screenshots in this test.

| Temporary visibility control | First window, ms | Second window, ms |
| --- | ---: | ---: |
| All geometry on, after the bridge rail changes | 62.63 | 50.94 |
| Relay reader off | 38.18 | 61.16 |
| Chandelier 8,5 pool off | 39.86 | 52.58 |
| Wall MultiMeshes off | 60.81 | 63.33 |
| Individual wall meshes off | 60.33 | 35.40 |
| Left rack body off | 57.50 | 60.70 |
| Left rack LED off | 53.93 | 33.81 |

Hiding the right rack failed to help. Suppressing chandelier 5,2
alone moved the second delay to 3.517 s. These controls isolate
the surfaces associated with each delay. They do not establish
a GPU compiler cost. All geometry and lights remain active in play.

On covered draw 12, let the existing two chandeliers reach the
relay and left rack from the ordinary player camera. Await the end
of that draw to restore distance fading, independent of rotation
holds and subsequent title steps. Only FieldBelfry supplies these
two paths. No extra frame, light, material swatch or camera move
is required. The previous covered turn on draw 11 remains intact.

| Run after lever integration | Covered draw 12 | First handoff | First window | Second window |
| --- | ---: | ---: | ---: | ---: |
| Original fading, brakeGather | 221.44 | 77.96 | 53.28 | 50.46 |
| Isolated one-draw test, brakeReach | 262.83 | 78.05 | 38.87 | 38.43 |
| Integrated, brakeWarmA | 261.37 | 73.85 | 37.80 | 35.26 |
| Integrated, brakeWarmB | 263.76 | 74.88 | 40.11 | 33.92 |

All times are desktop milliseconds on Apple M2, Godot 4.7.2
Compatibility. The covered column is host time from pre-draw to
post-draw. The other columns are post-draw intervals. The extra
40–42 ms on the covered draw is deliberate. Across all 15 measured
title intervals, total wall time was 5,713.78 ms in the control and
5,784.54 / 5,740.17 ms in the two integrated runs. The first handoff
still exceeds two frame periods. The result applies to these two
windows and leaves the longer run and physical device checks open.
