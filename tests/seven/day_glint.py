"""Compare the first picture of a paired flash at identical presented ages."""
import argparse
import json
from pathlib import Path

import numpy as np

from day_crush import bright, metadata, read, signature


def warmth(frame):
    red, green, blue = frame[199:305, 284:512].transpose(2, 0, 1)
    return int(((red > 229) & (green > 122) & (green < 221) & (blue < 182)).sum())


def compare(original, candidate):
    a, b = metadata(original), metadata(candidate)
    if signature(a) != signature(b):
        raise ValueError("Movement or timing changed")
    for key in ("mode", "stats", "outcome", "hit"):
        if a.get(key) != b.get(key):
            raise ValueError(f"Mismatched {key}")
    index = a["control"]["pulse"]
    if index < 0:
        raise ValueError("Missing relay")
    x, y = a["motion"][index], b["motion"][index]
    for key in ("wrist", "elbow", "display", "kick", "touch", "lamp", "energy", "halo"):
        if x[key] != y[key]:
            raise ValueError(f"Mismatched {key} in first pulse frame")
    name = f"f{index:02d}.png"
    frames = [read(folder / name) for folder in (original, candidate)]
    return mask_report(name, x["display"], frames)


def bracket(folder):
    data = metadata(folder)
    age, number = data["bracket"]
    first, previous, last = [read(folder / f"{name}.png") for name in ("after", "before", "repeat")]
    if not np.array_equal(first, last):
        raise ValueError("Repeated image changed")
    if age != data["motion"][number]["display"] or number != data["control"]["pulse"]:
        raise ValueError("Exposure did not hold the first pulse")
    return mask_report(folder.name, age, [previous, first])


def mask_report(name, age, frames):
    delta = np.abs(frames[0] - frames[1]).sum(axis=2)
    changed = delta >= 3 * 16
    coords = np.argwhere(changed)
    height, width = changed.shape
    rows, columns = np.ogrid[:height, :width]
    radius = np.hypot(columns + .5 - width / 2, rows + .5 - height / 2)
    disc = radius <= height * .09
    return {
        "name": name, "age": age,
        "bright": [bright(frame) for frame in frames],
        "warm": [warmth(frame) for frame in frames],
        "changed": len(coords),
        "outside": len(coords) - int(changed[199:305, 284:512].sum()),
        "sight": int(changed[182:209, 409:436].sum()),
        "disc": int(changed[disc].sum()),
        "disc_bright": [int(np.all(f[disc] >= (236, 221, 185), axis=1).sum()) for f in frames],
        "bounds_yx": [coords.min(0).tolist(), coords.max(0).tolist()] if len(coords) else [],
    }


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("original", type=Path)
    parser.add_argument("candidate", type=Path, nargs="?", help="Omit for a held three-picture bracket")
    args = parser.parse_args()
    print(json.dumps(compare(args.original, args.candidate) if args.candidate else bracket(args.original)))
