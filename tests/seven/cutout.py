"""Measure the actual loading shell around a canvas with the engine's inline styles."""
import argparse
import itertools
from pathlib import Path
from zipfile import ZipFile

from playwright.sync_api import sync_playwright

ROOT = Path(__file__).resolve().parents[2]
SIZES = [(844, 390), (390, 844), (1280, 720), (640, 360), (932, 430), (1024, 768)]
EDGES = [(0, 0, 0, 0), (34, 0, 34, 12), (60, 0, 0, 14), (0, 36, 0, 24), (0, 0, 54, 0)]


def shell(archive: Path | None) -> str:
    if archive:
        with ZipFile(archive) as game:
            (page,) = [f for f in game.namelist() if f.endswith("/client/index.html")]
            html = game.read(page).decode("utf8")
    else:
        html = (ROOT / "web/loading.html").read_text()
    # This case measures CSS only. Use field_greyline_web.py to play the client.
    head, end, _ = html.partition("</head>")
    if not end or "viewport-fit=cover" not in head or "<script" in head:
        raise ValueError("Check the custom page shell")
    return head + end + '<body><canvas id="canvas"></canvas></body></html>'


def run(html: str, chrome: str) -> int:
    checks = 0
    with sync_playwright() as worker:
        browser = worker.chromium.launch(
            executable_path=chrome, args=["--disable-gpu", "--disable-background-networking"]
        )
        for (w, h), ratio in itertools.product(SIZES, (1, 2, 3)):
            context = browser.new_context(
                viewport=dict(width=w, height=h), device_scale_factor=ratio,
                is_mobile=True, has_touch=True,
            )
            context.route("**/*", lambda route: route.abort())
            page = context.new_page()
            session = context.new_cdp_session(page)
            page.set_content(html)
            canvas = page.locator("#canvas")
            canvas.evaluate("""(c, [w,h,ratio]) => {
                c.width = w * ratio; c.height = h * ratio;
                c.style.width = w + 'px'; c.style.height = h + 'px';
                c.style.position = 'absolute'; c.style.left = 0; c.style.top = 0;
            }""", [w, h, ratio])
            for left, top, right, bottom in EDGES:
                edges = dict(left=left, top=top, right=right, bottom=bottom)
                session.send("Emulation.setSafeAreaInsetsOverride", dict(insets=edges))
                scale = min((w - left - right) / w, (h - top - bottom) / h)
                expected = dict(
                    x=(w * (1 - scale) + left - right) / 2,
                    y=(h * (1 - scale) + top - bottom) / 2,
                    width=w * scale, height=h * scale,
                )
                frame = canvas.bounding_box()
                if not frame or any(abs(frame[k] - v) >= 1 for k, v in expected.items()):
                    raise AssertionError((w, h, ratio, edges, frame, expected))
                checks += 1
            context.close()
        browser.close()
    return checks


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--archive", type=Path)
    parser.add_argument("--chrome", default="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome")
    args = parser.parse_args()
    count = run(shell(args.archive), args.chrome)
    print(f"SPANWATCH_WEB_CUTOUT_RESULT checks={count} archive={bool(args.archive)} failures=0")
