"""Measure isolated WebGL mobile entries. Test-only clients must stay under tmp/.

python3 tools/field/benchmark_web.py --shell /path/to/chrome-headless-shell
Each chapter gets its own process unless --campaign is supplied.
--refresh --chapter 1 checks a second independent load in the same browser tab.
--melee tests three quick swings per entry and records the frames and new links.
A fresh profile, new origin, no-store responses and new GLSL operand are
the default. --stock-input compares unchanged shader source with fresh site
data. Neither mode deletes user data or claims to purge a system GPU cache.
"""
from __future__ import annotations

import argparse
import functools
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
import json
import os
from pathlib import Path
import re
import secrets
import shutil
import subprocess
import sys
import tempfile
import threading
import time

if __package__:
    from .mobile_template import configure_phone
else:
    from mobile_template import configure_phone

ROOT = Path(__file__).resolve().parents[2]
FIXTURES = Path(__file__).resolve().with_name("benchmark")
TMP = ROOT / "tmp"
ERRORS = re.compile(
    r'SCRIPT ERROR|SHADER ERROR|\] "ERROR:|INVALID_OPERATION|failed to link|'
    r'shader (?:compilation failed|failed to compile)|CONTEXT_LOST_WEBGL|Uncaught |'
    r'WebGL2 - Check|WebGL: too many errors', re.I
)


def stage(project, template=None):
    """Caller provides a disposable copy of the project with the real Web preset."""
    if not project.resolve().is_relative_to(TMP.resolve()) or (project / ".git").exists():
        raise ValueError("Bench fixtures require a disposable copy under tmp/")
    ticket = (project / "tests/seven/night_ticket.gd").read_text()
    (project / "bench_ticket.gd").write_text(ticket.replace("tests/seven/night_ticket.gd", "bench_ticket.gd"))
    shutil.copyfile(FIXTURES / "entry.gd.in", project / "bench_entry.gd")
    config = project / "project.godot"
    text = config.read_text()
    if text.count("[autoload]") != 1 or "bench_entry.gd" in text:
        raise ValueError("Missing or duplicated autoload section")
    text, n = re.subn(r'^SquadEvents=.+$', r'\g<0>' + '\nWebBenchmark="*res://bench_entry.gd"', text, flags=re.M)
    if n != 1:
        raise ValueError("Missing scene autoload anchor")
    config.write_text(text)
    configure_phone(project, template)


def build(work, args):
    project = work / "project"
    shutil.copytree(ROOT, project, ignore=shutil.ignore_patterns(
        "tmp", ".git", ".godot", ".tools", "override.cfg", ".venv", "export", "release", "__pycache__"))
    stage(project, args.template)
    client = work / "client"
    with (work / "build.log").open("wb") as log:
        subprocess.run([sys.executable, str(project / "tools/export_web.py"), "--godot",
                        args.godot, "--out", str(client)], check=True, cwd=project,
                       stdout=log, stderr=subprocess.STDOUT)
    return client


class Handler(SimpleHTTPRequestHandler):
    def __init__(self, *args, root, index, files, **kwargs):
        self.index, self.files = index, files
        super().__init__(*args, directory=str(root), **kwargs)

    def log_message(self, *args):
        pass

    def end_headers(self):
        self.send_header("Cache-Control", "private, no-store, max-age=0")
        self.send_header("Cross-Origin-Resource-Policy", "same-origin")
        super().end_headers()

    def do_HEAD(self):
        self.send_error(405)

    def do_GET(self):
        if self.path not in self.files or self.headers.get("Host") != "127.0.0.1:" + str(self.server.server_port):
            self.send_error(404)
        elif self.path == "/index.html":
            index = next(self.index, None)
            if index is None:
                self.send_error(404)
                return
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Content-Length", str(len(index)))
            self.end_headers()
            self.wfile.write(index)
        else:
            super().do_GET()


def cold_operands():
    """One exactly representable input per launch, never per draw or chapter reload."""
    # A random start and a stride coprime to 8,000,000 visit each value once.
    current = secrets.randbelow(8_000_000)
    while True:
        yield (current + 100_000) / 8_388_608
        current = (current + 1_038_481) % 8_000_000


