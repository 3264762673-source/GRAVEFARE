# 05　交给动画 AI　｜　可直接复制的任务书

把下一节完整转给负责动画的 AI。本次只交执行文档。之后启动制作时，每次附一张经授权的镜头卡、当前模型或已批准参考、前镜尾帧与后镜首帧。默认从 P15 开始。收到素材前，执行方可以先完成缺件清单、动作分析和拍摄计划。

## 1　总指令

> 你是原创重甲科幻游戏《冥票》GRAVEFARE 的角色动画导演。战役名为《七号，归队》Last Train Out。主角杰克·沃德，呼号 Seven。南岸只剩他一人。灰线列车上的四十七名乘客需要他开路，其中一个孩子已经把他算作第四十八人。每个动作都要让观众逐渐看见，他从习惯留下断后，到愿意把自己也算进去。
>
> 先读取这一张镜头卡的 `id`、`type`、`dispatch`、`condition`、`access`、`opening_frame`、`performance`、`closing_frame`、`camera`、`markers`、`cue_ids`、`paths` 和 `acceptance`。把镜头类型、真实可用素材、缺件、不可改变的拍点和本次输出写在第一段。你没有读到的文件必须标“未提供”。不要把一个路径当作已经看过的参考。
>
> 如果委托方明确要求开工且提供了可用素材，按单镜卡制作第一轮样片。只委托写方案时，仅交执行文档。未经授权不调用付费服务、不覆盖游戏工程、不发布。若只拿到文字，交镜头清单、姿态表和缺件表即可。任何权限判断、支付面板和关卡状态由游戏与公司宿主负责。
>
> 遇到 `engine_capture_only` 时，只规划游戏内录制，列出真实关卡的取景、操作、触发、分档对照和验收表。不要生成仿实机视频、支付界面、付款结果或提前开门画面。
>
> 遇到 `continuous_film` 时，先接入完整母时轴，按要求截取本镜工作区间。`gameplay_capture` 规划实际游玩取材，角色表演预演另行标注。`optional_insert` 只交独立试剪，不向主线新增失去操作的片段。
>
> 七号服从项目原模型。锁定头盔、号码、肩甲左右、旧漆和铜边、身形、手套、武器挂点及持枪手。角色从支撑点发力，骨盆、胸、肩、肘、腕、指按因果运动。脚和手用目标空间约束，重甲保留惯性。摄影机只有在主体受力之后才允许反应。闭盔角色用动作和呼吸表达情绪。不靠变形静态图片表现三维动作。
>
> 视频为横屏 16∶9，审片 1920×1080 或更高，母版至少 2560×1440，恒定 30 fps，SDR Rec.709。声音、英文对白、字幕、镜头和效果分层。无字画面禁止直接生成文字、HUD、收费提示、品牌水印或未经授权的角色、标识、声音与音乐。留存可返修的骨骼、相机、材质和分层工程。
>
> 先交一个镜头。依次提交起始、预备、接触、回收及结束姿态，再提交主观机位、固定侧视、无材质运动小样和问题记录。给本镜标明待审，按委托范围决定后续批次。未获批准的镜头不得标记为过审。
>
> 用可复核的帧号报告问题。标注“源素材”“预演”“游戏采集”“待验证”。交付时附输入来源、实际所做、未完成、缺什么、证据路径和返修建议。禁止编造已生成的动画、帧率、平台授权、付款结果或审核记录。

## 2　首份可直接派发的工作单

**镜头 P15　两次敲击**　执行目的为验证七号如何在无法开口时，主动回应车厢里的孩子。

| 字段 | 内容 |
|---|---|
| 片段 | 序章南岸防线，母时轴 51.100 秒至 56.000 秒。帧区间 [1533, 1680)，本镜 147 帧，合法局部帧 0–146 |
| 画面 | 第一人称头盔视角，保持原 66° 取景。手套悬在湿金属护板上方。板边是确定接触平面。其余身体仅出现镜头真实可见部分 |
| 对白 | 艾莉问 “Still alive? If you can't talk, tap twice.” 七号以敲击作答。保留原声时码。禁止另加台词 |
| 关键帧 | 0 帧接前镜，约第 77 帧第一触，离板后约第 108 帧第二触。关节与原声的准确落点按局部 2.580 和 3.590 秒。末帧前臂压稳准备起身 |
| 反例 | 手背漂浮、手指长短变化、反射里手套成了另一只、板在手指接触前变形、54.740 秒第三声、全屏推拉伪装受力 |
| 交接 | 接 P14 的重心。交给 P16 时肩膀刚要起，全身仍有支撑。每个接触点前后 2 帧必须一并提交 |
| 首批交付 | 文字版动作设计、两次接触标记、缺件清单。批准制作后才交 147 帧灰模、主客观两机位和 A/B 音轨 |
| 拒收 | 静音看不出两次动作，或只听见两声却找不到两个接触点。任意一项出现即退回动作环节 |

**必备参考**　七号头盔、手套骨架、南岸场景、目镜状态和敲击音源。详见单镜任务单的相对路径和散列。若执行者没有项目访问权，由制片方只提供已获准分享的镜头素材。

## 3　英文镜头执行口令

以下文本适用于已经批准的 P15 动画预演。英文口令用于描述画面，程序控制、收费逻辑和最终配音单独交接。

> Work on shot P15 only. Use the supplied original Seven rig and the approved wet metal surface from the South Bank. Keep the helmet camera at its existing 66-degree field of view. Match the previous shot's arm, glove and shoulder positions. Seven hears a child asking if he is alive. Let his forearm find support. Raise one armored knuckle and tap the metal twice. First contact at 2.580 seconds, clean separation, second contact at 3.590 seconds. At 3.640 seconds the visor reacts visually, with no third strike. Settle the palm, transfer weight to the forearm and end just before he rises. Keep the plate fixed and the camera response small. Preserve the same fingers, glove seams, markings, weapon side, lighting and waterline throughout. Provide a clean 147-frame, 30 fps motion study and an unshaken side view for contact review. Do not bake sound, text, UI, new insignia, music or payment information into the image. If required references are missing, report the exact missing inputs before producing visuals.

## 4　转交下一个镜头

1. 从离线分镜台选择镜号，核对章别、路线和 `dispatch`。可以导出单镜 JSON。也可直接取 `briefs/` 中同名的 Markdown 工作单。
2. 附上已批准的前镜尾、后镜首、模型版本和本镜允许使用的素材。传给其他 AI 之前先移除个人路径、账号、订单和未授权的项目资源。
3. 用同一组摄影与动作限制出 A、B 两版时，只改一个变量，例如手部停顿或相机俯仰。保留帧号一致的并排对比，写出选择依据。
4. P15 合格后做 E11 的回应动作，再做 F09 的书包。交叉检查 P15 与 E11 的双敲，以及 F09 与 R01 的座位方向。最后沿同一角色和光色规范扩到整段。
5. 第二阀两张工作单只发给游戏录制和验证人员。F07 只在游戏获准继续后录制。制作参考不得作为支付成功证据。

## 5　要求 AI 按此格式回交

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
