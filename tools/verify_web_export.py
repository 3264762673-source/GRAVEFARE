#!/usr/bin/env python3
"""Verify a Godot Web export in local Chrome with the required isolation headers."""

from __future__ import annotations

import argparse
import json
import re
import sys
import threading
import time
from collections import Counter
from datetime import datetime, timezone
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from io import BytesIO
from pathlib import Path
from typing import Any

from PIL import Image, ImageChops, ImageStat


DEFAULT_CHROME = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
FATAL_CONSOLE_PATTERNS = (
    re.compile(r"\bSCRIPT ERROR\b", re.IGNORECASE),
    re.compile(r"(^|\n)\s*ERROR:\s", re.IGNORECASE),
    re.compile(r"\bUncaught\b", re.IGNORECASE),
    re.compile(r"\bUnhandled (exception|rejection)\b", re.IGNORECASE),
)


class IsolatedHandler(SimpleHTTPRequestHandler):
    """Serve the export with COOP/COEP and WebAssembly MIME types."""

    extensions_map = {
        **SimpleHTTPRequestHandler.extensions_map,
        ".wasm": "application/wasm",
        ".pck": "application/octet-stream",
        ".json": "application/json",
        ".js": "application/javascript",
    }

    def end_headers(self) -> None:
        self.send_header("Cross-Origin-Opener-Policy", "same-origin")
        self.send_header("Cross-Origin-Embedder-Policy", "require-corp")
        self.send_header("Cache-Control", "no-store")
        super().end_headers()

    def log_message(self, _format: str, *_args: Any) -> None:
        return


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--directory", type=Path, required=True, help="Exported Web directory")
    parser.add_argument("--out", type=Path, required=True, help="Evidence and report directory")
    parser.add_argument("--port", type=int, default=0, help="Local HTTP port; 0 selects an unused port")
    parser.add_argument("--scenario", choices=("menu", "opening"), default="menu")
    parser.add_argument("--width", type=int, default=1280)
    parser.add_argument("--height", type=int, default=720)
    parser.add_argument("--chrome", default=DEFAULT_CHROME)
    parser.add_argument("--timeout", type=int, default=180, help="Game startup timeout in seconds")
    return parser.parse_args()


def image_stats(image: Image.Image) -> dict[str, Any]:
    rgb = image.convert("RGB")
    luminance = rgb.convert("L")
    stat = ImageStat.Stat(rgb)
    luma_stat = ImageStat.Stat(luminance)
    histogram = luminance.histogram()
    pixels = rgb.width * rgb.height
    bright_pixels = sum(histogram[9:])
    colors = rgb.getcolors(maxcolors=1_000_000)
    return {
        "width": rgb.width,
        "height": rgb.height,
        "mean_rgb": [round(value, 2) for value in stat.mean],
        "stddev_rgb": [round(value, 2) for value in stat.stddev],
        "mean_luma": round(float(luma_stat.mean[0]), 2),
        "stddev_luma": round(float(luma_stat.stddev[0]), 2),
        "nonblack_fraction": round(bright_pixels / pixels, 4) if pixels else 0.0,
        "unique_colors": len(colors) if colors is not None else 1_000_000,
    }


def image_diff_ratio(before: bytes, after: bytes) -> float:
    left = Image.open(BytesIO(before)).convert("RGB")
    right = Image.open(BytesIO(after)).convert("RGB")
    if left.size != right.size:
        return 1.0
    difference = ImageChops.difference(left, right).convert("L")
    histogram = difference.histogram()
    changed = sum(histogram[9:])
    total = difference.width * difference.height
    return round(changed / total, 4) if total else 0.0


def is_nonblank(stats: dict[str, Any]) -> bool:
    return (
        stats["stddev_luma"] >= 4.0
        and stats["nonblack_fraction"] >= 0.02
        and stats["unique_colors"] >= 200
    )


