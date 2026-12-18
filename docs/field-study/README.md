# 钟楼断讯 · 从玩法到画面

[夜巡版试玩、画面对照与验收结果](night-watch.md)　·　[上一版验收结果](report.md)

**第一关的设计目标**　出发时看得见被切断的路。遇敌时能用一个姿势读出威胁。清场以后能从装置的变化找到出路。每次近身接触都应当让玩家感觉自己夺回了空间。手机横屏优先，保留原战役、原控制和存档。

## 这条路线从哪里来

1. **从迷宫到空间选择。** [Ars Technica 的 FPS 史](https://arstechnica.com/gaming/2016/02/headshot-a-visual-history-of-first-person-shooters/)梳理了 1970 年代 Maze 与 Spasim 两条早期线索，以及 1992 年 Wolfenstein 3D 对迷宫与密室的利用。我们在第一眼就给出被切断的中轴和左侧绕行线索，走廊转角承担视线管理。
2. **从走廊到可以横移的遭遇。** [The Level Design Book 的遭遇设计史](https://book.leveldesignbook.com/culture/unfinished-pages/history-encounter-design)把 1993 年 Doom 联系到俯视街机的走位传统。先画出可躲避威胁的空地，随后混入方向和速度不同的敌人。把两条压力线分时投放，避免让一群敌人在同一个像素位置排队。
3. **让接近敌人有价值。** [id Software 的 GDC 讲座](https://www.gdcvault.com/play/1024940/Embracing-Push-Forward-)讨论 2016 年的主动进攻和资源循环。钟楼教学只引入近战回甲，先让玩家做出决定，再用视听变化证实收益。
4. **把规模和个人读招拆开。** [Saber 访谈](https://store.epicgames.com/en-US/news/warhammer-40000-space-marine-2-interview-tim-willits)说明从 World War Z 延续到 Space Marine 2 的群体与个体行为，[团队的设计稿](https://news.xbox.com/en-us/2024/05/23/space-marine-2-will-forge-you-into-a-soldier/)说明空间、声音与力量感的关系。选取其重量、短促示范与复习节奏。本作是原创的单人第一人称关卡，同屏活敌上限 7，避免在手机视野里复刻第三人称大军团。
5. **工作流的演变。** 早期的怪物摆位着重战斗空间，脚本遭遇又引入顺序和条件。现代[关卡制作流程](https://book.leveldesignbook.com/process/overview)把灰盒试玩、脚本、环境美术和灯光分开迭代。这里先以现成可玩地图作为灰盒基线，再定轮廓、预警、材质、光照和声画反馈。每轮用同一条自动路线取证。该流程是本项目综合选择，无法归到一个发明人。

## 研究和制作入口

- [心理学和符号学](perception.md)与[动画、打击、关卡教程](craft.md)提出可检验的假设。
- [ArtStation 与 itch 取材](art-direction.md)列出建筑和生物设计的参考、原作者以及素材使用边界。
- [可运行的 Skill](skills/belfry-fps/SKILL.md)和[五款商业作品对照卡](skills/belfry-fps/references/design.md)把决策和反例绑定。Steam 只核对公开产品信息和可见评价，以开发者说明补足。没有借此声称实际游玩、销量或手机端效果。
- [验收交接记录](handoff.md)保存原始样本、量化口径和 21 岗协作计划。教学关早期样本已冻结于 `tmp/oath/baseline/early-field`。项目修改前的可恢复归档在 `tmp/oath/baseline/playable.tar`。
- [动作状态与演出设计](motion.md)、[四类怪物的动作预警](telegraphs.md)和[波次与打击参数](balance.md)记录具体实现。
- [工具与安装记录](tools.md)列出开源项目、技能和两个本机 MCP 服务。[迭代日志](iterations.md)保留失败样本和修正经过，[本机验收报告](report.md)给出可复现的测试口径与交付限制。

## 发给制作组的决定

保留 13 条实战指令，通过 4 种不同剪影、同一套铜环、每种动作不同的预备节奏和少量定向局部光改善可读性。先处理方向与闪避键重叠、升桥字幕矛盾、后门状态提前和中心遮挡。批准在独立场景制作和验证，不影响旧战役。尚无真人盲测和手机真机性能结论。
