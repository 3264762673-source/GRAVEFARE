"""Print the mail run's twelve scores and dry, separately triggered hand Foley.

Use --install for the game. By default all output goes under tmp/. The Grey
Line pit supplies the original desk instruments, hall and voice sidechain.
This score adds a low, split-bell section and rain against the coach roof.
"""

import argparse
from pathlib import Path
import re
import sys

import numpy as np
from scipy.io import wavfile

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))
from tools.field import grey_score as pit  # noqa: E402

SOURCE = ROOT / "game/greyline/through/mail_run.gd"
INSTALL = ROOT / "audio/field_score/mail"
RATE = pit.RATE
TAU = pit.PI2
TITLES = {
    30: "dead_letters", 31: "points_locked", 32: "blue_roof", 33: "river_lift",
    40: "night_shift", 41: "undelivered", 42: "mother", 43: "player",
    50: "windows", 51: "east_tower", 52: "ladder", 53: "present",
}


def story():
    """Use each real English WAV and its delay from Orders, never a guessed syllable."""
    text = SOURCE.read_text()
    result = {}
    for index, group in re.findall(r"(\d+):\s*\[(.*?)\]", text, re.S):
        order = result[int(index)] = []
        duration = 0.0
        for key, seconds, cue, wav in re.findall(
            r'Story.Beat.new\(\s*"(\w+)",\s*([\d.]+),\s*&"\w+",\s*&"\w+",\s*'
            r'&"(\w*)",\s*"[^"]+",\s*preload\("res://audio/rail_english/(\w+).wav"\)',
            group,
        ):
            if key != wav or (key in ("code", "answerme") and cue == "knock"):
                raise ValueError(f"Check voice or duplicate train knocks in {key}")
            order.append(pit.Line(key, duration, float(seconds), cue))
            duration += float(seconds)
    if result.keys() != TITLES.keys() or sum(map(len, result.values())) != 32:
        raise ValueError("The 32-beat sheet has changed")
    return result


def pan(x, balance):
    return x[:, None] * np.sqrt([1 - balance, 1 + balance])


def brass(p, at, note, seconds, velocity):
    """The low bell of a horn section, separated from the voice by an octave.

    A short breath pushes the pitch into tune. The higher harmonics open
    later and lose pressure ahead of the low pedal as the player releases.
    """
    t = np.arange(round(seconds * RATE)) / RATE
    root = 440 * 2 ** ((note - 69) / 12)
    t0 = min(seconds * 0.28, 0.23)
    for detune, seat in ((-3.1, -0.21), (2.2, 0.19)):
        f = root * 2 ** (detune / 1200)
        phase = TAU * f * (t + 0.0028 * np.exp(-t / 0.087))
        phase += 0.018 * np.sin(TAU * 4.75 * t) + p.rng.uniform(-0.24, 0.24)
        shape = pit.window(t, seconds, t0, min(0.53, seconds * 0.41))
        pressure = shape * (0.57 + 0.43 * np.sin(np.pi * t / seconds))
        x = sum(
            amp * np.sin(phase * h + 0.16 * h)
            * pressure ** (0.8 + 0.24 * h)
            for h, amp in enumerate((0.74, 1, 0.89, 0.63, 0.43, 0.19, 0.17, 0.10), 1)
        )
        x += p.noise(t, 180, 1400) * 0.38 * shape * np.exp(-t / 0.15)
        desk = pan(velocity * np.tanh(x * 0.72), seat)
        pit.place(p.mix, at, desk)
        pit.place(p.send, at, 0.75 * desk)


def rain(p, level):
    """Rain on the carriage, with sparse resonances under a single centred roof."""
    t = np.arange(len(p.mix)) / RATE
    bed = p.noise(t, 1100, 5300) + 0.47 * p.noise(t, 280, 980)
    bed *= level * (0.68 + 0.23 * np.sin(1.1 * t) + 0.09 * np.sin(3.75 * t))
    p.mix += pan(bed, 0.0)
    drop = np.arange(round(0.071 * RATE)) / RATE
    for at in p.rng.uniform(0, p.length, round(14 * p.length)):
        f = p.rng.choice([552, 732, 879, 1092]) * p.rng.uniform(0.94, 1.04)
        ring = np.sin(TAU * f * drop) + p.noise(drop, 1200, 6300)
        ring *= np.exp(-drop / 0.012) * pit.ramp(drop, 0.0012)
        pit.place(p.mix, at, pan(level * p.rng.uniform(0.44, 2.0) * ring,
                                p.rng.uniform(-0.6, 0.6)))


