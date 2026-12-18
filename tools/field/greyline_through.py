"""Run both Grey Line chapters in one client, then verify isolation on restart."""

from __future__ import annotations

import argparse
import json
import os
from pathlib import Path
import re
import subprocess
import sys
from time import monotonic

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "tmp/answer/through"
SCRIPT = "res://tests/induction/field_through.gd"


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("engine", type=Path)
    parser.add_argument("tag")
    parser.add_argument("--profile", choices=["fresh", "legacy"], default="fresh")
    parser.add_argument("--order", choices=["high_low", "low_high"])
    parser.add_argument("--cuts", choices=["watch", "skip"])
    parser.add_argument("--lang", choices=["zh", "en"])
    parser.add_argument("--pointer", choices=["touch", "mouse"], default="touch")
    parser.add_argument("--size", default="844x390")
    parser.add_argument("--fps", type=int, default=30)
    parser.add_argument("--seed", type=int, default=5402)
    parser.add_argument("--station-seed", type=int, default=5401)
    parser.add_argument("--encounters", type=int, default=54)
    parser.add_argument("--replay", action="store_true", help="Retry second chapter before returning")
    parser.add_argument("--no-shots", action="store_true")
    group = parser.add_mutually_exclusive_group()
    group.add_argument("--movie", action="store_true", help="Use Godot Movie Maker and write run.avi")
    group.add_argument("--fixed", action="store_true", help="Fixed game clock for a render regression")
    group.add_argument("--headless", action="store_true", help="Logic diagnostic only, no rendering")
    args = parser.parse_args()
    if not re.fullmatch(r"[a-zA-Z0-9_-]+", args.tag):
        parser.error("tag must be a unique single directory name")
    args.engine = args.engine.resolve(strict=True)
    if not re.fullmatch(r"[1-9]\d+x[1-9]\d+", args.size) or not 20 <= args.fps <= 120:
        parser.error("use widthxheight and 20 to 120 fps")
    old = args.profile == "legacy"
    args.lang = args.lang or ("en" if old else "zh")
    args.order = args.order or ("low_high" if old else "high_low")
    args.cuts = args.cuts or ("skip" if old else "watch")
    return args


def run(args: argparse.Namespace, directory: Path, phase: str) -> tuple[dict, int]:
    out = directory / phase
    out.mkdir()
    log = out / "run.log"
    home = directory / "home"
    env = dict(os.environ, HOME=str(home), CHECK_OUT=str(out))
    command = [str(args.engine), "--path", str(ROOT), "--audio-driver", "Dummy"]
    if args.headless or phase == "seed":
        command += ["--headless", "--fixed-fps", str(args.fps)]
    else:
        command += ["--resolution", args.size, "--position", "64,88"]
        if args.movie and phase == "play":
            command += ["--write-movie", str(out / "run.avi"), "--fixed-fps", str(args.fps)]
        elif args.fixed:
            command += ["--fixed-fps", str(args.fps)]
        else:
            command += ["--disable-vsync", "--max-fps", str(args.fps)]
    limit = 1050 if phase == "play" else 150
    command += [
        "--quit-after", str(limit * args.fps),
        "--script", SCRIPT, "--", "--language=" + args.lang, "phase=" + phase,
        "pointer=" + args.pointer, "profile=" + args.profile, "order=" + args.order, "cuts=" + args.cuts,
        "station_seed=" + str(args.station_seed), "seed=" + str(args.seed),
        "--v2-seed=" + str(args.encounters),
        "repeat=" + ("on" if args.replay else "off"),
        "shots=" + ("off" if args.no_shots else "on"),
        "film_audio=on", "film_hold=" + ("on" if args.movie else "off"),
    ]
    (out / "args.json").write_text(json.dumps(command, indent=2) + "\n")
    with log.open("wb") as stream:
        proc = subprocess.run(
            command, env=env, cwd=ROOT, stdout=stream, stderr=subprocess.STDOUT,
            timeout=limit * (3 if args.movie else 1),
        )
    messages = log.read_text(errors="replace")
    marker = re.search(r"^FIELD_THROUGH_RESULT checks=(\d+) failures=0$", messages, re.M)
    failed = re.findall(r"^.*(?:ERROR:|CHECK FAILED:|leaked at exit).*", messages, re.M)
    if proc.returncode or not marker or failed:
        raise RuntimeError(f"{phase} failed, see {log} {failed[:2]}")
    report = json.loads((out / "result.json").read_bytes())
    data = report["data"]
    if not report["ok"] or data["failures"] or data["passes"] != int(marker[1]):
        raise RuntimeError(f"{phase} marker disagrees with result")
    if phase != "seed" and not args.headless:
        if data["viewport"] != list(map(int, args.size.split("x"))):
            raise RuntimeError(f"{phase} unexpected viewport {data['viewport']}")
        if data["timeline"][-1]["render"] == 0:
            raise RuntimeError("no rendered frames")
    print(f"THROUGH_PHASE phase={phase} checks={marker[1]}", flush=True)
    return data, int(marker[1])


