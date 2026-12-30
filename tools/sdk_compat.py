"""Preserve the project client dependency boundary on GameWave 1.5.39 and 1.5.41.

Apply only to an isolated, verified official package. Both editions keep the
stock Host localization API. Keep the game-owned compatibility change visible
in the lock and reject all unrelated file changes.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import subprocess

VERSIONS = ("1.5.39", "1.5.41")  # Both releases ship the same three stock files.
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


def extend(files, edition):
    # Authority validation still happens when a real server runtime binds.
    # Typing the shared field as GameConfigReader pulls in its script on clients.
    files[READER] = once(files[READER], "var _reader: GameConfigReader",
                         "var _reader: Node")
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
    version = original["version"]
    if version not in VERSIONS:
        raise ValueError(f"Expected one of {VERSIONS}")
    for name, expected in STOCK.items():
        if hashlib.sha256((project / ADDON / name).read_bytes()).hexdigest() != expected:
            raise ValueError(f"Expected clean {version} input: " + name)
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
    delta = {key for key in original["files"].keys() | updated["files"].keys()
             if original["files"].get(key) != updated["files"].get(key)}
    if updated["version"] != version or delta != expected:
        raise RuntimeError("Unexpected SDK differences: " + repr(sorted(delta ^ expected)))
    print("SDK_COMPAT_OK", edition, version, len(delta))


if __name__ == "__main__":
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--project", required=True, type=Path)
    ap.add_argument("--edition", choices=("world", "paid"), required=True)
    ap.add_argument("--cli", default=os.environ.get("GAMEWAVE_CLI", "gamewave"))
    args = ap.parse_args()
    run(args.project, args.edition, args.cli)
