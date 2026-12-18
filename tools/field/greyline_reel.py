"""Make a chaptered H.264 screener from an actual Grey Line Godot capture.

The game emits marks indexed by frames drawn, independent of wall time. Trim
only before the menu or branch, and after the report. For the close shots,
present the whole shuffle bag in recorded order without retiming any contact.
"""

from __future__ import annotations

import argparse
from dataclasses import dataclass
import hashlib
import json
from pathlib import Path
import re
import subprocess
import tempfile

import cv2
import numpy as np

if __package__:
    from .greyline_contents import EDITION
else:
    from greyline_contents import EDITION

ROOT = Path(__file__).resolve().parents[2]
NAMES = {
    "play": "Gameplay-EN",
    "ride": "两章实机",
    "pump": "泵房支线",
    "seven": "七式近景",
    "cast": "异种观察",
}
WATCH_CUTS = {
    0: "The Last Train",
    1: "The service gallery",
    2: "Close quarters",
    3: "Resupply",
    4: "The bridge lock",
    5: "Rising Water",
    6: "Cross the span",
    7: "A Window Seat",
    8: "Hold the relay",
    9: "The Toll",
    10: "Watch the rear",
    11: "The last gate",
    12: "Until We Meet",
    20: "Lights Out",
    21: "Steam Clears",
    22: "A Way Up",
    23: "Return Flow",
    24: "Window Seat",
}
CAST = {"xeno": "普通异种", "spitter": "吐酸怪", "bloater": "囊虫", "elite": "重甲异种"}
CUTS = {
    0: "红灯",
    1: "廊道里的动静",
    2: "破围",
    3: "整备",
    4: "桥闸",
    5: "绞盘的声音",
    6: "夺桥",
    7: "窗边的约定",
    8: "守住中继台",
    9: "钟响了",
    10: "回头看",
    11: "后门",
    12: "第四十八人",
    20: "终点熄灯",
    21: "白雾散去",
    22: "铁板搭桥",
    23: "两股回流",
    24: "靠窗的座位",
}
TAKES = {
    "finisher_cinematic": "挑起",
    "finisher_stomp": "踏地",
    "finisher_combo": "连击",
    "finisher_hammer": "重落",
    "finisher_sweep": "横扫",
    "finisher_hook": "勾击",
    "finisher_leap": "跃击",
}


@dataclass(frozen=True)
class Cue:
    label: str
    frame: int
    stop: str


def require(test, detail):
    if not test:
        raise ValueError(detail)


def timeline(directory: Path, name: str, fps: int) -> tuple[list[Cue], int]:
    result = json.loads((directory / "result.json").read_bytes())
    run = result["data"]
    require(result["ok"] and not run["failures"], "capture has test failures")
    log = (directory / "run.log").read_text(errors="replace")
    require(
        "FIELD_MOVIE_AUDIO" in log and "ERROR:" not in log, "missing mix or bad capture"
    )
    if name == "cast":
        takes = run["takes"]
        require([row["clip"] for row in takes] == list(CAST), "need all four actors")
        require(run["fps"] == fps, "sampling rate mismatch")
        cues = [Cue(CAST[row["clip"]], row["in"], "异种") for row in takes]
        return cues, takes[-1]["out"]
    if name == "seven":
        require(
            set(run["clips"]) == set(TAKES) and len(run["clips"]) == 7,
            "need seven different gestures",
        )
        cues = [Cue(TAKES[row["clip"]], row["in"], "近景") for row in run["takes"]]
        require(
            all(
                hits == 2 and shots == 5 and hold
                for hits, shots, hold, *_ in run["contacts"]
            ),
            "both contacts must be present",
        )
        return cues, run["takes"][-1]["out"] + round(fps * 0.1)
    record = json.loads((directory.parent / "summary.json").read_bytes())
    require(record["ok"] and record["options"]["movie"], "no verified movie")
    require(record["options"]["fps"] == fps, "clock mismatch")
    require(len(run["voices"]) == 30, "missing lines")
    stamps = {row["event"]: row["render"] for row in run["timeline"]}
    pump = name == "pump"
    english = name == "play"
    if english:
        options = record["options"]
        require(options["lang"] == "en" and options["cuts"] == "watch", "English full story needed")
        require(options["pointer"] == "touch" and not options["replay"], "need the touch journey")
        require(run["levels"] == ["field_belfry", "field_foundry"], "need both live chapters")
        require(180 <= (stamps["tap Menu"] - 1 - stamps["menu"]) / fps <= 300, "duration")
        require(("cut 22" in stamps) != ("cut 21" in stamps), "need one playable valve order")
        cues = [Cue("South Quay", stamps["menu"], "Greyport")]
    else:
        require(f"cut {22 if pump else 21}" in stamps, "wrong valve order")
        cues = [] if pump else [Cue("灰港南站", stamps["menu"], "站台")]
    for n, label in (WATCH_CUTS if english else CUTS).items():
        key = f"cut {n}"
        if (n >= 20 or not pump) and key in stamps:
            group = ("Belfry" if n < 20 else "Foundry") if english else ("钟楼" if n < 20 else "炉心")
            cues.append(Cue(label, stamps[key], group))
    require(len(cues) == (4 if pump else 18), "wrong number of chapter marks")
    require(stamps["tap Menu"] - stamps["report2"] >= fps * 2, "short final report")
    return cues, stamps["tap Menu"] - 1


