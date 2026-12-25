"""Focused, non-delivery tests. No game or SDK process is launched."""
import gzip
import http.client
import io
import json
from pathlib import Path
import runpy
import shutil
import struct
import sys
import threading
import unittest
import zipfile

if __package__:
    from . import package_local as pkg
else:
    import package_local as pkg

WORK = pkg.ROOT / "tmp/checks/CG-TRANSIT-1226/wrap-03"
ARCHIVED = pkg.ROOT / "export/GRAVEFARE-GameWave-1.5.30"
RAW = b"Transport test only. Not a game.\n" * 173
PACK = {"size_bytes": len(RAW), "sha256": pkg.sha(RAW)}


def setUpModule():
    pkg.path_arg(WORK).mkdir(parents=True, exist_ok=False)


def tearDownModule():
    shutil.rmtree(WORK)
    if WORK.exists():
        raise RuntimeError("Fixture cleanup failed")


def transport(raw, extra=b""):
    payload = gzip.compress(raw, mtime=0) + extra
    manifest = {"schema_version": 1, "codec": "gzip", "generator": "gamewave_cli/web-prepare",
                "pack": "index.pck", "pack_bytes": len(raw), "pack_sha256": pkg.sha(raw),
                "compressed_bytes": len(payload), "chunks": []}
    files = {}
    for part in (payload[:8], payload[8:-9], payload[-9:]):
        name = pkg.sha(part) + ".bin"
        manifest["chunks"].append({"file": name, "bytes": len(part), "sha256": pkg.sha(part)})
        files[name] = part
    return manifest, files


def web_fixture(base, world):
    assets = {name: b"Test data" for name in pkg.WEB_BASE}
    manifest = None
    if world:
        manifest, pieces = transport(RAW)
        for name, data in pieces.items():
            assets[pkg.CHUNKS + name] = data
        assets[pkg.CHUNKS + "loader.js"] = b"test loader"
        assets[pkg.CHUNKS + "manifest.json"] = json.dumps(manifest).encode()
    else:
        assets["index.pck"] = RAW
    files = {}
    for name, data in assets.items():
        files[name] = base / name
        files[name].parent.mkdir(parents=True, exist_ok=True)
        files[name].write_bytes(data)
    edition = "world" if world else "client_only"
    return pkg.web_files("0.0.0", edition, files, pkg.notices()), manifest


