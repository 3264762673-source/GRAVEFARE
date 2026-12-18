#!/usr/bin/env python3
"""Install an editable 3D starter into an initialized World project."""
import argparse
import os
from pathlib import Path
import re
import shutil
import tempfile


def setting(text: str, section: str, key: str, value: str) -> str:
    """Replace one Godot project setting while retaining unrelated settings/comments."""
    pattern = re.compile(r'(?ms)^\[' + re.escape(section) + r'\][^\n]*\n(.*?)(?=^\[|\Z)')
    match = pattern.search(text)
    if not match:
        return text.rstrip() + f'\n\n[{section}]\n{key}={value}\n'
    body = match[1]
    entry = re.compile(r'(?m)^' + re.escape(key) + r'\s*=.*$')
    body = entry.sub(lambda _: f'{key}={value}', body) if entry.search(body) else f'{key}={value}\n' + body
    return text[:match.start(1)] + body + text[match.end(1):]


def setup(project: Path, copy_only: bool = False) -> Path:
    project = project.resolve()
    config = project / 'project.godot'
    source = project / 'addons/gamewave_sdk/docs/examples/first_3d'
    target = project / 'game/first_3d'
    backup = project / '.gamewave/first-3d-project.godot.bak'
    metadata = project / '.gamewave/template.json'
    import json
    if not metadata.is_file() or json.loads(metadata.read_text()).get('id') != 'godot-session':
        raise ValueError('Initialize a godot-session project first; Match startup is different')
    if not config.is_file() or config.is_symlink() or not (source / 'Main.tscn').is_file():
        raise ValueError('An initialized project and the installed First 3D example are required')
    for folder in (target.parent, backup.parent):
        if folder.is_symlink() or not folder.resolve().is_relative_to(project):
            raise ValueError('Starter and backup directories must stay inside the project')
    if target.exists() or target.is_symlink():
        raise ValueError('game/first_3d already exists; no files were replaced')
    if not copy_only and (backup.exists() or backup.is_symlink()):
        raise ValueError('A previous project backup exists; no files were replaced')
    original = config.read_bytes()
    edited = setting(original.decode(), 'application', 'run/main_scene', '"res://game/first_3d/Main.tscn"')
    edited = setting(edited, 'platform_sdk', 'move_sync/mode', '"rollback"')
    plugin = 'res://addons/gamewave_sdk/simulation/plugin.cfg'
    section = re.search(r'(?ms)^\[editor_plugins\]\n(.*?)(?=^\[|\Z)', edited)
    current = re.search(r'(?m)^enabled=PackedStringArray\((.*?)\)$', section[1]) if section else None
    values = re.findall(r'"([^"\n]+)"', current[1]) if current else []
    if plugin not in values:
        values.append(plugin)
    edited = setting(edited, 'editor_plugins', 'enabled',
                     'PackedStringArray(' + ', '.join(json.dumps(value) for value in values) + ')')
    target.parent.mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(prefix='.first-3d-', dir=target.parent) as temp:
        staged = Path(temp) / 'first_3d'
        shutil.copytree(source, staged, ignore=shutil.ignore_patterns('__pycache__', '*.pyc', '*.uid'))
        if config.read_bytes() != original:
            raise ValueError('project.godot changed during setup; retry after saving editor changes')
        if not copy_only:
            backup.parent.mkdir(exist_ok=True)
            with backup.open('xb') as stream:
                stream.write(original)
            new_config = Path(temp) / 'project.godot'
            new_config.write_bytes(edited.encode())
            shutil.copymode(config, new_config)
        installed = False
        try:
            staged.rename(target)
            installed = True
            if not copy_only:
                os.replace(new_config, config)
        except OSError:
            if installed:
                shutil.rmtree(target)
            if not copy_only:
                backup.unlink()
            raise
    return target


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--project', type=Path, default=Path.cwd())
    parser.add_argument('--copy-only', action='store_true', help='Copy editable scenes without changing the main scene or movement mode')
    args = parser.parse_args()
    try:
        result = setup(args.project, args.copy_only)
    except (OSError, ValueError) as error:
        parser.exit(1, f'First 3D setup failed: {error}\n')
    print(f'Created {result}')
    if not args.copy_only:
        print('Selected the copied Main scene, typed rollback and catalog plugin. Original settings: .gamewave/first-3d-project.godot.bak')
    print('Keep --local-direct and the same --port on all processes; add --server only on the server.')
    print('Persistence remains opt-in with --save-progress on both server and clients; the copied adapter uses its own 3D schema.')
