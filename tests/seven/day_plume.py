"""Measure visible creature contrast through the relay sheet in matched exposures."""
import argparse
import json
from pathlib import Path
import re

import numpy as np
from PIL import Image

EXPOSURES = ("empty", "dry", "fog", "live")


def read(folder, exposure):
    data = json.loads((folder / "result.json").read_text())
    run = data["data"]
    log = (folder / "run.log").read_text()
    marker = f'DAY_WAKE_RESULT checks={run["passes"]} failures=0'
    if not data["ok"] or not run["passes"] or run["failures"] or marker not in log:
        raise ValueError(f"Missing clean result in {folder}")
    if re.search(r"ERROR:|WARNING:|leak|CHECK FAILED", log):
        raise ValueError(f"Engine diagnostics in {folder}")
    if run["plate"] != exposure or run["viewport"] != "(844, 390)" or run["timed"]:
        raise ValueError(f"Wrong exposure, resolution or clock in {folder}")
    if run["receipts"] != 4 or run["stock"]:
        raise ValueError(f"Wrong player pose in {folder}")
    for order in (1, 2):
        segment = [row for row in run["slices"] if row["order"] == order]
        if not segment or [row["frame"] for row in segment] != list(range(len(segment))):
            raise ValueError(f"Missing draws in {folder} for order {order}")
        if segment[0]["age"] > .019 or segment[-1]["age"] < .32:
            raise ValueError(f"Wrong time span in {folder} for order {order}")
    return run


def capture(directory, key, region):
    with Image.open(directory / f"{key}.png") as image:
        if list(image.size) != region[2:]:
            raise ValueError(f"Wrong image size in {directory}/{key}")
        return np.asarray(image, dtype=np.float32)[:, :, :3]


def group(prefix, reference=None):
    paths = {name: Path(f"{prefix}_{name}") for name in EXPOSURES}
    if reference:
        for name in ("empty", "dry"):
            paths[name] = Path(f"{reference}_{name}")
    runs = {name: read(path, name) for name, path in paths.items()}
    main = runs["live"]
    for mode, other in runs.items():
        for field in ("chapter", "tier", "region", "weight", "drop", "slices"):
            if main[field] != other[field]:
                raise ValueError(f"Mismatched {field} in {mode}")
    return main, paths


def contrast(bare, plume, hidden, fog, mask):
    # For pixels that identify an actual actor, compare its contrast to the
    # same background seen through this cloud. Ignore low-contrast scenery.
    before = bare[mask] - hidden[mask]
    after = plume[mask] - fog[mask]
    denominator = (before * before).sum(axis=1)
    visible = np.clip((before * after).sum(axis=1) / denominator, 0, 1)
    return {
        "count": int(visible.size),
        "mean": round(float(visible.mean()), 5) if len(visible) else None,
        "weak": int((visible < .5).sum()),
        "clear": int((visible >= .8).sum()),
    }


def measure(run, paths, original=None):
    left, top, width, height = run["region"]
    y, x = np.ogrid[top:top + height, left:left + width]
    centre = (x - 422)**2 + (y - 195)**2 <= (390 * .09)**2
    # The lower-left swath sees the outgoing ring clear of the actors.
    floor = (x >= 140) & (x < 280) & (y >= 223) & (y < 284)
    results = []
    for meta in run["slices"]:
        hidden, bare, fog, plume = [
            capture(paths[name], meta["name"], run["region"]) for name in EXPOSURES
        ]
        mask = np.abs(bare - hidden).mean(axis=2) >= 12
        diff = np.abs(plume - bare).mean(axis=2)
        entry = {"order": meta["order"], "frame": meta["frame"], "ms": round(meta["age"] * 1000, 2)}
        for side in ("left", "right"):
            x0, y0, x1, y1, knee = meta[side]
            box = (x >= x0) & (x < x1) & (y >= y0) & (y < y1)
            actor = box & mask
            if actor.sum() < 80:
                raise ValueError(f"Insufficient silhouette for {side} in {meta['name']}")
            entry[side] = contrast(bare, plume, hidden, fog, actor)
            entry[side + "_low"] = contrast(bare, plume, hidden, fog, actor & (y >= knee))
        entry.update(
            centre=int((diff[centre] >= 10).sum()),
            outer=int((diff[~centre] >= 10).sum()),
            ring=int((diff[floor] >= 10).sum()),
        )
        if original is not None:
            prior = capture(original["live"], meta["name"], run["region"])
            delta = np.abs(prior - plume).mean(axis=2)
            entry["changes"] = int((delta >= 10).sum())
            entry["centre_changes"] = int((delta[centre] >= 10).sum())
            entry["floor_changes"] = int((delta[floor] >= 10).sum())
            if meta["age"] <= .09 or meta["age"] >= .25 or meta["halo"] == 1.0:
                if entry["changes"]:
                    raise ValueError(f"Unexpected change outside the break window at {meta['name']}")
        results.append(entry)
    return results


def compare(base, revised):
    """Keep the worst exposure on each side instead of choosing a flattering instant."""
    rows = []
    for order in (1, 2):
        frames = [
            (old, new)
            for old, new in zip(base, revised, strict=True)
            if old["order"] == order and 90 < old["ms"] < 250
        ]
        if not frames:
            raise ValueError(f"No roll in order {order}")
        for side in ("left", "right", "left_low", "right_low"):
            valid = [(a, b) for a, b in frames if a[side]["count"] >= 80]
            if not valid:
                raise ValueError(f"Insufficient pixels to compare {side} in order {order}")
            before, after = min(valid, key=lambda pair: pair[0][side]["mean"])
            rows.append({
                "order": order,
                "area": side,
                "ms": before["ms"],
                "pixels": before[side]["count"],
                "before": before[side]["mean"],
                "after": after[side]["mean"],
                "worst_change": round(min(
                    b[side]["mean"] - a[side]["mean"] for a, b in valid
                ), 5),
            })
    return rows


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("base", type=Path)
    parser.add_argument(
        "--candidate", type=Path, help="Matched live and fog pair using the same bare views"
    )
    args = parser.parse_args()
    run, paths = group(args.base)
    base = measure(run, paths)
    report = {"original": base}
    if args.candidate:
        test, trial = group(args.candidate, args.base)
        report["candidate"] = measure(test, trial, paths)
        report["comparison"] = compare(base, report["candidate"])
    print(json.dumps(report))


if __name__ == "__main__":
    main()
