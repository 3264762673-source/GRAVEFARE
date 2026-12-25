"""Read-only offline Chrome checks for the generated screening document."""
from pathlib import Path

from playwright.sync_api import sync_playwright

HERE = Path(__file__).resolve().parent
SHOTS = ["P14", "P15", "B07", "B08", "B09", "F09", "E11"]
END_SHOTS = [f"R{i:02}" for i in range(1, 7)]


def screening(page, document, touch, starts, ending_starts, points, silent, voiced):
    """Operate the real controls and check the media presented by Chrome."""
    errors, requests = [], []
    page.on("pageerror", lambda e: errors.append(str(e)))
    page.on("console", lambda m: errors.append(m.text) if m.type == "error" else None)
    page.on("request", lambda r: requests.append(r.url))
    page.set_default_timeout(12000)
    # Force the user-visible fallback without accessing the system clipboard.
    page.add_init_script("Object.defineProperty(navigator,'clipboard',{value:undefined})")
    page.goto(document.as_uri())
    click = page.tap if touch else page.click

    def at(n, code=None):
        page.wait_for_function("""() => {
            const v=document.querySelector('video');
            return v.readyState >= 2 && !v.seeking && !document.querySelector('#play').disabled;
        }""")
        f, clock, shot, paused, position, tracks = page.evaluate("""() => {
            const v=document.querySelector('video');
            return [Number(document.querySelector('#frame').innerText),
                    document.querySelector('#time').innerText, document.querySelector('#code').textContent,
                    v.paused, v.currentTime, Array.from(v.textTracks, t=>t.mode)];
        }""")
        assert f == n and paused and abs(position * 30 - n - .5) < .005, (f, position, n)
        assert clock == f"00:00:{n // 30:02}:{n % 30:02}", clock
        assert not code or shot == code, (shot, code)
        assert all(mode == "disabled" for mode in tracks), tracks
        return len(tracks)

    def mark(selector, target, shot=None):
        page.evaluate("""async () => {
            await new Promise(resolve=>requestAnimationFrame(()=>requestAnimationFrame(resolve)));
            window.presented=null;
            document.querySelector('video').requestVideoFrameCallback((_, meta) => {
              window.presented = Math.round(meta.mediaTime * 30);
            });
        }""")
        click(selector)
        at(target, shot)
        page.wait_for_function("() => window.presented !== null")
        actual = page.evaluate("window.presented")
        assert actual == target, (selector, actual, target)

    def layout():
        assert page.evaluate("document.documentElement.scrollWidth <= innerWidth")
        assert page.evaluate("""() => {
            const box=document.querySelector('video').getBoundingClientRect();
            const controls=document.querySelector('.controls').getBoundingClientRect();
            const subs=document.querySelector('.captions').getBoundingClientRect();
            const inView = [...document.querySelectorAll('video, .captions, #caption, #unvoiced, .readout, .timeline, .controls, #deck button, #language')]
                .filter(el=>el.offsetWidth).every(el=>{
                    const r=el.getBoundingClientRect();
                    return r.left >= 0 && r.right <= innerWidth && r.top >= 0 && r.bottom <= innerHeight;
                });
            return inView && Math.abs(box.width/box.height-16/9) < .001
                && box.bottom <= subs.top && (subs.bottom <= controls.top || subs.right <= controls.left);
        }"""), page.viewport_size
        clipped = page.evaluate("""() => [...document.querySelectorAll('button, a, select, input')]
            .filter(x => x.offsetWidth && (x.offsetWidth < 44 || x.offsetHeight < 44 ||
                x.scrollWidth > x.clientWidth + 1 || x.getBoundingClientRect().right > innerWidth))
            .map(x => [x.id,x.offsetWidth,x.offsetHeight])""")
        assert not clipped, (page.viewport_size, clipped)

    def rotate():
        sizes = [(568, 320), (667, 375), (844, 390), (1024, 540), (320, 568)]
        for film, shot in [("main", "P14"), ("ending", "R01")]:
            if film == "ending":
                click("#ending")
            at(0, shot)
            for blind in (True, False):
                if page.is_hidden("aside") != blind:
                    click("#blind")
                assert page.is_hidden("aside") == blind
                for w, h in sizes:
                    page.set_viewport_size({"width": w, "height": h})
                    for language in ("zh", "en"):
                        page.select_option("#language", language)
                        assert page.inner_text("#caption").count("\n") == 1
                        assert page.is_visible("#unvoiced") == (film == "ending")
                        layout()
                    if not blind and w == 568 and page.is_visible("#fullscreen"):
                        width = page.locator("video").bounding_box()["width"]
                        click("#fullscreen")
                        page.wait_for_function("() => !!document.fullscreenElement")
                        layout()
                        assert page.locator("video").bounding_box()["width"] >= width
                        click("#fullscreen")
                        page.wait_for_function("() => !document.fullscreenElement")
                    click("#next")
                    at(1, shot)
                    page.keyboard.press("ArrowLeft")
                    at(0, shot)
                    page.keyboard.press("ArrowRight")
                    at(1, shot)
                    click("#prev")
                    at(0, shot)
            click("#blind")
        page.set_viewport_size({"width": 844, "height": 390})
        click("#main")
        at(0, "P14")
        click("#slow")
        click("#play")
        page.wait_for_function("() => Number(document.querySelector('#frame').innerText) > 1")
        click("#play")
        at(int(page.inner_text("#frame")))
        click("#normal")
        click("#blind")
        mark('button[data-frame="191"]', 191, "P15")
        assert page.evaluate("document.querySelector('.controls').getBoundingClientRect().bottom <= innerHeight")
        page.set_viewport_size({"width": 390, "height": 844})
        at(191, "P15")
        click("#blind")
        click("#main")
        at(0, "P14")
        print("PASS both films, blind and review, EN/ZH, tap and arrows", sizes, flush=True)

    native = [at(0, "P14")]
    assert page.is_hidden("aside") and page.is_hidden("footer")
    assert "P14" not in page.inner_text("body")
    assert not any("LastSeat" in url for url in requests)
    assert "含剧透" in page.inner_text("#ending")
    assert page.input_value("#language") == "en"
    first = page.inner_text("#caption")
    assert first.strip() and "Jack" not in first
    layout()
    click("#blind")
    assert page.is_visible("aside") and "含剧透" in page.inner_text("footer a")
    assert (document.parent / page.get_attribute("footer a", "href")).is_file()
    layout()
    if not touch:
        for w, h in [(1920, 1080), (1024, 768), (1280, 720), (1366, 768)]:
            page.set_viewport_size({"width": w, "height": h})
            layout()
        if page.is_visible("#fullscreen"):
            click("#fullscreen")
            page.wait_for_function("() => !!document.fullscreenElement")
            assert page.evaluate("document.querySelector('.controls').getBoundingClientRect().bottom <= innerHeight")
            click("#fullscreen")
            page.wait_for_function("() => !document.fullscreenElement")
    page.select_option("#language", "zh")
    assert first != page.inner_text("#caption") and page.inner_text("#caption").strip()
    page.select_option("#language", "off")
    assert not page.inner_text("#caption")
    page.select_option("#language", "en")
    click("#mute")
    click("#slow")
    assert page.evaluate("document.querySelector('video').muted && document.querySelector('video').playbackRate===.25")
    click("#play")
    page.wait_for_function("() => Number(document.querySelector('#frame').innerText) > 1")
    click("#play")
    at(int(page.inner_text("#frame")))
    page.focus("#scrub")
    page.keyboard.press("Home")
    at(0)
    click("#normal")
    assert page.evaluate("document.querySelector('video').playbackRate===1")
    mark("#next", 1)
    mark("#prev", 0)
    if not touch:
        page.keyboard.press("ArrowRight")
        at(1)
        page.keyboard.press("ArrowLeft")
        at(0)
        page.focus("#slow")
        page.keyboard.press("ArrowRight")
        at(0)
        page.keyboard.press("Space")
        assert page.evaluate("document.querySelector('video').playbackRate===.25 && document.querySelector('video').paused")
        click("#normal")
        page.keyboard.press("Space")
        page.wait_for_function("() => Number(document.querySelector('#frame').innerText)>1")
        page.keyboard.press("Space")
    else:
        click("#play")
        page.wait_for_function("() => Number(document.querySelector('#frame').innerText)>1")
        click("#play")
    at(int(page.inner_text("#frame")))
    click("#scrub", position={"x": 90, "y": 20})
    scrubbed = int(page.input_value("#scrub"))
    assert 0 < scrubbed < starts[-1] - 1
    at(scrubbed)

    def walk(edges, names):
        assert page.locator(".shot").count() == len(names)
        for i, name in enumerate(names):
            mark(f".shot:nth-child({i+1})", edges[i], name)
            if i:
                mark("#prev", edges[i] - 1, names[i-1])
                mark("#next", edges[i], name)
        page.focus("#scrub")
        page.keyboard.press("End")
        at(edges[-1] - 1, names[-1])
        assert page.is_disabled("#next")

    walk(starts, SHOTS)
    for n in points:
        mark(f'button[data-frame="{n}"]', n, "P15" if n < points[2] else "E11")
    click("#copy")
    assert f"帧 {points[-1]}" in page.input_value("#manual")
    click("#play")
    click("#ending")
    native.append(at(0, "R01"))
    assert page.is_hidden("#manual") and page.input_value("#manual") == ""
    assert page.is_visible("#unvoiced") and page.inner_text("#caption") != first
    page.select_option("#language", "off")
    assert not page.inner_text("#caption") and page.is_hidden("#unvoiced")
    page.select_option("#language", "en")
    assert page.is_visible("#unvoiced")
    assert page.locator(".pair").count() == 0
    for frame, visible in [(silent, True), (voiced, False)]:
        page.focus("#scrub")
        page.keyboard.press("Home")
        page.locator("#scrub").fill(str(frame))
        at(frame)
        assert page.is_visible("#unvoiced") == visible
    walk(ending_starts, END_SHOTS)
    # Exercise late track arrival as well as any real embedded tracks.
    page.evaluate("document.querySelector('video').addTextTrack('subtitles','test').mode='showing'")
    page.wait_for_function("() => Array.from(document.querySelector('video').textTracks).every(t=>t.mode==='disabled')")
    for _ in range(3):
        click("#main")
        at(0, "P14")
        assert page.inner_text("#caption") == first and page.is_hidden("#unvoiced")
        assert page.locator("video").count() == 1 and page.locator(".pair").count() == 2
        click("#ending")
        at(0, "R01")
    click("#main")
    at(0, "P14")
    click("#blind")
    assert page.is_hidden("aside") and "把重量留给座椅" not in page.inner_text("body")
    if touch:
        rotate()
    assert all(u.startswith("file:") for u in requests), requests
    assert not errors, errors
    print("PASS", "touch" if touch else "desktop", "native tracks", native,
          "local URLs", len(set(requests)), "contact frames", points, flush=True)


def verify(document, starts, ending_starts, points, silent, voiced):
    with sync_playwright() as pw:
        browser = pw.chromium.launch(channel="chrome", headless=True)
        try:
            print("Chrome", browser.version, flush=True)
            for touch in (False, True):
                width, height = (390, 844) if touch else (1366, 768)
                page = browser.new_page(viewport={"width": width, "height": height},
                                        offline=True, is_mobile=touch, has_touch=touch)
                try:
                    screening(page, document, touch, starts, ending_starts, points, silent, voiced)
                finally:
                    page.close()
        finally:
            browser.close()


if __name__ == "__main__":
    verify(HERE.parent / "Review.html", [0, 114, 261, 375, 540, 669, 792, 849],
           [0, 51, 102, 210, 339, 432, 501], [191, 222, 794, 825], 105, 215)
