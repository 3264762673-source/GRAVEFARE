"""Locate the build's captured keyframes in its full-resolution Godot movie.

Use a first pass on luminance signatures, a local search and a strict average
error threshold. The analysis never modifies screenshots or the input movie.
Output includes an FFmetadata chapter list and a JSON review index.
"""

import argparse
from dataclasses import dataclass
import json
from pathlib import Path
import re

import cv2
import numpy as np

ROOT = Path(__file__).resolve().parents[2]


@dataclass(frozen=True)
class Cue:
    shot: str
    title: str
    lead: float
    description: str


def script(kind: str) -> list[Cue]:
    if kind == "motion":
        return [
            Cue("ready", "移动与急转", 0.35, "转向、反向急停、冲刺起步"),
            Cue("dash", "冲刺与回身", 0.22, "冲刺起势与成功避险后的反向回摆"),
            Cue("burst", "开火与换弹", 0.23, "连续射击、提前换弹、空仓自动换弹"),
            Cue("draw", "星轨展开", 0.18, "切枪后表盘展开，开镜时外环折入"),
            Cue("precision", "瞄准与命中", 0.65, "确认命中才亮起的外圈"),
            Cue("windup", "正反手挥击", 0.15, "比较两次挥击的肩部方向和回落"),
            Cue("seize", "处刑与收势", 0.31, "接近虚弱目标、点按处刑、恢复控制"),
        ]
    source = (ROOT / "game/induction/orders.gd").read_text()
    rows = re.findall(r'^\s*\["([^"]+)", "([^"]+)", "[^"]+", "[^"]+"\],', source, re.M)
    assert len(rows) == 13
    return [
        Cue(f"scene_{i:02}", title, 0.82, description)
        for i, (title, description) in enumerate(rows)
    ]


def signature(frame: np.ndarray) -> np.ndarray:
    thumb = cv2.resize(frame, (96, 54), interpolation=cv2.INTER_AREA)
    return cv2.cvtColor(thumb, cv2.COLOR_BGR2GRAY).astype(np.int16)


def identify(movie: Path, references: Path, cues: list[Cue]) -> tuple:
    cap = cv2.VideoCapture(str(movie))
    if not cap.isOpened():
        raise ValueError(movie)
    fps = cap.get(cv2.CAP_PROP_FPS)
    refs = np.stack(
        [signature(cv2.imread(str(references / f"{x.shot}.png"))) for x in cues]
    )
    losses = []
    while True:
        ok, frame = cap.read()
        if not ok:
            break
        error = np.abs(refs - signature(frame)).mean(axis=(1, 2))
        losses.append(error)
    cap.release()
    matrix = np.stack(losses)
    matches = matrix.argmin(axis=0)
    errors = matrix.min(axis=0)
    print(f"MATCH fps={fps:.3f} samples={len(losses)} worst_mae={errors.max():.2f}")
    for cue, index, loss in zip(cues, matches, errors, strict=True):
        print(f"{cue.shot:12s} {index / fps:7.3f} {loss:.3f}")
    if not (np.diff(matches) > 0).all() or errors.max() > 3.0:
        raise RuntimeError("Captured frames do not match this movie")
    return matches / fps, len(losses) / fps


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("kind", choices=["run", "motion"])
    parser.add_argument("input", type=Path)
    parser.add_argument("--trim", type=float, required=True)
    parser.add_argument("--tail", type=float, default=0.1)
    parser.add_argument("--out", type=Path, default=ROOT / "tmp/oath/movies")
    args = parser.parse_args()
    cues = script(args.kind)
    reference = "check" if args.kind == "run" else "motion"
    times, length = identify(args.input, ROOT / "tmp/oath" / reference, cues)
    end = round(length - args.trim - args.tail, 3)
    start = [
        round(max(0, t - cue.lead - args.trim), 3)
        for t, cue in zip(times, cues, strict=True)
    ]
    start[0] = 0.0
    chapters = []
    metadata = [";FFMETADATA1", "title=钟楼断讯"]
    for i, (cue, begin, stop) in enumerate(
        zip(cues, start, start[1:] + [end], strict=True), 1
    ):
        assert stop > begin
        chapters.append(
            {
                "begin": begin,
                "end": stop,
                "title": cue.title,
                "description": cue.description,
            }
        )
        metadata.extend(
            [
                "[CHAPTER]",
                "TIMEBASE=1/1000",
                f"START={round(begin * 1000)}",
                f"END={round(stop * 1000)}",
                f"title={i:02} {cue.title}",
            ]
        )
    args.out.mkdir(exist_ok=True, parents=True)
    (args.out / f"{args.kind}.ffmeta").write_text(
        "\n".join(metadata) + "\n", encoding="utf8"
    )
    (args.out / f"{args.kind}.json").write_text(
        json.dumps(chapters, ensure_ascii=False, indent=2), encoding="utf8"
    )
    print(f"FIELD_CHAPTERS_RESULT cues={len(cues)} duration={end:.3f} trim={args.trim}")


if __name__ == "__main__":
    main()
