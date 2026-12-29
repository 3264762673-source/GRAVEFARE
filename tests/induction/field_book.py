"""Check the offline companion in a disposable desktop and touch Chrome profile."""

from __future__ import annotations

from argparse import ArgumentParser
import json
from pathlib import Path
from urllib.parse import unquote, urlparse

from playwright.sync_api import sync_playwright

ROOT = Path(__file__).resolve().parents[2]
BOOK = ROOT / "export/Last Train Out-随车手册.html"
SIZES = [(1360, 900), (390, 844), (320, 620), (844, 390), (1024, 768)]
DURATIONS = [18, 4, 4, 7]


def run(browser, book, dest, w, h):
    ctx = browser.new_context(
        viewport=dict(width=w, height=h),
        has_touch=w < 900,
        is_mobile=w < 900,
        locale="zh-CN",
        reduced_motion="reduce",
        offline=True,
        service_workers="block",
    )
    page = ctx.new_page()
    page.set_default_timeout(6500)
    errors = []
    page.on("pageerror", lambda error: errors.append(str(error)))
    page.on(
        "request",
        lambda req: errors.append(req.url[:100])
        if req.url.startswith(("http:", "https:"))
        else None,
    )
    checks = []

    def check(valid, msg):
        if not valid:
            raise ValueError(f"{w}x{h} {msg}")
        checks.append(msg)

    def photo(name):
        page.screenshot(path=str(dest / f"{w}_{name}.png"))

    def width():
        return page.evaluate("document.documentElement.scrollWidth<=innerWidth")

    def jump(selector):
        page.locator(selector).evaluate("item => item.scrollIntoView()")

    def hit(selector):
        element = page.locator(selector)
        if w < 900:
            element.tap()
        else:
            element.click()

    def seek(tag, expected):
        page.wait_for_function(
            """([tag, stamp])=>{const m=document.querySelector(tag)
            return !m.paused && m.readyState>=2 && !m.seeking && m.currentTime>=stamp-0.05}""",
            arg=[tag, expected],
        )
        t = page.locator(tag).evaluate("m=>{m.pause(); return m.currentTime}")
        check(abs(t - expected) < 1.2, f"{tag} seek {expected} vs {t}")

    try:
        page.goto(book.as_uri())
        page.wait_for_function("() => video.readyState>=1 && audio.readyState>=1")
        check(width(), "cover width")
        photo("cover")
        hit("#premiere")
        seek("#video", 0)
        box = page.locator("video").bounding_box()
        check(
            box["y"] >= 0 and box["y"] + box["height"] <= h,
            "video and controls visible",
        )
        photo("film")
        check(page.locator("#notice").is_hidden(), "local video")
        for i, count in enumerate(DURATIONS):
            hit(f"#films button:nth-of-type({i + 1})")
            page.wait_for_function("i=>film===i&&video.readyState>=1", arg=i)
            check(width(), f"film {i} width")
            check(page.locator("#chapters button").count() == count, f"film {i} marks")
            line_count = [30, 14, 0, 0][i]
            check(
                page.locator("#lines button").count() == line_count,
                f"film {i} transcript",
            )
            if line_count:
                hit("#lineCount")
                hit("#lines button:last-child")
                seek("#video", page.evaluate("films[film].lines.at(-1).start/1000"))
                hit("#lineCount")
                check(width(), "transcript width")
            expected = page.evaluate("films[film].chapters.at(-1).end/1000")
            check(
                abs(page.locator("video").evaluate("v=>v.duration") - expected) < 0.12,
                f"film {i} duration",
            )
            indexes = range(count) if w == 1360 else (count - 1,)
            for j in indexes:
                t = page.evaluate("i=>films[film].chapters[i].start/1000", j)
                hit(f"#chapters button:nth-of-type({j + 1})")
                seek("#video", t)
        for k in (0, 1):
            hit(f".journey article:nth-of-type({k + 1}) button")
            check(page.evaluate("film") == k, "jump route")
            seek("#video", page.evaluate("films[film].chapters[film?1:5].start/1000"))
        hit("details:nth-of-type(2) summary")
        check(
            page.locator("details:nth-of-type(2) dd").first.is_visible() and width(),
            "keyboard",
        )
        for i in range(4):
            hit(f"#species button:nth-of-type({i + 1})")
            for j in range(3):
                hit(f"#poses button:nth-of-type({j + 1})")
                page.wait_for_function("()=>el('animal').naturalWidth>0")
                check(
                    page.evaluate(
                        "([i,j])=>el('animal').src===actors[i].poses[j]", [i, j]
                    )
                    and width(),
                    f"pose {i}/{j}",
                )
        jump("#cast")
        photo("actor")
        hit("#examine")
        check(page.evaluate("film") == 2, "cast link")
        seek("#video", page.evaluate("films[2].chapters[3].start/1000"))
        for i in range(5):
            hit(f"#places button:nth-of-type({i + 1})")
            page.wait_for_function(
                "()=>[el('sketch'),el('still')].every(o=>o.complete&&o.naturalWidth>0)"
            )
            check(width(), f"art {i}")
            if i == 2:
                jump("#art")
                photo("art")
        hit("#art figure:first-child button")
        check(page.locator("dialog").is_visible(), "dialog open")
        page.keyboard.press("Escape")
        check(page.locator("dialog").is_hidden(), "dialog dismissed")
        check(page.locator("#album button").count() == 11, "album")
        for j in range(11) if h == 900 else (5, 10):
            hit(f"#album button:nth-of-type({j + 1})")
            seek("#audio", page.evaluate("i=>album.chapters[i].start/1000", j))
            check(
                page.locator("#track").inner_text()
                == page.evaluate("i=>album.chapters[i].name", j),
                f"title {j}",
            )
        check(width() and page.locator("#musicNotice").is_hidden(), "local album")
        for a in ("#saveFilm", "#saveAudio", "#web", "#mac"):
            uri = page.locator(a).evaluate("x=>x.href")
            src = Path(unquote(urlparse(uri).path))
            check(src.parent == book.parent and src.is_file(), f"link {a}")
        check(not errors, errors)
        return {"width": w, "height": h, "checks": len(checks)}
    finally:
        ctx.close()


def main():
    parser = ArgumentParser(description=__doc__)
    parser.add_argument("dest", type=Path)
    parser.add_argument("--book", type=Path, default=BOOK)
    args = parser.parse_args()
    args.dest.mkdir(exist_ok=False, parents=True)
    with sync_playwright() as p:
        b = p.chromium.launch(channel="chrome", headless=True)
        rows = []
        for width, height in SIZES:
            row = run(b, args.book.resolve(), args.dest, width, height)
            rows.append(row)
            print(row, flush=True)
        b.close()
    (args.dest / "result.json").write_text(json.dumps(rows, indent=2) + "\n")
    print(
        "FIELD_BOOK_RESULT checks=%s failures=0" % sum(item["checks"] for item in rows)
    )


if __name__ == "__main__":
    main()
