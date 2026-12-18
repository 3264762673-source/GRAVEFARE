"""Inspect field audio sources and fresh shift_receipt/shift_returns captures.

With --sources, rebuild both source families in a temporary directory and
exercise the detector with mixed positive/negative controls. Pass one or
more real-time CHECK_OUT directories to check the stereo mixer output.
The 220–4500 Hz fold-down is a listening proxy, not physical device QA.
"""
import argparse
import json
from pathlib import Path
import re
import subprocess
import sys
import tempfile

import numpy as np
from scipy import signal
from scipy.io import wavfile

ROOT = Path(__file__).resolve().parents[2]
HAND = ROOT / "audio/field_sfx"
FIELD = ROOT / "audio/seven_impact"
PLATES = {"tap", "far", "occupied", "cluster"}
OTHER = {"void", "far_wall", "near", "soft", "weak", "break_first", "break_last", "disabled"}
MIX = {"single", "burst", "overlap", "rail", "heavy", "blast", "relay", "muted"}


def check(value, detail):
    if not value:
        raise ValueError(detail)


def load(file, rate, pitch=1.0):
    hz, x = wavfile.read(file)
    check(x.ndim == 1 and x.dtype == np.int16, f"mono PCM {file.name}")
    return signal.resample_poly(x.astype(float) / 32768, rate, round(hz * pitch))


def band(x, rate, low=220, high=4500):
    sos = signal.butter(3, [low, high], fs=rate, btype="bandpass", output="sos")
    return signal.sosfilt(sos, x)


def rms(x):
    return 10 * np.log10(max(float(np.mean(x * x)), 1e-15))


def peak(x):
    oversampled = signal.resample_poly(x, 4, 1, axis=0)
    return 20 * np.log10(max(float(np.max(abs(oversampled))), 1e-8))


def receipt(samples, rate):
    # The fixture holds its listener orientation during a stationary dash or
    # shell break. Regress that panned bed out of the centre before matching
    # the dry note. Retain the original stereo and fold for all level checks.
    mid = samples.mean(axis=1)
    side = samples[:, 0] - samples[:, 1]
    if np.linalg.norm(side) > 0.045 * np.linalg.norm(mid):
        mid -= side * np.clip((side @ mid) / (side @ side), -3.0, 3.0)
    onset = np.flatnonzero(abs(mid) > 0.003)
    check(onset.size > 20, "missing first contact")
    template = load(HAND / "plate_receipt.wav", rate)
    ref = band(template, rate, 750, 3480)[round(0.066 * rate) :]
    take = band(mid, rate, 750, 3480)
    lo, hi = (onset[0] + round(t * rate) for t in (0.038, 0.118))
    check(hi + len(ref) <= len(take), "truncated contact")
    corr = signal.correlate(take, ref, mode="valid", method="fft")
    index = lo + int(np.argmax(corr[lo:hi]))
    part = take[index : index + len(ref)]
    norm = np.sqrt(max(1e-14, (ref @ ref) * (part @ part)))
    fit = float(corr[index] / norm)
    gain = 20 * np.log10(max(1e-8, float(corr[index] / (ref @ ref))))
    return fit, gain, 1000 * (index - onset[0]) / rate


