"""Serve a single-thread phone ZIP on a private LAN for a bounded cold-entry test.

python3 tools/field/benchmark_lan.py export/Seven-H5-57.zip
On other platforms pass --address with the private IPv4 address and prefix length.
Only the nine public client files are accessible. No test autoload or account fixture.
"""

from __future__ import annotations

import argparse
import functools
import gzip
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import ipaddress
import json
import mmap
from pathlib import Path
import re
import secrets
import shutil
import subprocess
import sys
import tempfile
import time
from urllib.parse import urlsplit
import zipfile

if __package__:
    from .benchmark_web import FIXTURES, cold_operands, phone_page
    from .package_web import inspect_pack
else:
    from benchmark_web import FIXTURES, cold_operands, phone_page
    from package_web import inspect_pack

TYPES = {".html": "text/html; charset=utf-8", ".js": "application/javascript",
         ".wasm": "application/wasm", ".pck": "application/octet-stream", ".png": "image/png"}
FILES = frozenset("index." + suffix for suffix in (
    "html", "js", "wasm", "pck", "png", "icon.png", "apple-touch-icon.png",
    "audio.position.worklet.js", "audio.worklet.js"))


def private_interface(value):
    """Bind only the machine's requested private subnet, never all interfaces."""
    if not value:
        if sys.platform != "darwin":
            raise ValueError("Supply --address with your private IPv4 address and prefix length")
        def option(*args):
            return subprocess.check_output(["ipconfig", *args], text=True).strip()
        value = option("getifaddr", "en0") + "/" + option("getoption", "en0", "subnet_mask")
    interface = ipaddress.IPv4Interface(value)
    if not any(interface.network.subnet_of(ipaddress.IPv4Network(block))
               for block in ("10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16")):
        raise ValueError("The complete subnet must be a private LAN")
    if interface.ip in (interface.network.network_address, interface.network.broadcast_address):
        raise ValueError("Supply the host address and subnet mask, e.g. --address 192.168.1.10/24")
    return interface


def unpack(archive, root):
    """Use a private temporary directory. Never serve a working tree or an arbitrary ZIP."""
    with zipfile.ZipFile(archive) as src:
        if len(src.namelist()) != len(FILES) or set(src.namelist()) != FILES:
            raise ValueError("Expected exactly the nine phone client files")
        for name in FILES:
            with src.open(name) as raw, (root / name).open("xb") as out:
                shutil.copyfileobj(raw, out, 512 * 1024)
    html = (root / "index.html").read_text()
    config = re.search(r"const GODOT_CONFIG = (.+?);", html)
    if not config or "const GODOT_THREADS_ENABLED = false;" not in html or "BENCH_CACHE" in html:
        raise ValueError("Use the uninstrumented single-thread phone shell")
    sizes = json.loads(config[1])["fileSizes"]
    for name in ("index.pck", "index.wasm"):
        if sizes.get(name) != (root / name).stat().st_size:
            raise ValueError("The shell and package sizes disagree")
    pack = root / "index.pck"
    with pack.open("rb") as f, mmap.mmap(f.fileno(), 0, access=mmap.ACCESS_READ) as data:
        if any(data.find(name) >= 0 for name in (b"bench_entry.gd", b"bench_ticket.gd", b"local_approval.gd")):
            raise ValueError("Offline test clients must stay on loopback")
    print("PCK SHA-256", inspect_pack(pack), flush=True)
    for name in FILES:
        if Path(name).suffix in (".pck", ".wasm", ".js"):
            with (root / name).open("rb") as raw, gzip.open(root / (name + ".gz"), "wb", 2) as out:
                shutil.copyfileobj(raw, out, 512 * 1024)


class PhoneHandler(BaseHTTPRequestHandler):
    def __init__(self, *args, folder, subnet, route, inputs, **kwargs):
        self.folder, self.subnet, self.route, self.inputs = folder, subnet, route, inputs
        super().__init__(*args, **kwargs)

    def log_message(self, *args):
        pass

    def do_HEAD(self):
        self.do_GET(False)

    def do_GET(self, body=True):
        url = urlsplit(self.path)
        ip, port = self.server.server_address
        name = url.path.removeprefix(self.route) or "index.html"
        if (self.headers.get("Host") != f"{ip}:{port}" or ipaddress.ip_address(self.client_address[0]) not in self.subnet
                or not url.path.startswith(self.route) or name not in FILES):
            self.send_error(404)
            return
        path = self.folder / name
        content = None
        if name == "index.html" and "stock=1" not in url.query.split("&"):
            content = phone_page(path.read_text(), next(self.inputs))
        zipped = self.folder / (name + ".gz")
        use_gzip = "gzip" in (item.strip() for item in self.headers.get("Accept-Encoding", "").split(","))
        source = zipped if use_gzip and zipped.is_file() else path
        self.send_response(200)
        self.send_header("Content-Type", TYPES[path.suffix])
        if source == zipped:
            self.send_header("Content-Encoding", "gzip")
        self.send_header("Vary", "Accept-Encoding")
        self.send_header("Content-Length", str(len(content) if content is not None else source.stat().st_size))
        self.send_header("Cache-Control", "private, no-store, max-age=0")
        self.send_header("Pragma", "no-cache")
        self.send_header("Referrer-Policy", "no-referrer")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("Cross-Origin-Resource-Policy", "same-origin")
        self.end_headers()
        if body:
            try:
                if content is not None:
                    self.wfile.write(content)
                else:
                    with source.open("rb") as raw:
                        shutil.copyfileobj(raw, self.wfile, 256 * 1024)
            except (BrokenPipeError, ConnectionResetError):
                pass


def phone_handler(folder, subnet, route):
    return functools.partial(PhoneHandler, folder=folder, subnet=subnet, route=route, inputs=cold_operands())


def serve(folder, interface, seconds, qr=None, port=0, route=None):
    route = route or "/" + secrets.token_urlsafe(12) + "/"
    handler = phone_handler(folder, interface.network, route)
    with ThreadingHTTPServer((str(interface.ip), port), handler) as server:
        url = f"http://{interface.ip}:{server.server_port}{route}"
        if qr:
            subprocess.run(["swift", str(FIXTURES / "qr.swift"), url, str(qr)], check=True)
        end = time.time() + seconds
        print("Cold entry", url, "\nStock", url + "?stock=1",
              "\nUntil", time.strftime("%F %T %Z", time.localtime(end)), flush=True)
        server.timeout = 1
        try:
            while time.time() < end:
                server.handle_request()
        except KeyboardInterrupt:
            pass


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive", type=Path)
    parser.add_argument("--address", help="LAN address with mask. Defaults to en0 on macOS")
    parser.add_argument("--qr", type=Path, help="Write and verify a PNG using Core Image on macOS")
    parser.add_argument("--minutes", type=int, default=240)
    args = parser.parse_args()
    if not 1 <= args.minutes <= 240:
        parser.error("Choose a duration from 1 to 240 minutes")
    if args.qr and (sys.platform != "darwin" or args.qr.suffix.lower() != ".png"):
        parser.error("QR generation requires a PNG path on macOS")
    interface = private_interface(args.address)
    with tempfile.TemporaryDirectory(prefix="greyline-phone-") as name:
        root = Path(name)
        unpack(args.archive, root)
        serve(root, interface, 60 * args.minutes, args.qr)


if __name__ == "__main__":
    main()
