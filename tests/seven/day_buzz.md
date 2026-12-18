# One vibration request on the first draw

In Belfry and Foundry a cut can land in physics, followed by a loss of armour and a nearby relay in the same update. A deferred call ran between the cut and the loss. It selected the medium contact and started the 100 ms gate. The stronger loss never reached the device request. With no target, the very same incoming loss selected the heavy pulse.

The [field controller](../../game/induction/field_controls.gd) now starts a zero-duration idle timer on the first eligible request. The timer resolves after ordinary process callbacks and before the draw. Further requests during the update can still win on priority and then amplitude. A suppressed request never schedules a retry. The 100 ms gate starts at selection. It does not hold the first contact for 100 ms. Input, damage, voice, the two attack clocks and the existing camera response are unchanged.

A second problem arose on interruption. The controller cleared its pending request, but the previous touch owner remained valid. A subsequent hit during focus loss could still select a pulse. Resetting the controls now suspends vibration until a fresh press inside the play area. An old drag, release, focus restoration or new chapter alone cannot do that. A normal lift still permits a hit from the action just committed.

## Observer

The [moving cut observer](day_buzz.gd) inherits the [two-thumb path and real contact](day_crush.md). The fixture stages the two incoming events in the process update on the same presentation as contact. It records the time, physics tick, process count, draw count, gate, amplitude, source gains and dry and spatial voice state. The first post-draw must already contain the winning request. The desktop host has no mobile motor call. The gate gives the time of selection by subtracting 100 ms from its deadline.

The [interruption observer](day_palm.gd) holds the left stick and taps the primary button with the blade selected. Six stationary recipients report their hits independently. The test then submits feedback requests directly during a turn, interrupts before dispatch and submits another request on both sides of the return. It exercises the pause menu and delivers application focus, window focus and application pause notifications to the actual touch control. These are callbacks in a running window. The fixture also changes the safe insets mid-drag, turns vibration off and back on before dispatch, loads the other chapter and checks immediate reuse and rate limiting. It opens the gate explicitly at the beginning of each isolated case.

## Reproduction