def sources():
    area = ROOT / "tmp/seven"
    area.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=area, prefix="punch-") as work:
        for tool, bank, size in (
            ("tools/field/greyline_sfx.py", HAND, 14),
            ("tools/seven/field_sounds.py", FIELD, 16),
        ):
            folder = Path(work) / bank.name
            subprocess.run(
                [sys.executable, "-B", tool, "--out", str(folder)],
                cwd=ROOT,
                stdout=subprocess.PIPE,
                check=True,
            )
            files = list(folder.glob("*.wav"))
            check(len(files) == size, f"source count {bank}")
            for file in files:
                check(file.read_bytes() == (bank / file.name).read_bytes(), file.name)
    for bank, name in (
        (HAND, "draft"), (HAND, "scuff"), (HAND, "sweep"),
        (FIELD, "vault_01"), (FIELD, "vault_02"),
    ):
        hz = 32000 if bank == HAND else 24000
        clip = load(bank / (name + ".wav"), hz)
        early = rms(band(clip, hz)[: round(0.024 * hz)])
        load_in = rms(band(clip, hz, 240, 620)[: round(0.036 * hz)])
        air = rms(band(clip, hz, 1800, 3950)[round(0.045 * hz) : round(0.16 * hz)])
        thresholds = (-12.8, -15.0, -27.0, -5.35) if bank == HAND else (-9, -12, -30, -2.0)
        a, b, c, d = thresholds
        check(early > a and load_in > b and air < c and peak(clip) < d, name)
        print(f"{name} phone 24ms {early:.2f} body 36ms {load_in:.2f} air 45–160ms {air:.2f}")
    note = load(HAND / "plate_receipt.wav", 32000)
    catch = load(HAND / "cab_return.wav", 32000)
    check(len(note) == 4096 and not np.any(note[:2176]), "68 ms dry lead")
    check(-6.15 < peak(note) < -5.85 and -5.15 < peak(catch) < -4.85, "dry headroom")
    for rate in (44100, 48000):
        cab = load(HAND / "cab_return.wav", rate, 1.46)
        generic = load(HAND / "contact.wav", rate, 1.46)
        check(rms(band(cab, rate, 220, 550)) > rms(band(generic, rate, 220, 550)) + 2, "latch")
        for i in (1, 2, 3):
            base = load(FIELD / f"hammer_{i:02}.wav", rate, 1.25) * 0.23
            air = load(HAND / "draft.wav", rate)[:, None] * [0.38, 0.18]
            sky = np.zeros((rate, 2))
            sky[: len(base)] += base[:, None]
            sky[: len(air)] += air
            check(receipt(sky, rate)[0] < 0.36, "a miss must not register")
            ref = load(HAND / "plate_receipt.wav", rate) * 0.19
            sky[: len(ref)] += ref[:, None]
            check(receipt(sky, rate)[0] > 0.40, "buried plate")
    print("FIELD_PUNCH_SOURCE_RESULT files=30 controls=12 failures=0")


def capture(path):
    record = json.loads((path / "result.json").read_text())
    data = record["data"]
    check(record["ok"] and not data["failures"], "engine fixture")
    log = (path / "test.log").read_text()
    check(not re.search(r"ERROR:|WARNING:|leaked", log), "inspect engine log")
    plates = "takes" in data
    marker = "PLATE_RECEIPT_RESULT" if plates else "MASS_MIX_RESULT"
    check(f"{marker} checks={data['passes']} failures=0" in log, "result marker")
    cases = PLATES | OTHER | {"muted"} if plates else MIX
    check(set(data["takes" if plates else "events"]) == cases, "case inventory")
    rate = int(data["rate"])
    for name in sorted(cases):
        raw = np.fromfile(path / f"{name}.f32", "<f4").astype(float).reshape(-1, 2)
        check(np.isfinite(raw).all() and len(raw) > rate / 2, f"stereo {name}")
        check(not plates or len(raw) == data["takes"][name]["frames"], "frame count")
        if name == "muted":
            check(np.max(abs(raw)) < 0.001, "unmuted effects")
            continue
        top = peak(raw)
        check(-46 < top < (-1.0 if data["rendered"] else 0.0), f"peak {name} {top:.2f}")
        mono = raw.mean(axis=1)
        phone = rms(band(mono, rate))
        print(f"{name} peak4 {top:.2f} fold {rms(mono):.2f} phone {phone:.2f}", end="")
        if plates:
            score, gain, lag = receipt(raw, rate)
            print(f" fit {score:.3f} gain {gain:.2f} lag {lag:.2f}", end="")
            if name in PLATES:
                check(score > 0.36 and -24.0 < gain < -7.0, f"missing plate {name}")
            else:
                check(score < 0.36, f"false plate {name}")
        if name == "heavy":
            events = data["events"][name]
            tail = rms(mono[-round(rate * 0.4) :])
            print(f" final 400ms {tail:.2f}", end="")
            check(tail < -46, "second onset after release")
            check(events["director"].count("chaingun_shot") == events["accepted"], "heavy count")
        print()
    print(f"FIELD_PUNCH_CAPTURE_RESULT cases={len(cases)} chapter={data['chapter']} failures=0")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--sources", action="store_true")
    parser.add_argument("paths", type=Path, nargs="*")
    args = parser.parse_args()
    if args.sources or not args.paths:
        sources()
    for take in args.paths:
        capture(take)
