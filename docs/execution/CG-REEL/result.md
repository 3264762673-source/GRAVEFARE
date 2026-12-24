# CG-REEL · P15 实拍与审片工具

2026-12-23。P15 属于连续演出 `continuous_film`，按事件 0 的 `clean_plate_reference` 采样。工具分支 `cg1223-reel` 从 `fa89fdee` 起步，最小实拍版 `5a25af55`，完整工具版 `3a91554a`。南岸原场景、原相机、面罩和 CG-SOUND 指定的本地混音已实测。旧版在主观近景缺少敲击手套。新手套与接触面的画面和数值需在合入 CG-KNOCK 后复核。保留 53.680、54.690 两击和 54.740 静音回显。此卡交内部工具，不含正式审片片源。

| 产物 | SHA-256 |
|---|---|
| `tests/induction/cg_reel.gd` | `a0dae7a38535b0a516c8d62d8fd60e28cd6e78d0d5db54c599c6c49a1b0015f5` |
| `tools/cinematics/reel.py` | `3726baeb553a66af4b5c10e965538a7300456af42e944d61bf33c65a64783fec` |

## 合并后的复验

请将以下尖括号替换为本机实际绝对路径。工作区根目录先按 README 执行 `bash tools/install_webrtc_native.sh`。Studio 检查使用独占标签与独立存档，保留作者窗口模式。检查最终 stdout 须为 `passed`，日志须含 `CG_REEL_RESULT` 且 `failures=0`。每次取 stdout 的 `result.data.capture` 作为 CHECK_OUT，记录对应 run_id。引擎检查不要加 `--headless`。

```sh
engine-cli check run --project <项目根> --script <项目根>/tests/induction/cg_reel.gd --label cg-p15-001 --fps 30 --resolution 1280x720 --timeout 600 -- view=clean,clay,side,front width=2560 review_width=1920
engine-cli check run --project <项目根> --script <项目根>/tests/induction/cg_reel.gd --label cg-p15-skip --fps 30 --resolution 1280x720 --timeout 300 -- view=clean width=640 frames=0,77,108,146 verify=1
engine-cli check run --project <项目根> --script <项目根>/tests/induction/cg_reel.gd --label cg-p15-return --fps 30 --resolution 1280x720 --timeout 300 -- view=clean width=640 frames=0,77,108,146 verify=return
```

- 主观清样直接共享游戏的 World3D，独立 SubViewport 在目标像素尺寸渲染，3D 比例为 1。1280×720 只控制宿主窗口和面罩证据图。检查机位同步原相机的投影类型、尺寸、裁切面、遮罩与环境。检查不抢主窗口镜头。
- `view=clean` 用真实材质和接触效果。`clay,side,front` 为主观、固定侧、固定正向灰模，关闭冲击效果。`plain` 可补一轨真实材质无冲击。分开跑时在编码命令中逐个追加 `--capture`，同一视角只传一次。缺失 KnockStudy 与必要接口时中止。仅在旧版树上可显式选择 `view=baseline`。
- 预看可加 `frames=0,72,75,77,79,106,108,110,146` 与 `width=960 review_width=640`。局部帧 0 对应母帧 1533，实际采样秒数为 `(母帧+0.5)/30`。默认采集母帧 [1525,1688)，包括两侧各 8 帧。另在三个同步点作精确时刻测量，写入 capture.json 的 instants，不插帧。
- `view=track event=0 start=1525 end=1688` 使用母帧起止，出点不含。仅为将来授权留有 `view=track event=53 start=0 end=501` 的离线演出入口，单独实例化 LastSeat 与 ThroughOrders，调用原导演的画面采样，不启动第五关、不读票务、不授予进度。本卡未运行终章。两轨均可拆成连续小段，按 `--track` 独立编码。大段原生取帧注意 600 秒单次检查时限。
- `verify=1` 以真实按钮坐标注入触屏暂停与恢复，再发 tutorial_skip。 `verify=return` 从片尾前 10 帧起恢复 Orders 的正常时钟，记录前后 20 帧。两种模式都注入 InputMap 中的前进键，检查输入释放和角色位移。属于自动化输入，未覆盖真实设备体验。面罩文字以 54.950 秒时已完全显现的游戏原图独立取证。

## 本地编码

使用完整 FFmpeg 7.1 和 PATH 中的 ffprobe 9.0.2。Studio 精简版 FFmpeg 缺 zscale 等所需滤镜。运行于工程根目录。目标版本目录可以已有混音与字幕。工具不覆盖同名产物，重跑用空白输出目录。每个视角须完整覆盖 163 幅原图。短帧列表用于看图，不能当作成片输入。

```sh
python3 tools/cinematics/reel.py --capture <四机位CHECK_OUT> --controls <跳过CHECK_OUT> --controls <正常交还CHECK_OUT> --out docs/execution/CG-1223/GRAVEFARE/SC00/P15/v001 --ffmpeg <完整ffmpeg> --mix docs/execution/CG-1223/GRAVEFARE/SC00/P15/v001/master/stems/mix.wav
python3 docs/handoff/cg-1223/qc/cg_qc.py docs/execution/CG-1223/GRAVEFARE/SC00/P15/v001/review/P15_v001_clean.mp4 --profile review --kind shot --frames 147 --ffmpeg <完整ffmpeg> --json docs/execution/CG-1223/GRAVEFARE/SC00/P15/v001/qc/clean-technical.json
```

