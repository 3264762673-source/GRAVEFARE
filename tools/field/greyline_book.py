"""Bind actual exported movies, chapter marks, score and stills to an offline railway guide."""

from __future__ import annotations

import argparse
import base64
import hashlib
import json
import re
import tempfile
import zipfile
from pathlib import Path

if __package__:
    from .greyline_contents import EDITION
else:
    from greyline_contents import EDITION

ROOT = Path(__file__).resolve().parents[2]
ART = ROOT / "docs/field-study/greyline"
ANSWER = ROOT / "tmp/answer"
COVER = ROOT / "assets/client/greyline/greyport.png"
BOOK = f"{EDITION}-随车手册.html"
BUNDLE = f"{EDITION}-随车合辑.zip"
GAME = [f"{EDITION}-{p}.zip" for p in ("macOS-arm64", "Web")]
TRACK = f"{EDITION}-原声.m4a"
SOURCES = {
    "ride": ("greyFilm", 18),
    "pump": ("greyPump", 4),
    "cast": ("greyCast", 4),
    "seven": ("greyHits", 7),
}
PAGES = [
    (
        "钟楼",
        "03-belfry",
        "station_00",
        "钟楼的半圆窗给远处的钟勾出轮廓。桥面断开时，两枚铜色箭头把人引向左边的维修廊。",
    ),
    (
        "红灯",
        "headlight",
        "voice_flood",
        "水漫上站台，车头的灯还亮着。出站闸靠钟楼的中继放行，许岚只能看着那盏红灯，等钟响。",
    ),
    (
        "铸造所",
        "03-foundry",
        "leg_0_entry",
        "从两层检修道都能看见炉心。顺着高管上栈桥，或沿旧管线下到泵房，两条路都绕回这团橙光。",
    ),
    (
        "铜翼",
        "02-moodboard",
        "voice_down",
        "装甲胸前的两片翼取自铁路道徽。顺着车头找到同一个图案，车厢里还有一枚更小的。",
    ),
    (
        "末节车厢",
        "carriage",
        "voice_here",
        "最后一排，靠窗。列车开走前，小乘客把书包往自己这边挪了一点。",
    ),
]
ACTORS = [
    ("xeno", "普通异种", "看冠刺", "伏低时冠刺向前钩，露出破绽时整束垂下。"),
    ("spitter", "吐酸怪", "看双鳃", "侧鳃扇形展开，受击后贴回脸颊。"),
    ("bloater", "囊虫", "看肋弓", "腹部膨起前肋弓先向两侧撑开，硬直时向内收。"),
    ("elite", "重甲异种", "看肩线", "横扫前肩甲跟着身体转过去，失衡时前臂下坠。"),
]


def check(valid, message):
    if not valid:
        raise ValueError(message)


def digest(file: Path) -> str:
    with file.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def embed(path: Path) -> str:
    raw = path.read_bytes()
    check(raw.startswith(b"\x89PNG\r\n\x1a\n"), str(path))
    return "data:image/png;base64," + base64.b64encode(raw).decode("ascii")


def read_sections(meta: Path) -> list[dict]:
    chapters = []
    for block in meta.read_text().split("[CHAPTER]")[1:]:
        info = dict(line.split("=", 1) for line in block.strip().splitlines())
        check(info["TIMEBASE"] == "1/1000", "unexpected timebase")
        chapters.append(
            dict(start=int(info["START"]), end=int(info["END"]), name=info["title"])
        )
    return chapters


def validate(chapters, count):
    check(len(chapters) == count, "missing chapter")
    offset = 0
    for c in chapters:
        check(c["start"] == offset and c["end"] > offset and c["name"], str(c))
        offset = c["end"]


