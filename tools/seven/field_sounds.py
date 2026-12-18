"""Render the original mono field mix. Run from the project root with NumPy.

The sounds are generated from seeded noise, resonators and reflected taps.
No recorded samples or runtime effects are used. Cues use the existing
Weapons and Impacts buses, playback rates, variant selection and voice caps.
"""
import argparse
import wave
from pathlib import Path

import numpy as np

RATE = 24000
BANK = {
    # duration, takes, playback pitch, maximum sample level in dB
    "hammer": (0.265, 3, 1.25, -1.30),
    "mill": (0.096, 3, 0.92, -2.3),
    "spire": (0.840, 3, 1.0, -1.7),
    "vault": (1.380, 2, 1.0, -2.2),
    "cascade": (1.050, 3, 1.0, -3.4),
    "answer": (0.442, 1, 1.0, -3.3),
    "unanswered": (0.190, 1, 1.0, -3.3),
}


def relay_response(chime: np.ndarray, marked: bool) -> np.ndarray:
    """The approach chime is shared. A stamped ticket signals a real mark."""
    length = round(RATE * BANK["unanswered"][0])
    open_ring = chime[:length].copy()
    fade = round(RATE * 0.040)
    open_ring[-fade:] *= 0.5 + 0.5 * np.cos(np.linspace(0.0, np.pi, fade))
    if not marked:
        return open_ring

    rng = np.random.default_rng(47019)
    t = np.arange(len(chime)) / RATE

    def ease(start, end):
        return 0.5 + 0.5 * np.cos(np.pi * np.clip((t - start) / (end - start), 0.0, 1.0))

    def strike(at, decay, attack):
        x = np.maximum(0.0, t - at)
        return (1.0 - np.exp(-x / attack)) * np.exp(-x / decay)

    def ring(at, hz, decay, bend=0, attack=0.0008):
        x = np.maximum(t - at, 0.0)
        turns = x * hz + 0.008 * bend * (1.0 - np.exp(-x / 0.008))
        return np.sin(2.0 * np.pi * turns) * strike(at, decay, attack)

    def fibre(at, decay, low, high):
        f = np.fft.rfftfreq(t.size, 1.0 / RATE)
        band = np.clip((f - low) / 250.0, 0.0, 1.0) * np.clip((high - f) / 550.0, 0.0, 1.0)
        grit = np.fft.irfft(np.fft.rfft(rng.standard_normal(t.size)) * band, n=t.size)
        return grit / np.std(grit) * strike(at, decay, 0.00035)

    # Copper die and paper, then a quieter return at the spring's octave.
    press = 0.36 * ring(0.204, 659, 0.023, 122)
    press += 0.19 * ring(0.205, 1669, 0.013, 208)
    press += 0.115 * fibre(0.203, 0.009, 920, 4450)
    press += 0.20 * ring(0.263, 967, 0.032, -97)
    press += 0.16 * ring(0.264, 330, 0.042, 91)
    press += 0.082 * fibre(0.265, 0.014, 690, 3650)
    press += 0.084 * ring(0.272, 1320, 0.050, attack=0.004)
    answer = (chime + 1.74 * press) * ease(0.284, 0.387)
    # Match the previous chime's energy at the same peak, before separating the attacks.
    answer *= 1.0 + 0.128909221 * (1.0 - ease(0.192, 0.200))
    knee = 0.45 + 0.213 * np.tanh((np.abs(answer) - 0.45) / 0.213)
    hot = (t >= 0.192) & (np.abs(answer) > 0.45)
    answer[hot] = np.sign(answer[hot]) * knee[hot]
    # Keep the opening and the reply on one voice. The die lands as the marker settles.
    answer[:length] -= open_ring
    result = np.pad(answer[:round(0.387 * RATE)], (round(RATE * 0.055), 0))
    result[:length] += open_ring
    return result