class Inputs(unittest.TestCase):
    def test_editions_are_distinct(self):
        version, native = pkg.identity(ARCHIVED / "world/manifest.json", "world")
        self.assertEqual(version, "0.1.0")
        self.assertEqual(native["entry"], "client/" + pkg.NATIVE)
        self.assertIsNone(pkg.identity(pkg.HERE / "client.json", "client_only")[1])
        for path, edition in ((ARCHIVED / "world/manifest.json", "client_only"),
                              (pkg.HERE / "client.json", "world")):
            with self.assertRaises(ValueError):
                pkg.identity(path, edition)
        with self.assertRaisesRegex(ValueError, "Duplicate"):
            pkg.decode('{"game": 1, "game": 2}')

    def test_original_pcks_have_correct_entry_but_lack_the_new_films(self):
        for edition, target, name in (
            ("world", "web", "world/client/index.pck"),
            ("world", "mac", "world/client/native/macos-arm64/game.pck"),
            ("client_only", "web", "client_only/web/web/index.pck"),
            ("client_only", "mac", "client_only/macos-arm64/native/macos-arm64/game.pck"),
        ):
            with self.subTest(name=name):
                path = ARCHIVED / name
                if target == "web":
                    pkg.check_html(path.parent, edition == "world")
                with self.assertRaisesRegex(ValueError, "Missing 7 client resources"):
                    pkg.inspect_pack(path, edition, target, "0.1.0")
                with path.open("rb") as stream:
                    entries = pkg.pack_directory(stream, path.stat().st_size)
                    def read(key):
                        pos, size, _ = entries[key]
                        stream.seek(pos)
                        return stream.read(size)
                    other = "client_only" if edition == "world" else "world"
                    with self.assertRaises(ValueError):
                        pkg.check_entry(read, other, target, "0.1.0")
                    with self.assertRaisesRegex(ValueError, "Approved movies"):
                        pkg.check_films(entries, read)

    def test_original_world_compressed_stream(self):
        web = ARCHIVED / "world/client"
        directory = web / pkg.CHUNKS
        manifest = pkg.decode((directory / "manifest.json").read_bytes())
        names = pkg.chunk_list(manifest, pkg.receipt(web / "index.pck"), "web")
        self.assertEqual(pkg.inventory(directory), names | {"loader.js", "manifest.json"})
        pkg.check_chunks(manifest, lambda key: (directory / key).read_bytes())

    def test_original_paid_artifact_inventories(self):
        root = ARCHIVED / "client_only"
        web, mac = root / "web/web", root / "macos-arm64/native/macos-arm64"
        packs = {"web": pkg.receipt(web / "index.pck"), "mac": pkg.receipt(mac / "game.pck")}
        pkg.paid_roots(web, mac, packs)
        packs["mac"]["sha256"] = "0" * 64
        with self.assertRaisesRegex(ValueError, "Transport"):
            pkg.paid_roots(web, mac, packs)

    def test_combined_paid_artifact_inventory_and_extra_files(self):
        base = WORK / "combined"
        web = base / "web"
        mac = base / "native/macos-arm64"
        parts = mac / "gamewave-native-pack"
        web.mkdir(parents=True)
        parts.mkdir(parents=True)
        for name in pkg.WEB_BASE:
            (web / name).write_bytes(b"fixture")
        (web / "index.pck").write_bytes(RAW)
        (web / "index.pck.gz").write_bytes(gzip.compress(RAW, mtime=0))
        (mac / "game.pck").write_bytes(RAW)
        config, chunks = transport(RAW)
        config.update(pack="game.pck", generator="gamewave/native-pack")
        (parts / "manifest.json").write_text(json.dumps(config))
        for name, data in chunks.items():
            (parts / name).write_bytes(data)
        rows = [{"path": n, **pkg.receipt(base / n)} for n in sorted(pkg.inventory(base))]
        (base / "artifacts.json").write_text(json.dumps({"schema_version": 1, "files": rows}))
        packs = {"web": PACK, "mac": PACK}
        pkg.paid_roots(web, mac, packs)
        (web / "extra.txt").write_bytes(b"unexpected")
        with self.assertRaisesRegex(ValueError, "inventory"):
            pkg.paid_roots(web, mac, packs)

    def test_injected_web_override_is_rejected(self):
        web = WORK / "html"
        web.mkdir()
        html = (ARCHIVED / "world/client/index.html").read_text()
        (web / "index.html").write_text(html.replace('"args":[]', '"args":["--internal-test"]'))
        for name in ("index.wasm", "index.pck"):
            with (web / name).open("wb") as stream:
                stream.truncate((ARCHIVED / "world/client" / name).stat().st_size)
        with self.assertRaisesRegex(ValueError, "loader"):
            pkg.check_html(web, True)

    def test_duplicate_console_or_test_overrides(self):
        with self.assertRaises(ValueError):
            pkg.project_strings(b"ECFG" + bytes(4) + b"gamewave_internal_test")
        settings = {"platform_sdk/game_id": "g_b903c9a70c79",
                    "application/run/main_scene": "res://scenes/Launch.tscn",
                    "application/config/version": "0.0.0", "_custom_features": "gamewave_console"}
        data = b"ECFG" + struct.pack("<I", len(settings))
        for key, value in settings.items():
            data += struct.pack("<I", len(key)) + key.encode()
            data += struct.pack("<III", len(value) + 8, 4, len(value)) + value.encode()
        with self.assertRaisesRegex(ValueError, "channel"):
            pkg.check_entry(lambda _: data, "world", "web", "0.0.0")
        with self.assertRaisesRegex(ValueError, "Test-only"):
            pkg.check_resources({"project.binary": (), "tests/probe.gd": ()}, None, "world", "web", "")

    def test_invalid_pck_names_flags_offsets(self):
        for path, flags, offset in (("../secret", 0, 0), ("ok", 1, 0), ("ok", 0, 1000)):
            key = path.encode().ljust(16, b"\0")
            header = struct.pack("<4s5IQQ", b"GDPC", 4, 4, 7, 2, 2, 112, 128)
            blob = header.ljust(128, b"\0") + struct.pack("<II", 1, len(key)) + key
            blob += struct.pack("<QQ16sI", offset, 1, bytes(16), flags)
            with self.assertRaises(ValueError):
                pkg.pack_directory(io.BytesIO(blob), len(blob))

    def test_changed_chunk_length_hash_order_and_trailing_bytes(self):
        manifest, parts = transport(RAW)
        self.assertEqual(pkg.chunk_list(manifest, PACK, "web"), set(parts))
        pkg.check_chunks(manifest, parts.__getitem__)
        with self.assertRaisesRegex(ValueError, "Damaged"):
            pkg.check_chunks(manifest, lambda key: parts[key] + b"!")
        with self.assertRaisesRegex(ValueError, "Damaged"):
            pkg.check_chunks(manifest, lambda key: bytes(len(parts[key])))
        manifest["chunks"].reverse()
        with self.assertRaises((ValueError, pkg.zlib.error)):
            pkg.check_chunks(manifest, parts.__getitem__)
        manifest, parts = transport(RAW, b"tail")
        with self.assertRaisesRegex(ValueError, "Trailing"):
            pkg.check_chunks(manifest, parts.__getitem__)
        manifest["chunks"][0]["file"] = "../broken.bin"
        with self.assertRaisesRegex(ValueError, "chunk metadata"):
            pkg.chunk_list(manifest, PACK, "web")

    def test_link_and_overwrite_guard(self):
        folder = WORK / "owned"
        folder.mkdir()
        (folder / "linked").symlink_to(pkg.REVIEW)
        with self.assertRaises(ValueError):
            pkg.inventory(folder)
        with self.assertRaises(ValueError):
            pkg.file(folder / "linked")
        args = pkg.argparse.Namespace(work=folder, icons=ARCHIVED, out=WORK / "old",
                                      web=ARCHIVED, mac=ARCHIVED, verify=False)
        args.out.mkdir()
        with self.assertRaisesRegex(ValueError, "new local"):
            pkg.assemble(args)


