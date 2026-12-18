#!/usr/bin/env python3
"""D-36 Web probe: enter Hero Squad in an exported Web build and play the opening.

Reuses tools/verify_web_export.py (isolated server, headless Chrome via Playwright). Clicks the
menu's 「英雄小队」 button, waits for hero select, clicks 「开始清理」, then holds W and fires for a
while, screenshotting and collecting console errors and rAF fps.
Usage: .venv/bin/python tools/web_squad_probe.py <web dir> <out dir>
(needs Playwright + Pillow, available in the project .venv, and local Google Chrome). Clicks are at
1280x720 positions of the current menu and hero select; a layout change needs new positions.
"""
import json
import sys
import threading
import time
from functools import partial
from http.server import ThreadingHTTPServer
from io import BytesIO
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
            (out / "w0_menu.png").write_bytes(menu)
            t0 = time.monotonic()

            def shot(name):
                data = page.screenshot(type="png")
                (out / ("%s.png" % name)).write_bytes(data)
                report["shots"][name] = round(time.monotonic() - t0, 1)
                return data

            # 「英雄小队」 sits top right of the menu (blind tests clicked about 860,65).
            page.mouse.click(862, 66)
            report["steps"].append("click squad button")
            before = menu
            entered = False
            for i in range(40):
                page.wait_for_timeout(1000)
                cur = page.screenshot(type="png")
                if vwe.image_diff_ratio(before, cur) > 0.25:
                    entered = True
                    break
            report["squad_load_s"] = round(time.monotonic() - t0, 1)
            report["entered_select"] = entered
            shot("w1_select")
            # 「开始清理」 bottom centre (blind tests: 640,662-665).
            page.mouse.click(640, 664)
            report["steps"].append("click start")
            page.wait_for_timeout(8000)
            shot("w2_landing")
            # Lock the pointer (click), then walk forward and fire for 20 s.
            page.mouse.click(640, 400)
            page.keyboard.down("w")
            for i in range(5):
                page.mouse.down()
                page.wait_for_timeout(1500)
                page.mouse.up()
                page.wait_for_timeout(2500)
                shot("w3_play_%d" % i)
            page.keyboard.up("w")
            report["raf"] = vwe.sample_raf(page, 3000)
            shot("w4_end")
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
    print(json.dumps({k: report.get(k) for k in ("entered_select", "squad_load_s", "raf", "fatal_console", "page_errors", "error")}, ensure_ascii=False))
    return 0


if __name__ == "__main__":
    sys.exit(main())
