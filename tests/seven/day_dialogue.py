"""Match all English takes in uninterrupted two-chapter recordings."""

import argparse
import json
from pathlib import Path

import numpy as np
from scipy import signal
from scipy.io import wavfile

from day_routes import LEGEND, ORDERS, ROOT, STEMS, audit, require
from master_track import RATE, match


def read_mix(folder, bus, recording):
    path = folder / (bus + ".f32")
    frames = recording["frames"][bus]
    require(path.stat().st_size == frames * 8, bus + " incomplete stereo capture")
    pcm = np.memmap(path, dtype="<f4", mode="r").reshape(-1, 2)
    require(np.isfinite(pcm).all(), bus + " nonfinite samples")
    peak = float(np.max(np.abs(pcm)))
    require(0 < peak < 1, bus + " silent or clipped")
    return pcm, round(20 * np.log10(peak), 3)


def voice_edges(samples, row):
    """Look for a clipped onset or tail that a whole-line score could conceal."""
    rate, pcm = wavfile.read(ROOT / "audio/rail_english" / (row["key"] + ".wav"))
    require(rate == RATE, "unexpected reference rate")
    pcm = pcm.astype(float) / 32768
    active = np.flatnonzero(np.abs(pcm) > 0.003)
    ref = pcm[active[0]:active[-1] + 1]
    first = round(row["first_ms"] * rate / 1000)
    result = {}
    for edge, at, size in (("head", 0, rate // 4), ("tail", len(ref) - rate // 10, rate // 10)):
        target = ref[at:at + size]
        power = np.dot(target, target)
        fits = []
        # The 24 kHz to device rate conversion can move a consonant by a few samples.
        for delta in range(-16, 17):
            start = first + at + delta
            if start < 0 or start + size > len(samples):
                continue
            window = samples[start:start + size]
            product = np.dot(target, window)
            score = product / np.sqrt(max(1e-16, power * np.dot(window, window)))
            fits.append((float(score), float(product / power), delta))
        require(fits, row["key"] + " incomplete edge")
        score, gain, delta = max(fits)
        result[edge] = {"r": round(score, 4), "gain": round(gain, 4), "shift": delta,
                        "ok": score >= 0.65 and gain >= 0.2}
    return result


def negative_controls(samples, row, at_ms):
    """Mute one end at a time on a private copy around this radio cue."""
    left, right = (round(row[k] * RATE / 1000) for k in ("first_ms", "last_ms"))
    origin = max(0, left - RATE)
    cropped = samples[origin:right + RATE]
    left, right = left - origin, right - origin
    anchor = at_ms - origin * 1000 / RATE
    result = {}
    for side, start, stop in (("head", left - 20, left + RATE // 4 + 100),
                              ("tail", right - RATE // 10 - 100, right + 20)):
        muted = cropped.copy()
        muted[max(0, start):stop] = 0
        found = match(muted, row["key"], anchor)
        whole = bool(found["ok"] and found["correlation"] > 0.80)
        if whole:
            require(not voice_edges(muted, found)[side]["ok"], row["key"] + " missed " + side)
        result[side] = whole
    return result


def check(folder, controls=False):
    (tier, order, _), d, script = audit(folder)
    require(script == STEMS, "record a watch route first")
    rec = d["dialogue"]
    rate = rec["rate"]
    require(rate > 0, "missing mixer rate")
    require([row["level"] for row in rec["maps"]] == d["levels"], "map order changed")
    require([line["key"] for line in rec["lines"]] == d["voices"], "unexpected onsets")
    expected = [0, 5, 7, 9, 12, 20, ORDERS[order], 23, 24]
    labels = [(cut, key) for cut in expected for key in LEGEND[cut].split()]
    require([(row["cut"], row["key"]) for row in rec["lines"]] == labels, "wrong cue")
    report = {}
    for bus in ("Voice", "Master"):
        pcm, peak = read_mix(folder, bus, rec)
        rows = []
        end = 0
        for chapter, segment in enumerate(rec["maps"]):
            start, stop = segment["start"][bus], segment["end"][bus]
            require(start == end and start < stop <= len(pcm), bus + " chapter gap")
            end = stop
            samples = signal.resample_poly(pcm[start:stop].mean(axis=1), RATE, rate)
            previous = 0
            for line in rec["lines"]:
                if (line["cut"] >= 20) != bool(chapter):
                    continue
                anchor = line["at"][bus]
                key = line["key"]
                require(start <= anchor < stop, key + " outside recording")
                at_ms = 1000 * (anchor - start) / rate
                row = match(samples, key, at_ms)
                row["gap_ms"] = round(row["first_ms"] - previous, 2)
                row["tail_ms"] = round(1000 * len(samples) / RATE - row["last_ms"], 2)
                previous = row["last_ms"]
                row["ok"] = bool(row["ok"] and row["gap_ms"] >= 0 and row["tail_ms"] > 0
                                 and (bus != "Voice" or row["correlation"] > 0.80))
                if bus == "Voice":
                    row["edges"] = voice_edges(samples, row)
                    row["ok"] &= all(edge["ok"] for edge in row["edges"].values())
                    if controls and row["ok"]:
                        row["mute_passed_whole"] = negative_controls(samples, row, at_ms)
                rows.append(row)
        require(end == len(pcm) and len(rows) == 30, "incomplete " + bus)
        report[bus] = {"peak_db": float(peak), "lines": rows}
        weakest = min((s["correlation"], s["key"]) for s in rows)
        furthest = max((abs(s["offset_ms"]), s["key"]) for s in rows)
        print(tier, order, bus, "peak dBFS", peak, "min r", weakest, "max ms", furthest)
    (folder / "spoken.json").write_text(json.dumps(report, indent=2) + "\n")
    failures = [(bus, row) for bus, seq in report.items() for row in seq["lines"] if not row["ok"]]
    require(not failures, str(failures))
    if controls:
        muted = [v for row in report["Voice"]["lines"] for v in row["mute_passed_whole"].values()]
        require(len(muted) == 60, "incomplete controls")
        print(f"DAY_MUTED_RESULT rejected={len(muted)} whole_passed={sum(muted)} failures=0")
    return order, set(d["voices"])


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("recordings", type=Path, nargs="+")
    parser.add_argument("--both", action="store_true")
    parser.add_argument("--controls", action="store_true", help="also reject muted heads and tails")
    args = parser.parse_args()
    orders, keys = set(), set()
    for folder in args.recordings:
        branch, voices = check(folder, args.controls)
        require(branch not in orders, "duplicate branch")
        orders.add(branch)
        keys.update(voices)
    if args.both:
        require(orders == set(ORDERS) and len(keys) == 32, "need both routes")
    print(f"DAY_DIALOGUE_RESULT matches={60 * len(orders)} distinct={len(keys)} failures=0")
