# Last Train Out 交接复核

复核时间：2026-12-29（北京时间）
游戏 ID：`g_c7deafff86c3`
当前仓库基线：`main` / `71dfdd82e7303267c8eb6a5475d9558b29e9d308`

## 1. Git 交接分支

三条远端分支均已通过 `git fetch origin --prune` 接收，远端引用存在，未发现缺失分支。

| 分支 | 实际提交 SHA | 交接内容 | 当前处理 |
| --- | --- | --- | --- |
| `origin/handoff/last-train-out-covers` | `a0bb42cbcae8b2a46349ccb43ba6d360b9601e00` | 五比例商店封面与上传说明 | 已读取 README，已上传封面 |
| `origin/handoff/last-train-out-035` | `a34b9aa67cd9ac64dc94a55eeb90eb4ac7373356` | SDK 1.5.39、资源分包、结算修复、自适应 UI、本地化及 LFS 归档 | 作为主要工程候选，暂未合并 |
| `origin/handoff/last-train-out-main-local` | `c67c7ce0f24b0fd5f956007e47dbd9ade110b99c` | 本地主线命名、封面、自适应 UI 与回归验证 | 作为独立修改来源，暂未合并 |

当前工作区的本地修改已保留，未重置或覆盖：

- `project.godot`
- `tuning/game_tuning.gd`
- `docs/execution/CG-1223/GRAVEFARE/SC02/F04L-F05H/v001/review/F04L-F05H_v001_play_副本.mp4`

## 2. 五比例封面

已完整读取 `docs/handoff/Last-Train-Out/README.md` 并解压交接 ZIP。

ZIP SHA-256：`df3f8537554b4bbe7ca0af866b7fcd4e546f48e349cc4d683347455aaca983c3`

五张源图均已逐张检查，标题均为 `LAST TRAIN OUT`，未发现旧标题 `GRAVEFARE`：

- 16:9：1920×1080
- 3:4：1080×1440
- 1:1：1080×1080
- 9:16：1080×1920
- 4:3：1440×1080

## 3. GameWave 上传结果

使用官方 CLI 1.2.43 和当前有权限的创作者账号完成封面替换。操作只更新封面，没有构建游戏、修改游戏 ID、切换公开指针或改变可见性。

| 版本 | Release ID | 渠道 | 上传资产 ID | 结果 |
| --- | --- | --- | --- | --- |
| 公开版 0.1.34 | `r_1596e87da56e` | public | `a_c3ff5abb2e1f` | 五张封面已激活 |
| 内测版 0.1.35 | `r_6c85beaf6f34` | testing | `a_bacb8c9c2937` | 五张封面已激活 |

封面复核：

- 两个 release 的 `cover check` 均返回 `ready: true`
- 五个比例全部返回 `ready`
- 在线 `cover pull` 已回读五张封面和原有 `icon_1_1`
- 回读图片标题为 `LAST TRAIN OUT`
- 独立头盔游戏图标仍为原图
- 现有宣传视频和截图未修改

## 4. 当前发布状态

- 游戏 ID：`g_c7deafff86c3`
- 公开当前版本：0.1.34，`r_1596e87da56e`
- 内测当前版本：0.1.35，`r_6c85beaf6f34`
- 公开版：`formal_stage=published`、`technical_status=published`、`public_current=true`
- 内测版：`technical_status=published`、`testing_current=true`
- 两个版本均无高风险标记，当前 review findings 为空
- 本次操作未创建新 release，也未改变公开状态

## 5. Git LFS 复核

已执行 Git LFS 对象检查。当前仓库对象检查返回 `Git LFS fsck OK`。

当前 `main` 的 pointer 检查仍返回多条 `unexpectedGitObject`。这些路径在当前 `main` 中是完整二进制，在 `handoff/last-train-out-035` 中改为 LFS pointer。定点检查确认 035 分支中的两段音频和小队图标 pointer 均为 canonical pointer，示例包括：

- `tools/seven/score_sources/234849.mp3`
- `tools/seven/score_sources/235332.mp3`
- `ui/icons/squad/atlas.png`
- `ui/icons/squad/arrow.png`

因此对象存储完整，风险集中在是否要把 035 的 2 段音频和 33 张图标执行到当前主线的指针迁移。这个迁移会影响 35 个二进制路径，当前未执行。

## 6. 工程合并风险与建议

三个交接分支没有直接合并。

- `last-train-out-covers` 只有封面交接文件，封面已经独立完成线上更新，不需要为了封面合并整条分支。
- `last-train-out-035` 相对当前 `main` 有 265 个文件变化，包含 SDK 1.5.39、入口和会话脚本、资源分包工具、HUD 自适应、触控、测试、文档，以及 35 个 LFS 指针迁移文件。它是主要工程候选，但与现有 `project.godot`、`manifest.json`、`client/`、`game/hud/`、`localization/` 和 `tools/` 有重叠，直接合并冲突风险高。
- `last-train-out-main-local` 相对当前 `main` 有 182 个文件变化，包含命名、封面、自适应界面、本地化、字体布局、入口预热和回归验证。它与 035 在入口、HUD、本地化和工具路径上有重复修改。

推荐方案：

1. 以 `last-train-out-035` 的 SDK 1.5.39 和资源分包改动作为候选基线，先做文件级冲突清单和构建验证。
2. 将 `last-train-out-main-local` 中独立的本地化、字体布局、入口预热和回归测试逐项对照后选择性移植。
3. 排除已经在当前主线存在的命名和封面重复修改。
4. 将 35 个 LFS 指针迁移单独作为一个可回滚步骤，在确认对象和构建链路后再执行。
5. 在得到合并确认前，不合并任何交接分支，不覆盖当前本地修改。
