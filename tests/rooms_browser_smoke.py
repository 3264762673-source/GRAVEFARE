"""Initialize via CLI, export Web and play one local round over WebRTC + ENet.

Requires Node's playwright module, websockets in signaling-python, the pinned
native addon and an installed Chromium browser. No hosted admission/TURN claim.
"""
import argparse
import json
import os
from pathlib import Path
import re
import shutil
import socket
import subprocess
import sys
import time

SOURCE = Path(__file__).resolve().parents[1]
SDK = SOURCE.parents[1]

def port():
    with socket.socket() as sock:
        sock.bind(('127.0.0.1', 0))
        return sock.getsockname()[1]

def wait(path, marker, seconds=40):
    deadline = time.monotonic() + seconds
    text = ''
    while time.monotonic() < deadline:
        text = path.read_text() if path.exists() else ''
        if re.search(r'^ERROR:|SCRIPT ERROR', text, re.MULTILINE):
            raise RuntimeError(text[-4000:])
        if marker in text: return
        time.sleep(.1)
    raise RuntimeError('Missing ' + marker + '\n' + text[-4000:])

BROWSER = r'''
const fs = require('node:fs');
const {chromium} = require(process.env.PLAYWRIGHT_MODULE || 'playwright');
(async () => {
  const out = process.env.ROOM_BROWSER_OUT;
  const messages = [], errors = [];
  const browser = await chromium.launch({executablePath: process.env.ROOM_BROWSER_BIN,
    headless: true, args: ['--use-angle=swiftshader', '--enable-unsafe-swiftshader']});
  try {
    const page = await browser.newPage({viewport: {width: 1100, height: 820}});
    page.on('console', msg => messages.push(msg.text()));
    page.on('pageerror', err => errors.push(String(err)));
    await page.goto(process.env.ROOM_BROWSER_URL);
    const threaded = await page.evaluate(() => window.crossOriginIsolated
      && typeof SharedArrayBuffer === 'function'
      && typeof GODOT_THREADS_ENABLED !== 'undefined' && GODOT_THREADS_ENABLED === true);
    if (!threaded) throw Error('The default World Web export must boot with thread support and cross-origin isolation');
    const deadline = Date.now() + 75000;
    let started = false, returned = false;
    while (Date.now() < deadline) {
      await page.waitForTimeout(200);
      if (!started && messages.some(s => s.includes('ROOM_BROWSER_STARTED'))) {
        started = true;
        await page.locator('canvas').click({position: {x: 450, y: 320}});
        await page.keyboard.down('ArrowRight');
        await page.waitForTimeout(1400);
        await page.keyboard.up('ArrowRight');
        await page.screenshot({path: out + '/browser-playing.png'});
      }
      if (messages.some(s => s.includes('CHAT_BROWSER_VERIFIED'))) {
        returned = true;
        await page.screenshot({path: out + '/browser-lobby.png'});
        break;
      }
    }
    fs.writeFileSync(out + '/browser-console.log', messages.join('\n'));
    fs.writeFileSync(out + '/browser-errors.json', JSON.stringify(errors));
    if (!started || !returned || errors.length || messages.some(s => /SCRIPT ERROR|Parse Error|^ERROR:/m.test(s)))
      throw Error(JSON.stringify({started, returned, errors}) + '\n' + messages.slice(-15).join('\n'));
  } finally {await browser.close();}
})().catch(err => {console.error(err); process.exitCode = 1;});
'''

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--godot', default=os.environ.get('GODOT_BIN', 'godot'))
    parser.add_argument('--cli', default='gamewave_cli')
    parser.add_argument('--node', default='node')
    parser.add_argument('--native-addon', type=Path, required=True)
    parser.add_argument('--signaling-python', required=True)
    parser.add_argument('--browser', default='/Applications/Microsoft Edge.app/Contents/MacOS/Microsoft Edge')
    parser.add_argument('--out', type=Path, required=True)
    parser.add_argument('--external-browser', action='store_true', help='Open the printed URL in the in-app browser; signal verified completion with external-browser-complete')
    parser.add_argument('--mode', choices=['snapshot', 'rollback'], default='rollback')
    parser.add_argument('--round-seconds', type=int, default=30)
    args = parser.parse_args()
    args.out.mkdir(parents=True, exist_ok=False)
    args.out = args.out.resolve()
    project, web = args.out / 'project', args.out / 'web'
    def run(name, command):
        result = subprocess.run(command, capture_output=True, text=True)
        text = result.stdout + result.stderr
        (args.out / (name + '.log')).write_text(text)
        if result.returncode or re.search(r'^ERROR:|SCRIPT ERROR', text, re.MULTILINE):
            raise RuntimeError(name + ':\n' + text[-4000:])
    run('cli-init', [args.cli, 'init', '--template', 'godot-session', '--local', str(SDK), str(project)])
    run('cli-sdk-check', [args.cli, 'sdk', 'check', '--project', str(project)])
    shutil.copytree(args.native_addon, project / 'addons/webrtc_native')
    shutil.copyfile(SOURCE / 'tests/room_browser_driver.gd', project / 'room_browser_driver.gd')
    (project / 'RoomBrowser.tscn').write_text('[gd_scene load_steps=2 format=3]\n[ext_resource type="Script" path="res://room_browser_driver.gd" id="1"]\n[node name="RoomBrowser" type="Node"]\nscript = ExtResource("1")\n')
    settings = project / 'project.godot'
    settings.write_text(re.sub(r'run/main_scene=.*', 'run/main_scene="res://RoomBrowser.tscn"', settings.read_text()).replace('move_sync/mode="rollback"', f'move_sync/mode="{args.mode}"'))
    # Godot first registers the template's font imports; validate the settled import.
    first = subprocess.run([args.godot, '--headless', '--path', str(project), '--editor', '--import', '--quit'], capture_output=True, text=True)
    (args.out / 'initial-import.log').write_text(first.stdout + first.stderr)
    run('import', [args.godot, '--headless', '--path', str(project), '--editor', '--import', '--quit'])
    web.mkdir()
    run('export', [args.godot, '--headless', '--path', str(project), '--export-debug', 'Web', str(web / 'index.html')])
    enet, rtc, signaling, http = port(), port(), port(), port()
    common = ['--local-direct', f'--port={enet}', '--room=rooms-browser-fixture', f'--signaling-url=ws://127.0.0.1:{signaling}', f'--round-seconds={args.round_seconds}']
    path = web / 'index.html'
    html = path.read_text()
    config = re.search(r'const GODOT_CONFIG = (.*);', html)
    value = json.loads(config[1])
    value['args'] = ['--', *common, '--transport=webrtc', '--local-user-id=102', '--local-name=Browser']
    path.write_text(html[:config.start(1)] + json.dumps(value) + html[config.end(1):])
    processes, handles = [], []
    def start(name, command):
        handle = (args.out / (name + '.log')).open('w')
        handles.append(handle)
        process = subprocess.Popen(command, stdout=handle, stderr=subprocess.STDOUT)
        processes.append(process)
        return args.out / (name + '.log')
    try:
        start('signaling', [args.signaling_python, str(SDK / 'templates/godot-match-game/dev/signaling_server.py'), '--port', str(signaling)])
        start('http', [sys.executable, str(Path(__file__).with_name('serve_web.py')), str(http), str(web)])
        base = [args.godot, '--headless', '--path', str(project), '--', *common]
        server = start('server', [*base, '--server', '--local-webrtc', f'--rtc-port={rtc}'])
        wait(server, 'ROOM_DEMO_SERVER_READY')
        native = start('native', [*base, '--transport=enet', '--local-user-id=101', '--local-name=Native'])
        wait(native, 'ROOM_BROWSER_QUEUED')
        assert 'ROOM_DEMO_STARTED' not in server.read_text()
        env = {**os.environ, 'ROOM_BROWSER_OUT': str(args.out), 'ROOM_BROWSER_BIN': args.browser,
               'ROOM_BROWSER_URL': f'http://127.0.0.1:{http}/index.html'}
        if args.external_browser:
            print('ROOM_BROWSER_URL ' + env['ROOM_BROWSER_URL'], flush=True)
            completion = args.out / 'external-browser-complete'
            deadline = time.monotonic() + 240
            while not completion.exists() and time.monotonic() < deadline:
                if any(p.poll() is not None for p in processes):
                    raise RuntimeError('A local fixture exited before browser verification')
                time.sleep(.2)
            if not completion.exists() or completion.read_text().strip() != 'verified':
                raise RuntimeError('External browser verification did not complete')
        else:
            result = subprocess.run([args.node, '-e', BROWSER], capture_output=True, text=True, env=env, timeout=100)
            (args.out / 'browser-run.log').write_text(result.stdout + result.stderr)
            if result.returncode: raise RuntimeError(result.stdout + result.stderr)
        wait(native, 'ROOM_BROWSER_RETURNED')
        wait(native, 'CHAT_BROWSER_VERIFIED')
        wait(native, 'CHAT_BROWSER_HISTORY_VERIFIED')
        wait(server, 'ROOM_BROWSER_AUTHORITATIVE_MOVEMENT')
        text = server.read_text()
        assert text.count('ROOM_DEMO_STARTED') == 1
        assert not re.search(r'^ERROR:|SCRIPT ERROR', text, re.MULTILINE), text[-4000:]
        print('ROOMS_BROWSER_SMOKE_RESULT passed native-enet+browser-webrtc CLI-init SDK-check authoritative-input round-return SERVER-ROOM-RUN-chat')
    finally:
        for process in processes:
            if process.poll() is None:
                process.terminate()
                try: process.wait(timeout=5)
                except subprocess.TimeoutExpired: process.kill(); process.wait()
        for handle in handles: handle.close()

if __name__ == '__main__': main()
