"""Build the offline screening document next to the two unmodified films."""
import base64
import json
import re
from pathlib import Path

HERE = Path(__file__).resolve().parent
FPS = 30

# The final edge is exclusive. Frame numbers refer to each edit, not the takes.
MAIN = {
    "src": "AfterTwoTaps.mp4",
    "title": "两声之后",
    "frames": 849,
    "shots": [
        [0, "P14", "听清人数", "左手从发话键撤开，视线跟到钢板。"],
        [114, "P15", "离板，再敲", "指节离开钢板，再落下。重量最后转到护腕。"],
        [261, "B07", "别等我", "先转头，肩和枪身跟上，枪口稳住。"],
        [375, "B08", "空轨", "车灯退到远处，枪口压低。"],
        [540, "B09", "多算一个人", "换握停顿，指节略松，再托稳枪。"],
        [669, "F09", "给空位半秒", "肩带先绷直，包底离座，坐垫回弹。"],
        [792, "E11", "还是那两下", "指节敲过金属，手掌留在原地。"],
    ],
    "pairs": [["南岸", 191, 222], ["东门桥", 794, 825]],
    "unvoiced": 0,
}

ENDING = {
    "src": "private/LastSeat.mp4",
    "title": "把重量留给座椅",
    "frames": 501,
    "shots": [
        [0, "R01", "座面承重", "先碰到座面，坐垫压下后略微回弹。"],
        [51, "R02", "右手收回", "腕先走，五指依次收拢，最后落在膝甲上。"],
        [102, "R03", "等候点名", "视线留在司机的方向。"],
        [210, "R04", "只点一次头", "低点停留约四帧，肩膀随后放松。"],
        [339, "R05", "看向车窗", "头先于躯干转向车窗，晨光跟进。"],
        [432, "R06", "留一口气", "松肩结束，画面淡出。"],
    ],
    "pairs": [],
    "unvoiced": 2,
}

STAMP = re.compile(r"(\d{2}):([0-5]\d):([0-5]\d),(\d{3})")


def millis(stamp):
    match = STAMP.fullmatch(stamp)
    if not match:
        raise ValueError(f"Invalid SRT time {stamp!r}")
    hour, minute, second, fraction = map(int, match.groups())
    return ((hour * 60 + minute) * 60 + second) * 1000 + fraction


def read_cues(path, frames):
    """Preserve line breaks and exact millisecond boundaries from both tracks."""
    cues = []
    source = path.read_text(encoding="utf-8-sig").strip()
    for number, block in enumerate(re.split(r"\n[ \t]*\n+", source), 1):
        lines = block.splitlines()
        if len(lines) < 3 or lines[0].strip() != str(number):
            raise ValueError(f"{path}: missing or out-of-order cue {number}")
        start, stop = map(millis, re.split(r"\s+-->\s+", lines[1].strip()))
        if not 0 <= start < stop <= round(frames * 1000 / FPS):
            raise ValueError(f"{path}: cue {number} outside picture")
        if cues and start < cues[-1][1]:
            raise ValueError(f"{path}: overlapping cue {number}")
        cues.append([start, stop, "\n".join(lines[2:])])
    return cues


def film(directory, spec, prefix):
    path = directory / spec["src"]
    if not path.is_file() or not path.stat().st_size:
        raise ValueError(f"Missing film: {path}")
    tracks = {lang: read_cues(directory / f"{prefix}.{lang}.srt", spec["frames"])
              for lang in ("en", "zh")}
    if [cue[:2] for cue in tracks["en"]] != [cue[:2] for cue in tracks["zh"]]:
        raise ValueError(f"Caption timing differs between tracks: {prefix}")
    if len(tracks["en"]) < spec["unvoiced"]:
        raise ValueError(f"Missing opening cues: {prefix}")
    return {**spec, "tracks": tracks}


def build(directory):
    directory = Path(directory)
    pdf = directory / "AfterTwoTaps.review.pdf"
    if not pdf.is_file() or not pdf.stat().st_size:
        raise ValueError(f"Missing storyboard: {pdf}")
    main = film(directory, MAIN, "conform/AfterTwoTaps")
    ending = film(directory, ENDING, "private/LastSeat")
    # Avoid revealing the ending to a casual search. This is not encryption.
    private = base64.b64encode(json.dumps(ending, ensure_ascii=False).encode()).decode()
    data = json.dumps({"fps": FPS, "main": main, "private": private},
                      ensure_ascii=False, separators=(",", ":")).replace("<", r"\u003c")
    html = (HERE / "template.html").read_text(encoding="utf-8")
    for marker, source in [("@@STYLE@@", "screen.css"), ("@@LOGIC@@", "screen.js")]:
        html = html.replace(marker, (HERE / source).read_text(encoding="utf-8"))
    if html.count("@@DATA@@") != 1:
        raise ValueError("Missing screening data slot")
    output = directory / "Review.html"
    output.write_text(html.replace("@@DATA@@", data), encoding="utf-8")
    return output


if __name__ == "__main__":
    print(build(HERE.parent))
