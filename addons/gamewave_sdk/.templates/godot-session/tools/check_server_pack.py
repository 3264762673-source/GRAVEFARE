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
        var full := path.path_join(file)
        var rel := full.trim_prefix("res://")
        print("SERVER_PACK_FILE " + rel)
        var handle := FileAccess.open(full, FileAccess.READ)
        if handle != null:
            print("SERVER_PACK_SIZE " + str(handle.get_length()) + " " + rel)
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
    var packed := load(ProjectSettings.get_setting("application/run/main_scene")) as PackedScene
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


CLIENT_MEDIA_EXTENSIONS = frozenset({
    ".ctex",
    ".stex",
    ".fontdata",
    ".oggvorbisstr",
    ".sample",
    ".mp3str",
    ".gdshader",
    ".gdshaderinc",
})
SERVER_BLOAT_MIN_PACK_BYTES = 50 * 1024 * 1024
SERVER_BLOAT_MIN_MEDIA_BYTES = 15 * 1024 * 1024
SERVER_BLOAT_MIN_MEDIA_FRACTION = 0.25


def _normalize_kept_path(raw):
    if not isinstance(raw, str) or not raw.startswith("res://"):
        return None
    rel = raw.removeprefix("res://")
    if not rel or rel.startswith("/"):
        return None
    parts = rel[:-1].split("/") if rel.endswith("/") else rel.split("/")
    if any(part in ("", ".", "..") for part in parts):
        return None
    return rel


def _extract_server_customized_files(presets_path, preset_name=None):
    """Read customized_files from the matching Linux dedicated_server preset.

    Returns (export_filter, customized_files, ambiguous_preset_names). When
    preset_name is omitted and multiple Linux dedicated_server presets exist,
    no keep exemptions are granted and ambiguous_preset_names lists the
    candidate names so callers can pass --preset explicitly.
    """
    if not presets_path.is_file():
        return None, {}, ()
    text = presets_path.read_text(encoding="utf-8", errors="replace").lstrip("\ufeff")
    lines = text.splitlines()
    sections = {}
    current = None
    index = 0
    while index < len(lines):
        stripped = lines[index].strip()
        if stripped.startswith("[") and stripped.endswith("]"):
            current = stripped[1:-1]
            sections.setdefault(current, {})
            index += 1
            continue
        if current is None or "=" not in stripped:
            index += 1
            continue
        key, _, value = stripped.partition("=")
        key, value = key.strip(), value.strip()
        if key == "customized_files" and value.startswith("{"):
            buf = [value]
            while not buf[-1].rstrip().endswith("}") and index + 1 < len(lines):
                index += 1
                buf.append(lines[index].strip())
            sections[current][key] = "\n".join(buf)
        else:
            sections[current][key] = value
        index += 1
    preset_sections = [
        name for name in sections
        if name.startswith("preset.") and not name.endswith(".options")
    ]
    preset_sections.sort(key=lambda name: int(name.split(".", 1)[1]) if name.split(".", 1)[1].isdigit() else 0)
    matches = []
    for section in preset_sections:
        values = sections[section]
        platform = values.get("platform", "").strip('"')
        if platform not in ("Linux", "Linux/X11"):
            continue
        if values.get("dedicated_server", "").lower() != "true":
            continue
        name = values.get("name", "").strip('"')
        matches.append((name, values))
    if not matches:
        return None, {}, ()
    selected = None
    if preset_name is not None:
        named = [values for name, values in matches if name == preset_name]
        if len(named) != 1:
            return None, {}, ()
        selected = named[0]
    elif len(matches) == 1:
        selected = matches[0][1]
    else:
        return None, {}, tuple(name or "<unnamed>" for name, _ in matches)
    export_filter = selected.get("export_filter", "").strip('"')
    raw_map = selected.get("customized_files", "")
    if not raw_map:
        return export_filter, {}, ()
    try:
        parsed = json.loads(raw_map)
    except json.JSONDecodeError:
        return export_filter, {}, ()
    return export_filter, (parsed if isinstance(parsed, dict) else {}), ()


def _resolve_server_keep_policy(project, forbidden_directories=(), preset_name=None):
    export_filter, customized, ambiguous = _extract_server_customized_files(
        project / "export_presets.cfg", preset_name=preset_name
    )
    if export_filter != "customized" or not customized:
        return set(), (), ambiguous
    kept_files = set()
    kept_dirs = []
    for raw_path, mode in customized.items():
        if mode != "keep":
            continue
        rel = _normalize_kept_path(raw_path)
        if not rel:
            continue
        if any(rel.startswith(root) for root in forbidden_directories):
            continue
        if rel.endswith("/"):
            kept_dirs.append(rel)
            target_dir = project / rel
            if target_dir.is_dir():
                for sidecar in target_dir.rglob("*.import"):
                    sidecar_rel = sidecar.relative_to(project).as_posix()
                    if any(sidecar_rel.startswith(root) for root in forbidden_directories):
                        continue
                    kept_files.update(re.findall(r'"res://(\.godot/imported/[^"\n]+)"', sidecar.read_text()))
        else:
            kept_files.add(rel)
            sidecar = project / (rel + ".import")
            if sidecar.is_file():
                kept_files.update(re.findall(r'"res://(\.godot/imported/[^"\n]+)"', sidecar.read_text()))
    return kept_files, tuple(kept_dirs), ()


