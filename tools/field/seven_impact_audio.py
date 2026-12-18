"""Bake original short impact layers to mono PCM. Needs numpy and scipy.

This writes the eight contact layers. Run tools/seven/field_sounds.py
to generate the two relay answers and the field reports in the same directory.
"""
from pathlib import Path
import argparse
import wave

import numpy as np
from scipy import signal

RATE = 24000
ROOT = Path(__file__).resolve().parents[2]
DESTINATION = ROOT / "audio" / "seven_impact"


class Layer:
    def __init__(self, seconds, seed):
        self.y = np.zeros(int(seconds * RATE))
        self.rng = np.random.default_rng(seed)

    def hit(self, at, strength, decay, *, freq=None, band=None, bend=0, rise=.001):
        start = round(at * RATE)
        t = np.arange(len(self.y) - start) / RATE
        envelope = (1 - np.exp(-t / rise)) * np.exp(-t / decay)
        if freq:
            phase = freq * t + bend * .026 * (1 - np.exp(-t / .026))
            x = np.sin(phase * 2 * np.pi)
        else:
            sos = signal.butter(2, band, fs=RATE, btype="bandpass", output="sos")
            x = signal.sosfilt(sos, self.rng.normal(size=len(t)))
            x *= .47 / np.std(x)
        self.y[start:] += x * envelope * strength
        return self

    def tail(self, amount):
        early = self.y.copy()
        for ms, gain in [(27, .42), (43, -.31), (69, .36), (92, .24), (115, -.16)]:
            d = int(ms * RATE / 1000)
            self.y[d:] += amount * gain * early[:-d]
        return self

    def save(self, name, dest):
        out = signal.sosfilt(signal.butter(2, 95, fs=RATE, btype="highpass",
                                          output="sos"), self.y)
        out = np.tanh(out * 1.25)
        out[-480:] *= np.cos(np.linspace(0, np.pi / 2, 480)) ** 2
        out *= .84 / abs(out).max()
        with wave.open(str(dest / (name + ".wav")), "wb") as f:
            f.setparams((1, 2, RATE, 0, "NONE", "uncompressed"))
            f.writeframes(np.rint(out * 32767).astype("<i2").tobytes())
        print("%s samples=%d rms=%.1f peak=%.1f" % (
            name, len(out), 10 * np.log10(np.mean(out * out)), 20 * np.log10(abs(out).max())))


def main(dest):
    dest.mkdir(exist_ok=True, parents=True)
    plate = Layer(.37, 114)
    plate.hit(0, .88, .011, band=(1400, 6100), rise=.00045)
    for freq, size, decay in [(245, .56, .044), (425, .50, .071), (871, .26, .055),
                              (1693, .25, .064), (2831, .11, .041)]:
        plate.hit(.002, size, decay, freq=freq, bend=18)
    plate.hit(.021, .42, .067, band=(230, 810)).tail(.28).save("shell", dest)

    split = Layer(.72, 903)
    for i, offset in enumerate([0, .009, .024, .049, .066]):
        split.hit(offset, .84 - .11 * i, .013, band=(790 + i * 270, 6300), rise=.0003)
        split.hit(offset, .28, .077, freq=[622, 1290, 965, 1940, 721][i], bend=-87)
    split.hit(0, .78, .070, freq=181, bend=197)
    split.hit(.058, .42, .106, band=(280, 1000), rise=.008)
    for freq in [223, 452, 676]:
        split.hit(.117, .26, .128, freq=freq, bend=-freq * .59, rise=.036)
    split.tail(.42).save("crack", dest)

    body = Layer(.245, 711)
    body.hit(0, .88, .034, band=(230, 840))
    body.hit(.005, .78, .045, freq=133, bend=139)
    body.hit(.009, .30, .044, freq=282, bend=82)
    body.hit(.018, .32, .054, band=(700, 1450)).save("body", dest)

    breath = Layer(.43, 716)
    breath.hit(0, .57, .082, band=(270, 730), rise=.015)
    breath.hit(.019, .26, .096, band=(1200, 1620), rise=.017)
    breath.hit(.034, .16, .085, freq=137, bend=29, rise=.018).save("air", dest)

    alert = Layer(.46, 990)
    for t, hz in [(0, 821), (.146, 542)]:
        alert.hit(t, .31, .05, freq=hz, bend=-13, rise=.006)
        alert.hit(t, .12, .038, freq=hz * 2.05, rise=.006)
    alert.save("reserve", dest)

    latch = Layer(.249, 124)
    latch.hit(0, .43, .014, band=(1200, 3900))
    latch.hit(.026, .62, .034, freq=450, bend=126)
    latch.hit(.028, .67, .018, band=(513, 5200))
    latch.hit(.032, .38, .042, freq=1126).save("send", dest)

    for metal in (False, True):
        drop = Layer(.54 if metal else .242, 107 + int(metal))
        drop.hit(0, .85, .009, band=(940, 4300))
        drop.hit(.002, .54, .031, freq=316, bend=115)
        drop.hit(.004, .39, .041, freq=756)
        if metal:
            for f in [524, 896, 1530, 2315, 3221]:
                drop.hit(.004, .24, .102, freq=f)
            drop.tail(.82).save("ring", dest)
        else:
            drop.hit(.005, .48, .027, band=(500, 1500))
            drop.hit(.025, .25, .014, band=(1400, 3730))
            drop.tail(.27).save("slab", dest)

    # Both scan responses share one seeded chime in tools/seven/field_sounds.py.
    print("RELAY_SOUNDS_RESULT cues=8")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path, nargs="?", default=DESTINATION)
    main(parser.parse_args().output)