def file_summary(directory: Path) -> dict[str, Any]:
    files = [path for path in directory.rglob("*") if path.is_file()]
    entries = [
        {
            "path": path.relative_to(directory).as_posix(),
            "bytes": path.stat().st_size,
        }
        for path in files
    ]
    entries.sort(key=lambda item: item["bytes"], reverse=True)
    index_pck = directory / "index.pck"
    return {
        "file_count": len(entries),
        "total_bytes": sum(item["bytes"] for item in entries),
        "index_pck_bytes": index_pck.stat().st_size if index_pck.is_file() else None,
        "largest": entries[:12],
    }


def wait_for_rendered_canvas(page: Any, timeout_seconds: int) -> tuple[bytes, dict[str, Any], dict[str, Any]]:
    deadline = time.monotonic() + timeout_seconds
    last_state: dict[str, Any] = {}
    last_stats: dict[str, Any] = {}
    while time.monotonic() < deadline:
        last_state = page.evaluate(
            """() => {
                const canvas = document.querySelector('canvas');
                const status = document.getElementById('status');
                const statusVisible = !!status && status.isConnected
                    && getComputedStyle(status).visibility !== 'hidden'
                    && getComputedStyle(status).display !== 'none';
                return {
                    canvas: canvas ? [canvas.width, canvas.height] : null,
                    status_present: !!status && status.isConnected,
                    status_visible: statusVisible,
                    isolated: window.crossOriginIsolated === true,
                    shared_array_buffer: typeof SharedArrayBuffer !== 'undefined',
                    webassembly: typeof WebAssembly === 'object',
                };
            }"""
        )
        canvas = last_state.get("canvas")
        if canvas and canvas[0] > 0 and canvas[1] > 0 and not last_state["status_present"]:
            page.wait_for_timeout(1800)
            screenshot = page.screenshot(type="png")
            last_stats = image_stats(Image.open(BytesIO(screenshot)))
            if is_nonblank(last_stats):
                return screenshot, last_state, last_stats
        page.wait_for_timeout(700)
    raise RuntimeError(
        "game canvas did not render a nonblank frame before timeout: "
        + json.dumps({"state": last_state, "image": last_stats}, ensure_ascii=False)
    )


def sample_raf(page: Any, milliseconds: int = 2000) -> dict[str, Any]:
    return page.evaluate(
        """duration => new Promise((resolve) => {
            let frames = 0;
            const start = performance.now();
            function tick(now) {
                frames += 1;
                if (now - start >= duration) {
                    const elapsed = now - start;
                    resolve({
                        frames,
                        elapsed_ms: Math.round(elapsed * 10) / 10,
                        fps: Math.round((frames * 10000) / elapsed) / 10,
                    });
                    return;
                }
                requestAnimationFrame(tick);
            }
            requestAnimationFrame(tick);
        })""",
        milliseconds,
    )