def diagnostic_html(html, salt, before_engine="", badge=""):
    """Only instrument an in-memory copy. The original shell stays playable."""
    probe = (FIXTURES / "cold.js.in").read_text().replace("COLD_OPERAND", json.dumps(salt))
    marker = "const engine = new Engine(GODOT_CONFIG);"
    if html.count(marker) != 1 or html.count("<head>") != 1:
        raise ValueError("Unexpected Web shell")
    html = html.replace(marker, before_engine + marker)
    return html.replace("<head>", "<head><script>" + probe + "\n" + badge + "</script>", 1).encode()


def phone_page(html, operand):
    # Do not mount IDBFS. A reload gets an empty user:// without touching the stock save.
    badge = (FIXTURES / "badge.js.in").read_text().replace("COLD_OPERAND", str(operand))
    return diagnostic_html(html, operand, "GODOT_CONFIG.persistentPaths = [];\n", badge)


def page(root, args, salt):
    html = (root / "index.html").read_text()
    flags = ["--field-touch"]
    if args.chapter:
        flags.append("--bench-chapter=" + str(args.chapter))
    if args.low:
        flags.append("--bench-low")
    if getattr(args, "melee", False):
        flags.append("--bench-melee")
    if args.film:
        flags.append("--bench-film")
    if getattr(args, "menu_seconds", 0):
        flags.append("--bench-menu=" + str(round(1000 * args.menu_seconds)))
    args_js = "GODOT_CONFIG.args.push(..." + json.dumps(flags) + ");\n"
    if getattr(args, "refresh", False):
        js = (FIXTURES / "refresh.js.in").read_text()
        html = html.replace("</head>", "<script>" + js + "</script></head>", 1)
        html = html.replace("const engine = new Engine", args_js + "const engine = new Engine", 1)
        return phone_page(html, salt)
    return diagnostic_html(html, salt, args_js)


def run(root, logfile, args, salt, repeat=None):
    files = {"/" + f.name for f in root.glob("index.*") if f.is_file() and not f.is_symlink()}
    if not {"/index.html", "/index.pck", "/index.wasm", "/index.js"} <= files:
        raise ValueError("Incomplete Web build")
    pages = [page(root, args, salt)]
    if repeat is not None:
        pages.append(page(root, args, repeat))
    # A reload must request a second HTML response with a distinct operand.
    handler = functools.partial(Handler, root=root, files=files, index=iter(pages))
    with tempfile.TemporaryDirectory(prefix="greyline-web-") as profile, \
            ThreadingHTTPServer(("127.0.0.1", 0), handler) as server:
        threading.Thread(target=server.serve_forever, daemon=True).start()
        cmd = [str(args.shell.resolve()), "--headless", "--enable-gpu", "--enable-webgl",
               # Exercise the Web Audio mixer without playing to the device.
               "--mute-audio", "--autoplay-policy=no-user-gesture-required",
               "--disable-gpu-vsync", "--user-data-dir=" + profile,
               "--no-first-run", "--disable-extensions", "--disable-background-networking",
               "--disable-sync", "--disable-component-update", "--no-default-browser-check",
               "--disable-default-apps", "--window-size=960,432",
               "--host-resolver-rules=MAP * ~NOTFOUND,EXCLUDE 127.0.0.1"]
        if repeat is None:
            cmd += ["--disable-gpu-shader-disk-cache", "--disk-cache-dir=" + profile + "/empty"]
        complete = '"BENCH_RESULT ' if repeat is None else '"REFRESH_DONE"'
        if sys.platform == "darwin":
            cmd += ["--use-gl=angle", "--use-angle=metal"]
        cmd.append("http://127.0.0.1:%d/index.html" % server.server_port)
        with logfile.open("xb") as sink:
            process = subprocess.Popen(cmd, stdout=sink, stderr=sink)
            try:
                start, wall = time.monotonic(), time.time()
                deadline = start + 900
                with logfile.open(errors="replace") as reader:
                    while process.poll() is None and time.monotonic() < deadline:
                        if abs(time.time() - wall - (time.monotonic() - start)) > 2:
                            raise RuntimeError(f"Sleep or clock jump. Discard timing in {logfile}")
                        line = reader.readline()
                        if not line:
                            time.sleep(.1)
                        elif complete in line or '"BENCH_RESULT failed' in line or ERRORS.search(line):
                            break
                    else:
                        raise RuntimeError(f"Headless shell exited or timed out. See {logfile}")
            finally:
                if process.poll() is None:
                    process.terminate()
                try:
                    process.wait(timeout=10)
                except subprocess.TimeoutExpired:
                    process.kill()
                    process.wait()
                server.shutdown()
    if repeat is not None:
        return verify_refresh(logfile, root, args.chapter, (salt, repeat))
    return verify(logfile, args.film, args.chapter, salt)


