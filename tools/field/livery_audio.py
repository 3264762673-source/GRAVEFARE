"""Rebuild the six mono cinematic Foley samples from deterministic sources."""

from pathlib import Path

import numpy as np
from scipy import signal
from scipy.io import wavfile

RATE = 32000
OUTPUT = Path(__file__).resolve().parents[2] / "audio/field_cuts"
PEAK = 10 ** (-6.0 / 20.0)
TAU = 2 * np.pi


def clock(duration: float) -> np.ndarray:
    return np.arange(round(duration * RATE)) / RATE


def noise(t, low, high, seed):
    rng = np.random.default_rng(seed)
    band = signal.butter(2, [low, high], btype="bandpass", fs=RATE, output="sos")
    n = signal.sosfilt(band, rng.standard_normal(t.size))
    return n / n.std()


def bell(t, frequency, decay, harmonics):
    return sum(
        level * np.sin(TAU * frequency * ratio * t) * np.exp(-t * damp / decay)
        for ratio, level, damp in harmonics
    )


def transient(t, start, pitch, seed):
    x = np.maximum(t - start, 0.0)
    crack = noise(t, 1200, 7200, seed) * np.exp(-x * 200)
    metal = bell(
        x, pitch, 0.098, [(1, 0.66, 1), (2.14, 0.38, 2), (4.51, 0.24, 3), (8.3, 0.1, 5)]
    )
    return (crack * 0.38 + metal) * (1.0 - np.exp(-x * 3700.0))


def save(name, raw):
    # Early chamber reflections, followed by a short tail. Keep the initial
    # transient legible after a mono fold on small speakers.
    out = raw.copy()
    for delay, gain in [(0.016, 0.12), (0.027, -0.085), (0.048, 0.064), (0.071, 0.05)]:
        offset = int(delay * RATE)
        out[offset:] += raw[:-offset] * gain
    out = signal.sosfilt(signal.butter(2, 68, fs=RATE, btype="high", output="sos"), out)
    end = min(out.size, round(0.052 * RATE))
    out[-end:] *= np.cos(np.linspace(0, np.pi * 0.5, end)) ** 2
    out = np.tanh(1.2 * out / np.abs(out).max())
    out *= PEAK / np.abs(out).max()
    first = np.flatnonzero(np.abs(out) > 0.002)[0] / RATE
    true_peak = 20 * np.log10(np.abs(signal.resample_poly(out, 4, 1)).max())
    rms = 10 * np.log10(np.mean(out**2))
    assert first < 0.01 and true_peak < -1.0 and np.isfinite(out).all()
    wavfile.write(OUTPUT / (name + ".wav"), RATE, np.rint(out * 32767).astype("<i2"))
    print(f"{name}: peak {true_peak:.2f} dBTP, rms {rms:.2f} dB, lead {first:.5f}s")


def main():
    OUTPUT.mkdir(exist_ok=True)
    t = clock(0.43)
    # Shoulder bearings: three intermittent rattles over a rising servo.
    spin = np.sin(TAU * (141 * t + 255 * t * t))
    raw = (noise(t, 380, 1510, 41) * 0.17 + 0.17 * spin) * np.sin(np.pi * t / 0.43)
    for i, delay in enumerate([0, 0.061, 0.157, 0.283]):
        raw += transient(t, delay, 238 - i * 18, 31 + i) * [0.46, 0.27, 0.32, 0.98][i]
    save("bearing", raw)

    t = clock(0.32)
    raw = transient(t, 0, 174, 55) + transient(t, 0.042, 389, 56) * 0.56
    raw += np.sin(TAU * (109 * t + 3.7 * (1 - np.exp(-25 * t)))) * np.exp(-t * 29)
    save("clasp", raw)

    t = clock(0.48)
    rise = np.exp(-((t - 0.162) / 0.11) ** 2)
    raw = (noise(t, 135, 530, 72) + 0.31 * noise(t, 1100, 2800, 73)) * rise
    raw *= 1.0 - np.exp(-t * 320)
    raw += transient(t, 0.245, 108, 74) * 1.4
    save("arc", raw)

    t = clock(0.68)
    # The interval compresses as the capstan takes up slack.
    raw = noise(t, 125, 345, 22) * 0.13 * np.sin(np.pi * t / 0.68)
    for i, delay in enumerate([0.0, 0.12, 0.225, 0.315, 0.389, 0.45, 0.50]):
        raw += transient(t, delay, 156 + 9 * i, 21 + i) * (1.0 - 0.056 * i)
    raw += 0.9 * transient(t, 0.525, 89, 92)
    save("drum", raw)

    t = clock(0.62)
    raw = transient(t, 0, 375, 59) * 0.22
    raw += bell(t, 440, 0.196, [(1, 0.45, 1), (1.501, 0.18, 1.2), (2.03, 0.07, 2)])
    raw += bell(np.maximum(t - 0.112, 0), 587.33, 0.21, [(1, 0.26, 1), (2, 0.11, 2)])
    save("relay", raw)

    t = clock(0.52)
    raw = (noise(t, 95, 330, 15) + 0.38 * noise(t, 920, 2900, 16))
    raw *= np.exp(-4 * t) * (1.0 - np.exp(-t * 40))
    raw += transient(t, 0, 117, 17) * 0.43
    save("vent", raw)
    print("FIELD_FOLEY_GENERATED samples=6")


if __name__ == "__main__":
    main()