def coach_floor(music, at):
    """Muffle the near axle through the carriage floor, retaining its body."""
    start = round((at - 0.028) * RATE)
    block = music[start:start + round(0.193 * RATE)]
    pulse = np.hanning(11)
    blend = pit.window(np.arange(len(block)) / RATE, 0.193, 0.025, 0.049)
    for side in block.T:
        warm = np.convolve(side, pulse / pulse.sum(), mode="same")
        side += 0.91 * blend * (warm - side)


def compose(index, p):
    # Give the two codes the same empty bar. The answer opens the major
    # third only when Seven's window is lit, after his intake of breath.
    if index == 30:
        rain(p, 0.082)
        brass(p, 0.05, 38, 3.43, 0.56)
        p.note("swell", 33, 1.77, 0.92, 0.23)
        p.wheels(2.9, 0.72, [0.84, 0.47, 0.50, 0, 0.22, 0.18], 0.068)
        p.harmony(3.56, 4.82, 38, [53, 57, 64], 0.46)
        p.tune("piano", 0.52, 2.6, [(3.93, 57), (6.59, 51), (7.73, 50)])
        p.harmony(8.13, 4.81, 34, [50, 57, 60], 0.33)
        p.tune("glass", 0.40, 2.3, [(9.08, 69), (11.14, 65), (11.9, 62)])
        p.note("flue", 69, 10.61, 2.26, 0.25, -0.23)
        p.harmony(12.62, 4.18, 33, [52, 58], 0.45)
        p.wheels(13.34, 0.77, [0.33, 0.42, 0.56, 0.63], -0.075)
        brass(p, 14.73, 33, 1.94, 0.56)
    elif index == 31:
        rain(p, 0.048)
        p.harmony(0, 3.44, 39, [50, 55, 58], 0.44)
        p.wheels(0.23, 0.63, [0.37, 0.31, 0.48, 0.33], -0.058)
        p.note("swell", 38, 2.07, 0.63, 0.31)
        brass(p, 2.77, 38, 2.36, 0.71)
        p.tune("steel", 0.23, 1.45, [(3.17, 50), (4.1, 57), (6.29, 45)])
        p.harmony(4.0, 3.08, 33, [48, 52, 55], 0.41)
        p.note("pulse", 33, 6.23, 0.84, 0.52)
    elif index == 32:
        rain(p, 0.043)
        p.harmony(0.08, 3.35, 34, [50, 53, 57], 0.30)
        p.tune("piano", 0.56, 2.43, [(0.29, 69), (1.24, 65), (2.36, 62)])
        p.note("flue", 65, 1.72, 1.8, 0.19, 0.22)
        p.harmony(3.14, 3.77, 31, [50, 53, 58], 0.35)
        p.tune("piano", 0.4, 2.15, [(3.38, 55), (4.63, 50), (6.01, 38)])
        brass(p, 5.13, 38, 1.86, 0.36)
    elif index == 33:
        rain(p, 0.092)
        p.note("horn", 45, 0.0, 3.35, 0.44)
        brass(p, 0.15, 38, 3.35, 0.47)
        p.tune("steel", 0.18, 2.0, [(0.57, 50), (1.61, 48), (2.89, 45)])
        p.harmony(3.0, 3.7, 36, [48, 52, 58], 0.44)
        p.note("swell", 33, 5.18, 1.29, 0.26)
        p.wheels(6.57, 0.36, [0.71, 0.55, 0.41, 0.27], 0.043)
        brass(p, 6.52, 31, 1.56, 0.69)
    elif index == 40:
        p.harmony(0, 4.52, 38, [45, 52, 57], 0.43)
        p.tune("steel", 0.17, 2.52, [(0.26, 57), (1.5, 51), (2.4, 50)])
        p.note("horn", 45, 2.62, 2.88, 0.36)
        # Leave the boots alone. A glass harmonic traces the engraved groove.
        p.harmony(4.29, 4.48, 36, [50, 53, 57], 0.34)
        p.tune("glass", 0.35, 2.16, [(6.12, 69), (7.6, 63), (8.33, 62)])
        p.harmony(8.44, 4.52, 34, [50, 53, 57], 0.29)
        p.note("flue", 65, 10.41, 2.43, 0.24, 0.27)
        p.tune("piano", 0.43, 2.34, [(9.78, 53), (11.08, 57), (11.74, 62)])
    elif index == 41:
        p.harmony(0.07, 3.72, 33, [48, 55, 58], 0.49)
        p.tune("piano", 0.46, 1.8, [(0.32, 57), (1.55, 51), (2.46, 50)])
        brass(p, 2.51, 39, 1.27, 0.38)
        p.harmony(4.07, 3.9, 38, [45, 51], 0.34)
        p.tune("glass", 0.34, 1.79, [(5.0, 69), (6.08, 63), (7.04, 62)])
        p.note("flue", 62, 6.79, 1.13, 0.17, 0.19)
    elif index == 42:
        brass(p, 0.07, 38, 2.43, 0.39)
        p.note("viola", 57, 0.09, 2.41, 0.22, -0.18)
        p.harmony(3.91, 4.3, 34, [50, 53, 57], 0.25)
        p.tune("piano", 0.53, 2.25, [(4.36, 69), (5.93, 65), (6.74, 62)])
        p.note("flue", 62, 6.22, 1.96, 0.21, 0.26)
        p.harmony(8.18, 3.8, 31, [50, 53, 58], 0.39)
        p.wheels(10.94, 0.39, [0.34, 0.47])
        brass(p, 9.71, 33, 2.24, 0.39)
    elif index == 43:
        p.harmony(0.0, 4.57, 33, [50, 55, 57], 0.38)
        p.note("swell", 45, 2.49, 0.68, 0.23)
        p.tune("steel", 0.18, 1.57, [(3.29, 50), (3.95, 57)])
        p.harmony(4.31, 4.43, 38, [53, 57, 60], 0.45)
        p.wheels(4.81, 0.66, [0.29, 0.33, 0.39, 0.49, 0.61, 0.42], -0.047)
        brass(p, 6.31, 38, 2.37, 0.66)
        p.note("horn", 45, 7.33, 1.36, 0.44, 0.18)
    elif index == 50:
        rain(p, 0.047)
        p.harmony(0, 4.91, 38, [45, 53, 60], 0.36)
        p.tune("piano", 0.46, 2.48, [(0.33, 57), (1.55, 51), (2.45, 50)])
        p.tune("glass", 0.26, 1.63, [(3.41, 62), (3.95, 65), (4.49, 69)])
        p.harmony(4.71, 3.61, 34, [50, 53, 60], 0.35)
        p.note("flue", 65, 5.38, 1.86, 0.22, 0.24)
        # Window 48 is dark. Leave room to touch the plate before answering.
        p.harmony(8.34, 4.61, 36, [48, 55, 62], 0.43)
        brass(p, 10.52, 33, 2.39, 0.53)
        p.wheels(11.74, 0.52, [0.42, 0.48])
    elif index == 51:
        rain(p, 0.078)
        p.harmony(0, 3.44, 38, [50, 57, 60], 0.42)
        p.wheels(0.24, 0.39, [0.54, 0.39, 0, 0.42, 0, 0.61, 0.44])
        brass(p, 1.92, 39, 1.17, 0.55)
        p.note("horn", 45, 2.94, 1.38, 0.42, 0.12)
        p.harmony(3.33, 4.5, 33, [52, 55, 58], 0.46)
        p.wheels(4.14, 0.39, [0.6, 0.3, 0, 0.51, 0, 0.63, 0.46])
        p.note("swell", 45, 6.38, 0.75, 0.32)
        brass(p, 6.8, 38, 1.06, 0.56)
    elif index == 52:
        rain(p, 0.049)
        p.harmony(0.0, 4.39, 34, [50, 53, 57], 0.32)
        p.tune("piano", 0.45, 2.2, [(0.29, 69), (1.24, 65), (2.36, 62)])
        p.harmony(4.02, 4.47, 31, [50, 53, 58], 0.39)
        p.tune("flue", 0.24, 1.36, [(5.27, 62), (6.42, 65), (7.47, 69)])
        p.harmony(8.56, 3.5, 33, [52, 57, 58], 0.51)
        p.wheels(8.83, 0.55, [0.45, 0.32, 0.48, 0.44, 0.58, 0.63], -0.023)
        brass(p, 10.27, 33, 1.75, 0.65)
    elif index == 53:
        p.harmony(0, 4.58, 38, [45, 53, 60], 0.41)
        p.tune("piano", 0.54, 2.65, [(0.33, 57), (1.55, 51), (2.45, 50)])
        p.harmony(4.33, 2.64, 34, [50, 53, 57], 0.31)
        p.tune("glass", 0.26, 1.28, [(4.83, 69), (5.42, 65), (5.99, 62)])
        p.harmony(8.56, 2.65, 33, [52, 55, 57], 0.31)
        brass(p, 10.59, 38, 2.66, 0.47)
        p.note("horn", 45, 10.71, 2.48, 0.34, 0.22)
        p.note("piano", 74, 11.66, 3.11, 0.58, -0.18)
        p.harmony(11.55, 3.46, 38, [54, 57, 64], 0.38)
        p.tune("flue", 0.25, 1.19, [(13.34, 69), (14.32, 66), (15.18, 62)])
        p.harmony(14.8, 3.56, 38, [50, 54, 57], 0.52)
        p.note("horn", 50, 15.52, 2.54, 0.37, 0.17)
        brass(p, 15.38, 38, 2.81, 0.62)
        p.tune("piano", 0.39, 2.46, [(15.82, 62), (16.05, 69), (16.23, 74)])
    else:
        raise ValueError(index)
    music = p.print_mix()
    if index in (30, 33):
        coach_floor(music, 2.90 if index == 30 else 6.57)
    # Reserve room for the actors, train and contact stem.
    return music * min(1.0, 10 ** ((-2.35 - pit.true_peak(music)) / 20))


