"""Render the Belfry's three original cadences. All sources are synthesized here."""

from pathlib import Path

import numpy as np
import pyloudnorm as pyln
from scipy import signal
from scipy.io import wavfile

OUTPUT = Path(__file__).resolve().parents[2] / "audio/field_score"
RATE = 32000
TAU = 2 * np.pi
METER = pyln.Meter(RATE)


def contour(t, duration, rise, release):
    a = np.minimum(t / rise, 1)
    b = np.clip((duration - t) / release, 0, 1)
    return np.sin(a * np.pi / 2) ** 2 * np.sin(b * np.pi / 2) ** 2


def render(name, seconds, bpm, seed, notes):
    # D pedal under an A-Eb-D cell. A bell overtone becomes the next bowed note.
    rng = np.random.default_rng(seed)
    mix = np.zeros((round(RATE * seconds), 2))
    beat = 60 / bpm
    for part, midi, start, length, gain, pan in notes:
        index = round(RATE * start * beat)
        duration = length * beat
        t = np.arange(min(len(mix) - index, round(duration * RATE))) / RATE
        freq = 440 * 2 ** ((midi - 69) / 12)
        tone = np.zeros_like(t)
        if part == "bell":
            for ratio, amp, rt in [
                (0.5, 0.18, 0.76),
                (1, 1, 0.56),
                (1.204, 0.18, 0.29),
                (1.501, 0.3, 0.37),
                (2.007, 0.36, 0.24),
                (2.752, 0.17, 0.17),
                (4.08, 0.095, 0.071),
            ]:
                tone += amp * np.sin(TAU * freq * ratio * t) * np.exp(-t / rt)
            tone *= contour(t, duration, 0.004, 0.23)
        elif part == "pipe":
            for ratio, amp in [
                (1, 1),
                (2, 0.59),
                (3, 0.42),
                (4, 0.13),
                (6, 0.08),
                (8, 0.045),
            ]:
                phase = TAU * (freq * ratio * t - 0.038 * np.exp(-27 * t))
                tone += amp * np.sin(phase + rng.random() * TAU)
            tone *= contour(t, duration, 0.095, 0.23)
        else:
            for detune in (-0.006, 0, 0.005):
                phase = TAU * freq * (1 + detune) * t + rng.random() * TAU
                phase += (
                    (1 - np.exp(-3 * t))
                    * 0.11
                    * np.sin(TAU * 4.8 * t + rng.random() * TAU)
                )
                for i in range(1, 18):
                    tone += np.sin(i * phase) * np.exp(-i / 14) / (i * 2.1)
            bow = signal.sosfilt(
                signal.butter(2, [390, 3100], fs=RATE, btype="bandpass", output="sos"),
                rng.standard_normal(len(t)),
            )
            tone += bow * (0.044 + 0.12 * np.exp(-18 * t))
            tone *= contour(t, duration, 0.058, 0.13)
        mix[index : index + len(t)] += (
            gain * tone[:, None] * np.sqrt([1 - pan, 1 + pan])
        )
    # A small number of early reflections followed by a diffuse, dark stereo tail.
    time = np.arange(len(mix)) / RATE
    for ch in range(2):
        ir = signal.sosfilt(
            signal.butter(2, 3000, fs=RATE, output="sos"),
            rng.standard_normal(len(time)),
        )
        ir *= np.exp(-time * 4.3) * (time > 0.032)
        ir *= 0.17 / np.linalg.norm(ir)
        for delay, gain in [(0.031, 0.16), (0.059, 0.13), (0.087, 0.09)]:
            ir[round(RATE * (delay + ch * 0.002))] += gain
        mix[:, ch] += signal.fftconvolve(mix[:, ch], ir)[: len(time)]
    mix = signal.sosfilt(
        signal.butter(2, 52, fs=RATE, btype="highpass", output="sos"), mix, axis=0
    )
    mix *= contour(time, seconds, 0.014, 0.37)[:, None]
    mix *= 10 ** ((-19.0 - METER.integrated_loudness(mix)) / 20)
    path = OUTPUT / (name + ".wav")
    assert np.max(np.abs(mix)) < 0.86
    wavfile.write(path, RATE, np.rint(mix * 32767).astype("<i2"))
    rate, pcm = wavfile.read(path)
    data = pcm / 32768.0
    peak = np.max(np.abs(signal.resample_poly(data, 4, 1, axis=0)))
    level = METER.integrated_loudness(data)
    assert rate == RATE and np.max(np.abs(pcm[[0, -1]])) == 0
    assert abs(level + 19) < 0.1 and peak < 0.89
    assert np.std(data.mean(axis=1)) / np.std(data) > 0.75
    print(f"{name}: {seconds}s, {level:.2f} LUFS, {20 * np.log10(peak):.2f} dBTP")


if __name__ == "__main__":
    OUTPUT.mkdir(exist_ok=True)
    render(
        "arrival",
        2.78,
        90,
        1501,
        [
            ("pipe", 38, 0, 3.4, 0.46, 0),
            ("pipe", 45, 0.06, 3.1, 0.27, -0.13),
            ("bow", 50, 0.2, 2.7, 0.35, 0.33),
            ("bell", 69, 0.42, 2.4, 0.34, -0.27),
            ("bow", 51, 1.5, 1.2, 0.40, -0.38),
            ("bell", 63, 1.5, 1.55, 0.20, 0.28),
            ("pipe", 50, 2.48, 1.17, 0.48, 0.09),
            ("bell", 62, 2.48, 1.5, 0.46, 0.16),
        ],
    )
    render(
        "relay",
        2.31,
        112.5,
        1502,
        [
            ("pipe", 38, 0.28, 3.56, 0.36, 0),
            ("pipe", 50, 0.3, 2.3, 0.23, 0.12),
            ("bow", 50, 0.42, 0.8, 0.61, -0.23),
            ("bow", 51, 1.2, 0.65, 0.56, 0.24),
            ("bow", 57, 1.93, 1.86, 0.59, -0.16),
            ("bell", 62, 0.5, 2, 0.31, -0.15),
            ("bell", 63, 1.25, 1.6, 0.33, 0.17),
            ("bell", 69, 2, 2.2, 0.44, 0.21),
            ("pipe", 45, 1.96, 1.88, 0.48, 0.09),
        ],
    )
    render(
        "oath",
        2.78,
        90,
        1503,
        [
            ("pipe", 38, 0, 3.77, 0.48, 0),
            ("pipe", 45, 0.11, 3.5, 0.34, 0.18),
            ("bow", 50, 0.23, 3.36, 0.47, -0.2),
            ("bell", 69, 0.4, 2.33, 0.45, 0.18),
            ("bell", 65, 1.25, 1.91, 0.31, -0.28),
            ("bow", 53, 1.13, 0.87, 0.4, 0.25),
            ("pipe", 62, 1.89, 1.82, 0.28, -0.25),
            ("bow", 57, 1.94, 1.75, 0.36, 0.28),
            ("bell", 74, 2, 2.08, 0.42, -0.11),
        ],
    )
    print("FIELD_SCORE_RESULT files=3 failures=0")
