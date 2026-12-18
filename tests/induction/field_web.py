"""Test the exported field lesson using visible pixels and mobile touches in Chrome."""

from __future__ import annotations

import argparse
from functools import partial
from http.server import ThreadingHTTPServer
from importlib import import_module
from io import BytesIO
import json
import math
from pathlib import Path
import re
import sys
import threading
import time
from typing import Callable

from PIL import Image, ImageChops, ImageFilter
from playwright.sync_api import Page, sync_playwright

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools"))
web = import_module("verify_web_export")

# Physical pixels in the 844 x 390 landscape fixture. Keep button centres,
# label crops and readouts separate so a change to one cannot pass another.
SIZE = (844, 390)
SWAP = (620, 197)
AIM = (719, 125)
FIRE = (765, 254)
LABEL = (605, 203, 635, 218)
MAGAZINE = (764, 328, 790, 350)
RESERVE = (804, 328, 836, 350)
LOAD_BAR = (671, 332, 729, 348)
RELOAD = (667, 153, 729, 220)
LENS = (692, 95, 748, 151)
Rect = tuple[int, int, int, int]


def ink(frame: Image.Image, box: Rect, threshold: int = 130) -> int:
    return sum(frame.crop(box).convert("L").histogram()[threshold:])


def cyan(frame: Image.Image, box: Rect) -> int:
    """Bright moving inlays, excluding white labels and dark backgrounds."""
    return sum(
        b > 165 and g > 135 and min(b, g) - r > 38
        for r, g, b in frame.crop(box).get_flattened_data()
    )


def changed(before: Image.Image, after: Image.Image, box: Rect) -> int:
    difference = ImageChops.difference(
        before.crop(box).convert("L"), after.crop(box).convert("L")
    )
    return sum(difference.histogram()[50:])


def same_magazine(frame: Image.Image, reference: Image.Image) -> bool:
    # The right-aligned reserve changes the subpixel origin of the preceding
    # digits. Compare their shapes even when the edge coverage shifts.
    def digits(image: Image.Image) -> Image.Image:
        return image.crop(MAGAZINE).convert("L").filter(ImageFilter.GaussianBlur(0.9))

    delta = ImageChops.difference(digits(frame), digits(reference))
    return sum(delta.histogram()[50:]) <= 5


def copper(frame: Image.Image) -> int:
    # Sample the raised prop away from the cuff. The package can contain the
    # mesh while losing both hand sockets during scene serialization.
    return sum(
        r > 157 and 50 < g < 226 and r - b > 72 and r > g + 22
        for r, g, b in frame.crop((451, 198, 579, 264)).get_flattened_data()
    )


def whiteout(frame: Image.Image) -> int:
    return sum(
        min(pixel) > 198
        for pixel in frame.crop((182, 70, 649, 294)).get_flattened_data()
    )


def ring(frame: Image.Image, centre: tuple[int, int], radius: int, bronze: bool) -> int:
    # Estimate arc coverage in 128 directions. Allow for antialiasing.
    pixels = frame.load()
    hits = 0
    for i in range(128):
        a = i * math.tau / 128
        for offset in range(-2, 3):
            x = int(centre[0] + (radius + offset) * math.cos(a))
            y = int(centre[1] + (radius + offset) * math.sin(a))
            r, g, b = pixels[x, y]
            if (
                (r > 45 and r > g + 10 and g > b + 6 and r > b + 24)
                if bronze
                else min(r, g, b) > 135
            ):
                hits += 1
                break
    return hits


def menu(frame: Image.Image) -> bool:
    return ink(frame, (34, 45, 250, 94), 85) > 380 and all(
        ink(frame, (48, y - 11, 214, y + 11)) > 65 for y in (142, 183, 223, 263, 304)
    )


def intro(frame: Image.Image) -> bool:
    return (
        ink(frame, (0, 0, 844, 18), 20) < 12
        and ink(frame, (0, 372, 844, 390), 20) < 12
        and ink(frame, (728, 46, 813, 62)) > 30
        and ink(frame, (48, 230, 132, 276)) > 270
    )


def playing(frame: Image.Image) -> bool:
    return (
        ring(frame, SWAP, 30, False) >= 87
        and ring(frame, FIRE, 40, True) >= 85
        and ink(frame, LABEL, 95) > 42
        and ink(frame, RESERVE) > 17
    )


def scoped(frame: Image.Image) -> bool:
    # The split copper ring moves inwards as zoom settles. Check the
    # inner inlay, not a scene-colour change or the pressed button alone.
    arc = ring(frame, (422, 195), 141, True)
    return arc >= 65 and arc - ring(frame, (422, 195), 132, True) >= 23


