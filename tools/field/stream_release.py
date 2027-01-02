"""Generate or verify the SDK inputs shared by Studio and local GameWave builds."""
import argparse
import collections
import fnmatch
import filecmp
import json
import math
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import zlib
from stream_fonts import prepare
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from godot_import import copy_export_project

ROOT = Path(__file__).resolve().parents[2]
CATALOG = "gamewave-resource-packs.json"
STREAM_ROOT = "game/greyline/quality/StreamRoot.tscn"
STREAM_AUDIO = "game/greyline/quality/StreamAudio.tscn"
STATION_SCENE = "game/v2/menu/StationBackdrop.tscn"
SHADER_PLAN = "game/greyline/quality/field_shaders.gd"
REELS = "assets/client/greyline/reels"
MAPS = ["game/induction/FieldBelfry.tscn", "game/greyline/foundry/FieldFoundry.tscn",
        "game/greyline/yard/FieldRailyard.tscn", "game/greyline/archive/FieldReliquary.tscn",
        "game/greyline/dawn/FieldDawn.tscn"]
TRACKS = ['belfry','foundry','yard','dispatch','bridge']
FIELD_NODES = {'Player', 'EffectsDirector', 'StrikeRack', 'FieldEdge',
               'AudioDirector', 'RelayCast', 'ImpactReadout'}
# Paths assembled in calibration.gd. Only these cues are chapter-specific.
ECHO_CHAPTER = {cue: chapter for chapter, cues in enumerate((
    'move aim swap vitals ready fire blade armor reload lever scope dash',
    'valve valve_back heat', 'escort catch_up points', 'archive extract guard',
    'socket board rejoin',
), 1) for cue in cues.split()}

# Unreferenced source takes and superseded models stay in the delivery for
# compatibility. Never move an active preload to classic based on its folder.
OLD_TAKES = ('v2', 'field_score', 'ambience', 'sfx', 'enemies', 'cutscene',
             'd47', 'd48', 'field_sfx', 'field_cuts', 'seven_impact', 'seven_foley',
             'voice', 'rail_english')
OLD_MODELS = ('ENM-SCROLLER-C1', 'V2-WITCH', 'V2-MARINE', 'WPN-SQ-MINIGUN',
              'SeventhHelm', 'SeventhHarness', 'FieldHeavy')
# Godot extracts these GLB images to external textures on import. Text
# dependency traversal stops at the GLB and cannot see its imported .scn.
AMMO9 = 'assets/models/PICK-AMMO-9/PICK-AMMO-9'
AMMO9_FILES = {AMMO9 + suffix for suffix in (
    '.glb', '_pk_ammo9_print_albedo.png', '_pk_ammo9_print_emission.png',
    '_pk_palette_albedo.png',
)}


def reels(target, engine):
    with tempfile.TemporaryDirectory(dir=target.parent) as work:
        job = Path(work)
        (job / "project.godot").write_text("config_version=5\n")
        for folder in ["assets/client/greyline/cinema", "assets/client/greyline/cinema_packs/high",
                       "assets/client/greyline/cinema_packs/low", "assets/video"]:
            (job / folder).mkdir(parents=True)
            for src in (target / folder).glob("*.ogv"):
                shutil.copyfile(src, job / folder / src.name)
        subprocess.run([engine, '--headless', '--path', job, '--script',
                        ROOT / 'tools/field/pack_reels.gd'], check=True)
        shutil.move(job / REELS, target / REELS)


def defer_field_nodes(lines, names=FIELD_NODES):
    """Keep the editor scene intact. In the streamed copy only, retain node
    order and overrides, but do not load the scene until its pack is mounted."""
    scenes = {key: path for path, key in re.findall(
        r'^\[ext_resource type="PackedScene" path="([^"]+)" id="([^"]+)"\]$', '\n'.join(lines), re.M)}
    deferred = {}
    for i, line in enumerate(lines):
        match = re.fullmatch(r'\[node name="([^"]+)" parent="[^"]+" instance=ExtResource\("([^"]+)"\)\]', line)
        if match and match[1] in names:
            name, key = match.groups()
            deferred[name] = key
            lines[i] = line.replace(f'instance=ExtResource("{key}")', f'instance_placeholder="{scenes[key]}"')
    if deferred.keys() != names:
        raise ValueError(f"Missing scene instances: {names - deferred.keys()}")
    return [line for line in lines if not (line.startswith('[ext_resource ') and
            any(line.endswith(f'id="{key}"]') for key in deferred.values()))]


