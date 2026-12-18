"""Analyse the engine's four actual field_score_mix.gd capture taps.

The meter on a bus precedes its fader. Apply that bus's captured default
fader once when comparing stems. Master already includes all routed buses.
Keep raw PCM and analysis under the same isolated CHECK_OUT directory.
"""

import argparse
import json
from pathlib import Path

import numpy as np
import pyloudnorm as pyln
from scipy import signal
from scipy.io import wavfile

from grey_score import TITLE, db, true_peak


def analyse(path):
    result = json.loads((path / "result.json").read_text())
    assert result["ok"]
    data = result["data"]
    rate = data["rate"]
    meter = pyln.Meter(rate)
    audio = {}
    for bus, n in data["frames"].items():
        src = np.memmap(path / (bus + ".f32"), dtype="<f4", mode="r").reshape(-1, 2)
        assert len(src) == n, (bus, len(src), n)
        audio[bus] = src
    rows = []
    errors = 0
    stems = []
    markers = []
    position = 0
    for section in data["sections"]:
        order = section["order"]
        levels = {}
        for bus, values in audio.items():
            start, end = section["offset"][bus], section["end"][bus]
            stem = values[start:end] * 10 ** (data["gain"][bus] / 20)
            levels[bus] = round(meter.integrated_loudness(stem), 2)
            if bus == "Master":
                master = stem
            if bus == "Music":
                # Before the Music fader, compare adjacent samples for clicks.
                step = np.abs(np.diff(values[start:end], axis=0))
                max_step = float(np.max(step))
        markers.append((order, position))
        position += len(master)
        peak = round(float(true_peak(master)), 2)
        margin = round(levels["Voice"] - levels["Music"], 2)
        album = len(master) / rate
        drift = section["max_delta"]
        row = {
            "order": order,
            "title": TITLE[order],
            "takes": len(section["voices"]),
            "seconds": round(album, 2),
            "clock": round(section["clock"], 2),
            "max_delta_ms": round(1000 * drift, 1),
            "cursor_jumps": section.get("jumps"),
            "max_music_step": round(max_step, 5),
            "lufs": levels,
            "master_peak_dbtp": peak,
            "voice_lead_lu": margin,
        }
        rows.append(row)
        print(
            f"{TITLE[order]:12s} {levels['Master']:6.2f} LUFS {peak:6.2f} dBTP "
            f"music {levels['Music']:6.2f} lead {margin:+5.2f} LU "
            f"max drift {drift * 1000:5.1f} ms / {album:5.2f}s"
        )
        if not (
            peak < -1.0
            and margin >= 8
            and -27 < levels["Master"] < -12
            and drift < 0.25
            and max_step < 0.05
        ):
            errors += 1
        wavfile.write(
            path / (TITLE[order] + ".wav"),
            rate,
            np.rint(master * 32767).clip(-32767, 32767).astype("<i2"),
        )
        stems.append(master.mean(axis=1))
    report = {"rate": rate, "gain": data["gain"], "rows": rows, "errors": errors}
    (path / "mix.json").write_text(json.dumps(report, indent=2) + "\n")
    return np.concatenate(stems), rate, markers, errors


def plot(path, wave, rate, markers):
    """Draw raw amplitude and log-frequency STFT data on a shared film clock."""
    from PIL import Image, ImageDraw

    width = 1440
    height = 398
    image = Image.new("RGB", (width, height), "#081924")
    pen = ImageDraw.Draw(image)
    pen.text(
        (12, 7),
        "GREY LINE    //    RADIO SUITE     |     Godot mix     |     master waveform + spectrum (40 Hz to 12 kHz)",
        fill="#f7d4a6",
    )
    x = wave[: len(wave) // width * width].reshape(width, -1)
    for i, (lower, upper) in enumerate(zip(x.min(axis=1), x.max(axis=1))):
        pen.line(
            (i, 100 + lower * 59, i, 100 + upper * 59),
            fill="#fcbb62" if max(upper, -lower) < 0.85 else "#fd4949",
        )
    amp = np.zeros((208, width))
    freq = np.geomspace(12000, 40, len(amp))
    win = 4096
    for i, cell in enumerate(x):
        a = i * len(cell)
        chunk = wave[a : a + win]
        power = (
            abs(np.fft.rfft(chunk * signal.windows.hann(len(chunk)), n=win)) * 2 / win
        )
        amp[:, i] = np.interp(freq, np.fft.rfftfreq(win, 1 / rate), power)
    values = np.clip((db(amp) + 90) / 65, 0, 1)
    colors = np.array(
        [[4, 13, 24], [14, 51, 74], [32, 136, 156], [250, 207, 128], [255, 246, 216]]
    )
    rgb = np.array(
        [np.interp(values, np.linspace(0, 1, len(colors)), col) for col in colors.T]
    )
    image.paste(Image.fromarray(np.moveaxis(rgb, 0, -1).astype(np.uint8)), (0, 164))
    for order, pos in markers:
        x0 = int(pos * width / len(wave))
        pen.line((x0, 29, x0, 372), fill="#a8bdc1")
        pen.text((x0 + 4, 25), f"{order}  {TITLE[order]}", fill="#b7e0e8")
        pen.text((x0 + 4, 377), f"{pos / rate:.1f}s", fill="#b7e0e8")
    image.save(path / "mix.png")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("path", type=Path)
    parser.add_argument("--plot", action="store_true")
    args = parser.parse_args()
    wave, rate, markers, errors = analyse(args.path)
    if args.plot:
        plot(args.path, wave, rate, markers)
    print(f"GREY_SCORE_MIX_RESULT clips={len(markers)} failures={errors}")
    raise SystemExit(1 if errors else 0)


if __name__ == "__main__":
    main()
