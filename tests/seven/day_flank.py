"""Compare two matched HUD draws with and without the incoming arcs."""
import argparse
import json
import math
from pathlib import Path
import re

import numpy as np
from PIL import Image


def read(folder):
    doc = json.loads((folder / "result.json").read_text())
    run = doc["data"]
    log = (folder / "run.log").read_text()
    if not doc["ok"] or run["failures"] or not run["passes"] or run["timed"]:
        raise ValueError(f"Invalid capture in {folder}")
    if f'DAY_WAKE_RESULT checks={run["passes"]} failures=0' not in log:
        raise ValueError(f"Missing marker in {folder}")
    if re.search(r"ERROR:|WARNING:|leak|CHECK FAILED", log):
        raise ValueError(f"Engine diagnostics in {folder}")
    if set(run["series"]) != {"first_L", "first_R", "last_L", "last_R"}:
        raise ValueError(f"Missing mirrored pass in {folder}")
    for take in run["series"].values():
        frames = take["frames"]
        if frames[0]["age"] > .019 or frames[-1]["age"] < .599:
            raise ValueError(f"Incomplete trace in {folder}")
        if not frames[0]["arcs"] or frames[-1]["arcs"]:
            raise ValueError(f"Missing onset or stale cue in {folder}")
    return run


def load_frame(folder, key, shape):
    with Image.open(folder / (key + ".png")) as img:
        if img.size != shape:
            raise ValueError(f"Wrong frame size in {folder}/{key}")
        return np.array(img.convert("RGB"), dtype=np.int16)


def measurement(frame, image, bare, dx, dy, radius, protected, free):
    # The blank view has the complete scan, damage edges, vitals and camera.
    # Reject any appreciable new signal in the sight or after retirement.
    mask = np.abs(image - bare).sum(axis=2) >= 3 * 16
    if mask[protected].any() or (not frame["arcs"] and mask.any()):
        raise ValueError(f'Unexpected sight, control or tail signal in {frame["name"]}')
    red, green, blue = (image[:, :, i] for i in range(3))
    cold = (green - red > 30) & (blue > 128)
    warm = (red - blue > 30) & (red > 130)
    for index, arc in enumerate(frame["arcs"]):
        theta = arc["theta"]
        along = dx * math.cos(theta) + dy * math.sin(theta)
        # These two directions are 137 degrees apart. Their sectors are disjoint.
        area = mask & (along > radius * .65)
        accent = area & (warm | cold)
        total = int(accent.sum())
        shown = int((accent & free).sum())
        error = None
        y, x = np.nonzero(area)
        if len(x):
            axis = math.atan2(dy[y, 0].mean(), dx[0, x].mean())
            error = round(math.degrees(abs(math.remainder(axis - theta, math.tau))), 2)
        yield {
            "name": frame["name"],
            "side": "break" if index == 0 else "other",
            "ms": round(frame["age"] * 1000, 1),
            "right": math.cos(theta) > 0,
            "colored": total,
            "visible": shown,
            "percent": round(100 * shown / total, 1) if total else None,
            "cold": int((area & cold & free).sum()),
            "error": error,
            "radius": round(float(radius[area].min()), 2) if area.any() else None,
        }


def measure(blank_dir, live_dir):
    before = read(blank_dir)
    data = read(live_dir)
    if not before["blank"] or data["blank"]:
        raise ValueError("Expected one blank and one live layer")
    for key in ("pad", "chapter", "gap", "series", "tier", "viewport", "weight",
                "buttons", "limits", "grip", "strikes"):
        if before[key] != data[key]:
            raise ValueError(f"Mismatched {key} in {live_dir}")
    width, height = [float(k) for k in data["pad"].strip("()").split(",")]
    w, h = [int(k) for k in data["viewport"].strip("()").split(",")]
    y, x = np.ogrid[:h, :w]
    x = (x + .5) * (width / w)
    y = (y + .5) * (height / h)
    dx, dy = x - width / 2, y - height / 2
    radius = np.hypot(dx, dy)
    protected = radius <= min(width, height) * .09
    for rect in data["buttons"].values():
        px, py, bw, bh = map(float, re.findall(r"-?\d+(?:\.\d+)?", rect))
        protected |= (x - px - bw / 2)**2 + (y - py - bh / 2)**2 <= (min(bw, bh) / 2)**2
    gx, gy = [float(k) for k in data["grip"].strip("()").split(",")]
    stick = np.hypot(x - gx, y - gy)
    # The original observation used the project's 82-unit diagnostic disc.
    thumb = data.get("occlusion", 82)
    if before.get("occlusion", 82) != thumb:
        raise ValueError("Changed thumb geometry")
    rows = []
    for take in data["series"].values():
        released = False
        for frame in take["frames"]:
            image = load_frame(live_dir, frame["name"], (w, h))
            bare = load_frame(blank_dir, frame["name"], (w, h))
            hx, hy = frame["hand"]
            free = (np.minimum(np.hypot(x - hx, y - hy), stick) > thumb) | released
            rows.extend(measurement(frame, image, bare, dx, dy, radius, protected, free))
            if frame["age"] >= .23:
                released = True
    return rows


def summary(rows):
    # Count each receiving side once per draw. Later, the authored fade
    # itself can take even an unobstructed stroke below the colour threshold.
    turning_side = [r for r in rows if r["right"] and r["ms"] <= 200]
    if not turning_side:
        raise ValueError("No sampled bearings on the moving hand side")
    return {
        "right_samples_through_200_ms": len(turning_side),
        "below_three_visible_pixels": sum(r["visible"] < 3 for r in turning_side),
        "minimum_visible": min(r["visible"] for r in turning_side),
        "minimum_radius": min(r["radius"] for r in rows if r["radius"] is not None),
        "maximum_axis_error_through_170_ms": max(
            r["error"] for r in rows if r["error"] is not None and r["ms"] <= 170
        ),
    }


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("blank", type=Path)
    parser.add_argument("live", type=Path)
    parser.add_argument("--candidate", type=Path)
    args = parser.parse_args()
    result = {"original": measure(args.blank, args.live)}
    if args.candidate:
        result["candidate"] = measure(args.blank, args.candidate)
    result["summary"] = {tag: summary(rows) for tag, rows in result.items()}
    print(json.dumps(result))
