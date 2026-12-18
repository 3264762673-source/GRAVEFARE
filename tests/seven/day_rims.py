"""Check that the new surfaces are visible through the ironwork in each view."""

import argparse
import json
from pathlib import Path

import numpy as np
from PIL import Image


def evaluate(folder):
    report = json.loads((folder / "result.json").read_text())
    data = report["data"]
    log = (folder / "run.log").read_text()
    marker = f'DAY_RIMS_RESULT checks={data["passes"]} failures=0'
    if not (data["pictures"] and report["ok"] and data["passes"] > 0 and marker in log.splitlines()):
        raise ValueError(f"No complete capture at {folder}")
    if data["failures"] or any(k in log for k in ("WARNING:", "ERROR:", "leak", "CHECK FAILED")):
        raise ValueError("Engine diagnostics during capture")
    names = {"west", "stop", "south", "gate", "north", "return"}
    if set(data["stations"]) != names:
        raise ValueError("Missing station")

    def read(name):
        with Image.open(folder / (name + ".png")) as img:
            if img.size != (844, 390):
                raise ValueError("Expected an unscaled game capture")
            return np.asarray(img.convert("RGB"), dtype=np.int16)

    checks = {}
    for label in sorted(names):
        before, casting, live, dark, bright, restore = [
            read(label + "_" + key) for key in ("old", "cast", "new", "dark", "bright", "restore")
        ]
        # Use only interiors visible with the original deck, lever, collars
        # and braces in place. Steam, lamps and the player's arms lie outside.
        mask = (bright - dark).min(2) > 160
        # Both banks are visible from either side of the gap. Restrict
        # these four views to the near faces below the view centre.
        if label in ("south", "gate", "north", "return"):
            mask[:mask.shape[0] // 2] = False
        changed = np.abs(casting - before).max(2) > 5
        noise = np.abs(live - restore).max(2) > 5
        if not mask.any():
            raise ValueError("No exposed surface at " + label)
        weights = [0.2126, 0.7152, 0.0722]
        luma = live[mask] @ weights
        prior = np.percentile(casting[mask] @ weights, [10, 50, 90])
        region = int(mask.sum())
        modified = int(changed[mask].sum())
        drift = int(noise[mask].sum())
        values = np.percentile(luma, [10, 50, 90])
        print(label, "visible", region, "changed", modified, "drift", drift,
              "luma", prior.round(1).tolist(), "to", values.round(1).tolist())
        if label in ("north", "return", "west", "stop"):
            checks[label + " middle tones"] = 1 < values[1] - prior[1] < 16
            checks[label + " contrast"] = values[2] - values[0] > 10
        else:
            checks[label + " warm bank"] = abs(prior[1] - values[1]) < 2
        checks[label + " coverage"] = region > 1000
        checks[label + " changed"] = modified > 100 and modified > 3 * drift
        checks[label + " restoration"] = drift < 0.05 * region
    failed = [key for key, passed in checks.items() if not passed]
    for key in failed:
        print("FAILED", key)
    print(f"DAY_RIMS_PIXELS checks={len(checks)} failures={len(failed)}")
    return int(bool(failed))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("folder", type=Path)
    raise SystemExit(evaluate(parser.parse_args().folder))
