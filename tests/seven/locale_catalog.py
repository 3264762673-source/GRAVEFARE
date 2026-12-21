"""Check the shipped catalog, including positional tokens and literal source strings."""
import argparse
import json
import re
from collections import Counter
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
LANGUAGES = set('en ja ko id de fr es pt ru it pl zh zh-TW'.split())
TOKEN = re.compile(r'\{[A-Za-z_][A-Za-z_0-9]*\}|%[0-9.]*[dfs]|\[/?(?:b|i|u|url|color|font_size|img)(?:=[^\]]*)?\]')
CALL = re.compile(r'(?:GameText\.text|GameState\.notify)\(\s*&?"([\w.-]+)"\s*,\s*("(?:[^"\\]|\\.)*")\s*[,)]')


def unique(pairs):
    values = dict(pairs)
    if len(values) != len(pairs):
        raise ValueError('Duplicate JSON key')
    return values


def dynamic_sources(root):
    """Read English defaults from the authored data used to construct keys at runtime."""
    def read(path):
        return (root / path).read_text(encoding='utf-8')

    def block(script, name):
        pattern = r'(?ms)^const ' + name + r'\b[^\n]+?= (\{.*?^\}|\[[^\n]*?\]$|\[.*?^\])'
        match = re.search(pattern, script)
        if not match:
            raise ValueError(f"Cannot locate {name} in script")
        return match[1]

    def pairs(code, name):
        pattern = r'^\s*(?:&?"([^"]+)"|(\d+)): ("(?:[^"\\]|\\.)*")'
        for key, index, text in re.findall(pattern, block(code, name), re.M):
            yield key or index, json.loads(text)

    def array(code, name):
        return json.loads(re.sub(r',\s*\]', ']', block(code, name)))

    story = read("game/induction/last_train_story.gd")
    beat = r'\bBeat.new\("([\w.]+)", [^,]+, [^,]+, [^,]+, [^,]+, ("(?:[^"\\]|\\.)*")'
    for code in (story, read("game/greyline/through/mail_run.gd")):
        for step, words in re.findall(beat, code):
            yield "train.line." + step, json.loads(words)
    for grouping, prefix in (("LABELS", "train."), ("HEADINGS", "train.title."), ("HINTS", "train.hint.")):
        for key, words in pairs(story, grouping):
            yield prefix + key, words

    orders = read("game/induction/orders.gd")
    for i, row in enumerate(array(orders, 'LINES')):
        for part, words in zip(('title', 'line', 'touch', 'desk'), row):
            yield f"field.{i}.{part}", words
    for action, words in pairs(orders, "CONFIRMATIONS"):
        yield "field.confirm." + action, words
    yield from pairs(read("game/induction/field_transmission.gd"), "CALLS")

    chapters = read("game/greyline/through/grey_line.gd")
    for name, prefix in (("NAMES", "through.stop."), ("BADGES", "through.badge.")):
        for i, title in enumerate(array(chapters, name), 1):
            yield prefix + str(i), title
    epilogue = read('game/induction/epilogue/field_epilogue.gd')
    titles = re.search(r'var titles: Array\[String\] = (\[.*\])', epilogue)
    if not titles:
        raise ValueError("Missing chapter result titles")
    for i, title in enumerate(json.loads(titles[1]), 1):
        yield 'through.win.' + str(i), title

    # Cover scene-configured actions as well as direct calls to GameText.
    prompt = re.compile(r'^(\w+)_key = &?"([\w.]+)"\n\1_default = ("(?:[^"\\]|\\.)*")', re.M)
    for scene in sorted((root / 'game').rglob('*.tscn')):
        for _, key, words in prompt.findall(scene.read_text(encoding='utf-8')):
            yield key, json.loads(words)

    for asset in sorted((root / "game/data/enemies").glob("*.tres")):
        script = asset.read_text(encoding="utf-8")
        enemy = re.search(r'^id = &?"([^"]+)"', script, re.M)[1]
        for field, part in (("display_name", "name"), ("killer_rule", "rule"), ("killer_advice", "advice")):
            match = re.search(r'^' + field + r' = ("(?:[^"\\]|\\.)*")$', script, re.M)
            if match and json.loads(match[1]):
                yield f"enemy.{enemy}.{part}", json.loads(match[1])


