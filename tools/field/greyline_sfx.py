"""Render the Grey Line's short brass, ceramic and hydraulic responses offline.

Run from the project root with Python, NumPy and SciPy. No source recordings or
network calls are required. A dry audition reel is optional and never imported.
"""

import argparse
from pathlib import Path

import numpy as np
from scipy.io import wavfile
from scipy.signal import butter, resample_poly, sosfilt

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "audio" / "field_sfx"
RATE = 32000
DRAW = ROOT / "tmp" / "answer" / "echoes"


def band(x, lo, hi):
    return sosfilt(butter(2, [lo, hi], btype="bandpass", fs=RATE, output="sos"), x)


class Resonator:
    def __init__(self, duration, seed):
        self.t = np.arange(round(duration * RATE)) / RATE
        self.x = np.zeros_like(self.t)
        self.rng = np.random.default_rng(seed)

    def tone(self, at, hz, level, decay, rise=0.0007, slide=0, curve=0.012):
        # Integrate a relaxing pitch bend, rather than multiplying t by f(t).
        age = np.maximum(self.t - at, 0)
        phase = age * hz - slide * curve * np.expm1(-age / curve)
        env = -np.expm1(-age / rise) * np.exp(-age / decay)
        self.x += np.sin(2 * np.pi * phase) * level * env

    def bronze(self, at, hz, level, decay):
        for mode, gain, length in (
            (1.0, 1.0, 1.0),
            (1.516, 0.44, 1.23),
            (2.171, 0.36, 0.76),
            (3.306, 0.22, 0.58),
            (4.429, 0.17, 0.46),
        ):
            self.tone(at, hz * mode, gain * level, decay * length, slide=hz * 0.037)

    def air(self, at, lo, hi, level, decay, rise=0.00034, flutter=0.12):
        age = np.maximum(0, self.t - at)
        sample = band(self.rng.standard_normal(self.t.size), lo, hi)
        texture = np.sin(2 * np.pi * (32 * age + 18 * age**2))
        amp = -np.expm1(-age / rise) * np.exp(-age / decay)
        self.x += amp * sample / sample.std() * level * (1 + flutter * texture)

    def render(self, ceiling=-4.5):
        # Reserve headroom even for resampled transients on the browser.
        x = band(self.x, 86, 10700)
        x *= np.clip(self.t / 0.00035, 0, 1)
        x *= np.clip((self.t[-1] - self.t) / 0.026, 0, 1) ** 2
        x = np.tanh(x * 2.2 / np.quantile(np.abs(x), 0.9998))
        x *= 10 ** (ceiling / 20) / np.max(np.abs(resample_poly(x, 4, 1)))
        return np.rint(x * 32767).astype("<i2")


def shard(i):
    # A plate catches first. Its two broken neighbours chatter asynchronously.
    p = Resonator(0.133 + i * 0.011, 8801 + i)
    p.tone(0, 143 - i * 14, 1.0, 0.029, slide=277, curve=0.006)
    p.air(0, 950, 5500, 0.55, 0.006)
    p.bronze(0.006, 282 + i * 68, 0.59, 0.020)
    for j in range(3):
        at = 0.013 + j * 0.011 + p.rng.uniform(0, 0.006)
        p.tone(at, p.rng.uniform(661, 1513), 0.23 - j * 0.031, 0.011)
        p.air(at, 1603, 4260, 0.19 - j * 0.04, 0.004)
    return p.render()


def cab_return():
    # A cab latch slides home. The two short, unpitched edges belong to the
    # glove, even on a miss. Keep marks and the 53 ms fare gesture distinct.
    # Handwork plays the existing dry slot at 1.46 times its native rate.
    p = Resonator(0.118, 47083)
    p.air(0, 975, 2970, 0.12, 0.004, rise=0.00044)
    p.tone(0.003, 216, 0.64, 0.031, rise=0.004, slide=128, curve=0.008)
    p.tone(0.006, 347, 0.29, 0.019, slide=76, curve=0.011)
    p.air(0.010, 311, 1180, 0.16, 0.012)
    p.tone(0.024, 519, 0.32, 0.009, slide=100, curve=0.004)
    p.tone(0.025, 1391, 0.24, 0.008, slide=205, curve=0.005)
    p.air(0.024, 1350, 2930, 0.17, 0.005)
    p.tone(0.031, 166, 0.35, 0.022, slide=104, curve=0.009)
    p.air(0.038, 910, 2470, 0.067, 0.008)
    return p.render(-5.0)


