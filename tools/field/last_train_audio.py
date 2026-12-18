"""Render the last train from deterministic oscillators and filtered noise.

Use the same NumPy, SciPy and pyloudnorm environment as score_forge.py.
"""

from pathlib import Path

import numpy as np
import pyloudnorm as pyln
from scipy import signal
from scipy.io import wavfile

OUTPUT = Path(__file__).resolve().parents[2] / "audio/last_train"
RATE = 32000
TAU = 2 * np.pi


def clock(length):
    return np.arange(round(length * RATE)) / RATE


def ramp(t, width):
    return np.sin(np.clip(t / width, 0, 1) * np.pi / 2) ** 2


def air(t, low, high, seed):
    sos = signal.butter(2, (low, high), btype="bandpass", fs=RATE, output="sos")
    y = signal.sosfilt(sos, np.random.default_rng(seed).standard_normal(len(t)))
    return y / y.std()


def strike(t, pitch, decay):
    x = np.maximum(0, t)
    return ramp(x, 0.0012) * sum(
        np.sin(TAU * x * pitch * ratio) * gain * np.exp(-x * speed / decay)
        for ratio, gain, speed in (
            (1, 1, 1),
            (2.17, 0.52, 1.7),
            (4.7, 0.37, 3),
            (9.1, 0.21, 6),
        )
    )


def radio(reply):
    t = clock(0.32 if reply else 0.22)
    # A relay click opens the narrowband noise gate. Answer with A5 and D6.
    noise = air(t, 460, 3240, 863 + int(reply))
    y = noise * (0.19 + 0.8 * np.exp(-40 * t)) * ramp(0.17 - t, 0.09)
    y += 0.55 * strike(t, 474, 0.018)
    chirps = [(0.017, 880), (0.117, 1174.66)] if reply else [(0.048, 659.25)]
    for delay, pitch in chirps:
        x = t - delay
        y += (
            0.79
            * np.sin(TAU * pitch * (x - 0.00025 * np.exp(-80 * np.maximum(x, 0))))
            * ramp(x, 0.006)
            * ramp(0.081 - x, 0.032)
        )
    return y


def flood():
    t = clock(1.75)
    y = 0.42 * air(t, 90, 440, 105) + 0.17 * air(t, 660, 3800, 106)
    y *= (
        0.48
        + 0.73 * np.exp(-(((t - 0.31) / 0.27) ** 2))
        + np.exp(-(((t - 0.96) / 0.16) ** 2))
    )
    # Rising pitches of small air pockets are independent of the two surges.
    rng = np.random.default_rng(8382)
    for start in rng.uniform(0, 1.57, 195):
        n = round(start * RATE)
        x = t[: min(2800, len(t) - n)]
        f = rng.uniform(300, 2100)
        y[n : n + len(x)] += (
            rng.uniform(0.095, 0.54)
            * np.sin(TAU * f * (x + 2.3 * x**2))
            * ramp(x, 0.002)
            * np.exp(-x * f / 19)
        )
    return y * ramp(t, 0.035) * ramp(1.75 - t, 0.46)


def save_knock():
    """Keep water intact. Put two contacts on the opening coach's wet glass."""
    fs, surge = wavfile.read(OUTPUT / "flood.wav")
    assert fs == RATE and surge.shape == (round(RATE * 1.75),)
    assert surge.dtype == np.int16 and surge[-1] == 0
    t = clock(4.5)
    pane = np.zeros_like(t)
    # The first tap lands under the driver's final word. The second has
    # the empty carriage to itself. Both excite the same pane and gasket.
    for at, peak, pitch, seed in [(2.58, 0.272, 214, 97), (3.59, 0.497, 181, 98)]:
        x = np.maximum(0, t - at)
        palm = np.sin(TAU * (pitch * x + 0.62 * (1 - np.exp(-x / 0.004))))
        contact = palm * np.exp(-x / 0.026)
        contact += 0.47 * air(t, 360, 1570, seed) * np.exp(-x / 0.009)
        contact += 0.15 * air(t, 1300, 3350, seed + 20) * np.exp(-x / 0.003)
        hit = ramp(x, 0.0008) * contact
        for hz, weight, decay in (
            (118, 0.094, 0.138), (382, 0.55, 0.036), (684, 0.32, 0.058),
            (1171, 0.16, 0.039), (1849, 0.086, 0.023),
        ):
            hit += weight * ramp(x, 0.001) * np.sin(TAU * hz * x) * np.exp(-x / decay)
        for delay, gain in [(0.012, -0.14), (0.028, 0.10), (0.067, 0.057)]:
            offset = round(delay * RATE)
            hit[offset:] += gain * hit[:-offset]
        pane += hit * (peak / max(abs(hit)))
    # A few beads fall from the rubber seal into the sill after the impact.
    for at, hz, gain in [(3.128, 1360, 0.017), (3.816, 1040, 0.038), (4.049, 1980, 0.022)]:
        x = np.maximum(0, t - at)
        bead = np.sin(TAU * hz * (x + 2.9 * x**2))
        pane += gain * bead * ramp(x, 0.0019) * np.exp(-x / 0.016)
    pcm = np.rint(pane * ramp(t[-1] - t, 0.095) * 32767).astype("<i2")
    pcm[:len(surge)] = surge
    peak = 20 * np.log10(np.max(abs(signal.resample_poly(pcm / 32768, 4, 1))))
    assert -8.0 < peak < -4.0 and pcm[-1] == 0
    wavfile.write(OUTPUT / "knock.wav", RATE, pcm)
    print(f"knock    {len(pcm) / RATE:.2f}s {peak:.2f} dBTP")


