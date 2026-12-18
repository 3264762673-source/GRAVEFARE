"""Compare two fixed relay captures with the lamp present and culled.

Only the two lamp meshes change layers. The hand, HUD, launch and light
must otherwise match. These checks do not measure latency.
"""

import argparse
import json
import math
from pathlib import Path

import numpy as np
from PIL import Image


def require(condition, detail):
    if not condition:
        raise ValueError(detail)


def read(folder, masked):
    result = json.loads((folder / "result.json").read_text(encoding="utf-8"))
    data = result["data"]
    require(result["ok"] and not data["failures"], f"failed run in {folder}")
    require(data["pixels"] and data["mask"] == masked, f"wrong capture mode in {folder}")
    return data


def rgb(folder, index, size):
    path = folder / f"{index:03d}.png"
    with Image.open(path) as image:
        require(image.size == size and image.mode in ("RGB", "RGBA"), f"wrong frame in {path}")
        return np.asarray(image, dtype=np.int16)[:, :, :3]


def compare(live, mask):
    left, right = read(live, False), read(mask, True)
    for key in ("chapter", "profile", "rate", "events", "rows"):
        require(left[key] == right[key], f"different {key} in paired runs")
    starts = [e["frame"] for e in left["events"] if e["key"] == "released"]
    require(len(starts) == 1 and starts[0] > 0, "expected one release after a hold")
    start = starts[0]
    width, height = size = tuple(left["profile"]["size"])
    yy, xx = np.ogrid[:height, :width]
    # Bound the comparison around the projected lamp. Extra room covers
    # the scaled hand on a wide lens and the closest edge of the near rim.
    fov = min(63.0, left["profile"]["fov"])
    focal = 0.5 * height / math.tan(math.radians(fov / 2))
    counts = []
    for index, row in enumerate(left["rows"][: start + 10]):
        require(row["frame"] == index and row["take"] == 0, "discontinuous capture")
        x, y = row["xy"]
        radius = 0.18 * focal / row["distance"]
        near = (xx - x) ** 2 + (yy - y) ** 2 <= radius**2
        delta = np.abs(rgb(live, index, size) - rgb(mask, index, size))
        changed = delta.max(axis=2) >= 25
        require(not np.any(changed & ~near), f"unrelated changes at frame {index}")
        counts.append(int(np.count_nonzero(changed)))
    require(len(counts) == start + 10, "missing captured frames")
    early = math.ceil(left["rate"] / 15)
    require(0 < early <= 10, "use 15 to 150 Hz")
    report = {
        "chapter": left["chapter"],
        "hz": left["rate"],
        "hold": counts[:start],
        "flight": counts[start:],
        "early_flight_min": min(counts[start : start + early]),
    }
    print(json.dumps(report))
    require(counts[0] >= height**2 * 0.0025, "missing first preview")
    require(report["early_flight_min"] >= height**2 * 0.0015, "lamp obscured after release")
    print(f"DAY_CAST_PIXELS_RESULT frames={len(counts)} failures=0")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("live", type=Path)
    parser.add_argument("mask", type=Path)
    args = parser.parse_args()
    compare(args.live, args.mask)
