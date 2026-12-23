#!/usr/bin/env python3
"""Eastgate boarding response, clocked to the two original physical contacts."""
from __future__ import annotations

import io
import json

import numpy as np
from PIL import Image, ImageDraw

from audit import ROOT, SAMPLES, STEMS, TAPS, VERSION, read_pcm, require, sha
from mix import gain
from turnover import Package, SMP, convert, decode24, digest, pcm24, read_args
from waveform import (BACKGROUND, CYAN, FONT, GOLD, GRID, MUTED, PANEL, RULE, WHITE, font)

E11_MS = 1900
SEEK_MS = 2500
P15_GAIN_DB = 2.75


def graphic(raw: np.ndarray, previous: np.ndarray, peaks: list[int]) -> bytes:
    """Overlay actual signed peaks. Within a pixel, keep both polarity extrema."""
    canvas = Image.new("RGB", (2240, 1260), BACKGROUND)
    draw = ImageDraw.Draw(canvas)

    def label(x: int, y: int, text: str, size: int, color: str = WHITE, weight: int = 470,
              anchor: str = "lm") -> None:
        draw.text((x, y), text, font=font(size, weight), fill=color, anchor=anchor)

    label(92, 76, "GRAVEFARE    /    SC05     E11     +     SC00     P15                     48 kHz     •     PCM 24", 26, CYAN, 600)
    label(92, 158, "车尾的回应", 62, WHITE, 740)
    label(2144, 158, "两次接触相隔 1.010 秒   /   48,480 个采样点", 35, WHITE, 570, "rm")
    label(92, 234, "E11   原电平", 28, GOLD, 600)
    label(334, 234, "P15   +2.75 dB", 28, CYAN, 600)
    label(2144, 234, "共用横轴从源录音 2.500 秒开始。上方为 E11 时码，下方为序章母时码。", 25, MUTED, 470, "rm")

    def panel(x: int, y: int, w: int, h: int, start: int, end: int, ticks: list[int]) -> None:
        draw.rounded_rectangle((x, y, x+w, y+h), 16, PANEL)
        left, right, middle = x+55, x+w-55, y+h//2
        def at(ms: float) -> int:
            return left + round((ms-start)/(end-start)*(right-left))
        for t in ticks:
            pos = at(t)
            hue = WHITE if t in (80, 1090) else MUTED
            draw.line((pos, y+71, pos, y+h-70), fill=RULE if hue == WHITE else GRID, width=2)
            label(pos, y+38, f"{t/1000:.3f}", 23, hue, 520, "mm")
            label(pos, y+h-38, f"{(t+53600)/1000:.3f}", 23, hue, 520, "mm")
        draw.line((left, middle, right, middle), fill=RULE, width=2)
        for values, color in ((previous, CYAN), (raw, GOLD)):
            edges = np.linspace(start*SMP, end*SMP, right-left+1, dtype=int)
            amp = (h/2-78)/(1 << 23)
            for i, (a, b) in enumerate(zip(edges, edges[1:])):
                segment = values[a:b, 0]
                if np.any(segment):
                    draw.line((left+i, middle-round(amp*segment.max()),
                               left+i, middle-round(amp*segment.min())), fill=color, width=1)
        for sample in peaks:
            ms = sample/SMP
            if start <= ms < end:
                pos = at(ms)
                draw.polygon([(pos-8, y+70), (pos+8, y+70), (pos, y+81)], fill=GOLD)

    panel(92, 292, 2056, 332, 0, 1900, [0, 80, 300, 500, 700, 900, 1090, 1300, 1500, 1700, 1900])
    for index, anchor in enumerate((80, 1090)):
        x = (92, 1138)[index]
        label(x, 687, f"0{index+1}    接触窗  {anchor} ms", 32, WHITE, 620)
        label(x+1008, 687, f"采样峰值  {peaks[index]/SMP:.3f} ms", 27, GOLD, 570, "rm")
        panel(x, 742, 1010, 335, anchor-20, anchor+100,
              [anchor+d for d in (-20, 0, 20, 40, 60, 80, 100)])
    label(92, 1140, "定位采用 10 毫秒窗口内的绝对峰值，阈值为全段峰值的 2%。三角标示原波形的采样峰值。", 27)
    label(92, 1200, "两轨均为左声道实测，左右声道相同。54.740 秒保留第二击余响，面罩回显没有新增声音。", 26, MUTED)
    data = io.BytesIO()
    canvas.save(data, "PNG")
    return data.getvalue()


