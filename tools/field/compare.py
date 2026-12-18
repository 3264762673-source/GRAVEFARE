"""Present original captures from two local runs, without resampling either frame."""

import argparse
import base64
import json
import struct
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
PLATES = [
    (
        "browser",
        "menu",
        "门厅",
        "看头盔、胸甲和重心。主菜单里的卫士会转头巡视，双脚保持着地。",
    ),
    (
        "browser",
        "play",
        "操作",
        "看右侧换装键的剪影与下一件装备的名称，再看前臂旁的铜翼浮雕。",
    ),
    (
        "browser",
        "scope",
        "星轨",
        "对照开镜时右上按钮的青色回路。它随按压点亮，松手后复位。",
    ),
    (
        "check",
        "detail_05",
        "铁桥",
        "看桥面两侧的黄铜绞盘、导轨和配重。中央的菱形刻度随桥面一起升起。",
    ),
    (
        "check",
        "enemy_spitter_close",
        "受击",
        "看右前方的红弧和青色三角。三角表示护甲尚在。下方的冠刺随异种扑击向外张开。",
    ),
    (
        "motion",
        "seize",
        "处刑",
        "抓取时，手臂先向右让出视野。拖动分界线，看异种的眼睛和冠刺是否被挡住。",
    ),
    (
        "check",
        "end",
        "撤离",
        "结算显示本局的用时、击杀、近战击杀、承伤、回甲和最高同屏敌人数。",
    ),
]


def png(file: Path) -> tuple[tuple[int, int], str]:
    raw = file.read_bytes()
    if raw[:8] != b"\x89PNG\r\n\x1a\n" or raw[12:16] != b"IHDR":
        raise ValueError(file)
    size = struct.unpack_from(">II", raw, 16)
    return size, "data:image/png;base64," + base64.b64encode(raw).decode("ascii")


def collect(baseline: Path, browser: Path, captures: Path) -> list[dict]:
    plates = []
    for source, stem, label, note in PLATES:
        original = baseline / ("shipping-web" if source == "browser" else source)
        current = browser if source == "browser" else captures / source
        a_size, older = png(original / (stem + ".png"))
        b_size, newer = png(current / (stem + ".png"))
        if a_size != b_size or older == newer:
            raise ValueError(f"{source}/{stem}: mismatched size or duplicate")
        plates.append(
            {
                "title": label,
                "note": note,
                "width": a_size[0],
                "height": a_size[1],
                "source": {
                    "browser": "浏览器触控",
                    "check": "通关录像",
                    "motion": "独立动作测试",
                }[source],
                "a": older,
                "b": newer,
            }
        )
    return plates


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--baseline", default=ROOT / "tmp/dusk/baseline", type=Path)
    parser.add_argument(
        "--browser",
        default=ROOT / "tmp/dusk/browser2",
        type=Path,
        help="Current exported browser captures from the accepted build",
    )
    parser.add_argument("--captures", default=ROOT / "tmp/oath", type=Path)
    parser.add_argument(
        "--output", default=ROOT / "export/钟楼断讯-夜巡画面对照.html", type=Path
    )
    args = parser.parse_args()
    data = collect(args.baseline, args.browser, args.captures)
    payload = json.dumps(data, ensure_ascii=False, separators=(",", ":")).replace(
        "<", r"\u003c"
    )
    template = Path(__file__).with_suffix(".html").read_text()
    args.output.parent.mkdir(exist_ok=True, parents=True)
    args.output.write_text(template.replace("__PLATES__", payload), encoding="utf8")
    print(f"FIELD_COMPARE_RESULT pairs={len(data)} bytes={args.output.stat().st_size}")


if __name__ == "__main__":
    main()
