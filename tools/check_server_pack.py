"""Check a locally exported Server Pack without game source fallback.

Cloud-built Server PCK validation belongs in the hosted Linux environment; Mac
developers do not need to download and boot them locally.
"""

import argparse
import json
import os
from pathlib import Path
import re
import shutil
import socket
import subprocess
import tempfile


INVENTORY = '''extends SceneTree
func _initialize() -> void:
    if not ProjectSettings.load_resource_pack(OS.get_cmdline_user_args()[0]):
        quit(1)
        return
    var extensions := "res://.godot/extension_list.cfg"
    var host_dependency := "/opt/godot/addons/webrtc_native/webrtc_native.gdextension"
    if FileAccess.file_exists(extensions):
        for entry in FileAccess.get_file_as_string(extensions).split("\\n"):
            if entry.strip_edges() != host_dependency:
                continue
            if OS.get_name() != "Linux" or not FileAccess.file_exists(host_dependency):
                push_error("SERVER_PACK_ENVIRONMENT_MISMATCH: This PCK requires the Linux Runtime Host dependency at "
                    + host_dependency + ". Cloud-built Server PCKs do not need Mac local startup checks. "
                    + "Validate this artifact in the hosted Linux environment; use gamewave dev for local source debugging. "
                    + "Server startup was not checked. Do not rewrite the pack or install Docker for this local check.")
                quit(1)
                return
    _walk("res://")
    print("SERVER_PACK_INVENTORY_OK")
    quit()
func _walk(path: String) -> void:
    var directory := DirAccess.open(path)
    if directory == null:
        push_error("Cannot inspect " + path)
        return
    directory.include_hidden = true
    for file in directory.get_files():
        print("SERVER_PACK_FILE " + path.path_join(file).trim_prefix("res://"))
    for folder in directory.get_directories():
        _walk(path.path_join(folder))
'''

STARTUP = '''extends SceneTree
var _server: SessionServer
var _finished := false
func _initialize() -> void:
    node_added.connect(_observe)
    _run.call_deferred()
func _run() -> void:
    if not OS.has_feature("dedicated_server") or not str(ProjectSettings.get_setting_with_override("gui/theme/custom")).is_empty():
        push_error("Server Pack must use dedicated_server with no client project theme")
        quit(1)
        return
    var packed := load(ProjectSettings.get_setting_with_override("application/run/main_scene")) as PackedScene
    if packed == null:
        push_error("Server main scene failed to load")
        quit(1)
        return
    var scene := packed.instantiate()
    root.add_child(scene)
    current_scene = scene
func _observe(node: Node) -> void:
    if node is SessionServer:
        _server = node
        _server.listening.connect(_ready_to_stop, CONNECT_ONE_SHOT)
        _server.failed.connect(func(result: SessionResult) -> void:
            push_error("Server startup failed: " + result.code)
            quit(1))
func _ready_to_stop() -> void:
    if _finished: return
    _finished = true
    # Let deferred scene initialization run before retiring the local listener.
    await process_frame
    await process_frame
    _server.stop()
    current_scene.queue_free()
    await process_frame
    print("SERVER_PACK_STARTUP_OK")
    quit()
'''


def client_directories(project):
    policy = json.loads((project / "tools/server_resources.json").read_text())
    directories = policy["client_only_directories"]
    if not isinstance(directories, list) or not directories:
        raise ValueError("client_only_directories must be a nonempty list of project-relative directories")
    for name in directories:
        if (not isinstance(name, str) or not name.endswith("/") or name.startswith("/")
                or any(part in ("", ".", "..") for part in name[:-1].split("/"))
                or any(char in name for char in "\\:*?[]")):
            raise ValueError(f"Invalid client-only directory: {name!r}")
    return directories


def forbidden_imports(project, directories):
    """Include imported payloads whose source lives in a client-only directory."""
    result = set()
    for name in directories:
        for sidecar in (project / name).rglob("*.import"):
            result.update(re.findall(r'"res://(\.godot/imported/[^"\n]+)"', sidecar.read_text()))
    return result


def validate_inventory(files, directories, imported):
    if "project.binary" not in files:
        raise ValueError("Exported pack has no project.binary")
    leaked = sorted(name for name in files if any(name.startswith(root) for root in directories) or name in imported)
    if leaked:
        raise ValueError("Client-only resources in Server Pack: " + ", ".join(leaked[:20]))


def run_checked(command, marker, cwd):
    result = subprocess.run(command, cwd=cwd, capture_output=True, text=True, timeout=90)
    output = re.sub(r"\x1b\[[0-?]*[ -/]*[@-~]", "", result.stdout + result.stderr)
    if result.returncode or marker not in output.splitlines() or re.search(r"(?m)^\s*(?:SCRIPT |SHADER )?ERROR:", output):
        raise RuntimeError("Server Pack validation failed:\n" + output)
    return output


def check_server_pack(project, pack, godot):
    project, pack = Path(project).resolve(), Path(pack).resolve()
    directories = client_directories(project)
    imported = forbidden_imports(project, directories)
    with tempfile.TemporaryDirectory(prefix="world-server-check-") as temp:
        root = Path(temp)
        inspector, runtime = root / "inspector", root / "runtime"
        inspector.mkdir()
        runtime.mkdir()
        (inspector / "project.godot").write_text("config_version=5\n")
        inventory_script = inspector / "inventory.gd"
        inventory_script.write_text(INVENTORY)
        output = run_checked([godot, "--headless", "--path", str(inspector), "--script",
                              str(inventory_script), "--", str(pack)], "SERVER_PACK_INVENTORY_OK", root)
        files = {line.removeprefix("SERVER_PACK_FILE ") for line in output.splitlines() if line.startswith("SERVER_PACK_FILE ")}
        validate_inventory(files, directories, imported)
        # Runtime Host also supplies this dependency outside the PCK. Never copy
        # game source or its import cache into the isolated startup directory.
        native = project / "addons/webrtc_native"
        if native.is_dir():
            shutil.copytree(native, runtime / "addons/webrtc_native")
        startup_script = root / "startup.gd"
        startup_script.write_text(STARTUP)
        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as sock:
            sock.bind(("127.0.0.1", 0))
            port = sock.getsockname()[1]
        run_checked([godot, "--headless", "--path", str(runtime), "--main-pack", str(pack),
                     "--script", str(startup_script), "--", "--server", "--local-direct", f"--port={port}"],
                    "SERVER_PACK_STARTUP_OK", runtime)
    print(f"Server Pack checked: {len(files)} entries; client-only directories absent; local listener started and stopped.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("pack", type=Path)
    parser.add_argument("--godot", default=os.environ.get("GODOT_BIN", "godot"))
    args = parser.parse_args()
    try:
        check_server_pack(Path(__file__).resolve().parents[1], args.pack, args.godot)
    except (OSError, ValueError, KeyError, TypeError, RuntimeError, subprocess.SubprocessError) as error:
        parser.exit(1, f"Server Pack rejected: {error}\n")


if __name__ == "__main__":
    main()
