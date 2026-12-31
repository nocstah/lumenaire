#!/usr/bin/env python3
"""The local half of the Lumenaire app (docs/APP.md).

The app is a web page (app/web, built into app/dist). A page can't run a
command, watch a folder or read a socket, so this small server does those for
it, and nothing else:

  GET  /                 the built page
  GET  /api/hello        who answers on this port
  GET  /api/events       what changes, as it changes (server-sent events)
  POST /api/run          {"args": [...]}: one engine command from ALLOWED
  GET  /api/file?path=   a picture or video of a theme, from the engine's folders
  POST /api/open         {"what": "log" | "design" | "check" | "hook"}: a terminal for the person
  POST /api/daemon       ask the Lian Li daemon for its settings again, and look which sensors there are ({"only": "daemon"}: not that)
  GET, POST /api/ask     an AI agent of this PC that helps with a theme (ask.py)
  POST /mcp              the tools of that agent, for the one that was started

It decides nothing about the lights and writes no file: the engine does. The
daemon's socket is only read, with four methods that can't change anything.

Who may ask: it listens on 127.0.0.1 only, and answers only the page itself
(Host, Origin and Sec-Fetch-Site) and only programs of the same user (the
other end of the connection, from /proc/net/tcp). So neither a website that is
open in the browser nor another user of the PC can reach the lights.

It works only while a window is open: with none, the watchers and readings
stop, and after IDLE seconds it ends. Only Python's standard library is used.
"""
import argparse
import ctypes
import hashlib
import json
import os
import queue
import re
import select
import shutil
import signal
import socket
import struct
import subprocess
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, unquote, urlsplit

import ask

HERE = Path(__file__).resolve().parent
DIST = HERE / 'dist'
PORT = 5192
IDLE = 90                   # seconds without a window before the server ends
GRACE = 3                   # … and before the last one counts as closed, and not as a page that is read again
RUN_TIMEOUT = 90
MAX_BODY = 512 * 1024
PART = 1 << 20              # of a video in one answer

HOME = Path(os.environ.get('HOME') or '/')
CONFIG = HOME / '.config/pc-lights'
CACHE = HOME / '.cache/pc-lights'
OMARCHY = HOME / '.local/state/omarchy/current'
RUNTIME = Path(os.environ.get('XDG_RUNTIME_DIR') or f'/run/user/{os.getuid()}')
DAEMON = RUNTIME / 'lianli-daemon.sock'

TYPES = {'.html': 'text/html; charset=utf-8', '.js': 'text/javascript; charset=utf-8', '.css': 'text/css; charset=utf-8',
         '.svg': 'image/svg+xml', '.woff2': 'font/woff2', '.json': 'application/json', '.png': 'image/png',
         '.webp': 'image/webp', '.jpg': 'image/jpeg', '.jpeg': 'image/jpeg', '.gif': 'image/gif', '.avif': 'image/avif',
         '.mp4': 'video/mp4', '.m4v': 'video/mp4', '.mov': 'video/quicktime', '.webm': 'video/webm', '.mkv': 'video/x-matroska'}
MEDIA = {'.png', '.webp', '.jpg', '.jpeg', '.gif', '.avif', '.mp4', '.m4v', '.mov', '.webm', '.mkv'}

CSP = ("default-src 'self'; img-src 'self' blob: data:; media-src 'self' blob:; style-src 'self' 'unsafe-inline'; "
       "connect-src 'self'; object-src 'none'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'")


def say(text):
    print(f'[lumenaire app] {text}', file=sys.stderr, flush=True)


# ---- the engine -------------------------------------------------------------------------

def engine():
    """The engine beside this app, so the two are always of one version."""
    given = os.environ.get('LUMENAIRE_PCL_BIN')
    if given:
        return given
    ours = HERE.parent / 'bin/lumenaire'
    return str(ours if ours.exists() else HOME / '.local/bin/lumenaire')


