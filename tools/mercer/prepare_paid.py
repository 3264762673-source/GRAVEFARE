#!/usr/bin/env python3
"""Assemble the paid host client without mutating the World checkout or publishing.

Use a new directory under tmp/. Install the exact official client SDK or reuse
a verified cache. No credentials, preview overrides, server entry or local
settings belong in the handoff. The Studio project remains an editable World.
"""

import argparse
import json
import os
from pathlib import Path
import re
import shutil
import subprocess


HERE = Path(__file__).resolve().parent
ROOT = HERE.parent.parent
SDK = "1.5.24"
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


def between(text, left, right):
    a = text.index(left)
    b = text.index(right, a + len(left))
    return text[:a] + text[b:]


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
    app = section(new, "application").replace("Cloudline Courier", identity["name"])
    app = re.sub('^config/version=.*', 'config/version="' + identity["version"] + '"', app, flags=re.MULTILINE)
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
    # The 1.5.24 Host exposes zh-hant and has no Romanian selector. Keep
    # manual author previews including Romanian in the original checkout only.
    available = listing["game"]["supported_languages"]
    source = path / "localization/messages.json"
    catalog = json_file(source)
    for key, item in catalog["messages"].items():
        tr = item["translations"]
        tr["zh-hant"] = tr.pop("zh-TW")
        item["translations"] = {k: tr[k] for k in available}
        if any(not str(value).strip() for value in item["translations"].values()):
            raise ValueError(f"Incomplete paid client translation: {key}")
    write(source, catalog)
    # Keep the company rule to auto-select English on Chinese or unknown
    # Hosts. The Host alone supplies language changes in a paid build.
    wrapper = path / "localization/game_text.gd"
    code = wrapper.read_text()
    code = between(code, "\tvar cfg := ConfigFile.new()", "\tvar data: Variant =")
    code = between(code, "static func select(", "static func language()")
    code = code.replace("## Game-owned selection. An empty preference follows the host, even during fallback.",
                        "## The platform owns selection. Keep the English fallback policy.")
    write(wrapper, code)
    pause = path / "game/hud/pause_menu.gd"
    code = between(pause.read_text(), '\t_captions[&"language"] = UiKit.label(', '\tfor bus in GameSettings.BUSES:')
    code = between(code, '\t_captions[&"language"].text =', '\t_captions[&"pause"].text =')
    write(pause, code)


def hosted_gate(path):
    # The editable World has a local rehearsal switch. Strip it from the
    # source handoff too, even though exported packs have no editor feature.
    ticket = path / "game/greyline/ticket/through_ticket.gd"
    source = between(ticket.read_text(), "\t# Opt in explicitly for a local editor walkthrough.",
                     "\t_present(chapter, false)")
    if "GW_DEBUG_CHECKPOINT" in source or "if await _access():" not in source:
        raise ValueError("Paid source must use the Host only")
    write(ticket, source)
    policy = (ticket.parent / "access_policy.gd").read_text()
    if "return await GameWave.reach_checkpoint()" not in policy or "GameCommerce." in policy:
        raise ValueError("The game must recheck host policy at every boundary")
    for asset in ("effects/foundry_surge/FoundrySurge.tscn",
                  "game/greyline/foundry/pressure_cue/Release.tscn",
                  "game/greyline/foundry/pressure_cue/release.gd",
                  "game/greyline/ticket/ThroughTicket.tscn"):
        if not (path / asset).is_file():
            raise ValueError(f"Required presentation missing: {asset}")


def build(target, cli, cached=None):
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
    print("PAID_SOURCE_READY", SDK, listing["game"]["id"], target)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--sdk-cache", type=Path, help="Verified project pinned to SDK " + SDK)
    args = parser.parse_args()
    build(args.out, os.environ.get("GAMEWAVE_CLI", "gamewave"), args.sdk_cache)


if __name__ == "__main__":
    main()
