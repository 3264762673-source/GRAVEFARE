"""Exercise the Web wrapper and optional live loopback on an extracted ZIP."""

from __future__ import annotations

import argparse
import gzip
import hashlib
from http.client import HTTPConnection
from importlib import import_module
from io import BytesIO
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
from unittest.mock import patch
import zipfile
import zlib

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools/field"))
wrapper = import_module("package_web")
GameHandler = import_module("web_launcher").GameHandler

TRIAL = ROOT / "tmp/oath/webtrial"
checks = 0


def check(condition, label):
    global checks
    if not condition:
        raise AssertionError(label)
    checks += 1


def fixture(release: Path) -> None:
    """A tiny synthetic pack exercises corruption and allowlist branches."""
    web = release / "client/gamewave-web-pack"
    web.mkdir(parents=True)
    (release / "manifest.json").write_text('{"game":{"version":"0.1.0"}}')
    client = web.parent
    for name in wrapper.WEB_FILES:
        (client / name).write_bytes(b"asset")
    source = b"GDPC " + " ".join(wrapper.REQUIRED).encode()
    for name, choices in ((b"brass", (b"s3tc", b"etc2")), (b"stone", (b"bptc", b"astc"))):
        for codec in choices:
            source += b"\x00.godot/imported/" + name + b".png-" + b"a" * 32 + b"." + codec + b".ctex"
    config = json.dumps({"fileSizes": {"index.pck": len(source), "index.wasm": 8}})
    (client / "index.wasm").write_bytes(b"\0asm\1\0\0\0")
    (client / "index.html").write_text(
        '<title>Fixture</title><script src="gamewave-web-pack/loader.js"></script>'
        f"const GODOT_CONFIG = {config};GameWaveWebPack.start(engine)"
    )
    (client / "index.pck").write_bytes(source)
    chunk = gzip.compress(source)
    sha = hashlib.sha256(chunk).hexdigest()
    (web / f"{sha}.bin").write_bytes(chunk)
    manifest = json.dumps(
        {
            "pack": "index.pck",
            "codec": "gzip",
            "pack_sha256": hashlib.sha256(source).hexdigest(),
            "pack_bytes": len(source),
            "compressed_bytes": len(chunk),
            "chunks": [{"sha256": sha, "bytes": len(chunk), "file": f"{sha}.bin"}],
        }
    )
    (web / "manifest.json").write_text(manifest)
    (web / "loader.js").write_text(f"const bundledManifest = {manifest};")
    for name in (
        "native/macos-arm64/game.pck",
        "index.js.map",
        "gamewave-web-pack/extra.bin",
    ):
        (client / name).parent.mkdir(exist_ok=True, parents=True)
        (client / name).write_bytes(b"never ship")


