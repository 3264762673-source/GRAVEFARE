#!/usr/bin/env python3
"""Draw a time-accurate min/max envelope from the two sources and the stereo print."""
from __future__ import annotations

import json
import wave
from functools import lru_cache
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont

from audit import (LEAD_MS, RATE, REVIEW, ROOT, START_MS, STEMS, TAPS,
                   VOICE, read_pcm, require, sha)

BACKGROUND, PANEL = "#0A141A", "#102128"
WHITE, MUTED, SOFT = "#F1F3E9", "#9CB3BA", "#C7D5D7"
CYAN, GOLD, LILAC = "#66D5CE", "#FFB45E", "#D6C0FD"
RULE, GRID = "#35505B", "#203741"
FONT = ROOT / "assets/fonts/noto-sans-sc/font.ttf"
WIDTH, HEIGHT = 2560, 1440
X0, X1 = 290, 2446
CANVAS = Image.new("RGB", (WIDTH, HEIGHT), BACKGROUND)
DRAW = ImageDraw.Draw(CANVAS)


@lru_cache(maxsize=20)
def font(size: int, weight: int) -> ImageFont.FreeTypeFont:
    value = ImageFont.truetype(str(FONT), size)
    value.set_variation_by_axes([weight])
    return value


def label(x: int, y: int, text: str, size: int, ink: str = WHITE,
          weight: int = 470, anchor: str = "lm") -> None:
    DRAW.text((x, y), text, fill=ink, font=font(size, weight), anchor=anchor)


def line(x: int, y: int, xx: int, yy: int, color: str = RULE, width: int = 1) -> None:
    DRAW.line((x, y, xx, yy), fill=color, width=width)


def dashed(x: int, top: int, bottom: int, ink: str) -> None:
    for y in range(top, bottom, 13):
        line(x, y, x, min(y+6, bottom), ink, 2)


def time_x(ms: float) -> int:
    return X0 + round(ms * (X1-X0)/4900)


