"""Exercise continuous membership through real Godot processes and ENet."""

import argparse
import asyncio
import json
import math
import os
from pathlib import Path
import re
import shutil
import socket
import tempfile
import time

PROJECT = Path(__file__).resolve().parents[1]
PROJECT_TOKENS = re.compile(r'"(?:\\[\s\S]|[^"\\])*"|;[^\n]*|[\[\]{}()\n]')
PROFILE_SETTINGS = {"application/config/use_custom_user_dir", "application/config/custom_user_dir_name"}
CUSTOM_OVERRIDE = "application/config/project_settings_override"


def project_entries(settings):
    """Split settings at top-level newlines, including multiline Variant values."""
    start = depth = 0
    for match in PROJECT_TOKENS.finditer(settings):
        token = match.group()
        if token in ("[", "{", "("):
            depth += 1
        elif token in ("]", "}", ")"):
            depth -= 1
        elif token == "\n" and depth == 0:
            yield settings[start:match.end()]
            start = match.end()
    if start < len(settings):
        yield settings[start:]


def stage_custom_override(value, project, profile):
    literal = PROJECT_TOKENS.match(value.lstrip().removeprefix("&"))
    if literal is None or not literal.group().startswith('"'):
        raise ValueError("Expected a quoted project settings override path")
    prefix = value.index('"')
    location = json.loads(literal.group(), strict=False).replace("\\", "/")
    if not location:
        return value
    relative = location.removeprefix("res://")
    if "://" in relative:
        raise ValueError("Project settings override must be a file in the source project")
    source = (PROJECT / relative).resolve()
    if not source.is_relative_to(PROJECT.resolve()):
        raise ValueError("Project settings override must be a file in the source project")
    # Godot ignores missing override files. Snapshot their absence too so a
    # file created later cannot be loaded through a link to the source project.
    staged_path = ""
    if source.is_file():
        with tempfile.NamedTemporaryFile(mode="w", prefix="profile-override-", suffix=".cfg",
                                         dir=project, delete=False, encoding="utf-8") as staged:
            staged.write(configure_profile(source.read_text(), profile))
        staged_path = "res://" + Path(staged.name).name
    return value[:prefix] + json.dumps(staged_path) + value[prefix + len(literal.group()):]


def configure_profile(settings, profile, project=None):
    section = ""
    entries = []
    for entry in project_entries(settings):
        header = entry.lstrip()
        if header.startswith("["):
            section = header[1:header.index("]")].strip()
        key, separator, value = entry.partition("=")
        if separator:
            name = key.strip().strip('"')
            if section:
                name = f"{section}/{name}"
            # Godot's feature-specific overrides take priority over the base key.
            base = name.partition(".")[0]
            if base in PROFILE_SETTINGS:
                continue
            # Repoint each candidate and let Godot keep its feature precedence.
            if base == CUSTOM_OVERRIDE and project is not None:
                entry = key + separator + stage_custom_override(value, project, profile)
        entries.append(entry)
    # Godot permits reopening the application section.
    return "".join(entries) + (
        '\n[application]\nconfig/use_custom_user_dir=true\n'
        f'config/custom_user_dir_name={json.dumps(profile)}\n'
    )


def checkpoint_allowance(intervals, first, last):
    """Periodic checkpoints possible between an account's first and last write request,
    per (start time, interval) configuration segment."""
    allowance = 0
    for index, (start, interval) in enumerate(intervals):
        stop = intervals[index + 1][0] if index + 1 < len(intervals) else float("inf")
        overlap = min(stop, last) - max(start, first)
        if overlap >= 0:
            # +1 tolerates the offset between a visit and the shared checkpoint timer.
            allowance += math.ceil(overlap / interval) + 1
    return allowance


def check_write_rate(storage, intervals, seeded_visits):
    """Fail when an account sends more Storage writes than entry, departure and the
    periodic checkpoint interval allow while it is active. Catches a game that saves
    every frame or on every small change; important values belong in Player Store
    updates at events."""
    requests = storage.write_requests()
    assert requests, "storage smoke must observe write requests"
    summary = {}
    for key, times in requests.items():
        entries = ((storage.value(key) or {}).get("visits") or 0) - seeded_visits.get(key, 0)
        limit = 2 * max(entries, 0) + checkpoint_allowance(intervals, min(times), max(times))
        assert len(times) <= limit, f"{key}: {len(times)} write requests exceed {limit} (entries={entries})"
        summary[key] = f"{len(times)}/{limit}"
    print(f"PASS: write requests per account stay within entry, departure and checkpoint bounds {summary}", flush=True)


