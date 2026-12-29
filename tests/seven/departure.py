"""Open the offline board, play the radio and films, then check the original JPEGs."""

import argparse
import base64
from io import BytesIO
import json
from pathlib import Path
import re
import wave
from zipfile import ZipFile

from playwright.sync_api import Page, sync_playwright

ROOT = Path(__file__).resolve().parents[2]
STILLS = ("Seven", "South-Bank", "Belfry", "Foundry", "Valve", "Seat")
SIZES = [
    (320, 568), (390, 844), (540, 320), (568, 320), (640, 360), (667, 375),
    (750, 480), (751, 480), (844, 390), (768, 1024), (1100, 800), (1101, 800),
    (1280, 943), (1920, 1080),
]


def check(value, description):
    if not value:
        raise AssertionError(description)


def until(page: Page, condition: str):
    # Keep the offline page's policy intact. It disallows eval inside a polling function.
    for _ in range(180):
        if page.evaluate(condition):
            return
        page.wait_for_timeout(40)
    raise AssertionError(condition)


def assets(board: Path):
    match = re.search(r'data:audio/wav;base64,([^"]+)', board.read_text(encoding="utf-8"))
    check(match, "embedded transmission")
    with wave.open(BytesIO(base64.b64decode(match[1], validate=True))) as clip:
        check(clip.getnchannels() == 1 and clip.getsampwidth() == 2, "mono PCM")
        check(clip.getnframes() == 317440 and clip.getframerate() == 32000, "radio edit length")
    for name, files in {
        "Last Train Out-macOS-arm64.zip": ("Chinese Subtitles.command", "Contents/Resources/game.pck"),
        "Last Train Out-Web.zip": ("client/index.wasm", "client/index.html", "web_launcher.py", "Play Web.command"),
    }.items():
        with ZipFile(board.parent / name) as archive:
            check(archive.testzip() is None, name)
            for suffix in files:
                check(any(item.endswith(suffix) for item in archive.namelist()), suffix)


def radio(page: Page):
    until(page, "radio.readyState >= 1 && words.textContent.includes('末班车')")
    check(page.evaluate("radio.paused && radio.currentTime === 0"), "no autoplay")
    play = page.locator("#listen")
    play.tap()
    until(page, "!radio.paused && speaker.textContent === '车窗'")
    until(page, "speaker.textContent === '许岚'")
    play.tap()
    until(page, "radio.paused && words.textContent.includes('四十七')")
    page.locator("#english").tap()
    until(page, "radio.paused && radio.currentTime >= 1.8 && speaker.textContent === 'Xu Lan'")
    play.tap()
    until(page, "speaker.textContent === 'Seven'")
    page.locator("#chinese").tap()
    until(page, "!radio.paused && speaker.textContent === '七号' && words.textContent.includes('满座了')")
    until(page, "speaker.textContent === '驾驶室'")
    until(page, "radio.ended && listen.getAttribute('aria-pressed') === 'false'")
    play.tap()
    until(page, "!radio.paused && radio.currentTime < 1.8")
    play.tap()
    until(page, "radio.paused")


def service(page: Page, lang: str, data: dict, timecode: str):
    check(page.locator("html").get_attribute("lang").startswith(lang), "service language")
    check(page.locator("#language").input_value() == lang, "service captions")
    check(page.locator("#length").text_content() == timecode, "service time on player")
    embedded = json.loads(page.locator("#service").text_content())
    for key in ("frames", "fps", "events", "chapters"):
        check(data[key] == embedded[key], f"service metadata {key}")
    until(page, "film.readyState >= 1")
    check(page.evaluate("film.paused && film.currentTime === 0"), "no service autoplay")
    check(page.evaluate("film.poster.endsWith('/Platform.jpg')"), "service poster")
    check(page.eval_on_selector("#save", "el=>el.href===film.src && el.download==='Night-Service.mp4'"),
          "service download")
    duration = page.evaluate("film.duration")
    check(abs(duration - data["frames"] / data["fps"]) < max(0.15, 2 / data["fps"]), "service duration")
    page.locator("#launch").tap()
    until(page, "!film.paused && film.currentTime > 0 && film.videoWidth > 0")
    page.locator("#play").tap()
    until(page, "film.paused")


