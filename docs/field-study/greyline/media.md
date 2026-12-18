# 随车手册与录像

[随车手册](../../../export/灰线末班车-随车手册.html)在本机直接打开。若要换到另一台设备，完整解压[随车合辑](../../../export/灰线末班车-随车合辑.zip)，保留里面的相对路径。手册用内嵌图片展示概念画、舞台和四种异种的三个姿态。四部录像、配乐和两份游戏压缩包都从同目录打开。Web 游戏需按包内说明启动本机服务，手册自身不需要服务或外网。

## 影片

录制使用原生 Godot 4.7.2 Movie Maker。影片所用内容为 RC3，分辨率 1280×720。交付游戏 RC4 增加了铸造所片头遮罩下的回水材质预绘，见[实测帧时](frame-time.md)。录制采用固定步长，不反映玩家设备上的实际帧率。连续通关中按键由脚本发出，角色按正常移动、遭遇、受击和通关规则前进，未跳关、传送或开无敌。

| 影片 | 时长 | 采样 | 内容 |
| --- | ---: | ---: | --- |
| [两章实机](../../../export/灰线末班车-两章实机.mp4) | 249.700 秒 | 7,491 帧，30 fps | 触屏布局。从主菜单经第一章结算进入第二章，先高阀。18 个索引含站台，30 句普通话。 |
| [泵房支线](../../../export/灰线末班车-泵房支线.mp4) | 96.667 秒 | 2,900 帧，30 fps | 键鼠输入。另一次双章连跑截取第二章，先低阀。4 个索引，14 句对白。 |
| [异种观察](../../../export/灰线末班车-异种观察.mp4) | 25.033 秒 | 751 帧，30 fps | 钟楼单独布光，暂停敌人 AI，改变展示时钟。观察冠刺、鳃膜、肋弓、甲片和骨骼动作。 |
| [七式近景](../../../export/灰线末班车-七式近景.mp4) | 18.567 秒 | 1,114 帧，60 fps | 测试在铸造所放入重甲并制造可处刑时机，通过真实开火键触发。保留每式的起手、两次接触和收势。 |

两条完整路线各 154 项检查通过，均为零死亡。前者击败 44 和 31 个目标，后者为 44 和 28。重启后旧战役数据与最初一致。近景独立验证了 2,278 项异种姿态与取景、2,447 项处刑接触与镜头状态。近景的计数含逐帧判断，不表示独立动作数量。原始数据在 `tmp/answer/through/{greyFilm,greyPump,greyCast,greyHits}/play/` 下的 `result.json` 和 `reel.json`。

## 音画核对

[原声](../../../export/灰线末班车-原声.m4a)含十一段音乐，128.52 秒。包括十段本轮写作的主题与原有中继音，两个关阀顺序都可以试听。[配乐笔记](score.md)给出动机、音量和具体合成方法。

游戏自带中文字幕。两章录像和泵房录像的 MP4 另含可关闭的英文字幕，使用项目原有翻译，按绘制帧确定英文起始时间。手册提供可点击的中英对照。四份视频编码后核对章节数量与位置、每章中点的原始帧、立体声电平和画音轨长度。各片音画总时长差不超过 16 ms。这是整段长度比较，不代表每个瞬间的同步误差。

[对白检查](../../../tools/field/greyline_voice_check.py)将交付 MP4 的 AAC 解码，取单声道 24 kHz，再与项目中的原始语音做相关匹配。两条路线共 44 次匹配、32 份不同录音，最小相关系数分别为 0.8018 和 0.8825。原声文件起点相对记录的字幕标记早 43.54 至 57.54 ms，包含文件前导的安静部分。每句的末尾距标记结束至少 329 ms。结果见 `tmp/answer/guide02/match.json`。这项测试无法判断真人听感。

[手册测试](../../../tests/induction/field_book.py)在无网络的 Chrome 临时配置中覆盖 1360×900、390×844、320×620、844×390、1024×768，372 项通过。检查首播后的控制条可见性、所有章节与曲目、台词跳转、姿态切换、放大图、键盘关闭和本地文件链接。离线合辑内的八份文件均与外部文件逐一做 SHA-256 比对。手册截图和记录在 `tmp/answer/guide02/`。

## 复查方法

从工程根目录运行。按工程 README 准备 Godot、WebRTC 和资源导入。制作工具需要 Python 3.11 或更新版本、OpenCV、NumPy、SciPy、FFmpeg 及安装了 Chrome 的 Playwright。选择新的临时目录前缀，不覆盖先前录制。编码成功、检查通过且交付哈希相同后才允许移除本轮临时 AVI。

```sh
mkdir -p tmp/answer
out="$(mktemp -d "$PWD/tmp/answer/review.XXXXXX")"
prefix="$(basename "$out" | tr -d .)"
python3 tools/field/greyline_capture.py "$GODOT_BIN" cast seven ride pump \
  --out "$out" --prefix "$prefix" --discard-verified-avi
folder="$PWD/tmp/answer/through/$prefix"
python3 tools/field/greyline_voice_check.py "$out/check.json" --release "$out" \
  --ride "${folder}greyFilm/play" --pump "${folder}greyPump/play"
python3 tools/field/grey_score.py --audit --suite --dest "$out/album"
cp "$out/album/greyline-suite.m4a" "$out/灰线末班车-原声.m4a"
cp export/灰线末班车-Web.zip export/灰线末班车-macOS-arm64.zip "$out/"
python3 tools/field/greyline_book.py --out "$out" --album "$out/album" --bundle \
  --ride "${folder}greyFilm/play" --pump "${folder}greyPump/play" \
  --cast "${folder}greyCast/play" --seven "${folder}greyHits/play"
python3 tests/induction/field_book.py "$out/screens" --book "$out/灰线末班车-随车手册.html"
```
