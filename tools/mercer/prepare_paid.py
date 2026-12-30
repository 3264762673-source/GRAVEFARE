#!/usr/bin/env python3
"""Assemble the paid host client without mutating the World checkout or publishing.

Use a new directory under tmp/. Install the exact official client SDK or reuse
a verified cache. No credentials, preview overrides, server entry or local
settings belong in the handoff. The Studio project remains an editable World.
"""

import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys


HERE = Path(__file__).resolve().parent
ROOT = HERE.parent.parent
SDK = "1.5.39"
# These two files must be the published Host implementation, even when the
# cache belongs to an editable World with an otherwise valid local SDK lock.
HOST_FILES = {
    "i18n.gd": "6696349021c5f9ff7145d9ab44abfb05ad9ab6b7610948ded988dd14d11d184c",
    "message_catalog.gd": "a83b8dc6fb959bc4848491f65c1873a1f130164ad87b608026600a6c6b3ec754",
}
CLIENT = "godot-client-only"
SOURCES = ("assets", "audio", "effects", "game", "localization", "themes", "tuning", "ui", "web")
IGNORE = shutil.ignore_patterns(".DS_Store", ".git", ".godot", ".import", "__pycache__", "*.pyc", "tmp", "export", "release")


def copy_tree(src, dst):
    if src.is_symlink() or any(f.is_symlink() for f in src.rglob("*")):
        raise ValueError(f"Check links before copying {src.name}")
    shutil.copytree(src, dst, ignore=IGNORE)


def json_file(path):
    return json.loads(path.read_text(encoding="utf-8"))


def write(path, value):
    body = value if isinstance(value, str) else json.dumps(value, ensure_ascii=False, indent=2) + "\n"
    path.write_text(body, encoding="utf-8")


def section(contents, name):
    prefix = f"[{name}]\n"
    begin = contents.index(prefix) + len(prefix)
    end = contents.find("\n[", begin)
    return contents[begin:end if end >= 0 else None].strip()


def sdk_for(path, cli, cached):
    if cached:
        cached = cached.resolve()
        subprocess.run([cli, "sdk", "check", "--project", cached], check=True)
        copy_tree(cached / "addons/gamewave_sdk", path / "addons/gamewave_sdk")
        shutil.copy2(cached / "gamewave.lock.json", path)
    else:
        # Bootstrap the official CLI in this private folder only.
        subprocess.run([cli, "sdk", "install", "gamewave_sdk", "--project", path,
                        "--version", SDK], check=True)
    bundled = path / "addons/gamewave_sdk"
    if json_file(bundled / "package.json")["version"] != SDK:
        raise SystemExit("Unexpected GameWave SDK version")
    subprocess.run([cli, "sdk", "check", "--project", path], check=True)
    for filename, expected in HOST_FILES.items():
        script = bundled / "platform/ui/localization" / filename
        if hashlib.sha256(script.read_bytes()).hexdigest() != expected:
            raise ValueError(f"Paid client requires stock Host localization: {filename}")
    sync = bundled / "platform/core/runtime/game_config_sync.gd"
    if "var _reader: GameConfigReader" in sync.read_text():
        subprocess.run([sys.executable, str(ROOT / "tools/sdk_compat.py"), "--project", str(path),
                        "--edition", "paid", "--cli", str(cli)], check=True)
        subprocess.run([cli, "sdk", "check", "--project", path], check=True)
    if not re.search(r"(?m)^var _reader: Node$", sync.read_text()):
        raise ValueError("Unexpected SDK reader dependency in paid client")
    return bundled / ".templates" / CLIENT


def project_settings(template, listing):
    # Retain the campaign's actions, Jolt, display, fonts and render settings.
    # The new SDK's client template exclusively owns the Host and netfox autoloads.
    old = (ROOT / "project.godot").read_text()
    new = (template / "project.godot").read_text()
    autoload = section(new, "autoload")
    local = [v for v in section(old, "autoload").splitlines() if "res://addons/" not in v]
    if not any(v.startswith("GameState=") for v in local):
        raise ValueError("Campaign state is missing")
    identity = listing["game"]
    initial = section(old, "application")
    previous = re.search('^config/name="(.*)"', initial, re.MULTILINE)[1]
    app = section(new, "application")
    for key in ("name", "version"):
        value = json.dumps(identity[key], ensure_ascii=False)
        app, count = re.subn(f"^config/{key}=.*", lambda _: f"config/{key}={value}",
                             app, flags=re.MULTILINE)
        if count != 1:
            raise ValueError(f"Missing or duplicate template config/{key}")
    # Keep the historical desktop profile folder when the displayed name changes.
    app += '\nboot_splash/image="res://assets/gamewave-logo.png"'
    app += '\nconfig/use_custom_user_dir.macos=true\nconfig/use_custom_user_dir.windows=true'
    app += '\nconfig/use_custom_user_dir.linuxbsd=true'
    app += '\nconfig/custom_user_dir_name="Godot/app_userdata/' + previous + '"'
    app += '\nconfig/custom_user_dir_name.linuxbsd="godot/app_userdata/' + previous + '"'
    platform = section(new, "platform_sdk").replace("gamewave-local", identity["id"])
    parts = [("application", app), ("autoload", autoload + "\n" + "\n".join(local)),
             ("display", section(old, "display")), ("platform_sdk", platform),
             ("gamewave", section(old, "gamewave") + "\noffer_platform_plus=true"),
             ("gui", '\n'.join(v for v in section(old, "gui").splitlines() if ".dedicated_server" not in v))]
    for key in ("input", "input_devices", "internationalization", "layer_names", "physics", "rendering"):
        parts.append((key, section(old, key)))
    return 'config_version=5\n' + ''.join(f'\n[{key}]\n{value}\n' for key, value in parts)