def metadata(
    folder: Path, name: str, fps: int, marks: list[Cue], end: int
) -> tuple[Path, list[dict]]:
    start = marks[0].frame
    data = [
        ";FFMETADATA1",
        f"title={EDITION} · The Last Light" if name == "play" else f"title={EDITION} · {NAMES[name]}",
        "artist=Grey Line",
        f"album={EDITION}",
    ]
    chapters = []
    for index, item in enumerate(marks):
        nxt = marks[index + 1].frame if index < len(marks) - 1 else end
        require(nxt > item.frame, "non-monotonic chapter marks")
        a, b = [round((frame - start) * 1000 / fps) for frame in (item.frame, nxt)]
        title = f"{item.stop} · {item.label}"
        data += [
            "[CHAPTER]",
            "TIMEBASE=1/1000",
            f"START={a}",
            f"END={b}",
            f"title={title}",
        ]
        chapters.append(dict(name=item.label, group=item.stop, start=a, end=b))
    path = folder / "chapters.txt"
    path.write_text("\n".join(data) + "\n", encoding="utf-8")
    return path, chapters


def srt(ms: int) -> str:
    seconds, millis = divmod(ms, 1000)
    hours, seconds = divmod(seconds, 3600)
    minutes, seconds = divmod(seconds, 60)
    return f"{hours:02}:{minutes:02}:{seconds:02},{millis:03}"


def transcript(root: Path, name: str, fps: int, first: int, last: int) -> list[dict]:
    """Align translations to rendered line starts, accounting for cut preparation."""
    if name not in {"ride", "play", "pump"}:
        return []
    data = json.loads((root / "result.json").read_bytes())["data"]["timeline"]
    script = (ROOT / "game/induction/last_train_story.gd").read_text()
    pattern = r'Beat\.new\("(\w+)", ([\d.]+), &"\w+", &"(\w+)"'
    lookup = {
        key: (float(length), role) for key, length, role in re.findall(pattern, script)
    }
    catalog = json.loads((ROOT / "localization/messages.json").read_bytes())["messages"]
    require(len(lookup) == 32, "incorrect cue sheet")
    rows = []
    entries = []
    for i, event in enumerate(data):
        frame = event["render"]
        if frame < first or frame >= last or not event["event"].startswith("voice "):
            continue
        key = event["event"].split()[1]
        span, role = lookup[key]
        begin = round((frame - first) * 1000 / fps)
        stop = min(
            round((min(data[i + 1]["render"], last) - first) * 1000 / fps),
            begin + round(1000 * span),
        )
        require(stop - begin > 1400, f"short dialogue {key}")
        speaker = catalog["train." + role]["translations"]
        line = catalog["train.line." + key]["translations"]
        label = speaker["en"].rsplit("/", 1)[-1].strip()
        rows.append(
            dict(
                key=key,
                start=begin,
                end=stop,
                who=speaker["zh"].split("·")[-1].strip(),
                zh=line["zh"],
                en=label + "  /  " + line["en"],
            )
        )
        entries.append(f"{len(rows)}\n{srt(begin)} --> {srt(stop)}\n{rows[-1]['en']}\n")
    require(len(rows) == (14 if name == "pump" else 30), "incorrect spoken line count")
    (root / "english.srt").write_text("\n".join(entries), encoding="utf-8")
    return rows