def knock(rng, pane, count):
    """Two choked raps and a third allowed to bloom in the brass or glass."""
    long = count == 3
    length = (0.73 if pane else 0.46) if long else 0.169 + 0.012 * count
    t = np.arange(round(length * RATE)) / RATE
    pitch = (293.66 if pane else 220) * (1.0, 1.039, 0.997)[count - 1]
    # A leather glove, heel of the hand and a thin vibrating surface.
    body = np.sin(TAU * 126 * (t - 0.008 * np.exp(-t / 0.007))) * np.exp(-t / 0.039)
    grain = pit.highpass(pit.lowpass(rng.normal(size=len(t)), 6200), 780)
    x = body + 0.91 * grain * np.exp(-t / 0.01)
    for h, weight, decay in (
        (1, 0.85, 0.127), (2.018, 0.71, 0.19),
        (3.43 if pane else 2.86, 0.42, 0.146), (6.71, 0.17, 0.072),
        (11.75 if pane else 8.64, 0.17, 0.046),
    ):
        tone = np.sin(TAU * h * pitch * t)
        if long:
            tone += 0.29 * np.sin(TAU * h * pitch * 1.004 * t)
        x += weight * tone * np.exp(-t / (decay * (1.0 if long else 0.23)))
    return x, (-3.8, -4.5, -3.1)[count - 1]


