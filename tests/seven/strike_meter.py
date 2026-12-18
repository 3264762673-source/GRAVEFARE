"""Inspect strike_layers.gd stereo captures from the chapter limiter.

Use --baseline on the pre-change capture. Run without it for the current
acceptance gates. No inputs are written and no playback device is required.
"""
import argparse
import json
from pathlib import Path
import re
import sys

import numpy as np
from scipy import signal
from scipy.io import wavfile

from shift_audio import HAND, band, check, load, peak, receipt, rms

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))
from tools.seven.strike_plate import RATE, contact  # noqa: E402

FIXED = {
    "air", "metal35", "metal65", "metal85", "metal99", "metal120",
    "soft35", "soft85", "soft120", "wall85", "muted85", "lite85",
}
BLAST = {"blast35", "blast120", "blast_pair"}
CUTS = {"miss", "plate", "soft", "crowd", "execute"}


def source():
    """The cut uses the old spatial gain and tuning. Check all three pitches."""
    path = HAND / "cut_plate.wav"
    rate, x = wavfile.read(path)
    check(rate == RATE and x.ndim == 1 and x.dtype == np.int16, "dry mono PCM")
    check(np.array_equal(x, contact()), "deterministic plate")
    check(path.stat().st_size < 18000, "plate budget")
    for rate in (44100, 48000):
        for ratio in (1.0, 0.956, 1.046):
            old, new = [load(HAND / item, rate, 1.28 * ratio)
                        for item in ("copper.wav", "cut_plate.wav")]
            shoulder = slice(0, round(rate * 0.04))
            teeth = slice(round(rate * 0.052), round(rate * 0.14))
            body, ring = [
                rms(band(new, rate, lo, hi)[area]) - rms(band(old, rate, lo, hi)[area])
                for lo, hi, area in ((200, 550, shoulder), (820, 2500, teeth))
            ]
            check(abs(body) < 1.5 and ring > 4.0, "spectral balance")
            check(peak(new) < peak(old) - 2.0, "lower sample peak")
            print(f"{rate} Hz x{ratio:.3f} low {body:+.2f} dB catch {ring:+.2f} dB "
                  f"peak {peak(new):.2f} dBTP")
    print("STRIKE_SOURCE_RESULT cases=6 failures=0")


def match_contact(mono, rate, event, source_name):
    """Find the scrape or release in the mix after the committed hit."""
    if source_name == "unclamp.wav":
        start, end = round(rate * 0.070), round(rate * 0.292)
        low, high = 220, 4500
    else:
        start, end = round(rate * 0.030), round(rate * 0.164)
        low, high = 820, 2500
    raw = load(HAND / source_name, rate, event["pitch"])
    stamp = int(event["frame"]) + start
    ref = band(raw, rate, low, high)[start:end]
    data = band(mono, rate, low, high)
    dots = signal.correlate(data, ref, mode="valid", method="fft")
    at = stamp + int(np.argmax(dots[stamp:stamp+round(0.11 * rate)]))
    clip = data[at:at + len(ref)]
    return {
        "gain": round(float(dots[at] / np.dot(ref, ref)), 4),
        "shape": round(float(np.corrcoef(clip, ref)[0, 1]), 4),
        "ms": round((at - stamp) * 1000 / rate, 2),
    }


def repeated(names):
    return sum(len(set(names[i:i+3])) != 3 for i in range(0, len(names)-2, 3))


