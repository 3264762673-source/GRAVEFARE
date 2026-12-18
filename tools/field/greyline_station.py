"""Run the station repeatedly in one native process, then audit its journal.

The pilot cycles graphics presets and three policies for skipping story beats.
Choose multiples of nine to cover the full matrix, in a clean HOME per process.
"""

from __future__ import annotations

import argparse
from datetime import datetime, timezone
import json
import os
from pathlib import Path
import re
import subprocess

if __package__:
    from .endurance_report import inspect, read_rows
else:
    from endurance_report import inspect, read_rows

ROOT = Path(__file__).resolve().parents[2]


def revision():
    return subprocess.check_output(
        ["git", "rev-parse", "--short", "HEAD"], cwd=ROOT, text=True
    ).strip()


def stamp():
    return datetime.now(timezone.utc).isoformat()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("engine", type=Path)
    parser.add_argument("tag")
    parser.add_argument("--attempts", default=9, type=int)
    parser.add_argument("--seed", default=7311, type=int)
    parser.add_argument("--encounters", default=54, type=int)
    parser.add_argument("--size", default="844x390")
    parser.add_argument("--language", default="zh", choices=("zh", "en"))
    parser.add_argument("--fps", default=30, type=int)
    args = parser.parse_args()
    if not re.fullmatch(r"[a-zA-Z0-9_-]+", args.tag):
        parser.error("use an unused single directory name")
    if not re.fullmatch(r"[1-9]\d+x[1-9]\d+", args.size):
        parser.error("specify widthxheight")
    if not 1 <= args.attempts <= 600 or not 20 <= args.fps <= 120:
        parser.error("expected 1..600 runs and a 20..120 fps display cap")
    logbook = ROOT / "tmp/oath/endurance" / args.tag
    dest = ROOT / "tmp/answer" / args.tag
    if logbook.exists() or dest.exists():
        parser.error("refusing to overwrite an existing test")
    home = dest / "home"
    home.mkdir(parents=True)
    command = [
        str(args.engine.resolve(strict=True)),
        "--path",
        str(ROOT),
        "--resolution",
        args.size,
        "--position",
        "76,102",
        "--disable-vsync",
        "--max-fps",
        str(args.fps),
        "--audio-driver",
        "Dummy",
        "--script",
        "res://tests/induction/field_endurance.gd",
        "--",
        "--language=" + args.language,
        "tag=" + args.tag,
        f"attempts={args.attempts}",
        f"seed={args.seed}",
        f"--v2-seed={args.encounters}",
    ]
    summary = dest / "run.json"
    report = dict(start=stamp(), base=revision(), args=command, ok=False)
    summary.write_text(json.dumps(report))
    log = dest / "run.log"
    with log.open("wb") as f:
        try:
            status = subprocess.run(
                command,
                cwd=ROOT,
                env=dict(os.environ, HOME=str(home), CHECK_OUT=str(dest)),
                stdout=f,
                stderr=subprocess.STDOUT,
                timeout=350 * args.attempts + 160,
            ).returncode
        except subprocess.TimeoutExpired:
            status = 124
    output = log.read_text(errors="replace")
    errors = re.findall(r"ERROR:|CHECK FAILED:|[Oo]bjects? leaked", output)
    marker = re.search(
        r"^FIELD_ENDURANCE_RESULT checks=(\d+) failures=0$", output, re.M
    )
    checks = int(marker[1]) if marker else 0
    report.update(
        end=stamp(), after=revision(), checks=checks, errors=len(errors), result=status
    )
    ok = bool(checks) and status == 0 and not errors
    if ok:
        rows = read_rows(logbook)
        resolution = list(map(int, args.size.split("x")))
        report["count"] = len(rows)
        ok = len(rows) == args.attempts and all(
            r["won"]
            and r["viewport"] == resolution
            and r["aim_seed"] == args.seed + i
            and r["stats"]["seed"] == args.encounters
            for i, r in enumerate(rows)
        )
        report["audit"] = inspect(logbook)
    report["ok"] = ok
    summary.write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n")
    print(
        f"GREYLINE_STATION_RESULT tag={args.tag} attempts={report.get('count', 0)} "
        f"checks={checks} errors={len(errors)} failures={int(not ok)}"
    )
    if not ok:
        raise SystemExit(1)


if __name__ == "__main__":
    main()
