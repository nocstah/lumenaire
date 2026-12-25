"""theme.jq against effects.py: the same effects, defaults, limits and messages.

    python3 -IB effects-parity.py <lib/pc-lights>

The engine checks and lists effects in jq, so that no Python starts for it, and
effects.py checks what it is told to draw. Prints one line and exits 1 when the
two disagree. Reads only the folder it is given.
"""
import importlib.util
import json
import subprocess
import sys
import tempfile

lib = sys.argv[1]
spec = importlib.util.spec_from_file_location('effects', lib + '/effects.py')
effects = importlib.util.module_from_spec(spec)
spec.loader.exec_module(effects)


with open(lib + '/theme-check.jq') as f:
    checks = f.read()


def jq(program, **files):
    with tempfile.TemporaryDirectory() as d:
        args = []
        for name, value in files.items():
            with open('%s/%s' % (d, name), 'w') as f:
                json.dump(value, f)
            args += ['--slurpfile', name, '%s/%s' % (d, name)]
        out = subprocess.run(['jq', '-nc', '-L', lib, *args, 'include "theme"; ' + checks + program], capture_output=True, text=True)
    if out.returncode:
        sys.exit('jq: ' + out.stderr[:400])
    return [json.loads(line) for line in out.stdout.splitlines()]


ok = ['ff0000', '#00FF00']
values = [{}, [], None, 'drift', 5, {'colors': ok}, {'effect': 'drift', '_note': 'hi', 'speed': 2, 'mode': 'Wave'},
          {'gradient': ok, '_note': 1, 'colors': ok}]
for colors in (None, [], ['ff0000'], ok, ok * 4, ok * 5, ['x', 'y'], ['ff0000', 'ff00zz'], 'ff0000', [1, 2], 3):
    for effect in ('breathe', 'drift', 'zap', None, 5):
        values += [{'effect': effect, 'colors': colors, **more} for more in ({}, {'period': 8}, {'period': 17.5})]
    values += [{'gradient': colors, **more} for more in ({}, {'effect': 'rain'}, {'reverse': 1, 'period': 3}, {'blend': 'wheel'}, {'blend': 'x'})]
for key in ('period', 'floor', 'spread', 'reverse', 'blend'):
    values += [{'effect': 'ember', key: x} for x in (0, 1, 1.01, -0.1, 7.9, 8, 600, 601, '8', True, False, None, [1], 'wheel', 'straight')]
values += [{'effect': 'drift', 'roles': r} for r in (
    None, [], ['fans'], ['strimers', 'rings', 'ram'], ['fans.side', 'strimer.gpu', 'pump.ring', 'screen.main.ring', 'pump.logo'],
    ['gpu'], ['board'], ['screen.main'], ['peripherals'], ['x'], [1], 'fans', {})]

got = jq('$v[0][] as $x | (false, true) as $scene | [$x | effect_problems("at"; $scene)] | sort', v=values)
want = [sorted(effects.check(v, 'at', scene)) for v in values for scene in (False, True)]
for i, (a, b) in enumerate(zip(want, got)):
    if a != b:
        sys.exit('%s (scene %s)\n  effects.py %s\n  theme.jq   %s' % (json.dumps(values[i // 2]), bool(i % 2), a, b))
if len(want) != len(got):
    sys.exit('%d checks, %d answers' % (len(want), len(got)))

listing = jq('effects_listing({})')[0]
listing.pop('modes')
if listing != effects.listing():
    sys.exit('the lists differ\n  effects.py %s\n  theme.jq   %s' % (json.dumps(effects.listing()), json.dumps(listing)))
print('%d effects and %d checks agree' % (len(listing['effects']), len(want)))