def paused(frame: Image.Image) -> bool:
    button = frame.crop((321, 121, 534, 152))
    red, green, blue = button.split()
    return (
        sum(red.histogram()[:120]) > 5200
        and sum(green.histogram()[160:]) > 5200
        and sum(blue.histogram()[185:]) > 5200
        and ink(frame, (366, 278, 479, 306)) > 50
        and not playing(frame)
    )


def exercise(
    page: Page, out: Path, seconds: int, errors: list[str], extended: bool
) -> int:
    report = {}
    start = time.monotonic()

    def wait(
        name: str,
        detect: Callable[[Image.Image], bool],
        timeout: int = seconds,
        size: tuple[int, int] = SIZE,
    ) -> Image.Image:
        deadline = time.monotonic() + timeout
        while True:
            raw = page.screenshot(type="png", timeout=timeout * 1000)
            frame = Image.open(BytesIO(raw)).convert("RGB")
            if frame.size != size:
                raise RuntimeError(f"Unexpected browser dimensions: {frame.size}")
            if errors or time.monotonic() >= deadline:
                (out / f"failed_{name}.png").write_bytes(raw)
                raise RuntimeError(
                    f"Failed waiting for visible {name}. Errors: {errors[:3]}"
                )
            if detect(frame):
                (out / f"{name}.png").write_bytes(raw)
                record = {"elapsed_s": round(time.monotonic() - start, 2)}
                if size == SIZE:
                    record.update(
                        preview_ink=ink(frame, LABEL, 95),
                        aim_button_arc=ring(frame, AIM, 27, False),
                        scope_inlay_arc=ring(frame, (422, 195), 141, True),
                        focus=cyan(frame, LENS),
                        reload_ring=cyan(frame, RELOAD),
                        reload_bar=cyan(frame, LOAD_BAR),
                        copper=copper(frame),
                        whiteout=whiteout(frame),
                    )
                report[name] = record
                (out / "states.json").write_text(json.dumps(report, indent=2))
                print("FIELD_WEB_STEP", name, report[name], flush=True)
                return frame
            page.wait_for_timeout(140)

    wait("menu", menu, max(180, seconds))
    page.touchscreen.tap(121, 138)
    wait("intro", intro)
    play = wait(
        "play",
        lambda f: playing(f)
        and ink(f, MAGAZINE) > 28
        and ring(f, AIM, 27, False) < 36
        and (not extended or copper(f) > 240),
    )

    # A single tap changes the magazine glyphs, while the reserve and
    # next-weapon preview remain unchanged. Retest after cycling back.
    page.touchscreen.tap(*FIRE)
    fired = wait(
        "fire",
        lambda f: (
            playing(f)
            and changed(play, f, MAGAZINE) >= 14
            and ink(f, MAGAZINE) > 22
            and changed(play, f, RESERVE) <= 5
            and changed(play, f, LABEL) <= 8
        ),
    )
    if extended and whiteout(fired) > 5800:
        raise RuntimeError("Flash covers the centre of the exported game")
    page.touchscreen.tap(*SWAP)
    sniper = wait(
        "sniper",
        lambda f: (
            playing(f)
            and ring(f, AIM, 27, False) >= 87
            and not scoped(f)
            and changed(play, f, LABEL) >= 30
            and changed(play, f, RESERVE) >= 15
        ),
    )

    # Playwright's tap releases immediately. Dispatch a real, held browser touch
    # so the zoom can finish. No JavaScript or game state is injected or read.
    touch = page.context.new_cdp_session(page)
    try:
        touch.send(
            "Input.dispatchTouchEvent",
            {
                "type": "touchStart",
                "touchPoints": [{"x": AIM[0], "y": AIM[1], "id": 0}],
            },
        )
        wait(
            "scope",
            lambda f: playing(f) and scoped(f) and (not extended or cyan(f, LENS) > 60),
        )
    finally:
        touch.send("Input.dispatchTouchEvent", {"type": "touchEnd", "touchPoints": []})
        touch.detach()
    wait(
        "unscoped",
        lambda f: playing(f) and not scoped(f) and ring(f, AIM, 27, False) >= 87,
    )
    page.touchscreen.tap(*SWAP)
    wait(
        "blade",
        lambda f: (
            playing(f)
            and ring(f, AIM, 27, False) < 36
            and not scoped(f)
            and changed(sniper, f, LABEL) >= 30
            and changed(play, f, LABEL) >= 30
        ),
    )
    page.touchscreen.tap(*SWAP)
    wait(
        "rifle",
        lambda f: (
            playing(f)
            and ring(f, AIM, 27, False) < 36
            and changed(play, f, LABEL) <= 8
            and changed(fired, f, MAGAZINE) <= 5
            and changed(play, f, RESERVE) <= 5
        ),
    )
    page.touchscreen.tap(816, 60)
    wait("pause", paused)
    page.touchscreen.tap(422, 139)
    wait("resume", lambda f: playing(f) and changed(fired, f, MAGAZINE) <= 5)
    if not extended:
        return len(report)

    # Hold only the trigger. No reload tap is sent. Verify that the two
    # independent progress displays start, then cancel the pointer. A fresh
    # magazine should remain full until the next deliberate press.
    touch = page.context.new_cdp_session(page)
    try:
        touch.send(
            "Input.dispatchTouchEvent",
            {
                "type": "touchStart",
                "touchPoints": [{"x": FIRE[0], "y": FIRE[1], "id": 3}],
            },
        )
        wait(
            "automatic",
            lambda f: cyan(f, LOAD_BAR) > 20
            and cyan(f, RELOAD) > 35
            and changed(play, f, MAGAZINE) >= 14,
        )
    finally:
        touch.send(
            "Input.dispatchTouchEvent", {"type": "touchCancel", "touchPoints": []}
        )
        touch.detach()
    loaded = wait(
        "refilled",
        lambda f: playing(f)
        and cyan(f, LOAD_BAR) < 8
        and cyan(f, RELOAD) < 10
        and same_magazine(f, play)
        and changed(f, play, RESERVE) >= 12,
    )
    # A single full frame can occur between reload and a stuck trigger.
    page.wait_for_timeout(850)
    wait(
        "cancelled",
        lambda f: playing(f)
        and same_magazine(f, loaded)
        and changed(f, loaded, RESERVE) <= 6
        and copper(f) > 240,
        timeout=4,
    )
    page.set_viewport_size({"width": 390, "height": 844})
    wait(
        "portrait",
        lambda f: ink(f, (64, 392, 326, 452), 92) >= 130
        and ink(f, (0, 0, 390, 320), 65) <= 5,
        size=(390, 844),
    )
    page.set_viewport_size({"width": 844, "height": 390})
    wait(
        "landscape",
        lambda f: playing(f)
        and changed(f, loaded, RESERVE) <= 6
        and changed(f, loaded, MAGAZINE) <= 5,
    )
    page.touchscreen.tap(*FIRE)
    wait(
        "next_press",
        lambda f: playing(f)
        and same_magazine(f, fired)
        and changed(f, loaded, RESERVE) <= 6,
    )
    return len(report)


