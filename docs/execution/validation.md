# GRAVEFARE • editorial review log

## 2026-12-26 · 本地多语言修复验收

World 基线 e9c08ec。本次仅改工程及测试，未导出或上线。撤销历史测试中的独立选语、中文强制转英文和写入全局语言假设。保留旧偏好隔离、缺译回退、切语时播放和输入状态、旧存档路径等约束。旧物料中的标题和菜单图不可当作本轮验收依据。

在导入完成的隔离项目执行 `python3 tests/localization_regression.py --tier all --out <证据目录>`。脚本检查 1910 个通过。七组回归通过，语言 25263、旧偏好 4、会话 108、五语布局 556、设置 2581、无线电字幕 32636 项断言，另有付费版生成源码测试 4 项。字体切换测试另跑通过。仅使用隔离档案。窗口有拒绝缩放日志，保留的渲染回执含 640×360、844×390、845×390 共 95 图。补充导览为 1280×720。多比例真机安全区未验收。

工作区证据位于 `l10n-audit/20261226-1316/fix/`。以 `regression/final/`、`regression/release-check.json` 和分批修复后 `PROBE/` 记录为准。原清单逐项处理见 `issues.csv` 和 `checks.csv`。泰语结算标题缺字、提示宽度及法语窄空格已修。未完成全部语种语境复审和动态键枚举。平台浮窗、真实付款、导出、正式封面与宣传媒体保留待验，仍不可据此上线。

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

## Follow-up checks on frozen sources

The provisional results above remain an account of the first run. Later, repeatable captures supersede them for judgement. The [review matrix](CG-1223/v001/05-shot-review.csv) separates the ten review questions for each sample. [Issues](CG-1223/v001/04-defects.csv) track failed passes, retakes and open questions.

- [Two taps](CG-1223/GRAVEFARE/SC00/P15/v001/qc/signoff.md) and the [rail reply](CG-1223/GRAVEFARE/SC05/E11/v001/qc/signoff.md) have separate three-view, engine, source-image and audio evidence. Camera and choreography still require human approval.
- [F06L](CG-1223/GRAVEFARE/SC02/F06L/v001/qc/signoff.md) and [F06H](CG-1223/GRAVEFARE/SC02/F06H/v001/qc/signoff.md) are native, fixed-rate, local station tests. Each exposes 81 clean consecutive 60 Hz samples, yielding 41 actual 30 Hz draws with no duplicated tail. No granted route is presented as footage.
- [Gate records](CG-1223/v001/03-gate-tests.csv) distinguish actual observed controls and local scripted return values. These results on the authoring branch do not transfer a release decision to a different game identity.
- [South Bank](CG-SHORE/result.md) retained the finite port skyline, night exposure and moon direction. The combined branch independently passed the surface and glow checks using the production scene. The intentionally local night lighting has no sun node.

## Coverage limits

No human sign-off, native device review, sandbox purchase, public release or previously approved packaged size claim follows from these local checks. Current evidence does not identify real member status. F07 through F11 require genuine game permission for gameplay. The optional standalone studies do not unlock content. The known low-first checkpoint issue in section V03 requires its own reproduction. Preserve distinct labels for previsualization and live gameplay.
