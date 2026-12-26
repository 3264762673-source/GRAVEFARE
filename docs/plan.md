# GRAVEFARE • Last Train Out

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
