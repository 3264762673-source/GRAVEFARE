# 钟楼断讯 · 战斗预警的可读性验收

**玩家需要在接触前看出敌人要往哪里动，接触后还能看到下一个威胁。** 第一轮先处理两处遮挡。躯干光环横穿动作轮廓，近距离的警示光与第一人称前景同时占据准星周围。保留地面范围、敌人的起势和闪避方向，先从这些信号重叠的地方减量。

## 证据范围

以下为 2026 年 12 月 13 日两轮本地渲染，均为 1000×480。目录会随复测更新，括号内是当次 `result.json` 的 SHA-256 前 12 位。两组镜头、光照和版本都有差异，不能互相当作改动前后帧。

| 样本 | 能复核的内容 | 局限 |
| --- | --- | --- |
| 04:39 · `tmp/oath/threats`（`7b4cb8c9551c`），原样备份在 `tmp/oath/baseline/cues` | [动作测试](../../tests/induction/field_threats.gd)记录 138 项通过，830 个物理帧。下表覆盖全部 10 张近景。 | 加肖像补光、独立相机、隐藏 HUD。角色靠实际 AI 接近或撤步，猎手与精英用脚本选招。受击用独立角色注入非致死接触，处刑检查到锁定。 |
| 04:21 · `tmp/oath/check`（`ce730a58384d`） | [整关测试](../../tests/induction/field_run.gd)记录 75 项通过，种子 54，自动玩家种子 5401。能看到手臂、特效、任务提示与触控键之间的关系。 | 早于新版手臂及移除格挡的改动。旧帧中的按钮、蓝光教学字幕、武器位置须在新版本重新取样。逻辑用例通过无法单独证明真人能辨认动作。 |

## 近景评审

文件名省略 `.png`。括号中为姿态采样的物理帧。颜色占比的区域与算法见下文。

| 角色和事件 | 画面证据 | 下一轮美术调整建议 |
| --- | --- | --- |
| 猎手 `xeno_coil`（312） | 后肩棘冠和抬爪清楚。蓝环横切前臂与腰，中央横带中蓝色占 18.29%。 | 保留抬爪一侧的短弧和两端收束，靠近准星的正面弧段淡出。蓝光也应提示移动避险。 |
| 吐酸怪 `spitter_draw_spit`（417） | 两扇张开，左侧亮绿色在头部汇成一片，发射口轮廓弱。中央亮点占 1.14%。 | 让扇缘先亮，吐出前再点亮口部，保留嘴和双扇之间的暗缝。缩小时依靠双扇开合识别。 |
| 囊虫 `bloater_inflate`（548） | 亮核、腹囊、橙环与地面警戒圈同色。橙红色占中央横带 20.01%，占下方取样区 43.84%。 | 最亮的一圈留给危险边界。内部纹理向外走，腹部中线留暗，膨胀时优先保留两侧囊的形变。 |
| 精英 `elite_load_sweep`（693）、`elite_brace`（772）、`elite_rush`（796） | 横扫转肩、蓄冲收肩，脚下分别是扇形和直道。冲刺时肩前亮斑与红环重叠，中央亮点从蓄冲的 0.00% 到 1.12%。 | 横扫强化弧形外缘，冲刺保留两条直边和地面锁定，火星向肩后甩。冲刺开始后避免整条通道跟敌人平移。 |
| 四种失衡 `xeno_spent`（336）、`spitter_spent`（434）、`bloater_spent`（553）、`elite_spent`（718） | 粉色亮边强化甲片，但第一拍局部发白。首轮前三张顶部菱形被取景边缘裁掉，精英完整。 | 先留清晰菱形，再收短受击亮边。测试相机已为失衡留出上沿，重拍这四张作为新基线。实战另查处刑键与目标是否一致，不能把测试相机裁切判为游戏 HUD 故障。 |

## 实战中最需要重拍的瞬间

| 旧版事件图与触发帧 | 实际观察 | 复测重点 |
| --- | --- | --- |
| `warning_parry` 4741 | 敌人右侧蓝白亮斑覆盖肩部和前景，取样区高亮像素占 13.22%，准星附近占 15.89%。 | 同一近距起势分别采集有、无同时接触的帧，区分警示灯、发光材质与接触闪光。不能凭单张图把白斑归因到某一层。 |
| `warning_unblockable` 5552 | 近战前景斜穿亮核，地面取样区 43.94% 为橙红。常规取样区高亮占比却仅 0.00%，说明只看白色溢出会漏掉遮挡。 | 持物回位时从中心偏向惯用手一侧，保留左右危险边界和一侧出口。按钮区不能遮住唯一方向提示。 |
| `enemy_xeno_close` 2579、`enemy_spitter_close` 2614、`enemy_bloater_close` 4807、`enemy_elite` 3624 | 目标圆标压在前排冠顶，后方绿扇被近敌和手臂挡住。囊虫大半在柱后，精英帧很难定位目标。 | 采集脚本只要求瞄准点入镜且到该点的世界射线畅通。逐张把可见程度记作完整、局部、无法辨认。后两种保留为拥挤样本，另拍完整轮廓。 |
| `hit_ranged` 727、`hit_melee` 2620、`final_contact` 5663、`final_plus_250ms` 5680 | 近战时手臂、红屏、径向模糊和接触标记重叠。常规取样区的边缘像素占比依次为 8.69%、5.23%、3.92%、12.57%。最后一张已转向出口。 | 接触瞬间允许短促冲击。优先降低正中模糊，保留外围方向反馈。最后两张视角不同，不能用边缘占比差推算模糊持续时间。 |

