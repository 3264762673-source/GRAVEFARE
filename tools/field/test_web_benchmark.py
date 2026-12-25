"""Regression checks for cold WebGL diagnostics and non-shipping fixtures."""
from pathlib import Path
import json
import tempfile
import unittest
from types import SimpleNamespace
import zipfile

from . import benchmark_web as bench
from . import build_shader_schedule as schedule
from .mobile_programs import FAMILIES
from .mobile_shaders import path_for
from .mobile_template import configure_phone


class ShaderSchedule(unittest.TestCase):
    def test_shipping_catalog_is_closed(self):
        text = schedule.OUTPUT.read_text()

        def rows(name):
            block = text.split(f"const {name} := ", 1)[1].split("\n]", 1)[0]
            return json.loads(block.rstrip().removesuffix(",") + "]")

        sources, jobs = rows("SOURCES"), rows("JOBS")
        generated = {path_for(name) for name in FAMILIES}
        self.assertEqual(len({s[0] for s in sources}), len(sources))
        for key, *recipe in sources:
            if key.startswith("generated://field/"):
                flags, features, mask = recipe
                self.assertTrue(flags.keys() <= set(schedule.PROPS[:-2]))
                self.assertGreaterEqual(min(features, mask), 0)
                continue
            path = key.removeprefix("res://")
            self.assertFalse(recipe)
            self.assertTrue(path in generated or (bench.ROOT / path).is_file(), key)
        self.assertEqual({job[0] for job in jobs}, set(range(len(sources))))
        self.assertEqual(len({tuple(job[:3]) for job in jobs}), len(jobs))
        for _, mode, mask, cost in jobs:
            self.assertIn(mode, range(4))
            self.assertTrue(0 <= mask < 2 ** 32 and 20 <= cost <= 430)
        used = set()
        for tier in ("MEDIUM", "LOW"):
            chapters = rows(tier)
            self.assertEqual(len(chapters), 5)
            for group in chapters:
                self.assertTrue(group)
                self.assertEqual(len(group), len(set(group)))
                used.update(group)
        self.assertEqual(used, set(range(len(jobs))))


