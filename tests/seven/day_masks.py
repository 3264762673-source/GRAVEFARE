"""Measure the same visible pressure fittings under each material treatment."""

import argparse
import json
from pathlib import Path
import re

import numpy as np
from PIL import Image


def pairs(folder):
    result = json.loads((folder / "result.json").read_text())
    data = result["data"]
    log = (folder / "run.log").read_text()
    marker = f'DAY_MASKS_RESULT checks={data["passes"]} failures=0'
    if not result["ok"] or not data["passes"] or data["failures"] or marker not in log:
        raise ValueError(f"Incomplete capture in {folder}")
    if re.search(r"WARNING:|ERROR:|leak|CHECK FAILED", log):
        raise ValueError(f"Engine diagnostics in {folder}")
    if not data["pictures"] or data["size"] != [844, 390]:
        raise ValueError("Expected 844 by 390 photos")
    expected = {
        f"c{level}_{role}"
        for level in (1, 2)
        for role in ("xeno", "elite", "bloater", "spitter")
    }
    if set(data["stations"]) != expected:
        raise ValueError("Expected all four fittings in each room")
    return sorted(expected)


def measure(root, name):
    def read(suffix):
        path = root / f"{name}_{suffix}.png"
        with Image.open(path) as image:
            if image.size != (844, 390):
                raise ValueError(f"Invalid capture size in {path}")
            return np.asarray(image.convert("RGB"), dtype=np.int16)

    # Black and white use the identical live pin with its aperture closed.
    # Exclude soft edges and hold the surface membership across comparisons.
    area = (read("area") - read("black")).min(axis=2) > 200
    cast = read("cast")[area]
    live = read("new")[area]
    previous = read("old")[area]
    delta = np.abs(live - read("restore")[area])
    covered = np.abs(cast - read("bare")[area]).max(axis=1) > 6
    if not covered.any():
        raise ValueError(f"Empty instrument in {name}")

    def distribution(rgb):
        values = rgb @ [0.2126, 0.7152, 0.0722]
        return np.percentile(values, (10, 50, 90, 99))

    lower = distribution(cast[covered])
    upper = distribution(live[covered])
    geometry = np.count_nonzero(np.abs(cast - previous).max(axis=1) > 10)
    light = np.count_nonzero(np.abs(live - read("shade")[area]).max(axis=1) > 5)
    clipped = np.count_nonzero(live.max(axis=1) >= 252)
    print(
        name, "interior", live.shape[0], "recast", geometry,
        "direct", light, "channel peaks", clipped, "restore", delta.max(),
        "p10/50/90/99", lower.round(1).tolist(), upper.round(1).tolist(),
    )
    checks = {
        "visible fitting": live.shape[0] > 400,
        "visible shape change": geometry > 0,
        "local window response": light > 0,
        "matching restored surface": delta.max() <= 1,
        "dark folds readable": upper[0] > lower[0],
        "retained shading": upper[2] - upper[0] > 24,
        "highlight headroom": upper[3] < 252,
    }
    if name.endswith("_bloater"):
        body = (read("skin_area") - read("skin_black")).min(axis=2) > 200
        if not body.any():
            raise ValueError(f"Empty body in {name}")
        surface = read("skin_after")[body]
        original = distribution(read("skin_before")[body])
        changed = distribution(surface)
        residue = np.abs(surface - read("restore")[body]).max()
        print(
            name, "body", surface.shape[0], "restore", residue, "p10/50/90/99",
            original.round(1).tolist(), changed.round(1).tolist(),
        )
        checks.update({
            "visible skin": surface.shape[0] > 8000,
            "body restored after mask pass": residue <= 1,
            "backlit folds readable": changed[0] > original[0],
            "body midtones lifted": changed[1] > original[1],
            "contact shadows retained": changed[0] < 24,
            "membrane shading": changed[2] - changed[0] > 24,
            "skin highlight headroom": changed[3] < 220,
        })
    return checks


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("folder", type=Path)
    directory = parser.parse_args().folder
    checks = 0
    failures = []
    for name in pairs(directory):
        for label, passed in measure(directory, name).items():
            checks += 1
            if not passed:
                failures.append(f"{name} {label}")
    for reason in failures:
        print("FAILED", reason)
    print(f"DAY_MASKS_PIXELS checks={checks} failures={len(failures)}")
    return int(bool(failures))


if __name__ == "__main__":
    raise SystemExit(main())
