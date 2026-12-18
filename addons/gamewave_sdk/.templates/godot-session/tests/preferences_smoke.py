"""Actual template + ENet + Storage HTTP: account settings on fresh device caches."""
import argparse
import asyncio
import json
from pathlib import Path
import shutil
import socket
import tempfile

from session_smoke import Process, PROJECT
from storage_fixture import StorageFixture


async def run(godot):
    logs = Path(tempfile.mkdtemp(prefix="preferences-smoke-"))
    with tempfile.TemporaryDirectory(prefix="preferences-profiles-") as directory:
        profiles = Path(directory)
        storage = StorageFixture(profiles)
        processes = []
        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as sock:
            sock.bind(("127.0.0.1", 0))
            port = sock.getsockname()[1]
        store = "player_preferences"
        with storage.lock:
            storage.records[(store, "user_1001")] = {
                "found": True, "deleted": False, "revision": "1",
                "value": {"schema_version": 1, "keys": {}, "volume": {"Unused": 0.82}, "mute": {}},
            }

        async def launch(name, *args):
            project = profiles / name
            project.mkdir()
            for source in PROJECT.iterdir():
                if source.name == "project.godot":
                    continue
                if source.name == ".godot":
                    shutil.copytree(source, project / source.name)
                else:
                    (project / source.name).symlink_to(source.resolve(), target_is_directory=source.is_dir())
            settings = (PROJECT / "project.godot").read_text().replace(
                "[application]", "[application]\nconfig/use_custom_user_dir=true\n"
                f"config/custom_user_dir_name={json.dumps(str(profiles / (name + '-data')))}", 1)
            settings = settings.replace("[platform_sdk]", f"[platform_sdk]\nbase_url={json.dumps(storage.url)}\ngamewave_cli_path={json.dumps(str(storage.cli))}")
            (project / "project.godot").write_text(settings)
            process = await asyncio.create_subprocess_exec(
                godot, "--headless", "--path", str(project), "--script", "res://tests/session_driver.gd",
                "--", f"--port={port}", "--local-direct", "--preferences-fixture", *args,
                stdout=asyncio.subprocess.PIPE, stderr=asyncio.subprocess.STDOUT)
            observer = Process(name, process, logs / (name + ".log"))
            processes.append(observer)
            return observer

        async def until(label, predicate, timeout=30):
            deadline = asyncio.get_running_loop().time() + timeout
            while asyncio.get_running_loop().time() < deadline:
                for process in processes:
                    process.check()
                if predicate():
                    print("PASS: " + label, flush=True)
                    return
                await asyncio.sleep(0.05)
            raise AssertionError(label + ": " + str({p.name: p.latest for p in processes}))

        def synced(process, volume, muted, changed):
            value = process.latest
            return value.get("state") == "READY" and value.get("preferences_sync") == "" and abs(value.get("preferences_volume", -1) - volume) < 0.001 and value.get("preferences_muted") == muted and value.get("preferences_key_changed") == changed

        try:
            server = await launch("server", "--server")
            await until("template server starts", lambda: any("SESSION_SERVER_READY" in line for line in server.lines))
            editor = await launch("device-one", "--local-user-id=1001", "--preferences-edit")
            await until("audio and rebinding commit through actual RPC and HTTP", lambda: synced(editor, 0.31, True, True) and (storage.value("user_1001", store) or {}).get("volume", {}).get("Master") == 0.31)
            assert storage.value("user_1001", store)["volume"]["Unused"] == 0.82
            reader = await launch("device-two", "--local-user-id=1001")
            await until("fresh device restores the same account settings", lambda: synced(reader, 0.31, True, True))
            other = await launch("other-account", "--local-user-id=1002")
            await until("another account retains its own defaults", lambda: synced(other, 1.0, False, False))
            resetter = await launch("device-three", "--local-user-id=1001", "--preferences-reset")
            await until("reset removes cloud overrides while preserving unknown buses", lambda: synced(resetter, 1.0, False, False) and storage.value("user_1001", store)["volume"] == {"Unused": 0.82} and not storage.value("user_1001", store)["keys"] and not storage.value("user_1001", store)["mute"])
            final = await launch("device-four", "--local-user-id=1001")
            await until("another fresh cache restores cloud defaults", lambda: synced(final, 1.0, False, False))
            print("PREFERENCES_SMOKE_OK logs=" + str(logs), flush=True)
        finally:
            for process in reversed(processes):
                await process.stop()
            storage.close()


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", default="godot")
    args = parser.parse_args()
    asyncio.run(run(args.godot))