def main() -> int:
    args = parse_args()
    directory = args.directory.resolve()
    output = args.out.resolve()
    output.mkdir(parents=True, exist_ok=True)
    report_path = output / "report.json"
    started_at = datetime.now(timezone.utc).isoformat()
    report: dict[str, Any] = {
        "ok": False,
        "tool": "verify_web_export.py",
        "started_at": started_at,
        "scenario": args.scenario,
        "viewport": {"width": args.width, "height": args.height},
        "directory": str(directory),
        "files": {},
        "checks": {},
        "console": {"counts": {}, "errors": [], "warnings": []},
        "failed_requests": [],
        "http_errors": [],
        "screenshots": {},
    }

    if not (directory / "index.html").is_file():
        report["error"] = f"missing Web entry: {directory / 'index.html'}"
        report_path.write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        print(json.dumps({"ok": False, "report": str(report_path), "error": report["error"]}, ensure_ascii=False))
        return 1

    report["files"] = file_summary(directory)
    handler = partial(IsolatedHandler, directory=str(directory))
    server = ThreadingHTTPServer(("127.0.0.1", args.port), handler)
    port = server.server_address[1]
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    report["url"] = f"http://127.0.0.1:{port}/"

    collecting = True
    console_entries: list[dict[str, Any]] = []
    page_errors: list[str] = []
    failed_requests: list[dict[str, str]] = []
    http_errors: list[dict[str, Any]] = []
    responses_by_url: dict[str, list[int]] = {}
    crashes: list[str] = []

    def should_collect() -> bool:
        return collecting

    def on_console(message: Any) -> None:
        if not should_collect():
            return
        location = message.location
        console_entries.append(
            {
                "type": message.type,
                "text": message.text,
                "url": location.get("url", ""),
                "line": location.get("lineNumber"),
            }
        )

    def on_page_error(error: Any) -> None:
        if should_collect():
            page_errors.append(str(error))

    def on_request_failed(request: Any) -> None:
        if should_collect():
            failed_requests.append({"url": request.url, "failure": request.failure or ""})

    def on_response(response: Any) -> None:
        responses_by_url.setdefault(response.url, []).append(response.status)
        if should_collect() and response.status >= 400:
            http_errors.append({"status": response.status, "url": response.url})

    def on_crash() -> None:
        if should_collect():
            crashes.append("page crashed")

    try:
        from playwright.sync_api import sync_playwright

        chrome = Path(args.chrome)
        if not chrome.is_file():
            raise RuntimeError(f"Chrome executable not found: {chrome}")

        with sync_playwright() as playwright:
            browser = playwright.chromium.launch(
                executable_path=str(chrome),
                headless=True,
                args=[
                    "--enable-webgl",
                    "--ignore-gpu-blocklist",
                    "--enable-unsafe-swiftshader",
                    "--disable-background-timer-throttling",
                    "--disable-renderer-backgrounding",
                ],
            )
            context = browser.new_context(
                viewport={"width": args.width, "height": args.height},
                device_scale_factor=1,
            )
            page = context.new_page()
            page.on("console", on_console)
            page.on("pageerror", on_page_error)
            page.on("requestfailed", on_request_failed)
            page.on("response", on_response)
            page.on("crash", on_crash)

            report["browser"] = {
                "version": browser.version,
                "user_agent": page.evaluate("() => navigator.userAgent"),
                "headless": True,
            }
            page.goto(report["url"], wait_until="domcontentloaded", timeout=60_000)
            screenshot, state, stats = wait_for_rendered_canvas(page, args.timeout)
            menu_path = output / "menu.png"
            menu_path.write_bytes(screenshot)
            report["screenshots"]["menu"] = str(menu_path)
            report["menu_image"] = stats
            report["checks"].update(
                {
                    "loading_complete": bool(state.get("canvas")) and not state.get("status_present"),
                    "cross_origin_isolated": bool(state.get("isolated")),
                    "shared_array_buffer": bool(state.get("shared_array_buffer")),
                    "webassembly": bool(state.get("webassembly")),
                    "canvas_size": state.get("canvas"),
                    "canvas_nonblank": is_nonblank(stats),
                }
            )
            report["checks"]["webgl"] = bool(
                page.evaluate(
                    """() => {
                        const canvas = document.querySelector('canvas');
                        return !!canvas && !!(canvas.getContext('webgl2') || canvas.getContext('webgl'));
                    }"""
                )
            )
            resources = page.evaluate(
                """() => performance.getEntriesByType('resource').map((entry) => entry.name)"""
            )
            report["resources"] = {
                "count": len(resources),
                "wasm_loaded": any(name.lower().endswith(".wasm") for name in resources),
                "pck_loaded": any(
                    "index.pck" in name or "gamewave-web-pack/" in name for name in resources
                ),
                "pck_chunks": sum("gamewave-web-pack/" in name for name in resources),
            }

            if args.scenario == "opening":
                # Click the first map button in the menu's two-column grid. The
                # modal is centered, so this position scales with the viewport.
                page.mouse.click(round(args.width * 0.345), round(args.height * 0.745))
                deadline = time.monotonic() + 20
                opening_screenshot = screenshot
                diff = 0.0
                while time.monotonic() < deadline:
                    page.wait_for_timeout(1000)
                    candidate = page.screenshot(type="png")
                    diff = image_diff_ratio(screenshot, candidate)
                    if diff >= 0.03:
                        opening_screenshot = candidate
                        break
                if diff < 0.03:
                    # Fallback for a canvas that did not receive the pointer event:
                    # activate the focused first map button from the keyboard.
                    page.keyboard.press("Enter")
                    page.wait_for_timeout(4000)
                    opening_screenshot = page.screenshot(type="png")
                    diff = image_diff_ratio(screenshot, opening_screenshot)
                opening_stats = image_stats(Image.open(BytesIO(opening_screenshot)))
                opening_path = output / "opening.png"
                opening_path.write_bytes(opening_screenshot)
                report["screenshots"]["opening"] = str(opening_path)
                report["opening_image"] = opening_stats
                report["checks"].update(
                    {
                        "menu_started_game": diff >= 0.03,
                        "opening_nonblank": is_nonblank(opening_stats),
                        "menu_to_opening_diff": diff,
                    }
                )

            report["raf"] = sample_raf(page)
            collecting = False
            context.close()
            browser.close()
    except Exception as error:  # noqa: BLE001 - report every verifier failure
        report["error"] = f"{type(error).__name__}: {error}"
    finally:
        collecting = False
        server.shutdown()
        server.server_close()

    ignored_urls = ("favicon.ico",)
    unresolved_failed_requests = [
        item
        for item in failed_requests
        if not any(ignored in item["url"] for ignored in ignored_urls)
        and not any(200 <= status < 400 for status in responses_by_url.get(item["url"], []))
    ]
    aborted_after_success = [
        item
        for item in failed_requests
        if not any(ignored in item["url"] for ignored in ignored_urls)
        and any(200 <= status < 400 for status in responses_by_url.get(item["url"], []))
    ]
    relevant_http_errors = [
        item for item in http_errors if not any(ignored in item["url"] for ignored in ignored_urls)
    ]
    fatal_console = []
    warnings = []
    for entry in console_entries:
        text = entry["text"]
        if entry["type"] == "warning":
            warnings.append(entry)
        is_fatal = entry["type"] == "error" or any(pattern.search(text) for pattern in FATAL_CONSOLE_PATTERNS)
        if is_fatal and not any(ignored in entry["url"] for ignored in ignored_urls):
            fatal_console.append(entry)

    report["console"] = {
        "counts": dict(Counter(entry["type"] for entry in console_entries)),
        "errors": fatal_console[:100],
        "warnings": warnings[:50],
        "page_errors": page_errors[:50],
        "crashes": crashes,
    }
    report["failed_requests"] = unresolved_failed_requests[:100]
    report["aborted_after_success"] = aborted_after_success[:100]
    report["http_errors"] = relevant_http_errors[:100]
    report["checks"]["http_ok"] = not unresolved_failed_requests and not relevant_http_errors
    report["checks"]["runtime_errors_free"] = not fatal_console and not page_errors and not crashes

    required = [
        "http_ok",
        "runtime_errors_free",
        "loading_complete",
        "cross_origin_isolated",
        "shared_array_buffer",
        "webassembly",
        "webgl",
        "canvas_nonblank",
    ]
    if args.scenario == "opening":
        required.extend(["menu_started_game", "opening_nonblank"])
    report["required_checks"] = required
    report["ok"] = "error" not in report and all(bool(report["checks"].get(key)) for key in required)
    report["finished_at"] = datetime.now(timezone.utc).isoformat()
    report_path.write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(
        json.dumps(
            {
                "ok": report["ok"],
                "report": str(report_path),
                "screenshots": report["screenshots"],
                "checks": report["checks"],
                "error": report.get("error"),
            },
            ensure_ascii=False,
        )
    )
    return 0 if report["ok"] else 1


if __name__ == "__main__":
    sys.exit(main())
