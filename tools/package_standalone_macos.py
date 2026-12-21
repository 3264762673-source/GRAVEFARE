#!/usr/bin/env python3
"""Build a self-contained Apple Silicon macOS app from this project.

The app bundles the Godot 4.7.2 debug runtime, a PCK exported through the
existing ``macOS Native`` preset, licenses and a Chinese quick-start note. It
does not bind a GameWave game ID, resolve a platform URL or publish anything.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import plistlib
import re
import shutil
import subprocess
import tempfile
import zipfile
from pathlib import Path

from godot_import import import_project, run_godot


APP_NAME = "BRAINROT.EXE"
RUNTIME_NAME = "godot-runtime"
BUNDLE_IDENTIFIER = "local.brainrot.exe.standalone"
ENGINE_ROOT = Path("/Users/kl/Desktop/GameStudio.app/Contents/Resources/engine")
DEFAULT_GODOT = ENGINE_ROOT / "godot.macos.editor.arm64.editor_host"
DEFAULT_RUNTIME = ENGINE_ROOT / "godot.macos.template_debug.arm64"


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(block)
    return digest.hexdigest()


def version_of(binary: Path) -> str:
    result = subprocess.run([str(binary), "--version"], capture_output=True, text=True, timeout=30)
    if result.returncode or not result.stdout.strip():
        raise ValueError(f"Unable to run {binary}: {result.stderr.strip()}")
    return result.stdout.strip().splitlines()[0]


def project_version(root: Path) -> str:
    match = re.search(r'(?m)^config/version="([^"]+)"$', (root / "project.godot").read_text())
    if not match:
        raise ValueError("project.godot has no application config/version")
    return match.group(1)


def prepare_project(root: Path, destination: Path) -> None:
    ignored = shutil.ignore_patterns(
        ".git", ".godot", ".venv", "__pycache__", ".pytest_cache", ".DS_Store",
        "tmp", "export", "release", "webrtc_native",
    )
    shutil.copytree(root, destination, ignore=ignored)
    settings = destination / "project.godot"
    text = settings.read_text()
    uid_paths = {
        path.read_text().strip(): "res://" + path.with_suffix("").relative_to(destination).as_posix()
        for path in destination.rglob("*.gd.uid")
    }
    for uid, path in uid_paths.items():
        text = text.replace('"*' + uid + '"', '"*' + path + '"').replace('"' + uid + '"', '"' + path + '"')
    settings.write_text(text)


def list_pack(godot: Path, pack: Path, work: Path) -> list[str]:
    runtime = work / "pack-list-runtime"
    runtime.mkdir(parents=True, exist_ok=True)
    script = work / "list_pack.gd"
    script.write_text(
        "extends SceneTree\n"
        "\n"
        "func _walk(path: String, files: Array[String]) -> void:\n"
        "\tvar directory := DirAccess.open(path)\n"
        "\tif directory == null:\n"
        "\t\treturn\n"
        "\tdirectory.list_dir_begin()\n"
        "\tvar name := directory.get_next()\n"
        "\twhile name != \"\":\n"
        "\t\tif not name.begins_with(\".\"):\n"
        "\t\t\tvar child := path.path_join(name)\n"
        "\t\t\tif directory.current_is_dir():\n"
        "\t\t\t\t_walk(child, files)\n"
        "\t\t\telse:\n"
        "\t\t\t\tfiles.append(child)\n"
        "\t\tname = directory.get_next()\n"
        "\tdirectory.list_dir_end()\n"
        "\n"
        "func _initialize() -> void:\n"
        "\tvar files: Array[String] = []\n"
        "\t_walk(\"res://\", files)\n"
        "\tfiles.sort()\n"
        "\tprint(\"PACK_FILES \" + JSON.stringify(files))\n"
        "\tquit(0)\n"
    )
    output = run_godot(godot, runtime, "--main-pack", str(pack), "--script", str(script))
    receipts = [line for line in output.splitlines() if line.startswith("PACK_FILES ")]
    if len(receipts) != 1:
        raise RuntimeError("Unable to list exported PCK contents")
    return json.loads(receipts[0].removeprefix("PACK_FILES "))


def check_pack(files: list[str]) -> None:
    forbidden = [name for name in files if name.startswith((
        "res://tests/", "res://docs/", "res://tools/", "res://export/",
        "res://release/", "res://addons/webrtc_native/",
    ))]
    if forbidden:
        raise RuntimeError(f"Development files entered the PCK: {forbidden[:4]}")
    demos = [name for name in files if re.search(r"(?:Demo\.tscn|_demo\.gd)(?:\.remap)?$", name)]
    if demos:
        raise RuntimeError(f"Demo scenes entered the PCK: {demos[:4]}")
    if not any(name.startswith("res://assets/fonts/") for name in files):
        raise RuntimeError("The PCK has no bundled font resources")
    if "res://project.binary" not in files:
        raise RuntimeError("The PCK has no project.binary")


def readme_text(version: str, runtime_version: str, signed: bool) -> str:
    signature_state = "已做 ad-hoc 签名但未公证" if signed else "未签名、未公证"
    signature = ("本包没有 Apple 开发者 ID 签名，也未做 Apple 公证；ad-hoc 签名只用于本机运行。"
                 if signed else "本包未签名，也未做 Apple 公证。")
    return f"""BRAINROT.EXE 独立版（Apple Silicon / macOS）

