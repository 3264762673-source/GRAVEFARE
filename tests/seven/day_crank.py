"""Measure the installed case and the two live lamp signals on real frames."""

import argparse
import json
from pathlib import Path

import numpy as np
from PIL import Image


def evaluate(folder):
    report = json.loads((folder / "result.json").read_text())
    data = report["data"]
    log = (folder / "run.log").read_text()
    marker = f'DAY_CRANK_RESULT checks={data["passes"]} failures=0'
    if not (data["pictures"] and report["ok"] and data["passes"] > 0 and marker in log.splitlines()):
        raise ValueError(f"No complete capture at {folder}")
    if data["failures"] or any(k in log for k in ("WARNING:", "ERROR:", "leak", "CHECK FAILED")):
        raise ValueError("Engine diagnostics during capture")
    views = {"front", "stop", "side", "west"}
    if set(data["stations"]) != views or data["faces"] != [540, 5032]:
        raise ValueError("Unexpected instrument or missing view")

    def read(name):
        with Image.open(folder / (name + ".png")) as img:
            if img.size != (844, 390):
                raise ValueError("Expected an unscaled game capture")
            return np.asarray(img.convert("RGB"), dtype=np.int16)

    checks = {}
    for label in sorted(views):
        old, iron, new, dark, bright, restore = [
            read(label + "_" + key) for key in ("old", "cast", "new", "dark", "bright", "restore")
        ]
        # The combined casting includes the guard and the fixed shaft bearing.
        # The foreground hand, glass and the animated brass ring are excluded.
        mask = (bright - dark).min(axis=2) > 160
        if not mask.any():
            raise ValueError("No exposed surface at " + label)
        changed = np.abs(iron[mask] - old[mask]).max(axis=1) > 5
        drift = np.abs(new[mask] - restore[mask]).max(axis=1) > 5
        luma = [0.2126, 0.7152, 0.0722]
        prior = np.percentile(iron[mask] @ luma, [10, 50, 90])
        current = np.percentile(new[mask] @ luma, [10, 50, 90])
        print(label, "visible", mask.sum(), "changed", changed.sum(), "drift", drift.sum(),
              "luma", prior.round(2).tolist(), "to", current.round(2).tolist())
        checks[label + " coverage"] = mask.sum() > 4000 and changed.mean() > .25
        checks[label + " return"] = drift.mean() < .002
        checks[label + " gain"] = 2 < current[1] - prior[1] < 18
        checks[label + " depth"] = current[2] - current[0] > 35 and current[0] < 18

    # Sample the interior of the lens, away from the two vertical ribs.
    # The patch on the housing sits immediately below the lamp.
    for label, channel in (("ready", 0), ("used", 1)):
        before = read(label + "_old")
        after = read(label)
        lens = np.s_[81:106, 405:438]
        cover = np.s_[131:160, 375:470]
        old = before[lens][:, :, channel]
        new = after[lens][:, :, channel]
        prior = before[cover][:, :, channel].mean()
        current = after[cover][:, :, channel].mean()
        ramp = np.percentile(new, [10, 50, 90])
        others = np.delete(after[lens], channel, axis=2)
        print(label, "lens", np.median(old), "to", ramp.round(1).tolist(),
              "cover", round(prior, 1), "to", round(current, 1))
        checks[label + " signal"] = np.median(new) > np.median(others.max(axis=2)) + 60
        checks[label + " highlight"] = 110 < ramp[1] < np.median(old) - 12
        checks[label + " volume"] = ramp[2] - ramp[0] > 18
        checks[label + " spill"] = current < .85 * prior
        checks[label + " clipping"] = (after.max(axis=2) >= 245).sum() < (before.max(axis=2) >= 245).sum()
    missing = [key for key, value in checks.items() if not value]
    for key in missing:
        print("FAILED", key)
    print(f"DAY_CRANK_PIXELS checks={len(checks)} failures={len(missing)}")
    return int(bool(missing))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("folder", type=Path)
    raise SystemExit(evaluate(parser.parse_args().folder))
