# G2-MEM · 章节复访常驻内存

2026-12-30。创作者要求「内存泄漏吗，你修一下吧」，中断后要求继续。以 /Users/kl/Documents/ChatGPT/GRAVEFARE/GRAVEFARE 的 0680e271 为基线，沿用 [G2 移动分包交接](G2-client-mobile-1541.md) 的人物、关卡、视效和买断路线。只修复切关内存问题及相关测试。先完成本地修复和复测，创作者随后允许本次延期并要求立即提交受邀内测。具体范围及云端核验见[验收记录](validation.md)。

本次提交副本位于 `/Users/kl/Documents/ChatGPT/GRAVEFARE/GRAVEFARE/tmp/g2-test-76d23ae6`。由主会话等待检查、构建和发布命令结束，归档可复验的结果后移除该临时目录。

## G2-MENU · 菜单先可操作，七号后到

2026-12-30。创作者在 0.1.36 的 WebFixed 车站压缩分包超限后授权 0.1.37 全平台受邀内测，随后要求「你多分几个包，然后7号展示可以等进去后再加载建模」。已有游戏，沿用 76d23ae6 的游戏逻辑、画质、SDK 1.5.41 和现有美术。工程与 executionCwd 均为 /Users/kl/Documents/ChatGPT/GRAVEFARE/GRAVEFARE。工具中有主会话为验证调整的 station 图片权重，尚未提交，允许替换该处策略。旧版 station_00 压缩 8,529,512 字节，超过 8,388,608 上限，七号衣甲主图占 3.83 MB。目标是真正延后展示数据下载、场景实例化和预热，原 2 个 station 分成更多小包，但不增加菜单交互前必等的包。优先车站背景和按钮，确保第一帧有完整场景，禁止空白屏。不要仅隐藏模型。涉及展示的旧断言按首帧与稍后到齐分开，其余切关、预热、武器、过场、授权、存档回归仍生效。

实施安排与依赖如下。G2-MENU-A 是独立只读依赖及包体复核。检查 game/v2/menu/MenuBackdrop.tscn、game/hud/menus.gd、game/greyline/quality/mobile_entry.gd、field_delivery.gd、tools/field/stream_release.py 等，分清车站实际需要的 UI、枪剑与建模依赖及战斗中复用方式，列出遗漏或误分风险、最小验证。只读分析，尽快以消息回报，不编辑、不启动引擎。主会话同步查首帧、旧任务包及回归。G2-MENU-B 是单一实现者，先查调用链，承接菜单逻辑和分包导出，在原目录独占代码写入，主会话只在整合时改代码。直接用既有 SDK、加载和缓存机制，避免重复加载、异步回挂和首关抢带宽，失败应保留可操作菜单。立即进关时仅在实际依赖需要时并入同一就绪检查，避免缺图或丢武器。菜单复访和无分包编辑器均要正常。必要时调整依赖预载和现有回归入口。不得改场景外观、画质、玩法、SDK、买断或存档，不碰平台、Git、主会话文件。可写 game/game_root.gd、game/greyline/quality/、game/v2/menu/、game/hud/menus.gd、tools/field/stream_release.py、对应 tests/seven 与 tools/field/ 的现有流式验证脚本。优先保持已有场景文件不动，仅运行时及导出变更。

实现者自行核对依赖、受影响的源逻辑快测和生成规则。只可写临时文件 /Users/kl/Documents/ChatGPT/GRAVEFARE/GRAVEFARE/tmp/g2-test-76d23ae6/worker，主会话在所属命令结束后统一清理。PC0 诊断导出由主会话执行中，不与正式采样并行。实现者不跑重导出、长渲染或并行引擎，先通知主会话接手导出。主会话独占冷导入、全平台实包、可操作和直进验证、最终脚本检查、验收及发布。由主会话回填证据与结果。代码整合无单独交付卡。

本卡采用下方「受托实现必读」同一绝对路径、固定约束与方法，实施前另读 /Users/kl/.codex/plugins/cache/game-3d-plugins/game-3d-development/0.61.13/references/skill-contracts/game-optimization.md「首包基线与分包决策」「分包等待策略」、/Users/kl/.codex/plugins/cache/game-3d-plugins/game-3d-development/0.61.13/skills/game-optimization/references/resource-pack-streaming.md 及 /Users/kl/Documents/ChatGPT/GRAVEFARE/GRAVEFARE/addons/gamewave_sdk/assets/docs/resource-packs.md 对应 Web 与 Native 章节。仅沿用本轮已选择的技能，实际执行者按角色完整读。没有要求制作新资产。

## 实施安排与依赖

主会话独立核对实包数据、分配差分、根因和整合验收，先独占真渲染补测，完成后通知实现者。单一实现者在主工程 /Users/kl/Documents/ChatGPT/GRAVEFARE/GRAVEFARE 串行写入。没有其他并行工程写入或额外 worktree。SDK 1.5.41，client_only，未改 SDK 及平台、分包、存档、支付、物料和游戏逻辑。使用隔离存档。先查运行时和同一进程中的不同生命周期，后改动，先发简明结论。无关变化停止在文件边界。

