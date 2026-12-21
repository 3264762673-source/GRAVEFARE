"""Wrap a completed World Web client without a duplicate PCK or native files."""

from __future__ import annotations

import argparse
import hashlib
from html import escape
import json
import mmap
import os
from pathlib import Path
import re
import stat
import tempfile
import zipfile
import zlib

if __package__:
    from .greyline_contents import CHAPTERS, EDITION, OBSOLETE_AUDIO, WEB_REQUIRED as REQUIRED
    from .greyline_pack_check import audit_offline, render_insignia
else:
    from greyline_contents import CHAPTERS, EDITION, OBSOLETE_AUDIO, WEB_REQUIRED as REQUIRED
    from greyline_pack_check import audit_offline, render_insignia

ROOT = Path(__file__).resolve().parents[2]
ENGINE_LICENSES = (
    Path.home() / "Desktop/GameStudio.app/Contents/Resources/engine/licenses/godot"
)
LAUNCH = "Play Web.command"
COMMAND = """#!/bin/sh
set -eu
cd "$(dirname "$0")"
exec /usr/bin/env python3 -I web_launcher.py "$@"
"""
WEB_FILES = (
    "index.html",
    "index.js",
    "index.wasm",
    "index.png",
    "index.icon.png",
    "index.apple-touch-icon.png",
    "index.audio.worklet.js",
    "index.audio.position.worklet.js",
    "gamewave-web-pack/loader.js",
    "gamewave-web-pack/manifest.json",
)


def directions(version: str) -> str:
    return f"""GRAVEFARE    /    LAST TRAIN OUT
Local Web edition   ·   World {version}

Extract the full archive. On macOS, open Play Web.command. On other systems
run python3 web_launcher.py here. The launcher needs Python 3.9 or later.
Use a browser with WebGL 2 and threads. Leave the terminal open while playing.
Press Control+C in the terminal to stop the server. Opening index.html directly
will not start the game. The server accepts connections from this computer only.

This Web edition uses English dialogue. To change the display language,
replace en in the local URL's ?language=en with ja, id, ko, de, fr, es,
pt-BR, ru, it or pl. Chinese and unknown codes select English.
Browser saves belong to each origin. Use python3 web_launcher.py --port 8128
to keep the same local address on subsequent launches.

Touch devices need a secure origin with cross-origin isolation. For private
deployment, serve the complete client folder over HTTPS, including licenses,
with these headers on the page and its resources.
Cross-Origin-Opener-Policy: same-origin
Cross-Origin-Embedder-Policy: require-corp
Serve .wasm as application/wasm, .js as application/javascript and .bin as
application/octet-stream. Keep the binary chunks unchanged.

{CHAPTERS}
"""


def licenses(directory: Path) -> dict[str, Path]:
    fonts = ROOT / "assets/fonts"
    addons = ROOT / "addons/gamewave_sdk/third_party"
    files = {
        "Godot-LICENSE.txt": directory / "LICENSE.txt",
        "Godot-COPYRIGHT.txt": directory / "COPYRIGHT.txt",
        "netfox-LICENSE.txt": addons / "netfox/LICENSE",
        "netfox-internals-LICENSE.txt": addons / "netfox.internals/LICENSE",
    }
    for suffix in ("", "JP", "KR", "SC", "TC"):
        files[f"NotoSans{suffix}-Generated-OFL.txt"] = fonts / f"generated/NotoSans{suffix}-OFL.txt"
    for family in (
        "noto-sans-sc",
        "noto-serif-sc",
        "zcool-qingke-huangyou",
        "cormorant-garamond",
    ):
        files[f"{family}-OFL.txt"] = fonts / family / "licenses/OFL.txt"
    return {f"client/licenses/{key}": path for key, path in files.items()}


def check_web_textures(data) -> int:
    """Require a mobile variant of each desktop-compressed texture in this edition."""
    desktop = set()
    mobile = set()
    pattern = rb"\.godot/imported/([^/\x00]{1,255}?-[a-f0-9]{32})\.(s3tc|bptc|etc2|astc)\.ctex"
    for name, variant in re.findall(pattern, data):
        (desktop if variant in (b"s3tc", b"bptc") else mobile).add(name)
    if not desktop or desktop != mobile:
        missing = sorted(desktop ^ mobile)
        raise ValueError(f"Unpaired Web texture formats {len(desktop)}/{len(mobile)} {missing[:3]}")
    return len(desktop)


