"""Render two original cues for Seven. Pass an output directory to rebuild the Ogg files.
Requires NumPy, SciPy, pyloudnorm and ffmpeg with libvorbis. No samples are used.
"""

import os
import subprocess
import sys
from pathlib import Path

import numpy as np
import pyloudnorm as pyln
from scipy import signal

RATE = 44100
BEAT = 60 / 72
FRAMES = round(48 * BEAT * RATE)
TAU = 2 * np.pi

# Sixteen bars in three. The two openings have a shared seven-note call.
# The last note hangs over the bridge, then falls into place in the coach.
# Each row holds the bass, three inner voices and the timed right-hand notes.
NIGHT = [
    (38, 50, 53, 57, [(0.19, 69), (1.04, 76), (1.72, 74)]),
    (34, 50, 53, 60, [(0.03, 77), (0.98, 76), (1.51, 72), (2.13, 69)]),
    (43, 50, 58, 62, [(1.06, 67), (1.78, 69), (2.34, 70)]),
    (33, 52, 55, 62, [(0.10, 64)]),
    (38, 48, 53, 57, [(0.27, 69), (1.03, 76), (1.83, 74)]),
    (41, 48, 57, 60, [(0.09, 79), (1.52, 77), (2.1, 76)]),
    (36, 48, 55, 62, [(0.08, 72), (0.62, 74), (1.5, 76)]),
    (34, 50, 53, 57, [(0.15, 65), (1.82, 69)]),
    (43, 50, 58, 62, [(0.04, 70), (1.10, 77), (1.69, 74), (2.44, 72)]),
    (36, 48, 55, 64, [(0.19, 67), (1.74, 74)]),
    (41, 48, 57, 64, [(0.14, 72), (1.14, 69), (2.02, 67)]),
    (40, 50, 55, 58, [(0.44, 65), (1.71, 64)]),
    (38, 50, 53, 57, [(0.22, 69), (1.15, 76), (1.79, 74)]),
    (34, 50, 53, 60, [(0.11, 77), (0.98, 76), (1.53, 72)]),
    (33, 52, 55, 62, [(0.16, 69), (1.35, 64)]),
    (33, 45, 52, 55, [(0.08, 62), (1.02, 64)]),
]
DAWN = [
    (38, 50, 54, 59, [(0.19, 69), (1.04, 76), (1.72, 74)]),
    (43, 50, 55, 59, [(0.03, 78), (0.98, 76), (1.51, 73), (2.13, 74)]),
    (47, 54, 57, 62, [(1.02, 71), (1.81, 69)]),
    (45, 52, 57, 61, [(0.17, 64), (1.22, 69)]),
    (43, 50, 55, 59, [(0.21, 71), (1.06, 78), (1.77, 76)]),
    (42, 50, 57, 62, [(0.08, 81), (1.18, 78), (2.11, 74)]),
    (40, 50, 55, 59, [(0.04, 71), (0.55, 73), (1.24, 74)]),
    (45, 52, 55, 61, [(0.08, 69), (1.54, 76)]),
    (47, 54, 59, 62, [(0.09, 78), (0.71, 76), (1.17, 74), (2.08, 71)]),
    (42, 52, 57, 61, [(0.08, 69), (1.52, 73)]),
    (43, 50, 55, 62, [(0.16, 74), (1.12, 71), (1.82, 69)]),
    (45, 52, 55, 62, [(0.08, 64), (1.38, 67), (2.15, 69)]),
    (43, 50, 55, 59, [(0.20, 69), (1.10, 76), (1.72, 74)]),
    (45, 52, 57, 61, [(0.09, 78), (1.06, 76), (1.68, 73)]),
    (38, 50, 54, 59, [(0.07, 74), (1.80, 69)]),
    (38, 45, 54, 59, [(0.02, 62)]),
]


def envelope(x):
    return np.sin(np.clip(x, 0, 1) * np.pi / 2) ** 2


