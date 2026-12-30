# G2-local-1230 · 仅视频

当前基线 /Users/kl/Documents/ChatGPT/GRAVEFARE/GRAVEFARE 的 sdk/last-train-out-1.5.41 分支 5c72ce9b，SDK 1.5.41 已校验。最新授权只改视频、菜单选关也播放、每视频不超过 4M。禁止调整单机/World 模板、manifest、非视频分包、PICK-AMMO、shader 或 Android 性能。这些只由主 Agent 写交接说明。禁止云构建、发版、推送、触碰真实存档或 tuning/gameplay.json。

### 写入与分工

Studio 当前工作区在上级 Documents，无法为这个嵌套工程创建受管工作树。唯一游戏实现者的 executionCwd 为 /Users/kl/Documents/ChatGPT/GRAVEFARE/GRAVEFARE。只改视频相关的脚本、测试和本卡结果。主 Agent 负责独立压片、替换游戏 OGV、说明和统一提交。无需切分支。不得修改/暂存其他文件。23 个 ENM-SQ 动画与 HEAD 字节一致，LFS 使状态显示修改，请勿触碰。临时测试目录 tmp/g2-rt-worker 由实现者清理，tmp/g2-rt-probes、tmp/g2-rt-media 由主 Agent 清理。隔离 HOME 和 CHECK_OUT，后台自测。

### 方法与资料

先读 /Users/kl/.codex/plugins/cache/game-3d-plugins/game-3d-development/0.60.8/skills/game-3d-development/references/subagent.md 中前置分流、阅读与选择、实现规则，/Users/kl/.codex/plugins/cache/game-3d-plugins/game-3d-development/0.60.8/skills/game-3d-development/references/studio-tools.md 的环境、存档、可编辑性和工具约定，/Users/kl/.codex/plugins/cache/game-3d-plugins/game-3d-development/0.60.8/references/skill-contracts/game-implementation.md 含实现前置，/Users/kl/.codex/plugins/cache/game-3d-plugins/game-3d-development/0.60.8/references/skill-contracts/sdk-preconditions.md 和 /Users/kl/.codex/plugins/cache/game-3d-plugins/game-3d-development/0.60.8/references/skill-contracts/game-optimization.md 日常编码约束。实际方法 /Users/kl/.codex/plugins/cache/game-3d-plugins/game-3d-development/0.60.8/skills/game-implementation/SKILL.md，根 /Users/kl/.codex/plugins/cache/game-3d-plugins/game-3d-development/0.60.8/skills/game-implementation，完整读入口，98f41f143924fd6224d9ef8a4b4e0ede6f312f2113e8c06a5419a15ff839aee5，game-implementation，f2c8de416abb415b99bc3093fbe51e8f，local-default 0.60.8，关键词 GameWave Metal Godot，候选未命中，persisted true。无需再查该方法。

按动作读 /Users/kl/.codex/plugins/cache/game-3d-plugins/game-3d-development/0.60.8/references/skill-contracts/game-optimization.md 的首包基线与分包决策、/Users/kl/.codex/plugins/cache/game-3d-plugins/game-3d-development/0.60.8/skills/game-optimization/references/resource-pack-streaming.md。自测按同插件 references/skill-contracts/game-validation.md 与 references/tools/engine-check.md。tgrep 使用工程绝对路径，根返回 /Users/kl/Documents，核对结果前缀。

### 实施验收

G2-TRANSIT 与 G2-MEDIA 见 /Users/kl/Documents/ChatGPT/GRAVEFARE/GRAVEFARE/docs/architecture.md 首段。从菜单全新选择第 2–5 章和原有顺序通关触发各自的 24 秒主片，别阻塞关卡或等播完。第一章保留已有开场，重开、读档、取消购买、拒绝时不误触发。保留跳过、暂停、解码失败回进度、切换后可控。失败与未下载不报错。检查分片写入、关闭和完整性，解决 user://field_transit12.ogv 在隔离宿主下加载失败，验证安全的直接解码或明确回落。仅处理视频，不能变更非影片资源策略。

主 Agent 压缩美术资产并提供实际尺寸和大小。在脚本里兼容新视频尺寸、保持宽高比，更新真实文件校验和测试断言，保留完整性检查。优先让菜单触发路径可测，先在原视频上开发。禁止直接修改视频文件和其它线上问题。

原菜单不播放的断言已修订，其余播放、通关、声音和跳过验收保留。测试写入 tests/seven，覆盖第 2–5 章从菜单到可见视频首帧和加载结束，覆盖跳过和失败。向主 Agent 报告可用测试入口及任何障碍。

### 结果

主工程的视频提交为 `4e517b90`。23 个脚本、标识及视频文件与隔离副本逐个核对，未包含其他协作者的资源组修复。1280×720 常规选关和 2338×1080 带安全区的触摸选关各通过 53 项。九段战役影片共节省 45,422,017 字节。四组主片加循环尾片最大 3,810,666 字节。终章保留 28.3 秒时长，画面为 512×288、20 fps，音频为 24 kHz 立体声。完整[大小、校验值和测试记录](G2-local-1230/verification.json)。