def candidate() -> str:
    return subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=ROOT, text=True).strip()


def main() -> int:
    args = parse_args()
    directory = OUT / args.tag
    directory.mkdir(parents=True, exist_ok=False)
    (directory / "home").mkdir()
    record = directory / "summary.json"
    summary = dict(options=vars(args), base=candidate(), checks=0, ok=False, phase="init")
    started = monotonic()
    try:
        if args.profile == "legacy":
            summary["phase"] = "seed"
            _, count = run(args, directory, "seed")
            summary["checks"] += count
        summary["phase"] = "play"
        live, count = run(args, directory, "play")
        summary["checks"] += count
        summary["phase"] = "restart"
        cold, count = run(args, directory, "restart")
        summary["checks"] += count
        summary["phase"] = "compare"
        initial = live["profiles"]["launch"]
        profiles = [*live["profiles"].values(), cold["profiles"]["launch"]]
        if not all(current == initial for current in profiles):
            raise RuntimeError("legacy state or preferences changed after restart")
        if live["levels"][:2] != ["field_belfry", "field_foundry"]:
            raise RuntimeError("wrong chapter start events")
        stats = [live["station"]["stats"], live["stats"]]
        if any(s["seed"] != args.encounters for s in stats):
            raise RuntimeError("unexpected encounter seed")
        if args.cuts == "watch":
            branch = "vent down" if args.order == "high_low" else "steel above"
            expected = (
                "call flood promise route asking rising winch arrival passenger window "
                "listen escape rear count correction terminus dark heat two asks "
                f"{branch} cool stairs welcome returning late here ticket home"
            ).split()
            if live["voices"] != expected:
                raise RuntimeError(f"wrong branch or missing dialogue {live['voices']}")
        if args.movie and not (directory / "play/run.avi").is_file():
            raise RuntimeError("movie missing")
        summary.update(
            ok=True, phase="done", profiles_compared=len(profiles), settings=initial,
            stats=stats, itinerary=live["station"]["orders"] + live["orders"],
            levels=live["levels"], voices=live["voices"], deaths=live["deaths"],
            diagnostic_only=args.headless,
        )
    except (RuntimeError, OSError, ValueError, KeyError, subprocess.TimeoutExpired) as error:
        summary["error"] = str(error)
        print(str(error), file=sys.stderr)
    finally:
        summary.update(after=candidate(), elapsed_s=round(monotonic() - started, 2))
        record.write_text(json.dumps(summary, ensure_ascii=False, default=str, indent=2) + "\n")
    print(
        f"GREYLINE_THROUGH_RESULT tag={args.tag} checks={summary['checks']} "
        f"mode={'headless' if args.headless else 'rendered'} failures={int(not summary['ok'])}"
    )
    return 0 if summary["ok"] else 1


if __name__ == "__main__":
    sys.exit(main())
