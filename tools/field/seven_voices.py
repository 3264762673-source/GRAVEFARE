"""Render the Grey Line English and Mandarin takes with local Kokoro ONNX assets.

Use the ONNX model and vocab from train_dialogue.py. Pass the model folder,
the voice embedding directory and a working directory for masters and meters.
No model or embedding is loaded by Godot.
"""

import argparse
import hashlib
import json
from pathlib import Path
import re

import numpy as np
import onnxruntime as ort
import pyloudnorm as pyln
from scipy import signal
from scipy.io import wavfile

ROOT = Path(__file__).resolve().parents[2]
HZ = 24000
METER = pyln.Meter(HZ)
CAST = {
    "seven": ("am_michael", "am_fenrir", 0.32, 0.915, 0.92),
    "driver": ("af_sarah", "af_bella", 0.27, 0.976, 0.94),
    "child": ("af_sky", "af_heart", 0.38, 1.136, 0.87),
}
MANDARIN = {
    "seven": ("zm_yunjian", "zm_yunxi", 0.14, 0.919, 0.92),
    "driver": ("zf_xiaobei", "zf_xiaoni", 0.06, 0.993, 0.97),
    "child": ("zf_xiaoni", "zf_xiaobei", 0.08, 1.109, 0.90),
}
LOCAL = {"late", "here", "home", "fortyeight", "lastcall", "answerme", "spring"}
DELAYS = {"listen": 0.80, "escape": 0.50}
PACE = {
    "home": 0.77,
    "listen": 0.79,
    "late": 0.84,
    "correction": 0.81,
    "steel": 0.85,
    "escape": 0.86,
    "arrival": 0.85,
    "asks": 0.84,
    "returning": 0.85,
    "terminus": 0.81,
}
# Keep the revised English lines within one 30 Hz frame of their original
# dialogue cuts. Mandarin retains its previous timing and actor settings.
ENGLISH_PACE = {"spring": 0.77, "fortyeight": 0.77, "latch": 0.83, "answerme": 0.84, "call": 0.875, "flood": 0.875, "promise": 0.875, "late": 0.825}


def band(x, low, high, order=2):
    return signal.sosfilt(
        signal.butter(order, (low, high), btype="bandpass", fs=HZ, output="sos"), x
    )


def tap(x, seconds):
    n = int(seconds * HZ)
    return np.pad(x[:-n], (n, 0))


def master(raw, role, key):
    # Suit is a close hard shell. The other end of the line travels through a
    # station loudspeaker. Ease off the receiver filtering inside the coach.
    rng = np.random.default_rng(54 + sum(map(ord, key)))
    x = np.pad(raw, (0, int(HZ * (0.24 if role == "seven" else 0.095))))
    x = x * (0.26 / np.percentile(np.abs(x), 98.5))
    dry = band(x, 76, 10200)
    t = np.arange(len(x)) / HZ
    if role == "seven":
        box = band(x, 102, 6450)
        formant = band(x, 167, 256) * 0.27 + band(x, 1430, 3470) * 0.28
        mask = np.tanh((formant + box) * 2.55) * 0.48
        helmet = mask * (1.0 + 0.073 * np.sin(2 * np.pi * 48 * t))
        helmet += tap(mask, 0.0104) * 0.19 - tap(mask, 0.0162) * 0.10
        helmet += tap(mask, 0.036) * 0.065
        wet = 0.52 if key in LOCAL else 0.82
        y = (1 - wet) * dry + wet * helmet
        # Early returns from the iron walk. Keep consonants in the direct path.
        room = band(y, 182, 3700)
        wall = sum(
            tap(room, delay) * gain
            for delay, gain in (
                (0.061, 0.134),
                (0.082, -0.094),
                (0.127, 0.081),
                (0.155, 0.053),
                (0.178, -0.036),
                (0.221, 0.025),
            )
        )
        y += wall * (0.31 if key in LOCAL else 1.0)
        y += 0.34 * band(dry, 2200, 6900)
    elif key == "here":
        y = dry + 0.12 * tap(dry, 0.026) + 0.061 * tap(dry, 0.054)
    else:
        high = 5450 if role == "child" else 4970
        box = band(x, 225, high, 3)
        nasal = box + 0.32 * band(box, 1280, 2350)
        wave = np.tanh(nasal * 3.15) * 0.37
        envelope = signal.sosfilt(
            signal.butter(2, 26, fs=HZ, output="sos"), np.abs(box)
        )
        hiss = band(rng.normal(size=len(x)), 1400, 5600)
        wobble = (
            1
            + 0.028 * np.sin(2 * np.pi * 96 * t)
            - 0.015 * np.cos(2 * np.pi * 11.7 * t)
        )
        frame = wave * wobble + 0.145 * tap(wave, 0.027) + 0.08 * tap(wave, 0.059)
        frame += hiss * (0.00096 + 0.005 * np.clip(envelope, 0, 0.25))
        dry_gain = 0.30 if role == "child" else 0.17
        y = dry_gain * dry + (1.0 - dry_gain) * frame
    y = np.tanh(1.8 * band(y, 74, 10060))
    y[:190] *= np.linspace(0, 1, 190)
    y[-980:] *= np.linspace(1, 0, 980)
    y *= 10 ** ((-17.6 - METER.integrated_loudness(y)) / 20)
    peak = float(np.max(np.abs(signal.resample_poly(y, 4, 1))))
    return y / max(1, peak / 0.825)


