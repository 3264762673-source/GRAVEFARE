# A second press at the far wall

The 844 × 390 field replay starts with a burst, then makes three short presses. The first short press produced a long interval in round two at 30 and 60 Hz. The camera aimed at the same actor on both passes. The fourth action landed on armour in the first round and on the station wall in the next. Only the wall required the distant stone dust.

## Separating the timings

The replay records `retap` immediately before its first short press. An independent listener in `steady.gd` observes each surface event, records the camera distance, physics tick and display sample in `displays.jsonl`, and marks the first one as `surface`. These markers can coincide. A round can also have no wall impact. The new coverage checks distinguish those cases and still read older traces. The 300 ms windows in `measured.json` include the round number and first surface distance when available. The viewport CPU counter can arrive several samples late. Its offset is independent of the draw interval.

Use an imported checkout, the project engine from the README and a fresh tag. This Bash example uses the automatic startup quality on this Mac. The paired measurements below also pin the saved tier through an isolated profile.

```bash
PYTHONPATH=. python3 tests/seven/day_coverage.py
python3 tools/field/seven_steady.py "$GODOT_BIN" repeatTap --fps 60 --tier medium --rounds 3
```

To reproduce the saved-low control, run `compare_saved_quality low medium full` from the [saved quality comparison](day_turn.md#reopening-with-a-saved-quality-setting). For low at 30 Hz set the cap in that function to 30 and use `low low full`. Match the same round in `rounds.jsonl` and `displays.jsonl`. Use `gaps[markers["retap"]]` for the single interval and `surface_samples[0]` for the actual first wall contact if present. Compare the full round as well. The Mac profiles are disposable. Driver caches may be shared.

## Diagnosis

All local names below are under `tmp/seven/day24` unless specified. The saved-low to medium pair `tier.fH7lCs` and `retap.FYARKf` moved only the three short presses and releases six ticks later. The second-round peak moved from index 64 to 70. Both cases had 11 actions, 9 armoured contacts and 5 blade contacts per round. The visibility log `retapVisible/visible.txt` shows the different response at tick 65. The new `rBaseNew` trace places the first wall at tick 81, 11.24 m in round one and tick 65, 32.46 m in round two.

Temporary controls each changed a presentation layer. The table gives the interval for the second round's first short press in ms at 60 Hz. All effects remain in gameplay.

| Trial | Control | Interval |
| --- | --- | ---: |
| `rBaseNew` | Normal | 33.00 |
| `rHoles` | Hide surface marks | 32.69 |
| `rShell` | Hide ejected shells | 31.20 |
| `rDust` | Hide flash, sparks and dust | 19.70 |
| `rAdd` | Hide flash and sparks | 38.45 |
| `rMix` | Hide dust only | 18.53 |
| `rReal` | Extra covered draw with a copy of the live dust emitter | 18.42 |
| `rLife` | Increase the existing test particle's lifetime for the dust draw | 17.12 |

The trial `rRange` culled distant dust at 26 m and reduced the interval to 18.76 ms. That approach loses part of the distant contact. The study kept the full visual instead. Duplicating the original sample nearer the lamp, farther away or in the covered room left the peak in place. Four particles and a looping emitter also failed to solve it. The working change needs only one particle in the existing view.

## Keeping the material available

The hidden camera already sees the flash on covered draw 11 and the dust on draw 13. The same one-shot particle serves both draws. A slow title tick could exhaust its original 90 ms lifetime before the second sample reached the renderer. Matching the 700 ms lifetime of the live dust keeps it active at that draw. The existing post-draw callback hides it immediately, stops emission and releases the material override. The live duration, event timing, spark and dust counts, range and strength are unchanged. The covered pass still uses one emitter, one particle and sixteen title draws in Belfry.

To stress this in either chapter, use the [edge route check](edge.md#replay) with `--fixed-fps 60` and user arguments `chapter=1 tier=medium slow_cover timing`. It accelerates only the offscreen test emitter eightfold, restoring its original speed before play. The former setup failed the active dust check in `tmp/seven/edge/proofHitchBefore` despite all five sample nodes having appeared under the shutter. The revised check also requires emission to end and the temporary material to clear.

## Matched timings

Apple M2, macOS 26.5.2, Godot 4.7.2 Compatibility, seed 54. Each pair used two real-time rounds per process, without capture. Every run passed 45 checks and drew every measured update. The external observer also recorded the sixteen shutter samples in `covered.json`. Each of the twelve rounds retained 11 discharges, 9 armoured contacts and 5 blade contacts. All six second rounds hit the wall at 32.458 m on tick 65.

| Saved → live and cap | Wall interval | Peak viewport CPU reading within ten samples | Draw 13 behind title | Two rounds P95 | Two rounds max |
| --- | ---: | ---: | ---: | ---: | ---: |
| Low → low 30 | 66.47 → 34.55 | 34.05 → 5.63 | 299.28 → 315.07 | 36.47 → 36.18 | 66.47 → 47.24 |
| Low → medium 60 | 33.00 → 20.07 | 23.55 → 5.97 | 303.75 → 325.44 | 21.07 → 20.51 | 33.00 → 24.43 |
| High → high 60 | 34.56 → 21.18 | 23.51 → 5.03 | 316.30 → 315.81 | 18.03 → 20.95 | 34.56 → 25.14 |

All values are milliseconds before → after. The folders in row order are `rBaseLow` / `rLifeLow`, `rBaseNew` / `rLifeNew`, and `rBaseHigh` / `rLifeHigh`. For low the marked contact moved from sample 31 to 32. Use the actual marker. High P95 worsened in this pair, and medium and high first equipment changes reached 22.86 and 25.10 ms versus 18.01 and 21.30 ms. These short runs establish a smaller contact stall in all three pairs. They do not settle sustained pacing, phone performance, or the rare delay seen in the earlier packaged client. The full title duration and pressure on the host can vary between processes.

## Presentation and timing regressions

The revised hidden sample passed the accelerated test at 60 Hz in both Belfry medium and Foundry high (`proofHitchAfter` and `proofSlowMill`, 212 checks each). The normal Foundry low route at fixed 30 Hz passed 204 checks in `proofFoundry`. The saved `warm` arrays show one active flash sample and one active dust sample under full cover, outside the player camera. All three routes still recorded zero contacts on a miss and one on a hit with trail peaks of 0.27 and 0.56. There was no lingering lamp or live sample at handoff.

The independent `proofPixels` pass in Belfry medium at fixed 60 Hz passed 47 checks. It found zero qualifying changed pixels inside the protected central circle for all six paired comparisons. The two core patches had 759 and 1320 changed pixels near their respective sockets. `proofClock` passed 1,007 headless timing checks at 60 Hz, without rendering. These runs live in `tmp/seven/edge`.

## Standard driver after integration

Three additional three-round runs of `tools/field/seven_steady.py` used revision `c45661f4` with the Mac automatic startup setting and selected the listed tier after entry. Each passed 62 checks, recorded 33 discharges, six sweeps, three pulses and three breaks. All eight pressure readings were nominal. The viewport CPU counter was available and the GPU counter was unavailable.

| Directory in `tmp/seven/steady` | Cap and tier | Draws / updates | P50 | P95 | P99 | Max | Round two wall peak |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `reTapLow` | 30 low | 897 / 897 | 33.365 | 35.637 | 39.112 | 44.404 | 33.26 |
| `reTapMid` | 60 medium | 1794 / 1794 | 16.644 | 18.106 | 20.644 | 41.269 | 18.18 |
| `reTapHigh` | 60 high | 1794 / 1794 | 16.673 | 19.489 | 20.364 | 29.971 | 19.59 |

The wall column is the maximum over three draws from the recorded surface event, in ms. The largest low interval coincided with the first fracture and pulse. On medium, sample 506 in round two fell two samples after the final melee press. On high, the longest interval was at the initial sweep in round three. A single high interval needs reproduction before it can be attributed to a particular effect.
