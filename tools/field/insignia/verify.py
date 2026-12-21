"""Read-only checks for Seven's icon family and the sealed offline desktop build."""

from __future__ import annotations

import argparse
import hashlib
import json
from pathlib import Path
import plistlib
import re
import stat
import struct
import subprocess
from zipfile import ZipFile

APP = "Gravefare"
ICNS = "Seven.icns"
FAVICON = "index.icon.png"
TOUCH = "index.apple-touch-icon.png"
LAUNCHER = '''#!/bin/sh
set -e
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
exec "$HERE/godot-runtime" --main-pack "$HERE/../Resources/game.pck" "$@"
'''
SUBTITLES = f'''#!/bin/sh
set -eu
cd "$(dirname "$0")"
exec "./{APP}.app/Contents/MacOS/{APP}" "$@" -- --preview-language=zh
'''
# ImageIO uses ARGB for the two smallest standard-resolution plates.
PLATES = {
    b"ic04": (16, 1), b"ic05": (32, 1), b"ic07": (128, 1),
    b"ic08": (256, 1), b"ic09": (512, 1),
    b"ic11": (16, 2), b"ic12": (32, 2), b"ic13": (128, 2),
    b"ic14": (256, 2), b"ic10": (512, 2),
}


def require(valid, message: str) -> None:
    if not valid:
        raise ValueError(message)


def read_png(path: Path, size: int) -> bytes:
    data = path.read_bytes()
    header = b"\x89PNG\r\n\x1a\n\0\0\0\rIHDR" + struct.pack(">II", size, size)
    require(data.startswith(header) and data[-8:] == b"IEND\xaeB\x60\x82", f"Invalid {size}px {path}")
    return data


def verify_icons(root: Path) -> bytes:
    """Require all ten native representations, including both small ARGB plates."""
    data = (root / ICNS).read_bytes()
    require(data[:8] == struct.pack(">4sI", b"icns", len(data)), "Bad ICNS header")
    offset, parts = 8, {}
    while offset < len(data):
        tag, n = struct.unpack_from(">4sI", data, offset)
        require(8 < n <= len(data) - offset and tag not in parts, f"Bad ICNS member {tag!r}")
        parts[tag] = data[offset + 8:offset + n]
        offset += n
    base = root / "Seven.iconset"
    for tag, (points, scale) in PLATES.items():
        suffix = "@2x" if scale == 2 else ""
        plate = read_png(base / f"icon_{points}x{points}{suffix}.png", points * scale)
        item = parts.get(tag)
        if tag in (b"ic04", b"ic05"):
            item = parts.get(b"icp" + tag[-1:], item)
        if item and item.startswith(b"ARGB") and tag in (b"ic04", b"ic05"):
            # Count decoded channel lengths without uncompressing the image.
            pos, length = 4, 0
            while pos < len(item):
                count = item[pos]
                pos += 1 + (count + 1 if count < 128 else 1)
                length += count + 1 if count < 128 else count - 125
            require(pos == len(item) and length == 4 * points**2, f"Bad ARGB plate {tag!r}")
        else:
            require(item == plate, f"Missing or mismatched plate {tag!r}")
    require(read_png(root / FAVICON, 128) == parts[b"ic07"], "Mismatched favicon")
    read_png(root / TOUCH, 180)
    return data


def digest(stream) -> bytes:
    result = hashlib.sha256()
    for block in iter(lambda: stream.read(1024 * 1024), b""):
        result.update(block)
    return result.digest()


def file_hash(path: Path) -> bytes:
    with path.open("rb") as stream:
        return digest(stream)


def inventory(folder: Path) -> dict:
    require(folder.is_dir() and not folder.is_symlink(), f"Expected a folder: {folder}")
    files = {}
    for path in sorted(folder.rglob("*")):
        mode = path.lstat().st_mode
        if stat.S_ISDIR(mode):
            continue
        require(stat.S_ISREG(mode), f"Special or linked package entry: {path}")
        files[path.relative_to(folder).as_posix()] = (mode & 0o111, file_hash(path))
    return files


def signature(path: Path) -> dict:
    cmd = "/usr/bin/codesign"
    subprocess.run([cmd, "--verify", "--deep", "--strict", str(path)], check=True)
    result = subprocess.run(
        [cmd, "--display", "--verbose=3", str(path)], check=True,
        capture_output=True, text=True,
    )
    details = dict(line.split("=", 1) for line in result.stderr.splitlines() if "=" in line)
    require(details.get("Signature") == "adhoc", f"Expected local ad-hoc signing for {path}")
    return details


