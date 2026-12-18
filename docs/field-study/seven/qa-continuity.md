# Seven · Dialogue and checkpoint continuity

**14 December 2026 · Review 19**
At the foundry, the first closed valve determines both the next route and Seven's answer. Returning from a recording must leave the same line, physical equipment and destination in place. The next deliberate tap should have exactly one effect.

## What the two routes need to show

| First valve | Expected exchange | At the end of the exchange | After the second valve |
| --- | --- | --- | --- |
| High | 21 · `vent`, `down` | The steam has stopped. Seven can cross the lower floor to the pump room. | 23 · `cool`, `stairs`, `welcome` |
| Low | 22 · `steel`, `above` | The maintenance ramp has finished rising. Seven can climb to the upper valve. | 23 · `cool`, `stairs`, `welcome` |

The spoken sequences are in [Last Train Story](../../../game/induction/last_train_story.gd). A whole-scene skip can return control before the machinery finishes travelling. The journal should then describe the pending movement. The [journal fixture](../../../tests/seven/quest_route.gd) covers that case. Advancing line by line uses a different path. It moves the director's clock to the next line and keeps the actual ramp and door in the scene.

## Three reproduced interruptions

- Hold the playback mode button on the first call, switch focus, then use a second finger to open the transcript. The old contact blocked the second finger. Its late release switched to manual play. Resizing and closing the transcript from the keyboard while a finger was down also left stale contacts.
- Press advance at 2.87 seconds into `call`, keep the finger down as automatic play reaches `flood`, then release at 3.62 seconds. The previous version jumped to `promise` at 7.70 seconds. The new line must discard the pending advance.
- Open the transcript during the first valve exchange. The director's clock stopped while the machine audio, steam and coolant nodes could keep processing. [Field Foundry](../../../game/greyline/foundry/field_foundry.gd) now listens for dialogue holds as well as portrait interruptions.

The [isolated radio fixture](../../../tests/seven/continuity.gd) uses the production [RadioStrip](../../../game/seven/dialogue/radio_strip.gd) with only its required sibling controls. Seven of 17 assertions failed before the change. All 17 passed after it and again with the updated voices. The event and signal logs are in `tmp/seven/continuity/` under `radio-original.log`, `radio-fixed.log` and `radio-voices.log`.

## Matching the regulator to the route

The earlier regulator and its escaping steam followed the names of Seven's next destinations. That lit the wrong glass after either first valve. The [regulator](../../../game/seven/furnace/pressure_walk.gd) and [exhaust](../../../effects/seven_exhaust/furnace_air.gd) now read the same `flow_at()` values for time, high return and low return. The exterior opening `dark` starts at −4.8 seconds and reaches zero as `heat` starts. The flywheel, needle and escaping steam share that clock.

During the final half-second of Seven's replies the route check reads both live `Pipes/*/Flow` nodes. It checks the glass and the two leaks against those nodes and checks steam and ramp state separately. The following frames show the outcomes.

| Frame | Regulator | Foundry |
| --- | --- | --- |
| `down_returns.png` | High glass blue, low amber. Only the low pipe vents. | Floor steam is off. The ramp stays folded. |
| `above_returns.png` | Low glass blue, high amber. Only the high pipe vents. | The ramp is up. Floor steam is still active. |
| `welcome_returns.png` in both runs | Both glasses blue. Both leaks have stopped. | The floor is clear, the ramp is up and the service door is open. |

## Staged recovery

[Continuity route](../../../tests/seven/continuity_route.gd) starts directly in the foundry. It holds a finger across the automatic opening cut, selects manual mode, skips the rest of the opening, then advances the branch and cooling exchanges one line at a time. It opens the transcript twice, replays an earlier line and checks the same caption on return. Each replay freezes the mission and dialogue clocks, machine processing and mover positions.

The fixture places an invulnerable player at the test stations, walks the connecting passage or ramp, and forces one death after each valve. The existing checkpoint fixture uses the real recovery button with mouse events. The dialogue buttons receive simulated viewport touches. First recovery must retain only `dark`, `heat` and the actual two-line branch. Second recovery adds the three cooling lines. The skipped opening lines and opposite branch stay out of the transcript. Entering the exit must start `returning` before allowing a single victory.

The two rendered routes used an Apple M2 with Godot 4.7.2 Compatibility, isolated profiles, encounter seed 54, default quality, a fixed 30 fps clock and the Dummy audio driver. The driver allows checking playback state. Listening tests are separate. Both routes started on `d6b92771`. Each `details.json` records the command, result, Git revisions and blob IDs. The eleven sampled files stayed identical across all six rendered checks below, including the bilingual story `559300b5`, director `20734f42`, radio `5a9cc272`, foundry `45a7caba`, regulator `0404424c` and exhaust `b6ead42b`.

| Local directory in `tmp/seven/continuity/` | Viewport | Checks | Observed after replay |
| --- | --- | --- | --- |
| `returnA_continuity_route_high_low_zh` | 844 × 390, Chinese | 111 passed | The driver reports the hissing has stopped. Seven faces the floor vents. |
| `returnA_continuity_route_low_high_en` | 896 × 414, English | 112 passed | The driver asks about the crash. Seven faces the moving ramp. |

In both `stairs_review.png` captures, page two starts with Seven's answer for the chosen branch. In both `stairs_resume.png` captures, the child speaks about the stairs while Seven watches the lit door open. The speaker, line and manual mode button remain legible in all four resumed frames. Each run exited successfully with matching JSON and result markers, two recoveries through `V2Checkpoint` and one final victory.

The other four runs used a fixed 60 fps clock. Both effects checks compared five samples for each of six exterior lines, including the new opening.

