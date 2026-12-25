"""Verify one real local ENet admission after rendered 3D preparation."""
import argparse
import json
import os
from pathlib import Path
import re
import socket
import subprocess
import tempfile
import time

PROJECT = Path(__file__).resolve().parents[2]
PROBE = Path(__file__).with_suffix(".gd")
RESULT = re.compile(r"^SESSION_WARMUP_LIVE_RESULT checks=([1-9]\d*) failures=0$", re.M)
RECEIPT = "SESSION_WARMUP_LIVE_RECEIPT "
ERROR = re.compile(r"^\s*(?:(?:SCRIPT |SHADER )?ERROR:|WARMUP_LIVE_FAILED)", re.M)


def profile(folder):
    folder.mkdir()
    env = os.environ.copy()
    for key in ("HOME", "G2_GODOT_HOME", "APPDATA", "LOCALAPPDATA", "XDG_DATA_HOME", "XDG_CONFIG_HOME", "XDG_CACHE_HOME"):
        env[key] = str(folder)
    return env


def contents(log):
    return re.sub(r"\x1b\[[0-?]*[ -/]*[@-~]", "", log.read_text(errors="replace"))


def run(args):
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as probe:
        probe.bind(("127.0.0.1", 0))
        port = probe.getsockname()[1]
    common = ["--path", str(args.project)]
    direct = ["--", "--local-direct", f"--port={port}"]
    rendering = ["--rendering-method", args.method]
    if args.driver:
        rendering += ["--rendering-driver", args.driver]
    with tempfile.TemporaryDirectory(prefix="session-3d-") as temp:
        folder = Path(temp)
        server_log = folder / "server.log"
        client_log = folder / "client.log"
        with server_log.open("wb") as stream:
            server = subprocess.Popen(
                [args.godot, "--headless", *common, *direct, "--server"], cwd=args.project,
                env=profile(folder / "server"), stdout=stream, stderr=subprocess.STDOUT,
            )
            try:
                end = time.monotonic() + 60
                while "SESSION_SERVER_READY" not in contents(server_log):
                    if server.poll() is not None or time.monotonic() > end:
                        raise RuntimeError("Local listener failed to start")
                    time.sleep(0.1)
                with client_log.open("wb") as client_stream:
                    client = subprocess.run(
                        [args.client or args.godot, *common, *rendering, "--audio-driver", "Dummy",
                         "--resolution", "1280x720", "--max-fps", "30", "--script", str(PROBE),
                         *direct, "--local-user-id=1001", "--local-name=Warmup"],
                        env=profile(folder / "client"), cwd=args.project, timeout=90,
                        stdout=client_stream, stderr=subprocess.STDOUT,
                    )
                text = contents(client_log)
                markers = RESULT.findall(text)
                receipts = [json.loads(s[len(RECEIPT):]) for s in text.splitlines() if s.startswith(RECEIPT)]
                if (server.poll() is not None or client.returncode or ERROR.search(contents(server_log))
                        or ERROR.search(text) or len(markers) != 1 or len(receipts) != 1):
                    raise RuntimeError("Rendered local admission or marker failed")
                if receipts[0].get("rendering_method") != args.method:
                    raise RuntimeError("Requested rendering backend was not selected")
                print(RECEIPT + json.dumps(receipts[0], sort_keys=True))
                print(f"SESSION_WARMUP_LIVE_RESULT checks={markers[0]} failures=0")
            finally:
                if server.poll() is None:
                    server.terminate()
                    try:
                        server.wait(timeout=5)
                    except subprocess.TimeoutExpired:
                        server.kill()
                        server.wait()
                for log in (server_log, client_log):
                    if log.exists():
                        for line in contents(log).splitlines():
                            if ERROR.search(line) or line.startswith(("SESSION_WARMUP_LIVE_RESULT checks=0", "SCRIPT ERROR")):
                                print(line[:240])


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", required=True)
    parser.add_argument("--client", help="Optional rendered engine launcher")
    parser.add_argument("--project", type=Path, default=PROJECT)
    parser.add_argument("--method", choices=("mobile", "gl_compatibility"), default="gl_compatibility")
    parser.add_argument("--driver")
    run(parser.parse_args())
