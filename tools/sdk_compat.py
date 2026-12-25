"""Reapply the narrowly scoped 1.5.30 extensions using the official local SDK flow.

Start from the stable package. Refuse other versions, unrelated addon changes
and hand-edited digests. The World alone retains the legacy picker. The paid
edition uses the exact upstream language API. Run with the target editor closed.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

VERSION = "1.5.30"
ADDON = Path("addons/gamewave_sdk")
READER = "platform/core/runtime/game_config_sync.gd"
LOCALE = "platform/ui/localization/i18n.gd"
CATALOG = "platform/ui/localization/message_catalog.gd"
STOCK = {
    READER: "225c1cd70b5c43f4fac54ce4a252a6b0222796178ea24f7913a12a3c38255825",
    LOCALE: "503e5c206f6f430cd4a5180afe3680a1015ed145727d907344baf59f38b232bb",
    CATALOG: "e986602ebebda85c2273ef6d4663e0c1324b4cc1289eaa9f7ba406a01e9be01e",
}


def once(code, old, new):
    if code.count(old) != 1:
        raise ValueError("SDK source shape changed. Review the extension.")
    return code.replace(old, new, 1)


def overlay(code):
    # Keep native and author selections distinct from passive host updates.
    code = once(code, "signal changed\n", "signal changed\n\tsignal selection_changed(code: String)\n")
    code = once(code, "static var _catalog: Catalog",
                "static var selection_changed: Signal:\n\tget: return _events.selection_changed\nstatic var _catalog: Catalog")
    code = once(code, "\t_has_runtime_language = true\n\t_runtime_language = normalized\n"
                      "\tif previous != _runtime_language:\n\t\t_events.changed.emit()\n\treturn true",
                """\treturn _apply_selection(previous, normalized)


## GRAVEFARE World edition only. A deliberate selection can match the host.
static func selection() -> String:
\treturn _runtime_language if _has_runtime_language else ""


static func select_language(code: String) -> bool:
\tvar normalized: String = _canonical_language(code)
\tif not code.is_empty() and normalized.is_empty():
\t\treturn false
\treturn _apply_selection(language(), normalized)


static func _apply_selection(previous: String, normalized: String) -> bool:
\tif selection() == normalized:
\t\treturn true
\t_has_runtime_language = not normalized.is_empty()
\t_runtime_language = normalized
\t_events.selection_changed.emit(normalized)
\tif previous != language():
\t\t_events.changed.emit()
\treturn true""")
    return once(code, "if _has_runtime_language or _has_command_language: return",
                "if _has_command_language: return")


def extend(files, edition):
    # Authority validation still happens when a real server runtime binds.
    # Typing the shared field as GameConfigReader pulls in its script on clients.
    files[READER] = once(files[READER], "var _reader: GameConfigReader",
                         "var _reader: Node")
    if edition == "world":
        files[LOCALE] = overlay(files[LOCALE])
        files[CATALOG] = once(files[CATALOG], '"tr", "th", "vi"]', '"tr", "th", "vi", "ro"]')
    return files


def lock(project):
    return json.loads((project / "gamewave.lock.json").read_text(encoding="utf-8"))["packages"]["gamewave_sdk"]


def run(project, edition, cli):
    project = project.resolve(strict=True)
    if edition not in ("world", "paid") or not (project / "project.godot").is_file():
        raise ValueError("Expected an isolated Godot project and an explicit edition")
    manifest = project / "manifest.json"
    if manifest.is_file():
        kind = json.loads(manifest.read_text(encoding="utf-8"))["runtime_kind"]
        if kind != ("world" if edition == "world" else "client_only"):
            raise ValueError("Wrong SDK edition for target manifest")
    check = [cli, "sdk", "check", "--project", str(project)]
    subprocess.run(check, check=True)
    original = lock(project)
    if original["version"] != VERSION:
        raise ValueError("Use the stable 1.5.30 package first")
    for name, expected in STOCK.items():
        if hashlib.sha256((project / ADDON / name).read_bytes()).hexdigest() != expected:
            raise ValueError("Expected clean 1.5.30 input: " + name)
    files = {name: (project / ADDON / name).read_text(encoding="utf-8") for name in STOCK}
    replacements = extend(files, edition)
    scratch = project / "tmp"
    scratch.mkdir(exist_ok=True)
    sidecars = {}
    for path in (project / ADDON).rglob("*"):
        if path.is_file() and path.suffix in (".uid", ".import"):
            key = path.relative_to(project).as_posix()
            if key not in original["files"]:
                sidecars[key] = path.read_bytes()
    with tempfile.TemporaryDirectory(prefix="sdk-compat-", dir=scratch) as directory:
        root = Path(directory)
        (root / ".gdignore").touch()
        for key in original["files"]:
            rel = Path(key)
            if rel.is_absolute() or ".." in rel.parts or ADDON not in rel.parents:
                raise ValueError("Unexpected SDK path")
            (root / rel).parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(project / rel, root / rel)
        for name, text in replacements.items():
            (root / ADDON / name).write_bytes(text.encode("utf-8"))
        subprocess.run([cli, "sdk", "update", "gamewave_sdk", "--project", str(project),
                        "--local", str(root)], check=True)
    for key, content in sidecars.items():
        resource = (project / key).with_suffix("")
        if resource.is_file() and not (project / key).exists():
            (project / key).write_bytes(content)
    subprocess.run(check, check=True)
    updated = lock(project)
    expected = {(ADDON / READER).as_posix()}
    if edition == "world":
        expected |= {(ADDON / LOCALE).as_posix(), (ADDON / CATALOG).as_posix()}
    delta = {key for key in original["files"].keys() | updated["files"].keys()
             if original["files"].get(key) != updated["files"].get(key)}
    if updated["version"] != VERSION or delta != expected:
        raise RuntimeError("Unexpected SDK differences: " + repr(sorted(delta ^ expected)))
    print("SDK_COMPAT_OK", edition, VERSION, len(delta))


if __name__ == "__main__":
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--project", required=True, type=Path)
    ap.add_argument("--edition", choices=("world", "paid"), required=True)
    ap.add_argument("--cli", default=os.environ.get("GAMEWAVE_CLI", "gamewave"))
    args = ap.parse_args()
    run(args.project, args.edition, args.cli)
