# 《冥票》动画首轮任务　P15 双敲

这是一份可独立转发的制作任务书。只处理序章的 P15，前后镜 P14 和 P16 只作衔接参照。请先确认你能读取哪些输入。只收到文字时交动作表、机位方案、验收计划和缺件，不虚构已经看过任何文件。获准制作且有源资产时，第一项交付是同一段动作的 147 帧灰模主观机位和固定侧视。

**一句话意图**　七号一时说不出话。他要用两下金属敲击告诉远处一个孩子，他还活着。

**判定方法**　关掉声音能数出两次敲击，闭眼能听出两次敲击，画面和声音同步时每次误差不超过 1 帧。最后一声之后身体能自然起身。任何多出的第三下都要返工。

## 全局要求

你是原创重甲科幻游戏《冥票》GRAVEFARE 的角色动画导演。战役名为《七号，归队》Last Train Out。主角杰克·沃德，呼号 Seven。南岸只剩他一人。灰线列车上的四十七名乘客需要他开路，其中一个孩子已经把他算作第四十八人。每个动作都要让观众逐渐看见，他从习惯留下断后，到愿意把自己也算进去。
>
先读取这一张镜头卡的 `id`、`type`、`dispatch`、`condition`、`access`、`opening_frame`、`performance`、`closing_frame`、`camera`、`markers`、`cue_ids`、`paths` 和 `acceptance`。把镜头类型、真实可用素材、缺件、不可改变的拍点和本次输出写在第一段。你没有读到的文件必须标“未提供”。不要把一个路径当作已经看过的参考。
>
如果委托方明确要求开工且提供了可用素材，按单镜卡制作第一轮样片。只委托写方案时，仅交执行文档。未经授权不调用付费服务、不覆盖游戏工程、不发布。若只拿到文字，交镜头清单、姿态表和缺件表即可。任何权限判断、支付面板和关卡状态由游戏与公司宿主负责。
>
遇到 `engine_capture_only` 时，只规划游戏内录制，列出真实关卡的取景、操作、触发、分档对照和验收表。不要生成仿实机视频、支付界面、付款结果或提前开门画面。
>
遇到 `continuous_film` 时，先接入完整母时轴，按要求截取本镜工作区间。`gameplay_capture` 规划实际游玩取材，角色表演预演另行标注。`optional_insert` 只交独立试剪，不向主线新增失去操作的片段。
>
七号服从项目原模型。锁定头盔、号码、肩甲左右、旧漆和铜边、身形、手套、武器挂点及持枪手。角色从支撑点发力，骨盆、胸、肩、肘、腕、指按因果运动。脚和手用目标空间约束，重甲保留惯性。摄影机只有在主体受力之后才允许反应。闭盔角色用动作和呼吸表达情绪。不靠变形静态图片表现三维动作。
>
视频为横屏 16∶9，审片 1920×1080 或更高，母版至少 2560×1440，恒定 30 fps，SDR Rec.709。声音、英文对白、字幕、镜头和效果分层。无字画面禁止直接生成文字、HUD、收费提示、品牌水印或未经授权的角色、标识、声音与音乐。留存可返修的骨骼、相机、材质和分层工程。
>
先交一个镜头。依次提交起始、预备、接触、回收及结束姿态，再提交主观机位、固定侧视、无材质运动小样和问题记录。给本镜标明待审，按委托范围决定后续批次。未获批准的镜头不得标记为过审。
>
用可复核的帧号报告问题。标注“源素材”“预演”“游戏采集”“待验证”。交付时附输入来源、实际所做、未完成、缺什么、证据路径和返修建议。禁止编造已生成的动画、帧率、平台授权、付款结果或审核记录。

## 相邻姿态与时序

- P14 前镜末帧　指节抬离发射键，准备敲击。
- P16 后镜首帧　撑地的前臂逐渐伸直。
- 声轨以原版 reply.wav 和经批准的对白为准。母时轴第 51.100 秒开始，准确击打点为 53.680 和 54.690 秒。局部帧号从零计数。第 54.740 秒只允许目镜画面回应。
- 首次审片请给接触点前后各两帧、前后镜叠合说明、源工程可用性与干净无字幕参考。人物必须基于可控三维骨架。

## 本镜条件和时轴

- 卡类型　`continuous_film`　·　`clean_plate_reference`
- 取材条件　试玩段。连续轨道分拍，沿原时间轴采样。跳过时终止表演并归还控制。
- 触发依据　艾莉要求敲两下
- 相关镜头　上文 P14，下文 P16。这只是叙事邻接，分线与随机交互以实际选择为准。
- 事件 `0`　连续演出。取材窗 51.100–56.000 秒。30 fps 帧区间 [1533, 1680)，共 147 帧。
- 复核点　按卡核对

