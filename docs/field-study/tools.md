# 钟楼断讯 · 工具与可复现环境

本关运行使用项目自带的 Godot 4.7.2 和 GameWave。下面的表格区分开发工具与玩家端依赖。GitHub 星数是本轮查看仓库页面时的约数，热度用于初筛。最终用项目适配程度、可复现性、许可和实测开销决定是否采用。

## 从原稿到实机

| 作业 | 选用的开源项目 | 实际落点 |
| --- | --- | --- |
| 碰撞、关卡、动画和渲染 | [Godot](https://github.com/godotengine/godot) 122k | 使用已安装的 4.7.2 定制编辑器。角色沿用本项目的蒙皮和动作库。独立的头盔、钟塔徽记和护臂跟随骨骼，背旗使用约束模拟，场景使用兼容渲染。 |
| 造型和网格 | [NumPy](https://github.com/numpy/numpy) 33.6k、[Trimesh](https://github.com/mikedh/trimesh) 3.8k | [建模脚本目录](../../tools/field)包含形体、材质坐标和法线生成。装饰件通过原始 GLB 的逆绑定矩阵变换到骨骼坐标。玩家端只使用烘焙资源。 |
| 声音 | [SciPy](https://github.com/scipy/scipy) 15.3k、[pyloudnorm](https://github.com/csteinmetz1/pyloudnorm) | [音效合成](../../tools/field/sfx_forge.py)和[配乐制作](../../tools/field/score_forge.py)。输出 WAV 与试听的整体响度分开验收。 |
| 画面 | [OpenCV](https://github.com/opencv/opencv) 92k、[Pillow](https://github.com/python-pillow/Pillow) 14.1k | [画面读数](skills/belfry-fps/scripts/read_frames.py)用于同机位差分和局部对比，浏览器测试用环形采样和像素差核实触控结果。保留原始截图。 |
| 输入 | [Playwright](https://github.com/microsoft/playwright) 102.4k | [横屏触控测试](../../tests/induction/field_web.py)通过本地 Chrome 触摸事件检验入口、跳过、开火、切换、开镜、收镜、暂停与恢复，只允许本机资源。 |
| 字体与资源 | [fontTools](https://github.com/fonttools/fonttools) 5.4k、[Brotli](https://github.com/google/brotli) 15.3k | 沿用现有主题、字体许可与构建工具。导出后检查实际字形、语言切换和浏览器读取。 |
| 交付 | [FFmpeg](https://github.com/FFmpeg/FFmpeg) 69.3k | 检查 Godot Movie Maker 实机录像的时间轴和 EBU R128 响度，输出 H.264/AAC。素材和画面来自本项目。 |
| 依赖与脚本 | [uv](https://github.com/astral-sh/uv) 93.2k、[Ruff](https://github.com/astral-sh/ruff) 51.9k | 分离开发依赖，检查新增 Python 脚本。不会把这些开发工具或虚拟环境放进游戏包。 |

本机版本为 Python 3.13、NumPy 2.5.5、Trimesh 4.7.4、SciPy 1.18.1、Pillow 13.0.0、OpenCV 4.12.0.88、pyloudnorm 0.2.0、imageio-ffmpeg 0.6.0、Playwright 1.64.1、fontTools 4.51.0、Brotli 1.2.1 与 Ruff 0.13.1。项目环境保留在 `.venv`，补充工具位于 `tmp/oath/lab`。这些是本机记录，克隆工程无需这些目录即可使用已烘焙的资源。

## 可复用的技能与 MCP

- [本项目的 belfry-fps](skills/belfry-fps/SKILL.md)含比较方法、岗位交接卡与读帧脚本。安装副本用于下一轮迭代。
- [wshobson/agents](https://github.com/wshobson/agents) 提供 `godot-gdscript-patterns`。[edemaistre/godot-expert-skills](https://github.com/edemaistre/godot-expert-skills) 提供 `godot-expert`、`godot-3d-world`、`godot-animation`、`godot-audio`、`godot-performance-export`、`godot-rendering-lighting`、`godot-shaders`、`godot-vfx`。这九个技能与本项目技能已安装在本机 Codex 技能目录。遇到冲突时以项目 AGENTS 和已安装版本文档为准。
- 项目本机配置登记了 `godot_studio` 与 `godot_reference`。前者连接随 GameStudio 提供的编辑器服务，后者是本次写的只读本地适配器，查询内置 API 与 [Godot 官方指南](https://github.com/godotengine/godot-docs)。两者均完成初始化和工具列表调用。参考服务还实查了 `Skeleton3D.find_bone`。启动新 Codex 会话后可重新发现，当前会话使用了 Godot 命令行复核。
- [Coding-Solo/godot-mcp](https://github.com/Coding-Solo/godot-mcp) 作为候选做过依赖获取尝试，注册表请求未完成。未启用此第三个服务。机器专用的绝对路径不纳入共享代码和分发包。

## 重建入口

先按[工程说明](../../README.md)设定 `GODOT_BIN` 并安装本地 WebRTC，再在项目根目录执行所需脚本。只重建改动对应的资产。以下示例重建英雄的头盔和胸甲，以及教学角色的手套姿势。

```sh
bash tools/install_webrtc_native.sh
PYTHONPATH=tmp/oath/lab .venv/bin/python tools/field/regalia.py
PYTHONPATH=tmp/oath/lab .venv/bin/python tools/field/relics.py
"$GODOT_BIN" --headless --path . --editor --import --quit
"$GODOT_BIN" --headless --path . --script res://tools/field/build_performer.gd
"$GODOT_BIN" --path . --resolution 844x390 --fixed-fps 60 --audio-driver Dummy --script res://tests/induction/field_film.gd
```

脚本退出码和 `FIELD_FILM_RESULT` 应分别为零和零失败。再检查日志里的脚本、着色器、资源错误和残留引用。截图在 `tmp/oath/film`。横屏窗口、固定时间步、实际帧间隔和真机指标各自记录。
