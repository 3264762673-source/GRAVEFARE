"""Check the radio shot against its own empty window and an optional prior capture."""

import argparse
from collections import defaultdict
from pathlib import Path

import numpy as np
from PIL import Image

from day_exposure import check, report

SIZES = ((844, 390), (960, 540), (800, 600), (960, 400))
PERCENT = (42, 53, 54, 62, 69, 81, 90, 95, 42, 81)


def measure(directory, row, size):
    def read(kind):
        with Image.open(directory / f"{kind}_{row['frame']}.png") as png:
            check(png.size == size and png.mode in ("RGB", "RGBA"), "unexpected frame")
            return np.asarray(png, dtype=np.int16)[:, :, :3]

    w, h = size
    cab, bare = read("cab"), read("bare")
    x, y = row["face"]
    yy, xx = np.ogrid[:h, :w]
    radius = 0.078 * h
    check(radius < x < w - radius and radius < y < h - radius, "driver out of view")
    disk = (xx - x) ** 2 + (yy - y) ** 2 < radius ** 2
    mask = np.abs(cab - bare).max(axis=2) > 10
    torso = mask[int(0.17 * h):int(0.7 * h)]
    amount = torso.sum() / h ** 2
    center = np.nonzero(torso)[1].mean() / w
    glint = (cab[:, :, 2] > 190) & (cab[:, :, 1] > 160) & (cab[:, :, 0] < 140)
    return mask[disk].mean(), amount, center, (glint & mask).sum()


def verify(current, previous):
    live = report(current)
    old = report(previous) if previous else None
    if old:
        for key in ("aa", "scale", "tier", "viewport"):
            check(old[key] == live[key], key)
    count = len(SIZES) * len(PERCENT)
    check(len(live["frames"]) == count and (not old or len(old["frames"]) == count), "coverage")
    print(live["tier"], "size / worst driver overlap / min actor area / min cyan / prior overlap")
    for i, size in enumerate(SIZES):
        seen = defaultdict(list)
        previous_occlusion = []
        for n, percent in enumerate(PERCENT):
            k = i * len(PERCENT) + n
            row = live["frames"][k]
            key = "%dx%d_%02d" % (*size, n)
            check(row["frame"] == key and row["percent"] == percent, key + " order")
            check((row["fov"] < 30) == (percent >= 54), key + " lens")
            values = measure(current, row, size)
            overlap, area, center, cyan = values
            if old:
                control = old["frames"][k]
                for field in ("frame", "percent", "fov", "lens", "jaw", "face"):
                    check(control[field] == row[field], key + " changed " + field)
                if percent < 54:
                    check(control["pose"] == row["pose"], key + " approach pose")
                else:
                    before = measure(previous, control, size)
                    check(before[0] > 0.50 and area > before[1] * 0.84, key + " matched subject")
                    previous_occlusion.append(before[0])
            if percent >= 54:
                check(overlap < 0.005, key + " foreground obscures cab")
                check(0.20 < center < 0.42 and area > 0.22 and cyan > 20, key + " hero")
            else:
                check(center > 0.55, key + " approach")
            if seen[percent]:
                first = seen[percent][0]
                check(abs(area - first[1]) < 0.01 and abs(center - first[2]) < 0.01, key + " replay")
            seen[percent].append(values)
        close = [stats for mark, rows in seen.items() if mark >= 54 for stats in rows]
        earlier = [round(float(f(previous_occlusion)), 4) for f in (min, max)] if old else None
        print(size, max(r[0] for r in close), round(min(r[1] for r in close), 4),
              min(r[3] for r in close), earlier)
    print(f"CAB_FRAMING_RESULT sizes={len(SIZES)} poses={count} failures=0")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("current", type=Path)
    parser.add_argument("--baseline", type=Path)
    args = parser.parse_args()
    verify(args.current, args.baseline)
