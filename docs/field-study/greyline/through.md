# Two chapters in one client

[The driver](../../../tests/induction/field_through.gd) starts the actual main scene. It touches the first station, completes the encounter, taps the first report's next button twice at the same coordinates, finishes the foundry and returns to the main menu. The current game handles every transition. A new process then opens the same test profile.

The [launcher](../../../tools/field/greyline_through.py) gives each case a new local HOME. The legacy case writes a synthetic version 1 profile there before startup. Its two best times, three unlocked missions, training flag, armour and acknowledgement tier, music level, field of view and sensitivities are all deliberate sentinels. The test never reads a real account or copies an existing user's settings. It compares decoded fields and the file digest during play and after restart.

## Reproduction

Prepare and import the project using [the project guide](../../../README.md). Set `GODOT_BIN` to the native editor executable. Run the cases sequentially, with an unused tag each time. The default resolution is 844 × 390, with the native display driver, Dummy audio mixer and a 30 fps cap.

```sh
python3 tools/field/greyline_through.py "$GODOT_BIN" stationHigh
python3 tools/field/greyline_through.py "$GODOT_BIN" stationLow --profile legacy --replay
python3 tools/field/greyline_through.py "$GODOT_BIN" stationMouse --profile legacy --pointer mouse --size 1280x720
```

| Case | Inputs and coverage |
| --- | --- |
| stationHigh | Fresh Chinese profile. Watch the complete story and take the high valve first. Verify the steam passage, both checkpoints, final report, return and restart. |
| stationLow | Seeded English profile. Visit the original campaign foundry before and after the story. Skip films through their controls, use the low valve first and cross the service deck. Replay the second chapter from the final report, skip its opening and pause to return. |
| stationMouse | Optional desktop variant. Click the menu and film buttons, use Escape for pause. Keep the same in-game pilot decisions. |

`--order low_high --cuts watch` records the other complete dialogue branch. `--movie --no-shots` requests Movie Maker at a fixed frame rate, with holds on the menu and reports and stereo audio. It needs extra disk space for `play/run.avi`. The movie clock cannot establish real frame pacing. The `--headless` switch is only a logic diagnostic. The launcher rejects engine errors on all paths.

## Evidence and limits

Read `tmp/answer/through/<tag>/summary.json`, the per-phase `args.json`, `run.log` and `result.json`, and the PNG files in `play/`. The timeline gives physics tick, rendered frame and process-relative wall time for chapter arrivals, reports, taps, cuts and detected dialogue starts. The station and foundry statistics come from gameplay. A complete branch activates 30 distinct lines, including either the steam pair or the deck pair. A cue observation checks stream identity and caption presence. It cannot prove audible clarity or translation accuracy.

The launcher requires the engine marker, matching assertion totals, clean logs, both event identifiers, unchanged settings and the expected encounter seeds. Look for `GREYLINE_THROUGH_RESULT` with `mode=rendered failures=0`. A stand-alone Godot process returning zero is insufficient. Compare the recorded start and end revision before attributing a run to a frozen candidate.

* A1 covers settings and campaign isolation. The release owner verifies the old package checksums separately. The launcher never records an artificial campaign win.
* A2 covers route identity, a repeated next tap, disposal of the first level, input return, focus and report actions. The second report has no third chapter. [The epilogue check](../../../tests/induction/field_epilogue.gd) exercises the other first-report buttons with synthetic scores.
* A3 covers bridge linkage, dial state, relay, final contact and both checkpoint signals. The station pilot borrows the existing first chapter's synchronous navigation and combat decisions. The same running client supplies every physics tick and every player.
* A4 follows objective targets after the initial valve choice and checks the alternative crossing, defenders and final gate. [The forced checkpoint test](../../../tests/induction/field_foundry_checkpoint.gd) separately covers interruption and recovery.

Movement and combat use scripted player intent. No invulnerability override, teleport, direct hit, manual checkpoint activation or synthetic completion is used to cross either chapter. Touch events in the default cases are simulated at the viewport. No physical phone, hosted service or exported package is exercised by this source test.

## Audio regression

The early full-audio low-valve run reached the report but exposed mixed voice types during budget saturation. The launcher rejected nine paired errors in `tmp/answer/through/old01/play/run.log`. The [short audio fixture](../../../tests/induction/field_through_audio.gd) fills four flat, four spatial and one interface voice, probes lower- and higher-priority requests and confirms that stopping the old cue leaves the new owner playing. Use a separate temporary HOME and a Dummy mixer. Check for engine errors even if the requested slot was finally returned.

```sh
mkdir -p tmp/answer/through || exit 1
case_dir="$(mktemp -d "$PWD/tmp/answer/through/voices-XXXXXXXX")" || exit 1
mkdir "$case_dir/home" || exit 1
HOME="$case_dir/home" CHECK_OUT="$case_dir" "$GODOT_BIN" --path . --headless \
    --audio-driver Dummy --quit-after 90 --script res://tests/induction/field_through_audio.gd \
    >"$case_dir/run.log" 2>&1 || exit 1
if grep -E 'ERROR:|CHECK FAILED:|leaked at exit' "$case_dir/run.log"; then exit 1; fi
grep -E '^FIELD_THROUGH_AUDIO_RESULT checks=[0-9]+ failures=0$' "$case_dir/run.log"
```

## First rendered integration

All three cases used the native Mac editor runtime on Apple M2 with the Compatibility renderer, Jolt and Dummy audio. The first two used virtual touch at 844 × 390, capped at 30 fps. The third used pointer events at 1280 × 720 with a 60 fps cap. The movement pilot reads the game and submits intent. These runs establish automatic traversal and menu routing, not human difficulty, mobile hardware performance or hosted acceptance.

| Local evidence under `tmp/answer/through` | Path | Checks | Profile comparisons | Elapsed including restart |
| --- | --- | ---: | ---: | ---: |
| stationHigh | Fresh Chinese, full story, high valve first | 154 | 6 | 282.70 s |
| stationLow | Existing synthetic save, English, skip, low valve first, retry | 171 | 9 | 160.93 s |
| stationMouse | Existing synthetic save, English, mouse, low valve first | 165 | 9 | 163.46 s |

The first player passed through all thirteen first-chapter beats and four second-chapter beats. The two routes were 20, 21, 23, 24 and 20, 22, 23, 24 respectively. All three returned from the last stop, preserved their profile across restart, and finished with no error output and no player deaths. The first stage cleared 44 opponents each time. StationHigh ran on `9791d991`. The next two ran on `b9a4dedc` before the new explosion pool was enabled. Retest the completed candidate.

A saturated trio of audio pools exposed a separate engine diagnostic. The old `Array.has` query could test a spatial player against a non-spatial pool, even though the script's own 33 assertions all passed. The director now searches the appropriate priority queue only. The same test produced zero errors instead of 14, and the original library check verified 1,133 assertions, including the three intentionally sustained loops. Only clean engine output plus the explicit marker and successful process termination count.