def gallery(page: Page, board: Path, lang: str):
    links = page.locator(".print")
    check(links.count() == len(STILLS), "six stills")
    check(links.last.locator(".sealed").count() == 1 and links.last.locator("img").count() == 0,
          "ending hidden until requested")
    check(page.locator("#forward").get_attribute("aria-label") == ("下一张" if lang == "zh" else "Next image"),
          "translated picture controls")

    def image(index: int):
        path = "Gravefare-Service/" + STILLS[index] + ".jpg"
        until(page, f"viewer.open && !photograph.hidden && photograph.src.endsWith('/{path}')"
                    " && photograph.complete && photograph.naturalWidth===1280 && photograph.naturalHeight===720")
        link = links.nth(index)
        check(link.get_attribute("href") == path, path)
        caption = link.get_attribute("data-cn" if lang == "zh" else "data-caption")
        check(caption and page.locator("#photoCaption").text_content() == caption, "caption " + path)
        check(page.locator("#photoTitle").text_content() == link.locator(".number span").text_content(),
              "title " + path)
        check(page.evaluate("savePhoto.href.startsWith('data:image/jpeg;base64,')"
                            " && !savePhoto.hasAttribute('aria-disabled')"), path)
        check(page.locator("#savePhoto").get_attribute("download") == STILLS[index] + ".jpg", "save " + path)

    def closed(index: int):
        until(page, f"!viewer.open && document.activeElement===document.querySelectorAll('.print')[{index}]"
                    " && !photograph.hasAttribute('src') && !document.documentElement.classList.contains('browsing')")

    # Enter through the keyboard, cycle backwards and prove that a stray arrow
    # cannot expose the ending or offer a misleading download of the prior frame.
    links.first.focus()
    page.keyboard.press("Enter")
    image(0)
    check(page.evaluate("document.activeElement===closePhoto"), "focus on Close")
    page.keyboard.press("ArrowLeft")
    until(page, "!reveal.hidden && photograph.hidden && !photograph.hasAttribute('src')"
                " && !savePhoto.hasAttribute('href')")
    page.keyboard.press("ArrowRight")
    image(0)
    page.keyboard.press("ArrowRight")
    image(1)
    for width, height in SIZES:
        page.set_viewport_size({"width": width, "height": height})
        fits = page.evaluate("""() => {
            const fits = (el, min) => {
                const rect = el.getBoundingClientRect()
                return rect.width >= min && rect.height >= min && rect.top >= 0 &&
                    rect.left >= 0 && rect.bottom <= innerHeight+1 && rect.right <= innerWidth+1
            }
            return viewer.scrollWidth <= viewer.clientWidth+1 && viewer.scrollHeight <= viewer.clientHeight+1 &&
                [backward,forward,closePhoto,savePhoto].every(el=>fits(el,44)) &&
                fits(photograph,150) && fits(photoTitle,1) && fits(photoCaption,1)
        }""")
        check(fits, ("photo layout", lang, width, height))
    page.keyboard.press("Escape")
    closed(0)

    # Use actual touches on both the poster and its controls. Read each
    # downloaded file from Chrome's disposable download directory.
    for index, stem in enumerate(STILLS):
        width, height = (390, 844) if index % 2 == 0 else (844, 390)
        page.set_viewport_size({"width": width, "height": height})
        links.nth(index).tap()
        image(index)
        if lang == "en":
            with page.expect_download() as saved:
                page.locator("#savePhoto").tap()
            original = board.parent / "Gravefare-Service" / (stem + ".jpg")
            check(saved.value.suggested_filename == original.name, "filename " + stem)
            check(saved.value.path().read_bytes() == original.read_bytes(), "download " + stem)
        if index == 4:
            page.locator("#forward").tap()
            check(page.locator("#reveal").is_visible(), "spoiler guard after Next")
            page.locator("#reveal").tap()
            image(5)
            page.locator("#backward").tap()
            image(4)
        page.locator("#closePhoto").tap()
        closed(index)


