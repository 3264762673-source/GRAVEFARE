"""Build a portable local chapter player next to a matching pair of ZIPs and movies."""

import argparse
import base64
from html import escape
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SAMPLES = ROOT / "tmp/oath"


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--name", default="钟楼断讯")
    parser.add_argument("--chapters", type=Path, default=SAMPLES / "movies")
    parser.add_argument("--out", type=Path, default=ROOT / "export")
    args = parser.parse_args()
    if not args.name or args.name in {".", ".."} or Path(args.name).name != args.name:
        parser.error("a single output name is required")
    for suffix in ["-macOS-arm64.zip", "-Web.zip"]:
        if not (args.out / (args.name + suffix)).is_file():
            parser.error(f"missing playable package {args.name}{suffix}")
    films = {}
    for key, suffix, poster in (
        ("run", "实机演示.mp4", "check/scene_00.png"),
        ("motion", "动作演示.mp4", "motion/ready.png"),
    ):
        filename = args.name + suffix
        if not (args.out / filename).is_file():
            parser.error(f"missing movie {filename}")
        films[key] = {
            "src": filename,
            "poster": "data:image/png;base64,"
            + base64.b64encode((SAMPLES / poster).read_bytes()).decode("ascii"),
            "cues": json.loads((args.chapters / f"{key}.json").read_text()),
        }
    template = Path(__file__).with_suffix(".html").read_text()
    payload = json.dumps(films, ensure_ascii=False).replace("<", r"\u003c")
    path = args.out / (args.name + "回放.html")
    template = template.replace("__PACKAGE__", escape(args.name))
    path.write_text(template.replace("__FILMS__", payload), encoding="utf-8")
    print(
        "FIELD_REVIEW_RESULT",
        len(films["run"]["cues"]),
        len(films["motion"]["cues"]),
        path.stat().st_size,
    )


if __name__ == "__main__":
    main()
