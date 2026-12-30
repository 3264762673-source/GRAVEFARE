"""Cold local mobile-PCK check. Use --direct for the menu, --entry-only for station timing."""
import argparse
import ctypes
import functools
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import threading
import time
import zipfile
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer

ROOT = Path(__file__).resolve().parents[2]


class Directory(SimpleHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_GET(self):
        start = time.monotonic()
        super().do_GET()
        self.server.transfers.append([self.path, round(1000 * (start - self.server.begin), 2),
                                      round(1000 * (time.monotonic() - start), 2)])


def rss_reader():
    # PROC_PIDTASKINFO starts with virtual size and resident size in bytes.
    if sys.platform == "darwin":
        lib = ctypes.CDLL("/usr/lib/libproc.dylib")
        buf = (ctypes.c_uint64 * 12)()
        def read(pid):
            n = lib.proc_pidinfo(pid, 4, 0, buf, ctypes.sizeof(buf))
            return int(buf[1]) if n >= 16 else None
        return read
    if sys.platform.startswith("linux"):
        def read(pid):
            try:
                return int(Path(f"/proc/{pid}/statm").read_text().split()[1]) * os.sysconf("SC_PAGE_SIZE")
            except (OSError, IndexError):
                return None
        return read
    return lambda pid: None


def run(engine, pack, out, flags, later=False, concurrency=None, chunk=262144):
    directory = pack.parent / "resource-packs"
    manifest = json.loads((directory / "manifest.json").read_text())
    station = {p["id"] for p in manifest["packs"] if p["id"].startswith("station_")}
    if not station:
        raise ValueError("No station packs")
    out.mkdir(parents=True, exist_ok=False)
    home, runtime = out / "home", out / "runtime"
    home.mkdir()
    runtime.mkdir()
    if later:
        # Exercise the optional group with a real required map PCK. Only the
        # test catalog label changes. The boot PCK and all payloads stay intact.
        if any(p["id"].startswith("later_") for p in manifest["packs"]):
            raise ValueError("Catalog already includes later")
        maps = [p for p in manifest["packs"] if p["id"].startswith("map2_")]
        if len(maps) < 2:
            raise ValueError("Need two Foundry packs for the later fixture")
        maps[-1]["id"] = "later_00"
        with zipfile.ZipFile(out / "later.zip", "w") as fixture:
            fixture.writestr("resource-packs/manifest.json", json.dumps(manifest))
    if not flags and not concurrency:
        with zipfile.ZipFile(out / "pilot.zip", "w") as helpers:
            for path in ["tests/doom/check_util.gd", "tests/d54/m1_check.gd",
                         "tests/induction/film_audio.gd", "tests/induction/field_run.gd"]:
                helpers.write(ROOT / path, path)
    env = dict(os.environ, HOME=str(home), G2_GODOT_HOME=str(home), CHECK_OUT=str(out),
               XDG_DATA_HOME=str(home / "data"), XDG_CACHE_HOME=str(home / "cache"),
               GW_DEBUG_CHECKPOINT="deny")
    script, marker = "stream_foundry.gd", "COLD_FOUNDRY_RESULT ok=true"
    if concurrency:
        env.update(STATION_CONCURRENCY=str(concurrency), STATION_CHUNK_BYTES=str(chunk))
        script, marker = "station_probe.gd", "STATION_PROBE_RESULT ok=true"
    handler = functools.partial(Directory, directory=str(directory))
    rss = rss_reader()
    samples = []
    with ThreadingHTTPServer(("127.0.0.1", 0), handler) as server:
        server.transfers = []
        threading.Thread(target=server.serve_forever, daemon=True).start()
        args = [engine, "--path", str(runtime), "--main-pack", str(pack),
                "--audio-driver", "Dummy", "--resolution", "960x540", "--position", "2400,1600",
                "--script", str(ROOT / "tests/seven" / script), "--", "--language=en",
                "android_audio_test", "android_loading_test", "--v2-seed=54",
                f"--resource-packs-url=http://127.0.0.1:{server.server_port}/", *flags]
        server.begin = time.monotonic()
        unix_ms = round(time.time() * 1000)
        with (out / "log").open("w") as log:
            with subprocess.Popen(args, env=env, cwd=runtime, stdout=log, stderr=subprocess.STDOUT) as proc:
                while proc.poll() is None:
                    elapsed = time.monotonic() - server.begin
                    samples.append([round(elapsed * 1000), rss(proc.pid)])
                    if elapsed > (180 if flags else 480):
                        proc.kill()
                        break
                    time.sleep(.01)
        server.shutdown()
    text = (out / "log").read_text(errors="replace")
    stages = [json.loads(s) for s in re.findall(r"^COLD_STAGE (.*)$", text, re.M)]
    packs = [json.loads(s) for s in re.findall(r"^COLD_PACK (.*)$", text, re.M)]
    report = dict(launch_unix_ms=unix_ms, stages=stages, packs=packs, http=server.transfers, rss=samples)
    (out / "trace.json").write_text(json.dumps(report))
    print(out, stages, "HTTP", len(server.transfers), "RSS peak", max((s or 0 for _, s in samples)))
    cold = {p["id"] for p in packs if p["ok"] and p["bytes"] > 0 and p["source"] == "network"}
    if "--menu-only" in flags and (len(server.transfers) != len(station) or cold != station):
        raise RuntimeError(f"Unexpected menu requests. Inspect {out / 'trace.json'}")
    if "--entry-only" in flags or "--direct" in flags:
        direct = "--direct" in flags
        groups = {"station", "field", "map2", "later"} if direct else {"station", "field", "map1"}
        optional = {"film2", "film3"} if direct else {"film2"}
        required = {p["id"] for p in manifest["packs"] if p["id"].split("_")[0] in groups}
        allowed = {"/" + p["file"] for p in manifest["packs"]
                   if p["id"].split("_")[0] in groups | optional}
        unexpected = {row[0] for row in server.transfers} - allowed
        if not required <= cold or unexpected:
            raise RuntimeError(f"Missing {required - cold}, unexpected requests {unexpected}. See {out / 'trace.json'}")
    if "--include-entry" in flags:
        required = station | {p["id"] for p in manifest["packs"] if p["id"].startswith(("map1_", "field_"))}
        if len(server.transfers) != len(required) or cold != required:
            raise RuntimeError(f"Unexpected first chapter requests. Inspect {out / 'trace.json'}")
    if (proc.returncode or marker not in text or not station <= cold
            or (later and ("later=true" not in text or "later_00" not in cold))
            or re.search(r"(?m)^(?:SCRIPT |SHADER )?ERROR:", text)):
        raise RuntimeError(f"Cold check failed. Inspect {out / 'log'} and trace.json")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("pack", type=Path)
    parser.add_argument("out", type=Path)
    parser.add_argument("--engine", default="godot")
    parser.add_argument("--later-fixture", action="store_true")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--direct", action="store_true")
    mode.add_argument("--entry-only", action="store_true")
    mode.add_argument("--menu-only", action="store_true")
    mode.add_argument("--station-concurrency", type=int, choices=[1, 2, 3, 4])
    parser.add_argument("--chunk-bytes", type=int, default=262144)
    parser.add_argument("--include-entry", action="store_true", help="Also time field + map1 in the SDK probe")
    opts = parser.parse_args()
    if opts.include_entry and not opts.station_concurrency:
        parser.error("--include-entry requires --station-concurrency")
    if opts.later_fixture and (opts.entry_only or opts.station_concurrency or opts.menu_only):
        parser.error("The later fixture requires a chapter 2 visit")
    flags = [flag for flag in ("--direct", "--entry-only", "--menu-only", "--include-entry")
             if getattr(opts, flag[2:].replace("-", "_"))]
    run(opts.engine, opts.pack.resolve(), opts.out.resolve(), flags, opts.later_fixture,
        opts.station_concurrency, opts.chunk_bytes)
