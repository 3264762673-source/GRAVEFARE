"""Select the optional game-owned touch demo without replacing the default template."""
import argparse
from pathlib import Path
import re


def setting(text, section, key, value):
    pattern = re.compile(r"(?ms)^\[" + re.escape(section) + r"\]\n(.*?)(?=^\[|\Z)")
    match = pattern.search(text)
    if match is None:
        return text.rstrip() + f"\n\n[{section}]\n{key}={value}\n"
    entry = re.compile(r"(?m)^" + re.escape(key) + r"\s*=.*$")
    body = entry.sub(lambda _: f"{key}={value}", match[1]) if entry.search(match[1]) else f"{key}={value}\n" + match[1]
    return text[:match.start(1)] + body + text[match.end(1):]


def setup(project, emulate_touch=False):
    project = project.resolve()
    config = project / "project.godot"
    backup = project / ".gamewave/touch-demo-project.godot.bak"
    if not (project / "examples/touch_controls/Main.tscn").is_file():
        raise ValueError("The initialized game-owned touch example is required")
    if config.is_symlink() or backup.parent.is_symlink() or backup.exists():
        raise ValueError("A symlink or previous touch-demo backup exists; no files were changed")
    original = config.read_bytes()
    edited = setting(original.decode(), "application", "run/main_scene", '"res://examples/touch_controls/Main.tscn"')
    edited = setting(edited, "platform_sdk", "move_sync/mode", '"rollback"')
    inputs = re.search(r"(?ms)^\[input\]\n(.*?)(?=^\[|\Z)", edited)
    for action, key, button in [("touch_demo_primary", 70, 2), ("touch_demo_secondary", 71, 1)]:
        if inputs and re.search(r"(?m)^" + action + r"\s*=", inputs[1]):
            continue
        value = '{"deadzone": 0.2, "events": [Object(InputEventKey,"physical_keycode":' + str(key) + '), Object(InputEventJoypadButton,"device":-1,"button_index":' + str(button) + ')]}'
        edited = setting(edited, "input", action, value)
    if emulate_touch:
        edited = setting(edited, "input_devices", "pointing/emulate_touch_from_mouse", "true")
    plugin = "res://addons/gamewave_sdk/simulation/plugin.cfg"
    section = re.search(r"(?ms)^\[editor_plugins\]\n(.*?)(?=^\[|\Z)", edited)
    current = re.search(r"(?m)^enabled=PackedStringArray\((.*?)\)$", section[1]) if section else None
    plugins = re.findall(r'"([^"\n]+)"', current[1]) if current else []
    if plugin not in plugins: plugins.append(plugin)
    edited = setting(edited, "editor_plugins", "enabled", "PackedStringArray(" + ", ".join('"' + value + '"' for value in plugins) + ")")
    backup.parent.mkdir(exist_ok=True)
    with backup.open("xb") as stream: stream.write(original)
    config.write_text(edited)
    return backup


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--project", type=Path, default=Path(__file__).resolve().parents[1])
    parser.add_argument("--emulate-touch", action="store_true", help="Explicitly enable mouse-to-touch emulation for desktop testing")
    args = parser.parse_args()
    try:
        backup = setup(args.project, args.emulate_touch)
    except (OSError, ValueError) as error:
        parser.exit(1, f"Touch-demo setup failed: {error}\n")
    print(f"Selected game-owned touch demo; original settings: {backup}")


if __name__ == "__main__":
    main()
