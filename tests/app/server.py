#!/usr/bin/env python3
"""The app's local server (app/serve.py), its agent (app/ask.py) and its launcher
(app/open.py), against the real engine in a scratch home: a made-up PC, no
hardware, no daemon, no units (tests/app/overrides.sh). The agent is a stand-in
(tests/app/bin/claude) that uses the same command line and the same tools."""
import http.client
import json
import os
import re
import shutil
import socket
import subprocess
import sys
import tempfile
import threading
import time
from pathlib import Path

sys.dont_write_bytecode = True
HERE = Path(__file__).resolve().parent
REPO = HERE.parent.parent
passed = failed = 0


def check(name, good, why: object = ''):
    global passed, failed
    if good:
        passed += 1
        print(f'ok   {name}', flush=True)
    else:
        failed += 1
        print(f'FAIL {name}\n     {str(why)[:900]}', flush=True)


def free_port():
    with socket.socket() as s:
        s.bind(('127.0.0.1', 0))
        return s.getsockname()[1]


# ---- a home ----------------------------------------------------------------------------------
work = Path(tempfile.mkdtemp(prefix='lumenaire-app-'))
home, port = work / 'home', free_port()
conf, cache = home / '.config/pc-lights', home / '.cache/pc-lights'
for d in (conf / 'themes', cache / 'previews', work / 'run', work / 'bin'):
    d.mkdir(parents=True)
os.chmod(work / 'run', 0o700)
for t in (REPO / 'examples/themes').iterdir():
    shutil.copytree(t, conf / 'themes' / t.name)
sakura = conf / 'themes/sakura'
(sakura / 'media/pump').mkdir(parents=True)
shutil.copy(REPO / 'tests/theme/sakura.v3.json', sakura / 'theme.json')
for f in ('fan-a', 'fan-b', 'fan-c', 'fan-d', 'fan-e', 'pump', 'pump/1'):
    (sakura / f'media/{f}.mp4').write_bytes(b'0123456789' * 20)
(sakura / 'media/long.mp4').write_bytes(bytes(3 << 20))
shutil.copy(REPO / 'tests/fixtures/profile.example-desktop.json', conf / 'profile.json')
for f, v in (('scheme', 'sakura'), ('day-scheme', 'sakura'), ('lights', 'on'), ('screens', 'on')):
    (conf / f).write_text(v + '\n')
log = work / 'engine.log'
engine = work / 'engine'
engine.write_text(f'#!/usr/bin/env bash\nprintf "%s\\n" "$(printf "%s\\x1f" "$@")" >>"{log}"\nexport PCL_TEST_OVERRIDES="{HERE}/overrides.sh"\nexec "{REPO}/bin/lumenaire" "$@"\n')
engine.chmod(0o755)
# No other agent of this PC, and nothing that opens a window.
for n in ('hyprctl', 'omarchy-launch-webapp', 'xdg-open', 'xdg-terminal-exec'):
    (work / 'bin' / n).write_text(f'#!/bin/sh\necho "$0 $*" >>"{work}/opened.log"\n[ "${{0##*/}}" != hyprctl ] || {{ [ "$1" = dispatch ] && echo ok; }} || cat "{work}/windows.json" 2>/dev/null\n')
    (work / 'bin' / n).chmod(0o755)

