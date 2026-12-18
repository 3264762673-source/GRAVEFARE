"""Verify real-time GRAVEFARE relay feedback and rebuild the 24 source clips.

Call with a fresh CHECK_OUT from shift_reply.gd, or --self-test to verify
both generator orders and the independent detector with positive and
negative controls at two rates. Requires Python 3.11+, NumPy and SciPy.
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
BANK = ROOT / "audio/seven_impact"
CASES = {
    "empty": (0, 0),
    "occluded": (0, 0),
    "one": (1, 0),
    "two": (2, 0),
    "empty_break": (0, 1),
    "one_break": (1, 1),
    "one_late": (1, 2),
    "again": (0, 0),
    "noflash": (1, 0),
    "nodetail": (1, 0),
    "muted": (1, 0),
    "master": (1, 0),
}
QUIET = {"muted", "master", "nodetail"}
FIRST = (0.053, 0.148)
SECOND = (0.195, 0.365)
RETURN = (0.250, 0.420)


def check(condition, message):
    if not condition:
        raise ValueError(message)


def level(x):
    return round(20 * np.log10(max(1.0e-8, float(np.max(abs(x))))), 4)


def read(name, rate):
    src, x = wavfile.read(BANK / (name + ".wav"))
    check(src == 24000 and x.ndim == 1 and x.dtype == np.int16, name)
    return signal.resample_poly(x.astype(float) / 32768, rate, src)


def fit(take, reference, rate, pos, span):
    start, end = [round(v * rate) for v in span]
    a = take[pos + start : pos + end]
    b = reference[start:end]
    check(len(a) == len(b) and len(a) == end - start, "incomplete note window")
    power = float(b @ b)
    proj = float(a @ b)
    return round(proj / max(1.0e-12, np.sqrt(power * float(a @ a))), 5), level(
        proj / max(1.0e-12, power)
    )


def observe(stereo, rate):
    check(stereo.shape[1] == 2 and np.isfinite(stereo).all(), "stereo samples")
    mono = stereo.mean(axis=1)
    ref = read("answer", rate)
    band = signal.butter(2, (220, 4500), fs=rate, btype="bandpass", output="sos")
    probe = signal.sosfilt(band, mono)
    note = signal.sosfilt(band, ref)
    start, stop = [round(v * rate) for v in FIRST]
    attack = np.flatnonzero(abs(mono) > 0.003)
    check(len(attack) > 4, "missing attack")
    first = int(attack[0])
    # An independent 3D voice can arrive in a later mixer block than the
    # initial transient. Align only on the shared call before looking at
    # the answer. Avoid distant periodic peaks during an armour break.
    jitter = round(0.0012 * rate)
    grid = first + np.arange(-jitter, jitter + 1)
    offsets = np.concatenate([grid, grid + 512, grid + 1024])
    xcorr = signal.correlate(probe, note[start:stop], mode="valid", method="fft")
    check(offsets[0] > 0 and offsets[-1] + start < len(xcorr), "incomplete pre-roll")
    pos = int(offsets[np.argmax(xcorr[offsets + start])])
    peak = level(signal.resample_poly(stereo, 4, 1, axis=0))
    result = {"arrival": first, "note": pos, "peak_4x_db": peak}
    for channel, actual, source in (("mono", mono, ref), ("band", probe, note)):
        first_r, _ = fit(actual, source, rate, pos, FIRST)
        reply_r, gain = fit(actual, source, rate, pos, SECOND)
        spring_r, _ = fit(actual, source, rate, pos, RETURN)
        result[channel] = {
            "call": first_r,
            "answer": reply_r,
            "return": spring_r,
            "gain": gain,
        }
    return result


def findings(rows):
    issues = []
    for name, (count, _) in CASES.items():
        if name in QUIET:
            continue
        row = rows[name]
        band = row["band"]
        if row["peak_4x_db"] > -1:
            issues.append(name + " peak")
        if band["call"] < 0.25:
            issues.append(name + " missing call")
        if count and (band["answer"] < 0.45 or band["return"] < 0.45):
            issues.append(name + " missing answer")
        if not count and max(band["answer"], band["return"]) > 0.35:
            issues.append(name + " false answer")
    for a, b in [
        ("one", "empty"),
        ("one", "occluded"),
        ("two", "again"),
        ("one_break", "empty_break"),
    ]:
        if rows[a]["mono"]["answer"] - rows[b]["mono"]["answer"] < 0.14:
            issues.append(a + "/" + b + " weak contrast")
    for a, b in [("one", "two"), ("one", "noflash"), ("one_break", "one_late")]:
        if abs(rows[a]["band"]["gain"] - rows[b]["band"]["gain"]) > 1.5:
            issues.append(a + "/" + b + " gain")
    return issues


def verify(directory):
    report = json.loads((directory / "result.json").read_bytes())
    data = report["data"]
    check(
        report["ok"]
        and data["passes"] > 0
        and not data["failures"]
        and data["rendered"],
        "successful rendered capture required",
    )
    log = (directory / "test.log").read_text()
    marker = f"SHIFT_REPLY_RESULT checks={data['passes']} failures=0"
    check(
        log.splitlines().count(marker) == 1
        and log.count("SHIFT_REPLY_TAKE ") == len(CASES)
        and not re.search("WARNING:|ERROR:|SCRIPT ERROR|leak", log),
        "clean log with all takes",
    )
    check("FIELD_MOVIE_AUDIO" in log and "driver=Dummy" in log, "real director active")
    rate = int(data["rate"])
    check(
        rate in (44100, 48000) and data["chapter"] in (1, 2),
        "expected field and mix rate",
    )
    check(set(data["takes"]) == set(CASES), "case coverage")
    rows = {}
    pre_fader = {}
    for name, (count, order) in CASES.items():
        row = data["takes"][name]
        raw = (
            np.fromfile(directory / (name + ".f32"), dtype="<f4")
            .reshape(-1, 2)
            .astype(float)
        )
        peak = np.max(abs(raw))
        check(
            row["targets"] == count and row["damage_order"] == order, name + " outcome"
        )
        check(
            len(raw) > rate * 1.5
            and len(raw) == row["frames"]
            and abs(peak - row["peak"]) < 1.0e-6,
            name + " capture",
        )
        check(row["master_muted"] is (name == "master"), name + " master mute")
        check(row["sfx_muted"] is (name == "muted"), name + " SFX mute")
        check(peak == 0 if name == "muted" else 0.01 < peak < 1.0, name + " gain")
        if name in QUIET:
            check(not row["response"], name + " unexpected voice")
            if name in {"master", "nodetail"}:
                start = int(np.flatnonzero(abs(raw).max(axis=1) > 0.003)[0])
                pre_fader[name] = raw[start : start + rate]
            continue
        expected = "answer" if count else "unanswered"
        check(
            row["response"] == "res://audio/seven_impact/" + expected + ".wav",
            name + " wrong response",
        )
        rows[name] = observe(raw, rate)
        print(name, json.dumps(rows[name], sort_keys=True))
    check(
        len(pre_fader["master"]) == rate
        and np.array_equal(pre_fader["master"], pre_fader["nodetail"]),
        "muted Master contains extra pre-fader detail",
    )
    problems = findings(rows)
    check(not problems, ", ".join(problems))
    print(f"REPLY_MIX_RESULT cases={len(CASES)} chapter={data['chapter']} failures=0")


def generators():
    work = ROOT / "tmp/seven"
    work.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=work, prefix="rebuild-") as temporary:
        field = ["tools/seven/field_sounds.py", "--out"]
        impacts = ["tools/field/seven_impact_audio.py"]
        for i, commands in enumerate(((impacts, field), (field, impacts))):
            stage = Path(temporary) / str(i)
            stage.mkdir()
            generated = set()
            for command in commands:
                result = subprocess.run(
                    [sys.executable, "-B", *command, str(stage)],
                    cwd=ROOT,
                    check=True,
                    capture_output=True,
                    text=True,
                )
                check(not result.stderr.strip(), "generator diagnostic")
                check(
                    ("RELAY_SOUNDS_RESULT cues=8" in result.stdout)
                    if command == impacts
                    else (
                        "unanswered.wav" in result.stdout
                        and "answer.wav" in result.stdout
                    ),
                    "generator marker",
                )
                names = {p.name for p in stage.glob("*.wav")}
                check(
                    len(names - generated) == (8 if command == impacts else 16),
                    "overlapping bank ownership",
                )
                generated = names
            check(
                len(generated) == 24
                and all(
                    (stage / n).read_bytes() == (BANK / n).read_bytes()
                    for n in generated
                ),
                "production waveform drift",
            )
    call = read("unanswered", 24000)
    reply = read("answer", 24000)
    check(
        len(call) == 4560
        and len(reply) == 10608
        and np.array_equal(call[:3600], reply[:3600]),
        "shared 150 ms call",
    )
    check(
        np.max(abs(reply)) < 0.69
        and np.max(abs(call)) < 0.69
        and call[-1] == reply[-1] == 0,
        "ended without a click",
    )


def self_test():
    generators()
    for rate in [44100, 48000]:
        for offset in [0, 512, 1024]:
            rows = {}
            for name, (count, order) in CASES.items():
                if name in QUIET:
                    continue
                raw = np.zeros((rate * 2, 2))
                at = round(rate * 0.2)
                for key, gain, delay in (
                    ("vault_01", 0.075, 0),
                    ("crack", 0.08 if order else 0.0, 0),
                    (
                        "answer" if count else "unanswered",
                        0.14 if order else 0.33,
                        offset,
                    ),
                ):
                    clip = read(key, rate)
                    raw[at + delay : at + delay + len(clip)] += gain * clip[:, None]
                rows[name] = observe(raw, rate)
                check(abs(rows[name]["note"] - at - offset) <= 4, name + " alignment")
            check(not findings(rows), findings(rows))
            check(findings({**rows, "empty": rows["one"]}), "false-positive control")
            check(findings({**rows, "one": rows["empty"]}), "false-negative control")
    print(
        "REPLY_CONTROL_RESULT renders=2 cues=24 clocks=2 offsets=3 negatives=12 failures=0"
    )


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    group = parser.add_mutually_exclusive_group(required=True)
    group.add_argument("--capture", type=Path)
    group.add_argument("--self-test", action="store_true")
    args = parser.parse_args()
    if args.self_test:
        self_test()
    else:
        verify(args.capture)