def save_fare():
    """The little brass punch and loose paper belong to the closing coach."""
    t = clock(4.1)

    def contact(at, decay, low, high, seed):
        x = np.maximum(0, t - at)
        return air(t, low, high, seed) * ramp(x, 0.00065) * np.exp(-x / decay)

    # Close the catch and let the spring bounce once between "window" and
    # "I moved". Leave the following words and Seven's glove in silence.
    clip = strike(t - 1.34, 412, 0.013)
    clip += 0.66 * contact(1.34, 0.004, 710, 4800, 113)
    clip += 0.29 * contact(1.345, 0.012, 440, 1690, 114)
    clip += 0.37 * strike(t - 1.393, 642, 0.011)
    clip += 0.25 * contact(1.393, 0.006, 1380, 3810, 115)
    clip += 0.11 * contact(1.401, 0.020, 1080, 5950, 116)
    clip *= ramp(1.512 - t, 0.035)
    clip *= 0.466 / np.max(abs(clip))

    # The card bends once against the upholstery. A quiet D and A remain
    # in the brass, slightly inharmonic and lower than the radio chirps.
    paper = 0.53 * contact(2.79, 0.019, 550, 3300, 117)
    paper += 0.22 * contact(2.812, 0.029, 1710, 5400, 118)
    paper += 0.13 * contact(2.846, 0.012, 650, 1960, 119)
    paper += 0.52 * strike(t - 2.79, 208, 0.016)
    for at, hz, level, decay in [(2.797, 585.9, 0.24, 0.101), (2.877, 440.7, 0.18, 0.134)]:
        x = np.maximum(0, t - at)
        tone = np.sin(TAU * hz * x) + 0.21 * np.sin(TAU * 2.086 * hz * x)
        paper += level * tone * ramp(x, 0.008) * np.exp(-x / decay)
    paper *= ramp(3.58 - t, 0.13)
    paper *= 0.289 / np.max(abs(paper))
    pcm = np.rint((clip + paper) * 32767).astype("<i2")
    peak = 20 * np.log10(np.max(abs(signal.resample_poly(pcm / 32768, 4, 1))))
    assert -8.0 < peak < -4.0
    assert not np.any(pcm[round(1.512 * RATE):round(2.79 * RATE)])
    wavfile.write(OUTPUT / "fare.wav", RATE, pcm)
    print(f"fare     {len(pcm) / RATE:.2f}s {peak:.2f} dBTP")


def gate():
    t = clock(1.12)
    y = strike(t, 107, 0.133) + 0.65 * strike(t - 0.042, 265, 0.108)
    rub = air(t, 115, 630, 291) + 0.33 * air(t, 1600, 5400, 312)
    rub += 0.61 * np.sin(TAU * (480 * t + 63 * t**2) + 0.36 * np.sin(TAU * t * 14))
    y += rub * 0.25 * ramp(t - 0.03, 0.12) * ramp(0.759 - t, 0.09)
    for i, delay in enumerate([0.16, 0.28, 0.38, 0.47, 0.55, 0.625, 0.695]):
        y += 0.35 * strike(t - delay, 174 + i, 0.034)
    y += 1.4 * strike(t - 0.755, 88, 0.188) + 0.6 * strike(t - 0.835, 251, 0.084)
    return y


