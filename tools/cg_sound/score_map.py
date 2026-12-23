"""Plot compact, sample-derived programme and dialogue evidence. No picture content."""
from __future__ import annotations

import io

import numpy as np
from PIL import Image, ImageDraw

from mix import SCALE
from turnover import SMP
from waveform import (BACKGROUND, CYAN, FONT, GOLD, GRID, LILAC, MUTED, PANEL, RULE, WHITE, font)


def graphic(parts: dict[str, np.ndarray], timings: list[dict], levels: dict) -> bytes:
    canvas = Image.new("RGB", (2560, 1440), BACKGROUND)
    draw = ImageDraw.Draw(canvas)

    def label(x: int, y: int, words: str, size: int, color: str = WHITE, weight: int = 470,
              anchor: str = "lm") -> None:
        draw.text((x, y), words, font=font(size, weight), fill=color, anchor=anchor)

    label(88, 68, "GRAVEFARE    /    SC00    SOUTH BANK                                      P01   —   P17", 28, CYAN, 630)
    label(88, 150, "南岸防线的声音时轴", 60, WHITE, 730)
    label(2470, 72, "63.800 s     /     1,914 帧     /     每声道 3,062,400 个采样点", 30, MUTED, 510, "rm")
    label(2470, 154, f"48 kHz     PCM 24        {levels['lufs']:.2f} LUFS       {levels['dbtp']:.2f} dBTP",
          40, WHITE, 640, "rm")
    left, right = 341, 2448
    def pos(ms: float) -> int:
        return left+round(ms*(right-left)/63800)
    rows = [("审片总混", "mix", WHITE), ("英文对白", "dialogue_wet", CYAN),
            ("枪声与撞击", "battle", GOLD), ("电台与按键", "radio", LILAC),
            ("苏醒与敲击", "hand", GOLD), ("连续配乐", "music", CYAN)]
    edges = np.linspace(0, 63800*SMP, right-left+1, dtype=int)
    for i, (title, stem, color) in enumerate(rows):
        y = 337 if i == 0 else 467 + 100*(i-1)
        draw.rounded_rectangle((86, y-46, 2470, y+46), 9, fill=PANEL)
        label(118, y, title, 29, color, 540)
        if stem == "battle":
            audio = parts["weapons"]+parts["squad"]+parts["impacts"]
        elif stem == "hand":
            audio = parts["knocks"]+parts["breath"]
        else:
            audio = parts[stem]
        # One vertical extent per pixel. Use both channels at a fixed full-scale reference.
        for col, (start, stop) in enumerate(zip(edges, edges[1:])):
            window = audio[start:stop]
            lo, hi = int(window.min()), int(window.max())
            if lo == hi == 0:
                continue
            amp = 48/SCALE
            draw.line((left+col, y-round(hi*amp), left+col, y-round(lo*amp)), fill=color, width=1)
        for second in range(0, 61, 5):
            x = pos(second*1000)
            draw.line((x, y-42, x, y-35), fill=RULE, width=2)
            draw.line((x, y+35, x, y+42), fill=RULE, width=2)
        draw.line((left, y, right, y), fill=RULE)
    label(119, 263, "母时码  /  秒", 26, MUTED)
    for second in [*range(0, 61, 5), 63.8]:
        label(pos(second*1000), 263, f"{second:02}" if isinstance(second, int) else "63.8", 25, MUTED, 520, "mm")
    for index, row in enumerate(timings, 1):
        x0, x1 = pos(row["file_start_ms"]), pos(row["file_end_ms"])
        draw.rounded_rectangle((x0, 389, x1, 415), 4, fill=CYAN)
        label((x0+x1)//2, 402, f"{index:02}", 19, BACKGROUND, 660, "mm")
    for ms, text in [(11910, "11.910   面罩受击"), (17870, "17.870   呼喊"),
                     (25320, "25.320   断联"), (36370, "36.370   再按键"),
                     (43660, "43.660   提示"), (53680, "53.680   双敲开始"), (59720, "59.720   跑动")]:
        x = pos(ms)
        draw.line((x, 935, x, 959), fill=GOLD, width=3)
        label(x, 993, text, 22, GOLD, 580, "mm")
    label(89, 1077, "听审定位", 32, WHITE, 600)
    for x, number, title, lines in [
            (88, "01", "苏醒", ["13.800  保留原有非语言喘息", "16.480  录音起播，17.870  才喊出 Finn"]),
            (889, "02", "两次呼叫", ["28.740 与 36.370  只用源轨按键", "43.660  提示后，按键波形在 43.720  起"]),
            (1682, "03", "问答", ["51.210  女孩开口前的录音起点", "53.680 与 54.690  两击，面罩回显不触发声音"])]:
        label(x, 1153, number, 29, CYAN, 680)
        label(x+75, 1153, title, 30, WHITE, 590)
        for i, title_line in enumerate(lines):
            label(x+75, 1215+i*52, title_line, 26, WHITE)
    label(88, 1373, "横轴连续，纵轴采用相同线性满幅标尺。颜色用于区分声部，实际声音以独立分轨为准。", 25, MUTED)
    label(2470, 1373, "对白上方色条标出 11 个文件的播放区间。", 25, MUTED, 470, "rm")
    data = io.BytesIO()
    canvas.save(data, "PNG")
    return data.getvalue()