class Ensemble:
    def __init__(self, home):
        self.rng = np.random.default_rng(742 + int(home))
        self.x = np.zeros((FRAMES, 2))

    def air(self, t, low, high):
        w = self.rng.normal(size=len(t))
        sos = signal.butter(2, (low, high), btype="band", fs=RATE, output="sos")
        w = signal.sosfilt(sos, w)
        return w / w.std()

    def play(self, kind, pitch, at, beats, level, pan):
        # Wrap notes, pedal and room across the head of the loop.
        duration = beats * BEAT
        t = np.arange(round(RATE * duration)) / RATE
        f = 440 * 2 ** ((pitch - 69) / 12 + self.rng.normal(0, 0.0007))
        w = TAU * f
        phase = w * (t + 0.00013 * (1 - np.exp(-33 * t)))
        if kind == "felt":
            # Two slightly spread strings. Hammer position suppresses partials 6 and 12.
            decay = 0.65 * (330 / f) ** 0.29
            y = np.zeros_like(t)
            for k, g in enumerate(
                [1, 0.44, 0.235, 0.082, 0.042, 0.009, 0.031, 0.022, 0.009, 0.006], 1
            ):
                ph = k * (1 + 0.000074 * k * k) * phase + self.rng.uniform(-0.45, 0.45)
                twin = 0.57 * np.sin(ph) + 0.43 * np.sin(ph * 1.0015)
                y += (
                    g
                    * twin
                    * (
                        0.66 * np.exp(-t * k**0.62 / decay)
                        + 0.34 * np.exp(-t * k**0.56 / (2.6 * decay))
                    )
                )
            y += (
                0.064 * self.air(t, 330, 2450) + 0.034 * self.air(t, 2100, 6700)
            ) * np.exp(-t / 0.021)
            y *= envelope(t / 0.006) * envelope((duration - t) / 0.29)
        elif kind == "bow":
            y = np.zeros_like(t)
            for drift in [-0.003, 0.0004, 0.0027]:
                vib = self.rng.uniform(4.32, 5.23)
                vibrato = (
                    0.000088
                    * envelope(t / 0.65)
                    * np.sin(TAU * vib * t + self.rng.uniform(-3, 3))
                )
                ph = w * (t * (1 + drift) + vibrato - 0.0004 * (1 - np.exp(-15 * t)))
                for k, g in enumerate(
                    [1, 0.46, 0.27, 0.13, 0.067, 0.051, 0.027, 0.017], 1
                ):
                    y += g / 2 * np.sin(k * ph + self.rng.uniform(-2, 2))
            y += 0.019 * self.air(t, 430, 3500)
            y *= (
                (0.64 + 0.36 * np.sin(np.pi * t / duration))
                * envelope(t / 0.66)
                * envelope((duration - t) / 0.87)
            )
        elif kind == "reed":
            ph = w * (
                t
                + 0.00013 * envelope(t / 0.5) * np.sin(29 * t)
                - 0.0008 * (1 - np.exp(-14 * t))
            )
            y = (
                np.sin(ph)
                + 0.13 * np.sin(2 * ph)
                + 0.20 * np.sin(3 * ph)
                + 0.042 * np.sin(5 * ph)
            )
            y += self.air(t, 870, 3850) * (0.021 + 0.032 * np.exp(-t / 0.15))
            y *= envelope(t / 0.24) * envelope((duration - t) / 0.39)
        elif kind == "chime":
            y = np.sin(phase) + (
                0.32 * np.sin(2.002 * phase) + 0.17 * np.sin(4.12 * phase)
            ) * np.exp(-4 * t)
            y *= envelope(t / 0.004) * np.exp(-2 * t) * envelope((duration - t) / 0.4)
        elif kind == "rail":
            y = (
                0.31 * self.air(t, 110, 450)
                + 0.14 * self.air(t, 1200, 4000)
                + np.sin(phase)
            )
            y *= (
                envelope(t / 0.004)
                * np.exp(-t / 0.029)
                * envelope((duration - t) / 0.02)
            )
        else:
            raise ValueError(kind)
        v = y[:, None] * level * np.sqrt([1 - pan, 1 + pan])
        start = round((at * BEAT + self.rng.normal(0, 0.009)) * RATE) % FRAMES
        n = min(len(v), FRAMES - start)
        self.x[start : start + n] += v[:n]
        self.x[: len(v) - n] += v[n:]

    def master(self):
        # Circular convolution. Diffuse late reflections progressively lose high frequencies.
        x = self.x
        direct = x.mean(axis=1)
        for i in range(2):
            t = np.arange(3 * RATE) / RATE
            h = self.air(t, 230, 3000) * np.exp(-2.75 * t) + 0.7 * self.air(
                t, 120, 980
            ) * np.exp(-2.26 * t)
            h += 0.6 * self.air(t, 1000, 6800) * np.exp(-5.6 * t)
            h *= envelope((t - 0.049) / 0.09) * envelope((3 - t) / 0.27)
            h *= 0.29 / np.linalg.norm(h)
            for early, weight in (
                (0.021, 0.12),
                (0.030, 0.085),
                (0.049, 0.08),
                (0.076, 0.06),
                (0.092, 0.044),
            ):
                h[round(RATE * (early + self.rng.uniform(-0.004, 0.004)))] += weight
            x[:, i] += np.fft.irfft(np.fft.rfft(direct) * np.fft.rfft(h, FRAMES))
        x = np.tanh(x * 0.66)
        sos = signal.butter(2, (46, 10500), btype="band", fs=RATE, output="sos")
        x = signal.sosfilt(sos, np.vstack([x[-RATE:], x]), axis=0)[RATE:]
        gain = -18.6 - pyln.Meter(RATE).integrated_loudness(x)
        return x * 10 ** (gain / 20)


