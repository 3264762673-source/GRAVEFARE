"""Verify native or Web split deliveries including the chapter shader plan."""
import argparse
import gzip
import hashlib
import json
import struct
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from mercer.check_delivery import inspect_delivery


# Check the actual exported import sidecars as well as authored resources.
# The first chapter can drop any ammo type, but never spawns the winged enemy.
CHAPTER_ASSETS = {
    'assets/models/V2-BLOATER/V2-BLOATER.glb.import': 'field',
    'assets/client/seven/storm.png.import': 'field',
    'assets/client/greyline/armory/Switchgear/Barrels.tres': 'freight',
    'assets/client/greyline/armory/Switchgear/Rack.tres': 'freight',
    'assets/models/V2-WINGED/V2-WINGED.glb.import': 'wings',
    'assets/models/V2-WINGED/V2-WINGED_Image_0.jpg.import': 'wings',
    'assets/models/V2-WITCH/V2-WITCH.glb.import': 'classic',
    'audio/rail_english/hitch.wav.import': 'route',
    'audio/echo/en/move.wav.import': 'map1',
    'audio/echo/en/valve.wav.import': 'map2',
    'audio/echo/en/escort.wav.import': 'map3',
    'audio/echo/en/archive.wav.import': 'map4',
    'audio/echo/en/board.wav.import': 'map5',
}


def boot_inventory(pck):
    # The v4 header stores the file base and directory offset at bytes 24 and 32.
    with pck.open('rb') as data:
        if data.read(8) != b'GDPC\x04\x00\x00\x00':
            raise ValueError(f"Unknown pack format: {pck}")
        data.seek(24)
        base, directory = struct.unpack('<QQ', data.read(16))
        data.seek(directory)
        files = {}
        for _ in range(struct.unpack('<I', data.read(4))[0]):
            length = struct.unpack('<I', data.read(4))[0]
            if length > 65536:
                raise ValueError(f"Invalid path size in {pck}")
            path = data.read(length).rstrip(b'\0').decode()
            offset, size = struct.unpack('<QQ', data.read(16))
            files['res://' + path] = (base + offset, size)
            data.seek(20, 1)
        return files


