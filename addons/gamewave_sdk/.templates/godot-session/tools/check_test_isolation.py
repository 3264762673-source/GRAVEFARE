"""Reject development test resources and configuration in an actual release PCK.

The inspector mounts the pack in an empty project before running any game code.
Effective settings and the real entry's resource dependencies are then loaded
in another isolated process. Game startup and admission remain the existing
client/server pack checks' responsibility.
"""

import argparse
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile


TEST_ROOTS = ("addons/gamewave_test_tools/", "addons/gamewave_sdk/net_impairment/", "tests/")
FORBIDDEN_ROOTS = (*TEST_ROOTS, "tmp/", ".gamewave/", "tools/")
MARKER = "TEST_ISOLATION_RESULT "

INVENTORY = '''extends SceneTree
func _initialize() -> void:
    if not ProjectSettings.load_resource_pack(OS.get_cmdline_user_args()[0], false):
        push_error("Cannot mount release pack")
        quit(1)
        return
    var files: Array[String] = []
    _walk("res://", files)
    print("TEST_ISOLATION_RESULT " + JSON.stringify({"files": files}))
    quit()
func _walk(path: String, files: Array[String]) -> void:
    var directory := DirAccess.open(path)
    if directory == null:
        push_error("Cannot inspect " + path)
        return
    directory.include_hidden = true
    for file: String in directory.get_files(): files.append(path.path_join(file).trim_prefix("res://"))
    for folder: String in directory.get_directories(): _walk(path.path_join(folder), files)
'''

SETTINGS = '''extends SceneTree
func _init() -> void:
    for property: Dictionary in ProjectSettings.get_property_list():
        var name: String = str(property.name)
        if name.begins_with("application/config/use_custom_user_dir.") or name.begins_with("application/config/custom_user_dir_name."):
            ProjectSettings.set_setting(name, null)
    ProjectSettings.set_setting("application/config/use_custom_user_dir", true)
    ProjectSettings.set_setting("application/config/custom_user_dir_name", OS.get_cmdline_user_args()[0])
func _initialize() -> void:
    var paths: Array[String] = []
    paths.append(str(ProjectSettings.get_setting("application/run/main_scene", "")))
    for property: Dictionary in ProjectSettings.get_property_list():
        var name: String = str(property.name)
        if name.begins_with("autoload/"):
            var autoload_path := str(ProjectSettings.get_setting(name)).trim_prefix("*")
            paths.append(autoload_path)
            var resource := ResourceLoader.load(autoload_path)
            if not resource is PackedScene and not (resource is Script and resource.can_instantiate() and (resource.get_instance_base_type() == "Node" or ClassDB.is_parent_class(resource.get_instance_base_type(), "Node"))):
                push_error("Release Autoload must load as a Node script or scene")
                quit(1)
                return
    for record: Dictionary in ProjectSettings.get_global_class_list(): paths.append(str(record.path))
    var resolved: Array[String] = []
    for path: String in paths:
        path = path.trim_prefix("*")
        if path.begins_with("uid://"):
            var id := ResourceUID.text_to_id(path)
            if ResourceUID.has_id(id): path = ResourceUID.get_id_path(id)
        resolved.append(path)
    var entry := str(ProjectSettings.get_setting("application/run/main_scene", ""))
    if entry.is_empty() or not ResourceLoader.load(entry) is PackedScene:
        push_error("Release main scene must load without test resources")
        quit(1)
        return
    print("TEST_ISOLATION_RESULT " + JSON.stringify({"paths": resolved}))
    quit()
'''


def forbidden(path):
    path = path.removeprefix("*").removeprefix("res://")
    return any(path == root[:-1] or path.startswith(root) for root in FORBIDDEN_ROOTS)


def strip_test_material(project):
    """Remove known test-only roots from the builder's private, disposable copy."""
    project = Path(project).resolve()
    for root in TEST_ROOTS:
        path = project / root
        if path.is_symlink():
            path.unlink()
        elif path.is_dir():
            shutil.rmtree(path)
        elif path.exists():
            path.unlink()


def imported_test_payloads(project):
    """Retain source-to-import mappings so renamed engine payloads are checked."""
    imported = set()
    for root in FORBIDDEN_ROOTS:
        for sidecar in (Path(project) / root).rglob("*.import"):
            imported.update(re.findall(r'"res://(\.godot/imported/[^"\n]+)"', sidecar.read_text()))
    return imported


