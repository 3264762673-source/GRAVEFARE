"""Check the self-contained Night Service screening in offline Chrome."""

import json
import re
import sys
from pathlib import Path
from time import monotonic

from playwright.sync_api import sync_playwright

SIZES = [(320, 568), (390, 844), (540, 320), (640, 360), (844, 390), (1280, 800)]


def check(condition, note):
    if not condition:
        raise AssertionError(note)


def metadata(folder):
    page = (folder / "index.html").read_text(encoding="utf-8")
    block = re.search(r'<script id="service" type="application/json">(.*?)</script>', page, re.S)
    check(block and "@@SERVICE@@" not in page, "missing index data")
    data = json.loads(block[1])
    total = data["frames"]
    check(total > 0 and data["fps"] > 0 and data["chapters"][0]["frame"] == 0, "timeline")
    for name in ("chapters", "events"):
        rows = data[name]
        check(rows and all(a["frame"] < b["frame"] for a, b in zip(rows, rows[1:])), name)
        for row in rows:
            check(0 <= row["frame"] < total and row["en"] and row["zh"], row)
            if name == "events":
                check(row["speaker"] and row["speaker_zh"] and row["frame"] < row["end"] <= total, row)
            else:
                check(row["type"] in {"story", "action", "report"}, row)
    for name in ("Night-Service.mp4", "Platform.jpg"):
        check((folder / name).stat().st_size > 0, name)
    return data


def until(page, condition, note):
    # Avoid injecting a polling function into the local player's restricted page.
    deadline = monotonic() + 8
    while monotonic() < deadline:
        if page.evaluate(condition):
            return
        page.wait_for_timeout(35)
    raise AssertionError((note, page.evaluate(
        "[film.currentTime,film.duration,film.paused,film.seeking,film.readyState,film.error?.message]"
    )))


def layouts(page, lang):
    for w, h in SIZES:
        page.set_viewport_size({"width": w, "height": h})
        page.evaluate("window.scrollTo(0,0)")
        page.wait_for_timeout(45)
        checks = page.evaluate("""() => {
            const see = node => node.getBoundingClientRect()
            const controls = [...document.querySelectorAll('button,a,input,select')]
                .filter(el=>see(el).width>0)
            const deck = see(document.querySelector('#deck'))
            const warning = see(document.querySelector('.warning'))
            return {
                fits: document.documentElement.scrollWidth <= innerWidth && deck.bottom <= innerHeight+1,
                targets: controls.every(el=>see(el).width>=44 && see(el).height>=44 &&
                    see(el).left>=0 && see(el).right<=innerWidth+1),
                notice: warning.top>=0 && warning.bottom<=innerHeight && warning.height>0,
                copy: [...document.querySelectorAll('.chapter,.options,.radio,.tools,h1')]
                    .every(el=>el.scrollWidth<=el.clientWidth+1 && el.scrollHeight<=el.clientHeight+1)
            }
        }""")
        for part, valid in checks.items():
            check(valid, (lang, w, h, part))


