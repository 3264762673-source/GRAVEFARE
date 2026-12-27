"""Reapply the narrowly scoped 1.5.33 extensions and refresh the package lock.

Start from the stable package. Refuse other versions and unrelated addon
changes. The World alone retains the legacy picker. The paid edition uses the
exact upstream language API. Run with the target editor closed. The companion
server-bot package is preserved while only the two project-owned compatibility
files receive new lock hashes.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import subprocess

VERSION = "1.5.33"
ADDON = Path("addons/gamewave_sdk")
READER = "platform/core/runtime/game_config_sync.gd"
LOCALE = "platform/ui/localization/i18n.gd"
CATALOG = "platform/ui/localization/message_catalog.gd"
STOCK = {
    READER: "225c1cd70b5c43f4fac54ce4a252a6b0222796178ea24f7913a12a3c38255825",
    LOCALE: "6696349021c5f9ff7145d9ab44abfb05ad9ab6b7610948ded988dd14d11d184c",
    CATALOG: "a83b8dc6fb959bc4848491f65c1873a1f130164ad87b608026600a6c6b3ec754",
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
        # SDK 1.5.33 already includes the 29-language catalog and Romanian
        # plural rules that the earlier extension supplied locally.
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
        raise ValueError(f"Use the stable {VERSION} package first")
    for name, expected in STOCK.items():
        if hashlib.sha256((project / ADDON / name).read_bytes()).hexdigest() != expected:
            raise ValueError(f"Expected clean {VERSION} input: " + name)
    files = {name: (project / ADDON / name).read_text(encoding="utf-8") for name in STOCK}
    replacements = extend(files, edition)
    lock_path = project / "gamewave.lock.json"
    original_lock_text = lock_path.read_text(encoding="utf-8")
    backups = {name: (project / ADDON / name).read_bytes() for name in replacements}
    try:
        for name, text in replacements.items():
            (project / ADDON / name).write_text(text, encoding="utf-8")
        lock_data = json.loads(original_lock_text)
        package = lock_data["packages"]["gamewave_sdk"]
        for name, text in replacements.items():
            key = (ADDON / name).as_posix()
            package["files"][key] = "sha256:" + hashlib.sha256(text.encode("utf-8")).hexdigest()
        lock_path.write_text(json.dumps(lock_data, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
        subprocess.run(check, check=True)
    except Exception:
        for name, content in backups.items():
            (project / ADDON / name).write_bytes(content)
        lock_path.write_text(original_lock_text, encoding="utf-8")
        raise
    subprocess.run(check, check=True)
    updated = lock(project)
    expected = {(ADDON / READER).as_posix()}
    if edition == "world":
        expected |= {(ADDON / LOCALE).as_posix()}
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
