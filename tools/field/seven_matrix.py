"""Replay both field chapters, retry and restart once per input and encounter case."""
from __future__ import annotations

import argparse
from collections import Counter
import json
from pathlib import Path
import re
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[2]
RATES = (30, 60, 45, 24, 60, 30, 90, 45)
SIZES = ("844x390", "720x360", "1280x720", "932x430")


def plan(index: int) -> dict:
    return dict(
        profile="legacy" if (index >> 1) % 2 else "fresh",
        order="low_high" if index % 2 else "high_low",
        lang="zh" if (index >> 2) % 2 else "en",
        cuts="skip" if index % 4 in (0, 3) else "watch",
        pointer="mouse" if index % 8 in (3, 6) else "touch",
        size=SIZES[index % 4], fps=RATES[index % 8], encounters=54 + index // 4,
        seed=5442 + index, station_seed=7119 + index // 2,
    )


def review(tag: str, index: int) -> dict:
    folder = ROOT / "tmp/answer/through" / (tag + str(index))
    data = json.loads((folder / "summary.json").read_text())
    expected = dict(plan(index), tag=tag+str(index), replay=True, no_shots=True, headless=True)
    for key, value in expected.items():
        if data["options"].get(key) != value:
            raise ValueError(f"{folder.name} unexpected {key}")
    if (not data["ok"] or not data["diagnostic_only"] or data["phase"] != "done"
            or data["checks"] < 140 or len(data["stats"]) != 2
            or any(s["seed"] != expected["encounters"] for s in data["stats"])):
        raise ValueError(f"{folder.name} incomplete route")
    stages = ["play", "restart"]
    if expected["profile"] == "legacy":
        stages.insert(0, "seed")
    total = 0
    for stage in stages:
        run = folder / stage
        log = (run / "run.log").read_text(errors="replace")
        marker = re.findall(r"^FIELD_THROUGH_RESULT checks=(\d+) failures=0$", log, re.M)
        if len(marker) != 1 or re.search(r"ERROR:|CHECK FAILED:|leaked at exit", log):
            raise ValueError(f"{folder.name} {stage} diagnostics")
        result = json.loads((run / "result.json").read_text())
        if (not result["ok"] or result["data"]["passes"] != int(marker[0])
                or result["data"]["failures"]):
            raise ValueError(f"{folder.name} {stage} data mismatch")
        total += int(marker[0])
    if total != data["checks"]:
        raise ValueError(f"{folder.name} check count mismatch")
    return dict(expected, checks=total, revisions=[data["base"], data["after"]],
                voices=len(data["voices"]), deaths=len(data["deaths"]),
                seconds=data["elapsed_s"])


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("engine", type=Path)
    parser.add_argument("tag")
    parser.add_argument("--start", type=int, default=0)
    parser.add_argument("--count", type=int, default=60)
    args = parser.parse_args()
    if args.start < 0 or args.count < 1 or not re.fullmatch(r"[\w-]+", args.tag, re.ASCII):
        parser.error("use a new simple name and a valid range of cases")
    output = ROOT / "tmp/answer/through" / (args.tag + "-review")
    output.mkdir(parents=True)
    passed = []
    failed = []
    for i in range(args.start, args.start + args.count):
        command = [
            sys.executable, str(ROOT / "tools/field/greyline_through.py"),
            str(args.engine.resolve(strict=True)), args.tag + str(i),
            "--headless", "--replay", "--no-shots",
        ]
        for key, value in plan(i).items():
            command += ["--" + key.replace("_", "-"), str(value)]
        try:
            subprocess.run(command, cwd=ROOT, check=True)
            passed.append(review(args.tag, i))
        except (ValueError, KeyError, OSError, subprocess.SubprocessError) as err:
            failed.append(dict(index=i, reason=str(err)))
    metadata = {field: Counter(row[field] for row in passed)
                for field in ("lang", "encounters", "profile", "fps", "cuts", "pointer")}
    checks = sum(row["checks"] for row in passed)
    (output / "results.json").write_text(json.dumps(
        dict(routes=passed, counts=metadata, checks=checks, failures=failed),
        indent=2) + "\n")
    print(f"SPANWATCH_MATRIX_RESULT routes={len(passed)} checks={checks} failures={len(failed)}")
    if failed:
        raise SystemExit(1)


if __name__ == "__main__":
    main()