# What the page may run: the first words of a command. Anything that installs,
# restores, restarts, measures the hardware or reads a file named on the
# command line stays on the command line.
ALLOWED = (
    ('status', '--json'), ('themes', '--json'), ('sensors', '--json'), ('effects', '--json'),
    ('--detach', 'pick'), ('--detach', 'undo'), ('--detach', 'detect'), ('--detach', 'previews'),
    ('--detach', 'on', 'lights'), ('--detach', 'off', 'lights'), ('--detach', 'on', 'screens'), ('--detach', 'off', 'screens'),
    ('--detach', 'schedule', 'on'), ('--detach', 'schedule', 'off'), ('schedule', 'set'), ('schedule', 'add'), ('schedule', 'place'),    # and see a_time
    ('--detach', 'clips', 'next'), ('clips', 'pause'), ('clips', 'resume'),
    *(('theme', verb) for verb in ('new', 'duplicate', 'edit', 'show', 'set', 'light', 'vary', 'save', 'delete', 'undelete', 'rename',
                                   'discard', 'screens', 'media', 'preview')),
    *(('media', verb) for verb in ('list', 'frame', 'prepare', 'jobs', 'cancel')),
    ('notices', 'on'), ('notices', 'off'), ('notices', 'coolant'),
    ('desktop',),       # see DESKTOP
    *(('omarchy', verb) for verb in ('list', 'status', 'map', 'unmap', 'bundle', 'scene')),
)
REFUSED = {'--patch', '--measure', '--print'}
DESKTOP = {'set', 'reset'}          # and nothing, to read it; the rest is for the engine's own service
MAX_WORD = 128_000                  # bytes; the kernel takes no more in one argument


def a_time(args):
    """One of the times of the day, by its id: written down, removed, or switched on or off in a unit of its own.
    The day itself has a theme too, and nothing else."""
    detached = args[0] == '--detach'
    of, who, verb = args[1:] if detached and len(args) == 4 else args[:3] if not detached and len(args) >= 3 else ('', '', '')
    return (of == 'schedule' and bool(re.fullmatch(r'[a-z0-9][a-z0-9-]*', who)) and who not in ('status', 'on', 'off', 'set', 'add', 'tick', 'place')
            and verb in (('on', 'off') if detached else ('set', 'remove')) and (who != 'day' or verb == 'set'))


def allowed(args):
    if not isinstance(args, list) or not 0 < len(args) <= 64:
        return False
    if not all(isinstance(a, str) and '\0' not in a and len(a.encode('utf-8', 'surrogatepass')) <= MAX_WORD for a in args):
        return False
    if args[0] == 'desktop':
        verb = next((a for before, a in zip(args, args[1:]) if before != '--theme' and not a.startswith('-')), None)
        return verb is None or verb in DESKTOP
    if any(a in REFUSED for a in args):
        return False
    return any(tuple(args[:len(a)]) == a for a in ALLOWED) or a_time(args)


def run(args, timeout=RUN_TIMEOUT):
    """A lighting change is never our child: the page asks for those with
    --detach, which queues them in a unit of their own."""
    try:
        p = subprocess.run([engine(), *args], stdin=subprocess.DEVNULL, capture_output=True, timeout=timeout, start_new_session=True)
        return {'code': p.returncode, 'out': p.stdout.decode('utf-8', 'replace'), 'err': p.stderr.decode('utf-8', 'replace')[-8000:]}
    except FileNotFoundError:
        return {'code': 127, 'out': '', 'err': 'the engine is not there'}
    except PermissionError:
        return {'code': 126, 'out': '', 'err': 'the engine can not be started'}
    except subprocess.TimeoutExpired:
        return {'code': 124, 'out': '', 'err': f'no answer within {timeout} s'}
    except (OSError, ValueError) as e:
        return {'code': 125, 'out': '', 'err': f'the engine can not be started: {getattr(e, "strerror", None) or e}'}


# ---- the windows that listen --------------------------------------------------------------

