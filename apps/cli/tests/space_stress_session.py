#!/usr/bin/env python3
"""Real CLI processes/sockets: group merge, five hops, churn and listener migration.

Uses isolated profiles and file secrets. No mocked routers, DB edits, discovery or
changes to the host network. Process termination models a failed relay.
IPv4/IPv6 listener migration is not a physical LAN handover.
"""
import argparse
import asyncio
import json
import os
from pathlib import Path
import shutil
import socket
import statistics
import tempfile
import time
import traceback
import uuid

REPO = Path(__file__).resolve().parents[3]


def space_call(action, identifier, version=None):
    """Protocol regressions use the generated API, including stale IDs/versions.

    Interactive CLI commands intentionally expose only names and list numbers.
    """
    if action == 'join':
        method, arguments = 'requestDeviceSpaceJoin', {'deviceId': identifier}
    elif action in ('approve', 'reject'):
        method, arguments = 'decideDeviceSpaceJoin', {'requestId': identifier,
            'assignmentVersion': int(version), 'approve': action == 'approve'}
    else:
        method = {'refresh': 'refreshDeviceSpaceJoin', 'cancel': 'cancelDeviceSpaceJoin'}[action]
        arguments = {'requestId': identifier}
    return ('call', 'server.runtimeRemoteLinkService', method, json.dumps(arguments))


class Session:
    def __init__(self, run, name, transport):
        self.run, self.name, self.transport = run, name, transport
        self.directory = run.directory / name
        self.config = self.directory / 'config'
        self.config.mkdir(parents=True)
        identity = uuid.uuid4().hex
        (self.config / 'storage.json').write_text(json.dumps({
            'runtimeRoot': str(self.directory / 'runtime'),
            'workspaceRoot': str(self.directory / 'workspaces'),
            'activeIdentityId': identity,
            'identities': [{'id': identity, 'name': f'Space stress {name}', 'createdAt': int(time.time() * 1000)}],
        }))
        self.bind, self.node, self.process = '127.0.0.1:0', None, None
        self.lock = asyncio.Lock()
        self.log = (self.directory / 'session.jsonl').open('a', encoding='utf-8')
        self.stderr = (self.directory / 'stderr.log').open('ab')

    async def start(self, bind=None):
        assert self.process is None or self.process.returncode is not None
        address = bind or self.bind
        if address.endswith(':0'):
            host = address.rsplit(':', 1)[0].strip('[]')
            with socket.socket(socket.AF_INET6 if ':' in host else socket.AF_INET) as reservation:
                reservation.bind((host, 0))
                address = f'[{host}]:{reservation.getsockname()[1]}' if ':' in host else f'{host}:{reservation.getsockname()[1]}'
        self.process = await asyncio.create_subprocess_exec(
            str(self.run.binary), 'cli', '--json', 'link', 'session', self.transport,
            '--bind', address, '--fixed-port', '--no-discovery', cwd=REPO,
            env={**{key:value for key,value in os.environ.items() if key != 'ANIMABOT_PLUGIN_SDK_INSTANCE'},
                 'ANIMABOT_CLI_CONFIG_DIR': str(self.config), 'ANIMABOT_CLI_SECRET_STORE': 'file'},
            stdin=asyncio.subprocess.PIPE, stdout=asyncio.subprocess.PIPE, stderr=self.stderr,
            limit=4 * 1024 * 1024,
        )
        ready = await self.read(90)
        assert ready.get('listening'), ready
        assert self.node is None or ready['nodeId'] == self.node, 'restart changed device identity'
        self.node, self.bind = ready['nodeId'], ready['bindAddress']
        self.run.event('start', node=self.name, pid=self.process.pid, identity=self.node, bind=self.bind, transport=self.transport)

    @property
    def address(self):
        return self.bind if self.transport == 'tcp' else f'{self.transport}://{self.bind}/link'

    async def read(self, timeout):
        async def next_json():
            while True:
                line = await self.process.stdout.readline()
                if not line:
                    raise AssertionError(f'{self.name} exited: {self.process.returncode}')
                self.log.write(line.decode(errors='replace')); self.log.flush()
                try:
                    return json.loads(line)
                except json.JSONDecodeError:
                    pass
        return await asyncio.wait_for(next_json(), timeout)

    async def command(self, *args, error=False, timeout=45):
        async with self.lock:
            assert self.process.returncode is None, self.name
            self.log.write(json.dumps({'command': args, 'at': time.time()}) + '\n'); self.log.flush()
            start = time.monotonic()
            self.process.stdin.write((json.dumps(args) + '\n').encode())
            await self.process.stdin.drain()
            value = await self.read(timeout)
            elapsed = time.monotonic() - start
            self.run.latencies.append(elapsed)
            self.run.command_counts[args[0]] = self.run.command_counts.get(args[0], 0) + 1
            assert error is None or (isinstance(value, dict) and 'error' in value) == error, (self.name, args, value)
            return value

    async def wait(self, args, predicate, timeout=None, allow_error=False):
        deadline, last = time.monotonic() + (timeout or self.run.args.settle_seconds), None
        while time.monotonic() < deadline:
            last = await self.command(*args, error=None if allow_error else False)
            if predicate(last):
                return last
            await asyncio.sleep(.25)
        raise AssertionError(f'{self.name} did not converge: {args}: {last}')

    async def stop(self, crash=False):
        if self.process is None or self.process.returncode is not None:
            return
        if crash:
            self.process.kill()
        else:
            self.process.stdin.write(b'["quit"]\n')
            await self.process.stdin.drain()
        try:
            await asyncio.wait_for(self.process.wait(), 15)
        except asyncio.TimeoutError:
            self.process.kill(); await self.process.wait()
            if not crash:
                raise AssertionError(f'{self.name} graceful shutdown hung')
        if not crash:
            assert self.process.returncode == 0, (self.name, self.process.returncode)