STEPS = [
    ['build', [['call', 'see_case'], ['call', 'open_theme', {'title': 'Tokyo Rain', 'palette': {'primary': '0038ff', 'secondary': 'ff1a8c'}}], ['call', 'set_light', {'part': 'scene', 'light': 'rain'}],
               ['call', 'change_theme', {'set': {'/scene/period': 50}}], ['call', 'offer', {'what': 'put_on'}], ['say', 'Deep blue rain.']]],
    ['wait', [['say', 'One moment.'], ['wait', 30]]],
    ['deaf', [['deaf'], ['say', 'I hear nothing.'], ['wait', 30]]],
    ['fall', [['exit', 3]]],
    ['hang around', [['say', 'There it is.'], ['linger', 60]]],
    ['own tools', [['line', {'type': 'system', 'subtype': 'init', 'tools': ['mcp__lumenaire__see_case', 'Bash'], 'mcp_servers': [{'name': 'lumenaire', 'status': 'connected'}]}], ['wait', 20]]],
    ['everything', [['call', n, a] for n, a in (
        ('list_themes', {}), ('open_theme', {'theme': 'sakura'}), ('change_theme', {'set': {'/screens/@screen.pump': {'path': '/etc/passwd'}}}), ('change_theme', {'set': {'/_roles': 1}}),
        ('open_theme', {'theme': '../../x'}), ('open_theme', {'theme': '--fresh'}), ('set_light', {'part': '--help', 'light': 'rain'}), ('set_light', {'part': 'everything', 'light': 'dark'}),
        ('find_pictures', {'screen': 'screen.pump'}), ('see_picture', {'id': '/etc/passwd'}), ('show_picture', {'screen': 'screen.pump', 'id': '/etc/passwd'}),
        ('offer', {'what': 'lights', 'on': False}), ('offer', {'what': 'time', 'time': 'night', 'theme': 'sakura', 'from': '23:00', 'to': '07:00'}), ('offer', {'what': 'time', 'time': 'Gaming', 'theme': 'sakura', 'from': '19:00', 'to': '22:00', 'wake': True}),
        ('offer', {'what': 'time', 'time': 'morning', 'theme': 'sakura', 'from': '7 or so'}), ('offer', {'what': 'time', 'theme': 'sakura'}), ('offer', {'what': 'time', 'time': '--off', 'theme': 'sakura'}), ('offer', {'what': 'time', 'time': 'x' * 25, 'theme': 'sakura'}), ('offer', {'what': 'format'}), ('run', {'args': ['off', 'all']}))]],
]
env = {'HOME': str(home), 'XDG_RUNTIME_DIR': str(work / 'run'), 'LANG': 'C.UTF-8', 'PATH': f'{HERE}/bin:{work}/bin:/usr/local/bin:/usr/bin:/bin', 'LUMENAIRE_PCL_BIN': str(engine), 'LUMENAIRE_AGENTS': 'claude', 'LUMENAIRE_APP_PORT': str(port),
       'TMPDIR': os.environ.get('TMPDIR') or '/tmp', 'PYTHONDONTWRITEBYTECODE': '1', 'FAKE_AGENT': json.dumps(STEPS), 'FAKE_AGENT_LOG': str(work / 'agent.log'), 'CLAUDECODE': '1', 'CLAUDE_CODE_ENTRYPOINT': 'cli', 'HERDR_PANE': 'x'}


def ask(method, path, body=None, **head):
    c = http.client.HTTPConnection('127.0.0.1', port, timeout=60)
    h = {k.replace('_', '-'): v for k, v in head.items() if v is not None}
    if body is not None and 'Content-Type' not in h and head.get('Content_Type', '') is not None:
        h['Content-Type'] = 'application/json'
    c.request(method, path, body=body if body is None or isinstance(body, (str, bytes)) else json.dumps(body), headers=h)
    r = c.getresponse()
    data = r.read()
    c.close()
    return r.status, data, r.headers


def run(*args):
    s, d, _ = ask('POST', '/api/run', {'args': list(args)})
    return s, json.loads(d)


def ran():
    return [line.rstrip('\x1f').split('\x1f') for line in log.read_text().splitlines()] if log.exists() else []


def launch(*args):
    return subprocess.run([sys.executable, REPO / 'app/open.py', *args], env=env, capture_output=True, text=True, timeout=30)


def until(f, seconds=10.0):
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        v = f()
        if v:
            return v
        time.sleep(0.05)
    return f()


