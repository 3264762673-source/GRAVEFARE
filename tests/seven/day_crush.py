"""Compare three resolved cuts while incoming effects share the same draw."""
import argparse
import json
import math
from pathlib import Path

import numpy as np

from day_sweep import metadata, read


def bright(frame):
    # The projection moves with the drag. Measure the whole lower opening
    # between the stick and the right buttons, above the instruction bar.
    window = frame[199:305, 284:512]
    return int(np.all(window >= (236, 221, 185), axis=2).sum())


def signature(run):
    layout = ("chapter", "detail", "tier", "rate", "reverse", "pitch", "viewport",
              "order", "lag", "quiet")
    trigger = ("press", "lift", "paired", "receipts", "shots", "scans", "loss", "pulse")
    return (
        [run[k] for k in layout],
        [run["control"][k] for k in trigger],
        [[r[k] for k in ("id", "pos", "left", "witness", "scale")] for r in run["path"]],
        [[r[k] for k in ("draw", "yaw", "roll", "hand")] for r in run["motion"]],
    )


def sample(paths):
    cases = {}
    for path in paths:
        run = metadata(path)
        cases[run["mode"]] = (path, run)
    if set(cases) != {"plate", "soft", "miss"}:
        raise ValueError("Supply one plate, one soft and one miss")
    _, original = cases["miss"]
    controls = signature(original)
    index = original["control"]["paired"]
    rate = original["rate"]
    if index <= 0 or len(original["motion"]) != len(original["path"]):
        raise ValueError("Missing contact or motion trace")
    outcome = {}
    for name, (path, case) in cases.items():
        if signature(case) != controls:
            raise ValueError(f"Different pose clock, walk, event order or input in {path}")
        motion = case["motion"]
        if len(motion) != len(case["path"]):
            raise ValueError(f"Incomplete trace in {path}")
        if not math.isclose(case["outcome"]["seconds"], .035, abs_tol=1e-6):
            raise ValueError("Resistance setting changed")
        expected = 0 if name == "miss" else math.ceil(.035 * rate)
        if case["outcome"]["holds"] != expected:
            raise ValueError(f"Unexpected contact duration in {path}")
        if case["order"] != "alone" and not case["lag"]:
            if any(abs(a["kick"] - b["kick"]) > .0001 for a, b in zip(motion, original["motion"])):
                raise ValueError(f"Another camera response in {path}")
        for a, b in zip(motion[:index], original["motion"]):
            if math.dist(a["wrist"], b["wrist"]) > .0001:
                raise ValueError(f"Premature hand response in {path}")
        count = math.floor(rate * .45 + .5) + 1
        white = [bright(read(path / f"f{i:02d}.png")) for i in range(count)]
        live = [r for r in motion if r["cloud"]]
        outcome[name] = {
            "checks": case["passes"],
            "contacts": case["stats"]["contacts"],
            "surface": case["hit"][1] if "hit" in case else None,
            "killed": case["hit"][4] if "hit" in case else None,
            "receivers": case["stats"]["seats"],
            "floor_draws": case["stats"]["floor"],
            "frozen_draws": sum(r["speed"] == 0 for r in live),
            "display_ms": [round(1000 * r["display"], 1) for r in live[:6]],
            "hot_pixels": white[index:index + 6],
            **case["outcome"],
        }
    separation = []
    for i in range(index, min(index + round(.1 * rate) + 1, len(original["motion"]))):
        wrists = [cases[m][1]["motion"][i]["wrist"] for m in ("plate", "soft", "miss")]
        distances = [round(1000 * math.dist(wrists[a], wrists[b]), 2)
                     for a, b in [(0, 2), (1, 2), (0, 1)]]
        separation.append([round(1000 * (i - index) / rate, 1)] + distances)
    return {"rate": rate, "draw": index, "cases": outcome, "wrist_mm": separation}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("runs", type=Path, nargs=3)
    print(json.dumps(sample(parser.parse_args().runs)))
