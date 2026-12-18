"""Run the campaign writeback check with a disposable profile and a new process."""

import argparse
import hashlib
import json
import math
import os
import re
import subprocess
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
EVIDENCE = ROOT / "tmp/answer/ledger"
SCRIPT = Path(__file__).with_suffix(".gd")
MARKER = re.compile(r"^FIELD_LEGACY_WIN_RESULT checks=([1-9][0-9]*) failures=0$", re.M)
ERROR = re.compile(r"ERROR:|CHECK FAILED:|leaked at exit|could not save settings", re.I)


def digest(file: Path) -> str:
    return hashlib.sha256(file.read_bytes()).hexdigest()


def write(path: Path, value: object) -> None:
    path.write_text(json.dumps(value, ensure_ascii=False, default=str, indent=2) + "\n")


def head() -> str:
    return subprocess.check_output(
        ["git", "rev-parse", "HEAD"], cwd=ROOT, text=True
    ).strip()


def run(opts: argparse.Namespace, case: Path, phase: str) -> dict:
    out = case / phase
    out.mkdir()
    log = out / "run.log"
    args = [
        str(opts.engine),
        "--path",
        str(ROOT),
        "--resolution",
        "844x390",
        "--position",
        "448,188",
        "--audio-driver",
        "Dummy",
        "--fixed-fps",
        str(opts.fps),
        "--quit-after",
        str(600 * opts.fps),
        "--script",
        "res://" + SCRIPT.relative_to(ROOT).as_posix(),
        "--",
        "--language=" + opts.lang,
        "--v2-seed=54",
        "phase=" + phase,
        "order=" + opts.order,
        "route=" + opts.route,
        "station_seed=5401",
        "shots=off",
        "film_audio=on",
    ]
    write(out / "args.json", args)
    with log.open("wb") as stream:
        result = subprocess.run(
            args,
            cwd=ROOT,
            env=dict(os.environ, HOME=str(case / "home"), CHECK_OUT=str(out)),
            stdout=stream,
            stderr=subprocess.STDOUT,
            timeout=600 if phase == "play" else 120,
        )
    text = log.read_text(errors="replace")
    markers = MARKER.findall(text)
    if len(markers) != 1 or result.returncode or ERROR.search(text):
        raise RuntimeError(f"Invalid log or exit for {phase}, inspect {log}")
    record = json.loads((out / "result.json").read_bytes())
    data = record["data"]
    if not record["ok"] or data["failures"] or data["passes"] != int(markers[0]):
        raise RuntimeError(f"Result and marker disagree for {phase}")
    pictures = (
        ["campaign_before", "original_play", "campaign_report"]
        if phase == "play"
        else ["campaign_after"]
    )
    for picture in pictures:
        if (out / f"{picture}.png").stat().st_size < 1024:
            raise RuntimeError(f"Missing capture for {picture}")
    return data


def compare(opts: argparse.Namespace, play: dict, restart: dict) -> None:
    if play["phase"] != "play" or restart["phase"] != "restart":
        raise ValueError("Expected a live run and a separate restart")
    expected = ["field_foundry", "d54_foundry"]
    if opts.route == "both":
        expected.insert(0, "field_belfry")
    if play["levels"] != expected or restart["levels"]:
        raise ValueError("Unexpected level sequence")
    states = play["profiles"]
    required = {"before_campaign", "campaign_entry", "launch", "campaign_win"}
    if opts.route == "both":
        required.update(("transfer", "menu", "report1", "report2"))
    if not required.issubset(states):
        raise ValueError("Incomplete profile observations")
    for label, snapshot in states.items():
        if label != "campaign_win" and snapshot != states["launch"]:
            raise ValueError(f"Unintended campaign change at {label}")
    earned = states["campaign_win"]
    reopened = restart["profiles"]["launch"]
    for key, value in states["launch"].items():
        if key not in {"best", "tier", "unlocked", "sha256"} and earned[key] != value:
            raise ValueError(f"Unexpected setting change for {key}")
    report = play["campaign_result"]
    stats = report["stats"]
    if stats["valve_order"] != opts.order.replace("_", ",") or stats["seed"] != 54:
        raise ValueError("Original campaign changed route or seed")
    for snapshot in (earned, reopened):
        if not math.isclose(
            snapshot["best"]["d54_foundry"], stats["time"], abs_tol=0.0001
        ):
            raise ValueError("Campaign best time differs from completed time")
    # ConfigFile may round the best time. Verify all other values exactly,
    # including the on-disk SHA-256 observed on both sides of the restart.
    for key, value in earned.items():
        if key != "best" and reopened[key] != value:
            raise ValueError(f"Profile changed on restart for {key}")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("engine", type=Path)
    parser.add_argument("tag")
    parser.add_argument("--route", choices=["both", "visit"], default="both")
    parser.add_argument("--lang", choices=["en", "zh"], default="zh")
    parser.add_argument("--order", choices=["high_low", "low_high"], default="high_low")
    parser.add_argument("--fps", type=int, choices=[24, 30, 60], default=30)
    opts = parser.parse_args()
    opts.engine = opts.engine.resolve(strict=True)
    if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9_-]{0,54}", opts.tag):
        parser.error("Choose a plain tag")
    case = EVIDENCE / opts.tag
    if case.exists() or EVIDENCE.resolve() != EVIDENCE:
        parser.error("Use a fresh tag and a local evidence directory")
    case.mkdir(parents=True)
    (case / "home").mkdir()
    summary = dict(options=vars(opts), base=head(), script=digest(SCRIPT))
    write(case / "summary.json", summary)
    start = time.monotonic()
    play = run(opts, case, "play")
    restart = run(opts, case, "restart")
    compare(opts, play, restart)
    checks = play["passes"] + restart["passes"]
    summary.update(
        after=head(),
        checks=checks,
        elapsed_s=round(time.monotonic() - start, 2),
        campaign=play["campaign_result"],
        levels=play["levels"],
        before=play["profiles"]["launch"],
        earned=play["profiles"]["campaign_win"],
        restart=restart["profiles"]["launch"],
        logs={p: digest(case / p / "run.log") for p in ("play", "restart")},
        ok=True,
    )
    write(case / "summary.json", summary)
    print(f"GREYLINE_LEGACY_RESULT tag={opts.tag} checks={checks} failures=0")


if __name__ == "__main__":
    main()