class Hub:
    def __init__(self):
        self.lock = threading.Lock()
        self.clients = set()
        self.active = threading.Event()
        self.last_seen = time.monotonic()
        self.last = {}                  # kind -> its last message, for a window that opens later
        self.previewing = False

    def join(self):
        q = queue.Queue(maxsize=500)
        with self.lock:
            for message in self.last.values():
                q.put_nowait(message)
            self.clients.add(q)
            self.active.set()
        return q

    def leave(self, q):
        with self.lock:
            self.clients.discard(q)
            self.last_seen = time.monotonic()
            if not self.clients:
                self.active.clear()
                threading.Timer(GRACE, self.closed).start()

    def closed(self):
        """Nobody came back: what the next window hears has to be new. A page that is only read again
        gets the last messages, some of which (the parts, the settings) come once in half a minute."""
        with self.lock:
            if self.clients or time.monotonic() - self.last_seen < GRACE - 0.1:
                return
            self.last.clear()
        self.end_preview()

    def send(self, kind, keep=False, **data):
        message = json.dumps({'type': kind, **data}, separators=(',', ':'))
        with self.lock:
            if keep:
                self.last[kind if kind != 'daemon' else f"daemon:{data.get('method', 'state')}"] = message
            for q in list(self.clients):
                try:
                    q.put_nowait(message)
                except queue.Full:          # a window that hangs: it asks for everything again when it is back
                    self.clients.discard(q)

    def end_preview(self):
        """The last window closed with a preview on the case: the saved look comes back."""
        if self.active.is_set() or not self.previewing:
            return
        self.previewing = False
        if (read_json(CACHE / 'preview.json') or {}).get('state') in ('queued', 'applying', 'live', 'blocked'):
            run(['theme', 'preview', '--end', '--reason', 'panel-closed'])


hub = Hub()


def read_text(path, limit=1 << 20):
    try:
        with open(path, 'rb') as f:
            return f.read(limit).decode('utf-8', 'replace')
    except OSError:
        return None


def read_json(path):
    try:
        v = json.loads(read_text(path) or '')
        return v if isinstance(v, dict) else None
    except ValueError:
        return None


def send_desktop():
    """The Omarchy theme's colours, which the window wears."""
    hub.send('palette', keep=True, name=(read_text(OMARCHY / 'theme.name') or '').strip(), colors=read_text(OMARCHY / 'theme/colors.toml') or '')


def send_preview():
    # Where the engine looks (preview_method in lib/pc-lights/preview.sh): '' is a PC that was never checked.
    method = (read_text(CONFIG / 'preview-method') or '').strip()
    if not method:
        given = (read_json(CONFIG / 'profile.json') or {}).get('preview')
        method = str(given.get('method') or '') if isinstance(given, dict) else ''
    hub.send('preview', keep=True, preview=read_json(CACHE / 'preview.json'), method=method if method in ('effect', 'rgbconfig') else '')


# ---- what changes on disk -------------------------------------------------------------------