def encode(
    ff: str,
    video: Path,
    dest: Path,
    meta: Path,
    fps: int,
    first: int,
    last: int,
    lines: list[dict],
    gain_db: float = 0.0,
) -> None:
    visual = (
        f"trim=start_frame={first}:end_frame={last},setpts=N/({fps}*TB),"
        "scale=in_range=full:out_range=tv,format=yuv420p,setsar=1"
    )
    sound = (
        f"atrim=start={first / fps:.7f}:end={last / fps:.7f},asetpts=PTS-STARTPTS,"
        f"volume={gain_db:.3f}dB,"
        f"afade=t=in:d=0.08,afade=t=out:st={(last - first) / fps - 0.16:.7f}:d=0.16"
    )
    subprocess.run(
        [
            ff,
            "-nostdin",
            "-loglevel",
            "error",
            "-n",
            "-i",
            str(video),
            "-f",
            "ffmetadata",
            "-i",
            str(meta),
            *(["-i", str(meta.parent / "english.srt")] if lines else []),
            "-map",
            "0:v:0",
            "-map",
            "0:a:0",
            *(
                [
                    "-map",
                    "2:s:0",
                    "-c:s",
                    "mov_text",
                    "-metadata:s:s:0",
                    "language=eng",
                    "-disposition:s:0",
                    "0",
                ]
                if lines
                else []
            ),
            "-map_metadata",
            "1",
            "-map_chapters",
            "1",
            "-vf",
            visual,
            "-fps_mode",
            "cfr",
            "-r",
            str(fps),
            "-af",
            sound,
            "-c:v",
            "libx264",
            "-preset",
            "medium",
            "-crf",
            "18",
            "-g",
            str(fps * 2),
            "-threads",
            "5",
            "-c:a",
            "aac",
            "-b:a",
            "192k",
            "-movflags",
            "+faststart",
            str(dest),
        ],
        check=True,
    )