def plate_receipt():
    # A muted return from the ticket press. Keep the first 68 ms silent for
    # spatial sound or a stronger event to claim the same single voice.
    t = np.arange(round(0.128 * RATE)) / RATE

    def mode(at, hz, decay):
        d = np.maximum(0, t - at)
        return np.sin(2 * np.pi * hz * d) * (1 - np.exp(-d / 0.0007)) * np.exp(-d / decay)

    x = mode(0.068, 1320, 0.020) + 0.52 * mode(0.0683, 1669, 0.009)
    x += 0.35 * mode(0.069, 2637, 0.007) + 0.33 * mode(0.082, 967, 0.011)
    x *= np.clip((0.127 - t) / 0.012, 0, 1)
    x *= 10 ** (-6.0 / 20) / np.max(np.abs(resample_poly(x, 4, 1)))
    return np.rint(x * 32767).astype("<i2")


def settlement(*, ticket=True):
    # Accentuate the unclamping after the existing strike. Leave the first
    # 65 ms for the common contact, confirmation and return of the camera.
    p = Resonator(0.441, 8810)
    p.air(0, 303, 912, 0.19, 0.045)
    p.tone(0.003, 114, 0.29, 0.059, 0.022, slide=116)
    p.bronze(0.077, 189, 0.72, 0.071)
    p.air(0.078, 804, 2700, 0.27, 0.024)
    p.bronze(0.139, 264, 0.37, 0.057)
    if not ticket:
        # A heavy glove opening after a miss must never punch a fare.
        for i, at in enumerate((0.148, 0.201, 0.239, 0.264)):
            p.air(at, 2382, 4791, 0.16 / (1.5**i), 0.007)
            p.tone(at, 1283, 0.18 / (1.5**i), 0.016)
        return p.render(-5.6)
    # Echo the conductor's catch and spring from last_train_audio.save_fare.
    # Keep the 53 ms gap and brass partials in this one mono armour voice.
    gain = 0.55
    partials = ((1, 1, 1), (2.17, 0.52, 1.7), (4.7, 0.37, 3), (9.1, 0.21, 6))
    for at, hz, weight, decay in ((0.148, 412, 1.0, 0.013), (0.201, 642, 0.37, 0.011)):
        for ratio, level, speed in partials:
            p.tone(at, hz * ratio, gain * weight * level, decay / speed, 0.0012)
    p.air(0.148, 710, 4800, 0.66 * gain, 0.004, 0.00065)
    p.air(0.153, 440, 1690, 0.29 * gain, 0.012, 0.00065)
    p.air(0.201, 1380, 3810, 0.25 * gain, 0.006, 0.00065)
    p.air(0.209, 1080, 5950, 0.11 * gain, 0.020, 0.00065)
    return p.render(-5.6)


def draught(i):
    p = Resonator(0.329, 8805 + i)
    # The boot loads a short iron spring. Carry it above phone roll-off,
    # then let the upper rush recede before the dialogue consonants return.
    p.tone(0, 151, 0.67, 0.051, slide=200, curve=0.013)
    p.tone(0.002, 238 + i * 7, 0.76, 0.028, slide=187, curve=0.009)
    p.bronze(0.003, 403 + i * 27, 0.34, 0.019)
    p.air(0, 962, 4810, 0.38, 0.017)
    # The moving air displaces downward in frequency over the stride.
    for j, (low, high) in enumerate(
        [(2400, 5950), (989, 2280), (495, 1190), (182, 540)]
    ):
        p.air(
            0.003 + 0.031 * j + i * 0.004,
            low,
            high,
            (0.15, 0.236, 0.38, 0.571)[j],
            0.056 + j * 0.005,
            0.027,
        )
    p.air(0.142, 320, 1220, 0.16, 0.07, 0.023)
    p.bronze(0.212 + i * 0.005, 187, 0.19, 0.023)
    return p.render(-5.5)


def relief():
    p = Resonator(0.386, 8814)
    p.air(0, 1250, 5240, 0.4, 0.035, 0.001)
    p.tone(0.003, 712, 0.45, 0.066, 0.003, -190, 0.029)
    p.tone(0.022, 1042, 0.27, 0.093, 0.007, -205, 0.013)
    p.tone(0.021, 1071, 0.21, 0.087, 0.009, -205, 0.029)
    p.bronze(0.066, 351, 0.28, 0.062)
    return p.render(-6.0)


def stop():
    p = Resonator(0.19, 8820)
    p.bronze(0, 574, 0.19, 0.023)
    p.air(0.001, 1310, 5500, 0.21, 0.015)
    p.bronze(0.026, 238, 0.64, 0.031)
    p.tone(0.034, 179, 0.31, 0.046, slide=75)
    p.air(0.027, 291, 1862, 0.33, 0.017)
    return p.render(-5.0)


