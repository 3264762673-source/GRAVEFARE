"""Measure and audition real-time field_echo_mix.gd captures from the two routes."""

import argparse
import json
from pathlib import Path

import numpy as np
from scipy.io import wavfile
from scipy.signal import butter, sosfilt, resample_poly
import pyloudnorm as pyln


def db(x):
    return float(20 * np.log10(max(x, 1e-8)))


def true_peak(source):
    # Work in overlapping chunks so a full client mix fits a small host.
    highest = 0.0
    for i in range(0, len(source), 48000):
        block = source[max(0, i - 96) : i + 48096].astype(float)
        highest = max(highest, np.max(np.abs(resample_poly(block, 4, 1, axis=0))))
    return round(db(highest), 2)


def loudness(x, rate):
    if len(x) < 0.4 * rate:
        return None
    value = pyln.Meter(rate).integrated_loudness(x.astype(float))
    return round(float(value), 2) if np.isfinite(value) else None


def voice_margin(voice, fx, rate):
    # Only compare the frequency region occupied by radio speech, when occupied.
    # 200 ms windows, stepped by 50 ms. Exclude syllable gaps and level starts.
    highpass = butter(2, [220, 4500], btype="band", fs=rate, output="sos")

    def window(x):
        y = sosfilt(highpass, x, axis=0)
        energy = np.r_[0, np.cumsum(np.mean(y * y, axis=1))]
        step = round(rate * 0.05)
        return 10 * np.log10(
            1e-12 + (energy[step * 4 :: step] - energy[: -step * 4 : step]) / (step * 4)
        )

    speech = window(voice)
    effects = window(fx)
    live = speech > -32
    if not live.any():
        return {}
    diff = (speech - effects)[live]
    return {
        "ticks": len(diff),
        "sfx_louder": int((diff < 0).sum()),
        "margin_db": np.round(np.percentile(diff, [0, 10, 50]), 2).tolist(),
    }


def audition(path, x, rate):
    # A phone-style mono fold, without normalizing the master.
    clip = resample_poly(x.mean(axis=1), 16000, rate)
    wavfile.write(path, 16000, np.rint(np.clip(clip, -1, 1) * 32767).astype("<i2"))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("folder", type=Path)
    parser.add_argument("--audition", action="store_true")
    args = parser.parse_args()
    folder = args.folder
    payload = json.loads((folder / "result.json").read_text())
    if not payload["ok"]:
        raise ValueError("pilot failed")
    data = payload["data"]
    events = data["events"]
    rate = data["rate"]
    audio = {
        k: np.memmap(folder / (k + ".f32"), dtype="<f4", mode="r", shape=(n, 2))
        for k, n in data["frames"].items()
    }
    if len(set(data["frames"].values())) > 1:
        raise ValueError("capture stems have different lengths")
    gain = data["gain"]
    summary = {
        "rate": rate,
        "peak_accents": data["polyphony"],
        "sections": {},
        "gain_db": gain,
        "voice_tail_db": {},
    }
    failures = []
    for key, x in audio.items():
        summary[key] = {
            "peak_dbtp": true_peak(x),
            "sample_peak": round(db(abs(x).max()), 2),
            "over": int(np.count_nonzero(abs(x) > 1.0)),
        }
        if summary[key]["peak_dbtp"] > -1.0 or summary[key]["over"]:
            failures.append(key + " has insufficient headroom")
    print("mixer", {k: summary[k] for k in audio})
    print("faders", gain)
    heard = set()
    for i, evt in enumerate(events):
        key = evt["event"]
        if args.audition and key.startswith("sound/"):
            label = key.split("/")[1]
            if label not in heard and label in ("dash", "release", "contact"):
                heard.add(label)
                start = max(0, evt["at"] - round(rate * 0.46))
                audition(folder / f"game_{label}.wav", audio["Master"][start : start + rate * 2], rate)
        if key.startswith("cut/") and key != "cut/-1":
            start = evt["at"]
            end = next(e["at"] for e in events[i + 1 :] if e["event"] == "cut/-1")
            cut = key.split("/")[1]
            # Give the mixer two blocks to drain, then check the Voice stem.
            tail = audio["Voice"][end + round(0.12 * rate) : end + round(0.45 * rate)]
            if len(tail) < 0.3 * rate:
                failures.append(f"missing post-roll on {cut}")
            else:
                tail_peak = round(db(np.max(np.abs(tail))), 2)
                summary["voice_tail_db"][cut] = tail_peak
                if tail_peak > -60:
                    failures.append(f"voice tail on {cut}")
            for mode, stop in [("all", end), ("lead", min(end, start + 2 * rate))]:
                take = {k: x[start:stop] for k, x in audio.items()}
                metrics = {k: loudness(x, rate) for k, x in take.items()}
                # Report stem loudness at the taps. For the comparison, account for
                # each stem's downstream player volume as well.
                margin = voice_margin(
                    take["Voice"] * 10 ** (gain["Voice"] / 20),
                    take["SFX"] * 10 ** (gain["SFX"] / 20),
                    rate,
                )
                metrics.update(margin)
                if not margin or margin["sfx_louder"] > margin["ticks"] * 0.06:
                    failures.append(f"radio masked on {cut} {mode}")
                summary["sections"][cut + "_" + mode] = metrics
                print(cut, mode, metrics)
            if args.audition:
                v = audio["Master"][start : min(end, start + round(5.4 * rate))]
                audition(folder / f"take_{cut}.wav", v, rate)
    if len(summary["sections"]) != 8:
        failures.append("expected four complete story scenes")
    summary["failures"] = failures
    print("voice tails", summary["voice_tail_db"])
    (folder / "mix.json").write_text(json.dumps(summary, indent=2) + "\n")
    if failures:
        raise ValueError("; ".join(failures))
    print("FIELD_ECHO_ANALYSIS_RESULT sections=8 failures=0")


if __name__ == "__main__":
    main()