def glossary(messages):
    """Render the review sheet directly from the shipped strings."""
    sections = [
        ("Campaign", ["menu.start", "log.open", "quest.title", "seven.auto", "seven.log", "field.skip"]),
        ("Combat", ["touch.fire", "touch.melee", "field.execute_button", "touch.reload", "touch.swap", "field.dash"]),
        ("HUD", ["v2.hud.health", "v2.hud.armor", "field.swap.bolter", "field.swap.rail", "field.swap.chainsword"]),
        ("Equipment", ["field.last_light", "field.sniper", "field.night_pass", "field.cutter"]),
        ("Stations", [f"through.stop.{n}" for n in range(1, 6)]),
        ("Objectives", ["quest.high", "quest.low", "quest.west", "quest.east", "quest.cylinder", "quest.freight"]),
        ("Checkpoint", ["ticket.title", "ticket.check", "ticket.menu", "ticket.demo", "ticket.resume.here"]),
    ]
    rows = [
        "# Last Train Out terminology", "",
        "Use the same control names in prompts and input settings. A tap on the melee button",
        "can finish a staggered enemy. The rifle, sniper and saw labels indicate the next weapon.",
        "Keep the clearance cylinder distinct from the ticket for chapter access. The offline",
        "preview grants no entitlement. Only the platform can present a purchase.", "",
        "Portuguese is Brazilian. Both Chinese variants are for internal review.",
        "Edit the catalog, then run `python3 tests/seven/locale_catalog.py --write-glossary`.",
    ]
    for title, keys in sections:
        rows += ["", "## " + title, "", "| Locale | " + " | ".join(f"`{k}`" for k in keys) + " |",
                 "|" + " --- |" * (len(keys) + 1)]
        for code in "en zh ja ko id de fr es pt ru it pl zh-TW".split():
            values = [messages[key]["translations"][code].replace("|", "\\|") for key in keys]
            rows.append("| " + code + " | " + " | ".join(values) + " |")
    return "\n".join(rows) + "\n"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--write-glossary", action="store_true", help="Refresh the review sheet")
    args = parser.parse_args()
    catalog = json.loads((ROOT / 'localization/messages.json').read_text(encoding='utf-8'),
                         object_pairs_hook=unique)
    messages = catalog['messages']
    failures = []
    if catalog['source_language'] != 'en' or not messages or catalog['schema_version'] != 1:
        failures.append('Invalid catalog header')
    listing = json.loads((ROOT / 'manifest.json').read_text(encoding='utf-8'))['game']
    if listing['default_language'] != 'en' or set(listing['supported_languages']) != LANGUAGES:
        failures.append('Manifest language selection differs from the game')
    for code in LANGUAGES:
        entry = listing['translations'].get(code, {})
        if not entry.get('name') or not entry.get('description'):
            failures.append(f'{code} store listing incomplete')
    for key, item in messages.items():
        translations = item['translations']
        if set(translations) != LANGUAGES:
            failures.append(f'{key} language set mismatch {LANGUAGES ^ translations.keys()}')
        source = translations['en']
        for code, value in translations.items():
            if not isinstance(value, str) or not value.strip() or re.search(r'[\x00-\x08\ufffd]|<unk>|@@ ', value):
                failures.append(f'{key} {code} empty or invalid')
            elif sorted(TOKEN.findall(value)) != sorted(TOKEN.findall(source)) or re.search('[{}]', TOKEN.sub('', value)):
                failures.append(f'{key} {code} changed placeholders or markup')
            elif source.count('\n') > value.count('\n'):
                failures.append(f'{key} {code} lost a mandatory line break')
            elif key in ('enemy.xeno_spitter.advice', 'enemy.xeno_brute_boss.rule') and Counter(re.findall(r'\d+|%', source)) != Counter(re.findall(r'\d+|%', value)):
                failures.append(f'{key} {code} numeric condition changed')
            # Chinese prose also spells out counts such as forty-seven passengers.
            elif code not in ('zh', 'zh-TW') and Counter(re.findall(r'\d+', source)) - Counter(re.findall(r'\d+', value)):
                failures.append(f'{key} {code} lost a source number')
            elif key.startswith('upgrade.') and key.endswith('.desc'):
                # Some locales use a multiplication sign to express damage per target.
                if (sorted(re.findall('[+−%]', source)) != sorted(re.findall('[+−%]', value))
                        or value.count('×') < source.count('×')):
                    failures.append(f'{key} {code} changed a modifier')
    calls = 0
    for folder in ['game', 'audio', 'effects', 'ui', 'client']:
        for path in (ROOT / folder).rglob('*.gd'):
            script = path.read_text(encoding='utf-8')
            for key, literal in CALL.findall(script):
                calls += 1
                if key not in messages or messages[key]['translations']['en'] != json.loads(literal):
                    failures.append(f'{path.relative_to(ROOT)} {key} source mismatch {literal}')
    dynamic = list(dynamic_sources(ROOT))
    if sum(key.startswith('train.line.') for key, _ in dynamic) < 52:
        failures.append("Some story sequences are missing from the check")
    for key, literal in dynamic:
        if key not in messages or literal != messages[key]['translations']['en']:
            failures.append(f'Dynamic source mismatch {key} {literal}')
    if not failures:
        path = Path(__file__).with_name('locale_glossary.md')
        rendered = glossary(messages)
        if args.write_glossary:
            path.write_text(rendered, encoding='utf-8')
        elif not path.is_file() or path.read_text(encoding='utf-8') != rendered:
            failures.append("Stale terminology sheet. Run with --write-glossary to update it.")
    for error in failures:
        print(error)
    print(f'GRAVEFARE_CATALOG_RESULT keys={len(messages)} languages={len(LANGUAGES)} calls={calls} dynamic={len(dynamic)} failures={len(failures)}')
    return bool(failures)


if __name__ == '__main__':
    raise SystemExit(main())
