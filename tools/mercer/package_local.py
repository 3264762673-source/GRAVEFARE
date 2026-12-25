#!/usr/bin/env python3
"""Assemble or verify two local GRAVEFARE clients from one official export.

No exports, edits to client bytes, runtime launches, policy switches or uploads.
Run the source and mounted-PCK gates separately as described in packaging.md.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
from pathlib import Path, PurePosixPath
import plistlib
import re
import shutil
import stat
import struct
import subprocess
import sys
import tempfile
import zipfile
import zlib

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
sys.path.insert(0, str(ROOT / "tools"))
try:
    from check_test_isolation import validate_inventory
    from field.greyline_contents import OBSOLETE_AUDIO, PROGRAMS, REQUIRED, WEB_REQUIRED
    from field.insignia.verify import LAUNCHER, verify_icons
    from field.package_web import COMMAND, LAUNCH, WEB_FILES, licenses
    from mercer.check_delivery import _sha256 as digest
    from package_standalone_macos import DEFAULT_RUNTIME, ENGINE_ROOT
finally:
    sys.path.pop(0)

IDS = {"world": "g_b903c9a70c79", "client_only": "g_c7deafff86c3"}
SDK = "1.5.30"
MAC_ZIP = "Gravefare-Mac-arm64.zip"
WEB_ZIP = "Gravefare-Web.zip"
APP = "Gravefare.app"
CONTENTS = APP + "/Contents/"
MAC = CONTENTS + "MacOS/"
RES = CONTENTS + "Resources/"
EMPTY_CMS = CONTENTS + "_CodeSignature/CodeSignature"
BUNDLE_ID = "local.greyline.spanwatch"
NATIVE = "native/macos-arm64/game.pck"
CHUNKS = "gamewave-web-pack/"
WEB_BASE = set(WEB_FILES) - {CHUNKS + "loader.js", CHUNKS + "manifest.json"}
REVIEW = ROOT / "tools/field/local_review.html"
REVIEW_SHA = "bfbdaf1a2090f6baaa70fd20d42df063e0cc8a340ec34681f1fa03c7d6480770"
RUNTIME_SHA = "7303dc50f9d46ac9be7542626250cb934ccfcd3a433405df3445c67502dc070c"
CINEMA = "assets/client/greyline/cinema/"
FILMS = {CINEMA + "after_two_taps.ogv"} | {
    f"{CINEMA}transit{pair}{suffix}.ogv"
    for pair in ("12", "23", "34", "45") for suffix in ("", "_tail")
}
RUNTIME = (
    "game/GameRoot.tscn", "game/game_root.gd", "game/greyline/transit/Transit.tscn",
    "game/greyline/transit/transit.gd", "game/greyline/analytics/campaign_metrics.gd",
    "game/greyline/analytics/campaign_output.gd", "game/greyline/analytics/field_counters.gd",
    "game/induction/epilogue/AfterTwoTaps.tscn", "game/induction/epilogue/after_two_taps.gd",
    "game/induction/epilogue/field_epilogue.gd", "game/greyline/ticket/editor_preview.gd",
    "addons/gamewave_sdk/gamewave.gd", "localization/selection.gd", "tuning/game_tuning.gd",
    "tuning/gameplay.json", "client/ui_fonts.gd",
)
# Stable, reviewed 4.7.2 compiled policies from both regular World targets.
WORLD_TICKET = {
    "access_policy": "1bbcb7f4827df888299641b2a0b99a868da0735cbfabadcc5e64948fb7a07522",
    "editor_preview": "8ec2ee45c2c1338c5339d6cd8e28f7312cf351667ce90864bc6c3664e050c51b",
}
# Only the stock, locked SDK tools embedded by the CLI itself may remain.
SDK_BUNDLED = {
    "addons/gamewave_sdk/tools/configure_clock_adapter.py":
        "af6e5a9a9dcbbb66538cd21e23b5e07d74e0cda520db5661d8c5853db35c15c8",
    "addons/gamewave_sdk/tools/setup_first_3d.py":
        "4517b73216c42c25edbe23a4f12110cfcbba0bab40413321008a9743109e64ed",
}


def require(condition, reason):
    if not condition:
        raise ValueError(reason)


def path_arg(path):
    """Reject links in all components, including the destination's parents."""
    path = Path(path).absolute()
    require(".." not in path.parts and path.resolve() == path, f"Linked or indirect path: {path}")
    return path


def file(path):
    path = path_arg(path)
    require(path.is_file() and path.stat().st_size, f"Missing or empty {path}")
    return path


def inventory(folder):
    """Return exact regular file names. Never follow links while scanning."""
    folder = path_arg(folder)
    require(folder.is_dir(), f"Expected directory: {folder}")
    names = set()
    for path in folder.rglob("*"):
        mode = path.lstat().st_mode
        if stat.S_ISDIR(mode):
            continue
        # Ad-hoc signing produces an empty CMS file for a script launcher.
        require(stat.S_ISREG(mode) and (path.stat().st_size or
                path == folder / EMPTY_CMS),
                f"Unexpected file type: {path}")
        names.add(path.relative_to(folder).as_posix())
    return names


