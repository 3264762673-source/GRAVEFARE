# 04　第二章首个高潮　｜　GameWave 付费墙交接

**决策**　玩家免费完成第一章，在第二章「默瑟钢铁厂」跑完第一段双阀任务。第二只阀门完全闭合，先存进度，完整播放 1.36 秒关阀反馈，再请求公司平台核验。未放行时显示通行票。放行后才开始炉心冷却、23 号通信和最后一波敌人，中央门按原有机械逻辑开启。

这里的“第一关剧情”指第一章埋下的留座伏笔。它在第二章第一段战斗结束时再次出现。第一章最后，艾莉把七号算进车厢。第二章开局，雷叫出他的本名杰克。玩家完成一次有分量的操作后，通行票上保留艾莉那句“四十八个！你忘了算七号”。文案不暗示拒绝购买会害死乘客，不倒计时，不预选付款。

## 1　实际工程与平台边界

| 检查点 | 现有资料 | 执行要求 |
|---|---|---|
| 创作工程 | `manifest.json`，World，`g_b903c9a70c79`，SDK 1.5.12 | 保留原场景、服务端入口和原项目身份。这个环境可查游戏节点与交互 |
| 单人付费候选 | `tools/mercer/client.json`，`client_only`，`g_c7deafff86c3`，锁定 SDK 1.5.24 | 发行负责人须在公司控制台核实游戏归属、发行渠道、解锁规则、可用区域及实际商品后再做沙箱联调。两个应用 ID 不可混发 |
| 收费类型 | `is_free=false`，`supports_party=false`，单人试玩后检查权限 | 当前目标是游戏游玩权限。公开接口没有提供“点击一次就购买本游戏”的收据。具体付费条件由该游戏的平台策略决定 |
| 权限依据 | `await GameWave.reach_checkpoint()` 返回布尔值 | 只有当前请求返回 `true` 才能推进。`false` 还可能表示无宿主、账号变化或服务不可用。不得把它显示成“已经扣款失败” |
| 会员入口 | `await GameWave.open_plus_subscription_dialog()` | 由玩家明确点击会员按钮触发，由宿主负责价格、条款和确认。会员状态与本游戏通行权分别核验 |
| 钱包与商品 | 充值、虚拟物品购买和游戏通行是不同业务 | 禁止把余额充足、按钮点击、购买动画、客户端存档、会员资格或广告完成用作过关凭证 |

**发行前先确认售卖路径。** 若控制台仅允许某种单独买断，发行方须核对平台提供的真实游戏解锁入口。会员入口只在适用的渠道显示，避免用订阅替代买断。候选版的开关及 SDK 方法存在性只能证明能调用接口。商品可售、价格正确和该玩家具备通行权均须另证。

## 2　触发先后顺序

1. 普通新游戏完成第一章，确认免费进入第二章。先高阀再低阀、先低阀再高阀各跑一遍。第一阀只触发泄汽或平台升起、下一段导航和无线电，不核验收费。
2. 第二阀进度达到完成条件，两只不同的阀都已闭合，炉心仍为热态。记录先关的是哪一只。离开交互距离、被打断或只完成一只时不应触发。
3. 关卡保存检查点，冻结玩家输入、敌人、冷却、门体、下一波和战斗计时。表现节点一次性消费本次关阀事件。即使第二次点击它也不能重新点火。
4. 按第 01 章的 0、120、310、740、1,360 毫秒依次收紧、止挡、二次泄压、回落和归位。保持原视线，不切远景，不弹购买窗。当前设计的镜头偏移系数为 0.022 m，支持设备且允许震动时为 36 ms。以上属于起始调校值。
5. 回收镜头偏移，结束余音，再发单个权限请求。在同一次等待期间，其他按钮、按键、快捷进关、读档和重复触点不能同时发起第二次操作。
6. 核验通过，恢复操作、冷却与 23 号通信，门继续按冷却和机械时钟行动。核验未通过，显示通行票并保留第二阀进度。返回菜单不会解锁，也不会丢掉双阀记录。
7. 下次选择第二章时，提供“从炉前继续”“重玩免费开头”和“返回”。继续时重新核验，跳过已消费的关阀表演。重玩是明确的玩家选择。直接选第三、四、五章，或从其他入口进入后续关卡，同样先核验。

## 3　界面和输入规范

