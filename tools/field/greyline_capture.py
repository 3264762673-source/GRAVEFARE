"""Capture and verify one or more Grey Line clips, with an empty profile per take.

Run serially on a real display. Use --discard-verified-avi to save disk space.
A failed check leaves its inputs intact. Re-run greyline_reel.py to encode again.
"""

from __future__ import annotations

import argparse
import datetime
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys

if __package__:
    from .greyline_book import SOURCES, digest
    from .greyline_reel import EDITION, NAMES
else:
    from greyline_book import SOURCES, digest
    from greyline_reel import EDITION, NAMES

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]


def invoke(command, directory, log, marker, env):
    print(datetime.datetime.now(datetime.timezone.utc), directory.name, log, flush=True)
    path = directory / log
    with path.open("xb") as stream:
        proc = subprocess.run(
            command,
            cwd=ROOT,
            env=env,
            stdout=stream,
            stderr=subprocess.STDOUT,
            timeout=900,
        )
    text = path.read_text(errors="replace")
    found = re.search(marker, text, re.MULTILINE)
    if proc.returncode or not found or "ERROR:" in text or "leaked at exit" in text:
        print(text[-1200:], file=sys.stderr)
        raise RuntimeError(f"See {path}")
    print(found[0], flush=True)


def stage(kind, args, job):
    game = job / "play"
    home = job / "home"
    home.mkdir(parents=True, exist_ok=False)
    game.mkdir()
    study = kind == "cast"
    fps = 30 if study else 60
    script = "field_cast" if study else "field_closeup_check"
    code = "FIELD_CAST" if study else "FIELD_CLOSEUP"
    cmd = [
        str(args.engine),
        "--path",
        str(ROOT),
        "--resolution",
        "1280x720",
        "--audio-driver",
        "Dummy",
        "--write-movie",
        str(game / "run.avi"),
        "--fixed-fps",
        str(fps),
        "--quit-after",
        "2650",
        "--script",
        f"res://tests/induction/{script}.gd",
        "--",
        "--preview-language=zh",
        "--v2-seed=54",
        "film_audio=on",
    ]
    if not study:
        cmd += ["chapter=2", "n=7", "width=1280", "height=720", "shots=on"]
    (game / "args.json").write_text(json.dumps(cmd, indent=2) + "\n")
    env = dict(os.environ, HOME=str(home), CHECK_OUT=str(game), MOTION_FPS=str(fps))
    invoke(cmd, game, "run.log", rf"^{code}_RESULT checks=[1-9][0-9]* failures=0$", env)


def capture(kind, args):
    tag = args.prefix + SOURCES[kind][0]
    job = ROOT / "tmp/answer/through" / tag
    game = job / "play"
    final = args.out / f"{EDITION}-{NAMES[kind]}.mp4"
    if job.exists() or final.exists():
        raise FileExistsError(f"Use a new prefix and output directory for {kind}")
    print(f"Recording {tag}, {shutil.disk_usage(ROOT).free >> 20} MiB free", flush=True)
    if kind in {"cast", "seven"}:
        stage(kind, args, job)
    else:
        pump = kind == "pump"
        subprocess.run(
            [
                sys.executable,
                str(HERE / "greyline_through.py"),
                str(args.engine),
                tag,
                "--movie",
                "--size",
                "1280x720",
                "--lang",
                "zh",
                "--order",
                "low_high" if pump else "high_low",
                "--pointer",
                "mouse" if pump else "touch",
                "--cuts",
                "watch",
                "--fps",
                "30",
            ],
            check=True,
            cwd=ROOT,
        )
    cmd = [
        sys.executable,
        str(HERE / "greyline_reel.py"),
        str(game),
        kind,
        "--ffmpeg",
        args.ffmpeg,
        "--out",
        str(args.out),
    ]
    invoke(cmd, game, "encode.log", r"^GREYLINE_REEL_RESULT .+$", os.environ)
    report = json.loads((game / "reel.json").read_text())
    if final.name != report["src"] or digest(final) != report["sha256"]:
        raise RuntimeError(f"Bad encoded movie for {kind}")
    if args.discard_verified_avi:
        raw = game / "run.avi"
        if raw.is_file() and not raw.is_symlink():
            raw.unlink()
    print(
        f"GREYLINE_CAPTURE_RESULT {tag} {final.stat().st_size} {report['sha256']}",
        flush=True,
    )


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("engine", type=Path)
    p.add_argument("clips", nargs="+", choices=NAMES)
    p.add_argument("--ffmpeg", default="ffmpeg")
    p.add_argument("--out", type=Path, default=ROOT / "export")
    p.add_argument("--prefix", default="")
    p.add_argument("--discard-verified-avi", action="store_true")
    args = p.parse_args()
    args.out = args.out.resolve()
    args.engine = args.engine.resolve(strict=True)
    if not re.fullmatch(r"[a-zA-Z0-9_-]*", args.prefix):
        p.error("use a simple alphanumeric prefix")
    if not (ff := shutil.which(args.ffmpeg)):
        p.error("ffmpeg not found")
    args.ffmpeg = str(Path(ff).resolve())
    for kind in args.clips:
        capture(kind, args)


if __name__ == "__main__":
    main()
