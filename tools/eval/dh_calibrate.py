"""Calibrate the DensityHeard rate rule (`bl_dh_rate`, work/issue-18.md) on PHONE traces: the `dh`
rows (c8/c3/c2 every 0.5 s) of phone_eval replays, labelled by the reference sections.
    python tools/eval/dh_calibrate.py dhc_col:end dhc_base:end dhc_dp:start
Prints per-label clarity percentiles, AUC, and a sweep of the rule: share of pulse / no_pulse
time spent at TEMPO, BAR, TWO_BARS, and level changes per minute."""
import json, sys, itertools
from pathlib import Path
import numpy as np, soundfile as sf
sys.path.insert(0, 'tools/eval'); sys.path.insert(0, 'tools/device')
import metrics
from score_device import marker_lag
from matrix import CONDS, RENDER


def series(rep, at):
    out = []
    for evp in sorted(Path(f'eval/phone/{rep}').glob('*/events.run1.jsonl')):
        name = evp.parent.name; track = name.split('__')[0]
        if '__' in name and rep.endswith('base'):
            rd = RENDER / CONDS[name.split('__')[1].split('_')[1]][0] / track
        else:
            rd = Path('corpus') / track
        ref = json.loads((rd / 'reference.json').read_text())
        ev = metrics.load_events(evp)
        st = marker_lag(ev, last=(at == 'end'))
        if st is None: continue
        lag = st - sf.info(rd / 'audio.wav').duration if at == 'end' else st
        rows = [json.loads(l) for l in open(evp) if '"why":"dh"' in l]
        lab = lambda t: next((s['label'] for s in ref['segments'] if s['start'] + 2 <= t < s['end']), None)
        out.append([(r['t'] / 1000 - lag, r['c8'], r['c3'], r['c2'], lab(r['t'] / 1000 - lag)) for r in rows])
    return out


def simulate(ser, ev8, ev3, ev2, lo, lo2, hold_s, release_s=6.0, up_s=0.0):
    """TEMPO while evidence within release; else BAR; TWO_BARS once c8 < lo2; a down-step only
    hold_s after the last level change. Returns per-label level time and changes."""
    tot = {}; changes = 0; dur = 0.0
    for s in ser:
        level, last_ev, last_change, up_since = 0, -1e9, -1e9, None
        for t, c8, c3, c2, lab in s:
            if c8 >= ev8 or c3 >= ev3 or c2 >= ev2: last_ev = t
            want = 0 if t - last_ev < release_s else (2 if c8 < lo2 else (1 if c8 < lo else 0))
            up_since = (up_since if up_since is not None else t) if want < level else None
            if (want < level and t - up_since >= up_s) or (want > level and t - last_change >= hold_s):
                if want != level: changes += 1; last_change = t
                level = want
            if lab:
                tot.setdefault(lab, np.zeros(3))[level] += 0.5; dur += 0.5
    return tot, changes / (dur / 60)


def sweep2(ser):
    print('ev8 ev3 ev2 lo lo2 hold up rel | pulse T/B/2B | no_pulse T/B/2B | changes/min')
    for ev8, ev3, ev2, lo, lo2 in ((0.26, 0.40, 0.50, 0.20, 0.12), (0.32, 0.50, 0.65, 0.28, 0.18), (0.30, 0.45, 0.60, 0.24, 0.15)):
        for hold, up, rel in ((16, 0, 6), (24, 0, 6), (32, 0, 6), (16, 4, 6), (24, 4, 8), (32, 8, 8)):
            tot, ch = simulate(ser, ev8, ev3, ev2, lo, lo2, hold, rel, up)
            p = tot['pulse'] / tot['pulse'].sum(); n = tot['no_pulse'] / tot['no_pulse'].sum()
            print(f'{ev8:.2f} {ev3:.2f} {ev2:.2f} {lo:.2f} {lo2:.2f} {hold:3d} {up:2d} {rel:2d} | {p[0]:.2f}/{p[1]:.2f}/{p[2]:.2f} | {n[0]:.2f}/{n[1]:.2f}/{n[2]:.2f} | {ch:.2f}')


if __name__ == '__main__' and len(sys.argv) > 1 and sys.argv[1] == '--sweep2':
    ser = []
    for spec in sys.argv[2:]:
        rep, at = spec.split(':'); ser += series(rep, at)
    sweep2(ser); sys.exit()

if __name__ == '__main__':
    ser = []
    for spec in sys.argv[1:]:
        rep, at = spec.split(':'); ser += series(rep, at)
    allr = [r for s in ser for r in s if r[4]]
    for k, i in (('c8', 1), ('c3', 2), ('c2', 3)):
        P = np.array([r[i] for r in allr if r[4] == 'pulse']); N = np.array([r[i] for r in allr if r[4] == 'no_pulse'])
        r = np.concatenate([P, N]).argsort().argsort() + 1.0
        auc = (r[:len(P)].sum() - len(P) * (len(P) + 1) / 2) / (len(P) * len(N))
        print(f'{k}: AUC {auc:.2f}  pulse p10/p25/p50 {np.percentile(P,10):.2f}/{np.percentile(P,25):.2f}/{np.percentile(P,50):.2f}'
              f'  no_pulse p50/p75/p90 {np.percentile(N,50):.2f}/{np.percentile(N,75):.2f}/{np.percentile(N,90):.2f}  (n {len(P)}/{len(N)})')
    print('ev8 ev3 ev2  lo  lo2 hold | pulse T/B/2B        | no_pulse T/B/2B     | changes/min')
    res = []
    for ev8, ev3, ev2, lo, lo2, hold in itertools.product((0.26, 0.32, 0.38), (0.40, 0.50, 0.60), (0.50, 0.65),
                                                          (0.22, 0.28, 0.34), (0.12, 0.18), (16,)):
        if lo2 >= lo: continue
        tot, ch = simulate(ser, ev8, ev3, ev2, lo, lo2, hold)
        p = tot['pulse'] / tot['pulse'].sum(); n = tot['no_pulse'] / tot['no_pulse'].sum()
        res.append((p[0] - n[0], ev8, ev3, ev2, lo, lo2, hold, p, n, ch))
    for x in sorted(res, reverse=True)[:12]:
        _, ev8, ev3, ev2, lo, lo2, hold, p, n, ch = x
        print(f'{ev8:.2f} {ev3:.2f} {ev2:.2f} {lo:.2f} {lo2:.2f} {hold:3d}  | {p[0]:.2f}/{p[1]:.2f}/{p[2]:.2f}      | {n[0]:.2f}/{n[1]:.2f}/{n[2]:.2f}     | {ch:.2f}')
    tot, ch = simulate(ser, 0.26, 0.40, 0.50, 0.20, 0.12, 16)
    p = tot['pulse'] / tot['pulse'].sum(); n = tot['no_pulse'] / tot['no_pulse'].sum()
    print(f'v2-like thresholds 0.26/0.40/0.50 lo .20: pulse {p.round(2)} no_pulse {n.round(2)} changes/min {ch:.2f}')
