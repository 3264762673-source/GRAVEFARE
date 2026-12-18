"""Compare the direct-light pass and the emitted warning inside each pose."""

import argparse
import json
from pathlib import Path
import re

import numpy as np
from PIL import Image


def inspect(folder):
    result = json.loads((folder / "result.json").read_text())
    data = result["data"]
    log = (folder / "run.log").read_text()
    marker = f'DAY_SHELTER_RESULT checks={data["passes"]} failures=0'
    if not result["ok"] or not data["passes"] or data["failures"] or marker not in log:
        raise ValueError(f"Incomplete capture in {folder}")
    if re.search(r"WARNING:|ERROR:|leak|CHECK FAILED", log):
        raise ValueError(f"Engine diagnostics in {folder}")
    if set(data["poses"]) != {"beam", "pier", "strip"}:
        raise ValueError("Expected two positions in Belfry and one in Foundry")
    return data["poses"]


def examine(folder, label, pose):
    def read(name):
        path = folder / f"{label}_{name}.png"
        with Image.open(path) as frame:
            if frame.size != (844, 390):
                raise ValueError(f"Unexpected frame size in {path}")
            return np.asarray(frame.convert("RGB"), dtype=np.int16)

    shaded = label == "pier"
    checks = {"live warning": 0.59 < pose["fraction"] < 0.64 and pose["glow"] > 3}
    current = read("rest")
    closed = read("close")
    restored = read("return")
    for key, minimum in (("face", 900), ("skin", 3300)):
        black = read(key + "_black")
        mask = (read(key + "_white") - black).min(2) > 200
        direct = (read(key + "_lit") - black)[mask].max(1)
        delta = np.abs(current[mask] - closed[mask]).max(1)
        drift = np.abs(current[mask] - restored[mask]).max()
        lit = np.count_nonzero(direct > 4)
        changed = np.count_nonzero(delta > 4)
        p10, p50, p90 = np.percentile(current[mask] @ [0.2126, 0.7152, 0.0722], [10, 50, 90])
        print(label, key, "samples", mask.sum(), "lit", lit, "changed", changed,
              "restore", drift, "p10/50/90", [round(float(v), 1) for v in (p10, p50, p90)])
        checks[key + " interior"] = mask.sum() > minimum
        checks[key + " direct pass"] = lit == 0 if shaded else lit > mask.sum() * 0.85
        checks[key + " actual shading"] = changed == 0 if shaded else changed > 25
        checks[key + " stable"] = drift <= 1
        checks[key + " volume"] = 15 < p50 < 110 and p90 - p10 > 30

    # Fixed central rectangle around the chest excludes the outer floor ring.
    def warm(frame):
        r, g, b = np.moveaxis(frame[145:252, 350:464], 2, 0)
        return np.count_nonzero((r > 200) & (r - b > 85) & (g > 70))

    initial, signal = warm(current), warm(read("tell"))
    print(label, "chest amber", initial, signal)
    checks["warning area"] = signal > initial + 350
    return checks


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("folder", type=Path)
    folder = parser.parse_args().folder
    checks = 0
    failed = []
    for label, pose in inspect(folder).items():
        for test, passed in examine(folder, label, pose).items():
            checks += 1
            if not passed:
                failed.append(f"{label} {test}")
    for failure in failed:
        print("FAILED", failure)
    print(f"DAY_SHELTER_PIXELS checks={checks} failures={len(failed)}")
    return int(bool(failed))


if __name__ == "__main__":
    raise SystemExit(main())
