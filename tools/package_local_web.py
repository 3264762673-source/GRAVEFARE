#!/usr/bin/env python3
"""Package a prepared Godot Web export with a local launcher and redistribution licenses."""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import shutil
import tempfile
import zipfile
from pathlib import Path

APP_NAME = "Last Train Out"


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(block)
    return digest.hexdigest()


def main() -> None:
    root = Path(__file__).resolve().parents[1]
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path, help="Prepared export containing index.html and gamewave-web-pack")
    parser.add_argument("--out", type=Path, default=root / "export" / f"{APP_NAME}-Web.zip")
    args = parser.parse_args()
    source = args.directory.resolve()
    output = args.out.resolve()
    for name in ("index.html", "index.js", "index.wasm", "index.pck", "gamewave-web-pack/manifest.json"):
        if not (source / name).is_file():
            parser.error(f"missing prepared Web artifact: {source / name}")
    launcher = root / "tools" / "local_web"
    licenses = {
        Path("/Users/kl/Desktop/GameStudio.app/Contents/Resources/engine/licenses/godot/LICENSE.txt"): "Godot-LICENSE.txt",
        Path("/Users/kl/Desktop/GameStudio.app/Contents/Resources/engine/licenses/godot/COPYRIGHT.txt"): "Godot-COPYRIGHT.txt",
        root / "assets/fonts/noto-sans-sc/licenses/OFL.txt": "NotoSansSC-OFL.txt",
        root / "assets/fonts/noto-serif-sc/licenses/OFL.txt": "NotoSerifSC-OFL.txt",
        root / "assets/fonts/zcool-qingke-huangyou/licenses/OFL.txt": "ZCOOLQingKeHuangYou-OFL.txt",
        root / "assets/fonts/cormorant-garamond/licenses/OFL.txt": "CormorantGaramond-OFL.txt",
        root / "addons/gamewave_sdk/third_party/netfox/LICENSE": "netfox-LICENSE.txt",
        root / "addons/gamewave_sdk/third_party/netfox.internals/LICENSE": "netfox-internals-LICENSE.txt",
    }
    for suffix in ("", "JP", "KR", "SC", "TC"):
        source_font = root / f"assets/fonts/generated/NotoSans{suffix}-OFL.txt"
        licenses[source_font] = f"NotoSans{suffix}-Generated-OFL.txt"
    for path in [launcher / "PLAY.py", *licenses]:
        if not path.is_file():
            parser.error(f"missing launcher/license input: {path}")

    output.parent.mkdir(parents=True, exist_ok=True)
    temporary_zip = None
    try:
        with tempfile.TemporaryDirectory(prefix="last-train-out-local-web-") as temporary:
            staging = Path(temporary) / APP_NAME
            shutil.copytree(source, staging)
            for name in ("PLAY.py", "PLAY.command", "PLAY.bat", "README.txt"):
                shutil.copy2(launcher / name, staging / name)
            (staging / "PLAY.py").chmod(0o755)
            (staging / "PLAY.command").chmod(0o755)
            license_dir = staging / "licenses"
            license_dir.mkdir()
            for path, name in licenses.items():
                shutil.copy2(path, license_dir / name)

            with tempfile.NamedTemporaryFile(
                prefix=output.stem + "-", suffix=".zip", dir=output.parent, delete=False
            ) as handle:
                temporary_zip = Path(handle.name)
            with zipfile.ZipFile(temporary_zip, "w", zipfile.ZIP_DEFLATED, compresslevel=6) as archive:
                for path in sorted(staging.rglob("*")):
                    if path.is_file():
                        archive.write(path, path.relative_to(staging.parent).as_posix())
            with zipfile.ZipFile(temporary_zip) as archive:
                damaged = archive.testzip()
                if damaged is not None:
                    raise RuntimeError(f"ZIP CRC verification failed: {damaged}")
                names = archive.namelist()
                forbidden = [
                    name for name in names
                    if name.startswith((f"{APP_NAME}/tests/", f"{APP_NAME}/docs/", f"{APP_NAME}/tools/"))
                ]
                if forbidden:
                    raise RuntimeError(f"development files entered the game ZIP: {forbidden[:4]}")
                for name in ("PLAY.py", "PLAY.command", "PLAY.bat", "README.txt", "index.pck"):
                    if f"{APP_NAME}/{name}" not in names:
                        raise RuntimeError(f"ZIP is missing {name}")
            os.replace(temporary_zip, output)
            temporary_zip = None
    finally:
        if temporary_zip is not None:
            temporary_zip.unlink(missing_ok=True)
    print(json.dumps({
        "source": str(source),
        "zip": str(output),
        "bytes": output.stat().st_size,
        "sha256": sha256(output),
        "source_pck_bytes": (source / "index.pck").stat().st_size,
        "source_pck_sha256": sha256(source / "index.pck"),
    }, ensure_ascii=False))


if __name__ == "__main__":
    main()
