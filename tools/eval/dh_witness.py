"""A second witness for the `bl_dh_rate` level (work/issue-18.md): does the periodicity of the
top band's rises (b5, hats) or the OSF comb cut the false "beat" calls on no_pulse sections?
Adds, at every `dh` row of a replay, features over the trailing 8 s of the PHONE trace, then
simulates the level rule with "evidence AND witness".
    python tools/eval/dh_witness.py dhc_col:collect_real_l:end dhc_base:base:end dhc_dp:devreal_P:start"""
import json, sys
from pathlib import Path
import numpy as np, soundfile as sf
sys.path.insert(0, 'tools/eval'); sys.path.insert(0, 'tools/device')
import metrics
from score_device import marker_lag
from matrix import CONDS, RENDER
from pulse_features import ac_peak, rise, comb


def rows(rep, folder, at):
    out = []
    for evp in sorted(Path(f'eval/phone/{rep}').glob('*/events.run1.jsonl')):
        name = evp.parent.name; track = name.split('__')[0]
        rd = RENDER / CONDS[name.split('__')[1].split('_')[1]][0] / track if folder == 'base' else Path('corpus') / track
        ref = json.loads((rd / 'reference.json').read_text())
        ev = metrics.load_events(evp)
        st = marker_lag(ev, last=(at == 'end'))
        if st is None: continue
        lag = st - sf.info(rd / 'audio.wav').duration if at == 'end' else st
        F = [json.loads(l) for l in open(f'eval/phone/traces/{folder}/{name}.jsonl')]
        F = [f for f in F if f.get('type', 'features') == 'features']
        tt = np.array([f['t'] for f in F], float)
        b5 = np.array([f['bands'][5] for f in F], float)
        osf = np.array([f.get('nativeOsf') or 0 for f in F], float)
        lab = lambda t: next((s['label'] for s in ref['segments'] if s['start'] + 2 <= t < s['end']), None)
        ser = []
        for l in open(evp):
            if '"why":"dh"' not in l: continue
            r = json.loads(l)
            i1 = np.searchsorted(tt, r['t']); i0 = np.searchsorted(tt, r['t'] - 8000)
            w5 = ac_peak(rise(b5[i0:i1])) if i1 - i0 > 200 else np.nan
            wc = comb(osf[i0:i1]) if i1 - i0 > 200 else np.nan
            ser.append((r['t'] / 1000 - lag, r['c8'], r['c3'], r['c2'], w5, wc, lab(r['t'] / 1000 - lag)))
        out.append(ser)
    return out


def simulate(ser, wk, wth, ev8=0.30, ev3=0.45, ev2=0.60, lo=0.24, lo2=0.15, hold=24, rel=8, up=4):
    tot = {}; ch = 0; dur = 0
    for s in ser:
        level, last_ev, last_change, up_since = None, -1e9, -1e9, None
        for t, c8, c3, c2, w5, wc, lab in s:
            w = {'none': 1.0, 'b5': w5, 'comb': wc}[wk]
            ok = not (np.isfinite(w) and w < wth)
            if ok and (c8 >= ev8 or c3 >= ev3 or c2 >= ev2): last_ev = t
            want = 0 if (t - last_ev < rel or (ok and c8 >= lo)) else (2 if c8 < lo2 else 1)
            if level is None: level = want
            up_since = (up_since if up_since is not None else t) if want < level else None
            if (want < level and t - up_since >= up) or (want > level and t - last_change >= hold):
                ch += 1; last_change = t; level = want
            if lab: tot.setdefault(lab, np.zeros(3))[level] += 0.5; dur += 0.5
    return tot, ch / (dur / 60)


if __name__ == '__main__':
    sets = {spec: rows(*spec.split(':')) for spec in sys.argv[1:]}
    allr = [r for v in sets.values() for s in v for r in s if r[6]]
    for k, i in (('b5ac', 4), ('comb', 5)):
        P = [r[i] for r in allr if r[6] == 'pulse' and np.isfinite(r[i])]; N = [r[i] for r in allr if r[6] == 'no_pulse' and np.isfinite(r[i])]
        print(f'{k}: pulse p10/p25/p50 {np.percentile(P,10):.2f}/{np.percentile(P,25):.2f}/{np.percentile(P,50):.2f}  no_pulse p50/p75 {np.percentile(N,50):.2f}/{np.percentile(N,75):.2f}')
    print('witness th   | ' + ' | '.join(f'{k.split(":")[1][:12]:>12} pulse T  no_p T  ch' for k in sets))
    for wk, ths in (('none', (0,)), ('b5', (0.15, 0.18, 0.21, 0.24)), ('comb', (1.15, 1.20, 1.25, 1.30))):
        for th in ths:
            cells = []
            for v in sets.values():
                tot, ch = simulate(v, wk, th)
                p = tot['pulse'] / tot['pulse'].sum(); n = tot['no_pulse'] / tot['no_pulse'].sum()
                cells.append(f'{p[0]:20.2f} {n[0]:6.2f} {ch:4.1f}')
            print(f'{wk:5} {th:5.2f} | ' + ' | '.join(cells))