def exercise_review(folder: Path, out: Path) -> None:
    """Verify actual local media playback and chapter jumps in mobile Chrome."""
    target = (folder if folder.is_file() else folder / "钟楼断讯回放.html").resolve()
    failures: list[str] = []
    checks = 0
    with sync_playwright() as p:
        browser = p.chromium.launch(
            executable_path=web.DEFAULT_CHROME,
            headless=True,
            args=["--disable-background-networking"],
        )
        for width, height in [(1250, 800), (844, 390), (390, 844)]:
            page = browser.new_page(
                viewport={"width": width, "height": height},
                device_scale_factor=1,
                has_touch=True,
                is_mobile=True,
                locale="zh-CN",
                service_workers="block",
            )
            page.on("pageerror", lambda exc: failures.append(str(exc)))
            page.route(re.compile("^https?://"), lambda route: route.abort())
            page.goto(target.as_uri())
            page.wait_for_selector("video")
            page.wait_for_function("document.querySelector('video').readyState >= 1")
            assert all(
                (target.parent / a.get_attribute("href")).is_file()
                for a in page.locator("a[download]").all()
            )
            assert page.locator(".list button").count() == 13
            assert page.evaluate(
                "document.documentElement.scrollWidth <= window.innerWidth"
            )
            checks += 3
            page.screenshot(path=out / f"review_{width}.png", full_page=True)
            page.locator(".list button").nth(8).tap()
            page.wait_for_function(
                "document.querySelector('video').currentTime > 44 && !document.querySelector('video').paused"
            )
            assert page.locator("h2").inner_text() == "坚守"
            page.locator("#motion").tap()
            page.wait_for_function("document.querySelector('video').duration < 18")
            assert page.locator(".list button").count() == 7
            page.locator('[data-speed="0.5"]').tap()
            page.locator(".list button").last.tap()
            page.wait_for_function(
                "document.querySelector('video').currentTime > 14 && !document.querySelector('video').paused"
            )
            assert page.locator("h2").inner_text() == "处刑与收势"
            assert page.locator("video").evaluate("el => el.playbackRate") == 0.5
            page.locator("#replay").tap()
            page.wait_for_function(
                "document.querySelector('video').currentTime < 15.5 && document.querySelector('video').currentTime > 14"
            )
            checks += 5
            if page.locator("#loop").count():
                video = page.locator("video")
                video.evaluate("v => v.pause()")
                page.wait_for_function("!document.querySelector('video').seeking")
                before = video.evaluate("v => Math.floor(v.currentTime * 60 + 0.001)")
                for control, frame in [("next", before + 1), ("previous", before)]:
                    page.locator(f"#{control}").tap()
                    page.wait_for_function("!document.querySelector('video').seeking")
                    assert video.evaluate("v => v.paused")
                    assert (
                        video.evaluate("v => Math.floor(v.currentTime * 60 + 0.001)")
                        == frame
                    )
                    checks += 2
                page.locator("#loop").tap()
                assert page.locator("#loop").get_attribute("aria-pressed") == "true"
                page.locator(".list button").first.tap()
                page.wait_for_function(
                    "document.querySelector('video').currentTime < 1 && !document.querySelector('video').seeking"
                )
                page.evaluate("video.currentTime = data.motion.cues[0].end - 0.20")
                page.wait_for_function(
                    "video.currentTime < 0.7 && !video.paused && !video.seeking",
                    timeout=4000,
                )
                assert page.locator("h2").inner_text() == "移动与急转"
                page.locator("#run").tap()
                assert page.locator("#loop").get_attribute("aria-pressed") == "false"
                checks += 3
            page.close()
        browser.close()
    if failures:
        raise RuntimeError(failures)
    print(f"FIELD_REVIEW_WEB_RESULT checks={checks} failures=0")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path)
    parser.add_argument("--out", type=Path, default=ROOT / "tmp/oath/browser")
    parser.add_argument(
        "--timeout", type=int, default=45, help="Seconds per transition"
    )
    parser.add_argument(
        "--review", action="store_true", help="Test the offline chapter player"
    )
    parser.add_argument(
        "--extended",
        action="store_true",
        help="Check live inlays, empty reload and rotation",
    )
    args = parser.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    if args.review:
        exercise_review(args.directory, args.out)
        return
    if not (args.directory / "index.html").exists() or args.timeout < 1:
        parser.error("expected an exported Web client and a positive timeout")
    errors: list[str] = []

    def console(text: str) -> None:
        if any(p.search(text) for p in web.FATAL_CONSOLE_PATTERNS):
            errors.append(text)

    launcher = args.directory.parent / "web_launcher.py"
    handler_type = web.IsolatedHandler
    if launcher.is_file():
        if launcher.read_bytes() != (ROOT / "tools/field/web_launcher.py").read_bytes():
            parser.error("packaged launcher is stale")
        handler_type = import_module("field.web_launcher").GameHandler
    handler = partial(handler_type, directory=str(args.directory.resolve()))
    with ThreadingHTTPServer(("127.0.0.1", 0), handler) as server:
        threading.Thread(target=server.serve_forever, daemon=True).start()
        try:
            with sync_playwright() as pw:
                browser = pw.chromium.launch(
                    executable_path=web.DEFAULT_CHROME,
                    headless=True,
                    args=[
                        "--enable-webgl",
                        "--ignore-gpu-blocklist",
                        "--enable-unsafe-swiftshader",
                        "--disable-background-networking",
                    ],
                )
                page = browser.new_page(
                    viewport={"width": SIZE[0], "height": SIZE[1]},
                    device_scale_factor=1,
                    locale="zh-CN",
                    is_mobile=True,
                    has_touch=True,
                    service_workers="block",
                )
                origin = f"http://127.0.0.1:{server.server_port}/"
                page.context.route(
                    "**/*",
                    lambda route: route.continue_()
                    if route.request.url.startswith((origin, "blob:", "data:"))
                    else route.abort(),
                )
                page.context.route_web_socket(
                    re.compile(r"^wss?://"), lambda ws: ws.close()
                )
                page.on("pageerror", lambda exc: errors.append(str(exc)))
                page.on("console", lambda msg: console(msg.text))
                response = page.goto(
                    origin + "index.html", wait_until="domcontentloaded"
                )
                if response is None or (
                    response.headers.get("cross-origin-opener-policy") != "same-origin"
                    or response.headers.get("cross-origin-embedder-policy")
                    != "require-corp"
                ):
                    raise RuntimeError("Missing cross-origin isolation headers")
                count = exercise(page, args.out, args.timeout, errors, args.extended)
                browser.close()
        finally:
            server.shutdown()
            (args.out / "errors.json").write_text(
                json.dumps(errors, ensure_ascii=False, indent=2)
            )
    if errors:
        raise RuntimeError(errors[:4])
    print(f"FIELD_WEB_RESULT states={count} errors=0")


if __name__ == "__main__":
    main()
