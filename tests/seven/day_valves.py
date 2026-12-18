"""Check local glare and the two states of the recessed valve lights."""

import argparse
import json
from pathlib import Path
import re

import numpy as np
from PIL import Image


def capture(folder):
    result = json.loads((folder / "result.json").read_text())
    data = result["data"]
    log = (folder / "run.log").read_text()
    marker = f'DAY_VALVES_RESULT checks={data["passes"]} failures=0'
    if not result["ok"] or not data["passes"] or data["failures"] or marker not in log:
        raise ValueError(f"Failed capture in {folder}")
    if not data["pictures"] or re.search(r"WARNING:|ERROR:|leak|CHECK FAILED", log):
        raise ValueError(f"No clean image run in {folder}")
    if data["size"] != [844, 390] or len(data["stations"]) != 8:
        raise ValueError("Expected eight 844 by 390 capture pairs")
    return data


def sample(folder, stem, region):
    with Image.open(folder / (stem + ".png")) as image:
        if image.size != (844, 390):
            raise ValueError("Unexpected image size")
        rgb = np.asarray(image.convert("RGB").crop(region), dtype=np.int16)
    r, g, b = np.moveaxis(rgb, 2, 0)
    amber = np.count_nonzero((r - b > 66) & (r > 135) & (g > 75))
    cyan = np.count_nonzero((b - r > 60) & (b > 132) & (g > 103))
    clips = np.count_nonzero(rgb.max(2) > 249)
    luma = rgb @ [0.2126, 0.7152, 0.0722]
    percentiles = np.percentile(luma, [10, 50, 90, 99])
    print(stem, "p10/50/90/99", percentiles.round(1).tolist(), "peaks", clips,
          "amber", amber, "cyan", cyan)
    return percentiles, clips, amber, cyan


def compare(folder, side, stations):
    def pair(name, region):
        stem = f"{side}_{name}_"
        return [sample(folder, stem + variant, region) for variant in ("old", "new")]

    # Coordinates are in the original unscaled viewport. This crop includes
    # part of the brass trim on the upper deck, so compare the two states.
    port = (313, 301, 358, 325)
    before, idle = pair("walk", port)
    after, open_port = pair("done", port)
    base, foot = pair("foot", (239, 291, 354, 336))
    old, dial = pair("gauge", (392, 161, 450, 224))
    p10, p50, p90, _ = dial[0]
    return {
        "same approach": stations[side + "_walk"]["eye"] == stations[side + "_done"]["eye"],
        "standby signal": idle[2] > open_port[2] + 35,
        "open signal": open_port[3] > idle[3] + 32,
        "standby peaks": idle[1] < before[1] * 0.05,
        "open peaks": open_port[1] < after[1] * 0.05,
        "base peaks": foot[1] < 10 and foot[0][3] < base[0][3] - 20,
        "base shadows": 10 < foot[0][0] < foot[0][1] - 8,
        "dial peaks": dial[1] < 10 and 130 < p50 < old[0][1] - 20,
        "dial contrast": p90 - p10 > 65,
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("folder", type=Path)
    folder = parser.parse_args().folder
    data = capture(folder)
    failures = []
    count = 0
    for side in ("low", "high"):
        for label, ok in compare(folder, side, data["stations"]).items():
            count += 1
            if not ok:
                failures.append(f"{side} {label}")
    for label in failures:
        print("FAILED", label)
    print(f"DAY_VALVES_PIXELS checks={count} failures={len(failures)}")
    return int(bool(failures))


if __name__ == "__main__":
    raise SystemExit(main())
