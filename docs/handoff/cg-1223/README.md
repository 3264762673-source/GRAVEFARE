# 《冥票》七号，归队　CG 制作与验收交接

**先看 [30 页执行手册](GRAVEFARE-CG-Manual.pdf)**　[可编辑 Word](GRAVEFARE-CG-Manual.docx)　[按镜号查分镜](shots/index.html)　[逐镜文字版](shots/shotbook.md)

**转发给动画 AI**　直接取 [首轮派工单](AI-START.md)。这份文件合并了总要求、P15 动作时轴、原始参考定位和验收表。其他镜头可以从 [78 份单镜单](briefs/README.md) 选取。发送时附获准分享的实际参考，文件路径本身不能代替素材。游戏工程、账号资料和付费信息不必交给动画执行方。

**转发给关卡与平台**　取 [GameWave 接入方案](04-gamewave.md)、[低阀收尾](briefs/F06L.md)、[高阀收尾](briefs/F06H.md) 和 [16 项联调表](forms/03-gate-tests.csv)。第一章免费，第二章关完双阀，完整看完 1.36 秒反馈后再由公司平台判定。只有确认有游戏权限才进入冷却和下一段剧情。

## 手册目录

| 页码 | 内容 | 用途 |
|---|---|---|
| 03–08 | [导演补镜单](01-direction.md) | 五章故事、双敲、女孩让座和最后一次点名 |
| 09–13 | [动画制作流程](02-production.md) | 首轮样本与 12 项工序、制片责任、资产和返修 |
| 14–17 | [验收矩阵](03-acceptance.md) | 六轮审片、十项逐镜标准、声音、字幕与手机表现 |
| 18–22 | [GameWave](04-gamewave.md) | 试玩边界、按钮文案、权限状态、异常恢复及工程入口 |
| 23–26 | [动画 AI 任务书](05-ai-brief.md) | 总口令、双语示例、提交模板和后续分工 |
| 27–30 | [联调状态与复验](06-verification.md) | 已有本地证据、阻止发行的问题和待验项目 |

## 排期和记录

- [镜头追踪表](forms/01-shot-tracker.csv) 逐镜分配负责人、版本与复核状态。
- [配音清单](forms/02-casting.csv) 先列 12 条待补录，再列 25 条候选。已绑定的 25 条也要核对字头和尾音。
- [游戏准入回归](forms/03-gate-tests.csv) 与 [逐镜审片记录](forms/05-shot-review.csv) 需填真实结果和证据。每一版复制一份，保留上一次意见。
- [返修单](forms/04-defects.csv) 提供示例，正式填表前删除示例行。
- [分镜原始数据](shots/shots.json)、[台词](shots/cues.csv)、[同步点](shots/markers.csv)、[来源定位](shots/sources.csv) 供工具读取。
- [技术质检说明](qc/README.md) 和 [旧预演的负例报告](qc/example-preview.json) 用来解释如何判定。旧的 36 秒静帧预演没有通过本次的母版标准。

## 使用范围

先完整解压，再打开 `shots/index.html`，离线可读。Word 版使用 Noto Sans SC。不同设备的字体替换可能改变换页，固定版式以 PDF 为准。表格为含 BOM 的 UTF-8 CSV。

文档包内没有游戏包体、支付凭据、工程脚本、新 CG 成片或完整模型库。七张内嵌旧参考图用于辨认地点。文中的素材路径以项目根目录为起点，验收脚本保留在项目的 `docs/handoff/cg-1223/` 下。基线 `6849d8f7` 之外的本地试写文件在来源表里标为 `this_iteration`。交给另一台机器前需核实工作副本和实际资源版本。已有本地记录不能证明正式服具备付费能力。