def layouts(page: Page, lang: str):
    page.locator("#chinese" if lang == "zh" else "#english").tap()
    until(page, f"document.documentElement.lang.startsWith('{lang}')")
    expected = (
        ["钟楼", "铸造厂", "邮运站场", "档案馆", "破晓"] if lang == "zh"
        else ["Belfry", "Foundry", "Mail Yard", "The Registry", "First Light"]
    )
    check(page.locator(".route strong").all_text_contents() == expected, "station sequence")
    check(page.locator(".route b").all_text_contents() == [f"{i:02d}" for i in range(1, 6)], "stop IDs")
    note = page.locator(".preview").text_content()
    expected_note = ("继续离线演示", "不会扣费") if lang == "zh" else ("Continue preview", "no charges")
    check(all(t in note for t in expected_note), "offline disclosure")
    check(("前两章" if lang == "zh" else "Chapters 1–2") in page.locator(".journey p").text_content(),
          "earlier film labelled separately from the game")
    for width, height in SIZES:
        page.set_viewport_size({"width": width, "height": height})
        page.evaluate("scrollTo(0,0)")
        tests = page.evaluate("""() => {
            const box = sel => document.querySelector(sel).getBoundingClientRect()
            const buttons = [...document.querySelectorAll("main a, main button, main summary")]
            return {
                page: document.documentElement.scrollWidth <= innerWidth,
                touch: buttons.every(el => {
                    const b = el.getBoundingClientRect()
                    return b.height >= 44 && b.width >= 44 && b.left >= 0 && b.right <= innerWidth
                }),
                media: [...document.querySelectorAll("main img")].every(i => i.complete && i.naturalWidth > 0),
                covers: [...document.querySelectorAll('.grid a')].filter(a =>
                    a.getBoundingClientRect().top === box('.grid a').top
                ).length === (innerWidth <= 750 ? 1 : innerWidth <= 1100 ? 2 : 4),
                strip: [...document.querySelectorAll('.print')].filter(a =>
                    a.getBoundingClientRect().top === box('.print').top
                ).length === (innerWidth <= 500 ? 2 : innerWidth <= 980 ? 3 : 6),
                caption: box('.cue').right <= box('.trailer').left ||
                         box('.cue').bottom <= box('.trailer').top + 1,
                actions: box('.actions a').right < box('.actions a+a').left,
                rail: box('.route').top >= box('.actions').bottom &&
                      box('.route').bottom <= box('.preview').top &&
                      box('.preview').bottom <= box('details').top &&
                      [...document.querySelectorAll('.route li, .route strong, .route span')].every(
                          item => item.scrollWidth <= item.clientWidth + 1),
                service: (innerHeight < 800 || box('.service').top < innerHeight) &&
                         box('.service').top >= box('.hero').bottom - 1 &&
                         box('.service').bottom <= box('.board').top + 1 &&
                         box('.still').right < box('.journey').left &&
                         (box('.journey').bottom <= box('.watch').top + 1 ||
                          box('.journey').right < box('.watch').left) &&
                         box('.watch').right <= box('.service').right + 1,
                copy: [...document.querySelectorAll('h1,h2,h3,p,.type,.cue,.stub,.service,.journey,.watch,.number')]
                       .every(el => el.scrollWidth <= el.clientWidth + 1)
            }
        }""")
        for part, valid in tests.items():
            check(valid, (lang, width, height, part))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--export", type=Path, default=ROOT / "export")
    parser.add_argument("--channel", default="chrome")
    args = parser.parse_args()
    board = args.export.resolve() / "Last Train Out.html"
    assets(board)
    data = json.loads((board.parent / "Gravefare-Service/service.json").read_text(encoding="utf-8"))
    duration = int(data["frames"] / data["fps"] + 0.5)
    timecode = f"{duration // 60:02}:{duration % 60:02}"
    errors = []
    with sync_playwright() as pw:
        browser = pw.chromium.launch(channel=args.channel)
        page = browser.new_page(viewport={"width": 390, "height": 844}, offline=True, has_touch=True)
        page.set_default_timeout(7000)
        page.on("pageerror", lambda e: errors.append(str(e)))
        page.on("request", lambda r: errors.append(r.url) if r.url.startswith(("http:", "https:")) else None)
        page.goto(board.as_uri() + "#zh")
        for item in page.locator("a[href]").all():
            target = item.get_attribute("href").split("#", 1)[0]
            if target:
                check((board.parent / target).is_file(), target)
        downloads = page.locator(".actions a[download]").evaluate_all(
            "els => els.map(el => el.getAttribute('href'))"
        )
        check(downloads == ["Last Train Out-macOS-arm64.zip", "Last Train Out-Web.zip"], "build links")
        radio(page)
        page.locator("summary").tap()
        until(page, "document.querySelector('details').open")
        page.evaluate("radio.currentTime = 6.25")
        for lang in ("zh", "en"):
            layouts(page, lang)
            gallery(page, board, lang)
        page.set_viewport_size({"width": 1920, "height": 1080})
        visits = 0
        for lang in ("zh", "en"):
            page.goto(board.as_uri() + "#" + lang)
            until(page, f"document.documentElement.lang.startsWith('{lang}')")
            ticket = page.locator(".service")
            check(ticket.locator("time").text_content() == timecode, "service time on board")
            check(ticket.locator("time").get_attribute("datetime") == f"PT{duration}S", "service duration")
            check(ticket.locator("img").get_attribute("src") == "Gravefare-Service/Platform.jpg", "poster")
            expected = "夜班列车" if lang == "zh" else "Night Service"
            check(ticket.locator("h2").text_content() == expected, "service title")
            for link, screening in (
                (".service", "Service"),
                (".trailer", "Tickets"),
                (".grid a:nth-child(1)", "Tickets"),
                (".grid a:nth-child(2)", "Window"),
                (".grid a:nth-child(3)", "Turnstile"),
                (".grid a:nth-child(4)", "Film"),
            ):
                if screening == "Service":
                    width, height = (390, 844) if lang == "zh" else (844, 390)
                    page.set_viewport_size({"width": width, "height": height})
                    link += " .still" if lang == "zh" else " .watch"
                page.locator(link).tap()
                page.wait_for_url("**/index.html*")
                check(f"/Gravefare-{screening}/index.html" in page.url, page.url)
                check(page.locator("video").count() == 1, page.url)
                if "Gravefare-Turnstile" in page.url:
                    check(page.locator("html").get_attribute("lang").startswith(lang), "replay language")
                    until(page, "film.readyState >= 2 && !film.seeking")
                    page.locator('[data-f="136"]').tap()
                    for track in ("Belfry", "Foundry", "Foundry-Reduced"):
                        page.locator(f'[data-file="{track}"]').tap()
                        until(page, f"film.currentSrc.endsWith('/{track}.mp4') && film.readyState >= 2 "
                                    "&& !film.seeking && film.paused && Math.floor(film.currentTime*30) === 136")
                elif screening == "Service":
                    service(page, lang, data, timecode)
                elif "Gravefare-Film" not in page.url:
                    check(page.locator("select").first.input_value() == lang, "subtitle choice")
                visits += 1
                page.go_back()
                until(page, "radio.paused && !!document.querySelector('[aria-current]')")
                if screening == "Service":
                    page.set_viewport_size({"width": 1920, "height": 1080})
        browser.close()
    check(not errors, errors)
    print(f"DEPARTURE_GALLERY_RESULT layouts={2 * len(SIZES)} stills={len(STILLS)} downloads=6 failures=0")
    print(f"DEPARTURE_RESULT layouts={2 * len(SIZES)} film_links={visits} archives=2 failures=0")


if __name__ == "__main__":
    main()
