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

宣传包含原有 PV、CG 素材、宣传图、文案，以及 12 条 `kling-v4.5-preview-i2v` 生成的 480p、16:9 转场。每条转场均完成首帧、中帧、末帧抽查。Kling 返回文件带有音频轨，最终混音仍以原宣传音轨为准。

## 平台问题记录

公开提审早期的 `pending_listing` 已被新操作 superseded，最终公开操作已完成。已向平台提交反馈，编号 `b8647c46-def3-4959-92bf-837a2881dbbf`，标题为“GRAVEFARE 首次公开提审长期停留 pending_listing”，当前状态 `open`。

0.1.22 曾提交 Web、移动端和 macOS ARM64 的完整构建。服务端、Web、macOS 原生包和空模拟目录生成均通过，移动 profile 在 Godot 退出时两次触发同一 `ANDROID_PROFILE_BUILD_FAILED` 资源泄漏诊断。平台未发布该失败构建，公开指针保持在已验证的 0.1.21。移动端应用内问题已由 0.1.21 的 `ios-arm64` 与 `android-arm64` 包解决。

## 范围说明

本次公开发布使用已验证的 `0.1.21` 包。第一次构建在移动导出退出时触发 `BUILD_DIAGNOSTIC_ERROR`，对同一不可变构建源重试后通过完整验证。日志确认 `SIMULATION_CATALOG_READY kinds=0`，项目源码保留 `simulation/source_roots=PackedStringArray("res://simulation_empty")` 与空目录占位文件，后续构建可继续复用该修复。
