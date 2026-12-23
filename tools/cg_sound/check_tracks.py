#!/usr/bin/env python3
"""Read-only turnover check. The standard library suffices after integration."""
from __future__ import annotations

import argparse
import json
import wave
from pathlib import Path

from audit import RATE, ROOT, VERSION, require, sha

GRAVEFARE = ROOT / "docs/execution/CG-1223/GRAVEFARE"
EASTGATE = GRAVEFARE / "SC05/E11/v001"
PROLOGUE = GRAVEFARE / "SC00/Prologue/v001"


def clip(version: Path, stem: str, first: int, samples: int) -> bytes:
    with wave.open(str(version / "master/stems" / (stem+".wav")), "rb") as reader:
        reader.setpos(first)
        raw = reader.readframes(samples)
        require(len(raw) == samples*6, f"Short read in {version.name}/{stem}")
        return raw


def validate(version: Path, manual: Path, samples: int, wav_count: int) -> tuple[int, int]:
    stamp = json.loads((version/"review/audio/local_print.json").read_text())
    asset, = stamp["assets"].values()
    require(asset["final_path"] == (version/"master/stems/mix.wav").relative_to(ROOT).as_posix()
            and sha(ROOT/asset["final_path"]) == asset["sha256"], "Stale mix pointer")
    hashes = stamp["delivery_sha256"]
    observed = 0
    for name, expected in hashes.items():
        path = version/name
        require(path.resolve().is_relative_to(version) and sha(path) == expected, f"Stale {path}")
        if path.suffix == ".wav":
            with wave.open(str(path), "rb") as reader:
                require(reader.getparams()[:4] == (2, 3, RATE, samples), f"Changed WAVE {name}")
            observed += 1
        elif path.suffix in (".json", ".csv", ".srt"):
            require(not any(x in path.read_text() for x in ("/Users/", "/private/tmp/", "tmp/wt/")),
                    f"Machine-specific reference {name}")
    require(observed == wav_count, "Track count mismatch")
    inputs = json.loads((version/"source/audio/inputs.json").read_text())
    for name, expected in inputs["manual_shots_sha256"].items():
        require(sha(manual/"shots"/name) == expected, f"Changed shot table {name}")
    for name, expected in inputs["project_files_sha256"].items():
        require(sha(ROOT/name) == expected, f"Changed project source {name}")
    return len(hashes), len(inputs["project_files_sha256"])


def main(manual: Path) -> None:
    e11 = validate(EASTGATE, manual, 91200, 2)
    opening = validate(PROLOGUE, manual, 3062400, 17)
    previous = json.loads((VERSION/"review/audio/local_print.json").read_text())["delivery_sha256"]
    for name, expected in previous.items():
        require(sha(VERSION/name) == expected, f"Prior P15 changed {name}")
    require(clip(EASTGATE, "mix", 0, 91200) == clip(VERSION, "knocks", 120000, 91200)
            == clip(PROLOGUE, "knocks", 2572800, 91200), "Unmatched contact response")
    for stem in ("dialogue_dry", "dialogue_wet", "knocks", "mix", "music", "environment"):
        margin = 384 if stem in ("mix", "music", "environment") else 0
        count = 235200 - 2*margin
        require(clip(PROLOGUE, stem, 2452800+margin, count) == clip(VERSION, stem, margin, count),
                f"P15 audio discontinuity in {stem}")
    print(f"CG_TRACKS_FILES E11={e11[0]} sources={e11[1]} Prologue={opening[0]} "
          f"sources={opening[1]} P15={len(previous)} matched_samples_per_channel=91200 failures=0")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--manual", type=Path, required=True)
    main(parser.parse_args().manual)
