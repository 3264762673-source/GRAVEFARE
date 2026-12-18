"""Exercise the optional rooms demo with independent real ENet processes."""
import argparse
import asyncio
import json
import os
from pathlib import Path
import shutil
import socket
import tempfile

PROJECT = Path(__file__).resolve().parents[1]

class Process:
    def __init__(self, name, process, log):
        self.name, self.process = name, process
        self.latest, self.lines = {}, []
        self.log = log.open('w')
        self.reader = asyncio.create_task(self.read())
    async def read(self):
        while raw := await self.process.stdout.readline():
            line = raw.decode(errors='replace').strip()
            self.lines.append(line)
            self.log.write(line + '\n')
            self.log.flush()
            if line.startswith('ROOM_SAMPLE '): self.latest = json.loads(line.removeprefix('ROOM_SAMPLE '))
    def check(self):
        if self.process.returncode is not None or any('SCRIPT ERROR' in x or 'ERROR:' in x for x in self.lines):
            raise AssertionError(self.name + ':\n' + '\n'.join(self.lines[-45:]))
    async def stop(self):
        if self.process.returncode is None: self.process.terminate()
        await self.process.wait()
        await self.reader
        self.log.close()

async def main(godot, mode, boundaries=False):
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as sock:
        sock.bind(('127.0.0.1', 0))
        port = sock.getsockname()[1]
    logs = Path(tempfile.mkdtemp(prefix='godot-rooms-smoke-'))
    print('Logs:', logs, flush=True)
    processes, controls, ids = [], {}, {}
    profiles = tempfile.TemporaryDirectory(prefix='godot-rooms-profiles-')
    async def launch(name, account=None):
        project = Path(profiles.name) / (name + str(len(processes)))
        project.mkdir()
        for source in PROJECT.iterdir():
            if source.name == 'project.godot': continue
            if source.name == '.godot': shutil.copytree(source, project / source.name)
            else: (project / source.name).symlink_to(source.resolve(), target_is_directory=source.is_dir())
        profile = f'gamewave-sdk-tests/{logs.name}/{name}-{len(processes)}'
        settings = (PROJECT / 'project.godot').read_text().replace('[application]', '[application]\nconfig/use_custom_user_dir=true\n' + f'config/custom_user_dir_name={json.dumps(profile)}', 1)
        (project / 'project.godot').write_text(settings.replace('move_sync/mode="rollback"', f'move_sync/mode="{mode}"'))
        control = Path(profiles.name) / (name + '-control.json')
        controls[name] = control
        control.unlink(missing_ok=True)
        ids[name] = 0
        args = [f'--port={port}', '--local-direct', '--round-seconds=15', f'--control={control}']
        if account is None: args += ['--server', '--room-faults', '--max-rooms=1' if boundaries else '--max-rooms=32']
        else: args += [f'--local-user-id={account}', f'--local-name={name}']
        proc = await asyncio.create_subprocess_exec(godot, '--headless', '--path', str(project), '--script', 'res://tests/room_demo_driver.gd', '--', *args,
            stdout=asyncio.subprocess.PIPE, stderr=asyncio.subprocess.STDOUT)
        observed = Process(name, proc, logs / (name + f'-{len(processes)}.log'))
        processes.append(observed)
        return observed
    async def until(label, predicate, timeout=30):
        deadline = asyncio.get_running_loop().time() + timeout
        while asyncio.get_running_loop().time() < deadline:
            for process in processes: process.check()
            if predicate():
                print('PASS:', label, flush=True)
                return
            await asyncio.sleep(.05)
        raise AssertionError(label + ': ' + json.dumps({p.name: p.latest for p in processes}))
    async def command(process, verb, expected='', **values):
        ident = ids.get(process.name, 0) + 1
        ids[process.name] = ident
        target = controls[process.name]
        temp = target.with_suffix('.tmp')
        temp.write_text(json.dumps({'id': ident, 'verb': verb, **values}))
        temp.replace(target)
        await until(process.name + ' ' + verb, lambda: process.latest.get('result', {}).get('id') == ident)
        result = process.latest['result']
        assert result['ok'] == (not expected), result
        if expected: assert result['code'] == expected, result
        return result
    def ready(p): return p.latest.get('state') == 'READY' and bool(p.latest.get('instance'))
    def room(p): return p.latest.get('room') or {}
    def playing(p): return bool(p.latest.get('ready_run')) and p.latest.get('run', {}).get('phase') == 1
    try:
        server = await launch('server')
        await until('server listener ready', lambda: any('ROOM_DEMO_SERVER_READY' in x for x in server.lines))
        alice = await launch('Alice', 1001)
        bob = await launch('Bob', 1002)
        carol = await launch('Carol', 1003)
        dave = await launch('Dave', 1004)
        await until('four admitted clients negotiate rooms without MPS Lobby', lambda: all(ready(p) for p in [alice,bob,carol,dave]))
        if boundaries:
            created = await command(alice, 'create', capacity=2)
            source = created['room']['id']
            await command(bob, 'join', room=source)
            await command(carol, 'create', expected='ROOM_CAPACITY', capacity=2)
            await command(carol, 'enqueue')
            await command(dave, 'enqueue')
            await asyncio.sleep(.4)
            assert server.latest.get('rooms') == 1 and server.latest.get('runs') == 0
            assert carol.latest['ticket'] and dave.latest['ticket']
            await command(alice, 'ready')
            await command(bob, 'ready')
            await command(alice, 'enqueue')
            await until('max_rooms=1 reclaims the selected source and starts four peers', lambda: all(playing(p) for p in [alice,bob,carol,dave]))
            assert room(alice)['id'] != source and server.latest['rooms'] == 1
            assert sorted([m['team'] for m in room(alice)['members']]) == [1,1,2,3]
            await until('capacity-bound match returns all peers', lambda: all(p.latest.get('returns',0) == 1 for p in [alice,bob,carol,dave]))
            for p in [alice,bob,carol,dave]: await command(p, 'leave')
            created = await command(alice, 'create', capacity=2, data={'slow_prepare':True,'prepare_seconds':12})
            await command(bob, 'join', room=created['room']['id'])
            await command(alice, 'ready')
            await command(bob, 'ready')
            accepted = await command(alice, 'start')
            run_id = accepted['run']['id']
            await until('async prepare has started', lambda: any('ROOM_FAULT_PREPARE_BEGIN ' + run_id in x for x in server.lines))
            await bob.stop()
            processes.remove(bob)
            bob = await launch('Bob',1002)
            await until('reconnected client subscribes during prepare', lambda: ready(bob) and bob.latest['map'] == 'main' and (bob.latest.get('run') or {}).get('id') == run_id)
            assert (bob.latest.get('run') or {}).get('phase') == 0
            assert alice.latest['map'] == 'main' and not alice.latest['arrivals'].get(accepted['run']['map_id'])
            assert not any('ROOM_DEMO_STARTED ' + run_id in x for x in server.lines)
            await until('prepared reconnect enters the frozen run', lambda: playing(alice) and playing(bob))
            run_map = accepted['run']['map_id']
            assert alice.latest['arrivals'][run_map] == bob.latest['arrivals'][run_map] == 1
            assert sum('ROOM_DEMO_STARTED ' + run_id in x for x in server.lines) == 1
            await until('async-prepare reconnect returns normally', lambda: alice.latest.get('returns',0) == 2 and bob.latest.get('returns',0) == 1)
            print('ROOMS_BOUNDARY_RESULT passed capacity-reclamation prepare-reconnect single-arrival',flush=True)
            return
        peers = [alice, bob, carol, dave]
        def seen(p, text): return text in p.latest.get('chat_seen', [])
        await until('runtime chat negotiated for all clients', lambda: all(p.latest.get('chat_scopes', [False])[0] for p in peers))
        await command(alice, 'chat', scope=0, text='server-before-room')
        await until('SERVER chat reaches all four clients', lambda: all(seen(p, 'server-before-room') for p in peers))
        await command(alice, 'chat', expected='CHAT_SCOPE_UNAVAILABLE', scope=1, text='no-room')
        instance = alice.latest['instance']
        session_object = alice.latest['session_object']
        created = await command(alice, 'create', capacity=2)
        first_room = created['room']['id']
        await command(bob, 'list')
        await command(bob, 'join', room=first_room)
        await command(carol, 'join', expected='ROOM_FULL', room=first_room)
        await until('room chat follows authoritative membership', lambda: all(p.latest['chat_scopes'][1] for p in [alice, bob]))
        await command(alice, 'chat', scope=1, text='private-room-a')
        await until('ROOM chat reaches its members', lambda: all(seen(p, 'private-room-a') for p in [alice, bob]))
        await command(bob, 'start', expected='ROOM_HOST_REQUIRED')
        await command(alice, 'ready')
        await command(bob, 'ready')
        started = await command(alice, 'start')
        first_run = started['run']['id']
        repeated = await command(alice, 'start')
        assert repeated['run']['id'] == first_run
        await until('first group is gameplay ready in its isolated map', lambda: playing(alice) and playing(bob))
        assert carol.latest['map'] == 'main' and not carol.latest['run']
        second = await command(carol, 'create', capacity=2)
        await command(dave, 'join', room=second['room']['id'])
        await command(carol, 'ready')
        await command(dave, 'ready')
        await command(carol, 'start')
        await until('two independent groups play in one Pod', lambda: playing(alice) and playing(carol))
        assert alice.latest['map'] != carol.latest['map']
        await until('both RUN audiences are available', lambda: all(p.latest['chat_scopes'][2] for p in peers))
        await command(alice, 'chat', scope=2, text='private-run-a')
        await command(carol, 'chat', scope=2, text='private-run-b')
        await until('each RUN receives only its own message', lambda: all(seen(p, 'private-run-a') for p in [alice,bob]) and all(seen(p, 'private-run-b') for p in [carol,dave]))
        await command(dave, 'chat', scope=0, text='server-delivery-barrier')
        await until('reliable delivery barrier arrives at all four clients', lambda: all(seen(p, 'server-delivery-barrier') for p in peers))
        assert all(not seen(p, 'private-room-a') and not seen(p, 'private-run-a') for p in [carol,dave])
        assert all(not seen(p, 'private-run-b') for p in [alice,bob])
        print('PASS: no ROOM/RUN cross-audience publication', flush=True)
        await until('each group replicates only its own two entities', lambda: all(len(p.latest.get('positions',{})) == 2 for p in [alice,bob,carol,dave]))
        await until('both groups return with a usable lobby and retained rooms', lambda: all(p.latest.get('returns',0) >= 1 and room(p).get('phase') == 0 for p in [alice,bob,carol,dave]))
        assert all(not m['ready'] for m in room(alice)['members'])
        await until('return retires RUN and clears its history while retaining ROOM', lambda: all(p.latest['chat_scopes'] == [True,True,False] and p.latest['run_history'] == 0 for p in peers))
        await command(alice, 'chat', expected='CHAT_SCOPE_UNAVAILABLE', scope=2, text='retired-run')
        await command(alice, 'chat', scope=1, text='room-after-run')
        await until('retained ROOM still chats after return', lambda: seen(bob, 'room-after-run'))
        assert alice.latest['instance'] == instance and alice.latest['session_object'] == session_object
        await command(alice, 'ready')
        await command(bob, 'ready')
        second_run = (await command(alice, 'start'))['run']['id']
        assert first_run != second_run
        await until('second run reuses the same group and session', lambda: playing(alice) and playing(bob))
        await until('second run returns without retiring the server', lambda: alice.latest.get('returns',0) == 2 and room(alice).get('phase') == 0)
        for p in [alice,bob,carol,dave]: await command(p, 'leave')
        await command(alice, 'enqueue')
        await command(alice, 'cancel')
        assert not alice.latest['ticket'] and not room(alice)
        await command(alice, 'enqueue')
        await command(bob, 'enqueue')
        await until('local FIFO queue forms and starts a room', lambda: playing(alice) and playing(bob))
        assert room(alice)['id'] == room(bob)['id']
        await bob.stop()
        processes.remove(bob)
        bob = await launch('Bob', 1002)
        await until('a returning account rejoins its frozen run without restarting it', lambda: ready(bob) and playing(bob) and room(bob).get('id') == room(alice).get('id'))
        await until('matched group also returns to lobby', lambda: alice.latest.get('returns',0) == 3 and room(alice).get('phase') == 0)
        await command(alice, 'ready')
        await command(bob, 'ready')
        old_group = room(alice)['id']
        await command(alice, 'enqueue')
        await until('a ready group queues as one indivisible item', lambda: playing(alice) and playing(bob) and room(alice)['id'] != old_group)
        assert len({m['team'] for m in room(alice)['members']}) == 1
        await until('queued group returns', lambda: alice.latest.get('returns',0) == 4 and room(alice).get('phase') == 0)
        await command(alice, 'leave')
        await command(bob, 'leave')
        delayed = await command(alice, 'create', capacity=2, data={'slow_prepare': True})
        assert all(m['team'] == 0 for m in delayed['room']['members'])
        await command(bob, 'join', room=delayed['room']['id'])
        await command(alice, 'ready')
        await command(bob, 'ready')
        await command(alice, 'start')
        starts_before = sum('ROOM_DEMO_STARTED' in line for line in server.lines)
        await command(server, 'close', room=delayed['room']['id'])
        await until('closing during asynchronous prepare returns and dissolves the group', lambda: not room(alice) and alice.latest.get('returns',0) == 5)
        await asyncio.sleep(1)
        server.check()
        assert sum('ROOM_DEMO_STARTED' in line for line in server.lines) == starts_before == 5
        await until('all temporary room maps are retired', lambda: server.latest.get('runs') == 0 and server.latest.get('rooms') == 0)
        for p in [alice,bob]: await command(p, 'walk')
        await until('authoritative physical entrance groups two moving players', lambda: bool(room(alice)) and room(alice).get('id') == room(bob).get('id'))
        assert all(m['team'] == 0 for m in room(alice)['members'])
        for p in [alice,bob]: await command(p, 'walk', pressed=False)
        for p in [alice,bob]: await command(p, 'leave')
        await until('physical entrance group is reclaimed when empty', lambda: server.latest.get('rooms') == 0)
        print('ROOMS_SMOKE_RESULT passed', flush=True)
    finally:
        for p in reversed(processes): await p.stop()
        profiles.cleanup()

if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--godot', default=os.environ.get('GODOT_BIN','godot'))
    parser.add_argument('--mode', choices=['snapshot', 'rollback'], default='rollback')
    parser.add_argument('--boundaries', action='store_true', help='Run capacity and asynchronous-prepare reconnect scenarios')
    args = parser.parse_args()
    asyncio.run(main(args.godot, args.mode, args.boundaries))
