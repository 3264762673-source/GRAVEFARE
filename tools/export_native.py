"""Export a native PCK: macOS records a descriptor; Windows is validation-only."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile


from check_test_isolation import check_test_isolation, strip_test_material
from godot_import import copy_export_project, import_project, reject_symlink_path, run_godot
from build_release import prepare_scene_export


NATIVE_TARGETS = {
    'macos-arm64': ('macOS Native', 'macOS', 'arm64'),
    'macos-x86_64': ('macOS Native', 'macOS', 'x86_64'),
    'windows-x86_64': ('Windows Native', 'Windows Desktop', 'x86_64'),
}


def native_pack_entry(target):
    """Keep local Windows validation bytes outside publishable client descriptors."""
    prefix = 'validation/' if target == 'windows-x86_64' else 'client/native/'
    return prefix + target + '/game.pck'


def native_target(root, target):
    """Resolve a target from the installed SDK without assuming a version floor."""
    if target not in NATIVE_TARGETS:
        raise ValueError('Unsupported native target: ' + target)
    if target == 'windows-x86_64':
        metadata = json.loads((root / 'addons/gamewave_sdk/package.json').read_text())
        capabilities = metadata.get('capabilities', [])
        if not isinstance(capabilities, list) or 'native-windows-x86_64-v1' not in capabilities:
            raise ValueError('Windows export requires installed SDK capability native-windows-x86_64-v1.')
    return NATIVE_TARGETS[target]


def main():
    root = Path(__file__).resolve().parents[1]
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--godot', default=os.environ.get('GODOT_BIN', 'godot'))
    parser.add_argument('--release-dir', required=True, type=Path)
    parser.add_argument('--target', choices=tuple(NATIVE_TARGETS), default='macos-arm64')
    args = parser.parse_args()
    try:
        release = reject_symlink_path(args.release_dir, 'the release directory')
        preset_name, platform, architecture = native_target(root, args.target)
        if not release.is_dir() or release == root or root.is_relative_to(release):
            raise ValueError('Specify an existing release directory.')
        manifest_path = reject_symlink_path(release / 'manifest.json', 'the release manifest')
        manifest = json.loads(manifest_path.read_text())
        if args.target == 'windows-x86_64' and 'windows-x86_64' in manifest['client'].get('native', {}):
            raise ValueError('Local export cannot authorize a Windows runtime descriptor; preserve verified cloud artifacts unchanged.')
        game_id = manifest['game'].get('id', '')
        if not re.fullmatch(r'g_[A-Za-z0-9_]+', game_id):
            raise ValueError('Bind the game with gamewave-cli games bind first.')
        transports = [item for item in manifest['match'].get('transports', [manifest['match'].get('transport')]) if item in ('udp', 'webrtc')]
        if not transports:
            raise ValueError('Native clients require a UDP or WebRTC server listener.')
        entry = native_pack_entry(args.target)
        destination = reject_symlink_path(release / entry, 'the native pack destination')
        part_pack = reject_symlink_path(destination.with_suffix('.pck.part'), 'the temporary native pack')
        draft = None
        if args.target != 'windows-x86_64':
            draft = reject_symlink_path(manifest_path.with_suffix('.json.part'), 'the temporary release manifest')
        sdk_version = json.loads((root / 'addons/gamewave_sdk/package.json').read_text())['version']
        version = subprocess.run([args.godot, '--version'], capture_output=True, text=True)
        if version.returncode or not version.stdout.startswith('4.7.2.'):
            raise ValueError('gamewave-player-1 requires the Godot 4.7.2 exporter.')
        with tempfile.TemporaryDirectory(prefix='gamewave-native-export-') as temporary:
            project = Path(temporary) / 'project'
            copy_export_project(root, project, extra_ignore=('webrtc_native',), exclude_paths=(release,))
            strip_test_material(project)
            if not (project / 'addons/gamewave_sdk/package.json').is_file():
                raise ValueError('Required SDK addons/gamewave_sdk is missing or excluded by .gdignore.')
            settings = project / 'project.godot'
            text = settings.read_text()
            section = re.search(r'(?ms)^\[platform_sdk\]\s*\n(.*?)(?=^\[|\Z)', text)
            if not section:
                raise ValueError('The project has no platform_sdk configuration.')
            body = section.group(1)
            replacement = 'game_id=' + json.dumps(game_id)
            body = re.sub(r'(?m)^game_id\s*=.*$', replacement, body) if re.search(r'(?m)^game_id\s*=', body) else body + '\n' + replacement + '\n'
            text = text[:section.start(1)] + body + text[section.end(1):]
            # Resolve autoload UIDs to resource paths before importing the temporary project.
            uid_paths = {path.read_text().strip(): 'res://' + path.with_suffix('').relative_to(project).as_posix() for path in project.rglob('*.gd.uid')}
            for uid, path in uid_paths.items():
                text = text.replace('"*' + uid + '"', '"*' + path + '"').replace('"' + uid + '"', '"' + path + '"')
            settings.write_text(text)
            presets = project / 'export_presets.cfg'
            preset_text = presets.read_text()
            native_preset = re.search(r'(?ms)^\[preset\.(\d+)\]\s*\nname="' + re.escape(preset_name) + r'"\n.*?(?=^\[preset\.\d+\]\s*$|\Z)', preset_text)
            if not native_preset:
                raise ValueError('The project has no ' + preset_name + ' export preset.')
            section = native_preset.group()
            if re.findall(r'(?m)^platform=(.*)$', section) != [json.dumps(platform)]:
                raise ValueError('The ' + preset_name + ' preset must use platform ' + platform + '.')
            section, count = re.subn(r'(?m)^binary_format/architecture="[^"]*"$', 'binary_format/architecture="' + architecture + '"', section)
            if count != 1:
                raise ValueError('The ' + preset_name + ' preset must declare one architecture.')
            presets.write_text(preset_text[:native_preset.start()] + section + preset_text[native_preset.end():])
            prepare_scene_export(project)
            import_project(args.godot, project)
            pack = Path(temporary) / 'game.pck'
            run_godot(args.godot, project, '--export-pack', preset_name, str(pack))
            check_test_isolation(root, pack, args.godot)
            data = pack.read_bytes()
            if len(data) < 4 or data[:4] != b'GDPC':
                raise ValueError('The exporter did not produce a valid PCK.')
            entry = native_pack_entry(args.target)
            if args.target != 'windows-x86_64':
                native = manifest['client'].setdefault('native', {})
                if not isinstance(native, dict):
                    raise ValueError('The existing native manifest is invalid.')
                native[args.target] = {'runtime_id':'gamewave-player-1', 'bridge_protocol':1, 'entry':entry, 'size_bytes':len(data), 'sha256':hashlib.sha256(data).hexdigest(), 'sdk_version':sdk_version, 'transports':transports}
            destination = reject_symlink_path(release / entry, 'the native pack destination')
            part_pack = reject_symlink_path(destination.with_suffix('.pck.part'), 'the temporary native pack')
            destination.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(pack, part_pack)
            if args.target != 'windows-x86_64':
                draft = reject_symlink_path(manifest_path.with_suffix('.json.part'), 'the temporary release manifest')
                draft.write_text(json.dumps(manifest, indent=2) + '\n')
            part_pack.replace(destination)
            if args.target != 'windows-x86_64':
                reject_symlink_path(manifest_path, 'the release manifest')
                draft.replace(manifest_path)
        label = 'Windows PCK exported for validation only: ' if args.target == 'windows-x86_64' else 'Native client exported: '
        print(label + str(destination))
    except (OSError, ValueError, KeyError, RuntimeError) as error:
        parser.exit(1, str(error) + '\n')

if __name__ == '__main__':
    main()