def verify_refresh(logfile, root, chapter, operands):
    text = logfile.read_text(errors="replace")
    parts = re.split(r'(?="BENCH_CACHE \{)', text)
    if (len(parts) != 3 or len(set(operands)) != 2 or '"REFRESH_DONE"' not in text
            or ERRORS.search(text)):
        raise RuntimeError(f"Incomplete same-tab reload. See {logfile}")
    launches, samples = [], []
    for i, (part, operand) in enumerate(zip(parts[1:], operands)):
        launches.append(_verify_launch(part, logfile, False, chapter, operand))
        rows = _records(part, "REFRESH_SAMPLE")
        if len(rows) != 1:
            raise RuntimeError(f"Missing refresh sample. See {logfile}")
        row = rows[0]
        if (row["visit"] != i or row["databases"] or row["mounts"]
                or not row.get("badge", "").startswith(f"COLD #{round(operand * 8388608):X} ")):
            raise RuntimeError(f"Unexpected persistent data or diagnostic ID. See {logfile}")
        if sorted(f[0] for f in row["files"]) != ["index.js", "index.pck", "index.wasm"]:
            raise RuntimeError(f"Missing transfer evidence. See {logfile}")
        for name, transferred, size in row["files"]:
            if transferred < size or not size or size != (root / name).stat().st_size:
                raise RuntimeError(f"Expected an uncached, uncompressed transfer of {name}. See {logfile}")
        samples.append(row)
    return {"profile": "new-then-reused", "mode": "same-tab", "gpu_disk_cache": "browser-default",
            "http": "no-store", "compiler_operand": list(operands), "reloads": samples,
            "audio_blocked": any(x["audio_blocked"] for x in launches),
            **{key: launches[0][key] + launches[1][key] for key in ("entries", "play", "programs")}}


def verify(logfile, film, chapter, salt):
    return _verify_launch(logfile.read_text(errors="replace"), logfile, film, chapter, salt)


def _records(text, event):
    return [json.loads(row) for row in re.findall(r'"' + event + r' (\{.*?\})", source:', text)]