def railway(distant):
    length = 1.45 if distant else 2.8
    t = clock(length)
    breath = air(t, 420, 2600, 2401)
    y = np.zeros_like(t)
    # The horn shares the D and A of the original score. Unequal valve
    # opening times let the two pitches lock together on the long blast.
    for j, (at, hold) in enumerate([(0.025, 0.31), (0.50, 0.46 if distant else 0.82)]):
        for i, pitch in enumerate((146.83, 220.5)):
            x = t - at - i * 0.044
            pitch_curve = 1 - 0.054 * np.exp(-np.maximum(x, 0) * 37)
            pitch_curve += 0.003 * np.sin(TAU * (4.19 + i) * t) - 0.024 * ramp(
                x - hold, 0.095
            )
            angle = np.cumsum(TAU / RATE * pitch * pitch_curve)
            tone = sum(
                level * np.sin(h * angle + 0.27 * h)
                for h, level in enumerate([0, 1, 0.58, 0.41, 0.16, 0.13, 0.08, 0.044])
            )
            y += (
                (tone + 0.115 * breath)
                * ramp(x, 0.07)
                * ramp(hold + 0.135 - x, 0.16)
                * (0.77 + 0.21 * (i == j))
            )
    if distant:
        y += 0.19 * air(t, 115, 400, 401) * ramp(1.33 - t, 0.7)
        return signal.sosfilt(signal.butter(3, 1070, fs=RATE, output="sos"), y)
    wheels = 0.87 * air(t, 72, 304, 555) + 0.17 * air(t, 670, 4300, 565)
    for i, at in enumerate([0.14, 0.68, 1.11, 1.48, 1.79, 2.065, 2.31, 2.53]):
        for lag in (0.0, 0.111 - i * 0.008):
            x = t - (at + lag)
            wheels += 1.9 * strike(x, 108 + i, 0.055) + 0.73 * strike(
                x, 384 - 3 * i, 0.046
            )
            wheels += 0.69 * breath * ramp(x, 0.003) * ramp(0.043 - x, 0.039)
    return y + wheels * (0.145 + 0.69 * ramp(t, 1.63)) * ramp(length - t, 1.08)


def save(name, raw, tunnel=0.0):
    # Keep the track and room reflections in mono for mobile playback.
    t = np.arange(len(raw)) / RATE
    out = raw.copy()
    if tunnel > 0.0:
        ir = air(t, 100, 1270, 796) * ramp(t - 0.04, 0.055) * np.exp(-4.3 * t)
        ir *= tunnel / np.linalg.norm(ir)
        for delay, gain in ((0.046, 0.29), (0.101, -0.16), (0.143, 0.11)):
            ir[round(RATE * delay)] += gain
        out += signal.fftconvolve(raw, ir)[: len(raw)]
    out = signal.sosfilt(
        signal.butter(2, 67, fs=RATE, btype="highpass", output="sos"), out
    )
    out *= ramp(t, 0.0009) * ramp(t[-1] - t, 0.05)
    out = np.tanh(out / out.std() * 0.31)
    meter = pyln.Meter(RATE, block_size=min(0.4, t[-1] / 2))
    gain = min(
        10 ** ((-18.5 - meter.integrated_loudness(out)) / 20), 0.51 / np.max(abs(out))
    )
    path = OUTPUT / (name + ".wav")
    wavfile.write(path, RATE, np.rint(out * gain * 32767).astype("<i2"))
    fs, data = wavfile.read(path)
    x = data.astype(float) / 32768
    peak = 20 * np.log10(abs(signal.resample_poly(x, 4, 1)).max())
    loudness = meter.integrated_loudness(x)
    assert fs == RATE and x.ndim == 1 and data.dtype == np.int16
    assert len(data) <= 2.8 * RATE and x[0] == x[-1] == 0
    assert -12 < peak < -3 and -21 < loudness < -17
    print(f"{name:8s} {len(x) / fs:.2f}s {peak:.2f} dBTP {loudness:.2f} LUFS")


if __name__ == "__main__":
    OUTPUT.mkdir(exist_ok=True)
    save("radio", radio(False))
    save("reply", radio(True))
    save("flood", flood(), 0.13)
    save_knock()
    save_fare()
    save("gate", gate(), 0.24)
    save("train", railway(False), 0.29)
    save("distant", railway(True), 0.67)
    print("LAST_TRAIN_AUDIO_RESULT samples=8 failures=0")