def kept_server_imports(project, forbidden_directories=(), preset_name=None):
    """Resolve explicitly 'keep'-marked shared server assets and their imported payloads."""
    kept_files, kept_dirs, _ = _resolve_server_keep_policy(
        project, forbidden_directories=forbidden_directories, preset_name=preset_name
    )
    return kept_files, kept_dirs


def validate_inventory(files, directories, imported):
    if "project.binary" not in files:
        raise ValueError("Exported pack has no project.binary")
    leaked = sorted(name for name in files if any(name.startswith(root) for root in directories) or name in imported)
    if leaked:
        raise ValueError("Client-only resources in Server Pack: " + ", ".join(leaked[:20]))


def validate_client_media_budget(sizes, pack_bytes, kept_files=None, kept_directories=(), ambiguous_presets=()):
    """Reject large server packs dominated by undeclared client media (textures, fonts, audio, shaders)."""
    if pack_bytes < SERVER_BLOAT_MIN_PACK_BYTES or not sizes:
        return
    kept = kept_files or set()
    payload_bytes = sum(sizes.values())
    by_ext = {}
    media_bytes = 0
    for name, size in sizes.items():
        if name in kept or any(name.startswith(prefix) for prefix in kept_directories):
            continue
        ext = Path(name).suffix.lower()
        if ext in CLIENT_MEDIA_EXTENSIONS:
            media_bytes += size
            by_ext[ext] = by_ext.get(ext, 0) + size
    fraction = media_bytes / payload_bytes if payload_bytes else 0.0
    if media_bytes >= SERVER_BLOAT_MIN_MEDIA_BYTES or fraction >= SERVER_BLOAT_MIN_MEDIA_FRACTION:
        breakdown = ", ".join(
            f"{ext}={size / (1024 * 1024):.1f} MiB"
            for ext, size in sorted(by_ext.items(), key=lambda item: (-item[1], item[0]))
        )
        ambiguity_hint = ""
        if ambiguous_presets:
            names = ", ".join(repr(name) for name in ambiguous_presets)
            ambiguity_hint = (
                f" Multiple Linux dedicated_server presets found ({names}); "
                "pass --preset NAME to apply explicit keep rules for the exported preset."
            )
        raise ValueError(
            f"Server Pack contains {media_bytes / (1024 * 1024):.1f} MiB "
            f"({fraction * 100:.1f}% of payload) of undeclared client media ({breakdown}) "
            f"in a {pack_bytes / (1024 * 1024):.1f} MiB pack. "
            'Set export_filter="customized" with customized_files={"res://": "strip"} '
            '(marking required server-read assets "keep", or excluding client-only media directories) '
            "on the dedicated server preset." + ambiguity_hint
        )


def run_checked(command, marker, cwd):
    result = subprocess.run(command, cwd=cwd, capture_output=True, text=True, timeout=90)
    output = re.sub(r"\x1b\[[0-?]*[ -/]*[@-~]", "", result.stdout + result.stderr)
    if result.returncode or marker not in output.splitlines() or re.search(r"(?m)^\s*(?:SCRIPT |SHADER )?ERROR:", output):
        raise RuntimeError("Server Pack validation failed:\n" + output)
    return output


def check_server_pack(project, pack, godot, preset_name=None):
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
        sizes = {}
        for line in output.splitlines():
            if not line.startswith("SERVER_PACK_SIZE "):
                continue
            size_text, _, rel = line.removeprefix("SERVER_PACK_SIZE ").partition(" ")
            if rel and size_text.isdigit():
                sizes[rel] = int(size_text)
        validate_inventory(files, directories, imported)
        kept_files, kept_dirs, ambiguous_presets = _resolve_server_keep_policy(
            project, directories, preset_name=preset_name
        )
        validate_client_media_budget(
            sizes, pack.stat().st_size, kept_files, kept_dirs, ambiguous_presets=ambiguous_presets
        )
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
    parser.add_argument("--preset", default=None, help="Linux dedicated_server export preset name used to build the pack (required when multiple Linux dedicated_server presets exist)")
    args = parser.parse_args()
    try:
        check_server_pack(Path(__file__).resolve().parents[1], args.pack, args.godot, preset_name=args.preset)
    except (OSError, ValueError, KeyError, TypeError, RuntimeError, subprocess.SubprocessError) as error:
        parser.exit(1, f"Server Pack rejected: {error}\n")


if __name__ == "__main__":
    main()