def _verify_launch(text, logfile, film, chapter, salt):
    if ERRORS.search(text) or '"BENCH_RESULT ok"' not in text:
        raise RuntimeError(f"Missing pass marker or renderer error. See {logfile}")
    entries = _records(text, "BENCH_ENTRY")
    play = _records(text, "BENCH_PLAY")
    programs = _records(text, "BENCH_PROGRAMS")
    chapters = [chapter] if chapter else ([1] if film else [1, 2, 3, 4, 5, 1])
    for group in (entries, play):
        if [r["chapter"] for r in group] != chapters:
            raise RuntimeError(f"Incomplete chapter sequence. See {logfile}")
    if _records(text, "BENCH_CACHE") != [{"salt": salt}] or not programs or not programs[-1]["links"]:
        raise RuntimeError(f"Missing cache evidence. See {logfile}")
    last = programs[-1]
    if last["at"] != "BENCH_RESULT":
        raise RuntimeError(f"Missing final program counters. See {logfile}")
    if last["skipped"] or (salt is not None and not (last["vertex"] and last["fragment"])):
        raise RuntimeError(f"Incomplete GLSL coverage. See {logfile}")
    # Older comparison builds may not emit FIELD_LOAD. A missing marker
    # must not be mistaken for a successful zero-late-link measurement.
    reveal = [p["links"] for p in programs if p["at"] == "FIELD_LOAD"]
    played = [p["links"] for p in programs if p["at"] == "BENCH_PLAY"]
    control = [p["links"] for p in programs if p["at"] == "BENCH_ENTRY"]
    if len(reveal) == len(played) == len(entries):
        for row, start, end in zip(entries, reveal, played):
            row["links_after_reveal"] = end - start
    # A film can deliberately compile work for later chapters. Keep it
    # separate from new program links once the player has control.
    if len(control) == len(played) == len(entries):
        for row, begin, end in zip(entries, control, played):
            row["links_after_control"] = end - begin
            if "links_after_reveal" in row:
                row["links_before_control"] = row["links_after_reveal"] - row["links_after_control"]
    swings = _records(text, "BENCH_SWING")
    if swings:
        expected = [(ch, i + 1) for ch in chapters for i in range(3)]
        measured = [(row["chapter"], row["swing"]) for row in swings]
        counts = [p["links"] for p in programs if p["at"] in ("BENCH_PLAY", "BENCH_SWING")]
        if expected != measured or len(counts) != 4 * len(chapters):
            raise RuntimeError(f"Incomplete melee sequence. See {logfile}")
        for i, row in enumerate(swings):
            start = i + i // 3
            row["new_links"] = counts[start + 1] - counts[start]
    return {"profile": "new", "swings": swings, "http": "no-store", "gpu_disk_cache": False,
            "audio_blocked": "The AudioContext was not allowed to start" in text,
            "compiler_operand": salt, "mode": "stock" if salt is None else "cold-proxy",
            "entries": entries, "play": play, "programs": programs,
            "background": _records(text, "FIELD_COMPILE"), "menu": _records(text, "BENCH_IDLE"),
            "fallback": "Using covered shader draws:" in text}


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--shell", type=Path, required=True, help="Dedicated chrome-headless-shell executable")
    cli.add_argument("--godot", default=os.environ.get("GODOT_BIN", "godot"))
    cli.add_argument("--template", type=Path, help="Optional Godot 4.8 Web single-thread template")
    cli.add_argument("--client", type=Path, help="Re-use an existing test build under tmp/, still with a fresh profile")
    cli.add_argument("--stock-input", action="store_true", help="Keep GLSL unchanged. OS cache can survive.")
    cli.add_argument("--refresh", action="store_true", help="Reload each cold chapter in the same tab and check transfers")
    cli.add_argument("--menu-seconds", type=float, default=0, help="Observe a visible menu for up to 120 seconds before entry")
    cli.add_argument("--melee", action="store_true", help="Trace three quick swings after control returns")
    cli.add_argument("--runs", type=int, default=1)
    mode = cli.add_mutually_exclusive_group()
    mode.add_argument("--chapter", type=int, choices=range(1, 6), help="One isolated chapter")
    mode.add_argument("--campaign", action="store_true", help="One process for chapters 1-5 and warm re-entry to 1")
    mode.add_argument("--film", action="store_true", help="Watch the entire prologue instead of skipping")
    cli.add_argument("--low", action="store_true")
    args = cli.parse_args()
    if args.refresh and (args.stock_input or args.campaign or args.film or args.melee):
        cli.error("--refresh exercises independent chapter entries with the phone diagnostic shell")
    if not 0 <= args.menu_seconds <= 120:
        cli.error("Use a menu observation between 0 and 120 seconds")
    if not args.shell.is_file() or args.runs < 1:
        cli.error("Provide a shell executable and at least one run")
    if args.client and (args.template or not args.client.resolve().is_relative_to(TMP.resolve())):
        cli.error("Re-use a local benchmark client under tmp/ without a template override")
    TMP.mkdir(exist_ok=True)
    work = Path(tempfile.mkdtemp(prefix="field-bench-", dir=TMP))
    print(work, flush=True)
    client = args.client.resolve() if args.client else build(work, args)
    sequence = [args.chapter] if args.chapter or args.campaign or args.film else [1, 2, 3, 4, 5]
    inputs = cold_operands()
    for i, chapter in enumerate(sequence * args.runs):
        args.chapter = chapter
        salt = None if args.stock_input else next(inputs)
        result = run(client, work / f"run-{i}.log", args, salt, next(inputs) if args.refresh else None)
        if args.melee and not result.get("swings"):
            raise RuntimeError("Missing melee evidence. Rebuild the test client with the current entry fixture.")
        result.update({"quality": "low" if args.low else "medium", "film": args.film})
        (work / f"run-{i}.json").write_text(json.dumps(result, indent=2) + "\n")
        print(result["mode"], chapter or ("film" if args.film else "campaign"), "uncover_ms", [r["uncover_ms"] for r in result["entries"]], flush=True)


if __name__ == "__main__":
    main()
