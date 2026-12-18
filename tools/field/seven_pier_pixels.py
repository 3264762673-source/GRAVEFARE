"""Compare wall returns within one paused capture of a live Foundry cast."""

import argparse
import json
from pathlib import Path

import numpy as np
from PIL import Image

VIEWS = ("play", "bare", "aim", "front", "pillar", "side")
AGES = (18, 35, 80, 140, 224, 450, 600, 1480)
SIZE = (844, 390)


def require(ok, why):
    if not ok:
        raise ValueError(why)


def read(path):
    with Image.open(path) as image:
        require(image.size == SIZE and image.mode in ("RGB", "RGBA"), f"invalid frame {path}")
        return np.asarray(image, dtype=np.int16)[:, :, :3]


def channel_delta(a, b):
    return np.abs(a - b).max(axis=2)


def count(diff):
    return int(np.count_nonzero(diff >= 10))


def measure(folder):
    result = json.loads((folder / "result.json").read_text(encoding="utf-8"))
    d = result["data"]
    require(result["ok"] and not d["failures"] and d["passes"] > 0, "failed capture")
    require(d["paused_only"] and d["chapter"] == 2 and d["targets"] > 0, "wrong scene")
    require(set(d["views"]) == set(VIEWS), "missing viewpoint")
    require(d["trace"] in (["release", "scan", "loss", "pulse"],
                           ["release", "scan", "pulse", "loss"]), "expected a shared fracture")
    require(d["layer"] == (1.0 if d["quiet"] else 0.25), "halo budget")
    require(d["rise"] == (0.0 if d["quiet"] else 1.0), "wrong height")
    summary = {}
    samples = 0
    y, x = np.indices((SIZE[1], SIZE[0]))
    for view in VIEWS:
        def frame(suffix):
            return read(folder / f"{view}_{suffix}.png")

        off = frame("off")
        require(np.array_equal(off, frame("off2")), f"{view} background drift")
        cx, cy = d["views"][view]["cap"]
        centre = (x - cx) ** 2 + (y - cy) ** 2 <= 15 ** 2
        profile = []
        for age in AGES:
            label = f"{view} at {age} ms"
            live = frame(f"{age:04}")
            old = frame(f"prior_{age:04}")
            before = channel_delta(old, off)
            after = channel_delta(live, off)
            delta = channel_delta(live, old)
            if view == "pillar" or age >= 224 or d["quiet"]:
                require(delta.max() <= 1, f"{label} unwanted change")
            if age <= 35:
                if view == "pillar":
                    require(after.max() <= 1, f"{label} direct light behind cover")
                if view in ("aim", "front", "side"):
                    require(count(after) > 100, f"{label} lost open signal")
                if view == "play" and not d["quiet"]:
                    require(count(after) - count(before) > 120, f"{label} faint return")
                    require(count(delta[centre]) == 0, f"{label} light drawn over the arm")
            if view == "play" and not d["quiet"]:
                require(delta.max() <= 42, f"{label} fracture brightness exceeded")
            if age == 140 and view == "pillar":
                require(count(after) > 100, "missing peripheral dust behind cover")
            if age == 1480:
                require(count(after) == 0, f"{label} visible residue at the end")
            profile.append((count(before), count(after), count(delta), int(delta.max())))
            samples += 2
        samples += 2
        summary[view] = profile
    print(json.dumps({"tier": d["tier"], "quiet": d["quiet"], "ages_ms": AGES,
                      "columns": ["prior", "current", "changed", "peak_delta"], "samples": summary}))
    print(f"DAY_PIER_PIXELS_RESULT frames={samples} failures=0")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("folder", type=Path)
    measure(parser.parse_args().folder)
