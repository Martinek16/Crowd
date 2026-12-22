#!/usr/bin/env python3
"""Score tools/bench/bench.dart output: one table per effect (issue-147).

usage: score.py RESULT_DIR REF_DIR [--split dev|hold|all] [--group synth|real] [--lead MS] [--json OUT]
Metrics (music = reference 'pulse' segments, first 10 s excluded):
  hit70   share of effect events within +-70 ms of a reference beat (event time + lead)
  odd     share of gaps between events that are not 2 beats (own bpm at the event)
  even10  share of 10 s windows with swap-interval CV <= 0.2 (the webapp's 'even rhythm')
  ev/min  events per music minute
  drops   analyzer drop edges per 10 s of music
  np/min  events per minute inside reference 'no_pulse' segments (silence/speech/quiet churn)
"""
import json, sys, os, glob, bisect, statistics as st

# Kept aside for the final check, fixed 2026-12-22 before any tuning against
# the bench: five real recordings + every 4th synthetic track by name sum.
REAL_HOLD = {'real_fotf_straight_to_the_light', 'real_guitar_strum_heart_on_redial',
             'real_orch_mountain_king_accel', 'real_edm_running_breakdown',
             'real_speech_new_may_day'}

def is_hold(name):
    if name.startswith('real'):
        return name in REAL_HOLD
    return (sum(map(ord, name)) % 4) == 0

def load_ref(ref_dir, name):
    p = os.path.join(ref_dir, name + '.json')
    o = os.path.join(ref_dir, '..', 'ovr', name + '.json')
    d = json.load(open(p))
    return d

def near(sorted_ms, t):
    i = bisect.bisect_left(sorted_ms, t)
    best = 1e9
    for j in (i - 1, i):
        if 0 <= j < len(sorted_ms):
            best = min(best, abs(sorted_ms[j] - t))
    return best

def score_one(res, ref, lead):
    beats = [b * 1000 for b in ref['beats']]
    segs = ref.get('segments', [])
    pulse = [(s['start'] * 1000, s['end'] * 1000) for s in segs if s['label'] == 'pulse']
    npulse = [(s['start'] * 1000, s['end'] * 1000) for s in segs if s['label'] == 'no_pulse']
    def inside(t, spans, skip=0):
        return any(a + skip <= t < b for a, b in spans)
    out = {}
    music_ms = sum(max(0, b - a - 10000) for a, b in pulse)
    np_ms = sum(b - a for a, b in npulse)
    ev = [(t, bpm) for t, bpm in res['events'] if inside(t, pulse, 10000)]
    out['music_s'] = music_ms / 1000
    out['events'] = len(ev)
    hits = [near(beats, t + lead) <= 70 for t, _ in ev]
    out['hit'] = (sum(hits), len(hits))
    # gaps inside the music
    gaps = []
    allev = [(t, bpm) for t, bpm in res['events'] if inside(t, pulse, 10000)]
    for (t0, b0), (t1, b1) in zip(allev, allev[1:]):
        if b1 > 0 and not any(a <= t0 and t1 <= b for a, b in [(x, y) for x, y in pulse]):
            continue
        if b1 <= 0: continue
        gaps.append(((t1 - t0) / (60000.0 / b1), t1 - t0, t1))
    odd = [round(g[0]) != 2 for g in gaps]
    out['odd'] = (sum(odd), len(odd))
    # 10 s windows CV
    wins = {}
    for g, ms, t1 in gaps:
        wins.setdefault(int(t1 // 10000), []).append(ms)
    ok = tot = 0
    for w, gs in wins.items():
        if len(gs) < 3: continue
        m = sum(gs) / len(gs)
        sd = (sum((x - m) ** 2 for x in gs) / len(gs)) ** 0.5
        tot += 1; ok += (sd / m <= 0.2)
    out['even10'] = (ok, tot)
    dr = [t for t in res['drops'] if inside(t, pulse, 10000)]
    out['drops'] = (len(dr), music_ms / 10000.0)
    npe = [t for t, _ in res['events'] if inside(t, npulse, 0)]
    out['np'] = (len(npe), np_ms / 60000.0)
    return out

def agg(rows, key, fmt='share'):
    a = sum(r[key][0] for r in rows); b = sum(r[key][1] for r in rows)
    return (a / b if b else float('nan')), b

def main():
    args = sys.argv[1:]
    resd, refd = args[0], args[1]
    split = 'all'; lead = 70.0; jout = None
    if '--split' in args: split = args[args.index('--split') + 1]
    if '--lead' in args: lead = float(args[args.index('--lead') + 1])
    if '--json' in args: jout = args[args.index('--json') + 1]
    names = sorted(os.path.basename(p)[:-5] for p in glob.glob(resd + '/*.json'))
    if split == 'dev': names = [n for n in names if not is_hold(n)]
    if split == 'hold': names = [n for n in names if is_hold(n)]
    if '--group' in args:  # synth = generator/hand truth, real = beat_this + hand segments
        g = args[args.index('--group') + 1]
        names = [n for n in names if n.startswith(g)]
    table = {}
    per = {}
    for fx in ('basic', 'flash', 'pulse'):
        rows = []
        for n in names:
            res = json.load(open(f'{resd}/{n}.json'))[fx]
            ref = load_ref(refd, n)
            r = score_one(res, ref, lead); r['name'] = n
            rows.append(r)
        per[fx] = rows
        hit, hn = agg(rows, 'hit'); odd, on = agg(rows, 'odd'); ev10, en = agg(rows, 'even10')
        d, dn = agg(rows, 'drops'); dm = sum(r['drops'][1] for r in rows)
        npv = sum(r['np'][0] for r in rows) / max(1e-9, sum(r['np'][1] for r in rows))
        mm = sum(r['music_s'] for r in rows) / 60
        evpm = sum(r['events'] for r in rows) / max(1e-9, mm)
        table[fx] = dict(hit70=hit, odd=odd, even10=ev10, ev_min=evpm,
                         drops_10s=sum(r['drops'][0] for r in rows) / max(1e-9, dm), np_min=npv)
    print(f'tracks={len(names)} split={split} lead={lead}')
    print(f"{'effect':8}{'hit70':>8}{'odd':>8}{'even10':>8}{'ev/min':>8}{'drops/10s':>10}{'np/min':>8}")
    for fx, r in table.items():
        print(f"{fx:8}{r['hit70']:8.3f}{r['odd']:8.3f}{r['even10']:8.3f}{r['ev_min']:8.1f}{r['drops_10s']:10.2f}{r['np_min']:8.1f}")
    if jout:
        json.dump(dict(table=table, per=per), open(jout, 'w'), indent=1, default=str)

if __name__ == '__main__':
    main()