def inspect_pack(pack: Path) -> str:
    # Supplement the builder's actual-PCK startup and console checks. Never
    # rewrite the exported PCK or its signed-off game settings during wrapping.
    with (
        pack.open("rb") as handle,
        mmap.mmap(handle.fileno(), 0, access=mmap.ACCESS_READ) as data,
    ):
        if data[:4] != b"GDPC":
            raise ValueError("Missing Godot pack signature")
        check_web_textures(data)
        for required in REQUIRED:
            if data.find(required.encode()) == -1:
                raise ValueError(f"PCK missing {required!r}")
        for forbidden in (
            *(folder.encode() for folder in OBSOLETE_AUDIO),
            b"gamewave_internal_test",
            b"addons/webrtc_native/",
            b"/Users/",
            b"res://tools/",
            b"res://tests/",
        ):
            if data.find(forbidden) >= 0:
                raise ValueError(
                    f"Unwanted PCK metadata or build residue {forbidden!r}"
                )
        return hashlib.sha256(data).hexdigest()


def web_files(client: Path) -> tuple[dict[str, Path], str]:
    """Check the loader contract, then compare every reconstructed byte by digest."""
    files = {f"client/{name}": client / name for name in WEB_FILES}
    html = (client / "index.html").read_text(encoding="utf-8")
    if (
        "GameWaveWebPack.start(" not in html
        or 'src="gamewave-web-pack/loader.js"' not in html
    ):
        raise ValueError("Expected a prepared GameWave Web export")
    if set(re.findall(r'\b(?:href|src)="([^"]+)"', html)) - set(WEB_FILES):
        raise ValueError("Web page requires an unlisted file")
    config = re.search(r"const GODOT_CONFIG = (.+?);", html)
    expected = json.loads(config[1])["fileSizes"] if config else {}
    for name in ("index.pck", "index.wasm"):
        if expected.get(name) != (client / name).stat().st_size:
            raise ValueError(f"Exported HTML and {name} sizes differ")
    with (client / "index.wasm").open("rb") as wasm:
        if wasm.read(8) != b"\0asm\1\0\0\0":
            raise ValueError("Missing WebAssembly header")
    pack_dir = client / "gamewave-web-pack"
    manifest = json.loads((pack_dir / "manifest.json").read_bytes())
    loader = (pack_dir / "loader.js").read_text(encoding="utf-8")
    match = re.search(r"const bundledManifest = (.+?);", loader)
    if not match or json.loads(match[1]) != manifest:
        raise ValueError("Loader and chunk manifest differ")
    if manifest["pack"] != "index.pck" or manifest["codec"] != "gzip":
        raise ValueError("Unsupported pack or codec")
    source = client / "index.pck"
    source_sha = inspect_pack(source)
    if (
        source_sha != manifest["pack_sha256"]
        or source.stat().st_size != manifest["pack_bytes"]
    ):
        raise ValueError("Manifest does not match the Web client PCK")
    inflater = zlib.decompressobj(zlib.MAX_WBITS | 16)
    packed = 0
    digest = hashlib.sha256()
    for chunk in manifest["chunks"]:
        name = chunk["file"]
        if (
            not re.fullmatch(r"[0-9a-f]{64}\.bin", name)
            or name != chunk["sha256"] + ".bin"
        ):
            raise ValueError("Unexpected Web chunk name")
        path = pack_dir / name
        data = path.read_bytes()
        if (
            len(data) != chunk["bytes"]
            or hashlib.sha256(data).hexdigest() != chunk["sha256"]
        ):
            raise ValueError(f"Bad chunk {name}")
        packed += len(data)
        digest.update(inflater.decompress(data))
        files["client/gamewave-web-pack/" + name] = path
    digest.update(inflater.flush())
    if (
        not inflater.eof
        or inflater.unused_data
        or digest.hexdigest() != source_sha
        or packed != manifest["compressed_bytes"]
    ):
        raise ValueError("Expanded Web chunks differ from the checked PCK")
    return files, source_sha