旧帧中的 `parry` 是战斗事件名。当前[教学模式](../../game/player/fps_player.gd)会清除格挡输入。复测时蓝色和红色危险均应能用现有移动、冲刺操作应对，避免出现旧的格挡指令。

## 如何复拍和量化

1. 在同一渲染后端、画质、语言、视野和固定步长下建立新基线。记录版本、分辨率和设备。先在 1000×480 配对，再按 844×390 单独配对。低、高档各留一组。每组用新目录，保留两份日志、PNG 与结果文件。
2. 完成项目规定的准备与导入后，用有窗口的 Godot 执行以下示例。将 `before` 改成 `after` 运行候选版。检查 `FIELD_THREATS_RESULT` 和 `FIELD_RUN_RESULT` 两个标记、失败列表及引擎日志。

```sh
run_dir="$PWD/tmp/oath/telegraphs/1000x480/before"
for test in field_threats field_run
do
    mkdir -p "$run_dir/$test"
    CHECK_OUT="$run_dir/$test" "$GODOT_BIN" --path . --resolution 1000x480 \
        --fixed-fps 60 --script "res://tests/induction/$test.gd" \
        >"$run_dir/$test/engine.log" 2>&1
done
```

3. 近景对齐 `samples` 中的 `tag`、`state` 与镜头设置。建议相位差不超过 0.05，距离差不超过 0.25 米。实战按同一场地、怪种、持物、朝向、目标屏占高度和触发类型配对。无法对齐就保留两张作定性观察。整关的 `event_frames` 记录触发请求时刻，截到的是随后绘制的帧。当前的 `final_plus_250ms` 还要求已进入出口阶段，文件名只表示时间下限。
4. 要判断遮挡时长，另录连续帧，取动作预备约 60%、接触首帧、之后第 2 个渲染帧以及距接触 250 毫秒时的第一帧。记录每帧时间，帧数不能在不同刷新率之间直接比较。现有单帧采样尚未覆盖全部时间点。

[现有测量脚本](skills/belfry-fps/scripts/read_frames.py)读取原图中横向 25% 至 67%、纵向 20% 至 65% 的区域。高亮为 Pillow 灰度大于 242，边缘为 OpenCV Canny 阈值 45、110 的非零像素。下列命令会对齐同名图并检查分辨率。

```sh
pair=tmp/oath/telegraphs/1000x480
for test in field_threats field_run
do
    PYTHONPATH=tmp/oath/lab .venv/bin/python -B \
        docs/field-study/skills/belfry-fps/scripts/read_frames.py \
        "$pair/before/$test" "$pair/after/$test"
done
```

再按以下方法统计准星、躯干和脚下三个区域。坐标以左上角为原点，起点包含，终点不含。颜色条件也会命中甲壳、地毯和界面，数值仅用于查找可疑帧，不代表被特效遮挡的身体面积。

```sh
.venv/bin/python -B - "$pair" <<'PY'
from pathlib import Path
import sys
import numpy as np
from PIL import Image

def percent(mask, x0, x1, y0, y1):
    h, w = mask.shape
    part = mask[round(h*y0):round(h*y1), round(w*x0):round(w*x1)]
    return round(100 * part.mean(), 2)

print("path,central_bright,band_blue,band_orange,lower_orange")
for path in sorted(Path(sys.argv[1]).glob("*/*/*.png")):
    with Image.open(path) as image:
        r, g, b = np.asarray(image.convert("RGB"), dtype=float).transpose(2, 0, 1)
        bright = np.asarray(image.convert("L")) > 242
    blue = (r < 115) & (g > 135) & (g < 210) & (b > 210)
    orange = (r >= 180) & (g >= 45) & (g < 140) & (b < 65) & (r > 1.6*g)
    print(path, percent(bright, .4, .6, .3, .7),
          percent(blue, .3, .7, .4, .6), percent(orange, .3, .7, .4, .6),
          percent(orange, .24, .76, .6, .9), sep=",")
PY
```

**候选版本的判断顺序**　先看静音和灰度回放，确认能分清抬爪、开扇、鼓腹、转肩和直冲。再看范围边界、闪避方向和失衡菱形是否完整，检查预警在接触或取消后是否消退。最后比较相同场景的中心亮斑和色带面积。若面积下降但方向线或起势一起消失，退回该改动。实体手机上的手指遮挡、真人识别和反应时间仍需另测。
