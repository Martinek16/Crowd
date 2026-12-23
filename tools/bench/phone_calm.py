#!/usr/bin/env python3
"""Watchdog changes, brightness steps and changes without a beat in show logs (issue-177).

    python tools/bench/phone_calm.py LOG.jsonl [LOG.jsonl ...]

Numbers only. "No beat": sureness (`sr`) and the model's confidence (`bc`) both under 0.6 on
average over the last second, for 2 s and more; ends when one of them is over 0.8 for 1 s.
"""
import json
import sys

for path in sys.argv[1:]:
    rows = []
    for line in open(path, encoding='utf-8'):
        try:
            rows.append(json.loads(line))
        except ValueError:
            pass
    head = next((r for r in rows if r['why'] == 'header'), {})
    ticks = [r for r in rows if r['why'] == 'tick']
    changes, colour = [], None
    for r in rows:
        if r['why'].startswith('swap:'):
            changes.append((r['t'], r['why'][5:]))
    kinds = {}
    for _, w in changes:
        kinds[w] = kinds.get(w, 0) + 1

    def tick_at(t):
        lo, hi = 0, len(ticks) - 1
        while lo < hi:
            m = (lo + hi + 1) // 2
            lo, hi = (m, hi) if ticks[m]['t'] <= t else (lo, m - 1)
        return ticks[lo]

    wd = []
    for i, (t, w) in enumerate(changes):
        if w != 'wd':
            continue
        k = tick_at(t)
        wd.append(f"{t//1000}s gap={(t-changes[i-1][0])/1000 if i else -1:.1f} rms={k.get('rms')} "
                  f"np={k.get('np')} sm={k.get('sm')} sr={k.get('sr')} bc={k.get('bc')} st={k.get('st')}")
    steps = {x: 0 for x in (0.03, 0.05, 0.08, 0.12, 0.2)}
    where = []
    for a, b in zip(ticks, ticks[1:]):
        if a.get('b') is None or b.get('b') is None:
            continue
        d = b['b'] - a['b']
        for x in steps:
            steps[x] += abs(d) > x
        if abs(d) > 0.08:
            where.append(f"{b['t']//1000}s {a['b']:.2f}>{b['b']:.2f} sm={b.get('sm')} rms={b['rms']}")
    # Stretches with sound and no reliable beat.
    lock, bad, ok, s1, c1 = False, 0.0, 0.0, None, None
    spans, start = [], 0
    for k in ticks:
        s, c = k.get('sr'), k.get('bc') or 0.0
        if s is None:
            continue
        s1 = s if s1 is None else s1 + (s - s1) * 0.1
        c1 = c if c1 is None else c1 + (c - c1) * 0.1
        if not lock:
            bad = bad + 0.1 if s1 < 0.6 and c1 < 0.6 else max(0.0, bad - 0.2)
            if bad >= 2:
                lock, ok, start = True, 0.0, k['t']
        else:
            ok = ok + 0.1 if s1 >= 0.8 or c1 >= 0.8 else 0.0
            if ok >= 1:
                lock, bad = False, 0.0
                spans.append((start, k['t']))
    if lock:
        spans.append((start, ticks[-1]['t']))
    sound = sum(1 for k in ticks if k['rms'] >= 0.004) / 600
    ms = sum(b - a for a, b in spans)
    inside = [t for t, _ in changes if any(a <= t < b for a, b in spans)]
    print(json.dumps({
        'log': path.replace('\\', '/').split('/')[-1], 'effect': head.get('effect'),
        'build': head.get('build'), 'minutes': round(ticks[-1]['t'] / 60000, 1),
        'sound_min': round(sound, 1), 'changes': kinds, 'has_sr': any('sr' in k for k in ticks),
        'watchdog': wd, 'brightness_over': {str(k): v for k, v in steps.items()},
        'brightness_where': where[:40], 'no_beat_stretches': len(spans),
        'no_beat_min': round(ms / 60000, 1), 'changes_there': len(inside),
        'changes_per_min_there': round(len(inside) / max(ms / 60000, 0.01), 1),
        'longest_no_beat': [f'{a//1000}-{b//1000}' for a, b in
                            sorted(spans, key=lambda x: x[0] - x[1])[:12]],
    }, ensure_ascii=False))