try:
    # ---- the launcher ------------------------------------------------------------------------
    r = launch('--url')
    check('app --url starts the server and says where it is', r.returncode == 0 and r.stdout.strip() == f'http://127.0.0.1:{port}/lumenaire', r)
    hello = json.loads(ask('GET', '/api/hello')[1])
    r = launch()
    check('app opens a window, on the server that is there', r.returncode == 0 and until(lambda: (work / 'opened.log').exists() and f'omarchy-launch-webapp http://127.0.0.1:{port}/lumenaire\n' in (work / 'opened.log').read_text())
          and json.loads(ask('GET', '/api/hello')[1])['pid'] == hello['pid'], r)
    (work / 'opened.log').unlink()
    (work / 'windows.json').write_text(json.dumps([{'class': 'foot', 'title': 'Lumenaire', 'address': '0x1'}, {'class': 'chrome-127.0.0.1__-Default', 'title': 'Lumenaire', 'address': '0x2'}]))
    launch()
    check('… not taken for one that is open: a terminal by that name, or another app on this PC', until(lambda: 'launch-webapp' in (work / 'opened.log').read_text()))
    (work / 'opened.log').unlink()
    (work / 'windows.json').write_text(json.dumps([{'class': 'chrome-127.0.0.1__lumenaire-Default', 'title': 'Lumenaire', 'address': '0x3'}]))
    launch()
    time.sleep(0.3)
    check('the window that is open comes forward, no second one', not (work / 'opened.log').exists() or 'launch-webapp' not in (work / 'opened.log').read_text())
    entry = (REPO / 'app/lumenaire.desktop').read_text()
    check('the launcher knows that window as its own', 'StartupWMClass=chrome-127.0.0.1__lumenaire-Default\n' in entry, entry)
    s, d, h = ask('GET', '/lumenaire')
    check('the page is at its own address too', s == 200 and b'<title>Lumenaire</title>' in d, s)
    check('app --help and a wrong word', launch('--help').returncode == 0 and launch('--nope').returncode == 2)

    # ---- who may ask -------------------------------------------------------------------------
    s, d, h = ask('GET', '/')
    check('the page, with a policy that lets nothing in from elsewhere', s == 200 and b'<title>Lumenaire</title>' in d and "default-src 'self'" in h['Content-Security-Policy'] and "frame-ancestors 'none'" in h['Content-Security-Policy'], (s, dict(h)))
    for name, want, head in (
            ('a name that is not ours (DNS rebinding)', 421, {'Host': f'evil.example:{port}'}), ('another website', 403, {'Origin': 'https://evil.example'}),
            ('another port of this PC', 403, {'Origin': 'http://127.0.0.1:1'}), ('a page elsewhere that fetches', 403, {'Sec_Fetch_Site': 'cross-site'}), ('a frame', 403, {'Origin': 'null'})):
        got = [ask('GET', '/api/hello', **head)[0], ask('POST', '/api/run', {'args': ['status', '--json']}, **head)[0], ask('POST', '/api/ask', {'do': 'say', 'text': 'x'}, **head)[0]]
        check(f'refused: {name}', got == [want] * 3, got)
    check('refused: a form of another page (no JSON)', ask('POST', '/api/run', '{"args":["status","--json"]}', Content_Type='text/plain')[0] == 415)
    check('refused: too much', ask('POST', '/api/run', b'{}', Content_Length='99999999')[0] == 413)
    check('not there: other addresses', [ask('GET', p)[0] for p in ('/api/nope', '/serve.py', '/../serve.py', '/%2e%2e/serve.py', '/assets/nope.js')] == [404] * 5)

    # ---- what the page may run ---------------------------------------------------------------
    log.write_text('')
    no = (['install'], ['install', '--force'], ['apply-openrgb'], ['on', 'all'], ['off'], ['pick', 'sakura'], ['undo'], ['detect'], ['migrate'], ['render'], ['explain', 'sakura'], ['--detach'], ['--detach', 'install'], ['theme'],
              ['theme', 'history', 'sakura'], ['theme', 'restore', 'sakura'], ['theme', 'set', 'x', '--patch', '/etc/passwd'], ['theme', 'preview', '--measure'], ['desktop', 'sync'], ['desktop', 'watch'], ['desktop', '--json', 'sync'], ['desktop', '--theme', 'x', 'toggle'], ['theme', 'set', 'x', '--patch-json', 'a' * 130_000], ['schedule', 'tick'], ['schedule', 'morning', 'on'], ['schedule', 'morning'], ['schedule', 'twilight', 'off'], ['schedule', 'day', 'remove'], ['schedule', 'day'], ['--detach', 'schedule', 'day', 'off'], ['--detach', 'schedule', 'tick', 'on'], ['--detach', 'schedule', 'twilight'], ['--detach', 'schedule', 'twilight', 'remove'], ['--detach', 'schedule', 'Night', 'on'], ['schedule', 'tick', 'set'], ['schedule', '--json', 'remove'],
              ['omarchy', 'brief'], ['omarchy', 'pair'], ['app'], ['ram-drift', 'run'], ['update'], ['uninstall'], ['toggle'], ['notices'], ['--detach', 'schedule', 'place', 'on'], [], 'status', [1], ['status', '--json', 'a\0b'])
    for a in no:
        s, d = run(*a) if isinstance(a, list) and a != [] else (ask('POST', '/api/run', {'args': a})[0], {})
        if s != 403:
            check(f'refused: {a}', False, (s, d))
    check(f'{len(no)} commands the page has no business with are refused, and none reached the engine', ran() == [], ran())
    s, d = run('status', '--json')
    check('status --json comes through', s == 200 and d['code'] == 0 and json.loads(d['out'])['theme'] == 'sakura', d)
    # The terminal here is a stand-in that only writes down what it was asked (above).
    (work / 'opened.log').unlink(missing_ok=True)
    got = [ask('POST', '/api/open', {'what': w})[0] for w in ('hook', 'bash', None)]
    check('a terminal opens for the Omarchy hook, and for nothing that has no name here', got == [200, 404, 404] and until(lambda: (work / 'opened.log').exists() and '"$0" install --hook;' in (work / 'opened.log').read_text())
          and len((work / 'opened.log').read_text().splitlines()) == 1, got)
    log.write_text('')
    got = [run('theme', 'show', 'sync', '--json')[0], run('desktop', '--theme', 'watch', '--json')[0], run('desktop', '--json')[0]]
    check('a theme may be called "sync" or "watch"', got == [200] * 3 and len(ran()) == 3, got)
    s, d = run('schedule', 'add', 'twilight', '--theme', 'sakura', '--off', '--json')
    got = [json.loads(d['out'] or '{}').get('id'), run('schedule', 'twilight', 'set', '--from', '18:15', '--json')[1]['code'], [t['start'] for t in json.loads(run('status', '--json')[1]['out'])['schedule']['times'] if t['id'] == 'twilight'],
           run('schedule', 'twilight', 'remove', '--json')[1]['code'], 'twilight' in run('status', '--json')[1]['out']]
    check('a time of the day is added, changed and removed', s == 200 and got == ['twilight', 0, ['18:15'], 0, False], (got, d))
    got = [run('schedule', 'place', '59.91, 10.75', '--json')[1]['code'], json.loads(run('schedule', 'add', 'twilight', '--theme', 'sakura', '--from', 'sunset', '--off', '--json')[1]['out'] or '{}'), json.loads(run('status', '--json')[1]['out'])['sun'],
           run('schedule', 'twilight', 'remove', '--json')[1]['code'], run('schedule', 'place', 'auto', '--json')[1]['code']]
    check('… and one that goes by the sun, with the place it is looked up for', got[0] == got[3] == got[4] == 0 and (got[1].get('start_sun'), got[1].get('end_sun')) == ('sunset', 'sunset+120') and got[2]['place'] == {'name': '', 'from': 'own'}
          and got[1]['start'] == got[2]['sunset'], got)
    s, d = run('schedule', 'day', 'set', '--theme', 'aurora', '--json')
    got = json.loads(run('status', '--json')[1]['out'])
    check('… and so is the day theme, while the case keeps what it has', s == 200 and json.loads(d['out'] or '{}').get('theme') == 'aurora' and (got['day_theme'], got['theme']) == ('aurora', 'sakura'), d)
    run('schedule', 'day', 'set', '--theme', 'sakura', '--json')
    s, d = run('schedule', 'day', 'set', '--theme', 'sakura', '--json')
    check('and so is the theme of the day itself', s == 200 and json.loads(d['out'] or '{}') == {'v': 1, 'id': 'day', 'theme': 'sakura'}, d)
    s, d = run('theme', 'show', 'nope', '--json')
    check("an engine's no is passed on, with its reason", s == 200 and d['code'] != 0 and 'nope' in d['out'] + d['err'], d)

    # ---- files -------------------------------------------------------------------------------
    clip = f'/api/file?path={sakura}/media/fan-a.mp4'
    s, d, h = ask('GET', clip)
    check('a video of a theme', s == 200 and len(d) == 200 and h['Content-Type'] == 'video/mp4', (s, dict(h)))
    s, d, h = ask('GET', clip, Range='bytes=10-19')
    check('… and a part of it, as a loop asks for', s == 206 and d == b'0123456789' and h['Content-Range'] == 'bytes 10-19/200', (s, d))
    s, d, h = ask('GET', f'/api/file?path={sakura}/media/long.mp4', Range='bytes=100-')
    check('… a long one a piece at a time, so that it holds up no other', s == 206 and len(d) == 1 << 20 and h['Content-Range'] == f'bytes 100-{(1 << 20) + 99}/{3 << 20}', (s, len(d), h['Content-Range']))
    (home / 'private.mp4').write_text('x')
    bad = [ask('GET', f'/api/file?path={p}')[0] for p in (home / 'private.mp4', f'{conf}/../../private.mp4', '/etc/passwd', sakura / 'theme.json', 'media/x.mp4', '')]
    check('no file outside the engine\'s folders, and only pictures and videos', bad == [403] * 6, bad)

    # ---- the stream --------------------------------------------------------------------------
    heard = []

    def listen():
        c = http.client.HTTPConnection('127.0.0.1', port, timeout=60)
        c.request('GET', '/api/events')
        try:
            for line in c.getresponse():
                if line.startswith(b'data: '):
                    heard.append(json.loads(line[6:]))
        except (OSError, http.client.HTTPException, ValueError):
            pass
    threading.Thread(target=listen, daemon=True).start()
    until(lambda: json.loads(ask('GET', '/api/hello')[1])['windows'] == 1)
    until(lambda: heard, 3)
    heard.clear()

    def poke():
        (conf / 'themes/new.json').write_text(str(time.monotonic()))
        time.sleep(0.2)
        return any('themes' in c for m in heard if m['type'] == 'files' for c in m['changed'])
    check('a window hears that a theme changed', until(poke), heard[:3])
    looked = lambda: any(a[0] == 'sensors' for a in ran())
    until(looked, 3)
    log.write_text('')
    s = ask('POST', '/api/daemon', {'only': 'daemon'})[0]
    time.sleep(0.6)
    check('the settings of the daemon again, without looking for sensors', s == 200 and not looked(), ran())
    ask('POST', '/api/daemon', {})
    check('… or with them', until(looked, 5), ran())
    s, d = run('theme', 'undelete', 'nope', '--json')
    check('a deleted theme can be asked back', s == 200 and d['code'] != 0, (s, d))

    # ---- the agent ---------------------------------------------------------------------------
    def talk():
        return json.loads(ask('GET', '/api/ask')[1])

    def say(text, wait=True, **more):
        s, d, _ = ask('POST', '/api/ask', {'do': 'say', 'text': text, 'agent': 'claude', 'theme': '', 'look': 'sakura', **more})
        if wait:
            until(lambda: not talk()['talk']['busy'], 40)
        return json.loads(d)

    def runs():
        f = work / 'agent.log'
        return [json.loads(x) for x in f.read_text().splitlines()] if f.exists() else []

    check('the agents that are on this PC', talk()['agents'] == [{'id': 'claude', 'name': 'Claude Code'}], talk())
    log.write_text('')
    say('build me something')
    t = talk()['talk']
    who = [i['who'] for i in t['items']]
    check('it works on a draft, says what it did, and offers the rest', t['theme'] == 'tokyo-rain' and who == ['you', 'did', 'did', 'did', 'did', 'offer', 'agent'] and t['items'][5]['what'] == 'put_on' and t['items'][6]['text'] == 'Deep blue rain.', t)
    draft = json.loads(run('theme', 'show', 'tokyo-rain', '--json')[1]['out'])
    check('… which is the theme as asked for, not saved', draft['theme']['scene'] == {'effect': 'rain', 'period': 50} and not (conf / 'themes/tokyo-rain').exists(), draft['theme'])
    check('the window hears of the talk and of each change to the draft', sum(m['type'] == 'draft' for m in heard) == 3 and [m for m in heard if m['type'] == 'ask'][-1]['talk']['busy'] is False, [m['type'] for m in heard][-9:])
    reach = [a for a in ran() if a[:1] in (['--detach'], ['pick'], ['on'], ['off'], ['schedule'], ['clips'], ['undo']) or a[:2] in (['theme', 'save'], ['theme', 'preview'], ['theme', 'delete'], ['theme', 'discard'], ['omarchy', 'map'])]
    check('nothing it ran reaches the case or saves anything', reach == [] and len(ran()) > 5, reach)
    r = runs()[0]
    a = r['argv']
    check('it starts without tools, settings and files of its own', a[a.index('--tools') + 1] == '' and all(x in a for x in ('--restricted', '--strict-mcp-config', '--disable-slash-commands')) and a[a.index('--allowedTools') + 1] == 'mcp__lumenaire'
          and a[a.index('--permission-mode') + 1] == 'dontAsk' and r['cwd'] == str(cache / 'ask') and not list((cache / 'ask').iterdir()), a)
    check('… without the marks of an agent it was started from', not [e for e in r['env'] if e == 'CLAUDECODE' or e.startswith(('CLAUDE_CODE_', 'HERDR_'))], r['env'])
    check('… and its key is not on the command line, where others can read it', 'LUMENAIRE_ASK_KEY' in r['env'] and not re.search(r'Bearer [\w-]{20}', json.dumps(a)), a)
    check('it knows which theme is looked at', r['text'].startswith('(No theme is open. They are looking at "sakura".)'), r['text'][:200])
    say('and now', theme='tokyo-rain')
    r = runs()[-1]
    check('the talk goes on in the same session, with the theme that is open', '--resume' in r['argv'] and r['text'] == '(Open now: the theme "tokyo-rain".)\n\nand now', r)
    check('nothing to say, and an agent that is not here', say('  ')['ok'] is False and say('x', agent='codex')['ok'] is False)

    call = {'jsonrpc': '2.0', 'id': 1, 'method': 'tools/list'}
    say('wait here', wait=False)
    until(lambda: any(i.get('text') == 'One moment.' for i in talk()['talk']['items']))
    check('one thing at a time', say('more', wait=False)['ok'] is False)
    codes = [ask('POST', '/mcp', call)[0], ask('POST', '/mcp', call, Authorization='Bearer x')[0], ask('POST', '/mcp', call, Origin=f'http://127.0.0.1:{port}')[0], ask('POST', '/mcp', call, Sec_Fetch_Site='same-origin')[0], ask('GET', '/mcp')[0]]
    check('its tools are only for the one that was started: no key, a wrong one, any page', codes[:4] == [401, 401, 403, 403] and b'"tools"' not in ask('GET', '/mcp')[1], codes)
    t0 = time.monotonic()
    ask('POST', '/api/ask', {'do': 'stop'})
    t = talk()['talk']
    check('Stop stops it', not t['busy'] and t['items'][-1] == {**t['items'][-1], 'who': 'note', 'text': 'Stopped.'} and time.monotonic() - t0 < 2, t['items'][-1])
    say('go on')
    r = runs()[-1]
    check('after that it starts anew, and is told what was said', '--session-id' in r['argv'] and 'They: build me something' in r['text'] and 'You: Deep blue rain.' in r['text'] and r['text'].endswith('\n\ngo on'), r['text'])
    say('fall over')
    check('one that falls over says why', talk()['talk']['items'][-1]['text'] == 'Claude Code stopped: it fell over.', talk()['talk']['items'][-1])
    t0 = time.monotonic()
    say('answer and hang around')
    took, last = time.monotonic() - t0, talk()['talk']['items'][-1]
    check('one that has answered and does not end is not waited for', took < 15 and (last['who'], last['text']) == ('agent', 'There it is.'), (took, last))
    say('come with your own tools', wait=False)
    until(lambda: not talk()['talk']['busy'], 10)
    check('one that comes with tools of its own is stopped', 'tools of its own (Bash)' in talk()['talk']['items'][-1]['text'], talk()['talk']['items'][-1])

    before = (sakura / 'theme.json').read_bytes()
    log.write_text('')
    ask('POST', '/api/ask', {'do': 'clear'})
    say('try everything')
    t = talk()['talk']
    did = [i.get('text') or i.get('time') or i['what'] for i in t['items'][1:]]
    check('what it may not do, it can\'t: a file of the PC, an option, another folder, a command', did == ['Looked through your themes', 'Opened Sakura', 'Made every light dark', 'Looked for pictures', 'lights', 'night', 'Gaming']
          and not [x for x in ran() if any('passwd' in w or w in ('../../x', '--fresh', '--help') for w in x)], (did, [x for x in ran() if 'passwd' in str(x)]))
    check('a saved theme stays as it is', (sakura / 'theme.json').read_bytes() == before)

    # What it is told, tool by tool: nothing that names the PC, its owner or its parts.
    sys.path.insert(0, str(REPO / 'app'))
    os.environ.update(env)
    import ask as asking  # type: ignore[import-not-found]

    def by_hand(args):
        p = subprocess.run([engine, *args], capture_output=True, text=True)
        return {'code': p.returncode, 'out': p.stdout, 'err': p.stderr}
    here = asking.Talk(by_hand, lambda *_, **__: None, cache, REPO / 'docs')
    told = json.dumps([here.call(n, a) for n, a in (('see_case', {}), ('open_theme', {'theme': 'sakura'}), ('see_case', {}), ('list_themes', {}), ('find_pictures', {'screen': 'screen.pump'}), ('set_light', {'part': 'fans', 'light': 'rain'}))])
    profile = json.loads((conf / 'profile.json').read_text())
    names = {str(v) for k, v in (lambda f: f(f, profile))(lambda f, x: [y for k, v in x.items() for y in ([(k, v)] if isinstance(v, str) else f(f, v))] if isinstance(x, dict) else [y for v in x for y in f(f, v)] if isinstance(x, list) else [])
             if k in ('serial', 'mac', 'id', 'machine', 'host', 'hostname', 'device_id') and len(str(v)) > 5}
    check(f'it is told no serial number, PC name or folder ({len(names)} names looked for)', len(names) > 5 and not [n for n in [*names, str(home), socket.gethostname()] if n in told], [told[max(0, told.find(n) - 80):told.find(n) + 80] for n in [*names, str(home), socket.gethostname()] if n in told])
    check('… and every answer of a tool worked', '"isError"' not in told, told[-600:])

    # What goes wrong is said, and the next thing works.
    def said(r):
        return r['content'][0]['text']
    r = [here.call('change_theme', {'palette': 'red and gold'}), here.call('change_theme', {'set': 7}), here.call('set_light', {'part': 5, 'light': 'rain'}), here.call('find_pictures', {'screen': ['x']})]
    check('arguments of the wrong kind are an error it can read', all(x.get('isError') and said(x) for x in r) and 'isError' not in here.call('see_case', {}), r)
    here.call('open_theme', {'title': 'Bare'})
    r = here.call('change_theme', {'set': {'/roles/fans/inner': 'ff4a00', '/scene/effect': 'rain'}})
    d = json.loads((conf / 'drafts/bare.json').read_text())['theme'] if (conf / 'drafts/bare.json').exists() else {}
    check('a part of something that is not there yet is made with it', 'isError' not in r and d.get('roles') == {'fans': {'inner': 'ff4a00'}} and d['scene'] == {'effect': 'rain'}, (r, d))
    here.call('open_theme', {'title': 'Bare Too'})
    r = here.call('set_light', {'part': 'everything', 'light': 'dark'})
    check('every light dark, in a theme that has nothing yet', 'isError' not in r, r)
    r = here.call('offer', {'what': 'pair', 'theme': 'sakura'})
    check('no pairing where the desktop has no theme', bool(r.get('isError')) and 'no theme to pair with' in said(r), r)

    # A time that goes by the sun: as a rule, and never where that is.
    by_hand(['schedule', 'place', '59.91,10.75', '--name', 'Sandvika'])
    by_hand(['schedule', 'add', 'twilight', '--theme', 'sakura', '--from', 'sunset', '--off'])
    seen = json.loads(said(here.call('see_case', {})))
    dusk = [t for t in seen['times_of_day'] if t['time'] == 'Twilight']
    check('it hears that a time goes by the sun, and not where that is', seen['by_the_sun'] is True and [(t['from'], t['to']) for t in dusk] == [('sunset', 'sunset+120')] and not [w for w in ('Sandvika', '59.9', '10.75') if w in json.dumps(seen)], seen)
    r = [here.call('offer', {'what': 'time', 'time': 'Dusk', 'theme': 'sakura', 'from': a, 'to': b}) for a, b in (('sunset-30', 'sunset+90'), ('sunset+721', '22:00'), ('dusk', '22:00'))]
    check('it can offer one, and not with a rule that is none', [bool(x.get('isError')) for x in r] == [False, True, True] and here.items[-1].get('from') == 'sunset-30', r)
    by_hand(['schedule', 'twilight', 'remove'])
    by_hand(['schedule', 'place', 'auto'])

    # The words that come close together, and a name without room for a number.
    said_so = []
    quick = asking.Talk(by_hand, lambda kind, **m: said_so.append(m['talk']['items'][-1]['text']), cache, REPO / 'docs')
    for w in ('Deep ', 'blue ', 'rain.'):
        quick.says(w)
    check('the last words arrive too, when nothing comes after them', until(lambda: said_so[-1:] == ['Deep blue rain.'], 2) and len(said_so) == 2, said_so)
    quick.busy = True
    quick.work(quick.turn, asking.Claude, '/nowhere/claude', 'x')
    check('an agent that can not be started says so in plain words', quick.items[-1]['text'] == "Claude Code stopped: it couldn't be started (No such file or directory).", quick.items[-1])
    for n in range(2):
        here.call('open_theme', {'title': 'Long ' * 12})
    check('two themes with the same long title', len(here.theme) <= 48 and here.theme.endswith('-2') and (conf / f'drafts/{here.theme}.json').exists(), here.theme)

    # A window that closes, and one that is only read again.
    import serve  # type: ignore[import-not-found]
    serve.GRACE = 0.4
    hub = serve.Hub()
    q = hub.join()
    hub.send('daemon', keep=True, method='ListDevices', data=[])
    hub.leave(q)
    q = hub.join()
    kept = q.qsize()
    time.sleep(0.6)
    hub.leave(q)
    time.sleep(0.6)
    check('a page that is read again hears the last of everything, a new window later does not', (kept, hub.join().qsize()) == (1, 0), kept)
    real = json.loads((conf / 'profile.json').read_text())
    (conf / 'profile.json').write_text(json.dumps({**real, 'preview': {'method': 'effect'}}))
    serve.send_preview()
    check('the check of the live preview may also stand in the profile', json.loads(serve.hub.last['preview'])['method'] == 'effect', serve.hub.last)
    (conf / 'profile.json').write_text(json.dumps(real))

    # Changes that wait in a theme are the person's: they are not painted over.
    run('theme', 'edit', 'sakura', '--json')
    run('theme', 'set', 'sakura', '/palette/primary', '123456', '--json')
    here.theme = ''
    r = json.loads(said(here.call('open_theme', {'theme': 'sakura', 'palette': {'primary': 'ff0000'}})))
    check('a theme with unsaved changes opens as it is, and the agent is told', here.theme == 'sakura' and r['as_written']['palette']['primary'] == '123456' and 'NOT in it' in r['notes'][0], r['notes'])
    r = json.loads(said(here.call('open_theme', {'theme': 'sakura', 'palette': {'primary': 'ff0000'}})))
    check('… and once it is open its colours can be changed', r['as_written']['palette']['primary'] == 'ff0000', r['as_written'])

    # Stop, while a tool is at it.
    sent, gate, reached = [], threading.Event(), threading.Event()

    def slowly(args):
        r = by_hand(args)
        if args[:2] == ['theme', 'set']:
            reached.set()
            gate.wait(10)
        return r
    slow = asking.Talk(slowly, lambda kind, **m: sent.append((kind, m)), cache, REPO / 'docs')
    slow.theme, slow.key, slow.busy, answers = 'sakura', 'k', True, []

    def agent():
        if slow.may('Bearer k'):
            answers.append(slow.call('change_theme', {'palette': {'primary': '00ff00'}}))
    t1 = threading.Thread(target=agent)
    t1.start()
    reached.wait(10)
    slow.clear()
    sent.clear()
    gate.set()
    t1.join(10)
    check('a tool that was at it when the talk ended adds nothing to the new one', slow.items == [] and slow.theme == '' and answers and answers[0].get('isError'), (slow.items, answers))
    check('… but the window hears that the draft changed, by its name', sent == [('draft', {'theme': 'sakura'})], sent)
    busy = asking.Talk(lambda a: {'code': 75, 'out': '{"error":"busy","code":"busy"}', 'err': ''} if a[:2] == ['theme', 'show'] else by_hand(a), lambda *_, **__: None, cache, REPO / 'docs')
    busy.theme = 'sakura'
    busy.call('see_case', {})
    check('an engine that is busy for a moment does not close the theme', busy.theme == 'sakura')
    codex = asking.Codex.command('/bin/true', 'http://127.0.0.1:1/mcp', 's', True)
    check('Codex runs without the person\'s settings and in a read-only box', all(x in codex for x in ('--ignore-user-config', '--ignore-rules', 'read-only')) and 'approval_policy="never"' in codex, codex)

    # ---- the end -----------------------------------------------------------------------------
    pid = hello['pid']
    os.environ['LUMENAIRE_APP_PORT'] = str(port)
    import open as launcher  # type: ignore[import-not-found]
    me = os.getuid
    mine = launcher.ours()
    os.getuid = lambda: me() + 1
    try:
        check("the launcher trusts only a server of the same user", mine is True and launcher.ours() is False and launcher.hello() == {}, mine)
    finally:
        os.getuid = me
    say('be deaf', wait=False)
    until(lambda: any(i.get('text') == 'I hear nothing.' for i in talk()['talk']['items']))
    agent_pid = runs()[-1]['pid']
    r = launch('--stop')
    check('app --stop ends it', r.returncode == 0 and until(lambda: not Path(f'/proc/{pid}').exists() or 'Z' in Path(f'/proc/{pid}/stat').read_text().split()[2]), r)
    check('… and the agent with it, also one that does not listen', until(lambda: not Path(f'/proc/{agent_pid}').exists(), 5))
    with socket.socket() as other:
        other.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        other.bind(('127.0.0.1', port))
        other.listen()
        threading.Thread(target=lambda: [other.accept()[0].sendall(b'HTTP/1.1 200 OK\r\nContent-Length: 2\r\n\r\n{}') for _ in range(2)], daemon=True).start()
        r = launch('--url')
        check('another program on the port: it says so, and leaves it alone', r.returncode == 1 and f'another program uses port {port}' in r.stderr, r)
finally:
    subprocess.run([sys.executable, REPO / 'app/open.py', '--stop'], env=env, capture_output=True, timeout=30, check=False)
    if os.environ.get('KEEP_FIXTURE'):
        print(f'fixture kept: {work}')
    else:
        shutil.rmtree(work, ignore_errors=True)
print(f'server: {passed} passed, {failed} failed')
sys.exit(1 if failed else 0)