class LocalDelivery(unittest.TestCase):
    def test_readme_language_policy_by_edition(self):
        picker = "Settings → Gameplay → Language → 简体中文"
        for platform in ("mac", "web"):
            with self.subTest(platform=platform):
                world = pkg.directions("0.0.0", "world", platform)
                paid = pkg.directions("0.0.0", "client_only", platform)
                for text in (world, paid):
                    self.assertNotIn("--language", text)
                self.assertEqual(world.count(picker), 2)
                self.assertIn("设置 → 游戏设置 → 语言", world)
                self.assertIn("中文环境下默认显示英语", world)
                self.assertIn("defaults to English in a Chinese locale", world)
                self.assertIn("语音仍为英语", world)
                self.assertIn("Voices remain in English", world)
                self.assertIn("宿主语言为中文时，游戏显示英语", paid)
                self.assertIn("follows the GameWave Host language", paid)
                self.assertNotIn("→", paid)
                self.assertNotIn("简体中文", paid)

    def test_two_web_formats_and_read_only_review(self):
        for world in (True, False):
            base = WORK / ("world" if world else "paid")
            items, manifest = web_fixture(base / "data", world)
            path = base / "fixture.zip"
            pkg.write_zip(path, items)
            result = pkg.verify_zip(path, items, PACK, chunks=manifest)
            self.assertEqual(result["pck"], PACK)
            with zipfile.ZipFile(path) as bundle:
                self.assertEqual(pkg.sha(bundle.read("Gravefare-Web/client/review.html")), pkg.REVIEW_SHA)
                self.assertEqual("Gravefare-Web/client/index.pck" in bundle.namelist(), not world)
                self.assertFalse(any(n.endswith(".gz") for n in bundle.namelist()))
                self.assertEqual(sum("/licenses/" in n for n in bundle.namelist()), 16)
            with self.assertRaises(FileExistsError):
                pkg.write_zip(path, items)
            wrong = dict(items)
            wrong["Gravefare-Web/README.txt"] = b"unapproved"
            with self.assertRaisesRegex(ValueError, "length"):
                pkg.verify_zip(path, wrong, PACK, chunks=manifest)
            bad = base / "extra.zip"
            pkg.write_zip(bad, {**items, "Gravefare-Web/client/extra.bin": b"extra"})
            with self.assertRaisesRegex(ValueError, "inventory"):
                pkg.verify_zip(bad, items, PACK, chunks=manifest)
            if world:
                name = "Gravefare-Web/client/" + pkg.CHUNKS + manifest["chunks"][0]["file"]
                with zipfile.ZipFile(path) as bundle:
                    entry = bundle.getinfo(name)
                with path.open("r+b") as mutable:
                    mutable.seek(entry.header_offset + 30 + len(name.encode()))
                    mutable.write(b"!")
                with self.assertRaisesRegex(zipfile.BadZipFile, "CRC"):
                    pkg.verify_zip(path, items, PACK, chunks=manifest)

    @unittest.skipUnless(sys.platform == "darwin" and pkg.DEFAULT_RUNTIME.is_file(), "macOS signing only")
    def test_signed_shell_survives_extraction(self):
        # Non-playable fixture, no application launch or editor.
        items = pkg.mac_files("0.0.0", "world", RAW, b"test icon", pkg.notices())
        signed = pkg.stage_mac(WORK / "sign", items)
        path = WORK / "nonplayable.zip"
        pkg.write_zip(path, signed)
        out = WORK / "unpacked"
        result = pkg.verify_zip(path, items, PACK, extract=out)
        self.assertEqual(result["pck"], PACK)
        self.assertEqual(pkg.digest(out / pkg.MAC / "godot-runtime"), pkg.RUNTIME_SHA)
        self.assertFalse((out / pkg.RES / "review.html").exists())
        (out / pkg.RES / "game.pck").write_bytes(b"tampered")
        with self.assertRaisesRegex(ValueError, "codesign"):
            pkg.verify_mac(out)

    def test_loopback_http(self):
        base = WORK / "http"
        items, _ = web_fixture(base / "data", False)
        for name, value in items.items():
            path = base / name
            path.parent.mkdir(parents=True, exist_ok=True)
            if isinstance(value, bytes):
                path.write_bytes(value)
            else:
                shutil.copyfile(value, path)
        root = base / "Gravefare-Web"
        script = runpy.run_path(str(root / "web_launcher.py"))
        self.assertEqual(script["PORT"], 8128)
        self.assertEqual(script["HOST"], "127.0.0.1")
        client = root / "client"
        script["check_files"](client)
        (client / "unlisted.txt").write_text("private")
        with script["ThreadingHTTPServer"]((script["HOST"], 0), script["Handler"]) as server:
            server.directory = client
            thread = threading.Thread(target=server.serve_forever, kwargs={"poll_interval": .05})
            thread.start()
            try:
                def request(name, status=200, method="GET", headers=None):
                    con = http.client.HTTPConnection(*server.server_address, timeout=3)
                    try:
                        con.request(method, name, headers=headers or {})
                        response = con.getresponse()
                        data = response.read()
                        self.assertEqual(response.status, status)
                        self.assertNotIn("Access-Control-Allow-Origin", response.headers)
                        self.assertEqual(response.headers["Cross-Origin-Opener-Policy"], "same-origin")
                        self.assertEqual(response.headers["Cross-Origin-Embedder-Policy"], "require-corp")
                        self.assertEqual(response.headers["Cross-Origin-Resource-Policy"], "same-origin")
                        return response.headers["Content-Type"], data
                    finally:
                        con.close()

                self.assertEqual(request("/")[1], b"Test data")
                self.assertEqual(request("/index.wasm", method="HEAD"), ("application/wasm", b""))
                self.assertEqual(request("/index.js")[0], "application/javascript")
                self.assertEqual(request("/index.pck"), ("application/octet-stream", RAW))
                self.assertEqual(pkg.sha(request("/review.html")[1]), pkg.REVIEW_SHA)
                request("/unlisted.txt", 404)
                request("/../README.txt", 404)
                request("/review.html", 403, headers={"Origin": "http://example.invalid"})
                request("/", 403, headers={"Host": "example.invalid"})
                request("/", 501, "POST")
                (client / "review.html").write_bytes(b"changed")
                with self.assertRaisesRegex(ValueError, "changed"):
                    script["check_files"](client)
            finally:
                server.shutdown()
                thread.join(timeout=5)
                self.assertFalse(thread.is_alive())


if __name__ == "__main__":
    unittest.main(verbosity=2)
