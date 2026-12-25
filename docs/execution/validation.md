# GRAVEFARE • editorial review log

## 26 December · trial and replay

Only one external take was submitted. [First-shot inspection](CG-TRANSIT/inspection/first-shot.md) documents the S02, S04 and S05 motion rejection by both the director and the independent reviewer. Keep that file out of builds. The accepted 12-shot storyboard remains the visual brief for local 3D work. No dependent paid jobs or paid retries.

The optional terminal replay is local to a Grey Line fifth-chapter win. [Rendered tests and hashes](CG-TRANSIT/replay/result.md) record 538 passing checks in three fully rendered test windows plus one missing-film case. Test source and selected UI screenshots were independently inspected. The desktop terminal image is the approved implementation reference for consistency tests. Two different target devices or UI states must not be treated as identical pixels. There is no separate concept painting for this button. The [desktop comparison](CG-TRANSIT/replay/review-desktop.json) and [narrow touch comparison](CG-TRANSIT/replay/review-phone.json) both passed three main-agent region reviews with zero blocking, unmatched or failed regions. Compared areas include the full report, complete action row and portrait guidance. [Desktop](CG-TRANSIT/replay/return-zh.png) and [narrow](CG-TRANSIT/replay/return-phone.png) both show the replay rail lamps lit on returning to the report. Separate manual checks of the hint, captions and B09 timing used the full frame. The intended difference in aspect (1280×720 vs 844×390) raised the tool's aspect warning on the cross-resolution comparison. The additional same-aspect 1280×720 comparison passed without it.

The second local return capture ran as 20261226-015159-report-focus-zh-c0f2 with TRANSIT_REPLAY_RESULT checks=169 failures=0. This extra run flagged changes during automatic imports in its disposable copy, including sidecars on interim comparison PNGs. All 10 replay code, scene, UID and catalog paths used there matched main. This is supplemental evidence. The candidate checks in the replay record had stable inputs. Reproduce from tests/seven/transit_replay.gd in a private profile, original resolution, language zh. The region definitions are in [desktop](../art/terminal-return.regions.json) and [touch](../art/terminal-zh.regions.json). Source images and reports were checked by SHA-256, and the detached check directory and all its processes are gone. The older UiKit lint warning, incomplete extension API data and Dummy audio-clock limitation remain on record.

[Scope A to E](../plan.md) · [Assets](assets-ledger.md) · [Original acceptance matrix](../handoff/cg-1223/03-acceptance.md)

Current focus is the presentation layer and return of control in existing GameWave scenes. The current manual supersedes older edits. It requires a separate audition and mute check. Preserve original creator edits and saves. Technical control tests, playback evidence, creative approval and store access are distinct.

### METRICS integration review

The lead checked all 17 documented source hashes, ran the nine report unit tests and reopened the two isolated test logs. The real-time service has no role in those tests. The rendered markers were 215 cold and 204 reused checks, all passed. Aggregation of both test launches gave 17 accepted requests, 15 playable starts, two automatic test deaths, two checkpoint continuations, four wins and two confirmed next starts. The two missing starts were denied. Aggregate quality counted no bad lines, duplicates, conflicts, gaps or open starts. The SDK admitted five local events, refused three on its test quota, and 32 were limited by the game. There was no uplink. The independent reviewer found and reproduced denominator errors with contradictory inputs. Pairing, order, cause and chapter tests now protect those cases. A local no-host digest cannot estimate production retention or purchases. Verify the next-controller handoff again with the new cover. See [report guide](CG-TRANSIT/analytics/review.md) and [implementation evidence](CG-TRANSIT/analytics/result.md).

### V03 and client size baseline

Both rendered [V03 rehearsal paths](CG-TRANSIT/verification/valves-before.json) passed at 1280×720 using the real-time clock. Low then high passed 181 checks. High then low passed 175. Both resumed from two forced deaths via the actual checkpoint button. The live radio and pause were sampled at the mixer. The low route emitted lift, deck, quench and door in order. The high route emitted vent, quench and door. The previous low-first failure did not reproduce. These scripted placements do not establish a clean player run, a real purchase or an audible hardware test. Repeat the paths after integrated changes. The owned valve-baseline-01 copy and processes have been removed.

