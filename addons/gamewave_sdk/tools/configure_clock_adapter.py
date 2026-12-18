#!/usr/bin/env python3
"""Select the SDK clock policy in an existing GameWave project."""
import argparse
import json
from pathlib import Path
import re

LEGACY = "res://addons/gamewave_sdk/third_party/netfox/network-time-synchronizer.gd"
ADAPTER = "res://addons/gamewave_sdk/move_sync/move_sync_time_synchronizer.gd"
PLUGIN = "res://addons/gamewave_sdk/editor/plugin.cfg"


def configure(project: Path) -> None:
    settings = project / "project.godot"
    original = settings.read_bytes()
    text = original.decode("utf-8")
    newline = "\r\n" if "\r\n" in text else "\n"
    autoload = re.search(r'(?m)^NetworkTimeSynchronizer\s*=\s*"\*([^"\r\n]+)"[^\r\n]*', text)
    selected = autoload[1] if autoload else ""
    if selected.startswith("uid://"):
        for path in (LEGACY, ADAPTER):
            sidecar = project / (path.removeprefix("res://") + ".uid")
            if sidecar.is_file() and sidecar.read_text().strip() == selected:
                selected = path
                break
    if selected not in (LEGACY, ADAPTER):
        raise ValueError("Keep custom clock registrations explicit; this tool only migrates the standard Netfox Autoload")
    if not (project / ADAPTER.removeprefix("res://")).is_file():
        raise ValueError("Install the matching GameWave SDK before configuring its clock adapter")
    text = text[:autoload.start()] + 'NetworkTimeSynchronizer="*' + ADAPTER + '"' + text[autoload.end():]
    section = re.search(r'(?ms)^\[editor_plugins\][^\r\n]*\r?\n(.*?)(?=^\[|\Z)', text)
    enabled = re.search(r'(?m)^enabled\s*=\s*PackedStringArray\(([^\r\n]*)\)', section[1]) if section else None
    plugins = re.findall(r'"([^"\r\n]+)"', enabled[1]) if enabled else []
    if PLUGIN not in plugins:
        plugins.append(PLUGIN)
    value = 'enabled=PackedStringArray(' + ', '.join(json.dumps(x) for x in plugins) + ')'
    if enabled:
        start = section.start(1) + enabled.start()
        end = section.start(1) + enabled.end()
        text = text[:start] + value + text[end:]
    elif section:
        text = text[:section.start(1)] + value + newline + text[section.start(1):]
    else:
        text += newline + '[editor_plugins]' + newline + value + newline
    if text.encode() != original:
        settings.write_bytes(text.encode())


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--project", type=Path, default=Path.cwd())
    args = parser.parse_args()
    configure(args.project.resolve())
    print("SDK_CLOCK_ADAPTER_CONFIGURED")