class Watcher(threading.Thread):
    """inotify through libc: no program to install, and nothing to do while nothing happens."""
    MASK = 0x8 | 0x80 | 0x100 | 0x200           # close_write, moved_to, create, delete
    LATER = 0.15                                # seconds: files that change together are one message

    def __init__(self):
        super().__init__(daemon=True)
        self.dirs = {'config': CONFIG, 'themes': CONFIG / 'themes', 'cache': CACHE, 'pending': CACHE / 'pending', 'previews': CACHE / 'previews',
                     'media': CACHE / 'media', 'jobs': CACHE / 'media/jobs', 'desktop': CACHE / 'desktop', 'omarchy': OMARCHY}

    def run(self):
        while True:
            hub.active.wait()
            send_desktop()
            send_preview()
            try:
                self.watch()
            except OSError as e:
                say(f'can not watch the folders ({e}); looking every 5 s instead')
                while hub.active.is_set():
                    time.sleep(5)
                    hub.send('files', changed=['poll/'])
                    send_desktop()
                    send_preview()

    def watch(self):
        libc = ctypes.CDLL(None, use_errno=True)
        fd = libc.inotify_init1(os.O_NONBLOCK | os.O_CLOEXEC)
        if fd < 0:
            raise OSError(ctypes.get_errno(), 'inotify')
        try:
            names, have = {}, set()

            def look():
                for name, path in self.dirs.items():
                    if name in have:
                        continue
                    wd = libc.inotify_add_watch(fd, os.fsencode(path), self.MASK | 0x1000000)       # directories only
                    if wd >= 0:
                        names[wd] = name
                        have.add(name)
            look()
            changed, looked = set(), time.monotonic()
            while hub.active.is_set():
                ready = select.select([fd], [], [], self.LATER if changed else 2)[0]
                if ready:
                    data, at = os.read(fd, 65536), 0
                    while at < len(data):
                        wd, mask, _, size = struct.unpack_from('iIII', data, at)
                        base = data[at + 16:at + 16 + size].rstrip(b'\0').decode('utf-8', 'replace')
                        at += 16 + size
                        if mask & 0x8000:                   # the folder itself is gone
                            have.discard(names.pop(wd, ''))
                        elif mask & 0x4000:                 # too much at once: look at everything
                            changed.add('poll/')
                        elif base and not re.search(r'\.tmp(\.|$)|\.lock$|^lock$|^feeds$', base):
                            changed.add(f'{names.get(wd, "")}/{base}')
                    continue
                if changed:
                    self.tell(changed)
                    changed = set()
                if len(have) < len(self.dirs) and time.monotonic() - looked > 5:
                    looked = time.monotonic()
                    look()
        finally:
            os.close(fd)

    @staticmethod
    def tell(changed):
        if any(c.startswith('omarchy/') for c in changed) or 'poll/' in changed:
            send_desktop()
        if changed & {'cache/preview.json', 'config/preview-method', 'config/profile.json', 'poll/'}:
            send_preview()
        hub.send('files', changed=sorted(changed))


# ---- the Lian Li daemon, read-only -------------------------------------------------------------

def slim(method, data):
    """Only what the page shows leaves here."""
    if method == 'GetConfig':
        rgb = data.get('rgb') if isinstance(data.get('rgb'), dict) else {}
        return {'lcds': [{'serial': x.get('serial'), 'path': os.path.basename(str(x.get('path') or ''))} for x in data.get('lcds') or [] if isinstance(x, dict)],
                'rgb': [str(d.get('device_id') if isinstance(d, dict) else d) for d in rgb.get('devices') or []],
                'thermal_alert': data.get('thermal_alert')}
    if method == 'ListDevices':
        keys = ('device_id', 'name', 'family', 'serial', 'fan_count', 'has_fan', 'has_lcd', 'has_pump', 'wireless_group_mac')
        return [{k: d.get(k) for k in keys} for d in data if isinstance(d, dict)]
    if method == 'GetTelemetry':
        return {'fan_rpms': data.get('fan_rpms') or {}, 'coolant_temps': data.get('coolant_temps') or {}}
    return {'version': data.get('version'), 'instance_id': data.get('instance_id')}


class Daemon(threading.Thread):
    METHODS = ('GetDaemonInfo', 'ListDevices', 'GetConfig', 'GetTelemetry')

    def __init__(self):
        super().__init__(daemon=True)
        self.want = threading.Event()           # somebody asked for the settings again

    def run(self):
        wait = 0
        while True:
            hub.active.wait()
            try:
                self.talk()
                wait = 0
            except (OSError, ValueError) as e:
                hub.send('daemon', keep=True, state='offline', why=str(e)[:200])
            wait = min(10, wait + 2)
            until = time.monotonic() + wait
            while hub.active.is_set() and time.monotonic() < until and not self.want.is_set():
                time.sleep(0.2)
            self.want.clear()

    def talk(self):
        with socket.socket(socket.AF_UNIX) as s:
            s.settimeout(3)
            s.connect(str(DAEMON))
            f = s.makefile('rb')
            instance, slow = None, 0.0
            while hub.active.is_set():
                now = time.monotonic()
                ask = ['GetTelemetry']
                if now - slow >= 30:
                    ask, slow = ['GetDaemonInfo', 'ListDevices', *(['GetConfig'] if instance is None else []), 'GetTelemetry'], now
                if self.want.is_set():
                    self.want.clear()
                    ask += ['GetConfig', 'ListDevices']
                for method in ask:
                    data = self.ask(s, f, method)
                    if data is None:
                        continue
                    if method == 'GetDaemonInfo':
                        if instance not in (None, data.get('instance_id')):
                            self.want.set()
                        instance = data.get('instance_id')
                    hub.send('daemon', keep=True, method=method, data=slim(method, data))
                hub.send('daemon', keep=True, state='online')
                time.sleep(max(0, 1 - (time.monotonic() - now)))

    def ask(self, s, f, method):
        assert method in self.METHODS
        s.sendall(json.dumps({'method': method}).encode() + b'\n')
        line = f.readline(8 << 20)
        if not line:
            raise OSError('the daemon hung up')
        reply = json.loads(line)
        if not isinstance(reply, dict) or reply.get('status') == 'error':
            return None
        data = reply.get('data')
        return data if isinstance(data, list if method == 'ListDevices' else dict) else None


