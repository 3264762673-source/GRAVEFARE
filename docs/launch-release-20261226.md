# GRAVEFARE 发布交付记录 · 2026-12-26

## 已准备

- GitHub 已抓取，当前本地主分支保留未推送提交，工作区已有提交不被覆盖
- 当前工作区已做可恢复备份，包含 Git bundle、工作树 patch 和未跟踪素材归档
- GameWave 五种封面检查通过
- 项目内原生 30 秒宣传片、英文字幕、12 张 1440p 剧照、中英文宣传稿和社交文案已打包
- `export/GRAVEFARE-Promo-Kit-20261226.zip` 已生成并写入 SHA-256
- CG 主导 PV 已生成于 `export/GRAVEFARE-Promo-Kit-20261226/video/GRAVEFARE-PV-CG-30s.mp4`，并重新打包为 `export/GRAVEFARE-Promo-Kit-20261226-CG-PV.zip`
- Apple silicon Mac 本地试玩包和此前验证的 Web ZIP 仍保留在 `export/GRAVEFARE-Native-CG/`
- GameWave 0.1.1 本地发布构建已生成于 `/Users/kl/Documents/GRAVEFARE-release-0.1.1/`，包含 Web 客户端、macOS ARM64 客户端和专用服务器包

## 线上状态

GameWave CLI 已更新到 1.2.38 并使用生产服务。发布命令已完成源项目打包和上传准备，但生产服务返回 `AUTH_INVALID`，没有创建可发布的 request。CLI 登录流程已发起到工作邮箱，验证码仍未输入，因此无法继续绑定游戏、等待平台构建、提交公测或公开推广。

本地材料准备完成不代表线上发布成功。收到平台回执前，不把本地包标成已上线。

Kling 4.5 生成在本轮被 Kling 网页端交互登录挡住，CG 主导 PV 使用项目内 CG 母版完成，没有把本地合成冒充成 Kling 生成结果。

## 已知告警

- Web capability checker 报告 `game/greyline/quality/web_programs.gd:55` 使用的 `JavaScriptBridge.get_interface` 在受控 Web 模板不可用，该路径需要平台 API 或实机 Web 验证。
- 发布构建因本机缺少 fontTools/Brotli 跳过可选字体优化，保留原字体资源并完成其余导出检查。