版本：{version}
引擎：Godot {runtime_version}（debug 运行时，不是官方 release 模板）

启动
1. 双击 BRAINROT.EXE.app。
2. 本包为 Apple Silicon 本地构建，{signature_state}；Gatekeeper 可能拦截。
   仅在你信任此本地构建、并已核对来源时，才通过 Finder 右键点 App、选择“打开”。
3. 不需要安装 Godot、Python、平台账号，也不需要联网服务。

操作
WASD 移动，鼠标转向，左键开火，右键瞄准，Shift 冲刺，空格跳跃，
R 换弹，F 近战，Q 踢击，E 交互，X 超频，滚轮切换武器，Esc 暂停，T 跳过教程。
数字键 1-6 选枪，同一数字再按一次，在该槽的几把枪之间切换：
  1 近战（斧／电锯）  2 手枪（Glock／左轮）  3 霰弹（MP-133／双管）
  4 步枪（AK／加特林，加特林要按住开火让枪管转起来）
  5 能量（等离子／轨道炮）  6 重武器（火箭筒／榴弹发射器，爆炸有自伤）
四个流派：血肉（近战／霰弹）、精准（手枪／轨道炮）、弹幕（AK／加特林／等离子）、
爆破（火箭／榴弹）；同流派连续击杀会叠连锁，武器芯片下方的圆点是连锁层数，3 层和 5 层时屏幕边缘发光。
每章捡到两把新枪，拿枪后附近会有一波伏击，清完掉血包和弹药。
开门、拿钥匙、推开暗墙之后，门后和旁边的暗格里会冲出更多敌人，清完一组掉血包和弹药；
进门前先留好弹药和退路。怪物血量比上一版低（刷屏者 45、键盘侠 65、巨像 450）。
手机：左上圆形芯片点选武器，切枪键按顺序循环。

数据与边界
- 存档和设置由 Godot 写入系统用户目录：
  ~/Library/Application Support/Godot/app_userdata/脑腐清除计划 BRAINROT.EXE