DISPLAY_SCENE = 'game/v2/menu/StationDisplay.tscn'


def defer_showcase(target):
    """Extract the authored marine as a unit, retaining its nested overrides."""
    backdrop = target / 'game/v2/menu/MenuBackdrop.tscn'
    source = backdrop.read_text()
    start = source.index('[node name="Marine" parent="."')
    end = source.index('[node name="Lights" ', start)
    nodes = source[start:end]
    livery = source[source.index('[sub_resource type="ShaderMaterial" id="Livery"]'):
                    source.index('[sub_resource type="ShaderMaterial" id="FloorMat"]')]
    editable = re.findall(r'^\[editable path="Marine(?:/[^"]+)?"\]\n?', source, re.M)
    ids = set(re.findall(r'ExtResource\("([^"]+)"\)', nodes + livery))
    refs = [line for line in source.splitlines(keepends=True) if line.startswith('[ext_resource ')
            and any(line.endswith(f'id="{key}"]\n') for key in ids)]
    if len(refs) != len(ids) or not editable or '2_marine' not in ids:
        raise ValueError('MenuBackdrop display dependencies changed')
    base = source.replace(nodes, '').replace(livery, '')
    for line in refs + editable:
        base = base.replace(line, '')
    if ids.intersection(re.findall(r'ExtResource\("([^"]+)"\)', base)):
        raise ValueError('Station references a deferred display dependency')
    (target / DISPLAY_SCENE).write_text('[gd_scene format=3]\n\n' + ''.join(refs) + '\n'
                                        + livery + '[node name="StationDisplay" type="Node3D"]\n\n'
                                        + nodes + ''.join(editable))
    (target / STATION_SCENE).write_text(base.rstrip() + '\n')


def configure(target, local_web=False):
    if local_web:
        cfg = target / 'export_presets.cfg'
        cfg.write_text(cfg.read_text().replace('vram_texture_compression/for_mobile=true',
                                               'vram_texture_compression/for_mobile=false'))
    # Keep source authoring references in the editable scene only.
    scene = target / 'game/GameRoot.tscn'
    lines = scene.read_text().splitlines()
    lines = [line for line in lines if not (
        (line.startswith('[ext_resource type="AudioStream"') and 'audio/greyline_music/' in line and
         not any('/'+n+'.ogg"' in line for n in ('menu', 'clear', 'death'))) or
        line.startswith(('kits = Array[AudioStream]', 'riffs = Array[AudioStream]', 'basses = Array[AudioStream]',
                         'chapters = Array[AudioStream]', 'home = ExtResource("score_home")')))]
    data = '\n'.join(defer_field_nodes(lines)) + '\n'
    (target / STREAM_ROOT).write_text(data.replace('res://audio/AudioDirector.tscn', 'res://' + STREAM_AUDIO))
    defer_showcase(target)
    # GameRoot._configure_mode mutes the old root/sudo taunts in every
    # campaign chapter. Keep the slot, without loading those seventy takes.
    # ECHO and the campaign's radio use independent players.
    audio = target / 'audio/AudioDirector.tscn'
    lines = defer_field_nodes(audio.read_text().splitlines(), {'VoicePlayer'})
    (target / STREAM_AUDIO).write_text('\n'.join(lines)+'\n')