# ---- the PC's own temperatures --------------------------------------------------------------------

def number(text):
    try:
        v = float(str(text).strip())
        return v if v == v and abs(v) != float('inf') else None
    except ValueError:
        return None


class Sensors(threading.Thread):
    def __init__(self):
        super().__init__(daemon=True)
        self.again = threading.Event()

    def run(self):
        while True:
            hub.active.wait()
            self.again.clear()
            try:
                sources = json.loads(run(['sensors', '--json'], 10)['out'])
            except ValueError:
                sources = None
            if not isinstance(sources, dict) or sources.get('v') != 1:
                sources = {}
            hub.send('sources', keep=True, sources=sources)
            self.read(sources)

    def read(self, sources):
        cpu, gpu = (x if isinstance(x, dict) and x.get('available') is not False else {} for x in (sources.get('cpu'), sources.get('gpu')))
        nvidia = Nvidia(gpu) if gpu.get('kind') == 'nvidia-smi' else None
        try:
            while hub.active.is_set() and not self.again.is_set():
                now = {'cpu': self.file(cpu)}
                now.update(nvidia.now() if nvidia else {'gpu': self.file(gpu), 'load': None, 'watts': None})
                hub.send('sensors', keep=True, **now)
                self.again.wait(2)
        finally:
            if nvidia:
                nvidia.stop()

    @staticmethod
    def file(source):
        path = str(source.get('input') or '')
        v = number(read_text(path, 64)) if path.startswith('/sys/') else None
        return None if v is None else round(v * (number(source.get('scale')) or 0.001), 1)


class Nvidia:
    """One nvidia-smi that keeps talking is far cheaper than one per reading."""
    def __init__(self, source):
        given = source.get('cmd')
        self.cmd = [str(x) for x in given] if isinstance(given, list) and given and os.path.basename(str(given[0])) == 'nvidia-smi' else \
            ['nvidia-smi', '--query-gpu=temperature.gpu,utilization.gpu,power.draw', '--format=csv,noheader,nounits', '-lms', '2000']
        self.last, self.at, self.fails, self.proc = {}, 0.0, 0, None

    def start(self):
        try:
            self.proc = subprocess.Popen(self.cmd, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True)
            threading.Thread(target=self.listen, args=(self.proc,), daemon=True).start()
        except OSError:
            self.fails = 99

    def listen(self, proc):
        for line in proc.stdout:
            f = [number(x) for x in line.split(',')]
            if len(f) >= 3:
                self.last, self.at, self.fails = {'gpu': f[0], 'load': f[1], 'watts': f[2]}, time.monotonic(), 0
        proc.wait()
        self.fails += 1

    def now(self):
        if self.fails < 3 and (self.proc is None or self.proc.poll() is not None):
            self.start()
        fresh = time.monotonic() - self.at < 10
        return self.last if fresh and self.last else {'gpu': None, 'load': None, 'watts': None}

    def stop(self):
        self.fails = 99
        if self.proc and self.proc.poll() is None:
            self.proc.terminate()


watcher, daemon, sensors = Watcher(), Daemon(), Sensors()
talk = ask.Talk(run, hub.send, CACHE, HERE.parent / 'docs')


# ---- requests ----------------------------------------------------------------------------------