def main() -> None:
    package = Package(read_args(__doc__), "SC05", "E11", 57)
    row, = [r for r in package.cues if r["cue_id"] == "field.taps"]
    package.approved(row, "fx")
    require(row["bound_path"] == TAPS and int(row["file_seek_ms"]) == SEEK_MS
            and int(row["play_in_ms"]) == 0 and int(row["duration_ms"]) == E11_MS
            and row["en"].endswith("[Two taps]"), "Changed Eastgate cue")
    ancestor = json.loads((ROOT / "audio/field_takes/sources.json").read_text())["wood"]
    require(sha(ROOT / ancestor["source"]) == ancestor["sha256"], "Changed tap ancestry")
    package.inputs.update(digest([ancestor["source"], "audio/field_takes/sources.json",
                                  "audio/last_train/TrainRadio.tscn", "game/induction/field_transmission.gd",
                                  "game/greyline/dawn/field_dawn.gd", "tools/seven/field_recordings.py",
                                  (STEMS/"knocks.wav").relative_to(ROOT).as_posix(),
                                  FONT.relative_to(ROOT).as_posix()]))
    source, rate = read_pcm(TAPS)
    first = SEEK_MS * rate // 1000
    end = first + E11_MS * rate // 1000
    require(len(source)-end == 4410 and not any(source[end:]), "Loss of audible tail")
    selected = convert(np.asarray(source[first:end]) / 32768.0)
    raw = pcm24(selected)
    matched = pcm24(selected * gain(P15_GAIN_DB))
    previous = decode24(STEMS/"knocks.wav", SAMPLES)[SEEK_MS*SMP:(SEEK_MS+E11_MS)*SMP]
    require(np.array_equal(matched, previous), "Window differs from P15")
    amplitudes = np.max(np.abs(raw[:, 0].reshape(-1, 480)), axis=1)
    active = np.flatnonzero(amplitudes >= .02*amplitudes.max())
    regions = np.split(active, np.flatnonzero(np.diff(active) > 1)+1)
    anchors = [int(region[0])*10 for region in regions]
    peaks = [int(i*SMP + np.argmax(np.abs(raw[i*SMP:(i+100)*SMP, 0]))) for i in anchors]
    markers = [int(r["event_ms"]) for r in package.markers if r["shot_id"] == "E11"]
    require(anchors == markers == [80, 1090] and peaks == [4128, 52608], "Check physical taps")
    package.put(package.sub, b"1\n00:00:00,080 --> 00:00:01,900\n[Two taps]\n")
    package.wav("master/stems/knocks.wav", raw)
    package.wav("master/stems/mix.wav", matched)
    package.put("review/audio/waveform.png", graphic(raw, previous, peaks))
    package.document("source/audio/mix.json", {
        "cue": "field.taps", "clock": "One guarded departure after boarding, no radio-open click.",
        "source": TAPS, "source_exclusive_samples_44100": [first, end],
        "source_exclusive_ms": [SEEK_MS, SEEK_MS+E11_MS], "omitted_silent_samples_44100": len(source)-end,
        "resampling": "Kaiser beta 9 polyphase 160/147, dual mono, PCM24 round to nearest",
        "knocks_gain_db": 0, "mix_gain_from_source_db": P15_GAIN_DB,
        "playback": "Select mix or knocks once. Both contain the same effects cue.",
        "no_additions": "No speech, click, music, visor, wheel or other movement sweetening.",
        "scope": "Isolated timing insert. No permission check, boarding or play capture is asserted.",
        "p15_reference": (VERSION / "master/stems/knocks.wav").relative_to(ROOT).as_posix(),
        "p15_exclusive_samples_48000": [SEEK_MS*SMP, (SEEK_MS+E11_MS)*SMP],
        "archive": ancestor, "review": "Check the wooden source against the onscreen metal.",
    })
    package.finish({
        "window_ms": 10, "threshold_relative_to_peak": .02, "anchors_ms": anchors,
        "anchors_samples": [a*SMP for a in anchors], "peaks_samples": peaks,
        "spacing_samples": peaks[1]-peaks[0], "same_as_p15_max_error_lsb": 0,
        "dual_mono_max_error_lsb": int(np.max(np.abs(raw[:, 0]-raw[:, 1]))),
        "caption_cps": round(len("[Two taps]") / 1.82, 4),
    }, ["master/stems/mix.wav"])


if __name__ == "__main__":
    main()
