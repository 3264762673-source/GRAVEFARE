"""Subset only a private release copy. Keep catalog text, localized scene
strings, Latin extensions, Thai and punctuation in each original family.
Retain original licensed WOFF2 fallbacks for unrestricted player names.
"""
import hashlib
import json
from pathlib import Path
from fontTools import subset
from fontTools.ttLib import TTFont


def prepare(root: Path, *, catalog=False):
    fonts = root / "assets/fonts"
    text = (root / 'localization/messages.json').read_text()
    chars = set(text)
    for folder in ['client','game','ui','localization','addons/gamewave_sdk/platform/ui']:
        for file in (root / folder).rglob('*'):
            if file.suffix in ('.gd','.tscn','.json'):
                chars.update(file.read_text())
    unicodes = set(map(ord, chars)) | set(range(0x250)) | set(range(0xe00,0xe80))
    for path in sorted(fonts.glob('*/font.ttf')):
        if path.stat().st_size < 2_000_000:
            continue
        original = TTFont(path, recalcTimestamp=False)
        needed = set(original.getBestCmap()) & unicodes
        options = subset.Options()
        options.hinting = False
        options.recalc_timestamp = False
        options.name_IDs = ['*']
        worker = subset.Subsetter(options=options)
        worker.populate(unicodes=needed)
        worker.subset(original)
        if catalog:
            path = path.with_name("catalog.ttf")
        original.save(path)
        assert needed <= set(TTFont(path).getBestCmap())
        print(path, len(needed), path.stat().st_size)
    if catalog:
        return
    config = root / '.gamewave/fonts.json'
    plan = json.loads(config.read_text())
    for font in plan['fonts']:
        font['sha256'] = hashlib.sha256((root / font['filename']).read_bytes()).hexdigest()
    config.write_text(json.dumps(plan, indent=2)+'\n')


if __name__ == '__main__':
    import sys
    target = Path(sys.argv[1]).resolve()
    if not target.is_relative_to(Path(__file__).resolve().parents[2] / "tmp"):
        raise SystemExit("Use a private release copy")
    prepare(target)