def mandarin_lines(script):
    from misaki.zh import ZHG2P

    g2p = ZHG2P()
    result = {}
    catalogue = json.loads((ROOT / "localization/messages.json").read_text())[
        "messages"
    ]
    for name, _ in re.findall(r'Beat.new\("(\w+)".*?, "([^"]*)", preload', script):
        line = catalogue["train.line." + name]["translations"]["zh"]
        phones = g2p(line)[0]
        if name in {"window", "two", "returning"}:
            phones = phones.replace(" i→", " i↗")
        # Neutral particles and adjacent third tones, without rhotic suffixes.
        phones = re.sub(r"([ltm])ɤ(?![→↘↗↓])", r"\1ə", phones)
        phones = phones.replace("kʰɤ↓i↓", "kʰɤ↗i↓").replace("kei↓ wo↓", "kei↗ wo↓")
        phones = phones.replace("wo↓ kei↓ ni↓", "wo↓ kei↗ ni↓")
        phones = phones.replace("wo↓ pa↓", "wo↗ pa↓").replace("ʦou↓ ʦwo↓", "ʦou↗ ʦwo↓")
        result[name] = (line, phones)
    return result


def render(model, voices, out, mandarin=False, through=False):
    source = "game/greyline/through/mail_run.gd" if through else "game/induction/last_train_story.gd"
    guide_file = "through_english.json" if through else "seven_english.json"
    script = " ".join((ROOT / source).read_text().split()).replace("Beat.new( ", "Beat.new(")
    takes = re.findall(r'Beat.new\("(\w+)", ([\d.]+), &"\w+", &"(\w+)"', script)
    guide = (
        mandarin_lines(script)
        if mandarin
        else json.loads(Path(__file__).with_name(guide_file).read_text())
    )
    cast = MANDARIN if mandarin else CAST
    assert len(guide) == len(takes) == 32 and list(guide) == [v[0] for v in takes]
    vocab = json.loads((model / "vocab.json").read_text())["vocab"]
    opts = ort.SessionOptions()
    opts.intra_op_num_threads = 3
    session = ort.InferenceSession(
        str(model / "model_quantized.onnx"),
        sess_options=opts,
        providers=["CPUExecutionProvider"],
    )
    out.mkdir(exist_ok=True, parents=True)
    (out / "dry").mkdir(exist_ok=True)
    (out / "mix").mkdir(exist_ok=True)
    manifest = {}
    for key, duration, role in takes:
        first, other, weight, pitch, base = cast[role]
        text, speech = guide[key]
        ids = [vocab[c] for c in speech]

        def preset(name):
            return np.fromfile(voices / (name + ".bin"), dtype="<f4").reshape(-1, 256)[
                len(ids)
            ]

        style = (1 - weight) * preset(first) + weight * preset(other)
        speed = PACE.get(key, base)
        if not mandarin:
            speed = ENGLISH_PACE.get(key, speed)
        space = (
            float(duration) - DELAYS.get(key, 0.11) - (1.19 if key == "home" else 0.30)
        )
        for _ in range(5):
            wave = session.run(
                None,
                {
                    "input_ids": np.array([[0] + ids + [0]], np.int64),
                    "style": style[None],
                    "speed": np.array([speed], np.float32),
                },
            )[0].flatten()
            active = np.flatnonzero(abs(wave) > 0.0045)
            segment = wave[max(0, active[0] - 670) : active[-1] + 1030]
            dry = signal.resample_poly(segment, 1000, round(1000 * pitch)).astype(float)
            y = master(dry, role, key)
            length = len(y) / HZ
            if length <= space:
                break
            speed *= (length / space) * 1.018
        if length > space or length < 0.71 or speed > 1.48:
            raise ValueError((key, length, speed, space))
        wavfile.write(out / "dry" / (key + ".wav"), HZ, dry.astype("<f4"))
        file = out / "mix" / (key + ".wav")
        wavfile.write(file, HZ, np.round(y * 32767).astype("<i2"))
        loudness = round(METER.integrated_loudness(y), 2)
        peak = round(20 * np.log10(np.max(np.abs(signal.resample_poly(y, 4, 1)))), 2)
        print(key, role, round(length, 3), round(speed, 2), loudness, peak, flush=True)
        manifest[key] = dict(
            line=text,
            actor=role,
            duration=length,
            budget=space,
            speed=speed,
            lufs=loudness,
            dbtp=peak,
            sha256=hashlib.sha256(file.read_bytes()).hexdigest(),
        )
    (out / "takes.json").write_text(json.dumps(manifest, indent=2, ensure_ascii=False))
    print("SEVEN_MASTER_RESULT lines=32 failures=0")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--mandarin", action="store_true")
    parser.add_argument("--through", action="store_true")
    for arg in ("model", "voices", "out"):
        parser.add_argument(arg, type=Path)
    args = parser.parse_args()
    render(args.model, args.voices, args.out, args.mandarin, args.through)
