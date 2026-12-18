# Seven · production and acceptance handoff

The player can listen to Seven, look back through the conversation or skip straight to the next task. Each path should leave the same equipment, objective, camera and touch controls ready to use. At the furnace the player chooses which valve to close first. The journal should still describe the route after a checkpoint restore.

**Review date** 14 December 2026. The [direction](01-direction.md) sets the shot and interaction goals. The [previous handoff](../greyline/06-production.md) at `51729f36` is the baseline. The review below covers `51729f36..2cd775dd` and the corresponding local evidence. The earlier release's package tests apply to that release alone.

## Who hands off what

The middle column keeps the [original division of work](../handoff.md) so that a change of subject does not obscure who owns the next check. The lead connects the scenes. Each specialist hands over a bounded change and a fixture. The final three reviews use a single candidate. **Pending** means the stated evidence is still due.

Paths in the last column start in `tmp/seven/` unless specified. They are local working files. A check count is the number of assertions in one successful run. Multiple samples, resolutions and reruns overlap. The figures come from script markers and saved results at different stages of integration.

| Slot and owner | Previous responsibility | Seven deliverable and revision | Local evidence and open work |
| --- | --- | --- | --- |
| 01 · Lead | Direction and integration | Three distant views, live staging, radio history, skip, seated actor and interactive report portrait. See [Orders](../../../game/induction/Orders.tscn), `83e9fe19`, `2302eb99`, `65b3e1fe`. | `qa/framesA.jsonl` and `qa/burstA.jsonl` cover both chapters. `qa/turnFinal.jsonl` covers the radio. `qa/retake.jsonl` covers the report. |
| 02 · seven_dispatch | Cross-team acceptance | Checked commit ownership, test arguments, result markers, selected frames and video metadata. | This record collates existing runs. Final build identity and the three independent reviews are pending. |
| 03 · seventh_armor | Character performance | Helmet, breastplate, skinned collar and enamel wear on the existing rig. `414be056`, `c09dd233`, `16bff9ee`. | [Lightbox](../../../tests/seven/helm_proof.gd) with `motions`, 74 checks in `helm/accepted`. |
| 04 · seventh_limbs | Creature art and fittings | Shoulder number, forearms, leg pivots and an articulated left glove on six lines. `a213b2ff`, `2df828be`. | [Fitting procedure](../../../tests/seven/harness.md). `harness/proofFinal` passed 146 checks. `harness/denseA` passed 2,165 and a separate crossing test over 966 poses. Props and movement between samples remain outside that test. |
| 05 · seventh_motion | Scene art and staging | Voice-timed head, shoulders, weight shifts and arm poses for 40 takes. `1e2351d7`, `8b1b5814`, `6c1ceb74`. | [Acting tracks](../../../tests/seven/acting_tracks.gd) passed 561 checks in `motion/final.log`, including paused and out-of-order samples. |
| 06 · seven_quay | Maintenance walk | Riveted walk and bridge signal for night and dawn. `6c5c1a03`, `b7828412`. | [Eight cameras](../../../tests/seven/quay_check.gd) without the actor, 76 checks per size in `quay/test_844x390` and `quay/test_1280x720`. |
| 07 · seven_heat | Foundry layout | Regulator, gauge, handwheel and moving return pipes. `5154d2e6`, `27e26414`. | [Five shots](../../../tests/seven/furnace_check.gd) with and without equipment, 115 checks in `furnace/desktop`. |
| 08 · seven_quest | Missions and routing | The objective opens the journal through pause. Both routes retain the current valve, moving deck and door state. `de61b761`, `55a3cae9`. | [Journal](../../../tests/seven/quest_check.gd) passed 135 checks each in `quest/checked_zh` and `quest/checked_en`. [Staged recovery](../../../tests/seven/quest_route.gd) passed 116 in `quest/low_zh` and 106 in `quest/high_en`. This fixture places the player at stations and forces a death. |
| 09 · seven_guide | Balance and teaching | The lesson strip tracks the real button and responds to a confirmed action. `81944df6`, `dcdbe635`. | [Touch lessons](../../../tests/seven/lesson.md) passed 283 checks in `lesson/belfry_zh`, 282 each in `lesson/first_en` and `lesson/tablet_en`, and 81 in `lesson/foundry_zh`. |
| 10 · seven_3c | Camera and input | Short corrections, overlapping fingers and manual aim priority. `36f407c1`, `60cdfd10`. | [Touch comparison](../../../tests/seven/feel.md). The baseline missed five of 16 checks. `feel/belfry_zoom` and `feel/final_feel_check` passed 21 each. |
| 11 · seven_weather | Contact effects | Rain, spray and morning dust follow the shot clock. `31ff69b9`, `751df8cb`. | [Nine cuts](../../../tests/seven/weather_check.gd) passed 163 checks each in `weather/native.log` and `weather/mobile.log`. Both ran on desktop. |
| 12 · seven_exhaust | Enemy warnings | Directional furnace venting follows the two returns. `19353fe3`, `772da3ea`. | [Furnace air](../../../tests/seven/exhaust_check.gd) passed 206 checks each in `exhaust/narrow` and `exhaust/wide`. |
| 13 · seven_signal | Environmental effects | Paired brass shutters open on the chest clock during dialogue. `0a09614d`, `72ee2f37`. | [Clock detail](../../../tests/seven/signal_check.gd) passed 137 checks each in `signal/phone` and `signal/desk`. |
| 14 · seven_foley | Event sound | Glove, cushion and clock cues pause and resume with the scene. `37223b17`, `0709bcbd`. | [Cue timing](../../../tests/seven/foley_check.gd) passed 105 checks for 11 events. [Replay and interruption](../../../tests/seven/foley_orders.gd) passed 13 in `foley/proof`. Real-time mix repeat pending. |
| 15 · seven_exposure | Colour and exposure | Reused the key and rim lamps for six close-ups. `e5d0e81e`, `5bb31ed5`, `7f573b80`. | [Matched lighting](../../../tests/seven/grade_check.gd) passed 163 checks each in `grade/integrated`, `grade/low`, `grade/wide` and `grade/narrow`, including the low-tier bypass. |
| 16 · seven_contact | Screen feedback | Baked local occlusion from the collar, shoulder and chest. `f105329f`, `2cd775dd`. | The [six paired shots](../../../tests/seven/contact_check.gd) passed 72 checks in `contact/live.log` using the working tree's scene wiring. No extra draws in those frames. The revised fixture includes the same shader at zero strength as a control. |
| 17 · seven_focus | Quality scaling | Route changes briefly light the journal tab. A pause clears the cue. `67145c9b`, `fb626c5c`. | [Focus](../../../tests/seven/focus_check.gd) passed 60 checks in `focus/high_final`. The earlier low-first run in `focus/low` passed 59. A matching final low-first marker is pending. |
| 18 · seven_morning | Music | Chapter-specific closing variations and release on retry, next chapter and menu. `45761b64`, `863f7577`. | `morning/score.log` covers two cues. The [live handoff](../../../tests/seven/morning_check.gd) passed 59 checks in `morning/live.log`. It stages the victories. |
| 19 · Pending | Continuous play and legacy progress | Walk both valve orders from the menu with normal controls, watch and skip, restart and compare saves. | Pending on the integrated revision. Keep checkpoint placement separate from ordinary travel. |
| 20 · Pending | Browser and touch | Run the delivered Web ZIP, inspect both languages, multi-touch, interruption, rotation, journal and replay. | Pending. Record the actual in-game language separately from the launcher language. |
| 21 · Pending | Independent package, graphics and timing | Start isolated native and Web client packs, inspect the live actor and compare archive hashes. | Pending. Attach the build revision, archive and pack hashes, timing conditions and any errors. |

