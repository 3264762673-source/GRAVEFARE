"""Verify all sibling mobile pack sets in a GameWave local delivery."""
import argparse
import gzip
import hashlib
import json
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from mercer.check_delivery import inspect_delivery


def verify(root: Path, source: Path):
    count, profiles = inspect_delivery(root, 'mobile', source)
    print('DELIVERY_FILES', count)
    sizes = []
    for name, item in sorted(profiles.items()):
        pck = root / item['path']
        report = json.loads((pck.parent / 'build-report.json').read_text())
        if report['boot_overlap'] or report['boot_bytes'] != pck.stat().st_size:
            raise ValueError(f"Boot overlap or size mismatch in {name}")
        catalog = pck.parent / 'resource-packs'
        packs = json.loads((catalog / 'manifest.json').read_text())['packs']
        groups = {}
        files = set()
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
                if key in files or key.startswith(('res://tests/', 'res://tools/')):
                    raise ValueError(f"Duplicate or test resource {path}")
                files.add(key)
            key = pack['id'].split('_')[0]
            groups[key] = groups.get(key,0) + len(archive)
        if not {'station','field','map1','map2','map3','map4','map5','film2','film3',
                'film4','film5','epilogue','type'}.issubset(groups):
            raise ValueError(f"Missing required groups in {name}")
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