def owners(root):
    # Only assign a dependency exclusively to a chapter if no other map,
    # persistent scene or client script has a hard dependency on it.
    seen = collections.defaultdict(set)
    def visit(k,owner):
        if owner in seen[k]:
            return
        seen[k].add(owner)
        path = root / k
        if path.suffix not in {'.tscn','.tres','.gd'} or not path.is_file():
            return
        for ref in re.findall(r'(?:path=|preload\()["\x27]res://([^"\x27]+)',path.read_text()):
            visit(ref,owner)
    # Only the live, lightweight root is required by the station. References
    # from other scripts still preclude chapter-exclusive ownership.
    visit(STREAM_ROOT, 0)
    station = set(seen)
    visit(DISPLAY_SCENE, 0)
    showcase = set(seen) - station
    # GLB-extracted images and the dynamic bolter trim are not text edges.
    showcase.update(Path(__file__).with_name("station_assets.txt").read_text().splitlines())
    for path in re.findall(r'instance_placeholder="res://([^"]+)"', (root / STREAM_ROOT).read_text()):
        visit(path, 0)
    for k in ['game/induction/passage/SouthPassage.tscn', 'game/induction/star_rail.tres',
              'assets/models/FieldGauntlet/V2-ARMS-Field.tscn', 'game/seven/quest/QuestLog.tscn',
              'game/induction/epilogue/FieldEpilogue.tscn']:
        visit(k, 0)
    for i,k in enumerate(MAPS,1):
        visit(k,i)
    chapters = {path: owners.copy() for path, owners in seen.items()}
    for folder in ['game','effects','audio','ui','client']:
        for path in (root / folder).rglob('*.gd'):
            visit(path.relative_to(root).as_posix(),0)
    return seen, station, chapters, showcase


def field_group(path, owners, chapters):
    # A hard reference from the player, results or chapter one takes priority.
    if 0 in chapters or 1 in chapters:
        return 'field'
    if path.startswith('audio/echo/'):
        chapter = ECHO_CHAPTER.get(Path(path).stem)
        return f'map{chapter}' if chapter else 'field'
    if path.startswith('assets/models/V2-WINGED/'):
        return 'wings'  # Dynamic spawns on the registry lift and final bridge.
    if path.startswith('assets/client/greyline/armory/Switchgear/'):
        return 'freight'  # Both the pickup rack and the fitted player model.
    if chapters == {3, 5}:
        return 'freight'
    if chapters == {3, 4, 5}:
        return 'route'
    if chapters == {4, 5}:
        return 'wings'
    if owners:
        return 'field'
    if path.startswith('assets/models/SeventhFurnace/'):
        return 'map2'
    if path.startswith(('audio/seven_morning/', 'game/induction/last_train/')):
        return 'map5'
    parts = path.split('/')
    if (parts[0] == 'audio' and parts[1] in OLD_TAKES and path.endswith(('.wav', '.ogg', '.mp3'))):
        return 'classic'
    if (path.startswith('assets/models/') and parts[2] in OLD_MODELS
            or path.startswith(('game/v2/', 'assets/client/greyline/armory/Firebox/'))
            or path in ('assets/client/seven/bell.png', 'assets/client/seven/pumps.png')):
        return 'classic'
    # Separately baked mobile shaders have explicit references to these
    # textures. The stock export uses the authored shaders instead.
    if path.startswith('assets/client/greyline/mobile/') and path.endswith('.png'):
        return 'classic'
    return 'field'


