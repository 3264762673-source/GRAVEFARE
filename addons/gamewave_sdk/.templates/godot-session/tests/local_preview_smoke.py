"""Exercise the generated project's preview profile with two real native clients."""
import argparse
import json
from pathlib import Path
from queue import Empty, Queue
import socket
import subprocess
import threading
import time


def run(runtime, project):
    profile = json.loads((project / ".gamewave/studio-preview.json").read_text())
    processes = []
    events = Queue()
    room = "session-preview-test"
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as sock:
        sock.bind(("127.0.0.1", 0))
        port = sock.getsockname()[1]

    def launch(user_args, *extra):
        proc = subprocess.Popen([runtime, "--headless", "--path", str(project), "--",
                                 *user_args, f"--port={port}", f"--preview-room={room}", *extra],
                                stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
        processes.append(proc)

        def drain():
            for line in proc.stdout:
                if line.startswith("GAME_PREVIEW_EVENT "):
                    events.put(json.loads(line.removeprefix("GAME_PREVIEW_EVENT ")))
                elif "ERROR:" in line:
                    print(line.rstrip(), flush=True)
        threading.Thread(target=drain, daemon=True).start()
        return proc

    def expect(kind, player=None, generation=None):
        deadline = time.monotonic() + 30
        while (left := deadline - time.monotonic()) > 0:
            try:
                event = events.get(timeout=min(left, 0.2))
            except Empty:
                if server.poll() is not None:
                    raise RuntimeError(f"server exited with {server.returncode}")
                continue
            assert event["room_id"] == room, event
            if event["event"] == kind and event.get("player") == player:
                assert event.get("client_generation") == generation, event
                return event.get("peer")
        raise AssertionError(f"missing {kind} player={player} generation={generation}")

    def client(player, generation):
        return launch(profile["client_user_args"], f"--local-user-id={player}",
                      f"--local-client-instance-id=preview-client-{generation}", f"--local-name=玩家{player}")

    try:
        server = launch(profile["server_user_args"], "--players=1")
        expect("ready")
        client(1, 101)
        first = expect("joined", 1, 101)
        second = client(2, 102)
        peer = expect("joined", 2, 102)
        assert first != peer
        second.terminate()
        second.wait(timeout=5)
        assert expect("left", 2, 102) == peer
        client(2, 103)
        expect("joined", 2, 103)
        print("PASS: server ready, two players admitted, departure and new generation")
    finally:
        for proc in reversed(processes):
            if proc.poll() is None:
                proc.kill()
            proc.wait()


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", required=True)
    parser.add_argument("--project", type=Path, required=True)
    args = parser.parse_args()
    run(args.godot, args.project)
