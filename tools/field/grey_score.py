"""Render the two Grey Line chapters with a small synthetic pit orchestra.

Run with --install to write the ten non-looping Vorbis files into the project.
By default write a listening print and a mix report under tmp/ instead. The
short relay accent still comes from score_forge.py. No external samples.
"""

import argparse
from dataclasses import dataclass
from pathlib import Path
import re
import shutil
import subprocess

import numpy as np
import pyloudnorm as pyln
from scipy import ndimage, signal
from scipy.io import wavfile


ROOT = Path(__file__).resolve().parents[2]
AUDIO = ROOT / "audio"
STORY = ROOT / "game/induction/last_train_story.gd"
RATE = 32000
PI2 = np.pi * 2
METER = pyln.Meter(RATE)
TITLE = {
    0: "red_signal",
    5: "winch",
    7: "reservation",
    9: "departure",
    12: "forty_eight",
    20: "blackout",
    21: "downstairs",
    22: "gantry",
    23: "current",
    24: "last_seat",
}
# Trim, then default settings. Report a conservative, dual-mono voice balance.
MUSIC_GAIN = 10 ** (-8.0 / 20) * 0.8
VOICE_GAIN = 10 ** (-0.5 / 20)
RAIL_DB = {
    "radio": -13,
    "reply": -13,
    "flood": -11,
    "knock": -11,
    "fare": -12,
    "gate": -10,
    "train": -9,
    "distant": -13,
}


@dataclass
class Line:
    key: str
    start: float
    length: float
    cue: str

    def voice_at(self):
        return self.start + {"listen": 0.8, "escape": 0.5}.get(self.key, 0.11)


def dialogue():
    """Read timings from the game. Inserts, reaction shots and rests share one clock."""
    score = {}
    lines = STORY.read_text().split("var sequences: ")[1].splitlines()
    for line in lines:
        order = re.match(r"\s*(\d+): \[", line)
        if order:
            group = score[int(order[1])] = []
            clock = 0.0
        beat = re.search(r'Beat.new\("(\w+)", ([.\d]+), &"\w+", &"\w+", &"(\w*)"', line)
        if beat:
            expected = f'preload("res://audio/rail_english/{beat[1]}.wav")'
            if expected not in line:
                raise ValueError(f"Missing English performance for {beat[1]}")
            length = float(beat[2])
            group.append(Line(beat[1], clock, length, beat[3]))
            clock += length
    assert set(score) == set(TITLE) and sum(map(len, score.values())) == 32
    return score


def db(value):
    return 20 * np.log10(np.maximum(value, 1e-12))


def highpass(data, hz):
    return signal.sosfilt(
        signal.butter(2, hz, "highpass", fs=RATE, output="sos"), data, axis=0
    )


def lowpass(data, hz):
    return signal.sosfilt(signal.butter(2, hz, fs=RATE, output="sos"), data, axis=0)


def ramp(t, seconds):
    return np.sin(np.minimum(1.0, np.maximum(t, 0.0) / seconds) * PI2 / 4.0) ** 2


def window(t, length, attack, release):
    return ramp(t, attack) * ramp(length - t, release)


def load_sample(path):
    rate, data = wavfile.read(path)
    x = signal.resample_poly(data.astype(float) / 32768.0, RATE, rate, axis=0)
    return x if x.ndim == 2 else np.repeat(x[:, None], 2, axis=1)


def place(destination, seconds, x):
    i = round(seconds * RATE)
    n = min(len(x), len(destination) - i)
    if n > 0:
        destination[i : i + n] += x[:n]