#### 12 月 30 日 · 视频脚本交接

代码基于 `5c72ce9b`，由主工程统一提交，未发版。菜单选关禁播的旧验收已修订。首章开场、顺序通关、门禁拒绝、读档、重开、跳过、暂停、终章字幕与声音仍生效。

- `game/game_root.gd` 在授权及存档选择完成后才给第 2–5 章的新选择创建过场，保留已胜利的下一站路径。未到达的影片可在加载期间补播，地图就绪即交还控制。
- `game/greyline/transit/cinema.gd`（SHA-256 前缀 `c5901cdee1e6`）集中保存九个实际文件的字节数、画面尺寸和 SHA-256，校验后以 Theora 的 file 直接读取虚拟路径。`transit.gd`（`a5d6db6c30b4`）按各片比例布局。分片写入在 `game/greyline/quality/field_delivery.gd` 的影片段，先关闭并核准临时文件，再改名公布。取消会关闭、清理并阻止旧任务写回。该文件中 `mounted`、`_required_groups`、`require_groups`、`prefetch` 的并发差异不属于本卡。
- `game/induction/epilogue/{after_two_taps,field_epilogue}.gd` 读取经校验的结尾影片。分片迟到后可显示回看操作，结算不等下载且不自动播放。
- `tests/seven` 新增 `transit_station.gd` 和 `transit_delivery.gd`。更新 `campaign_metrics.gd`、`transit_campaign.gd`、`transit_decode.gd`、`transit_replay.gd`、`stream_delivery.gd` 的影片验证。回看测试改用隔离 SDK 语言事件，因为当前兼容层已经停用 GameText.select。

复测在工程根运行 `engine-cli check run --project "$PWD" --script "$PWD/tests/seven/<文件>.gd" --label <唯一标签> --timeout 240 <参数>`。本地为 Godot 4.7.2、Apple M2、Compatibility，使用独立存档和后台运行。日志在对应的 `.godot/checks/<运行标识>/log.txt`。

| 文件 | 参数 | 主工程结果 | 运行标识 |
|---|---|---|---|
| transit_station | `--realtime --resolution 1280x720` | 53 项通过，检查四张可见首帧截图、放行后实际移动与触摸跳过 | 20261230-173723-g2-rt-worker-station-7070 |
| transit_delivery | `--headless` | 57 项通过，含乱序、同长损坏、截断、末块取消和旧缓存替换 | 20261230-174558-g2-rt-worker-delivery-h4-91d6 |
| transit_delivery | `--fps 60 --resolution 854x480 -- --language=zh` | 66 项通过，九个 user:// 片段均解出实际画面 | 20261230-174721-g2-rt-worker-reels-92a2 |
| transit_decode | `--fps 60 --resolution 854x480` | 379 项通过，核对各片原生分辨率和时序，按既有采样区比较运动、剪切、循环接缝 | 20261230-174737-g2-rt-worker-decode-2b13 |
| transit_replay | `--realtime --resolution 1280x720 -- --fixture --reels --language=zh` | 193 项通过，含终章迟到、解码、11 段字幕、4 个敲击脉冲、声音恢复、切语与跳过。混音器峰值 −3.88 dB，采样未丢帧 | 20261230-174927-g2-rt-worker-replay-2a52 |
| through_ticket | `--headless -- --language=zh absent` 及去掉 absent | 拒绝路径 16 项通过，完整快测 247 项通过 | 20261230-174521-g2-rt-worker-ticket-h-e734、20261230-174559-g2-rt-worker-ticket-full-e8f1 |
| campaign_metrics | `--realtime --resolution 1280x720 -- --language=zh` | 实时用例未通过。第 2 章影片 start、first、finish 齐全，此后等待双阀门禁弹窗超时，未进入后续章节。未改门禁或时限。 | 20261230-175016-g2-rt-worker-metrics-d1f7 |

主 Agent 已在 `5c72ce9b` 加本次视频改动的隔离副本以 `--fps 60` 复核 campaign_metrics，224/224 通过，project_changed=false。门禁测试限 240 帧，实时运行和固定帧率的等待窗口不同，本次未单独判定超时根因。隔离副本的 station、fault-reels、route、inputs、focus、branches 分别通过 53、44、74、86、33、144 项。

除 absent 快测外，上述主工程结果有 project_changed 标记，其他工作并发，不能当作冻结版本验证。主 Agent 的隔离复核另外汇总，包含 `transit_station.gd -- --fault-reels` 和 `transit_cover.gd` 各场景。静态检查因已有 WebRTC 扩展缺少 API 元数据而 incomplete，已有脚本未整文件格式化。第二轮引擎编译的 1,959 个脚本中，仅外部入口变动相关的 `client/session_root.gd` 与 `tests/seven/session_warmup.gd` 失败。未改变这些文件。分片测试使用本地真实视频字节和模拟分片，不等同于云端 SDK 端到端交付。未验证实际宿主下载、真机或线上版本。独占临时目录 `tmp/g2-rt-worker` 已删除，本卡无残留进程。
