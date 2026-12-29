# Last Train Out • 七号，归队

## 2026-12-29 · 商店封面交接

创作者要求恢复 **LAST TRAIN OUT** 五比例封面并通过 Git 交给协作者上传，同时保存两份工作区的工程改动。已核对 [交接包与上传步骤](handoff/Last-Train-Out/README.md)。平台拒绝了本账号的封面修改，需由有权限的协作者完成线上替换。交接时公开版为 0.1.34，受邀内测为 0.1.35。后者已完成云端构建与内测发布，手机真机性能仍待验收。

## 2026-12-29 · 过场与任务地图自适应

本地主工程与分包工程已同步界面修正。五章地图支持点按放大，过场按钮、字幕与战斗读数按可用区域排列。基于可核对的 0.1.32 源码生成了本地移动三档和桌面 Web 测试包，线上未变更。开发主工程的原有退出异常和手机真机验收仍需跟进。[界面复查记录](execution/G2-ADAPTIVE-UI-1229.md)

## 2026-12-29 · 七号，归队 0.1.32

英文名已确认为 Last Train Out，沿用对应宣传物料。SDK 1.5.39，游戏 ID 为 g_c7deafff86c3。手机和宽屏共用等比扩展坐标，显示设置可调界面大小。第一章结算与第五章资源解耦。生产环境由 GameWave 执行全平台受邀内测构建，转公开由创作者在发布管理操作。[验收记录](execution/G2-EN-1229.md)

## 2026-12-27 · 协作主线同步

创作者要求先合并 Git、升级托管 CLI 并查协作者的上传情况。已在本地合并至 388a58d，保留所有旧改动。旧版多语言、标题和入口验收仍生效。脚本编译通过，部分退出检查及默认测试账号隔离仍有问题。整合负责人已结束并清理 `tmp/checks/lto-int-388a58d-r1` 的独立检查。GitHub 获取远端受认证阻挡，托管 CLI 更新入口不可用，正式服只读查询返回 403。未推送或发布。[合并与核查记录](execution/LTO-MERGE-388a58d/Report.md)

## Gameplay trailer and public title

D04 竖版 · 已完成 [三画幅预览](../export/Last-Train-Out-Launch-D04/index.html) 和 [21 项本地交付包](../export/Last-Train-Out-Launch-D04.zip)。横版原片未改，两支竖版中间完整保留横屏，七号与列车宣传图结合实时虚化背景。每支通过 16 项本地检查，三支原声和字幕一致。官方标签待核，保留旧包，未上传或发布。[制作记录](../export/Seven-PV-D04/Edit/Portrait/Readme.md)

D04 · 创作者要求 AIGC 电影画面占主要时长，少量实机展示任务，不重剧情。仅做英文横版，保留 D03。 已制作[32 秒成片](../export/Seven-PV-D04/Last-Train-Out-Cinematic-Gameplay-EN.mp4)，626 帧 AI 视频、136 帧实机和 6 帧片头。16 项音视频检查通过，创作者已认可横版，未发布。[制作记录](../export/Seven-PV-D04/Edit/D04.md)。

2026-12-27 · 已按要求打开[横版实机玩法预告](../export/Seven-PV-D03/Last-Train-Out-Gameplay-EN.mp4)供创作者审片。五个任务段落，英文画面和英文字幕，38.17 秒，46.65 MiB。[成片检测](../export/Seven-PV-D03/Edit/QC/content.json)共 16 项通过。项目名已对齐。菜单测试在 306 个断言通过后退出异常，详见[核验记录](execution/LTO-TITLE.md)。未发布。

The creator confirmed the international title and requested consistent project naming. [Naming and checks](execution/LTO-TITLE.md) cover the local game and packaging. The new 16∶9 edit features player actions and mission objectives captured in game. It supersedes the story brief for this cut only. Preserve previous media versions and do not publish.

## 2026-12-26 · 多语言上线修复

创作者要求补查上一轮 25 项阻断检查、提供完整清单并直接修改和复测。基线为 e9c08ec，范围为官方语言托管、目录、界面与对应的回归检查。沿用五章战役和存档路径，不调整付费边界或发布。撤销本地语言选择与偏好持久化，修订自动中文回退英文的旧断言。缺译回退、运行中保留页面及游戏进度的要求仍生效。结果见[验收记录](execution/validation.md)。

## Scope and recovery • 23 December 2026

