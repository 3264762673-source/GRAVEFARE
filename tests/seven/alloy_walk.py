"""Read each receiver through its own on-screen silhouette in alloy_route.gd."""

import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image


def review_twins(folder):
    """Fixed chest regions in strike_check.gd, clear of the moving HUD."""
    record = json.loads((folder / "result.json").read_text())
    if not record["ok"] or "strike" not in record["data"]:
        raise ValueError("A clean strike_check.gd run is required")
    frames = []
    for label in ("before_pair", "left_only"):
        with Image.open(folder / (label + ".png")) as image:
            if image.size != (844, 390):
                raise ValueError("The chest crops require the 844 by 390 fixture")
            frames.append(np.asarray(image.convert("RGB"), dtype=np.int16))
    change = np.abs(frames[1] - frames[0]).max(axis=-1)
    measurements = {}
    for side, x in (("left", 341), ("right", 493)):
        torso = change[131:167, x : x + 73]
        measurements[side] = {
            "pixels": int(torso.size),
            "changed_above_12": int((torso > 12).sum()),
            "max_delta": int(torso.max()),
        }
    checks = {
        "left chest responds": measurements["left"]["changed_above_12"] > 24,
        "right chest stays clear": measurements["right"]["max_delta"] < 3,
        "strike follows the joint": record["data"]["turn_error"] < 0.002,
    }
    report = {"chests": measurements, "checks": checks}
    (folder / "pair_readings.json").write_text(json.dumps(report, indent=2))
    failures = [label for label, passed in checks.items() if not passed]
    for label in failures:
        print("ALLOY_PAIR_FAILED", label)
    print(f"ALLOY_PAIR_RESULT checks={len(checks)} failures={len(failures)}")
    return 1 if failures else 0