class Pit:
    """A station piano, porcelain, bowed metal, brass, strings and the moving track."""

    def __init__(self, cue, lines):
        self.rng = np.random.default_rng(4700 + cue)
        self.length = round(sum(row.length for row in lines), 4)
        self.mix = np.zeros((round(self.length * RATE), 2))
        self.send = np.zeros_like(self.mix)
        self.voices = np.zeros_like(self.mix)
        self.rail = np.zeros_like(self.mix)
        self.lines = lines
        for line in lines:
            x = load_sample(AUDIO / f"rail_english/{line.key}.wav")
            place(self.voices, line.voice_at(), x * VOICE_GAIN)
            if line.cue:
                x = load_sample(AUDIO / f"last_train/{line.cue}.wav")
                place(self.rail, line.start, x * 10 ** (RAIL_DB[line.cue] / 20))

    def noise(self, t, low, high):
        return highpass(lowpass(self.rng.standard_normal(len(t)), high), low)

    def note(self, instrument, midi, at, length, level, pan=0):
        end = min(length, self.length - at)
        if end <= 0:
            return
        t = np.arange(round(end * RATE)) / RATE
        tone = np.zeros_like(t)
        f = 440 * 2 ** ((midi - 69) / 12)
        omega = PI2 * f
        rng = self.rng
        send = 0.56
        if instrument in ("piano", "glass"):
            # A felt strike or a tiny glazed insulator. A brief shared knock
            # locates the attack, then sympathetic partials drift apart.
            glass = instrument == "glass"
            partials = (
                [
                    (1.0, 1.0, 1.23),
                    (2.009, 0.22, 0.7),
                    (3.946, 0.23, 0.38),
                    (5.418, 0.112, 0.22),
                    (6.723, 0.048, 0.093),
                ]
                if glass
                else [
                    (1.0, 1.0, 1.12),
                    (2.002, 0.514, 0.77),
                    (3.007, 0.33, 0.47),
                    (4.011, 0.138, 0.34),
                    (5.028, 0.055, 0.22),
                    (6.038, 0.038, 0.13),
                ]
            )
            for ratio, weight, decay in partials:
                phase = omega * ratio * t + rng.uniform(-0.22, 0.22)
                pair = 0.62 * np.sin(phase) + 0.38 * np.sin(phase * 1.00194)
                w = decay * (1.12 if midi < 63 else 0.87)
                tone += (
                    weight * pair * (np.exp(-t / w) + 0.23 * np.exp(-t / (2.58 * w)))
                )
            tone += 0.37 * self.noise(t, 120, 1470) * np.exp(-t / 0.016)
            tone *= window(t, end, 0.004 if glass else 0.007, 0.29)
            send = 0.88 if glass else 0.57
        elif instrument in ("viola", "cello", "horn"):
            # Each desk has separate vibrato onset, glide and slow bow pressure.
            horn = instrument == "horn"
            desks = 2 if horn else 3
            for _ in range(desks):
                phase = t * omega * 2 ** (rng.uniform(-6, 6) / 1200)
                breath = 1.0 - np.exp(-t / rng.uniform(0.28, 0.68))
                phase += rng.uniform(0.09, 0.18) * np.exp(-t / 0.087)
                phase += (
                    (0.016 if horn else 0.12)
                    * breath
                    * np.sin(PI2 * rng.uniform(4.36, 5.19) * t + rng.uniform(0, PI2))
                    * (f / 220)
                )
                phase += rng.uniform(0, PI2)
                strand = np.zeros_like(t)
                weights = (
                    (1, 0.92, 0.66, 0.32, 0.15, 0.053, 0.022)
                    if horn
                    else (
                        1,
                        0.62,
                        0.53,
                        0.29,
                        0.19,
                        0.13,
                        0.116,
                        0.08,
                        0.065,
                        0.048,
                        0.04,
                        0.024,
                    )
                )
                for i, w in enumerate(weights, 1):
                    strand += (
                        w * np.sin(i * phase) * (1 if i < 4 else 0.6 + 0.4 * breath)
                    )
                tone += strand * (0.93 + 0.09 * np.sin(t * 2.78 + phase[0]))
            tone /= np.sqrt(desks)
            if not horn:
                tone += self.noise(t, 760, 2870) * (0.066 + 0.132 * np.exp(-t / 0.058))
            tone = lowpass(tone, 1470 if horn else 2720)
            attack = min(0.47 if horn else 0.29, end * 0.28)
            release = min(0.52, end * 0.31)
            tone *= window(t, end, attack, release) * (
                0.63 + 0.37 * np.sin(np.pi * t / end)
            )
            if horn:
                tone = np.tanh(tone * 0.78)
            send = 0.67
        elif instrument == "flue":
            # The air passing through an open window. Small changes in blowing
            # pressure affect both pitch and level. This voice follows the child.
            air = self.noise(t, 980, 4300)
            breath = np.sin(2 * np.pi * rng.uniform(4.68, 5.09) * t)
            phase = (
                omega * t + 0.213 * breath * ramp(t, 0.5) + 0.46 * np.exp(-t / 0.065)
            )
            tone = (
                np.sin(phase) + 0.19 * np.sin(2.001 * phase) + 0.076 * np.sin(3 * phase)
            )
            tone += (0.212 + 0.62 * np.exp(-t / 0.076)) * air
            tone *= window(t, end, min(0.18, end * 0.32), min(0.33, end * 0.45))
            tone *= 0.86 + 0.14 * breath * ramp(t, 0.61)
            send = 0.88
        elif instrument == "steel":
            # The two valves carry the same struck plate, one on each side.
            for ratio, weight, decay in [
                (1, 1, 0.8),
                (2.021, 0.46, 0.38),
                (3.317, 0.23, 0.29),
                (5.82, 0.16, 0.19),
                (7.616, 0.14, 0.4),
                (12.118, 0.12, 0.09),
            ]:
                phi = omega * ratio * t
                tone += (
                    weight
                    * (np.sin(phi) + 0.53 * np.sin(phi * 1.006))
                    * np.exp(-t / decay)
                )
            tone += self.noise(t, 1650, 5700) * 0.71 * np.exp(-t / 0.04)
            tone *= window(t, end, 0.004, 0.11)
            send = 0.71
        elif instrument == "rail":
            # A pitching rim joined to a hollow steel after-ring, alternating
            # against its much quieter second wheel.
            phase = omega * (t - 0.008 * np.exp(-t / 0.014))
            for ratio, amp, seconds in [
                (1, 0.54, 0.148),
                (2.03, 0.33, 0.092),
                (5.27, 0.26, 0.045),
                (8.18, 0.13, 0.092),
                (14.7, 0.122, 0.031),
            ]:
                tone += amp * np.sin(phase * ratio) * np.exp(-t / seconds)
            tone += self.noise(t, 590, 4820) * 0.91 * np.exp(-t / 0.02)
            tone *= window(t, end, 0.0016, 0.054)
            send = 0.33
        elif instrument == "pulse":
            phase = omega * (t - 0.091 * np.exp(-t / 0.041))
            tone = np.tanh(1.44 * np.sin(phase) + 0.33 * np.sin(2 * phase))
            tone += self.noise(t, 160, 1520) * 1.2 * np.exp(-t / 0.041)
            tone *= window(t, end, 0.0027, 0.125) * np.exp(-t / 0.31)
            send = 0.24
        elif instrument == "swell":
            # The sound of air drawn back through the furnace.
            for ratio, amp in [(1, 0.54), (2.012, 0.23), (3.08, 0.18), (5.011, 0.09)]:
                tone += amp * np.sin(omega * ratio * t + rng.uniform(0, PI2))
            tone += self.noise(t, 171, 1760) * 1.85
            tone *= window(t, end, end * 0.92, end * 0.095)
            send = 0.76
        else:
            raise ValueError(instrument)
        # Preserve the shape of strikes but equalise detuned desks; destructive
        # phase alignment is common in a small synthetic string section.
        if instrument in ("viola", "cello", "horn"):
            tone *= 0.566 / max(0.069, np.std(tone))
        stereo = tone[:, None] * np.sqrt([1 - pan, 1 + pan]) * level
        place(self.mix, at, stereo)
        place(self.send, at, stereo * send)

    def harmony(self, at, length, fundamental, notes, level=0.5):
        self.note("cello", fundamental, at, length, level * 1.08, -0.08)
        for i, midi in enumerate(notes):
            self.note(
                "viola",
                midi,
                at + i * 0.051,
                length - i * 0.033,
                level * (0.62 if i == 0 else 0.51),
                [-0.45, 0.46, 0.14][i % 3],
            )

    def tune(self, inst, volume, length, notes, pan=0.06):
        for i, (at, midi, *velocity) in enumerate(notes):
            self.note(
                inst,
                midi,
                at,
                length,
                volume * (velocity[0] if velocity else 1),
                pan + 0.091 * (1 - 2 * (i % 2)),
            )

    def wheels(self, at, interval, pattern, shift=0.0):
        for n, level in enumerate(pattern):
            time = at + n * interval + 0.5 * n * (n - 1) * shift
            if not level:
                continue
            sign = 1 if n % 2 else -1
            self.note("rail", 43 if n % 2 else 38, time, 0.49, level, sign * 0.39)
            self.note("rail", 50, time + 0.13, 0.31, level * 0.58, -sign * 0.21)
            if n % 2 == 0:
                self.note("pulse", 33, time, 0.92, level * 1.06)

    def print_mix(self):
        # One vaulted room. Early taps and a decorrelated, high-damped return.
        t = np.arange(round(2.7 * RATE)) / RATE
        for ch in range(2):
            response = self.noise(t, 182, 3900)
            response = response * np.exp(-3.23 * t) * (t > 0.043)
            response *= 0.42 / np.linalg.norm(response)
            for dt, weight in [
                (0.019, 0.29),
                (0.053, 0.16),
                (0.091, 0.087),
                (0.125, 0.096),
            ]:
                response[round((dt + ch * 0.003) * RATE)] += weight
            room = signal.fftconvolve(self.send[:, ch], response)[: len(self.mix)]
            self.mix[:, ch] += room
        music = highpass(self.mix, 50)
        # Broad dip in the diction band, independent of user volume and FX.
        music -= 0.23 * lowpass(highpass(music, 830), 3050)
        # Pre-write 2.7 dB of ducking under the actual radio takes. Work in
        # 10 ms bins, leave 60 ms of lookahead, no per-frame DSP on mobile.
        blocks = np.max(abs(self.voices[:, 0]).reshape(-1, RATE // 100), axis=1)
        activity = np.clip(blocks / 0.092, 0, 1)
        activity = ndimage.maximum_filter1d(activity, size=24, origin=4)
        envelope = ndimage.gaussian_filter1d(activity, 8)
        t = np.arange(len(music)) / RATE
        gain = np.interp(t, np.arange(len(envelope)) / 100, envelope)
        music *= (10 ** (-2.7 * gain / 20) * window(t, self.length, 0.026, 0.48))[
            :, None
        ]
        music *= 10 ** ((-18.5 - METER.integrated_loudness(music)) / 20)
        return music


def compose(order, p):
    """Through-composed, absolute cue times in seconds. C4 = 60."""
    if order == 0:
        # A-Eb-D, the existing relay bell; the fourth place is empty.
        p.harmony(0.06, 4.26, 38, [45, 50], 0.45)
        p.tune("piano", 0.68, 3.28, [(0.33, 69), (1.55, 63, 0.8), (2.45, 62)], -0.18)
        p.tune("glass", 0.20, 2.72, [(0.35, 81), (2.47, 74)], 0.29)
        p.harmony(3.82, 4.24, 34, [41, 50, 57], 0.40)
        p.note("swell", 38, 5.54, 2.25, 0.35, -0.05)
        p.harmony(7.48, 3.27, 38, [45, 53], 0.49)
        p.harmony(10.28, 2.02, 32, [44, 51], 0.38)
        p.harmony(12.00, 2.95, 33, [45, 52], 0.43)
        p.tune("horn", 0.42, 1.97, [(7.85, 57), (9.17, 51), (10.51, 50)], -0.21)
        p.tune(
            "piano",
            0.48,
            2.4,
            [
                (4.21, 57),
                (5.61, 65, 0.66),
                (6.31, 64, 0.74),
                (7.04, 62),
                (11.96, 52),
                (12.64, 57),
                (13.31, 64),
                (13.98, 63),
            ],
            0.21,
        )
        p.wheels(
            3.54,
            0.72,
            [
                0.19,
                0,
                0.17,
                0.13,
                0.26,
                0.16,
                0.27,
                0.18,
                0.28,
                0.19,
                0.22,
                0.28,
                0.31,
                0.24,
                0.14,
            ],
        )
    elif order == 5:
        # The approaching clatter cuts off as Seven identifies the winch.
        p.harmony(0.0, 3.14, 36, [48, 55], 0.43)
        p.harmony(2.67, 2.45, 35, [42, 50], 0.48)
        p.wheels(
            0.14, 0.53, [0.31, 0.22, 0.32, 0.22, 0.41, 0.27, 0.41, 0.38, 0.51], -0.005
        )
        p.tune(
            "piano",
            0.61,
            2.0,
            [(0.26, 55), (1.31, 62), (2.38, 63), (3.44, 66), (4.43, 69)],
            -0.31,
        )
        p.note("swell", 42, 2.63, 2.14, 0.33)
        p.harmony(4.77, 3.36, 33, [45, 52], 0.35)
        p.tune("horn", 0.39, 1.78, [(5.32, 50), (6.63, 52)], -0.11)
        p.tune("glass", 0.34, 2.0, [(5.18, 74), (6.76, 76)], 0.41)
        p.tune(
            "steel", 0.22, 1.57, [(0.78, 50), (1.83, 53), (2.90, 57), (3.93, 62)], -0.38
        )
    elif order == 7:
        # The first appearance of the child. A third replaces the tritone.
        p.harmony(0.05, 3.13, 38, [45, 53], 0.37)
        p.harmony(2.67, 3.21, 41, [48, 57], 0.37)
        p.harmony(5.53, 2.88, 34, [53, 57], 0.41)
        p.harmony(8.23, 1.74, 36, [43, 52], 0.41)
        p.tune(
            "piano",
            0.72,
            3.1,
            [
                (0.5, 57),
                (1.46, 65),
                (2.41, 62, 0.66),
                (3.21, 60),
                (4.68, 65, 0.62),
                (5.54, 69),
                (6.41, 65),
                (7.36, 62),
                (9.05, 67),
            ],
            -0.18,
        )
        p.tune("glass", 0.32, 2.6, [(5.58, 81), (6.45, 77), (7.4, 74)], 0.32)
        p.note("viola", 64, 8.04, 1.69, 0.28, 0.39)
        p.tune(
            "flue",
            0.245,
            1.33,
            [(5.70, 65), (6.89, 69, 0.68), (8.06, 67, 0.8), (9.02, 64, 0.64)],
            0.24,
        )
    elif order == 9:
        # Leave the first two seconds to the lever and the physical bell.
        # Twin wheel strokes accelerate until the driver is safe.
        p.note("swell", 38, 0.94, 1.52, 0.39)
        p.harmony(2.20, 2.47, 38, [45, 53], 0.52)
        p.harmony(4.21, 2.39, 34, [41, 50], 0.53)
        p.harmony(6.18, 2.77, 41, [48, 57], 0.46)
        p.harmony(8.60, 1.78, 36, [48, 55], 0.49)
        p.harmony(10.05, 2.19, 38, [45, 51], 0.40)
        p.tune(
            "horn",
            0.56,
            1.54,
            [
                (2.23, 50),
                (3.09, 57, 0.73),
                (4.21, 58),
                (5.56, 62, 0.71),
                (6.32, 65, 0.85),
                (7.72, 60),
                (8.72, 55),
                (10.11, 51, 0.61),
            ],
            -0.12,
        )
        p.tune(
            "piano",
            0.58,
            2.27,
            [
                (2.29, 50),
                (3.37, 57),
                (4.27, 62),
                (5.33, 65),
                (6.24, 69),
                (7.09, 72),
                (8.08, 74),
                (9.27, 69),
                (10.11, 63),
                (11.11, 62),
            ],
            0.21,
        )
        p.wheels(
            2.09,
            0.63,
            [
                0.39,
                0.27,
                0.42,
                0.22,
                0.45,
                0.26,
                0.46,
                0.28,
                0.39,
                0.27,
                0.36,
                0.28,
                0.33,
                0.27,
                0.25,
                0.18,
            ],
            -0.019,
        )
    elif order == 12:
        # The driver reports 47. Hold the missing count; the child answers
        # with a fourth, high D after her final word.
        p.harmony(0.08, 4.95, 38, [45, 50], 0.39)
        p.tune("piano", 0.73, 3.25, [(0.38, 69), (1.59, 63, 0.76), (2.49, 62)], -0.18)
        p.harmony(4.52, 3.14, 34, [41, 53], 0.40)
        p.harmony(7.23, 2.71, 41, [48, 57], 0.48)
        p.harmony(9.45, 3.57, 38, [45, 53, 64], 0.42)
        p.tune(
            "piano",
            0.73,
            3.59,
            [
                (5.07, 69),
                (5.98, 65),
                (6.74, 62),
                (7.53, 74),
                (8.53, 72, 0.71),
                (9.54, 69),
                (10.55, 65, 0.69),
                (11.37, 64),
            ],
            -0.24,
        )
        p.tune(
            "glass",
            0.36,
            3.24,
            [(5.12, 81), (6.01, 77), (6.78, 74), (7.58, 86), (11.41, 76)],
            0.34,
        )
        p.tune(
            "viola",
            0.257,
            1.67,
            [(7.28, 65), (8.52, 64), (9.56, 62), (11.10, 57)],
            0.28,
        )
        p.tune(
            "flue",
            0.26,
            1.48,
            [(7.52, 74), (8.84, 69, 0.71), (10.01, 65, 0.85), (11.31, 64, 0.74)],
            0.18,
        )
    elif order == 20:
        # The mechanical rhythm breaks into threes as the last light goes.
        p.harmony(0.06, 4.82, 38, [45, 50], 0.41)
        p.harmony(4.29, 4.55, 34, [46, 53], 0.43)
        p.harmony(8.44, 2.87, 36, [48, 55], 0.49)
        p.harmony(10.86, 2.44, 33, [45, 52], 0.53)
        p.harmony(13.09, 3.53, 38, [50, 57], 0.34)
        p.tune(
            "glass", 0.39, 2.84, [(0.62, 74), (1.66, 72), (2.73, 69), (3.92, 63)], 0.33
        )
        p.tune(
            "piano",
            0.68,
            2.82,
            [
                (0.63, 62),
                (1.64, 60),
                (2.72, 57),
                (3.91, 51),
                (4.8, 50),
                (6.04, 58),
                (7.31, 62),
                (8.6, 60),
                (9.81, 55),
                (11.09, 52),
                (12.22, 57),
            ],
            -0.24,
        )
        p.note("swell", 36, 6.49, 2.08, 0.38, -0.07)
        p.tune(
            "horn",
            0.41,
            2.34,
            [(4.88, 46), (6.69, 53), (8.68, 55), (10.47, 57), (11.95, 52)],
            0.14,
        )
        p.wheels(
            4.78,
            0.413,
            [
                0.31,
                0.15,
                0.17,
                0.29,
                0.15,
                0.18,
                0.36,
                0.22,
                0.21,
                0.42,
                0.22,
                0.31,
                0.44,
                0.28,
                0.24,
                0.46,
                0.25,
                0.24,
                0.43,
                0.26,
            ],
        )
        p.tune("piano", 0.58, 3.0, [(13.27, 69), (14.08, 65), (14.93, 62)], -0.1)
        p.note("glass", 76, 15.58, 1.02, 0.29, 0.28)
        p.tune(
            "steel",
            0.24,
            2.39,
            [(4.91, 46), (7.31, 50), (9.75, 48), (12.21, 45)],
            -0.35,
        )
        p.tune("steel", 0.19, 1.65, [(6.04, 53), (8.56, 55), (11.10, 52)], 0.32)
    elif order in (21, 22):
        # The two drains invert the same five-note figure. The first
        # completed valve determines whether the line descends or rises.
        rise = order == 22
        p.harmony(0.06, 3.55, 33 if rise else 38, [45, 52 if rise else 53], 0.39)
        p.harmony(3.07, 3.73, 38 if rise else 33, [45, 53 if rise else 52], 0.41)
        line = [52, 57, 62, 65, 69] if rise else [69, 65, 62, 57, 52]
        p.tune(
            "piano",
            0.67,
            2.58,
            [(0.46 + i * 0.693, n) for i, n in enumerate(line)],
            -0.22,
        )
        p.tune(
            "glass", 0.34, 2.15, [(3.31, line[-1] + 12), (5.23, line[-2] + 12)], 0.34
        )
        p.tune(
            "horn", 0.38, 1.98, [(3.13, line[-2] - 12), (4.94, line[-1] - 12)], -0.12
        )
        p.wheels(0.25, 0.697, [0.17, 0.11, 0.24, 0.16, 0.28, 0.19, 0.25, 0.16, 0.19])
        p.tune(
            "steel",
            0.21,
            2.27,
            [(0.42, line[0] - 12), (1.87, line[2] - 12), (3.24, line[4] - 12)],
            0.39 if rise else -0.39,
        )
    elif order == 23:
        # Both branches resolve together at the switch to blue light.
        p.harmony(0.04, 4.22, 33, [45, 52], 0.43)
        p.harmony(3.77, 2.58, 38, [45, 53], 0.43)
        p.harmony(5.86, 2.26, 34, [41, 53], 0.49)
        p.harmony(7.6, 3.55, 36, [43, 52, 62], 0.43)
        p.tune(
            "piano",
            0.59,
            2.7,
            [
                (0.43, 52),
                (1.12, 57),
                (1.81, 62),
                (2.50, 65),
                (3.19, 69),
                (4.61, 62),
                (5.34, 65),
                (6.02, 69),
                (7.49, 67),
                (8.96, 64),
                (9.69, 62),
            ],
            -0.29,
        )
        p.tune(
            "glass",
            0.32,
            2.76,
            [
                (0.43, 81),
                (1.12, 77),
                (1.81, 74),
                (2.50, 69),
                (3.19, 64),
                (3.92, 86),
                (6.08, 81),
                (7.53, 79),
            ],
            0.32,
        )
        p.note("swell", 45, 1.97, 1.81, 0.32)
        p.tune(
            "horn",
            0.34,
            1.82,
            [(3.83, 50), (5.14, 53), (6.61, 57), (7.61, 55), (9.17, 52)],
            -0.09,
        )
        p.tune("steel", 0.17, 1.72, [(0.44, 40), (1.82, 50), (3.19, 57)], -0.39)
        p.tune("steel", 0.17, 1.72, [(0.44, 57), (1.82, 50), (3.19, 40)], 0.39)
        p.tune(
            "flue",
            0.244,
            1.6,
            [(3.87, 74), (5.27, 72, 0.71), (6.61, 69, 0.85), (7.99, 67, 0.74)],
            0.21,
        )
    elif order == 24:
        # A single player waiting, then the child's answer. The absent fourth
        # seat is filled a last time by Seven. Only now does F rise to F#.
        p.harmony(0.08, 4.61, 38, [45, 53], 0.41)
        p.harmony(4.03, 3.98, 34, [41, 50, 57], 0.43)
        p.harmony(7.64, 2.96, 41, [48, 57], 0.38)
        p.harmony(10.08, 2.10, 36, [43, 52], 0.43)
        p.harmony(11.64, 2.87, 38, [45, 53, 60], 0.52)
        p.harmony(14.11, 2.54, 34, [41, 50, 57], 0.48)
        p.harmony(16.03, 2.67, 33, [45, 52, 62], 0.39)
        p.harmony(18.12, 3.46, 38, [45, 54, 64], 0.49)
        p.tune(
            "piano",
            0.69,
            3.48,
            [
                (0.58, 69),
                (1.79, 63, 0.8),
                (2.69, 62),
                (4.23, 57, 0.83),
                (5.26, 62),
                (6.26, 65, 0.78),
                (7.87, 69),
                (8.76, 65),
                (9.56, 62),
                (10.40, 74),
                (11.9, 72),
                (12.67, 69, 0.78),
                (13.42, 65, 0.68),
                (14.21, 62),
                (15.02, 57, 0.66),
                (15.88, 60),
                (16.59, 69),
                (17.42, 64),
                (18.24, 62),
                (19.12, 74),
            ],
            -0.22,
        )
        p.tune(
            "glass",
            0.27,
            2.66,
            [
                (4.26, 69),
                (5.30, 74),
                (6.31, 77),
                (7.91, 81),
                (8.8, 77),
                (9.59, 74),
                (10.44, 86),
                (15.89, 72),
                (19.16, 86),
            ],
            0.37,
        )
        p.tune(
            "horn",
            0.34,
            2.15,
            [(10.31, 48), (11.82, 50), (13.32, 53), (14.85, 57)],
            -0.17,
        )
        p.tune(
            "viola",
            0.28,
            1.76,
            [
                (11.93, 65),
                (13.47, 64),
                (14.93, 62),
                (16.56, 61),
                (18.16, 62),
                (19.36, 69, 0.72),
            ],
            0.30,
        )
        p.note("swell", 45, 17.58, 0.83, 0.18)
        p.note("piano", 38, 18.21, 3.35, 0.57, 0.04)
        p.note("piano", 66, 18.32, 3.22, 0.33, 0.08)
        p.tune(
            "flue",
            0.19,
            1.52,
            [(7.89, 69), (9.19, 65, 0.73), (10.39, 74), (11.82, 72, 0.78)],
            0.27,
        )
        p.tune(
            "flue",
            0.25,
            1.6,
            [(16.56, 69, 0.68), (17.64, 64, 0.71), (18.68, 66), (19.75, 69, 0.75)],
            0.26,
        )
        p.note("flue", 74, 19.16, 2.28, 0.21, -0.27)
    else:
        raise ValueError(order)
    return p.print_mix()


def ffmpeg():
    executable = shutil.which("ffmpeg")
    if executable:
        return executable
    import imageio_ffmpeg

    return imageio_ffmpeg.get_ffmpeg_exe()


def encode(path, data):
    command = [
        ffmpeg(),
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
        "-map_metadata",
        "-1",
        "-c:a",
        "libvorbis",
        "-q:a",
        "3",
        "-bitexact",
        str(path),
    ]
    subprocess.run(command, input=data.astype("<f4").tobytes(), check=True)


def decode(path):
    command = [
        ffmpeg(),
        "-v",
        "error",
        "-i",
        str(path),
        "-f",
        "f32le",
        "-ar",
        str(RATE),
        "-ac",
        "2",
        "pipe:1",
    ]
    return np.frombuffer(subprocess.check_output(command), dtype="<f4").reshape(-1, 2)


def true_peak(x):
    return db(np.max(np.abs(signal.resample_poly(x, 4, 1, axis=0))))


def audit(cue, pit, print_path, decoded):
    count = len(pit.mix)
    assert abs(len(decoded) - count) <= 256
    music = np.zeros_like(pit.mix)
    place(music, 0, decoded)
    level = METER.integrated_loudness(music)
    peak = true_peak(music)
    retention = np.std(music.mean(axis=1)) / np.std(music)
    music *= MUSIC_GAIN
    guide = music + pit.voices + pit.rail
    guide_peak = true_peak(guide)
    balance = []
    for row in pit.lines:
        start = round(row.voice_at() * RATE)
        end = round((row.start + row.length) * RATE)
        voiced = pit.voices[start:end]
        cutoff = np.flatnonzero(np.abs(voiced[:, 0]) > 0.001)[-1] + 1
        voice = METER.integrated_loudness(voiced[:cutoff])
        accompaniment = METER.integrated_loudness(music[start : start + cutoff])
        balance.append(voice - accompaniment)
    weakest = min(balance)
    print(
        f"{cue:2d} {TITLE[cue]:12} {pit.length:4.1f}s {level:5.2f} LUFS "
        f"{peak:5.2f} dBTP, mono {retention:.3f}, guide {guide_peak:5.2f} dBTP "
        f"min voice +{weakest:.2f} LU {pit.lines[balance.index(weakest)].key}",
        flush=True,
    )
    wavfile.write(
        print_path,
        RATE,
        np.rint(guide * 0.82 * 32767).clip(-32767, 32767).astype("<i2"),
    )
    return (
        abs(level + 18.5) < 0.55
        and peak < -1.5
        and retention > 0.81
        and guide_peak < 0.0
        and weakest > 9.0
        and np.max(abs(music[-64:])) < 0.0001
    )


def suite(folder, source):
    """An optional score-only album with a chapter marker at each cue."""
    names = [
        "红灯",
        "绞盘",
        "窗边的约定",
        "中继",
        "开车",
        "第四十八人",
        "熄灯",
        "白雾散去",
        "铁板搭桥",
        "回流",
        "靠窗的座位",
    ]
    cues = [0, 5, 7, 8, 9, 12, 20, 21, 22, 23, 24]
    metadata = [
        ";FFMETADATA1",
        "title=灰线末班车 · 双章配乐",
        "artist=Grey Line",
        "album=灰线末班车",
    ]
    data = []
    at = 0
    for cue, name in zip(cues, names, strict=True):
        samples = (
            load_sample(AUDIO / "field_score/relay.wav")
            if cue == 8
            else decode(source / f"{TITLE[cue]}.ogg")
        )
        gap = 0.91 if cue == 12 else 0.29
        x = np.pad(samples, ((0, round(RATE * gap)), (0, 0)))
        data.append(x)
        duration = round(len(x) / RATE * 1000)
        metadata.extend(
            [
                "[CHAPTER]",
                "TIMEBASE=1/1000",
                f"START={at}",
                f"END={at + duration}",
                f"title={name}",
            ]
        )
        at += duration
    path = folder / "concert.txt"
    path.write_text("\n".join(metadata) + "\n")
    command = [
        ffmpeg(),
        "-y",
        "-v",
        "error",
        "-f",
        "f32le",
        "-ar",
        str(RATE),
        "-ac",
        "2",
        "-i",
        "pipe:0",
        "-f",
        "ffmetadata",
        "-i",
        str(path),
        "-map_metadata",
        "1",
        "-map_chapters",
        "1",
        "-c:a",
        "aac",
        "-b:a",
        "152k",
        "-movflags",
        "+faststart",
        str(folder / "greyline-suite.m4a"),
    ]
    subprocess.run(
        command, input=np.concatenate(data).astype("<f4").tobytes(), check=True
    )


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--install", action="store_true")
    parser.add_argument("--audit", action="store_true")
    parser.add_argument(
        "--suite",
        action="store_true",
        help="Write a chaptered M4A listening copy under --dest",
    )
    parser.add_argument("--only", nargs="+", type=int, choices=list(TITLE))
    parser.add_argument("--dest", type=Path, default=ROOT / "tmp/answer/theme/mix")
    args = parser.parse_args()
    if args.suite and args.only:
        parser.error("The suite requires all cues")
    if args.install and args.audit:
        parser.error("Choose either --install or --audit")
    args.dest.mkdir(parents=True, exist_ok=True)
    takes = dialogue()
    files = []
    errors = 0
    for cue in args.only or TITLE:
        pit = Pit(cue, takes[cue])
        filename = TITLE[cue] + ".ogg"
        path = (AUDIO / "field_score" if args.audit else args.dest) / filename
        if not args.audit:
            encode(path, compose(cue, pit))
        files.append(path)
        if not audit(cue, pit, args.dest / (TITLE[cue] + "_guide.wav"), decode(path)):
            errors += 1
    if args.suite and not errors:
        suite(args.dest, files[0].parent)
    if args.install and not errors:
        for source in files:
            shutil.copyfile(source, AUDIO / "field_score" / source.name)
    print(
        f"GREY_SCORE_RESULT files={len(files)} bytes={sum(f.stat().st_size for f in files)} failures={errors}"
    )
    raise SystemExit(1 if errors else 0)


if __name__ == "__main__":
    main()