def review(folder, baseline):
    result = json.loads((folder / "result.json").read_text())
    data = result["data"]
    log = (folder / "test.log").read_text()
    check(result["ok"] and not data["failures"], "engine result")
    check(f"STRIKE_LAYERS_RESULT checks={data['passes']} failures=0" in log, "marker")
    check(not re.search(r"ERROR:|WARNING:|leaked", log), "inspect engine log")
    rate = int(data["rate"])
    check(set(data["takes"]) == FIXED | BLAST | CUTS | {"burst"}, "capture inventory")
    cases = {}
    print(f"{folder.name} chapter={data['chapter']} rate={rate} {data['tier']}")
    for name, take in data["takes"].items():
        x = np.fromfile(folder / f"{name}.f32", "<f4").astype(float).reshape(-1, 2)
        check(len(x) == take["frames"] and np.isfinite(x).all(), name + " stereo frames")
        mono = x.mean(axis=1)
        row = cases[name] = {"peak": round(float(peak(x)), 3)}
        events = take["events"]
        kinds = [e["kind"] for e in events]
        stamps = {e["kind"]: e["tick"] for e in events}
        if name == "muted85":
            check(np.max(abs(x)) < 0.001 and "dry" not in kinds, "muted contact")
            continue
        check(-49 < row["peak"] < -1, name + " true peak")
        row["fold"] = round(float(np.std(mono) / np.std(x)), 4)
        check(row["fold"] > 0.8, name + " mono")
        row["phone"] = round(float(rms(band(mono, rate))), 3)
        if name in FIXED:
            shape, gain, ms = receipt(x, rate)
            expected = name == "metal120" or (name in {"metal85", "metal99"} and not baseline)
            row.update(receipt=round(shape, 4), gain=round(float(gain), 3), ms=round(float(ms), 2))
            check(("dry" in kinds) == expected, name + " dry slot")
            check((shape > 0.36) == expected, name + " audible confirmation")
            if expected:
                check(-24 < gain < -7 and 52 < ms < 85, name + " confirmation window")
            if name.startswith("metal") and name != "metal120":
                check(kinds.count("hand/metal") == 1 and kinds.count("field/contact") == 1,
                      name + " spatial response")
            if name.startswith("soft"):
                check("cue/hit_flesh_light" in kinds and "hand/metal" not in kinds, name)
            if name == "wall85":
                check("hand/stone" in kinds and "field/contact" not in kinds, "wall")
        if name in CUTS | BLAST | {"burst"}:
            row["tail"] = round(float(rms(x[-rate//5:])), 2)
            check(row["tail"] < -45, name + " release")
        if name == "burst":
            clips = take["rounds"]
            check(len(clips) == take["shots"] == kinds.count("cue/dbs_shot"), "accepted shots")
            check(kinds.count("cue/ak_tail") == kinds.count("hand/snap") == 1, "one tail")
            check(not any(a == b for a, b in zip(clips, clips[1:])), "consecutive repeat")
            row.update(rounds=clips, repeated_groups=repeated(clips))
            check(baseline or not row["repeated_groups"], "refill after all three samples")
        if name in BLAST:
            check(kinds.count("cue/explosion") == kinds.count("cue/blast_big")
                  == (2 if name == "blast_pair" else 1), "blast voices")
        if name in CUTS:
            check(take["hits"] == {"crowd": 6, "miss": 0}.get(name, 1), "targets " + name)
            if name == "execute":
                check(stamps["lock"] < stamps["hit/flesh"] == stamps["field/release"]
                      == stamps["finish"] and take["releases"] == 1, "one resolved release")
                cue = events[kinds.index("field/release")]
                row["release"] = match_contact(mono, rate, cue, "unclamp.wav")
                check(row["release"]["shape"] > 0.30 and row["release"]["gain"] > 0.07,
                      "release in the final mix")
            else:
                check(stamps["swing"] == stamps["hand/wind"] and take["swings"] == 1, "wind")
                check(kinds.count("field/contact") == int(name != "miss"), "first contact")
                if name != "miss":
                    hit = "hit/metal" if name == "plate" else "hit/flesh"
                    check(stamps["swing"] < stamps[hit] == stamps["field/contact"], "true hit")
                    row["hit_ticks"] = stamps[hit] - stamps["swing"]
                    if name == "plate":
                        cue = events[kinds.index("hand/metal")]
                        clip = "copper.wav" if baseline else "cut_plate.wav"
                        check(cue["clip"] == clip and "cue/saw_bite" not in kinds, clip)
                        row["contact"] = match_contact(mono, rate, cue, clip)
                        check(row["contact"]["shape"] > 0.32 and row["contact"]["gain"] > 0.07,
                              name + " spatial match")
                    else:
                        check(kinds.count("cue/melee_crack") == 1, "one local crack")
        if name in ("metal85", "metal99", "metal120", "plate", "burst", "execute"):
            print(name, row)
    check(cases["blast120"]["peak"] < cases["blast35"]["peak"], "far blast recedes")
    check(cases["blast35"]["peak"] < cases["blast_pair"]["peak"], "multiple blasts")
    print(f"STRIKE_METER_RESULT captures={len(cases)} baseline={int(baseline)} failures=0")
    return dict(chapter=data["chapter"], rate=rate, baseline=baseline, cases=cases)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--sources", action="store_true")
    parser.add_argument("--baseline", action="store_true")
    parser.add_argument("capture", type=Path, nargs="?")
    parser.add_argument("--report", type=Path)
    args = parser.parse_args()
    if args.sources:
        source()
    if args.capture:
        report = review(args.capture, args.baseline)
        if args.report:
            with args.report.open("x") as f:
                json.dump(report, f, indent=2)
                f.write("\n")
    elif not args.sources:
        parser.error("choose --sources or a capture")
