# 灰线末班车 · 两章验收与岗位交接

**RC4 · 14 December 2026. Both chapters passed local progression and save checks.** [Independent review](#rc4-review) covers the release built from `ae57d5a2`. The two clients passed 3,078 native assertions. Four desktop Chrome sessions passed 164 checks. Handset acceptance and English Web coverage remain open under A6. The [original design](01-world.md) sets the scope. The [earlier handoff](../handoff.md) concerns a different release.

## 两次完整游玩的验收计划

1. **新档走高阀。** 在隔离的用户目录启动主菜单，用中文触控进入教学，完整观看片头和转场。经维修廊、桥、中继和撤离点，点击第一章片尾的继续按钮。进入第二章后先高阀再低阀，进门观看终章，回主菜单。重启核对战役进度。
2. **旧档走低阀。** 用已有解锁、最佳时间、护甲等级和偏好设置的存档副本。先从旧战役选关进入铸造所，记录状态，退回主菜单，再走灰线入口。跳过剧情、恢复检查点、重玩本章各至少一次。第一章片尾继续，第二章先低阀再高阀。终章重玩后返回旧战役，对照初始状态。用键鼠和英文复核同一路由。

两条路线都保留连续录屏或按时间排序的事件与截图。直接载入场景用于定位问题。至少一次完整流程需从成品菜单开始，实际按下可见控件，按正常通关条件结束。跳关、瞬移、无敌和调用完成信号的测试分别注明。

## 验收矩阵

The table specifies what to test. See [observed outcomes](#observed-outcomes) for the evidence and the limits of each result.

| 编号与性质 | 负责岗位 | 操作与可观察的通过条件 |
| --- | --- | --- |
| A1 阻断 | 01、19 | 逐项比对旧版试玩文件校验值。新旧档进入灰线前、两次结算后、进程重启后记录战役解锁、各关最佳、护甲及已读标记、训练完成状态。保持原值，旧战役选关与自身进度写回仍可用。只在副本中做写入测试。 |
| A2 阻断 | 01、08、19 | 两章各有可识别的场景路径和任务标识，均为 `campaign_index == -1`。第一章结算的继续、重玩、返回均可点，快速连按只切换一次。第二章胜利后可重玩和返回，无第三章选项。旧战役第二关仍走原结算。往返两轮核对焦点、模型、装备、护甲、敌群上限、暂停、鼠标捕获和音乐均复位。 |
| A3 阻断 | 06、07、08、19 | 第一章绞盘与出站闸可分辨。拉闸后桥的高度、引导箭头、提示语、碰撞一致。折返、中继守卫、撤离可走通。桥头和中继恢复后目标与装置保留应有状态，旧波次、片头、奖励不会重复。 |
| A4 阻断 | 06、07、08、09、19 | 第二章离开阀门时进度暂停，回来可接续。高阀先关时蒸汽消退且低层可过，低阀先关时侧台接通且能走上栈桥。两条路都在首阀后死亡恢复，检查提示、可走面和敌群。双阀前门锁定，双阀后冷却、开门、撤离按序各触发一次。末次检查点恢复后仍能通关。 |
| A5 阻断 | 09、10、20 | 两章均验证切换预览与下一件装备一致，仅狙击可开镜，冲刺可用，格挡入口及动作移除。打空时有备弹自动换弹，无备弹无循环。靠近可处刑目标时开火键变处刑，触发一次且不误射。离开、目标死亡或被遮挡后恢复正常按键。 |
| A6 阻断 | 08、10、20 | 844×390 含安全区、390×844 转屏和 1280×720 下检查双指移动加转向或开火。按住时跳过、切章、失焦、取消触点、暂停或重试，返回后无残余输入或被锁住的镜头。剧情中无误伤。中英文按钮、任务、字幕和目标箭头可见可按，检查中文缺字与英文溢出。 |
| A7 体验 | 03、04、11、12、13、16 | 四类怪记录待机、移动、攻击前兆、接触、受击、死亡和被中断后的姿态。相同机位采命中当帧、后两帧、恢复后 0.25 秒。核对命中与声音、受击动作同步，碎片及闪光不会盖掉下一次预警，低档仍能辨认威胁。 |
| A8 体验 | 05、06、07、15、17 | 列出至少十个可交互物件的关卡、位置、触发方式、可见响应和重试状态，重复摆放单列。对照桥、列车、蒸汽、检修台、炉心和出口的前后帧。红灯转青、暖窗远去、炉心橙转蓝白，关掉高档效果后仍凭轮廓识路。 |
| A9 体验 | 08、14、18、20 | 记录开场、各段转场和两处片尾的实际秒数、台词起止与来源。正常观看时听清四十七人、绞盘误认、钟响放车、第四十八人和终站靠窗的回应。静音时字幕和画面能读懂因果。跳过、重播和切关不叠音、无残留遮罩。单列视频、实时演出与静帧的覆盖段落。 |
| A10 体验 | 15、16、17、21 | 同一设备、种子、机位和画幅对照高低档。首帧、桥上交火、炉心开门分别记录可见位置灯数、绘制调用、冷启动耗时和实时帧时间 P50/P95/P99。兼容渲染关注 32 盏位置灯上限。手机 30 fps 的 33.3 ms 仅作试验目标。 |
| A11 阻断 | 19、20、21 | 用本轮实际发布文件在源码目录之外冷启动。逐包记录版本、哈希、环境与日志，验证事件顺序、手臂模型、怪物材质、字幕字体、配乐音效和两章入口。Web 浏览器与原生端分别留证。检查导出关卡资源与脚本错误，受影响的客户端依赖及服务端包按项目指南验证。 |

## RC4 review

The release version is still World 0.1.0. Use these SHA-256 values to identify the final candidate. Role 02 independently rehashed the manifest and three packs in `export/greyline-rc4/` and both archives in `export/`. All six matched the build records or signed-off test reports.

| File | SHA-256 |
| --- | --- |
| `manifest.json` | `285477ff94006e01d54736ccab932e950bf301fc053d050600eebf565802c3ff` |
| `client/index.pck` | `54e0a02981bc02dac5c518a45429a6cead957bff937d87a12ada3f1c89433045` |
| `client/native/macos-arm64/game.pck` | `c10860802d087ddb915ce40f1346114d4203db768d8113ce71f8fda318f1ede1` |
| `server/server.pck` | `82cce58bf200650ef0ab7f2e8b86e6f76d0f60bb7ecb2c325c7350ac667afa6c` |
| `灰线末班车-Web.zip` | `9e5c1465eb3d18128abf8f036685045e1d18391c1bdfd64c74b417ebb10ab5f3` |
| `灰线末班车-macOS-arm64.zip` | `f0e498c53713e1e8315e77a026f3b4cf5f83ed05f9eca0e205dc5de6a33d373b` |

### Build recovery

Local evidence paths start at `tmp/answer/`. The first staging copy ran out of storage while copying documentation. `greyline-rc4/space.log` records that the prior release stayed intact. For the retry, the builder's working copy omitted the Godot-ignored contents of `docs/` and retained `docs/.gdignore`. The source documentation stayed in place. The build team rechecked the copied inputs by SHA-256 and reran the standard release builder with its import and pack gates. `greyline-rc4/inputs.sha256` lists 8,473 unique paths. The sole entry under `docs/` is the ignore marker. The successful export and its checks are recorded in `greyline-rc4/build.log`.

### Independent sign-off

Role 02 verified the SHA-256 values of all 28 process logs and matching result files against the two `report.json` files. Each log contained the expected success marker and no warnings or errors. The runs used the same RC4 manifest. The runner checkouts at `c467a8ef` and `be02e24a` differ from the game revision only in documentation and verification tooling.

| Native runner batch | Route | Processes per PCK | Passed assertions per PCK | Matching profile snapshots per PCK |
| --- | --- | ---: | ---: | ---: |
| `packQA/railFull/` | Fresh Chinese profile, watch all 17 cuts, high valve first | 11 | 1,186 | 6 |
| `packQA/railLegacy/` | Synthetic English legacy profile, skip, low valve first, replay | 3 | 353 | 9 |

The pilot completed all four main walks without a death. Each walk found 33 required resources and preserved campaign values through restart. The legacy route entered the original foundry before and after Grey Line and replayed the second chapter's opening. The original best times remained 287.25 and 340.5 seconds, with three unlocks, armour tier three and training complete. Main walks account for 354 assertions per fresh profile and 348 per legacy profile. Totals include additional fixtures.

### Runtime boundaries

- **Native pack walks.** [The pack runner](../../../tests/induction/field_greyline_pack.md) starts the native Godot 4.7.2 editor runtime with an isolated resource namespace. It runs the Web PCK and the macOS PCK separately. Play uses a rendered 844 × 390 window on Apple M2, fixed 30 Hz, Dummy audio, encounter seed 54 and pilot seeds 5401 and 5402. Menu and Skip taps are simulated contacts. The pilot submits gameplay intent. It never moves the player directly, changes health or calls victory. Separate recovery checks deliberately position the player and force deaths. They count as fixtures. The packaged macOS app also has its own [240-frame launch check](../../../tools/field/package_macos.py) with a local signature. It is unnotarized.
- **Browser.** [Four desktop Chrome 158 runs](../../../tests/induction/field_greyline_web.md) each fetched all 15 chunks from the final Web ZIP over loopback with touch emulation. `browserQA/zh04`, `en04` and `in04` passed 68, 43 and 34 checks and saved 91 named images. `direct04` started at chapter two and added 19 checks, seven named images and 137 compositor samples. All four runs recorded zero console errors. They cover the chapter entrances and controls. Only the native pack walks verified the endings and profile restarts.
- **Source only.** Controller, effect and timing fixtures below were run during development. Tests with fixed steps supply frame and state observations. Real-time samples include device, cap and renderer conditions in [the timing report](frame-time.md). The earlier endurance matrix predates two subsequent HUD fixes. These counts are separate from RC4.
- **Untested environments.** No physical iOS or Android device or hosted environment is represented. Handset thermal load, cutout clearance, input latency, haptics and deployed behavior remain unverified.

### Observed outcomes

| Gate | Measured behavior and evidence | Scope still open |
| --- | --- | --- |
| A1 | All five original files and six Night Watch files matched their published checksums. In [the positive control](../../../tests/induction/field_legacy_win.md) at `b4b23496`, both Grey Line wins preserved the version 1 fixture. Only completing the real campaign foundry raised unlocked missions and armour from 2 to 3. The first record stayed at 287.25 s. Best times and digests matched after restart in both languages. | Synthetic profiles only. Campaign writeback ran from source. No personal save was copied. |
| A2 | The pack walks show `field_belfry` and `field_foundry` outside campaign progression. A second tap at the Next position caused one replacement. The first report offers Next, Retry and Menu. The second omits Next. Review `play/report1.png` and `play/report2.png` in each client directory. | The separate [first-report retry fixture](../../../tests/induction/field_epilogue.gd) emits a known result. The final fresh walk chooses Next. A complete second round trip in the same process is outside this record. |
| A3 | Both fresh walks observed station orders 0–12, the bridge and relay checkpoint events once each, the lit dials and the actual crossing. The 181-check recovery fixture covers all 24 supply placements across both maps, all four saves and retained pickups. | Forced deaths and controlled pickup positions establish recovery behavior independently of normal difficulty. |
| A4 | The two [valve fixtures](../../../tests/induction/field_foundry_checkpoint.gd) have 88 and 91 checks per client. They test interrupted turns, release and resume, route recovery, the door and a single completion. The high-first walk follows the steam passage. The low-first walk crosses the raised deck. [Pump room frames](../../../tests/induction/field_greyline_pack.md#pump-room-frames) show the return flow and distinct objectives after closure. | Use the real entry sequence to judge difficulty. The checkpoint fixture deliberately teleports. |
| A5 | The RC4 pack action check covers the preview, sniper-only scope, dash, absent guard, automatic reload, no-reserve behavior and one press for a finisher. The [interruption check](../../../tests/induction/field_interrupt.gd) rejected a retired or elevated target, restored arms and camera on restart, and settled only normal finishes. `interAfterWide.log` and `interLive/field_interrupt.log` each passed 69 checks after 11 failures in `interBefore2.log`. The pillar test in `interLive/field_edges_dusk.log` passed 94. | The elevated-target, interrupted-action and pillar cases are source fixtures. |
| A6 | Chrome opened chapters 1 → 2 → 1 via the menu. The 844 × 390 route tested portrait holds, focus loss, cancellation, simultaneous movement and firing, and pause. Each native pack ran gesture and held-button fixtures in both chapters. `wordsFinalA/` recorded 83 translation checks, zero layout failures and no missing glyphs in 77,084 lookups. | In `en04` the shell was English while the offline game remained Chinese. `in04` showed no measurable inset shift. The earlier 1280 × 720 mouse route at `b9a4dedc` is not a touch test. The original English campaign selector has a tight left edge. Full A6 handset and English Web coverage remains open. |
| A7 | Both fresh clients observed four articulated enemy types in each map. The source studies in `acting/render60/` and `tactile/final_high60/` show poses and impacts. [Contact sampling](../../../tests/induction/field_impact_response.gd) includes the hit, the next two draws and recovery at least 250 ms later. Ten eligible cues aligned in each run. `pressure/layers24/log` passed 442 low-detail warning checks. | Staged reactions supplement the live route. Event coincidence cannot establish speaker output or perceived impact. |
| A8 | [The yard inventory](../../../tests/induction/field_yard.md) identifies 13 distinct responses at 28 station placements. The controlled rendered and placement logs in `yard/` passed 222 and 185 checks. Each fresh pack walk touched 16 placements. [The foundry](../../../tests/induction/field_hall.md) and [19 fixed views](grade.md) cover the steam, deck, cooling and exit. | Most placement and light comparisons use controlled locations. Per-object retry behavior after every possible interruption was not audited. |
| A9 | [The shot list](../../../game/induction/last_train_story.gd) and `rail1/result.json` cover 32 performances including both valve branches. Each fresh walk observed 30 ordered voice starts with captions. Authored duration is 77.9 s for chapter one and 56.4 or 56.8 s for chapter two. Openings last 15.1 and 16.7 s. Endings last 13.1 and 21.6 s. These are native 3D scenes with locally synthesized Mandarin speech. [Atmosphere studies](04-references.md) guide art direction. For the [RC3 films](media.md), `guide02/match.json` verified 44 dialogue matches to 32 distinct recordings across the two routes. | The films predate the RC4 title-screen change. Authored timings exclude staging and pauses. Browser audio evidence measures a running clock. Speech intelligibility and comprehension with muted audio need listener review. |
| A10 | See [frame timing and the pump return](frame-time.md) for real-time runs, lighting budgets and the first drawing of the coolant material behind the RC4 title screen. The earlier `glassArc/` and `hotGlass/` series predate the last HUD and pump changes. | Fixed steps and browser compositor samples cannot establish real-time frame budgets. Stable 30 fps on a phone remains unverified. |
| A11 | `greyline-rc4/scripts.log` reports 1,292 scripts and no failures. The workspace-change flag is set. `build.log` reports 9/10/10 client startup checks from source, Web and macOS respectively, zero failures and no server script loads. The isolated server pack check inspected 4,349 entries, excluded client-only directories and started and stopped a local listener. | This is local acceptance. The source-only offline build stage still lacks WebRTC class API documentation. Engine compilation and actual pack checks were used. |

### Regression records

- The first checkpoint and pump logs `checkHigh.log`, `checkLow.log`, `pumpChecked.log` and `echoReHigh.log` contained engine errors despite clean assertion markers. Discard those attempts. The independent recovery runs and `echoRePump.log` provide clean alternatives.
- RC1 left a dash arc on the menu and following train film. RC3 `browserQA/zh03/dash.png` and RC4 `browserQA/zh04/dash.png` each scored 51 of 72 cyan samples during the dash. Menus and films in each set of three standard browser runs scored zero.
- RC2 could show a reload instruction over a quick strike. `swingBefore.log` failed that exact assertion. `swingReal/field_economy.log` passed 45 after the fix. In the additional RC3 browser capture `browserQA/strike03a/`, the first three sampled blade frames show no reload hint. The first sampled hint appears at 612 ms with the returning firearm HUD. The final frame shows the completed refill. Both RC4 clients also kept the instruction off the blade in `packQA/railFull/<client>/play/final_contact.png`. The separate timed browser strike remains RC3 evidence.
- RC4 draws a sample of the low valve's return flow behind the foundry title. In `browserQA/direct04/color-review.json`, the 18 samples from `f0028.png` through `f0045.png` had zero pixels matching the coolant blue test. The central 200 × 200 area stayed clear through `f0097.png`. A screencast may omit rendered frames. [The timing report](frame-time.md) covers the separate first-use delay.

## RC3 review

The [previous delivery check](../../../tests/induction/field_greyline_pack.md#rc3-delivery-check-on-december-14-2026) and the version of this document at `fc5368ee` preserve the earlier file identities. The prior runner batches `packQA/finalFull/` and `packQA/finalLegacy/` used `9caa3bd6` content. Their native results and the 145 checks in `browserQA/{zh03,en03,in03}/` are excluded from RC4 totals. The [recordings and dialogue checks](media.md) use this earlier content.

## Reproduce RC4

Run from the project root after [preparing and importing the project](../../../README.md). Select the native editor with `GODOT_BIN`. The pack checks use the existing release and do not republish or re-export. Replace the run tags on a repeat. The browser command uses a new timestamp by default. Additional language, viewport and inset commands are in the [Web notes](../../../tests/induction/field_greyline_web.md). The direct-entry capture used the temporary local driver `tmp/answer/browserQA/cold_foundry.py` with the same ZIP and default viewport.

```sh
shasum -a 256 -c docs/field-study/checksums.sha256
shasum -a 256 -c docs/field-study/night-watch.sha256
shasum -a 256 export/greyline-rc4/manifest.json export/greyline-rc4/client/index.pck \
    export/greyline-rc4/client/native/macos-arm64/game.pck \
    export/greyline-rc4/server/server.pck \
    export/灰线末班车-Web.zip export/灰线末班车-macOS-arm64.zip
.venv/bin/python tools/field/greyline_pack_check.py review-full --godot "$GODOT_BIN" \
    --release export/greyline-rc4 --artifacts export
.venv/bin/python tools/field/greyline_pack_check.py review-legacy --godot "$GODOT_BIN" \
    --release export/greyline-rc4 --artifacts export --cases play \
    --profile legacy --lang en --order low_high --cuts skip
.venv/bin/python tests/induction/field_greyline_web.py export/灰线末班车-Web.zip --mode extended
.venv/bin/python tests/induction/field_legacy_win.py "$GODOT_BIN" review-writeback
```

Each engine process must emit its own result marker. Check both the log and the result file for errors and match their digests against the run report. `greyline-rc4/{head,workspace,space.log,inputs.sha256,scripts.log,build.log,packs.sha256,macos.log,web.log}` retains the builder record. Inspect `packQA/<run>/<client>/play/result.json` for the event sequence, cut timing, voice cues, both sets of stats and profile snapshots.
