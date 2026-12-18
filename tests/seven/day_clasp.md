# The last shot and the next touch

Keep a slight left strafe through the last shot. When an enemy staggers nearby, keep the right thumb down and turn. **Lift and tap Execute** means the old press cannot accept this offer. A fresh tap interrupts the automatic refill. While the action owns the arms, the unavailable buttons lose their colour. At contact they recover, the empty magazine refills once, and the left thumb can still move. A cancelled tap never confirms the action.

## Three faults on the same path

The [observer](day_clasp.gd) uses a live chapter with mission progression paused, a localised HUD and injected screen touches. It places the targets and sets starting inventory in the fixture. The game owns movement, eligibility, damage, acceptance, camera, accounting, sound and feedback. No successful action is injected. The opening cut has either a real recipient, no recipient or no input. A second creature appears after the last shot, 1.9 metres ahead. The right finger moves 14 canvas units during the offer. The left finger remains down across a normal execution. After a pause or focus loss, the test explicitly puts the left finger back.

Before the changes, the four negative controls failed 14 checks in total. The earlier `claspFail` drafts collided with a parent method name and never produced valid results. The corrected traces live under `tmp/seven/day24/`. Use the prefixes `claspBefore` for revision `62b57ad4` and `claspAfter` for `2121c7f4`.

| Suffix | Chapter and fixed presentation | Previous action | Wrong action or reload draws before → after | Finisher request before → after | Empty events in two seconds before → after |
| --- | --- | --- | ---: | ---: | ---: |
| B | Belfry low 30 Hz | Hit | 2 → 0 | 0 → 1 | 8 → 1 |
| M | Belfry low 30 Hz | Miss | 2 → 0 | 1 → 1 | 8 → 1 |
| F | Foundry medium 60 Hz | Hit | 4 → 0 | 0 → 1 | 8 → 1 |
| N | Foundry medium 60 Hz | No cut | 4 → 0 | 1 → 1 | 8 → 1 |

The four repeats passed 124 checks. Comparing the common records in each pair found the same physics ticks, draw indices, stick ownership, movement, yaw, magazine, reserve, reload, lock, press state and prompts.

- A preceding sweep left its first-contact flag set. Finishers have their own start and hit but no new swing event. The [field controller](../../game/induction/field_controls.gd) now clears the flag for each new finisher. Only a confirmed hit can request the existing 32 ms response. The [100 ms gate and interruption rules](day_buzz.md) still apply.
- The pad sampled before the action settled. A press could still show Execute and reload progress on the first committed draw. The start, cancellation and completion of the refill now refresh the face on the transition. In the test, the first refill never credited anything. The second left 24 loaded and 24 in reserve.
- The [empty response](../../game/player/weapon_system.gd) repeated every 16 physics ticks during a continuous hold with no supply. A held empty input now signals once without restarting the cooldown. A separate press after the two-second hold signalled on tick 120 instead of tick 128. On the capped clock the audio observer counts cue notifications. A fixed-step run can advance faster than the mixer's 60 ms cue limit. The gameplay signal and that notification are recorded separately.

## When the action owns the hands

The first correction still presented an amber low-ammunition button and bright action controls through the lock. The next change follows the player's existing execution state for both entry and exit, including abandonment. It keeps the current finger positions, hit areas and pause control. Reload shows its idle state. Primary, melee, dash, scope and the next item use their existing muted appearance. Relay and interaction retain their independent conditions.

`claspBrightB/F` and `claspSetB/F` use the same two hit paths. Each pair has the same event schedule, inventory, movement and five capture indices. The controller receives the execution state change just after the start event, before the draw. A start-event listener can therefore see the earlier label within that update. Presented frames determine the result.

| Chapter | Held | Lifted | Accepted | Contact | Refilled | Draws showing ready controls during lock | Warm Reload pixels on acceptance |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Belfry | 258 | 261 | 263 | 287 | 344 | 24 → 0 | 470 → 0 |
| Foundry | 311 | 318 | 322 | 370 | 485 | 48 → 0 | 444 → 0 |

In `accepted.png`, count pixels in a radius of 31 around (607, 189) with red above 180 and red minus blue above 55. The old orange rim is gone. Visual review of both chapters confirmed that the cyan reload progress and regular primary return at contact. Timing and final camera yaw match, but the independently rendered images also differ away from the buttons. These counts describe the control area only. Captures include file writes, so they are excluded from latency measurements.

## Interruption and recovery

A menu pause at a 15 Hz fixed step exposed a measurement error in `claspSlowB`. The fourth physics tick after resume can run before the first HUD update. Reading the label at that tick still returned the old held instruction. The observer now checks the very first visible draw after cancellation, then permits the new press. It does not wait for the label to become correct. The recorded `claspSlowReturn/offered.png` shows **Tap Execute** on draw 235 with the reload active. The corresponding Foundry focus case offered again on draw 237. No extra delay was added to play.