## Findings for the next review

- **Actor visibility.** [Coverage](../../../tests/seven/coverage.gd) samples 15%, 48% and 81% of each of 40 takes plus six hand gestures. Each of seven runs in `framesA` and `burstA` passed 437 checks. The smallest changed area in all seven was the bridge instruction at 15%. The 896 × 414 English run measured 4.78% against a 3.2% threshold. In the 844 × 390 Chinese image `06_order_06_15.jpg`, Seven stands to the right of the instructions. Hiding the actor for a second draw measures changed pixels. A reader still needs to judge the silhouette, pose and captions together.
- **Replay and results.** [Radio](../../../tests/seven/calls.gd) passed 52 checks per language, including rotating during replay. The first 390 × 844 [report](../../../tests/seven/arrival.gd) check failed twice because it required horizontal separation in a stacked layout. The corrected check measures vertical clearance in portrait. All 12 saved portrait PNGs matched the earlier images byte for byte. The retake passed 46 checks each at 390 × 844, 640 × 360, 740 × 360, 844 × 390 and 1024 × 768.
- **Text.** The journal and lesson samples in `quest/fonts` and `lesson` each passed 83 localization checks and the layout test. The two glyph checks recorded zero missing characters in 1,823 and 6,187 checks respectively. Repeat on the final catalogue and inspect both languages in the exported client.
- **Entry.** The first real-time `qa/pilot_field_entry_844x390_zh0` failed six of 12 checks. An isolated low-tier retest at 844 × 390 with a 30 fps cap passed 32 checks in `tmp/answer/sevenColdA.log`. From the ready menu, the first full actor appeared after 5.35 s and control returned after 7.23 s with a scripted skip. See `tmp/oath/entry/sevenColdA/result.json`. This single Apple M2, Godot 4.7.2 Compatibility sample excludes process launch.
- **Uninterrupted entry remains open.** The separate opening test in `qa/startA.jsonl` ended after 105 seconds without a result marker. Test both chapters through the complete dialogue and return to play.
- **Endurance remains open.** The 18-run attempt at `tmp/answer/sevenLong/run.log` stopped after run seven during overlapping capture. The game recorded seven wins. Only 1,206 of 3,393 updates presented a frame on the seventh run, below the 90% requirement. Discard its timings. Repeat with one foreground renderer and no capture or source changes.
- **Score timing remains open.** The three-exchange diagnostic used orders 0, 7 and 24. One warm run passed, but the repeat in `foley/repeat/mix.json` measured maximum score-to-scene drift of 1,574.8 ms for `red_signal` and 782.0 ms for `last_seat`. The [analyser](../../../tools/field/grey_score_mix.py) requires less than 250 ms. The engine's cue checks alone cannot clear this finding. Repeat in isolation with the full ten-exchange fixture.