class Run:
    def __init__(self, args):
        self.binary, self.args = args.binary.resolve(), args
        # Keep artifact paths short; CLI profiles own their IPC isolation.
        self.directory = Path(tempfile.mkdtemp(prefix='animabot-space-stress-'))
        shutil.copyfile(__file__, self.directory / 'runner.py')
        self.events = (self.directory / 'events.jsonl').open('a')
        self.latencies, self.sessions, self.pairings, self.results = [], [], set(), []
        self.command_counts = {}
        self.started = time.monotonic()
        self.event('artifacts', path=str(self.directory))

    def event(self, stage, **fields):
        value = {'stage': stage, 'elapsed_s': round(time.monotonic() - self.started, 3), **fields}
        self.events.write(json.dumps(value) + '\n'); self.events.flush()
        print(json.dumps(value), flush=True)

    async def node(self, name):
        transport = self.args.transport if self.args.transport != 'mixed' else ['tcp', 'http', 'ws'][len(self.sessions) % 3]
        session = Session(self, name, transport); self.sessions.append(session)
        await session.start()
        return session

    async def pair(self, source, target):
        # These transport regressions intentionally bind loopback, which QR codes exclude.
        pending = await source.command('call', 'server.runtimeRemoteLinkService', 'startPairing',
            json.dumps({'nodeId': target.node, 'address': target.address,
                        'transport': 'webSocket' if target.transport == 'ws' else target.transport}))
        prompts = await target.command('prompts')
        prompt = next(p for p in prompts if p['pairingId'] == pending['pairingId'])
        await source.command('call', 'server.runtimeRemoteLinkService', 'finishPairing',
            json.dumps({'pairingId': pending['pairingId'], 'confirmationCode': prompt['confirmationCode']}))
        self.pairings.add(frozenset((source.node, target.node)))

    async def join(self, source, gateway, reviewer, members):
        before = await source.command('space', 'show')
        request = await source.command(*space_call('join', gateway.node))
        assert request['status'] == 'pending', request
        if request['reviewerDeviceId'] != reviewer.node:
            request = await source.wait(space_call('refresh', request['requestId']),
                lambda value: value.get('reviewerDeviceId') == reviewer.node)
        assert request['status'] == 'pending', request
        assert await source.command('space', 'show') == before, 'pairing/request merged membership before approval'
        incoming = await reviewer.wait(('space', 'requests', 'incoming'),
            lambda rows: any(r['requestId'] == request['requestId'] and r['canApprove'] for r in rows))
        row = next(r for r in incoming if r['requestId'] == request['requestId'])
        await reviewer.command(*space_call('approve', row['requestId'], str(row['assignmentVersion'])))
        await source.wait(space_call('refresh', request['requestId']), lambda v: v['status'] == 'joined')
        await self.members(members)
        return request

    async def members(self, sessions):
        expected = {s.node for s in sessions}
        async def check(s):
            space = await s.wait(('space', 'show'), lambda v: set(v['members']) == expected)
            state = await s.wait(('control', 'show'), lambda v: set(v['memberNodeIds']) == expected)
            assert set(state['deviceIdentityIds']) == expected, (s.name, state)
            return space['spaceId']
        spaces = await asyncio.gather(*(check(s) for s in sessions))
        assert len(set(spaces)) == 1, spaces

    async def routes(self, source, target, online, hops=None):
        rows = await source.wait(('control', 'device', 'list'), lambda rows: any(
            r['deviceId'] == target.node and r['online'] == online and
            (hops is None or (hops == 1 and r.get('relayHops') is None) or r.get('relayHops') == hops) for r in rows))
        row = next(r for r in rows if r['deviceId'] == target.node)
        if hops and hops > 1:
            assert row['relayPath'][-1] == target.node and len(row['relayPath']) == hops, row
        return row

    async def no_shortcuts(self, nodes):
        for s in nodes:
            for peer in await s.command('peers'):
                assert frozenset((s.node, peer['nodeId'])) in self.pairings, (s.name, peer)

    async def pressure(self, nodes, iteration):
        async def worker(s):
            for n in range(self.args.operations):
                await s.command('space', 'preference-set', s.node, 'stress-local', json.dumps({'round': iteration, 'node': s.name, 'n': n}))
                await s.command('control', 'device', 'list')
                await s.command('space', 'show')
        await asyncio.gather(*(worker(s) for s in nodes))
        await self.no_shortcuts(nodes)
        self.event('pressure', iteration=iteration, commands=3 * len(nodes) * self.args.operations)

    async def stage(self, name, action, required=True):
        self.event('begin', scenario=name)
        start = time.monotonic()
        try:
            await action()
        except Exception as e:
            self.results.append({'scenario': name, 'passed': False, 'error': str(e)})
            self.event('FAIL', scenario=name, error=str(e))
            if required:
                raise
            return False
        else:
            self.results.append({'scenario': name, 'passed': True, 'seconds': round(time.monotonic()-start, 3)})
            self.event('PASS', scenario=name)
            return True

    async def exercise(self):
        started = await asyncio.gather(*(self.node(name) for name in 'ABCDEF'), return_exceptions=True)
        for result in started:
            if isinstance(result, Exception):
                raise result
        a, b, c, d, e, f = started
        nodes = [a,b,c,d,e,f]
        async def groups():
            await asyncio.gather(self.pair(b,a), self.pair(e,d))
            await asyncio.gather(self.join(b,a,a,[a,b]), self.join(e,d,d,[d,e]))
            await asyncio.gather(self.pair(c,b), self.pair(f,e))
            await asyncio.gather(self.join(c,b,a,[a,b,c]), self.join(f,e,d,[d,e,f]))
        if self.args.topology == 'groups':
            await self.stage('two-independent-three-node-spaces', groups)
        async def merge():
            if self.args.topology == 'groups':
                await self.pair(d,c)
                await self.join(d,c,a,nodes)
            else:
                for index in range(1,len(nodes)):
                    await self.pair(nodes[index],nodes[index-1])
                    await self.join(nodes[index],nodes[index-1],a,nodes[:index+1])
            await self.routes(a,f,True,5); await self.routes(f,a,True,5)
            await self.no_shortcuts(nodes)
            for s in nodes:
                state = await s.command('control', 'show')
                assert state['deviceIdentityIds'][a.node] == 'admin'
                assert state['deviceIdentityIds'][d.node] == 'user', 'source admin inherited target administration'
            if self.args.replicas:
                role = await a.command('control', 'identity', 'define', 'StressReplica', 'view', 'relay', 'storage', 'execute')
                for s in nodes[1:]:
                    await a.command('control', 'identity', 'set', s.node, role['roleId'])
                await asyncio.gather(*(s.wait(('control','show'),lambda v,s=s:v['deviceIdentityIds'].get(s.node)==role['roleId']) for s in nodes[1:]))
        await self.stage('group-merge-five-hop-chain' if self.args.topology=='groups' else 'sequential-five-hop-joins', merge)
        await self.stage('concurrent-baseline', lambda:self.pressure(nodes,0))
        async def sync_chats():
            chat = await a.command('core','chat','new')
            await f.wait(('core','chat','list'),lambda rows:any(r['id']==chat['chatId'] for r in rows))
            watch = await f.wait(('chat-watch',chat['chatId']),lambda v:bool(v.get('route',{}).get('ownerReachable')),allow_error=True)
            assert watch['route']['ownerNodeId']==a.node and watch['route']['ownerReachable'],watch
        if self.args.replicas:
            await self.stage('five-hop-chat-sync-and-watch',sync_chats,required=False)
        async def bidirectional_preferences():
            marker=uuid.uuid4().hex
            await a.command('space','preference-set',f.node,'forward-probe',json.dumps(marker))
            await f.command('space','preference-set',a.node,'reverse-probe',json.dumps(marker))
            await asyncio.gather(
                f.wait(('space','preferences',f.node),lambda v:v.get('forward-probe')==marker),
                a.wait(('space','preferences',a.node),lambda v:v.get('reverse-probe')==marker))
        await self.stage('bidirectional-five-hop-preferences',bidirectional_preferences,required=False)
        for iteration in range(1,(self.args.rounds if self.args.focus=='all' else 0)+1):
            async def crash():
                identity,bind=c.node,c.bind
                await c.stop(crash=True)
                async def offline():
                    await asyncio.gather(self.routes(a,f,False),self.routes(f,a,False))
                await self.stage(f'round-{iteration}-partition-detection',offline,required=False)
                await self.pressure([a,b,d,e,f],100+iteration)
                payload={'round':iteration,'queued':True}
                await a.command('space','preference-set',f.node,'offline-queue',json.dumps(payload))
                await c.start(bind)
                assert c.node==identity
                await asyncio.gather(self.routes(a,f,True,5),self.routes(f,a,True,5))
                await self.members(nodes)
                await self.no_shortcuts(nodes)
                async def queued():
                    await f.wait(('space','preferences',f.node),lambda v:v.get('offline-queue')==payload)
                await self.stage(f'round-{iteration}-queued-preferences',queued,required=False)
            await self.stage(f'round-{iteration}-crash-partition-reconnect',crash,required=False)
            if c.process.returncode is not None:
                await c.start()
        async def cancel():
            g=await self.node('G');await self.pair(g,f)
            before=await a.command('space','show')
            req=await g.command(*space_call('join', f.node))
            rows=await a.wait(('space','requests','incoming'),lambda rows:any(r['requestId']==req['requestId'] for r in rows))
            row=next(r for r in rows if r['requestId']==req['requestId'])
            result=await g.command(*space_call('cancel', req['requestId']))
            assert result['status']=='cancelled',result
            await a.command(*space_call('approve', row['requestId'], str(row['assignmentVersion'])),error=True)
            assert await a.command('space','show')==before
            await self.members(nodes)
            await g.stop()
        if self.args.focus!='migration':
            await self.stage('six-hop-pending-cancel-stale-approval',cancel,required=False)
        g = self.sessions[-1]
        if g.name == 'G' and g.process.returncode is None:
            for req in await g.command('space','requests','outgoing'):
                if req['status']=='pending':
                    await g.command(*space_call('cancel', req['requestId']))
            await g.stop()
        async def leave():
            old=await f.command('space','show')
            fresh=await f.command('space','leave')
            assert fresh['spaceId']!=old['spaceId'] and fresh['members']==[f.node],fresh
            # Leave is local: the old Space retains its member list and pairings.
            assert (await a.command('space','show'))['spaceId']==old['spaceId']
            assert set((await e.command('space','show'))['members'])=={s.node for s in nodes}
            await self.join(f,e,a,nodes)
            await self.routes(a,f,True,5)
        if self.args.focus!='migration':
            await self.stage('tail-leave-and-rejoin',leave,required=False)
        if (await f.command('space','show'))['spaceId'] != (await a.command('space','show'))['spaceId']:
            async def recover_tail():
                await self.join(f,e,a,nodes)
            await self.stage('tail-rejoin-recovery',recover_tail)
        for bind,label in [('127.0.0.1:0','new-port'),('[::1]:0','ipv4-to-ipv6'),('127.0.0.1:0','ipv6-to-ipv4')]:
            async def migrate(bind=bind):
                previous=c.bind
                await c.stop();await c.start(bind)
                assert c.bind!=previous
                await asyncio.gather(self.routes(a,f,True,5),self.routes(f,a,True,5))
                await self.members(nodes);await self.no_shortcuts(nodes)
                await self.pressure(nodes,200)
                await bidirectional_preferences()
            await self.stage(f'bridge-migration-{label}',migrate,required=False)
            if c.process.returncode is not None:
                await c.start('127.0.0.1:0')
        async def restart():
            await asyncio.gather(*(s.stop(crash=True) for s in nodes))
            for s in reversed(nodes):await s.start()
            await asyncio.gather(self.routes(a,f,True,5),self.routes(f,a,True,5))
            await self.members(nodes);await self.no_shortcuts(nodes)
            await bidirectional_preferences()
        await self.stage('all-processes-killed-reverse-order-restart',restart)
        async def alternate_path():
            await self.pair(f,a)
            await self.routes(a,f,True,1)
            await c.stop(crash=True)
            try:
                async def route():
                    await a.wait(('control','device','list'), lambda rows:any(
                        r['deviceId']==d.node and r['online'] and
                        r.get('relayPath')==[f.node,e.node,d.node] for r in rows))
                async def delivery():
                    marker=uuid.uuid4().hex
                    await a.command('space','preference-set',d.node,'alternate-path',json.dumps(marker))
                    await d.wait(('space','preferences',d.node),lambda v:v.get('alternate-path')==marker)
                passed=await asyncio.gather(
                    self.stage('ring-route-convergence',route,required=False),
                    self.stage('ring-preference-delivery',delivery,required=False))
                assert all(passed), 'ring route/delivery failed; see individual scenario results'
            finally:
                await c.start()
            await self.members(nodes);await self.no_shortcuts(nodes)
        await self.stage('ring-reroutes-around-failed-relay',alternate_path)

    async def run(self):
        failed=None
        try:await self.exercise()
        except Exception:
            failed=traceback.format_exc();(self.directory/'failure.txt').write_text(failed)
            print(failed,flush=True)
        finally:
            cleanup=await asyncio.gather(*(s.stop() for s in self.sessions),return_exceptions=True)
            errors=[str(e) for e in cleanup if isinstance(e,Exception)]
            ordered=sorted(self.latencies)
            report={'passed':failed is None and not errors and all(r['passed'] for r in self.results),'transport':self.args.transport,'rounds':self.args.rounds,'replicas':self.args.replicas,'topology':self.args.topology,'focus':self.args.focus,'operations':self.args.operations,
                    'commands':len(ordered),'command_counts':self.command_counts,'settle_seconds':self.args.settle_seconds,'command_p50_ms':round(statistics.median(ordered)*1000,2) if ordered else None,
                    'command_p95_ms':round(ordered[min(len(ordered)-1,int(len(ordered)*.95))]*1000,2) if ordered else None,
                    'duration_s':round(time.monotonic()-self.started,2),'scenarios':self.results,'cleanup_errors':errors}
            (self.directory/'report.json').write_text(json.dumps(report,indent=2))
            self.event('summary',**report)
            self.events.close()
            for s in self.sessions:s.log.close();s.stderr.close()
        return not report['passed']


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--binary',type=Path,default=REPO/'apps/cli/target/debug/animabot.exe')
    parser.add_argument('--transport',choices=['tcp','http','ws','mixed'],default='tcp')
    parser.add_argument('--topology',choices=['groups','chain'],default='groups')
    parser.add_argument('--focus',choices=['all','migration','lifecycle'],default='all')
    parser.add_argument('--settle-seconds',type=float,default=45,help='maximum convergence time for each assertion')
    parser.add_argument('--replicas',action='store_true',help='also grant business storage and test chat replication')
    parser.add_argument('--rounds',type=int,default=3)
    parser.add_argument('--operations',type=int,default=12,help='writes/reads per node per pressure burst')
    args=parser.parse_args()
    assert args.rounds>0 and args.operations>0
    raise SystemExit(asyncio.run(Run(args).run()))


if __name__=='__main__':main()
