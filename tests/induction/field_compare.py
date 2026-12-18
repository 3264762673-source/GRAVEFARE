"""Load both unmodified local images, exercise touch switching, and check clipping."""

from pathlib import Path
import argparse
from importlib import import_module
import re
import sys

from playwright.sync_api import sync_playwright

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools"))
web = import_module("verify_web_export")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("page", type=Path)
    parser.add_argument("--out", type=Path, default=ROOT / "tmp/dusk/compare")
    args = parser.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    checks = 0
    errors = []
    with sync_playwright() as pw:
        browser = pw.chromium.launch(
            executable_path=web.DEFAULT_CHROME,
            headless=True,
            args=["--disable-background-networking"],
        )
        for width, height in [(1280, 800), (844, 390), (390, 844), (568, 320)]:
            page = browser.new_page(
                viewport={"width": width, "height": height},
                device_scale_factor=1,
                is_mobile=True,
                has_touch=True,
                locale="zh-CN",
                service_workers="block",
            )
            page.on("pageerror", lambda exc: errors.append(str(exc)))
            page.route(re.compile("^https?://"), lambda route: route.abort())
            page.goto(args.page.resolve().as_uri())
            items = page.locator("nav button")
            assert items.count() == 7
            checks += 1
            for i in range(items.count()):
                entry = items.nth(i)
                entry.tap()
                page.wait_for_function(
                    "[...document.images].every(img=>img.complete && img.naturalWidth>0)"
                )
                assert entry.get_attribute("aria-pressed") == "true"
                assert (
                    page.locator("#old")
                    .get_attribute("alt")
                    .endswith(entry.inner_text())
                )
                assert page.evaluate(
                    "document.documentElement.scrollWidth<=innerWidth"
                    " && document.images[0].naturalWidth===document.images[1].naturalWidth"
                    " && document.images[0].naturalHeight===document.images[1].naturalHeight"
                    " && document.images[0].src!==document.images[1].src"
                )
                checks += 3
                if i in [0, 3, 6]:
                    page.screenshot(
                        path=args.out / f"compare_{width}_{i}.png", full_page=True
                    )
            for button, value in [("left", "100"), ("right", "0"), ("split", "50")]:
                page.locator("#" + button).tap()
                assert page.locator("#mix").input_value() == value
                assert page.locator("#spine").is_visible() == (value == "50")
                assert page.locator("#old").evaluate(
                    "(img,n)=>getComputedStyle(img).clipPath.includes(n+'%')",
                    100 - int(value),
                )
                checks += 3
            bounds = page.locator("#mix").bounding_box()
            assert bounds and bounds["width"] > 180 and bounds["height"] > 80
            assert page.locator("#right").evaluate(
                "el => el.getBoundingClientRect().bottom <= innerHeight"
            )
            page.touchscreen.tap(
                bounds["x"] + 0.74 * bounds["width"], bounds["y"] + bounds["height"] / 2
            )
            value = int(page.locator("#mix").input_value())
            assert 71 <= value <= 77
            page.locator("#mix").press("ArrowLeft")
            assert int(page.locator("#mix").input_value()) == value - 1
            checks += 4
            page.close()
        browser.close()
    if errors:
        raise RuntimeError(errors)
    print(f"FIELD_COMPARE_WEB_RESULT checks={checks} errors=0")


if __name__ == "__main__":
    main()
