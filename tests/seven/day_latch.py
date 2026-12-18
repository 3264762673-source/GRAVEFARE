"""Check rendered views and uncaptured wall intervals for the Foundry door."""

import argparse
import json
from pathlib import Path

import numpy as np
from PIL import Image

POSES = {"hot", "west", "east", "boss", "shoe", "cold"}
LUMA = np.array([0.2126, 0.7152, 0.0722])


def pixels(folder, name):
    with Image.open(folder / (name + ".png")) as frame:
        if frame.size != (844, 390):
            raise ValueError("Use full viewport captures")
        return np.asarray(frame.convert("RGB"), dtype=np.int16)


def read(folder, key):
    frame = pixels(folder, key)
    r, g, b = (pixels(folder, key + "_areas") - pixels(folder, key + "_dark")).transpose(2, 0, 1)
    y = frame @ LUMA
    plate = (r > 150) & (b < 29)
    edge = (g > 150) & (b < 29)
    lamp = (b > 150) & (r < 30)
    band = (b > 150) & (r > 150)
    if min(plate.sum(), edge.sum(), band.sum()) < 100 or lamp.sum() < 4:
        raise ValueError("Insufficient visible material at " + key)
    return {
        "frame": frame,
        "area": np.maximum(np.maximum(r, g), b) > 1,
        "steel": np.percentile(y[plate], [10, 50, 90]),
        "brass": np.percentile(y[edge], [10, 90]),
        "indicator": np.median(y[lamp]),
        "white": int((frame[lamp].min(axis=1) >= 247).sum()),
        "band": np.median(frame[band], axis=0),
        "lit": int(band.sum()),
        "low": y[plate & ((np.arange(390)[:, None] // 78) == 3)],
    }


def compare(folder, label, checks):
    old, new = (read(folder, label + suffix) for suffix in ("_old", "_new"))
    zone = old["area"] | new["area"]
    diff = np.abs(new["frame"] - old["frame"]).max(axis=-1)
    moved = (diff[zone] > 6).mean()
    checks[label + " exterior"] = diff[~zone].max() <= 3
    checks[label + " repeat"] = np.array_equal(pixels(folder, label + "_repeat"), new["frame"])
    checks[label + " visible"] = moved > 0.45
    checks[label + " band"] = 0.50 < new["lit"] / old["lit"] < 0.86
    checks[label + " indicator"] = new["white"] == 0 and 173 < new["indicator"] < old["indicator"] - 12
    checks[label + " brass"] = np.ptp(new["brass"]) > 72
    checks[label + " steel"] = new["steel"][0] > old["steel"][0] - 4 and np.ptp(new["steel"]) > 49
    r, _, b = new["band"]
    checks[label + " state"] = b > r + 45 if label == "cold" else r > b + 80
    print(label, "changed", round(moved * 100, 1), "outside", diff[~zone].max(), "indicator",
          round(old["indicator"], 1), round(new["indicator"], 1), "white", old["white"], new["white"],
          "arc", old["lit"], new["lit"], "steel", old["steel"].round(1), new["steel"].round(1))
    if label == "boss":
        lower = [np.percentile(item["low"], [10, 50]) for item in (old, new)]
        checks["shadow relief"] = lower[1][1] > lower[0][1] + 9 and np.ptp(lower[1]) > 15
        checks["control clips"] = old["white"] > 60
        print("lower band", lower[0].round(2), lower[1].round(2))


def validate(folder):
    report = json.loads((folder / "result.json").read_text())
    data = report["data"]
    marker = f'DAY_LATCH_RESULT checks={data["passes"]} failures=0'
    log = (folder / "run.log").read_text()
    if not (report["ok"] and not data["failures"] and data["passes"] and marker in log.splitlines()):
        raise ValueError("Missing successful engine result")
    if any(key in log for key in ("ERROR:", "WARNING:", "leak", "CHECK FAILED")):
        raise ValueError("Invalid engine log")
    if data["size"] != [844, 390] or set(data["stations"]) != POSES or data["faces"] != [1336, 4712]:
        raise ValueError("Missing pose, unexpected geometry or wrong viewport")
    if data["scale"] != {"low": 0.75, "medium": 1.0, "high": 1.0}[data["tier"]]:
        raise ValueError("Wrong render scale")
    checks = {}
    cost = [[], []]
    for label, pose in data["stations"].items():
        if data["pictures"]:
            compare(folder, label, checks)
            continue
        if data["cap"] or data["vsync"] or data["samples"] != 120 or data["warmup"] != 18:
            raise ValueError("Uncapped clock required")
        blocks = pose["blocks"]
        checks[label + " order"] = [b["active"] for b in blocks] == [False, True, True, False]
        checks[label + " calls"] = len({b["calls"] for b in blocks}) == 1
        checks[label + " faces"] = all(b["faces"] == blocks[0]["faces"] + 3376 * int(b["active"]) for b in blocks)
        for block in blocks:
            cost[int(block["active"])].append(block["wall_ms"]["p95"])
        print(label, "calls", blocks[0]["calls"], "primitives", blocks[0]["faces"], blocks[1]["faces"])
    if data["pictures"]:
        views = [pixels(folder, "travel_" + str(i))[94:290, 350:485] for i in (1, 3, 7)]
        checks["opening"] = all(np.abs(a - b).mean() > 5 for a, b in zip(views, views[1:]))
    else:
        print("block P95 median", np.median(cost, axis=1), "worst", np.max(cost, axis=1))
    failures = [name for name, ok in checks.items() if not ok]
    print(f'LATCH_REVIEW_RESULT tier={data["tier"]} checks={len(checks)} failures={len(failures)}')
    if failures:
        raise SystemExit(", ".join(failures))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("folder", type=Path)
    validate(parser.parse_args().folder)
