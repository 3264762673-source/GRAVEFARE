# Last Train Out • 七号，归队

## 2027-01-02 · Studio 根目录分包

当前打包流程见[游戏内交接](handoff/sessions/01-游戏内.md)。在 `bed74b61` 上恢复 `1e60f4dd` 的分组和按档取片，保留游戏版本与 SDK。Studio 从工程根目录读取 Schema v2。早期条目中的整包测量和仅能从临时副本打包的步骤属于当时的工程状态。

## 2026-12-30 · 全平台受邀内测复核

已核对受邀内测 0.1.37 和公开版 0.1.35。创作者要求将当前改动提交并推送到协作分支 `sdk/last-train-out-1.5.41`。内测对应 `0dd60775`，发布后比对发现 4 个敌人动画资源有差异。公开前先排查并复验，见[云端验收记录](execution/validation.md#0137--cloud-verification)。

创作者要求先查内存再修复，期间希望尽快构建。[G2-MEM](execution/G2-MEM.md) 的八轮切关与第一章通关回归已经完成。第二章复访增长从 14.79 降至 2.00 MiB/轮。单次通关峰值增加约 25 MiB，真机性能仍待验。

创作者确认「允许本次延期，立即提交全平台内测」。`76d23ae6` 的 0.1.36 云构建在 Web 车站分包超过限制时终止，未发布。

创作者随后确认「允许，分包验证通过后立即发 0.1.37 内测，延期项不变」，并要求增加分包、进菜单后再加载七号展示。[G2-MENU](execution/G2-MEM.md) 负责本次车站切包和延后展示。保持玩法、模型与画质，复核 Web、桌面及移动三档。公开版保留 0.1.35。见[验收记录](execution/validation.md)。

创作者要求测试 Codex 的提交 `0680e271`，通过后为 `g_c7deafff86c3` 提交全部获准客户端的受邀内测构建。保留公开版。以[单机与移动分包交接](execution/G2-client-mobile-1541.md)为准，复核当前 39 包规则，旧版 96 包仅作对照。

主会话负责隔离存档、编译、现有战役与买断回归、两套渲染后端、分包导出和平台复核。战役、旧档、过场和第二章资源断言仍生效，原 World 双端用例不适用单机入口。先做逻辑与渲染检查，按序执行重型构建和独占采样。临时目录 `tmp/g2-qa-0680e271/` 由主会话负责，按本次命令会话等待退出或停止，保留结果后清理。结果见[验收记录](execution/validation.md)。

## 2026-12-30 · 选关过场与游戏视频压缩

本地视频改动已提交至 `4e517b90`。菜单新选第 2–5 章显示对应入场过场，保留正常通关、跳过和加载结束交还控制。11 个游戏视频每个都在 4,000,000 字节内。其余线上问题已交接，未发版。[实施与验证](execution/G2-local-1230.md)。

## 2026-12-30 · 性能监控与 SDK 升级

本地分支 `sdk/last-train-out-1.5.41` 已升级到 SDK 1.5.41。公开和受邀内测均为 0.1.35，游戏 ID 为 `g_c7deafff86c3`。当前交接工程生成 89 个包。发版前先恢复线上 96 包配置，复测第一章跳过开场、后续关卡和断网结算，再核验新版本的监控样本。详见[验证记录](execution/validation.md#gamewave-sdk-1541)。

## 2026-12-29 · 商店封面交接

创作者要求恢复 **LAST TRAIN OUT** 五比例封面并通过 Git 交给协作者上传，同时保存两份工作区的工程改动。已核对 [交接包与上传步骤](handoff/Last-Train-Out/README.md)。平台拒绝了本账号的封面修改，需由有权限的协作者完成线上替换。交接时公开版为 0.1.34，受邀内测为 0.1.35。后者已完成云端构建与内测发布，手机真机性能仍待验收。

## Interchapter production • 26 December 2026

The creator requests delivery on local `main`. Work on this branch only. Preserve other branches and unpublished material. Complete and review the CG and four AI clips before their in-game use, then run the full campaign and verify a complete GameWave build before handoff. No remote publication. The creator selected [this FisherAI canvas](https://api.work-fisher.com/canvas/8c397bd15aa4419c82f4f54407e6d308) for work in progress. This assignment permits only project character pictures, HUD-free engine stills and prop references as uploads to that canvas. No project, full film, voice or secret may be uploaded. All other source restrictions remain in effect.

The latest work instruction supersedes older branch notes. Use the current local `main`, retain the historical branch, and never push. The creator requested a blank branch prefix in the local Codex Git settings. That field was cleared and checked in the application. This does not change any existing branch name or guarantee that a future project opens on a particular branch.

[CG-TRANSIT](execution/CG-TRANSIT.md) covers character, story, storyboard, environment and prop continuity, one GPT author, a separate acceptance review and an explicit price and creative decision before a low-resolution trial. Refinement follows a separate review. [Shot plan](execution/CG-TRANSIT/design.json) and its PLATES technical reference pass use the project's native renderer. Keep the existing checkpoint and full playable controls authoritative. Endings, the cross-chapter study, approved in-engine events and four new transitions have different purposes. Do not use the study as an extra story beat. The loading objective is real overlap with the current preparation work. Keep the entrance responsive on fast and slow devices, with an exit at the approved film boundary once the game is ready. Measure after integration.

## Single-player campaign review • 26 December 2026

The creator authorized passive measurement to locate avoidable campaign drop-off. Count first interactive chapter entry, progress, deaths, resumes and completion separately from entitlement checks, exits, loading and the optional ending replay. Use only the installed SDK client observer and bounded, separate local diagnostics. Show what can be verified locally and what still requires platform delivery. No changes to prices, ownership, difficulty, access checks, identity, gameplay, saves or player input. The offline report must distinguish missing outcomes from observed quits.

Give the owner a self-contained offline HTML view of the same counts and reasons as the analysis command. Use a clearly labelled QA sample, separate from any shared playtest. Keep the Mac input explicit. On Web, provide a voluntary, local-only download page alongside the loopback launch instructions. It may read only the eight bounded field journals on that local origin after a request. It has no application endpoint, no account access and no automatic transfer. The player's choice to share remains separate. Measure the resulting report against the source events and keep incomplete sessions visible.

## Trial authorization • 26 December 2026

The approved 480p quote covers one attempt for each of twelve 8-second shots up to CNY 42.64, contingent on T12-A passing motion review. No rerolls or high-resolution jobs. T12-A returned a frontal sliding figure in place of the intended side walk. The remaining eleven submissions are held. No trial output is approved for the game. See [the trial log](execution/CG-TRANSIT.md#trial--first-480p-batch).

The creator subsequently requested autonomous completion. Respect the explicit first-shot stop. There is no remaining authorization to generate more footage under this order. Track a native CG cut independently, with the same 12-shot plan and the original authored Godot environments and actor. Use a distinct edition label. Never represent the local work as passing the AI order. Do not include a rejected take or replace any required game scene with test footage.

### Campaign verification matrix

| Scope | Evidence required | Current evidence |
| --- | --- | --- |
| Rejected provider trial | Independent review, actual submission count, approval limit, no use in builds | [First-shot decision](execution/CG-TRANSIT/inspection/first-shot.md) |
| Native interchapter films | Four full 24 s, 30 Hz native bridges in shot order, safe idle loops, matching shaders and individually verified runtime encodes | [Screening index](execution/CG-TRANSIT/engine/screening.md) · [Film and loop review](execution/CG-TRANSIT/verification/review.json) · [Runtime media](execution/CG-TRANSIT/verification/intake.json) |
| Terminal replay | Original picture order, audio, subtitles, B09 hold and return, victory-only activation and UI restoration | [Rendered replay checks](execution/CG-TRANSIT/replay/result.md) |
| Playable handoff | Real cover, parallel work, no gate bypass, no release or clock leak, final mission action, ending and restart. Repeat the two valve orders | [Four crossing tests](execution/CG-TRANSIT/cover/result.md) · [Lead evidence](execution/CG-TRANSIT/verification/covered-routes.json) · [Before integration](execution/CG-TRANSIT/verification/valves-before.json) · [Two uninterrupted journeys](execution/CG-TRANSIT/verification/journey/result.md) · [Authoritative controls](architecture.md) |
| Single-player observations | Evidence per eligible attempt. Known missing or conflicting events must stay visible. Keep real uptake claims separate from local admission | [Creator guide](execution/CG-TRANSIT/analytics/review.md) · [Two isolated samples](execution/CG-TRANSIT/analytics/field-review.html) · [Report checks](execution/CG-TRANSIT/analytics/dashboard.md) · [Integration evidence](execution/CG-TRANSIT/analytics/result.md) |
| Mac and Web | Verify exact client-only sources, official SDK, actual packages and local smoke runs. Measure boot payload separately from local archives and any later deployment | [Before](execution/CG-TRANSIT/verification/before.json) · [After](execution/CG-TRANSIT/verification/after.json) · [World release](execution/CG-TRANSIT/verification/world-release.json) · [Actual archive checks](execution/CG-TRANSIT/verification/local-archives.json) · [Separate paid profile](execution/CG-TRANSIT/verification/client-only.json) |
| Integrated local delivery | A five-chapter route including four continuations and selectable replay, plus the two extracted clients, review kit and voluntary Web journal export | [Continuous route](execution/CG-TRANSIT/verification/final-campaign.json) · [Local handoff](execution/CG-TRANSIT/Delivery.md) · [Scope and evidence](execution/validation.md#native-cg-edition-on-local-main) |

**Current handoff.** The local native CG edition, full-length screening collection and field review toolkit are ready on local main. The Apple silicon and browser game ZIPs contain five chapters and retain the GameWave ticket. The uninterrupted five-chapter run used isolated editor admission. Local installations have no paid grant. The World browser launcher passed three clean profiles including a voluntary journal round trip. The separate client-only Web profile showed repeated script errors outside its Host. The Host path, live entitlement and platform receipt still need a supported deployment. Both profiles exceed online payload targets. No publication or remote push.

The generative video request remains stopped at the first rejected take. Resuming it would require a new creative and spending instruction, followed by fresh independent acceptance and in-game verification. No other paid takes, high-resolution renders or provider audio are part of this delivery.

## CG review and optional replay • 26 December 2026

The creator confirmed the existing pause and look back in B09 on 26 December and requested further independent screening. Retain the performance in the 849-frame cut at `d3746f25`, including the timing and direction of the head turn. The creator subsequently selected the same complete 849-frame film for optional playback from the fifth-chapter victory report. Keep the campaign ending separate, never play the study before the ending and preserve the original recording. No approval for new voice takes, recutting the master or changing other films. [Review scope](execution/CG-AFTER/review.md) · [First viewing](execution/CG-AFTER/first-view.md).

[Concept and characters](art/cg-after/) · [Seven-page board](execution/CG-AFTER/AfterTwoTaps.review.pdf) · [Performance](execution/CG-AFTER/ACT.md) · [Conform](execution/CG-AFTER/MIX.md) · [Local screening controls](execution/CG-AFTER/SCREEN.md).

The creator requires concept, character, storyboard and animation in that order, with the weight and readability of high-end armoured science fiction as the benchmark. Review the [After Two Taps study](execution/CG-AFTER.md) against the [ten shot checks](handoff/cg-1223/03-acceptance.md). Keep new material out of the playable build until its independent film and integration gates are clear. The creator delegated ordinary execution decisions to the lead, retaining explicit constraints on trial cost and first-shot rejection. The 23 December integration request does not waive this hold. The existing scenes, access conditions and source armature remain authoritative.

Use the [neutral first screening](execution/CG-AFTER/FirstView.html) with the original captions and 849-frame picture. Record unprompted accounts separately. Only afterwards open the [frame viewer](execution/CG-AFTER/Review.html), [shot review](execution/CG-AFTER/review.md) or [F09 subtitle comparison](execution/CG-AFTER/FirstView.html#compare). The proposed split at 23.800 s is a viewing option. The original English and Chinese tracks stay in place. [Second screening](execution/CG-AFTER/qc/second-view.md) covers the timing, small-screen projection, hand recoveries and mono fold.

An optional 501-frame ending is restricted to a separate private viewing. The [original technical record](execution/CG-AFTER/qc/review.md) includes two reviewed holds, four contact positions, the voice gaps and browser checks. Approval requires the specific edit, the remaining performances and actual viewer and device evidence. Do not substitute this cross-chapter montage for an interactive campaign scene.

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

## Launch readiness audit · 26 December 2026

The local Mac and Web archives remain playable and their four ZIP checksums and CRCs still match the recorded receipts. This is a local handoff only. The current source was checked with `lint_export_safe.py` and `commerce_cli.py verify --strict-publish`; both exit successfully, with ten export warnings and a `C_CHECKPOINT_NON_CLIENT_ONLY` warning because the source is a `world` project that calls `reach_checkpoint()`. The SDK check is clean at 1.5.30, while 1.5.32 is the current stable version reported by the preflight.

The project is not ready for platform release. The local cover check is `ready=false`: only `portrait_3_4` exists. `landscape_16_9`, `square_1_1`, `portrait_9_16`, `landscape_4_3` and the independent `icon_1_1` are missing. The configured GameWave credential helper returned no visible games, and querying `g_b903c9a70c79` returned `AUTHORIZATION_DENIED`, so binding and platform-side cover inheritance are unverified.

The source has no `gamewave-resource-packs.json`. The export-safe check reports 658.8 MiB of source assets, and the current dry-run source plan is 897,003,363 bytes with a 760,125,716-byte archive. The measured local clients remain above the first-play and desktop targets, with World Web at 420,781,852-byte PCK and 332,706,704 bytes of compressed PCK chunks, and client-only Web at 443,296,232-byte PCK. Declarative Schema v2 splitting or an exact creator-approved exception is still required before release.

The client-only Web diagnostic still reports 219 `SyntaxError: Unexpected token ':'` events outside a GameWave Host. The official dry-run also reports an unverified `JavaScriptBridge.get_interface` call in `game/greyline/quality/web_programs.gd`. Ordinary local World Web runs had no console errors, but they do not replace a supported Host run. No hosted entitlement, purchase, refund, cloud-save, real-device mobile or output-audio acceptance has been performed.

The source working tree is now clean after reverting 328 generated texture import sidecar changes and the generated `default_bus_layout.tres` rewrite. `.codex/.gdignore` excludes the local Studio configuration from the source plan, and the dry-run no longer lists `.codex/`. Both client targets still must be rebuilt from one clean commit after the remaining release blockers are resolved. The manifest also contains `ro`, which is outside the platform's 18-language code set and must be removed or replaced before release.

This audit does not publish, bind, upload, or change the platform. Release remains blocked until the items above are resolved and the final source, exported clients, supported Host and release-performance evidence are rechecked together.
