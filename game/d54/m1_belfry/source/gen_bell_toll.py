#!/usr/bin/env python3
"""Deterministic bell toll for D54-M1 (game/d54/m1_belfry/audio/bell_toll.wav).

Additive synthesis of a church-bell partial series (hum, prime, minor tierce, quint, nominal and
upper partials) with per-partial exponential decay and a short strike transient. No external
source material. Run: python3 game/d54/m1_belfry/source/gen_bell_toll.py
"""
import math
import os
import random
import struct
import wave

RATE = 44100
SECONDS = 4.8
BASE = 174.0
# (ratio, amplitude, decay seconds)
PARTIALS = [
    (0.5, 0.55, 6.0),
    (1.0, 0.80, 4.2),
    (1.19, 0.55, 3.2),
    (1.5, 0.30, 2.4),
    (2.0, 0.70, 2.8),
    (2.51, 0.22, 1.4),
    (2.66, 0.20, 1.1),
    (3.01, 0.14, 0.9),
    (4.07, 0.10, 0.5),
]


def main() -> None:
    out = os.path.join(os.path.dirname(__file__), "..", "audio", "bell_toll.wav")
    out = os.path.normpath(out)
    os.makedirs(os.path.dirname(out), exist_ok=True)
    rng = random.Random(54)
    n = int(RATE * SECONDS)
    samples = [0.0] * n
    for ratio, amp, decay in PARTIALS:
        w = 2.0 * math.pi * BASE * ratio / RATE
        k = 1.0 / (decay * RATE)
        phase = rng.random() * math.pi
        for i in range(n):
            samples[i] += amp * math.exp(-i * k) * math.sin(w * i + phase)
    strike = int(RATE * 0.018)
    for i in range(strike):
        samples[i] += (rng.random() * 2.0 - 1.0) * 0.6 * (1.0 - i / strike)
    fade = int(RATE * 0.4)
    for i in range(fade):
        samples[n - 1 - i] *= i / fade
    peak = max(abs(s) for s in samples) or 1.0
    gain = 0.7 / peak
    with wave.open(out, "wb") as f:
        f.setnchannels(1)
        f.setsampwidth(2)
        f.setframerate(RATE)
        f.writeframes(b"".join(struct.pack("<h", int(s * gain * 32767)) for s in samples))
    print("wrote", out, n, "samples")


if __name__ == "__main__":
    main()