def render(kind: str, take: int) -> np.ndarray:
    length, _, pitch, peak = BANK[kind]
    marked = kind == "answer"
    if marked or kind == "unanswered":
        # Use the same 850 ms seed and noise spectrum in both cuts.
        length, kind = 0.850, "answer"
    rng = np.random.default_rng(52663 + sum(map(ord, kind)) * 11 + take)
    t = np.arange(round(RATE * length)) / RATE / pitch
    freq = np.fft.rfftfreq(t.size, 1 / RATE / pitch)
    size = rng.uniform(0.94, 1.05)

    def env(start: float, decay: float, rise: float = 0.0006):
        x = np.maximum(0, t - start)
        return (1 - np.exp(-x / rise)) * np.exp(-x / decay)

    def grit(lo: float, hi: float):
        # Broad shoulders avoid pre-ringing at each cut-off.
        white = np.fft.rfft(rng.standard_normal(t.size))
        slope = (1 + (lo / np.maximum(freq, 1)) ** 6) * (1 + (freq / hi) ** 8)
        n = np.fft.irfft(white / np.sqrt(slope), n=t.size)
        return n / n.std()

    def drop(start, target, depth, sweep, decay):
        x = np.maximum(0, t - start)
        phase = x * target + sweep * depth * (1 - np.exp(-x / sweep))
        return np.sin(2 * np.pi * phase * size) * env(start, decay)

    def metal(start, decay, fundamental):
        # Inharmonic partials of a narrow struck plate.
        modes = [(1.0, 1), (1.593, 0.53), (2.715, 0.33), (3.92, 0.19)]
        waves = sum(amp * np.sin(2 * np.pi * fundamental * size * ratio * t)
                    for ratio, amp in modes)
        return env(start, decay) * waves

    if kind == "cascade":
        # The second layer of a large blast lives behind the first impact.
        # Fragments land off the beat, leaving a clear centre for Relay.
        y = 0.31 * grit(110, 490) * env(0.036, 0.15, 0.027)
        y += 0.19 * grit(540, 1650) * env(0.016, 0.079, 0.013)
        for at in sorted(rng.uniform(0.073, 0.77, 14)):
            fade = 0.43 * np.exp(-at * 2.9)
            y += fade * metal(at, rng.uniform(0.018, 0.055), rng.uniform(375, 1260))
            y += fade * grit(880, 4880) * env(at, 0.006)
    elif kind == "answer":
        # Give the coincident blast the first transient. Keep the rising
        # two-note call distinct from a break and audible over the decay.
        y = 0.34 * metal(0.012, 0.041, 1340)
        for at, hz in [(0.061, 526), (0.192, 790)]:
            y += 0.63 * metal(at, 0.114, hz)
            y += 0.41 * drop(at, hz / 2, 25, 0.014, 0.17)
        y += 0.09 * grit(450, 1650) * env(0.205, 0.22, 0.035)
    else:
        # Body centre, initial pitch fall, decay, shell size. The separate
        # upper partial carries the impact on a small speaker.
        root, bend, decay, room = {
            "hammer": (104, 238, 0.046, 0.061),
            "mill": (126, 262, 0.016, 0.025),
            "spire": (83, 296, 0.061, 0.16),
            "vault": (64, 168, 0.142, 0.29),
        }[kind]
        sweep = min(0.018, decay * 0.24)
        body = 1.47 if kind == "hammer" else 1.03
        upper = 0.81 if kind == "hammer" else 0.63
        y = body * drop(0, root, bend, sweep, decay)
        y += upper * drop(0.001, root * 2.34, bend * 0.74, sweep, decay * 0.84)
        y += 0.51 * grit(180, 1150) * env(0, decay * 0.81)
        y += 0.57 * grit(1050, 5100) * env(0, min(0.017, decay * 0.36), 0.00017)
        y += 0.22 * grit(170, 780) * env(0.012, room * 0.84, 0.012)
        if kind == "vault":
            y += 0.68 * grit(55, 300) * env(0.019, 0.178, 0.015)
            y += 0.48 * drop(0.042, 102, 69, 0.053, 0.138)
            y += 0.35 * grit(125, 450) * env(0.148, 0.224, 0.03)
            # The shell of the vault buckles ahead of the room wave. Give its
            # first 24 ms weight above the phone's roll-off. Leave the low
            # swell, fragment timing and the relay cue's shared opening intact.
            y += 1.82 * drop(0.001, 249, 191, 0.013, 0.024)
            y += 0.81 * drop(0.0027, 356, 372, 0.005, 0.013)
            # Scattered falling grains, with progressively darker reflections.
            for at in sorted(rng.uniform(0.089, 0.65, 13)):
                chip = grit(920, 4200) + metal(at, 0.024, rng.uniform(900, 1700))
                y += 0.19 * np.exp(-at * 3.5) * chip * env(at, rng.uniform(0.003, 0.011))
        elif kind == "spire":
            y += 0.43 * drop(0.004, 394, 1490, 0.033, 0.041)
            y += 0.21 * metal(0.046, 0.087, 637)
            y += 0.24 * grit(260, 1660) * env(0.089, 0.091, 0.012)
        else:
            y += 0.30 * metal(0.005, decay * 0.58, 863 if kind == "mill" else 655)
            y += 0.26 * grit(610, 3580) * env(decay * 0.73, 0.004)
        # Diffuse return. Scatter the first reflections so the ring never
        # lands as a separate attack, even in the longest cavity.
        wall = grit(190, 1300) * env(room * 0.29, room, room * 0.27)
        for ratio, gain in [(0.39, 0.145), (0.64, 0.092), (0.97, 0.065)]:
            delay = int(ratio * room * RATE * pitch * rng.uniform(0.95, 1.05))
            wall[delay:] += gain * y[:-delay] * 7
        y += 0.109 * wall

    # Smooth saturation, mono bass roll-off and a click-free end.
    drive = {"vault": 1.25, "hammer": 2.00}.get(kind, 1.62)
    y = np.tanh(y * drive)
    roll = 1 + (48 / np.maximum(freq, 1)) ** 6
    y = np.fft.irfft(np.fft.rfft(y) / np.sqrt(roll), n=t.size)
    y *= np.clip(t / 0.00035, 0, 1) * np.clip((t[-1] - t) / 0.018, 0, 1)
    y *= 10 ** (peak / 20) / np.max(np.abs(y))
    return relay_response(y, marked) if kind == "answer" else y


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", type=Path, default=Path("audio/seven_impact"))
    out = parser.parse_args().out
    out.mkdir(parents=True, exist_ok=True)
    for name, (_, count, pitch, _) in BANK.items():
        for i in range(1, count + 1):
            pcm = render(name, i)
            path = out / (f"{name}_{i:02}.wav" if count > 1 else f"{name}.wav")
            with wave.open(str(path), "wb") as f:
                f.setparams((1, 2, RATE, 0, "NONE", "not compressed"))
                f.writeframes(np.rint(pcm * 32767).astype("<i2").tobytes())
            split = round(RATE * pitch * 0.04)
            levels = [20 * np.log10(np.max(np.abs(pcm)))]
            for block in (pcm[:split], pcm[split:3 * split], pcm[3 * split:]):
                if block.size:
                    levels.append(10 * np.log10(np.mean(block ** 2)))
            print(path.name, "peak / RMS first 40 ms, next 80 ms, tail (dBFS)",
                  " ".join(f"{db:.1f}" for db in levels))


if __name__ == "__main__":
    main()
