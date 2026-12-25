"""Export a Web game from a temporary copy, optimizing fonts while preserving the source and last successful export."""

import argparse
import re
import json
import configparser
import os
from pathlib import Path
import shutil
import tempfile

from field.mobile_shaders import prepare_mobile_shaders
from field.mobile_template import configure_phone
from build_release import prepare_scene_export, set_settings
from optimize_export_fonts import optimize
from godot_import import import_project, run_godot


def prepare_web_textures(project):
    """Match the Web preset on the disposable copy before the first import."""
    presets = configparser.ConfigParser(interpolation=None)
    presets.read(project / "export_presets.cfg")
    for section in presets.sections():
        if presets.get(section, "name", fallback="") != '"Web"':
            continue
        if presets.getboolean(
            section + ".options", "vram_texture_compression/for_mobile", fallback=False
        ):
            # Keep editor imports, native and dedicated exports independent.
            set_settings(project / "project.godot", {
                "rendering": {"textures/vram_compression/import_etc2_astc": True}
            })
        return


def configure_engine_template(project, debug):
    """Resolve the engine's bundled template only in the disposable export copy."""
    directory = os.environ.get("ENGINE_EXPORT_TEMPLATES_DIR", "")
    if not directory:
        return
    path = project / "export_presets.cfg"
    lines = path.read_text().splitlines(keepends=True)
    sections = []
    section = ""
    values = {}
    for line in lines:
        header = re.fullmatch(r"\s*\[([^\]]+)\]\s*", line)
        if header:
            section = header[1]
        sections.append(section)
        key, separator, value = line.strip().partition("=")
        if separator:
            values[section, key.strip()] = value.strip()
    preset = next((section for (section, key), value in values.items()
                   if key == "name" and value == '"Web"'
                   and values.get((section, "platform")) == '"Web"'), None)
    if preset is None:
        raise ValueError("export_presets.cfg has no Web preset named Web")
    options = preset + ".options"
    mode = "debug" if debug else "release"
    key = "custom_template/" + mode
    if values.get((options, key), '""') != '""':
        return  # Explicit project templates take precedence over the engine bundle.
    name = "web"
    if values.get((options, "variant/extensions_support")) == "true":
        name += "_dlink"
    if values.get((options, "variant/thread_support")) != "true":
        name += "_nothreads"
    template = Path(directory).expanduser().resolve() / "web" / f"{name}_{mode}.zip"
    if not template.is_file():
        raise ValueError(f"ENGINE_EXPORT_TEMPLATES_DIR: missing {mode} Web template: {template}. "
                         "Use the templates bundled with the selected Godot engine; "
                         "no other version or variant is substituted.")
    setting = f"{key}={json.dumps(str(template), ensure_ascii=False)}\n"
    for index, (line, owner) in enumerate(zip(lines, sections)):
        if owner == options and line.partition("=")[0].strip() == key:
            lines[index] = setting
            break
    else:
        header = next((index for index, line in enumerate(lines)
                       if line.strip() == f"[{options}]"), None)
        if header is None:
            lines.extend([f"\n[{options}]\n", setting])
        else:
            if not lines[header].endswith("\n"):
                lines[header] += "\n"
            lines.insert(header + 1, setting)
    path.write_text("".join(lines))


def main():
    root = Path(__file__).resolve().parents[1]
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", default=os.environ.get("GODOT_BIN", "godot"))
    parser.add_argument("--out", type=Path, default=root / "export/web")
    parser.add_argument("--debug", action="store_true", help="Export a debug build for explicit local fixtures")
    parser.add_argument("--phone-template", type=Path, help="Local 4.8 Web single-thread release template")
    args = parser.parse_args()
    if args.phone_template and args.debug:
        parser.error("The phone template is release-only")
    output = args.out.resolve()
    if root.is_relative_to(output) or (output.is_relative_to(root)
            and (len(output.relative_to(root).parts) < 2
                 or output.relative_to(root).parts[0] not in {"export", "release"})):
        parser.error("the output directory must be outside the project or in a subdirectory such as export/web or release/client")
    try:
        with tempfile.TemporaryDirectory(prefix="gamewave-web-export-") as staging:
            project = Path(staging) / "project"
            shutil.copytree(root, project, ignore=shutil.ignore_patterns(
                "tmp", ".git", ".godot", ".tools", "override.cfg", ".venv", "__pycache__", "export", "release"))
            prepare_scene_export(project)
            if args.phone_template:
                configure_phone(project, args.phone_template)
            configure_engine_template(project, args.debug)
            prepare_web_textures(project)
            prepare_mobile_shaders(project)
            optimize(project)
            import_project(args.godot, project)
            result = Path(staging) / "client"
            result.mkdir()
            run_godot(args.godot, project, "--export-debug" if args.debug else "--export-release", "Web", str(result / "index.html"))
            for suffix in ("html", "js", "wasm", "pck"):
                artifact = result / ("index." + suffix)
                if not artifact.is_file() or not artifact.stat().st_size:
                    raise RuntimeError(f"Missing export artifact: {artifact.name}")
            output.parent.mkdir(parents=True, exist_ok=True)
            if output.is_relative_to(root):
                # Keep the Godot ignore marker above the Web files so it is not published.
                (root / output.relative_to(root).parts[0] / ".gdignore").touch()
            if output.exists():
                shutil.rmtree(output)
            shutil.move(str(result), output)
        print(f"Web export complete: {output}")
    except (OSError, RuntimeError, ValueError) as error:
        parser.exit(1, f"{error}\n")


if __name__ == "__main__":
    main()