def host_languages(path, listing):
    available = listing["game"]["supported_languages"]
    if (len(available) != len(set(available)) or not {"en", "zh-hant"}.issubset(available)
            or {"zh-TW", "ro", "ru"}.intersection(available)):
        raise ValueError("Review the paid Host language list")
    source = path / "localization/messages.json"
    catalog = json_file(source)
    for key, item in catalog["messages"].items():
        tr = item["translations"]
        legacy = tr.get("zh-TW")
        canonical = tr.get("zh-hant")
        if legacy and canonical and legacy != canonical:
            raise ValueError(f"Conflicting Traditional Chinese translations: {key}")
        tr["zh-hant"] = canonical or legacy
        for code in available:
            value = tr.get(code)
            if not isinstance(value, str) or not value.strip():
                raise ValueError(f"Incomplete paid client translation: {key}/{code}")
        item["translations"] = {k: tr[k] for k in available}
    write(source, catalog)
    # Keep all game UI intact. The Host policy exposes no editable options
    # and never reads or writes the desktop preview's language preference.
    shutil.copy2(HERE / "host_selection.gd.in", path / "localization/selection.gd")


def hosted_gate(path):
    # Both editions call the same checkpoint. The paid policy never grants
    # an editor shortcut, including when run directly from the staged source.
    ticket = path / "game/greyline/ticket/through_ticket.gd"
    preview = ticket.parent / "editor_preview.gd"
    shutil.copy2(HERE / "host_preview.gd.in", preview)
    source = ticket.read_text()
    if ("GW_DEBUG_CHECKPOINT" in source + preview.read_text() or "if await _access():" not in source
            or "EditorPreview.allowed()" not in source or "return true" in preview.read_text()):
        raise ValueError("Paid source must use the Host only")
    policy = (ticket.parent / "access_policy.gd").read_text()
    if "return await GameWave.reach_checkpoint()" not in policy or "GameCommerce." in policy:
        raise ValueError("The game must recheck host policy at every boundary")
    for asset in ("effects/foundry_surge/FoundrySurge.tscn",
                  "game/greyline/foundry/pressure_cue/Release.tscn",
                  "game/greyline/foundry/pressure_cue/release.gd",
                  "game/greyline/ticket/ThroughTicket.tscn"):
        if not (path / asset).is_file():
            raise ValueError(f"Required presentation missing: {asset}")


def prepare_export(target, export_target):
    """Configure only a disposable client, using the World builder's engine workarounds."""
    if export_target not in ("web", "native"):
        raise ValueError("Choose a Web or native export")
    target = target.resolve(strict=True)
    scratch = (ROOT / "tmp").resolve()
    if target == scratch or not target.is_relative_to(scratch):
        raise ValueError("Export preparation requires a private generated project")
    if json_file(target / "manifest.json").get("runtime_kind") != "client_only":
        raise ValueError("Expected a generated client_only project")
    sys.path.insert(0, str(HERE.parent))
    try:
        from build_release import prepare_scene_export
        from export_web import prepare_mobile_shaders, prepare_web_textures
    finally:
        sys.path.pop(0)
    if export_target == "web":
        prepare_web_textures(target)
        prepare_mobile_shaders(target)
    prepare_scene_export(target)


def build(target, cli, cached=None, export_target=None):
    target = target.resolve()
    if not target.is_relative_to((ROOT / "tmp").resolve()) or target == (ROOT / "tmp").resolve():
        raise ValueError("Use a new location under the project's tmp directory")
    target.mkdir(parents=True, exist_ok=False)
    listing = json_file(HERE / "client.json")
    world = json_file(ROOT / "manifest.json")
    if (listing["game"]["key"] != world["game"]["key"]
            or listing["game"]["id"] == world["game"]["id"]
            or listing["runtime_kind"] != "client_only" or listing["is_free"] is not False
            or listing["supports_party"] is not False or "commerce" in listing):
        raise ValueError("Invalid paid-client identity or policy")
    write(target / "manifest.json", listing)
    write(target / "project.godot", "config_version=5\n")
    template = sdk_for(target, cli, cached)
    for folder in SOURCES:
        copy_tree(ROOT / folder, target / folder)
    for folder in (".gamewave", "scenes", "client"):
        (target / folder).mkdir(exist_ok=True)
    shutil.copy2(template / ".gamewave/template.json", target / ".gamewave/template.json")
    shutil.copy2(ROOT / ".gamewave/fonts.json", target / ".gamewave/fonts.json")
    shutil.copy2(ROOT / "default_bus_layout.tres", target)
    shutil.copy2(ROOT / "client/ui_fonts.gd", target / "client")
    shutil.copy2(HERE / "entry.gd.in", target / "client/entry.gd")
    shutil.copy2(HERE / "Main.tscn.in", target / "scenes/Main.tscn")
    write(target / "project.godot", project_settings(template, listing))
    presets = (ROOT / "export_presets.cfg").read_text().split("[preset.2]")[0]
    if 'name="Web"' not in presets or 'name="macOS Native"' not in presets or "gamewave_internal_test" in presets:
        raise ValueError("Review the client presets before preparing a paid build")
    write(target / "export_presets.cfg", presets)
    host_languages(target, listing)
    hosted_gate(target)
    if export_target:
        prepare_export(target, export_target)
    print("PAID_SOURCE_READY", SDK, listing["game"]["id"], target)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--sdk-cache", type=Path, help="Verified project pinned to SDK " + SDK)
    parser.add_argument("--export-target", choices=("web", "native"),
                        help="Prepare a private direct export before the first engine import")
    args = parser.parse_args()
    build(args.out, os.environ.get("GAMEWAVE_CLI", "gamewave"), args.sdk_cache, args.export_target)


if __name__ == "__main__":
    main()
