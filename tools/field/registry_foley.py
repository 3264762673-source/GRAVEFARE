"""Render the original shaft sound set. No recorded or third-party samples."""

from pathlib import Path

import numpy as np
from scipy import signal
from scipy.io import wavfile

RATE = 32000
TAU = np.pi * 2.0
OUT = Path(__file__).resolve().parents[2] / 'audio/field_sfx/registry'


def clock(seconds):
    return np.arange(round(seconds * RATE)) / RATE


def grit(t, low, high, seed):
    """A full period through a circular band filter, including the join."""
    f = np.fft.rfftfreq(len(t), 1 / RATE)
    mask = np.minimum(f / low, high / np.maximum(f, 1.0))
    weight = 1.0 / np.sqrt(1 + np.maximum(mask, 1e-7) ** -10)
    shape = np.random.default_rng(seed).standard_normal(len(t))
    band = np.fft.irfft(np.fft.rfft(shape) * weight)
    return band / band.std()


def strike(t, hit, pitch, sustain, seed):
    a = np.maximum(t - hit, 0)
    attack = 1 - np.exp(-a * 3150)
    raw = 0.47 * grit(t, 1250, 6400, seed) * np.exp(-a * 178)
    raw += 0.34 * grit(t, 340, 1120, seed + 39) * np.exp(-a * 89)
    for ratio, strength, decay in [
        (1, 0.86, 1), (1.472, 0.49, 0.74), (2.153, 0.39, 0.62),
        (4.218, 0.22, 0.79), (5.847, 0.12, 0.36), (8.71, 0.076, 0.45),
    ]:
        f = pitch * ratio
        phase = f * (a - 0.0008 * np.exp(-a * 35))
        raw += strength * np.sin(TAU * phase) * np.exp(-a / (sustain * decay))
    return raw * attack


def casing(t, hit):
    a = np.maximum(t - hit, 0)
    x = 61.2 * a - 0.42 * np.exp(-a * 60)
    shell = np.sin(TAU * x) + 0.58 * np.sin(TAU * (x * 2.099 + 0.11))
    shell += 0.44 * np.sin(TAU * (x * 3.174 + 0.31)) * np.exp(-a * 11)
    shell += 0.49 * grit(t, 74, 338, 1823) * np.exp(-a * 5)
    return shell * np.exp(-a * 8) * (1 - np.exp(-a * 522))


def render(name, raw, drive, peak, periodic=False):
    # Two nearby sheet metal returns, a reflection from the vault and a
    # diffuse, heavily damped shaft. Keep the direct knock first in mono.
    ir = np.zeros(5759)
    ir[0] = 1.0
    ir[[233, 479, 1166, 1782, 2670]] = [0.15, -0.11, 0.12, 0.07, -0.05]
    ir[683:] += np.random.default_rng(259).normal(size=len(ir) - 683) * (
        0.006 * np.exp(-np.arange(len(ir) - 683) / 1350.0)
    )
    source = np.tile(raw, 2) if periodic else raw
    mix = signal.fftconvolve(source, ir)[:len(source)]
    sos = signal.butter(2, [41, 8600], fs=RATE, btype='bandpass', output='sos')
    mix = signal.sosfilt(sos, np.tanh(mix * drive))[-len(raw):]
    mix -= mix.mean()
    if periodic:
        # Choose a quiet zero crossing so stream startup is also clean.
        zeros = np.flatnonzero((mix >= 0) & (np.roll(mix, 1) < 0))
        first = min(zeros, key=lambda i: np.sum(np.abs(mix.take(range(i-8, i+10), mode='wrap'))))
        mix = np.roll(mix, -first)
    else:
        mix[:10] *= np.linspace(0.0, 1.0, 10)
        mix[-1000:] *= np.sin(np.linspace(np.pi * 0.5, 0.0, 1000)) ** 2
    mix *= peak / np.max(np.abs(mix))
    pcm = np.rint(mix * 32767).astype('<i2')
    wavfile.write(OUT / (name + '.wav'), RATE, pcm)
    print(f'{name:8s} {len(mix) / RATE:5.3f}s peak={peak:.2f} rms={mix.std():.3f} seam={int(pcm[0]) - int(pcm[-1])}')


def main():
    OUT.mkdir(exist_ok=True, parents=True)
    t = clock(0.672)
    raw = strike(t, 0, 348.0, 0.047, 36) * 0.54
    raw += strike(t, 0.018, 143.8, 0.075, 12) * 0.66
    raw += casing(t, 0.047) * 0.78
    slip = np.maximum(t - 0.08, 0)
    raw += (0.19 * grit(t, 320, 1660, 55) + 0.07 * grit(t, 1850, 4380, 2)) * (
        np.exp(-slip * 7) * (1 - np.exp(-slip * 61))
    )
    raw += strike(t, 0.181, 213, 0.106, 65) * 0.41
    render('clutch', raw, 1.32, 0.66)

    t = clock(2.0)
    # All angular terms complete whole cycles in two seconds. One damaged
    # tooth and a wandering governor keep the drive from sounding electric.
    wheel = t * TAU * 2.5
    spindle = TAU * t * 51.5 + 0.062 * np.sin(wheel) + 0.32 * np.sin(3 * np.pi * t)
    lurch = np.power(0.5 + 0.5 * np.cos(wheel - 0.55), 16)
    raw = 0.48 * np.cos(spindle) + 0.26 * np.sin(spindle * 2.0)
    raw += 0.19 * np.sin(spindle * 3 - 0.26) + 0.104 * np.cos(spindle * 5.0)
    raw *= 0.79 + 0.16 * np.sin(wheel) + 0.06 * np.sin(wheel * 3)
    raw += (0.151 * grit(t, 73, 242, 3) + 0.083 * grit(t, 300, 630, 7)) * (1 + lurch)
    raw += 0.045 * np.cos(spindle * 7.0 + np.sin(wheel * 0.4)) * (1.0 + 0.66 * np.sin(wheel))
    raw += grit(t, 725, 2890, 63) * (0.025 + lurch * 0.059 + 0.017 * np.cos(11 * wheel))
    raw += 0.034 * np.sin(spindle * 11.0 + 0.16 * np.sin(wheel * 3)) * lurch
    render('drum', raw, 1.61, 0.53, periodic=True)

    t = clock(0.224)
    raw = strike(t, 0, 212.0, 0.047, 9) * 0.62
    raw += strike(t, 0.032, 356.7, 0.036, 14) * 0.37
    raw += casing(t, 0.007) * np.exp(-t * 13) * 0.53
    render('dog', raw, 0.93, 0.59)

    t = clock(1.12)
    # The same two short knocks and long answer as the dispatch cylinder.
    raw = strike(t, 0, 250.4, 0.061, 13) * 0.74
    raw += strike(t, 0.123, 285.7, 0.049, 18) * 0.66
    raw += strike(t, 0.286, 146.8, 0.217, 15) * 0.89
    raw += casing(t, 0.288) * 1.21
    raw += strike(t, 0.351, 373.0, 0.115, 27) * 0.18
    raw += strike(t, 0.479, 421.2, 0.076, 63) * 0.09
    a = np.maximum(t - 0.306, 0)
    raw += 0.12 * grit(t, 315, 1970, 50) * np.exp(-a * 5) * (1 - np.exp(-a * 58))
    render('berth', raw, 1.17, 0.70)


if __name__ == '__main__':
    main()