## 动作、相机与声音

| 检查 | 任务 |
|---|---|
| 开头姿态 | 七号手套悬在金属护板上方 |
| 意图和受力 | 先听女孩把问题说完，53.68 秒落指并离板，54.69 秒第二次落指，再用前臂撑住。54.74 秒只出现视觉回显 |
| 交接姿态 | 两次受力后手背压稳，身体刚开始升起 |
| 相机 | 66° 主观，敲击仅带来很小的俯仰响应，禁止全屏推拉 |
| 光色 | 金属接缝高光随敲击移位，亮度稳定 |
| 特效 | 两次接触各自有接触阴影和几滴水，回显由引擎独立绘制 |
| 声音 | knockback 与 reply.wav 互不代替。两击相隔 1.01 秒，不能增加第三击 |
| 拒收依据 | 数波形和指节接触均为两次，源时刻 53680、54690 ms，54.74 秒静音 |

## 同步点

| 事件 | 时轴毫秒 | 局部毫秒 | 审片帧号 |
|---|---:|---:|---:|
| 第一敲 | 53680 | 2580 | 1610 |
| 第二敲 | 54690 | 3590 | 1641 |
| 只有面罩回显 | 54740 | 3640 | 1642 |

## 对白与原声

**child　·　knockback**　已绑定，核对原声

Still alive? If you can't talk, tap twice.
你还活着吗？说不了话就敲两下。

事件内 51100–56000 毫秒。对应源文件　`audio/rail_english/prologue/knockback.wav`。同一 cue 只播放一次。


## 双语工作指令

《七号，归队》原创重甲科幻场景，16∶9 横屏。连续镜头的动作参考，按原机位连续采样，禁止在分拍边界硬切。序章 · 南岸防线，147 帧审片窗，事件内第 51.100 至 56.000 秒。七号是南岸重甲守军，锁定 Ward 骨架、武器、盔甲轮廓和本镜左右关系。主观镜仅露实机能看到的部位。起帧，七号手套悬在金属护板上方。先听女孩把问题说完，53.68 秒落指并离板，54.69 秒第二次落指，再用前臂撑住。54.74 秒只出现视觉回显。落帧，两次受力后手背压稳，身体刚开始升起。66° 主观，敲击仅带来很小的俯仰响应，禁止全屏推拉。金属接缝高光随敲击移位，亮度稳定。两次接触各自有接触阴影和几滴水，回显由引擎独立绘制。用真实关节、受力与物体视差，避免拉伸、滑步、镜像和装备变形。画面无字幕、无 UI、无水印，不合成台词。

Last Train Out, South Bank. Original industrial science fiction, landscape 16:9. For motion reference within a continuous take, maintain camera and pose continuity across beat boundaries. Reference window 51.100–56.000 s on the local cue clock. Match Seven to the supplied Ward rig, helmet and rifle references. Preserve handedness. In first person show only visible body parts. In a fixed visor view lift one armored knuckle over metal. Wait for the child’s question. Touch and release at local 2.58 seconds, then at 3.59 seconds, exactly two contacts. The forearm takes the weight after the second. Keep water displacement small and synchronized. Use articulated weight, stable contact and real parallax. No mirrored staging, morphing, baked captions, UI, logos, voice or music.

## 允许核对的来源

以下为仓库相对路径。旧参考只供确认环境。完整校验值见 `shots/sources.csv`。

- 基线　南岸实机，Ward、Finn 和持枪点　`game/induction/FrontLine.tscn`　48e57003972c
- 基线　名单、民用频道、双敲时标　`game/induction/visor_telemetry.gd`　52df34f9b337
- 基线　手指分段及受力点　`game/seven/harness/HandRig.tscn`　019fb6626c47
- 基线　Rail/Knock 实际绑定，禁止用同名台词推断　`audio/field_takes/reply.wav`　fd49d01a1600
- 基线　芬恩走位、肩带色、射击时刻和断线　`game/induction/front_line.gd`　b87a3783713b
- 旧版参考　旧实录水面位置，序章时标以当前脚本为准　`export/GRAVEFARE-20261222/Stills/02-South-Bank.jpg`　61da85c225ed
- 基线　Ward、Finn 共用的骨骼母体，区分实例与肩带　`assets/models/V2-MARINE/V2-MARINE.tscn`　a306060ea4df
- 基线　近景盔体与面罩结构　`game/seven/helm/Head.tscn`　8d07ad2c37d7
- 旧版参考　独立渲染的头盔色形参考，离线包可缺　`export/GRAVEFARE-CG-01-02/models/helmet.png`　e5d18e448360
- 旧版参考　头盔侧面旧渲染，离线包可缺　`export/GRAVEFARE-CG-01-02/models/profile.png`　c030ef16e607
- 基线　序章、终章与控制权切换　`game/induction/orders.gd`　8a20e7e16305

