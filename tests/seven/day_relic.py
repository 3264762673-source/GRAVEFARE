"""Measure changes to the turned pickups using the engine's material masks."""

import argparse
import json
from pathlib import Path

import numpy as np
from PIL import Image

LUMA = np.array([0.2126, 0.7152, 0.0722])
POSES = {"left", "right", "side", "bridge", "hall"}


def frame(path):
    with Image.open(path) as image:
        if image.size != (844, 390):
            raise ValueError(f"Expected the original capture size at {path}")
        return np.asarray(image.convert("RGB"), dtype=np.int16)


def evaluate(folder: Path):
    report = json.loads((folder / "result.json").read_text())
    data = report["data"]
    log = (folder / "run.log").read_text()
    marker = f'DAY_RELIC_RESULT checks={data["passes"]} failures=0'
    if not (report["ok"] and not data["failures"] and data["passes"] > 0 and marker in log.splitlines()):
        raise ValueError("Missing an engine pass")
    if any(key in log for key in ("WARNING:", "ERROR:", "leak", "CHECK FAILED")):
        raise ValueError("Invalid engine log")
    if set(data["stations"]) != POSES or data["size"] != [844, 390]:
        raise ValueError("Missing pose or wrong viewport")
    if data["scale"] != {"low": 0.75, "medium": 1.0, "high": 1.0}[data["tier"]]:
        raise ValueError("Unexpected rendering scale")

    checks = {}
    costs = [[], []]
    for name, pose in data["stations"].items():
        if not data["pictures"]:
            blocks = pose["blocks"]
            if data["cap"] or data["vsync"] or data["samples"] != 120 or data["warmup"] != 18:
                raise ValueError("Expected uncapped live blocks")
            checks[name + " order"] = [b["active"] for b in blocks] == [False, True, True, False]
            checks[name + " calls"] = len({b["calls"] for b in blocks}) == 1
            extra = blocks[1]["faces"] - blocks[0]["faces"]
            checks[name + " submitted"] = 0 < extra <= 10 * 384 + 5 * 160
            for block in blocks:
                costs[int(block["active"])].append(block["wall_ms"]["p95"])
            print(name, "draws", blocks[0]["calls"], "faces", blocks[0]["faces"], "extra", extra)
            continue

        def read(key):
            return frame(folder / f"{name}_{key}.png")

        old, cut, new, dark, areas, repeat = map(read, ("old", "cut", "new", "dark", "areas", "repeat"))
        r, g, b = (areas - dark).transpose(2, 0, 1)
        steel = (r > 160) & (g < 25) & (b < 25)
        brass = (g > 160) & (r < 25) & (b < 25)
        band = (b > 160) & (r < 25)
        lens = (b > 160) & (r > 160)
        mask = (areas - dark).max(axis=2) > 2
        if min(region.sum() for region in (steel, brass, band, lens)) < 200:
            raise ValueError("Insufficient exposed material at " + name)
        # Old to cut changes only the mesh. Cut to new uses identical geometry.
        moved = (np.abs(old - cut)[mask].max(axis=1) > 4).mean()
        before = np.percentile(cut[steel] @ LUMA, [10, 50])
        after = np.percentile(new[steel] @ LUMA, [10, 50])
        span = np.ptp(np.percentile(new[brass] @ LUMA, [10, 90]))
        separation = np.median(new[band] @ LUMA) - after[1]
        checks[name + " geometry"] = moved > 0.18
        checks[name + " repeat"] = np.array_equal(new, repeat)
        checks[name + " exterior"] = np.max(np.abs(new - cut)[~mask]) <= 3
        checks[name + " steel"] = after[0] > before[0] + 4 and after[1] > before[1] + 8
        checks[name + " profile"] = span > 58
        if name in ("left", "side", "right"):
            checks[name + " inlay"] = separation > 39
        print(name, "shape", round(moved * 100, 2), "steel", before.round(2), "to", after.round(2),
              "brass span", round(span, 2))
        if name in ("left", "bridge", "hall"):
            values = []
            contrasts = []
            white = []
            for i in range(8):
                phase = read(f"phase_{i}")
                values.append(np.median(phase[lens] @ LUMA))
                contrasts.append(values[-1] - np.median(phase[band] @ LUMA))
                white.append((phase[lens].min(axis=1) >= 247).mean())
            old_white = (cut[lens].min(axis=1) >= 247).mean()
            checks[name + " clock"] = 8 < np.ptp(values) < 35
            checks[name + " headroom"] = max(white) < 0.02
            if name != "left":
                checks[name + " health"] = min(contrasts) > 110 and min(values) > 165
                checks[name + " control"] = old_white > 0.5
            else:
                checks[name + " signal"] = min(contrasts) > 45 and min(values) > 130
            print(name, "signal range", np.round([min(values), max(values)], 2),
                  "white fractions", round(old_white, 4), "to", round(max(white), 4))

    if costs[0]:
        print("Median block P95", np.median(costs, axis=1), "highest", np.max(costs, axis=1))
    failures = [name for name, ok in checks.items() if not ok]
    print(f'RELIC_LIGHT_RESULT tier={data["tier"]} checks={len(checks)} failures={len(failures)}')
    if failures:
        raise SystemExit(", ".join(failures))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("folder", type=Path)
    evaluate(parser.parse_args().folder)