- 基线为 M2、960×540、Compatibility、Dummy、低档移动实包。菜单交替选 1、2 章八轮，跳过开头，可操作后绘制 30 帧，开菜单 12 帧。第二章第 2、8 轮 RSS 分别为 1059.56、1148.41 MiB。历史关卡节点已销毁，游戏内存计数接近平，系统堆增长。第 1 至 2 轮苹果管线对象多 92 个。需区分有界缓存、驱动重建和游戏强持有。证据与既有外置探针可只读复用 /Users/kl/Documents/ChatGPT/GRAVEFARE/GRAVEFARE/tmp/g2-qa-0680e271/memcycles、cycletrace、localprobe/tests/seven/stream_foundry.gd 及 mobile/client/native/mobile-arm64/profiles/mobile-low/game.pck。
- 实现者负责分析 game/greyline/quality/surface_warm.gd、game/game_root.gd、实际引发增长的加载／资源代码及同域 tests/seven、tools/field/test_stream_foundry.py。优先单因素验证复访重建哪些程序，若成立，复用足够的轻量程序标识或资源并去重，勿强持有关卡、纹理、视频或完整材质，勿取消预热或降低画面质量。若原因另有所在，先按事实回报。主会话同步独立追踪 OS 分配。修复适用源工程及流式导出，核对工具是否改写这段脚本。改动只限必要文件。基于旧探针留下精简的可重复回归。修订 tests/seven/mobile_loading.gd 的 grip loaded 断言以验证真正应预热的配件及按章跳过的两把武器，保留其它断言。
- MEM-1 比较同一进程 2 至 8 轮的同落点 RSS 斜率、图形管线、资源及旧关卡弱引用，目标停止每轮约 15 MiB 连续增长，避免用更大首访常驻换复访。MEM-2 预热、点击、通关后转章、旧场景释放、过场和第二章贴图均仍生效，首章不预载无关包。MEM-3 验证脚本、渲染、相邻分包回归。主会话负责最终导出、与原基线对照和 Git 提交，子任务不暂存、不提交、不发布。重型验证及任何引擎启动先与主会话错开，使用 g2-mem- 前缀。临时目录 /Users/kl/Documents/ChatGPT/GRAVEFARE/GRAVEFARE/tmp/g2-qa-0680e271 由主会话归档证据后等待或结束所属会话并清理。子任务一次性目录如需使用限 /Users/kl/Documents/ChatGPT/GRAVEFARE/GRAVEFARE/tmp/g2-qa-0680e271/worker 并告知主会话，同样由主会话清理。证据见本目录 G2-MEM/。
- 首章初始峰值、安卓真机退出、三档真机与热机、全关压力及弱网和 Web 仍待验证，不以本专项代替准出。

## 受托实现必读

开工前按 /Users/kl/.codex/plugins/cache/game-3d-plugins/game-3d-development/0.61.13/skills/game-3d-development/references/subagent.md 的「阅读与选择」及实现与调查分支，/Users/kl/.codex/plugins/cache/game-3d-plugins/game-3d-development/0.61.13/skills/game-3d-development/references/studio-tools.md 的「环境与工具」「代码检索」「存档兼容与保留」，/Users/kl/.codex/plugins/cache/game-3d-plugins/game-3d-development/0.61.13/references/skill-contracts/sdk-preconditions.md，/Users/kl/.codex/plugins/cache/game-3d-plugins/game-3d-development/0.61.13/references/skill-contracts/game-implementation.md 的执行与实现前置，/Users/kl/.codex/plugins/cache/game-3d-plugins/game-3d-development/0.61.13/references/skill-contracts/game-optimization.md 的「执行排程」「日常编码约束」和对应专题执行。执行验证前读 /Users/kl/.codex/plugins/cache/game-3d-plugins/game-3d-development/0.61.13/references/skill-contracts/game-validation.md 及 /Users/kl/.codex/plugins/cache/game-3d-plugins/game-3d-development/0.61.13/references/tools/engine-check.md。已核实本工程 SDK 文档入口 /Users/kl/Documents/ChatGPT/GRAVEFARE/GRAVEFARE/addons/gamewave_sdk/docs/README.md。根目录 AGENTS.md、README.md 为项目约定。下列为本轮方法，已由主会话确定，按当前执行角色于执行时完整读取实际入口。内置版本跟随 0.61.13，均已持久化，网关无匹配。

