# Last Train Out 上线准备记录

2026-12-29 已在本地恢复英文封面。请使用[交接包](handoff/Last-Train-Out/README.md)中的五张 JPG。下文为 12 月 26 日的历史记录。

更新时间 2026-12-26

## 已完成

- 根 World 工程保留为可编辑源，买断发布源已按 SDK 1.5.30 重新生成并完成验收，临时构建目录已清理。
- 买断发布源使用 GameWave SDK 1.5.30，`runtime_kind=client_only`，`is_free=false`，Host-only checkpoint 已接入。
- 买断源通过 `commerce_cli.py verify --strict-publish`、`lint_export_safe.py`、SDK 检查和客户端依赖静态检查。
- 五种宣传封面已转为正式 PNG，独立 `docs/covers/icon_1_1.png` 已生成，根 `cover.png` 已换成 GRAVEFARE 视觉。
- 本地封面检查已返回 `ready=true`。
- 已移除平台不支持的 `ro` 语言代码，`manifest.json` 与 `localization/messages.json` 保持一致。
- 原生 CG 仍使用项目内置 OGV。FisherAI 的 Kling 4.5 Preview 已连通并完成三次 T12-A 首镜试片，但三次均未通过视觉门禁，任何 Kling 片段都没有进入包。

## FisherAI Kling 4.5 首镜门禁

- 账号连通和模型能力已核实，使用 kling-v4.5-preview-i2v、omni-reference、480p、16:9、8 秒请求。
- 首次试片因首帧灰块、约 7.1 秒、VFR、带 AAC 音轨、材质过于平滑而退回。
- 第二次试片经本地归一化后达到 848×480、8.000 秒、30fps CFR、无音轨，独立验收仍因盐蚀/粗糙度不足和脚底接触不可信而退回。
- 第三次试片再次出现首帧灰块，时长约 7.5 秒且构图过近，按“首镜不合格就停”停止后续 11 镜生成。
- FisherAI 本轮实际消耗约 ¥7.21，余额查询为 ¥69.24。三次输出与复审记录保留在本地 tmp/，未接入游戏资产。

## 验证结果

- 买断源的 `gamewave sdk check` 通过。
- 买断源的客户端依赖静态检查通过，扫描 2004 个文件，失败 0。
- `commerce_cli.py verify --strict-publish` 通过。
- `lint_export_safe.py` 通过，错误 0，保留 10 条编辑器数值提示。
- 买断源的 `gamewave build submit-project --dry-run` 通过，源文件 8670 个，提取大小约 829.6 MB，Web 能力报告保留一个受控模板的 JavaScriptBridge 警告。
- `gamewave build local --targets macos-arm64` 已通过，买断源 Boot PCK 389,237,276 bytes，SHA-256 为 `e71adb6622443bc265e9afad2d198bc1cdfd8158b3afc527a82a8085bf1331ce`。`tools/mercer/check_delivery.py` 通过 43 项检查，五章均已载入。

## 仍然阻塞平台上线的事项

- 当前凭据没有可见的 GameWave 游戏，查询现有游戏返回无权限，因此无法绑定、上传或做 Host、OMS、购买和云存档验证。
- 首包与源包仍明显超过首玩预算，当前没有安全的资源包加载器，不能直接把章节或影片移入延迟包。
- 可灵 4.5 仍缺 12 镜通过独立验收的成片。FisherAI 首镜三次试片均退回，后续镜头未生成，未把外部试片接进游戏。
- 还没有真实手机硬件、真实平台音频输出和平台侧在线运行证据。
- 当前 Studio Godot 的 Web 导出 preset 在根 World 和独立买断源都返回 `Cannot export project with preset "Web" due to configuration errors`。这不是游戏逻辑通过，现有 Web ZIP 仍只能作为此前已验证的本地试玩包，待宿主 Web 导出环境修复后重建。

## 交付边界

当前可以交付本地 Apple 芯片 Mac 与此前已验证的 Web 试玩包。买断源的 Mac PCK 已保存在 `export/GRAVEFARE-Paid-Mac/Gravefare-Paid-Mac.pck`。当前不能诚实地标记为已完成 GameWave 线上发布，也没有执行上传或发布操作。