def mobile_weight(path, size, cost, group):
    """Relative scheduling weights calibrated against the three mobile exports.
    They are not SDK byte limits. Verify the final gzip and decoded PCKs."""
    if path.endswith('.wav'):
        return size // 5
    if path.endswith(('.glb', '.obj')):
        return min(1_400_000, size // 3)
    if path.endswith(('.jpg', '.jpeg')):
        # The shared environmental JPEGs are mostly 1k ETC2 with mipmaps.
        if group in ('field', 'freight'):
            return min(max(size * 13 // 10, 205_000), 1_400_000)
        return min(max(size * 2, 300_000), 1_800_000)
    if path.endswith('.png'):
        if path.startswith('assets/client/greyline/controls/') or path == 'assets/client/seven/pressure.png':
            return 96_000  # Size-limited UI imports, not full-resolution art.
        if path.startswith('assets/client/greyline/mobile/'):
            return size // 2
        return min(size, 2_900_000)
    return cost


def balanced_bins(files, budget=8_000_000):
    # Distribute the largest imports first. Never cross a load boundary, or
    # separate a GLB and the textures assigned to its atomic packing unit.
    count = max(1, math.ceil(sum(c for _, _, c in files) / budget))
    bins = [[0, 0, []] for _ in range(count)]
    for paths, size, cost in sorted(files, key=lambda item: (-item[2], item[0])):
        eligible = [b for b in bins if b[0] + size <= 26_500_000 and len(b[2]) + len(paths) <= 128]
        if not eligible:
            eligible = [[0, 0, []]]
            bins.extend(eligible)
        bucket = min(eligible, key=lambda b: b[1])
        bucket[0] += size
        bucket[1] += cost
        bucket[2].extend(paths)
    return [b for b in bins if b[2]]


def conservative_bins(files):
    bins = []
    for paths, size, cost in sorted(files, key=lambda item: -item[2]):
        for bucket in bins:
            if (bucket[0] + size < 26_500_000 and bucket[1] + cost < 6_100_000
                    and len(bucket[2]) + len(paths) <= 105):
                break
        else:
            bucket = [0, 0, []]
            bins.append(bucket)
        bucket[0] += size
        bucket[1] += cost
        bucket[2].extend(paths)
    return bins


def showcase_bins(files):
    # WebFixed expands the armour albedo alone to 3.83 MB. Keep it apart
    # from the skinned model + animation and the equipped props/textures.
    albedo, rig, equipment = [], [], []
    for item in files:
        path = item[0][0]
        if path.startswith('assets/models/V2-MARINE-HD/'):
            (albedo if path.endswith('.jpg') else rig).append(item)
        else:
            equipment.append(item)
    if not all((albedo, rig, equipment)):
        raise ValueError('Incomplete station display')
    return [b for group in (albedo, rig, equipment) for b in balanced_bins(group)]


def shader_plan(root, chapters):
    """Shader paths only. Do not make the station depend on any scene or texture."""
    uses = collections.defaultdict(set)
    # scene_paths, the hand assemblies and spawn/impact scenes are also
    # resolved from strings. Follow those edges without changing pack owners.
    edges = {}
    visited = set()

    def visit(path, chapter):
        if path.endswith('.gdshader'):
            uses[path].add(chapter)
            return
        if (path, chapter) in visited or not path.endswith(('.tscn', '.tres', '.gd')):
            return
        visited.add((path, chapter))
        if path == SHADER_PLAN or not (root / path).is_file():
            return
        if path not in edges:
            text = (root / path).read_text()
            edges[path] = re.findall(
                r'(?:path=|(?:pre)?load\(|instance_placeholder=|extends\s+)["\x27]res://([^"\x27]+)', text)
            # The finisher swaps to FIELD_STAGE_PATH on a deferred frame.
            # Warning effects and monster FX also use named paths.
            if path.startswith(('effects/', 'game/player/')) or path == 'game/v2/foundry/monster_prewarm.gd':
                edges[path].extend(re.findall(r'"res://([^"]+\.(?:tres|tscn|gdshader))"', text))
        for ref in edges[path]:
            visit(ref, chapter)

    fittings = (root / 'game/induction/filigree/engraver.gd').read_text()
    weapons = re.findall(r'&"(\w+)": "(\w+)"', fittings)
    if not weapons:
        raise ValueError('Missing field weapon fittings')
    visit('game/induction/passage/SouthPassage.tscn', 1)
    visit('game/induction/epilogue/FieldEpilogue.tscn', 5)
    for chapter, scene in enumerate(MAPS, 1):
        for line in (root / scene).read_text().splitlines():
            if line.startswith('scene_paths = '):
                for ref in re.findall(r'"res://([^"]+)"', line):
                    visit(ref, chapter)
        for weapon, name in weapons:
            if weapon != 'heavy_minigun' and (weapon != 'chaingun' or chapter in (3, 5)):
                visit(f'assets/client/greyline/armory/{name}.tscn', chapter)
        for path in (scene, STREAM_ROOT, DISPLAY_SCENE, 'game/v2/foundry/monster_prewarm.gd',
                     'game/induction/star_rail.tres', 'assets/models/FieldGauntlet/V2-ARMS-Field.tscn',
                     'game/seven/quest/QuestLog.tscn'):
            visit(path, chapter)
    groups = collections.defaultdict(list)
    instanced = []
    for path, owners_by_scene in chapters.items():
        if path.endswith('.gdshader') and (path not in uses or owners_by_scene - {0} - uses[path]):
            raise ValueError(f"Missing chapter shader dependency {path}: {owners_by_scene}")
    for path, maps in sorted(uses.items()):
        source = (root / path).read_text()
        groups[''.join(map(str, sorted(maps)))].append('res://' + path)
        if re.search(r'\bINSTANCE_(?:CUSTOM|ID)\b', source):
            instanced.append('res://' + path)
    data = ('extends RefCounted\n## Generated by stream_release.py --sync-root. Each digit is a chapter.\n\n'
            'const CHAPTERS := ' + json.dumps(groups, indent='\t', sort_keys=True)
            + '\n\nconst INSTANCED := ' + json.dumps(instanced, indent='\t') + '\n')
    (root / SHADER_PLAN).write_text(data)


def rules(root):
    groups = collections.defaultdict(list)
    balanced = {'station', 'field', 'freight', 'route', 'wings', 'classic',
                'map1', 'map2', 'map3', 'map4', 'map5'}
    ammo = {}
    owner, station, chapters, showcase = owners(root)
    shader_plan(root, chapters)
    omit = re.search('(?m)^exclude_filter="(.*)"', (root/'export_presets.cfg').read_text())[1].split(',')
    ignore = re.compile('|'.join(fnmatch.translate(pattern) for pattern in omit))
    for folder in ('assets','audio','game','effects','ui'):
        for file in sorted((root/folder).rglob('*')):
            if file.suffix not in {'.tscn','.tres','.res','.import'} or not file.is_file():
                continue
            source = file.with_suffix('') if file.suffix == '.import' else file
            path = source.relative_to(root).as_posix()
            if ignore.fullmatch(path) or not source.exists() or any((d/'.gdignore').exists() for d in source.parents if d.is_relative_to(root)):
                continue
            if path in [STREAM_ROOT, STREAM_AUDIO, STATION_SCENE, DISPLAY_SCENE, 'game/v2/menu/BootVeil.tscn','assets/client/greyline/greyport.png','assets/gamewave-logo.png']:
                continue
            if path.startswith('assets/fonts/') and not path.endswith('.woff2'):
                continue
            if source.suffix == '.tscn' and source.stat().st_size < 60000:
                continue
            if source.suffix == '.tres' and source.stat().st_size < 12000:
                continue
            group = 'station'
            if path.startswith(REELS+'/'):
                stem = source.stem
                tiered = re.fullmatch(r'(high|low)_transit(12|23|34|45)(?:_tail)?_\d+', stem)
                if tiered:
                    group = f'cinema-{tiered[1]}-t{tiered[2]}'
                else:
                    group = 'film'+stem[8] if stem.startswith('transit') else ('epilogue' if stem.startswith('after_two') else 'classicfilm')
            elif path.startswith('assets/fonts/generated/'):
                group = 'type'
            elif path.startswith('audio/greyline_music/'):
                track = source.stem.split('_')[0]
                if track in TRACKS:
                    group = 'map'+str(TRACKS.index(track)+1)
                elif track in ('mill','home'):
                    group = 'map2' if track=='mill' else 'map5'
            elif re.search(r'/Distant[1-5]\.res$',path):
                group = 'map'+source.stem[-1]
            elif len(owner[path])==1 and 0 not in owner[path]:
                group = 'map'+str(next(iter(owner[path])))
            elif path.startswith(('assets/v2_bastion/','assets/v2_foundry/','assets/v2_reliquary/','assets/v2_spire/','game/d54/','audio/music/')) and not owner[path]:
                group = 'classic'
            if path in showcase:
                group = 'showcase'
            elif group == 'station' and path not in station:
                group = 'field'
            if group == 'field':
                group = field_group(path, owner[path], chapters.get(path, set()))
            size = source.stat().st_size
            cost = len(zlib.compress(source.read_bytes(),1)) if source.suffix in ('.tscn','.tres','.res') else size
            # WebFixed re-encodes opaque source images including mip levels.
            # Small JPEG files can expand several times when imported.
            if group in balanced or path in AMMO9_FILES:
                cost = mobile_weight(path, size, cost, group)
            elif source.suffix.lower() in ('.jpg', '.jpeg'):
                cost = max(170000, size * 3)
            elif source.suffix.lower() == '.png':
                cost = max(12000, size * 17 // 10)
            if path in AMMO9_FILES:
                ammo[path] = (size, cost)
            else:
                groups[group].append(([path],size,cost))
    missing = AMMO9_FILES.difference(ammo)
    if missing:
        raise ValueError(f"Missing pickup imports: {sorted(missing)}")
    # Budget the four imports as one unit so even partial downloads cannot
    # expose a model before its textures. Keep both size and file limits.
    groups['field'].append((sorted(ammo), sum(s for s, _ in ammo.values()), sum(c for _, c in ammo.values())))
    packs = []
    for name, files in sorted(groups.items()):
        # Mixed archive formats need additional space for the high profile.
        budget = {'classic': 7_000_000, 'station': 5_000_000}.get(name, 8_000_000)
        if name == 'showcase':
            bins = showcase_bins(files)
        else:
            bins = balanced_bins(files, budget) if name in balanced else conservative_bins(files)
        print(name,sum(len(x[0]) for x in files),len(bins),sum(x[1] for x in files)//1000)
        for i, (_,_,names) in enumerate(bins):
            packs.append(dict(id=f'{name}_{i:02}', include=sorted(names),
                              retention='core' if name=='station' else 'standard'))
    data = dict(schema_version=2,base_url_argument='--resource-packs-url',packs=packs)
    (root / CATALOG).write_text(json.dumps(data,indent=2)+'\n')


def generate(dst, engine, local_web=False):
    # Always derive the SDK inputs from authored sources. Never take yesterday's
    # packed reels or scene copies as an input to today's routing graph.
    copy_export_project(ROOT, dst, exclude_paths=[ROOT / REELS])
    shutil.copytree(ROOT / '.gamewave', dst / '.gamewave', ignore=shutil.ignore_patterns("build-source"))
    shutil.copytree(ROOT / 'addons/gamewave_sdk', dst / 'addons/gamewave_sdk', dirs_exist_ok=True)
    configure(dst, local_web)
    prepare(dst, catalog=True)
    reels(dst, engine)
    rules(dst)
    cli = os.environ.get('GAMEWAVE_CLI') or shutil.which('gamewave') or 'gamewave'
    subprocess.run([cli, 'packs', 'check', '--project', dst], check=True)
    subprocess.run([cli, 'sdk', 'check', '--project', dst], check=True)


def root_inputs(dst, write):
    # SDK uploads the project root directly. Keep only source-format inputs
    # here, never .pck files or the compiled Schema v1 resource-packs catalog.
    files = [STREAM_ROOT, STREAM_AUDIO, STATION_SCENE, DISPLAY_SCENE, SHADER_PLAN]
    files += [p.relative_to(dst).as_posix() for p in sorted((dst / 'assets/fonts').glob('*/catalog.ttf'))]
    files += [p.relative_to(dst).as_posix() for p in sorted((dst / REELS).glob('*.res'))]
    files.append(CATALOG)
    old = {p.relative_to(ROOT).as_posix() for p in (ROOT / REELS).glob('*.res')}
    if old.difference(files):
        raise ValueError(f"Review obsolete reel sources: {sorted(old.difference(files))}")
    stale = []
    for name in files:
        source, target = dst / name, ROOT / name
        if target.is_file() and filecmp.cmp(source, target, shallow=False):
            continue
        stale.append(name)
        if write:
            target.parent.mkdir(exist_ok=True, parents=True)
            shutil.copyfile(source, target)
    if stale and not write:
        raise ValueError(f"Run stream_release.py --sync-root to refresh {stale}")
    print('ROOT_INPUTS_OK', len(files), 'updated', len(stale))


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    mode = ap.add_mutually_exclusive_group(required=True)
    mode.add_argument('--out', type=Path)
    mode.add_argument('--sync-root', action='store_true', help='Regenerate the versioned Studio source inputs')
    mode.add_argument('--check-root', action='store_true', help='Detect missing or stale Studio source inputs')
    ap.add_argument('--godot', default='godot')
    ap.add_argument('--local-web', action='store_true', help='Standalone desktop WebFixed diagnostic only')
    opts = ap.parse_args()
    tmp = ROOT / 'tmp'
    tmp.mkdir(exist_ok=True)
    (tmp / '.gdignore').touch()
    if opts.out:
        dst = opts.out.resolve()
        if not dst.is_relative_to(tmp) or dst.exists():
            ap.error('Use a fresh private directory under tmp/')
        generate(dst, opts.godot, opts.local_web)
    else:
        if opts.local_web:
            ap.error('--local-web applies only to --out')
        with tempfile.TemporaryDirectory(dir=tmp) as work:
            dst = Path(work) / 'source'
            generate(dst, opts.godot)
            root_inputs(dst, opts.sync_root)


if __name__ == '__main__':
    main()