def source(name: str, offset: int) -> np.ndarray:
    samples, rate = read_pcm(name)
    view = np.zeros(rate*49//10)
    start = round(offset*rate/1000)
    view[start:start+len(samples)] = np.asarray(samples) / 32768.0
    return view


def master(path: Path) -> np.ndarray:
    with wave.open(str(path), "rb") as wav:
        require(wav.getparams()[:4] == (2, 3, RATE, 235200), "Unexpected print format")
        raw = np.frombuffer(wav.readframes(wav.getnframes()), dtype=np.uint8)
    triplets = raw.reshape(-1, 2, 3).astype(np.int32)
    values = ((triplets[:, :, 2] << 24) | (triplets[:, :, 1] << 16) | (triplets[:, :, 0] << 8))
    return values / (1 << 31)


def waveplot(audio: np.ndarray, x0: int, x1: int, y: int, half_height: int,
             ink: str, magnification: float = 1.0) -> None:
    indices = np.floor(np.arange(x1-x0)*len(audio)/(x1-x0)).astype(np.int32)
    lows = np.minimum.reduceat(audio, indices)
    highs = np.maximum.reduceat(audio, indices)
    scale = half_height * magnification
    line(x0, y, x1, y)
    for i, (low, high) in enumerate(zip(lows, highs)):
        if max(abs(low), abs(high)) * scale > .35:
            line(x0+i, y-round(high*scale), x0+i, y-round(low*scale), ink)
            if i and (low > highs[i-1] or high < lows[i-1]):
                previous, current = (highs[i-1], low) if low > highs[i-1] else (lows[i-1], high)
                line(x0+i-1, y-round(previous*scale), x0+i, y-round(current*scale), ink)


def zoom(left: int, event: dict, taps: np.ndarray, second: bool) -> None:
    right = left + 1172
    DRAW.rounded_rectangle((left, 876, right, 1308), radius=14, fill=PANEL)
    marker = event["event_ms"]
    local = event["local_ms"]
    peak = event["sample_peak_event_ms"]
    label(left+38, 934, "第二敲" if second else "第一敲", 34, GOLD, 680)
    label(left+200, 933, f"{marker/1000:.3f} s", 38, WHITE, 640)
    label(right-37, 934, f'就近标记帧  {event["frame_nearest_event"]}', 25, SOFT, 510, "rm")
    a, b = left+50, right-50
    def tick(offset: float) -> int:
        return a + round((offset+20) * (b-a) / 140)
    # Original 44.1 kHz PCM only. The visor marker crosses the same continuous decay.
    for off in range(-20, 121, 20):
        x = tick(off)
        line(x, 990, x, 1180, GRID, 2)
        label(x, 1203, "0" if not off else f"{off:+d}", 21, MUTED, 450, "mm")
    view = taps[round((local-20)*44.1):round((local+120)*44.1)]
    waveplot(view, a, b, 1080, 156, GOLD)
    dashed(tick(0), 980, 1175, WHITE)
    x = tick(peak-marker)
    sample = taps[event["sample_peak_44100"]]
    tip = round(1080-156*sample)
    DRAW.ellipse((x-5, tip-5, x+5, tip+5), fill=WHITE)
    if second:
        dashed(tick(50), 974, 1180, LILAC)
        label(tick(50)+17, 1002, "面罩回显  +50 ms", 24, LILAC, 570)
    label(left+40, 1260, f'峰值  {peak/1000:.6f} s     {event["sample_peak_dbfs"]:.2f} dBFS',
          25, WHITE, 480)
    label(right-38, 1260, "相对起音  /  ms", 21, MUTED, 470, "rm")


def main() -> None:
    timing = json.loads((REVIEW / "timing.json").read_text())
    signals = json.loads((REVIEW / "signals.json").read_text())
    record = signals["measurements"]["mix"]
    require(record["sha256"] == sha(STEMS/"mix.wav"), "Recheck mix before plotting")
    meter = record["meter"]
    a, b = timing["contacts"]
    voice = timing["dialogue"]
    speech, knocks = source(VOICE, LEAD_MS), source(TAPS, 0)
    stereo = master(STEMS/"mix.wav")
    line(90, 55, 90, 163, GOLD, 8)
    label(122, 71, "GRAVEFARE     /     南岸防线     /     SC00    P15     •     v001", 26, GOLD, 600)
    label(120, 140, "两次敲击", 55, WHITE, 730)
    label(390, 143, "原声与审片混音", 31, SOFT, 490)
    label(2468, 74, "51.100 – 56.000 s     /     147 帧     /     30 fps", 27, SOFT, 550, "rm")
    label(2468, 137, f'{meter["lufs"]:.2f} LUFS      {meter["dbtp"]:.2f} dBTP', 35, WHITE, 610, "rm")
    line(90, 197, 2470, 197, RULE, 2)
    # Source time increases from left to right. Each lane uses a linear scale.
    for ms in [*range(0, 4800, 500), 4900]:
        x = time_x(ms)
        line(x, 293, x, 774, GRID, 2)
        label(x, 814, f"{(START_MS+ms)/1000:.1f}", 25, MUTED, 490, "mm")
    label(92, 812, "母时轴  /  秒", 24, MUTED)
    line(X0, 448, X1, 448, GRID)
    line(X0, 620, X1, 620, GRID)
    for y, title, source_label, ink in (
        (370, "艾莉原声", "knockback.wav", CYAN), (536, "敲击原声", "reply.wav", GOLD),
        (698, "总混", "mix.wav", WHITE),
    ):
        label(92, y-21, title, 30, ink, 660)
        label(92, y+24, source_label, 20, MUTED)
    waveplot(speech, X0, X1, 370, 82, CYAN)
    waveplot(knocks, X0, X1, 536, 82, GOLD)
    for ch, y in enumerate((665, 744)):
        label(253, y, "LR"[ch], 19, MUTED, 500)
        waveplot(stereo[:, ch], X0, X1, y, 40, SOFT)
    cue = time_x(LEAD_MS)
    tail = time_x(voice["physical_end_ms"] - START_MS)
    dashed(cue, 281, 431, CYAN)
    dashed(tail, 281, 431, CYAN)
    label(cue, 251, f'对白起播  {voice["play_in_ms"]/1000:.3f} s', 26, CYAN, 610)
    label(tail-66, 250, f'文件结束  {voice["physical_end_ms"]/1000:.3f} s', 26, CYAN, 610, "rm")
    line(tail-55, 253, tail, 276, CYAN, 2)
    label(tail-66, 285, f'距首敲  {voice["gap_to_first_hit_ms"]:.1f} ms', 21, SOFT, 470, "rm")
    x1, x2 = time_x(a["local_ms"]), time_x(b["local_ms"])
    for x, marker in ((x1, a), (x2, b)):
        dashed(x, 268, 778, GOLD)
        label(x, 249, f'{marker["event_ms"]/1000:.3f}', 30, GOLD, 680, "mm")
    line(x1+6, 374, x2-6, 374, GOLD, 2)
    for x in (x1+7, x2-7):
        line(x, 363, x, 385, GOLD, 3)
    label((x1+x2)//2, 326, f'间隔  {timing["spacing_ms"]/1000:.3f} s', 30, GOLD, 670, "mm")
    visor = time_x(timing["visor_only"]["event_ms"]-START_MS)
    dashed(visor, 426, 615, LILAC)
    line(visor+4, 427, visor+57, 427, LILAC, 2)
    label(visor+78, 423, "54.740 s  面罩回显", 26, LILAC, 610)
    label(visor+78, 466, "只保留第二敲的余响", 24, SOFT, 420)
    zoom(90, a, knocks, False)
    zoom(1298, b, knocks, True)
    label(92, 1370, "上图按峰值包络绘制。下图放大原声的 140 ms 窗口，白点标出采样峰值。", 24, MUTED, 470)
    label(2468, 1370, "原声  44.1 kHz    /    混音  48 kHz    24 bit    立体声", 24, SOFT, 520, "rm")
    out = REVIEW.parent / "waveform.png"
    CANVAS.save(out)
    print(f"P15_WAVEFORM {WIDTH}x{HEIGHT} sha256={sha(out)}")


if __name__ == "__main__":
    main()
