#!/usr/bin/env python3
"""lumenaire app: Lumenaire in a window of its own (docs/APP.md).

  lumenaire app          open the window, or go to the one that is open
  lumenaire app --url    only start the server, and say where it is
  lumenaire app --stop   end the server

The server (serve.py) is started when it isn't there, and started again when it
is of another version than this folder. It ends by itself a while after the
last window closes, so nothing stays behind.
"""
import json
import os
import re
import shutil
import subprocess
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path

import serve

PORT = int(os.environ.get('LUMENAIRE_APP_PORT') or serve.PORT)
URL = f'http://127.0.0.1:{PORT}/'
# The window's own address: a browser names an app's window after its address, without the port, so at "/" every
# program with a page on this PC would be the same window to the dock, the title bar and the launcher (StartupWMClass).
PAGE = f'{URL}lumenaire'
WINDOW = re.compile(r'-127\.0\.0\.1__lumenaire-')
USAGE = 'usage: lumenaire app [--url | --stop]'
BROWSERS = ('chromium', 'google-chrome-stable', 'google-chrome', 'brave', 'brave-browser', 'helium-browser', 'vivaldi-stable', 'microsoft-edge-stable')


def say(text):
    print(f'lumenaire: {text}', file=sys.stderr)


def ours():
    """Is it this user who listens on the port? Another one's program could greet like Lumenaire does."""
    try:
        for line in Path('/proc/net/tcp').read_text(encoding='ascii').splitlines()[1:]:
            p = line.split()
            if p[1] == f'0100007F:{PORT:04X}' and p[3] == '0A':
                return int(p[7]) == os.getuid()
    except (OSError, ValueError, IndexError):
        pass
    return False


def hello():
    """What answers on the port: its greeting, None when nothing does, {} when it is something else."""
    try:
        with urllib.request.urlopen(f'{URL}api/hello', timeout=2) as r:
            m = json.load(r)
        return m if isinstance(m, dict) and m.get('app') == 'lumenaire' and ours() else {}
    except urllib.error.HTTPError:
        return {}
    except urllib.error.URLError as e:
        return None if isinstance(e.reason, ConnectionRefusedError) else {}
    except (OSError, ValueError):
        return {}


def until(ready, seconds):
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        if ready():
            return True
        time.sleep(0.05)
    return False


def stop():
    try:
        urllib.request.urlopen(urllib.request.Request(f'{URL}api/quit', data=b'{}', headers={'Content-Type': 'application/json'}), timeout=5).close()
    except OSError:
        pass
    return until(lambda: hello() is None, 8)


def start():
    """The server of this folder answers on the port, or the reason why it doesn't."""
    there = hello()
    if there == {}:
        return f'another program uses port {PORT}; set LUMENAIRE_APP_PORT to a free one'
    if there and there.get('version') != serve.version():
        if not stop():
            return "the app's old server doesn't end; close its windows and try again"
        there = None
    if not there:
        cmd = [sys.executable, str(Path(serve.__file__).resolve()), '--port', str(PORT)]
        if shutil.which('systemd-cat'):         # its messages go where the engine's are ("Show log")
            cmd = ['systemd-cat', '-t', 'pc-lights', *cmd]
        subprocess.Popen(cmd, cwd='/', stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
        if not until(hello, 8):
            return "the app's server didn't start; see: journalctl --user -t pc-lights"
    return ''


def focus():
    """Goes to the window that is open (Hyprland)."""
    if not shutil.which('hyprctl'):
        return False
    try:
        windows = json.loads(subprocess.run(['hyprctl', 'clients', '-j'], capture_output=True, text=True, timeout=3).stdout)
    except (OSError, ValueError, subprocess.TimeoutExpired):
        return False
    for w in windows if isinstance(windows, list) else []:
        if WINDOW.search(str(w.get('class'))) and re.fullmatch(r'0x[0-9a-f]+', str(w.get('address'))):
            at = f'address:{w["address"]}'
            for cmd in (['dispatch', f'hl.dsp.focus({{ window = "{at}" }})'], ['dispatch', 'focuswindow', at]):
                if subprocess.run(['hyprctl', *cmd], capture_output=True, text=True, timeout=3).stdout.strip() == 'ok':
                    return True
    return False


def window():
    if focus():
        return ''
    own = next((b for b in BROWSERS if shutil.which(b)), None)
    cmd = ['omarchy-launch-webapp', PAGE] if shutil.which('omarchy-launch-webapp') else [own, f'--app={PAGE}'] if own else ['xdg-open', PAGE]
    try:
        subprocess.Popen(cmd, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
    except OSError:
        return f'no browser found to show it in; open {PAGE} yourself'
    return ''


def main(args):
    if args in (['-h'], ['--help']):
        print(USAGE)
        return 0
    if args not in ([], ['--url'], ['--stop']):
        say(USAGE)
        return 2
    if args == ['--stop']:
        if hello():
            stop()
        return 0
    if not (serve.DIST / 'index.html').is_file():
        say('the app is not built: run "make app" in its folder')
        return 1
    why = start() or ('' if args else window())
    if why:
        say(why)
        return 1
    if args:
        print(PAGE)
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
