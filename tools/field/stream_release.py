"""Prepare a fresh GameWave Schema v2 release copy. No SDK patches or PCK surgery."""
import argparse
import collections
import fnmatch
import json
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
REELS = "assets/client/greyline/reels"
MAPS = ["game/induction/FieldBelfry.tscn", "game/greyline/foundry/FieldFoundry.tscn",
        "game/greyline/yard/FieldRailyard.tscn", "game/greyline/archive/FieldReliquary.tscn",
        "game/greyline/dawn/FieldDawn.tscn"]
TRACKS = ['belfry','foundry','yard','dispatch','bridge']


def reels(target, engine):
    with tempfile.TemporaryDirectory(dir=target.parent) as work:
        job = Path(work)
        (job / "project.godot").write_text("config_version=5\n")
        for folder in ["assets/client/greyline/cinema", "assets/video"]:
            (job / folder).mkdir(parents=True)
            for src in (target / folder).glob("*.ogv"):
                shutil.copyfile(src, job / folder / src.name)
        subprocess.run([engine, '--headless', '--path', job, '--script',
                        ROOT / 'tools/field/pack_reels.gd'], check=True)
        shutil.move(job / REELS, target / REELS)


def configure(target, local_web=False):
    cfg = target / 'export_presets.cfg'
    lines = cfg.read_text().splitlines()
    client = True
    for i,line in enumerate(lines):
        # Match the local WebFixed import without changing the Android or
        # hosted source configuration. The Studio desktop exporter rejects
        # mobile Web texture compression when no ETC2 imports exist.
        if local_web and line == 'vram_texture_compression/for_mobile=true':
            lines[i] = 'vram_texture_compression/for_mobile=false'
        if line.startswith('[preset.2]'):
            client = False
        if client and line.startswith('exclude_filter='):
            # No media transcoding. Only the original unimportable OGV files
            # are replaced by the release-only, independently mountable reels.
            lines[i] = line[:-1] + ',assets/client/greyline/cinema/*.ogv,assets/video/*.ogv,addons/gamewave_sdk/*.md"'
        if client and line.startswith('include_filter='):
            lines[i] = line.replace(',assets/video/*.ogv','').replace(',assets/client/greyline/cinema/*.ogv','')
    cfg.write_text('\n'.join(lines)+'\n')
    # Keep source authoring references in the editable scene only.
    scene = target / 'game/GameRoot.tscn'
    lines = scene.read_text().splitlines()
    lines = [line for line in lines if not (
        (line.startswith('[ext_resource type="AudioStream"') and 'audio/greyline_music/' in line and
         not any('/'+n+'.ogg"' in line for n in ('menu', 'clear', 'death'))) or
        line.startswith(('kits = Array[AudioStream]', 'riffs = Array[AudioStream]', 'basses = Array[AudioStream]',
                         'chapters = Array[AudioStream]', 'home = ExtResource("score_home")')))]
    scene.write_text('\n'.join(lines)+'\n')
    # Campaign UI only displays the localized catalog. The full fonts for
    # arbitrary chat and player names are loaded by the World client.
    normal = target / 'assets/fonts/generated/ui_font.tres'
    normal.write_text('[gd_resource type="FontVariation" format=3]\n'
                      '[ext_resource type="FontFile" path="res://assets/fonts/noto-sans-sc/font.ttf" id="1"]\n'
                      '[ext_resource type="FontFile" path="res://assets/fonts/notosanskr/font.ttf" id="2"]\n'
                      '[ext_resource type="FontFile" path="res://assets/fonts/notosansthai/font.ttf" id="3"]\n'
                      '[resource]\nbase_font = ExtResource("1")\n'
                      'fallbacks = Array[Font]([ExtResource("2"), ExtResource("3")])\n')
    # The boot screen
    # already has same-family subsets covering the entire translated catalog.
    boot = target / 'game/v2/menu/BootVeil.tscn'
    s = boot.read_text().replace('res://assets/fonts/generated/ui_font.tres','res://assets/fonts/notosanskr/font.ttf')
    s = s.replace('[ext_resource type="Font" path="res://assets/fonts/notosanskr/font.ttf"',
                  '[ext_resource type="FontFile" path="res://assets/fonts/notosanskr/font.ttf"')
    s = s.replace('id="font_intl"]','id="font_intl"]\n[ext_resource type="FontFile" path="res://assets/fonts/notosansthai/font.ttf" id="font_thai"]')
    boot.write_text(s.replace('([ExtResource("font_intl")])','([ExtResource("font_intl"), ExtResource("font_thai")])'))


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
    for i,k in enumerate(MAPS,1):
        visit(k,i)
    for k in ['game/GameRoot.tscn','game/v2/menu/V2MainMenu.tscn','game/induction/passage/SouthPassage.tscn']:
        visit(k,0)
    for folder in ['game','effects','audio','ui','client']:
        for path in (root / folder).rglob('*.gd'):
            visit(path.relative_to(root).as_posix(),0)
    return seen