`--controls`、`--mix` 均可省略。混音须为 48 kHz 双声道，每通道 235200 个采样。附混只新增 `review/P15_v001_mix.mp4`。若未交齐正式视角或尺寸，仅可加 `--preview` 做完整低清试编，生成文件带 preview 前缀。可调 `--version`、`--preset`、`--crf` 和 `--ffprobe`。默认 `v001`、`fast`、审片 CRF 15、母版 CRF 9。

- `review/P15_v001_clean.mp4` 为无声无字主观，`clay`、`side`、`front` 独立。时码版显示局部号、母帧号和 30 fps 非丢帧时码。图条来自真实采样帧，接触点局部 77、108 各取前后两帧，原图在 `review/contacts/`。若检查接口提供接触点世界坐标，正侧视图条用同一深度的投影长度绘制 10 mm 标尺。
- `master/P15_v001_clean.mp4` 为原尺寸 10 位 4:4:4 H.264。源自 Godot 8 位全范围 sRGB PNG，用 zscale 在高精度中间格式下做 BT.709 传递函数、矩阵和有限范围转换。10 位容器不增加原始渲染精度。审片用 8 位 4:2:0 兼容播放。余量分别在 `master/handles/<view>/head` 和 `tail`，不计入 147 帧。需要留存全部无损源帧时，清理检查目录前由整合人将选定原始序列归档。
- `qc/P15_v001/` 保留每视角采样 JSON、逐帧 CSV 与源图哈希、完整解码的 PTS 及文件哈希。可选控制检查产生 game_visor_54950.png、skip.json、return.json、handoff/ 和 handoff.png。叠合图按片尾 −1 对游戏 +0、−2 对 +1 依次配对。按画面和数据复核全部证据后再作艺术与接入判断。

## 本地证据

工作树测试均用 Godot 4.7.2.stable.editor_host.custom_build，Apple M2，OpenGL 4.1 Metal Compatibility。标签 `cg-reel-v001`。前两轮用首版取帧脚本和 960×540 窗口，后续 1280×720 并指定 30 fps。下表各轮均 `passed`，`project_changed=false`，标记失败数为 0。

| run_id | 实际检查 | 结果 |
|---|---|---|
| 20261223-145103-cg-reel-v001-21fb | baseline，局部 0、77、108、146，原生 2560×1440 | 9 项，已查看 1610 帧。无 HUD，旧版没有前景敲击。此帧 SHA-256 前缀 3cafee73cdec |
| 20261223-145133-cg-reel-v001-db7a | baseline，逐帧列出局部 −8 至 154 | 327 项，连续 163 帧 |
| 20261223-145613-cg-reel-v001-5569 | baseline，640×360，完整采样和首版控制检查 | 185 项，提取真实面罩图、连续序列和编码输入 |
| 20261223-150229-cg-reel-v001-5b44 | baseline，640×360，四帧，verify=1 | 33 项，52.066667 秒暂停，恢复至 52.166667 秒。跳过后第 1 帧响应前进，10 帧内位移 1.261 m |
| 20261223-150250-cg-reel-v001-d495 | 同上，verify=return | 63 项，交接前位置和方向误差为 0 m、0°。第 1 帧响应前进，10 帧内位移 1.181 m |

编码实测用完整低清序列、两次新版控制记录与 CG-SOUND 的 `mix.wav`（SHA-256 前缀 b91517bfe7cf），选项 `--preview --preset veryfast`。清样、10 位母版、时码和混音四份均解码 147 帧，PTS 从 0 至 146000，每步 1000，时基 1/30000。混音解码每通道 235200 采样。余量原图 16 张，接触窗 10 张。已看时码、衔接、接触与控制叠合图。时码 L077/M1610、L108/M1641 和末帧 L146/M1679 对应。解码报告哈希前缀 ed751b6176f3。正式模式拒绝旧版，另测拒绝缺帧、错误 WAV、目标已存在。用随手册 cg_qc.py 检查低清清样，唯一失败项为预期的 640×360 低于审片尺寸，未把它作为合格成片。

冷导入 `20261223-144847-import-450b` 正式轮为 ok。快速检查 fmt/lint 完成，离线 build 因 WebRTC 缺类 API 而 incomplete。最终 `check scripts` 轮 `20261223-150203-scripts-5853` 状态 error，旧工作树的 field_echo_route.gd 第 89、100 行和 tests/seven/pressure_drive.gd 第 214 行引用缺失的 _first_cut、_core_cut。该失败已交主代理核对本地更新。没有修改旧脚本或 SDK。

S03、S05、S09 仅验证工具链与旧版实拍。S04 有旧版控制证据。S07 仅验证显式传入的技术音轨。整合后重新核验实际 P15，其他画面、声审、授权与人工批准均未代签。工作树未导入新绑定、未制作新动作、未运行终章、未改游戏和存档、未上传或发布。

本卡负责清理 `tmp/cg-reel-v001/` 和本次专用检查目录。各进程均已退出，已逐项核实暂存与九个独占检查目录清除。复验入口仅依赖提交的脚本、本地引擎和编解码器。后续由主代理合入、整合取帧及移除工作树。
