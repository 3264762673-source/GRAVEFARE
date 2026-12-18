"""Deterministic, mono modal synthesis for the Belfry's four short response sounds."""

from pathlib import Path

import numpy as np
from scipy.io import wavfile
from scipy.signal import butter, sosfilt

RATE = 44100
ROOT = Path(__file__).resolve().parents[2] / "audio/field_sfx"


def voice(seed, duration, strikes, pitch_drop=None):
    rng = np.random.default_rng(seed)
    t = np.arange(round(duration * RATE)) / RATE
    dry = np.zeros_like(t)
    for onset, pitch, sustain, level, roughness in strikes:
        age = np.maximum(t - onset, 0)
        # Unequal partials suggest the edges and mounting points of a metal plate.
        for ratio, gain, decay in [
            (1, 1, 1),
            (1.467, 0.48, 0.59),
            (2.532, 0.28, 0.72),
            (3.914, 0.16, 0.49),
            (5.132, 0.09, 0.32),
        ]:
            mode = np.sin(2 * np.pi * pitch * ratio * age + rng.random() * np.pi)
            dry += (
                level
                * gain
                * mode
                * np.exp(-age / (sustain * decay))
                * (1 - np.exp(-age / 0.0012))
            )
        scrape = sosfilt(
            butter(2, (600, 5600), btype="bandpass", fs=RATE, output="sos"),
            rng.standard_normal(len(age)),
        )
        dry += (
            level
            * roughness
            * scrape
            * (1 - np.exp(-age / 0.0003))
            * np.exp(-age / 0.009)
        )
    if pitch_drop:
        initial, final, length = pitch_drop
        phase = final * t + (initial - final) * length * (1 - np.exp(-t / length))
        dry += (
            np.sin(2 * np.pi * phase) * np.exp(-t / 0.031) * (1 - np.exp(-t / 0.0018))
        )
    dry = sosfilt(butter(2, 88, "highpass", fs=RATE, output="sos"), dry)
    # Fade to silence at each end, without copying the room reverb into the asset.
    dry *= np.clip((t[-1] - t) / 0.019, 0, 1) ** 2
    dry *= np.clip(t / 0.00045, 0, 1)
    dry = np.tanh(dry * 0.9)
    return np.rint(dry / np.max(np.abs(dry)) * 20500).astype("<i2")


def main():
    ROOT.mkdir(parents=True, exist_ok=True)
    sounds = {
        "ratchet": voice(
            231,
            0.367,
            [
                (0, 204, 0.038, 0.50, 0.70),
                (0.046, 361, 0.021, 0.33, 1.25),
                (0.084, 411, 0.016, 0.32, 1.41),
                (0.117, 467, 0.015, 0.34, 1.24),
                (0.159, 197, 0.048, 0.80, 0.98),
                (0.170, 683, 0.047, 0.34, 0.69),
            ],
        ),
        "copper": voice(
            232,
            0.395,
            [
                (0.0, 186, 0.051, 0.85, 0.70),
                (0.011, 317, 0.056, 0.55, 0.63),
                (0.042, 659, 0.091, 0.33, 0.58),
                (0.045, 667, 0.070, 0.22, 0.13),
            ],
        ),
        "armour": voice(
            233,
            0.285,
            [
                (0.036, 622, 0.038, 0.59, 0.15),
                (0.100, 932, 0.047, 0.57, 0.08),
                (0.103, 466, 0.050, 0.25, 0.12),
            ],
        ),
        "contact": voice(
            234,
            0.115,
            [
                (0, 324, 0.017, 0.40, 1.20),
                (0.011, 253, 0.022, 0.51, 0.18),
                (0.015, 625, 0.012, 0.20, 0.44),
            ],
            (452, 145, 0.008),
        ),
    }
    for name, signal in sounds.items():
        dest = ROOT / f"{name}.wav"
        wavfile.write(dest, RATE, signal)
        sample_rate, samples = wavfile.read(dest)
        assert sample_rate == RATE and np.array_equal(signal, samples)
        assert samples[0] == samples[-1] == 0
        peak = np.max(np.abs(samples)) / 32768
        rms = np.sqrt(np.mean((samples / 32768) ** 2))
        assert 0.02 < rms < 0.31 and 0.60 < peak < 0.64
        print(
            f"{name} {len(samples) / RATE:.3f}s peak={20 * np.log10(peak):.1f} rms={20 * np.log10(rms):.1f} dBFS"
        )
    print(f"FIELD_SFX_RESULT files={len(sounds)} failures=0")


if __name__ == "__main__":
    main()
