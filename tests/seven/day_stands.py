"""Check how much light reaches the entry and distant displays at a fixed pose."""

import argparse
import json
from pathlib import Path

import numpy as np
from PIL import Image


def evaluate(folder: Path) -> None:
    report = json.loads((folder / "result.json").read_text())
    data = report["data"]
    log = (folder / "run.log").read_text()
    marker = f'DAY_STANDS_RESULT checks={data["passes"]} failures=0'
    if not (report["ok"] and data["passes"] > 0 and not data["failures"] and marker in log.splitlines()):
        raise ValueError("Missing successful DAY_STANDS_RESULT")
    if any(s in log for s in ("WARNING:", "ERROR:", "leak", "CHECK FAILED")):
        raise ValueError("Engine errors in the capture")
    if not data["pictures"] or set(data["stations"]) != {"close", "aisle", "turn"}:
        raise ValueError("Expected all three camera positions")
    if data["scale"] != {"low": 0.75, "medium": 1.0}[data["tier"]]:
        raise ValueError("Unexpected rendering scale")

    def read(name):
        with Image.open(folder / (name + ".png")) as img:
            if img.size != (844, 390):
                raise ValueError("Expected unscaled capture")
            return np.asarray(img.convert("RGB"), dtype=np.int16)

    checks = {}
    for station, row in data["stations"].items():
        old, new, off, repeat = [
            read(station + "_" + name) for name in ("old", "new", "off", "repeat")
        ]
        checks[station + " repeat"] = np.array_equal(old, repeat)
        checks[station + " reduced set"] = set(row["after"]) <= set(row["before"])
        a, b, c = [image @ [0.2126, 0.7152, 0.0722] for image in (old, new, off)]
        # The dark control isolates direct contribution, including floor reflections.
        zone = (a - c) > 3
        if station == "close":
            # Ignore the distant display above the centre of the view.
            zone[:210] = False
        if not zone.any():
            raise ValueError("No visible display spill at " + station)
        before = (a - c)[zone].mean()
        after = (b - c)[zone].mean()
        changed = (a - b) > 2
        print(station, "lights", len(row["before"]), "to", len(row["after"]),
              "pool", zone.sum(), "luma", round(before, 3), "to", round(after, 3),
              "darker", changed.sum(), "image delta", round((a - b).mean(), 5))
        checks[station + " local"] = np.abs(a - b).mean() < 0.08 and changed.mean() < 0.01
        checks[station + " no lift"] = (b - a).max() < 2
        if station == "close":
            checks["near contribution"] = zone.sum() > 8000 and before > 3
            checks["near preserved"] = np.array_equal(old[210:], new[210:])
        elif station == "aisle":
            checks["retained pool"] = zone.sum() > 1000 and 0.55 * before < after < 0.95 * before
        elif station == "turn":
            checks["three lamps"] = len(row["before"]) - len(row["after"]) == 3
            checks["distant spill"] = zone.sum() > 30 and after < before * 0.4

    failures = [name for name, passed in checks.items() if not passed]
    print(f"STAND_LIGHT_RESULT checks={len(checks)} failures={len(failures)}")
    if failures:
        raise SystemExit(", ".join(failures))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("folder", type=Path)
    evaluate(parser.parse_args().folder)
