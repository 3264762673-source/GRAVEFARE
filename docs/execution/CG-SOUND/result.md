# GRAVEFARE · SC00 · P15 双敲 · v001

2026-12-23，CG-SOUND 交付首镜内部审片声轨，状态为技术检查通过、表演与听感待审。镜头类型为 `continuous_film`，只取事件 0 的 [51.100, 56.000) 秒。已核对现有英文对白、敲击、配乐与岸边环境四个来源。两敲固定在 53.680、54.690 秒。54.740 秒的面罩回显没有独立声音。缺未经剪辑的录音母带、两种设备的试听和成片签字。

## 审片入口

[总混 B](../CG-1223/GRAVEFARE/SC00/P15/v001/master/stems/mix.wav) · [头盔滤镜旁路 A](../CG-1223/GRAVEFARE/SC00/P15/v001/review/audio/mix_bypass.wav) · [原声波形](../CG-1223/GRAVEFARE/SC00/P15/v001/review/waveform.png) · [英文 SRT](../CG-1223/GRAVEFARE/SC00/P15/v001/master/subtitles/P15.en.srt) · [17 项校验值及检查结果](../CG-1223/GRAVEFARE/SC00/P15/v001/review/audio/local_print.json)

声音版本为 `10a7876b`，初次原音核对为 `b739ba2f`，均出自 `cg1223-sound` 的 `fa89fdee`。下文文件以 `docs/execution/CG-1223/GRAVEFARE/SC00/P15/v001/` 为根。

| 文件 | 内容 | LUFS | dBTP |
|---|---|---:|---:|
| `master/stems/mix.wav` | B，湿声、敲击、音乐、环境 | −16.03 | −2.29 |
| `review/audio/mix_bypass.wav` | A，仅以干声替换湿声 | −16.05 | −2.36 |
| `master/stems/dialogue_dry.wav` | 旁路对白，带共同音量曲线和等响校正 | −13.95 | −2.62 |
| `master/stems/dialogue_wet.wav` | 接收器对白，保留居中直达声 | −13.95 | −2.38 |
| `master/stems/knocks.wav` | 整条 reply 对齐本镜 0 秒 | −21.65 | −2.23 |
| `master/stems/music.wav` | 事件 0 已有配乐连续切片 | −21.61 | −9.63 |
| `master/stems/environment.wav` | 原 ShoreAir，前段很轻，末段有信号 | −35.24 | −20.09 |
| `source/audio/dialogue_as_supplied_48k.wav` | 原交付对白仅换采样率、复制声道并对时 | −15.99 | −2.02 |

8 份 WAV 均为 48 kHz、24 bit PCM、双声道，每声道 235,200 个采样，时长 4.900 秒，等于 147 帧。分轨从本地零点同时播放，使用 `dialogue_wet + knocks + music + environment`，不要同时打开总混或第二条人声。两版逐采样重建最大误差均为 0 LSB。总混 SHA-256 为 `b91517bfe7cf7a443f187f8bfd0f918046ffb72a6793a7f76a88d4a22a226326`。

## 时序证据

| 事件 | 母时轴 | 复核方式 |
|---|---:|---|
| 进入 P15 | 51.100 s | 第 1533 帧。字幕和 Rail/Knock 进入，整条 reply 保留前置留白 |
| 英语录音起播 | 51.210 s | 游戏已有 110 ms 前置间隔，对应本镜采样 5,280 |
| 首个有效窗 | 51.240 s | 原 WAV 每 10 ms 求 RMS，阈值 −50 dBFS。实际词头待听 |
| 最高能量窗 | 52.110–52.120 s | 原 WAV 实测 −8.4569 dBFS。重音语义待听 |
| 末个有效窗结束 | 53.540 s | 录音文件到 53.582902 s 全播完，距首敲 97.098 ms。换气与尾字待听 |
| 第一敲 | 53.680 s | 采样 123,840，最近母帧 1610，本地 77。原件峰值 53.685986 s |
| 第二敲 | 54.690 s | 采样 172,320，最近母帧 1641，本地 108。精确时刻落在本地第 107 帧的半开区间内。原件峰值 54.695986 s |
| 面罩回显 | 54.740 s | 原件该 10 ms 窗为 −21.918 dBFS，只保留第二击衰减。没有新增、切断或复制触发 |
| 离开 P15 | 56.000 s | 第 1680 帧不含。P14 的 flood 自然结束，P16 的 route 从 56.110 s 起播 |

