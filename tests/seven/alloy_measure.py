"""Read a rendered alloy_study.gd capture. Work in display code values."""

import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image


def analyse(folder):
    record = json.loads((folder / "result.json").read_text())
    if not record["ok"] or not record["data"]["rendered"]:
        raise ValueError("A clean rendered run is required")
    project = record["data"]["captures"]
    paths = {key: folder / f"{key}.png" for key in project}
    samples = {}
    checks = {}

    def rgb(key):
        with Image.open(paths[key]) as image:
            return np.asarray(image.convert("RGB"), dtype=float) / 255.0

    def y(key):
        return rgb(key) @ [0.2126, 0.7152, 0.0722]

    def stats(image, mask):
        values = image[mask]
        q = np.percentile(values, [5, 50, 95, 99])
        return {
            "mean": float(values.mean()),
            "span": float(q[2] - q[0]),
            "median": float(q[1]),
            "p99": float(q[3]),
            "pixels": int(values.size),
        }

    lit, shade = y("cards"), y("cards_shadow")
    rows, cols = np.ogrid[: lit.shape[0], : lit.shape[1]]
    for name, (x, y0, radius) in project["cards"].items():
        inside = (cols - x) ** 2 + (rows - y0) ** 2 < (0.88 * radius) ** 2
        values = stats(lit, inside)
        values["rise"] = float(np.mean(lit[inside] - shade[inside]))
        values["clipped"] = float(np.mean(np.max(rgb("cards")[inside], axis=1) > 0.986))
        samples[name] = values
        checks[f"{name} reacts to the aperture"] = values["rise"] > 0.004
        checks[f"{name} retains highlights"] = values["clipped"] < 0.05
    checks["porcelain has a gradient"] = samples["White"]["span"] > 0.13
    checks["grey faces separate"] = samples["Grey"]["span"] > 0.045
    checks["visible polished reflection"] = samples["Metal"]["p99"] - samples["Metal"]["median"] > 0.18
    checks["polished mullions retain detail"] = samples["Metal"]["clipped"] < 0.005
    checks["card order"] = samples["White"]["mean"] > samples["Grey"]["mean"] > samples["Dark"]["mean"]

    # The visibility pass covers every solid part of the lock. Black in a
    # metalness pass means paint or rubber and cannot define the silhouette.
    mask = y("occlusion") > 0.33
    band = y("band")
    metal = y("metal")
    wear = y("wear")
    rough = y("rough")
    sunlit = mask & (band > 0.8)
    shaded = mask & (band < 0.02)
    delta = np.abs(y("split") - y("shadow"))
    for name, select in [("light", sunlit), ("shadow", shaded)]:
        samples[name] = stats(delta, select)
        checks[f"both halves present {name}"] = int(select.sum()) > int(mask.sum() * 0.08)
    checks["lit side changes"] = samples["light"]["mean"] > 0.024
    checks["unlit side stays dark"] = samples["shadow"]["mean"] < 0.012
    checks["edge is broken"] = 0.003 < float((wear[mask] > 0.55).mean()) < 0.19
    checks["exposed nicks are metallic"] = float(metal[mask & (wear > 0.7)].mean()) > 0.67
    checks["rubber and enamel differ"] = float(rough[mask].max() - rough[mask].min()) > 0.28
    checks["wear fixed on return"] = float(np.abs(y("wear") - y("wear_0"))[mask].mean()) < 0.012
    samples["split"] = stats(y("split"), mask)
    samples["split"]["clip"] = float(np.mean(np.max(rgb("split")[mask], axis=1) > 0.986))
    checks["casting highlights recover"] = samples["split"]["clip"] < 0.05
    # Resolve the dark rubber ribs regardless of the capture resolution.
    # The right fiducial sits inside the bellows. Stay clear of its frame.
    right_x, right_y = project["split"]["0.76"]
    scale = right_x - project["split"]["0.0"][0]
    joint = (abs(cols - right_x) < scale * 0.30) & (abs(rows - right_y) < scale * 0.25)
    samples["folds"] = stats(y("split"), joint)
    checks["rubber folds survive in shadow"] = samples["folds"]["span"] > 0.038
    peaks = {}
    for key in ["yaw_-32", "yaw_-16", "yaw_0", "yaw_16", "yaw_32"]:
        viewed = y(key)
        skin = y(key.replace("yaw", "wear"))
        left, right = sorted(location[0] for location in project[key].values())[::2]
        peak = np.maximum(0.0, viewed - np.percentile(viewed, 99.5))
        peak *= (skin < 0.55)
        centre = float(np.sum(cols * peak) / max(float(peak.sum()), 0.0001))
        peaks[key] = (centre - left) / (right - left)
    checks["reflection shifts with view"] = max(peaks.values()) - min(peaks.values()) > 0.035
    report = {"display_luma": samples, "relative_highlights": peaks, "checks": checks}
    (folder / "surface_readings.json").write_text(json.dumps(report, indent=2))
    failures = [label for label, passed in checks.items() if not passed]
    for label in failures:
        print("ALLOY_REVIEW_FAILED", label)
    print(f"ALLOY_REVIEW_RESULT checks={len(checks)} failures={len(failures)}")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(analyse(Path(sys.argv[1])))