def self_test(work: Path) -> Path:
    release = work / "release"
    fixture(release)

    def build():
        return wrapper.package(release, work, "测试 中文目录", wrapper.ENGINE_LICENSES)

    # The corruption fixture is not a Godot pack. Only this test replaces
    # the mount. Real exports always inspect the policy in the isolated PCK.
    with patch.object(wrapper, "audit_offline", side_effect=ValueError("Hosted policy")):
        try:
            build()
        except ValueError as error:
            check(str(error) == "Hosted policy", "production pack rejected")
        else:
            raise AssertionError("wrapped a hosted release as an offline preview")
    source = release / "client/index.pck"
    receipt = {"channel": "offline", "pck_sha256": "0" * 64}
    with patch.object(wrapper, "audit_offline", return_value=receipt):
        try:
            build()
        except ValueError as error:
            check("inspected preview" in str(error), "changed preview rejected")
        else:
            raise AssertionError("accepted a different pack after inspection")
        receipt["pck_sha256"] = hashlib.sha256(source.read_bytes()).hexdigest()
        archive = Path(build()["archive"])
    try:
        build()
    except FileExistsError:
        check(archive.is_file(), "no overwrite")
    else:
        raise AssertionError("overwrote the previous ZIP")
    chunk = next((release / "client/gamewave-web-pack").glob("?" * 64 + ".bin"))
    chunk.write_bytes(b"damaged")
    try:
        wrapper.web_files(release / "client")
    except ValueError as error:
        check("Bad chunk" in str(error), "corrupt chunk")
    else:
        raise AssertionError("accepted a broken chunk")
    pack = release / "client/index.pck"
    original = pack.read_bytes()
    check(wrapper.check_web_textures(original) == 2, "both Web texture families")
    for token in (b"etc2", b"s3tc", b"astc", b"bptc"):
        try:
            wrapper.check_web_textures(original.replace(token + b".ctex", b"missing.ctex"))
        except ValueError as error:
            check("Unpaired" in str(error), "missing texture variant")
        else:
            raise AssertionError("accepted absent Web codec " + token.decode())
    for folder in wrapper.OBSOLETE_AUDIO:
        pack.write_bytes(original + b"\x00" + folder.encode() + b"flood.wav")
        try:
            wrapper.inspect_pack(pack)
        except ValueError as error:
            check(folder in str(error), "retired speech")
        else:
            raise AssertionError("accepted retired speech")
    pack.write_bytes(original.replace(b"FieldEpilogue.tscn", b""))
    try:
        wrapper.inspect_pack(pack)
    except ValueError as error:
        check("FieldEpilogue" in str(error), "missing victory screen")
    else:
        raise AssertionError("accepted a PCK missing the victory screen")
    for entry in (
        b"FieldFoundry.tscn", b"LastSeat.tscn", b"ticket.wav", b"SouthQuay.tscn",
        b"PressureFace.res", b"FieldEdge.tscn", b"StrikeRack.tscn",
        b"FieldRailyard.tscn", b"FieldReliquary.tscn", b"FieldDawn.tscn",
        b"ThroughTicket.tscn", b"access_policy.gd", b"ThroughOrders.tscn",
        b"blue_roof.png", b"crayon.wav", b"latch.wav", b"fortyeight.wav",
        b"station_case.png", b"call_buttons.png", b"glass_code.wav",
    ):
        pack.write_bytes(original.replace(entry, b""))
        try:
            wrapper.inspect_pack(pack)
        except ValueError as error:
            check(entry.decode() in str(error), "missing chapter content")
        else:
            raise AssertionError("accepted a PCK missing " + entry.decode())
    pack.write_bytes(original)
    with pack.open("ab") as stream:
        stream.write(b"/Users/test/")
    try:
        wrapper.inspect_pack(pack)
    except ValueError as error:
        check("metadata" in str(error), "local path metadata")
    else:
        raise AssertionError("accepted a PCK with a local home directory")
    return archive


class MemoryRequest:
    """Test HTTP responses without requiring permission to bind a port."""

    def __init__(self, path):
        self.input = BytesIO(f"HEAD /{path} HTTP/1.0\r\n\r\n".encode())
        self.output = bytearray()

    def makefile(self, mode, size):
        return self.input

    def sendall(self, data):
        self.output.extend(data)