两次起音按手册峰值 2% 和 10 ms 窗测量。原件相隔 44,541 个 44.1 kHz 采样，敲击分轨的峰值在 124,128 和 172,608，间隔 48,480 个 48 kHz 采样，均为 1.010 秒。仅核对了 E11 偏移，`field.taps` 从原件 2.500 秒起播后两击为 0.080 和 1.090 秒，1.900 秒提示窗外剩余 4,410 个零采样。未制作 E11。详见 `review/audio/timing.json`。

## 绑定、选择与来源

- `game/induction/last_train_story.gd` 中 knockback 的 child 英语波形和 knock 提示分别绑定。`orders.gd` 的 `_begin_beat` 交给 `audio/last_train/train_radio.gd` 触发，`_sample_timeline` 延迟播放对白。`FilmTrack.tscn` 里的 Rail 指向 `TrainRadio.tscn` 的 Knock，SFX 节点 −11 dB。`FieldChannel.tscn` 的 Dialogue 走 Voice，节点 −1 dB。E11 的 seek 见 `field_transmission.gd`。本次为独立审片调音，未改变游戏节点音量、总线、存档或播放逻辑。
- `audio/rail_english/prologue/knockback.wav` 与 `audio/field_takes/reply.wav` 都是工程已绑定的单声道 44.1 kHz PCM16。项目的《七号归队-序章配音交接》记录艾莉为既有 Eleven v4 Jessica 声线，已缩短停顿和加速至 1.38 倍。原始表演母带、服务回执与商用授权未提供。本次未再变速或合成对白。
- `audio/field_takes/sources.json` 和 `tools/seven/field_recordings.py` 表明双击取材为 NoisyRedFox 的 HitWood，经 wood.wav 同一切片两次放置。源 MP3 的散列匹配，台账报 CC0-1.0。没有金属实录证明，保留指定原音，待审其画面材质感。
- `FrontLine.tscn` 和 `front_line.gd` 将 ShoreAir 从事件零点推进，PackCalls 和 Comms 在 12.1、44.6 秒已结束。`audio/field_score/FieldScore.tscn` 和 `field_score.gd` 的 opening 为 shore_score，源自交接记录中的用户提供配乐 234849。SFX Signals 无 knockback 额外触发。环境与配乐均从工程现有 OGG 的采样 2,452,800 开始截取。两端各加 8 ms 斜坡避免单镜边界爆音。未使用旧 MP3 重新混录，整套商业与公开用途授权仍待核。
- `source/audio/inputs.json` 保存本卡输入与手册表散列。四份实际用音与主目录逐字节一致。波形图使用 `assets/fonts/noto-sans-sc/font.ttf`，散列与同目录 `font.json` 相符，许可证为 `licenses/OFL.txt`。无资产召回、付费生成、对外上传、发行或供应商任务。

## 复核结论与未决项

**S07 声音，客观测量通过，听感与画面对齐待审。** 第一版响度 −20.29 LUFS 未达标，保留 `review/audio/level_check_01.json` 的配方与散列。第二版通过共同对白音量曲线保护瞬态，保持配乐与双敲连续。湿声采用 95 Hz 高通、8.1 kHz 低通、630 Hz 轻度共鸣和 6.75–16.25 ms 低电平早反射。无总线限幅，未增加敲击。完整参数见 `source/audio/mix.json`。逐声道峰值、零边沿、直流偏移、尾音与单声道数据见 `review/audio/signals.json`。两版均没有削波。单声道 300–4,000 Hz 人声相对背景高 12.05 dB，开头 220 ms 在该频段低 2.05 dB，在 1–7.6 kHz 高 17.09 dB。耳机和手机单声道需重点听首词 Still、尾词 twice、两声材质及旁路音色。听感未签字。主代理核对成片两次触板误差、游戏触发、暂停和跳过。

