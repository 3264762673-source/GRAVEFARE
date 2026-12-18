"""Measure the same region in matching rendered PNG frames, without modifying them."""

import argparse
import json
from pathlib import Path

import cv2
import numpy as np
from PIL import Image


def measure(path: Path) -> dict:
    with Image.open(path) as im:
        w, h = im.size
        data = np.asarray(im.convert("L"))[
            round(0.20 * h) : round(0.65 * h), round(0.25 * w) : round(0.67 * w)
        ]
    if min(data.shape) < 3:
        raise ValueError(f"Frame too small: {path}")
    return {
        "size": [w, h],
        "luma": round(float(data.mean()), 2),
        "dark_pct": round(float((data < 20).mean()) * 100, 2),
        "bright_pct": round(float((data > 242).mean()) * 100, 2),
        "edge_pct": round(float((cv2.Canny(data, 45, 110) > 0).mean()) * 100, 2),
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("baseline", type=Path)
    parser.add_argument("candidate", nargs="?", type=Path)
    parser.add_argument("--pattern", default="*.png")
    args = parser.parse_args()
    report = {}
    for path in sorted(args.baseline.glob(args.pattern)):
        row = {"baseline": measure(path)}
        if args.candidate:
            row["candidate"] = measure(args.candidate / path.name)
            if row["baseline"]["size"] != row["candidate"]["size"]:
                raise ValueError(f"Viewport mismatch: {path.name}")
        report[path.name] = row
    if not report:
        parser.error("no baseline frames")
    print(json.dumps(report, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
