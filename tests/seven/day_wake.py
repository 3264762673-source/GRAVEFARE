"""Compare two complete desktop recordings of the moving armour-break study."""

import argparse
import json
from pathlib import Path
import re

import numpy as np
from PIL import Image


def read(path, stock):
    result = json.loads((path / "result.json").read_text())
    log = (path / "run.log").read_text()
    run = result["data"]
    marker = f'DAY_WAKE_RESULT checks={run["passes"]} failures=0'
    if not result["ok"] or not run["passes"] or run["failures"] or marker not in log:
        raise ValueError(f"Missing clean result in {path}")
    if re.search(r"ERROR:|WARNING:|leak|CHECK FAILED", log):
        raise ValueError(f"Engine diagnostics in {path}")
    if run["stock"] != stock or (run["drop"] == 0) != stock or run["timed"]:
        raise ValueError(f"Wrong variant or clock in {path}")
    if run["viewport"] != "(844, 390)" or run["receipts"] != 4:
        raise ValueError(f"Unexpected size or receipt count in {path}")
    return run


def frame(path, key):
    with Image.open(path / (key + ".png")) as view:
        if view.size != (844, 390):
            raise ValueError(f"Unexpected image size for {path}/{key}")
        return np.asarray(view, dtype=np.int16)[:, :, :3]


def compare(stock, live):
    a, b = read(stock, True), read(live, False)
    for key in ("chapter", "tier", "weight", "viewport", "receipts"):
        if a[key] != b[key]:
            raise ValueError(f"Unmatched {key}")
    y, x = np.ogrid[:390, :844]
    center = (x - 422) ** 2 + (y - 195) ** 2 <= (0.09 * 390) ** 2
    rows = []
    for order in ("first", "last"):
        before = a["series"][order]
        after = b["series"][order]
        for run in (before, after):
            if run["draws"] != run["updates"] or run["draws"] != before["draws"]:
                raise ValueError("Missing or different number of rendered frames")
            if [p["ms"] for p in run["points"]] != [0, 35, 140, 450, 600]:
                raise ValueError("Incomplete timing brackets")
        center_max = direction_max = 0.0
        for left, right in zip(before["points"], after["points"]):
            key = f'{order}_{left["ms"]:04d}'
            for field in (
                "age", "prior", "angle", "frame", "origin", "direction", "yaw",
                "halo", "lamp", "energy", "arc", "crack", "split", "bearing", "tip",
            ):
                if left.get(field) != right.get(field):
                    raise ValueError(f"Unmatched {field} in {key}")
            delta = np.abs(frame(live, key) - frame(stock, key)).mean(axis=2)
            center_max = max(center_max, float(delta[center].max()))
            if "tip" in right:
                tx, ty = map(float, right["tip"].strip("()").split(","))
                area = (x - tx) ** 2 + (y - ty) ** 2 <= 24 ** 2
                direction_max = max(direction_max, float(delta[area].max()))
        if max(center_max, direction_max) > 5:
            raise ValueError(f"Check the central sight and turn indicator for {order}")
        old, new = before["points"][-1], after["points"][-1]
        for part in ("foot0", "foot1", "gap"):
            if old[part]["area"] != new[part]["area"]:
                raise ValueError(f"Unmatched region for {part}")
        if new["foot1"]["pixels"] <= old["foot1"]["pixels"]:
            raise ValueError("No gain in the right actor's lower silhouette")
        if new["foot0"]["pixels"] < old["foot0"]["pixels"] * 0.98:
            raise ValueError("Left silhouette lost")
        if new["gap"]["clear"] < old["gap"]["clear"] - 0.01:
            raise ValueError("Less of the opening remains clear")
        rows.append({
            "order": order,
            "draws": after["draws"],
            "right": [old["foot1"]["pixels"], new["foot1"]["pixels"]],
            "left": [old["foot0"]["pixels"], new["foot0"]["pixels"]],
            "gap": round(new["gap"]["clear"], 4),
            "centre_max": round(center_max, 3),
            "direction_max": round(direction_max, 3),
        })
    return {
        "stock": stock.name, "live": live.name, "tier": b["tier"], "weight": b["weight"],
        "checks": a["passes"] + b["passes"], "rows": rows,
    }


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("stock", type=Path)
    parser.add_argument("live", type=Path)
    args = parser.parse_args()
    print(json.dumps(compare(args.stock, args.live)))