def check_bundle(folder: Path, icon: bytes, pck: bytes, version: str) -> dict:
    require({p.name for p in folder.iterdir()} == {f"{APP}.app", "README.txt", "Chinese Subtitles.command"},
            "Unexpected item beside the app")
    files = inventory(folder)
    app = folder / f"{APP}.app"
    contents = app / "Contents"
    info = plistlib.loads((contents / "Info.plist").read_bytes())
    expected = {
        "CFBundleName": APP, "CFBundleDisplayName": APP, "CFBundleExecutable": APP,
        "CFBundlePackageType": "APPL", "CFBundleShortVersionString": version,
        "CFBundleDevelopmentRegion": "en", "CFBundleIconFile": ICNS,
    }
    for key, value in expected.items():
        require(info.get(key) == value, f"Incorrect Info.plist {key}")
    require("BRAINROT" not in str(info).upper(), "Stale app branding")
    require(not info.get("CFBundleIconName"), "An asset catalog overrides Seven.icns")
    require((contents / "Resources" / ICNS).read_bytes() == icon, "Different app icon")
    prefix = f"{APP}.app/Contents/"
    sealed = plistlib.loads((contents / "_CodeSignature/CodeResources").read_bytes())["files2"]
    for name, value in [("Resources/game.pck", pck), ("Resources/" + ICNS, hashlib.sha256(icon).digest())]:
        require(files[prefix + name][1] == value and sealed[name]["hash2"] == value,
                f"Unsigned or altered {name}")
    outer = signature(app)
    require(outer.get("Identifier") == info["CFBundleIdentifier"], "Different signing identity")
    runtime = contents / "MacOS/godot-runtime"
    inner = signature(runtime)
    require("arm64" in inner["Format"], "Runtime is missing arm64")
    require(bytes.fromhex(inner["CDHash"]) == sealed["MacOS/godot-runtime"]["cdhash"],
            "Runtime signature does not match the app seal")
    for name in (prefix + "MacOS/" + APP, prefix + "MacOS/godot-runtime", "Chinese Subtitles.command"):
        require(files[name][0] & stat.S_IXUSR, f"Missing executable permission on {name}")
    require((contents / "MacOS" / APP).read_bytes() == LAUNCHER.encode(), "Unexpected offline launcher")
    require((folder / "Chinese Subtitles.command").read_bytes() == SUBTITLES.encode(),
            "Unexpected subtitle launcher")
    note = (folder / "README.txt").read_bytes()
    require(note == (contents / "Resources/README.txt").read_bytes() and b"not notarized" in note,
            "Different or incomplete signing disclosures")
    return files


def check_archive(archive: Path, expected: dict) -> None:
    """Compare every member, CRC, executable bit and digest, never extracting here."""
    with ZipFile(archive) as package:
        require(len(package.namelist()) == len(expected) and set(package.namelist()) == expected.keys(),
                "Missing, unexpected or duplicate Mac ZIP entries")
        for item in package.infolist():
            mode = item.external_attr >> 16
            require(stat.S_ISREG(mode), f"Invalid Mac ZIP file type: {item.filename}")
            with package.open(item) as stream:
                require((mode & 0o111, digest(stream)) == expected[item.filename],
                        f"Different ZIP entry: {item.filename}")


def check_web(archive: Path, root: Path) -> None:
    prefix = f"{APP}-Web/client/"
    with ZipFile(archive) as package:
        page = package.read(prefix + "index.html").decode("utf-8")
        for name in (FAVICON, TOUCH):
            require(package.namelist().count(prefix + name) == 1 and
                    package.read(prefix + name) == (root / name).read_bytes(),
                    f"Different or missing Web icon {name}")
            require(re.search(rf'<link\b[^>]*\bhref=["\']{re.escape(name)}["\']', page),
                    f"No page link to {name}")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("icons", type=Path)
    parser.add_argument("--world", type=Path)
    parser.add_argument("--staging", type=Path, help="Folder containing Gravefare.app and both launch options")
    parser.add_argument("--mac-zip", type=Path)
    parser.add_argument("--extracted", type=Path, help="A second folder already extracted from the Mac ZIP")
    parser.add_argument("--web-zip", type=Path)
    args = parser.parse_args()
    mac = (args.world, args.staging, args.mac_zip)
    if (any(mac) or args.extracted) and not all(mac):
        parser.error("--world, --staging and --mac-zip are required together")
    icon = verify_icons(args.icons)
    if args.web_zip:
        check_web(args.web_zip, args.icons)
    if not args.world and not args.web_zip:
        print("SEVEN_ICON_RESULT web=2 native=10 failures=0")
        return
    if args.world:
        version = json.loads((args.world / "manifest.json").read_bytes())["game"]["version"]
        pack = file_hash(args.world / "client/native/macos-arm64/game.pck")
        files = check_bundle(args.staging, icon, pack, version)
        check_archive(args.mac_zip, files)
        if args.extracted:
            require(not args.staging.samefile(args.extracted), "Use an independent extracted tree")
            require(check_bundle(args.extracted, icon, pack, version) == files, "Different extracted tree")
    print(f"SEVEN_PACKAGE_RESULT mac={int(bool(args.mac_zip))} extracted={int(bool(args.extracted))} "
          f"web={int(bool(args.web_zip))} icon_sha256={hashlib.sha256(icon).hexdigest()} failures=0")


if __name__ == "__main__":
    main()