- {signature}没有 GameWave 平台绑定、上传或发布材料。
- 包内不含 tests、docs、tools 目录、编辑器或 WebRTC 构建工具；启动不需要 Python 或构建脚本。
- 这是本地单机基线包，不宣称完整通关验收。
"""


def build_app(
    staging: Path, pack: Path, runtime: Path, version: str, runtime_version: str,
    *, icon: Path | None = None, region: str = "zh_CN",
    copyright_text: str = "BRAINROT.EXE local standalone build",
) -> dict:
    app = staging / f"{APP_NAME}.app"
    macos = app / "Contents" / "MacOS"
    resources = app / "Contents" / "Resources"
    licenses = resources / "licenses"
    macos.mkdir(parents=True)
    licenses.mkdir(parents=True)
    shutil.copy2(runtime, macos / RUNTIME_NAME)
    (macos / RUNTIME_NAME).chmod(0o755)
    launcher = macos / APP_NAME
    launcher.write_text(
        "#!/bin/sh\n"
        "set -e\n"
        'HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)\n'
        f'exec "$HERE/{RUNTIME_NAME}" --main-pack "$HERE/../Resources/game.pck" "$@"\n'
    )
    launcher.chmod(0o755)
    shutil.copy2(pack, resources / "game.pck")
    (app / "Contents" / "PkgInfo").write_text("APPL????")

    info = {
        "CFBundleDevelopmentRegion": region,
        "CFBundleDisplayName": APP_NAME,
        "CFBundleExecutable": APP_NAME,
        "CFBundleIdentifier": BUNDLE_IDENTIFIER,
        "CFBundleInfoDictionaryVersion": "6.0",
        "CFBundleName": APP_NAME,
        "CFBundlePackageType": "APPL",
        "CFBundleShortVersionString": version,
        "CFBundleVersion": "1",
        "CFBundleSupportedPlatforms": ["MacOSX"],
        "LSApplicationCategoryType": "public.app-category.action-games",
        "LSMinimumSystemVersion": "11.0",
        "NSHighResolutionCapable": True,
        "NSHumanReadableCopyright": copyright_text,
    }
    if icon is not None:
        if icon.suffix != ".icns" or icon.is_symlink() or not icon.is_file():
            raise ValueError(f"Expected a local .icns file: {icon}")
        shutil.copyfile(icon, resources / icon.name)
        info["CFBundleIconFile"] = icon.name
    with (app / "Contents" / "Info.plist").open("wb") as stream:
        plistlib.dump(info, stream, sort_keys=True)

    # License paths belong to the source project, not the disposable copy.
    root = Path(__file__).resolve().parents[1]
    license_sources = {
        ENGINE_ROOT / "licenses/godot/LICENSE.txt": "Godot-LICENSE.txt",
        ENGINE_ROOT / "licenses/godot/COPYRIGHT.txt": "Godot-COPYRIGHT.txt",
        root / "assets/fonts/noto-sans-sc/licenses/OFL.txt": "NotoSansSC-OFL.txt",
        root / "assets/fonts/noto-serif-sc/licenses/OFL.txt": "NotoSerifSC-OFL.txt",
        root / "assets/fonts/zcool-qingke-huangyou/licenses/OFL.txt": "ZCOOLQingKeHuangYou-OFL.txt",
        root / "assets/fonts/cormorant-garamond/licenses/OFL.txt": "CormorantGaramond-OFL.txt",
        root / "addons/gamewave_sdk/third_party/netfox/LICENSE": "netfox-LICENSE.txt",
        root / "addons/gamewave_sdk/third_party/netfox.internals/LICENSE": "netfox-internals-LICENSE.txt",
    }
    for suffix in ("", "JP", "KR", "SC", "TC"):
        source = root / f"assets/fonts/generated/NotoSans{suffix}-OFL.txt"
        license_sources[source] = f"NotoSans{suffix}-Generated-OFL.txt"
    for source, name in license_sources.items():
        if not source.is_file():
            raise ValueError(f"Missing license input: {source}")
        shutil.copy2(source, licenses / name)

    will_sign = shutil.which("codesign") is not None
    note = readme_text(version, runtime_version, will_sign)
    (resources / "README.txt").write_text(note)
    (staging / "README.txt").write_text(note)

    # Sign only after every sealed bundle file exists so the ad-hoc signature verifies.
    signing = {"attempted": False, "ad_hoc": False, "verified": False, "notarized": False}
    if will_sign:
        signing["attempted"] = True
        result = subprocess.run(
            ["codesign", "--force", "--deep", "--sign", "-", str(app)],
            capture_output=True, text=True,
        )
        if result.returncode == 0:
            signing["ad_hoc"] = True
            verify = subprocess.run(
                ["codesign", "--verify", "--deep", "--strict", str(app)],
                capture_output=True, text=True,
            )
            signing["verified"] = verify.returncode == 0
            if not signing["verified"]:
                signing["verify_error"] = (verify.stderr or verify.stdout).strip()
        else:
            signing["error"] = (result.stderr or result.stdout).strip()
    if shutil.which("spctl"):
        gatekeeper = subprocess.run(["spctl", "-a", "-vv", str(app)], capture_output=True, text=True)
        signing["gatekeeper"] = "accepted" if gatekeeper.returncode == 0 else "rejected"
    return {"app": app, "signing": signing}


def make_zip(staging: Path, output: Path) -> None:
    output.parent.mkdir(parents=True, exist_ok=True)
    temporary = output.with_name(output.name + ".part")
    temporary.unlink(missing_ok=True)
    result = subprocess.run(
        ["ditto", "-c", "-k", "--norsrc", "--noextattr", str(staging), str(temporary)],
        capture_output=True, text=True,
    )
    if result.returncode:
        temporary.unlink(missing_ok=True)
        raise RuntimeError("ditto failed: " + (result.stderr or result.stdout).strip())
    os.replace(temporary, output)


def check_zip(output: Path, pack: Path, version: str) -> None:
    with zipfile.ZipFile(output) as archive:
        damaged = archive.testzip()
        if damaged is not None:
            raise RuntimeError(f"ZIP CRC verification failed: {damaged}")
        names = archive.namelist()
        required = [
            f"{APP_NAME}.app/Contents/Info.plist",
            f"{APP_NAME}.app/Contents/MacOS/{APP_NAME}",
            f"{APP_NAME}.app/Contents/MacOS/{RUNTIME_NAME}",
            f"{APP_NAME}.app/Contents/Resources/game.pck",
            f"{APP_NAME}.app/Contents/Resources/README.txt",
        ]
        for name in required:
            if name not in names:
                raise RuntimeError(f"ZIP is missing {name}")
        forbidden = [
            name for name in names
            if any(part in {"tests", "docs", "tools"} for part in name.split("/")[:-1])
        ]
        if forbidden:
            raise RuntimeError(f"Development directories entered the ZIP: {forbidden[:4]}")
        junk = [name for name in names if name.startswith("__MACOSX/") or name.endswith(".DS_Store")]
        if junk:
            raise RuntimeError(f"Unwanted macOS archive metadata entered the ZIP: {junk[:4]}")
        launcher = archive.getinfo(f"{APP_NAME}.app/Contents/MacOS/{APP_NAME}")
        if not launcher.external_attr >> 16 & 0o111:
            raise RuntimeError("The app launcher lost its executable bit")
        for name in (f"{APP_NAME}.app/Contents/Resources/README.txt", "README.txt"):
            note = archive.read(name).decode("utf-8")
            if "xattr" in note.lower() or "quarantine" in note.lower():
                raise RuntimeError(f"{name} still suggests disabling macOS quarantine")
            boundary_zh = "未公证" in note and "信任" in note
            boundary_en = "not notarized" in note and "only if you trust" in note
            if not (boundary_zh or boundary_en):
                raise RuntimeError(f"{name} does not state the unsigned/trust boundary")

    with tempfile.TemporaryDirectory(prefix="brainrot-standalone-unzip-") as temporary:
        extracted = Path(temporary)
        subprocess.run(["ditto", "-x", "-k", str(output), str(extracted)], check=True)
        app = extracted / f"{APP_NAME}.app"
        with (app / "Contents/Info.plist").open("rb") as stream:
            info = plistlib.load(stream)
        if info.get("CFBundleExecutable") != APP_NAME or info.get("CFBundleShortVersionString") != version:
            raise RuntimeError("Extracted Info.plist is invalid")
        if sha256(app / "Contents/Resources/game.pck") != sha256(pack):
            raise RuntimeError("Extracted game.pck differs from the exported PCK")
        if not os.access(app / "Contents/MacOS" / APP_NAME, os.X_OK):
            raise RuntimeError("Extracted launcher is not executable")
        if (app / "Contents/_CodeSignature").is_dir():
            verify = subprocess.run(
                ["codesign", "--verify", "--deep", "--strict", str(app)],
                capture_output=True, text=True,
            )
            if verify.returncode:
                raise RuntimeError("Extracted ad-hoc signature is invalid: " + (verify.stderr or verify.stdout).strip())


def main() -> None:
    root = Path(__file__).resolve().parents[1]
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", default=os.environ.get("GODOT_BIN", str(DEFAULT_GODOT)))
    parser.add_argument("--runtime", default=str(DEFAULT_RUNTIME))
    parser.add_argument("--out", type=Path, default=root / "export" / f"{APP_NAME}-macos-arm64.zip")
    parser.add_argument("--work-dir", type=Path, default=root / "tmp" / "pack01" / "build")
    parser.add_argument("--keep-work", action="store_true")
    args = parser.parse_args()
    godot, runtime = Path(args.godot).resolve(), Path(args.runtime).resolve()
    output = args.out.resolve()
    work_root = args.work_dir.resolve()
    try:
        if not godot.is_file() or not runtime.is_file():
            raise ValueError("The fixed Godot editor and debug runtime must both exist")
        godot_version = version_of(godot)
        runtime_version = version_of(runtime)
        if not godot_version.startswith("4.7.2.") or not runtime_version.startswith("4.7.2."):
            raise ValueError(f"Godot 4.7.2 is required; editor={godot_version} runtime={runtime_version}")
        work_root.mkdir(parents=True, exist_ok=True)
        work = Path(tempfile.mkdtemp(prefix="standalone-", dir=work_root))
        try:
            project = work / "project"
            prepare_project(root, project)
            print("Cold importing a private project copy...", flush=True)
            import_project(godot, project)
            print("Exporting macOS Native PCK...", flush=True)
            pack = work / "game.pck"
            run_godot(godot, project, "--export-pack", "macOS Native", str(pack))
            if not pack.is_file():
                raise RuntimeError("The exporter did not produce a PCK")
            with pack.open("rb") as stream:
                magic = stream.read(4)
            if magic != b"GDPC":
                raise RuntimeError("The exporter did not produce a valid PCK")
            files = list_pack(godot, pack, work)
            check_pack(files)

            version = project_version(root)
            staging = work / "staging"
            staging.mkdir()
            built = build_app(staging, pack, runtime, version, runtime_version)
            signing = built["signing"]
            if signing["attempted"] and not signing["verified"]:
                raise RuntimeError("Ad-hoc code signing failed: " + signing.get("verify_error", signing.get("error", "")))
            make_zip(staging, output)
            check_zip(output, pack, version)
            record = {
                "app": APP_NAME,
                "bundle_id": BUNDLE_IDENTIFIER,
                "version": version,
                "architecture": "arm64",
                "godot_editor": {"path": str(godot), "version": godot_version},
                "runtime": {"path": str(runtime), "version": runtime_version, "kind": "template_debug"},
                "pck": {"bytes": pack.stat().st_size, "sha256": sha256(pack), "files": len(files)},
                "zip": {"path": str(output), "bytes": output.stat().st_size, "sha256": sha256(output)},
                "signing": built["signing"],
            }
            record_path = output.with_suffix(".json")
            record_path.write_text(json.dumps(record, ensure_ascii=False, indent=2) + "\n")
            print(json.dumps(record, ensure_ascii=False), flush=True)
        finally:
            if not args.keep_work:
                shutil.rmtree(work, ignore_errors=True)
    except (OSError, ValueError, RuntimeError, subprocess.SubprocessError, KeyError) as error:
        parser.exit(1, f"Standalone macOS package failed: {error}\n")


if __name__ == "__main__":
    main()