## 逐镜验收

| 编号 | 可测要求 | 必交证据 |
|---|---|---|
| S01　身份 | 七号的头盔、护肩、七号标记、持枪手和武器挂点与批准稿相同。左右互换、突然露面、手指增减、号码跳变出现一次即返修 | 同比例参考与本镜首、中、尾三帧。遮挡前后各补一帧 |
| S02　运动 | 每个受力动作可指认预备、冲量、接触与恢复。固定脚在接触局部坐标中漂移不超过 1 cm。移动地面按其本地坐标量 | 带脚底轨迹的正侧视和根节点曲线。镜头抖动不能充当动作 |
| S03　手与道具 | 近景刚性接触的目标间距绝对值不超过 3 mm。持续握持漂移不超过 5 mm。肉眼能见的穿透、枪托离肩或手指悬空必须修 | 接触全程逐帧叠合，关键帧前后各 2 帧和局部标尺。柔体接触单列压缩形变 |
| S04　机位 | 相邻镜头动作方向和视线连续。第一人称交还控制时相机与实际眼位差不超过 2 cm、方向差不超过 1°，不得瞬移或丢输入 | 交还控制前后各 10 帧叠合、相机数值、第一发输入和实际响应 |
| S05　时间稳定 | 每个镜头 1 倍速、0.25 倍速和逐帧过三遍。装甲高光、号码、缝线、水面反射不漂移。无未设计的重复帧、边缘撕裂或噪点跳动 | 问题首末帧号、同机位复渲对比、被批准的停顿表 |
| S06　光影 | 以轮廓、握把、面罩和身后目标四处为检查区。关闭后处理仍能分清主体。除批准发光点外，手和标记不能连续两帧失去结构 | 原始渲染和最终调色同帧、亮度波形、两档亮度手机照片 |
| S07　声音 | 金属接触与瞬态对应误差不超过 1 帧。双敲两次间距 1.010 秒，按音频原时码核查。台词不重复，头盔滤镜旁路可辨识同一人 | 干声、湿声、总混、两次波形落点和两种设备试听记录 |
| S08　字幕 | 默认英文。独立 UTF-8 字幕，最多 2 行，建议每行不超过 42 个英文字符，常规对白目标不超过 17 字符每秒。不得遮住任务目标和准星 | 最长句、最短句、两个说话人切换和屏幕缺口截图。短促喊声例外逐条说明 |
| S09　连续性 | 同一窗框缺口、座位、包带、手、枪口与水线在可解释的时间里变化。不能把两条互斥路线接成同一场表演 | 道具清单、俯视图、前镜尾帧与本镜首帧并列 |
| S10　原创与来源 | 资产、录音、演员、字体、音乐和外部素材逐项确认授权范围。未获授权的声音克隆、现成游戏角色、商标、台词与生成水印均退回 | 名称、来源、许可、授权用途、负责人和日期 |

**测量口径**　3D 接触误差在对应物体局部坐标测量，取最大值。只有平面成片时提交放大到 200% 的动图或连续帧并标“缺三维证据”。主观片段没有可信的三维测量时，不得填入猜测的毫米数。

## 回交格式


```text
作品与镜号　GRAVEFARE / P15
版本与任务　v001 / 文字方案、灰模、预演、精修或复核
本轮状态　待资料、待审、返修或候选交付
批准范围　已批准动作、允许使用的素材，以及仍未批准的部分
读到的来源　每项列文件名、版本、授权用途和散列
未读到的来源　按影响写明缺口和可先做的工作
动作表　起点、预备、接触、分离、回稳、交接的帧号
拍摄表　机位、视角、运动轴、景深、接触与遮挡
声音表　cue_id、波形落点、录音状态和处理要求
输出物　路径、实际帧数、画面规格、声音规格、版本与差异
验收　按 S01 至 S10 逐条给结论和证据，缺证据写待验
待修问题　严重级、起止帧、预期修正、责任人、回归范围
下一步　一次只建议一个需要批准的决定
```


## 镜头卡数据

以下内容是对接工具可以直接读取的同一镜头。