def package(release: Path, out: Path, name: str, license_dir: Path) -> dict:
    if not re.fullmatch(r"[\w -]+", name) or not name.strip():
        raise ValueError("Use one output name without an extension")
    prefix = name + "-Web/"
    archive = out / (name + "-Web.zip")
    if archive.exists():
        raise FileExistsError(f"Output already exists at {archive}")
    version = json.loads((release / "manifest.json").read_bytes())["game"]["version"]
    files, pack_hash = web_files(release / "client")
    engine = Path(os.environ.get("GODOT_BIN", "godot"))
    audit = audit_offline(release / "client/index.pck", "web", engine)
    if audit["pck_sha256"] != pack_hash:
        raise ValueError("Web chunks do not match the inspected preview")
    files.update(licenses(license_dir))
    files["web_launcher.py"] = Path(__file__).with_name("web_launcher.py")
    # Leave the project's storage name, PCK and loading code intact.
    messages = json.loads((ROOT / "localization/messages.json").read_bytes())[
        "messages"
    ]
    title = escape(messages["rail.window_title"]["translations"]["en"])
    page = files.pop("client/index.html").read_text(encoding="utf-8")
    page, count = re.subn(
        r"<title>[^<]*</title>", lambda _: f"<title>{title}</title>", page
    )
    if count != 1:
        raise ValueError("Expected one page title")
    notes = {
        "README.txt": directions(version),
        LAUNCH: COMMAND,
        "client/index.html": page,
    }
    out.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix=".web-", dir=out) as directory:
        stamps = render_insignia(Path(directory) / "icons")
        for key in ("index.icon.png", "index.apple-touch-icon.png"):
            files["client/" + key] = stamps / key
        temporary = Path(directory) / "web.zip"
        with zipfile.ZipFile(
            temporary, "w", zipfile.ZIP_DEFLATED, compresslevel=6
        ) as bundle:
            for key, path in sorted(files.items()):
                if path.is_symlink() or not path.is_file() or not path.stat().st_size:
                    raise ValueError(f"Missing or invalid file {key}")
                # GameWave's gzip chunks would only grow if deflated twice.
                mode = (
                    zipfile.ZIP_STORED if key.endswith(".bin") else zipfile.ZIP_DEFLATED
                )
                bundle.write(path, prefix + key, compress_type=mode)
            for key, value in notes.items():
                info = zipfile.ZipInfo(prefix + key)
                info.create_system = 3
                info.external_attr = (
                    stat.S_IFREG | (0o755 if key == LAUNCH else 0o644)
                ) << 16
                bundle.writestr(info, value.encode("utf-8"))
        with zipfile.ZipFile(temporary) as bundle:
            if bundle.testzip() is not None:
                raise ValueError("ZIP CRC failed")
            if set(bundle.namelist()) != {prefix + key for key in (*files, *notes)}:
                raise ValueError("Unexpected ZIP contents")
            if not (bundle.getinfo(prefix + LAUNCH).external_attr >> 16) & stat.S_IXUSR:
                raise ValueError("Missing launch permissions")
        # Atomic publication without replacing a concurrent build.
        os.link(temporary, archive)
    with archive.open("rb") as stream:
        digest = hashlib.sha256()
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(block)
    return {
        "archive": str(archive),
        "sha256": digest.hexdigest(),
        "bytes": archive.stat().st_size,
        "version": version,
        "pck_sha256": pack_hash,
        "preview": audit,
        "files": len(files) + len(notes),
        "crc": True,
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "release", type=Path, help="Completed tools/build_release.py output"
    )
    parser.add_argument("--name", default=EDITION, help="Prefix of <name>-Web.zip")
    parser.add_argument("--out-dir", type=Path, default=ROOT / "export")
    parser.add_argument("--godot-licenses", type=Path, default=ENGINE_LICENSES)
    args = parser.parse_args()
    result = package(args.release, args.out_dir, args.name, args.godot_licenses)
    print("FIELD_WEB_PACKAGE_RESULT", json.dumps(result, ensure_ascii=False))


if __name__ == "__main__":
    main()