def verify(
    ff: str, movie: Path, original: Path, marks: list[Cue], end: int, fps: int
) -> dict:
    """Compare independent decoded frames and inspect the muxed track, not just FFmpeg's exit code."""
    start = marks[0].frame
    ref = cv2.VideoCapture(str(original))
    video = cv2.VideoCapture(str(movie))
    errors = []
    try:
        require(ref.isOpened() and video.isOpened(), "could not decode")
        require(abs(video.get(cv2.CAP_PROP_FPS) - fps) < 0.01, "wrong display rate")
        count = round(video.get(cv2.CAP_PROP_FRAME_COUNT))
        require(count == end - start, f"missing frames {count} vs {end - start}")
        size = [
            round(video.get(k))
            for k in (cv2.CAP_PROP_FRAME_WIDTH, cv2.CAP_PROP_FRAME_HEIGHT)
        ]
        for i, cue in enumerate(marks):
            following = marks[i + 1].frame if i + 1 < len(marks) else end
            offset = (following - cue.frame) // 2
            frame = cue.frame + offset
            ref.set(cv2.CAP_PROP_POS_FRAMES, frame)
            video.set(cv2.CAP_PROP_POS_FRAMES, frame - start)
            a, source = ref.read()
            b, screen = video.read()
            require(a and b and source.shape == screen.shape, f"missing {cue}")
            diff = round(float(cv2.absdiff(screen, source).mean()), 2)
            errors.append(diff)
            require(diff < 12, f"frame {frame} differs by {diff}")
    finally:
        ref.release()
        video.release()
    raw = subprocess.check_output(
        [
            ff,
            "-v",
            "error",
            "-i",
            str(movie),
            "-map",
            "0:a:0",
            "-ar",
            "12000",
            "-f",
            "f32le",
            "-",
        ]
    )
    audio = np.frombuffer(raw, dtype="<f4").reshape(-1, 2)
    delta = round(len(audio) / 12000 - count / fps, 5)
    rms = np.sqrt(np.mean(audio.astype(float) ** 2, axis=0))
    separation = float(np.mean(np.abs(audio[:, 0] - audio[:, 1])))
    require(
        abs(delta) < 0.05 and min(rms) > 0.0001, f"silent or out of sync {delta} {rms}"
    )
    text = subprocess.check_output(
        [ff, "-v", "error", "-i", str(movie), "-f", "ffmetadata", "-"], text=True
    )
    require(text.count("[CHAPTER]") == len(marks), "MP4 chapter count")
    starts = re.findall(r"^START=(\d+)$", text, flags=re.MULTILINE)
    for when, mark in zip(starts, marks, strict=True):
        require(mark.label in text, f"chapter title lost {mark}")
        require(
            abs(int(when) - (mark.frame - start) * 1000 / fps) < 2, "wrong chapter time"
        )
    return dict(
        fps=fps,
        frames=count,
        size=size,
        frame_errors=errors,
        stereo_delta=separation,
        rms_db=[round(float(20 * np.log10(v)), 1) for v in rms],
        audio_offset_s=delta,
    )


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "path", type=Path, help="Capture directory with run.avi and result.json"
    )
    parser.add_argument("name", choices=NAMES)
    parser.add_argument("--out", type=Path, default=ROOT / "export")
    parser.add_argument("--ffmpeg", default="ffmpeg")
    parser.add_argument("--gain-db", type=float, default=0.0)
    args = parser.parse_args()
    require(-12.0 <= args.gain_db <= 0.0, "expected attenuation between 0 and 12 dB")
    root = args.path.resolve(strict=True)
    args.out.mkdir(parents=True, exist_ok=True)
    movie = root / "run.avi"
    capture = cv2.VideoCapture(str(movie))
    try:
        require(capture.isOpened(), "no movie")
        fps = round(capture.get(cv2.CAP_PROP_FPS))
        total = round(capture.get(cv2.CAP_PROP_FRAME_COUNT))
    finally:
        capture.release()
    name = args.name
    marks, end = timeline(root, name, fps)
    start = marks[0].frame
    require(0 <= start < end <= total, f"frame bounds {start}, {end}, {total}")
    filename = f"{EDITION}-{NAMES[name]}.mp4"
    final = args.out / filename
    require(not final.exists(), f"output exists {final}")
    meta, chapters = metadata(root, name, fps, marks, end)
    lines = transcript(root, name, fps, start, end)
    with tempfile.TemporaryDirectory(dir=args.out) as tmp:
        dest = Path(tmp) / filename
        encode(args.ffmpeg, movie, dest, meta, fps, start, end, lines, args.gain_db)
        review = verify(args.ffmpeg, dest, movie, marks, end, fps)
        if lines:
            text = subprocess.check_output(
                [
                    args.ffmpeg,
                    "-v",
                    "error",
                    "-i",
                    str(dest),
                    "-map",
                    "0:s:0",
                    "-f",
                    "srt",
                    "-",
                ],
                text=True,
            )
            require(text.count("-->") == len(lines), "lost a subtitle")
            for line in lines:
                require(line["en"] in text and srt(line["start"]) in text, line["key"])
        with dest.open("rb") as stream:
            digest = hashlib.file_digest(stream, "sha256").hexdigest()
        dest.rename(final)
    report = dict(
        src=filename,
        chapters=chapters,
        lines=lines,
        key=name,
        title=NAMES[name],
        in_frame=start,
        out_frame=end,
        audit=review,
        gain_db=args.gain_db,
        sha256=digest,
    )
    (root / "reel.json").write_text(
        json.dumps(report, ensure_ascii=False, indent=2) + "\n"
    )
    print("GREYLINE_REEL_RESULT", name, len(chapters), review, final.stat().st_size)


if __name__ == "__main__":
    main()
