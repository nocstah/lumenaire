#!/usr/bin/env python3
"""daemon-rules.py — what lian-li-linux 1.2.5 refuses in a lighting request.

  daemon-rules.py <caps.json> <request.json>      prints the daemon's refusal, or nothing
  daemon-rules.py --config <caps.json> <config.json>   the same for every entry of a saved config

The fake daemon (fake-socat) asks it about every lighting request, so a test
fails when the engine sends something the real one would not take: a loop with
too many frames, frames of the wrong length, more than 20 a second, an effect
the device or that strand has not got. The packed size of a wireless loop is
checked when PCL_TEST_TUZ names a program that prints the daemon's compressed
size of its input (tests/effects/run.sh); $HOME/loop-room "<n>" stands in for
it: a loop with more than n different colours "exceeds" the device's room.
"""
import json
import os
import subprocess
import sys

ROOM = 12288


def modes(cap, scope):
    for r in cap.get('region_parameters') or []:
        if r['scope'] == scope:
            return {e['mode'] for e in r['effects']}
    return None


def effect_error(cap, effect):
    """A capability answer without region_parameters says nothing: no check."""
    scope = effect.get('scope', 'All')
    if scope not in (cap.get('effect_regions') or ['All']):
        return 'RGB effect error: unsupported RGB region: ' + scope
    have = modes(cap, scope)
    if have is not None and effect['mode'] not in have and effect['mode'] != 'Off':
        if 'Segment1' in (cap.get('effect_regions') or []) and scope == 'All':
            return 'RGB effect error: unsupported whole-Strimer RGB mode: ' + effect['mode']
        return 'RGB effect error: unsupported RGB mode: ' + effect['mode']
    return None


def colours_ok(colours):
    return isinstance(colours, list) and all(
        isinstance(c, list) and len(c) == 3 and all(type(v) is int and 0 <= v <= 255 for v in c) for c in colours)


def frames_error(cap, p):
    counts = [z['led_count'] for z in cap['zones']]
    frames, ms = p.get('frames'), p.get('interval_ms')
    if not isinstance(frames, list) or type(ms) is not int or not all(colours_ok(f) for f in frames):
        return 'Invalid request: SetRgbFrames'
    if cap.get('supports_direct') is False or cap.get('software_modes') == []:
        return 'RGB frames error: device %s does not support software RGB' % cap['device_id']
    if ms < 50:
        return 'RGB frames error: RGB animation is limited to 20 frames per second'
    if not 1 <= len(frames) <= 2048:
        return 'RGB frames error: invalid RGB frame count'
    if any(len(f) != sum(counts) for f in frames):
        return 'RGB frames error: RGB frame does not match device layout'
    if not cap['device_id'].startswith('wireless:'):
        return None
    room = os.path.join(os.environ.get('HOME', ''), 'loop-room')
    big = False
    if os.path.exists(room):
        with open(room) as f:
            big = len({tuple(c) for frame in frames for c in frame}) > int(f.read())
    if os.environ.get('PCL_TEST_TUZ'):
        raw = bytes(v for frame in frames for c in frame for v in c)
        out = subprocess.run([os.environ['PCL_TEST_TUZ']], input=raw, stdout=subprocess.PIPE, check=True).stdout
        big = big or int(out) > ROOM
    return 'RGB frames error: compressed RGB animation exceeds %d bytes' % ROOM if big else None


def request_error(caps, req):
    p = req.get('params') or {}
    cap = caps.get(p.get('device_id'))
    if req['method'] == 'SetRgbFrames':
        return frames_error(cap, p) if cap else 'RGB frames error: device %s does not support software RGB' % p.get('device_id')
    if cap is None:
        return 'RGB effect error: RGB device is unavailable or has an unsupported layout: %s' % p.get('device_id')
    zone = p.get('zone')
    if type(zone) is not int or not 0 <= zone < len(cap['zones']):
        return 'RGB effect error: RGB zone is out of range'
    if req['method'] == 'SetRgbDirect':
        if not colours_ok(p.get('colors')) or len(p['colors']) > cap['zones'][zone]['led_count']:
            return 'RGB direct error: too many colors for the zone'
        return None
    if p['effect']['mode'] == 'Direct':
        return 'RGB effect error: Direct needs SetRgbDirect'
    if len(cap.get('effect_regions') or []) > 1 and zone != 0:
        return 'RGB effect error: animation modes apply to the device group, not individual fans'
    return effect_error(cap, p['effect'])


def config_errors(caps, config):
    """Entries the daemon would draw wrong or not at all, one line each."""
    for d in config.get('rgb', {}).get('devices', []):
        cap = caps.get(d['device_id'])
        if cap is None:
            continue
        zones, regions = d.get('zones') or [], d.get('regions') or []
        for z in zones:
            e, n = z['effect'], cap['zones'][z['zone_index']]['led_count']
            if e['mode'] == 'Direct':
                if not colours_ok(e['colors']) or len(e['colors']) != n:
                    yield '%s: a Direct zone needs %d colours' % (d['device_id'], n)
                if regions:
                    yield '%s: regions would be drawn instead of the Direct zones' % d['device_id']
            # A saved cable effect that only strands have is spread over them.
            elif not regions and effect_error(cap, e) and effect_error(cap, dict(e, scope='Segment1')):
                yield '%s: %s' % (d['device_id'], effect_error(cap, e))
        for r in regions:
            if effect_error(cap, r['effect']):
                yield '%s: %s' % (d['device_id'], effect_error(cap, r['effect']))
        named = {r['effect'].get('scope', 'All') for r in regions}
        strands = {s for s in cap.get('effect_regions') or [] if s.startswith('Segment')}
        if named & strands and named != strands:
            yield '%s: a strand is missing, it would turn into a rainbow' % d['device_id']


def main():
    argv = [a for a in sys.argv[1:] if a != '--config']
    with open(argv[0]) as f:
        caps = json.load(f)
    caps = {c['device_id']: c for c in caps.get('data', caps)}
    with open(argv[1]) as f:
        what = json.load(f)
    if '--config' in sys.argv:
        for line in config_errors(caps, what):
            print(line)
    else:
        print(request_error(caps, what) or '', end='')


if __name__ == '__main__':
    main()