**S08 字幕，文件通过，画内验证待审。** 仅一个英文提示，原句分两行 12、29 个字符。由零点显示至 2.533 s，在首敲前 47 ms 收起，按句间空格计为 16.5811 字符/秒。使用手册 `cg_qc.py` 原生 `decode`、`inspect_audio`、`subtitles` 对两版音频与字幕做独立检查，按 147/30 秒预算测得起止偏差均为 0 ms。未以该预算替代实际视频验收。画内安全区、手机遮挡与跨镜切换由主代理审看。

**S09–S10 连续性及来源，部分核对。** `review/audio/cues.csv` 含 64 项，25 条已绑定人声、25 条未绑定待听、12 条缺录、1 条物件声和 1 条文字。51 份 WAV 的散列、位深、声道、采样率、物理时长均匹配。未将候选升级。`review/audio/duration_exceptions.csv` 列出超窗的 above、cool、drawer、clock、waking，原长分别超 257.125、135.375、402.542、256.750、457.000 ms。heat 仅在假设沿用 110 ms 延迟时超出 3.5 ms。第七项为 E11 的静默尾段。S01–S06 由画面团队负责。本卡未导入 Godot、未启动游戏或改动 SDK。手册完整严格核查在主目录运行通过。工作树缺主目录未签入的压力阀 Release.tscn，工作树整表检查在此处停止。

## 复验和恢复

从整合后的项目根运行。使用 Python 3.13.15、NumPy 2.5.5、SciPy 1.18.1、Pillow 13.0.0、完整 FFmpeg 7.1 与 ffprobe 9.0.2。设置 `FFMPEG` 指向含 loudnorm 的本地完整二进制，`ASSET_ROOT` 为已安装的 game-3d-asset-production 0.22.4 目录。制作时依赖取自本机 uv 离线缓存。独立工作树给 `verify.py` 传 `--manual` 指向主项目的 `docs/handoff/cg-1223`。

```sh
python3 -B tools/cg_sound/verify.py --audio-cli "$ASSET_ROOT/scripts/audio/audio_cli.py"
python3 "$ASSET_ROOT/scripts/asset_cli.py" handoff --kind audio --input docs/execution/CG-1223/GRAVEFARE/SC00/P15/v001/review/audio/local_print.json --asset-id CG-SOUND --game-version 10a7876b
python3 -B docs/handoff/cg-1223/shots/validate.py --root . --strict
```

```text
P15_AUDIT cues=64 wav=51 exceptions=7 attacks=2 failures=0
P15_MIX tracks=8 frames=235200 LUFS=-16.03 dBTP=-2.29 SHA256=b91517bfe7cf7a443f187f8bfd0f918046ffb72a6793a7f76a88d4a22a226326 failures=0
P15_WAVEFORM 2560x1440 sha256=8c7ae91e975cba43d097d369cb264368db3bf52b10612fc4d00a88e01d836d1e
P15_PRINT files=17 audio_checks=2 subtitle_cps=16.5811 mono_ok=True failures=0
CG_SHOTBOOK_RESULT shots=78 cues=64 markers=73 refs=113 project_refs=86 optional_present=27 optional_missing=0 wav=51 reference_drift=0 failures=0
```

本地交接 `can_integrate=true`，`listening_review` 和 `runtime_check` 均为 `not_run`，`output_license=unknown`。技术收据 `review/audio/local_print.json` 对应真实本地成品。插件对 PCM24 分析时自动折为单声道，原文件双声道核查以 ffprobe 和独立解码为准。CG 完整视频检查另交主代理。后续若需重制，在独立副本按 `audit.py`、`mix.py`、`waveform.py`、`verify.py --record` 顺序执行并复审。整合后源脚本有意更改可能使整表严格散列检查报告差异，原证据只适用于制作基线。

本卡使用的局部检查入口为 game-validation 0.55.9，选择记录 `2569118c1e2e4520a423da3d972bc090`，本地指纹 `5a97bfaca2e40c1bf697ec8c9508dc6983a9fe6dcad2df34c967729a6a065b9f`。本次自有 `tmp/cg-sound-v001/` 已清除，所有本卡进程已退出，工作树只读盘点无清理候选。原有 35 个媒体改动未碰。工作树由主代理合并后处理。
