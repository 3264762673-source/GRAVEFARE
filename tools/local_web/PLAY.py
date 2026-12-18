#!/usr/bin/env python3
"""Serve this local Godot Web build with its required isolation headers."""

from __future__ import annotations

import argparse
import threading
import webbrowser
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path


class GameHandler(SimpleHTTPRequestHandler):
    extensions_map = {
        **SimpleHTTPRequestHandler.extensions_map,
        ".wasm": "application/wasm",
        ".pck": "application/octet-stream",
        ".bin": "application/octet-stream",
        ".js": "application/javascript",
        ".json": "application/json",
    }

    def end_headers(self) -> None:
        self.send_header("Cross-Origin-Opener-Policy", "same-origin")
        self.send_header("Cross-Origin-Embedder-Policy", "require-corp")
        self.send_header("Cross-Origin-Resource-Policy", "same-origin")
        self.send_header("Cache-Control", "no-store")
        super().end_headers()

    def log_message(self, _format: str, *_args: object) -> None:
        return


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--port", type=int, default=0, help="Local port; 0 chooses a free port")
    parser.add_argument("--no-browser", action="store_true", help="Do not open the default browser")
    args = parser.parse_args()
    directory = Path(__file__).resolve().parent
    if not (directory / "index.html").is_file():
        raise SystemExit("未找到 index.html；请完整解压 ZIP 后再运行。")
    handler = partial(GameHandler, directory=str(directory))
    server = ThreadingHTTPServer(("127.0.0.1", args.port), handler)
    server.daemon_threads = True
    url = f"http://127.0.0.1:{server.server_address[1]}/"
    print("脑腐清除计划 BRAINROT.EXE", flush=True)
    print(f"游戏地址：{url}", flush=True)
    print("保持此窗口打开；按 Ctrl+C 停止本地服务器。", flush=True)
    if not args.no_browser:
        timer = threading.Timer(0.8, lambda: webbrowser.open(url, new=1))
        timer.daemon = True
        timer.start()
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        print("\n本地服务器已停止。", flush=True)
    finally:
        server.server_close()


if __name__ == "__main__":
    main()