# Fundamental, decay, return travel, pressure after first contact, peak dB.
HARDWARE = {
    "coupler": (86, 0.18, 0.105, 0.58, -3.5),
    "locking_pawl": (174, 0.098, 0.067, 0.61, -4.1),
    "freight_brake": (98, 0.22, 0.149, 0.84, -3.2),
    "drawer_stop": (205, 0.094, 0.057, 0.42, -4.1),
    "retaining_pin": (358, 0.091, 0.045, 0.38, -12.5),
    "glove": (160, 0.055, 0.035, 0.33, -11.5),
    "buckle": (261, 0.099, 0.075, 0.39, -5.1),
    "window": (394, 0.098, 0.051, 0.41, -6.0),
    "breastplate": (115, 0.12, 0, 0, -5.9),
    "escapement": (224, 0.117, 0.113, 0.58, -4.7),
    "sash": (222, 0.096, 0.113, 0.57, -4.6),
    "handrail": (147, 0.147, 0.049, 0.28, -3.2),
    "pane_lamp": (328, 0.105, 0.054, 0.33, -8.5),
}


def iron(rng, name):
    f, decay, lag, weight, peak = HARDWARE[name]
    seconds = min(0.77, decay * 4.65 + lag)
    t = np.arange(round(seconds * RATE)) / RATE
    x = np.zeros(len(t))
    for at, amount, tuning in ((0, 1, f), (lag, weight, f * 1.45)):
        if not amount:
            continue
        age = np.maximum(t - at, 0)
        mode = TAU * tuning * (age - 0.011 * np.exp(-age / 0.013))
        impact = sum(
            w * np.sin(h * mode) * np.exp(-age * slope / decay)
            for h, w, slope in ((1, 0.81, 1.55), (2.11, 0.55, 1.11),
                                 (3.59, 0.53, 1.69), (5.13, 0.21, 1.41),
                                 (8.48, 0.20, 2.28), (13.11, 0.11, 2.65))
        )
        impact += pit.highpass(pit.lowpass(rng.normal(size=len(t)), 5350), 430) * (
            np.exp(-age / 0.017) + 0.33 * np.exp(-age / 0.055)
        )
        x += amount * pit.ramp(age, 0.0014) * impact
    if name in ("sash", "freight_brake", "coupler"):
        x += pit.lowpass(rng.normal(size=len(t)), 3350) * (
            1.08 * pit.window(t, seconds, lag, seconds * 0.88)
        )
    if name == "pane_lamp":
        x += 0.35 * pit.window(t, seconds, 0.07, 0.31) * np.sin(TAU * 587.33 * t)
    return x, peak