def contents(options, out):
    films = []
    loose = GAME + [TRACK]
    for k, (_, count) in SOURCES.items():
        report = json.loads((getattr(options, k) / "reel.json").read_bytes())
        check(report["key"] == k, "incorrect film")
        src = report["src"]
        check(re.fullmatch(EDITION + r"-[\u4e00-\u9fff]+\.mp4", src), src)
        check(digest(out / src) == report["sha256"], src)
        validate(report["chapters"], count)
        films.append(
            {key: report[key] for key in ("src", "chapters", "title", "key", "lines")}
        )
        loose.append(src)
    check(
        [len(film["lines"]) for film in films] == [30, 14, 0, 0],
        "unexpected dialog count",
    )
    check(
        len({line["key"] for film in films for line in film["lines"]}) == 32,
        "missing spoken lines",
    )
    score = read_sections(options.album / "concert.txt")
    check(digest(out / TRACK) == digest(options.album / "greyline-suite.m4a"), TRACK)
    validate(score, 11)
    for name in GAME:
        with zipfile.ZipFile(out / name) as package:
            check(package.testzip() is None, name)
    art = [
        dict(
            title=title,
            sketch=embed(ART / (source + ".png")),
            still=embed(options.ride / (take + ".png")),
            text=text,
        )
        for title, source, take, text in PAGES
    ]
    actors = [
        dict(
            title=name,
            part=part,
            text=text,
            poses=[
                embed(options.cast / f"{key}_{state}.png")
                for state in ("watch", "open", "warn")
            ],
        )
        for key, name, part, text in ACTORS
    ]
    data = dict(
        films=films,
        album=dict(src=TRACK, chapters=score),
        art=art,
        actors=actors,
        game=GAME,
    )
    return data, loose


def write_book(out, data):
    template = Path(__file__).with_suffix(".html").read_text()
    payload = json.dumps(data, ensure_ascii=False, separators=(",", ":")).replace(
        "<", r"\u003c"
    )
    check(
        template.count("@@GUIDE@@") == template.count("@@COVER@@") == 1,
        "invalid template",
    )
    document = template.replace("@@COVER@@", embed(COVER)).replace("@@GUIDE@@", payload)
    with tempfile.TemporaryDirectory(dir=out) as tmp:
        page = Path(tmp) / BOOK
        page.write_text(document, encoding="utf-8")
        page.replace(out / BOOK)


def bundle(out, members):
    manifest = "".join(f"{digest(out / name)}  {name}\n" for name in members)
    with tempfile.TemporaryDirectory(dir=out) as tmp:
        pack = Path(tmp) / BUNDLE
        folder = BUNDLE[:-4] + "/"
        with zipfile.ZipFile(pack, "x") as z:
            for name in members:
                compression = (
                    zipfile.ZIP_DEFLATED if name == BOOK else zipfile.ZIP_STORED
                )
                z.write(out / name, folder + name, compression)
            z.writestr(folder + "SHA256SUMS.txt", manifest.encode())
            z.writestr(
                folder + "请先读我.txt",
                (
                    "完整解压合辑，双击「"
                    + BOOK
                    + "」。请把影片、原声与手册留在同一文件夹。\n"
                    "游戏客户端另行解压。Mac 包适用于 Apple Silicon，本机签名，未经公证。\n"
                    "网页版解压后按其说明启动本地服务器，不能双击 index.html。\n"
                ).encode(),
            )
        with zipfile.ZipFile(pack) as z:
            check(z.testzip() is None, "bad bundle")
        pack.replace(out / BUNDLE)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", type=Path, default=ROOT / "export")
    parser.add_argument("--album", type=Path, default=ANSWER / "theme")
    for name, (tag, _) in SOURCES.items():
        parser.add_argument(
            "--" + name, type=Path, default=ANSWER / "through" / tag / "play"
        )
    parser.add_argument("--bundle", action="store_true")
    options = parser.parse_args()
    out = options.out
    data, loose = contents(options, out)
    write_book(out, data)
    if options.bundle:
        bundle(out, [BOOK] + loose)
    print(
        "GREYLINE_BOOK_RESULT",
        digest(out / BOOK),
        digest(out / BUNDLE) if options.bundle else "",
    )


if __name__ == "__main__":
    main()