def screening(page, data):
    fps, chapters, events = data["fps"], data["chapters"], data["events"]
    until(page, "film.readyState>=1", "video metadata")
    duration = page.evaluate("film.duration")
    check(abs(duration - data["frames"] / fps) < max(2.0 / fps, .15), ("duration", duration))
    check(page.evaluate("film.paused && film.currentTime===0 && document.documentElement.lang==='en'"),
          "English default, no autoplay")
    check(page.eval_on_selector("#save", "el=>el.href===film.src && el.download==='Night-Service.mp4'"),
          "direct MP4 download")
    check(page.evaluate("film.poster.endsWith('/Platform.jpg')"), "poster")
    check(page.locator("#language").input_value() == "en", "English captions")
    layouts(page, "en")
    page.locator("#chinese").tap()
    until(page, "location.hash==='#zh' && document.documentElement.lang.startsWith('zh')", "language")
    page.reload()
    until(page, "film.readyState>=1 && document.documentElement.lang.startsWith('zh')", "direct hash")
    check(page.locator("#language").input_value() == "zh", "Chinese captions")
    layouts(page, "zh")
    page.locator("#english").tap()
    until(page, "document.documentElement.lang==='en'", "English menu")

    def tap(control):
        page.locator("#" + control).tap()

    page.set_viewport_size({"width": 844, "height": 390})
    tap("launch")
    until(page, "!film.paused && film.currentTime>0.08 && film.videoWidth>0", "play")
    tap("play")
    until(page, "film.paused", "pause")
    position = page.evaluate("film.currentTime")
    tap("film")
    until(page, f"!film.paused && film.currentTime>{position}+.08", "movie resume")
    tap("film")
    until(page, "film.paused", "movie pause")
    tap("mute")
    check(page.evaluate("film.muted"), "mute")
    tap("mute")
    check(not page.evaluate("film.muted"), "unmute")
    page.select_option("#speed", "1.5")
    check(page.evaluate("film.playbackRate===1.5"), "speed")
    page.select_option("#speed", "1")
    slider = page.locator("#seek")
    slider.tap(position={"x": slider.bounding_box()["width"] * .36, "y": 22})
    until(page, "!film.seeking && Math.abs(film.currentTime / film.duration - .36)<.04", "slider touch")
    tap("full")
    until(page, "document.querySelector('#full').getAttribute('aria-pressed')==='true'", "full screen")
    tap("full")
    until(page, "document.querySelector('#full').getAttribute('aria-pressed')==='false'", "exit full screen")

    def landed(t):
        until(page, f"!film.seeking && film.paused && Math.abs(film.currentTime*{fps}-{t})<.2", ("frame", t))

    page.set_viewport_size({"width": 1280, "height": 800})
    for kind in sorted({c["type"] for c in chapters} | {"all"}):
        page.locator(f'[data-filter="{kind}"]').tap()
        wanted = [c["frame"] for c in chapters if kind == "all" or c["type"] == kind]
        shown = page.locator(".chapter:visible").evaluate_all("els=>els.map(el=>Number(el.dataset.frame))")
        check(wanted == shown, ("filter", kind, shown))
    page.locator('[data-filter="all"]').tap()
    for i, row in enumerate(chapters):
        button = page.locator(".chapter").nth(i)
        check(button.locator(".title").text_content() == row["en"], "chapter text")
        button.tap()
        landed(row["frame"])
        check(button.get_attribute("aria-current") == "true", ("chapter", i))

    # Drive each spoken jump and its wrap with real touches, checking live video time.
    page.set_viewport_size({"width": 390, "height": 844})
    page.evaluate("film.currentTime = 0")
    landed(0)
    indices = list(range(len(events)))
    if events[0]["frame"] == 0:
        indices = indices[1:] + [0]
    else:
        indices += [0]
    for i in indices:
        row = events[i]
        tap("next")
        landed(row["frame"])
        check(page.locator("#text").is_visible() and page.locator("#text").text_content() == row["en"], ("English", i))
        check(page.locator("#who").text_content() == row["speaker"], ("English speaker", i))
        if i in {0, len(events)//2, len(events)-1}:
            page.select_option("#language", "zh")
            check(page.locator("#text").is_visible() and page.locator("#text").text_content() == row["zh"], ("Chinese", i))
            check(page.locator("#who").text_content() == row["speaker_zh"], ("Chinese speaker", i))
            page.select_option("#language", "off")
            check(page.locator("#text").text_content() == "", "captions off")
            page.select_option("#language", "en")
            landed(row["frame"])
    for i, row in enumerate(events):
        if row["end"] < (events[i+1]["frame"] if i+1 < len(events) else data["frames"]):
            page.evaluate("t=>film.currentTime=t", row["end"]/fps)
            landed(row["end"])
            check(page.locator("#text").text_content() == "", "exclusive end")
            break
    check(page.evaluate("[...film.textTracks].every(t=>t.mode==='disabled')"), "native caption overlap")
    page.evaluate("film.currentTime=film.duration-.3")
    until(page, "!film.seeking && film.duration-film.currentTime<.4", "last second")
    tap("play")
    until(page, "film.ended && !document.querySelector('#launch').hidden", "end card")
    tap("launch")
    until(page, "!film.paused && film.currentTime>.05 && film.currentTime<2", "replay")
    tap("play")
    check(page.evaluate("film.paused"), "stop")


def main(folder):
    folder = folder.resolve()
    data = metadata(folder)
    issues = []
    with sync_playwright() as pw:
        browser = pw.chromium.launch(channel="chrome", args=["--disable-background-networking"])
        page = browser.new_page(offline=True, has_touch=True, viewport={"width": 390, "height": 844})
        page.set_default_timeout(8000)
        page.on("pageerror", lambda e: issues.append(e.message))
        page.on("request", lambda r: issues.append(r.url) if r.url.startswith(("https:", "http:")) else None)
        page.goto((folder / "index.html").as_uri())
        screening(page, data)
        browser.close()
    check(not issues, issues)
    print(f"SERVICE_PLAYER_RESULT layouts={len(SIZES)*2} chapters={len(data['chapters'])} "
          f"events={len(data['events'])} failures=0")


if __name__ == "__main__":
    main(Path(sys.argv[1]))