def same_names(actual, expected, label):
    diff = set(actual) ^ set(expected)
    require(not diff, f"{label} inventory mismatch: {sorted(diff)[:4]}")


def unique(items):
    result = dict(items)
    require(len(result) == len(items), "Duplicate JSON keys")
    return result


def decode(raw):
    return json.loads(raw, object_pairs_hook=unique)


def sha(data):
    return hashlib.sha256(data).hexdigest()


def receipt(path):
    return {"size_bytes": path.stat().st_size, "sha256": digest(path)}


def identity(path, edition):
    listing = decode(file(path).read_bytes())
    expected = decode((ROOT / "manifest.json" if edition == "world" else HERE / "client.json").read_bytes())
    game = listing["game"]
    require((listing["runtime_kind"], game["id"], game["name"], game["key"]) ==
            (edition, IDS[edition], "GRAVEFARE", "brainrot-exe")
            and listing["is_free"] is False and listing["supports_party"] is False
            and listing["player_identity_protocol"] == "game-player-v1"
            and listing["client"]["entry"] == "client/index.html", "Wrong edition or policy")
    native = None
    if edition == "world":
        descriptors = listing["client"].pop("native")
        same_names(descriptors, {"macos-arm64"}, "World native")
        native = descriptors["macos-arm64"]
        require(native["entry"] == "client/" + NATIVE and native["sdk_version"] == SDK
                and native["runtime_id"] == "gamewave-player-1" and native["bridge_protocol"] == 1
                and native["transports"] == ["webrtc", "udp"], "Unexpected World runtime")
        require(re.fullmatch(r"(?:0|[1-9]\d*)(?:\.(?:0|[1-9]\d*)){2}", game["version"]),
                "Invalid World version")
        expected["game"]["version"] = game["version"]
    require(listing == expected, "Use the matching official manifest without overrides")
    return game["version"], native