| Local directory in `tmp/seven/continuity/` | Viewport | Checks | Evidence |
| --- | --- | --- | --- |
| `returnA_furnace_check_high_low_zh` | 844 × 390, Chinese | 138 passed | 30 paired samples, at most five extra draw calls |
| `returnA_exhaust_check_high_low_zh` | 844 × 390, Chinese | 247 passed | 30 paired samples, at most three extra draw calls |
| `returnA_calls_high_low_zh` | 844 × 390, Chinese | 52 passed | Opening, manual advance, transcript and clean view |
| `returnA_field_rail_story_low_high_en` | 896 × 414, English | 554 passed | In `20_dark_48.png` Seven listens beside the regulator on the exterior walkway. |

The updated Mandarin catalogue matched all 32 authored lines. Comparing the 32 WAV durations in each language with the scheduled starts and manual hold times gave the smallest margins on `call`, 86 ms in Mandarin and 119 ms in English. This calculation cannot establish audible timing under load.

## Full run with the input corrections

The rendered `sevenContinuitySkip` run in `tmp/answer/through/` used an isolated legacy fixture, English, 844 × 390, medium quality, simulated touch and a fixed 30 fps clock. It passed 165 checks across seeding, continuous play and cold restart. All 17 skips registered. The two chapters ran in order, with scene 22 after the low valve. Two taps at chapter transfer produced one load. The legacy foundry was accessible before and after the story, and nine snapshots including the settings file hash matched across the restart. This run used the working tree based on `b8fa660a` before the later bilingual recordings and regulator changes.

## Earlier continuous play

The following local recordings predate the interrupted-touch fixes. The saved scene sequence, result markers, checkpoint order and profile snapshots agree with each run's summary. The route pilots supply movement and action intent. Menu interaction uses simulated touch.

| Run in `tmp/answer/through/` | Base | Conditions | Observed |
| --- | --- | --- | --- |
| `sevenLiveA` | `a213b2ff` | 844 × 390, Chinese, fresh profile, watch, high first | 154 checks, 6 identical profile snapshots |
| `sevenFast` | `3b8a0cab` | 1280 × 720, Chinese, fresh profile, fixed-step movie, watch, high first | 154 checks, 6 identical profile snapshots |
| `sevenLiveB` | `5154d2e6` | 896 × 414, English, legacy profile, skip, low first, replay | 171 checks, 9 identical profile snapshots |

Both uninterrupted watch runs recorded all 13 belfry orders, then 20, 21, 23 and 24. Each included 30 spoken lines, with 13 from Seven, 12 from Xu Lan and five from the child. The 30 English subtitle speaker labels in the `sevenFast` sidecar follow that order. The Chinese subtitles in the earlier `tmp/seven/qa/pilot_field_rail_story_844x390_zh60` result matched that revision of the catalogue for all 32 lines across both branches. The shortest authored margin between the original speech file ending and manual hold was 51 ms on `route`. This calculation uses file durations and scheduled starts. Audible timing under load needs a separate recording.

In the 844 × 390 stills under `tmp/answer/sevenC9`, the child counts Seven as the forty-eighth traveller in `12_correction_48.jpg`. Seven listens from the right side of the frame in `20_dark_48.jpg`. The view into the coach in this earlier cut resembles the actual boarding in `24_ticket_48.jpg`, which can make Seven look aboard before the last exchange. In `24_home_48.jpg` the empty window seat beside Seven is visible.

## Repeat the handoff

Use the prepared project and absolute `GODOT_BIN` from the [project guide](../../../README.md). Reserve a single foreground renderer for the six scene checks. A headless full-scene run here reported MultiMesh or dummy material errors even when its assertions succeeded. Only the isolated radio test uses headless mode for acceptance.

```sh
mkdir -p tmp/seven/continuity
run_continuity_test() {
    CHECK_OUT="$(mktemp -d "$PWD/tmp/seven/continuity/run.XXXXXX")" || return 1
    export CHECK_OUT
    printf '%s\n' "$CHECK_OUT"
    mkdir "$CHECK_OUT/home" || return 1
    HOME="$CHECK_OUT/home" "$GODOT_BIN" --path . --audio-driver Dummy "$@" \
        > "$CHECK_OUT/run.log" 2>&1 || return 1
    if grep -Eq 'ERROR:|CHECK FAILED|leaked at exit' "$CHECK_OUT/run.log"
    then
        return 1
    fi
    grep -E '^(SEVEN_CONTINUITY(_ROUTE)?|SEVEN_CALLS|FURNACE_RENDER|EXHAUST_RENDER|FIELD_RAIL_STORY)_RESULT checks=[0-9]+ failures=0$' "$CHECK_OUT/run.log"
}

run_continuity_test --headless --fixed-fps 60 --script res://tests/seven/continuity.gd
run_continuity_test --disable-vsync --resolution 844x390 --fixed-fps 30 \
    --script res://tests/seven/continuity_route.gd -- --language=zh order=high_low --v2-seed=54
run_continuity_test --disable-vsync --resolution 896x414 --fixed-fps 30 \
    --script res://tests/seven/continuity_route.gd -- --language=en order=low_high --v2-seed=54
for fixture in furnace_check exhaust_check calls
do
    run_continuity_test --disable-vsync --resolution 844x390 --fixed-fps 60 \
        --script "res://tests/seven/$fixture.gd" -- --language=zh order=high_low --v2-seed=54
done
run_continuity_test --disable-vsync --resolution 896x414 --fixed-fps 60 \
    --script res://tests/induction/field_rail_story.gd -- --language=en order=low_high --v2-seed=54
```

Verify the marker against `result.json` and inspect `*_returns.png` plus both `*_review.png` and `*_resume.png` pairs in each route directory. These source checks do not measure real-time frame rate, handset reach, browser behaviour, exported packs or hosted deployment.