def analyse(folder):
    record = json.loads((folder / "result.json").read_text())
    if not record["ok"] or not record["data"]["rendered"]:
        raise ValueError("A clean rendered route is required")
    data = record["data"]
    results = {}
    checks = {}

    def rgb(label):
        with Image.open(folder / f"{label}.png") as image:
            return np.asarray(image.convert("RGB"), dtype=np.float32) / 255

    def read(label):
        return rgb(label) @ np.asarray([0.2126, 0.7152, 0.0722], dtype=np.float32)

    for label in data["samples"]:
        black = read(label + "_black")
        surface = read(label + "_surface")
        band = read(label + "_band")
        # Subtract identical, paused black and white passes. This removes
        # fog, aperture changes on the floor, and anything behind a sleeve.
        width = surface - black
        mask = (width > 0.38) & (black < 0.34)
        rows, cols = np.ogrid[: mask.shape[0], : mask.shape[1]]
        if label == "row":
            mask &= rows < mask.shape[0] * 0.8
        else:
            mask &= rows > mask.shape[0] * 0.39
        count = int(mask.sum())
        checks[label + " has a visible receiver"] = count > 80
        if not count:
            results[label] = {"pixels": 0}
            continue
        lit = read(label)
        shade = read(label + "_shade")
        stock = read(label + "_stock")
        difference = (lit - shade)[mask]
        spill = np.maximum(difference - 0.012, 0.0)
        columns = np.broadcast_to(cols, mask.shape)[mask]
        relative_x = (columns - columns.min()) / max(float(np.ptp(columns)), 1.0)
        weight = float(spill.sum())
        clip = (rgb(label)[mask].max(axis=1) > 0.986).mean()
        active = np.clip((band - black)[mask] / width[mask], 0.0, 1.0)
        item = {
            "pixels": count,
            "stock_y": float(stock[mask].mean()),
            "y": float(lit[mask].mean()),
            "aperture": float(active.mean()),
            "rise": float(difference.mean()),
            "rise_p95": float(np.percentile(difference, 95)),
            "clipped": float(clip),
            "highlight_x": float((relative_x @ spill) / weight) if weight else None,
        }
        results[label] = item
        checks[label + " recovers highlights"] = bool(clip < 0.055)
        if label in {"door", "back", "pier", "pillar", "mill_entry", "tunnel"}:
            checks[label + " blocks the direct beam"] = item["aperture"] < 0.02
            checks[label + " has no leaked highlight"] = item["rise_p95"] < 0.012
        elif label in {"centre", "turn", "return", "strip", "row"}:
            checks[label + " receives the beam"] = item["aperture"] > 0.45
            checks[label + " responds under fixed exposure"] = item["rise_p95"] > 0.012
        if label == "pier":
            x, y, z = data["samples"][label]["cuff"]
            checks["pier test stays inside the glass footprint"] = (
                37.75 < z + (x - 18.0) * 0.52 < 38.84 and 5.95 < y + (x - 18.0) * 0.49 < 8.12
            )
        if label == "row":
            coverage = np.zeros_like(width)
            item["shells"] = {}
            for actor in ("xeno", "elite", "bloater", "spitter"):
                inside = mask & (read("row_" + actor) - black > 0.38)
                coverage += inside
                pixels = int(inside.sum())
                gain = float((lit - shade)[inside].mean()) if pixels else None
                item["shells"][actor] = {"area": pixels, "mean_rise": gain}
                checks[actor + " remains visible"] = pixels > mask.size * 0.0003
                checks[actor + " receives window light"] = gain is not None and gain > 0.001
            checks["individual shells remain separate"] = bool((coverage[mask] == 1).mean() > 0.99)
        if label == "centre":
            passes = {
                key: (read(f"centre_mask_{key}") - black)[mask] / width[mask]
                for key in (1, 4, 5, 6, 7)
            }
            worn = passes[1] > 0.70
            iron = passes[4] > 0.53
            item["wear_pixels"] = int(worn.sum())
            item["wear_fraction"] = float(worn.mean())
            item["metal_fraction"] = float(iron.mean())
            item["rough_span"] = float(np.ptp(np.percentile(passes[5], [2, 98])))
            checks["interruptions in the exposed rim"] = 0.0005 < item["wear_fraction"] < 0.23
            checks["paint and exposed steel both visible"] = 0.003 < item["metal_fraction"] < 0.68
            checks["worn areas expose steel"] = bool(worn.any() and iron[worn].mean() > 0.85)
            checks["wear remains on the selected edges"] = bool(
                worn.any() and ((passes[6][worn] > 0.30) & (passes[7][worn] > 0.30)).mean() > 0.85
            )
            checks["gloss separates materials"] = item["rough_span"] > 0.125

    views = [results[k] for k in ("centre", "turn", "return") if results.get(k, {}).get("pixels")]
    peaks = [view["highlight_x"] for view in views if view["highlight_x"] is not None]
    changes = [view["rise"] for view in views]
    checks["turn changes reflection"] = len(views) >= 2 and (
        float(np.ptp(changes)) > 0.005 or (len(peaks) >= 2 and float(np.ptp(peaks)) > 0.02)
    )
    steps = np.array([mark["cuff"] for mark in data["walk"]])
    pane_z = steps[:, 2] + 0.52 * (steps[:, 0] - 18.0)
    checks["the moving cuff crosses the bay"] = bool(
        pane_z[0] > 42 and pane_z[-1] < 38 and np.all(np.diff(pane_z) < 0)
    )
    for name, point in [("outward", data["marks"][3]["cuff"]), ("homeward", data["return_cuff"])]:
        x, y, z = point
        checks[name + " stride crosses the open band"] = (
            39.15 < z + 0.52 * (x - 18) < 40.75 and 5.95 < y + 0.49 * (x - 18) < 9.65
        )
    report = {"tier": data["tier"], "samples": results, "checks": checks}
    (folder / "route_readings.json").write_text(json.dumps(report, indent=2))
    failures = [label for label, passed in checks.items() if not passed]
    for label in failures:
        print("ALLOY_WALK_FAILED", label)
    print(f"ALLOY_WALK_RESULT checks={len(checks)} failures={len(failures)}")
    return 1 if failures else 0


if __name__ == "__main__":
    review = review_twins if sys.argv[2:] == ["pair"] else analyse
    sys.exit(review(Path(sys.argv[1])))
