"""Explicit local-only checks of a built boot PCK with its sibling resource packs."""
from argparse import ArgumentParser
import functools
import hashlib
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import threading

ROOT = Path(__file__).resolve().parents[2]


class Directory(SimpleHTTPRequestHandler):
    def log_message(self, *args):
        pass


def run(engine, pack, out, entry=False, films=False, cinema_tiers=False, cinema_high_only=False, isolated=False):
    packs = pack.parent / 'resource-packs'
    assert (packs / 'manifest.json').is_file()
    out.mkdir(exist_ok=True, parents=True)
    with tempfile.TemporaryDirectory(dir=out) as work:
        tmp = Path(work)
        runtime = tmp/'game'
        runtime.mkdir()
        if (ROOT/'addons/webrtc_native').is_dir():
            shutil.copytree(ROOT/'addons/webrtc_native',runtime/'addons/webrtc_native')

        def execute(name, endpoint, flags, rendered=False):
            home = tmp/('cache' if name in ['cold','warm'] else name)
            home.mkdir(exist_ok=True)
            env = dict(os.environ, HOME=str(home), G2_GODOT_HOME=str(home), CHECK_OUT=str(out))
            script = ROOT/'tests/seven'/('stream_entry.gd' if rendered else 'stream_delivery.gd')
            view = ['--disable-vsync', '--resolution', '960x540', '--position', '2400,1600',
                    '--max-fps','60'] if rendered else ['--headless']
            cmd = [engine,'--path',str(runtime),'--main-pack',str(pack),
                   '--audio-driver','Dummy',*view,'--script',str(script),'--',
                   'android_audio_test','android_loading_test','--resource-packs-url='+endpoint,*flags]
            with (out/(name+'.log')).open('w') as log:
                status = subprocess.run(cmd, env=env, cwd=runtime, stdout=log, stderr=subprocess.STDOUT, timeout=240)
            text = (out/(name+'.log')).read_text(errors='replace')
            results = [json.loads(line.split(' ',1)[1]) for line in text.splitlines()
                       if line.startswith('GAMEWAVE_RESOURCE_PACK ')]
            marker = ('STREAM_OFFLINE_RESULT failures=0' if name=='blocked' else
                      'STREAM_ENTRY_RESULT ok=true' if rendered else 'STREAM_RESULT failures=0')
            if status.returncode or marker not in text or re.search(r'(?m)^(?:SCRIPT |SHADER )?ERROR:',text):
                raise RuntimeError(f"Check {out}/{name}.log")
            if not results or name=='warm' and any(row['network_bytes'] for row in results):
                raise RuntimeError(f"Missing local cache evidence: {name}")
            if '--films' in flags:
                clips = re.findall(r'(?m)^STREAM_MOVIE (\S+) (\w+)$', text)
                if len(dict(clips)) != 9:
                    raise RuntimeError('Incomplete Theora coverage')
                for file, digest in clips:
                    approved = ROOT/'assets/client/greyline/cinema'/file
                    if hashlib.sha256(approved.read_bytes()).hexdigest()!=digest:
                        raise RuntimeError('Movie differs: '+file)
            print(name, 'requests',len(results),'network_bytes',sum(r['network_bytes'] for r in results),
                  'uid_warnings',text.count('invalid UID:'),marker,flush=True)

        handler = functools.partial(Directory,directory=str(packs))
        flags = []
        if films:
            flags.append('--films')
        if cinema_tiers:
            flags.append('--cinema-tiers')
        if cinema_high_only:
            flags.append('--cinema-high-only')
        with ThreadingHTTPServer(('127.0.0.1',0),handler) as server:
            address = f'http://127.0.0.1:{server.server_port}'
            thread = threading.Thread(target=server.serve_forever,daemon=True)
            thread.start()
            try:
                if entry:
                    execute('entry',address,[],True)
                execute('cold',address,flags)
                if isolated:
                    for chapter in range(1, 6):
                        execute(f'map{chapter}', address, [f'--isolated={chapter}'])
            finally:
                server.shutdown()
                thread.join()
        # Offline, first without and then with the cache from the cold run.
        execute('blocked',address,['--offline-check'])
        execute('warm',address,flags)


if __name__=='__main__':
    parser=ArgumentParser(description=__doc__)
    parser.add_argument('pack',type=Path)
    parser.add_argument('--godot',default='godot')
    parser.add_argument('--out',type=Path,required=True)
    parser.add_argument('--entry',action='store_true')
    parser.add_argument('--films',action='store_true')
    parser.add_argument('--cinema-tiers', action='store_true',
                        help='Reconstruct and decode both high and low cinema packs')
    parser.add_argument('--cinema-high-only', action='store_true',
                        help='Reconstruct and decode only the high cinema packs')
    parser.add_argument('--isolated', action='store_true',
                        help='Also check each chapter resource set with a fresh cache and no prior maps')
    args=parser.parse_args()
    run(args.godot,args.pack.resolve(),args.out.resolve(),args.entry,args.films,args.cinema_tiers,args.cinema_high_only,args.isolated)