| 屏幕状态 | 玩家看到的英文 | 应接受的操作 |
|---|---|---|
| 资格检查中 | Checking access with GameWave… | 锁住重复触发。等待期间绝不进入战斗。校验宿主超时与失联回收 |
| 试玩边界 | Through ticket · The trial ends here. Unlock the rest of Mercer Works and chapters 3–5. | Check access 只重新查权限。Return to menu 返回。适用时另列 View GameWave Plus |
| 宿主会员窗 | Waiting for GameWave Plus… | 只保留一份进行中的请求，价格和二次确认交给宿主 |
| 付款待确认 | Payment pending. Do not pay again. Check access later. | 隐藏重复付款入口，允许检查权限和返回。重启、切账号及跨设备待确认要单列测试 |
| 会员有效、游戏尚未放行 | Plus is active. Game access is not confirmed yet. | 不再次推荐订阅。等新一轮游戏权限结果，仍未确认时提供核验与返回 |
| 地区、宿主或服务不可用 | Plus is unavailable. Check your game access in GameWave. | 不显示假价格、假成功或诱导重付。保留进度 |
| 从炉前恢复 | Foundry checkpoint · Both valves are shut. The train is waiting at the furnace. | Continue at the furnace、Restart this chapter、Return to menu |

布局采用横屏。宽屏左侧是钢厂插画和艾莉的原句，右侧展示本次解锁范围、真实状态与操作。空间不足时优先保留解锁范围、状态和三个操作，插画可隐藏。默认焦点留给无扣费风险的核验按钮。首次出现和重新启用时保留 220 毫秒防误触。实测按住开火进入面板后松手，不应触发购买。

## 4　结果处理与异常恢复

| 输入或结果 | 只允许发生 | 必须阻止 |
|---|---|---|
| 核验 `true` | 验证场景、请求序号和当前玩家仍有效，再推进一次 | 旧回调让新一局开门 |
| 核验 `false` | 保持热态与进度，说明暂未获得游戏通行权，可主动再查 | 自动打开会员窗、自动扣费、倒计时后开门 |
| `success` 或 `already_member` | 再调一次游戏权限核验 | 直接解锁游戏或永久写入本地许可 |
| `pending` | 和宿主对账，保留“稍后检查”与返回 | 因重试权限而发起第二次购买。不可把内存状态当作跨会话对账证据 |
| `cancelled` | 回到同一张通行票，允许玩家自行决定下一步 | 自动回弹会员窗口、关卡倒退 |
| `failed`、`unavailable`、`country_not_supported` 或未知结果 | 保留检查点，显示可恢复的状态。未知结果不放行 | 假定未扣款、自动重付、在客户端改价格 |
| 切后台、旧请求迟到、切换账号 | 废弃过时响应，回到当前账号的核验路径。若宿主未返回，按平台超时能力恢复可用界面 | 将上一账号的权限转给当前玩家或让输入永久锁死 |

线上需要用真实的公司宿主测试账户验证等待、退款或资格失效、切换账号和老用户恢复。默认不发起真实订单。本地替身只用于回调分支。没有通过平台确认，不写“已经付过款”。

## 5　工程交接入口

| 路径 | 责任与核查重点 |
|---|---|
| `game/greyline/foundry/field_foundry.gd` | `_start_core` 和 `resume_gate` 负责双阀、存档、一次性演出及放行前后的关卡状态 |
| `game/greyline/foundry/pressure_cue/Release.tscn` | 止挡、泄压、镜头和声音的编排。节点结束或提前退出均须归还相机 |
| `effects/foundry_surge/FoundrySurge.tscn` | 手轮附近的火花、白汽与冲量。核对降级档、减闪设置和方向 |
| `game/greyline/ticket/ThroughTicket.tscn` | 文字层级、插画、安全区、焦点和按钮 |
| `game/greyline/ticket/through_ticket.gd` | 一次请求、等待、取消、重试、待确认提示和恢复选择 |
| `game/greyline/ticket/access_policy.gd` | 平台公开接口和可选会员入口。严禁加入自签许可或本地成功分支 |
| `game/game_root.gd` | 直达关卡、跨章、暂停、继续及同场景重入的统一核验 |
| `tools/mercer/prepare_paid.py` | 从主工程准备隔离的单人候选来源，核对游戏身份、SDK 锁和去除编辑器演练开关 |
| `tests/seven/through_ticket.gd`、`mercer_wall.gd`、`mercer_surge.gd` | 独立测试替身、两种阀序、通行票与实机时序。测试替身不得进正式客户端 |

对应版本的公开说明见 [GameWave 1.5.24 权限核验](https://static-s3.neon-arcade.ai/godot-pck-prod/gamewave-sdk/docs/1.5.24/reference/api/GameWave.md#method-reach_checkpoint) 和 [会员入口](https://static-s3.neon-arcade.ai/godot-pck-prod/gamewave-sdk/docs/1.5.24/reference/api/GameWave.md#method-open_plus_subscription_dialog)。实际接入以所选发行工程的 `addons/gamewave_sdk/package.json` 和该版本 `docs/integration.md` 为准。旧接入指南中的 `GameClientSession.reach_checkpoint` 不作为本候选版本的接入入口。
