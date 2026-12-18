"""Export a CLI-initialized game and accept one in-app browser plus nine ENet peers.

Open the printed URL, move during the round, inspect playing/returned screenshots
and console, then write browser-result.json to the output directory. This driver
never substitutes a native process for browser acceptance.
"""
import argparse
import asyncio
import json
import os
from pathlib import Path
import re
import shutil
import socket
import subprocess
import sys

from team_match_smoke import Fixture, PROJECT

SDK = PROJECT.parents[1]


def port():
    with socket.socket() as sock:
        sock.bind(('127.0.0.1', 0))
        return sock.getsockname()[1]


def checked(out, name, command):
    result = subprocess.run(command, capture_output=True, text=True, timeout=180)
    value = result.stdout + result.stderr
    (out / (name + '.log')).write_text(value)
    if result.returncode or re.search(r'^ERROR:|SCRIPT ERROR', value, re.MULTILINE):
        raise RuntimeError(name + ':\n' + value[-5000:])


async def main(args):
    args.out.mkdir(parents=True, exist_ok=False)
    project, web = args.out / 'project', args.out / 'web'
    checked(args.out, 'cli-init', [args.cli, 'init', '--template', 'godot-session', '--local', str(SDK), str(project)])
    checked(args.out, 'sdk-check', [args.cli, 'sdk', 'check', '--project', str(project)])
    shutil.copytree(args.native_addon, project / 'addons/webrtc_native')
    (project / 'tests').mkdir(exist_ok=True)
    shutil.copy2(PROJECT / 'tests/room_demo_driver.gd', project / 'tests/room_demo_driver.gd')
    settings = project / 'project.godot'
    settings.write_text(re.sub(r'run/main_scene=.*', 'run/main_scene="res://examples/team_match/Main.tscn"',
        settings.read_text()))
    first = subprocess.run([args.godot, '--headless', '--path', str(project), '--editor', '--import', '--quit'], capture_output=True, text=True, timeout=90)
    (args.out / 'initial-import.log').write_text(first.stdout + first.stderr)
    checked(args.out, 'import', [args.godot, '--headless', '--path', str(project), '--editor', '--import', '--quit'])
    checked(args.out, 'export', [sys.executable, str(project / 'tools/export_web.py'), '--godot', args.godot, '--debug', '--out', str(web)])
    enet, rtc, signaling, http = port(), port(), port(), port()
    common = ['--local-direct', f'--port={enet}', '--room=team-match-fixture', f'--signaling-url=ws://127.0.0.1:{signaling}',
              '--round-seconds=30', '--auto-queue', '--transport=webrtc', '--local-user-id=2010', '--local-name=Browser']
    index = web / 'index.html'
    html = index.read_text()
    match = re.search(r'const GODOT_CONFIG = (.*);', html)
    value = json.loads(match[1])
    value['args'] = ['--', *common]
    index.write_text(html[:match.start(1)] + json.dumps(value) + html[match.end(1):])
    fixture = Fixture(args.godot, 'snapshot', args.out / 'native', project, enet, f'ws://127.0.0.1:{signaling}', rtc)
    processes, handles = [], []
    def start(name, command):
        handle = (args.out / (name + '.log')).open('w')
        handles.append(handle)
        processes.append(subprocess.Popen(command, stdout=handle, stderr=subprocess.STDOUT))
    try:
        start('signaling', [args.signaling_python, str(SDK / 'templates/godot-match-game/dev/signaling_server.py'), '--port', str(signaling)])
        start('http', [sys.executable, str(Path(__file__).with_name('serve_web.py')), str(http), str(web)])
        await fixture.setup(browser=True)
        url = f'http://127.0.0.1:{http}/index.html'
        (args.out / 'browser-request.json').write_text(json.dumps({'url': url}))
        print('TEAM_BROWSER_READY ' + url, flush=True)
        await fixture.queue_browser_peers()
        await fixture.play(browser=True)
        await fixture.until('browser input reaches authoritative gameplay', lambda: any('TEAM_MATCH_AUTHORITATIVE_MOVEMENT' in line for line in fixture.server.lines))
        result = args.out / 'browser-result.json'
        await fixture.until('browser observations recorded', result.exists, timeout=180)
        record = json.loads(result.read_text())
        assert record.get('started') and record.get('returned') and record.get('screenshots_viewed') and not record.get('errors'), record
        print('TEAM_MATCH_BROWSER_RESULT passed CLI-init SDK-check 5v5 WebRTC+ENet authoritative-input lobby-return', flush=True)
    finally:
        await fixture.close()
        for process in processes:
            if process.poll() is None:
                process.terminate()
                try: process.wait(timeout=5)
                except subprocess.TimeoutExpired: process.kill(); process.wait()
        for handle in handles: handle.close()


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--godot', default=os.environ.get('GODOT_BIN', 'godot'))
    parser.add_argument('--cli', default='gamewave_cli')
    parser.add_argument('--native-addon', type=Path, required=True)
    parser.add_argument('--signaling-python', required=True)
    parser.add_argument('--out', type=Path, required=True)
    asyncio.run(main(parser.parse_args()))
