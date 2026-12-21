"""Verify and wrap the client's Apple Silicon pack from a completed World build."""

from __future__ import annotations

import argparse
from importlib import import_module
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import zipfile

if __package__:
    from .greyline_contents import CHAPTERS, EDITION, OBSOLETE_AUDIO, REQUIRED
    from .greyline_pack_check import audit_offline, render_insignia
else:
    from greyline_contents import CHAPTERS, EDITION, OBSOLETE_AUDIO, REQUIRED
    from greyline_pack_check import audit_offline, render_insignia

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools"))
mac = import_module("package_standalone_macos")

NAME = EDITION


def readme(version: str, runtime_version: str, signed: bool) -> str:
    signature = "locally signed" if signed else "unsigned"
    return f"""GRAVEFARE    /    LAST TRAIN OUT
Apple Silicon   ·   World {version}   ·   Godot {runtime_version} debug runtime

Open {NAME}.app for English.
For a debug preview in Simplified Chinese, open Chinese Subtitles.command
beside the app. Keep the launcher in the same folder as {NAME}.app.

This local build is {signature} and not notarized. Open it only if you trust
the source. The game shares the existing Godot save and settings folder.
No account or editor is needed. The build has not been published.

{CHAPTERS}
"""


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("release", type=Path)
    parser.add_argument("--name", default=NAME)
    args = parser.parse_args()
    if not args.name or args.name in {".", ".."} or Path(args.name).name != args.name:
        parser.error("expected a single output name")
    release = args.release.resolve()
    manifest = json.loads((release / "manifest.json").read_text())
    ver = manifest["game"]["version"]
    pack = release / "client/native/macos-arm64/game.pck"
    out = ROOT / "export"
    out.mkdir(exist_ok=True)
    staging = out / args.name
    archive = out / f"{args.name}-macOS-arm64.zip"
    report = out / f"{args.name}-macOS-arm64.json"
    if any(os.path.lexists(file) for file in (staging, archive, report)):
        raise FileExistsError("Output already exists in the export directory")
    mac.APP_NAME = NAME
    mac.BUNDLE_IDENTIFIER = "local.greyline.spanwatch"
    mac.readme_text = readme
    work = ROOT / "tmp/oath/pack"
    work.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="standalone-", dir=work) as tmp:
        temp = Path(tmp)
        engine = Path(os.environ.get("GODOT_BIN", mac.DEFAULT_GODOT))
        audit = audit_offline(pack, "macos", engine)
        files = mac.list_pack(engine, pack, temp)
        mac.check_pack(files)
        for prefix in OBSOLETE_AUDIO:
            if any(path.startswith("res://" + prefix) for path in files):
                raise ValueError(f"Unexpected non-English audio in pack at {prefix}")
        for required in REQUIRED + (
            "game/v2/level/V2Hall.tscn",
            "assets/models/PROP-C4-BARRICADE/PROP-C4-BARRICADE.tscn",
            "assets/models/PICK-TREASURE/PICK-TREASURE.tscn",
            "effects/squad/toon/toon_body.gdshader",
        ):
            if not any(path.startswith("res://" + required) for path in files):
                raise ValueError("Missing pack entry " + required)
        folder = temp / "app"
        stamps = render_insignia(temp / "icons")
        built = mac.build_app(
            folder, pack, mac.DEFAULT_RUNTIME, ver, mac.version_of(mac.DEFAULT_RUNTIME),
            icon=stamps / "Seven.icns", region="en",
            copyright_text=f"{NAME} local offline preview",
        )
        if mac.sha256(built["app"] / "Contents/Resources/game.pck") != audit["pck_sha256"]:
            raise ValueError("Application does not use the inspected preview")
        if not built["signing"]["verified"]:
            raise ValueError(built["signing"])
        home = temp / "home"
        home.mkdir()
        run = subprocess.run(
            [
                str(built["app"] / "Contents/MacOS" / NAME),
                "--resolution",
                "844x390",
                "--audio-driver",
                "Dummy",
                "--quit-after",
                "240",
            ],
            cwd=temp,
            env=dict(os.environ, HOME=str(home)),
            capture_output=True,
            text=True,
            timeout=120,
        )
        log = run.stdout + "\n" + run.stderr
        (work / f"{args.name}.log").write_text(log)
        if (
            run.returncode
            or "D50_V2_WARM" not in log
            or "ERROR:" in log
            or "leaked" in log.lower()
        ):
            raise RuntimeError(log[-2400:])
        command = folder / "Chinese Subtitles.command"
        command.write_text(
            '#!/bin/sh\nset -eu\ncd "$(dirname "$0")"\n'
            f'exec "./{NAME}.app/Contents/MacOS/{NAME}" "$@" -- --preview-language=zh\n'
        )
        command.chmod(0o755)
        candidate = temp / "standalone.zip"
        # Set the ZIP UTF-8 flag for non-ASCII names. ditto can emit untagged
        # entries whose path is misread by standard ZIP readers.
        with zipfile.ZipFile(candidate, "x", zipfile.ZIP_DEFLATED, compresslevel=6) as bundle:
            for file in sorted(folder.rglob("*")):
                if file.is_file():
                    bundle.write(file, file.relative_to(folder).as_posix())
        mac.check_zip(candidate, pack, ver)
        folder.rename(staging)
        candidate.rename(archive)
    info = {
        "app": str(staging / f"{NAME}.app"),
        "sha256": mac.sha256(archive),
        "pck_sha256": mac.sha256(pack),
        "preview": audit,
        "size": archive.stat().st_size,
        "version": ver,
        "verified": True,
        "notarized": False,
    }
    report.write_text(
        json.dumps(info, ensure_ascii=False, indent=2) + "\n"
    )
    print("FIELD_MAC_RESULT", json.dumps(info, ensure_ascii=False))


if __name__ == "__main__":
    main()