class Process:
    def __init__(self, name, process, path, expected_profile):
        self.name, self.process = name, process
        self.lines, self.latest = [], {}
        self.profile = ""
        self.expected_profile = Path(expected_profile).parts if expected_profile else ()
        self.log = path.open("w")
        self.reader = asyncio.create_task(self.read())

    async def read(self):
        while raw := await self.process.stdout.readline():
            line = raw.decode(errors="replace").strip()
            self.lines.append(line)
            self.log.write(line + "\n")
            self.log.flush()
            if line.startswith("SESSION_PROFILE "):
                self.profile = line.removeprefix("SESSION_PROFILE ")
            if "SESSION_SAMPLE " in line:
                self.latest = json.loads(line.split("SESSION_SAMPLE ", 1)[1])

    def check(self):
        if self.process.returncode is not None or any("ERROR:" in s or "SCRIPT ERROR" in s for s in self.lines):
            raise AssertionError(self.name + ":\n" + "\n".join(self.lines[-30:]))
        if self.expected_profile and self.profile:
            actual = Path(self.profile).parts
            assert actual[-len(self.expected_profile):] == self.expected_profile, (
                f"{self.name}: unexpected Godot user directory {self.profile}"
            )

    async def stop(self):
        if self.process.returncode is None:
            self.process.terminate()
        await self.process.wait()
        await self.reader
        self.log.close()