class WebBenchmark(unittest.TestCase):
    def setUp(self):
        bench.TMP.mkdir(exist_ok=True)
        sandbox = tempfile.TemporaryDirectory(dir=bench.TMP)
        self.addCleanup(sandbox.cleanup)
        self.root = Path(sandbox.name)

    def test_isolated_website(self):
        original = '<head></head>\nconst engine = new Engine(GODOT_CONFIG);'
        path = self.root / "index.html"
        path.write_text(original)
        args = SimpleNamespace(chapter=2, low=True, film=False)
        a, b = (bench.page(self.root, args, salt) for salt in (.17344, .64209))
        self.assertNotEqual(a, b)
        self.assertNotIn(b"COLD_OPERAND", a)
        self.assertIn(b'--bench-chapter=2', a)
        self.assertIn(b'--bench-low', a)
        self.assertIn(b'const salt = null;', bench.page(self.root, args, None))
        self.assertEqual(path.read_text(), original)

    def test_same_tab_evidence(self):
        log = self.root / "refresh.log"
        rows = []
        files = ["index.js", "index.wasm", "index.pck"]
        for name in files:
            (self.root / name).write_bytes(b"three")
        for visit, salt in enumerate((.125, .25)):
            events = [
                ("BENCH_CACHE", {"salt": salt}),
                ("BENCH_ENTRY", {"chapter": 1}),
                ("BENCH_PLAY", {"chapter": 1}),
                ("BENCH_PROGRAMS", {"at": "BENCH_RESULT", "links": 10, "vertex": 10,
                                    "fragment": 9, "skipped": 0}),
                ("REFRESH_SAMPLE", {"visit": visit, "badge": f"COLD #{round(salt * 8388608):X}   /",
                                    "databases": 0, "mounts": 0, "files": [[f, 305, 5] for f in files]}),
            ]
            rows.extend(f'"{key} {json.dumps(value)}", source: localhost' for key, value in events)
            rows.append('"BENCH_RESULT ok", source: localhost')
        rows.append('"REFRESH_DONE", source: localhost')
        text = "\n".join(rows)
        log.write_text(text)
        ok = bench.verify_refresh(log, self.root, 1, (.125, .25))
        self.assertEqual(len(ok["entries"]), 2)
        self.assertEqual(ok["profile"], "new-then-reused")
        with self.assertRaises(RuntimeError):
            bench.verify_refresh(log, self.root, 1, (.125, .125))
        for before, after in [("305, 5", "0, 5"), ("305, 5", "305, 4"), ("COLD", "NEXT"),
                              ('"mounts": 0', '"mounts": 1'), ('"databases": 0', '"databases": 1'),
                              ("REFRESH_DONE", "INTERRUPTED"), ("index.js", "unrelated.js")]:
            log.write_text(text.replace(before, after, 1))
            with self.assertRaises(RuntimeError):
                bench.verify_refresh(log, self.root, 1, (.125, .25))

    def test_variant_keeps_other_presets(self):
        config = self.root / "export_presets.cfg"
        stock = (bench.ROOT / config.name).read_text()
        config.write_text(stock)
        template = self.root / "phone.zip"
        with zipfile.ZipFile(template, "w") as archive:
            for f in ("godot.js", "godot.wasm", "godot.html"):
                archive.writestr(f, b"fixture")
        configure_phone(self.root, template)
        once = config.read_text()
        configure_phone(self.root, template)
        self.assertEqual(once, config.read_text())
        self.assertIn("variant/thread_support=false", once)
        self.assertIn(str(template.resolve()), once)
        self.assertEqual(stock.partition("[preset.1]")[2], once.partition("[preset.1]")[2])
        self.assertEqual(stock, (bench.ROOT / config.name).read_text())
        with self.assertRaises(ValueError):
            configure_phone(bench.ROOT, template)
        with self.assertRaises(ValueError):
            bench.stage(bench.ROOT)

    def test_rejects_bad_or_reused_evidence(self):
        log = self.root / "run.log"
        rows = [
            ("BENCH_CACHE", {"salt": .125}),
            ("BENCH_PROGRAMS", {"at": "FIELD_LOAD", "links": 100}),
            ("BENCH_ENTRY", {"chapter": 3}),
            ("BENCH_PLAY", {"chapter": 3}),
            ("BENCH_PROGRAMS", {"at": "BENCH_PLAY", "links": 101}),
            ("BENCH_PROGRAMS", {"at": "BENCH_RESULT", "links": 101,
                                "vertex": 101, "fragment": 98, "empty": 3, "skipped": 0}),
        ]
        text = "".join(f'"{key} {json.dumps(value)}", source: localhost\n' for key, value in rows)
        text += '"BENCH_RESULT ok", source: localhost\n'
        log.write_text(text)
        result = bench.verify(log, False, 3, .125)
        self.assertEqual(result["entries"][0]["links_after_reveal"], 1)
        self.assertNotIn("links_after_control", result["entries"][0])
        for chapter, salt in ((1, .125), (3, .25), (None, .125)):
            with self.assertRaises(RuntimeError):
                bench.verify(log, False, chapter, salt)
        for bad in (text + "SHADER ERROR", text.replace('"skipped": 0', '"skipped": 1'),
                    text.replace("BENCH_RESULT ok", "BENCH_RESULT failed")):
            log.write_text(bad)
            with self.assertRaises(RuntimeError):
                bench.verify(log, False, 3, .125)

    def test_film_work_is_separate_from_late_links(self):
        log = self.root / "film.log"
        events = [
            ("BENCH_CACHE", {"salt": None}),
            ("BENCH_PROGRAMS", {"at": "FIELD_LOAD", "links": 100}),
            ("BENCH_ENTRY", {"chapter": 1}),
            ("BENCH_PROGRAMS", {"at": "BENCH_ENTRY", "links": 180}),
            ("BENCH_PLAY", {"chapter": 1}),
            ("BENCH_PROGRAMS", {"at": "BENCH_PLAY", "links": 182}),
            ("BENCH_PROGRAMS", {"at": "BENCH_RESULT", "links": 182, "skipped": 0}),
        ]
        log.write_text("".join(f'"{key} {json.dumps(value)}", source: localhost\n'
                               for key, value in events) + '"BENCH_RESULT ok"\n')
        result = bench.verify(log, True, None, None)["entries"][0]
        self.assertEqual(result["links_after_reveal"], 82)
        self.assertEqual(result["links_before_control"], 80)
        self.assertEqual(result["links_after_control"], 2)

    def test_three_swings_count_only_new_links(self):
        log = self.root / "swing.log"
        events = [
            ("BENCH_CACHE", {"salt": None}),
            ("BENCH_ENTRY", {"chapter": 1}),
            ("BENCH_PLAY", {"chapter": 1}),
            ("BENCH_PROGRAMS", {"at": "BENCH_PLAY", "links": 240}),
        ]
        for i, total in enumerate([242, 242, 243]):
            events.append(("BENCH_SWING", {"chapter": 1, "swing": i + 1}))
            events.append(("BENCH_PROGRAMS", {"at": "BENCH_SWING", "links": total}))
        events.append(("BENCH_PROGRAMS", {"at": "BENCH_RESULT", "links": 243, "skipped": 0}))
        text = "".join(f'"{k} {json.dumps(v)}", source: localhost\n' for k, v in events)
        text += '"BENCH_RESULT ok"\n'
        log.write_text(text)
        rows = bench.verify(log, False, 1, None)["swings"]
        self.assertEqual([row["new_links"] for row in rows], [2, 0, 1])
        log.write_text(text.replace('"swing": 2', '"swing": 1'))
        with self.assertRaises(RuntimeError):
            bench.verify(log, False, 1, None)