Seventeen positive runs passed 686 checks. The observer counted 588 presented draws inside the committed action and zero mismatches between the greyed buttons and the actual player lock. This set includes the matched image runs and four repeats with the stronger first-return check. Earlier runs have no `offer_draw` field. The initial failed probe is excluded.

| Suffix after `clasp` | Settings and route |
| --- | --- |
| SetB, SetF, WatchB, WatchF | Hit in Belfry low at 30 and Foundry medium at 60. Images at five transitions. Watch includes the first-return check. |
| NoHit, NoCut | Same two profiles. Miss in Belfry and no cut in Foundry. |
| Flip, SlowMill | Low Foundry at 15. Focus loss before simulation and a stale drag and lift. SlowMill checks the first draw on return. |
| PauseB, SlowReturn | Low Belfry at 30 and 15. Actual menu pause before simulation. SlowReturn also captures the first offer after resume. |
| ReuseF, FastB | Medium Foundry at 60 and medium Belfry at 120. The first reuses the same finger for a completed tap followed by a cancellation in one tick. The second sends a focus notification. |
| NoMotor, SuspendF, QuietF | High Belfry miss at 60 with vibration off and medium Foundry hit at 30. Both pause mid-finish. Low Foundry at 30 repeats the normal hit with vibration off. |
| TurnB, TurnF | Capped Belfry low at 30 with focus loss and Foundry medium at 60 with index reuse. These run on elapsed time without image writes. |

In the two capped runs, selection followed the finish signal by 5 and 3 ms respectively, on the same presented update as the hit. Each accepted the original shot, one finisher, one credited refill and no extra shot on the old release. Vibration-disabled probes left the request gate untouched.

The supply extension begins with both counters at zero. After a two-second hold, release and tap again in the same tick. A subsequent hold stays down while the fixture adds three units through the ordinary reserve method. The refill must start, transfer exactly three units and permit three shots. Emptying this new supply may produce one more empty response. Across these steps, all 17 runs gave four gameplay requests. The two capped processes also reported four matching cue notifications. The fixed runs reported three or four because their wall clocks can be faster.

## Reproduction

Use the prepared project and [isolated launcher](day_wake.md#repeat). Name the function `check_field_clasp`, select `res://tests/seven/day_clasp.gd` and require `DAY_CLASP_RESULT` with a positive check count, no failures and a clean log. Use a new HOME for every invocation. Run a single visible client with English, seed 54, the saved quality matching the test, 844 × 390, the default 60 physics ticks and Dummy audio. Each case writes `result.json`.

```bash
check_field_clasp bellHands low 1 30 --fixed-fps prior=hit supply images
check_field_clasp millHands medium 2 60 --fixed-fps prior=hit supply images
check_field_clasp slowResume low 1 15 --fixed-fps prior=hit stop=pause supply images
check_field_clasp liveB low 1 30 --max-fps prior=hit stop=focus supply
check_field_clasp liveF medium 2 60 --max-fps prior=hit stop=recycle supply
```

Other values of `prior` are `miss` and `none`. The default cancellation sends a cancelled touch. Use `stop=suspend` to pause inside the finisher. Add `disabled` to turn off vibration. Omit `images` for the uncaptured runs. The initial comparisons omit `supply` and predate the locked-appearance assertions.

These are desktop measurements on an Apple M2, Godot 4.7.2 Compatibility. The tests observe the message, controls, display frames, request gate, signals and game counts. They cannot establish physical touchscreen latency, motor strength, speaker clarity or mobile OS suspension behaviour.

## Cross-checks

The dimming change and its observers are in `1a9891b1`. The [interruption test](../induction/field_interrupt.gd) checks the five action buttons both during the lock and after each exit. It exercises an elite finish through resume, restart, a menu and chapter change, disposal on the first frame and an interrupted first-person lunge. It passed 119 checks starting in each chapter. The other rendered results were 94 for touch edges, 78 for the HUD and 50 for action handling. The separate classic inventory test passed 20 headless checks.

After fixing a test method name collision, the native preparation, import, 1,452 scripts and all nine client dependency checks passed. The positive gate logs use the prefix `tmp/seven/day24/claspVerify`. The first failed compile is recorded under `claspGate`. No package or player profile was updated.

The plate overlap test passed 164 checks in Belfry at 30 Hz. The vibration and chapter change test passed 47 starting in Foundry at 60 Hz. Two [touch packet replays](../induction/field_phone.gd) at 60 Hz passed 36 each for turn distance, fine adjustments, motion, cancellation, handoff, scoped input and interruptions. Together with the 17 direct runs, the 10 cross-checks bring the positive set to 27 runs with 1,449 assertions. The list in `tmp/seven/day24/clasp-pass-list.json` requires success in both the JSON and the named result line and rejects warnings, errors and leaks. These totals exclude all proposal, baseline, diagnostic and failed runs.
