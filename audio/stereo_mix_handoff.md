# BGM 声道平衡与 3D 音效交接

本次仅提交文档。以下配置和测试记录来自 Godot 4.8 本地工作区，仅拉取文档不会改变混音。

## 原因和调整

主音乐场景 audio/music/MusicPlayer.tscn 使用非空间 AudioStreamPlayer，输出到 Music。扫描 49 个 OGG 文件，downstairs.ogg 全曲左侧高约 2.22 dB，redline_oc_150.ogg 右侧高约 3.66 dB。统一向右补偿会加重部分曲目的偏差。

- 在 default_bus_layout.tres 的 Music 总线插入 AudioEffectStereoEnhance，pan_pullout 为 0.28，time_pullout_ms 和 surround 均为 0。所有经 Music 播放的曲目都会收窄立体声宽度，保留原始音频。
- 在 project.godot 将 audio/general/3d_panning_strength 从引擎默认 0.5 调到 0.38。所有 3D 声源均受影响，保留节点各自的声像参数。此设置不控制非空间 BGM。

## 回归与验收

在包含本地脚本的工程根目录运行 `godot --headless --script res://tests/audio/stereo_mix.gd`。通过 Explore 节点从第 2 秒播放 audio/field_score/downstairs.ogg，等待 0.15 秒后采集约 0.5 秒 Master 输出。下表为左声道相对右声道的 RMS 电平差。

| 测试项 | 调整前 | 调整后 |
| --- | ---: | ---: |
| 配乐片段，旁路与启用 Music 效果 | +3.34 dB | +0.93 dB |
| 单声道测试音，左侧 (-3, 0, -1) | +5.61 dB | +3.91 dB |
| 正前方 (0, 0, -1) | 0 dB | 0 dB |
| 右侧 (3, 0, -1) | -5.61 dB | -3.91 dB |

本地测试退出码为 0。结果仅代表所测片段与位置。尚需使用实体耳机、手机扬声器试听菜单、探索与战斗切换，检查音乐宽度和侧方敌人定位。

如需恢复原混音，移除 MusicWidth 效果并恢复全局 3D 声像强度 0.5。两项可以单独回退。
