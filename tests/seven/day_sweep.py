"""Measure isolated contributions during the two-thumb gallery cut."""

import argparse
from collections import defaultdict
import json
from pathlib import Path
import re

import numpy as np
from PIL import Image


def metadata(folder):
    result = json.loads((folder / "result.json").read_text())
    log = (folder / "run.log").read_text()
    data = result["data"]
    marker = f'DAY_SWEEP_RESULT checks={data["passes"]} failures=0'
    if not result["ok"] or not data["passes"] or data["failures"] or marker not in log:
        raise ValueError(f"Incomplete run in {folder}")
    if re.search(r"ERROR:|WARNING:|leak|CHECK FAILED", log):
        raise ValueError(f"Engine diagnostics in {folder}")
    if not data["images"] or data["viewport"] != "(844, 390)":
        raise ValueError("Expected 844 by 390 with image readback")
    return data


def read(path):
    with Image.open(path) as image:
        if image.size != (844, 390):
            raise ValueError(f"Wrong image dimensions at {path}")
        return np.asarray(image, dtype=np.float32)[:, :, :3]


def controls(run, row):
    names = {"lit", "again", "hand"}
    if run["mode"] == "plate":
        names.add("shell")
    if row["edge"]:
        names.add("edge")
    if row["seat"]:
        names.update(("seal", "chip"))
    if row["floor"]:
        names.add("floor")
        if run["chapter"] == 1:
            names.add("prior")
    return names


def inspect(folder):
    run = metadata(folder)
    yy, xx = np.ogrid[:390, :844]
    centre = np.hypot(xx + 0.5 - 422, yy + 0.5 - 195) < 390 * 0.09
    weights = np.array([0.2126, 0.7152, 0.0722], dtype=np.float32)
    peak = defaultdict(int)
    changes = []
    drift = 0
    for i in range(int(run["rate"] * 0.36) + 1):
        row = run["path"][i]
        prefix = f"s{i:02d}_"
        expected = controls(run, row)
        files = {p.stem[4:]: p for p in folder.glob(prefix + "*.png")}
        if set(files) != expected or row["id"] != f"f{i:02d}":
            raise ValueError(f"Inconsistent controls at {folder}/{prefix}")
        lit = read(files["lit"])
        drift = max(drift, int(np.abs(lit - read(files["again"])).max()))
        counts = {}
        for key in sorted(expected - {"lit", "again", "prior"}):
            masked = read(files[key])
            gain = (lit - masked) @ weights
            bright = gain >= 255 * 0.045
            counts[key] = int(bright.sum())
            if key == "floor":
                if "prior" in files:
                    old = (read(files["prior"]) - masked) @ weights
                    counts["prior"] = int((old >= 255 * 0.045).sum())
                    if counts["prior"]:
                        raise ValueError("Former deck plane visible through the runner")
                x, y = row["anchor"]
                if bright[np.hypot(xx + 0.5 - x, yy + 0.5 - y) > 112].any():
                    raise ValueError("Detached floor reflection")
            if key in ("edge", "floor", "hand", "shell", "seal"):
                counts["centre_" + key] = int((gain[centre] >= 3).sum())
            if key in ("seal", "chip", "floor"):
                # The standing witness is to the left during contact.
                if i < run["stats"]["arrival"] or bright[:, :320].any():
                    raise ValueError(f"Early or unrelated response in {files[key]}")
            if key == "chip":
                counts["pin"] = int((gain >= 3).sum())
        for key, count in counts.items():
            peak[key] = max(peak[key], count)
        changes.append(counts)
    if drift > 1:
        raise ValueError(f"Bracket drift of {drift} display steps")
    if peak["centre_edge"] or peak["centre_floor"]:
        raise ValueError("Broad effect inside the protected centre")
    if not peak["hand"] or (run["mode"] == "plate" and not peak["shell"]):
        raise ValueError("Missing room light on the hands or shell")
    if run["detail"] and not run["quiet"]:
        if peak["edge"] < 24:
            raise ValueError("No legible approach")
        if run["rate"] == 15:
            approach = changes[1].get("edge", 0)
            through = changes[3].get("edge", 0)
            if not 24 <= approach <= 1600 or not 80 <= through <= 3000:
                raise ValueError("Missing or excessive slow cut before or after contact")
            if changes[4].get("edge", 0) >= through * 0.2 or changes[5].get("edge", 0):
                raise ValueError("Return still paints the blade")
        if run["mode"] == "plate" and not peak["seal"]:
            raise ValueError("No armour response")
        if run["mode"] != "miss" and run["pitch"] == 1.31 and peak["floor"] < 80:
            raise ValueError("No visible return on exposed deck")
    elif peak["edge"] or peak["floor"]:
        raise ValueError("Disabled effect still drawn")
    print(json.dumps(dict(folder=folder.name, peak=peak, drift=drift,
                          ribbon=[r.get("edge", 0) for r in changes],
                          floor=[r["floor"] for r in changes if "floor" in r])))
    return len(changes)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("folders", type=Path, nargs="+")
    args = parser.parse_args()
    frames = sum(inspect(folder) for folder in args.folders)
    print(f"DAY_SWEEP_PIXELS checks={frames} failures=0")