async def run(godot, with_storage=False, with_config=False, server_pack=None, rendered_entry=False, rendered_preview=False):
    if (rendered_entry or rendered_preview) and (with_storage or with_config or server_pack):
        raise ValueError("Run the rendered entry test separately from storage, config and server pack checks")
    if server_pack and (with_storage or with_config):
        raise ValueError("Exported-server smoke uses local defaults; run HTTP fixtures against source separately")
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as sock:
        sock.bind(("127.0.0.1", 0))
        port = sock.getsockname()[1]
    logs = Path(tempfile.mkdtemp(prefix="godot-session-smoke-"))
    processes = []
    profiles = tempfile.TemporaryDirectory(prefix="godot-session-profiles-")
    config_file = Path(profiles.name) / "config.json"

    def configure(revision, title, notices, interval):
        stage = config_file.with_suffix(".tmp")
        stage.write_text(json.dumps({"contract_version": "1", "revision": str(revision), "values": {
            "session_title": title, "notice_history_limit": notices, "checkpoint_interval_seconds": interval,
        }}))
        stage.replace(config_file)

    if with_config:
        configure(1, "Fixture session", 3, 60)
    # (start time, checkpoint interval) segments; the template default is 30 seconds.
    intervals = [(time.monotonic(), 60 if with_config else 30)]
    storage = None
    if with_storage:
        from storage_fixture import StorageFixture
        storage = StorageFixture(Path(profiles.name))
        storage.seed("user_1001", 2, [23, 45])

    async def launch(name, *args):
        # Each simulated player gets its own application profile. All processes
        # still use the same game assets, server port and authoritative world.
        project = Path(profiles.name) / name
        project.mkdir()
        pack_arguments = []
        display = ["--headless"]
        script = "res://tests/session_driver.gd"
        if name == "entry":
            display = ["--rendering-method", "gl_compatibility", "--audio-driver", "Dummy", "--max-fps", "60"]
            script = "res://tests/first_playable_frame_test.gd"
        if name == "server" and server_pack:
            shutil.copytree(PROJECT / "addons/webrtc_native", project / "addons/webrtc_native")
            pack_arguments = ["--main-pack", str(server_pack.resolve())]
            script = str(PROJECT / "tests/session_driver.gd")
            args = (*args, "--require-server-pack")
        for source in ([] if pack_arguments else PROJECT.iterdir()):
            if source.name in ("project.godot", "override.cfg"):
                continue
            if source.name == ".godot":
                shutil.copytree(source, project / source.name)
            else:
                (project / source.name).symlink_to(source.resolve(), target_is_directory=source.is_dir())
        profile = None
        if not pack_arguments:
            profile = f"gamewave-sdk-tests/{logs.name}/{name}"
            settings = configure_profile((PROJECT / "project.godot").read_text(), profile, project)
            if storage:
                settings += (
                    f'\n[platform_sdk]\nbase_url={json.dumps(storage.url)}\n'
                    f'gamewave_cli_path={json.dumps(str(storage.cli))}\n'
                )
            (project / "project.godot").write_text(settings)
            # Godot loads this after project.godot when overrides are enabled.
            override = PROJECT / "override.cfg"
            if override.is_file():
                (project / override.name).write_text(configure_profile(override.read_text(), profile, project))
        proc = await asyncio.create_subprocess_exec(
            godot, *display, "--path", str(project), *pack_arguments,
            "--script", script, "--", f"--port={port}", *args,
            stdout=asyncio.subprocess.PIPE, stderr=asyncio.subprocess.STDOUT,
        )
        observer = Process(name, proc, logs / (name + ".log"), profile)
        processes.append(observer)
        return observer

    async def until(label, predicate, timeout=20):
        deadline = asyncio.get_running_loop().time() + timeout
        while asyncio.get_running_loop().time() < deadline:
            for proc in processes:
                proc.check()
            if predicate():
                print("PASS: " + label, flush=True)
                return
            await asyncio.sleep(0.05)
        raise AssertionError(label + ": " + str({p.name: p.latest for p in processes}))

    def ready(proc, count):
        return proc.latest.get("state") == "READY" and proc.latest.get("count") == count and proc.latest.get("entities") == count

    try:
        server_args = ["--server", "--local-direct"]
        if with_config:
            server_args.append(f"--config-file={config_file}")
        server = await launch("server", *server_args)
        await until("server listener ready", lambda: any("SESSION_SERVER_READY" in s for s in server.lines))
        if rendered_entry or rendered_preview:
            extra = ["--gw-preview=attempt/instance"] if rendered_preview else []
            entry = await launch("entry", "--local-direct", "--local-name=Alice", "--local-user-id=1001", *extra)
            await until("one first playable frame after host and settings unblock input",
                        lambda: "SESSION_PLAYABLE_FRAME_OK" in entry.lines, timeout=30)
            return
        alice = await launch("alice", "--local-direct", "--local-name=Alice", "--local-user-id=1001")
        await until("first player ready without waiting for others", lambda: ready(alice, 1))
        if server_pack:
            # The authoring manifest is deliberately excluded from published
            # packs. Local mode has no managed runtime configuration provider.
            assert alice.latest.get("config_revision") == ""
            assert any("SESSION_EXPORTED_SERVER_ISOLATED" in line for line in server.lines)
            print("PASS: exported server has no source manifest/theme/UI fallback", flush=True)
        else:
            await until("admitted client reads server configuration without owner authority", lambda: alice.latest.get("config_revision") == ("1" if with_config else "0"))
        if with_config:
            assert alice.latest["session_title"] == "Fixture session" and alice.latest["hud_title"] == "Fixture session"
            if storage:
                await until("initial progress loaded", lambda: alice.latest.get("progress") == "loaded")
                unchanged = storage.server_writes(storage.PLAYER_STORE)
                await asyncio.sleep(1.2)
                assert storage.server_writes(storage.PLAYER_STORE) == unchanged, "60-second interval must not checkpoint after 1.2 seconds"
            intervals.append((time.monotonic(), 1))
            configure(2, "Live session", 2, 1)
            await until("server watch pushes a complete hot revision and client HUD applies get_value", lambda: alice.latest.get("config_revision") == "2" and alice.latest.get("hud_title") == "Live session" and alice.latest.get("notice_history_limit") == 2 and alice.latest.get("checkpoint_interval_seconds") == 1)
            if storage:
                await until("hot server parameter shortens the actual checkpoint interval", lambda: storage.server_writes(storage.PLAYER_STORE) > unchanged)
        if storage:
            await until("stored world coordinates restore through actual SDK HTTP and ENet", lambda: alice.latest.get("position") == [23, 45])
            assert storage.value("user_1001")["visits"] == 3
        bob = await launch("bob", "--local-direct", "--cycle", "--local-name=Bob", "--local-user-id=1002")
        await until("late join is visible to both players", lambda: ready(alice, 2) and ready(bob, 2))
        if with_config:
            await until("late join receives the latest complete configuration", lambda: bob.latest.get("config_revision") == "2" and bob.latest.get("hud_title") == "Live session")
        await until("departure removes entity and decrements online count", lambda: ready(alice, 1) and bob.latest.get("state") == "OFFLINE" and bob.latest.get("count") == 0 and bob.latest.get("entities") == 0)
        assert bob.latest["config_revision"] == "" and bob.latest["session_title"] is None, "leave clears the read view immediately"
        await until("same client can rejoin", lambda: ready(alice, 2) and ready(bob, 2) and bob.latest.get("rejoined"))
        if with_config:
            await until("reentry reads the current revision under a fresh activation", lambda: bob.latest.get("config_revision") == "2")
        assert bob.latest["failure_events"] == 0, bob.latest
        notices = [json.loads(line.removeprefix("SESSION_NOTICE ")) for line in alice.lines if line.startswith("SESSION_NOTICE ")]
        assert notices == [{"name": "Bob", "action": "joined"}, {"name": "Bob", "action": "left"}, {"name": "Bob", "action": "joined"}], notices
        print("PASS: authoritative names announce join, leave and rejoin exactly once", flush=True)
        if storage:
            await until("stable account visit count survives leave and rejoin", lambda: (storage.value("user_1002") or {}).get("visits") == 2)
        others = [await launch(f"extra-{i}", "--local-direct") for i in range(3)]
        await until("five players join without the old four-player game limit", lambda: all(ready(p, 5) for p in [alice, bob, *others]))
        actual_profiles = [p.profile for p in processes]
        assert all(actual_profiles) and len(set(actual_profiles)) == len(actual_profiles), actual_profiles
        print("PASS: concurrent processes use distinct application profiles", flush=True)
        for index, extra in enumerate(others):
            await extra.stop()
            processes.remove(extra)
            # Process termination sends no graceful leave. ENet's default peer
            # timeout can reach 30 seconds; allow that plus observation margin.
            await until("membership converges after an extra player disconnects", lambda: ready(alice, 4 - index), timeout=40)
        # Unexpected disconnects must remove admitted membership as well.
        await bob.stop()
        processes.remove(bob)
        await until("disconnect decrements count", lambda: ready(alice, 1), timeout=40)
        await alice.stop()
        processes.remove(alice)
        await until("empty runtime remains alive", lambda: server.latest.get("entities") == 0, timeout=40)
        if storage:
            alice_again = await launch("alice-again", "--local-direct", "--local-name=Alice", "--local-user-id=1001")
            await until("fresh client restores persisted account after reconnect", lambda: ready(alice_again, 1) and alice_again.latest.get("position") == [23, 45] and storage.value("user_1001")["visits"] == 4)
            await alice_again.stop()
            processes.remove(alice_again)
            await until("storage-enabled empty runtime remains alive", lambda: server.latest.get("entities") == 0, timeout=40)
        charlie = await launch("charlie", "--local-direct", "--leave-only")
        await until("new player joins the previously empty runtime", lambda: ready(charlie, 1))
        await until("last player can leave through GameSession", lambda: charlie.latest.get("state") == "OFFLINE" and charlie.latest.get("count") == 0 and server.latest.get("entities") == 0)
        assert charlie.latest["failure_events"] == 0, charlie.latest
        if storage:
            check_write_rate(storage, intervals, {"user_1001": 2})
        print(f"SESSION_SMOKE_RESULT passed logs={logs}")
    finally:
        for process in processes:
            await process.stop()
        if storage:
            storage.close()
        profiles.cleanup()
        print(f"Logs: {logs}", flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", default=os.environ.get("GODOT_BIN", "godot"))
    parser.add_argument("--storage-fixture", action="store_true", help="Exercise real SDK HTTP with an isolated loopback Storage fixture")
    parser.add_argument("--config-fixture", action="store_true", help="Exercise server read/watch and SDK replication with controlled revisions")
    parser.add_argument("--server-pack", type=Path, help="Run the actual exported server without game source fallback")
    rendered = parser.add_mutually_exclusive_group()
    rendered.add_argument("--rendered-preview", action="store_true", help="Verify a suspended preview before the rendered ENet join")
    rendered.add_argument("--rendered-entry", action="store_true", help="Only test first playable frame timing with a drawable client window")
    args = parser.parse_args()
    asyncio.run(run(args.godot, args.storage_fixture, args.config_fixture, args.server_pack, args.rendered_entry, args.rendered_preview))