def same_user(client, port):
    """Is the other end of this connection a program of ours? The kernel says whose socket it is."""
    mine, theirs = f'0100007F:{port:04X}', f'0100007F:{client[1]:04X}'
    try:
        with open('/proc/net/tcp', encoding='ascii') as f:
            for line in f:
                p = line.split()
                if len(p) > 7 and p[1] == theirs and p[2] == mine:
                    return int(p[7]) == os.getuid()
    except (OSError, ValueError):
        pass
    return False


def version():
    h = hashlib.sha256()
    for p in (HERE / 'serve.py', HERE / 'ask.py', DIST / 'index.html'):
        h.update(p.read_bytes() if p.is_file() else b'-')
    return h.hexdigest()[:12]


class Handler(BaseHTTPRequestHandler):
    protocol_version = 'HTTP/1.1'
    server_version = 'lumenaire'
    sys_version = ''
    timeout = 60

    def log_message(self, *_):
        pass

    def log_error(self, *_):
        pass

    # -- answers
    def head(self, code, kind, length=None, **more):
        self.send_response(code)
        self.send_header('Content-Type', kind)
        if length is not None:
            self.send_header('Content-Length', str(length))
        for k, v in {'X-Content-Type-Options': 'nosniff', 'Referrer-Policy': 'no-referrer', 'Cross-Origin-Resource-Policy': 'same-origin',
                     'Content-Security-Policy': CSP, 'Cache-Control': 'no-store', **more}.items():
            self.send_header(k.replace('_', '-'), v)
        self.end_headers()

    def answer(self, body, code=200):
        data = json.dumps(body, separators=(',', ':')).encode()
        self.head(code, 'application/json', len(data))
        if self.command != 'HEAD':
            self.wfile.write(data)

    def refuse(self, code, why):
        self.close_connection = True
        self.answer({'error': why}, code)

    # -- who asks
    def welcome(self, change):
        names = self.server.names
        if self.headers.get('Host', '') not in names:
            return self.refuse(421, 'this is not the address of the app')
        origin, site = self.headers.get('Origin'), self.headers.get('Sec-Fetch-Site')
        if origin is not None and origin not in {f'http://{n}' for n in names}:
            return self.refuse(403, 'another website may not use this')
        # A page elsewhere may link here ("cross-site", a plain visit), but not fetch from here.
        visit = not change and self.headers.get('Sec-Fetch-Mode') == 'navigate' and not self.path.startswith('/api/')
        if site not in (None, 'same-origin', 'none') and not visit:
            return self.refuse(403, 'another website may not use this')
        if change and self.headers.get('Content-Type', '').split(';')[0] != 'application/json':
            return self.refuse(415, 'send JSON')
        if not getattr(self, 'known', False):
            if not same_user(self.client_address, self.server.server_port):
                return self.refuse(403, 'another user may not use this')
            self.known = True               # for this connection, which stays the same program's
        return True

    def do_HEAD(self):
        self.do_GET()

    def do_GET(self):
        if not self.welcome(False):
            return None
        url = urlsplit(self.path)
        if url.path == '/api/hello':
            return self.answer({'app': 'lumenaire', 'version': self.server.version, 'pid': os.getpid(), 'windows': len(hub.clients)})
        if url.path == '/api/ask':
            return self.answer({'agents': talk.agents(), 'talk': talk.state()})
        if url.path == '/api/events':
            return self.events()
        if url.path == '/api/file':
            return self.media((parse_qs(url.query).get('path') or [''])[0])
        if url.path.startswith('/api/'):
            return self.refuse(404, 'there is no such thing')
        return self.page(unquote(url.path))

    def do_POST(self):
        tools = self.path == '/mcp'
        if not (self.welcome_agent() if tools else self.welcome(True)):
            return None
        try:
            size = int(self.headers.get('Content-Length') or 0)
        except ValueError:
            size = -1
        if not 0 <= size <= MAX_BODY:
            return self.refuse(413, 'too much')
        try:
            body = json.loads(self.rfile.read(size) or b'{}')
        except ValueError:
            body = None
        if tools:
            return self.tools(body)
        if not isinstance(body, dict):
            return self.refuse(400, 'send a JSON object')
        if self.path == '/api/run':
            args = body.get('args')
            if not allowed(args):
                return self.refuse(403, 'the app may not run that')
            if args[:2] == ['theme', 'preview'] and len(args) > 2 and not args[2].startswith('--'):
                hub.previewing = True
            return self.answer(run(args))
        if self.path == '/api/ask':
            return self.ask(body)
        if self.path == '/api/open':
            return self.open(body.get('what'))
        if self.path == '/api/daemon':
            daemon.want.set()
            if body.get('only') != 'daemon':
                sensors.again.set()
            return self.answer({'ok': True})
        if self.path == '/api/quit':
            self.answer({'ok': True})
            threading.Thread(target=self.server.shutdown, daemon=True).start()
            return None
        return self.refuse(404, 'there is no such thing')

    # -- the agent
    def welcome_agent(self):
        """The agent that ask.py started, and nobody else: it has the key of this run. No page of any kind."""
        if self.headers.get('Host', '') not in self.server.names or self.headers.get('Origin') is not None or self.headers.get('Sec-Fetch-Site') is not None:
            return self.refuse(403, 'only the agent may use this')
        if not same_user(self.client_address, self.server.server_port) or not talk.may(self.headers.get('Authorization')):
            return self.refuse(401, 'only the agent may use this')
        return True

    def tools(self, body):
        if body is None:
            return self.refuse(400, 'send JSON')
        out = [r for r in map(talk.rpc, body) if r] if isinstance(body, list) else talk.rpc(body)
        if out:
            return self.answer(out)
        self.head(202, 'application/json', 0)
        return None

    def ask(self, body):
        do = body.get('do')
        if do == 'say':
            why = talk.start(body.get('text'), body.get('agent'), body.get('theme'), body.get('look'))
            return self.answer({'ok': not why, 'error': why})
        if do == 'stop':
            talk.stop()
        elif do == 'clear':
            talk.clear()
        elif do == 'answered':
            talk.answered(body.get('id'), body.get('state'))
        else:
            return self.refuse(400, 'there is no such thing')
        return self.answer({'ok': True})

    def open(self, what):
        cmd = {'log': ['xdg-terminal-exec', 'journalctl', '--user', '-t', 'pc-lights', '-n', '200', '-f'],
               'design': [engine(), 'omarchy', 'design'],
               # The live preview's one-time check: it asks in there before each thing it tries.
               'check': ['xdg-terminal-exec', 'bash', '-c', '"$0" theme preview --measure; echo; read -rp "Enter closes this window. "', engine()],
               # What lets the case follow the desktop's theme: it says what it writes, in the person's sight.
               'hook': ['xdg-terminal-exec', 'bash', '-c', '"$0" install --hook; echo; read -rp "Enter closes this window. "', engine()]}.get(what)
        if not cmd:
            return self.refuse(404, 'there is no such thing')
        try:
            subprocess.Popen(cmd, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
        except OSError as e:
            return self.answer({'ok': False, 'error': str(e)})
        return self.answer({'ok': True})

    # -- the stream
    def events(self):
        self.close_connection = True
        self.head(200, 'text/event-stream', X_Accel_Buffering='no', Connection='close')
        q = hub.join()
        try:
            self.wfile.write(b'retry: 1000\n\n')
            self.wfile.flush()
            while not self.server.ending:
                try:
                    message = q.get(timeout=10)
                    self.wfile.write(f'data: {message}\n\n'.encode())
                except queue.Empty:
                    if q not in hub.clients:
                        break
                    self.wfile.write(b':\n\n')          # still here? a window that closed is noticed now
                self.wfile.flush()
        except OSError:
            pass
        finally:
            hub.leave(q)

    # -- files
    def page(self, path):
        name = path.lstrip('/') or 'index.html'
        target = (DIST / name).resolve()
        if DIST not in target.parents or not target.is_file():
            if '.' in name.rsplit('/', 1)[-1]:
                return self.refuse(404, 'there is no such file')
            target = DIST / 'index.html'
            if not target.is_file():
                return self.refuse(503, 'the page is not built: run "bun run build" in app/web')
        data = target.read_bytes()
        lasting = 'public, max-age=31536000, immutable' if '/assets/' in str(target) else 'no-cache'
        self.head(200, TYPES.get(target.suffix, 'application/octet-stream'), len(data), Cache_Control=lasting)
        if self.command != 'HEAD':
            self.wfile.write(data)
        return None

    def media(self, path):
        """A picture or video in the engine's folders, in parts when the page asks so (a video that loops does)."""
        p = os.path.normpath(path) if path.startswith('/') else ''
        ext = os.path.splitext(p)[1].lower()
        if ext not in MEDIA or not any(p.startswith(f'{root}/') for root in (CONFIG, CACHE)):
            return self.refuse(403, 'not a picture or video of a theme')
        try:
            with open(p, 'rb') as f:
                size = os.fstat(f.fileno()).st_size
                start, end, code, more = 0, size - 1, 200, {}
                m = re.fullmatch(r'bytes=(\d*)-(\d*)', self.headers.get('Range') or '')
                if m and (m[1] or m[2]):
                    start = int(m[1]) if m[1] else max(0, size - int(m[2]))
                    end = min(size - 1, int(m[2])) if m[1] and m[2] else size - 1
                    # A video that plays would hold its connection for all of it, and a browser has six; it asks for the next part itself.
                    end = min(end, start + PART - 1)
                    if start > end:
                        self.head(416, 'text/plain', 0, Content_Range=f'bytes */{size}')
                        return None
                    code, more = 206, {'Content_Range': f'bytes {start}-{end}/{size}'}
                self.head(code, TYPES[ext], end - start + 1, Accept_Ranges='bytes', Cache_Control='private, max-age=3600', **more)
                if self.command == 'HEAD':
                    return None
                f.seek(start)
                left = end - start + 1
                while left > 0:
                    part = f.read(min(1 << 18, left))
                    if not part:
                        break
                    self.wfile.write(part)
                    left -= len(part)
        except FileNotFoundError:
            return self.refuse(404, 'that file is gone')
        except (BrokenPipeError, ConnectionResetError):
            self.close_connection = True
        except OSError as e:
            say(f'{p}: {e}')
            self.close_connection = True
        return None


class Server(ThreadingHTTPServer):
    daemon_threads = True
    allow_reuse_address = True

    def __init__(self, port):
        super().__init__(('127.0.0.1', port), Handler)
        self.ending = False
        self.version = version()
        self.names = {f'127.0.0.1:{self.server_port}', f'localhost:{self.server_port}'}

    def handle_error(self, request, client_address):
        if not isinstance(sys.exc_info()[1], (ConnectionError, TimeoutError)):
            super().handle_error(request, client_address)


def main():
    a = argparse.ArgumentParser(description='The local half of the Lumenaire app.')
    a.add_argument('--port', type=int, default=int(os.environ.get('LUMENAIRE_APP_PORT') or PORT))
    a.add_argument('--stay', action='store_true', help='keep running without a window')
    o = a.parse_args()
    try:
        server = Server(o.port)
    except OSError as e:
        raise SystemExit(f'lumenaire app: port {o.port}: {e.strerror}') from e
    if not shutil.which('jq'):
        say('jq is missing: the engine needs it')
    for t in (watcher, daemon, sensors):
        t.start()

    def idle():
        while not server.ending:
            time.sleep(5)
            if not hub.clients and time.monotonic() - hub.last_seen > 30:
                talk.stop('The window closed, so it was stopped.')
            if not o.stay and not hub.clients and time.monotonic() - hub.last_seen > IDLE:
                say('no window for a while: done')
                server.shutdown()
                return
    threading.Thread(target=idle, daemon=True).start()
    signal.signal(signal.SIGTERM, lambda *_: threading.Thread(target=server.shutdown, daemon=True).start())
    talk.port = server.server_port
    print(f'Lumenaire: http://127.0.0.1:{server.server_port}/', flush=True)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    server.ending = True
    talk.stop(wait=True)
    hub.active.clear()
    hub.end_preview()


if __name__ == '__main__':
    main()
