"""Compare two rendered strike passes through the same projected contact areas."""

import argparse
import json
from pathlib import Path

import numpy as np
from PIL import Image

from alloy_walk import review_twins


def read_pass(folder, dark):
    record = json.loads((folder / "result.json").read_text())
    data = record["data"]
    meta = data["projection"]
    engine_log = (folder / "run.log").read_text()
    marker = f'FIELD_HANDS_DUSK_RESULT checks={data["passes"]} failures=0'
    if not (record["ok"] and not data["failures"] and data["passes"] > 0 and marker in engine_log.splitlines()):
        raise ValueError(f"Missing strike pass in {folder}")
    if any(word in engine_log for word in ("ERROR:", "WARNING:", "leak", "CHECK FAILED")):
        raise ValueError(f"Failed engine log in {folder}")
    if data["strike"]["dark"] != dark or meta["mask"] or meta["flash"] != int(not dark):
        raise ValueError(f"Wrong flash or mask setting in {folder}")
    if len(data["strike"]["contacts"]) != 6 or data["strike"]["accents"] != int(not dark):
        raise ValueError("Unexpected contact or floor count")
    if data["turn_error"] >= 0.002 or np.linalg.norm(np.subtract(meta["attached"], meta["left"])) >= 0.25:
        raise ValueError("The contact moved away from its joint")
    frames = []
    for name in ("before_pair", "left_only"):
        with Image.open(folder / (name + ".png")) as image:
            if list(image.size) != meta["frame"]:
                raise ValueError("The viewport and capture sizes differ")
            frames.append(np.asarray(image.convert("RGB"), dtype=np.int16))
    return meta, frames


def compare(normal, reduced):
    full, a = read_pass(normal, False)
    dim, b = read_pass(reduced, True)
    for key in ("tier", "frame", "canvas", "step", "quiet"):
        if full[key] != dim[key]:
            raise ValueError(f"Unmatched {key}")
    if full["frame"] == [844, 390] and review_twins(normal):
        raise ValueError("The original full-flash chest test failed")
    checks = {
        "smaller surface": 0.55 < dim["radius"] / full["radius"] < 0.65,
        "lower peak": 0 < dim["peak"] < 0.18 and 0.8 < full["peak"] < 0.86,
        "first draw": 0 < dim["draw_weight"] <= dim["peak"] < full["draw_weight"] <= full["peak"],
    }
    # The larger circle can overlap the scope control on the right. The
    # smaller projected radius is a common measurement area for both runs.
    radius = dim["radius"]
    if not np.isfinite(radius) or radius < 4 or np.linalg.norm(np.subtract(dim["left"], dim["right"])) <= radius * 2:
        raise ValueError("Missing or overlapping receivers")
    y, x = np.indices(a[0].shape[:2])
    for side in ("left", "right"):
        u, v = dim[side]
        if np.linalg.norm(np.subtract(full[side], dim[side])) >= 0.25:
            raise ValueError("Contact projections do not match")
        if min(u, v, dim["frame"][0] - u, dim["frame"][1] - v) < radius:
            raise ValueError("Truncated contact")
        area = (x + 0.5 - u) ** 2 + (y + 0.5 - v) ** 2 <= radius**2
        checks[side + " original"] = np.max(np.abs(a[0][area] - b[0][area])) <= 2
        changes = [after[area] - before[area] for before, after in (a, b)]
        gain = [delta.max(axis=1).clip(min=0) for delta in changes]
        count = [np.count_nonzero(delta > 12) for delta in gain]
        peak = [np.abs(delta).max() for delta in changes]
        energy = [delta.sum() for delta in gain]
        print(side, "centre", np.round([u, v], 2), "radius", round(radius, 2),
              "pixels", area.sum(), "changed", *count, "peak", *peak, "sum", *energy)
        if side == "left":
            checks["normal contact"] = count[0] > 0.10 * area.sum()
            checks["remaining contact"] = count[1] >= max(3, 0.005 * area.sum())
            checks["area drops"] = count[1] < 0.55 * count[0]
            checks["contrast drops"] = peak[1] < peak[0] and energy[1] < energy[0] * 0.40
        else:
            checks["unstruck twin"] = max(peak) < 3
    failures = [name for name, ok in checks.items() if not ok]
    print(f'STRIKE_PAIR_RESULT tier={full["tier"]} checks={len(checks)} failures={len(failures)}')
    if failures:
        raise SystemExit(", ".join(failures))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("normal", type=Path)
    parser.add_argument("reduced", type=Path)
    args = parser.parse_args()
    compare(args.normal, args.reduced)
