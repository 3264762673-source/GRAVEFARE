# The first pulse after a quality change

Starting Belfry on a saved low setting and raising quality after the title caused the first cloud to stop the turn for about 130 ms on the test Mac. It happened again in new processes. [The first comparisons](day_turn.md#reopening-with-a-saved-quality-setting) separated the cloud from the lamp. The earlier 380 ms gap in the shipped build has yet to be reproduced.

## Which surface to prepare

The hidden 320 × 180 view already draws the chapter's active sheet on the sixth title draw. A medium or high start also samples the thin version on draw eight. A low start used to miss the other direction entirely. The new pass pairs the depth-aware material with the medium mesh when the existing BloaterCoreGlow scene enters on draw fourteen. This also covers the high shader. There is no additional title frame or viewport.

The sample uses the first slot's material while that slot is inactive, with open sector distances so the shader sees a visible fold. The proof mesh stays below the level and is hidden and restored after the draw. It cannot start a pulse or spend a charge. With the first slot busy or pulses disabled, this extra draw is skipped. Disable `GreyBlast.prepare_quality_raise` to skip the extra draw on low. A port with unusable scene depth can disable `soft_intersections` to exclude the depth-aware material on all tiers, including this hidden pass.

## Matched runs

Apple M2, macOS 26.5.2, Godot 4.7.2 Compatibility, 844 × 390, seed 54. Each row used a fresh profile, a new process and two real-clock turns without capture. The four comparisons start on saved low, switch to medium after entry and cap at 60 Hz. All times are displayed-frame intervals in ms. Each pulse column takes the maximum of the first three draws from the scan marker. The change column covers the first draw after applying the tier directly. The title columns are individual draws behind an opaque cover.

| Run in `tmp/seven/day24` | Title 8 | Title 14 | Change | First pulse | Repeat |
| --- | ---: | ---: | ---: | ---: | ---: |
| `cloudOld` original | 163.85 | 23.51 | 139.22 | 129.88 | 18.54 |
| `cloudTwin` trial on draw 8 | 286.35 | 24.43 | 134.31 | 17.63 | 16.21 |
| `cloudLate` trial on draw 14 | 158.13 | 143.37 | 135.98 | 16.14 | 17.27 |
| `cloudReal` retained on draw 14 | 156.57 | 141.64 | 140.53 | 16.95 | 17.67 |

The lighter title draw absorbed about 118 ms of extra work in this pair. A player who stays on low also pays that startup cost. Timing the whole loading sequence needs a larger sample. The first redraw after changing settings remains expensive. The pulse result alone does not establish overall frame pacing.

| Run | Saved → live | Cap | First pulse | Repeat |
| --- | --- | ---: | ---: | ---: |
| `cloudLL` | low → low | 30 | 48.85 | 36.17 |
| `cloudMM` | medium → medium | 60 | 17.54 | 16.51 |
| `cloudRiseHigh` | low → high | 60 | 18.53 | 17.18 |
| `cloudFallLow` | high → low | 30 | 32.73 | 36.62 |

The original and five production runs passed 44 checks each. The two trials passed 45 each with one additional check for a spare slot. All eight recorded a draw for every update. The temporary driver also logged `launch.json` and `change.json`. All sixteen title draws were fully covered in each case. The low-to-low peak includes a simultaneous armour break. The worst interval across its two full rounds reached 60.32 ms. There is no GPU timer on this driver and no handset measurement.

## Reproduction

Start from an imported checkout. Use the [saved-quality shell function](day_turn.md#reopening-with-a-saved-quality-setting) with `compare_saved_quality low medium full` for a normal two-round check. Read each pair of matching lines in `rounds.jsonl` and `displays.jsonl`. The first three draws are `gaps[i:i + 3]` for `i = markers["pulse"]`. Check the coverage ratio in every round.

For a rendered check of the material order, reuse [render_pulse_check](spanwatch_pulse.md#reproduction) in Bash. Each call runs both chapters. Use a new tag for each repetition.

```bash
render_pulse_check default30 seven/cinder_chapters 30
render_pulse_check storedHigh seven/cinder_chapters 60 entry_tier=high
render_pulse_check storedLow seven/cinder_chapters 60 entry_tier=low
render_pulse_check noDepthHigh seven/cinder_chapters 60 entry_tier=high dry
render_pulse_check noDepthLow seven/cinder_chapters 30 entry_tier=low dry
render_pulse_check optOut seven/cinder_chapters 60 entry_tier=low skip_raise
```

The fixed clock checks the opaque shutter, hidden camera frustum, mesh pairing, restoration, material, first pose and chapter handoff. Use a real clock to measure frame intervals. The next check uses the actual pause selector signal, reads its persisted value in a fresh Mac profile and sends synthetic touch input through the live control. It changes tiers twice with a plume suspended and checks obstruction distances, age, recharge time and the count on resuming. A second touch after recharge verifies the repeat. It does not test physical input latency or the native dropdown hit area.

```bash
function run_pause_change() (
    set -e
    chapter="$1"
    initial="$2"
    target="$3"
    cap="$4"
    mkdir -p "$PWD/tmp/seven/day24"
    CHECK_OUT=$(mktemp -d "$PWD/tmp/seven/day24/menu.XXXXXX")
    export CHECK_OUT
    export HOME="$CHECK_OUT/home"
    profile="$HOME/Library/Application Support/Godot/app_userdata/脑腐清除计划 BRAINROT.EXE"
    mkdir -p "$profile"
    printf '[meta]\nversion=1\n\n[graphics]\nquality="%s"\n' "$initial" > "$profile/brainrot_settings.cfg"
    echo "$CHECK_OUT"
    "$GODOT_BIN" --path . --resolution 844x390 --disable-vsync --audio-driver Dummy \
        --max-fps "$cap" --quit-after 3700 --script res://tests/seven/day_quality.gd \
        -- --language=en --v2-seed=54 chapter="$chapter" initial="$initial" target="$target" \
        > "$CHECK_OUT/run.log" 2>&1
    grep -E '^DAY_QUALITY_RESULT checks=[1-9][0-9]* failures=0' "$CHECK_OUT/run.log"
    ! grep -E 'ERROR:|WARNING:|leaked at exit' "$CHECK_OUT/run.log"
)
for chapter in 1 2
do
    run_pause_change "$chapter" low medium 60
    run_pause_change "$chapter" low high 60
    run_pause_change "$chapter" medium low 30
done
```

## The pause menu and the two chapters

Each row starts a fresh real-clock process. The first two numeric columns separate synchronous selector handling and the entire interval to the first draw with the page still open. The next two show only the single interval containing each scan, in ms. These differ from the three-draw maxima above.

| Folder | Chapter | Saved → live | Cap | Handler | Redraw | Scan | Repeat |
| --- | --- | --- | ---: | ---: | ---: | ---: | ---: |
| `qMenuA` | Belfry | low → medium | 60 | 2.99 | 121.38 | 14.89 | 15.41 |
| `qMenuB` | Foundry | low → medium | 60 | 2.97 | 135.76 | 17.07 | 15.21 |
| `qRiseHighA` | Belfry | low → high | 60 | 2.66 | 122.33 | 16.46 | 23.07 |
| `qRiseHighB` | Foundry | low → high | 60 | 3.03 | 131.41 | 22.01 | 23.26 |
| `qLowerA` | Belfry | medium → low | 30 | 10.17 | 47.64 | 33.62 | 35.07 |
| `qLowerB` | Foundry | medium → low | 30 | 6.07 | 44.72 | 33.48 | 41.62 |

All six runs passed 39 checks each. Three switches per run include a round trip while paused on the first displayed pulse. Each second selection of medium or high in that process took less than 25 ms to redraw. Read the full six-draw arrays at `data.switches` in each `result.json`.

The five diagnostic runs in `tmp/seven/day24` also passed 39 checks each. An external listener in `quality_control.gd` held selected presentation changes back on medium. In Belfry, hiding just `GlassHall/Lightwell` reduced the first redraw to 29.91 and 34.28 ms (`qControlWell` and `qControlWellB`). Holding decoration and display batches on low gave 23.62 ms (`qControlGrade`). Holding MSAA and resolution scale on low left a 342.86 ms outlier (`qControlAA`). In Foundry, hiding just `SteamVeil/Cinders` gave 25.96 ms (`qControlCinders`). Both scenes retain their effects. The cost of preparing those two extra materials for a player who stays on low needs to be weighed against the less frequent pause delay.

## Release rehearsal

To run the two real-time low-to-medium checks as external scripts, use the optional quality case below. The runner creates a private home inside each case and seeds an empty settings file before the main scene enters. It rejects headless mode. The final driver additionally checks the ordered samples visible in the covered title pass. The runner records both the scan intervals and the individual menu changes in `report.json`. Use a new output tag for each run.

```bash
python3 tools/field/greyline_pack_check.py qualitySource --source --lang en --cases quality
python3 tools/field/greyline_pack_check.py qualityRelease --release "$RELEASE" --lang en --cases quality
```

The second command uses the desktop renderer to open each client data pack. Verify the Web player in a browser separately.

The source rehearsal in `tmp/answer/packQA/qualityFresh` passed 41 checks per chapter with simulated audio enabled. Both reports have the thin sheet followed by the depth-aware sheet. Redraws took 131.80 and 124.43 ms. First scans took 16.96 and 18.32 ms. The manual Bash function above also passed 40 checks on Foundry at 30 Hz with medium → low, recording the opposite order and two scan intervals of 32.28 and 35.48 ms in `tmp/seven/day24/menu.IBnTWn`. The two new export checks remain pending.

The plain steady driver confirmed the original saved-low comparison without title logging. `tmp/seven/day24/tier.fH7lCs` passed 42 checks, with 597 intervals in each round and full coverage. The first three-draw maximum fell from 129.74 to 18.01 ms against `tier.vl5xCe`. The second changed from 17.27 to 16.72 ms.

The six rendered chapter checks under `tmp/seven/cinder` each covered both chapters. `gateCloud30`, `gateCloudLow` and `gateCloudHigh` passed 106 checks each. `gateCloudDry`, `gateCloudLowDry` and `gateCloudOff` each expected just the thin sample and passed 98 checks. Before the change `cloudGateBefore` failed both low-start sample-order checks. The fixed clock first-pose ages were 18 ms at 30 Hz and 16.67 ms at 60 Hz. In both `gateCloudLow/chapter1_roll.png` and `chapter2_roll.png` the orange folds are separate and the contact ring remains visible on the floor. The live tiers in these two images are low and medium respectively.