def pack_directory(stream, total):
    """Read only the unencrypted standalone Godot 4.7.2 directory format used here."""
    magic, fmt, major, minor, patch, flags, base, index = struct.unpack("<4s5IQQ", stream.read(40))
    require((magic, fmt, major, minor, patch, flags) == (b"GDPC", 4, 4, 7, 2, 2)
            and 40 <= base < index < total, "Expected a regular 4.7.2 PCK")
    stream.seek(index)
    count, = struct.unpack("<I", stream.read(4))
    require(0 < count <= (total - index) // 40, "Invalid PCK item count")
    entries = {}
    for _ in range(count):
        length, = struct.unpack("<I", stream.read(4))
        require(0 < length <= 4096 and length % 4 == 0, "Malformed PCK path length")
        name = stream.read(length).rstrip(b"\x00").decode()
        pos, size, checksum, flags = struct.unpack("<QQ16sI", stream.read(36))
        require(name and name not in entries and PurePosixPath(name).as_posix() == name
                and not name.startswith("/") and ".." not in name.split("/")
                and not any(c in name for c in "\\:\0"), f"Invalid PCK path: {name!r}")
        require(flags == 0 and size and base + pos + size <= index, f"Bad PCK extent: {name}")
        entries[name] = base + pos, size, checksum
    require(stream.tell() == total, "Trailing bytes after PCK directory")
    end = base
    for pos, size, _ in sorted(entries.values()):
        require(pos >= end, "Overlapping PCK entries")
        end = pos + size
    return entries


def project_strings(blob):
    """Read string settings, skipping the remaining length-delimited Variant records."""
    require(blob[:4] == b"ECFG", "Missing effective project settings")
    count, = struct.unpack_from("<I", blob, 4)
    pos = 8
    seen = set()
    strings = {}
    for _ in range(count):
        length, = struct.unpack_from("<I", blob, pos)
        key = blob[pos + 4:pos + 4 + length].decode()
        require(key and key not in seen, "Invalid setting key")
        seen.add(key)
        pos += 4 + length
        size, = struct.unpack_from("<I", blob, pos)
        pos += 4
        require(size >= 4 and pos + size <= len(blob), "Invalid setting length")
        if blob[pos:pos+4] == b"\x04\0\0\0":
            n, = struct.unpack_from("<I", blob, pos + 4)
            require(n + 8 <= size, "Malformed setting")
            strings[key] = blob[pos + 8:pos + 8 + n].decode()
        elif key == "_custom_features":
            raise ValueError("Invalid feature flags")
        pos += size
    require(pos == len(blob) and b"gamewave_internal_test" not in blob, "Invalid channel or settings")
    return strings


def check_entry(read, edition, platform, version):
    settings = project_strings(read("project.binary"))
    world = edition == "world"
    scene = "scenes/Launch.tscn" if world else "scenes/Main.tscn"
    entry = "client/launch.gd" if world else "client/entry.gd"
    tags = "" if world else ("gamewave_console" if platform == "web"
                             else "gamewave_player_2,gamewave_macos_arm64,gamewave_console")
    require(settings["application/run/main_scene"] == "res://" + scene
            and settings["application/config/version"] == version
            and settings["platform_sdk/game_id"] == IDS[edition]
            and settings.get("_custom_features", "") == tags, "Wrong PCK identity, entry or channel")
    require(f'path="res://{entry}"'.encode() in read(scene), "Wrong campaign entry script")
    for name, compiled in WORLD_TICKET.items():
        key = f"game/greyline/ticket/{name}"
        if world:
            require(sha(read(key + ".gdc")) == compiled, f"Unrecognized World policy: {name}")
        else:
            source = HERE / "host_preview.gd.in" if name == "editor_preview" else ROOT / (key + ".gd")
            require(sha(read(key + ".gd")) == digest(source), f"Unrecognized paid policy: {name}")
    return entry


def check_resources(entries, read, edition, platform, entry):
    world = edition == "world"
    web = platform == "web"
    validate_inventory(list(entries))
    # The World builder ships a dormant adapter. Its forbidden use at client
    # startup is checked separately by the existing mounted-PCK gate.
    allowed_server = {"server/session_storage.gdc", "server/session_storage.gd.remap"} if world else set()
    for name in entries:
        if not world and name in SDK_BUNDLED:
            require(sha(read(name)) == SDK_BUNDLED[name], "Unexpected SDK helper bytes")
            continue
        require(not name.startswith(("docs/", "addons/webrtc_native/", "export/", "release/",
                                     ".git/", "editions/", "user/", *OBSOLETE_AUDIO))
                and (not name.startswith("server/") or name in allowed_server)
                and (not name.startswith("addons/") or name.startswith("addons/gamewave_sdk/"))
                and name.lower() not in {"project.godot", "override.cfg", "export_presets.cfg",
                                         "manifest.json", "gamewave.lock.json"}
                and not name.lower().endswith((".pck", ".zip", ".tgz", ".gz", ".exe", ".dylib",
                    ".gdextension", ".so", ".dll", ".sh", ".py", ".psd", ".blend", ".mp4",
                    ".mov", ".pem", ".key", ".env", ".p12", ".jsonl", "credentials.json")),
                f"Unwanted payload: {name}")
        if name.endswith((".remap", ".import")):
            paths = re.findall(rb'(?m)^path(?:\.\w+)?="res://([^"]+)"', read(name))
            require(paths and all(p.decode() in entries for p in paths), f"Broken import: {name}")
            if name.endswith(".gd.remap"):
                require(paths == [(name[:-len(".gd.remap")] + ".gdc").encode()],
                        f"Script remapped outside its original path: {name}")
    if not world:
        require(not any(name.startswith(("client/session_", "client/launch.", "scenes/Launch."))
                        for name in entries), "World code in a client-only build")
    required = set(WEB_REQUIRED if web and world else REQUIRED)
    if not world:
        required.discard("client/session_root.gd")
        if web:
            required.difference_update(PROGRAMS)
    required.update((entry, *RUNTIME))
    if web and world:
        required.update(("assets/fonts/notosanskr/font.woff2", "assets/fonts/notosansthai/font.woff2"))
    else:
        required.update(("assets/fonts/notosanskr/font.ttf", "assets/fonts/notosansthai/font.ttf"))
    missing = sorted(n for n in required if all(n + ext not in entries for ext in ("", ".remap", ".import")))
    require(not missing, f"Missing {len(missing)} client resources: {missing[:4]}")
    voices = [name for name in entries if name.startswith("audio/rail_english/") and name.endswith(".wav.import")]
    require(len(voices) >= 68, "Incomplete English dialogue")
    if web:
        desktop, mobile = set(), set()
        for name in entries:
            match = re.fullmatch(r"(\.godot/imported/.+)\.(s3tc|bptc|etc2|astc)\.ctex", name)
            if match:
                (desktop if match[2] in {"s3tc", "bptc"} else mobile).add(match[1])
        require(desktop and desktop == mobile, "Missing a Web texture variant")
    require(decode(read("addons/gamewave_sdk/package.json"))["version"] == SDK, "Wrong packed SDK")
    require(decode(read("tuning/gameplay.json"))["fields"], "Empty tuning data")
    return {"entries": len(entries), "required": len(required), "voice_files": len(voices)}


def check_films(entries, read):
    actual = {n for n in entries if n.startswith(CINEMA) or n.lower().endswith(".ogv")}
    same_names(actual, FILMS | {"assets/video/boss_cg_v2.ogv", "assets/video/intro_cg_v2.ogv"},
               "Approved movies")
    for name in sorted(FILMS):
        raw = read(name)
        require(raw.startswith(b"OggS") and sha(raw) == digest(file(ROOT / name)),
                f"Wrong runtime film: {name}")
    messages = decode(read("localization/messages.json"))
    catalog = messages["messages"]
    require(messages["source_language"] == "en" and catalog["after.replay"]["translations"]["zh"]
            == "回看《两声之后》" and all(catalog[f"after.line.{i:02}"]["translations"][lang]
            for i in range(1, 12) for lang in ("zh", "en")), "Missing replay captions")
    return len(FILMS)


def inspect_pack(pack, edition, platform, version):
    info = receipt(pack)
    with pack.open("rb") as stream:
        entries = pack_directory(stream, info["size_bytes"])

        def read(name):
            pos, size, checksum = entries[name]
            stream.seek(pos)
            data = stream.read(size)
            # Godot stores this integrity field in the directory of each export.
            require(len(data) == size and hashlib.md5(data, usedforsecurity=False).digest() == checksum,
                    f"Corrupt packed resource: {name}")
            return data

        entry = check_entry(read, edition, platform, version)
        info.update(check_resources(entries, read, edition, platform, entry))
        info["approved_movie_files"] = check_films(entries, read)
    return info


def chunk_list(manifest, pack, target):
    generator = "gamewave_cli/web-prepare" if target == "web" else "gamewave/native-pack"
    expected = {"schema_version": 1, "codec": "gzip", "generator": generator,
                "pack": "index.pck" if target == "web" else "game.pck",
                "pack_sha256": pack["sha256"], "pack_bytes": pack["size_bytes"]}
    require({k: v for k, v in manifest.items() if k not in ("compressed_bytes", "chunks")} == expected,
            "Transport manifest does not identify the inspected PCK")
    chunks = manifest["chunks"]
    require(isinstance(chunks, list) and chunks, "Empty compressed bundle")
    names = []
    size = 0
    for row in chunks:
        name = row["file"]
        require(set(row) == {"file", "bytes", "sha256"} and re.fullmatch(r"[a-f0-9]{64}\.bin", name)
                and row["sha256"] + ".bin" == name and type(row["bytes"]) is int
                and 0 < row["bytes"] <= 8 * 1024**2, "Bad chunk metadata")
        size += row["bytes"]
        names.append(name)
    require(size == manifest["compressed_bytes"], "Wrong compressed length")
    return set(names)


def check_chunks(manifest, read):
    """Check each transport part and the complete ordered, single-member gzip."""
    decoder = zlib.decompressobj(16 + zlib.MAX_WBITS)
    raw = 0
    digest_raw = hashlib.sha256()
    for row in manifest["chunks"]:
        data = read(row["file"])
        require(len(data) == row["bytes"] and sha(data) == row["sha256"], "Damaged chunk")
        while data:
            block = decoder.decompress(data, min(1024**2, manifest["pack_bytes"] - raw + 1))
            raw += len(block)
            require(raw <= manifest["pack_bytes"] and not decoder.unused_data,
                    "Trailing or oversized compressed data")
            digest_raw.update(block)
            data = decoder.unconsumed_tail
    require(decoder.eof and raw == manifest["pack_bytes"]
            and digest_raw.hexdigest() == manifest["pack_sha256"], "Compressed PCK mismatch")


def check_html(web, world):
    page = (web / "index.html").read_text(encoding="utf-8")
    scripts = {"index.js", "index.png", "index.icon.png", "index.apple-touch-icon.png"}
    if world:
        scripts.add(CHUNKS + "loader.js")
    same_names(re.findall(r"""\b(?:href|src)\s*=\s*['"]([^'"]+)['"]""", page, re.I),
               scripts, "Web HTML")
    sizes = {name: (web / name).stat().st_size for name in ("index.wasm", "index.pck")}
    config = re.findall(r"const GODOT_CONFIG = (.+?);", page)
    require(len(config) == 1, "Missing or ambiguous Web configuration")
    cfg = decode(config[0])
    require(cfg["fileSizes"] == sizes and cfg["args"] == [] and cfg["executable"] == "index"
            and cfg["gdextensionLibs"] == [] and cfg["ensureCrossOriginIsolationHeaders"] is True
            and "const GODOT_THREADS_ENABLED = true;" in page
            and ("GameWaveWebPack.start(" in page) == world
            and ("engine.startGame(" in page) != world
            and not re.search(r"gamewave_internal_test|--(?:internal-test|script|main-pack|local-direct)", page),
            "Unexpected Web loader, flags or export sizes")
    with (web / "index.wasm").open("rb") as stream:
        require(stream.read(8) == b"\x00asm\x01\0\0\0", "Missing WebAssembly header")


def paid_roots(web, mac, packs):
    """Accept separate CLI target inventories or the common two-target inventory."""
    require(web.name == "web" and mac.parts[-2:] == ("native", "macos-arm64"),
            "Use the official web/ and native/macos-arm64/ paths")
    meta = "gamewave-native-pack/"
    bundle = decode(file(mac / meta / "manifest.json").read_bytes())
    bins = chunk_list(bundle, packs["mac"], "mac")
    mac_names = {"game.pck", meta + "manifest.json"} | {meta + n for n in bins}
    web_names = WEB_BASE | {"index.pck", "index.pck.gz"}
    same_names(inventory(web), web_names, "Paid Web")
    same_names(inventory(mac), mac_names, "Paid Mac")
    by_root = {web.parent: {"web/" + name for name in web_names}}
    by_root.setdefault(mac.parents[1], set()).update("native/macos-arm64/" + name for name in mac_names)
    for folder, members in by_root.items():
        meta = decode(file(folder / "artifacts.json").read_bytes())
        require(meta["schema_version"] == 1, "Invalid paid artifact schema")
        same_names(inventory(folder), members | {"artifacts.json"}, "CLI export")
        rows = meta["files"]
        same_names([item["path"] for item in rows], members, "CLI artifact manifest")
        require(len(rows) == len(members), "Duplicate CLI artifacts")
        for item in rows:
            name = item["path"]
            require(item == {"path": name, **receipt(folder / name)}, f"Paid artifact differs: {name}")
    check_chunks(bundle, lambda name: (mac / "gamewave-native-pack" / name).read_bytes())


def clients(args):
    web, mac = path_arg(args.web), path_arg(args.mac)
    edition = args.edition
    version, native = identity(args.manifest, edition)
    world = edition == "world"
    if world:
        require(web == path_arg(args.manifest).parent / "client" and mac == web / "native/macos-arm64",
                "Provide both clients from the same World release")
    paths = {"web": file(web / "index.pck"), "mac": file(mac / "game.pck")}
    packs = {target: inspect_pack(path, edition, target, version) for target, path in paths.items()}
    chunks = None
    if world:
        require(all(native[k] == packs["mac"][k] for k in ("size_bytes", "sha256")),
                "Native bytes do not match the World manifest")
        chunks = decode(file(web / CHUNKS / "manifest.json").read_bytes())
        bins = chunk_list(chunks, packs["web"], "web")
        names = set(WEB_FILES) | {CHUNKS + n for n in bins}
        same_names(inventory(web), names | {NATIVE, "index.pck"}, "World client")
        loader = (web / CHUNKS / "loader.js").read_text(encoding="utf-8")
        bundled = re.findall(r"const bundledManifest = (.+?);", loader)
        require(len(bundled) == 1 and decode(bundled[0]) == chunks
                and "new DecompressionStream('gzip')" in loader, "Wrong GameWave loader")
        check_chunks(chunks, lambda n: (web / CHUNKS / n).read_bytes())
    else:
        paid_roots(web, mac, packs)
        names = WEB_BASE | {"index.pck"}
    check_html(web, world)
    return version, packs, {name: web / name for name in names}, paths["mac"], chunks


def directions(version, edition, platform):
    if platform == "mac":
        zh = """完整解压，在 Apple 芯片 Mac 上打开 Gravefare.app。
这是本地临时签名的 Godot 4.7.2 调试版，未公证。仅在信任来源时打开。
如被系统拦截，请停止并核实来源。保持应用包完整。
沿用原存档目录 ~/Library/Application Support/Godot/app_userdata/脑腐清除计划 BRAINROT.EXE
要停记战役日志，可在该目录的 field_review 子目录中创建名为 disabled 的空文件，再启动游戏。
也可在解压目录运行 open Gravefare.app --args -- --no-field-review，仅停记这次启动。"""
        en = """Extract the ZIP and open Gravefare.app on an Apple Silicon Mac.
This Godot 4.7.2 debug build is locally signed and not notarized by Apple.
Open it only if you trust the source. If blocked, stop and verify the source.
The app shares the existing save folder shown above. To stop logging, place an
empty file named disabled inside its field_review folder before launch.
For one launch, run open Gravefare.app --args -- --no-field-review from here."""
    else:
        zh = """完整解压，需要 Python 3.9+。Mac 可打开 Play Web.command。
也可在解压后的目录运行 python3 -I web_launcher.py，保持终端打开。按 Ctrl+C 停止。
请访问 http://127.0.0.1:8128/ ，不要双击 index.html。使用支持 WebGL 2、
跨源隔离和 SharedArrayBuffer 的现代浏览器。端口占用时先关闭先前的启动器。
保存进度要沿用相同浏览器、配置、地址和端口。隐私模式、清空站点或换端口可能丢失进度。
自愿导出自己的日志时，先返回车站或退出游戏，等待同步。保持服务运行，用同一浏览器
新开 http://127.0.0.1:8128/review.html ，点「读取本机日志」再点「下载 JSONL」。
如果换过端口，两页都要使用新端口。该页只读，不上传。可随时关闭，不需要导出或分享。
网页没有日志停记按钮。仅想临时体验可用独立隐私窗口，关闭全部隐私窗口后进度也可能丢失。"""
        en = """Extract everything. Use Python 3.9+ and open Play Web.command on Mac
or run python3 -I web_launcher.py in the extracted folder. Keep the terminal
open. Ctrl+C stops the server. If busy, close the previous launcher first.
Visit http://127.0.0.1:8128/ in a modern browser with WebGL 2, cross-origin
isolation and SharedArrayBuffer support. Opening index.html directly will fail.
Keep the same browser profile, address and port for saves. For a voluntary copy
of your own journal, return to the station or exit the game and wait for sync.
Keep the launcher open. Visit http://127.0.0.1:8128/review.html in another tab
of the same browser. Use the same port on both pages if you changed it.
Choose 01 to read, then 02 to download JSONL. No upload or sharing is required.
Close the page to opt out of export. Web has no in-game logging toggle. Private
browsing may discard both journal and saves after the last private window closes."""
        if edition == "world":
            zh += "\n官方加载器还需要 DecompressionStream 和 Web Crypto 方可校验并解压游戏。"
            en += "\nThe official loader also requires DecompressionStream and Web Crypto."
        else:
            zh += "\n本版面向 GameWave 宿主，普通浏览器可能报数据桥错误。"
            en += "\nThis Host build may report data bridge errors in an ordinary browser."
    if edition == "world":
        zh += """

未手动选择语言时，中文环境下默认显示英语。要切换文字，请依次选择
Settings → Gameplay → Language → 简体中文（设置 → 游戏设置 → 语言）。语音仍为英语。"""
        en += """

With no language selected, the game defaults to English in a Chinese locale.
For Simplified Chinese text, choose Settings → Gameplay → Language → 简体中文.
Voices remain in English."""
    else:
        zh += "\n\n游戏语言由 GameWave 宿主决定。宿主语言为中文时，游戏显示英语。"
        en += "\n\nThe game follows the GameWave Host language and uses English for Chinese locales."
    return f"""冥票 / GRAVEFARE    {version}    GameWave {SDK} · {edition}

{zh}

WASD 移动，Shift 跑，Space 闪避，E 互动，鼠标左键射击，Esc 暂停。暂停后可在设置中调画质。
触屏时左侧摇杆移动，右侧滑动瞄准。按 T 或轻触跳过转场，加载仍会继续。
四段章间短片为本地引擎制作的 CG。先前未采用的 AI 试片未收录。
只有按顺序前往下一章并通过必要核验后才播放。加载完成就进入游戏，短片可能提前结束。
第五章获胜后可在结算页点「回看《两声之后》」，不会自动播放。
本地包保留 GameWave 核验。熔炉第二个阀门后及进入第三至五章前均需宿主确认。
无宿主时可能只能试玩。安装不授予购买或会员权限，未验证真实交易。价格与权限以宿主为准。
战役统计保存在 user://field_review/run0.jsonl 至 run7.jsonl，最多八份，每份 512 KiB。
停记参数 --no-field-review 或标记 field_review/disabled 只作用于支持传参或文件访问的启动环境。
请勿删除存档或清空站点来清理日志。GameWave 自身的平台服务遵循宿主规则。

{en}

Move with WASD, sprint with Shift, dodge with Space, interact with E, fire with
left click and pause with Esc. Adjust graphics in pause settings. On touch,
use the left stick to move and drag on the right to aim.
Four locally produced engine CG clips cover actual loading between consecutive
chapters after required checks. They may end early. Tap or press T to skip the
picture while loading continues. The rejected AI trial is excluded.
Choose After Two Taps on the chapter-five victory report to watch the replay.
GameWave checks access after the second Foundry valve and before chapters 3–5.
Without the Host, play may stop at the trial boundary. Installing this build
grants no purchase or membership. Live billing was not tested. Host rules apply.
Local campaign statistics rotate through user://field_review/run0.jsonl to
run7.jsonl, up to 512 KiB each. Where supported, opt out before launch with
--no-field-review or a field_review/disabled marker. Keep your saves intact.

Powered by Godot Engine 4.7.2 · Godot Engine contributors, Juan Linietsky and Ariel Manzur.
See Godot-LICENSE.txt, Godot-COPYRIGHT.txt and the font and netfox notices in licenses/.
"""


def notices():
    items = {Path(key).name: path for key, path in licenses(ENGINE_ROOT / "licenses/godot").items()}
    for family in ("notosanskr", "notosansthai"):
        items[family + "-OFL.txt"] = ROOT / "assets/fonts" / family / "licenses/OFL.txt"
    items["RobotoMono-OFL.txt"] = ROOT / "addons/gamewave_sdk/console/fonts/OFL.txt"
    require(len(items) == 16, "Unexpected license set")
    return {key: file(path) for key, path in items.items()}


def web_files(version, edition, original, legal):
    require(digest(file(REVIEW)) == REVIEW_SHA, "Unreviewed companion page")
    client = {**original, "review.html": REVIEW}
    client.update({"licenses/" + key: path for key, path in legal.items()})
    hashes = {key: digest(path) for key, path in sorted(client.items())}
    script = file(HERE / "web_launcher.py").read_text(encoding="utf-8")
    require(script.count("\nFILES = {}\n") == 1, "Missing launcher inventory")
    script = script.replace("\nFILES = {}\n", "\nFILES = " + json.dumps(hashes, indent=4) + "\n")
    files = {"client/" + key: path for key, path in client.items()}
    files.update({"README.txt": directions(version, edition, "web").encode(),
                  "web_launcher.py": script.encode(), LAUNCH: COMMAND.encode()})
    return {"Gravefare-Web/" + name: value for name, value in files.items()}


def mac_files(version, edition, pack, icon, legal):
    require(digest(file(DEFAULT_RUNTIME)) == RUNTIME_SHA, "Verify the installed 4.7.2 arm64 template")
    readme = directions(version, edition, "mac").encode()
    info = {
        "CFBundleIdentifier": BUNDLE_ID, "CFBundleName": "Gravefare",
        "CFBundleDisplayName": "Gravefare", "CFBundleExecutable": "Gravefare",
        "CFBundleShortVersionString": version, "CFBundleVersion": "1",
        "CFBundleInfoDictionaryVersion": "6.0", "CFBundleDevelopmentRegion": "en",
        "CFBundleIconFile": "Seven.icns", "CFBundlePackageType": "APPL",
        "CFBundleSupportedPlatforms": ["MacOSX"], "LSMinimumSystemVersion": "11.0",
        "LSApplicationCategoryType": "public.app-category.action-games",
        "NSHighResolutionCapable": True, "NSHumanReadableCopyright": "GRAVEFARE · GameWave local client",
    }
    result = {"README.txt": readme, RES + "README.txt": readme, RES + "game.pck": pack,
              RES + "Seven.icns": icon, MAC + "Gravefare": LAUNCHER.encode(),
              MAC + "godot-runtime": DEFAULT_RUNTIME, CONTENTS + "PkgInfo": b"APPL????",
              CONTENTS + "Info.plist": plistlib.dumps(info)}
    result.update({RES + "licenses/" + name: path for name, path in legal.items()})
    return result


def permissions(name):
    return 0o755 if name.startswith(MAC) or name == "Gravefare-Web/" + LAUNCH else 0o644


def codesign(*args):
    proc = subprocess.run(["/usr/bin/codesign", *args], capture_output=True, text=True, timeout=90)
    if proc.returncode:
        raise ValueError("codesign failed: " + proc.stderr.strip())
    return proc.stderr


def verify_mac(directory):
    app = directory / APP
    runtime = directory / MAC / "godot-runtime"
    with runtime.open("rb") as stream:
        require(struct.unpack("<II", stream.read(8)) == (0xfeedfacf, 0x0100000c)
                and digest(runtime) == RUNTIME_SHA, "Wrong arm64 runtime")
    for binary in (runtime, directory / MAC / "Gravefare"):
        require(stat.S_IMODE(binary.stat().st_mode) == 0o755 and os.access(binary, os.X_OK),
                "Executable mode lost")
    codesign("--verify", "--strict", "--deep", app)
    details = codesign("--display", "--verbose=3", app)
    require("Signature=adhoc" in details and f"Identifier={BUNDLE_ID}\n" in details,
            "Wrong app signature identity")
    # Keep the signed Studio template intact. Legacy offline icon audits expect
    # it to be re-signed ad hoc as well as the outer app.
    codesign("--verify", "--strict", runtime)
    inner = codesign("--display", "--verbose=3", runtime)
    cdhash = re.search(r"(?m)^CDHash=([a-f0-9]+)$", inner)
    seals = plistlib.loads((app / "Contents/_CodeSignature/CodeResources").read_bytes())["files2"]
    require(cdhash and bytes.fromhex(cdhash[1]) == seals["MacOS/godot-runtime"]["cdhash"],
            "Runtime does not match the sealed executable")
    for name in ("Resources/game.pck", "Resources/Seven.icns"):
        require(seals[name]["hash2"].hex() == digest(app / "Contents" / name),
                f"Unsigned or changed bundle member: {name}")


def stage_mac(directory, items):
    for name, value in items.items():
        destination = directory / name
        destination.parent.mkdir(parents=True, exist_ok=True)
        if isinstance(value, bytes):
            destination.write_bytes(value)
        else:
            shutil.copyfile(value, destination)
        destination.chmod(permissions(name))
    # Retain the original, already signed runtime byte-for-byte.
    codesign("--verify", "--strict", directory / MAC / "godot-runtime")
    codesign("--force", "--sign", "-", "--timestamp=none", directory / APP)
    verify_mac(directory)
    return {name: directory / name for name in inventory(directory)}


def write_zip(path, items):
    with zipfile.ZipFile(path, "x", allowZip64=True) as bundle:
        for name, value in sorted(items.items()):
            info = zipfile.ZipInfo(name)
            info.create_system = 3
            info.external_attr = (stat.S_IFREG | permissions(name)) << 16
            info.compress_type = zipfile.ZIP_STORED if name.endswith(".bin") else zipfile.ZIP_DEFLATED
            with bundle.open(info, "w") as dest:
                if name == EMPTY_CMS:
                    require(path_arg(value).is_file() and value.stat().st_size == 0,
                            "Expected an empty ad-hoc CMS signature")
                elif isinstance(value, bytes):
                    dest.write(value)
                else:
                    with file(value).open("rb") as source:
                        shutil.copyfileobj(source, dest, 1024 * 1024)


def verify_zip(path, items, pack, *, extract=None, chunks=None):
    """Read every entry to EOF for CRC, compare against originals, then verify its use."""
    mac = extract is not None
    signatures = {CONTENTS + "_CodeSignature/" + key for key in
                  ("CodeDirectory", "CodeRequirements", "CodeResources", "CodeSignature")} if mac else set()
    pck = RES + "game.pck" if mac else "Gravefare-Web/client/index.pck"
    with zipfile.ZipFile(file(path)) as archive:
        names = archive.namelist()
        require(len(names) == len(set(names)) and not archive.comment, "Duplicate ZIP entries or comment")
        same_names(names, set(items) | signatures, path.name)
        for member in archive.infolist():
            name = member.filename
            mode = member.external_attr >> 16
            require(stat.S_ISREG(mode) and stat.S_IMODE(mode) == permissions(name)
                    and member.orig_filename == name and not member.flag_bits & 1
                    and member.compress_type == (zipfile.ZIP_STORED if name.endswith(".bin")
                                                 else zipfile.ZIP_DEFLATED), f"Unexpected ZIP mode: {name}")
            if name in signatures:
                require(member.file_size <= 1024**2 and (member.file_size == 0) == (name == EMPTY_CMS),
                        "Unexpected signature length")
                expected = None
            else:
                value = items[name]
                size = len(value) if isinstance(value, bytes) else value.stat().st_size
                require(member.file_size == size, f"Changed length in ZIP: {name}")
                expected = sha(value) if isinstance(value, bytes) else digest(value)
                if name == pck:
                    require(size == pack["size_bytes"] and expected == pack["sha256"], "PCK changed")
            with archive.open(member) as stream:
                if mac:
                    dest = extract / name
                    dest.parent.mkdir(parents=True, exist_ok=True)
                    with dest.open("xb") as out:
                        shutil.copyfileobj(stream, out, 1024 * 1024)
                    dest.chmod(permissions(name))
                    actual = digest(dest)
                else:
                    checksum = hashlib.sha256()
                    for block in iter(lambda: stream.read(1024 * 1024), b""):
                        checksum.update(block)
                    actual = checksum.hexdigest()
                require(expected is None or actual == expected, f"Changed contents in ZIP: {name}")
        if mac:
            verify_mac(extract)
        elif chunks:
            prefix = "Gravefare-Web/client/" + CHUNKS
            config = decode(archive.read(prefix + "manifest.json"))
            require(config == chunks, "Changed transport metadata")
            chunk_list(config, pack, "web")
            check_chunks(config, lambda name: archive.read(prefix + name))
        else:
            require(pck in names, "No raw client PCK in paid Web archive")
    return {**receipt(path), "name": path.name, "files": len(names), "crc": True, "pck": pack}


def assemble(args):
    out, work, icons = map(path_arg, (args.out, args.work, args.icons))
    require(work.is_dir() and work.is_relative_to(ROOT / "tmp") and work != ROOT / "tmp"
            and os.access(work, os.W_OK), "Provide a writable private work directory below tmp/")
    require(out.parent.is_dir() and not (work.is_relative_to(out) or out.is_relative_to(work)),
            "Use an existing output parent separate from temporary work")
    for src in (path_arg(args.web), path_arg(args.mac), icons):
        require(not out.is_relative_to(src) and not work.is_relative_to(src),
                "Inputs are read-only")
    if args.verify:
        same_names(inventory(out), {MAC_ZIP, WEB_ZIP}, "Local delivery")
    else:
        require(not os.path.lexists(out), "Choose a new local output directory")
    version, packs, original, native, chunks = clients(args)
    inventory(icons)
    icon = verify_icons(icons)
    branding = {name: file(icons / name) for name in ("index.icon.png", "index.apple-touch-icon.png")}
    legal = notices()
    web = web_files(version, args.edition, {**original, **branding}, legal)
    mac = mac_files(version, args.edition, native, icon, legal)
    with tempfile.TemporaryDirectory(prefix="pair-", dir=work) as temporary:
        scratch = Path(temporary)
        folder = out if args.verify else scratch
        if not args.verify:
            signed = stage_mac(scratch / "signed", mac)
            write_zip(folder / MAC_ZIP, signed)
            write_zip(folder / WEB_ZIP, web)
        reports = [
            verify_zip(folder / MAC_ZIP, mac, packs["mac"], extract=scratch / "unpacked"),
            verify_zip(folder / WEB_ZIP, web, packs["web"], chunks=chunks),
        ]
        if not args.verify:
            # The output appears only after both private ZIPs pass. Never replace a peer.
            out.mkdir()
            created = []
            try:
                for report in reports:
                    dest = out / report["name"]
                    with (folder / dest.name).open("rb") as source, dest.open("xb") as target:
                        created.append(dest)
                        shutil.copyfileobj(source, target, 1024 * 1024)
                    require(digest(dest) == report["sha256"], f"Copy failed: {dest.name}")
            except BaseException:
                for item in created:
                    item.unlink()
                out.rmdir()
                raise
    return {"edition": args.edition, "game_id": IDS[args.edition], "version": version, "sdk": SDK,
            "output": str(out), "archives": reports, "licenses": len(legal),
            "ad_hoc_verified": True, "notarized": False, "review_sha256": REVIEW_SHA,
            "icons": {"Seven.icns": sha(icon), **{key: digest(path) for key, path in branding.items()}},
            "web_chunks": len(chunks["chunks"]) if chunks else 0, "runtime_checked": False}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--edition", choices=IDS, required=True)
    parser.add_argument("--manifest", type=Path, required=True,
                        help="World export manifest.json or the generated paid source manifest.json")
    parser.add_argument("--web", type=Path, required=True, help="Directory containing index.html")
    parser.add_argument("--mac", type=Path, required=True, help="Directory containing game.pck")
    parser.add_argument("--icons", type=Path, required=True, help="Output of tools/field/insignia/render.sh")
    parser.add_argument("--work", type=Path, required=True, help="Existing private directory under tmp/")
    parser.add_argument("--out", type=Path, required=True, help="New local directory for the two ZIPs")
    parser.add_argument("--verify", action="store_true", help="Read and verify an existing pair")
    try:
        result = assemble(parser.parse_args())
    except (OSError, RuntimeError, ValueError, TypeError, KeyError, IndexError, struct.error,
            zipfile.BadZipFile, zlib.error, subprocess.SubprocessError) as error:
        parser.exit(1, f"Local assembly rejected: {error}\n")
    print("GRAVEFARE_LOCAL_PACKAGE", json.dumps(result, ensure_ascii=False), "failures=0")


if __name__ == "__main__":
    main()