def verify(root: Path, source: Path):
    target = 'web' if (root / 'web/index.pck').is_file() else 'mobile'
    count, profiles = inspect_delivery(root, target, source)
    plan_path = 'game/greyline/quality/field_shaders.gd'
    plan = (source / plan_path).read_text().split('const CHAPTERS := ')[1]
    groups_by_map = json.loads(plan.split('\n\n')[0])
    print('DELIVERY_FILES', count)
    sizes = []
    for name, item in sorted(profiles.items()):
        pck = root / item['path']
        report = json.loads((pck.parent / 'build-report.json').read_text())
        inventory = boot_inventory(pck)
        if len(inventory) != report['boot_entries'] or 'res://' + plan_path not in inventory:
            raise ValueError(f"Missing shader plan or incorrect boot inventory in {name}")
        required = {'res://' + plan_path}
        for chapter in '12345':
            needed = {s for key, paths in groups_by_map.items() if chapter in key for s in paths}
            missing = needed - inventory.keys()
            if not needed or missing:
                raise ValueError(f"{name} map{chapter} missing shaders: {sorted(missing)}")
            required.update(needed)
            print('CHAPTER_SHADERS', name, chapter, len(needed))
        # Compare the exported plan itself so an old pack cannot pass by
        # containing a shader which that version never requested.
        with pck.open('rb') as data:
            for path in sorted(required):
                offset, size = inventory[path]
                data.seek(offset)
                if data.read(size) != (source / path.removeprefix('res://')).read_bytes():
                    raise ValueError(f"{name}: stale shader or plan {path}")
        if target == 'web':
            compressed = pck.with_suffix('.pck.gz').read_bytes()
            if gzip.decompress(compressed) != pck.read_bytes():
                raise ValueError('Web boot payload mismatch')
            report.update(boot_bytes=pck.stat().st_size, boot_gzip_bytes=len(compressed), boot_overlap=0)
        if report['boot_overlap'] or report['boot_bytes'] != pck.stat().st_size:
            raise ValueError(f"Boot overlap or size mismatch in {name}")
        catalog = pck.parent / 'resource-packs'
        packs = json.loads((catalog / 'manifest.json').read_text())['packs']
        groups = {}
        files = set()
        owners = {}
        ammo = {}
        for pack in packs:
            archive = (catalog / pack['file']).read_bytes()
            if (len(archive) > 8*1024*1024 or len(archive) != pack['compressed_bytes']
                    or hashlib.sha256(archive).hexdigest() != pack['compressed_sha256']):
                raise ValueError(f"Bad compressed payload {pack['id']}")
            body = gzip.decompress(archive)
            if (len(body) > 32*1024*1024 or len(body) != pack['bytes']
                    or hashlib.sha256(body).hexdigest() != pack['sha256'] or not body.startswith(b'GDPC')):
                raise ValueError(f"Bad payload {pack['id']}")
            for path in pack['files']:
                key = path.casefold()
                if pack['id'].startswith('station_') and key.startswith((
                        'res://assets/models/',
                        'res://assets/client/greyline/armory/', 'res://audio/field_takes/',
                        'res://audio/voice/', 'res://audio/rail_english/')):
                    raise ValueError(f"Combat asset in station: {path}")
                if path in inventory or key in files or key.startswith(('res://tests/', 'res://tools/')):
                    raise ValueError(f"Duplicate or test resource {path}")
                files.add(key)
                owners[path.removeprefix('res://')] = pack['id'].split('_')[0]
                if path.startswith('res://assets/models/PICK-AMMO-9/') and path.endswith('.import'):
                    ammo[path.rsplit('/', 1)[-1]] = pack['id']
            key = pack['id'].split('_')[0]
            groups[key] = groups.get(key,0) + len(archive)
        cinema_groups = {
            'cinema-high-t12', 'cinema-high-t23', 'cinema-high-t34', 'cinema-high-t45',
            'cinema-low-t12', 'cinema-low-t23', 'cinema-low-t34', 'cinema-low-t45',
        }
        if not {'station','field','map1','map2','map3','map4','map5','film2','film3',
                'film4','film5','epilogue','type','showcase', *cinema_groups}.issubset(groups):
            raise ValueError(f"Missing required groups in {name}")
        if (sum(p['id'].startswith('station_') for p in packs) > 2
                or sum(p['id'].startswith('showcase_') for p in packs) < 3):
            raise ValueError(f"Unexpected station and display pack boundaries in {name}")
        for path in ('FieldRegalia/performer.res', 'Spanwatch/Stamp.res', 'V2-MARINE-HD/v2_marine_anims.tres',
                     'V2-BOLTER/V2-BOLTER.glb.import', 'V2-BOLTER/V2-BOLTER_0.jpg.import',
                     'V2-CHAINSWORD/V2-CHAINSWORD.glb.import', 'V2-CHAINSWORD/V2-CHAINSWORD_0.jpg.import'):
            if owners.get('assets/models/' + path) != 'showcase':
                raise ValueError(f"{name}: missing display dependency {path}")
        if {'route', 'freight', 'wings'}.intersection(groups):
            for path, expected_group in CHAPTER_ASSETS.items():
                if owners.get(path) != expected_group:
                    raise ValueError(f"{name}: {path} expected {expected_group}, got {owners.get(path)}")
        expected = {'PICK-AMMO-9' + suffix + '.import' for suffix in (
            '.glb', '_pk_ammo9_print_albedo.png', '_pk_ammo9_print_emission.png', '_pk_palette_albedo.png'
        )}
        if (not expected.issubset(ammo) or len({ammo[k] for k in expected}) != 1
                or not ammo['PICK-AMMO-9.glb.import'].startswith('field_')):
            raise ValueError(f"Missing or split 9 mm pickup in {name}: {ammo}")
        row = {'profile':name, 'boot': report['boot_bytes'], 'gzip': report['boot_gzip_bytes'],
               'packs': len(packs), 'unique_paths':len(files), 'overlap':report['boot_overlap'],
               'download_by_group':groups}
        print('DELIVERY_RESULT', json.dumps(row))
        if row['boot'] >= 30_000_000 or row['gzip'] >= 20_000_000:
            raise ValueError(f"First package exceeds its target for {name}")
        sizes.append(row)
    return sizes


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('delivery', type=Path)
    parser.add_argument('--project', type=Path, required=True)
    args = parser.parse_args()
    verify(args.delivery.resolve(), args.project.resolve())
