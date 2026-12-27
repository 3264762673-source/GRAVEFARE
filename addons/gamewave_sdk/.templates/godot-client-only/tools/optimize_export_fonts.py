"""Optimize fonts in a temporary export project, preserving all characters and custom font variations."""

import argparse
from pathlib import Path
import re
import sys


TEXT_SUFFIXES = {".gd", ".tres", ".tscn", ".godot"}
SOURCE_ONLY = {".gamewave", "tmp", ".git", ".godot", ".venv", "tools", "tests", "dev", "docs", "export", "release"}


def optimize(project):
    fonts = sorted(path for path in (project / "assets/fonts").rglob("*")
                   if path.suffix.lower() in {".ttf", ".otf"})
    if not fonts:
        return
    try:
        from fontTools.ttLib import TTFont
        from fontTools.varLib.instancer import instantiateVariableFont
        from fontTools.ttLib.woff2 import haveBrotli
        if not haveBrotli:
            raise ImportError("Brotli")
    except ImportError:
        names = ", ".join(path.relative_to(project).as_posix() for path in fonts)
        total = sum(path.stat().st_size for path in fonts)
        print(f"WARNING: Skipping font optimization (fontTools or Brotli unavailable); Web package will be larger. "
              f"Skipped fonts ({total} bytes total): {names}. "
              "To optimize a temporary export copy, install fonttools and brotli in a virtual environment "
              "(pip install fonttools brotli) and run "
              "<venv>/bin/python tools/optimize_export_fonts.py --project <temp-copy-dir>.", file=sys.stderr)
        return

    resources = {path: path.read_text(encoding="utf-8") for path in project.rglob("*")
                 if path.is_file() and path.suffix in TEXT_SUFFIXES
                 and not (set(path.relative_to(project).parts[:-1]) & SOURCE_ONLY)}
    ui = project / "assets/fonts/generated/ui_font.tres"
    variations = re.findall(r'variation_opentype\s*=\s*\{([^}]*)\}', resources.get(ui, ""))
    regular_ui = bool(variations) and all(re.fullmatch(r'\s*"(?:weight|wght)"\s*:\s*400(?:\.0*)?\s*', value)
                                        for value in variations)
    custom_variations = any(path != ui and any(token in text for token in
                            ("variation_opentype", "font_set_variation_coordinates", ".find_variation("))
                            for path, text in resources.items())
    replacements = {}
    for source in fonts:
        target = source.with_suffix(".woff2")
        if target.exists():
            raise ValueError(f"Target font already exists; refusing to overwrite: {target}")
        resource_path = "res://" + source.relative_to(project).as_posix()
        direct_use = any(path != ui and resource_path in text for path, text in resources.items())
        with TTFont(source, recalcTimestamp=False) as font:
            characters = set(font.getBestCmap() or {})
            if "fvar" in font and source.parent == ui.parent and regular_ui and not custom_variations and not direct_use:
                axes = {axis.axisTag: 400 if axis.axisTag == "wght" else axis.defaultValue for axis in font["fvar"].axes}
                font = instantiateVariableFont(font, axes, inplace=True, updateFontNames=True)
            font.flavor = "woff2"
            font.save(target)
        with TTFont(target) as compressed:
            if set(compressed.getBestCmap() or {}) != characters:
                raise ValueError(f"Compressed font character coverage changed: {source}")
        replacements[resource_path] = "res://" + target.relative_to(project).as_posix()
        print(f"Font export: {source.name} ({source.stat().st_size} bytes) -> {target.name} ({target.stat().st_size} bytes)")

    for path, text in resources.items():
        updated = text
        for original, compressed in replacements.items():
            # New files receive their own UIDs on import; text resources load them by the new paths.
            updated = "\n".join(re.sub(r'\s+uid="uid://[^"]+"', "", line)
                                if line.startswith("[ext_resource ") and original in line else line
                                for line in updated.split("\n"))
            updated = updated.replace(original, compressed)
        if updated != text:
            path.write_text(updated, encoding="utf-8")
    for source in fonts:
        source.unlink()
        source.with_name(source.name + ".import").unlink(missing_ok=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--project", required=True, type=Path, help="project directory of the temporary export copy")
    args = parser.parse_args()
    project = args.project.resolve()
    if not (project / "project.godot").is_file():
        parser.error("the directory is missing project.godot")
    try:
        optimize(project)
    except (ImportError, RuntimeError, ValueError) as error:
        parser.exit(1, f"{error}\n")


if __name__ == "__main__":
    main()
