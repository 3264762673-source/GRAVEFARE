"""Render approved campaign edits from the clean 6849d8f English masters.

Use separate input and output directories, each rooted at rail_english.
Preserve sample clocks, performance pauses and the level difference between
close speech and distant calls. Do not process unbound alternate recordings.
"""
import argparse
from pathlib import Path

import numpy as np
from scipy import signal, ndimage
import soundfile as sf

# Per performance: bell EQ (Hz, dB, Q), maximum split-band de-essing in
# dB and manual level points (seconds, dB). No peak or loudness matching.
MIX = {
    "prologue/contact": ([(595,-.8,.9),(2480,1.9,.78)],1.1,[(0,0),(.7,0),(.86,.65)]),
    "prologue/command": ([(248,-1.05,1.1),(1900,1.4,.8)],1.7,[(0,-1.05),(.48,-1.05),(.76,-.55),(1.9,0),(2.08,.55)]),
    "prologue/hit": ([(458,-.85,1.15),(2860,1.1,.85)],0,[(0,-.1),(.55,-.1),(.76,.45)]),
    # Do not raise the inhale, first name, or intervening silence.
    "prologue/vitals": ([(131,-1.2,.8),(1510,1.0,.75),(3100,.65,1.1)],0,
                        [(0,0),(2.27,0),(2.5,.35),(3.04,.5),(3.21,1.25)]),
    "prologue/link": ([(418,-.45,1.3),(1120,.65,.85),(6800,-.8,1.2)],3.4,
                      [(0,0),(1.13,0),(1.4,-.45),(2.49,-.45),(2.95,.25)]),
    "prologue/lost": ([(237,-.8,.95),(1560,.75,1.1)],1.2,[(0,.15),(1.62,.15),(2.15,-.55)]),
    "prologue/call": ([(1250,-.7,1.25),(3060,.5,1.1)],1.3,[(0,-.35),(1.31,-.35),(1.66,0)]),
    "prologue/flood": ([(950,-.4,1.1),(3300,.65,1.1)],1.4,[(0,.25),(1.3,.25),(1.65,.7)]),
    "prologue/knockback": ([(537,-.45,1.1),(2490,.55,.9)],2.5,[(0,0),(.97,0),(1.27,-.45)]),
    "prologue/route": ([(350,-1.05,.95),(2150,1.6,.85)],0,[(0,-.2),(1,-.2),(2.75,.45)]),
    "prologue/promise": ([(322,-.55,1.0),(1850,.65,.8)],1.8,[(0,-.85),(2.19,-.85),(2.56,-.45)]),
    "howmany": ([(233,-1.65,1.1),(1430,1.25,.8),(2950,.9,.93)],3.2,
                [(0,.15),(.87,.15),(1.29,.7),(1.86,.65),(2.43,1.15)]),
    "alone": ([(398,-.65,1.1),(1210,1.3,.9),(2930,1.55,1.25)],1.2,
              [(0,0),(.18,0),(.3,.55),(.61,.65),(.88,1.25)]),
    "winch": ([(427,-.6,1),(2660,1.35,.85)],0,[(0,.45),(.9,.45),(1.36,0),(2.52,0),(2.74,-1.45)]),
    "arrival": ([(329,-.95,1.1),(1750,.9,.9)],1.15,[(0,-.2),(.95,-.2),(1.17,.45)]),
    "rear": ([(371,-.55,.85),(2210,.85,1.1)],.8,[(0,-.45),(1.4,-.45),(1.88,.85),(2.58,1.15)]),
    "count": ([(240,-1.15,1.1),(1500,1.1,.85)],2.8,[(0,.1),(2.36,.1),(2.94,.55),(4.02,.65)]),
    "correction": ([(255,-.95,1.05),(1180,1.5,.95),(2310,1.3,.86)],2.45,
                   [(0,.9),(1.27,.9),(1.56,.4),(2.48,.55),(2.94,.95)]),
    "terminus": ([(408,-.7,.96),(2450,1.15,.85)],1.5,[(0,0),(.48,0),(.65,.5),(1.32,.65)]),
    "field.winch": ([(340,-.9,1),(2080,1.4,.8)],1.0,[(0,.3),(1.62,.3),(2.15,.75)]),
    "field.signal_lost": ([(660,-.7,1.1),(2650,1.05,.85)],1.35,[(0,0),(1.07,0),(1.34,.55)]),
    "two": ([(435,-1.1,1.15),(2060,1.25,.8)],0,[(0,0),(2.69,0),(3.01,.45)]),
    "here": ([(302,-1.1,.98),(2200,1.1,.85)],0,[(0,-.6),(1.29,-.6),(1.6,-.25)]),
    "fortyeight": ([(423,-1.05,1.08),(1820,1.4,.92)],.7,[(0,0),(1.76,0),(2.05,.5)]),
    "spring": ([(710,-.6,1.05),(2740,1.0,.84)],0,[(0,0),(1.75,0),(2.34,.3)]),
}


def bell(x, rate, hz, gain, quality):
    w = 2*np.pi*hz/rate
    alpha = np.sin(w)/(2*quality)
    a = 10**(gain/40)
    mid = -2*np.cos(w)
    return signal.lfilter([1+alpha*a, mid, 1-alpha*a], [1+alpha/a, mid, 1-alpha/a], x)


def render(x, rate, profile):
    eq, reduction, ride = profile
    y = x.copy()
    for settings in eq:
        y = bell(y, rate, *settings)
    if reduction:
        # Reduce the sibilant band only during exposed fricatives. Detect
        # against the same line's midrange, with an absolute noise gate.
        def band(low, high):
            filt = signal.butter(2, [low, min(rate*.46, high)], fs=rate, btype="bandpass", output="sos")
            return signal.sosfiltfilt(filt, y)
        def power(z):
            smoothed = ndimage.uniform_filter1d(z*z, round(.014*rate))
            return 10*np.log10(np.maximum(smoothed, 1.e-12))
        hiss = band(4850, 13500)
        level = power(hiss)
        weight = np.clip((level-power(band(300,4100))+7)/12, 0, 1)
        weight *= np.clip((level+46)/14, 0, 1)
        weight = ndimage.uniform_filter1d(weight, round(.018*rate))
        y += hiss * (10**(-weight*reduction/20)-1)
    db = np.interp(np.arange(len(x))/rate, *zip(*ride))
    y *= 10**(db/20)
    if not np.isfinite(y).all() or np.max(abs(signal.resample_poly(y, 4, 1))) > .945:
        raise ValueError("Check true peak headroom before writing")
    return y


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("original", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    if args.original.resolve() == args.output.resolve():
        parser.error("Provide separate directories for original and rendered WAV files")
    for key, profile in MIX.items():
        path = args.original / (key + ".wav")
        x, rate = sf.read(path)
        assert x.ndim == 1
        out = args.output / (key + ".wav")
        out.parent.mkdir(parents=True, exist_ok=True)
        sf.write(out, render(x, rate, profile), rate, subtype="PCM_16")


if __name__ == "__main__":
    main()