The creator requests CG production and in-game integration following the [updated story and manual](handoff/cg-1223/README.md). Authoring branch `codex/mercer-checkpoint-cg`, baseline `6849d8f7` plus the creator's local Mercer work. Preserve the original projects and all five chapters. The earlier store and size exception applies only to the separate identified single-player release candidate. No paid generation, external asset upload, real payment or release of this work in progress.

[Direction](handoff/cg-1223/01-direction.md) and [shot data](handoff/cg-1223/shots/shots.json) govern the edit. [Architecture](architecture.md) governs ownership. The older still animatic and 43.8 s timing are references only. All 113 input hashes matched before editing, including six local changes and 27 older references. Preserve the supplied forms and version each review. No automatic promotion of takes or signatures.

## Acceptance and sequence

| ID | Deliverable | Observable test | Recovery |
| --- | --- | --- | --- |
| A | Five narrative threads and 78 cards | Trace the two taps, 47, 48, Finn's left and the saved seat. Check cues once by ID and source. | [Shot list](handoff/cg-1223/shots/README.md) |
| B1 | P15 first | Two visible contacts with separation, two audible transients 1.010 s apart. Support then rise. | [Motion](execution/CG-KNOCK.md) · [Capture](execution/CG-REEL.md) · [Sound](execution/CG-SOUND.md) |
| B2 | E11 boarding | Compare its 0.080 and 1.090 s answer to P15. Real boarding trigger. | After muted B1 review, [E11](handoff/cg-1223/briefs/E11.md) |
| B3 | F09 standalone | 123 frames. Verify strap delay, window, seat, reflection against F08, F10 and R01. Director checks geography before polish. | After B2, [F09](handoff/cg-1223/briefs/F09.md) |
| C | Events 0 and 53 | Continuous 1914 and 501 frames. Test pause, skip, handoff and adjacent frames. | After representative study, [production](handoff/cg-1223/02-production.md) |
| D | Gameplay and proposals | 47 in-play beats retain control. Six inserts remain separate. F06L/H use the foundry for 1.360 s. No early event 23. | [Access](handoff/cg-1223/04-gamewave.md) |
| E | Review | Separate S01–S10, creative, input, comprehension and platform evidence. | [Acceptance](handoff/cg-1223/03-acceptance.md) |

First delivery lives in [SC00/P15/v001](execution/CG-1223/GRAVEFARE/SC00/P15/v001/). The lead owns integration and cleanup. Each producer owns its card, import and render process until handoff. Root uses `tmp/cg-1223-v001/` for integration scratch and stops only its own sessions. Remove task worktrees after merging. Preserve user saves.

## Startup upgrade execution and dependencies · 25 December 2026

The owner approved the 1.5.30 migration and regression plan. Use d40271e0 as the read-only baseline, a separate SDK branch and disposable profiles. Keep the settings, stored progress, content, current checkpoint and existing modes intact. No account transaction, publication or push.

| Workstream | Owner and scope | Acceptance and sequencing |
| --- | --- | --- |
| SDK, warmup, staged startup and integration | Lead owns the vendor lock, World and paid entry scenes and scripts, render scheduling, shared settings and integration | Retain existing staging. Adapt to the actual opening camera and backend. Compare step timings and first-use performance against an equivalent snapshot. |
| Language compatibility and paid source preparation | Localization owner works on game localization, the project picker, its tests and paid generator only | Begin with the restored main catalog. Preserve the separate language contracts. Deliver static and fixture checks before the integrated candidate. |
| Startup boundaries | Dependency owner owns source and pack checks and their negative controls | Work in parallel from public contracts. Check both entry modes, positive RPC evidence and server-only paths. Never hide a failing candidate. |
| Device route | Measurement owner owns isolated test instruments for the campaign | Same source instrumentation and conditions for baseline and candidate. No changes to production behavior for measurement. |

All owners may inspect or run lightweight static checks. The lead serializes heavy work. Run native preparation and private two-pass imports first. Collect the baseline, combine delivered checks and compile the candidate once per change set. Measure real-time rendered runs with no concurrent import, conversion, export, networking smoke or stress workload. Follow with entry, save, language and checkpoint fixtures, isolated network sessions one at a time, and checks on actual packs. Capture comparable wall times, successful outcomes and failures separately. Repeat affected checks after fixes. Keep hosted, physical-device and simulation evidence distinct.