- game-implementation（GameWave、Godot、Metal） local-default c65e249ae3174e17aa361647a687c2d4。入口 /Users/kl/.codex/plugins/cache/game-3d-plugins/game-3d-development/0.61.13/skills/game-implementation/SKILL.md。指纹 99ee9c380915b15e8b514b96f433177fd681ee19bd3c85de6f67ffdec7e95f15。
- game-optimization（Android、GameWave、Metal、build） local-default 557dfb6a42ae4066a731d264c7a02350。入口 /Users/kl/.codex/plugins/cache/game-3d-plugins/game-3d-development/0.61.13/skills/game-optimization/SKILL.md。指纹 6bec27bf2df6940573ce4917622f71e1b27e7c6e357b85fa174b82e2691205e1。
- game-validation（GameWave、Metal、build） local-default 606fb103638647a68fd2fbe56688f2fb。入口 /Users/kl/.codex/plugins/cache/game-3d-plugins/game-3d-development/0.61.13/skills/game-validation/SKILL.md。指纹 4656347e1e467b538a74351e82a85f2173c2021dcf334981c9ab29354764a255。

## 结果

本地复测通过。导出源指纹为 `102ba747c894f63659b4cc5891846e5c80cbed0c941968a4bc9823424de9b085`。低档包实际打完第一章，经结算进入第二章，三张弹药贴图检查通过。这条单次通关路线的 RSS 峰值由 1087.55 增至 1112.72 MiB。菜单直接进第二章时，包含 later 分组的兼容测试也通过。下表是独立的菜单往返测试，两条路线不得混作同一组。重复进关带来的增量已大幅降低，单次通关仍有约 25 MiB 的额外峰值。

[八轮采样](G2-MEM/measurements.json)来自本机 Apple M2，16 GB。用同一版 Godot 4.7.2 的 Compatibility 渲染器跑 mobile-low 实包，960×540，目标 30 FPS，Dummy 音频，独立缓存和本机分包服务器。低档指移动资源档位，游戏内日志中的画质为 medium。仅比较同一设备、同一指标。RSS 是整个测试进程的常驻内存。脚本堆、纹理和驱动分配与它有重合，不能累加。

| 测量 | 基线 | 修复版 |
| --- | ---: | ---: |
| 第一章第 2 至 8 轮 RSS 斜率 | 15.76 MiB/轮 | 2.10 MiB/轮 |
| 第二章第 2 至 8 轮 RSS 斜率 | 14.79 MiB/轮 | 2.00 MiB/轮 |
| 第一章首次可操作后 30 帧 | 962.05 MiB | 957.52 MiB |
| 第二章首次可操作后 30 帧 | 1010.95 MiB | 1035.20 MiB |
| 第二章第 8 轮 | 1148.41 MiB | 1064.02 MiB |
| 整条路线峰值 | 1178.47 MiB | 1096.86 MiB |

**定位过程。** 原版第一次通关转场进程峰值约 1088 MiB。对照只挂载首章 field 和 map1，RSS 增加 19.54 MiB。单进程交替选关时，前一关的弱引用已失效，第二章每次节点数均为 2748。原版第 2 到 8 轮的图形管线对象由 519 增到 1061，同期堆分配约增加 74 MiB。该项用系统 heap 在另一轮诊断中取得，开启分配追踪会改变整体占用。单独保留着色器或标准材质模板仍复现增长。两种同时保留的实验中管线数由 434 增至 450。实验包含天空程序，正式实现只新增空间着色器保留，避免把首章天空带入第二章。正式版结论取自未挂 heap 的 RSS。

**实际修改。** 现有导出副本沿用原始着色器路径，旧逻辑只保留归入 programs 目录的已缓存空间程序。现在按文件路径保留已加载、没有默认纹理的着色器。按关卡和画质首次完成准备后，使用 SDK 的材质特征签名去重，保留无纹理标准材质模板。原关卡依旧卸载。未改武器和关卡规则。测试按章节校验武器、资源路径及可实例化性，第三、五章首次使用转轮机枪后允许同一握把复用它。

**代价和边界。** 在菜单选关循环中，首次进入第二章比基线多 24.25 MiB。复访第 5 至 8 轮的第二章净增 0.74 MiB。第 2 至 8 轮节点、资源、贴图及缓冲计数稳定，同落点脚本静态内存增加不到 0.05 MiB。仍不能排除更长时间或其他设备的增长。旧关卡在返回菜单时用作背景，下一章可操作时才核验释放。Mac 上有 ETC2 转 RGBA8 提示。低内存安卓退出、iOS 实机、Web、三档热机、全关压力与弱网仍需单独验收。

**复验。** 按[移动端导出命令](G2-client-mobile-1541.md)生成实包。用独立空目录运行渲染重测 `python3 -B tools/field/test_stream_foundry.py "$low" "$out" --engine godot-agent --revisit`。第 2 至 8 轮按章节分别做一元线性回归，斜率超过 4 MiB/轮报错。这是对本次复现的回归阈值，不代表手机内存预算。错误路线、时间对齐失败或旧关卡仍存活也会失败。旧基线回放触发阈值。三档各 39 个延迟包与原版逐项一致，140 个交付文件核验通过。低档压缩首包增加 755 字节。首章必需资源解压约 82.19 MB，高于 50 MB 目标。