## Reproduce the checks

Run from the project root after [preparation and import](../../../README.md), including `bash tools/install_webrtc_native.sh` before import. Use an absolute `GODOT_BIN`, a fresh profile per invocation and one visible window at a time. These are replay instructions assembled from the fixtures. The handoff review did not launch Godot. Inspect the saved log for resource, script and shader errors, require the named success marker and compare its count with `result.json` when available.

```sh
mkdir -p tmp/seven
run_seven_review() {
    script="$1"
    marker="$2"
    size="$3"
    language="$4"
    clock_flag="$5"
    rate="$6"
    shift 6
    CHECK_OUT="$(mktemp -d "$PWD/tmp/seven/review.XXXXXX")" || return 1
    export CHECK_OUT
    printf '%s\n' "$CHECK_OUT"
    mkdir "$CHECK_OUT/home" || return 1
    HOME="$CHECK_OUT/home" "$GODOT_BIN" --path . --audio-driver Dummy \
        --disable-vsync --resolution "$size" "$clock_flag" "$rate" \
        --script "res://tests/$script.gd" -- "--language=$language" "$@" \
        >"$CHECK_OUT/game.log" 2>&1 || return 1
    if grep -Eq 'ERROR:|CHECK FAILED|leaked at exit' "$CHECK_OUT/game.log"
    then
        return 1
    fi
    grep -E "^${marker} checks=[0-9]+ failures=0([[:space:]]|$)" "$CHECK_OUT/game.log"
}

run_seven_review seven/coverage SEVEN_COVERAGE_RESULT 844x390 zh --fixed-fps 60 all_frames
run_seven_review seven/calls SEVEN_CALLS_RESULT 1280x720 en --fixed-fps 60
run_seven_review seven/arrival SEVEN_ARRIVAL_RESULT 390x844 zh --fixed-fps 30
run_seven_review seven/quest_route SEVEN_QUEST_ROUTE_RESULT 844x390 zh --fixed-fps 60 order=low_high
run_seven_review seven/quest_route SEVEN_QUEST_ROUTE_RESULT 844x390 en --fixed-fps 60 order=high_low
```

Fixed steps are useful for pose, text and input checks. Keep entry, endurance and live audio on real clocks. The entry and endurance fixtures put their results in `tmp/oath/entry/<tag>` and `tmp/oath/endurance/<tag>`. The audio analysis needs the Python dependencies in the [score notes](../greyline/score.md).

```sh
take="seven_$(date +%Y%m%d_%H%M%S)"
run_seven_review induction/field_entry FIELD_ENTRY_RESULT 844x390 zh --max-fps 30 tag="$take" tier=low
run_seven_review induction/field_endurance FIELD_ENDURANCE_RESULT 844x390 zh --max-fps 30 \
    tag="$take" attempts=18 seed=7311 --v2-seed=54
run_seven_review induction/field_score_mix FIELD_SCORE_MIX_RESULT 844x390 zh --max-fps 30 film_audio=on \
    && python3 tools/field/grey_score_mix.py "$CHECK_OUT"
```

For the last three slots, use unique tags, the actual ZIP and the matching release directory. The [through run](../../../tools/field/greyline_through.py), [browser ride](../../../tests/induction/field_greyline_web.md) and [pack check](../../../tests/induction/field_greyline_pack.md) cover different paths. The last command uses the local Seven edition switch in [the resource list](../../../tools/field/greyline_contents.py). Repeat each route with the other cut policy. Inspect the new controls and rendered costume directly where older assertions only check the scene transition.

```sh
take="seven_$(date +%Y%m%d_%H%M%S)"
python3 tools/field/greyline_through.py "$GODOT_BIN" "${take}_fresh" --order high_low --cuts watch
python3 tools/field/greyline_through.py "$GODOT_BIN" "${take}_legacy" --profile legacy --order low_high --cuts skip
python3 tests/induction/field_greyline_web.py "$WEB_ARCHIVE" --mode extended --tag "${take}_web"
GREYLINE_EDITION=seven python3 tools/field/greyline_pack_check.py "${take}_packs" \
    --godot "$GODOT_BIN" --release "$RELEASE" --client both --artifacts export
```

**Viewing copies.** The two local files `export/灰线七号-本周实机.mp4` and `export/灰线七号-本周实机-轻量版.mp4` contain six chapters over 57.90 seconds, H.264 at 30 fps and stereo AAC at 48 kHz. The main copy is 1280 × 720 and the smaller copy is 960 × 540. These edits predate the last lamp and journal changes. They document staging and timing. Physical handset performance, reach, audible balance, recognition by players and hosted delivery remain unverified.
