# Last Train Out（《冥票》）GameWave 发布与平台复核记录 · 2026-12-29

## 当前名称

- 项目显示名和英文默认名为 `Last Train Out`
- 简体中文名为 `七号，归队`
- 繁体中文名为 `七號，歸隊`
- GameWave 游戏 ID 为 `g_c7deafff86c3`
- Git 项目绑定 key 为 `brainrot-exe`

## Git 状态

- `main` 已推送并与 `origin/main` 同步，领先和落后均为 0
- 最新提交为 `e96e2357 fix GameWave project binding for mobile builds`
- 已修复 `project.godot` 与 `manifest.json` 的游戏 ID 不一致问题
- 已创建恢复副本 `tmp/recovery/project.godot.before-bind-*`
- 用户原有的 `tuning/game_tuning.gd` 改动和未跟踪视频文件均保持原样，未纳入本次提交

## 0.1.33 技术发布

- release `r_d7c27268c366`
- job `c6575c8a-2107-421e-91ff-febe32007303`
- operation `87117e21-f8c0-4931-8bf4-ba4269443b3c`
- request `89110d4d-877d-5394-bd32-b65a062dff83`
- 构建状态为 `SUCCEEDED / VERIFIED`
- 发布文件 228/228 校验成功
- 当前指针为受邀内测 `testing_current=true`
- `public_current=false`
- 内测入口为 https://gamewave.neon-arcade.ai/playtests/g_c7deafff86c3

已核对 CDN 资源，以下路径均返回成功响应并具备内容长度

- Web `client/index.html` 与 `client/index.pck`
- macOS ARM64 `client/native/macos-arm64/game.pck`
- Android ARM64 默认包 `client/native/mobile-arm64/game.pck`
- Android `mobile-low` `client/native/mobile-arm64/profiles/mobile-low/game.pck`
- Android `mobile-high` `client/native/mobile-arm64/profiles/mobile-high/game.pck`
- Server Pack `server/server.pck`

0.1.33 的发布清单显式登记了 macOS ARM64 原生包。移动端默认包、low 和 high 包也实际存在于 CDN。`mobile-mid` 采用默认路径，不重复生成 `profiles/mobile-mid/game.pck`。

## 0.1.32 结果

0.1.32 的首次 Web 源码提交遇到 `WEB_BUILD_SOURCE_IDENTITY_FROZEN`，按 CLI 要求使用不变源码重试仍复现。之后平台完成了该 release 的技术登记，CDN 上也能读取 Web、macOS 和 Android 路径，但它没有成为当前 testing 或 public 指针，因此 0.1.33 作为新的完整构建继续验证。

## 本地移动构建

使用 SDK 1.5.33 和修复后的游戏 ID 完成本地三档构建

- `mobile-low` PCK 285,637,876 bytes
- `mobile-mid` PCK 301,650,724 bytes
- `mobile-high` PCK 371,923,476 bytes

三档 SHA-256 均与 `profile-delivery.json` 一致。客户端依赖检查、SDK 检查、WebRTC 原生依赖准备和服务端包检查均通过。服务端包检查结果为 `SERVER_PCK_OK`，PCK 约 14.5 MiB，服务端预设为 stripped。

## Web 运行验证

历史 public release `0.1.30` 的 Web 页面已实际进入第一章 HUD 和战斗场景，页面与 CDN 客户端均可加载

- 公开详情页 https://gamewave.neon-arcade.ai/games/g_c7deafff86c3
- public Web 客户端 https://static-s3.neon-arcade.ai/__gamewave/prod/games/g_c7deafff86c3/releases/r_5ae927434782/client/index.html

对 0.1.33 内测入口进行了两次加载和一次 Retry。资源准备页可以出现，但随后 GameWave 报告“Could not check the game version / The connection to the game service timed out”。这说明包体已可下载，当前 host/session provisioning 或测试入口服务仍未完成可玩性确认。

## 宣传材料

`/Users/kl/Downloads/Last-Train-Out-Promo-Kit.zip` 的宣传资源已经上传到 GameWave gallery revision 12，包含多比例封面、截图和 16:9、3:4、9:16 各一条视频。视频为用户提供的 Last Train Out 素材，未改写成 Kling 生成结果。上传前完成 faststart、完整解码和媒体清单检查。

## 仍未闭环的发布事项

- GameWave CLI 在当前会话受 `GAMEWAVE_TESTING_ONLY` 门禁约束，公开推广和提审命令被拒绝，必须通过 GameStudio「发布面板」完成正式公开
- GameStudio 本地服务和登录状态此前无法读取，桌面发布面板没有完成公开切换确认
- 0.1.33 内测入口仍出现游戏服务超时，尚未完成 hosted session 的实际进入
- 当前没有经过 `adb` 或 `simctl` 的真实 Android、iOS 实机验收
- 当前 release 没有 Windows 原生包，也没有 iOS 原生包
- `gamewave packs check` 仍提示资源分包声明未配置，这是体积优化建议，不代表当前包体上传失败
- Web capability 检查仍提示 `JavaScriptBridge.get_interface` 在受控 Web 模板中未验证，需在真实 Web 运行时复核受影响功能

本记录只把已回读的构建、CDN、Git 和运行结果写成事实，不把内测技术发布写成正式公开，也不把本地构建写成真机全平台通过。