def validate_inventory(files, imported=(), require_project=True):
    if not isinstance(files, list) or not all(isinstance(path, str) for path in files) or (require_project and "project.binary" not in files):
        raise ValueError("Invalid or incomplete release pack inventory")
    leaked = [path for path in files if forbidden(path) or path in imported]
    if leaked:
        raise ValueError("Test-only resources in release pack: " + ", ".join(sorted(leaked)[:20]))


def read_receipt(command, cwd):
    result = subprocess.run(command, cwd=cwd, capture_output=True, text=True, timeout=90)
    output = re.sub(r"\x1b\[[0-?]*[ -/]*[@-~]", "", result.stdout + result.stderr)
    lines = [line.removeprefix(MARKER) for line in output.splitlines() if line.startswith(MARKER)]
    if result.returncode or len(lines) != 1 or re.search(r"(?m)^\s*(?:SCRIPT |SHADER )?ERROR:", output):
        raise RuntimeError("Release test isolation inspection failed:\n" + output)
    return json.loads(lines[0])


def check_test_isolation(project, pack, godot, require_project=True):
    project, pack = Path(project).resolve(), Path(pack).resolve()
    if not pack.is_file():
        raise ValueError("Missing release pack: " + str(pack))
    with tempfile.TemporaryDirectory(prefix="world-test-isolation-") as temporary:
        root = Path(temporary)
        inspector, runtime = root / "inspector", root / "runtime"
        inspector.mkdir()
        runtime.mkdir()
        (inspector / "project.godot").write_text("config_version=5\n")
        script = root / "inventory.gd"
        script.write_text(INVENTORY)
        files = read_receipt([godot, "--headless", "--log-file", str(root / "inventory.log"),
                              "--path", str(inspector), "--script", str(script),
                              "--", str(pack)], root).get("files")
        validate_inventory(files, imported_test_payloads(project), require_project)
        if "project.binary" not in files:
            print(f"Release resource pack isolation checked: {pack.name}; {len(files)} entries; no test-only resources.")
            return
        # Native hosts provide this extension outside the PCK. Never copy game
        # source or import caches into the isolated runtime.
        native = project / "addons/webrtc_native"
        if native.is_dir():
            shutil.copytree(native, runtime / "addons/webrtc_native")
        script = root / "settings.gd"
        script.write_text(SETTINGS)
        # Real Autoload instances register the globals required to compile SDK
        # dependencies. The inspector's _init runs before their constructors,
        # isolating their saves and static initializers without starting main.
        # Keep the engine's own log out of the production user:// as well.
        data_root = (Path.home() / "Library/Application Support" if sys.platform == "darwin" else
                     Path(os.environ["APPDATA"]) if sys.platform == "win32" else
                     Path(os.environ.get("XDG_DATA_HOME", str(Path.home() / ".local/share"))))
        namespace = "gamewave-pack-inspection/" + root.name
        user_root = data_root / namespace
        user_root.mkdir(parents=True, exist_ok=False)
        owner = user_root / ".inspection-owner"
        owner.write_text(root.name)
        try:
            paths = read_receipt([godot, "--headless", "--log-file", str(root / "settings.log"),
                                  "--path", str(runtime), "--main-pack", str(pack),
                                  "--script", str(script), "--", namespace], root).get("paths")
        finally:
            if user_root.is_symlink() or not owner.is_file() or owner.read_text() != root.name:
                raise RuntimeError("Release inspection profile cleanup ownership was lost")
            shutil.rmtree(user_root)
        if not isinstance(paths, list) or not all(isinstance(path, str) for path in paths):
            raise ValueError("Invalid effective release settings receipt")
        leaked = [path for path in paths if forbidden(path)]
        if leaked:
            raise ValueError("Test-only entry, Autoload or global class in release pack: " + ", ".join(leaked))
    print(f"Release test isolation checked: {pack.name}; {len(files)} entries; no test-only resources or settings.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("pack", type=Path)
    parser.add_argument("--project", type=Path, default=Path.cwd())
    parser.add_argument("--godot", default=os.environ.get("GODOT_BIN", "godot"))
    args = parser.parse_args()
    try:
        check_test_isolation(args.project, args.pack, args.godot)
    except (OSError, ValueError, KeyError, TypeError, RuntimeError, subprocess.SubprocessError) as error:
        parser.exit(1, f"Release test isolation rejected: {error}\n")


if __name__ == "__main__":
    main()