def rules(root):
    groups = collections.defaultdict(list)
    owner = owners(root)
    # Recorded cold station dependencies, including dynamically built paths.
    # Every other shared asset waits for a chapter selection.
    station = set(Path(__file__).with_name("station_assets.txt").read_text().splitlines())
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
            if path in ['game/v2/menu/BootVeil.tscn','assets/client/greyline/greyport.png','assets/gamewave-logo.png']:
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
            if group == 'station' and path not in station and 0 not in owner[path]:
                group = 'field'
            if path.startswith('assets/client/greyline/armory/') and path.endswith('/Rack.tres'):
                group = 'station'
            # PICK-AMMO-9 is referenced by the station pickup scene. Keep its
            # imported mesh and all three external textures in the same core
            # pack so chapter two never resolves a texture from a later pack.
            elif path.startswith('assets/models/PICK-AMMO-9/'):
                group = 'station'
            size = source.stat().st_size
            cost = len(zlib.compress(source.read_bytes(),1)) if source.suffix in ('.tscn','.tres','.res') else size
            # WebFixed re-encodes opaque source images including mip levels.
            # Small JPEG files can expand several times when imported.
            if source.suffix.lower() in ('.jpg', '.jpeg'):
                cost = max(170000, size * 3)
            elif source.suffix.lower() == '.png':
                cost = max(12000, size * 17 // 10)
            groups[group].append((path,size,cost))
    packs = []
    for name, files in sorted(groups.items()):
        # Conservative dual budgets, then verify the imported artifacts.
        bins=[]
        for path, size, cost in sorted(files,key=lambda f:-f[2]):
            for bucket in bins:
                if bucket[0]+size < 26500000 and bucket[1]+cost < 6100000 and len(bucket[2]) < 105:
                    break
            else:
                bucket=[0,0,[]]
                bins.append(bucket)
            bucket[0]+=size
            bucket[1]+=cost
            bucket[2].append(path)
        print(name,len(files),len(bins),sum(x[1] for x in files)//1000)
        for i, (_,_,names) in enumerate(bins):
            packs.append(dict(id=f'{name}_{i:02}', include=sorted(names),
                              retention='core' if name=='station' else 'standard'))
    data = dict(schema_version=2,base_url_argument='--resource-packs-url',packs=packs)
    (root/'gamewave-resource-packs.json').write_text(json.dumps(data,indent=2)+'\n')


def main():
    ap=argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--out',type=Path,required=True)
    ap.add_argument('--godot',default='godot')
    ap.add_argument('--local-web',action='store_true', help='Standalone desktop WebFixed diagnostic only')
    opts=ap.parse_args()
    dst=opts.out.resolve()
    if not dst.is_relative_to(ROOT/'tmp') or dst.exists():
        ap.error('Use a fresh private directory under tmp/')
    (ROOT/'tmp').mkdir(exist_ok=True)
    (ROOT/'tmp/.gdignore').touch()
    copy_export_project(ROOT,dst)
    shutil.copytree(ROOT/'.gamewave',dst/'.gamewave')
    # Preserve the complete SDK lock including its .gdignore templates.
    shutil.copytree(ROOT/'addons/gamewave_sdk',dst/'addons/gamewave_sdk',dirs_exist_ok=True)
    prepare(dst)
    reels(dst,opts.godot)
    configure(dst, opts.local_web)
    rules(dst)
    subprocess.run(['gamewave','packs','check','--project',dst],check=True)
    subprocess.run(['gamewave','sdk','check','--project',dst],check=True)


if __name__=='__main__':
    main()
