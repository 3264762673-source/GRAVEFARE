"""Run the optional touch example against a real local session server."""
import argparse
import os
from pathlib import Path
import re
import shutil
import socket
import subprocess
import sys
import tempfile
import time

PROJECT = Path(__file__).resolve().parents[1]
PLAYER_INPUT = Path(".godot/gamewave/player_input")
sys.path.insert(0, str(PROJECT / "tools"))

from godot_import import import_project, run_godot
from init_project import materialize
from setup_touch_demo import setup


def _prepare_player_input(project):
    installed = PROJECT / PLAYER_INPUT
    if (installed / "provider.gd").is_file():
        shutil.copytree(installed, project / PLAYER_INPUT)
        return
    fixture = PROJECT.parent.parent / "tools/install_player_input_test_runtime.py"
    if PROJECT.parent.name == "templates" and fixture.is_file():
        subprocess.run([sys.executable, str(fixture), "--project", str(project)], check=True)
        return
    raise RuntimeError("Initialize the source project with a compatible GameWave CLI to install its editor input provider.")


def run(godot):
    with tempfile.TemporaryDirectory(prefix="touch-controls-project-") as directory:
        project = Path(directory) / "game"
        materialize(project)
        _prepare_player_input(project)
        # Setup may already have run in the source; discard only the copied backup.
        (project / ".gamewave/touch-demo-project.godot.bak").unlink(missing_ok=True)
        setup(project)
        subprocess.run(["bash", str(project / "tools/install_webrtc_native.sh")], check=True)
        import_project(godot, project)
        run_godot(godot, project, "--script", "res://addons/gamewave_sdk/simulation/editor/generate_catalog.gd")
        _run_session(godot, project)


def _run_session(godot, project):
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as sock:
        sock.bind(("127.0.0.1", 0))
        port = sock.getsockname()[1]
    logs = Path(tempfile.mkdtemp(prefix="touch-controls-smoke-"))
    base = [godot, "--headless", "--path", str(project)]
    processes = []
    try:
        with (logs / "server.log").open("w+") as server_log, (logs / "client.log").open("w+") as client_log:
            server = subprocess.Popen(base + ["res://examples/touch_controls/Main.tscn", "--", "--server", "--local-direct", f"--port={port}"], stdout=server_log, stderr=subprocess.STDOUT)
            processes.append(server)
            deadline = time.monotonic() + 15
            while time.monotonic() < deadline:
                if "TOUCH_DEMO_SERVER_READY" in (logs / "server.log").read_text(): break
                if server.poll() is not None: raise AssertionError("Server exited before listening")
                time.sleep(0.05)
            else: raise AssertionError("Server listener timed out")
            client = subprocess.Popen(base + ["--script", "res://tests/touch_controls_test.gd", "--", "--local-direct", f"--port={port}", "--local-user-id=4011", "--local-name=TouchTest"], stdout=client_log, stderr=subprocess.STDOUT)
            processes.append(client)
            code = client.wait(timeout=50)
            client_log.flush()
            output = (logs / "client.log").read_text()
            assert code == 0 and re.search(r"TOUCH_CONTROLS_RESULT checks=\d+ failures=0", output), output
            for log in logs.glob("*.log"):
                assert not re.search(r"SCRIPT ERROR|^ERROR:", log.read_text(), re.M), log.read_text()
            print(f"TOUCH_CONTROLS_SMOKE passed logs={logs}")
    finally:
        for process in reversed(processes):
            if process.poll() is None: process.terminate()
            try: process.wait(timeout=5)
            except subprocess.TimeoutExpired:
                process.kill()
                process.wait()
        print(f"Logs: {logs}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", default=os.environ.get("GODOT_BIN", "godot"))
    run(parser.parse_args().godot)
