#!/usr/bin/env python3
"""Start the local Web client using the Python standard library only."""

import argparse
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
import threading
import webbrowser


class GameHandler(SimpleHTTPRequestHandler):
    extensions_map = {
        **SimpleHTTPRequestHandler.extensions_map,
        ".html": "text/html; charset=utf-8",
        ".wasm": "application/wasm",
        ".bin": "application/octet-stream",
        ".js": "application/javascript",
        ".json": "application/json",
    }

    def end_headers(self):
        self.send_header("Cross-Origin-Opener-Policy", "same-origin")
        self.send_header("Cross-Origin-Embedder-Policy", "require-corp")
        self.send_header("Cross-Origin-Resource-Policy", "same-origin")
        self.send_header("Cache-Control", "no-store")
        super().end_headers()

    def list_directory(self, path):
        self.send_error(404)

    def log_message(self, fmt, *args):
        pass


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--port", type=int, default=0, help="Use a fixed local port")
    parser.add_argument("--no-browser", action="store_true")
    args = parser.parse_args()
    client = Path(__file__).resolve().parent / "client"
    for name in ("index.html", "index.wasm", "gamewave-web-pack/loader.js"):
        if not (client / name).is_file():
            raise SystemExit(f"Missing {name}. Extract the complete ZIP and try again.")
    handler = partial(GameHandler, directory=str(client))
    with ThreadingHTTPServer(("127.0.0.1", args.port), handler) as server:
        url = f"http://127.0.0.1:{server.server_port}/?language=en"
        print("GRAVEFARE    /    LAST TRAIN OUT", flush=True)
        print(url, flush=True)
        print(
            "Keep this window open. Use the address above if needed. Press Control+C to quit.",
            flush=True,
        )
        if not args.no_browser:
            opener = threading.Thread(target=webbrowser.open, args=(url,), daemon=True)
            opener.start()
        try:
            server.serve_forever()
        except KeyboardInterrupt:
            print("\nStopped the local game.")


if __name__ == "__main__":
    main()