[Existing paid PCKs](CG-TRANSIT/verification/before.json) contain 379,490,116 bytes on Web and 325,431,064 bytes on Mac before this work. Desktop PCK exceeds the 250 MiB warning. The estimated Web transfer of 282,153,639 bytes exceeds the 30 MiB online delivery threshold. Both exceed the 60 MB online first-play target before adding the new media. Duplicate savings are only 31,471 bytes each, including licenses which must be retained. The largest classes are textures, meshes and scenes, audio, and fonts. Authoring and full local test copies remain distinct from approval to ship online. The 38,197,344 byte game replay alone compresses to 37,911,451 bytes at gzip level 6, beyond both individual deferred-pack caps (32 MiB raw and 8 MiB compressed). The original stereo timeline must remain continuous.

## Baseline evidence • 2026-12-23

Source 6849d8f7 with local Mercer changes. Validation method game-validation 0.55.9 from local-default, 2569118c1e2e4520a423da3d972bc090, SHA-256 5a97bfaca2e40c1bf697ec8c9508dc6983a9fe6dcad2df34c967729a6a065b9f, query by capability only, persisted true, GATEWAY_NOT_CONFIGURED. Test Godot 4.7.2 editor_host, Compatibility, Apple M2, windowed isolated tests, editor preview initially stopped.

| Check | Actual observation | Scope and recovery |
| --- | --- | --- |
| A · source list | [Strict checks](CG-1223/v001/source-check.txt) before edits had zero reference drift. | Use `python3 -B docs/handoff/cg-1223/shots/validate.py --root . --strict` against the original sources. Record changed paths against the original hashes in revised builds. |
| A · timeline | [Assembly](CG-1223/v001/assembly.csv) tracks 64 unique cue starts. Events 0 and 53 contain 1914 and 501 frames. Separate the 2 valve orders and 2 shunting routes. | All shot times retain the source clock. A continuation never restarts a cue. |
| A · QC tool | [14 controls](CG-1223/v001/qc-controls.json) returned expected outcomes, including deliberately broken cases. | Full FFmpeg 7.1 (imageio-ffmpeg 0.6.0) and Studio ffprobe. Controls are separate from footage. |
| Baseline · compile | Stable rerun 20261223-145322-scripts-5f8a, 1824 scripts and no errors. Earlier 20261223-145242-scripts-a5e5 flagged changes. | `engine-cli check scripts` in the creator's main project. The Git-only forks lack updated local valve tests. |
| B1 · missing acting | [Original frame 1610](CG-1223/GRAVEFARE/SC00/P15/v001/review/compare/pre_CG_1610.png) has rain, beach, fallen unit and a weapon. No gloved response is visible. | Original 2560×1440 production set, run 20261223-145103-cg-reel-v001-21fb. Owner CG-KNOCK must verify the replacement at the same frame and in motion. |
| D · local rehearsal | F06L 20261223-145406-cg-f06l-a-7e6a and F06H 20261223-145506-cg-f06h-a-5396 recorded one impact at 0.1333 s and a return to zero. The runner reported concurrent project changes. | Provisional observation only. Rerun against stable inputs. Scripted, invulnerable test stations with local denied and then approved policy responses, no payment. |

## Follow-up checks on frozen sources

The provisional results above remain an account of the first run. Later, repeatable captures supersede them for judgement. The [review matrix](CG-1223/v001/05-shot-review.csv) separates the ten review questions for each sample. [Issues](CG-1223/v001/04-defects.csv) track failed passes, retakes and open questions.

- [Two taps](CG-1223/GRAVEFARE/SC00/P15/v001/qc/signoff.md) and the [rail reply](CG-1223/GRAVEFARE/SC05/E11/v001/qc/signoff.md) have separate three-view, engine, source-image and audio evidence. Camera and choreography still require human approval.
- [F06L](CG-1223/GRAVEFARE/SC02/F06L/v001/qc/signoff.md) and [F06H](CG-1223/GRAVEFARE/SC02/F06H/v001/qc/signoff.md) are native, fixed-rate, local station tests. Each exposes 81 clean consecutive 60 Hz samples, yielding 41 actual 30 Hz draws with no duplicated tail. No granted route is presented as footage.
- [Gate records](CG-1223/v001/03-gate-tests.csv) distinguish actual observed controls and local scripted return values. These results on the authoring branch do not transfer a release decision to a different game identity.
- [South Bank](CG-SHORE/result.md) retained the finite port skyline, night exposure and moon direction. The combined branch independently passed the surface and glow checks using the production scene. The intentionally local night lighting has no sun node.

## Coverage limits

No human sign-off, native device review, sandbox purchase, public release or previously approved packaged size claim follows from these local checks. Current evidence does not identify real member status. F07 through F11 require genuine game permission for gameplay. The optional standalone studies do not unlock content. The V03 low-first recovery has a separate current baseline above. Check it again after the final changes. Preserve distinct labels for previsualization and live gameplay.