def drain():
    p = Resonator(1.23, 8830)
    p.bronze(0.002, 181, 0.33, 0.126)
    p.air(0.0003, 1723, 7084, 0.26, 0.227, 0.031)
    p.air(0.042, 485, 960, 0.24, 0.279, 0.087)
    p.air(0.186, 158, 380, 0.14, 0.296, 0.086)
    p.tone(0.056, 474, 0.12, 0.203, 0.017, slide=267, curve=0.244)
    for t in [0.029, 0.158, 0.337, 0.717, 0.764]:
        p.tone(t, 708, 0.054, 0.046, 0.006, slide=-348, curve=0.013)
    return p.render(-6.7)


def hydraulic():
    p = Resonator(1.59, 8831)
    p.bronze(0, 147, 0.34, 0.10)
    p.air(0, 191, 500, 0.33, 0.36, 0.067)
    p.air(0.132, 643, 1010, 0.22, 0.351, 0.118)
    p.tone(0.09, 369, 0.18, 0.40, 0.08, slide=-205, curve=0.314)
    p.tone(0.019, 181, 0.17, 0.526, 0.14, slide=-88, curve=0.222)
    for j, pos in enumerate([0.24, 0.324, 0.428, 0.56, 0.71, 0.88, 1.105]):
        p.bronze(pos, 263 + j * 13, 0.088, 0.023)
        p.air(pos, 333, 1670, 0.072, 0.02)
    return p.render(-6.5)


def backflow():
    # Two pipes drain into one resonant cavity, then the motor winds down.
    p = Resonator(2.97, 8833)
    p.air(0, 320, 1501, 0.19, 0.206, 0.014)
    p.tone(0.002, 155, 0.27, 0.236, 0.01, slide=130, curve=0.158)
    p.bronze(0.071, 130, 0.26, 0.116)
    for at, f in [(0.119, 255), (0.406, 331)]:
        p.tone(at, f, 0.204, 0.144, 0.007, slide=50, curve=0.082)
        p.air(at, 234, 723, 0.181, 0.286, 0.071)
        p.air(at + 0.036, 1610, 5471, 0.072, 0.379, 0.103)
    for _ in range(145):
        onset = p.rng.uniform(0.18, 2.13)
        ht = p.rng.uniform(270, 1283)
        p.tone(
            onset,
            ht * 1.34,
            p.rng.uniform(0.02, 0.091),
            0.021,
            0.001,
            slide=-ht * 0.58,
            curve=0.016,
        )
    p.tone(0.64, 144, 0.231, 0.793, 0.26, slide=170, curve=0.56)
    p.air(0.69, 859, 4961, 0.153, 0.414, 0.211)
    p.air(0.638, 232, 931, 0.216, 0.546, 0.173)
    p.bronze(1.731, 196, 0.131, 0.241)
    p.bronze(2.211, 294, 0.096, 0.112)
    return p.render(-6.0)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--audition", action="store_true")
    parser.add_argument("--out", type=Path, default=OUT)
    options = parser.parse_args()
    options.out.mkdir(parents=True, exist_ok=True)
    signals = {
        "fracture": shard(0),
        "split": shard(1),
        "unclamp": settlement(),
        "hand_return": settlement(ticket=False),
        "draft": draught(0),
        "scuff": draught(1),
        "sweep": draught(2),
        "ceramic": relief(),
        "detent": stop(),
        "bleed": drain(),
        "lift": hydraulic(),
        "quench": backflow(),
        "cab_return": cab_return(),
        "plate_receipt": plate_receipt(),
    }
    for key, signal in signals.items():
        wavfile.write(options.out / (key + ".wav"), RATE, signal)
        rate, decoded = wavfile.read(options.out / (key + ".wav"))
        assert rate == RATE and np.array_equal(signal, decoded)
        x = decoded / 32768.0
        lead = np.flatnonzero(abs(x) > 0.002)[0] / RATE
        crest = 20 * np.log10(np.max(abs(resample_poly(x, 4, 1))))
        rms = 10 * np.log10(np.mean(x**2))
        assert signal[0] == signal[-1] == 0
        assert -8.0 < crest < -3.95
        if key == "plate_receipt":
            assert 0.068 <= lead < 0.070
        else:
            assert lead < 0.01
        print(
            f"{key:<10} {len(x) / RATE:.3f}s {crest:5.2f} dBTP {rms:5.2f} dBFS {lead * 1000:4.1f} ms"
        )
    if options.audition:
        DRAW.mkdir(exist_ok=True, parents=True)
        pause = np.zeros(int(RATE * 0.23), dtype="<i2")
        for group, takes in (
            ("touch", list(signals.values())[:7]),
            ("valves", list(signals.values())[7:12]),
            ("cab", [signals["cab_return"], signals["plate_receipt"]]),
        ):
            wavfile.write(
                DRAW / (group + ".wav"),
                RATE,
                np.concatenate([chunk for x in takes for chunk in (x, pause)]),
            )
    print(f"GREYLINE_SFX_RESULT files={len(signals)} failures=0")


if __name__ == "__main__":
    main()