def contents(work: Path, archive: Path):
    with zipfile.ZipFile(archive) as bundle:
        check(bundle.testzip() is None, "CRC")
        names = bundle.namelist()
        root = names[0].split("/")[0]
        check(
            all(x.startswith(root + "/") and ".." not in Path(x).parts for x in names),
            "root",
        )
        check(
            all(
                not any(
                    w in x
                    for w in (
                        "/native/",
                        "/server/",
                        "/tools/",
                        "/tests/",
                        ".pck",
                        ".map",
                        "extra.bin",
                    )
                )
                for x in names
            ),
            "excluded files",
        )
        check(
            bundle.read(f"{root}/{wrapper.LAUNCH}") == wrapper.COMMAND.encode(),
            "launcher matches",
        )
        check(
            bundle.read(f"{root}/web_launcher.py")
            == Path(wrapper.__file__).with_name("web_launcher.py").read_bytes(),
            "service matches",
        )
        check(len([name for name in names if "/licenses/" in name]) == 13, "licenses")
        for suffix in ("", "JP", "KR", "SC", "TC"):
            license_path = ROOT / f"assets/fonts/generated/NotoSans{suffix}-OFL.txt"
            expected = f"{root}/client/licenses/NotoSans{suffix}-Generated-OFL.txt"
            check(bundle.read(expected) == license_path.read_bytes(), f"font license {suffix}")
        notes = bundle.read(f"{root}/README.txt").decode()
        check(
            all(word in notes for word in (
                "Belfry", "Foundry", "South Yard", "Central Dispatch", "Eastgate Bridge",
                "Continue preview", "never charges", "English dialogue", "Melee",
            )),
            "directions",
        )
        check(
            "<title>Last Train Out</title>" in bundle.read(f"{root}/client/index.html").decode(),
            "page title",
        )
        target = work / "解压 验收"
        if shutil.which("ditto"):
            subprocess.run(
                ["ditto", "-x", "-k", archive, target], check=True, timeout=60
            )
            check(
                os.access(target / root / wrapper.LAUNCH, os.X_OK),
                "extracted permissions",
            )
            launch = subprocess.run(
                [target / root / wrapper.LAUNCH, "--help"],
                text=True,
                capture_output=True,
                timeout=10,
                check=True,
            )
            check("--no-browser" in launch.stdout, "launch interpreter")
        else:
            bundle.extractall(target)
        client = target / root / "client"
        manifest = json.loads((client / "gamewave-web-pack/manifest.json").read_bytes())
        decoder = zlib.decompressobj(31)
        digest = hashlib.sha256()
        for entry in manifest["chunks"]:
            data = (client / "gamewave-web-pack" / entry["file"]).read_bytes()
            check(hashlib.sha256(data).hexdigest() == entry["sha256"], "chunk")
            digest.update(decoder.decompress(data))
        digest.update(decoder.flush())
        check(
            decoder.eof
            and not decoder.unused_data
            and digest.hexdigest() == manifest["pack_sha256"],
            "expanded PCK",
        )
        tests = {name: 200 for name in wrapper.WEB_FILES}
        tests.update(
            {f"gamewave-web-pack/{entry['file']}": 200 for entry in manifest["chunks"]}
        )
        tests.update({"": 200, "web_launcher.py": 404, "gamewave-web-pack/": 404})
        for path, status in tests.items():
            request = MemoryRequest(path)
            GameHandler(request, ("127.0.0.1", 0), None, directory=str(client))
            response = bytes(request.output)
            check(response.startswith(f"HTTP/1.0 {status} ".encode()), path)
            check(b"Cross-Origin-Opener-Policy: same-origin\r\n" in response, "COOP")
            check(b"Cross-Origin-Embedder-Policy: require-corp\r\n" in response, "COEP")
            for suffix, mime in (
                (".js", "application/javascript"),
                (".bin", "application/octet-stream"),
                (".wasm", "application/wasm"),
            ):
                if path.endswith(suffix):
                    check(f"Content-type: {mime}\r\n".encode() in response, path)
        return client.parent


def live(folder: Path):
    with subprocess.Popen(
        ["sh", folder / wrapper.LAUNCH, "--no-browser"],
        stdout=subprocess.PIPE,
        text=True,
    ) as child:
        try:
            check(wrapper.EDITION.upper() in child.stdout.readline(), "live edition name")
            match = re.fullmatch(
                r"http://127\.0\.0\.1:(\d+)/\?language=en",
                child.stdout.readline().strip(),
            )
            check(match is not None, "local launch")
            connection = HTTPConnection("127.0.0.1", int(match[1]), timeout=5)
            try:
                connection.request("GET", "/?language=en")
                response = connection.getresponse()
                check(
                    response.status == 200
                    and b"GameWaveWebPack.start(" in response.read(),
                    "live HTML",
                )
                check(
                    response.getheader("Cross-Origin-Embedder-Policy")
                    == "require-corp",
                    "live COEP",
                )
                check(
                    response.getheader("Cross-Origin-Opener-Policy") == "same-origin",
                    "live COOP",
                )
            finally:
                connection.close()
        finally:
            child.terminate()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--archive",
        type=Path,
        help="Test a real local Web ZIP instead of the synthetic fixture",
    )
    parser.add_argument(
        "--live", action="store_true", help="Also start an isolated loopback server"
    )
    args = parser.parse_args()
    TRIAL.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=TRIAL) as directory:
        work = Path(directory)
        folder = contents(work, args.archive or self_test(work))
        if args.live:
            live(folder)
    print(
        f"FIELD_WEB_ZIP_RESULT checks={checks} fixture={args.archive is None} live={args.live} failures=0"
    )


if __name__ == "__main__":
    main()