def brush(rng, name):
    # Paper has three short folds. The stylus grazes the moving record
    # repeatedly, with little needles of sound above a drifting metal tone.
    metal = name == "stylus"
    seconds = 0.67 if metal else 0.46
    t = np.arange(round(seconds * RATE)) / RATE
    noise = pit.highpass(pit.lowpass(rng.normal(size=len(t)), 5850), 720)
    if metal:
        teeth = np.maximum(0, np.sin(TAU * (19.7 * t + 9.8 * t**2))) ** 5
        x = noise * (0.38 + 0.79 * teeth)
        x += 0.27 * np.sin(TAU * (581 * t + 19 * t**2))
    else:
        folds = sum(
            np.exp(-np.square((t - center) / width))
            for center, width in ((0.016, 0.012), (0.098, 0.051), (0.236, 0.082))
        )
        x = noise * folds + 0.3 * pit.lowpass(rng.normal(size=len(t)), 820)
    return x * pit.window(t, seconds, 0.005, seconds * 0.66), -6.9 if metal else -7.6


def contact_samples():
    """Independent seeds let one material change without touching another."""
    for name in (*HARDWARE, "stylus", "paper", *(
        family + str(i) for family in ("shell", "glass") for i in (1, 2, 3)
    )):
        rng = np.random.default_rng([47, *name.encode("ascii")])
        if name in HARDWARE:
            x, peak = iron(rng, name)
        elif name in ("paper", "stylus"):
            x, peak = brush(rng, name)
        else:
            x, peak = knock(rng, name.startswith("glass"), int(name[-1]))
        t = np.arange(len(x)) / RATE
        x = pit.highpass(x, 62) * pit.window(t, len(x) / RATE, 0.001, 0.044)
        x *= 10 ** ((peak - pit.true_peak(x)) / 20)
        yield name, np.rint(x * 32767).astype("<i2")


def foley():
    """Keep the window code sample-accurate, even across slow display frames."""
    sounds = dict(contact_samples())
    for family in ("shell", "glass"):
        taps = [sounds.pop(family + str(i)) for i in (1, 2, 3)]
        starts = [round(at * RATE) for at in (0, 0.24, 0.54)]
        phrase = np.zeros(starts[-1] + len(taps[-1]), dtype="<i2")
        for at, sample in zip(starts, taps, strict=True):
            phrase[at:at + len(sample)] = sample
        sounds[family + "_code"] = phrase
    yield from sounds.items()


def render(folder):
    folder.mkdir(parents=True, exist_ok=True)
    files = []
    for index, lines in story().items():
        p = pit.Pit(index, lines)
        music = compose(index, p)
        path = folder / (TITLES[index] + ".ogg")
        pit.encode(path, music)
        files.append(path)
        print(f"{index} {path.name:20} {p.length:4.1f}s "
              f"{pit.METER.integrated_loudness(music):6.2f} LUFS "
              f"{pit.true_peak(music):6.2f} dBTP", flush=True)
    for name, data in foley():
        path = folder / (name + ".wav")
        wavfile.write(path, RATE, data)
        files.append(path)
    print(f"MAIL_SCORE_PRINT files={len(files)} bytes={sum(x.stat().st_size for x in files)}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--install", action="store_true")
    args = parser.parse_args()
    render(INSTALL if args.install else ROOT / "tmp/seven/mail_score/print")
