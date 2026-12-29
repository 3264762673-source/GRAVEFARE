# Last Train Out（《冥票》）GameWave 发布与平台复核记录 · 2026-12-29

## 当前名称

- 项目显示名和英文默认名为 `Last Train Out`
- 简体中文名为 `七号，归队`
- 繁体中文名为 `七號，歸隊`
- GameWave 游戏 ID 为 `g_c7deafff86c3`
- Git 项目绑定 key 为 `brainrot-exe`

## Git 状态

- `main` 已推送并与 `origin/main` 同步，领先和落后均为 0
- 报告提交 `a1b2b07a` 已推送，`main` 与 `origin/main` 当前同步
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
- 构建完成时先成为受邀内测指针 `testing_current=true`
- 随后使用已安装的 GameWave CLI 1.2.43 直接执行公开切换
- 公开操作 `7adb4d7e-43d5-412b-aa21-5d6fcf0171a0` 已确认
- 当前回读为 `public_current=true`、`testing_current=true`、`formal_stage=published`
- 公开详情页为 https://gamewave.neon-arcade.ai/games/g_c7deafff86c3
- 内测入口为 https://gamewave.neon-arcade.ai/playtests/g_c7deafff86c3

已核对 CDN 资源，以下路径均返回成功响应并具备内容长度

- Web `client/index.html` 与 `client/index.pck`
- macOS ARM64 `client/native/macos-arm64/game.pck`
- Android ARM64 默认包 `client/native/mobile-arm64/game.pck`
- Android `mobile-low` `client/native/mobile-arm64/profiles/mobile-low/game.pck`
- Android `mobile-high` `client/native/mobile-arm64/profiles/mobile-high/game.pck`
- Server Pack `server/server.pck`

0.1.33 的发布清单显式登记了 macOS ARM64 原生包。移动端默认包、low 和 high 包也实际存在于 CDN。`mobile-mid` 采用默认路径，不重复生成 `profiles/mobile-mid/game.pck`。


## 0.1.34 当前正式公开

- release `r_1596e87da56e`
- job `512c0303-3476-405c-bf5a-9d917ce7fca9`
- 技术发布 operation `a2bd48ee-1bf6-495c-bdab-74d043d609bc`
- request `194818d0-c0e3-5acc-83b1-d18dd591768e`
- 269/269 个文件发布并校验成功，状态为 `SUCCEEDED / VERIFIED`
- 公开切换 operation `698c7876-6f7f-4f3f-a433-c9c0cf40e8cc` 已成功
- 当前回读为 `formal_stage=published`、`technical_status=published`、`testing_current=true`、`public_current=true`、`high_risk=false`、`findings=[]`
- 当前公开客户端地址为 https://static-s3.neon-arcade.ai/godot-pck-prod/g_c7deafff86c3/r_1596e87da56e/client/index.html

0.1.34 的 CDN 资源核对结果如下，HTTP 206 表示可读取，移动中档使用默认路径

- Web `client/index.html`，2043 bytes
- Web PCK `client/index.pck`，370,026,728 bytes
- macOS ARM64 `client/native/macos-arm64/game.pck`，371,922,356 bytes
- Windows x86_64 `client/native/windows-x86_64/game.pck`，371,922,372 bytes
- Android ARM64 默认中档 `client/native/mobile-arm64/game.pck`，301,650,660 bytes
- Android `mobile-low`，285,637,812 bytes
- Android `mobile-high`，371,923,476 bytes
- Server Pack `server/server.pck`，15,161,732 bytes
- `profiles/mobile-mid/game.pck` 返回 404，符合中档复用默认路径的配置

0.1.34 的构建能力仍只提供 `macos-arm64`、`windows-x86_64` 两个原生目标，移动档位以 `mobile-arm64` 资源包提供。当前没有 iOS 原生目标。

## 0.1.32 结果

0.1.32 的首次 Web 源码提交遇到 `WEB_BUILD_SOURCE_IDENTITY_FROZEN`，按 CLI 要求使用不变源码重试仍复现。之后平台完成了该 release 的技术登记，CDN 上也能读取 Web、macOS 和 Android 路径，但它没有成为当前 testing 或 public 指针，因此 0.1.33 作为新的完整构建继续验证。

## 本地移动构建

使用 SDK 1.5.33 和修复后的游戏 ID 完成本地三档构建

- `mobile-low` PCK 285,637,876 bytes
- `mobile-mid` PCK 301,650,724 bytes
- `mobile-high` PCK 371,923,476 bytes

三档 SHA-256 均与 `profile-delivery.json` 一致。客户端依赖检查、SDK 检查、WebRTC 原生依赖准备和服务端包检查均通过。服务端包检查结果为 `SERVER_PCK_OK`，PCK 约 14.5 MiB，服务端预设为 stripped。

## Web 运行验证

公开指针已经切换到 0.1.34，公开详情页和 CDN 客户端地址保持可访问。此前 public release `0.1.30` 的 Web 页面曾实际进入第一章 HUD 和战斗场景。

- 公开详情页 https://gamewave.neon-arcade.ai/games/g_c7deafff86c3
- 当前 public Web 客户端 https://static-s3.neon-arcade.ai/godot-pck-prod/g_c7deafff86c3/r_1596e87da56e/client/index.html

公开 0.1.33 后进行了初次加载和一次 Retry。随后对当前公开 0.1.34 入口进行了复核。资源准备页可以出现，但随后 GameWave 报告“Couldn’t start the game”。错误详情为 `WEB_REGION_FAILED`，`operation=region-selection`，`failure=timeout`，`reason=REQUEST_TIMEOUT`，`stage=web_host`。这说明 CDN 包体可下载，当前 host/session region 调度仍未完成可玩性确认。

## 宣传材料

`/Users/kl/Downloads/Last-Train-Out-Promo-Kit.zip` 的宣传资源已经上传到 GameWave gallery revision 12，包含多比例封面、截图和 16:9、3:4、9:16 各一条视频。视频为用户提供的 Last Train Out 素材，未改写成 Kling 生成结果。上传前完成 faststart、完整解码和媒体清单检查。

## 仍未闭环的发布事项

- 项目 shim 会强制设置 `GAMEWAVE_TESTING_ONLY=1`，因此 shim 命令只能发布内测。改用已安装的 GameWave CLI 1.2.43 后，0.1.34 已完成正式公开切换
- GameStudio 本地服务和登录状态此前无法读取，桌面发布面板没有完成操作，但不再阻挡公开指针
- 公开 Web 入口仍出现 `WEB_REGION_FAILED`，尚未完成 hosted session 的实际进入
- 当前没有经过 `adb` 或 `simctl` 的真实 Android、iOS 实机验收
- 当前 release 已包含 Windows x86_64 原生包，但仍没有 iOS 原生包
- `gamewave packs check` 仍提示资源分包声明未配置，这是体积优化建议，不代表当前包体上传失败
- Web capability 检查仍提示 `JavaScriptBridge.get_interface` 在受控 Web 模板中未验证，需在真实 Web 运行时复核受影响功能

已提交平台反馈 `00e34fd2-0b74-4940-9b6f-d67f44b54e9a`，标题为“Public 0.1.33 Web host region selection times out”，状态为 open。该问题在 0.1.34 公开入口复核时仍表现为连接重置，尚未得到 hosted session 实际进入证明。

本记录只把已回读的构建、CDN、Git 和运行结果写成事实。0.1.34 已正式公开，但 Web 主机区域调度和真实 Android、iOS、Windows 设备验收仍未闭环，因此不把当前状态写成全平台实机通过。
