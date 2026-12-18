"""Real ENet team-demo acceptance; can also host nine peers for manual WebRTC."""
import argparse
import asyncio
import json
from pathlib import Path
import shutil
import socket
import tempfile

from rooms_smoke import Process

PROJECT = Path(__file__).resolve().parents[1]


class Fixture:
    def __init__(self, godot, mode, out, project=PROJECT, port=0, signaling='', rtc=0):
        self.godot, self.mode, self.out, self.project = godot, mode, out, project
        self.out.mkdir(parents=True, exist_ok=False)
        if not port:
            with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as sock:
                sock.bind(('127.0.0.1', 0))
                port = sock.getsockname()[1]
        self.port, self.signaling, self.rtc = port, signaling, rtc
        self.processes, self.controls, self.ids = [], {}, {}
        self.profiles = tempfile.TemporaryDirectory(prefix='profiles-', dir=out)
        self.clients = []
        self.server = None

    async def launch(self, name, account=None):
        project = Path(self.profiles.name) / (name + str(len(self.processes)))
        project.mkdir()
        for source in self.project.iterdir():
            if source.name == 'project.godot': continue
            if source.name == '.godot': shutil.copytree(source, project / source.name)
            else: (project / source.name).symlink_to(source.resolve(), target_is_directory=source.is_dir())
        profile = f'gamewave-sdk-tests/{self.out.name}/{name}-{len(self.processes)}'
        settings = (self.project / 'project.godot').read_text().replace('[application]', '[application]\nconfig/use_custom_user_dir=true\n' + f'config/custom_user_dir_name={json.dumps(profile)}', 1)
        (project / 'project.godot').write_text(settings.replace('move_sync/mode="rollback"', f'move_sync/mode="{self.mode}"'))
        control = Path(self.profiles.name) / (name + '-control.json')
        self.controls[name], self.ids[name] = control, 0
        control.unlink(missing_ok=True)
        args = [f'--port={self.port}', '--local-direct', '--team-match', f'--move-sync-mode={self.mode}', '--room=team-match-fixture',
                '--round-seconds=30' if self.rtc else '--round-seconds=20', f'--control={control}']
        if self.signaling: args.append('--signaling-url=' + self.signaling)
        if account is None:
            args.append('--server')
            if self.rtc: args += ['--local-webrtc', f'--rtc-port={self.rtc}']
        else: args += [f'--local-user-id={account}', f'--local-name={name}']
        process = await asyncio.create_subprocess_exec(self.godot, '--headless', '--max-fps', '60', '--path', str(project),
            '--script', 'res://tests/room_demo_driver.gd', '--', *args,
            stdout=asyncio.subprocess.PIPE, stderr=asyncio.subprocess.STDOUT)
        observed = Process(name, process, self.out / f'{name}-{len(self.processes)}.log')
        self.processes.append(observed)
        return observed

    async def until(self, label, predicate, timeout=35):
        deadline = asyncio.get_running_loop().time() + timeout
        while asyncio.get_running_loop().time() < deadline:
            for process in self.processes: process.check()
            if predicate():
                print('PASS:', label, flush=True)
                return
            await asyncio.sleep(.05)
        raise AssertionError(label + ': ' + json.dumps({p.name: p.latest for p in self.processes}))

    async def command(self, process, verb, expected='', **values):
        for attempt in range(3):
            ident = self.ids[process.name] + 1
            self.ids[process.name] = ident
            target = self.controls[process.name]
            temporary = target.with_suffix('.tmp')
            temporary.write_text(json.dumps({'id': ident, 'verb': verb, **values}))
            temporary.replace(target)
            await self.until(process.name + ' ' + verb, lambda: process.latest.get('result', {}).get('id') == ident)
            result = process.latest['result']
            if not expected and result.get('code') == 'ROOM_CHANGED' and attempt < 2:
                await asyncio.sleep(.15)  # A known rejection permits a fresh intent after the baseline.
                continue
            assert result['ok'] == (not expected), result
            if expected: assert result['code'] == expected, result
            return result

    @staticmethod
    def ready(process):
        return process.latest.get('state') == 'READY' and bool(process.latest.get('instance'))

    @staticmethod
    def playing(process):
        return bool(process.latest.get('ready_run')) and (process.latest.get('run') or {}).get('phase') == 1

    async def setup(self, browser=False):
        self.server = await self.launch('server')
        await self.until('team-demo server ready', lambda: any('ROOM_DEMO_SERVER_READY' in line for line in self.server.lines))
        for i in range(1, 10 if browser else 11):
            self.clients.append(await self.launch(f'User{i:02}', 2000 + i))
        await self.until('all native peers admitted', lambda: all(self.ready(p) for p in self.clients))
        self.sources = []
        self.browser_queues = []
        for indices in [[0, 1, 2], [3, 4]]:
            host = self.clients[indices[0]]
            made = await self.command(host, 'create', capacity=5)
            self.sources.append(made['room']['id'])
            for index in indices:
                if index != indices[0]: await self.command(self.clients[index], 'join', room=made['room']['id'])
                await self.command(self.clients[index], 'ready')
            if browser: self.browser_queues.append(host)
            else: await self.command(host, 'enqueue')
        for process in self.clients[5:9]:
            if browser: self.browser_queues.append(process)
            else: await self.command(process, 'enqueue')
        if browser: return  # Do not age tickets while waiting for manual attachment.
        await self.until('nine queued players do not start a partial match', lambda: self.server.latest.get('queued') == 9)
        assert self.server.latest['runs'] == 0
        if not browser:
            await self.command(self.server, 'match-condition', blocked=True)
            await self.command(self.clients[9], 'enqueue')
            await self.until('custom condition rejects full plans without consuming tickets', lambda: self.server.latest.get('queued') == 10 and any('TEAM_MATCH_CONDITION_REJECTED' in line for line in self.server.lines))
            assert self.server.latest['runs'] == 0 and self.server.latest['rooms'] == 2
            old = self.clients[0].latest['ticket']
            await self.command(self.clients[1], 'cancel')
            await self.until('a party member cancels its entire reservation', lambda: self.server.latest.get('queued') == 7 and all(not p.latest.get('ticket') for p in self.clients[:3]))
            result = await self.command(self.clients[0], 'enqueue')
            assert result['ticket_id'] != old
            await self.command(self.server, 'match-condition', blocked=False)

    async def queue_browser_peers(self):
        await self.until('browser admitted alongside nine native peers', lambda: all(p.latest.get('count') == 10 for p in self.clients), timeout=180)
        for process in self.browser_queues[:-1]: await self.command(process, 'enqueue')
        await self.until('nine queued players do not start a partial match', lambda: self.server.latest.get('queued') == 9)
        assert self.server.latest['runs'] == 0
        await self.command(self.browser_queues[-1], 'enqueue')

    def check_teams(self):
        run = self.server.latest['run']
        teams = {1: [], 2: []}
        for member in run['members']: teams[member['team']].append(member['display_name'])
        assert [len(teams[1]), len(teams[2])] == [5, 5], teams
        membership = {name: team for team, names in teams.items() for name in names}
        assert len({membership[f'User{i:02}'] for i in [1, 2, 3]}) == 1
        assert len({membership[f'User{i:02}'] for i in [4, 5]}) == 1
        # The custom policy rejects putting both premades against five solos.
        party_counts = {1: 0, 2: 0}
        for group in [['User01', 'User02', 'User03'], ['User04', 'User05']]:
            party_counts[membership[group[0]]] += 1
        for member in run['members']:
            if member['display_name'] not in [f'User{i:02}' for i in range(1, 6)]: party_counts[member['team']] += 1
        assert abs(party_counts[1] - party_counts[2]) <= 1, party_counts
        assert self.server.latest['queued'] == 0 and self.server.latest['rooms'] == 1
        assert all((p.latest.get('room') or {}).get('id') not in self.sources for p in self.clients)
        (self.out / 'matched-teams.json').write_text(json.dumps(teams, indent=2))
        print('PASS: exact teams, intact premades, custom party balance and atomic consumption', flush=True)
        return run['id']

    async def play(self, browser=False):
        await self.until('all peers enter the same complete run', lambda: self.server.latest.get('runs') == 1 and all(self.playing(p) for p in self.clients), timeout=180 if browser else 35)
        run_id = self.check_teams()
        assert len({p.latest['ready_run'] for p in self.clients}) == 1
        if not browser:
            old = self.clients[4]
            old.process.kill()  # Abrupt connection loss; do not wait for application shutdown first.
            await old.stop()
            self.processes.remove(old)
            replacement = await self.launch('User05', 2005)
            self.clients[4] = replacement
            await self.until('a replacement rejoins its frozen team without another start', lambda: self.playing(replacement) and replacement.latest['ready_run'] == run_id)
            await self.command(self.clients[0], 'walk', pressed=True)
            await self.until('server observes actual gameplay movement', lambda: any('TEAM_MATCH_AUTHORITATIVE_MOVEMENT' in line for line in self.server.lines))
            await self.command(self.clients[0], 'walk', pressed=False)
        await self.until('all current peers return to the lobby', lambda: all(p.latest.get('returns') == 1 and p.latest.get('map') == 'main' for p in self.clients), timeout=50)
        await self.until('run resources reclaimed with a retained room', lambda: self.server.latest.get('runs') == 0 and self.server.latest.get('rooms') == 1)
        assert sum(line.startswith('TEAM_MATCH_STARTED ') for line in self.server.lines) == 1
        print('TEAM_MATCH_SMOKE_RESULT passed ' + ('5v5 mixed transports return' if browser else '5v5 solos+premades conditions cancellation reconnect return'), flush=True)

    async def close(self):
        for process in self.processes: await process.stop()
        self.profiles.cleanup()


async def main(args):
    fixture = Fixture(args.godot, args.mode, args.out)
    try:
        await fixture.setup()
        await fixture.play()
    finally:
        await fixture.close()


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--godot', default='godot')
    parser.add_argument('--mode', choices=['snapshot', 'rollback'], default='snapshot')
    parser.add_argument('--out', required=True, type=Path)
    asyncio.run(main(parser.parse_args()))
