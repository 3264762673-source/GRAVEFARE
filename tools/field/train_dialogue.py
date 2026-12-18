"""Bake original Mandarin dialogue with local Kokoro v1 ONNX assets.

Run with the path to a local directory containing model_quantized.onnx, the
three voice .bin files and the original hexgrad config.json as vocab.json.
The runtime uses only the mastered WAV files. No text leaves the computer.
"""

from pathlib import Path
import json
import re
import sys

from misaki.zh import ZHG2P
import numpy as np
import onnxruntime as ort
import pyloudnorm as pyln
from scipy import signal
from scipy.io import wavfile

ROOT = Path(__file__).resolve().parents[2]
RATE = 24000
STYLES = {
    "seven": ("zm_yunjian", 0.935),
    "driver": ("zf_xiaobei", 1.0),
    "child": ("zf_xiaoni", 1.115),
}


def render(model: Path, out: Path):
    vocab = json.loads((model / "vocab.json").read_text())["vocab"]
    phonetics = ZHG2P()
    opts = ort.SessionOptions()
    opts.intra_op_num_threads = 3
    session = ort.InferenceSession(
        str(model / "model_quantized.onnx"),
        sess_options=opts,
        providers=["CPUExecutionProvider"],
    )
    out.mkdir(exist_ok=True, parents=True)
    script = (ROOT / "game/induction/last_train_story.gd").read_text()
    lines = re.findall(
        r'Beat.new\("(\w+)", ([\d.]+), &"\w+", &"(\w+)", &"\w*", "([^"]+)"', script
    )
    assert len(lines) == len(set(line[0] for line in lines)) == 32
    for key, duration, role, caption in lines:
        voice, ratio = STYLES[role]
        ph = phonetics(caption)[0]
        # The tagger defaults to de2 in both modal clauses (dei3). Keep
        # neutral de in "lai de ji". Resolve yi1 before the following tone.
        if key in {"winch", "two"}:
            ph = ph.replace("tɤ↗", "tei↓")
        if key in {"window", "two", "returning", "steel"}:
            ph = ph.replace(" i→", " i↘" if key == "steel" else " i↗")
        # Without reducing the vowels, the particle le and possessive de
        # drift toward full syllables in the two higher passenger registers.
        ph = re.sub(r"([lt])ɤ(?![→↘↗↓])", r"\1ə", ph)
        ids = [vocab[c] for c in ph]
        style = np.fromfile(model / (voice + ".bin"), dtype=np.float32).reshape(
            -1, 256
        )[len(ids)]

        def infer(speed: float):
            x = session.run(
                None,
                {
                    "input_ids": np.array([[0] + ids + [0]], np.int64),
                    "style": style[None, :],
                    "speed": np.array([speed], np.float32),
                },
            )[0].flatten()
            active = np.flatnonzero(np.abs(x) > 0.0065)
            x = x[max(0, active[0] - 720) : active[-1] + 1950]
            return signal.resample_poly(x, 1000, round(1000 * ratio)).astype(float)

        space = float(duration) - (
            0.84 if key == "listen" else 0.52 if key == "escape" else 0.37
        )
        pace = {"seven": 0.94, "driver": 0.98, "child": 0.90}[role]
        for _ in range(4):
            x = infer(pace)
            length = len(x) / RATE
            if length <= space:
                break
            pace *= length / space * 1.02
        if length > space + 0.04:
            raise ValueError((key, length, pace))
        # Keep the train passengers band-limited, the local suit darker and closer.
        band = (93, 5800) if role == "seven" else (205, 4750)
        x = signal.sosfilt(
            signal.butter(2, band, fs=RATE, output="sos", btype="bandpass"), x
        )
        x = np.tanh(x * 0.43 / np.percentile(np.abs(x), 98))
        x[724:] += x[:-724] * 0.065
        x[1421:] += x[:-1421] * 0.038
        x[:160] *= np.linspace(0, 1, 160)
        x[-420:] *= np.linspace(1, 0, 420)
        meter = pyln.Meter(RATE)
        x *= 10 ** ((-17.8 - meter.integrated_loudness(x)) / 20)
        peak = np.max(np.abs(signal.resample_poly(x, 4, 1)))
        x /= max(1.0, peak / 0.84)
        wavfile.write(out / (key + ".wav"), RATE, np.round(x * 32767).astype("<i2"))
        print(
            key,
            role,
            round(length, 2),
            duration,
            round(pace, 2),
            round(meter.integrated_loudness(x), 1),
            flush=True,
        )


if __name__ == "__main__":
    render(Path(sys.argv[1]), ROOT / "audio/rail_dialogue")
