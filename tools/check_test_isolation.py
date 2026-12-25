"""Reject development test resources and configuration in an actual release PCK.

The inspector mounts the pack in an empty project before running any game code.
Effective settings and the real entry's resource dependencies are then loaded
in another isolated process. Game startup and admission remain the existing
client/server pack checks' responsibility.
"""

import argparse
import hashlib
import json
import os
from pathlib import Path
import posixpath
import re
import shutil
import subprocess
import sys
import tempfile
from urllib.parse import unquote


TEST_ROOTS = ("addons/gamewave_test_tools/", "addons/gamewave_sdk/net_impairment/", "tests/")
FORBIDDEN_ROOTS = (*TEST_ROOTS, "tmp/", ".gamewave/", "tools/")
DEV_WORKSPACE_ROOT = ".gamewave/dev"
MARKER = "TEST_ISOLATION_RESULT "

INVENTORY = '''extends SceneTree
func _initialize() -> void:
    if not ProjectSettings.load_resource_pack(OS.get_cmdline_user_args()[0], false):
        push_error("Cannot mount release pack")
        quit(1)
        return
    var files: Array[String] = []
    _walk("res://", files)
    var digests := {}
    for file: String in files:
        if file.begins_with(".godot/imported/"):
            digests[file] = FileAccess.get_sha256("res://" + file)
    print("TEST_ISOLATION_RESULT " + JSON.stringify({"files": files, "digests": digests}))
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
    path = path.removeprefix("*").removeprefix("res://").replace("\\", "/")
    normalized = posixpath.normpath(path).lstrip("/")
    if normalized == ".":
        return False
    return any(normalized == root[:-1] or normalized.startswith(root) for root in FORBIDDEN_ROOTS)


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


def _has_disallowed_symlink(project, candidate):
    current = candidate
    while current != project and project in current.parents:
        if current.is_symlink() and current.relative_to(project).as_posix() != "addons/gamewave_sdk":
            return True
        current = current.parent
    return False


def _resolve_clean_source_file(project, rel_path):
    if not isinstance(rel_path, str) or not rel_path or rel_path.startswith("/") or forbidden(rel_path):
        return None
    parts = Path(rel_path).parts
    if any(part in ("", ".", "..") for part in parts):
        return None
    current = Path(project)
    if current.is_symlink():
        return None
    current = current.resolve()
    walked = []
    for part in parts:
        walked.append(part)
        candidate = current / part
        rel_so_far = "/".join(walked)
        if candidate.is_symlink():
            if rel_so_far == "addons/gamewave_sdk" and candidate.resolve().is_dir():
                current = candidate.resolve()
                continue
            return None
        current = candidate
    return current if current.is_file() else None


def _resolve_clean_source_dir(project, rel_dir):
    if not isinstance(rel_dir, str) or rel_dir.startswith("/") or (rel_dir not in ("", ".") and forbidden(rel_dir)):
        return None
    parts = () if rel_dir in ("", ".") else Path(rel_dir).parts
    if any(part in ("", ".", "..") for part in parts):
        return None
    current = Path(project)
    if current.is_symlink():
        return None
    current = current.resolve()
    walked = []
    for part in parts:
        walked.append(part)
        candidate = current / part
        rel_so_far = "/".join(walked)
        if candidate.is_symlink():
            if rel_so_far == "addons/gamewave_sdk" and candidate.resolve().is_dir():
                current = candidate.resolve()
                continue
            return None
        current = candidate
    return current if current.is_dir() else None


def _outer_production_primary_rel(project, rel_asset):
    if _resolve_clean_source_file(project, rel_asset) is not None:
        return rel_asset
    rel_path = Path(rel_asset)
    if rel_asset.startswith("assets/fonts/") and rel_path.suffix.lower() == ".woff2":
        parent_rel = rel_path.parent.as_posix()
        parent_dir = _resolve_clean_source_dir(project, parent_rel)
        if parent_dir is None:
            return None
        try:
            entries = list(parent_dir.iterdir())
        except OSError:
            return None
        candidates = [
            entry for entry in entries
            if entry.stem == rel_path.stem and entry.suffix.lower() in {".ttf", ".otf"}
        ]
        candidates.sort(key=lambda entry: (0 if entry.suffix.lower() == ".ttf" else 1, entry.name))
        for entry in candidates:
            alt = f"{parent_rel}/{entry.name}" if parent_rel not in ("", ".") else entry.name
            if _resolve_clean_source_file(project, alt) is not None:
                return alt
    return None


def _nested_dev_project_root(project, path):
    dev_root = project / DEV_WORKSPACE_ROOT
    if dev_root.is_symlink() or not dev_root.is_dir():
        return None
    for parent in path.parents:
        if parent == dev_root or parent == project or dev_root not in parent.parents:
            break
        marker = parent / "project.godot"
        if not marker.is_symlink() and marker.is_file():
            return parent
    return None


def _parse_import_sections(text):
    sections = {}
    current = None
    for raw_line in text.splitlines():
        stripped = raw_line.strip()
        if not stripped or stripped.startswith(";") or stripped.startswith("#"):
            continue
        header = re.fullmatch(r"\[([^\]]+)\]", stripped)
        if header:
            current = header[1].strip()
            sections.setdefault(current, {})
            continue
        if current is not None and "=" in stripped:
            key, _, value = stripped.partition("=")
            sections[current][key.strip()] = value.strip()
    return sections


def _is_valid_payloadless_import_record(text):
    sections = _parse_import_sections(text)
    remap = sections.get("remap")
    deps = sections.get("deps")
    if remap is None or deps is None:
        return False
    if remap.get("importer") not in ('"keep"', '"skip"'):
        return False
    if remap.get("valid", "true").lower() == "false":
        return False
    if "path" in remap and remap["path"] != '""':
        return False
    if "dest_files" in deps and deps["dest_files"] != "[]":
        return False
    source_file = deps.get("source_file", "")
    return bool(re.fullmatch(r'"res://[^"\n]+"', source_file))


def _iter_forbidden_import_sidecars(project, base):
    if not base.exists() and not base.is_symlink():
        return
    if base.is_symlink():
        if not base.is_dir():
            rel = base.relative_to(project).as_posix()
            raise ValueError(f"Unverifiable symbolic link in forbidden root: {rel}")
        stack = [(base, True)]
    elif not base.is_dir():
        return
    else:
        stack = [(base, False)]
    visited = set()
    while stack:
        current, dir_via_symlink = stack.pop()
        try:
            real_dir = current.resolve()
        except OSError as error:
            rel = current.relative_to(project).as_posix()
            raise ValueError(f"Unverifiable forbidden directory: {rel}") from error
        state = (real_dir, dir_via_symlink)
        if state in visited:
            continue
        visited.add(state)
        try:
            entries = sorted(current.iterdir(), key=lambda p: p.name)
        except OSError as error:
            rel = current.relative_to(project).as_posix()
            raise ValueError(f"Unreadable forbidden directory: {rel}") from error
        for entry in entries:
            entry_via_symlink = dir_via_symlink or entry.is_symlink()
            if entry.name.endswith(".import"):
                yield entry, entry_via_symlink
            elif entry.is_dir():
                stack.append((entry, entry_via_symlink))


def _partition_forbidden_imports(project):
    project = Path(project).resolve()
    unconditional = set()
    dev_candidates = {}
    for root in FORBIDDEN_ROOTS:
        base = project / root
        for sidecar, via_symlink in _iter_forbidden_import_sidecars(project, base):
            rel_sidecar = sidecar.relative_to(project).as_posix()
            kind = "symbolic link import record" if via_symlink else "import record"
            if not sidecar.is_file():
                raise ValueError(f"Unverifiable {kind} in forbidden root: {rel_sidecar}")
            try:
                text = sidecar.read_text(encoding="utf-8")
            except (OSError, UnicodeDecodeError) as error:
                raise ValueError(f"Unreadable {kind} in forbidden root: {rel_sidecar}") from error
            payloads = re.findall(r'"res://(\.godot/imported/[^"\n]+)"', text)
            if not payloads:
                if _is_valid_payloadless_import_record(text):
                    continue
                raise ValueError(f"Unattributable {kind} in forbidden root: {rel_sidecar}")
            if via_symlink or root != ".gamewave/" or _has_disallowed_symlink(project, sidecar):
                unconditional.update(payloads)
                continue
            subproject = _nested_dev_project_root(project, sidecar)
            if subproject is None:
                unconditional.update(payloads)
                continue
            rel_asset = sidecar.relative_to(subproject).as_posix().removesuffix(".import")
            if forbidden(rel_asset):
                unconditional.update(payloads)
                continue
            res_path = "res://" + rel_asset
            if f'source_file="{res_path}"' not in text or _outer_production_primary_rel(project, rel_asset) is None:
                unconditional.update(payloads)
                continue
            expected_md5 = hashlib.md5(res_path.encode("utf-8")).hexdigest()
            for payload in payloads:
                if f"-{expected_md5}." not in payload:
                    unconditional.add(payload)
                else:
                    entries = dev_candidates.setdefault(payload, [])
                    if (subproject, rel_asset) not in entries:
                        entries.append((subproject, rel_asset))
    for payload in unconditional:
        dev_candidates.pop(payload, None)
    return unconditional, dev_candidates


def _gltf_required_source_rels(project, gltf_file):
    try:
        doc = json.loads(gltf_file.read_text(encoding="utf-8"))
    except (OSError, UnicodeDecodeError, ValueError):
        return None
    if not isinstance(doc, dict):
        return None
    resolved_root = Path(project).resolve()
    required = set()
    for section in ("buffers", "images"):
        entries = doc.get(section, [])
        if not isinstance(entries, list):
            return None
        for item in entries:
            if not isinstance(item, dict):
                return None
            uri = item.get("uri")
            if not isinstance(uri, str) or not uri or uri.startswith("data:"):
                continue
            decoded = unquote(uri)
            if "://" in decoded or decoded.startswith(("/", "\\", "~")) or re.match(r"^[A-Za-z]:", decoded):
                return None
            target = (gltf_file.parent / decoded).resolve()
            if resolved_root not in target.parents:
                return None
            dep_rel = target.relative_to(resolved_root).as_posix()
            if _resolve_clean_source_file(project, dep_rel) is None:
                return None
            required.add(dep_rel)
    return required


def _same_source_content(project, subproject, rel_asset):
    outer_file = _resolve_clean_source_file(project, rel_asset)
    dev_file = _resolve_clean_source_file(subproject, rel_asset)
    if outer_file is None or dev_file is None:
        return False
    if hashlib.sha256(outer_file.read_bytes()).hexdigest() != hashlib.sha256(dev_file.read_bytes()).hexdigest():
        return False
    if rel_asset.lower().endswith(".gltf"):
        outer_deps = _gltf_required_source_rels(project, outer_file)
        dev_deps = _gltf_required_source_rels(subproject, dev_file)
        if outer_deps is None or dev_deps is None or outer_deps != dev_deps:
            return False
        for dep_rel in outer_deps:
            outer_dep = _resolve_clean_source_file(project, dep_rel)
            dev_dep = _resolve_clean_source_file(subproject, dep_rel)
            if outer_dep is None or dev_dep is None:
                return False
            if hashlib.sha256(outer_dep.read_bytes()).hexdigest() != hashlib.sha256(dev_dep.read_bytes()).hexdigest():
                return False
    return True


def _exempt_dev_collisions(project, pack_digests, dev_candidates):
    """Exempt a colliding .gamewave/dev payload only when dev matches outer source or differs from PCK bytes."""
    if not isinstance(pack_digests, dict) or not pack_digests or not dev_candidates:
        return set()
    exempt = set()
    for payload, entries in dev_candidates.items():
        pack_sha = pack_digests.get(payload)
        if not pack_sha:
            continue
        all_safe = True
        for subproject, rel_asset in entries:
            if _same_source_content(project, subproject, rel_asset):
                continue
            dev_imported = subproject / payload
            if dev_imported.is_symlink() or not dev_imported.is_file():
                all_safe = False
                break
            if hashlib.sha256(dev_imported.read_bytes()).hexdigest() == pack_sha:
                all_safe = False
                break
        if all_safe:
            exempt.add(payload)
    return exempt


def imported_test_payloads(project):
    """Retain source-to-import mappings so renamed engine payloads are checked."""
    unconditional, dev_candidates = _partition_forbidden_imports(project)
    return unconditional | set(dev_candidates)


def validate_inventory(files, imported=(), require_project=True):
    if not isinstance(files, list) or not all(isinstance(path, str) for path in files) or (require_project and "project.binary" not in files):
        raise ValueError("Invalid or incomplete release pack inventory")
    leaked = [path for path in files if forbidden(path) or path in imported]
    if leaked:
        raise ValueError("Test-only resources in release pack: " + ", ".join(sorted(leaked)[:20]))


def _godot_data_root(platform=None, environ=None, home=None):
    platform = sys.platform if platform is None else platform
    environ = os.environ if environ is None else environ
    home = Path.home() if home is None else Path(home)
    if platform == "darwin":
        return home / "Library/Application Support"
    if platform == "win32":
        return Path(environ["APPDATA"])
    xdg_data_home = environ.get("XDG_DATA_HOME")
    return Path(xdg_data_home) if xdg_data_home else home / ".local/share"


def read_receipt(command, cwd):
    env = os.environ.copy()
    if sys.platform == "darwin":
        # The local Godot launcher sets HOME from G2_GODOT_HOME. Both the
        # launcher and the inspector must resolve user:// inside this run.
        env["HOME"] = env["G2_GODOT_HOME"] = str(cwd)
    result = subprocess.run(command, cwd=cwd, capture_output=True, text=True,
                            encoding="utf-8", errors="replace", timeout=90, env=env)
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
        (inspector / "project.godot").write_text("config_version=5\n", encoding="utf-8")
        script = root / "inventory.gd"
        script.write_text(INVENTORY, encoding="utf-8")
        receipt = read_receipt([godot, "--headless", "--log-file", str(root / "inventory.log"),
                                "--path", str(inspector), "--script", str(script),
                                "--", str(pack)], root)
        files = receipt.get("files")
        digests = receipt.get("digests") if isinstance(receipt.get("digests"), dict) else {}
        unconditional, dev_candidates = _partition_forbidden_imports(project)
        exempt = _exempt_dev_collisions(project, digests, dev_candidates)
        blocked = unconditional | (set(dev_candidates) - exempt)
        validate_inventory(files, blocked, require_project)
        if "project.binary" not in files:
            print(f"Release resource pack isolation checked: {pack.name}; {len(files)} entries; no test-only resources.")
            return
        # Native hosts provide this extension outside the PCK. Never copy game
        # source or import caches into the isolated runtime.
        native = project / "addons/webrtc_native"
        if native.is_dir():
            shutil.copytree(native, runtime / "addons/webrtc_native")
        script = root / "settings.gd"
        script.write_text(SETTINGS, encoding="utf-8")
        # Real Autoload instances register the globals required to compile SDK
        # dependencies. The inspector's _init runs before their constructors,
        # isolating their saves and static initializers without starting main.
        # Keep the engine's own log out of the production user:// as well.
        data_root = _godot_data_root(home=root if sys.platform == "darwin" else None)
        namespace = "gamewave-pack-inspection/" + root.name
        user_root = data_root / namespace
        user_root.mkdir(parents=True, exist_ok=False)
        owner = user_root / ".inspection-owner"
        owner.write_text(root.name, encoding="utf-8")
        try:
            paths = read_receipt([godot, "--headless", "--log-file", str(root / "settings.log"),
                                  "--path", str(runtime), "--main-pack", str(pack),
                                  "--script", str(script), "--", namespace], root).get("paths")
        finally:
            if user_root.is_symlink() or not owner.is_file() or owner.read_text(encoding="utf-8", errors="replace") != root.name:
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
