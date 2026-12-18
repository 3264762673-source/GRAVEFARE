"""Exercise both foundry entrances from the visible menu in isolated clients.

The only contacts used to enter are a touch press and release. The journey
is a player-intent pilot, not a test of human difficulty or device perf.
The optional time limit on a client only bounds a stuck pilot or broken build.
"""

import argparse
import itertools
import json
import os
from pathlib import Path
import re
import subprocess
import time

ROOT = Path(__file__).resolve().parents[2]
SCRIPT = "res://tests/induction/field_foundry_matrix.gd"


def sample(args, sequence, tier, route, film):
    run = args.dest / f"{sequence:03}_{tier}_{route}_{film}"
    root = run / "home"
    root.mkdir(parents=True, exist_ok=False)
    log = run / "game.log"
    locale = args.language or ("en" if sequence % 2 else "zh")
    fps = args.fps
    seed = args.seed + sequence // 2
    command = [
        str(args.engine),
        "--path",
        str(ROOT),
        "--resolution",
        args.size,
        "--position",
        "50,60",
        "--audio-driver",
        "Dummy",
        "--disable-vsync",
        "--max-fps",
        str(fps),
        "--script",
        SCRIPT,
        "--",
        f"tier={tier}",
        f"order={route}",
        f"cuts={film}",
        "guide=on",
        "shots=on" if args.images else "shots=off",
        f"seed={seed}",
        f"--v2-seed={args.encounters}",
        f"--language={locale}",
    ]
    env = dict(os.environ, HOME=str(root), CHECK_OUT=str(run))
    start = time.time()
    with log.open("wb") as f:
        try:
            r = subprocess.run(
                command,
                env=env,
                cwd=ROOT,
                stdout=f,
                stderr=subprocess.STDOUT,
                timeout=390,
            )
            code = r.returncode
        except subprocess.TimeoutExpired:
            code = 124
    data = (
        json.loads((run / "result.json").read_text())
        if (run / "result.json").is_file()
        else {}
    )
    output = log.read_text(errors="replace")
    check = re.search(r"FOUNDRY_MATRIX_RESULT checks=(\d+) failures=0\b", output)
    alerts = re.findall(r"(?:SCRIPT |SHADER )?ERROR: [^\n]+", output)
    values = data.get("data", {})
    stats = values.get("stats", {})
    expected = [20, 21 if route == "high_low" else 22, 23, 24]
    ok = (
        not alerts
        and code == 0
        and bool(check)
        and data.get("ok", False)
        and values.get("orders") == expected
        and values.get("quality") == tier
        and values.get("resolution") == str(tuple(int(d) for d in args.size.split("x")))
    )
    row = dict(
        run=run.name,
        utc=time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(start)),
        code=code,
        ok=ok,
        checks=int(check[1]) if check else 0,
        errors=len(alerts),
        language=locale,
        tier=tier,
        route=route,
        cuts=film,
        seed=seed,
        encounters=args.encounters,
        size=args.size,
        fps=fps,
        elapsed_s=round(time.time() - start, 1),
        game_s=round(stats.get("time", 0), 2),
        deaths=len(values.get("deaths", [])),
        kills=stats.get("kills"),
        damage=stats.get("damage_taken"),
        peak=stats.get("peak_alive"),
        turns=len(values.get("guidance", [])),
        timings=values.get("timings", {}),
        menu_ms=values.get("menu_to_title"),
        orders=values.get("orders"),
        zones=values.get("legs"),
    )
    return row


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("engine", type=Path)
    parser.add_argument("label")
    parser.add_argument("--seed", type=int, default=5402)
    parser.add_argument("--encounters", type=int, default=54)
    parser.add_argument("--fps", type=int, default=30)
    parser.add_argument("--size", default="844x390")
    parser.add_argument("--images", action="store_true")
    parser.add_argument(
        "--tiers",
        nargs="+",
        choices=["low", "medium", "high"],
        default=["low", "medium", "high"],
    )
    parser.add_argument("--language", choices=["zh", "en"])
    parser.add_argument(
        "--film", nargs="+", choices=["watch", "skip"], default=["watch", "skip"]
    )
    parser.add_argument("--stop-after-failure", action="store_true")
    args = parser.parse_args()
    if not re.fullmatch("[a-zA-Z0-9_-]+", args.label):
        parser.error("Use a new directory name without separators")
    args.engine = args.engine.resolve(strict=True)
    args.dest = ROOT / "tmp" / "answer" / args.label
    args.dest.mkdir(parents=True, exist_ok=False)
    matrix = list(itertools.product(args.tiers, args.film, ["low_high", "high_low"]))
    results = []
    for i, (tier, film, route) in enumerate(matrix):
        if (args.dest / "stop").is_file():
            break
        record = sample(args, i, tier, route, film)
        results.append(record)
        with (args.dest / "attempts.jsonl").open("a") as f:
            print(json.dumps(record, ensure_ascii=False), file=f)
        print(
            "ROUTE",
            record["run"],
            record["ok"],
            record["checks"],
            record["game_s"],
            record["deaths"],
            flush=True,
        )
        if args.stop_after_failure and not record["ok"]:
            break
    failures = len(matrix) - sum(x["ok"] for x in results)
    print(
        f"GREYLINE_ROUTES_RESULT checks={sum(x['checks'] for x in results)} attempts={len(results)} failures={failures}",
        flush=True,
    )
    raise SystemExit(1 if failures else 0)


if __name__ == "__main__":
    main()