class PhoneBenchmark(unittest.TestCase):
    def test_lan_refresh_and_stock_isolation(self):
        import http.client
        import ipaddress
        import re
        import threading
        from . import benchmark_lan as lan

        raw = b"<head></head>\nconst engine = new Engine(GODOT_CONFIG);"
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / "index.html").write_bytes(raw)
            (root / "index.wasm").write_bytes(b"raw")
            (root / "index.wasm.gz").write_bytes(b"compressed")
            (root / "override.cfg").write_bytes(b"must not be served")
            route = "/test/"
            handler = lan.phone_handler(root, ipaddress.ip_network("127.0.0.0/8"), route)
            with lan.ThreadingHTTPServer(("127.0.0.1", 0), handler) as server:
                threading.Thread(target=server.serve_forever, args=(.01,), daemon=True).start()
                try:
                    def read(path, status=200, **headers):
                        request = http.client.HTTPConnection(*server.server_address, timeout=3)
                        try:
                            request.request("GET", path, headers=headers)
                            response = request.getresponse()
                            self.assertEqual(response.status, status)
                            if status == 200:
                                self.assertIn("no-store", response.getheader("Cache-Control"))
                            return response.read()
                        finally:
                            request.close()

                    a, b = read(route), read(route + "index.html?language=en")
                    self.assertNotEqual(re.search(rb"const salt = (.*?);", a)[1],
                                        re.search(rb"const salt = (.*?);", b)[1])
                    for page in [a, b]:
                        self.assertIn(b"persistentPaths = []", page)
                        self.assertNotIn(b"COLD_OPERAND", page)
                        self.assertNotIn(b"--bench-", page)
                        self.assertIn(b"field-cold-report", page)
                    self.assertEqual(read(route + "?stock=1"), raw)
                    self.assertEqual(read(route + "index.wasm"), b"raw")
                    self.assertEqual(read(route + "index.wasm", **{"Accept-Encoding": "gzip, br"}), b"compressed")
                    self.assertEqual(read(route + "index.wasm", **{"Accept-Encoding": "gzip;q=0"}), b"raw")
                    for bad in ("/", "/index.html", route + "../index.html", route + "override.cfg"):
                        read(bad, 404)
                    read(route, 404, Host="attacker.invalid")
                finally:
                    server.shutdown()
            self.assertEqual((root / "index.html").read_bytes(), raw)

    def test_lan_only(self):
        from . import benchmark_lan as lan
        self.assertEqual(str(lan.private_interface("192.168.0.2/255.255.255.0")), "192.168.0.2/24")
        for bad in ("0.0.0.0/0", "8.8.8.8/24", "192.168.0.4/8", "10.0.0.1", "10.0.0.255/24"):
            with self.assertRaises(ValueError):
                lan.private_interface(bad)
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            archive = root / "bad.zip"
            with zipfile.ZipFile(archive, "w") as f:
                f.writestr("../index.pck", b"bad")
            with self.assertRaises(ValueError):
                lan.unpack(archive, root)
            self.assertEqual(list(root.iterdir()), [archive])

    def test_batch_operands(self):
        import itertools
        values = list(itertools.islice(bench.cold_operands(), 4096))
        self.assertEqual(len({f"{x:.9f}" for x in values}), len(values))
        self.assertTrue(all(.01 < x < 1 and (x * 8388608).is_integer() for x in values))
