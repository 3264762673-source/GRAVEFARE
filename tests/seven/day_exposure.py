"""Verify isolated stage lighting or compare uncaptured draw intervals per shot."""

import argparse
import json
from pathlib import Path
import shlex

import numpy as np
from PIL import Image

TAKES = ("flood", "rising", "escape", "dark", "here", "ticket")


def check(test, label):
    if not test:
        raise ValueError(label)


def report(folder, timed=False):
    result = json.loads((folder / "result.json").read_text())
    data = result["data"]
    # The external client runner keeps argv verbatim alongside engine.log.
    if (folder / "args.json").is_file():
        options = json.loads((folder / "args.json").read_text())
        log = (folder / "engine.log").read_text()
    else:
        options = shlex.split((folder / "options").read_text())
        log = (folder / "log").read_text()
    check(result["ok"] and not data["failures"] and data["passes"] > 0, "failed engine result")
    check(not any(k in log for k in ("ERROR:", "WARNING:", "leaked", "CHECK FAILED")), "log")
    markers = ("STAGE_TIMING_RESULT", "SEVEN_GRADE_RESULT")
    check(any(f"{m} checks={data['passes']} failures=0" in log.splitlines() for m in markers),
          "missing result marker")
    check(data["viewport"] == [844, 390] and data["tier"] in ("low", "medium", "high"), "view")
    check(data["scale"] == (0.75 if data["tier"] == "low" else 1.0), "render scale")
    check(options[options.index("--resolution") + 1] == "844x390" and
          options[-1] == data["tier"] and "--disable-vsync" in options, "launch settings")
    if timed:
        check("--fixed-fps" not in options and "--max-fps" not in options, "timing must be uncapped")
    else:
        check(options[options.index("--fixed-fps") + 1] == "60", "pose clock")
    return data


def y(rgb):
    return rgb @ np.array([0.2126, 0.7152, 0.0722], np.float32)


def read(folder, shot, kind):
    with Image.open(folder / f"{shot}_{kind}.png") as image:
        check(image.size == (844, 390), "output size")
        return np.asarray(image, dtype=np.float32)[66:273, :, :3]


def inspect(folder):
    d = report(folder)
    print(folder.name, d["tier"], "samples, near black, P10, median, P90, bright, return, cyan")
    for shot in TAKES:
        before, previous, lamps, current, restored, empty, clean = (
            read(folder, shot, k)
            for k in ("before", "previous", "lamps", "after", "restored", "empty", "clean")
        )
        mask = np.abs(y(before - clean)) > 10.2
        check(mask.sum() > 20000 and abs(int(mask.sum()) - d[shot]["actor_samples"]) < 10, shot)
        check(np.abs(empty - clean).mean() < 0.05, shot + " spill")
        check(np.abs(restored - current).mean() < 0.05, shot + " restore")
        a, b, c = (y(frame)[mask] for frame in (previous, lamps, current))
        shade = (b > 3) & (b < 32)
        lift = (c - b)[shade].mean()
        check(shade.sum() > 500 and 2 < lift < 16, shot + " dark-side lift")
        check(np.count_nonzero(c < b - 2) < 10 and (c - b > 3).sum() > 10000, shot + " return")
        check((c < 12).sum() > 100 and np.percentile(c, 90) - np.percentile(c, 10) > 40,
              shot + " retained contrast")
        if shot in ("escape", "dark"):
            check((c < 12).sum() < 0.70 * (a < 12).sum(), shot + " blocked shadows")
        else:
            check((c > 234.6).sum() < (a > 234.6).sum(), shot + " hot faces")
        rgb = current[mask]
        cyan = np.count_nonzero((rgb[:, 2] > 191) & (rgb[:, 1] > 165) & (rgb[:, 0] < 136))
        check(cyan > 5, shot + " glazing")

        def levels(luma):
            p = np.percentile(luma, [10, 50, 90])
            return "%d/%.1f/%.1f/%.1f/%d" % ((luma < 12).sum(), *p, (luma > 234.6).sum())

        print(shot, int(mask.sum()), levels(a), levels(c), round(float(lift), 2), cyan)
    print("STAGE_EXPOSURE_RESULT takes=6 failures=0")


def cost(control, current):
    before, after = report(control, True), report(current, True)
    for key in ("tier", "aa", "scale", "viewport"):
        check(before[key] == after[key], key)
    print(before["tier"], "draws, triangles and per-shot median / P95 / P99 / max ms")
    for shot in TAKES:
        a, b = before[shot], after[shot]
        check(a["lens"] == b["lens"] and a["actor"] == b["actor"], shot + " pose")
        for row in (a, b):
            for channel in ("calls", "primitives", "us"):
                check(len(row[channel]) == 120 and min(row[channel]) > 0, shot + " samples")
        check(max(a["calls"]) == max(b["calls"]), shot + " draw calls")

        def timing(row):
            values = np.percentile(row["us"], [50, 95, 99, 100], method="higher")
            return "/".join(f"{v / 1000:.3f}" for v in values)

        print(shot, max(b["calls"]), max(a["primitives"]), max(b["primitives"]), timing(a), timing(b))
    print("STAGE_COST_RESULT intervals=1440 failures=0")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("current", type=Path)
    parser.add_argument("--cost-against", type=Path)
    args = parser.parse_args()
    if args.cost_against:
        cost(args.cost_against, args.current)
    else:
        inspect(args.current)
