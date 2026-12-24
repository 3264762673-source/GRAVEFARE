# 七号，归队 · 逐镜头制作单

[使用说明](README.md)　·　[离线审片台](index.html)　·　[逐镜表](shots.csv)　·　[音画表](cues.csv)　·　[同步点](markers.csv)　·　[资产索引](sources.csv)　·　[AI 任务数据](shots.json)

本稿含完整结局。78 张工单服务于七段剧情。P 与 R 是连续镜头分拍，B、F、Y、D、E 是可中断的实机取材和独立预演。替代路线不能首尾拼接。以下秒数从各自事件起算，30 fps 帧号只供审片，右端点不占帧。

## 路线速查

高阀先关走 F04H → F05L → F06L。低阀先关走 F04L → F05H → F06H。F06 由引擎独立执行，收束后复位镜头，将准入判断交给宿主。等待时长不计入镜头。仅在准入成功后进入 F07。

先扳西道岔使用 Y03W，先扳东道岔使用 Y03E。D06 只给主动打开手记的人看。E02 直达与走配重两条路线分别录。R 组为内部剧透素材。

| 章节 | 工单 | 明确要讲什么 |
|---|---:|---|
| [序章 · 南岸防线](#part-P) | 17 | 先见队伍，再只剩七号自己的呼吸。 |
| [第一章 · 钟楼断讯](#part-B) | 10 | 七号给列车开路，艾莉第一次把他算进去。 |
| [第二章 · 炉心截流](#part-F) | 14 | 机械冲击由真实阀门触发。获准后，第一次看见有人留给七号的空位。 |
| [第三章 · 冲出南货场](#part-Y) | 8 | 用小邮车恢复铁路供电。七号学会用一句玩笑纠正数字。 |
| [第四章 · 最后的值班员](#part-D) | 10 | 沿着工具、齿轮和筒推断前一个人的选择。隐藏真相留给主动阅读的人。 |
| [第五章 · 破晓](#part-E) | 13 | 同一句左边，第一次指向危险，这次指向回家的门。 |
| [终章 · 第四十八名乘客](#part-R) | 6 | 给七号留出自己答到的空白，把最后一次转头交给窗外的光。 |

## 如何读每一拍

台词条目列出整句，哪怕画面只用它的开头或结尾。以 cue_id 去重，同一段声音不能按镜头重新起播。讲故事的名字和既有镜头调度分开核对。第一、二章的列车或车窗字样不代表已经拍到相应特写。

<a id="part-P"></a>

## 序章 · 南岸防线 · South Bank

先见队伍，再只剩七号自己的呼吸。

场景　`game/induction/FrontLine.tscn`　·　触发依据　`game/induction/front_line.gd`

| 卡号 | 取材内容 | 事件或取材窗 | 时长 | 用途 |
|---|---|---|---:|---|
| [P01](#shot-P01) | 海面对着守军 | 0 | 3.120 s | 连续演出分拍 |
| [P02](#shot-P02) | 贴肩跟步 | 0 | 2.410 s | 连续演出分拍 |
| [P03](#shot-P03) | 接住视线 | 0 | 1.470 s | 连续演出分拍 |
| [P04](#shot-P04) | 还能守住 | 0 | 3.960 s | 连续演出分拍 |
| [P05](#shot-P05) | 一击失明 | 0 | 2.840 s | 连续演出分拍 |
| [P06](#shot-P06) | 听见自己的气息 | 0 | 4.250 s | 连续演出分拍 |
| [P07](#shot-P07) | 伸手够不到 | 0 | 5.350 s | 连续演出分拍 |
| [P08](#shot-P08) | 第六个静默 | 0 | 6.000 s | 连续演出分拍 |
| [P09](#shot-P09) | 请求接应 | 0 | 5.060 s | 连续演出分拍 |
| [P10](#shot-P10) | 空白也要演 | 0 | 2.540 s | 连续演出分拍 |
| [P11](#shot-P11) | 第二次无人应答 | 0 | 4.400 s | 连续演出分拍 |
| [P12](#shot-P12) | 陌生信号 | 0 | 2.700 s | 连续演出分拍 |
| [P13](#shot-P13) | 重新有人说话 | 0 | 3.200 s | 连续演出分拍 |
| [P14](#shot-P14) | 四十七 | 0 | 3.800 s | 连续演出分拍 |
| [P15](#shot-P15) | 两次敲击 | 0 | 4.900 s | 连续演出分拍 |
| [P16](#shot-P16) | 从海面转向城 | 0 | 3.720 s | 连续演出分拍 |
| [P17](#shot-P17) | 把枪交还玩家 | 0 | 4.080 s | 连续演出分拍 |

<a id="shot-P01"></a>

### P01 · 海面对着守军

**连续演出分拍**　试玩　·　连续演出 `0`　0.000 → 3.120 秒　·　审片帧 [0, 94)　·　94 帧

**起因**　海岸防线总景，芬恩先出声。连续轨道分拍，沿原时间轴采样。跳过时终止表演并归还控制。

**进镜**　浪尖压着横向黑色防线，七号是向左翼补位的小剪影

**表演**　吊臂越过一排拒马，沿钢轨缺口找向七号。芬恩喊左边时，七号先转盔再压肩

**出镜**　铆钉肩甲从右下进入，遮住海面约四分之一

**机位**　海面朝陆地，53° 视场，越障后减速。剪点 3.12 秒

**光色**　海天偏钴蓝，港口琥珀背光只勾甲边

**特效**　前景浪花遮挡，中景守军枪焰，远景断续炮尘。拒马不随浪动

**声音**　芬恩先声入画，保留 3.00 秒处命令跨镜，浪声不盖警告

**验收**　冰冷海面在守军正前方，城市始终在背后。能从队伍里找出七号

**同步点**　0.000 s / f0 段落开始，海侧朝岸　·　0.460 s / f14 第一轮枪声　·　3.000 s / f90 指挥部字幕段开始

`contact`　已绑定　0 组第 0.000 秒起　·　干声第 0.110 秒起

> Seven! On your left!<br>
> 七号！左边！

绑定　`audio/rail_english/prologue/contact.wav`

`command`　已绑定　0 组第 3.000 秒起　·　干声第 3.110 秒起　·　跨到下拍

> Seventh, hold ten more minutes. Convoy's still moving.<br>
> 第七小队，转运还没结束。再守十分钟。

绑定　`audio/rail_english/prologue/command.wav`

**工程参考**　`game/induction/FrontLine.tscn`　`assets/models/V2-BRUTE/V2-BRUTE.tscn`　`game/induction/creatures/FieldXeno.tscn`　`game/seven/quay/Quay.tscn`　`game/induction/coast_works.gd`　`game/induction/front_line.gd`　`assets/models/V2-MARINE/V2-MARINE.tscn`　`game/seven/helm/Head.tscn`　`game/induction/orders.gd`

**可选旧稿**　`export/GRAVEFARE-20261222/Stills/02-South-Bank.jpg`　`export/GRAVEFARE-CG-01-02/models/helmet.png`　`export/GRAVEFARE-CG-01-02/models/profile.png`

**中英文预演提示词 · 二选一**

> 《七号，归队》原创重甲科幻场景，16∶9 横屏。连续镜头的动作参考，按原机位连续采样，禁止在分拍边界硬切。序章 · 南岸防线，94 帧审片窗，事件内第 0.000 至 3.120 秒。七号是南岸重甲守军，锁定 Ward 骨架、武器、盔甲轮廓和本镜左右关系。主观镜仅露实机能看到的部位。起帧，浪尖压着横向黑色防线，七号是向左翼补位的小剪影。吊臂越过一排拒马，沿钢轨缺口找向七号。芬恩喊左边时，七号先转盔再压肩。落帧，铆钉肩甲从右下进入，遮住海面约四分之一。海面朝陆地，53° 视场，越障后减速。剪点 3.12 秒。海天偏钴蓝，港口琥珀背光只勾甲边。前景浪花遮挡，中景守军枪焰，远景断续炮尘。拒马不随浪动。用真实关节、受力与物体视差，避免拉伸、滑步、镜像和装备变形。画面无字幕、无 UI、无水印，不合成台词。

> Last Train Out, South Bank. Original industrial science fiction, landscape 16:9. For motion reference within a continuous take, maintain camera and pose continuity across beat boundaries. Reference window 0.000–3.120 s on the local cue clock. Match Seven to the supplied Ward rig, helmet and rifle references. Preserve handedness. In first person show only visible body parts. A single 53-degree crane view approaches a wet barricade from the sea. Clear one steel obstacle and find Seven moving to reinforce the left flank, helmet leading shoulder. A cobalt sky separates troops from amber port lamps behind them. End behind the shoulder entering lower right. Use articulated weight, stable contact and real parallax. No mirrored staging, morphing, baked captions, UI, logos, voice or music.

---

<a id="shot-P02"></a>

### P02 · 贴肩跟步

**连续演出分拍**　试玩　·　连续演出 `0`　3.120 → 5.530 秒　·　审片帧 [94, 166)　·　72 帧

**起因**　肩后转入面罩。连续轨道分拍，沿原时间轴采样。跳过时终止表演并归还控制。

**进镜**　承接右下肩甲，枪身斜向左前

**表演**　七号持枪小跑，骨盆换重，背负装置慢半拍。镜头跟过一轮落脚，在视线高度与面罩同轴

**出镜**　盔缘擦过画边，准星位置对齐枪口的射线

**机位**　肩后 61° 视场，沿行进轴跟，5.53 秒切主观，不穿头骨

**光色**　冷雨擦过额脊，枪火瞬亮下颌

**特效**　前景护颈遮挡，枪管热气仅在两次点射之间可见，远处火随风偏

**声音**　指挥部继续说话，脚步踩点 0.31 秒一拍，枪声让出命令数字

**验收**　逐帧核腋下和枪托接触，肩后转主观不能把左右手互换

**同步点**　3.120 s / f94 切肩后　·　5.530 s / f166 切面罩

`command`　已绑定　0 组第 3.000 秒起　·　干声第 3.110 秒起　·　承前，不重播　·　跨到下拍

> Seventh, hold ten more minutes. Convoy's still moving.<br>
> 第七小队，转运还没结束。再守十分钟。

绑定　`audio/rail_english/prologue/command.wav`

**工程参考**　`game/induction/FrontLine.tscn`　`assets/models/V2-BOLTER/V2-BOLTER.tscn`　`game/seven/helm/Head.tscn`　`game/induction/front_line.gd`　`assets/models/V2-MARINE/V2-MARINE.tscn`　`game/induction/orders.gd`

**可选旧稿**　`export/GRAVEFARE-20261222/Stills/02-South-Bank.jpg`　`export/GRAVEFARE-CG-01-02/models/helmet.png`　`export/GRAVEFARE-CG-01-02/models/profile.png`

**中英文预演提示词 · 二选一**

> 《七号，归队》原创重甲科幻场景，16∶9 横屏。连续镜头的动作参考，按原机位连续采样，禁止在分拍边界硬切。序章 · 南岸防线，72 帧审片窗，事件内第 3.120 至 5.530 秒。七号是南岸重甲守军，锁定 Ward 骨架、武器、盔甲轮廓和本镜左右关系。主观镜仅露实机能看到的部位。起帧，承接右下肩甲，枪身斜向左前。七号持枪小跑，骨盆换重，背负装置慢半拍。镜头跟过一轮落脚，在视线高度与面罩同轴。落帧，盔缘擦过画边，准星位置对齐枪口的射线。肩后 61° 视场，沿行进轴跟，5.53 秒切主观，不穿头骨。冷雨擦过额脊，枪火瞬亮下颌。前景护颈遮挡，枪管热气仅在两次点射之间可见，远处火随风偏。用真实关节、受力与物体视差，避免拉伸、滑步、镜像和装备变形。画面无字幕、无 UI、无水印，不合成台词。

> Last Train Out, South Bank. Original industrial science fiction, landscape 16:9. For motion reference within a continuous take, maintain camera and pose continuity across beat boundaries. Reference window 3.120–5.530 s on the local cue clock. Match Seven to the supplied Ward rig, helmet and rifle references. Preserve handedness. In first person show only visible body parts. Come off Seven’s shoulder at a 61-degree field of view. Track one weighted running stride. The pack lags his pelvis, the stock stays seated. A cold highlight runs down the central helmet ridge. Hide a cut at visor occlusion and align the same muzzle in first person. Use articulated weight, stable contact and real parallax. No mirrored staging, morphing, baked captions, UI, logos, voice or music.

---

<a id="shot-P03"></a>

### P03 · 接住视线

**连续演出分拍**　试玩　·　连续演出 `0`　5.530 → 7.000 秒　·　审片帧 [166, 210)　·　44 帧

**起因**　面罩视野合拢。连续轨道分拍，沿原时间轴采样。跳过时终止表演并归还控制。

**进镜**　上一镜枪口落点不变，左侧露出浅滩

**表演**　脚下换步带枪身略偏，右手稳托，追踪左侧异动。把视线稳定在队友和虫群之间

**出镜**　队友轮廓移向边缘，射线越过他身侧

**机位**　头盔主观 72° 视场，跑动上下幅度受镜头强度设置限制

**光色**　面罩只留冷色边反光，人脸不出现

**特效**　前层雨滴折光，中层枪口微亮，后层低位虫影。读数交 UI 后合

**声音**　保留指挥部尾字与装甲摩擦，别在切点补第二次开火

**验收**　两镜枪身倾角和地平线无突跳，左侧威胁不靠文字才能看懂

`command`　已绑定　0 组第 3.000 秒起　·　干声第 3.110 秒起　·　承前，不重播

> Seventh, hold ten more minutes. Convoy's still moving.<br>
> 第七小队，转运还没结束。再守十分钟。

绑定　`audio/rail_english/prologue/command.wav`

**工程参考**　`game/induction/FrontLine.tscn`　`assets/models/V2-BOLTER/V2-BOLTER.tscn`　`game/induction/visor_telemetry.gd`　`assets/models/V2-XENO/V2-XENO.tscn`　`game/induction/front_line.gd`　`assets/models/V2-MARINE/V2-MARINE.tscn`　`game/seven/helm/Head.tscn`　`game/induction/orders.gd`

**可选旧稿**　`export/GRAVEFARE-20261222/Stills/02-South-Bank.jpg`　`export/GRAVEFARE-CG-01-02/models/helmet.png`　`export/GRAVEFARE-CG-01-02/models/profile.png`

**中英文预演提示词 · 二选一**

> 《七号，归队》原创重甲科幻场景，16∶9 横屏。连续镜头的动作参考，按原机位连续采样，禁止在分拍边界硬切。序章 · 南岸防线，44 帧审片窗，事件内第 5.530 至 7.000 秒。七号是南岸重甲守军，锁定 Ward 骨架、武器、盔甲轮廓和本镜左右关系。主观镜仅露实机能看到的部位。起帧，上一镜枪口落点不变，左侧露出浅滩。脚下换步带枪身略偏，右手稳托，追踪左侧异动。把视线稳定在队友和虫群之间。落帧，队友轮廓移向边缘，射线越过他身侧。头盔主观 72° 视场，跑动上下幅度受镜头强度设置限制。面罩只留冷色边反光，人脸不出现。前层雨滴折光，中层枪口微亮，后层低位虫影。读数交 UI 后合。用真实关节、受力与物体视差，避免拉伸、滑步、镜像和装备变形。画面无字幕、无 UI、无水印，不合成台词。

> Last Train Out, South Bank. Original industrial science fiction, landscape 16:9. For motion reference within a continuous take, maintain camera and pose continuity across beat boundaries. Reference window 5.530–7.000 s on the local cue clock. Match Seven to the supplied Ward rig, helmet and rifle references. Preserve handedness. In first person show only visible body parts. In a 72-degree helmet view settle on exactly the previous muzzle line. Sidestep in surf and track movement left while a defender clears the line of fire. Let droplets refract cold edge light. Finish with the target isolated from the friendly silhouette. Use articulated weight, stable contact and real parallax. No mirrored staging, morphing, baked captions, UI, logos, voice or music.

---

<a id="shot-P04"></a>

### P04 · 还能守住

**连续演出分拍**　试玩　·　连续演出 `0`　7.000 → 10.960 秒　·　审片帧 [210, 329)　·　119 帧

**起因**　七号回复坚守。连续轨道分拍，沿原时间轴采样。跳过时终止表演并归还控制。

**进镜**　枪托贴肩，巨虫在浪后

**表演**　稳稳答话后短点射，枪口后退、复位，敌体受击才激起水雾。到 10.96 秒近敌右刃开始蓄力

**出镜**　右刃张开到可辨轮廓，头盔尚未受击

**机位**　72° 主观，横移后回中，最后约半秒收住跑动

**光色**　琥珀枪焰在潮湿枪套上留下短反射，主体曝光不跟闪

**特效**　分开枪口、弹着、扬水三层。弹点固定在目标位置，不贴屏

**声音**　七号说完再强调点射，用原镜头 BURSTS 时间表同步

**验收**　首个冲击必须在开火之后。刃在伸展前有预备，受击窗口仍为空

**同步点**　7.000 s / f210 答话段　·　10.960 s / f329 右刃起势

`hit`　已绑定　0 组第 7.000 秒起　·　干声第 7.110 秒起　·　跨到下拍

> Copy. We can hold.<br>
> 收到。我们还能守。

绑定　`audio/rail_english/prologue/hit.wav`

**工程参考**　`game/induction/FrontLine.tscn`　`assets/models/V2-BOLTER/V2-BOLTER.tscn`　`assets/models/V2-BRUTE/V2-BRUTE.tscn`　`game/induction/bow_wave.gdshader`　`game/induction/front_line.gd`　`assets/models/V2-MARINE/V2-MARINE.tscn`　`game/seven/helm/Head.tscn`　`game/induction/orders.gd`

**可选旧稿**　`export/GRAVEFARE-20261222/Stills/02-South-Bank.jpg`　`export/GRAVEFARE-CG-01-02/models/helmet.png`　`export/GRAVEFARE-CG-01-02/models/profile.png`

**中英文预演提示词 · 二选一**

> 《七号，归队》原创重甲科幻场景，16∶9 横屏。连续镜头的动作参考，按原机位连续采样，禁止在分拍边界硬切。序章 · 南岸防线，119 帧审片窗，事件内第 7.000 至 10.960 秒。七号是南岸重甲守军，锁定 Ward 骨架、武器、盔甲轮廓和本镜左右关系。主观镜仅露实机能看到的部位。起帧，枪托贴肩，巨虫在浪后。稳稳答话后短点射，枪口后退、复位，敌体受击才激起水雾。到 10.96 秒近敌右刃开始蓄力。落帧，右刃张开到可辨轮廓，头盔尚未受击。72° 主观，横移后回中，最后约半秒收住跑动。琥珀枪焰在潮湿枪套上留下短反射，主体曝光不跟闪。分开枪口、弹着、扬水三层。弹点固定在目标位置，不贴屏。用真实关节、受力与物体视差，避免拉伸、滑步、镜像和装备变形。画面无字幕、无 UI、无水印，不合成台词。

> Last Train Out, South Bank. Original industrial science fiction, landscape 16:9. For motion reference within a continuous take, maintain camera and pose continuity across beat boundaries. Reference window 7.000–10.960 s on the local cue clock. Match Seven to the supplied Ward rig, helmet and rifle references. Preserve handedness. In first person show only visible body parts. Hold the first-person line as Seven acknowledges the order and fires short mechanical bursts. Show distinct recoil and recovery, then localized impacts in shallow water. Keep the attacker legible behind the spray. End when the brute prepares its right blade, before contact. Use articulated weight, stable contact and real parallax. No mirrored staging, morphing, baked captions, UI, logos, voice or music.

---

<a id="shot-P05"></a>

### P05 · 一击失明

**连续演出分拍**　试玩　·　连续演出 `0`　10.960 → 13.800 秒　·　审片帧 [329, 414)　·　85 帧

**起因**　巨虫右刃击中。连续轨道分拍，沿原时间轴采样。跳过时终止表演并归还控制。

**进镜**　右刃在远侧收紧，枪还举在肩上

**表演**　用 0.95 秒走完整条挥击弧，11.91 秒面罩受击，枪先脱离射线，头盔带着身体向右倒，视野只震一次

**出镜**　地平线斜落，12.77 秒附近遮黑，余段不要另插敌人

**机位**　近端 72° 向外扩至最多 81°，0.85 秒内降低约 1.2 米。实际旋转服从减震

**光色**　一道刃口高光与受击同步，黑场保留层次

**特效**　前景擦痕与少量火星，枪口停止，黑后只留声。无红幕

**声音**　金属擦撞只落一次，倒地钝响随后到，指挥部不补词

**验收**　11.91 秒误差不超 1 审片帧。黑前没有剪出六名队友全部倒地

**同步点**　11.910 s / f357 右刃接触　·　12.770 s / f383 遮黑　·　13.800 s / f414 苏醒段开始

`hit`　已绑定　0 组第 7.000 秒起　·　干声第 7.110 秒起　·　承前，不重播

> Copy. We can hold.<br>
> 收到。我们还能守。

绑定　`audio/rail_english/prologue/hit.wav`

**工程参考**　`game/induction/FrontLine.tscn`　`assets/models/V2-BRUTE/V2-BRUTE.tscn`　`game/induction/visor_telemetry.gd`　`audio/field_takes/clank.wav`　`game/induction/front_line.gd`　`assets/models/V2-MARINE/V2-MARINE.tscn`　`game/seven/helm/Head.tscn`　`game/induction/orders.gd`

**可选旧稿**　`export/GRAVEFARE-20261222/Stills/02-South-Bank.jpg`　`export/GRAVEFARE-CG-01-02/models/helmet.png`　`export/GRAVEFARE-CG-01-02/models/profile.png`

**中英文预演提示词 · 二选一**

> 《七号，归队》原创重甲科幻场景，16∶9 横屏。连续镜头的动作参考，按原机位连续采样，禁止在分拍边界硬切。序章 · 南岸防线，85 帧审片窗，事件内第 10.960 至 13.800 秒。七号是南岸重甲守军，锁定 Ward 骨架、武器、盔甲轮廓和本镜左右关系。主观镜仅露实机能看到的部位。起帧，右刃在远侧收紧，枪还举在肩上。用 0.95 秒走完整条挥击弧，11.91 秒面罩受击，枪先脱离射线，头盔带着身体向右倒，视野只震一次。落帧，地平线斜落，12.77 秒附近遮黑，余段不要另插敌人。近端 72° 向外扩至最多 81°，0.85 秒内降低约 1.2 米。实际旋转服从减震。一道刃口高光与受击同步，黑场保留层次。前景擦痕与少量火星，枪口停止，黑后只留声。无红幕。用真实关节、受力与物体视差，避免拉伸、滑步、镜像和装备变形。画面无字幕、无 UI、无水印，不合成台词。

> Last Train Out, South Bank. Original industrial science fiction, landscape 16:9. For motion reference within a continuous take, maintain camera and pose continuity across beat boundaries. Reference window 10.960–13.800 s on the local cue clock. Match Seven to the supplied Ward rig, helmet and rifle references. Preserve handedness. In first person show only visible body parts. Animate a single 0.95-second right-blade arc into Seven’s visor, contact at 11.91 on the sequence clock. The weapon drops off line before his body falls. Lower the eye point by roughly 1.2 m, roll once and lose vision. Hold darkness through the cut. Use articulated weight, stable contact and real parallax. No mirrored staging, morphing, baked captions, UI, logos, voice or music.

---

<a id="shot-P06"></a>

### P06 · 听见自己的气息

**连续演出分拍**　试玩　·　连续演出 `0`　13.800 → 18.050 秒　·　审片帧 [414, 542)　·　128 帧

**起因**　倒地苏醒。连续轨道分拍，沿原时间轴采样。跳过时终止表演并归还控制。

**进镜**　黑场松开，湿沙贴近镜头，芬恩在近处

**表演**　13.95 至 15.42 秒半撑起身体，15.37 秒短眨眼。16.48 秒吸气，16.82 秒让出小队面板区，17.87 秒第一次开口

**出镜**　目光刚落到芬恩身上，呼吸不稳

**机位**　主观低机位 66°，从侧倾回正一半，禁止直接切站立

**光色**　海面蓝灰漫射，芬恩肩带仍可读

**特效**　前层失焦水滴消退，镜片边缘留擦痕，名单由实机渲染

**声音**　按当前 vitals 干声，先喘后喊。不要在 13.8 秒就出名字字幕

**验收**　有醒转、眨眼、吸气三次独立动作。喘息与首字相隔约 1.39 秒

**同步点**　13.950 s / f419 第一次发力　·　15.370 s / f461 短眨眼　·　16.480 s / f494 vitals 呼吸起　·　16.820 s / f505 小队面板出现　·　17.870 s / f536 Finn 首字

`vitals`　已绑定　0 组第 13.800 秒起　·　干声第 16.480 秒起　·　跨到下拍

> Finn? Come in, Finn.<br>
> 芬恩？听见就回一声。

绑定　`audio/rail_english/prologue/vitals.wav`

**工程参考**　`game/induction/FrontLine.tscn`　`game/induction/front_line.gd`　`game/induction/visor_telemetry.gd`　`audio/last_train/seven_wake.wav`　`assets/models/V2-MARINE/V2-MARINE.tscn`　`game/seven/helm/Head.tscn`　`game/induction/orders.gd`

**可选旧稿**　`export/GRAVEFARE-20261222/Stills/02-South-Bank.jpg`　`export/GRAVEFARE-CG-01-02/models/helmet.png`　`export/GRAVEFARE-CG-01-02/models/profile.png`

**中英文预演提示词 · 二选一**

> 《七号，归队》原创重甲科幻场景，16∶9 横屏。连续镜头的动作参考，按原机位连续采样，禁止在分拍边界硬切。序章 · 南岸防线，128 帧审片窗，事件内第 13.800 至 18.050 秒。七号是南岸重甲守军，锁定 Ward 骨架、武器、盔甲轮廓和本镜左右关系。主观镜仅露实机能看到的部位。起帧，黑场松开，湿沙贴近镜头，芬恩在近处。13.95 至 15.42 秒半撑起身体，15.37 秒短眨眼。16.48 秒吸气，16.82 秒让出小队面板区，17.87 秒第一次开口。落帧，目光刚落到芬恩身上，呼吸不稳。主观低机位 66°，从侧倾回正一半，禁止直接切站立。海面蓝灰漫射，芬恩肩带仍可读。前层失焦水滴消退，镜片边缘留擦痕，名单由实机渲染。用真实关节、受力与物体视差，避免拉伸、滑步、镜像和装备变形。画面无字幕、无 UI、无水印，不合成台词。

> Last Train Out, South Bank. Original industrial science fiction, landscape 16:9. For motion reference within a continuous take, maintain camera and pose continuity across beat boundaries. Reference window 13.800–18.050 s on the local cue clock. Match Seven to the supplied Ward rig, helmet and rifle references. Preserve handedness. In first person show only visible body parts. Open from dark onto wet sand and Finn near ground level, 66-degree visor view. Push up halfway, blink once, draw a tentative breath and focus on the silent teammate. Reserve clear space at the right for a later roster layer. Never stand in this beat. Use articulated weight, stable contact and real parallax. No mirrored staging, morphing, baked captions, UI, logos, voice or music.

---

<a id="shot-P07"></a>

### P07 · 伸手够不到

**连续演出分拍**　试玩　·　连续演出 `0`　18.050 → 23.400 秒　·　审片帧 [542, 702)　·　160 帧

**起因**　第一次起身失败。连续轨道分拍，沿原时间轴采样。跳过时终止表演并归还控制。

**进镜**　芬恩肩甲靠近中心，镜头偏低

**表演**　支撑手试着把胸口抬离泥水，枪背带绷紧。18.70 至 23.40 秒身体向前探，指尖停在接触前。余力不够，肘回落

**出镜**　头盔几乎与湿沙平行，手臂悬停

**机位**　主观 66° 收到约 61°，只向前挪一小段。避免数字推近

**光色**　蓝灰天光在湿沙留下冷反边

**特效**　水从护腕下滴落，四周枪火进一步减弱。失败提示在独立图层

**声音**　留住第二次喊芬恩后的空白。名单前五次失联按源脚本，不增拟声

**验收**　最早失败是 18.05 秒。接着按 18.88、19.73、20.14、20.86 秒核时，芬恩还未熄灭

**同步点**　18.050 s / f542 Mason　·　18.880 s / f566 Reed　·　19.730 s / f592 Bell　·　20.140 s / f604 Price　·　20.860 s / f626 Hayes

`vitals`　已绑定　0 组第 13.800 秒起　·　干声第 16.480 秒起　·　承前，不重播　·　跨到下拍

> Finn? Come in, Finn.<br>
> 芬恩？听见就回一声。

绑定　`audio/rail_english/prologue/vitals.wav`

**工程参考**　`game/induction/FrontLine.tscn`　`game/induction/front_line.gd`　`game/induction/visor_telemetry.gd`　`game/seven/harness/HandRig.tscn`　`assets/models/V2-MARINE/V2-MARINE.tscn`　`game/seven/helm/Head.tscn`　`game/induction/orders.gd`

**可选旧稿**　`export/GRAVEFARE-20261222/Stills/02-South-Bank.jpg`　`export/GRAVEFARE-CG-01-02/models/helmet.png`　`export/GRAVEFARE-CG-01-02/models/profile.png`

**中英文预演提示词 · 二选一**

> 《七号，归队》原创重甲科幻场景，16∶9 横屏。连续镜头的动作参考，按原机位连续采样，禁止在分拍边界硬切。序章 · 南岸防线，160 帧审片窗，事件内第 18.050 至 23.400 秒。七号是南岸重甲守军，锁定 Ward 骨架、武器、盔甲轮廓和本镜左右关系。主观镜仅露实机能看到的部位。起帧，芬恩肩甲靠近中心，镜头偏低。支撑手试着把胸口抬离泥水，枪背带绷紧。18.70 至 23.40 秒身体向前探，指尖停在接触前。余力不够，肘回落。落帧，头盔几乎与湿沙平行，手臂悬停。主观 66° 收到约 61°，只向前挪一小段。避免数字推近。蓝灰天光在湿沙留下冷反边。水从护腕下滴落，四周枪火进一步减弱。失败提示在独立图层。用真实关节、受力与物体视差，避免拉伸、滑步、镜像和装备变形。画面无字幕、无 UI、无水印，不合成台词。

> Last Train Out, South Bank. Original industrial science fiction, landscape 16:9. For motion reference within a continuous take, maintain camera and pose continuity across beat boundaries. Reference window 18.050–23.400 s on the local cue clock. Match Seven to the supplied Ward rig, helmet and rifle references. Preserve handedness. In first person show only visible body parts. From Seven’s low viewpoint, push a weighted elbow into wet sand and reach toward Finn. The strap goes taut and the elbow yields before fingers make contact. Creep from a 66 to 61-degree field of view. Cold droplets fall from the cuff. Hold the failed reach. Use articulated weight, stable contact and real parallax. No mirrored staging, morphing, baked captions, UI, logos, voice or music.

---

<a id="shot-P08"></a>

### P08 · 第六个静默

**连续演出分拍**　试玩　·　连续演出 `0`　23.400 → 29.400 秒　·　审片帧 [702, 882)　·　180 帧

**起因**　等待最后一名队友。连续轨道分拍，沿原时间轴采样。跳过时终止表演并归还控制。

**进镜**　胸甲被地面抵住，视线停在芬恩身上

**表演**　25.32 秒最后的联络中断。七号的指节收回，呼吸停半拍，再把拇指放回发射键。28.74 秒压下

**出镜**　拇指压住，焦点仍在空下的射位

**机位**　61° 附近长停顿，只留呼吸位移。保持原轴

**光色**　冷反光逐渐变暗，远处单盏钠灯仍亮

**特效**　面板独立合成，最后一项熄灭后不加噪波转场，暗部保留手轮廓

**声音**　在芬恩断联前后保持可听底噪，不配葬礼旋律，不加台词

**验收**　芬恩是第六个失败项。切到下一句前能辨认一次按键动作

**同步点**　25.320 s / f760 Finn Walsh 最后失联　·　28.740 s / f862 第一次按键

`vitals`　已绑定　0 组第 13.800 秒起　·　干声第 16.480 秒起　·　承前，不重播

> Finn? Come in, Finn.<br>
> 芬恩？听见就回一声。

绑定　`audio/rail_english/prologue/vitals.wav`

**工程参考**　`game/induction/FrontLine.tscn`　`game/induction/front_line.gd`　`game/induction/visor_telemetry.gd`　`game/seven/harness/HandRig.tscn`　`assets/models/V2-MARINE/V2-MARINE.tscn`　`game/seven/helm/Head.tscn`　`game/induction/orders.gd`

**可选旧稿**　`export/GRAVEFARE-20261222/Stills/02-South-Bank.jpg`　`export/GRAVEFARE-CG-01-02/models/helmet.png`　`export/GRAVEFARE-CG-01-02/models/profile.png`

**中英文预演提示词 · 二选一**

> 《七号，归队》原创重甲科幻场景，16∶9 横屏。连续镜头的动作参考，按原机位连续采样，禁止在分拍边界硬切。序章 · 南岸防线，180 帧审片窗，事件内第 23.400 至 29.400 秒。七号是南岸重甲守军，锁定 Ward 骨架、武器、盔甲轮廓和本镜左右关系。主观镜仅露实机能看到的部位。起帧，胸甲被地面抵住，视线停在芬恩身上。25.32 秒最后的联络中断。七号的指节收回，呼吸停半拍，再把拇指放回发射键。28.74 秒压下。落帧，拇指压住，焦点仍在空下的射位。61° 附近长停顿，只留呼吸位移。保持原轴。冷反光逐渐变暗，远处单盏钠灯仍亮。面板独立合成，最后一项熄灭后不加噪波转场，暗部保留手轮廓。用真实关节、受力与物体视差，避免拉伸、滑步、镜像和装备变形。画面无字幕、无 UI、无水印，不合成台词。

> Last Train Out, South Bank. Original industrial science fiction, landscape 16:9. For motion reference within a continuous take, maintain camera and pose continuity across beat boundaries. Reference window 23.400–29.400 s on the local cue clock. Match Seven to the supplied Ward rig, helmet and rifle references. Preserve handedness. In first person show only visible body parts. Stay low on the vacant firing position near Finn. Keep only breath-driven parallax. At the last failed connection retract the fingers and pause, then depress the transmitter with the thumb. A single sodium lamp persists behind cool armor. End under physical key pressure. Use articulated weight, stable contact and real parallax. No mirrored staging, morphing, baked captions, UI, logos, voice or music.

---

<a id="shot-P09"></a>

### P09 · 请求接应

**连续演出分拍**　试玩　·　连续演出 `0`　29.400 → 34.460 秒　·　审片帧 [882, 1034)　·　152 帧

**起因**　向指挥部报失。连续轨道分拍，沿原时间轴采样。跳过时终止表演并归还控制。

**进镜**　发射键已经压下，向外报话

**表演**　28.74 秒按键的余力传到腕甲，七号把六人阵亡说完，只在最后两个字上呼气。34.46 秒松键

**出镜**　腕甲松开，停在能听回音的位置

**机位**　主观不变焦，声音不触发切镜

**光色**　淡蓝反光照亮手套与发射键接缝

**特效**　湿砂黏在指节，压键时局部接触阴影收紧。电台状态交给实机

**声音**　干声 link 从 29.51 秒起，保持短、干、克制，别叠第二个无线电回声

**验收**　先有压键再有声音，六名阵亡仅限第七小队，不能给全港结论

**同步点**　29.510 s / f885 link 开口　·　34.460 s / f1034 第一次松键

`link`　已绑定　0 组第 29.400 秒起　·　干声第 29.510 秒起　·　跨到下拍

> South Bank. Six dead. Requesting pickup.<br>
> 南岸七号。小队六人阵亡。请求接应。

绑定　`audio/rail_english/prologue/link.wav`

**工程参考**　`game/induction/FrontLine.tscn`　`game/induction/visor_telemetry.gd`　`game/seven/harness/HandRig.tscn`　`audio/field_takes/key.wav`　`game/induction/front_line.gd`　`assets/models/V2-MARINE/V2-MARINE.tscn`　`game/seven/helm/Head.tscn`　`game/induction/orders.gd`

**可选旧稿**　`export/GRAVEFARE-20261222/Stills/02-South-Bank.jpg`　`export/GRAVEFARE-CG-01-02/models/helmet.png`　`export/GRAVEFARE-CG-01-02/models/profile.png`

**中英文预演提示词 · 二选一**

> 《七号，归队》原创重甲科幻场景，16∶9 横屏。连续镜头的动作参考，按原机位连续采样，禁止在分拍边界硬切。序章 · 南岸防线，152 帧审片窗，事件内第 29.400 至 34.460 秒。七号是南岸重甲守军，锁定 Ward 骨架、武器、盔甲轮廓和本镜左右关系。主观镜仅露实机能看到的部位。起帧，发射键已经压下，向外报话。28.74 秒按键的余力传到腕甲，七号把六人阵亡说完，只在最后两个字上呼气。34.46 秒松键。落帧，腕甲松开，停在能听回音的位置。主观不变焦，声音不触发切镜。淡蓝反光照亮手套与发射键接缝。湿砂黏在指节，压键时局部接触阴影收紧。电台状态交给实机。用真实关节、受力与物体视差，避免拉伸、滑步、镜像和装备变形。画面无字幕、无 UI、无水印，不合成台词。

> Last Train Out, South Bank. Original industrial science fiction, landscape 16:9. For motion reference within a continuous take, maintain camera and pose continuity across beat boundaries. Reference window 29.400–34.460 s on the local cue clock. Match Seven to the supplied Ward rig, helmet and rifle references. Preserve handedness. In first person show only visible body parts. Hold the preceding low visor angle. Keep the thumb compressed against the transmitter throughout one terse report. Show the wrist settling as the breath ends. Release at the cut, leaving room for a reply that never comes. Keep wet sand on the articulated knuckles. Use articulated weight, stable contact and real parallax. No mirrored staging, morphing, baked captions, UI, logos, voice or music.

---

<a id="shot-P10"></a>

### P10 · 空白也要演

**连续演出分拍**　试玩　·　连续演出 `0`　34.460 → 37.000 秒　·　审片帧 [1034, 1110)　·　76 帧

**起因**　等待主台回音。连续轨道分拍，沿原时间轴采样。跳过时终止表演并归还控制。

**进镜**　发射键回弹，手未离开

**表演**　35.26 秒接收等待结束，低头半寸，36.37 秒换频道再次按住。手套第二次更慢

**出镜**　第二次压键完成，背带滑下一个指节

**机位**　61° 主观向下压，轴线不过肩

**光色**　反光从手套滑到湿地的一枚金属扣

**特效**　保持一道连续雨线和原来的磨痕，空白不插第三方影像

**声音**　只有装甲轻摩擦和频道底噪，不用警笛填空

**验收**　35.26 秒和 36.37 秒动作可逐帧分开，没有新角色插话

**同步点**　35.260 s / f1058 第一次超时　·　36.370 s / f1091 第二次按键

`link`　已绑定　0 组第 29.400 秒起　·　干声第 29.510 秒起　·　承前，不重播

> South Bank. Six dead. Requesting pickup.<br>
> 南岸七号。小队六人阵亡。请求接应。

绑定　`audio/rail_english/prologue/link.wav`

**工程参考**　`game/induction/FrontLine.tscn`　`game/induction/visor_telemetry.gd`　`audio/field_takes/key.wav`　`game/induction/front_line.gd`　`assets/models/V2-MARINE/V2-MARINE.tscn`　`game/seven/helm/Head.tscn`　`game/induction/orders.gd`

**可选旧稿**　`export/GRAVEFARE-20261222/Stills/02-South-Bank.jpg`　`export/GRAVEFARE-CG-01-02/models/helmet.png`　`export/GRAVEFARE-CG-01-02/models/profile.png`

**中英文预演提示词 · 二选一**

> 《七号，归队》原创重甲科幻场景，16∶9 横屏。连续镜头的动作参考，按原机位连续采样，禁止在分拍边界硬切。序章 · 南岸防线，76 帧审片窗，事件内第 34.460 至 37.000 秒。七号是南岸重甲守军，锁定 Ward 骨架、武器、盔甲轮廓和本镜左右关系。主观镜仅露实机能看到的部位。起帧，发射键回弹，手未离开。35.26 秒接收等待结束，低头半寸，36.37 秒换频道再次按住。手套第二次更慢。落帧，第二次压键完成，背带滑下一个指节。61° 主观向下压，轴线不过肩。反光从手套滑到湿地的一枚金属扣。保持一道连续雨线和原来的磨痕，空白不插第三方影像。用真实关节、受力与物体视差，避免拉伸、滑步、镜像和装备变形。画面无字幕、无 UI、无水印，不合成台词。

> Last Train Out, South Bank. Original industrial science fiction, landscape 16:9. For motion reference within a continuous take, maintain camera and pose continuity across beat boundaries. Reference window 34.460–37.000 s on the local cue clock. Match Seven to the supplied Ward rig, helmet and rifle references. Preserve handedness. In first person show only visible body parts. Observe the transmitter spring back. Wait, dip the gaze, switch channel and press again with a slower thumb. A steel buckle glints by the wet ground. Keep one rain streak fixed to the lens and end with the second key held. Use articulated weight, stable contact and real parallax. No mirrored staging, morphing, baked captions, UI, logos, voice or music.

---

<a id="shot-P11"></a>

### P11 · 第二次无人应答

**连续演出分拍**　试玩　·　连续演出 `0`　37.000 → 41.400 秒　·　审片帧 [1110, 1242)　·　132 帧

**起因**　呼叫补给站。连续轨道分拍，沿原时间轴采样。跳过时终止表演并归还控制。

**进镜**　额前的金属扣仍在同一位置

**表演**　手臂撑地不变，七号压低声音再问一次。40.52 秒松键，41.40 秒等待结束，手指慢慢松开

**出镜**　手心朝下，枪仍在触手可及处

**机位**　头盔低角度保持，视线略压向地面

**光色**　天光被云挡住，反射从亮面转为暗面

**特效**　远浪轻推一根松开的枪背带，近处保持清楚

**声音**　lost 与前一句分开，超时不加设备报警，不提前进入民用台

**验收**　呼叫对象为默瑟补给站。两个 PTT 周期合计两次，芬恩不再答话

**同步点**　40.520 s / f1216 第二次松键　·　41.400 s / f1242 第二次超时

`lost`　已绑定　0 组第 37.000 秒起　·　干声第 37.110 秒起　·　跨到下拍

> Mercer Depot, do you copy?<br>
> 默瑟补给站，收到吗？

绑定　`audio/rail_english/prologue/lost.wav`

**工程参考**　`game/induction/FrontLine.tscn`　`game/induction/visor_telemetry.gd`　`audio/field_takes/key.wav`　`game/induction/front_line.gd`　`assets/models/V2-MARINE/V2-MARINE.tscn`　`game/seven/helm/Head.tscn`　`game/induction/orders.gd`

**可选旧稿**　`export/GRAVEFARE-20261222/Stills/02-South-Bank.jpg`　`export/GRAVEFARE-CG-01-02/models/helmet.png`　`export/GRAVEFARE-CG-01-02/models/profile.png`

**中英文预演提示词 · 二选一**

> 《七号，归队》原创重甲科幻场景，16∶9 横屏。连续镜头的动作参考，按原机位连续采样，禁止在分拍边界硬切。序章 · 南岸防线，132 帧审片窗，事件内第 37.000 至 41.400 秒。七号是南岸重甲守军，锁定 Ward 骨架、武器、盔甲轮廓和本镜左右关系。主观镜仅露实机能看到的部位。起帧，额前的金属扣仍在同一位置。手臂撑地不变，七号压低声音再问一次。40.52 秒松键，41.40 秒等待结束，手指慢慢松开。落帧，手心朝下，枪仍在触手可及处。头盔低角度保持，视线略压向地面。天光被云挡住，反射从亮面转为暗面。远浪轻推一根松开的枪背带，近处保持清楚。用真实关节、受力与物体视差，避免拉伸、滑步、镜像和装备变形。画面无字幕、无 UI、无水印，不合成台词。

> Last Train Out, South Bank. Original industrial science fiction, landscape 16:9. For motion reference within a continuous take, maintain camera and pose continuity across beat boundaries. Reference window 37.000–41.400 s on the local cue clock. Match Seven to the supplied Ward rig, helmet and rifle references. Preserve handedness. In first person show only visible body parts. Keep the same ground-level visor framing on the buckle and braced arm. The second call ends. Release pressure, wait for the silent cutoff, and let the fingers unfold over wet sand. A loose rifle strap moves once in the wash behind the hand. Use articulated weight, stable contact and real parallax. No mirrored staging, morphing, baked captions, UI, logos, voice or music.

---

<a id="shot-P12"></a>

### P12 · 陌生信号

**连续演出分拍**　试玩　·　连续演出 `0`　41.400 → 44.100 秒　·　审片帧 [1242, 1323)　·　81 帧

**起因**　民用频道先亮。连续轨道分拍，沿原时间轴采样。跳过时终止表演并归还控制。

**进镜**　掌心放平，远处射位无动作

**表演**　先长停，43.66 秒头盔边缘出现一次联络提示。七号只偏几度去听，不起身

**出镜**　雨线略斜，画面中央仍是熟悉的射位

**机位**　近主观，无轴切，保留面罩右上角空间

**光色**　冷灰光中加入极弱青绿色反照，人物仍属夜景

**特效**　来电标识由面罩控件合成，画面母版不出乱码

**声音**　43.66 到 44.10 秒仅留提示与吸气间隔。姓名等第二句话

**验收**　44.10 秒前没有娜塔莉语音，45.70 秒前不显示姓名

**同步点**　43.660 s / f1310 民用来电提示

`lost`　已绑定　0 组第 37.000 秒起　·　干声第 37.110 秒起　·　承前，不重播

> Mercer Depot, do you copy?<br>
> 默瑟补给站，收到吗？

绑定　`audio/rail_english/prologue/lost.wav`

**工程参考**　`game/induction/FrontLine.tscn`　`game/induction/visor_telemetry.gd`　`game/induction/front_line.gd`　`assets/models/V2-MARINE/V2-MARINE.tscn`　`game/seven/helm/Head.tscn`　`game/induction/orders.gd`

**可选旧稿**　`export/GRAVEFARE-20261222/Stills/02-South-Bank.jpg`　`export/GRAVEFARE-CG-01-02/models/helmet.png`　`export/GRAVEFARE-CG-01-02/models/profile.png`

**中英文预演提示词 · 二选一**

> 《七号，归队》原创重甲科幻场景，16∶9 横屏。连续镜头的动作参考，按原机位连续采样，禁止在分拍边界硬切。序章 · 南岸防线，81 帧审片窗，事件内第 41.400 至 44.100 秒。七号是南岸重甲守军，锁定 Ward 骨架、武器、盔甲轮廓和本镜左右关系。主观镜仅露实机能看到的部位。起帧，掌心放平，远处射位无动作。先长停，43.66 秒头盔边缘出现一次联络提示。七号只偏几度去听，不起身。落帧，雨线略斜，画面中央仍是熟悉的射位。近主观，无轴切，保留面罩右上角空间。冷灰光中加入极弱青绿色反照，人物仍属夜景。来电标识由面罩控件合成，画面母版不出乱码。用真实关节、受力与物体视差，避免拉伸、滑步、镜像和装备变形。画面无字幕、无 UI、无水印，不合成台词。

> Last Train Out, South Bank. Original industrial science fiction, landscape 16:9. For motion reference within a continuous take, maintain camera and pose continuity across beat boundaries. Reference window 41.400–44.100 s on the local cue clock. Match Seven to the supplied Ward rig, helmet and rifle references. Preserve handedness. In first person show only visible body parts. Hold on Seven’s open glove and the same vacant post. After a long pause make a tiny listening tilt toward a new signal, still grounded. Let a faint cool glint graze the helmet edge and leave clean negative space for an independently composited indicator. Use articulated weight, stable contact and real parallax. No mirrored staging, morphing, baked captions, UI, logos, voice or music.

---

<a id="shot-P13"></a>

### P13 · 重新有人说话

**连续演出分拍**　试玩　·　连续演出 `0`　44.100 → 47.300 秒　·　审片帧 [1323, 1419)　·　96 帧

**起因**　民用司机自报身份。连续轨道分拍，沿原时间轴采样。跳过时终止表演并归还控制。

**进镜**　七号仍半卧，第一次主动抬头

**表演**　前臂从伸出位置回收，头盔慢慢转向发声侧。45.70 秒后才让频道名称切换

**出镜**　回到较正的地平线，肩仍贴地

**机位**　61° 逐渐放回 66°，一镜听完名字

**光色**　冷月从背带扫至手腕，远处暖灯低于原曝光

**特效**　局部雨滴滑过面板外侧，姓名和波形全部后合

**声音**　首句匿名，第二句娜塔莉自报身份。用 call 的实际波形定口型间隔

**验收**　频道名切换不早于 45.70 秒，镜头没有擅自切进驾驶室

**同步点**　44.100 s / f1323 陌生通讯　·　45.700 s / f1371 显示姓名

`call`　已绑定　0 组第 44.100 秒起　·　干声第 44.210 秒起

> Grey Line calling South Bank. This is Natalie Shaw.<br>
> 灰线末班车呼叫南岸。我是娜塔莉·肖。

绑定　`audio/rail_english/prologue/call.wav`

**工程参考**　`game/induction/FrontLine.tscn`　`game/induction/visor_telemetry.gd`　`game/seven/harness/HandRig.tscn`　`game/induction/front_line.gd`　`assets/models/V2-MARINE/V2-MARINE.tscn`　`game/seven/helm/Head.tscn`　`game/induction/orders.gd`

**可选旧稿**　`export/GRAVEFARE-20261222/Stills/02-South-Bank.jpg`　`export/GRAVEFARE-CG-01-02/models/helmet.png`　`export/GRAVEFARE-CG-01-02/models/profile.png`

**中英文预演提示词 · 二选一**

> 《七号，归队》原创重甲科幻场景，16∶9 横屏。连续镜头的动作参考，按原机位连续采样，禁止在分拍边界硬切。序章 · 南岸防线，96 帧审片窗，事件内第 44.100 至 47.300 秒。七号是南岸重甲守军，锁定 Ward 骨架、武器、盔甲轮廓和本镜左右关系。主观镜仅露实机能看到的部位。起帧，七号仍半卧，第一次主动抬头。前臂从伸出位置回收，头盔慢慢转向发声侧。45.70 秒后才让频道名称切换。落帧，回到较正的地平线，肩仍贴地。61° 逐渐放回 66°，一镜听完名字。冷月从背带扫至手腕，远处暖灯低于原曝光。局部雨滴滑过面板外侧，姓名和波形全部后合。用真实关节、受力与物体视差，避免拉伸、滑步、镜像和装备变形。画面无字幕、无 UI、无水印，不合成台词。

> Last Train Out, South Bank. Original industrial science fiction, landscape 16:9. For motion reference within a continuous take, maintain camera and pose continuity across beat boundaries. Reference window 44.100–47.300 s on the local cue clock. Match Seven to the supplied Ward rig, helmet and rifle references. Preserve handedness. In first person show only visible body parts. Remain in Seven’s helmet while a civilian voice breaks through. Draw the extended forearm back and turn a few degrees toward the sound. Widen subtly to 66 degrees as attention returns. Keep one shoulder grounded and leave the caller offscreen. Use articulated weight, stable contact and real parallax. No mirrored staging, morphing, baked captions, UI, logos, voice or music.

---

<a id="shot-P14"></a>

### P14 · 四十七

**连续演出分拍**　试玩　·　连续演出 `0`　47.300 → 51.100 秒　·　审片帧 [1419, 1533)　·　114 帧

**起因**　四十七名乘客。连续轨道分拍，沿原时间轴采样。跳过时终止表演并归还控制。

**进镜**　手掌正压住枪背带

**表演**　听到列车重新发动后，拇指勾住背带，握拳再松开一点。让听众从手部动作看到他开始权衡

**出镜**　指节抬离发射键，准备敲击

**机位**　66° 头盔主观，不因台词里的火车切到车厢

**光色**　夜雾尽头露一条钢轨暖反光

**特效**　近处皮革渗水，中层枪背带拖出湿痕，远景保持静默

**声音**　用 flood 全句，说清 47。此处绝不抢报 48

**验收**　手套和背带前后三镜都在同一侧，数量只由司机第一次报出

**同步点**　47.300 s / f1419 报四十七人

`flood`　已绑定　0 组第 47.300 秒起　·　干声第 47.410 秒起

> We got a freight train running. Forty-seven of us aboard.<br>
> 夜班工人修好了这辆货运列车。车上有四十七个人。

绑定　`audio/rail_english/prologue/flood.wav`

**工程参考**　`game/induction/FrontLine.tscn`　`game/induction/visor_telemetry.gd`　`game/seven/harness/HandRig.tscn`　`game/induction/front_line.gd`　`assets/models/V2-MARINE/V2-MARINE.tscn`　`game/seven/helm/Head.tscn`　`game/induction/orders.gd`

**可选旧稿**　`export/GRAVEFARE-20261222/Stills/02-South-Bank.jpg`　`export/GRAVEFARE-CG-01-02/models/helmet.png`　`export/GRAVEFARE-CG-01-02/models/profile.png`

**中英文预演提示词 · 二选一**

> 《七号，归队》原创重甲科幻场景，16∶9 横屏。连续镜头的动作参考，按原机位连续采样，禁止在分拍边界硬切。序章 · 南岸防线，114 帧审片窗，事件内第 47.300 至 51.100 秒。七号是南岸重甲守军，锁定 Ward 骨架、武器、盔甲轮廓和本镜左右关系。主观镜仅露实机能看到的部位。起帧，手掌正压住枪背带。听到列车重新发动后，拇指勾住背带，握拳再松开一点。让听众从手部动作看到他开始权衡。落帧，指节抬离发射键，准备敲击。66° 头盔主观，不因台词里的火车切到车厢。夜雾尽头露一条钢轨暖反光。近处皮革渗水，中层枪背带拖出湿痕，远景保持静默。用真实关节、受力与物体视差，避免拉伸、滑步、镜像和装备变形。画面无字幕、无 UI、无水印，不合成台词。

> Last Train Out, South Bank. Original industrial science fiction, landscape 16:9. For motion reference within a continuous take, maintain camera and pose continuity across beat boundaries. Reference window 47.300–51.100 s on the local cue clock. Match Seven to the supplied Ward rig, helmet and rifle references. Preserve handedness. In first person show only visible body parts. Seven hooks a wet strap with his thumb at the mention of people on a train. Close his fingers, then loosen the grip slightly and lift the knuckles clear of the transmitter. Keep the shoreline in view and the unseen passengers entirely off camera. Use articulated weight, stable contact and real parallax. No mirrored staging, morphing, baked captions, UI, logos, voice or music.

---

<a id="shot-P15"></a>

### P15 · 两次敲击

**连续演出分拍**　试玩　·　连续演出 `0`　51.100 → 56.000 秒　·　审片帧 [1533, 1680)　·　147 帧

**起因**　艾莉要求敲两下。连续轨道分拍，沿原时间轴采样。跳过时终止表演并归还控制。

**进镜**　七号手套悬在金属护板上方

**表演**　先听女孩把问题说完，53.68 秒落指并离板，54.69 秒第二次落指，再用前臂撑住。54.74 秒只出现视觉回显

**出镜**　两次受力后手背压稳，身体刚开始升起

**机位**　66° 主观，敲击仅带来很小的俯仰响应，禁止全屏推拉

**光色**　金属接缝高光随敲击移位，亮度稳定

**特效**　两次接触各自有接触阴影和几滴水，回显由引擎独立绘制

**声音**　knockback 与 reply.wav 互不代替。两击相隔 1.01 秒，不能增加第三击

**验收**　数波形和指节接触均为两次，源时刻 53680、54690 ms，54.74 秒静音

**同步点**　53.680 s / f1610 第一敲　·　54.690 s / f1641 第二敲　·　54.740 s / f1642 只有面罩回显

`knockback`　已绑定　0 组第 51.100 秒起　·　干声第 51.210 秒起

> Still alive? If you can't talk, tap twice.<br>
> 你还活着吗？说不了话就敲两下。

绑定　`audio/rail_english/prologue/knockback.wav`

**工程参考**　`game/induction/FrontLine.tscn`　`game/induction/visor_telemetry.gd`　`game/seven/harness/HandRig.tscn`　`audio/field_takes/reply.wav`　`game/induction/front_line.gd`　`assets/models/V2-MARINE/V2-MARINE.tscn`　`game/seven/helm/Head.tscn`　`game/induction/orders.gd`

**可选旧稿**　`export/GRAVEFARE-20261222/Stills/02-South-Bank.jpg`　`export/GRAVEFARE-CG-01-02/models/helmet.png`　`export/GRAVEFARE-CG-01-02/models/profile.png`

**中英文预演提示词 · 二选一**

> 《七号，归队》原创重甲科幻场景，16∶9 横屏。连续镜头的动作参考，按原机位连续采样，禁止在分拍边界硬切。序章 · 南岸防线，147 帧审片窗，事件内第 51.100 至 56.000 秒。七号是南岸重甲守军，锁定 Ward 骨架、武器、盔甲轮廓和本镜左右关系。主观镜仅露实机能看到的部位。起帧，七号手套悬在金属护板上方。先听女孩把问题说完，53.68 秒落指并离板，54.69 秒第二次落指，再用前臂撑住。54.74 秒只出现视觉回显。落帧，两次受力后手背压稳，身体刚开始升起。66° 主观，敲击仅带来很小的俯仰响应，禁止全屏推拉。金属接缝高光随敲击移位，亮度稳定。两次接触各自有接触阴影和几滴水，回显由引擎独立绘制。用真实关节、受力与物体视差，避免拉伸、滑步、镜像和装备变形。画面无字幕、无 UI、无水印，不合成台词。

> Last Train Out, South Bank. Original industrial science fiction, landscape 16:9. For motion reference within a continuous take, maintain camera and pose continuity across beat boundaries. Reference window 51.100–56.000 s on the local cue clock. Match Seven to the supplied Ward rig, helmet and rifle references. Preserve handedness. In first person show only visible body parts. In a fixed visor view lift one armored knuckle over metal. Wait for the child’s question. Touch and release at local 2.58 seconds, then at 3.59 seconds, exactly two contacts. The forearm takes the weight after the second. Keep water displacement small and synchronized. Use articulated weight, stable contact and real parallax. No mirrored staging, morphing, baked captions, UI, logos, voice or music.

---

<a id="shot-P16"></a>

### P16 · 从海面转向城

**连续演出分拍**　试玩　·　连续演出 `0`　56.000 → 59.720 秒　·　审片帧 [1680, 1792)　·　112 帧

**起因**　转身寻找钟楼。连续轨道分拍，沿原时间轴采样。跳过时终止表演并归还控制。

**进镜**　撑地的前臂逐渐伸直

**表演**　先把重心移到膝上，再用前腿顶起。56.26 至 59.09 秒向陆侧转约半圈，59.13 秒顺着枪身低头，59.32 秒开始借暗部遮挡

**出镜**　59.72 秒肩体遮满，已朝向低岸站

**机位**　沿原旋转方向从 66° 放到 72°，无剪切穿墙

**光色**　由海侧冷光转到栈道灯下，红信号仍亮

**特效**　湿透的护腕滴水，脚下残水被靴底挤开，暗部代替白闪

**声音**　娜特说清钟楼目标，59.60 秒进七号答复，59.18、59.54 秒脚步跨切

**验收**　主角站起分为受力、推膝、抬胸三个动作。向城转身后海在背后

**同步点**　56.260 s / f1688 转向内陆　·　59.090 s / f1773 转向结束　·　59.600 s / f1788 七号回应　·　59.720 s / f1792 接实机跑步

`route`　已绑定　0 组第 56.000 秒起　·　干声第 56.110 秒起

> Lowbank's flooding. We need a green light at the belfry.<br>
> 低岸站进水了。得让钟楼的信号灯转绿，车才能走。

绑定　`audio/rail_english/prologue/route.wav`

`promise`　已绑定　0 组第 59.600 秒起　·　干声第 59.710 秒起　·　跨到下拍

> Seven here. I'm alive. I'm heading to the station.<br>
> 七号。我还活着。等我，我往车站去。

绑定　`audio/rail_english/prologue/promise.wav`

**工程参考**　`game/induction/FrontLine.tscn`　`game/seven/quay/Quay.tscn`　`game/induction/visor_telemetry.gd`　`audio/last_train/seven_wake.wav`　`game/induction/front_line.gd`　`assets/models/V2-MARINE/V2-MARINE.tscn`　`game/seven/helm/Head.tscn`　`game/induction/orders.gd`

**可选旧稿**　`export/GRAVEFARE-20261222/Stills/02-South-Bank.jpg`　`export/GRAVEFARE-CG-01-02/models/helmet.png`　`export/GRAVEFARE-CG-01-02/models/profile.png`

**中英文预演提示词 · 二选一**

> 《七号，归队》原创重甲科幻场景，16∶9 横屏。连续镜头的动作参考，按原机位连续采样，禁止在分拍边界硬切。序章 · 南岸防线，112 帧审片窗，事件内第 56.000 至 59.720 秒。七号是南岸重甲守军，锁定 Ward 骨架、武器、盔甲轮廓和本镜左右关系。主观镜仅露实机能看到的部位。起帧，撑地的前臂逐渐伸直。先把重心移到膝上，再用前腿顶起。56.26 至 59.09 秒向陆侧转约半圈，59.13 秒顺着枪身低头，59.32 秒开始借暗部遮挡。落帧，59.72 秒肩体遮满，已朝向低岸站。沿原旋转方向从 66° 放到 72°，无剪切穿墙。由海侧冷光转到栈道灯下，红信号仍亮。湿透的护腕滴水，脚下残水被靴底挤开，暗部代替白闪。用真实关节、受力与物体视差，避免拉伸、滑步、镜像和装备变形。画面无字幕、无 UI、无水印，不合成台词。

> Last Train Out, South Bank. Original industrial science fiction, landscape 16:9. For motion reference within a continuous take, maintain camera and pose continuity across beat boundaries. Reference window 56.000–59.720 s on the local cue clock. Match Seven to the supplied Ward rig, helmet and rifle references. Preserve handedness. In first person show only visible body parts. Push up through forearm and knee, then drive the heavy torso upright. Turn roughly half a circle from cold sea light to a lit inland catwalk. Let the weapon lower through frame as a real occluder closes the image. Preserve the running direction under cover. Use articulated weight, stable contact and real parallax. No mirrored staging, morphing, baked captions, UI, logos, voice or music.

---

<a id="shot-P17"></a>

### P17 · 把枪交还玩家

**连续演出分拍**　试玩　·　连续演出 `0`　59.720 → 63.800 秒　·　审片帧 [1792, 1914)　·　122 帧

**起因**　第一关出生视角。连续轨道分拍，沿原时间轴采样。跳过时终止表演并归还控制。

**进镜**　由同一块暗面出，步频承接前镜

**表演**　沿实际出生相机后方 1.9 米向前跑进基准，3.5 秒内收完偏移。先稳定枪口再收边幕，最后让玩家看见左侧维修廊入口

**出镜**　视点与出生相机重合，触控控件有完整净空

**机位**　随出生相机 FOV 加 3° 逐渐归零，最后不拖镜

**光色**　检修廊左侧灯为下一目标，低处反射短而清楚

**特效**　装甲晃动先衰减，实机控制层单独出现。全片不烘焙触屏按钮

**声音**　完整保留 promise，脚步对齐 BOOTS 尾段，接管后音轨不得重播

**验收**　63.80 秒可立刻瞄准和迈步。对照实机首帧，地平线和可走方向无跳变

**同步点**　61.600 s / f1848 边幕开始收起　·　63.220 s / f1897 相机位置偏移收完　·　63.800 s / f1914 归还操作

`promise`　已绑定　0 组第 59.600 秒起　·　干声第 59.710 秒起　·　承前，不重播

> Seven here. I'm alive. I'm heading to the station.<br>
> 七号。我还活着。等我，我往车站去。

绑定　`audio/rail_english/prologue/promise.wav`

**工程参考**　`game/induction/FieldBelfry.tscn`　`game/seven/quay/Quay.tscn`　`game/induction/visor_telemetry.gd`　`assets/client/greyline/armory/LastLight.tscn`　`game/induction/FrontLine.tscn`　`game/induction/front_line.gd`　`assets/models/V2-MARINE/V2-MARINE.tscn`　`game/seven/helm/Head.tscn`　`game/induction/orders.gd`

**可选旧稿**　`export/GRAVEFARE-20261222/Stills/02-South-Bank.jpg`　`export/GRAVEFARE-CG-01-02/models/helmet.png`　`export/GRAVEFARE-CG-01-02/models/profile.png`

**中英文预演提示词 · 二选一**

> 《七号，归队》原创重甲科幻场景，16∶9 横屏。连续镜头的动作参考，按原机位连续采样，禁止在分拍边界硬切。序章 · 南岸防线，122 帧审片窗，事件内第 59.720 至 63.800 秒。七号是南岸重甲守军，锁定 Ward 骨架、武器、盔甲轮廓和本镜左右关系。主观镜仅露实机能看到的部位。起帧，由同一块暗面出，步频承接前镜。沿实际出生相机后方 1.9 米向前跑进基准，3.5 秒内收完偏移。先稳定枪口再收边幕，最后让玩家看见左侧维修廊入口。落帧，视点与出生相机重合，触控控件有完整净空。随出生相机 FOV 加 3° 逐渐归零，最后不拖镜。检修廊左侧灯为下一目标，低处反射短而清楚。装甲晃动先衰减，实机控制层单独出现。全片不烘焙触屏按钮。用真实关节、受力与物体视差，避免拉伸、滑步、镜像和装备变形。画面无字幕、无 UI、无水印，不合成台词。

> Last Train Out, South Bank. Original industrial science fiction, landscape 16:9. For motion reference within a continuous take, maintain camera and pose continuity across beat boundaries. Reference window 59.720–63.800 s on the local cue clock. Match Seven to the supplied Ward rig, helmet and rifle references. Preserve handedness. In first person show only visible body parts. Come out from under the same dark shoulder and run into Seven’s real spawn view, starting 1.9 m behind the gameplay camera. Bleed off motion in 3.5 seconds. Frame the left service gallery clearly. End entirely aligned with the playable viewpoint. Use articulated weight, stable contact and real parallax. No mirrored staging, morphing, baked captions, UI, logos, voice or music.

---

<a id="part-B"></a>

## 第一章 · 钟楼断讯 · Lowbank

七号给列车开路，艾莉第一次把他算进去。

场景　`game/induction/FieldBelfry.tscn`　·　触发依据　`game/induction/field_mission.gd`

| 卡号 | 取材内容 | 事件或取材窗 | 时长 | 用途 |
|---|---|---|---:|---|
| [B01](#shot-B01) | 还有几个人 | 1 | 3.500 s | 实机取材与独立预演 |
| [B02](#shot-B02) | 只剩我 | 1 | 2.200 s | 实机取材与独立预演 |
| [B03](#shot-B03) | 廊底的拉杆 | field.winch | 3.055 s | 实机取材与独立预演 |
| [B04](#shot-B04) | 起桥，信号仍红 | 5 | 3.900 s | 实机取材与独立预演 |
| [B05](#shot-B05) | 越过去 | 7 | 3.300 s | 实机取材与独立预演 |
| [B06](#shot-B06) | 信号减弱 | field.signal_lost | 3.390 s | 实机取材与独立预演 |
| [B07](#shot-B07) | 别等我 | 9 | 3.800 s | 实机取材与独立预演 |
| [B08](#shot-B08) | 空下的轨道 | 12 | 5.500 s | 实机取材与独立预演 |
| [B09](#shot-B09) | 把七号算进去 | 12 | 4.300 s | 实机取材与独立预演 |
| [B10](#shot-B10) | 下一站在哪儿 | 12 | 2.900 s | 实机取材与独立预演 |

<a id="shot-B01"></a>

### B01 · 还有几个人

**实机取材与独立预演**　试玩　·　通讯窗口 `1`　0.000 → 3.500 秒　·　审片帧 [0, 105)　·　105 帧

**起因**　维修廊首次接敌。玩家实时控制，下一事件或结算可截断。

**进镜**　出生位置走出遮雨棚，红灯与断桥在远处

**表演**　七号将枪口从低位带起，贴近临时坡道，切入左侧维修廊。路上给一名扑来的近敌完整剪影

**出镜**　枪口跟到肩线，敌人在玩家可追踪的区域

**机位**　实录走位取第一人称中距，补片可用 28 mm 贴肩，不能强制转向

**光色**　红灯压住蓝灰水面，左廊边灯照湿鞋迹

**特效**　湿鞋迹前景，近敌扬起水花，钟楼独立留在远景

**声音**　howmany 从通讯开始后 0.29 秒进，机械声避让对白中频

**验收**　即使关闭字幕，仍能指出断桥、维修廊、钟楼三个方向。靠近敌人不抢输入

`howmany`　已绑定　1 组第 0.000 秒起　·　干声第 0.290 秒起

> Seven, how many of you are left?<br>
> 七号，你那边还有几个人？

绑定　`audio/rail_english/howmany.wav`

**工程参考**　`game/induction/FieldBelfry.tscn`　`assets/client/greyline/breakage/Concourse.tscn`　`assets/client/greyline/armory/LastLight.tscn`　`game/induction/creatures/FieldXeno.tscn`　`game/induction/field_mission.gd`　`assets/models/V2-MARINE/V2-MARINE.tscn`　`game/seven/helm/Head.tscn`　`game/induction/field_transmission.gd`

**可选旧稿**　`export/GRAVEFARE-20261222/Stills/03-Belfry.jpg`　`export/GRAVEFARE-CG-01-02/models/helmet.png`

**中英文预演提示词 · 二选一**

> 《七号，归队》原创重甲科幻场景，16∶9 横屏。供独立预演的干净画面。不得用这条视频接管游戏操作。第一章 · 钟楼断讯，105 帧审片窗，事件内第 0.000 至 3.500 秒。保持主角七号的深青重甲、封闭头盔与青色横视窗。主观镜保持实际持枪侧，特写只露本镜需要的部位。起帧，出生位置走出遮雨棚，红灯与断桥在远处。七号将枪口从低位带起，贴近临时坡道，切入左侧维修廊。路上给一名扑来的近敌完整剪影。落帧，枪口跟到肩线，敌人在玩家可追踪的区域。实录走位取第一人称中距，补片可用 28 mm 贴肩，不能强制转向。红灯压住蓝灰水面，左廊边灯照湿鞋迹。湿鞋迹前景，近敌扬起水花，钟楼独立留在远景。用真实关节、受力与物体视差，避免拉伸、滑步、镜像和装备变形。画面无字幕、无 UI、无水印，不合成台词。

> Last Train Out, Lowbank. Original industrial science fiction, landscape 16:9. Independent motion previsualization, never replace gameplay or claim to be a play capture. Reference window 0.000–3.500 s on the local cue clock. Keep Seven’s original heavy teal armor, sealed helmet and cyan visor. Respect weapon handedness and crop to the intended body area. From Seven’s playable perspective move under a low canopy toward the left service gallery. Keep a red signal, a broken crossing and the distant tower readable in depth. Raise the weapon as one low silhouette splashes into range. For a concept take keep close, 28 mm over the shoulder. Use articulated weight, stable contact and real parallax. No mirrored staging, morphing, baked captions, UI, logos, voice or music.

---

<a id="shot-B02"></a>

### B02 · 只剩我

**实机取材与独立预演**　试玩　·　通讯窗口 `1`　3.500 → 5.700 秒　·　审片帧 [105, 171)　·　66 帧

**起因**　首次射击后回答。玩家实时控制，下一事件或结算可截断。

**进镜**　七号枪口已经指向近敌

**表演**　手指扣下，枪托压肩，武器复进。尾声重心移至前脚，头盔仅有一次轻微下沉

**出镜**　枪口回到清晰的前路，话说完继续走

**机位**　跟随玩家瞄准，非狙击枪不开镜。补拍仅用 35 mm 肩侧观察一次后坐

**光色**　枪焰照亮手套底面，背后红灯曝光保持

**特效**　枪焰先于近敌碎屑，碎屑几帧内退到瞄准区外

**声音**　alone 延后 0.49 秒，给回答留一口气，别自动停火

**验收**　能分开起枪、受力、复进三个姿势。回答不触发硬停顿

`alone`　已绑定　1 组第 3.500 秒起　·　干声第 3.990 秒起

> Just me.<br>
> ……就我一个。

绑定　`audio/rail_english/alone.wav`

**工程参考**　`game/induction/FieldBelfry.tscn`　`assets/client/greyline/armory/LastLight.tscn`　`game/induction/creatures/FieldXeno.tscn`　`effects/field_hit/FieldHit.tscn`　`game/induction/field_mission.gd`　`assets/models/V2-MARINE/V2-MARINE.tscn`　`game/seven/helm/Head.tscn`　`game/induction/field_transmission.gd`

**可选旧稿**　`export/GRAVEFARE-20261222/Stills/03-Belfry.jpg`　`export/GRAVEFARE-CG-01-02/models/helmet.png`

**中英文预演提示词 · 二选一**

> 《七号，归队》原创重甲科幻场景，16∶9 横屏。供独立预演的干净画面。不得用这条视频接管游戏操作。第一章 · 钟楼断讯，66 帧审片窗，事件内第 3.500 至 5.700 秒。保持主角七号的深青重甲、封闭头盔与青色横视窗。主观镜保持实际持枪侧，特写只露本镜需要的部位。起帧，七号枪口已经指向近敌。手指扣下，枪托压肩，武器复进。尾声重心移至前脚，头盔仅有一次轻微下沉。落帧，枪口回到清晰的前路，话说完继续走。跟随玩家瞄准，非狙击枪不开镜。补拍仅用 35 mm 肩侧观察一次后坐。枪焰照亮手套底面，背后红灯曝光保持。枪焰先于近敌碎屑，碎屑几帧内退到瞄准区外。用真实关节、受力与物体视差，避免拉伸、滑步、镜像和装备变形。画面无字幕、无 UI、无水印，不合成台词。

> Last Train Out, Lowbank. Original industrial science fiction, landscape 16:9. Independent motion previsualization, never replace gameplay or claim to be a play capture. Reference window 3.500–5.700 s on the local cue clock. Keep Seven’s original heavy teal armor, sealed helmet and cyan visor. Respect weapon handedness and crop to the intended body area. Track one deliberate shot from the established line. Let the stock compress into Seven’s shoulder and recover before he answers. A brief downward helmet dip gives the reply weight. Preserve the distant red signal between flashes and leave a clear route beyond the weapon. Use articulated weight, stable contact and real parallax. No mirrored staging, morphing, baked captions, UI, logos, voice or music.

---

<a id="shot-B03"></a>

### B03 · 廊底的拉杆

**实机取材与独立预演**　试玩　·　通讯窗口 `field.winch`　0.000 → 3.055 秒　·　审片帧 [0, 92)　·　92 帧

**起因**　绞盘提示仍有效时。仅目标仍有效且通信空闲时出现，可被下一事件截断。

**进镜**　前方维修廊变窄，手边暂时无敌

**表演**　沿缆绳看向廊道尽头，枪口避开把手，手套尚未抓紧

**出镜**　拉杆保持原位，闸索松弛

**机位**　实机沿缆线略向下看，补拍 50 mm 只拉一次焦

**光色**　琥珀灯顺着磨亮的杆柄反射，水面低一档

**特效**　手轮根部渗水缓慢滴落，夹片有跳动反光

**声音**　field.winch 只在有效目标期间出现，延后 0.28 秒，已操作立即让出声道

**验收**　目标提前完成时，空白处直接接 B04，不必强求播完

`field.winch`　已绑定　field.winch 组第 0.000 秒起　·　干声第 0.280 秒起

> NAT SHAW   Pull the winch lever at the end of the passage.<br>
> 娜塔莉   绞盘在廊道尽头，拉下它的扳手。

绑定　`audio/rail_english/field.winch.wav`

**工程参考**　`game/induction/FieldBelfry.tscn`　`game/greyline/nave/Casting.res`　`game/induction/gallery/Gallery.tscn`　`game/induction/field_mission.gd`　`assets/models/V2-MARINE/V2-MARINE.tscn`　`game/seven/helm/Head.tscn`　`game/induction/field_transmission.gd`

**可选旧稿**　`export/GRAVEFARE-20261222/Stills/03-Belfry.jpg`　`export/GRAVEFARE-CG-01-02/models/helmet.png`　`export/GRAVEFARE-CG-01-02/models/casting.png`

**中英文预演提示词 · 二选一**

> 《七号，归队》原创重甲科幻场景，16∶9 横屏。供独立预演的干净画面。不得用这条视频接管游戏操作。第一章 · 钟楼断讯，92 帧审片窗，事件内第 0.000 至 3.055 秒。保持主角七号的深青重甲、封闭头盔与青色横视窗。主观镜保持实际持枪侧，特写只露本镜需要的部位。起帧，前方维修廊变窄，手边暂时无敌。沿缆绳看向廊道尽头，枪口避开把手，手套尚未抓紧。落帧，拉杆保持原位，闸索松弛。实机沿缆线略向下看，补拍 50 mm 只拉一次焦。琥珀灯顺着磨亮的杆柄反射，水面低一档。手轮根部渗水缓慢滴落，夹片有跳动反光。用真实关节、受力与物体视差，避免拉伸、滑步、镜像和装备变形。画面无字幕、无 UI、无水印，不合成台词。

> Last Train Out, Lowbank. Original industrial science fiction, landscape 16:9. Independent motion previsualization, never replace gameplay or claim to be a play capture. Reference window 0.000–3.055 s on the local cue clock. Keep Seven’s original heavy teal armor, sealed helmet and cyan visor. Respect weapon handedness and crop to the intended body area. Follow a slack cable along the narrow service passage to the winch lever. Lower Seven’s muzzle just enough to reveal worn metal and one dripping clamp. Rack focus once toward the lever. End before the grip closes, with the mechanism still slack. Use articulated weight, stable contact and real parallax. No mirrored staging, morphing, baked captions, UI, logos, voice or music.

---

<a id="shot-B04"></a>

### B04 · 起桥，信号仍红

**实机取材与独立预演**　试玩　·　通讯窗口 `5`　0.000 → 3.900 秒　·　审片帧 [0, 117)　·　117 帧

**起因**　检修桥驱动。玩家实时控制，下一事件或结算可截断。

**进镜**　手伸向拉杆，松索仍有下垂

**表演**　七号先沉肩再压杆，缆索弹直，检修桥移动。通过桥板遮挡边缘看到列车尚未开动

**出镜**　桥板接近水平，信号仍红

**机位**　实机瞄准拉杆后沿绞盘看向桥，补镜 35 mm 低侧 3/4 角

**光色**　桥下水光扫过钢索，红色警示保持亮度

**特效**　收索、桥面位移、积水顺台阶落下，禁止和绿信号同时发生

**声音**　winch 是告知司机等钟声。此处仅有机械声，无发车提示

**验收**　接触有脚下借力，钢索先绷紧。这里没有绿灯或开车

`winch`　已绑定　5 组第 0.000 秒起　·　干声第 0.290 秒起

> Nat, when you hear that bell, go.<br>
> 娜特，听见钟响就开车。

绑定　`audio/rail_english/winch.wav`

**工程参考**　`game/induction/FieldBelfry.tscn`　`game/greyline/nave/Casting.res`　`game/induction/gallery/Gallery.tscn`　`game/seven/harness/HandRig.tscn`　`game/induction/field_mission.gd`　`assets/models/V2-MARINE/V2-MARINE.tscn`　`game/seven/helm/Head.tscn`　`game/induction/field_transmission.gd`

**可选旧稿**　`export/GRAVEFARE-20261222/Stills/03-Belfry.jpg`　`export/GRAVEFARE-CG-01-02/models/helmet.png`　`export/GRAVEFARE-CG-01-02/models/casting.png`

**中英文预演提示词 · 二选一**

> 《七号，归队》原创重甲科幻场景，16∶9 横屏。供独立预演的干净画面。不得用这条视频接管游戏操作。第一章 · 钟楼断讯，117 帧审片窗，事件内第 0.000 至 3.900 秒。保持主角七号的深青重甲、封闭头盔与青色横视窗。主观镜保持实际持枪侧，特写只露本镜需要的部位。起帧，手伸向拉杆，松索仍有下垂。七号先沉肩再压杆，缆索弹直，检修桥移动。通过桥板遮挡边缘看到列车尚未开动。落帧，桥板接近水平，信号仍红。实机瞄准拉杆后沿绞盘看向桥，补镜 35 mm 低侧 3/4 角。桥下水光扫过钢索，红色警示保持亮度。收索、桥面位移、积水顺台阶落下，禁止和绿信号同时发生。用真实关节、受力与物体视差，避免拉伸、滑步、镜像和装备变形。画面无字幕、无 UI、无水印，不合成台词。

> Last Train Out, Lowbank. Original industrial science fiction, landscape 16:9. Independent motion previsualization, never replace gameplay or claim to be a play capture. Reference window 0.000–3.900 s on the local cue clock. Keep Seven’s original heavy teal armor, sealed helmet and cyan visor. Respect weapon handedness and crop to the intended body area. Brace Seven’s hips and press down the lever through a full arc. Show the cable pull tight before the maintenance bridge starts to rise. Water slips from each tread. Remain low and three-quarter to the winch, ending on the red signal and stationary train. Use articulated weight, stable contact and real parallax. No mirrored staging, morphing, baked captions, UI, logos, voice or music.

---

<a id="shot-B05"></a>

### B05 · 越过去

**实机取材与独立预演**　试玩　·　通讯窗口 `7`　0.000 → 3.300 秒　·　审片帧 [0, 99)　·　99 帧

**起因**　到达钟下中继。玩家实时控制，下一事件或结算可截断。

**进镜**　脚下桥面已经平稳，钟下中继在前

**表演**　沿左侧护栏穿过，主体转回钟塔。先扫出钟体轮廓，再落回信号台

**出镜**　信号台控制柄占据画面中下，身后水线还在

**机位**　第一人称实走，求稳不强制拉焦。补片用 24 mm 把高低关系装进一镜

**光色**　钟脊是暖边光，桥面反射更冷，面板保持可辨

**特效**　廊顶水滴经过镜头一侧，中继只有待机灯

**声音**　arrival 保留娜特的辨认语气，脚步与顶棚回响自然衔接

**验收**　先过桥再到台，不从水侧穿墙。瞄准、移动均可用

`arrival`　已绑定　7 组第 0.000 秒起　·　干声第 0.290 秒起

> I see you, Seven! Hit the relay under the bell.<br>
> 看见你了，七号！启动钟下的中继器。

绑定　`audio/rail_english/arrival.wav`

**工程参考**　`game/induction/FieldBelfry.tscn`　`game/seven/terminal/RelayReader.tscn`　`assets/client/greyline/fittings/BellRelay.tres`　`game/induction/field_mission.gd`　`assets/models/V2-MARINE/V2-MARINE.tscn`　`game/seven/helm/Head.tscn`　`game/induction/field_transmission.gd`

**可选旧稿**　`export/GRAVEFARE-20261222/Stills/03-Belfry.jpg`　`export/GRAVEFARE-CG-01-02/models/helmet.png`

**中英文预演提示词 · 二选一**

> 《七号，归队》原创重甲科幻场景，16∶9 横屏。供独立预演的干净画面。不得用这条视频接管游戏操作。第一章 · 钟楼断讯，99 帧审片窗，事件内第 0.000 至 3.300 秒。保持主角七号的深青重甲、封闭头盔与青色横视窗。主观镜保持实际持枪侧，特写只露本镜需要的部位。起帧，脚下桥面已经平稳，钟下中继在前。沿左侧护栏穿过，主体转回钟塔。先扫出钟体轮廓，再落回信号台。落帧，信号台控制柄占据画面中下，身后水线还在。第一人称实走，求稳不强制拉焦。补片用 24 mm 把高低关系装进一镜。钟脊是暖边光，桥面反射更冷，面板保持可辨。廊顶水滴经过镜头一侧，中继只有待机灯。用真实关节、受力与物体视差，避免拉伸、滑步、镜像和装备变形。画面无字幕、无 UI、无水印，不合成台词。

> Last Train Out, Lowbank. Original industrial science fiction, landscape 16:9. Independent motion previsualization, never replace gameplay or claim to be a play capture. Reference window 0.000–3.300 s on the local cue clock. Keep Seven’s original heavy teal armor, sealed helmet and cyan visor. Respect weapon handedness and crop to the intended body area. Walk the leveled bridge by its left rail. Tilt just far enough to understand the bell above the relay and return to the physical control below. Keep dripping water on one edge and a cold reflected strip on the bridge. End at the unpowered relay. Use articulated weight, stable contact and real parallax. No mirrored staging, morphing, baked captions, UI, logos, voice or music.

---

<a id="shot-B06"></a>

### B06 · 信号减弱

**实机取材与独立预演**　试玩　·　通讯窗口 `field.signal_lost`　0.000 → 3.390 秒　·　审片帧 [0, 102)　·　102 帧

**起因**　防守时离开中继。仅目标仍有效且通信空闲时出现，可被下一事件截断。

**进镜**　玩家离开中继，对讲信号开始衰减

**表演**　七号一边掩护一边后撤到中继，枪口与来敌运动方向一致

**出镜**　脚下回到守点范围，弱信号提示消退

**机位**　实机向后撤，不反打。预演可让钟柱擦过画边体现退步

**光色**　从暗廊回到暖色灯心，光心不覆准星

**特效**　边缘压迫与中继灯独立，避免把提示做成全屏受伤

**声音**　field.signal_lost 的 0.28 秒前置量保留，返回区域时可中止

**验收**　只在信号下降路线取材，未离开守点的版本整镜跳过

`field.signal_lost`　已绑定　field.signal_lost 组第 0.000 秒起　·　干声第 0.280 秒起

> NAT SHAW   Signal's fading! Back to the relay, Seven.<br>
> 娜塔莉   信号在掉！七号，回中继器旁边。

绑定　`audio/rail_english/field.signal_lost.wav`

**工程参考**　`game/induction/FieldBelfry.tscn`　`game/seven/terminal/RelayReader.tscn`　`game/induction/creatures/FieldXeno.tscn`　`effects/field_hit/FieldHit.tscn`　`game/induction/field_mission.gd`　`assets/models/V2-MARINE/V2-MARINE.tscn`　`game/seven/helm/Head.tscn`　`game/induction/field_transmission.gd`

**可选旧稿**　`export/GRAVEFARE-20261222/Stills/03-Belfry.jpg`　`export/GRAVEFARE-CG-01-02/models/helmet.png`

**中英文预演提示词 · 二选一**

> 《七号，归队》原创重甲科幻场景，16∶9 横屏。供独立预演的干净画面。不得用这条视频接管游戏操作。第一章 · 钟楼断讯，102 帧审片窗，事件内第 0.000 至 3.390 秒。保持主角七号的深青重甲、封闭头盔与青色横视窗。主观镜保持实际持枪侧，特写只露本镜需要的部位。起帧，玩家离开中继，对讲信号开始衰减。七号一边掩护一边后撤到中继，枪口与来敌运动方向一致。落帧，脚下回到守点范围，弱信号提示消退。实机向后撤，不反打。预演可让钟柱擦过画边体现退步。从暗廊回到暖色灯心，光心不覆准星。边缘压迫与中继灯独立，避免把提示做成全屏受伤。用真实关节、受力与物体视差，避免拉伸、滑步、镜像和装备变形。画面无字幕、无 UI、无水印，不合成台词。

> Last Train Out, Lowbank. Original industrial science fiction, landscape 16:9. Independent motion previsualization, never replace gameplay or claim to be a play capture. Reference window 0.000–3.390 s on the local cue clock. Keep Seven’s original heavy teal armor, sealed helmet and cyan visor. Respect weapon handedness and crop to the intended body area. Backpedal toward the relay while holding the weapon on the same advancing target. Let a column slide past the edge to prove real movement. Return from the dark corridor into the pool of warm signal light. Hold the sight line throughout. Use articulated weight, stable contact and real parallax. No mirrored staging, morphing, baked captions, UI, logos, voice or music.

---

<a id="shot-B07"></a>

### B07 · 别等我

**实机取材与独立预演**　试玩　·　通讯窗口 `9`　0.000 → 3.800 秒　·　审片帧 [0, 114)　·　114 帧

**起因**　钟响，允许发车。玩家实时控制，下一事件或结算可截断。

**进镜**　铜钟在上，信号灯仍红

**表演**　中继完成后信号转绿，七号让出列车的方向，自己转向南岸来敌。以一记稳枪动作停住

**出镜**　列车离开视域，准星指向逆行方向

**机位**　在人可控范围内回看，补拍 32 mm 侧移固定地平线

**光色**　绿色反光在积水上展开，过车暖光退到画外

**特效**　电气触点亮起，桥面雨水微震，车轮运动后出现横向反光

**声音**　保住 rear 的最后一句。钟声是叙事动机，实机音源需先确认

**验收**　对比 B04，只有此处信号才放行。不得把叙事钟声写成已绑定实录

`rear`　已绑定　9 组第 0.000 秒起　·　干声第 0.290 秒起

> I'll hold the south bank. Don't wait for me.<br>
> 南岸交给我。别等我。

绑定　`audio/rail_english/rear.wav`

**工程参考**　`game/induction/FieldBelfry.tscn`　`game/seven/terminal/RelayReader.tscn`　`game/greyline/nave/BelfryIron.tscn`　`game/induction/field_mission.gd`　`assets/models/V2-MARINE/V2-MARINE.tscn`　`game/seven/helm/Head.tscn`　`game/induction/field_transmission.gd`

**可选旧稿**　`export/GRAVEFARE-CG-01-02/ref/train.jpg`　`export/GRAVEFARE-20261222/Stills/03-Belfry.jpg`　`export/GRAVEFARE-CG-01-02/models/helmet.png`

**中英文预演提示词 · 二选一**

> 《七号，归队》原创重甲科幻场景，16∶9 横屏。供独立预演的干净画面。不得用这条视频接管游戏操作。第一章 · 钟楼断讯，114 帧审片窗，事件内第 0.000 至 3.800 秒。保持主角七号的深青重甲、封闭头盔与青色横视窗。主观镜保持实际持枪侧，特写只露本镜需要的部位。起帧，铜钟在上，信号灯仍红。中继完成后信号转绿，七号让出列车的方向，自己转向南岸来敌。以一记稳枪动作停住。落帧，列车离开视域，准星指向逆行方向。在人可控范围内回看，补拍 32 mm 侧移固定地平线。绿色反光在积水上展开，过车暖光退到画外。电气触点亮起，桥面雨水微震，车轮运动后出现横向反光。用真实关节、受力与物体视差，避免拉伸、滑步、镜像和装备变形。画面无字幕、无 UI、无水印，不合成台词。

> Last Train Out, Lowbank. Original industrial science fiction, landscape 16:9. Independent motion previsualization, never replace gameplay or claim to be a play capture. Reference window 0.000–3.800 s on the local cue clock. Keep Seven’s original heavy teal armor, sealed helmet and cyan visor. Respect weapon handedness and crop to the intended body area. When the relay confirms, let the signal turn green. Seven clears the path of the outgoing train then faces the approaching threat in the opposite direction. Keep the platform horizon steady. Warm car lights recede while green reflections spread across the water. Use articulated weight, stable contact and real parallax. No mirrored staging, morphing, baked captions, UI, logos, voice or music.

---

<a id="shot-B08"></a>

### B08 · 空下的轨道

**实机取材与独立预演**　试玩　·　通讯窗口 `12`　0.000 → 5.500 秒　·　审片帧 [0, 165)　·　165 帧

**起因**　清场步骤中追加通讯，第 12 组对白。清场期间追加通讯，到达结算口可截断。

**进镜**　末节车厢的反光已远，七号仍在后方

**表演**　七号肩后看空轨，远处暖光断续消失。枪身向下松一点，随后回扫追兵

**出镜**　枪口留在下半，远处仅一线微光

**机位**　实机边防守边扫视。独立补镜 45 mm 压近轨道消失点

**光色**　暖灯由多变少，靠角色暗部的冷反射保持可见

**特效**　一层轻薄冷雾过轨，水面尾波消散，远处不要突然冒出一列新车

**声音**　count 在守南岸时排队。保留司机报完 47 后的间隙，别加旁白

**验收**　只在沿线仍有威胁时保留枪口警戒。快出关可能截断通讯，实录及时标记

`count`　已绑定　12 组第 0.000 秒起　·　干声第 0.290 秒起

> Seven, we're out of the tunnel. All forty-seven safe.<br>
> 七号，我们出隧道了。四十七个人都平安。

绑定　`audio/rail_english/count.wav`

**工程参考**　`game/induction/FieldBelfry.tscn`　`game/seven/terminal/RelayReader.tscn`　`game/induction/field_mission.gd`　`assets/models/V2-MARINE/V2-MARINE.tscn`　`game/seven/helm/Head.tscn`　`game/induction/field_transmission.gd`

**可选旧稿**　`export/GRAVEFARE-CG-01-02/ref/train.jpg`　`export/GRAVEFARE-CG-01-02/ref/rear.jpg`　`export/GRAVEFARE-20261222/Stills/03-Belfry.jpg`　`export/GRAVEFARE-CG-01-02/models/helmet.png`

**中英文预演提示词 · 二选一**

> 《七号，归队》原创重甲科幻场景，16∶9 横屏。供独立预演的干净画面。不得用这条视频接管游戏操作。第一章 · 钟楼断讯，165 帧审片窗，事件内第 0.000 至 5.500 秒。保持主角七号的深青重甲、封闭头盔与青色横视窗。主观镜保持实际持枪侧，特写只露本镜需要的部位。起帧，末节车厢的反光已远，七号仍在后方。七号肩后看空轨，远处暖光断续消失。枪身向下松一点，随后回扫追兵。落帧，枪口留在下半，远处仅一线微光。实机边防守边扫视。独立补镜 45 mm 压近轨道消失点。暖灯由多变少，靠角色暗部的冷反射保持可见。一层轻薄冷雾过轨，水面尾波消散，远处不要突然冒出一列新车。用真实关节、受力与物体视差，避免拉伸、滑步、镜像和装备变形。画面无字幕、无 UI、无水印，不合成台词。

> Last Train Out, Lowbank. Original industrial science fiction, landscape 16:9. Independent motion previsualization, never replace gameplay or claim to be a play capture. Reference window 0.000–5.500 s on the local cue clock. Keep Seven’s original heavy teal armor, sealed helmet and cyan visor. Respect weapon handedness and crop to the intended body area. Stay with Seven covering the empty rails. Let the final amber carriage lights fall away one by one through a thin veil of mist. Lower the muzzle slightly and sweep for pursuit. Use the track’s vanishing point to hold the silence after the count of forty-seven. Use articulated weight, stable contact and real parallax. No mirrored staging, morphing, baked captions, UI, logos, voice or music.

---

<a id="shot-B09"></a>

### B09 · 把七号算进去

**实机取材与独立预演**　试玩　·　通讯窗口 `12`　5.500 → 9.800 秒　·　审片帧 [165, 294)　·　129 帧

**起因**　女孩第一次多算一人。清场期间追加通讯，到达结算口可截断。

**进镜**　枪口在低处，头盔边缘仍有水

**表演**　艾莉纠正司机时，七号原本要换握的手停半拍，手套松一点再握稳，头朝发车方向略偏

**出镜**　肩还是朝南岸，视线多留半秒

**机位**　现场保持玩家视点，补镜 65 mm 只拍手和肩后号牌

**光色**　远处暖反光一闪即过，七号肩章保留象牙色

**特效**　微小雨丝和枪带惯性，在手停后才跟着停，拒绝浮动数字

**声音**　correction 先给女孩语气，设备声避开 Forty-eight，七号不抢答

**验收**　让人读懂是把七号计算在内，画面不能让观众误以为他已上车

`correction`　已绑定　12 组第 5.500 秒起　·　干声第 5.790 秒起

> Forty-eight! You forgot to count Seven.<br>
> 四十八个！你忘了算七号！

绑定　`audio/rail_english/correction.wav`

**工程参考**　`game/induction/FieldBelfry.tscn`　`game/seven/harness/HandRig.tscn`　`game/seven/helm/Head.tscn`　`game/induction/field_mission.gd`　`assets/models/V2-MARINE/V2-MARINE.tscn`　`game/induction/field_transmission.gd`

**可选旧稿**　`export/GRAVEFARE-CG-01-02/ref/train.jpg`　`export/GRAVEFARE-20261222/Stills/03-Belfry.jpg`　`export/GRAVEFARE-CG-01-02/models/helmet.png`

**中英文预演提示词 · 二选一**

> 《七号，归队》原创重甲科幻场景，16∶9 横屏。供独立预演的干净画面。不得用这条视频接管游戏操作。第一章 · 钟楼断讯，129 帧审片窗，事件内第 5.500 至 9.800 秒。保持主角七号的深青重甲、封闭头盔与青色横视窗。主观镜保持实际持枪侧，特写只露本镜需要的部位。起帧，枪口在低处，头盔边缘仍有水。艾莉纠正司机时，七号原本要换握的手停半拍，手套松一点再握稳，头朝发车方向略偏。落帧，肩还是朝南岸，视线多留半秒。现场保持玩家视点，补镜 65 mm 只拍手和肩后号牌。远处暖反光一闪即过，七号肩章保留象牙色。微小雨丝和枪带惯性，在手停后才跟着停，拒绝浮动数字。用真实关节、受力与物体视差，避免拉伸、滑步、镜像和装备变形。画面无字幕、无 UI、无水印，不合成台词。

> Last Train Out, Lowbank. Original industrial science fiction, landscape 16:9. Independent motion previsualization, never replace gameplay or claim to be a play capture. Reference window 5.500–9.800 s on the local cue clock. Keep Seven’s original heavy teal armor, sealed helmet and cyan visor. Respect weapon handedness and crop to the intended body area. As the girl corrects the count, interrupt Seven’s regrip for half a beat. Let the sling swing past the arrested hand and settle as he tightens his fingers again. A small glance follows the outgoing train, shoulders still defending the platform. Use articulated weight, stable contact and real parallax. No mirrored staging, morphing, baked captions, UI, logos, voice or music.

---

<a id="shot-B10"></a>

### B10 · 下一站在哪儿

**实机取材与独立预演**　试玩　·　通讯窗口 `12`　9.800 → 12.700 秒　·　审片帧 [294, 381)　·　87 帧

**起因**　第一章末尾接下一站。清场期间追加通讯，到达结算口可截断。

**进镜**　上一镜手已握稳

**表演**　七号重新顶住枪托，问下一站，带着肩甲离开镜头右缘。补镜只允许在剪辑版用暗檐衔接厂房

**出镜**　门框短暂遮住右侧，保持面向下一条路

**机位**　主观实走，补演在 35 mm 机位用门框遮挡，不替玩家触发关卡

**光色**　冷灰廊柱最后留一道细窄的炉橙色反射

**特效**　水滴从金属转到黑场。不给钢厂提前做整片日出

**声音**　terminus 的回应延后 0.49 秒，结算与下一关音频各有独立入口

**验收**　有清晰回答后再切，快速过关缺台词时单独补录，不假装实机一次听完

`terminus`　已绑定　12 组第 9.800 秒起　·　干声第 10.290 秒起

> Where's the next stop?<br>
> ……下一站在哪儿？

绑定　`audio/rail_english/terminus.wav`

**工程参考**　`game/induction/FieldBelfry.tscn`　`game/induction/field_mission.gd`　`assets/models/V2-MARINE/V2-MARINE.tscn`　`game/seven/helm/Head.tscn`　`game/induction/field_transmission.gd`

**可选旧稿**　`export/GRAVEFARE-CG-01-02/ref/train.jpg`　`export/GRAVEFARE-CG-01-02/ref/works.jpg`　`export/GRAVEFARE-20261222/Stills/03-Belfry.jpg`　`export/GRAVEFARE-CG-01-02/models/helmet.png`

**中英文预演提示词 · 二选一**

> 《七号，归队》原创重甲科幻场景，16∶9 横屏。供独立预演的干净画面。不得用这条视频接管游戏操作。第一章 · 钟楼断讯，87 帧审片窗，事件内第 9.800 至 12.700 秒。保持主角七号的深青重甲、封闭头盔与青色横视窗。主观镜保持实际持枪侧，特写只露本镜需要的部位。起帧，上一镜手已握稳。七号重新顶住枪托，问下一站，带着肩甲离开镜头右缘。补镜只允许在剪辑版用暗檐衔接厂房。落帧，门框短暂遮住右侧，保持面向下一条路。主观实走，补演在 35 mm 机位用门框遮挡，不替玩家触发关卡。冷灰廊柱最后留一道细窄的炉橙色反射。水滴从金属转到黑场。不给钢厂提前做整片日出。用真实关节、受力与物体视差，避免拉伸、滑步、镜像和装备变形。画面无字幕、无 UI、无水印，不合成台词。

> Last Train Out, Lowbank. Original industrial science fiction, landscape 16:9. Independent motion previsualization, never replace gameplay or claim to be a play capture. Reference window 9.800–12.700 s on the local cue clock. Keep Seven’s original heavy teal armor, sealed helmet and cyan visor. Respect weapon handedness and crop to the intended body area. Reseat the stock and ask for the next stop. Follow Seven toward a dark lintel until its edge wipes a narrow strip on the right. A line of furnace orange hints at the next location. Leave the live door crossing to the player. Use articulated weight, stable contact and real parallax. No mirrored staging, morphing, baked captions, UI, logos, voice or music.

---

<a id="part-F"></a>

## 第二章 · 炉心截流 · Mercer Works

机械冲击由真实阀门触发。获准后，第一次看见有人留给七号的空位。

场景　`game/greyline/foundry/FieldFoundry.tscn`　·　触发依据　`game/greyline/foundry/field_foundry.gd`

| 卡号 | 取材内容 | 事件或取材窗 | 时长 | 用途 |
|---|---|---|---:|---|
| [F01](#shot-F01) | 炉心喘息 | 20 | 3.600 s | 实机取材与独立预演 |
| [F02](#shot-F02) | 雷认出了杰克 | 20 | 3.000 s | 实机取材与独立预演 |
| [F03](#shot-F03) | 各有一个 | 20 | 4.500 s | 实机取材与独立预演 |
| [F04H](#shot-F04H) | 蒸汽让出路 | 21 | 3.200 s | 实机取材与独立预演 |
| [F04L](#shot-F04L) | 侧门接通 | 22 | 3.300 s | 实机取材与独立预演 |
| [F05L](#shot-F05L) | 泵房逼近 | guardL | 3.200 s | 实机取材与独立预演 |
| [F05H](#shot-F05H) | 高架迎击 | guardH | 3.200 s | 实机取材与独立预演 |
| [F06L](#shot-F06L) | 泵房止挡 | gateL | 1.360 s | 仅录实机 |
| [F06H](#shot-F06H) | 高架止挡 | gateH | 1.360 s | 仅录实机 |
| [F07](#shot-F07) | 冷却水回流 | 23 | 3.200 s | 实机取材与独立预演 |
| [F08](#shot-F08) | 有人看见你 | 24 | 3.700 s | 可选独立补镜 |
| [F09](#shot-F09) | 我把书包挪开了 | 24 | 4.100 s | 可选独立补镜 |
| [F10](#shot-F10) | 主线断了 | 24 | 4.000 s | 可选独立补镜 |
| [F11](#shot-F11) | 替我留着 | 24 | 3.000 s | 可选独立补镜 |

<a id="shot-F01"></a>

### F01 · 炉心喘息

**实机取材与独立预演**　试玩　·　通讯窗口 `20`　0.000 → 3.600 秒　·　审片帧 [0, 108)　·　108 帧

**起因**　默瑟厂房入口。免费开场，第一处阀门顺序由玩家决定。

**进镜**　七号从湿冷檐下进入暖色大厅，主炉遮住中央门的一角

**表演**　脚步由水泥变格栅，先看炉壳时明时暗的竖缝，枪口再沿管线扫向分叉

**出镜**　两组不同高度的管道第一次同框，中央门未启

**机位**　实机入口前行。预演 24 mm 低肩位上仰，保留炉顶纵深

**光色**　底部偏橙，上层窗缝冷蓝，反射只落到朝炉一面

**特效**　近地蒸汽、中层热空气折射、远处炉缝脉动，门轮廓不失真

**声音**　dark 当前是字幕位，保留炉声的呼吸节拍，待配音不假唱

**验收**　第一关的冷光到此才转炉橙。能看清两条管线高度差，不要露出已冷却材质

`dark`　同名待听，未绑定　20 组第 0.000 秒起

> Mercer Works. That furnace is about to blow.<br>
> 默瑟。炉子快炸了，列车过不去。

待核原件　`audio/rail_english/dark.wav`。先听写、比词、比声线，不能按文件名直接投用。

**工程参考**　`game/greyline/foundry/FieldFoundry.tscn`　`game/greyline/hall/PressureHall.tscn`　`game/greyline/foundry/field_foundry.gd`　`assets/models/V2-MARINE/V2-MARINE.tscn`　`game/seven/helm/Head.tscn`　`game/induction/field_transmission.gd`

**可选旧稿**　`export/GRAVEFARE-CG-01-02/ref/works.jpg`　`export/GRAVEFARE-20261222/Stills/04-Foundry.jpg`　`export/GRAVEFARE-CG-01-02/models/helmet.png`

**中英文预演提示词 · 二选一**

> 《七号，归队》原创重甲科幻场景，16∶9 横屏。供独立预演的干净画面。不得用这条视频接管游戏操作。第二章 · 炉心截流，108 帧审片窗，事件内第 0.000 至 3.600 秒。保持主角七号的深青重甲、封闭头盔与青色横视窗。主观镜保持实际持枪侧，特写只露本镜需要的部位。起帧，七号从湿冷檐下进入暖色大厅，主炉遮住中央门的一角。脚步由水泥变格栅，先看炉壳时明时暗的竖缝，枪口再沿管线扫向分叉。落帧，两组不同高度的管道第一次同框，中央门未启。实机入口前行。预演 24 mm 低肩位上仰，保留炉顶纵深。底部偏橙，上层窗缝冷蓝，反射只落到朝炉一面。近地蒸汽、中层热空气折射、远处炉缝脉动，门轮廓不失真。用真实关节、受力与物体视差，避免拉伸、滑步、镜像和装备变形。画面无字幕、无 UI、无水印，不合成台词。

> Last Train Out, Mercer Works. Original industrial science fiction, landscape 16:9. Independent motion previsualization, never replace gameplay or claim to be a play capture. Reference window 0.000–3.600 s on the local cue clock. Keep Seven’s original heavy teal armor, sealed helmet and cyan visor. Respect weapon handedness and crop to the intended body area. Cross from damp concrete onto grated steel with Seven. A furnace seam pulses behind branching coolant pipes. Follow one low, upward 24 mm move from the blocked central door to two distinct pipe elevations. Keep hot air distortion local to the glowing shell. Use articulated weight, stable contact and real parallax. No mirrored staging, morphing, baked captions, UI, logos, voice or music.

---

<a id="shot-F02"></a>

### F02 · 雷认出了杰克

**实机取材与独立预演**　试玩　·　通讯窗口 `20`　3.600 → 6.600 秒　·　审片帧 [108, 198)　·　90 帧

**起因**　两条管线的目的地。免费开场，第一处阀门顺序由玩家决定。

**进镜**　七号在分叉前略停，双手仍握枪

**表演**　雷直呼名字时，头盔先偏向低处左管，再抬向右侧高架，给任一入口留路

**出镜**　两个分支的起点清楚，尚未选路

**机位**　主观取左、右端点各一份，补片用 32 mm 固定中轴

**光色**　左管是冷凝水反光，右管扶手反射炉火，两边都有可读暗部

**特效**　高处粉尘收进窗光，低处滴漏不遮轮廓，避免箭头烘进画面

**声音**　heat 的 left 与 right 分词对准两个端点，雷的语气是熟人而非导航播报

**验收**　从玩家实际入口向前确认左泵房右高架，绝不水平翻转一条分支冒充另一条

`heat`　同名待听，未绑定　20 组第 3.600 秒起

> Jack, left pipe to the pumps. Right one goes up.<br>
> 杰克，左边管道通泵房，右边那条往上。

待核原件　`audio/rail_english/heat.wav`。先听写、比词、比声线，不能按文件名直接投用。

**工程参考**　`game/greyline/foundry/FieldFoundry.tscn`　`assets/client/greyline/fittings/PressureTrimLower.tscn`　`assets/client/greyline/fittings/PressureTrimUpper.tscn`　`game/greyline/foundry/field_foundry.gd`　`assets/models/V2-MARINE/V2-MARINE.tscn`　`game/seven/helm/Head.tscn`　`game/induction/field_transmission.gd`

**可选旧稿**　`export/GRAVEFARE-CG-01-02/ref/high.jpg`　`export/GRAVEFARE-CG-01-02/ref/low.jpg`　`export/GRAVEFARE-20261222/Stills/04-Foundry.jpg`　`export/GRAVEFARE-CG-01-02/models/helmet.png`

**中英文预演提示词 · 二选一**

> 《七号，归队》原创重甲科幻场景，16∶9 横屏。供独立预演的干净画面。不得用这条视频接管游戏操作。第二章 · 炉心截流，90 帧审片窗，事件内第 3.600 至 6.600 秒。保持主角七号的深青重甲、封闭头盔与青色横视窗。主观镜保持实际持枪侧，特写只露本镜需要的部位。起帧，七号在分叉前略停，双手仍握枪。雷直呼名字时，头盔先偏向低处左管，再抬向右侧高架，给任一入口留路。落帧，两个分支的起点清楚，尚未选路。主观取左、右端点各一份，补片用 32 mm 固定中轴。左管是冷凝水反光，右管扶手反射炉火，两边都有可读暗部。高处粉尘收进窗光，低处滴漏不遮轮廓，避免箭头烘进画面。用真实关节、受力与物体视差，避免拉伸、滑步、镜像和装备变形。画面无字幕、无 UI、无水印，不合成台词。

> Last Train Out, Mercer Works. Original industrial science fiction, landscape 16:9. Independent motion previsualization, never replace gameplay or claim to be a play capture. Reference window 3.600–6.600 s on the local cue clock. Keep Seven’s original heavy teal armor, sealed helmet and cyan visor. Respect weapon handedness and crop to the intended body area. At the pipe split, tip Seven’s visor toward the low pipe on the left, then the high gantry to the right. Use cold condensation below and warm reflected steel above. Stay on the actual entrance axis, ending with both legal approaches visible and undecided. Use articulated weight, stable contact and real parallax. No mirrored staging, morphing, baked captions, UI, logos, voice or music.

---

<a id="shot-F03"></a>

### F03 · 各有一个

**实机取材与独立预演**　试玩　·　通讯窗口 `20`　6.600 → 11.100 秒　·　审片帧 [198, 333)　·　135 帧

**起因**　任务确认，任何先后都成立。免费开场，第一处阀门顺序由玩家决定。

**进镜**　七号枪口在分叉之间，一只手短暂松握

**表演**　回话时手腕顺着第一段管口朝前，拇指压回握把，迈出第一步。表盘处于初始状态

**出镜**　步子落下，镜头靠真实路线进入下一段

**机位**　游戏机位由玩家决定。补片 40 mm 沿手腕朝管线短推

**光色**　金属倒角有锐利橙反边，表面中段保留煤蓝

**特效**　手轮边缘有接触磨光，固定表盘独立合成。旧表盘参考百分比不继承

**声音**　two 已绑定，序列 20 从 6.60 秒进入该句，干声 6.70 秒起。宣传片等语句完整再剪

**验收**　只交代目标，手未凭空进入第二阀。0、1、2 个阀状态能明确区分

`two`　已绑定　20 组第 6.600 秒起　·　干声第 6.700 秒起

> One valve up top. One in the pump room. I'll close both.<br>
> 一只在高架，一只在泵房。两只我都关。

绑定　`audio/rail_english/two.wav`

**工程参考**　`game/greyline/foundry/FieldFoundry.tscn`　`game/seven/terminal/ValveReader.tscn`　`game/seven/harness/HandRig.tscn`　`game/greyline/foundry/field_foundry.gd`　`assets/models/V2-MARINE/V2-MARINE.tscn`　`game/seven/helm/Head.tscn`　`game/induction/field_transmission.gd`

**可选旧稿**　`export/GRAVEFARE-CG-01-02/models/dial.png`　`export/GRAVEFARE-20261222/Stills/04-Foundry.jpg`　`export/GRAVEFARE-CG-01-02/models/helmet.png`

**中英文预演提示词 · 二选一**

> 《七号，归队》原创重甲科幻场景，16∶9 横屏。供独立预演的干净画面。不得用这条视频接管游戏操作。第二章 · 炉心截流，135 帧审片窗，事件内第 6.600 至 11.100 秒。保持主角七号的深青重甲、封闭头盔与青色横视窗。主观镜保持实际持枪侧，特写只露本镜需要的部位。起帧，七号枪口在分叉之间，一只手短暂松握。回话时手腕顺着第一段管口朝前，拇指压回握把，迈出第一步。表盘处于初始状态。落帧，步子落下，镜头靠真实路线进入下一段。游戏机位由玩家决定。补片 40 mm 沿手腕朝管线短推。金属倒角有锐利橙反边，表面中段保留煤蓝。手轮边缘有接触磨光，固定表盘独立合成。旧表盘参考百分比不继承。用真实关节、受力与物体视差，避免拉伸、滑步、镜像和装备变形。画面无字幕、无 UI、无水印，不合成台词。

> Last Train Out, Mercer Works. Original industrial science fiction, landscape 16:9. Independent motion previsualization, never replace gameplay or claim to be a play capture. Reference window 6.600–11.100 s on the local cue clock. Keep Seven’s original heavy teal armor, sealed helmet and cyan visor. Respect weapon handedness and crop to the intended body area. Let Seven settle his thumb back onto the grip, trace the route with a small wrist adjustment and take the first step toward a pipe. Keep both mechanisms in their initial state. Use a short 40 mm move along his gauntlet with copper edges over coal-blue steel. Use articulated weight, stable contact and real parallax. No mirrored staging, morphing, baked captions, UI, logos, voice or music.

---

<a id="shot-F04H"></a>

### F04H · 蒸汽让出路

**实机取材与独立预演**　试玩　·　通讯窗口 `21`　0.000 → 3.200 秒　·　审片帧 [0, 96)　·　96 帧

**起因**　先关高阀，低层通行。高阀先闭，仅首阀 high。下一步 F05L。

**进镜**　高架手轮在最后一格，向下可见横蒸汽

**表演**　手轮到位，原本横跨地面的蒸汽逐段断开，七号把目光带回斜坡和泵房

**出镜**　低处路径可通过，尚未关低阀

**机位**　高位沿管线俯看，向斜坡出口微侧。补片 28 mm

**光色**　炉火仍在，地面变清晰来自水汽减少，避免整体提亮

**特效**　旧蒸汽先断源再消散，脚边冷凝水仍滴，绝不触发双阀释放

**声音**　vent 只在高阀先完成时播放。阀锁声和残余气流分开

**验收**　shut_order 只有 high，没接入付费等待，下一动作可以直接下坡

`vent`　同名待听，未绑定　21 组第 0.000 秒起

> Steam's clear. Back down the ramp, then across to the pumps.<br>
> 蒸汽散了！原路下坡，穿过去就是泵房。

待核原件　`audio/rail_english/vent.wav`。先听写、比词、比声线，不能按文件名直接投用。

**工程参考**　`game/greyline/foundry/FieldFoundry.tscn`　`game/v2/foundry/FoundryValve.tscn`　`game/seven/terminal/ValveReader.tscn`　`effects/grey_steam/SteamVeil.tscn`　`game/greyline/foundry/field_foundry.gd`　`assets/models/V2-MARINE/V2-MARINE.tscn`　`game/seven/helm/Head.tscn`　`game/induction/field_transmission.gd`

**可选旧稿**　`export/GRAVEFARE-CG-01-02/ref/high.jpg`　`export/GRAVEFARE-20261222/Stills/04-Foundry.jpg`　`export/GRAVEFARE-CG-01-02/models/helmet.png`　`export/GRAVEFARE-CG-01-02/models/valve.png`　`export/GRAVEFARE-CG-01-02/models/wheel.png`

**中英文预演提示词 · 二选一**

> 《七号，归队》原创重甲科幻场景，16∶9 横屏。供独立预演的干净画面。不得用这条视频接管游戏操作。第二章 · 炉心截流，96 帧审片窗，事件内第 0.000 至 3.200 秒。保持主角七号的深青重甲、封闭头盔与青色横视窗。主观镜保持实际持枪侧，特写只露本镜需要的部位。起帧，高架手轮在最后一格，向下可见横蒸汽。手轮到位，原本横跨地面的蒸汽逐段断开，七号把目光带回斜坡和泵房。落帧，低处路径可通过，尚未关低阀。高位沿管线俯看，向斜坡出口微侧。补片 28 mm。炉火仍在，地面变清晰来自水汽减少，避免整体提亮。旧蒸汽先断源再消散，脚边冷凝水仍滴，绝不触发双阀释放。用真实关节、受力与物体视差，避免拉伸、滑步、镜像和装备变形。画面无字幕、无 UI、无水印，不合成台词。

> Last Train Out, Mercer Works. Original industrial science fiction, landscape 16:9. Independent motion previsualization, never replace gameplay or claim to be a play capture. Reference window 0.000–3.200 s on the local cue clock. Keep Seven’s original heavy teal armor, sealed helmet and cyan visor. Respect weapon handedness and crop to the intended body area. Look down from the high wheel. Its stop engages, the steam source cuts off and the remaining floor jet gradually disperses. Trace the clear ramp to the pump room with Seven’s gaze. Keep the central furnace hot and the low valve untouched. Use articulated weight, stable contact and real parallax. No mirrored staging, morphing, baked captions, UI, logos, voice or music.

---

<a id="shot-F04L"></a>

### F04L · 侧门接通

**实机取材与独立预演**　试玩　·　通讯窗口 `22`　0.000 → 3.300 秒　·　审片帧 [0, 99)　·　99 帧

**起因**　先关低阀，侧边检修台可走。低阀先闭，仅首阀 low。下一步 F05H。

**进镜**　泵房手轮落在止点，侧门缝前被机架截住

**表演**　传动件先吃力，检修通道再对位，手套松开。七号从侧门望向高架入口

**出镜**　通道可走，高阀仍在等待

**机位**　由泵房向侧门拍，取真实对位方向，不能套用高阀版下降镜头

**光色**　门边硬侧光穿进泵房，留半暗区表现支架厚度

**特效**　机械导轨带一层积尘，插销处轻震，表盘与机构各自运动

**声音**　above 的侧门提示只在低阀先行路线出现。机构声退让人声

**验收**　shut_order 只有 low，出侧门仍需经过检修通道，高阀未提前关闭

`above`　同名待听，未绑定　22 组第 0.000 秒起

> Jack, take the side door. I got the ramp up for you.<br>
> 杰克，走泵房侧门。检修坡道升起来了。

待核原件　`audio/rail_english/above.wav`。先听写、比词、比声线，不能按文件名直接投用。

**工程参考**　`game/greyline/foundry/FieldFoundry.tscn`　`game/v2/foundry/FoundryValve.tscn`　`game/seven/terminal/ValveReader.tscn`　`game/greyline/foundry/field_foundry.gd`　`assets/models/V2-MARINE/V2-MARINE.tscn`　`game/seven/helm/Head.tscn`　`game/induction/field_transmission.gd`

**可选旧稿**　`export/GRAVEFARE-CG-01-02/ref/low.jpg`　`export/GRAVEFARE-CG-01-02/ref/lift.jpg`　`export/GRAVEFARE-20261222/Stills/04-Foundry.jpg`　`export/GRAVEFARE-CG-01-02/models/helmet.png`　`export/GRAVEFARE-CG-01-02/models/valve.png`　`export/GRAVEFARE-CG-01-02/models/wheel.png`

**中英文预演提示词 · 二选一**

> 《七号，归队》原创重甲科幻场景，16∶9 横屏。供独立预演的干净画面。不得用这条视频接管游戏操作。第二章 · 炉心截流，99 帧审片窗，事件内第 0.000 至 3.300 秒。保持主角七号的深青重甲、封闭头盔与青色横视窗。主观镜保持实际持枪侧，特写只露本镜需要的部位。起帧，泵房手轮落在止点，侧门缝前被机架截住。传动件先吃力，检修通道再对位，手套松开。七号从侧门望向高架入口。落帧，通道可走，高阀仍在等待。由泵房向侧门拍，取真实对位方向，不能套用高阀版下降镜头。门边硬侧光穿进泵房，留半暗区表现支架厚度。机械导轨带一层积尘，插销处轻震，表盘与机构各自运动。用真实关节、受力与物体视差，避免拉伸、滑步、镜像和装备变形。画面无字幕、无 UI、无水印，不合成台词。

> Last Train Out, Mercer Works. Original industrial science fiction, landscape 16:9. Independent motion previsualization, never replace gameplay or claim to be a play capture. Reference window 0.000–3.300 s on the local cue clock. Keep Seven’s original heavy teal armor, sealed helmet and cyan visor. Respect weapon handedness and crop to the intended body area. At the pump-room stop, show strain reach a linkage before the maintenance deck aligns. Pull back the gauntlet and look through the side door toward the gantry. A hard sidelight reveals the old rail and a single dust fall. Keep the upper valve unfinished. Use articulated weight, stable contact and real parallax. No mirrored staging, morphing, baked captions, UI, logos, voice or music.

---

<a id="shot-F05L"></a>

### F05L · 泵房逼近

**实机取材与独立预演**　试玩　·　补拍预算 `guardL`　0.000 → 3.200 秒　·　审片帧 [0, 96)　·　96 帧

**起因**　高阀后进入泵房的精英战斗取景窗。高阀先行，蒸汽散后到泵房，第二阀尚未完成。

**进镜**　七号枪口越过门槛，泵房深处有重甲轮廓

**表演**　守卫重心先沉后前扑，七号向门柱外侧闪身，抓回射击线打出短点射。停留在低阀还未完全关闭的时刻

**出镜**　框边露出低阀半圈，当前敌人数量服从实机

**机位**　真实准星录制。仅预演用 24 mm 低位横移，避免绕敌飞镜

**光色**　守卫一侧由炉反光照亮，另一侧保留泵房冷色

**特效**　前景短促枪焰，中景真实弹着，背后蒸汽不叠到手轮中心

**声音**　用实机击发与命中分轨取材，保留节奏间隙，门槛到来前不加解锁音

**验收**　该窗长度只是剪辑建议。击杀、处刑或战斗余时不能替代第二阀完成条件

**工程参考**　`game/greyline/foundry/FieldFoundry.tscn`　`game/induction/creatures/FieldElite.tscn`　`audio/field_takes/rifle0.wav`　`game/greyline/foundry/field_foundry.gd`　`assets/models/V2-MARINE/V2-MARINE.tscn`　`game/seven/helm/Head.tscn`　`game/induction/field_transmission.gd`

**可选旧稿**　`export/GRAVEFARE-CG-01-02/ref/low.jpg`　`export/GRAVEFARE-CG-01-02/ref/guard.jpg`　`export/GRAVEFARE-20261222/Stills/04-Foundry.jpg`　`export/GRAVEFARE-CG-01-02/models/helmet.png`

**中英文预演提示词 · 二选一**

> 《七号，归队》原创重甲科幻场景，16∶9 横屏。供独立预演的干净画面。不得用这条视频接管游戏操作。第二章 · 炉心截流，取材建议 3.200 秒。保持主角七号的深青重甲、封闭头盔与青色横视窗。主观镜保持实际持枪侧，特写只露本镜需要的部位。起帧，七号枪口越过门槛，泵房深处有重甲轮廓。守卫重心先沉后前扑，七号向门柱外侧闪身，抓回射击线打出短点射。停留在低阀还未完全关闭的时刻。落帧，框边露出低阀半圈，当前敌人数量服从实机。真实准星录制。仅预演用 24 mm 低位横移，避免绕敌飞镜。守卫一侧由炉反光照亮，另一侧保留泵房冷色。前景短促枪焰，中景真实弹着，背后蒸汽不叠到手轮中心。用真实关节、受力与物体视差，避免拉伸、滑步、镜像和装备变形。画面无字幕、无 UI、无水印，不合成台词。

> Last Train Out, Mercer Works. Original industrial science fiction, landscape 16:9. Independent motion previsualization, never replace gameplay or claim to be a play capture. Reference window 0.000–3.200 s on the local cue clock. Keep Seven’s original heavy teal armor, sealed helmet and cyan visor. Respect weapon handedness and crop to the intended body area. From Seven’s actual low pump-room entry, wait for the elite to lower its center before lunging. Slip the jamb, recover the firing line and answer with one short burst. Preserve true impacts and leave part of the unfinished lower wheel on the edge of frame. Use articulated weight, stable contact and real parallax. No mirrored staging, morphing, baked captions, UI, logos, voice or music.

---

<a id="shot-F05H"></a>

### F05H · 高架迎击

**实机取材与独立预演**　试玩　·　补拍预算 `guardH`　0.000 → 3.200 秒　·　审片帧 [0, 96)　·　96 帧

**起因**　低阀后进入高架的精英战斗取景窗。低阀先行，经检修台到高架，第二阀尚未完成。

**进镜**　扶栏在近景，冷却管从右上贯入，来敌显影

**表演**　守卫脚掌压响格栅再挥臂。七号侧撤半步，让刃擦过栏外，复位时对准躯干打短连发

**出镜**　枪口回中，高阀仍未到止挡

**机位**　实机高架连续跟踪。补片 28 mm 沿护栏走，不从扶手内穿过

**光色**　炉橙自下打起，枪管上缘有高窗冷光

**特效**　栏杆接触点可补短火星，弹壳落下要有重力，远处尘柱不改方向

**声音**　第一次重踏与回枪分开，保留实机枪型原尾响，不虚增枪数

**验收**　可以边转阀边接敌。无强制处决或预设击杀，准星始终能追到实体

**工程参考**　`game/greyline/foundry/FieldFoundry.tscn`　`game/induction/creatures/FieldElite.tscn`　`audio/field_takes/rifle0.wav`　`game/greyline/foundry/field_foundry.gd`　`assets/models/V2-MARINE/V2-MARINE.tscn`　`game/seven/helm/Head.tscn`　`game/induction/field_transmission.gd`

**可选旧稿**　`export/GRAVEFARE-CG-01-02/ref/high.jpg`　`export/GRAVEFARE-CG-01-02/ref/guard.jpg`　`export/GRAVEFARE-20261222/Stills/04-Foundry.jpg`　`export/GRAVEFARE-CG-01-02/models/helmet.png`

**中英文预演提示词 · 二选一**

> 《七号，归队》原创重甲科幻场景，16∶9 横屏。供独立预演的干净画面。不得用这条视频接管游戏操作。第二章 · 炉心截流，取材建议 3.200 秒。保持主角七号的深青重甲、封闭头盔与青色横视窗。主观镜保持实际持枪侧，特写只露本镜需要的部位。起帧，扶栏在近景，冷却管从右上贯入，来敌显影。守卫脚掌压响格栅再挥臂。七号侧撤半步，让刃擦过栏外，复位时对准躯干打短连发。落帧，枪口回中，高阀仍未到止挡。实机高架连续跟踪。补片 28 mm 沿护栏走，不从扶手内穿过。炉橙自下打起，枪管上缘有高窗冷光。栏杆接触点可补短火星，弹壳落下要有重力，远处尘柱不改方向。用真实关节、受力与物体视差，避免拉伸、滑步、镜像和装备变形。画面无字幕、无 UI、无水印，不合成台词。

> Last Train Out, Mercer Works. Original industrial science fiction, landscape 16:9. Independent motion previsualization, never replace gameplay or claim to be a play capture. Reference window 0.000–3.200 s on the local cue clock. Keep Seven’s original heavy teal armor, sealed helmet and cyan visor. Respect weapon handedness and crop to the intended body area. On the high catwalk keep a rail in the foreground. A heavy foot loads the grating before the arm swings. Seven yields half a step, lets the blade pass outside the rail and reacquires the torso for a short burst. Return to the unfinished upper wheel without changing floors. Use articulated weight, stable contact and real parallax. No mirrored staging, morphing, baked captions, UI, logos, voice or music.

---

<a id="shot-F06L"></a>

### F06L · 泵房止挡

**仅录实机**　首过，确认前　·　实机首过 `gateL`　0.000 → 1.360 秒　·　审片帧 [0, 41)　·　41 帧

**起因**　高先低后，第二阀完成到宿主前。仅首次完成 high → low，第二阀是低阀。读档、重试和宿主等待不占帧。

**进镜**　双阀已记录，最后一阀在泵房，保留玩家原来的镜头和枪口朝向

**表演**　0 至 110 毫秒阀缘蓄压，120 毫秒止挡重击，310 毫秒第二股蒸汽，740 毫秒起冷雾回落。1360 毫秒清除镜头偏移

**出镜**　炉仍热，门未开，机位回到原值。交还流程给游戏，画面不包含支付 UI

**机位**　只录引擎机位。低阀与高阀的水平轻震方向相反，平移初相为正。禁止夺走瞄准方向

**光色**　暖炉与冷雾分层，泵房空间小，光晕不能淹没阀面。尊重低闪光

**特效**　近层金属碎屑短弧，中层蒸汽脉冲，远层炉缝不熄灭。低档保留冲击读点

**声音**　锁扣先到，120 毫秒金属重击，310 毫秒泄压与碎屑尾响，截止前收声。不给 cool 抢跑

**验收**　首过一次。取消、重试、回读均不再播。未放行时冷却、门、后续波次、23 和 24 均不得开始

**同步点**　0.000 s / f0 阀门已记录　·　0.110 s / f3 蓄压取样末点　·　0.120 s / f4 止挡冲击　·　0.310 s / f9 冷色脉冲　·　0.740 s / f22 退雾取样　·　1.360 s / f41 清理偏移，转入平台判断

**工程参考**　`game/greyline/foundry/FieldFoundry.tscn`　`game/v2/foundry/FoundryValve.tscn`　`game/seven/terminal/ValveReader.tscn`　`game/greyline/foundry/pressure_cue/Release.tscn`　`effects/foundry_surge/FoundrySurge.tscn`　`game/greyline/foundry/pressure_cue/release.gd`　`game/greyline/foundry/field_foundry.gd`　`effects/foundry_surge/surge.gd`　`game/induction/field_transmission.gd`

**可选旧稿**　`export/GRAVEFARE-CG-01-02/ref/low.jpg`　`export/GRAVEFARE-20261222/Stills/04-Foundry.jpg`　`export/GRAVEFARE-CG-01-02/models/valve.png`　`export/GRAVEFARE-CG-01-02/models/wheel.png`

**中英文实机录制口令 · 禁止提交生成**

> 仅录实机，不能生成支付画面。高先低后，第二阀完成到宿主前。双阀已记录，最后一阀在泵房，保留玩家原来的镜头和枪口朝向。0 至 110 毫秒阀缘蓄压，120 毫秒止挡重击，310 毫秒第二股蒸汽，740 毫秒起冷雾回落。1360 毫秒清除镜头偏移。炉仍热，门未开，机位回到原值。交还流程给游戏，画面不包含支付 UI。只录引擎机位。低阀与高阀的水平轻震方向相反，平移初相为正。禁止夺走瞄准方向。近层金属碎屑短弧，中层蒸汽脉冲，远层炉缝不熄灭。低档保留冲击读点。检查原始时间，不以视频长度决定准入。

> Engine capture instruction only. Keep the player view at the second, lower valve. Hold pressure to 110 ms, strike at 120, send a second steam pulse at 310 and let mist fall from 740. Return camera offsets to their origin by 1360 ms. Keep the furnace hot, door closed and game view free of payment graphics. Preserve settings for reduced camera motion and flashes. This is a capture note, never a video generation request. No external UI, purchase action or simulated success.

---

<a id="shot-F06H"></a>

### F06H · 高架止挡

**仅录实机**　首过，确认前　·　实机首过 `gateH`　0.000 → 1.360 秒　·　审片帧 [0, 41)　·　41 帧

**起因**　低先高后，第二阀完成到宿主前。仅首次完成 low → high，第二阀是高阀。读档、重试和宿主等待不占帧。

**进镜**　双阀已记录，最后一阀在高架，保留玩家原视角和扶栏的真实视差

**表演**　0 至 110 毫秒阀缘蓄压，120 毫秒止挡重击，310 毫秒第二股蒸汽，740 毫秒起冷雾回落。1360 毫秒恢复镜头原位置

**出镜**　保留上层高度，枪口不移向低阀，中央门仍闭，镜头偏移归零

**机位**　只录引擎机位。高阀与低阀的水平轻震方向相反，平移初相为负。将镜头强度置零时不得新增位移

**光色**　冷雾过暖炉缝，强度随低闪光设置。侧窗与栏杆分离

**特效**　近层碎屑向下，中层短喷越过阀缘，远处炉体保持热态。保留边缘几何

**声音**　锁扣、金属止挡、释压和碎屑分开。0.12、0.31 秒各只有一次峰组，交接前收空

**验收**　只播首过，重载不播。减震设置为零也能辨认冲击。任何结果都不能把本镜剪成付款成功

**同步点**　0.000 s / f0 阀门已记录　·　0.110 s / f3 蓄压取样末点　·　0.120 s / f4 止挡冲击　·　0.310 s / f9 冷色脉冲　·　0.740 s / f22 退雾取样　·　1.360 s / f41 清理偏移，转入平台判断

**工程参考**　`game/greyline/foundry/FieldFoundry.tscn`　`game/v2/foundry/FoundryValve.tscn`　`game/seven/terminal/ValveReader.tscn`　`game/greyline/foundry/pressure_cue/Release.tscn`　`effects/foundry_surge/FoundrySurge.tscn`　`game/greyline/foundry/pressure_cue/release.gd`　`game/greyline/foundry/field_foundry.gd`　`effects/foundry_surge/surge.gd`　`game/induction/field_transmission.gd`

**可选旧稿**　`export/GRAVEFARE-CG-01-02/ref/high.jpg`　`export/GRAVEFARE-20261222/Stills/04-Foundry.jpg`　`export/GRAVEFARE-CG-01-02/models/valve.png`　`export/GRAVEFARE-CG-01-02/models/wheel.png`

**中英文实机录制口令 · 禁止提交生成**

> 仅录实机，不能生成支付画面。低先高后，第二阀完成到宿主前。双阀已记录，最后一阀在高架，保留玩家原视角和扶栏的真实视差。0 至 110 毫秒阀缘蓄压，120 毫秒止挡重击，310 毫秒第二股蒸汽，740 毫秒起冷雾回落。1360 毫秒恢复镜头原位置。保留上层高度，枪口不移向低阀，中央门仍闭，镜头偏移归零。只录引擎机位。高阀与低阀的水平轻震方向相反，平移初相为负。将镜头强度置零时不得新增位移。近层碎屑向下，中层短喷越过阀缘，远处炉体保持热态。保留边缘几何。检查原始时间，不以视频长度决定准入。

> Engine capture instruction only. Keep the upper rail and real player aim when the high wheel closes last. Pressurize for 110 ms, strike at 120 and release a second pulse at 310. Cold mist falls from 740. Restore the original offset by 1360 ms. No premature cooling or opened door, no generated checkout scene. Preserve settings for reduced camera motion and flashes. This is a capture note, never a video generation request. No external UI, purchase action or simulated success.

---

<a id="shot-F07"></a>

### F07 · 冷却水回流

**实机取材与独立预演**　获准之后　·　通讯窗口 `23`　0.000 → 3.200 秒　·　审片帧 [0, 96)　·　96 帧

**起因**　真实放行后首个剧情事件。只有平台实际放行才可开始。拒绝、未确认或退出，均不得越过本条。

**进镜**　接上次有效的高位或泵房姿态，中央门仍闭

**表演**　只有游戏确认放行才让冷却水回流。炉缝从灼亮收成深红，门锁释放后门体开始退出，七号重新抬枪

**出镜**　出口逐步可见，威胁和可走路线都能看清

**机位**　保留玩家准星与真实物理开门速度，剪辑另取门脚 45 mm 细节

**光色**　先落炉橙，再让门后冷色边光揭出一条缝

**特效**　先局部回流、后散雾露金属、最后真实门体运动。拒绝复用首过冲击

**声音**　cool 尚待核音，优先保留回流水与门锁时序。不得早于宿主放行

**验收**　未通过检查不能出现此镜。逐帧核准锁扣与门板顺序，不要求在字幕结束前门全开

`cool`　同名待听，未绑定　23 组第 0.000 秒起

> Water's flowing! Center door's opening, Jack.<br>
> 来水了！杰克，中间那扇门开了。

待核原件　`audio/rail_english/cool.wav`。先听写、比词、比声线，不能按文件名直接投用。

**工程参考**　`game/greyline/foundry/FieldFoundry.tscn`　`effects/grey_steam/SteamVeil.tscn`　`game/greyline/foundry/field_foundry.gd`　`assets/models/V2-MARINE/V2-MARINE.tscn`　`game/seven/helm/Head.tscn`　`game/induction/field_transmission.gd`

**可选旧稿**　`export/GRAVEFARE-CG-01-02/ref/open.jpg`　`export/GRAVEFARE-CG-01-02/ref/cooling.jpg`　`export/GRAVEFARE-20261222/Stills/04-Foundry.jpg`　`export/GRAVEFARE-CG-01-02/models/helmet.png`

**中英文预演提示词 · 二选一**

> 《七号，归队》原创重甲科幻场景，16∶9 横屏。供独立预演的干净画面。不得用这条视频接管游戏操作。第二章 · 炉心截流，96 帧审片窗，事件内第 0.000 至 3.200 秒。保持主角七号的深青重甲、封闭头盔与青色横视窗。主观镜保持实际持枪侧，特写只露本镜需要的部位。起帧，接上次有效的高位或泵房姿态，中央门仍闭。只有游戏确认放行才让冷却水回流。炉缝从灼亮收成深红，门锁释放后门体开始退出，七号重新抬枪。落帧，出口逐步可见，威胁和可走路线都能看清。保留玩家准星与真实物理开门速度，剪辑另取门脚 45 mm 细节。先落炉橙，再让门后冷色边光揭出一条缝。先局部回流、后散雾露金属、最后真实门体运动。拒绝复用首过冲击。用真实关节、受力与物体视差，避免拉伸、滑步、镜像和装备变形。画面无字幕、无 UI、无水印，不合成台词。

> Last Train Out, Mercer Works. Original industrial science fiction, landscape 16:9. Independent motion previsualization, never replace gameplay or claim to be a play capture. Reference window 0.000–3.200 s on the local cue clock. Keep Seven’s original heavy teal armor, sealed helmet and cyan visor. Respect weapon handedness and crop to the intended body area. Only after confirmed access resume from the matching high or low posture. Let returning coolant reduce furnace glare. The mechanical latch releases before the center door moves. Allow cool backlight to emerge along its edge and Seven to take up the weapon. Follow actual mechanism timing. Use articulated weight, stable contact and real parallax. No mirrored staging, morphing, baked captions, UI, logos, voice or music.

---

<a id="shot-F08"></a>

### F08 · 有人看见你

**可选独立补镜**　获准之后　·　通讯窗口 `24`　0.000 → 3.700 秒　·　审片帧 [0, 111)　·　111 帧

**起因**　后车厢观察窗。已放行时与第 23 号通讯串接，过早出关可能截断。

**进镜**　七号正沿开放后的路线接近灰线

**表演**　补拍时让七号经过有布护边的破窗，窗内观察者目光先到，七号再抬盔看向玻璃缺口，保持可见移动

**出镜**　七号停留在窗框外侧，另一扇完好的窗进入远景

**机位**　实机只收行进通话。独立补片 55 mm 由车内看七号，同侧横移

**光色**　车外冷钢蓝，车厢窄暖边光压到头盔边缘

**特效**　破口边布受车身震动轻颤，冷凝层只在未破玻璃上

**声音**　returning 让迪恩先报姓名，再明确观察窗的用途

**验收**　清楚区分破窗与留座的窗。补拍镜位不得包装成实录，七号还在车外

`returning`　同名待听，未绑定　24 组第 0.000 秒起

> Dean Cole, rear coach. I can see you through this busted window.<br>
> 我叫迪恩。车尾这扇窗破了，正好能看见你。

待核原件　`audio/rail_english/returning.wav`。先听写、比词、比声线，不能按文件名直接投用。

**工程参考**　`game/greyline/foundry/FieldFoundry.tscn`　`game/greyline/coach/LastSeat.tscn`　`game/greyline/foundry/field_foundry.gd`　`assets/models/V2-MARINE/V2-MARINE.tscn`　`game/seven/helm/Head.tscn`　`game/induction/field_transmission.gd`

**可选旧稿**　`export/GRAVEFARE-CG-01-02/ref/exit.jpg`　`export/GRAVEFARE-20261222/Stills/04-Foundry.jpg`　`export/GRAVEFARE-CG-01-02/models/helmet.png`

**中英文预演提示词 · 二选一**

> 《七号，归队》原创重甲科幻场景，16∶9 横屏。供独立预演的干净画面。不得用这条视频接管游戏操作。第二章 · 炉心截流，111 帧审片窗，事件内第 0.000 至 3.700 秒。保持主角七号的深青重甲、封闭头盔与青色横视窗。主观镜保持实际持枪侧，特写只露本镜需要的部位。起帧，七号正沿开放后的路线接近灰线。补拍时让七号经过有布护边的破窗，窗内观察者目光先到，七号再抬盔看向玻璃缺口，保持可见移动。落帧，七号停留在窗框外侧，另一扇完好的窗进入远景。实机只收行进通话。独立补片 55 mm 由车内看七号，同侧横移。车外冷钢蓝，车厢窄暖边光压到头盔边缘。破口边布受车身震动轻颤，冷凝层只在未破玻璃上。用真实关节、受力与物体视差，避免拉伸、滑步、镜像和装备变形。画面无字幕、无 UI、无水印，不合成台词。

> Last Train Out, Mercer Works. Original industrial science fiction, landscape 16:9. Independent motion previsualization, never replace gameplay or claim to be a play capture. Reference window 0.000–3.700 s on the local cue clock. Keep Seven’s original heavy teal armor, sealed helmet and cyan visor. Respect weapon handedness and crop to the intended body area. Optional concept insert from inside the rear coach, 55 mm. Follow Seven through a cloth-bound break in the observation window. He raises his visor toward the unseen spotter. Keep an intact passenger window farther along the coach. The armored figure stays outside. Use articulated weight, stable contact and real parallax. No mirrored staging, morphing, baked captions, UI, logos, voice or music.

---

<a id="shot-F09"></a>

### F09 · 我把书包挪开了

**可选独立补镜**　获准之后　·　通讯窗口 `24`　3.700 → 7.800 秒　·　审片帧 [111, 234)　·　123 帧

**起因**　靠窗座位第一次腾空。已放行时与第 23 号通讯串接，过早出关可能截断。

**进镜**　完好的客窗外有七号的青色倒影，旧书包压住椅面

**表演**　独立补拍只露衣袖和小手。指尖先勾肩带，袋身稍晚离座，肩带沿椅沿滑下，再把包抱稳。七号的倒影在动作末端稍微低头

**出镜**　空位露出，肩带仍摆一下，倒影没有坐进车内

**机位**　50 mm 椅背高度，焦点从肩带滑到空下的座面，末段停 0.5 秒

**光色**　低调暖钨丝灯勾出肩带纹理，七号倒影偏青，玻璃不能像镜面

**特效**　布料折叠、软垫回弹、玻璃反射分层，窗外暗红炉光不变成朝阳

**声音**　here 已绑定。让布料摩擦避开 Over here，尾端留车轮声给下句

**验收**　起帧包确实占座，尾帧座位无人且无第二个包。此镜是补拍提案，仅有通话不能推断已拍

`here`　已绑定　24 组第 3.700 秒起　·　干声第 3.800 秒起

> Over here! By the window. I moved my bag.<br>
> 这儿！靠窗的位置。我把书包挪开了。

绑定　`audio/rail_english/here.wav`

**工程参考**　`game/greyline/coach/LastSeat.tscn`　`game/greyline/coach/Satchel.res`　`game/greyline/coach/Strap.res`　`game/greyline/coach/Bench.res`　`game/greyline/foundry/FieldFoundry.tscn`　`game/greyline/foundry/field_foundry.gd`　`assets/models/V2-MARINE/V2-MARINE.tscn`　`game/seven/helm/Head.tscn`　`game/induction/field_transmission.gd`

**可选旧稿**　`export/GRAVEFARE-CG-01-02/ref/child.jpg`　`export/GRAVEFARE-20261222/Stills/04-Foundry.jpg`　`export/GRAVEFARE-CG-01-02/models/helmet.png`

**中英文预演提示词 · 二选一**

> 《七号，归队》原创重甲科幻场景，16∶9 横屏。供独立预演的干净画面。不得用这条视频接管游戏操作。第二章 · 炉心截流，123 帧审片窗，事件内第 3.700 至 7.800 秒。保持主角七号的深青重甲、封闭头盔与青色横视窗。主观镜保持实际持枪侧，特写只露本镜需要的部位。起帧，完好的客窗外有七号的青色倒影，旧书包压住椅面。独立补拍只露衣袖和小手。指尖先勾肩带，袋身稍晚离座，肩带沿椅沿滑下，再把包抱稳。七号的倒影在动作末端稍微低头。落帧，空位露出，肩带仍摆一下，倒影没有坐进车内。50 mm 椅背高度，焦点从肩带滑到空下的座面，末段停 0.5 秒。低调暖钨丝灯勾出肩带纹理，七号倒影偏青，玻璃不能像镜面。布料折叠、软垫回弹、玻璃反射分层，窗外暗红炉光不变成朝阳。用真实关节、受力与物体视差，避免拉伸、滑步、镜像和装备变形。画面无字幕、无 UI、无水印，不合成台词。

> Last Train Out, Mercer Works. Original industrial science fiction, landscape 16:9. Independent motion previsualization, never replace gameplay or claim to be a play capture. Reference window 3.700–7.800 s on the local cue clock. Keep Seven’s original heavy teal armor, sealed helmet and cyan visor. Respect weapon handedness and crop to the intended body area. Optional 50 mm bench-height insert. Keep Seven’s faint cyan visor reflected outside intact glass. A small sleeved hand hooks the strap, lifts a single satchel and lets the strap slide off the cushion. Rack focus to the empty seat. His reflection dips and holds for the final half second. Use articulated weight, stable contact and real parallax. No mirrored staging, morphing, baked captions, UI, logos, voice or music.

---

<a id="shot-F10"></a>

### F10 · 主线断了

**可选独立补镜**　获准之后　·　通讯窗口 `24`　7.800 → 11.800 秒　·　审片帧 [234, 354)　·　120 帧

**起因**　司机报告线路中断。已放行时与第 23 号通讯串接，过早出关可能截断。

**进镜**　座位仍空，七号的倒影偏向车外

**表演**　司机报正线塌陷，七号将视线从窗边移向被封的铁道路口，身体慢半拍才跟着转。切在肩缘移出之前

**出镜**　钢制护栏和通往南货场的方向进入视野

**机位**　独立补片沿同轴机位由倒影转到肩后，40 mm 常速侧移

**光色**　窗内暖光不变，窗外冷色远景吞下余烬

**特效**　远处铁轨旁仅有沉降的灰，不重演大规模坍塌，不加弹窗

**声音**　ticket 是娜特通知改道，字幕照原文。此处没有实体交票对白

**验收**　此镜零次递票、零次开锁，玻璃反光方向承接 F09

`ticket`　同名待听，未绑定　24 组第 7.800 秒起

> Main line's gone. We'll have to cut through South Yard.<br>
> 正线塌了，只能从南货场绕过去。

待核原件　`audio/rail_english/ticket.wav`。先听写、比词、比声线，不能按文件名直接投用。

**工程参考**　`game/greyline/foundry/FieldFoundry.tscn`　`game/greyline/coach/LastSeat.tscn`　`game/greyline/foundry/field_foundry.gd`　`assets/models/V2-MARINE/V2-MARINE.tscn`　`game/seven/helm/Head.tscn`　`game/induction/field_transmission.gd`

**可选旧稿**　`export/GRAVEFARE-CG-01-02/ref/rear.jpg`　`export/GRAVEFARE-20261222/Stills/04-Foundry.jpg`　`export/GRAVEFARE-CG-01-02/models/helmet.png`

**中英文预演提示词 · 二选一**

> 《七号，归队》原创重甲科幻场景，16∶9 横屏。供独立预演的干净画面。不得用这条视频接管游戏操作。第二章 · 炉心截流，120 帧审片窗，事件内第 7.800 至 11.800 秒。保持主角七号的深青重甲、封闭头盔与青色横视窗。主观镜保持实际持枪侧，特写只露本镜需要的部位。起帧，座位仍空，七号的倒影偏向车外。司机报正线塌陷，七号将视线从窗边移向被封的铁道路口，身体慢半拍才跟着转。切在肩缘移出之前。落帧，钢制护栏和通往南货场的方向进入视野。独立补片沿同轴机位由倒影转到肩后，40 mm 常速侧移。窗内暖光不变，窗外冷色远景吞下余烬。远处铁轨旁仅有沉降的灰，不重演大规模坍塌，不加弹窗。用真实关节、受力与物体视差，避免拉伸、滑步、镜像和装备变形。画面无字幕、无 UI、无水印，不合成台词。

> Last Train Out, Mercer Works. Original industrial science fiction, landscape 16:9. Independent motion previsualization, never replace gameplay or claim to be a play capture. Reference window 7.800–11.800 s on the local cue clock. Keep Seven’s original heavy teal armor, sealed helmet and cyan visor. Respect weapon handedness and crop to the intended body area. Hold the empty seat while Seven’s reflection turns away from the glass toward a closed rail approach. Let the shoulder follow his gaze. Shift laterally to reveal the route toward South Yard through settled dust. Show neither ticket transfer nor dispatch console. Use articulated weight, stable contact and real parallax. No mirrored staging, morphing, baked captions, UI, logos, voice or music.

---

<a id="shot-F11"></a>

### F11 · 替我留着

**可选独立补镜**　获准之后　·　通讯窗口 `24`　11.800 → 14.800 秒　·　审片帧 [354, 444)　·　90 帧

**起因**　七号托付座位。已放行时与第 23 号通讯串接，过早出关可能截断。

**进镜**　七号侧对完好窗，步子已朝货场

**表演**　先轻点头再压稳枪，迈步时让肩甲短遮窗框，离开前再望一次空位

**出镜**　窗边保留干净座面，七号已转身

**机位**　实机继续走，独立补拍 75 mm 半身短停，剪在肩甲滑出

**光色**　盔缘暖边光渐退，肩背回到冷青

**特效**　窗上水珠移过倒影，不抹去刻痕。轻微衣料摆动比转身晚一拍

**声音**　late 只读 Ellie, save that seat for me. 允许通讯被出口结算中止

**验收**　七号仍未登车。保留未说完路线的实录标签，缺句另录

`late`　同名待听，未绑定　24 组第 11.800 秒起

> Ellie, save that seat for me.<br>
> 艾莉，帮我看好这个位置。

待核原件　`audio/rail_english/late.wav`。先听写、比词、比声线，不能按文件名直接投用。

**工程参考**　`game/greyline/foundry/FieldFoundry.tscn`　`game/greyline/coach/LastSeat.tscn`　`game/seven/helm/Head.tscn`　`game/greyline/foundry/field_foundry.gd`　`assets/models/V2-MARINE/V2-MARINE.tscn`　`game/induction/field_transmission.gd`

**可选旧稿**　`export/GRAVEFARE-CG-01-02/ref/rear.jpg`　`export/GRAVEFARE-20261222/Stills/04-Foundry.jpg`　`export/GRAVEFARE-CG-01-02/models/helmet.png`

**中英文预演提示词 · 二选一**

> 《七号，归队》原创重甲科幻场景，16∶9 横屏。供独立预演的干净画面。不得用这条视频接管游戏操作。第二章 · 炉心截流，90 帧审片窗，事件内第 11.800 至 14.800 秒。保持主角七号的深青重甲、封闭头盔与青色横视窗。主观镜保持实际持枪侧，特写只露本镜需要的部位。起帧，七号侧对完好窗，步子已朝货场。先轻点头再压稳枪，迈步时让肩甲短遮窗框，离开前再望一次空位。落帧，窗边保留干净座面，七号已转身。实机继续走，独立补拍 75 mm 半身短停，剪在肩甲滑出。盔缘暖边光渐退，肩背回到冷青。窗上水珠移过倒影，不抹去刻痕。轻微衣料摆动比转身晚一拍。用真实关节、受力与物体视差，避免拉伸、滑步、镜像和装备变形。画面无字幕、无 UI、无水印，不合成台词。

> Last Train Out, Mercer Works. Original industrial science fiction, landscape 16:9. Independent motion previsualization, never replace gameplay or claim to be a play capture. Reference window 11.800–14.800 s on the local cue clock. Keep Seven’s original heavy teal armor, sealed helmet and cyan visor. Respect weapon handedness and crop to the intended body area. On a short 75 mm half profile Seven nods once to the empty place beyond intact glass. Raise the weapon, step out and glance back only once. Let the shoulder briefly eclipse the frame while the warm edge light fades. The passenger seat stays empty. Use articulated weight, stable contact and real parallax. No mirrored staging, morphing, baked captions, UI, logos, voice or music.

---

<a id="part-Y"></a>

## 第三章 · 冲出南货场 · South Yard

用小邮车恢复铁路供电。七号学会用一句玩笑纠正数字。

场景　`game/greyline/yard/FieldRailyard.tscn`　·　触发依据　`game/greyline/yard/yard_mission.gd`

| 卡号 | 取材内容 | 事件或取材窗 | 时长 | 用途 |
|---|---|---|---:|---|
| [Y01](#shot-Y01) | 一条失去电的线 | 30 | 3.700 s | 实机取材与独立预演 |
| [Y02](#shot-Y02) | 跟上邮车 | 30 | 4.000 s | 实机取材与独立预演 |
| [Y03W](#shot-Y03W) | 西侧已通 | 31 | 3.100 s | 实机取材与独立预演 |
| [Y03E](#shot-Y03E) | 东侧已通 | field.switch_west | 3.100 s | 实机取材与独立预演 |
| [Y04](#shot-Y04) | 给邮车清路 | field.cart_down | 2.800 s | 实机取材与独立预演 |
| [Y05](#shot-Y05) | 让它撞 | 32 | 3.000 s | 实机取材与独立预演 |
| [Y06](#shot-Y06) | 远端十一副 | 33 | 3.500 s | 实机取材与独立预演 |
| [Y07](#shot-Y07) | 还有脚边这副 | 33 | 2.800 s | 实机取材与独立预演 |

<a id="shot-Y01"></a>

### Y01 · 一条失去电的线

**实机取材与独立预演**　获准之后　·　通讯窗口 `30`　0.000 → 3.700 秒　·　审片帧 [0, 111)　·　111 帧

**起因**　货场入口，十二副道岔失电。玩家实时控制，下一事件或结算可截断。

**进镜**　七号跨过一根落在湿地上的线缆，近处小邮车尚静止

**表演**　沿锁死的道岔抬头，让视线越过邮车到远方载客列车。两车间留下清楚间距，七号向电池箱靠近

**出镜**　近处碰撞板和远处车厢同框，只有现场工作灯亮

**机位**　实机从轨面斜穿，补拍 28 mm 低推，轨线导向后方

**光色**　货场残存蓝灰天光，局部钨灯，信号区偏暗

**特效**　干尘从轮缘落下，远处只有少量雾。尚未复电

**声音**　hitch 里的 twelve 不可被机械轰响掩掉，不念屏上目标

**验收**　能用轮廓辨别两台车，不能把乘客列车拍成后续冲门的邮车

`hitch`　同名待听，未绑定　30 组第 0.000 秒起

> Dispatch is dark. All twelve switches are locked.<br>
> 调度站断电了。十二副道岔，一副也扳不动。

待核原件　`audio/rail_english/hitch.wav`。先听写、比词、比声线，不能按文件名直接投用。

**工程参考**　`game/greyline/yard/FieldRailyard.tscn`　`assets/client/greyline/fittings/PointsPost.tres`　`assets/client/greyline/fittings/CartApron.tres`　`game/greyline/yard/yard_mission.gd`　`assets/models/V2-MARINE/V2-MARINE.tscn`　`game/seven/helm/Head.tscn`　`game/induction/field_transmission.gd`

**可选旧稿**　`export/GRAVEFARE-20261222/Stills/06-Mail-Cart.jpg`　`export/GRAVEFARE-CG-01-02/models/helmet.png`

**中英文预演提示词 · 二选一**

> 《七号，归队》原创重甲科幻场景，16∶9 横屏。供独立预演的干净画面。不得用这条视频接管游戏操作。第三章 · 冲出南货场，111 帧审片窗，事件内第 0.000 至 3.700 秒。保持主角七号的深青重甲、封闭头盔与青色横视窗。主观镜保持实际持枪侧，特写只露本镜需要的部位。起帧，七号跨过一根落在湿地上的线缆，近处小邮车尚静止。沿锁死的道岔抬头，让视线越过邮车到远方载客列车。两车间留下清楚间距，七号向电池箱靠近。落帧，近处碰撞板和远处车厢同框，只有现场工作灯亮。实机从轨面斜穿，补拍 28 mm 低推，轨线导向后方。货场残存蓝灰天光，局部钨灯，信号区偏暗。干尘从轮缘落下，远处只有少量雾。尚未复电。用真实关节、受力与物体视差，避免拉伸、滑步、镜像和装备变形。画面无字幕、无 UI、无水印，不合成台词。

> Last Train Out, South Yard. Original industrial science fiction, landscape 16:9. Independent motion previsualization, never replace gameplay or claim to be a play capture. Reference window 0.000–3.700 s on the local cue clock. Keep Seven’s original heavy teal armor, sealed helmet and cyan visor. Respect weapon handedness and crop to the intended body area. Track low beside a powerless switch. Pass Seven’s boot and the plated nose of a small mail cart before finding the much larger passenger train behind it. Hold both vehicles clearly apart in blue-grey work light. No moving points or restored yard signals yet. Use articulated weight, stable contact and real parallax. No mirrored staging, morphing, baked captions, UI, logos, voice or music.

---

<a id="shot-Y02"></a>

### Y02 · 跟上邮车

**实机取材与独立预演**　获准之后　·　通讯窗口 `30`　3.700 → 7.700 秒　·　审片帧 [111, 231)　·　120 帧

**起因**　邮车获得护送。玩家实时控制，下一事件或结算可截断。

**进镜**　七号停在小邮车一侧，轮子还没转

**表演**　镜头带出捆带、电缆和应急电池的重量，车轮从静止咬住轨面。七号肩膀压低跟步，留出可冲到前方的另一侧

**出镜**　七号与邮车一前一后，车速仍来自实际护送距离

**机位**　实机保持行走视角，补镜用 35 mm 旁跟轮轴一小段

**光色**　电池边缘少量冷白高光，轮下有工作灯的窄反射

**特效**　线缆符合惯性，轴颈局部尘烟，铁轮转角和位移匹配

**声音**　points 保留雷的轻松语气，轮轨声从慢到快，禁止预放撞门

**验收**　既能贴车也能抢先扳道岔。不要虚构不可离开的护送半径

`points`　同名待听，未绑定　30 组第 3.700 秒起

> That cart can power the yard. Stay close and she'll fly.<br>
> 邮车能给货场供电。跟紧点，它就跑得快。

待核原件　`audio/rail_english/points.wav`。先听写、比词、比声线，不能按文件名直接投用。

**工程参考**　`game/greyline/yard/FieldRailyard.tscn`　`assets/client/greyline/fittings/CartApron.tres`　`effects/grey_contact/RunningGear.tscn`　`game/greyline/yard/yard_mission.gd`　`assets/models/V2-MARINE/V2-MARINE.tscn`　`game/seven/helm/Head.tscn`　`game/induction/field_transmission.gd`

**可选旧稿**　`export/GRAVEFARE-20261222/Stills/06-Mail-Cart.jpg`　`export/GRAVEFARE-CG-01-02/models/helmet.png`

**中英文预演提示词 · 二选一**

> 《七号，归队》原创重甲科幻场景，16∶9 横屏。供独立预演的干净画面。不得用这条视频接管游戏操作。第三章 · 冲出南货场，120 帧审片窗，事件内第 3.700 至 7.700 秒。保持主角七号的深青重甲、封闭头盔与青色横视窗。主观镜保持实际持枪侧，特写只露本镜需要的部位。起帧，七号停在小邮车一侧，轮子还没转。镜头带出捆带、电缆和应急电池的重量，车轮从静止咬住轨面。七号肩膀压低跟步，留出可冲到前方的另一侧。落帧，七号与邮车一前一后，车速仍来自实际护送距离。实机保持行走视角，补镜用 35 mm 旁跟轮轴一小段。电池边缘少量冷白高光，轮下有工作灯的窄反射。线缆符合惯性，轴颈局部尘烟，铁轮转角和位移匹配。用真实关节、受力与物体视差，避免拉伸、滑步、镜像和装备变形。画面无字幕、无 UI、无水印，不合成台词。

> Last Train Out, South Yard. Original industrial science fiction, landscape 16:9. Independent motion previsualization, never replace gameplay or claim to be a play capture. Reference window 3.700–7.700 s on the local cue clock. Keep Seven’s original heavy teal armor, sealed helmet and cyan visor. Respect weapon handedness and crop to the intended body area. Start beside a stationary mail cart. Show the mass of a strapped battery and its cable, the first rotation of steel wheels and Seven leaning into a matching stride. Leave the opposite flank open for a sprint ahead. Match wheel rotation to actual travel. Use articulated weight, stable contact and real parallax. No mirrored staging, morphing, baked captions, UI, logos, voice or music.

---

<a id="shot-Y03W"></a>

### Y03W · 西侧已通

**实机取材与独立预演**　获准之后　·　通讯窗口 `31`　0.000 → 3.100 秒　·　审片帧 [0, 93)　·　93 帧

**起因**　西侧先扳，迪恩掩护东侧。s1 西侧先。与 Y03E 互斥。

**进镜**　七号在西侧扳杆，杆柄旧漆磨亮

**表演**　手腕压下，连杆带动尖轨贴合。目光顺机械传动扫到东侧，迪恩从后车厢看守那一端

**出镜**　镜头指向未操作的东侧，车位不跳

**机位**　按实机西侧入口取角度。补片用 40 mm 手柄至尖轨一次跟焦

**光色**　西侧工作灯勾出接点，远处未启动道岔弱光

**特效**　前层锁舌抖动，中层车轮，远层亮窗不多复制人物

**声音**　locked 说西侧已接通，东侧有掩护，绝不混播另一条

**验收**　录制证明为 s1 先行，镜头里的第二处仍未扳。禁止水平翻转

`locked`　同名待听，未绑定　31 组第 0.000 秒起

> West switch is set. I'll cover you on the east side.<br>
> 西边接通了。去扳东边的，我掩护你。

待核原件　`audio/rail_english/locked.wav`。先听写、比词、比声线，不能按文件名直接投用。

**工程参考**　`game/greyline/yard/FieldRailyard.tscn`　`assets/client/greyline/fittings/PointsPost.tres`　`assets/client/greyline/fittings/ThrowGrip.tres`　`game/greyline/yard/yard_mission.gd`　`assets/models/V2-MARINE/V2-MARINE.tscn`　`game/seven/helm/Head.tscn`　`game/induction/field_transmission.gd`

**可选旧稿**　`export/GRAVEFARE-20261222/Stills/06-Mail-Cart.jpg`　`export/GRAVEFARE-CG-01-02/models/helmet.png`

**中英文预演提示词 · 二选一**

> 《七号，归队》原创重甲科幻场景，16∶9 横屏。供独立预演的干净画面。不得用这条视频接管游戏操作。第三章 · 冲出南货场，93 帧审片窗，事件内第 0.000 至 3.100 秒。保持主角七号的深青重甲、封闭头盔与青色横视窗。主观镜保持实际持枪侧，特写只露本镜需要的部位。起帧，七号在西侧扳杆，杆柄旧漆磨亮。手腕压下，连杆带动尖轨贴合。目光顺机械传动扫到东侧，迪恩从后车厢看守那一端。落帧，镜头指向未操作的东侧，车位不跳。按实机西侧入口取角度。补片用 40 mm 手柄至尖轨一次跟焦。西侧工作灯勾出接点，远处未启动道岔弱光。前层锁舌抖动，中层车轮，远层亮窗不多复制人物。用真实关节、受力与物体视差，避免拉伸、滑步、镜像和装备变形。画面无字幕、无 UI、无水印，不合成台词。

> Last Train Out, South Yard. Original industrial science fiction, landscape 16:9. Independent motion previsualization, never replace gameplay or claim to be a play capture. Reference window 0.000–3.100 s on the local cue clock. Keep Seven’s original heavy teal armor, sealed helmet and cyan visor. Respect weapon handedness and crop to the intended body area. From the real west lever watch Seven load the handle until its rod seats the point blade. Follow the linkage and look toward the still-unset east switch. Keep the rear coach positioned to cover that side. Use a single motivated focus change and preserve direction. Use articulated weight, stable contact and real parallax. No mirrored staging, morphing, baked captions, UI, logos, voice or music.

---

<a id="shot-Y03E"></a>

### Y03E · 东侧已通

**实机取材与独立预演**　获准之后　·　通讯窗口 `field.switch_west`　0.000 → 3.100 秒　·　审片帧 [0, 93)　·　93 帧

**起因**　东侧先扳，迪恩掩护西侧。s2 东侧先。它替代 locked，与 Y03W 互斥。

**进镜**　镜头从东侧握柄进入，轨距与西侧版一致

**表演**　七号压下东侧，锁止后往西侧寻路。前方有车身遮挡就绕车肩取景，不翻转西侧素材

**出镜**　西侧保持未操作，七号枪口引向下一路口

**机位**　在东侧单独录制。补片 40 mm 随手柄向车尾转，不越轨

**光色**　以真实东侧窗光为主，灯影方向与西侧不同

**特效**　手柄弹回小角度，远处雨线被车灯截断，未解锁线路不亮

**声音**　field.switch_west 说东侧已通，向西走。它替代 locked

**验收**　s2 已扳且 s1 未扳时才用此版。东侧台词不得与西侧台词叠放

`field.switch_west`　待录，未绑定　field.switch_west 组第 0.000 秒起

> DEAN   East switch is set. I'll cover you on the west side.<br>
> 迪恩   东边接通了。去扳西边的，我掩护你。

**工程参考**　`game/greyline/yard/FieldRailyard.tscn`　`assets/client/greyline/fittings/PointsPost.tres`　`assets/client/greyline/fittings/ThrowGrip.tres`　`game/greyline/yard/yard_mission.gd`　`assets/models/V2-MARINE/V2-MARINE.tscn`　`game/seven/helm/Head.tscn`　`game/induction/field_transmission.gd`

**可选旧稿**　`export/GRAVEFARE-20261222/Stills/06-Mail-Cart.jpg`　`export/GRAVEFARE-CG-01-02/models/helmet.png`

**中英文预演提示词 · 二选一**

> 《七号，归队》原创重甲科幻场景，16∶9 横屏。供独立预演的干净画面。不得用这条视频接管游戏操作。第三章 · 冲出南货场，93 帧审片窗，事件内第 0.000 至 3.100 秒。保持主角七号的深青重甲、封闭头盔与青色横视窗。主观镜保持实际持枪侧，特写只露本镜需要的部位。起帧，镜头从东侧握柄进入，轨距与西侧版一致。七号压下东侧，锁止后往西侧寻路。前方有车身遮挡就绕车肩取景，不翻转西侧素材。落帧，西侧保持未操作，七号枪口引向下一路口。在东侧单独录制。补片 40 mm 随手柄向车尾转，不越轨。以真实东侧窗光为主，灯影方向与西侧不同。手柄弹回小角度，远处雨线被车灯截断，未解锁线路不亮。用真实关节、受力与物体视差，避免拉伸、滑步、镜像和装备变形。画面无字幕、无 UI、无水印，不合成台词。

> Last Train Out, South Yard. Original industrial science fiction, landscape 16:9. Independent motion previsualization, never replace gameplay or claim to be a play capture. Reference window 0.000–3.100 s on the local cue clock. Keep Seven’s original heavy teal armor, sealed helmet and cyan visor. Respect weapon handedness and crop to the intended body area. Record the actual east-side handle. Seven locks the east points, then looks around the cart toward the west. Keep the opposite switch physically unset. Frame from the real east lamp and hold track directions without mirroring the other branch. Use articulated weight, stable contact and real parallax. No mirrored staging, morphing, baked captions, UI, logos, voice or music.

---

<a id="shot-Y04"></a>

### Y04 · 给邮车清路

**实机取材与独立预演**　获准之后　·　通讯窗口 `field.cart_down`　0.000 → 2.800 秒　·　审片帧 [0, 84)　·　84 帧

**起因**　可选故障，先清空邮车附近。仅目标仍有效且通信空闲时出现，可被下一事件截断。

**进镜**　邮车停下，近侧敌人进入保护范围

**表演**　七号侧跨一步让开轮轴，枪口越过撞板击退逼近者。修复状态由游戏决定，手里不出现维修工具

**出镜**　敌人与车之间重新留出间距，司机仍在原车

**机位**　实机保持肩侧护送角，不切到 NPC 视点

**光色**　车灯偏暖，敌体边缘由冷玻璃反射托出

**特效**　刮擦落屑落到轨外，避免夸张爆炸遮住邮车

**声音**　field.cart_down 目标改变即可中止，修好前不提前加行进声

**验收**　只在实际故障路线出现。常规顺利通过时跳过本镜

`field.cart_down`　待录，未绑定　field.cart_down 组第 0.000 秒起

> RAY   Clear the cart! She'll patch herself up.<br>
> 雷   清掉邮车边的虫子，它就能自己修好。

**工程参考**　`game/greyline/yard/FieldRailyard.tscn`　`assets/client/greyline/fittings/CartApron.tres`　`effects/grey_contact/RunningGear.tscn`　`game/induction/creatures/FieldElite.tscn`　`game/greyline/yard/yard_mission.gd`　`assets/models/V2-MARINE/V2-MARINE.tscn`　`game/seven/helm/Head.tscn`　`game/induction/field_transmission.gd`

**可选旧稿**　`export/GRAVEFARE-20261222/Stills/06-Mail-Cart.jpg`　`export/GRAVEFARE-CG-01-02/models/helmet.png`

**中英文预演提示词 · 二选一**

> 《七号，归队》原创重甲科幻场景，16∶9 横屏。供独立预演的干净画面。不得用这条视频接管游戏操作。第三章 · 冲出南货场，84 帧审片窗，事件内第 0.000 至 2.800 秒。保持主角七号的深青重甲、封闭头盔与青色横视窗。主观镜保持实际持枪侧，特写只露本镜需要的部位。起帧，邮车停下，近侧敌人进入保护范围。七号侧跨一步让开轮轴，枪口越过撞板击退逼近者。修复状态由游戏决定，手里不出现维修工具。落帧，敌人与车之间重新留出间距，司机仍在原车。实机保持肩侧护送角，不切到 NPC 视点。车灯偏暖，敌体边缘由冷玻璃反射托出。刮擦落屑落到轨外，避免夸张爆炸遮住邮车。用真实关节、受力与物体视差，避免拉伸、滑步、镜像和装备变形。画面无字幕、无 UI、无水印，不合成台词。

> Last Train Out, South Yard. Original industrial science fiction, landscape 16:9. Independent motion previsualization, never replace gameplay or claim to be a play capture. Reference window 0.000–2.800 s on the local cue clock. Keep Seven’s original heavy teal armor, sealed helmet and cyan visor. Respect weapon handedness and crop to the intended body area. If the cart stalls, hold by its protected front plate. Seven sidesteps the axle and clears one visible attacker without climbing into the vehicle. Keep the wheel stationary until the actual repair state changes. No invented tools or repair animation. Use articulated weight, stable contact and real parallax. No mirrored staging, morphing, baked captions, UI, logos, voice or music.

---

<a id="shot-Y05"></a>

### Y05 · 让它撞

**实机取材与独立预演**　获准之后　·　通讯窗口 `32`　0.000 → 3.000 秒　·　审片帧 [0, 90)　·　90 帧

**起因**　两处手动道岔就位，邮车冲门。玩家实时控制，下一事件或结算可截断。

**进镜**　小邮车对准铁门，七号位于轨道外侧

**表演**　车头撞板先接触，门闩承压、铰链随后让开，车体轻回摆。七号屈肘遮面后抬眼看贯通的轨线

**出镜**　烟尘里露出完整的电池箱，门口可辨

**机位**　实录避开正面冲撞线，补拍 28 mm 侧前三分之四固定机位

**光色**　门后工作灯随缝隙展开，铁板正面保持暗钢色

**特效**　接触处一簇短火星、轴边细屑、后层薄尘分开。禁止全屏火球

**声音**　steady 的最后一个词给撞击让位，主撞击、铰链声、轮轨尾音先后清楚

**验收**　撞门的是小邮车，灰线没有跟着冲门。车头到位前门不预先散架

`steady`　同名待听，未绑定　32 组第 0.000 秒起

> Brakes? What for? Let her hit the gate!<br>
> 找刹车干什么？让它撞！

待核原件　`audio/rail_english/steady.wav`。先听写、比词、比声线，不能按文件名直接投用。

**工程参考**　`game/greyline/yard/FieldRailyard.tscn`　`assets/client/greyline/fittings/CartApron.tres`　`effects/grey_contact/RunningGear.tscn`　`assets/client/greyline/breakage/Dispatch.tscn`　`game/greyline/yard/yard_mission.gd`　`assets/models/V2-MARINE/V2-MARINE.tscn`　`game/seven/helm/Head.tscn`　`game/induction/field_transmission.gd`

**可选旧稿**　`export/GRAVEFARE-20261222/Stills/06-Mail-Cart.jpg`　`export/GRAVEFARE-CG-01-02/models/helmet.png`

**中英文预演提示词 · 二选一**

> 《七号，归队》原创重甲科幻场景，16∶9 横屏。供独立预演的干净画面。不得用这条视频接管游戏操作。第三章 · 冲出南货场，90 帧审片窗，事件内第 0.000 至 3.000 秒。保持主角七号的深青重甲、封闭头盔与青色横视窗。主观镜保持实际持枪侧，特写只露本镜需要的部位。起帧，小邮车对准铁门，七号位于轨道外侧。车头撞板先接触，门闩承压、铰链随后让开，车体轻回摆。七号屈肘遮面后抬眼看贯通的轨线。落帧，烟尘里露出完整的电池箱，门口可辨。实录避开正面冲撞线，补拍 28 mm 侧前三分之四固定机位。门后工作灯随缝隙展开，铁板正面保持暗钢色。接触处一簇短火星、轴边细屑、后层薄尘分开。禁止全屏火球。用真实关节、受力与物体视差，避免拉伸、滑步、镜像和装备变形。画面无字幕、无 UI、无水印，不合成台词。

> Last Train Out, South Yard. Original industrial science fiction, landscape 16:9. Independent motion previsualization, never replace gameplay or claim to be a play capture. Reference window 0.000–3.000 s on the local cue clock. Keep Seven’s original heavy teal armor, sealed helmet and cyan visor. Respect weapon handedness and crop to the intended body area. From off the rails hold a three-quarter view on the small battery cart as its reinforced nose meets the iron gate. Let the latch take load before hinges yield. Seven shields his visor and looks through settling dust. Keep the passenger train separate and intact. Use articulated weight, stable contact and real parallax. No mirrored staging, morphing, baked captions, UI, logos, voice or music.

---

<a id="shot-Y06"></a>

### Y06 · 远端十一副

**实机取材与独立预演**　获准之后　·　通讯窗口 `33`　0.000 → 3.500 秒　·　审片帧 [0, 105)　·　105 帧

**起因**　电力恢复，先报十一副。玩家实时控制，下一事件或结算可截断。

**进镜**　电池车已经送达，七号仍站在轨旁

**表演**　先看电源端，视线沿一组接一组的工作灯移向灰线列车。保持脚旁道岔在画面边缘

**出镜**　远端信号恢复，脚边那副仍留给下一拍

**机位**　取材按真实触发。补片从 32 mm 斜高位斜向横移

**光色**　暗冷货场恢复若干条暖灯，保留区域性明暗，避免全场同亮

**特效**　远近灯带按供电方向逐段接力，近处继电器遮片轻抖

**声音**　below 报十一副，电机声留在底层。灯光接力属补制建议，实录按当前画面

**验收**　玩家现场需操作的仍然只有两副。镜头不得暗示另有 11 次交互

`below`　同名待听，未绑定　33 组第 0.000 秒起

> Eleven switches clear. We're moving!<br>
> 十一副道岔全通了！车动了！

待核原件　`audio/rail_english/below.wav`。先听写、比词、比声线，不能按文件名直接投用。

**工程参考**　`game/greyline/yard/FieldRailyard.tscn`　`assets/client/greyline/fittings/PointsPost.tres`　`assets/client/greyline/fittings/CartApron.tres`　`game/greyline/yard/ShedLamps.tscn`　`game/greyline/yard/yard_mission.gd`　`assets/models/V2-MARINE/V2-MARINE.tscn`　`game/seven/helm/Head.tscn`　`game/induction/field_transmission.gd`

**可选旧稿**　`export/GRAVEFARE-20261222/Stills/06-Mail-Cart.jpg`　`export/GRAVEFARE-CG-01-02/models/helmet.png`

**中英文预演提示词 · 二选一**

> 《七号，归队》原创重甲科幻场景，16∶9 横屏。供独立预演的干净画面。不得用这条视频接管游戏操作。第三章 · 冲出南货场，105 帧审片窗，事件内第 0.000 至 3.500 秒。保持主角七号的深青重甲、封闭头盔与青色横视窗。主观镜保持实际持枪侧，特写只露本镜需要的部位。起帧，电池车已经送达，七号仍站在轨旁。先看电源端，视线沿一组接一组的工作灯移向灰线列车。保持脚旁道岔在画面边缘。落帧，远端信号恢复，脚边那副仍留给下一拍。取材按真实触发。补片从 32 mm 斜高位斜向横移。暗冷货场恢复若干条暖灯，保留区域性明暗，避免全场同亮。远近灯带按供电方向逐段接力，近处继电器遮片轻抖。用真实关节、受力与物体视差，避免拉伸、滑步、镜像和装备变形。画面无字幕、无 UI、无水印，不合成台词。

> Last Train Out, South Yard. Original industrial science fiction, landscape 16:9. Independent motion previsualization, never replace gameplay or claim to be a play capture. Reference window 0.000–3.500 s on the local cue clock. Keep Seven’s original heavy teal armor, sealed helmet and cyan visor. Respect weapon handedness and crop to the intended body area. With Seven at trackside follow power returning from the battery connection toward the passenger train. For the concept take stage small working lights in succession. Let the last visible signal draw the gaze into depth, leaving a turnout beside his foot for the next beat. Use articulated weight, stable contact and real parallax. No mirrored staging, morphing, baked captions, UI, logos, voice or music.

---

<a id="shot-Y07"></a>

### Y07 · 还有脚边这副

**实机取材与独立预演**　获准之后　·　通讯窗口 `33`　3.500 → 6.300 秒　·　审片帧 [105, 189)　·　84 帧

**起因**　纠正司机的数字。玩家实时控制，下一事件或结算可截断。

**进镜**　承接远处的灯，脚边金属反射刚亮

**表演**　七号把视线压向靴旁道岔，靴尖朝它点一下，短停后继续往调度站方向走

**出镜**　脚与道岔处于同一光池，远处井口可读

**机位**　实录低头即可，补拍 45 mm 由肩后顺盔向下，不切到全知视角

**光色**　靴边窄暖光和轨枕深色形成反差

**特效**　清水滑过岔尖，靴尖带开一圈薄水纹

**声音**　river 的 Twelve 干脆说完，保留幽默的停顿，不加喜剧提示音

**验收**　场面只出现真实的岔尖和靴，不能凭空多出一扳杆

`river`　同名待听，未绑定　33 组第 3.500 秒起

> Twelve. You missed the one by my boot.<br>
> 十二副。你漏算了我脚边这副。

待核原件　`audio/rail_english/river.wav`。先听写、比词、比声线，不能按文件名直接投用。

**工程参考**　`game/greyline/yard/FieldRailyard.tscn`　`assets/client/greyline/fittings/PointsPost.tres`　`assets/client/greyline/fittings/ThrowGrip.tres`　`game/seven/harness/HandRig.tscn`　`game/greyline/yard/yard_mission.gd`　`assets/models/V2-MARINE/V2-MARINE.tscn`　`game/seven/helm/Head.tscn`　`game/induction/field_transmission.gd`

**可选旧稿**　`export/GRAVEFARE-20261222/Stills/06-Mail-Cart.jpg`　`export/GRAVEFARE-CG-01-02/models/helmet.png`

**中英文预演提示词 · 二选一**

> 《七号，归队》原创重甲科幻场景，16∶9 横屏。供独立预演的干净画面。不得用这条视频接管游戏操作。第三章 · 冲出南货场，84 帧审片窗，事件内第 3.500 至 6.300 秒。保持主角七号的深青重甲、封闭头盔与青色横视窗。主观镜保持实际持枪侧，特写只露本镜需要的部位。起帧，承接远处的灯，脚边金属反射刚亮。七号把视线压向靴旁道岔，靴尖朝它点一下，短停后继续往调度站方向走。落帧，脚与道岔处于同一光池，远处井口可读。实录低头即可，补拍 45 mm 由肩后顺盔向下，不切到全知视角。靴边窄暖光和轨枕深色形成反差。清水滑过岔尖，靴尖带开一圈薄水纹。用真实关节、受力与物体视差，避免拉伸、滑步、镜像和装备变形。画面无字幕、无 UI、无水印，不合成台词。

> Last Train Out, South Yard. Original industrial science fiction, landscape 16:9. Independent motion previsualization, never replace gameplay or claim to be a play capture. Reference window 3.500–6.300 s on the local cue clock. Keep Seven’s original heavy teal armor, sealed helmet and cyan visor. Respect weapon handedness and crop to the intended body area. Tip Seven’s visor down to his boot and the point blade in the same pool of light. One small toe gesture corrects the count, followed by a pause and a step toward Dispatch. Keep the ironwork exact and the humor dry. Use articulated weight, stable contact and real parallax. No mirrored staging, morphing, baked captions, UI, logos, voice or music.

---

<a id="part-D"></a>

## 第四章 · 最后的值班员 · Central Dispatch

沿着工具、齿轮和筒推断前一个人的选择。隐藏真相留给主动阅读的人。

场景　`game/greyline/archive/FieldReliquary.tscn`　·　触发依据　`game/greyline/archive/field_reliquary.gd`

| 卡号 | 取材内容 | 事件或取材窗 | 时长 | 用途 |
|---|---|---|---:|---|
| [D01](#shot-D01) | 地底的调度站 | 40 | 3.400 s | 实机取材与独立预演 |
| [D02](#shot-D02) | 要找一只铜筒 | 40 | 3.500 s | 实机取材与独立预演 |
| [D03](#shot-D03) | 看得见，够不到 | 41 | 3.200 s | 实机取材与独立预演 |
| [D04](#shot-D04) | 有人卡住了齿轮 | archiveDetail | 3.300 s | 可选独立补镜 |
| [D05](#shot-D05) | 她给后来的人留了路 | 42 | 3.200 s | 实机取材与独立预演 |
| [D06](#shot-D06) | 晚了一小时 | journal | 4.200 s | 可选独立补镜 |
| [D07](#shot-D07) | 空梯回来 | field.freight | 2.800 s | 实机取材与独立预演 |
| [D08](#shot-D08) | 车到桥头了 | 43 | 3.300 s | 实机取材与独立预演 |
| [D09](#shot-D09) | 把那扇窗留给迪恩 | 43 | 3.600 s | 实机取材与独立预演 |
| [D10](#shot-D10) | 绕到格栅背面 | field.grate | 2.800 s | 实机取材与独立预演 |

<a id="shot-D01"></a>

### D01 · 地底的调度站

**实机取材与独立预演**　获准之后　·　通讯窗口 `40`　0.000 → 3.400 秒　·　审片帧 [0, 102)　·　102 帧

**起因**　地底入场，桥仍吊起。玩家实时控制，下一事件或结算可截断。

**进镜**　七号从货运线进低矮门廊，顶上最后一片天光褪去

**表演**　压下肩甲通过门框，脚步由露天变成窄廊回响。透过护栏找到另一层亮点

**出镜**　亮点在下方，人物仍在上层

**机位**　让七号从自然视高俯望。独立镜头用 24 mm 手持慢走

**光色**　硬朗的黄铜侧灯被蓝黑井壁包住，无日照

**特效**　前景吊线轻摆，中层铁格，深处薄雾压出落差

**声音**　weight 仅描述车那边的状况，画面不用切到桥梁全景

**验收**　地底和车站两处空间关系清楚。桥未放下，主角没被瞬移到车上

`weight`　同名待听，未绑定　40 组第 0.000 秒起

> We're at Eastgate. The bridge is up. No response.<br>
> 我们到东门了。桥还吊着，怎么按都没反应。

待核原件　`audio/rail_english/weight.wav`。先听写、比词、比声线，不能按文件名直接投用。

**工程参考**　`game/greyline/archive/FieldReliquary.tscn`　`game/greyline/archive/ArchiveVault.tscn`　`game/greyline/archive/field_reliquary.gd`　`assets/models/V2-MARINE/V2-MARINE.tscn`　`game/seven/helm/Head.tscn`　`game/induction/field_transmission.gd`

**可选旧稿**　`export/GRAVEFARE-20261222/Stills/07-Dispatch.jpg`　`export/GRAVEFARE-CG-01-02/models/helmet.png`

**中英文预演提示词 · 二选一**

> 《七号，归队》原创重甲科幻场景，16∶9 横屏。供独立预演的干净画面。不得用这条视频接管游戏操作。第四章 · 最后的值班员，102 帧审片窗，事件内第 0.000 至 3.400 秒。保持主角七号的深青重甲、封闭头盔与青色横视窗。主观镜保持实际持枪侧，特写只露本镜需要的部位。起帧，七号从货运线进低矮门廊，顶上最后一片天光褪去。压下肩甲通过门框，脚步由露天变成窄廊回响。透过护栏找到另一层亮点。落帧，亮点在下方，人物仍在上层。让七号从自然视高俯望。独立镜头用 24 mm 手持慢走。硬朗的黄铜侧灯被蓝黑井壁包住，无日照。前景吊线轻摆，中层铁格，深处薄雾压出落差。用真实关节、受力与物体视差，避免拉伸、滑步、镜像和装备变形。画面无字幕、无 UI、无水印，不合成台词。

> Last Train Out, Central Dispatch. Original industrial science fiction, landscape 16:9. Independent motion previsualization, never replace gameplay or claim to be a play capture. Reference window 0.000–3.400 s on the local cue clock. Keep Seven’s original heavy teal armor, sealed helmet and cyan visor. Respect weapon handedness and crop to the intended body area. Follow Seven ducking under the low steel lintel into Dispatch. Let the last sky reflection disappear. Look through a rail toward a single warm glint several levels below, retaining the upper landing underfoot. Cold shaft walls carry the depth. Use articulated weight, stable contact and real parallax. No mirrored staging, morphing, baked captions, UI, logos, voice or music.

---

<a id="shot-D02"></a>

### D02 · 要找一只铜筒

**实机取材与独立预演**　获准之后　·　通讯窗口 `40`　3.400 → 6.900 秒　·　审片帧 [102, 207)　·　105 帧

**起因**　司机解释通行筒。玩家实时控制，下一事件或结算可截断。

**进镜**　井下有黄铜反光，尚看不清细节

**表演**　七号压低枪口顺着墙面传动轨寻找筒架，先认识圆筒的剪影和刻桥的弧线，暂不揭开齿轮的秘密

**出镜**　黄铜筒位在栅格后，手仍隔着格栅

**机位**　可控视点沿导轨前推。补拍 60 mm 以遮挡保留距离感

**光色**　只让细长反光划过圆柱，远处金属暗端不偏黄

**特效**　远场颗粒很稀，格栅投影受真实点光驱动，避免光点像任务箭头

**声音**　clerk 口型位置可留给独立配音，首句必须让人听懂 bridge 与 cylinder

**验收**　黄铜筒为立体长圆柱，表面是吊桥纹。不得与扁平 48 号乘车票混用

`clerk`　同名待听，未绑定　40 组第 3.400 秒起

> The tower takes a brass cylinder. Little bridge stamped on it.<br>
> 塔上认那只黄铜筒。筒上刻着一座吊桥。

待核原件　`audio/rail_english/clerk.wav`。先听写、比词、比声线，不能按文件名直接投用。

**工程参考**　`game/greyline/archive/FieldReliquary.tscn`　`game/greyline/archive/VoiceCylinder.tscn`　`game/greyline/archive/ArchiveReader.tscn`　`assets/client/greyline/fittings/RegistryIron.tscn`　`game/greyline/archive/field_reliquary.gd`　`assets/models/V2-MARINE/V2-MARINE.tscn`　`game/seven/helm/Head.tscn`　`game/induction/field_transmission.gd`

**可选旧稿**　`export/GRAVEFARE-20261222/Stills/07-Dispatch.jpg`　`export/GRAVEFARE-CG-01-02/models/helmet.png`

**中英文预演提示词 · 二选一**

> 《七号，归队》原创重甲科幻场景，16∶9 横屏。供独立预演的干净画面。不得用这条视频接管游戏操作。第四章 · 最后的值班员，105 帧审片窗，事件内第 3.400 至 6.900 秒。保持主角七号的深青重甲、封闭头盔与青色横视窗。主观镜保持实际持枪侧，特写只露本镜需要的部位。起帧，井下有黄铜反光，尚看不清细节。七号压低枪口顺着墙面传动轨寻找筒架，先认识圆筒的剪影和刻桥的弧线，暂不揭开齿轮的秘密。落帧，黄铜筒位在栅格后，手仍隔着格栅。可控视点沿导轨前推。补拍 60 mm 以遮挡保留距离感。只让细长反光划过圆柱，远处金属暗端不偏黄。远场颗粒很稀，格栅投影受真实点光驱动，避免光点像任务箭头。用真实关节、受力与物体视差，避免拉伸、滑步、镜像和装备变形。画面无字幕、无 UI、无水印，不合成台词。

> Last Train Out, Central Dispatch. Original industrial science fiction, landscape 16:9. Independent motion previsualization, never replace gameplay or claim to be a play capture. Reference window 3.400–6.900 s on the local cue clock. Keep Seven’s original heavy teal armor, sealed helmet and cyan visor. Respect weapon handedness and crop to the intended body area. Follow a transmission rail through the grate to a projecting cylindrical brass clearance piece. One grazing reflection describes a bridge motif. Keep Seven’s glove physically separated from it by the bars. Delay the reveal of the gears and tool below. Use articulated weight, stable contact and real parallax. No mirrored staging, morphing, baked captions, UI, logos, voice or music.

---

<a id="shot-D03"></a>

### D03 · 看得见，够不到

**实机取材与独立预演**　获准之后　·　通讯窗口 `41`　0.000 → 3.200 秒　·　审片帧 [0, 96)　·　96 帧

**起因**　从上层先看见筒架。玩家实时控制，下一事件或结算可截断。

**进镜**　铁栅在前，筒架处于画面下方

**表演**　七号侧移半步试图对准空隙，指节碰到冷铁后收回，目光转向下行回廊。井底只给出有人来过的轮廓

**出镜**　下行路线入画，筒和扳手尚未接触

**机位**　主观从间隙窥视，补拍 35 mm 小横移制造栅条视差

**光色**　上层冷灯照手背，井底暖光不直接露出全部机关

**特效**　铁栅贴近时压暗，手套擦过结露，落下几点水

**声音**　drawer 之后留短暂机械声。不要替值班员写遗言

**验收**　手套不穿铁栅，上层不能直接取得任务物。暗处无人脸特写

`drawer`　同名待听，未绑定　41 组第 0.000 秒起

> I can see the rack through the grate. Someone's down there.<br>
> 隔着栅格能看见筒架。下面好像有人。

待核原件　`audio/rail_english/drawer.wav`。先听写、比词、比声线，不能按文件名直接投用。

**工程参考**　`game/greyline/archive/FieldReliquary.tscn`　`game/greyline/archive/ArchiveVault.tscn`　`game/greyline/archive/VoiceCylinder.tscn`　`game/greyline/archive/LandingGate.tscn`　`game/greyline/archive/field_reliquary.gd`　`assets/models/V2-MARINE/V2-MARINE.tscn`　`game/seven/helm/Head.tscn`　`game/induction/field_transmission.gd`

**可选旧稿**　`export/GRAVEFARE-20261222/Stills/07-Dispatch.jpg`　`export/GRAVEFARE-CG-01-02/models/helmet.png`

**中英文预演提示词 · 二选一**

> 《七号，归队》原创重甲科幻场景，16∶9 横屏。供独立预演的干净画面。不得用这条视频接管游戏操作。第四章 · 最后的值班员，96 帧审片窗，事件内第 0.000 至 3.200 秒。保持主角七号的深青重甲、封闭头盔与青色横视窗。主观镜保持实际持枪侧，特写只露本镜需要的部位。起帧，铁栅在前，筒架处于画面下方。七号侧移半步试图对准空隙，指节碰到冷铁后收回，目光转向下行回廊。井底只给出有人来过的轮廓。落帧，下行路线入画，筒和扳手尚未接触。主观从间隙窥视，补拍 35 mm 小横移制造栅条视差。上层冷灯照手背，井底暖光不直接露出全部机关。铁栅贴近时压暗，手套擦过结露，落下几点水。用真实关节、受力与物体视差，避免拉伸、滑步、镜像和装备变形。画面无字幕、无 UI、无水印，不合成台词。

> Last Train Out, Central Dispatch. Original industrial science fiction, landscape 16:9. Independent motion previsualization, never replace gameplay or claim to be a play capture. Reference window 0.000–3.200 s on the local cue clock. Keep Seven’s original heavy teal armor, sealed helmet and cyan visor. Respect weapon handedness and crop to the intended body area. Move half a step sideways to test a gap in the iron grate. Seven touches the cold bar, withdraws and locates the downward gallery. Let parallax reveal that the brass rack is out of reach. Keep the person below only a distant trace. Use articulated weight, stable contact and real parallax. No mirrored staging, morphing, baked captions, UI, logos, voice or music.

---

<a id="shot-D04"></a>

### D04 · 有人卡住了齿轮

**可选独立补镜**　获准之后　·　补拍预算 `archiveDetail`　0.000 → 3.300 秒　·　审片帧 [0, 99)　·　99 帧

**起因**　下至井底后的环境补镜。独立取材窗口，以真实发生为条件，不强制规定行动时间。

**进镜**　同一只圆筒仍突出，视点已在下层

**表演**　先从扳手磨损的柄沿受力方向移到被卡死的齿，再沿联杆落回唯一外凸的圆筒。七号的手停在柄外，理解后才伸向筒

**出镜**　手指刚贴住筒缘，工具依旧留在原位

**机位**　仅用于补拍的 70 mm 近摄，沿金属应力回路走一次，不要求主线强切

**光色**　工作灯斜擦压痕，槽内是干净暗部

**特效**　旧润滑油在齿面聚出窄反光，静止的铁屑强调卡死，禁止通电乱转

**声音**　这里保留环境低响和一记皮革摩擦，绝不另加旁白

**验收**　需先对照真实场景。没做扳手就标补建，不把剧情提案冒充现成镜头

**工程参考**　`game/greyline/archive/FieldReliquary.tscn`　`game/greyline/archive/ArchiveReader.tscn`　`game/greyline/archive/ArchiveDrive.tscn`　`game/greyline/archive/VoiceCylinder.tscn`　`game/greyline/archive/field_reliquary.gd`　`assets/models/V2-MARINE/V2-MARINE.tscn`　`game/seven/helm/Head.tscn`　`game/induction/field_transmission.gd`

**可选旧稿**　`export/GRAVEFARE-20261222/Stills/07-Dispatch.jpg`　`export/GRAVEFARE-CG-01-02/models/helmet.png`

**中英文预演提示词 · 二选一**

> 《七号，归队》原创重甲科幻场景，16∶9 横屏。供独立预演的干净画面。不得用这条视频接管游戏操作。第四章 · 最后的值班员，取材建议 3.300 秒。保持主角七号的深青重甲、封闭头盔与青色横视窗。主观镜保持实际持枪侧，特写只露本镜需要的部位。起帧，同一只圆筒仍突出，视点已在下层。先从扳手磨损的柄沿受力方向移到被卡死的齿，再沿联杆落回唯一外凸的圆筒。七号的手停在柄外，理解后才伸向筒。落帧，手指刚贴住筒缘，工具依旧留在原位。仅用于补拍的 70 mm 近摄，沿金属应力回路走一次，不要求主线强切。工作灯斜擦压痕，槽内是干净暗部。旧润滑油在齿面聚出窄反光，静止的铁屑强调卡死，禁止通电乱转。用真实关节、受力与物体视差，避免拉伸、滑步、镜像和装备变形。画面无字幕、无 UI、无水印，不合成台词。

> Last Train Out, Central Dispatch. Original industrial science fiction, landscape 16:9. Independent motion previsualization, never replace gameplay or claim to be a play capture. Reference window 0.000–3.300 s on the local cue clock. Keep Seven’s original heavy teal armor, sealed helmet and cyan visor. Respect weapon handedness and crop to the intended body area. For a proposed 70 mm insert trace a worn wrench handle into a jammed gear, then follow its linkage to the single protruding brass cylinder. Seven’s hand stops short of the tool and reaches for the cylinder. Keep the locked gear absolutely still. Use articulated weight, stable contact and real parallax. No mirrored staging, morphing, baked captions, UI, logos, voice or music.

---

<a id="shot-D05"></a>

### D05 · 她给后来的人留了路

**实机取材与独立预演**　获准之后　·　通讯窗口 `42`　0.000 → 3.200 秒　·　审片帧 [0, 96)　·　96 帧

**起因**　已拿到通行筒。玩家实时控制，下一事件或结算可截断。

**进镜**　七号握紧筒，齿轮仍静止

**表演**　用轴向受力抽出圆筒，袖甲跟着手后移，空槽进入视线，在枪旁重新平衡负重

**出镜**　手握一只黄铜筒，筒架只留一个空槽

**机位**　实录验证取物反馈。补片 50 mm 与筒平行向后跟，不越过受力轴

**光色**　筒离槽瞬间反光转到掌中，壁面保持暗灰

**特效**　接触阴影由筒架转移到手套，槽口一点落尘

**声音**　glint 的重点是她阻止自动回收。末音后留半拍，避免紧接解释性旁白

**验收**　圆筒身份连续，手上和筒架不得同时各有一只，扳手没有被带走

`glint`　同名待听，未绑定　42 组第 0.000 秒起

> Got it. She jammed the gears so it wouldn't go back.<br>
> 拿到了。她用扳手卡住了齿轮，没让它收回去。

待核原件　`audio/rail_english/glint.wav`。先听写、比词、比声线，不能按文件名直接投用。

**工程参考**　`game/greyline/archive/FieldReliquary.tscn`　`game/greyline/archive/VoiceCylinder.tscn`　`game/greyline/archive/ArchiveReader.tscn`　`game/seven/harness/HandRig.tscn`　`game/greyline/archive/field_reliquary.gd`　`assets/models/V2-MARINE/V2-MARINE.tscn`　`game/seven/helm/Head.tscn`　`game/induction/field_transmission.gd`

**可选旧稿**　`export/GRAVEFARE-20261222/Stills/07-Dispatch.jpg`　`export/GRAVEFARE-CG-01-02/models/helmet.png`

**中英文预演提示词 · 二选一**

> 《七号，归队》原创重甲科幻场景，16∶9 横屏。供独立预演的干净画面。不得用这条视频接管游戏操作。第四章 · 最后的值班员，96 帧审片窗，事件内第 0.000 至 3.200 秒。保持主角七号的深青重甲、封闭头盔与青色横视窗。主观镜保持实际持枪侧，特写只露本镜需要的部位。起帧，七号握紧筒，齿轮仍静止。用轴向受力抽出圆筒，袖甲跟着手后移，空槽进入视线，在枪旁重新平衡负重。落帧，手握一只黄铜筒，筒架只留一个空槽。实录验证取物反馈。补片 50 mm 与筒平行向后跟，不越过受力轴。筒离槽瞬间反光转到掌中，壁面保持暗灰。接触阴影由筒架转移到手套，槽口一点落尘。用真实关节、受力与物体视差，避免拉伸、滑步、镜像和装备变形。画面无字幕、无 UI、无水印，不合成台词。

> Last Train Out, Central Dispatch. Original industrial science fiction, landscape 16:9. Independent motion previsualization, never replace gameplay or claim to be a play capture. Reference window 0.000–3.200 s on the local cue clock. Keep Seven’s original heavy teal armor, sealed helmet and cyan visor. Respect weapon handedness and crop to the intended body area. Pull the clearance cylinder axially from the rack. Follow Seven’s gauntlet taking the weight, the sleeve rolling back slightly, then let the empty socket become visible. Keep the wrench in the mechanism. One warm reflection transfers from the housing to his palm. Use articulated weight, stable contact and real parallax. No mirrored staging, morphing, baked captions, UI, logos, voice or music.

---

<a id="shot-D06"></a>

### D06 · 晚了一小时

**可选独立补镜**　获准之后　·　补拍预算 `journal`　0.000 → 4.200 秒　·　审片帧 [0, 126)　·　126 帧

**起因**　取筒后自选阅读，含重大剧透。持筒后手动查看日志才读到。可错过，不改变任务。

**进镜**　七号持筒，画面一侧留出可读手记区域

**表演**　仅当玩家主动打开日志，才让两条取消记录和延迟一小时的命令进入阅读层。独立概念镜里只做七号停手与握紧的反应，不生成文字

**出镜**　手记按用户操作关闭，返回同位置，角色仍持筒

**机位**　镜头不强制移向文件。补拍 65 mm 近景只停在手部，文字单独合成

**光色**　青灰暗角，琥珀小反射落在紧握的节指

**特效**　纸纹只供后期，真实界面使用本地化文本，不在 AI 图上写字

**声音**　无配音，留给读者看完的时间。4.2 秒仅供剪辑参考

**验收**　此镜可完全跳过，不提前揭密。不得编具体钟点、签发人、编号，不能把阅读设成过关条件

`quest.dispatch`　纯文字，不配音

> Lowbank pickup and garrison recovery canceled. An hour later, they told us to hold ten more minutes.<br>
> 调度单上，低岸接运和守军接回都早已取消。那道多守十分钟的命令，是一小时后才来的。

**工程参考**　`game/greyline/archive/FieldReliquary.tscn`　`game/greyline/archive/ArchiveReader.tscn`　`game/seven/quest/quest_log.gd`　`game/greyline/archive/field_reliquary.gd`　`assets/models/V2-MARINE/V2-MARINE.tscn`　`game/seven/helm/Head.tscn`　`game/induction/field_transmission.gd`

**可选旧稿**　`export/GRAVEFARE-20261222/Stills/07-Dispatch.jpg`　`export/GRAVEFARE-CG-01-02/models/helmet.png`

**中英文预演提示词 · 二选一**

> 《七号，归队》原创重甲科幻场景，16∶9 横屏。供独立预演的干净画面。不得用这条视频接管游戏操作。第四章 · 最后的值班员，取材建议 4.200 秒。保持主角七号的深青重甲、封闭头盔与青色横视窗。主观镜保持实际持枪侧，特写只露本镜需要的部位。起帧，七号持筒，画面一侧留出可读手记区域。仅当玩家主动打开日志，才让两条取消记录和延迟一小时的命令进入阅读层。独立概念镜里只做七号停手与握紧的反应，不生成文字。落帧，手记按用户操作关闭，返回同位置，角色仍持筒。镜头不强制移向文件。补拍 65 mm 近景只停在手部，文字单独合成。青灰暗角，琥珀小反射落在紧握的节指。纸纹只供后期，真实界面使用本地化文本，不在 AI 图上写字。用真实关节、受力与物体视差，避免拉伸、滑步、镜像和装备变形。画面无字幕、无 UI、无水印，不合成台词。

> Last Train Out, Central Dispatch. Original industrial science fiction, landscape 16:9. Independent motion previsualization, never replace gameplay or claim to be a play capture. Reference window 0.000–4.200 s on the local cue clock. Keep Seven’s original heavy teal armor, sealed helmet and cyan visor. Respect weapon handedness and crop to the intended body area. Optional spoiler insert only after retrieval. Keep Seven holding the brass piece. Let his fingers tighten once in quiet recognition. Reserve a clean side for a later, separately localized journal layer. No generated lettering, no invented signature, no text on the image. Use articulated weight, stable contact and real parallax. No mirrored staging, morphing, baked captions, UI, logos, voice or music.

---

<a id="shot-D07"></a>

### D07 · 空梯回来

**实机取材与独立预演**　获准之后　·　通讯窗口 `field.freight`　0.000 → 2.800 秒　·　审片帧 [0, 84)　·　84 帧

**起因**　货梯乘坐提示有效时。仅目标仍有效且通信空闲时出现，可被下一事件截断。

**进镜**　七号在栅门外等待，轿厢尚未完全对平

**表演**　先听见制动，层门与地坪真正对齐后才前跨，筒始终在同一只手的承托下

**出镜**　七号站进梯厢，身体重心在轿厢地板上

**机位**　实际可走方向录制，补片 32 mm 贴轨看轿厢停稳

**光色**　顶灯扫过肩部，脚边接缝保持可辨

**特效**　灰尘在轿厢到位时被推开，门闩闭合后才减振

**声音**　field.freight 是有条件的提示，别用一句录音锁住升降机

**验收**　门未对接前不穿层。空梯召回不重演拿筒或再次揭密

`field.freight`　待录，未绑定　field.freight 组第 0.000 秒起

> RAY   Lift's down, Jack. Get inside.<br>
> 雷   货梯到了，杰克。上去！

**工程参考**　`game/greyline/archive/FieldReliquary.tscn`　`game/greyline/archive/ArchiveCage.tscn`　`game/greyline/archive/LandingGate.tscn`　`game/greyline/archive/field_reliquary.gd`　`assets/models/V2-MARINE/V2-MARINE.tscn`　`game/seven/helm/Head.tscn`　`game/induction/field_transmission.gd`

**可选旧稿**　`export/GRAVEFARE-20261222/Stills/07-Dispatch.jpg`　`export/GRAVEFARE-CG-01-02/models/helmet.png`

**中英文预演提示词 · 二选一**

> 《七号，归队》原创重甲科幻场景，16∶9 横屏。供独立预演的干净画面。不得用这条视频接管游戏操作。第四章 · 最后的值班员，84 帧审片窗，事件内第 0.000 至 2.800 秒。保持主角七号的深青重甲、封闭头盔与青色横视窗。主观镜保持实际持枪侧，特写只露本镜需要的部位。起帧，七号在栅门外等待，轿厢尚未完全对平。先听见制动，层门与地坪真正对齐后才前跨，筒始终在同一只手的承托下。落帧，七号站进梯厢，身体重心在轿厢地板上。实际可走方向录制，补片 32 mm 贴轨看轿厢停稳。顶灯扫过肩部，脚边接缝保持可辨。灰尘在轿厢到位时被推开，门闩闭合后才减振。用真实关节、受力与物体视差，避免拉伸、滑步、镜像和装备变形。画面无字幕、无 UI、无水印，不合成台词。

> Last Train Out, Central Dispatch. Original industrial science fiction, landscape 16:9. Independent motion previsualization, never replace gameplay or claim to be a play capture. Reference window 0.000–2.800 s on the local cue clock. Keep Seven’s original heavy teal armor, sealed helmet and cyan visor. Respect weapon handedness and crop to the intended body area. Hold Seven outside the landing gate as the freight lift settles. Wait until its floor aligns with the slab. Move aboard carrying the same cylinder while dust slips through the seam. Keep the supporting foot on a real surface through every step. Use articulated weight, stable contact and real parallax. No mirrored staging, morphing, baked captions, UI, logos, voice or music.

---

<a id="shot-D08"></a>

### D08 · 车到桥头了

**实机取材与独立预演**　获准之后　·　通讯窗口 `43`　0.000 → 3.300 秒　·　审片帧 [0, 99)　·　99 帧

**起因**　升降时电台重新接通。玩家实时控制，下一事件或结算可截断。

**进镜**　升降机稳步向上，冷光条从盔甲上掠过

**表演**　电台恢复时七号抬眼，头先动，胸口再缓慢转向上层出口，手中铜筒不放下

**出镜**　高处微亮，七号已经转向门轴那侧

**机位**　实录随梯平移。独立补片 40 mm 站在同一轿厢，外墙相对下移

**光色**　连续的层灯经过头盔形成一次平缓掠光，避免密集频闪

**特效**　井壁尘粒向下降，角色和脚下地板没有相对滑动

**声音**　socket 保留娜特第一次重接的急促，收掉马达中域但不静音

**验收**　机位随轿厢，绝不让人物穿楼板或把层灯闪成警报

`socket`　同名待听，未绑定　43 组第 0.000 秒起

> Seven? Come in. We're at the bridge.<br>
> 七号？收到吗？我们就在桥头。

待核原件　`audio/rail_english/socket.wav`。先听写、比词、比声线，不能按文件名直接投用。

**工程参考**　`game/greyline/archive/FieldReliquary.tscn`　`game/greyline/archive/ArchiveCage.tscn`　`game/greyline/archive/ArchiveDrive.tscn`　`game/greyline/archive/field_reliquary.gd`　`assets/models/V2-MARINE/V2-MARINE.tscn`　`game/seven/helm/Head.tscn`　`game/induction/field_transmission.gd`

**可选旧稿**　`export/GRAVEFARE-20261222/Stills/07-Dispatch.jpg`　`export/GRAVEFARE-CG-01-02/models/helmet.png`

**中英文预演提示词 · 二选一**

> 《七号，归队》原创重甲科幻场景，16∶9 横屏。供独立预演的干净画面。不得用这条视频接管游戏操作。第四章 · 最后的值班员，99 帧审片窗，事件内第 0.000 至 3.300 秒。保持主角七号的深青重甲、封闭头盔与青色横视窗。主观镜保持实际持枪侧，特写只露本镜需要的部位。起帧，升降机稳步向上，冷光条从盔甲上掠过。电台恢复时七号抬眼，头先动，胸口再缓慢转向上层出口，手中铜筒不放下。落帧，高处微亮，七号已经转向门轴那侧。实录随梯平移。独立补片 40 mm 站在同一轿厢，外墙相对下移。连续的层灯经过头盔形成一次平缓掠光，避免密集频闪。井壁尘粒向下降，角色和脚下地板没有相对滑动。用真实关节、受力与物体视差，避免拉伸、滑步、镜像和装备变形。画面无字幕、无 UI、无水印，不合成台词。

> Last Train Out, Central Dispatch. Original industrial science fiction, landscape 16:9. Independent motion previsualization, never replace gameplay or claim to be a play capture. Reference window 0.000–3.300 s on the local cue clock. Keep Seven’s original heavy teal armor, sealed helmet and cyan visor. Respect weapon handedness and crop to the intended body area. Ride upward with Seven, eyes rising before his chest turns toward the exit. A steady landing light sweeps over the helmet once. Keep his boots planted relative to the lift floor while the shaft wall moves down past him. The brass cylinder remains secure. Use articulated weight, stable contact and real parallax. No mirrored staging, morphing, baked captions, UI, logos, voice or music.

---

<a id="shot-D09"></a>

### D09 · 把那扇窗留给迪恩

**实机取材与独立预演**　获准之后　·　通讯窗口 `43`　3.300 → 6.900 秒　·　审片帧 [99, 207)　·　108 帧

**起因**　恢复联络后安排车尾。玩家实时控制，下一事件或结算可截断。

**进镜**　七号的头仍朝出口，握筒手略松

**表演**　七号让娜特把车尾靠塔停，视线从手中吊桥印记移回上层开口，挺起肩甲继续向前

**出镜**　出口露出一小条晨色，七号仍留在井内队形

**机位**　补拍 50 mm 由印记向头盔拉焦，实机不切远端驾驶室

**光色**　一线晨光触及头盔额脊，不抢终章明度

**特效**　灰尘随升降机余动，镜片反射保留窗框暗条

**声音**　wake 指留破窗给观察员，绝不误解为叫醒乘客

**验收**　同一个观察窗将用于第五章报位。七号得知撤离取消后没有新增独白

`wake`　同名待听，未绑定　43 组第 3.300 秒起

> Back her up to the tower. Save that window for Dean.<br>
> 车尾靠塔停。那扇破窗留给迪恩。

待核原件　`audio/rail_english/wake.wav`。先听写、比词、比声线，不能按文件名直接投用。

**工程参考**　`game/greyline/archive/FieldReliquary.tscn`　`game/greyline/archive/ArchiveCage.tscn`　`game/seven/harness/HandRig.tscn`　`game/greyline/archive/field_reliquary.gd`　`assets/models/V2-MARINE/V2-MARINE.tscn`　`game/seven/helm/Head.tscn`　`game/induction/field_transmission.gd`

**可选旧稿**　`export/GRAVEFARE-20261222/Stills/07-Dispatch.jpg`　`export/GRAVEFARE-CG-01-02/models/helmet.png`

**中英文预演提示词 · 二选一**

> 《七号，归队》原创重甲科幻场景，16∶9 横屏。供独立预演的干净画面。不得用这条视频接管游戏操作。第四章 · 最后的值班员，108 帧审片窗，事件内第 3.300 至 6.900 秒。保持主角七号的深青重甲、封闭头盔与青色横视窗。主观镜保持实际持枪侧，特写只露本镜需要的部位。起帧，七号的头仍朝出口，握筒手略松。七号让娜特把车尾靠塔停，视线从手中吊桥印记移回上层开口，挺起肩甲继续向前。落帧，出口露出一小条晨色，七号仍留在井内队形。补拍 50 mm 由印记向头盔拉焦，实机不切远端驾驶室。一线晨光触及头盔额脊，不抢终章明度。灰尘随升降机余动，镜片反射保留窗框暗条。用真实关节、受力与物体视差，避免拉伸、滑步、镜像和装备变形。画面无字幕、无 UI、无水印，不合成台词。

> Last Train Out, Central Dispatch. Original industrial science fiction, landscape 16:9. Independent motion previsualization, never replace gameplay or claim to be a play capture. Reference window 3.300–6.900 s on the local cue clock. Keep Seven’s original heavy teal armor, sealed helmet and cyan visor. Respect weapon handedness and crop to the intended body area. Look from the bridge motif on the carried cylinder to the approaching exit. Seven squares his shoulders while arranging a sight line for Dean. Let a single pale strip of morning touch the helmet ridge. Do not leave the lift for a control-room cutaway. Use articulated weight, stable contact and real parallax. No mirrored staging, morphing, baked captions, UI, logos, voice or music.

---

<a id="shot-D10"></a>

### D10 · 绕到格栅背面

**实机取材与独立预演**　获准之后　·　通讯窗口 `field.grate`　0.000 → 2.800 秒　·　审片帧 [0, 84)　·　84 帧

**起因**　回到栅格旁的通路拉杆。仅目标仍有效且通信空闲时出现，可被下一事件截断。

**进镜**　从上层背面再次辨出原先看过的栅条

**表演**　七号找到栅门旁的拉杆，身体侧过给通路让位。拉动时让真实格栅机构接管，不替玩家自动操作

**出镜**　回路打开或镜头停在拉杆等待操作，依实际路线记录

**机位**　双向校验 D03 的格栅方位。补拍 28 mm 沿相反面取侧逆光

**光色**　同一工作灯这次从格栅后照来，坑底仍黄

**特效**　铁索受力，冷凝水下落，通路轮廓无遮挡

**声音**　field.grate 在开闸前才有效，拉杆已经操作时跳过

**验收**　核对相同栅条、站位翻到另一侧有真实空间依据。拉杆不能替代取筒

`field.grate`　待录，未绑定　field.grate 组第 0.000 秒起

> NAT SHAW   The lever by the grate opens the way back.<br>
> 娜塔莉   拉栅格旁边的拉杆，就能回站台。

**工程参考**　`game/greyline/archive/FieldReliquary.tscn`　`game/greyline/archive/ArchiveDrive.tscn`　`game/greyline/archive/LandingGate.tscn`　`game/greyline/archive/field_reliquary.gd`　`assets/models/V2-MARINE/V2-MARINE.tscn`　`game/seven/helm/Head.tscn`　`game/induction/field_transmission.gd`

**可选旧稿**　`export/GRAVEFARE-20261222/Stills/07-Dispatch.jpg`　`export/GRAVEFARE-CG-01-02/models/helmet.png`

**中英文预演提示词 · 二选一**

> 《七号，归队》原创重甲科幻场景，16∶9 横屏。供独立预演的干净画面。不得用这条视频接管游戏操作。第四章 · 最后的值班员，84 帧审片窗，事件内第 0.000 至 2.800 秒。保持主角七号的深青重甲、封闭头盔与青色横视窗。主观镜保持实际持枪侧，特写只露本镜需要的部位。起帧，从上层背面再次辨出原先看过的栅条。七号找到栅门旁的拉杆，身体侧过给通路让位。拉动时让真实格栅机构接管，不替玩家自动操作。落帧，回路打开或镜头停在拉杆等待操作，依实际路线记录。双向校验 D03 的格栅方位。补拍 28 mm 沿相反面取侧逆光。同一工作灯这次从格栅后照来，坑底仍黄。铁索受力，冷凝水下落，通路轮廓无遮挡。用真实关节、受力与物体视差，避免拉伸、滑步、镜像和装备变形。画面无字幕、无 UI、无水印，不合成台词。

> Last Train Out, Central Dispatch. Original industrial science fiction, landscape 16:9. Independent motion previsualization, never replace gameplay or claim to be a play capture. Reference window 0.000–2.800 s on the local cue clock. Keep Seven’s original heavy teal armor, sealed helmet and cyan visor. Respect weapon handedness and crop to the intended body area. From the far side recognize the same grate seen above. Approach the adjacent lever, allowing room for the mechanism. Frame its linkage against the earlier work light now seen through the bars. Show the physical route back without taking the player’s action away. Use articulated weight, stable contact and real parallax. No mirrored staging, morphing, baked captions, UI, logos, voice or music.

---

<a id="part-E"></a>

## 第五章 · 破晓 · Eastgate Bridge

同一句左边，第一次指向危险，这次指向回家的门。

场景　`game/greyline/dawn/FieldDawn.tscn`　·　触发依据　`game/greyline/dawn/field_dawn.gd`

| 卡号 | 取材内容 | 事件或取材窗 | 时长 | 用途 |
|---|---|---|---:|---|
| [E01](#shot-E01) | 两条视线在桥头相遇 | 50 | 2.650 s | 实机取材与独立预演 |
| [E02](#shot-E02) | 能省三秒 | 50 | 3.700 s | 实机取材与独立预演 |
| [E03](#shot-E03) | 塔亮起来 | 51 | 2.250 s | 实机取材与独立预演 |
| [E04](#shot-E04) | 他又想留下 | 51 | 2.550 s | 实机取材与独立预演 |
| [E05](#shot-E05) | 你又不是我的长官 | 51 | 2.550 s | 实机取材与独立预演 |
| [E06](#shot-E06) | 东侧可以落桥 | field.drop_span | 2.800 s | 实机取材与独立预演 |
| [E07](#shot-E07) | 七号，左边 | 52 | 1.950 s | 实机取材与独立预演 |
| [E08](#shot-E08) | 等我一下 | 52 | 2.100 s | 实机取材与独立预演 |
| [E09](#shot-E09) | 带着没打完的仗离开 | cross | 3.200 s | 实机取材与独立预演 |
| [E10](#shot-E10) | 站住才算登车 | field.aboard | 1.800 s | 实机取材与独立预演 |
| [E11](#shot-E11) | 还是那两下 | field.taps | 1.900 s | 实机取材与独立预演 |
| [E12](#shot-E12) | 他上来了 | field.reached | 2.000 s | 实机取材与独立预演 |
| [E13](#shot-E13) | 左边安全了 | field.safe | 3.600 s | 实机取材与独立预演 |

<a id="shot-E01"></a>

### E01 · 两条视线在桥头相遇

**实机取材与独立预演**　获准之后　·　通讯窗口 `50`　0.000 → 2.650 秒　·　审片帧 [0, 80)　·　80 帧

**起因**　东门桥露头，迪恩开始报位。玩家实时控制，下一事件或结算可截断。

**进镜**　七号走出井口，近岸车尾在一侧，吊桥仍立

**表演**　七号抬盔先找东塔，随迪恩报位注意车尾破窗。让桥、车尾、塔三者形成清楚三角

**出镜**　塔在正前，左侧回程通道留有实体参照

**机位**　实录从接近轴看塔。补片 24 mm 站在七号肩后，保留车尾相对位置

**光色**　清晨偏蓝的岛状天光，车门缝保留一条暖线

**特效**　河雾只在桥下，塔顶不被吞没，玻璃边布与 F08 一致

**声音**　clock 是迪恩定位，声音从电台来。保留左边的方位词

**验收**　窗框、塔与角色有无遮挡的守望视线，桥体未提前放平

`clock`　同名待听，未绑定　50 组第 0.000 秒起

> Tower straight ahead, Seven. I've got your left.<br>
> 七号，正前方就是塔。左边交给我。

待核原件　`audio/rail_english/clock.wav`。先听写、比词、比声线，不能按文件名直接投用。

**工程参考**　`game/greyline/dawn/FieldDawn.tscn`　`game/greyline/dawn/SeatRail.tscn`　`game/greyline/dawn/SignalHouse.tscn`　`game/greyline/dawn/field_dawn.gd`　`assets/models/V2-MARINE/V2-MARINE.tscn`　`game/seven/helm/Head.tscn`　`game/induction/field_transmission.gd`

**可选旧稿**　`export/GRAVEFARE-20261222/Stills/09-Eastgate.jpg`　`export/GRAVEFARE-CG-01-02/models/helmet.png`

**中英文预演提示词 · 二选一**

> 《七号，归队》原创重甲科幻场景，16∶9 横屏。供独立预演的干净画面。不得用这条视频接管游戏操作。第五章 · 破晓，80 帧审片窗，事件内第 0.000 至 2.650 秒。保持主角七号的深青重甲、封闭头盔与青色横视窗。主观镜保持实际持枪侧，特写只露本镜需要的部位。起帧，七号走出井口，近岸车尾在一侧，吊桥仍立。七号抬盔先找东塔，随迪恩报位注意车尾破窗。让桥、车尾、塔三者形成清楚三角。落帧，塔在正前，左侧回程通道留有实体参照。实录从接近轴看塔。补片 24 mm 站在七号肩后，保留车尾相对位置。清晨偏蓝的岛状天光，车门缝保留一条暖线。河雾只在桥下，塔顶不被吞没，玻璃边布与 F08 一致。用真实关节、受力与物体视差，避免拉伸、滑步、镜像和装备变形。画面无字幕、无 UI、无水印，不合成台词。

> Last Train Out, Eastgate Bridge. Original industrial science fiction, landscape 16:9. Independent motion previsualization, never replace gameplay or claim to be a play capture. Reference window 0.000–2.650 s on the local cue clock. Keep Seven’s original heavy teal armor, sealed helmet and cyan visor. Respect weapon handedness and crop to the intended body area. Emerge behind Seven and find the tower ahead, the raised bridge and the rear coach on the near bank. Compose the three landmarks in one 24 mm shot. The broken observation window retains its cloth edge. Leave the route back on the left clearly anchored. Use articulated weight, stable contact and real parallax. No mirrored staging, morphing, baked captions, UI, logos, voice or music.

---

<a id="shot-E02"></a>

### E02 · 能省三秒

**实机取材与独立预演**　获准之后　·　通讯窗口 `50`　2.650 → 6.350 秒　·　审片帧 [80, 191)　·　111 帧

**起因**　西廊配重是选择。直行、放下配重两条路径单独留档。

**进镜**　主路通向东塔，旁边能看到西侧配重

**表演**　七号扫一下旁路。直行版保持前进，绕行版踏上西廊、拉开配重后再回塔，两份实录分别归档

**出镜**　回到向塔的原轴，入口可辨，手里仍有通行筒

**机位**　主路和旁路分开取景，补片 32 mm 同方向跟，禁止拼成同时走两条

**光色**　冷蓝长廊映出配重铁面，暖色目标灯仍在塔上

**特效**　采用旁路才补钢索弹动和止挡震动，直行版配重静止

**声音**　mine 是建议而非命令。放下配重只在实际操作时加入金属重音

**验收**　直行可通关。配重须在交筒前操作，桥落时间取场景配置，不强改为整三秒

`mine`　同名待听，未绑定　50 组第 2.650 秒起

> That west counterweight could buy you three seconds.<br>
> 西廊那块配重，能给你省三秒。

待核原件　`audio/rail_english/mine.wav`。先听写、比词、比声线，不能按文件名直接投用。

**工程参考**　`game/greyline/dawn/FieldDawn.tscn`　`game/greyline/dawn/SignalHouse.tscn`　`game/greyline/dawn/field_dawn.gd`　`assets/models/V2-MARINE/V2-MARINE.tscn`　`game/seven/helm/Head.tscn`　`game/induction/field_transmission.gd`

**可选旧稿**　`export/GRAVEFARE-20261222/Stills/09-Eastgate.jpg`　`export/GRAVEFARE-CG-01-02/models/helmet.png`

**中英文预演提示词 · 二选一**

> 《七号，归队》原创重甲科幻场景，16∶9 横屏。供独立预演的干净画面。不得用这条视频接管游戏操作。第五章 · 破晓，111 帧审片窗，事件内第 2.650 至 6.350 秒。保持主角七号的深青重甲、封闭头盔与青色横视窗。主观镜保持实际持枪侧，特写只露本镜需要的部位。起帧，主路通向东塔，旁边能看到西侧配重。七号扫一下旁路。直行版保持前进，绕行版踏上西廊、拉开配重后再回塔，两份实录分别归档。落帧，回到向塔的原轴，入口可辨，手里仍有通行筒。主路和旁路分开取景，补片 32 mm 同方向跟，禁止拼成同时走两条。冷蓝长廊映出配重铁面，暖色目标灯仍在塔上。采用旁路才补钢索弹动和止挡震动，直行版配重静止。用真实关节、受力与物体视差，避免拉伸、滑步、镜像和装备变形。画面无字幕、无 UI、无水印，不合成台词。

> Last Train Out, Eastgate Bridge. Original industrial science fiction, landscape 16:9. Independent motion previsualization, never replace gameplay or claim to be a play capture. Reference window 2.650–6.350 s on the local cue clock. Keep Seven’s original heavy teal armor, sealed helmet and cyan visor. Respect weapon handedness and crop to the intended body area. From Seven’s approach glance toward the west counterweight. Shoot one take continuing directly to the tower and a separate take releasing the weight before insertion. Keep the same tower axis when the paths converge. Animate the cable only in the optional take. Use articulated weight, stable contact and real parallax. No mirrored staging, morphing, baked captions, UI, logos, voice or music.

---

<a id="shot-E03"></a>

### E03 · 塔亮起来

**实机取材与独立预演**　获准之后　·　通讯窗口 `51`　0.000 → 2.250 秒　·　审片帧 [0, 68)　·　68 帧

**起因**　通行筒进入晨光塔。玩家实时控制，下一事件或结算可截断。

**进镜**　七号将手里唯一的黄铜筒对准接口

**表演**　先对齐止口再推入。手指在锁扣有反应后才离开。塔光从铜筒所在端传出，七号随即转向东侧拉杆

**出镜**　接收架有筒，七号手中已空，东侧守卫出现

**机位**　保留实机交互机位，独立补镜用 45 mm 向插槽短推再抬高

**光色**　接收台短暖光，天色保持冷蓝，不能全场白闪

**特效**　接点微光、塔灯、一处反光顺次出现，敌人按真实波次出场

**声音**　waking 让塔已启动和东侧敌情两句都清楚。机关声低于关键词

**验收**　凭证仍是吊桥纹圆筒，手不穿插槽。塔启动与东拉杆可用应为两个时刻

`waking`　同名待听，未绑定　51 组第 0.000 秒起

> Tower's live! They're all over the east lever!<br>
> 塔亮了！虫子围住了东边的拉杆！

待核原件　`audio/rail_english/waking.wav`。先听写、比词、比声线，不能按文件名直接投用。

**工程参考**　`game/greyline/dawn/FieldDawn.tscn`　`game/greyline/dawn/SignalHouse.tscn`　`game/greyline/archive/VoiceCylinder.tscn`　`game/greyline/dawn/field_dawn.gd`　`assets/models/V2-MARINE/V2-MARINE.tscn`　`game/seven/helm/Head.tscn`　`game/induction/field_transmission.gd`

**可选旧稿**　`export/GRAVEFARE-20261222/Stills/10-Pursuit.jpg`　`export/GRAVEFARE-20261222/Stills/09-Eastgate.jpg`　`export/GRAVEFARE-CG-01-02/models/helmet.png`

**中英文预演提示词 · 二选一**

> 《七号，归队》原创重甲科幻场景，16∶9 横屏。供独立预演的干净画面。不得用这条视频接管游戏操作。第五章 · 破晓，68 帧审片窗，事件内第 0.000 至 2.250 秒。保持主角七号的深青重甲、封闭头盔与青色横视窗。主观镜保持实际持枪侧，特写只露本镜需要的部位。起帧，七号将手里唯一的黄铜筒对准接口。先对齐止口再推入。手指在锁扣有反应后才离开。塔光从铜筒所在端传出，七号随即转向东侧拉杆。落帧，接收架有筒，七号手中已空，东侧守卫出现。保留实机交互机位，独立补镜用 45 mm 向插槽短推再抬高。接收台短暖光，天色保持冷蓝，不能全场白闪。接点微光、塔灯、一处反光顺次出现，敌人按真实波次出场。用真实关节、受力与物体视差，避免拉伸、滑步、镜像和装备变形。画面无字幕、无 UI、无水印，不合成台词。

> Last Train Out, Eastgate Bridge. Original industrial science fiction, landscape 16:9. Independent motion previsualization, never replace gameplay or claim to be a play capture. Reference window 0.000–2.250 s on the local cue clock. Keep Seven’s original heavy teal armor, sealed helmet and cyan visor. Respect weapon handedness and crop to the intended body area. Seat the single clearance cylinder in the tower socket. Square it before insertion and let the catch engage before Seven releases his fingers. Trace a short light cue into the tower, then reacquire the guarded east lever. No bridge movement yet. Use articulated weight, stable contact and real parallax. No mirrored staging, morphing, baked captions, UI, logos, voice or music.

---

<a id="shot-E04"></a>

### E04 · 他又想留下

**实机取材与独立预演**　获准之后　·　通讯窗口 `51`　2.250 → 4.800 秒　·　审片帧 [68, 144)　·　76 帧

**起因**　守卫包围拉杆。玩家实时控制，下一事件或结算可截断。

**进镜**　七号握回枪，重敌和小型虫群一前一后靠近

**表演**　重敌前摇逼七号后撤，七号以肩顶住后坐，枪口回摆扫出第二目标，每次命中后才给敌人躯干反馈

**出镜**　一侧的拉杆显出轮廓，尚未可用

**机位**　实机连续输出取材，不切掉换弹或转向。补片 28 mm 贴右肩不替准星选目标

**光色**　枪焰只提亮近侧手套，敌人剪影有天光分离

**特效**　前层枪焰、中层装甲碎粒、远层扑击互相错开，保持目标可读

**声音**　stand 复述断后意图。给枪声留攻击瞬态，压低长尾，避免吞掉 hold them

**验收**　按真实弹量和击杀结果剪辑，绝不凭音效多计算一次伤害

`stand`　待录，未绑定　51 组第 2.250 秒起

> Go when the bridge drops. I'll hold them.<br>
> 桥一落就走。我留下断后。

**工程参考**　`game/greyline/dawn/FieldDawn.tscn`　`game/induction/creatures/FieldElite.tscn`　`game/induction/creatures/FieldXeno.tscn`　`effects/field_hit/FieldHit.tscn`　`game/greyline/dawn/field_dawn.gd`　`assets/models/V2-MARINE/V2-MARINE.tscn`　`game/seven/helm/Head.tscn`　`game/induction/field_transmission.gd`

**可选旧稿**　`export/GRAVEFARE-20261222/Stills/10-Pursuit.jpg`　`export/GRAVEFARE-20261222/Stills/09-Eastgate.jpg`　`export/GRAVEFARE-CG-01-02/models/helmet.png`

**中英文预演提示词 · 二选一**

> 《七号，归队》原创重甲科幻场景，16∶9 横屏。供独立预演的干净画面。不得用这条视频接管游戏操作。第五章 · 破晓，76 帧审片窗，事件内第 2.250 至 4.800 秒。保持主角七号的深青重甲、封闭头盔与青色横视窗。主观镜保持实际持枪侧，特写只露本镜需要的部位。起帧，七号握回枪，重敌和小型虫群一前一后靠近。重敌前摇逼七号后撤，七号以肩顶住后坐，枪口回摆扫出第二目标，每次命中后才给敌人躯干反馈。落帧，一侧的拉杆显出轮廓，尚未可用。实机连续输出取材，不切掉换弹或转向。补片 28 mm 贴右肩不替准星选目标。枪焰只提亮近侧手套，敌人剪影有天光分离。前层枪焰、中层装甲碎粒、远层扑击互相错开，保持目标可读。用真实关节、受力与物体视差，避免拉伸、滑步、镜像和装备变形。画面无字幕、无 UI、无水印，不合成台词。

> Last Train Out, Eastgate Bridge. Original industrial science fiction, landscape 16:9. Independent motion previsualization, never replace gameplay or claim to be a play capture. Reference window 2.250–4.800 s on the local cue clock. Keep Seven’s original heavy teal armor, sealed helmet and cyan visor. Respect weapon handedness and crop to the intended body area. Keep a continuous firing line as the heavy guard winds up. Seven gives ground, braces the stock and transfers aim to a second silhouette. Each recoil precedes its visible impact. Through a short gap let the guarded lever reappear against pale dawn. Use articulated weight, stable contact and real parallax. No mirrored staging, morphing, baked captions, UI, logos, voice or music.

---

<a id="shot-E05"></a>

### E05 · 你又不是我的长官

**实机取材与独立预演**　获准之后　·　通讯窗口 `51`　4.800 → 7.350 秒　·　审片帧 [144, 221)　·　77 帧

**起因**　娜特第一次拒绝他的命令。玩家实时控制，下一事件或结算可截断。

**进镜**　火力间隙中车尾仍在原处

**表演**　七号在换握间隙朝车尾偏头，动作一顿又转回最后一名威胁。车没有开走

**出镜**　斜后方的暖光仍在，枪口重回警戒

**机位**　主观随作战方向，仅用短暂侧望。补片 50 mm 近肩，不插驾驶舱

**光色**　车门暖线衬出留守意图，前方冷色保持清晰

**特效**　扬尘低于肩线，暂停大面积折射，远端看得见停住的列车

**声音**　refuse 的尾词交给娜特，保证回复有自己的气口

**验收**　七号的反应是短暂迟疑，画面不能强迫停火，也不能误画列车先起步

`refuse`　待录，未绑定　51 组第 4.800 秒起

> Seven, you're not my commanding officer.<br>
> 七号，你又不是我的长官。

**工程参考**　`game/greyline/dawn/FieldDawn.tscn`　`game/greyline/dawn/SeatRail.tscn`　`game/induction/creatures/FieldElite.tscn`　`game/greyline/dawn/field_dawn.gd`　`assets/models/V2-MARINE/V2-MARINE.tscn`　`game/seven/helm/Head.tscn`　`game/induction/field_transmission.gd`

**可选旧稿**　`export/GRAVEFARE-CG-01-02/ref/rear.jpg`　`export/GRAVEFARE-20261222/Stills/09-Eastgate.jpg`　`export/GRAVEFARE-CG-01-02/models/helmet.png`

**中英文预演提示词 · 二选一**

> 《七号，归队》原创重甲科幻场景，16∶9 横屏。供独立预演的干净画面。不得用这条视频接管游戏操作。第五章 · 破晓，77 帧审片窗，事件内第 4.800 至 7.350 秒。保持主角七号的深青重甲、封闭头盔与青色横视窗。主观镜保持实际持枪侧，特写只露本镜需要的部位。起帧，火力间隙中车尾仍在原处。七号在换握间隙朝车尾偏头，动作一顿又转回最后一名威胁。车没有开走。落帧，斜后方的暖光仍在，枪口重回警戒。主观随作战方向，仅用短暂侧望。补片 50 mm 近肩，不插驾驶舱。车门暖线衬出留守意图，前方冷色保持清晰。扬尘低于肩线，暂停大面积折射，远端看得见停住的列车。用真实关节、受力与物体视差，避免拉伸、滑步、镜像和装备变形。画面无字幕、无 UI、无水印，不合成台词。

> Last Train Out, Eastgate Bridge. Original industrial science fiction, landscape 16:9. Independent motion previsualization, never replace gameplay or claim to be a play capture. Reference window 4.800–7.350 s on the local cue clock. Keep Seven’s original heavy teal armor, sealed helmet and cyan visor. Respect weapon handedness and crop to the intended body area. While regripping the weapon, Seven steals a brief look at a stationary warm-lit coach. Hold the surprise in the shoulder, then face the remaining threat. Keep the train absolutely still and preserve a clear line of fire across the cool foreground. Use articulated weight, stable contact and real parallax. No mirrored staging, morphing, baked captions, UI, logos, voice or music.

---

<a id="shot-E06"></a>

### E06 · 东侧可以落桥

**实机取材与独立预演**　获准之后　·　通讯窗口 `field.drop_span`　0.000 → 2.800 秒　·　审片帧 [0, 84)　·　84 帧

**起因**　守卫清空才启用东拉杆。仅目标仍有效且通信空闲时出现，可被下一事件截断。

**进镜**　最后的守卫已被清除，东拉杆露出操作面

**表演**　接近手柄，手套习惯性先扫一次近处，再给手柄让出空间。等真实操作决定何时落下

**出镜**　把手处于可操作位置，桥尚未开始动

**机位**　保留实际接近方位，补拍 40 mm 斜侧拍杆柄磨痕

**光色**　手柄高光一条，背景保留灰蓝晨色

**特效**　尘粒在手柄边沉降，不画已落桥的投影

**声音**　只在 field.drop_span 实际触发时保留，及时操作可能整句不播

**验收**　检查场内守卫与待刷队列均清空才可操作，远处剩敌不可用剪辑抹掉

`field.drop_span`　待录，未绑定　field.drop_span 组第 0.000 秒起

> DEAN   East lever's clear. Drop the bridge!<br>
> 迪恩   东边的拉杆能用了。放桥！

**工程参考**　`game/greyline/dawn/FieldDawn.tscn`　`game/greyline/dawn/DepartureClock.tscn`　`game/d54/common/LeverSwitch.tscn`　`game/greyline/dawn/SeatRail.tscn`　`game/greyline/dawn/field_dawn.gd`　`assets/models/V2-MARINE/V2-MARINE.tscn`　`game/seven/helm/Head.tscn`　`game/induction/field_transmission.gd`

**可选旧稿**　`export/GRAVEFARE-20261222/Stills/09-Eastgate.jpg`　`export/GRAVEFARE-CG-01-02/models/helmet.png`

**中英文预演提示词 · 二选一**

> 《七号，归队》原创重甲科幻场景，16∶9 横屏。供独立预演的干净画面。不得用这条视频接管游戏操作。第五章 · 破晓，84 帧审片窗，事件内第 0.000 至 2.800 秒。保持主角七号的深青重甲、封闭头盔与青色横视窗。主观镜保持实际持枪侧，特写只露本镜需要的部位。起帧，最后的守卫已被清除，东拉杆露出操作面。接近手柄，手套习惯性先扫一次近处，再给手柄让出空间。等真实操作决定何时落下。落帧，把手处于可操作位置，桥尚未开始动。保留实际接近方位，补拍 40 mm 斜侧拍杆柄磨痕。手柄高光一条，背景保留灰蓝晨色。尘粒在手柄边沉降，不画已落桥的投影。用真实关节、受力与物体视差，避免拉伸、滑步、镜像和装备变形。画面无字幕、无 UI、无水印，不合成台词。

> Last Train Out, Eastgate Bridge. Original industrial science fiction, landscape 16:9. Independent motion previsualization, never replace gameplay or claim to be a play capture. Reference window 0.000–2.800 s on the local cue clock. Keep Seven’s original heavy teal armor, sealed helmet and cyan visor. Respect weapon handedness and crop to the intended body area. When guards and queued reinforcements are truly clear, approach the east handle. Keep a worn strip of metal in sharp focus, a final readiness check in the wrist and the raised bridge behind it. Hold until the real lever action. Use articulated weight, stable contact and real parallax. No mirrored staging, morphing, baked captions, UI, logos, voice or music.

---

<a id="shot-E07"></a>

### E07 · 七号，左边

**实机取材与独立预演**　获准之后　·　通讯窗口 `52`　0.000 → 1.950 秒　·　审片帧 [0, 59)　·　59 帧

**起因**　东拉杆已压下，报位回扣序章。通过东拉杆开启判定后。

**进镜**　拉杆抵住止挡，桥开始下降，车尾与塔有真实视线

**表演**　迪恩报左边时，七号先带枪口转，发现车门开着后把枪口压低。让玩家自行转头，门始终在真实空间一侧

**出镜**　能看到回程通道，桥仍在运动

**机位**　实机用玩家眼高，保留原朝向。补拍与 P01 使用同一条转头弧，收尾以门为焦点

**光色**　左侧车门在冷色桥面上投出一条暖光，亮度克制

**特效**　桥链受力，栏边积水抖出几滴，门框不可被火星盖住

**声音**　left 前半回扣 contact，后半句 Door’s open 要清楚。此句未绑定声轨，需补录

**验收**　核实拉杆实际朝向下的左边，绝不镜像。第一反应像开枪，最终看到是车门

`left`　待录，未绑定　52 组第 0.000 秒起

> Seven! On your left! Door's open!<br>
> 七号！左边！门开着！

**工程参考**　`game/greyline/dawn/FieldDawn.tscn`　`game/d54/common/LeverSwitch.tscn`　`game/greyline/dawn/DepartureClock.tscn`　`game/greyline/dawn/SeatRail.tscn`　`game/greyline/dawn/field_dawn.gd`　`assets/models/V2-MARINE/V2-MARINE.tscn`　`game/seven/helm/Head.tscn`　`game/induction/field_transmission.gd`

**可选旧稿**　`export/GRAVEFARE-20261222/Stills/09-Eastgate.jpg`　`export/GRAVEFARE-CG-01-02/models/helmet.png`

**中英文预演提示词 · 二选一**

> 《七号，归队》原创重甲科幻场景，16∶9 横屏。供独立预演的干净画面。不得用这条视频接管游戏操作。第五章 · 破晓，59 帧审片窗，事件内第 0.000 至 1.950 秒。保持主角七号的深青重甲、封闭头盔与青色横视窗。主观镜保持实际持枪侧，特写只露本镜需要的部位。起帧，拉杆抵住止挡，桥开始下降，车尾与塔有真实视线。迪恩报左边时，七号先带枪口转，发现车门开着后把枪口压低。让玩家自行转头，门始终在真实空间一侧。落帧，能看到回程通道，桥仍在运动。实机用玩家眼高，保留原朝向。补拍与 P01 使用同一条转头弧，收尾以门为焦点。左侧车门在冷色桥面上投出一条暖光，亮度克制。桥链受力，栏边积水抖出几滴，门框不可被火星盖住。用真实关节、受力与物体视差，避免拉伸、滑步、镜像和装备变形。画面无字幕、无 UI、无水印，不合成台词。

> Last Train Out, Eastgate Bridge. Original industrial science fiction, landscape 16:9. Independent motion previsualization, never replace gameplay or claim to be a play capture. Reference window 0.000–1.950 s on the local cue clock. Keep Seven’s original heavy teal armor, sealed helmet and cyan visor. Respect weapon handedness and crop to the intended body area. At the lever stop let the bridge start down. Repeat Seven’s opening defensive turn toward the left, then lower the muzzle as he recognizes an open coach door. Hold the warm doorway against cold steel and keep the bridge moving. Preserve actual world orientation. Use articulated weight, stable contact and real parallax. No mirrored staging, morphing, baked captions, UI, logos, voice or music.

---

<a id="shot-E08"></a>

### E08 · 等我一下

**实机取材与独立预演**　获准之后　·　通讯窗口 `52`　1.950 → 4.050 秒　·　审片帧 [59, 122)　·　63 帧

**起因**　七号终于要求等他。玩家实时控制，下一事件或结算可截断。

**进镜**　仍在朝向车门的转身中，枪口刚压低

**表演**　七号从守点姿态过渡到前倾，借前脚发力准备冲回去。桥仍需时间，保留交火能力与真实等待

**出镜**　枪口随呼吸让出路面，桥按实机进度下降

**机位**　只跟随玩家输入，补片 28 mm 从肩后靠近，绝不替玩家跑完

**光色**　暖色光从门框跨入冷灰的行进线

**特效**　近处蒸汽被脚步打散，桥缝亮度变化遵循桥体角度

**声音**　return 的短句要带第一次想被等待的停顿，不能用胜利旋律压过

**验收**　台词结束时未必可以踏上桥。核准普通 7.8 秒、使用配重 4.6 秒两种下降时间

`return`　待录，未绑定　52 组第 1.950 秒起

> Wait for me.<br>
> ……等我一下。

**工程参考**　`game/greyline/dawn/FieldDawn.tscn`　`game/greyline/dawn/DepartureRoad.tscn`　`game/greyline/dawn/SeatRail.tscn`　`game/greyline/dawn/field_dawn.gd`　`assets/models/V2-MARINE/V2-MARINE.tscn`　`game/seven/helm/Head.tscn`　`game/induction/field_transmission.gd`

**可选旧稿**　`export/GRAVEFARE-20261222/Stills/11-Crossing.jpg`　`export/GRAVEFARE-20261222/Stills/09-Eastgate.jpg`　`export/GRAVEFARE-CG-01-02/models/helmet.png`

**中英文预演提示词 · 二选一**

> 《七号，归队》原创重甲科幻场景，16∶9 横屏。供独立预演的干净画面。不得用这条视频接管游戏操作。第五章 · 破晓，63 帧审片窗，事件内第 1.950 至 4.050 秒。保持主角七号的深青重甲、封闭头盔与青色横视窗。主观镜保持实际持枪侧，特写只露本镜需要的部位。起帧，仍在朝向车门的转身中，枪口刚压低。七号从守点姿态过渡到前倾，借前脚发力准备冲回去。桥仍需时间，保留交火能力与真实等待。落帧，枪口随呼吸让出路面，桥按实机进度下降。只跟随玩家输入，补片 28 mm 从肩后靠近，绝不替玩家跑完。暖色光从门框跨入冷灰的行进线。近处蒸汽被脚步打散，桥缝亮度变化遵循桥体角度。用真实关节、受力与物体视差，避免拉伸、滑步、镜像和装备变形。画面无字幕、无 UI、无水印，不合成台词。

> Last Train Out, Eastgate Bridge. Original industrial science fiction, landscape 16:9. Independent motion previsualization, never replace gameplay or claim to be a play capture. Reference window 1.950–4.050 s on the local cue clock. Keep Seven’s original heavy teal armor, sealed helmet and cyan visor. Respect weapon handedness and crop to the intended body area. As the open doorway comes into view, release the rigid defensive stance. Seven leans forward to run but the bridge still has to settle. Let the weapon lower slightly without losing readiness. Preserve the real wait and leave the crossing to player input. Use articulated weight, stable contact and real parallax. No mirrored staging, morphing, baked captions, UI, logos, voice or music.

---

<a id="shot-E09"></a>

### E09 · 带着没打完的仗离开

**实机取材与独立预演**　获准之后　·　补拍预算 `cross`　0.000 → 3.200 秒　·　审片帧 [0, 96)　·　96 帧

**起因**　桥落稳后由玩家奔向车尾。桥已完全落稳，玩家自主奔跑。

**进镜**　桥叶与路面齐平，追兵还在身后

**表演**　七号踏上支撑面，肩甲有延迟，向车尾冲。保留身侧至少一处活威胁作为取材目标，不用清怪画面冒充撤离条件

**出镜**　跨越车尾门槛前最后一步，镜头没有自动变黑

**机位**　主观连续跑动，预演用 24 mm 低跟，结束在实际登车前

**光色**　桥面偏冷，门内暖光逐渐进入盔甲下沿

**特效**　重脚步带动积水，追兵尘尾留另一侧。枪火不能遮住可踏区

**声音**　轮轨由远到近，后方零星枪声保持距离，未登车前不要响起双敲

**验收**　只在桥落稳后录跑桥，取景窗不等于必须用时。没有完全清场也可成功

**工程参考**　`game/greyline/dawn/FieldDawn.tscn`　`game/greyline/dawn/Afterdeck.tscn`　`game/greyline/dawn/DepartureRoad.tscn`　`game/induction/creatures/FieldBloater.tscn`　`game/greyline/dawn/field_dawn.gd`　`assets/models/V2-MARINE/V2-MARINE.tscn`　`game/seven/helm/Head.tscn`　`game/induction/field_transmission.gd`

**可选旧稿**　`export/GRAVEFARE-20261222/Stills/11-Crossing.jpg`　`export/GRAVEFARE-20261222/Stills/09-Eastgate.jpg`　`export/GRAVEFARE-CG-01-02/models/helmet.png`

**中英文预演提示词 · 二选一**

> 《七号，归队》原创重甲科幻场景，16∶9 横屏。供独立预演的干净画面。不得用这条视频接管游戏操作。第五章 · 破晓，取材建议 3.200 秒。保持主角七号的深青重甲、封闭头盔与青色横视窗。主观镜保持实际持枪侧，特写只露本镜需要的部位。起帧，桥叶与路面齐平，追兵还在身后。七号踏上支撑面，肩甲有延迟，向车尾冲。保留身侧至少一处活威胁作为取材目标，不用清怪画面冒充撤离条件。落帧，跨越车尾门槛前最后一步，镜头没有自动变黑。主观连续跑动，预演用 24 mm 低跟，结束在实际登车前。桥面偏冷，门内暖光逐渐进入盔甲下沿。重脚步带动积水，追兵尘尾留另一侧。枪火不能遮住可踏区。用真实关节、受力与物体视差，避免拉伸、滑步、镜像和装备变形。画面无字幕、无 UI、无水印，不合成台词。

> Last Train Out, Eastgate Bridge. Original industrial science fiction, landscape 16:9. Independent motion previsualization, never replace gameplay or claim to be a play capture. Reference window 0.000–3.200 s on the local cue clock. Keep Seven’s original heavy teal armor, sealed helmet and cyan visor. Respect weapon handedness and crop to the intended body area. Run as Seven across the seated bridge with one visible pursuit threat when available. Show weight in each planted boot and the pack’s slight delay. Warm light climbs the underside of the helmet. End just before stepping onto the rear platform, with vision fully open. Use articulated weight, stable contact and real parallax. No mirrored staging, morphing, baked captions, UI, logos, voice or music.

---

<a id="shot-E10"></a>

### E10 · 站住才算登车

**实机取材与独立预演**　获准之后　·　通讯窗口 `field.aboard`　0.000 → 1.800 秒　·　审片帧 [0, 54)　·　54 帧

**起因**　踏入末节车厢甲板。首次进入车尾范围。

**进镜**　一脚在车尾，另一脚跨进甲板范围

**表演**　七号把重心完全移入车尾，手套短扶栏杆后稳住。控制权保持，未站稳时不提前发车

**出镜**　七号在车尾持续站立，四周还有敌影

**机位**　不摇臂升空。补拍 35 mm 近门边，保持接触脚可见

**光色**　车门暖边光包住肩甲，外部仍偏冷

**特效**　扶杆水痕被手套擦出，车体在未出发前不滑动

**声音**　field.aboard 只有首次上车通报，不能当成已完成发车

**验收**　当前连续有效登车要求 2.35 秒，1.8 秒台词不能缩短判定，处刑锁定时间不充数

`field.aboard`　待录，未绑定　field.aboard 组第 0.000 秒起

> SEVEN   I'm aboard.<br>
> 七号　我在车上。

**工程参考**　`game/greyline/dawn/FieldDawn.tscn`　`game/greyline/dawn/Afterdeck.tscn`　`game/greyline/dawn/SeatRail.tscn`　`game/seven/harness/HandRig.tscn`　`game/greyline/dawn/field_dawn.gd`　`assets/models/V2-MARINE/V2-MARINE.tscn`　`game/seven/helm/Head.tscn`　`game/induction/field_transmission.gd`

**可选旧稿**　`export/GRAVEFARE-20261222/Stills/09-Eastgate.jpg`　`export/GRAVEFARE-CG-01-02/models/helmet.png`

**中英文预演提示词 · 二选一**

> 《七号，归队》原创重甲科幻场景，16∶9 横屏。供独立预演的干净画面。不得用这条视频接管游戏操作。第五章 · 破晓，54 帧审片窗，事件内第 0.000 至 1.800 秒。保持主角七号的深青重甲、封闭头盔与青色横视窗。主观镜保持实际持枪侧，特写只露本镜需要的部位。起帧，一脚在车尾，另一脚跨进甲板范围。七号把重心完全移入车尾，手套短扶栏杆后稳住。控制权保持，未站稳时不提前发车。落帧，七号在车尾持续站立，四周还有敌影。不摇臂升空。补拍 35 mm 近门边，保持接触脚可见。车门暖边光包住肩甲，外部仍偏冷。扶杆水痕被手套擦出，车体在未出发前不滑动。用真实关节、受力与物体视差，避免拉伸、滑步、镜像和装备变形。画面无字幕、无 UI、无水印，不合成台词。

> Last Train Out, Eastgate Bridge. Original industrial science fiction, landscape 16:9. Independent motion previsualization, never replace gameplay or claim to be a play capture. Reference window 0.000–1.800 s on the local cue clock. Keep Seven’s original heavy teal armor, sealed helmet and cyan visor. Respect weapon handedness and crop to the intended body area. Plant both feet on the rear platform. Seven catches the rail briefly and stabilizes while the train remains still. Keep the contact foot visible in a low doorway angle. The short aboard message ends before the full boarding hold can be complete. Use articulated weight, stable contact and real parallax. No mirrored staging, morphing, baked captions, UI, logos, voice or music.

---

<a id="shot-E11"></a>

### E11 · 还是那两下

**实机取材与独立预演**　获准之后　·　通讯窗口 `field.taps`　0.000 → 1.900 秒　·　审片帧 [0, 57)　·　57 帧

**起因**　发车时第二次回应。真实登车保持完成，发车时只响一次双敲。

**进镜**　真实登车判定完成，车体开始移动

**表演**　七号用同一只手轻触车尾金属两次，第二下之后手掌贴稳。让车身加速带来一点向后惯性

**出镜**　手臂稳住，轨面相对后移，七号仍在车上

**机位**　只在实机可见范围取材。独立补演 65 mm 看指节，保留后方移动的轨道

**光色**　金属扶手反光从冷转暖，车灯不用闪烁

**特效**　每次接触有极少水点，轨枕视差建立移动，不加第三道光脉冲

**声音**　Rail/Knock 绑定 reply.wav，自 2.50 秒处播放。10 毫秒波形窗实测本段 0.08、1.09 秒两峰。末尾 100 毫秒静音可随 1.90 秒提示结束

**验收**　field.taps 是效果，绝不申请人声。出发一次共两击，先验发车再响

**同步点**　0.080 s / f2 第一击，10 毫秒波形窗　·　1.090 s / f33 第二击，10 毫秒波形窗

`field.taps`　拟音，禁止朗读

> SEVEN   [Two taps]<br>
> 七号　咚。咚。

绑定　`audio/field_takes/reply.wav`

**工程参考**　`game/greyline/dawn/FieldDawn.tscn`　`game/greyline/dawn/SeatRail.tscn`　`audio/field_takes/reply.wav`　`game/seven/harness/HandRig.tscn`　`game/greyline/dawn/field_dawn.gd`　`assets/models/V2-MARINE/V2-MARINE.tscn`　`game/seven/helm/Head.tscn`　`game/induction/field_transmission.gd`

**可选旧稿**　`export/GRAVEFARE-20261222/Stills/09-Eastgate.jpg`　`export/GRAVEFARE-CG-01-02/models/helmet.png`

**中英文预演提示词 · 二选一**

> 《七号，归队》原创重甲科幻场景，16∶9 横屏。供独立预演的干净画面。不得用这条视频接管游戏操作。第五章 · 破晓，57 帧审片窗，事件内第 0.000 至 1.900 秒。保持主角七号的深青重甲、封闭头盔与青色横视窗。主观镜保持实际持枪侧，特写只露本镜需要的部位。起帧，真实登车判定完成，车体开始移动。七号用同一只手轻触车尾金属两次，第二下之后手掌贴稳。让车身加速带来一点向后惯性。落帧，手臂稳住，轨面相对后移，七号仍在车上。只在实机可见范围取材。独立补演 65 mm 看指节，保留后方移动的轨道。金属扶手反光从冷转暖，车灯不用闪烁。每次接触有极少水点，轨枕视差建立移动，不加第三道光脉冲。用真实关节、受力与物体视差，避免拉伸、滑步、镜像和装备变形。画面无字幕、无 UI、无水印，不合成台词。

> Last Train Out, Eastgate Bridge. Original industrial science fiction, landscape 16:9. Independent motion previsualization, never replace gameplay or claim to be a play capture. Reference window 0.000–1.900 s on the local cue clock. Keep Seven’s original heavy teal armor, sealed helmet and cyan visor. Respect weapon handedness and crop to the intended body area. Only after the real boarding hold, feel the train start beneath Seven. For an optional hand insert touch the same metal rail twice, near 0.08 and 1.09 seconds, then flatten the palm. Let track ties begin moving behind the hand. Exactly two contacts and no further pulse. Use articulated weight, stable contact and real parallax. No mirrored staging, morphing, baked captions, UI, logos, voice or music.

---

<a id="shot-E12"></a>

### E12 · 他上来了

**实机取材与独立预演**　获准之后　·　通讯窗口 `field.reached`　0.000 → 2.000 秒　·　审片帧 [0, 60)　·　60 帧

**起因**　车程到 20% 后艾莉确认。发车后行程首次达到 20%。

**进镜**　车尾已经离开出发点，七号站在甲板上

**表演**　车厢里的孩子看到他，七号手从扶栏放松一点。保持关节顺着车体轻晃，远处桥台缓慢移出

**出镜**　七号站稳，门框仍能看见末端景物移动

**机位**　跟车实机取材。独立补拍 50 mm 靠后窗看七号，避免跨过车轴

**光色**　窗内暖色更强一些，水面高光拉长

**特效**　车门边垂带滞后，玻璃与外墙出现不同层次视差

**声音**　field.reached 只让艾莉说他已经上来了。车程推进可能提前切下一句

**验收**　车程比例以实际触发为准。七号仍在甲板，不能在此处剪成已经坐下

`field.reached`　待录，未绑定　field.reached 组第 0.000 秒起

> ELLIE   He’s on!<br>
> 艾莉　他上来了！

**工程参考**　`game/greyline/dawn/FieldDawn.tscn`　`game/greyline/dawn/SeatRail.tscn`　`game/greyline/coach/LastSeat.tscn`　`game/greyline/dawn/field_dawn.gd`　`assets/models/V2-MARINE/V2-MARINE.tscn`　`game/seven/helm/Head.tscn`　`game/induction/field_transmission.gd`

**可选旧稿**　`export/GRAVEFARE-20261222/Stills/09-Eastgate.jpg`　`export/GRAVEFARE-CG-01-02/models/helmet.png`

**中英文预演提示词 · 二选一**

> 《七号，归队》原创重甲科幻场景，16∶9 横屏。供独立预演的干净画面。不得用这条视频接管游戏操作。第五章 · 破晓，60 帧审片窗，事件内第 0.000 至 2.000 秒。保持主角七号的深青重甲、封闭头盔与青色横视窗。主观镜保持实际持枪侧，特写只露本镜需要的部位。起帧，车尾已经离开出发点，七号站在甲板上。车厢里的孩子看到他，七号手从扶栏放松一点。保持关节顺着车体轻晃，远处桥台缓慢移出。落帧，七号站稳，门框仍能看见末端景物移动。跟车实机取材。独立补拍 50 mm 靠后窗看七号，避免跨过车轴。窗内暖色更强一些，水面高光拉长。车门边垂带滞后，玻璃与外墙出现不同层次视差。用真实关节、受力与物体视差，避免拉伸、滑步、镜像和装备变形。画面无字幕、无 UI、无水印，不合成台词。

> Last Train Out, Eastgate Bridge. Original industrial science fiction, landscape 16:9. Independent motion previsualization, never replace gameplay or claim to be a play capture. Reference window 0.000–2.000 s on the local cue clock. Keep Seven’s original heavy teal armor, sealed helmet and cyan visor. Respect weapon handedness and crop to the intended body area. As the rear deck moves clear, let Seven relax his grip by one finger. In the optional window angle maintain his balance against carriage sway. Shift the bridge pier slowly behind him while a hanging strap lags. He is still standing on the platform. Use articulated weight, stable contact and real parallax. No mirrored staging, morphing, baked captions, UI, logos, voice or music.

---

<a id="shot-E13"></a>

### E13 · 左边安全了

**实机取材与独立预演**　获准之后　·　通讯窗口 `field.safe`　0.000 → 3.600 秒　·　审片帧 [0, 108)　·　108 帧

**起因**　车程到 58% 后迪恩确认安全。发车后行程首次达到 58%。

**进镜**　七号仍正对站外，远处追兵缩小

**表演**　偏向左侧最后确认，枪口慢慢降低。只有当真实骑乘进度到末端才允许门楣阴影遮住视野

**出镜**　带着车体余震进入终章，不能在玩家还需追车时遮黑

**机位**　全程保持真实骑乘视角，门槛遮挡从行程约 95.4% 才开始

**光色**　外部冷光被门楣压低，车厢暖色接过曝光

**特效**　远景人物缩小，桥体有稳定视差，最后接物理门框暗形

**声音**　field.safe 给迪恩收束「左边」，切入终章前保留底噪，不得把没播完的提示当完整录音

**验收**　跌下车或列车停住时不能提前变黑，完整实录和短途截断分开标注

`field.safe`　待录，未绑定　field.safe 组第 0.000 秒起

> DEAN   Seven. Left side’s clear.<br>
> 迪恩　七号，左边安全了。

**工程参考**　`game/greyline/dawn/FieldDawn.tscn`　`game/greyline/dawn/SeatRail.tscn`　`game/greyline/coach/LastSeat.tscn`　`game/greyline/dawn/field_dawn.gd`　`assets/models/V2-MARINE/V2-MARINE.tscn`　`game/seven/helm/Head.tscn`　`game/induction/field_transmission.gd`

**可选旧稿**　`export/GRAVEFARE-20261222/Stills/11-Crossing.jpg`　`export/GRAVEFARE-20261222/Stills/09-Eastgate.jpg`　`export/GRAVEFARE-CG-01-02/models/helmet.png`

**中英文预演提示词 · 二选一**

> 《七号，归队》原创重甲科幻场景，16∶9 横屏。供独立预演的干净画面。不得用这条视频接管游戏操作。第五章 · 破晓，108 帧审片窗，事件内第 0.000 至 3.600 秒。保持主角七号的深青重甲、封闭头盔与青色横视窗。主观镜保持实际持枪侧，特写只露本镜需要的部位。起帧，七号仍正对站外，远处追兵缩小。偏向左侧最后确认，枪口慢慢降低。只有当真实骑乘进度到末端才允许门楣阴影遮住视野。落帧，带着车体余震进入终章，不能在玩家还需追车时遮黑。全程保持真实骑乘视角，门槛遮挡从行程约 95.4% 才开始。外部冷光被门楣压低，车厢暖色接过曝光。远景人物缩小，桥体有稳定视差，最后接物理门框暗形。用真实关节、受力与物体视差，避免拉伸、滑步、镜像和装备变形。画面无字幕、无 UI、无水印，不合成台词。

> Last Train Out, Eastgate Bridge. Original industrial science fiction, landscape 16:9. Independent motion previsualization, never replace gameplay or claim to be a play capture. Reference window 0.000–3.600 s on the local cue clock. Keep Seven’s original heavy teal armor, sealed helmet and cyan visor. Respect weapon handedness and crop to the intended body area. Take a final look left and lower Seven’s muzzle while the bridge falls away. Keep the ride entirely visible until a real overhead shadow reaches the viewpoint near the end of travel. Carry the carriage vibration into the next scene. Never obscure a live recovery. Use articulated weight, stable contact and real parallax. No mirrored staging, morphing, baked captions, UI, logos, voice or music.

---

<a id="part-R"></a>

## 终章 · 第四十八名乘客 · Passenger Forty-Eight

给七号留出自己答到的空白，把最后一次转头交给窗外的光。

场景　`game/greyline/coach/LastSeat.tscn`　·　触发依据　`game/induction/acting.gd`

| 卡号 | 取材内容 | 事件或取材窗 | 时长 | 用途 |
|---|---|---|---:|---|
| [R01](#shot-R01) | 座椅承重 | 53 | 1.700 s | 连续演出分拍 |
| [R02](#shot-R02) | 手停一下 | 53 | 1.700 s | 连续演出分拍 |
| [R03](#shot-R03) | 数到四十七 | 53 | 3.600 s | 连续演出分拍 |
| [R04](#shot-R04) | 到 | 53 | 4.300 s | 连续演出分拍 |
| [R05](#shot-R05) | 让光找到他 | 53 | 3.100 s | 连续演出分拍 |
| [R06](#shot-R06) | 第四十八名乘客 | 53 | 2.300 s | 连续演出分拍 |

<a id="shot-R01"></a>

### R01 · 座椅承重

**连续演出分拍**　获准之后　·　连续演出 `53`　0.000 → 1.700 秒　·　审片帧 [0, 51)　·　51 帧

**起因**　车尾阴影后，终章镜头接管。连续轨道分拍，按原时轴采样，完成或跳过时由终章逻辑结算。

**进镜**　门楣暗面接车内低照度，七号已在窗边准备坐下

**表演**　0 至 0.52 秒从遮挡中显出。先让膝与髋屈曲，再由坐垫承担重量。鞋底贴地，背负装置受惯性后落

**出镜**　椅面受力，盔顶和肩甲随座椅第一次回弹，身体不再下坠

**机位**　同一条连续镜头。约 38° 视场，随角色下降约 22 厘米，保持手在字幕区上方

**光色**　低暖灯衬深青甲，窗外仍偏冷，日光未铺满

**特效**　皮革压沉、挂环与车厢轻摆、窗外轨道远近视差分层

**声音**　lastcall 的雷讲两根撑杆。椅簧低响在落座之后，远处车轮已在滚

**验收**　承重前不先弹，坐下后脚不悬空。若无撑杆模型，不把补拍特写当作原场景

**同步点**　0.000 s / f0 终章开始　·　0.520 s / f16 淡入完成

`lastcall`　同名待听，未绑定　53 组第 0.000 秒起　·　跨到下拍

> Sit down, Jack. I put two braces under it.<br>
> 坐吧，杰克。给你加了两根撑杆。

待核原件　`audio/rail_english/lastcall.wav`。先听写、比词、比声线，不能按文件名直接投用。

**工程参考**　`game/greyline/coach/LastSeat.tscn`　`game/induction/acting.gd`　`game/greyline/coach/seat_actor.gd`　`game/greyline/coach/Bench.res`　`assets/models/V2-MARINE/V2-MARINE.tscn`　`game/seven/helm/Head.tscn`　`game/induction/orders.gd`　`game/induction/FieldCloseup.tscn`　`game/seven/harness/HandAct.tscn`

**可选旧稿**　`export/GRAVEFARE-20261222/Stills/12-Roll-Call.jpg`　`export/GRAVEFARE-CG-01-02/models/helmet.png`　`export/GRAVEFARE-CG-01-02/models/profile.png`

**中英文预演提示词 · 二选一**

> 《七号，归队》原创重甲科幻场景，16∶9 横屏。连续镜头的动作参考，按原机位连续采样，禁止在分拍边界硬切。终章 · 第四十八名乘客，51 帧审片窗，事件内第 0.000 至 1.700 秒。锁定七号的封闭深青头盔、青色横视窗、菱形额饰和双排气背负装置，头盔始终不摘。起帧，门楣暗面接车内低照度，七号已在窗边准备坐下。0 至 0.52 秒从遮挡中显出。先让膝与髋屈曲，再由坐垫承担重量。鞋底贴地，背负装置受惯性后落。落帧，椅面受力，盔顶和肩甲随座椅第一次回弹，身体不再下坠。同一条连续镜头。约 38° 视场，随角色下降约 22 厘米，保持手在字幕区上方。低暖灯衬深青甲，窗外仍偏冷，日光未铺满。皮革压沉、挂环与车厢轻摆、窗外轨道远近视差分层。用真实关节、受力与物体视差，避免拉伸、滑步、镜像和装备变形。画面无字幕、无 UI、无水印，不合成台词。

> Last Train Out, Passenger Forty-Eight. Original industrial science fiction, landscape 16:9. For motion reference within a continuous take, maintain camera and pose continuity across beat boundaries. Reference window 0.000–1.700 s on the local cue clock. Match Seven’s sealed deep teal helmet, cyan visor strip, diamond brow fitting and twin pack outlets exactly. Keep helmet on. Continue from doorway darkness into the moving coach. Seven lowers through knees and hips onto the reinforced window bench. Follow down roughly 22 cm in one 38-degree view. Let the cushion take the weight, the pack lag and the boots stay planted. No hard cut. Use articulated weight, stable contact and real parallax. No mirrored staging, morphing, baked captions, UI, logos, voice or music.

---

<a id="shot-R02"></a>

### R02 · 手停一下

**连续演出分拍**　获准之后　·　连续演出 `53`　1.700 → 3.400 秒　·　审片帧 [51, 102)　·　51 帧

**起因**　同一镜头，短促致意。连续轨道分拍，按原时轴采样，完成或跳过时由终章逻辑结算。

**进镜**　落座余震刚停，手套仍抬在胸口附近

**表演**　七号收回致意的手，先放松手腕，再让短指依次回落。另一只手仍托着平面车票，胸口轻抬

**出镜**　背部抵住椅背，手势停稳，票角没有穿过腿甲

**机位**　接 R01 连续机位，视线不降到膝下，留右下道具区

**光色**　暖光轻拂面罩铜边，保持近侧阴影，视窗青线不过曝

**特效**　车轮震动传到吊环，手的收势与吊环不同频。票面后合

**声音**　承接 lastcall 尾句，不再触发一遍开头。保留座椅细碎余响

**验收**　没有第二次坐下或重复致意，五指轮廓稳定。车票与卖场设计分开

`lastcall`　同名待听，未绑定　53 组第 0.000 秒起　·　承前，不重播

> Sit down, Jack. I put two braces under it.<br>
> 坐吧，杰克。给你加了两根撑杆。

待核原件　`audio/rail_english/lastcall.wav`。先听写、比词、比声线，不能按文件名直接投用。

**工程参考**　`game/greyline/coach/LastSeat.tscn`　`game/induction/acting.gd`　`game/greyline/coach/seat_actor.gd`　`game/seven/harness/HandRig.tscn`　`assets/models/V2-MARINE/V2-MARINE.tscn`　`game/seven/helm/Head.tscn`　`game/induction/orders.gd`　`game/induction/FieldCloseup.tscn`　`game/seven/harness/HandAct.tscn`

**可选旧稿**　`export/GRAVEFARE-20261222/Stills/12-Roll-Call.jpg`　`export/GRAVEFARE-CG-01-02/models/helmet.png`　`export/GRAVEFARE-CG-01-02/models/profile.png`

**中英文预演提示词 · 二选一**

> 《七号，归队》原创重甲科幻场景，16∶9 横屏。连续镜头的动作参考，按原机位连续采样，禁止在分拍边界硬切。终章 · 第四十八名乘客，51 帧审片窗，事件内第 1.700 至 3.400 秒。锁定七号的封闭深青头盔、青色横视窗、菱形额饰和双排气背负装置，头盔始终不摘。起帧，落座余震刚停，手套仍抬在胸口附近。七号收回致意的手，先放松手腕，再让短指依次回落。另一只手仍托着平面车票，胸口轻抬。落帧，背部抵住椅背，手势停稳，票角没有穿过腿甲。接 R01 连续机位，视线不降到膝下，留右下道具区。暖光轻拂面罩铜边，保持近侧阴影，视窗青线不过曝。车轮震动传到吊环，手的收势与吊环不同频。票面后合。用真实关节、受力与物体视差，避免拉伸、滑步、镜像和装备变形。画面无字幕、无 UI、无水印，不合成台词。

> Last Train Out, Passenger Forty-Eight. Original industrial science fiction, landscape 16:9. For motion reference within a continuous take, maintain camera and pose continuity across beat boundaries. Reference window 1.700–3.400 s on the local cue clock. Match Seven’s sealed deep teal helmet, cyan visor strip, diamond brow fitting and twin pack outlets exactly. Keep helmet on. Continue the same lens and carriage movement. Finish a restrained gloved salute, releasing wrist tension before the small fingers settle. Keep the single flat passenger token in the opposite hand, clear of the thigh. Maintain visor detail and a subtle chest lift. Use articulated weight, stable contact and real parallax. No mirrored staging, morphing, baked captions, UI, logos, voice or music.

---

<a id="shot-R03"></a>

### R03 · 数到四十七

**连续演出分拍**　获准之后　·　连续演出 `53`　3.400 → 7.000 秒　·　审片帧 [102, 210)　·　108 帧

**起因**　司机点名。连续轨道分拍，按原时轴采样，完成或跳过时由终章逻辑结算。

**进镜**　七号坐稳，头盔微低，双手收拢

**表演**　序列 4.70 秒开始倾听，视线转向声音，胸腔略迟，至 6.95 秒听完。最后留极小的未回答停顿

**出镜**　盔灯朝点名方向，七号仍未点头

**机位**　沿连续轨迹缓慢后移，38° 向 41.5° 过渡，不按每个数字切镜

**光色**　车窗软光开始显出铆钉，不要突然照满整个头盔

**特效**　挂环和细颗粒继续运动，远处城线相对窗框缓移

**声音**　answerme 未绑定。娜特问完 Passenger forty-eight? 后，给七号留呼吸，音乐不代答

**验收**　不要让艾莉提前抢答。此处与第一章 count 的停顿形成可辨对照

**同步点**　4.700 s / f141 开始听点名　·　6.950 s / f209 注意力到位

`answerme`　同名待听，未绑定　53 组第 3.400 秒起

> Forty-six. Forty-seven. Passenger forty-eight?<br>
> 四十六，四十七……第四十八名乘客？

待核原件　`audio/rail_english/answerme.wav`。先听写、比词、比声线，不能按文件名直接投用。

**工程参考**　`game/greyline/coach/LastSeat.tscn`　`game/induction/acting.gd`　`game/greyline/coach/seat_actor.gd`　`assets/models/V2-MARINE/V2-MARINE.tscn`　`game/seven/helm/Head.tscn`　`game/induction/orders.gd`　`game/induction/FieldCloseup.tscn`　`game/seven/harness/HandAct.tscn`

**可选旧稿**　`export/GRAVEFARE-20261222/Stills/12-Roll-Call.jpg`　`export/GRAVEFARE-CG-01-02/models/helmet.png`　`export/GRAVEFARE-CG-01-02/models/profile.png`

**中英文预演提示词 · 二选一**

> 《七号，归队》原创重甲科幻场景，16∶9 横屏。连续镜头的动作参考，按原机位连续采样，禁止在分拍边界硬切。终章 · 第四十八名乘客，108 帧审片窗，事件内第 3.400 至 7.000 秒。锁定七号的封闭深青头盔、青色横视窗、菱形额饰和双排气背负装置，头盔始终不摘。起帧，七号坐稳，头盔微低，双手收拢。序列 4.70 秒开始倾听，视线转向声音，胸腔略迟，至 6.95 秒听完。最后留极小的未回答停顿。落帧，盔灯朝点名方向，七号仍未点头。沿连续轨迹缓慢后移，38° 向 41.5° 过渡，不按每个数字切镜。车窗软光开始显出铆钉，不要突然照满整个头盔。挂环和细颗粒继续运动，远处城线相对窗框缓移。用真实关节、受力与物体视差，避免拉伸、滑步、镜像和装备变形。画面无字幕、无 UI、无水印，不合成台词。

> Last Train Out, Passenger Forty-Eight. Original industrial science fiction, landscape 16:9. For motion reference within a continuous take, maintain camera and pose continuity across beat boundaries. Reference window 3.400–7.000 s on the local cue clock. Match Seven’s sealed deep teal helmet, cyan visor strip, diamond brow fitting and twin pack outlets exactly. Keep helmet on. Stay in the uninterrupted moving coach. From 4.70 to 6.95 on the scene clock, rotate Seven’s visor toward the voice first and let his torso follow. Ease backward and hold the silence after the head count. Delay the nod until his own answer. Use articulated weight, stable contact and real parallax. No mirrored staging, morphing, baked captions, UI, logos, voice or music.

---

<a id="shot-R04"></a>

### R04 · 到

**连续演出分拍**　获准之后　·　连续演出 `53`　7.000 → 11.300 秒　·　审片帧 [210, 339)　·　129 帧

**起因**　七号亲自答到。连续轨道分拍，按原时轴采样，完成或跳过时由终章逻辑结算。

**进镜**　七号朝司机方向等候，扁票在腿侧

**表演**　答到后在 8.88 至 9.92 秒内只点一次头，9.24 至 9.38 秒保持最低点。9.57 秒起双肩慢慢放松，拇指仍压住票角

**出镜**　重甲落稳，胸口放下一口气，光线开始转暖

**机位**　连续机位，维持手票分离的轮廓，屏幕下方留原生字幕空间

**光色**　暖光沿装甲边缘移动而非整体抬曝光，票面材质保持哑光

**特效**　远景车窗雨滴和手票接触影分层，48 字形只取原件或后期跟踪，禁止模型绘字

**声音**　fortyeight 由七号本人说，保留 Present 后的空气，绝不叠 TTS

**验收**　只点头一次。此时可在内部成片出现实体 48 号票，不用于剧透版外宣。票没有吊桥图标

**同步点**　7.000 s / f210 七号答到段　·　8.880 s / f266 点头起　·　9.240 s / f277 最低　·　9.380 s / f281 回抬　·　9.570 s / f287 放松肩膀　·　9.920 s / f298 点头结束

`fortyeight`　已绑定　53 组第 7.000 秒起　·　干声第 7.110 秒起

> Passenger forty-eight. Present.<br>
> 第四十八名乘客。到。

绑定　`audio/rail_english/fortyeight.wav`

**工程参考**　`game/greyline/coach/LastSeat.tscn`　`game/induction/acting.gd`　`game/greyline/coach/seat_actor.gd`　`game/greyline/coach/Ticket.res`　`game/seven/harness/HandRig.tscn`　`assets/models/V2-MARINE/V2-MARINE.tscn`　`game/seven/helm/Head.tscn`　`game/induction/orders.gd`　`game/induction/FieldCloseup.tscn`　`game/seven/harness/HandAct.tscn`

**可选旧稿**　`export/GRAVEFARE-20261222/Stills/12-Roll-Call.jpg`　`export/GRAVEFARE-CG-01-02/models/helmet.png`　`export/GRAVEFARE-CG-01-02/models/profile.png`

**中英文预演提示词 · 二选一**

> 《七号，归队》原创重甲科幻场景，16∶9 横屏。连续镜头的动作参考，按原机位连续采样，禁止在分拍边界硬切。终章 · 第四十八名乘客，129 帧审片窗，事件内第 7.000 至 11.300 秒。锁定七号的封闭深青头盔、青色横视窗、菱形额饰和双排气背负装置，头盔始终不摘。起帧，七号朝司机方向等候，扁票在腿侧。答到后在 8.88 至 9.92 秒内只点一次头，9.24 至 9.38 秒保持最低点。9.57 秒起双肩慢慢放松，拇指仍压住票角。落帧，重甲落稳，胸口放下一口气，光线开始转暖。连续机位，维持手票分离的轮廓，屏幕下方留原生字幕空间。暖光沿装甲边缘移动而非整体抬曝光，票面材质保持哑光。远景车窗雨滴和手票接触影分层，48 字形只取原件或后期跟踪，禁止模型绘字。用真实关节、受力与物体视差，避免拉伸、滑步、镜像和装备变形。画面无字幕、无 UI、无水印，不合成台词。

> Last Train Out, Passenger Forty-Eight. Original industrial science fiction, landscape 16:9. For motion reference within a continuous take, maintain camera and pose continuity across beat boundaries. Reference window 7.000–11.300 s on the local cue clock. Match Seven’s sealed deep teal helmet, cyan visor strip, diamond brow fitting and twin pack outlets exactly. Keep helmet on. Remain on Seven for his answer. From 8.88 to 9.92 scene seconds make exactly one nod, hold the bottom briefly, then release both shoulders. Keep a single flat fare token stable beneath the thumb. Preserve physical contact and leave its artwork for tracked compositing. Use articulated weight, stable contact and real parallax. No mirrored staging, morphing, baked captions, UI, logos, voice or music.

---

<a id="shot-R05"></a>

### R05 · 让光找到他

**连续演出分拍**　获准之后　·　连续演出 `53`　11.300 → 14.400 秒　·　审片帧 [339, 432)　·　93 帧

**起因**　女孩把窗叫作你的窗户。连续轨道分拍，按原时轴采样，完成或跳过时由终章逻辑结算。

**进镜**　七号还未完全转向窗外，座位已经属于他

**表演**　11.58 秒先动头盔，12.03 秒胸腔才开始跟，13.73 秒完成视线转移，14.40 秒肩线跟到位

**出镜**　头盔看窗外，手已安放，窗光越过膝甲

**机位**　沿上一镜连续后移，一次转头，不切角色正反打，视场接近 41.5°

**光色**　日光从窗侧而来，先落膝甲，再擦过额脊，近侧肩甲仍有层次

**特效**　玻璃上的雨滴与城市形成不同速度的视差，光尘不挡面罩

**声音**　spring 用现有艾莉音轨，轮轨声留在窗外，不加解释性旁白

**验收**　头先于胸约 0.45 秒，窗光方向与 F09 一致，不让身体和头同时机械旋转

**同步点**　11.300 s / f339 艾莉最后一句　·　11.580 s / f347 头盔转光　·　12.030 s / f361 胸腔跟转　·　13.730 s / f412 视线到位　·　14.400 s / f432 肩线到位

`spring`　已绑定　53 组第 11.300 秒起　·　干声第 11.410 秒起　·　跨到下拍

> Look. The sun's coming in through your window.<br>
> 看，阳光从你的窗户照进来了。

绑定　`audio/rail_english/spring.wav`

**工程参考**　`game/greyline/coach/LastSeat.tscn`　`game/induction/acting.gd`　`game/greyline/coach/seat_actor.gd`　`game/greyline/coach/Bench.res`　`game/greyline/coach/last_seat.gd`　`assets/models/V2-MARINE/V2-MARINE.tscn`　`game/seven/helm/Head.tscn`　`game/induction/orders.gd`　`game/induction/FieldCloseup.tscn`　`game/seven/harness/HandAct.tscn`

**可选旧稿**　`export/GRAVEFARE-20261222/Stills/12-Roll-Call.jpg`　`export/GRAVEFARE-CG-01-02/models/helmet.png`　`export/GRAVEFARE-CG-01-02/models/profile.png`

**中英文预演提示词 · 二选一**

> 《七号，归队》原创重甲科幻场景，16∶9 横屏。连续镜头的动作参考，按原机位连续采样，禁止在分拍边界硬切。终章 · 第四十八名乘客，93 帧审片窗，事件内第 11.300 至 14.400 秒。锁定七号的封闭深青头盔、青色横视窗、菱形额饰和双排气背负装置，头盔始终不摘。起帧，七号还未完全转向窗外，座位已经属于他。11.58 秒先动头盔，12.03 秒胸腔才开始跟，13.73 秒完成视线转移，14.40 秒肩线跟到位。落帧，头盔看窗外，手已安放，窗光越过膝甲。沿上一镜连续后移，一次转头，不切角色正反打，视场接近 41.5°。日光从窗侧而来，先落膝甲，再擦过额脊，近侧肩甲仍有层次。玻璃上的雨滴与城市形成不同速度的视差，光尘不挡面罩。用真实关节、受力与物体视差，避免拉伸、滑步、镜像和装备变形。画面无字幕、无 UI、无水印，不合成台词。

> Last Train Out, Passenger Forty-Eight. Original industrial science fiction, landscape 16:9. For motion reference within a continuous take, maintain camera and pose continuity across beat boundaries. Reference window 11.300–14.400 s on the local cue clock. Match Seven’s sealed deep teal helmet, cyan visor strip, diamond brow fitting and twin pack outlets exactly. Keep helmet on. Without cutting, let the visor begin turning to the window at 11.58 on the scene clock, chest following at 12.03. Complete the gaze by 13.73 and shoulders by 14.40. A narrow wash of sunlight travels across the knee and helmet ridge. Keep the cabin in layered shadow. Use articulated weight, stable contact and real parallax. No mirrored staging, morphing, baked captions, UI, logos, voice or music.

---

<a id="shot-R06"></a>

### R06 · 第四十八名乘客

**连续演出分拍**　获准之后　·　连续演出 `53`　14.400 → 16.700 秒　·　审片帧 [432, 501)　·　69 帧

**起因**　片尾留白，进入结算。连续轨道分拍，按原时轴采样，完成或跳过时由终章逻辑结算。

**进镜**　头盔已经朝窗，窗外城市缓慢后退

**表演**　盔甲不再刻意表演，只有一个呼吸和车厢细震。15.30 秒开始退到暗场，手仍搭在膝上，车窗是最后一点亮度

**出镜**　16.70 秒完全入黑，结算层由游戏生成

**机位**　沿同一机位收住，不升空看全城。以约 41.5° 视场退出

**光色**　日出维持原方向，先让舱内进暗，再让窗退黑。整镜无过曝白场

**特效**　余尘与窗滴保持运动直到淡出，结算字卡分层

**声音**　沿用 spring 尾段，只保留一次声音。音乐与车轮自然带出，不补人数播报

**验收**　16.70 秒正常结束或跳过均只结算一次。内部记录为 47 名平民和七号，公开视频避开此镜

**同步点**　15.300 s / f459 淡出　·　16.700 s / f501 终章结束

`spring`　已绑定　53 组第 11.300 秒起　·　干声第 11.410 秒起　·　承前，不重播

> Look. The sun's coming in through your window.<br>
> 看，阳光从你的窗户照进来了。

绑定　`audio/rail_english/spring.wav`

**工程参考**　`game/greyline/coach/LastSeat.tscn`　`game/induction/acting.gd`　`game/greyline/coach/seat_actor.gd`　`game/greyline/dawn/SeatRail.tscn`　`game/greyline/coach/last_seat.gd`　`assets/models/V2-MARINE/V2-MARINE.tscn`　`game/seven/helm/Head.tscn`　`game/induction/orders.gd`　`game/induction/FieldCloseup.tscn`　`game/seven/harness/HandAct.tscn`

**可选旧稿**　`export/GRAVEFARE-20261222/Stills/12-Roll-Call.jpg`　`export/GRAVEFARE-CG-01-02/models/helmet.png`　`export/GRAVEFARE-CG-01-02/models/profile.png`

**中英文预演提示词 · 二选一**

> 《七号，归队》原创重甲科幻场景，16∶9 横屏。连续镜头的动作参考，按原机位连续采样，禁止在分拍边界硬切。终章 · 第四十八名乘客，69 帧审片窗，事件内第 14.400 至 16.700 秒。锁定七号的封闭深青头盔、青色横视窗、菱形额饰和双排气背负装置，头盔始终不摘。起帧，头盔已经朝窗，窗外城市缓慢后退。盔甲不再刻意表演，只有一个呼吸和车厢细震。15.30 秒开始退到暗场，手仍搭在膝上，车窗是最后一点亮度。落帧，16.70 秒完全入黑，结算层由游戏生成。沿同一机位收住，不升空看全城。以约 41.5° 视场退出。日出维持原方向，先让舱内进暗，再让窗退黑。整镜无过曝白场。余尘与窗滴保持运动直到淡出，结算字卡分层。用真实关节、受力与物体视差，避免拉伸、滑步、镜像和装备变形。画面无字幕、无 UI、无水印，不合成台词。

> Last Train Out, Passenger Forty-Eight. Original industrial science fiction, landscape 16:9. For motion reference within a continuous take, maintain camera and pose continuity across beat boundaries. Reference window 14.400–16.700 s on the local cue clock. Match Seven’s sealed deep teal helmet, cyan visor strip, diamond brow fitting and twin pack outlets exactly. Keep helmet on. Continue the unbroken carriage shot with one quiet breath and residual vibration. Let the city drift beyond the wet window. Begin fading at scene second 15.30 and reach black at 16.70, retaining the window as the last light. Leave the result card to the game. Use articulated weight, stable contact and real parallax. No mirrored staging, morphing, baked captions, UI, logos, voice or music.

---

