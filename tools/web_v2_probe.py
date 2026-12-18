#!/usr/bin/env python3
"""D-37 Web probe: start the V2 marine mission in an exported Web build and play the opening.

Reuses tools/verify_web_export.py (isolated server, headless Chrome via Playwright). Clicks the
main menu's 「开始任务」 button (1280x720 layout: centre 640,505), lets the 3 s intro play (and its
first-use prewarm), clicks to lock the pointer, then walks toward the relay firing and swinging the
chainsword, presses E near the relay and watches the defence start. Screenshots, console errors
(fatal patterns from verify_web_export) and rAF fps go to <out dir>/report.json.
Usage: .venv/bin/python tools/web_v2_probe.py <web dir> <out dir>
Build only: this never uploads or publishes anything.
"""
import json
import sys
import threading
import time
from functools import partial
from http.server import ThreadingHTTPServer
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import verify_web_export as vwe  # noqa: E402
from PIL import Image  # noqa: E402


def main() -> int:
    web = Path(sys.argv[1]).resolve()
    out = Path(sys.argv[2]).resolve()
    out.mkdir(parents=True, exist_ok=True)
    server = ThreadingHTTPServer(("127.0.0.1", 0), partial(vwe.IsolatedHandler, directory=str(web)))
    threading.Thread(target=server.serve_forever, daemon=True).start()
    url = "http://127.0.0.1:%d/index.html" % server.server_address[1]
    console, errors = [], []
    report = {"url": url, "steps": [], "shots": {}}
    from playwright.sync_api import sync_playwright
    try:
        with sync_playwright() as pw:
            browser = pw.chromium.launch(executable_path=vwe.DEFAULT_CHROME, headless=True, args=[
                "--enable-webgl", "--ignore-gpu-blocklist", "--enable-unsafe-swiftshader",
                "--disable-background-timer-throttling", "--disable-renderer-backgrounding"])
            page = browser.new_context(viewport={"width": 1280, "height": 720}, device_scale_factor=1).new_page()
            page.on("console", lambda m: console.append(m.text))
            page.on("pageerror", lambda e: errors.append(str(e)))
            page.goto(url, wait_until="domcontentloaded", timeout=60_000)
            menu, state, stats = vwe.wait_for_rendered_canvas(page, 180)
            (out / "v0_menu.png").write_bytes(menu)
            t0 = time.monotonic()

            def shot(name):
                data = page.screenshot(type="png")
                (out / ("%s.png" % name)).write_bytes(data)
                report["shots"][name] = round(time.monotonic() - t0, 1)
                return data

            page.mouse.click(640, 505)
            report["steps"].append("click start mission")
            page.wait_for_timeout(1500)
            shot("v1_intro")
            page.wait_for_timeout(3500)
            shot("v2_ingame")
            before = menu
            report["left_menu"] = vwe.image_diff_ratio(before, (out / "v2_ingame.png").read_bytes()) > 0.25
            # Lock the pointer, walk toward the relay, fire and swing.
            page.mouse.click(640, 400)
            page.keyboard.down("w")
            for i in range(4):
                page.mouse.down()
                page.wait_for_timeout(1200)
                page.mouse.up()
                page.keyboard.press("f")
                page.wait_for_timeout(1300)
                shot("v3_play_%d" % i)
            page.wait_for_timeout(2500)
            page.keyboard.up("w")
            for i in range(3):
                page.keyboard.press("e")
                page.wait_for_timeout(400)
            page.wait_for_timeout(5000)
            shot("v4_defend")
            report["raf"] = vwe.sample_raf(page, 3000)
            shot("v5_end")
            browser.close()
    except Exception as error:  # noqa: BLE001
        report["error"] = "%s: %s" % (type(error).__name__, error)
    finally:
        server.shutdown()
    fatal = [line for line in console if any(p.search(line) for p in vwe.FATAL_CONSOLE_PATTERNS)]
    report["console_lines"] = len(console)
    report["fatal_console"] = fatal[:20]
    report["page_errors"] = errors[:20]
    for name in report["shots"]:
        report.setdefault("shot_stats", {})[name] = vwe.image_stats(Image.open(out / ("%s.png" % name)))["stddev_luma"]
    (out / "report.json").write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding="utf-8")
    print(json.dumps({k: report.get(k) for k in ("left_menu", "raf", "fatal_console", "page_errors", "error")}, ensure_ascii=False))
    return 0


if __name__ == "__main__":
    sys.exit(main())
