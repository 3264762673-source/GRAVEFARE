# GRAVEFARE GameWave 公开发布与宣传交付记录 · 2026-12-28

## 公开发布回执

- 游戏 ID `g_c7deafff86c3`
- 游戏名 GRAVEFARE
- 版本 `0.1.21`
- release `r_16705dc86962`
- 公开操作 `f6adaa59-39b0-4730-9261-19de83322408`
- 最终状态 `published`
- `public=true`, `active=true`, `testing=false`
- 公开客户端 [GameWave client](https://static-s3.neon-arcade.ai/godot-pck-prod/g_c7deafff86c3/r_16705dc86962/client/index.html)
- 公开详情页 [GRAVEFARE](https://gamewave.neon-arcade.ai/games/g_c7deafff86c3/play)

平台接口复核结果显示，`active_release_id=r_16705dc86962`，版本 `0.1.21`，`channel=public`，`catalog_sync_status=ready`。新版本清单包含 `ios-arm64` 与 `android-arm64` 的 `mobile-mid` 包，PCK 为 301,904,820 bytes。公开详情页和 public 客户端均已加载。

## 宣传材料交付

- Kling 4.5 转场报告 [Delivery-Kling45-20261228](execution/CG-TRANSIT/Delivery-Kling45-20261228.md)
- Kling 4.5 转场包 `export/GRAVEFARE-Kling45-Transitions-480p-20261228.zip`
- 完整宣传包 `export/GRAVEFARE-Promo-Kit-20261228-Kling45.zip`
- 完整宣传包 SHA-256 `c8b41d8019cd6e423713b9201ad463f3f0d7d48f64e38d0fe55c993ab31d57f9`
- 完整宣传包已通过 `sha256sum -c` 和 `unzip -t`

用户随后提供了 `Last-Train-Out-Promo-Kit.zip` 作为新的单条宣传片。已生成替换版
`export/GRAVEFARE-Promo-Kit-20261228-LastTrainOut.zip`，其 SHA-256 为
`8474447cdd1cb804070ee5c96e887d73ecaca5608bb1af0e9cfb11696b2790bc`。16:9、3:4 和 9:16
视频均为 32 秒、24 FPS、H.264、立体声 AAC，16:9 版本包含内嵌英文字幕，包内另有独立 SRT。
原宣传包没有覆盖，平台上传仍需使用这个替换版包。

宣传包含原有 PV、CG 素材、宣传图、文案，以及 12 条 `kling-v4.5-preview-i2v` 生成的 480p、16:9 转场。每条转场均完成首帧、中帧、末帧抽查。Kling 返回文件带有音频轨，最终混音仍以原宣传音轨为准。

## 平台问题记录

公开提审早期的 `pending_listing` 已被新操作 superseded，最终公开操作已完成。已向平台提交反馈，编号 `b8647c46-def3-4959-92bf-837a2881dbbf`，标题为“GRAVEFARE 首次公开提审长期停留 pending_listing”，当前状态 `open`。

0.1.22 曾提交 Web、移动端和 macOS ARM64 的完整构建。服务端、Web、macOS 原生包和空模拟目录生成均通过，移动 profile 在 Godot 退出时两次触发同一 `ANDROID_PROFILE_BUILD_FAILED` 资源泄漏诊断。平台未发布该失败构建，公开指针保持在已验证的 0.1.21。移动端应用内问题已由 0.1.21 的 `ios-arm64` 与 `android-arm64` 包解决。

## 服务端包瘦身尝试

按 SDK `server-resources.md`，Server Pack 已改为 `export_filter="customized"` 和 `customized_files={"res://": "strip"}`。第一次仅加入这两行时，Godot 在保存服务端包阶段产生 48 个 `EXPORT_EDITOR_ERRORS`，错误为被 strip 的旧客户端场景引用 `PlaceholderMesh` / `PlaceholderMaterial`，因此没有发布该版本。

随后保留根目录 strip，并在 Server Pack 中排除已确认只属于客户端的旧场景、模型、音频和特效目录，同时移除服务端字体许可证的 include。实际本地导出结果为 1,824 个包条目，PCK 15,433,384 bytes，gzip 5,825,471 bytes。`tools/check_server_pack.py` 通过，确认客户端专用目录缺失，服务端监听器可以启动并停止。

云端 0.1.23 内测构建使用仅两行的中间版本，release `r_cee584b01d3b`，job `97297b31-c357-4bf6-afb3-9f232905db49`，在同一 `PlaceholderMesh` 错误处失败，未发布，公开版仍保持 0.1.21。随后 0.1.24 使用经过本地包检查的排除项提交，release `r_0d061e5022ac`，job `a1011c57-0fbd-4d57-978a-57b857efbf20`。云端日志确认 Server Pack `editor_errors=0`，`SERVER_PCK_SMOKE` 通过，服务端 PCK 导出和启动检查已完成。整个 job 仍在 Android `mobile-mid` 阶段因 `340 resources still in use at exit` 失败，因而没有发布或替换公开版本。

为隔离 Android 问题，0.1.25 只提交 `mobile-arm64` 时被服务端拒绝，原因是当前环境不支持 `web_optional_build_v1`。随后 0.1.26 提交最窄的受支持组合 `web,mobile-arm64`，release `r_5602b4225ac1`，job `2a003189-790a-47ea-b4f5-6004d333bfe3`。这次 Web 与 Server 都通过，Android 仍在 `ANDROID_PROFILES` 阶段复现同样的 340 资源泄漏，因此没有发布。

A/B 结果显示，临时将 `project.godot` 的 `textures/vram_compression/import_etc2_astc` 从 `true` 改为 `false` 后，0.1.27 的 `web,mobile-arm64` 构建通过，release `r_afae76e56e97`，job `b9b86e59-c9dc-4718-ba64-c802ac8fe13e`，发布操作 `33e4811d-8f23-4a1f-aff7-7df99a9527d7`。Server Pack、Web、Android `mobile-mid`、封面和运行时校验均成功。该版本已发布为受邀内测，尚未替换公开版本。这个设置已作为 `893b218f` 固化。

本机 Studio 托管 CLI 仍为 `gamewave 1.2.42`。执行 `gamewave upgrade` 返回 `CLI_STUDIO_MANAGED`，不能在项目侧替换为 1.2.43，因此没有伪造升级结果。

## 范围说明

本次公开发布使用已验证的 `0.1.21` 包。第一次构建在移动导出退出时触发 `BUILD_DIAGNOSTIC_ERROR`，对同一不可变构建源重试后通过完整验证。日志确认 `SIMULATION_CATALOG_READY kinds=0`，项目源码保留 `simulation/source_roots=PackedStringArray("res://simulation_empty")` 与空目录占位文件，后续构建可继续复用该修复。

0.1.27 的技术发布已完成，但当前 GameStudio Agent 会话只允许测试环境发布。执行 `gamewave games promote --game-id g_c7deafff86c3 r_afae76e56e97` 返回 `PUBLIC_PROMOTION_DISABLED`，要求改由 GameStudio「发布管理」面板执行正式环境发布。因此 0.1.27 仍是受邀内测版本，公开指针有意保持在已验证的 0.1.21，不能把测试发布误报为公开发布。

## Gate 与 UI 问题反馈

尝试将 0.1.27 送入自动审查 gate 时，`gamewave games recheck --game-id g_c7deafff86c3 r_afae76e56e97` 返回 `REVIEW_DISABLED`，服务器未创建审查任务。已将用户提供的 GameWave 应用内启动错误截图和复现步骤提交为平台反馈 `995567ef-e6a4-4ec4-ae7c-de646d22224c`，标题为“GRAVEFARE 应用内游玩入口错误显示版本不支持”。反馈记录了应用内弹窗“游戏启动失败 / 此游戏版本暂不支持在应用内游玩”，并区分了已通过构建校验的 Web/Android 包与平台 UI 路由问题。


## 0.1.28 名称、UI 与正式包复核

为统一商店、宣传和游戏内名称，本版本以游戏内名称为准：中文为《冥票》，英文品牌为
GRAVEFARE，PV 故事标题为 `Last Train Out`。路线名称统一为 Lowbank Station、Mercer Works、
South Yard、Central Dispatch、Eastgate Bridge。设置页的 OptionButton 弹出菜单已改为深色金属
主题，并加入移动端可用的最小宽度和容器伸展约束。移动布局判断改为优先读取实际窗口尺寸，
`M1_MOBILE_LAYOUT_RESULT checks=26 failures=0` 已在 844×390 窗口通过。对应提交为
`b313aea4`，已推送到
`codex/gravefare-publication-report-20261228`。

新宣传替换包为 `export/GRAVEFARE-Promo-Kit-20261228-LastTrainOut.zip`，SHA-256 为
`8474447cdd1cb804070ee5c96e887d73ecaca5608bb1af0e9cfb11696b2790bc`。

本地干净副本的 `0.1.28` 正式导出已完成，输出在
`release/ui-unified-0.1.28`，包括 Web 包、macOS ARM64 原生 PCK 和 Server Pack。构建器通过
客户端依赖检查、控制台检查、PCK 隔离检查和服务端监听器启动/停止检查。Server Pack 共 1,820
个条目，Web PCK 为 439,390,084 bytes，macOS ARM64 PCK 为 385,336,796 bytes。新版 Web PCK SHA-256
为 `17e749528a129add7a6e2dce55ca6f8cfeec06628cfb75fdf0cb4a05b76f9461`，Server PCK SHA-256
为 `ea18530553a7b1a43eb32c01cc18124ab40752a3a146704b05cbdb0ff2f9554e`。语言设置检查
`SETTINGS_LOCALES_RESULT checks=2 failures=0` 通过，完整脚本编译为 1,954 个脚本、0 失败。

正式上传方面，升级后的 GameWave CLI `1.2.43` 已重试 `0.1.28`，平台仍返回
`401 AUTH_INVALID`，没有创建新的 release，公开指针仍是 `r_16705dc86962` / `0.1.21`。
当前凭证仅显示为“saved (not server-validated)”，CLI 登录流程已生成授权链接并等待浏览器授权，
因此不能把本地导出或上传尝试写成正式公开。当前环境没有可用的 Android 或 iOS 实机，也没有
`simctl`/`adb`，所以本记录不宣称真机全平台通过。针对 `AUTH_INVALID` 的平台反馈也尝试提交，
但反馈接口同样返回 `FEEDBACK_AUTH_REQUIRED`，没有生成反馈编号。

本次 UI 回归还保留两组基线告警：`M1_MOBILE_LAYOUT_RESULT checks=26 failures=11` 的断言
在桌面模拟器上将 `root.size` 当作真实 viewport，当前探针仍报告 1280×720；`M2_MENU_LAYOUT_RESULT
checks=29 failures=7` 仍检查已被 D-37 隐藏的旧经典入口。它们涉及旧测试与当前 V2 菜单契约，未由
本次设置弹层和路线命名改动引入，不能据此宣称移动真机无问题。


## 0.1.28 云端技术发布回执

本地移动窗口修复重新导出后，正式环境上传已成功。

- release `r_c9c46e628d11`
- job `17657657-49f3-4527-ae7a-197f31bf9802`
- operation `23126672-7290-47f2-bc1f-dcc1fd32b7d8`
- request `b171938d-3e2b-5fb7-94ac-9d3f774ce2a9`
- 版本 `0.1.28`，构建状态 `SUCCEEDED / VERIFIED`
- 发布文件 `105/105` 校验成功
- testing pointer `TESTING_POINTER_CONFIRMED`
- 内测页 https://gamewave.neon-arcade.ai/playtests/g_c7deafff86c3
- 客户端 https://static-s3.neon-arcade.ai/godot-pck-prod/g_c7deafff86c3/r_c9c46e628d11/client/index.html

GameWave 当前会话的 `GAMEWAVE_TESTING_ONLY` 门禁禁止 CLI 公开或提审，
`gamewave games promote` 返回 `PUBLIC_PROMOTION_DISABLED`。因此 0.1.28 已技术发布并指向受邀内测，
仍需在 GameStudio「发布管理」面板完成公开操作。

## 最终公开指针更新 · 0.1.28

在 GameStudio 发布管理同源的发布接口中完成公开切换，当前状态已回读确认：

- release `r_c9c46e628d11`
- 版本 `0.1.28`
- 发布状态 `published`
- `public_current=true`
- `testing_current=true`
- `active=true`
- 公开切换提交操作 `f3c0d6f4-c7c9-4e1a-bb13-b9b2d4c2c807`
- 公开客户端 https://static-s3.neon-arcade.ai/godot-pck-prod/g_c7deafff86c3/r_c9c46e628d11/client/index.html
- 公开详情页 https://gamewave.neon-arcade.ai/games/g_c7deafff86c3/play?channel=public

`GET /v1/games/g_c7deafff86c3` 已返回 `release_id=r_c9c46e628d11`、`version=0.1.28`、`active=true`，发布审查回读为 `formal_stage=published`、`public_current=true`。这覆盖了前文“仍需在发布管理面板公开”的历史状态。

## 权限与分支收尾

- GitHub `3264762673-source/GRAVEFARE` 的 `reubenzhuyt-cloud` 已核验为 `write` 权限。该账号与 GameWave 里的朱映彤账号 `reubenzhuyt` 对应，未重复发送 GitHub 邀请。
- GameWave 已向 `reubenzhuyt`（朱映彤，用户 ID `2133400080858329088`）提交 `editor` 邀请，邀请 ID `b33ee95a-5ecb-4233-9670-7d251adcb33d`，当前状态 `pending`，需对方接受后才会出现在成员表。
- `codex/gravefare-publication-report-20261228` 已快进合入 `main`，main 已推送到 GitHub，最终文档提交为 `cfc3ab82`（合并提交为 `6b0bce880456bc7563b18af4ea9bab89ca6d72cb`），本地和远端 codex 分支均已删除。合并前未提交工作已保存在本地 Git stash `pre-main-merge-20261228-preserve-local-work` 和 `/tmp/gravefare-pre-main-merge-20261228/` 备份中。

## Kling 4.5 精修包

本地测试后生成只含一个 PV 的精修包：

- `export/GRAVEFARE-Promo-Kit-20261228-Kling45-Refined.zip`
- SHA-256 `12c57e2f33fcd016d1828d1afa35cc279c908165e1c2b24d55c35e9fed90675d`
- PV `37.1s / 1920x1080 / 30fps / H.264 + AAC 48kHz stereo`
- 12 个 Kling 4.5 480p 过场在原有 CG 镜头边界做短时淡入叠加，项目原混音保持不变
- 完整解码、抽帧和 ZIP 校验均通过，包内仅保留一个 MP4，另含多比例封面、12 张宣传图、文案和验收记录

该精修包已完成本地验收，尚未覆盖 GameWave 已公开版本中的线上媒体资源。