def write_song(home):
    group = Ensemble(home)
    play = group.play
    tune = DAWN if home else NIGHT
    swells = [
        0.90,
        0.85,
        0.72,
        0.52,
        0.87,
        0.91,
        0.70,
        0.56,
        0.85,
        0.88,
        0.67,
        0.59,
        0.82,
        0.73,
        0.55,
        0.35,
    ]
    for i, (bass, low, mid, high, notes) in enumerate(tune):
        a, v = i * 3, swells[i]
        play("felt", bass, a + 0.05, 3.49, 0.41 * v, -0.15)
        play("bow", bass + 12, a - 0.18, 3.58, 0.16 * v, 0.13)
        play("bow", mid, a + 0.11, 3.31, 0.21 * v, -0.44)
        play("bow", high, a - 0.11, 3.32, 0.14 * v, 0.48)
        arpeggio = (
            [(0.57, low), (1.48, high), (2.50, mid)]
            if i % 2 == 0
            else [(0.16, low), (0.69, mid), (1.93, high)]
        )
        if i in (3, 7, 14, 15):
            arpeggio = arpeggio[:1]
        for j, (pos, pitch) in enumerate(arpeggio):
            play(
                "felt",
                pitch,
                a + pos,
                2.25,
                0.31 * v * (1 - j * 0.17),
                -0.29 + 0.34 * j,
            )
        for j, (pos, pitch) in enumerate(notes):
            loud = 0.61 * (0.42 + 0.58 * v) * [1, 0.96, 0.88, 0.83][j]
            play("felt", pitch, a + pos, 2.56, loud, 0.08)
            if j == 0 and i in (0, 1, 5, 9, 12, 14):
                play("chime", pitch + 12, a + pos + 0.016, 2.14, 0.18 * loud, 0.41)
        if i in (3, 4, 5, 6, 9, 10, 11, 12, 13, 14):
            play("reed", high, a + 0.23, 2.93, 0.16 * v, -0.23)
        if 2 <= i <= 13:
            for pos, pitch, vel, pan in [
                (0.02, 48, 0.075, -0.28),
                (0.33, 57, 0.034, 0.22),
                (1.56, 50, 0.045, 0.26),
            ]:
                play("rail", pitch, a + pos, 0.19, vel * v, pan)
    # A higher answer from the window on the return.
    for time, pitch, span, strength in (
        [
            (7.70, 76, 1.3, 0.12),
            (8.88, 78, 2.7, 0.16),
            (24.1, 81, 2.6, 0.09),
            (34.7, 76, 1.5, 0.085),
            (42.3, 78, 1.8, 0.12),
            (44.04, 76, 1.1, 0.09),
            (45, 74, 2.31, 0.12),
        ]
        if home
        else [
            (8.22, 74, 1.4, 0.12),
            (9.48, 76, 1.61, 0.12),
            (21.3, 74, 2.1, 0.11),
            (43.2, 69, 2.33, 0.10),
        ]
    ):
        play("reed", pitch, time, span, strength, 0.19)
    return group.master()


def render(out, home):
    out.mkdir(exist_ok=True, parents=True)
    path = out / ("window_seat.ogg" if home else "night_walk.ogg")
    x = write_song(home)
    ff = os.getenv("FFMPEG", "ffmpeg")
    subprocess.run(
        [
            ff,
            "-v",
            "error",
            "-y",
            "-f",
            "f32le",
            "-ar",
            str(RATE),
            "-ac",
            "2",
            "-i",
            "pipe:0",
            "-c:a",
            "libvorbis",
            "-q:a",
            "3",
            "-map_metadata",
            "-1",
            str(path),
        ],
        input=x.astype("<f4").tobytes(),
        check=True,
    )
    y = np.frombuffer(
        subprocess.check_output(
            [ff, "-v", "error", "-i", str(path), "-f", "f32le", "pipe:1"]
        ),
        dtype="<f4",
    ).reshape(-1, 2)
    peak = 20 * np.log10(np.max(np.abs(signal.resample_poly(y, 4, 1, axis=0))))
    lufs = pyln.Meter(RATE).integrated_loudness(y)
    print(
        path.name,
        len(y),
        path.stat().st_size,
        "bytes",
        peak,
        "dBTP",
        lufs,
        "LUFS",
        np.corrcoef(y.T)[0, 1],
        "r",
        y[0] - y[-1],
        np.max(abs(np.diff(y, axis=0))),
        flush=True,
    )
    assert len(y) == FRAMES and path.stat().st_size < 512 * 1024
    assert abs(lufs + 18.6) < 0.6 and peak < -2
    assert np.linalg.norm(y[0] - y[-1]) < 0.015
    assert np.corrcoef(y.T)[0, 1] > 0.28


if __name__ == "__main__":
    for home in (False, True):
        render(Path(sys.argv[1]), home)
    print("SEVEN_MORNING_SCORE_RESULT cues=2 failures=0")
