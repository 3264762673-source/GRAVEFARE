#!/usr/bin/env python3
"""Serve the sealed GRAVEFARE Web client locally using only standard Python."""
import argparse
import hashlib
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
import shutil
import webbrowser

HOST = "127.0.0.1"
PORT = 8128
# Filled once when the ZIP is assembled. Nothing is discovered from user data.
FILES = {}
MIME = {
    ".html": "text/html; charset=utf-8",
    ".js": "application/javascript",
    ".wasm": "application/wasm",
    ".bin": "application/octet-stream",
    ".pck": "application/octet-stream",
    ".json": "application/json",
    ".png": "image/png",
    ".txt": "text/plain; charset=utf-8",
}


def check_files(directory):
    if "index.html" not in FILES or "review.html" not in FILES:
        raise ValueError("Use the launcher in the extracted GRAVEFARE ZIP.")
    for name, expected in FILES.items():
        path = directory / name
        if not path.is_file() or path.resolve() != path:
            raise ValueError("Missing or linked file: " + name)
        digest = hashlib.sha256()
        with path.open("rb") as stream:
            for block in iter(lambda: stream.read(1024 * 1024), b""):
                digest.update(block)
        if digest.hexdigest() != expected:
            raise ValueError("Incomplete or changed file: " + name)


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def end_headers(self):
        self.send_header("Cross-Origin-Opener-Policy", "same-origin")
        self.send_header("Cross-Origin-Embedder-Policy", "require-corp")
        self.send_header("Cross-Origin-Resource-Policy", "same-origin")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("Cache-Control", "no-store")
        super().end_headers()

    def do_HEAD(self):
        self._serve(False)

    def do_GET(self):
        self._serve(True)

    def _serve(self, send_body):
        host = f"{HOST}:{self.server.server_port}"
        if (self.headers.get_all("Host") != [host]
                or self.headers.get_all("Origin") not in (None, ["http://" + host])
                or self.headers.get("Sec-Fetch-Site") not in (None, "none", "same-origin")):
            self.send_error(403)
            return
        url = self.path.partition("?")[0]
        name = "index.html" if url == "/" else url.removeprefix("/")
        path = self.server.directory / name
        if (not url.startswith("/") or name not in FILES or not path.is_file()
                or path.resolve() != path):
            self.send_error(404)
            return
        try:
            with path.open("rb") as stream:
                self.send_response(200)
                self.send_header("Content-Type", MIME[path.suffix])
                self.send_header("Content-Length", str(path.stat().st_size))
                self.end_headers()
                if send_body:
                    shutil.copyfileobj(stream, self.wfile)
        except (BrokenPipeError, ConnectionResetError):
            pass


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--port", type=int, default=PORT)
    parser.add_argument("--no-browser", action="store_true")
    args = parser.parse_args()
    if not 0 <= args.port <= 65535:
        parser.error("Choose a port between 0 and 65535.")
    directory = Path(__file__).resolve().parent / "client"
    try:
        check_files(directory)
    except (OSError, ValueError) as error:
        parser.exit(1, f"{error}\n请重新完整解压。 Extract the complete ZIP again.\n")
    try:
        server = ThreadingHTTPServer((HOST, args.port), Handler)
    except OSError:
        parser.exit(1, f"端口 {args.port} 不可用。请关闭旧启动器或换用 --port 8129。\n"
                    "Port unavailable. Stop the previous launcher or try --port 8129. "
                    "A different port uses separate browser storage.\n")
    with server:
        server.directory = directory
        address = f"http://{HOST}:{server.server_port}/"
        print("冥票 / GRAVEFARE", address, flush=True)
        print("本地回顾 / Local review", address + "review.html", flush=True)
        print("保持此窗口打开，按 Ctrl+C 停止。 Keep this window open. Ctrl+C stops it.", flush=True)
        if not args.no_browser:
            webbrowser.open(address)
        try:
            server.serve_forever()
        except KeyboardInterrupt:
            pass


if __name__ == "__main__":
    main()
