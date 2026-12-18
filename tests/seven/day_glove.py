"""Measure the projected window on visible glove pixels in matched moving views."""

import argparse
import json
from pathlib import Path
import re

import numpy as np
from PIL import Image


def read_run(path, mode):
    result = json.loads((path / "result.json").read_text())
    data = result["data"]
    log = (path / "run.log").read_text()
    marker = f'DAY_GLOVE_RESULT checks={data["passes"]} failures=0'
    if not result["ok"] or not data["passes"] or data["failures"] or marker not in log:
        raise ValueError(f"Missing clean result in {path}")
    if re.search(r"ERROR:|WARNING:|leak|CHECK FAILED", log):
        raise ValueError(f"Engine diagnostics in {path}")
    if data["mode"] != mode or not data["images"] or data["viewport"] != "(844, 390)":
        raise ValueError(f"Expected {mode} images at 844 by 390 in {path}")
    if data["guidance"][1:] != [0, 0]:
        raise ValueError(f"Navigation marker blocked in {path}")
    return data


def pixels(folder, key):
    with Image.open(folder / (key + ".png")) as frame:
        if frame.size != (844, 390):
            raise ValueError(f"Unexpected viewport at {folder}/{key}")
        # Limit the search to the left wrist, away from the green world signs.
        return np.asarray(frame, np.float32)[207:339, 205:333, :3]


def inside(witness):
    red, green, blue = witness.transpose(2, 0, 1)
    mask = (green >= 165) & (np.maximum(red, blue) < 60)
    # Discard the bilinear edge and isolate opaque finger pixels.
    keep = mask.copy()
    for axis in (0, 1):
        keep &= np.roll(mask, 1, axis) & np.roll(mask, -1, axis)
    keep[[0, -1], :] = False
    keep[:, [0, -1]] = False
    if keep.sum() < 700:
        raise ValueError("Insufficient visible glove")
    return keep


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for arg in ("lit", "dark", "mask"):
        parser.add_argument(arg, type=Path)
    parser.add_argument("--stock", action="store_true")
    args = parser.parse_args()
    paths = (args.lit, args.dark, args.mask)
    variants = ("stock", "stock_dark", "mask") if args.stock else ("open", "dark", "mask")
    runs = [read_run(p, variant) for p, variant in zip(paths, variants)]
    for k in ("chapter", "tier", "rate", "quiet", "guidance"):
        if len({str(run[k]) for run in runs}) != 1:
            raise ValueError(f"Unmatched {k}")
    rows = []
    for triple in zip(*(run["rows"] for run in runs), strict=True):
        for k in ("id", "tick", "p", "pos", "lamp", "stamp"):
            if len({r[k] for r in triple}) != 1:
                raise ValueError(f"Unmatched {k} at {triple[0]['id']}")
        key = triple[0]["id"]
        mask = inside(pixels(paths[2], key))
        lit, dark = (pixels(p, key)[mask] @ [0.2126, 0.7152, 0.0722] for p in paths[:2])
        gain = lit - dark
        rows.append(dict(
            frame=key,
            z=triple[0]["z"],
            area=int(mask.sum()),
            changed=int((gain >= 1.95).sum()),
            p95=round(float(np.percentile(gain, 95)), 2),
            average=round(float(gain.mean()), 2),
            bright=int((lit > 238).sum()),
        ))
    peak = max(rows, key=lambda row: row["p95"])
    active = sum(row["changed"] >= 25 for row in rows)
    first = rows[0]["changed"]
    if first > 4 or (runs[0]["chapter"] == 1 and rows[-1]["changed"] > 4):
        raise ValueError("The hand receives direct light outside the opening")
    if args.stock:
        if active:
            raise ValueError("Unexpected response in the stock material")
    elif peak["p95"] < 2 or active < 8:
        raise ValueError("No sustained response to the opening")
    print(json.dumps(dict(peak=peak, active=active, samples=len(rows),
                          min_area=min(r["area"] for r in rows),
                          max_bright=max(r["bright"] for r in rows))))
    print(f"DAY_GLOVE_PIXELS checks={len(rows)} failures=0")


if __name__ == "__main__":
    main()
