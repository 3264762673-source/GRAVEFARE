"""Find the original dialogue takes in the decoded final movies, including both valve choices.

The caption marks are made on a rendered frame. The fit is measured against
the corresponding PCM, including its leading silence, in the released AAC mix.
Correlation is useful for detecting missing or misplaced lines. It cannot
measure intelligibility, a loudspeaker or a player's reaction.
"""

from __future__ import annotations

import argparse
import json
from pathlib import Path
import subprocess
import wave

import numpy as np
from scipy.signal import correlate

if __package__:
    from .greyline_book import ANSWER, ROOT, digest
else:
    from greyline_book import ANSWER, ROOT, digest


def match(track, line):
    filename = ROOT / "audio/rail_dialogue" / (line["key"] + ".wav")
    with wave.open(str(filename), "rb") as f:
        if f.getnchannels() != 1 or f.getsampwidth() != 2 or f.getframerate() != 24000:
            raise ValueError(f"Expected mono PCM16 at 24 kHz for {filename}")
        source = (
            np.frombuffer(f.readframes(f.getnframes()), dtype="<i2").astype("float64")
            / 32768
        )
    left = max(0, (line["start"] - 1100) * 24)
    limit = left + 2200 * 24 + len(source)
    search = track[left:limit]
    if len(search) < len(source):
        raise ValueError(f"Short audio near {filename}")
    corr = correlate(search, source, mode="valid", method="fft")
    offset = left + int(corr.argmax())
    end = offset + len(source)
    quality = float(np.corrcoef(track[offset:end], source)[0, 1])
    timing = offset / 24 - line["start"]
    gap = line["end"] - end / 24
    return dict(
        key=line["key"],
        correlation=round(quality, 4),
        offset_ms=round(timing, 2),
        margin_ms=round(gap, 2),
        ok=quality > 0.6 and abs(timing) < 125 and gap > 0,
    )


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("out", type=Path)
    parser.add_argument("--ffmpeg", default="ffmpeg")
    parser.add_argument("--release", type=Path, default=ROOT / "export")
    parser.add_argument("--ride", type=Path, default=ANSWER / "through/greyFilm/play")
    parser.add_argument("--pump", type=Path, default=ANSWER / "through/greyPump/play")
    args = parser.parse_args()
    observations = []
    keys = set()
    failures = []
    for name, num in (("ride", 30), ("pump", 14)):
        report = json.loads((getattr(args, name) / "reel.json").read_text())
        path = args.release / report["src"]
        if (
            digest(path) != report["sha256"]
            or report["key"] != name
            or len(report["lines"]) != num
        ):
            raise ValueError(f"Inconsistent release {name}")
        audio = np.frombuffer(
            subprocess.check_output(
                [
                    args.ffmpeg,
                    "-v",
                    "error",
                    "-i",
                    str(path),
                    "-map",
                    "0:a:0",
                    "-ar",
                    "24000",
                    "-ac",
                    "1",
                    "-f",
                    "f32le",
                    "-",
                ]
            ),
            dtype="<f4",
        ).astype("float64")
        rows = [match(audio, line) for line in report["lines"]]
        for row in rows:
            keys.add(row["key"])
            if not row["ok"]:
                failures.append(f"{name} {row['key']}")
        observations.append(dict(name=name, sha256=report["sha256"], rows=rows))
        print(
            name,
            "min_r",
            min(x["correlation"] for x in rows),
            "offset_ms",
            min(x["offset_ms"] for x in rows),
            max(x["offset_ms"] for x in rows),
            "min_margin_ms",
            min(x["margin_ms"] for x in rows),
        )
    if len(keys) != 32:
        failures.append("missing unique takes")
    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_text(
        json.dumps(dict(clips=observations, failures=failures), indent=2) + "\n"
    )
    print(
        f"GREYLINE_VOICE_RESULT matches=44 distinct={len(keys)} failures={len(failures)}"
    )
    if failures:
        raise SystemExit(1)


if __name__ == "__main__":
    main()
