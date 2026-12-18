"""Verify English line identity in captured mixes and decoded gameplay video.

No clean stem from the film is required. Match each expected master in a
bounded time window after AAC decoding, then measure offsets independently
of the subtitle file embedded in the video.
"""
from __future__ import annotations

import argparse
import hashlib
import json
from pathlib import Path
import subprocess

import numpy as np
from scipy import signal
from scipy.io import wavfile

ROOT = Path(__file__).resolve().parents[2]
RATE = 24000


def decode(source, ffmpeg):
    pcm = subprocess.check_output([
        ffmpeg, "-nostdin", "-v", "error", "-xerror", "-i", str(source),
        "-map", "0:a:0", "-ac", "1", "-ar", str(RATE), "-f", "f32le", "-",
    ])
    samples = np.frombuffer(pcm, dtype="<f4")
    if not len(samples) or not np.isfinite(samples).all():
        raise ValueError("No usable audio")
    return samples


def match(samples, key, time_ms, *, aligned=False):
    path = ROOT / "audio/rail_english" / (key + ".wav")
    hz, pcm = wavfile.read(path)
    if hz != RATE or pcm.ndim != 1 or pcm.dtype != np.int16:
        raise ValueError(f"Invalid source master {path}")
    src = pcm.astype(np.float64) / 32768.0
    active = np.flatnonzero(np.abs(src) > 0.003)
    first, end = int(active[0]), int(active[-1]) + 1
    src = src[first:end]
    predicted = round(time_ms * 24) + (0 if aligned else first)
    start = max(0, predicted - RATE // 2)
    fragment = samples[start:predicted + len(src) + RATE // 2].astype(np.float64)
    if len(fragment) < len(src):
        raise ValueError(f"Unexpected end before {key}")
    src -= np.mean(src)
    product = signal.correlate(fragment, src, mode="valid", method="fft")
    power = np.cumsum(np.r_[0.0, fragment * fragment])
    energy = power[len(src):] - power[:-len(src)]
    scores = product / np.sqrt(np.maximum(1e-16, energy * np.sum(src * src)))
    peak = int(np.argmax(scores))
    confidence = float(scores[peak])
    offset = (start + peak - predicted) / 24
    return dict(key=key, correlation=round(confidence, 4), offset_ms=round(offset, 2),
                first_ms=round((start + peak) / 24, 2), last_ms=round((start + peak + len(src)) / 24, 2),
                ok=confidence >= 0.65 and abs(offset) < 250)


def video(folder, movie, ffmpeg):
    reel = json.loads((folder / "reel.json").read_text())
    with movie.open("rb") as file:
        if reel["sha256"] != hashlib.file_digest(file, "sha256").hexdigest():
            raise ValueError("This cut does not match the recorded timeline")
    timeline = json.loads((folder / "result.json").read_text())["data"]
    options = json.loads((folder.parent / "summary.json").read_text())["options"]
    cues = reel["lines"]
    if options["lang"] != "en" or [c["key"] for c in cues] != timeline["voices"]:
        raise ValueError("Expected spoken and chapter marks in the same order")
    keys = {c["key"] for c in cues}
    wanted = set(json.loads((ROOT / "tools/field/seven_english.json").read_text()))
    unused = {"steel", "above"} if options["order"] == "high_low" else {"vent", "down"}
    if keys != wanted - unused or len(cues) != 30:
        raise ValueError("Missing dialogue or unexpected route")
    sound = decode(movie, ffmpeg)
    results = [match(sound, c["key"], c["start"]) for c in cues]
    for prev, follow in zip(results, results[1:]):
        if follow["first_ms"] < prev["last_ms"]:
            follow.update(ok=False, overlap=True)
    return results


def mix(folder, ffmpeg):
    cues = json.loads((folder / "matches.json").read_text())
    capture = json.loads((folder / "mix.json").read_text())
    if len(cues) != 32 or capture["errors"]:
        raise ValueError("Need the complete ten-exchange mix audit")
    results = []
    full = folder / "Master.f32"
    source = json.loads((folder / "result.json").read_text())["data"]
    if full.exists():
        pcm = np.memmap(full, dtype="<f4", mode="r").reshape(-1, 2)
        if len(pcm) != source["frames"]["Master"]:
            raise ValueError("Incomplete master capture")
    for section in capture["rows"]:
        lead = 0.0
        if full.exists():
            # The section marker follows the audio drain. Keep the preceding
            # block so a line that begins before that marker remains intact.
            cut = next(s for s in source["sections"] if s["order"] == section["order"])
            rate = source["rate"]
            marker = cut["offset"]["Master"]
            start = max(0, marker - rate // 5)
            lead = 1000 * (marker - start) / rate
            raw = pcm[start:cut["end"]["Master"]].mean(axis=1)
            sound = signal.resample_poly(raw, RATE, rate)
        else:
            sound = decode(folder / (section["title"] + ".wav"), ffmpeg)
        for key, row in cues.items():
            if row["order"] == section["order"]:
                if row["at_ms"] + lead < 0:
                    raise ValueError(f"{key} begins before this excerpt. Use the continuous Master.f32")
                results.append(match(sound, key, row["at_ms"] + lead, aligned=True))
    if len(results) != 32:
        raise ValueError("Missing source lines")
    return results


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("folder", type=Path)
    parser.add_argument("--ffmpeg", default="ffmpeg")
    parser.add_argument("--movie", type=Path)
    opts = parser.parse_args()
    if opts.movie:
        rows = video(opts.folder, opts.movie, opts.ffmpeg)
    else:
        rows = mix(opts.folder, opts.ffmpeg)
    (opts.folder / "decoded_voice.json").write_text(json.dumps(rows, indent=2) + "\n")
    problems = [r for r in rows if not r["ok"]]
    for row in problems:
        print(row)
    print("Minimum correlation", min((r["correlation"], r["key"]) for r in rows))
    print("Largest absolute offset in ms", max((abs(r["offset_ms"]), r["key"]) for r in rows))
    print(f"DECODED_VOICE_RESULT checks={len(rows)} failures={len(problems)}")
    raise SystemExit(int(bool(problems)))
