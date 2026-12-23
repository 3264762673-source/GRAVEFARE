# GRAVEFARE • editorial review log

[Scope A to E](../plan.md) · [Assets](assets-ledger.md) · [Original acceptance matrix](../handoff/cg-1223/03-acceptance.md)

Current focus is the presentation layer and return of control in existing GameWave scenes. The current manual supersedes older edits. It requires a separate audition and mute check. Preserve original creator edits and saves. Technical control tests, playback evidence, creative approval and store access are distinct.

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

## Coverage limits

No human sign-off, native device review, sandbox purchase, public release or previously approved packaged size claim follows from these local checks. Current evidence does not identify real member status. F07 through F11 require genuine game permission for gameplay. The optional standalone studies do not unlock content. The known low-first checkpoint issue in section V03 requires its own reproduction. Preserve distinct labels for previsualization and live gameplay.