```json
{
  "id": "P15",
  "section": "P",
  "section_zh": "序章 · 南岸防线",
  "section_en": "South Bank",
  "title": "两次敲击",
  "sequence": "0",
  "type": "continuous_film",
  "layer": "连续演出分拍",
  "clock": "fixed_film",
  "clock_label": "连续演出",
  "access": "free",
  "trigger": "艾莉要求敲两下",
  "condition": "连续轨道分拍，沿原时间轴采样。跳过时终止表演并归还控制。",
  "in_ms": 51100,
  "out_ms": 56000,
  "duration_ms": 4900,
  "frame_in": 1533,
  "frame_out_exclusive": 1680,
  "frame_count": 147,
  "markers": [
    {
      "event_ms": 53680,
      "local_ms": 2580,
      "event_frame": 1610,
      "label": "第一敲"
    },
    {
      "event_ms": 54690,
      "local_ms": 3590,
      "event_frame": 1641,
      "label": "第二敲"
    },
    {
      "event_ms": 54740,
      "local_ms": 3640,
      "event_frame": 1642,
      "label": "只有面罩回显"
    }
  ],
  "cue_ids": [
    "knockback"
  ],
  "opening_frame": "七号手套悬在金属护板上方",
  "performance": "先听女孩把问题说完，53.68 秒落指并离板，54.69 秒第二次落指，再用前臂撑住。54.74 秒只出现视觉回显",
  "closing_frame": "两次受力后手背压稳，身体刚开始升起",
  "camera": "66° 主观，敲击仅带来很小的俯仰响应，禁止全屏推拉",
  "lighting": "金属接缝高光随敲击移位，亮度稳定",
  "effects": "两次接触各自有接触阴影和几滴水，回显由引擎独立绘制",
  "sound": "knockback 与 reply.wav 互不代替。两击相隔 1.01 秒，不能增加第三击",
  "acceptance": "数波形和指节接触均为两次，源时刻 53680、54690 ms，54.74 秒静音",
  "asset_ids": [
    "shore",
    "visor",
    "glove",
    "taps",
    "six",
    "oldshore",
    "marine",
    "heada",
    "herohead",
    "profile",
    "wiring"
  ],
  "paths": [
    "game/induction/FrontLine.tscn",
    "game/induction/visor_telemetry.gd",
    "game/seven/harness/HandRig.tscn",
    "audio/field_takes/reply.wav",
    "game/induction/front_line.gd",
    "export/GRAVEFARE-20261222/Stills/02-South-Bank.jpg",
    "assets/models/V2-MARINE/V2-MARINE.tscn",
    "game/seven/helm/Head.tscn",
    "export/GRAVEFARE-CG-01-02/models/helmet.png",
    "export/GRAVEFARE-CG-01-02/models/profile.png",
    "game/induction/orders.gd"
  ],
  "dispatch": "clean_plate_reference",
  "prompt_zh": "《七号，归队》原创重甲科幻场景，16∶9 横屏。连续镜头的动作参考，按原机位连续采样，禁止在分拍边界硬切。序章 · 南岸防线，147 帧审片窗，事件内第 51.100 至 56.000 秒。七号是南岸重甲守军，锁定 Ward 骨架、武器、盔甲轮廓和本镜左右关系。主观镜仅露实机能看到的部位。起帧，七号手套悬在金属护板上方。先听女孩把问题说完，53.68 秒落指并离板，54.69 秒第二次落指，再用前臂撑住。54.74 秒只出现视觉回显。落帧，两次受力后手背压稳，身体刚开始升起。66° 主观，敲击仅带来很小的俯仰响应，禁止全屏推拉。金属接缝高光随敲击移位，亮度稳定。两次接触各自有接触阴影和几滴水，回显由引擎独立绘制。用真实关节、受力与物体视差，避免拉伸、滑步、镜像和装备变形。画面无字幕、无 UI、无水印，不合成台词。",
  "prompt_en": "Last Train Out, South Bank. Original industrial science fiction, landscape 16:9. For motion reference within a continuous take, maintain camera and pose continuity across beat boundaries. Reference window 51.100–56.000 s on the local cue clock. Match Seven to the supplied Ward rig, helmet and rifle references. Preserve handedness. In first person show only visible body parts. In a fixed visor view lift one armored knuckle over metal. Wait for the child’s question. Touch and release at local 2.58 seconds, then at 3.59 seconds, exactly two contacts. The forearm takes the weight after the second. Keep water displacement small and synchronized. Use articulated weight, stable contact and real parallax. No mirrored staging, morphing, baked captions, UI, logos, voice or music."
}
```