Prepare and import as in the [README](../../README.md). Use the [isolated launcher](day_wake.md#repeat) twice. For `check_field_buzz`, substitute `res://tests/seven/day_buzz.gd` and `DAY_SWEEP_RESULT`. For `check_field_palm`, use `res://tests/seven/day_palm.gd` and `DAY_PALM_RESULT`. Keep English, seed 54, 844 × 390, a fresh HOME per run and one renderer. Expect a clean log, the correct result marker with positive checks and zero failures, and a passing `result.json`.

```bash
check_field_buzz bellCut low 1 30 --fixed-fps mode=plate order=first hz=30 images=off
check_field_buzz millCut medium 2 60 --fixed-fps mode=plate order=last hz=60 images=off
check_field_palm bellHands low 1 30 --fixed-fps
```

Use [the chapter and order abbreviations](day_crush.md#replay). Suffix `N` means `images=off`. Match the fixed step in each pair. Physics stays at 60 ticks per second. The silent variations add `mute=SFX` or `mute=Master` and the vibration-off variation adds `disabled`. The flash and camera switches are independent of those flags.

## Findings

Local evidence is under `tmp/seven/day24/`. The initial five `buzzSeed` traces record the old behaviour at `dfe5eaaa`. The explicit negative control `buzzFailBLPF30N` failed three of 161 checks. The gate was already spent when process callbacks began, the contact had left the queue and the wrong request had won. A minimal timing probe in `buzzClock` used four physics steps per update and observed the idle timer after the ordinary deferred work in both desktop and headless mode. Only rendered cases below count for presentation.

| Case | Original request | Current selection |
| --- | --- | --- |
| Belfry low, 30 Hz, plate, loss first | 32 ms at 0.61 | 66 ms at 1.00 |
| Belfry low, 30 Hz, plate, loss last | 32 ms at 0.61 | 66 ms at 1.00 |
| Belfry low, 30 Hz, miss, loss first | 66 ms at 1.00 | 66 ms at 1.00 |
| Foundry low, 15 Hz, plate, loss last | 32 ms at 0.61 | 66 ms at 1.00 |
| Foundry medium, 60 Hz, plate, loss last | 32 ms at 0.61 | 66 ms at 1.00 |

In `palmBefore`, with the timer in place, the six-target cut already gave a single medium request. Ten of 47 checks still failed. The background requests were accepted after all three loss notifications, the control was ready too early on return and across a chapter change, and a flipped inset left feedback active. The pause menu itself blocked the request while open. `palmAfter` passed all 47 checks on the same low Belfry path with the same contact and request at update 241.

The corresponding `buzzFinal` runs matched the first contact, inputs, yaw, pose, damage, initial flash parameters and camera response. Both Foundry cases and the Belfry miss matched every motion entry. On both plated Belfry runs, a real-time [effect hold](../../effects/explosion/explosion_fx.gd) released one update later at draw 14 in the fixed simulation. The subsequent plume age, displayed age and final halo differed. This comparison supports the dispatch change and does not establish identical late plume timing.

## Cross-checks

At `3720dbc9`, 13 fixed-step cuts passed 2,184 checks. In the four matched plate cases, the new selection came 3–4 ms after the contact callback in host time. The post-draw observation followed at 7–10 ms from contact. Both were in the original update. The old selection had been made in the same millisecond as the contact. These times include engine work on this Mac and exclude hardware latency.

| Local traces | Checks | Result |
| --- | ---: | --- |
| `buzzFinal` rows above plus `BLSF30N`, `BLPA30N` and `BLMA30N` | 1,364 | A soft kill also yielded to the loss. An isolated plate kept its 32 ms request. An isolated miss made none. |
| `buzzMasterBLPF30N` and `buzzSfxFMPL60N` | 420 | No fracture or scan voice started. Each control still selected 66 ms. |
| `buzzDisabledFLPF15N` | 135 | The two incoming cues still started and the vibration gate stayed clear. |
| `buzzQuietBHPL30RQN` | 153 | High Belfry, reversed swing, no flash, no camera displacement, vibration off and Master muted. No pulse was selected. |
| `buzzZeroFLML15QN` | 112 | Low Foundry miss with no camera displacement or flash. The incoming damage still selected 66 ms. |

The local wind started and ended by the hit test on all paths. Each confirmed plate selected the positional metal voice once at −14.5 dB. It returned the borrowed stream to its original −8.5 dB and unit pitch. A miss and a soft target made no metal request. The metal source may run under a muted parent bus. A source request alone does not establish audibility. With sound enabled, either incoming order reduced the beacon to −17 dB and the leading body voice to −9 dB on the first draw while the separate fracture voice started. No sound asset or mixer setting needed a production change.

All five interruption runs passed 47 checks each. Each produced one 32 ms request for six hits and zero during interruption, on stale input, or on chapter return. A fresh touch in the other chapter admitted the 14 ms request. A further request in the next 100 ms was dropped without replay.

| Name | Entry and quality | Clock | Contact and dispatch update |
| --- | --- | --- | ---: |
| `palmAfter` | Belfry low | Fixed 30 | 241 |
| `palmMill` | Foundry low | Fixed 15 | 226 |
| `palmBell60` | Belfry medium | Fixed 60 | 275 |
| `palmRealB` | Belfry low | Capped 30 | 241 |
| `palmRealF` | Foundry medium | Capped 60 | 277 |

Use `--max-fps` for a capped clock. All results here are Godot 4.7.2 Compatibility on an Apple M2 running macOS with injected touch events and Dummy audio. The capped cases use real elapsed time. There is no measurement of a phone motor, speaker or operating system suspension.

The six existing two-chapter checks also passed. [Grip and preferences](spanwatch_grip.gd) contributed 272 checks, [packet splitting and owner handoff](../induction/field_phone.gd) 72 and [interrupted preview and selection](day_suspend.gd) 160. Local prefixes are `buzzGrip`, `buzzPhone` and `buzzResume`. B is low Belfry and F is medium Foundry. These use fixed 60 Hz except for the low 30 Hz interruption test.

## Capped overlap

Four extra runs used the same cut script with `--max-fps` and the matching `hz` argument. The plated Belfry run at a 30 FPS cap put the loss first. The plated Foundry run at a 60 FPS cap put it last. In `buzzClockB` the contact arrived on update 284, selection followed 6 ms later and post-draw followed 16 ms from contact. In `buzzClockF` these were update 431, 5 ms and 14 ms. Both selected 66 ms at 1.00 and turned 12.716° with 0.60° peak camera displacement. `buzzAirB` and `buzzAirF` repeated the same two paths with a miss. They kept the same turn and incoming response. All four passed 860 checks.

The plated impact hold leaves the initial plume age at zero for four presented samples in Belfry and seven in Foundry. On a miss the first displayed age was 18 and 17 ms respectively. In medium Foundry, eight draws after contact, the paired lamp still read 0.135 energy with the plate and 0.004 on the empty sweep. The same comparison on low had no lamp. This is an observation of the [authored hold](cinder_overlap.md) in live play. It does not establish the brightness of the opening or prove a visible obstruction. A comparison of the actual pixels should preserve the contact hold and separate the response of the light from movement of the particles.

The existing [bearing](../induction/field_bearing.gd) and [portrait and checkpoint](../induction/field_touch.gd) checks passed 46 and 90 checks in `buzzBearing` and `buzzLife`. These ran in low Belfry at fixed 60 Hz. Together the 30 final runs passed 3,919 checks. Their names and counts are in `tmp/seven/day24/buzz-pass-list.json`. The early measurements and negative controls are retained separately.
