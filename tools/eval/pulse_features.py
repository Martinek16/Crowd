"""Which signal the PHONE captures separates `pulse` from `no_pulse` sections? (owner 2026-10-04:
"calm when there is no beat"). Level cannot: the phone hears real music flat (breakdown -1 dB).
6 s windows inside reference sections (2 s settle), every feature from the phone's own trace,
AUC per feature (0.5 = chance, 1.0 = perfect; < 0.5 = inverted).

    python tools/eval/pulse_features.py beh_live:collect_real_l:end m_base:base:end i17fdp_off:devreal_P:start
    (replay name : trace folder under eval/phone/traces : marker position)
"""
import json, sys
from pathlib import Path
import numpy as np, soundfile as sf
sys.path.insert(0, 'tools/eval'); sys.path.insert(0, 'tools/device')
import metrics
from score_device import marker_lag

FPS = 50.0   # trace frames are 20 ms
import os
WIN = float(os.environ.get("WIN", "6"))


def ac_peak(x, lo_s=0.25, hi_s=1.5):
    """Normalised autocorrelation peak over beat-period lags (the "pulse clarity")."""
    x = np.asarray(x, float); x = x - x.mean()
    d = np.dot(x, x)
    if d <= 0 or len(x) < int(hi_s * FPS) * 2: return np.nan
    lags = range(int(lo_s * FPS), int(hi_s * FPS))
    return max(np.dot(x[:-k], x[k:]) / d for k in lags)


def rise(x):
    x = np.asarray(x, float); return np.maximum(np.diff(x, prepend=x[:1]), 0)


def comb(x, lo_s=0.3, hi_s=1.2):
    """Best comb (period P, 4 teeth) energy / mean: a regular pulse stacks up."""
    x = np.asarray(x, float); x = x - x.mean(); best = 0
    for P in np.arange(int(lo_s * FPS), int(hi_s * FPS)):
        n = len(x) - 3 * P
        if n <= 0: break
        s = x[:n] + x[P:n + P] + x[2 * P:n + 2 * P] + x[3 * P:n + 3 * P]
        best = max(best, np.std(s) / (2 * np.std(x) + 1e-12))
    return best


def features(F):
    b = np.array([f['bands'] for f in F], float)
    osf = np.array([f.get('nativeOsf') or 0 for f in F], float)
    ib = np.array([1.0 if f.get('nativeIsBeat') else 0.0 for f in F])
    fx = {
        'osf_ac': ac_peak(osf), 'osf_comb': comb(osf),
        'onset_ac': ac_peak([f['onset'] for f in F]),
        'flux_ac': ac_peak([f['spectralFlux'] for f in F]),
        'bass_ac': ac_peak(rise([f.get('bassRaw') or 0 for f in F])),
        'tempo_conf': np.mean([f.get('nativeTempoConf') or 0 for f in F]),
        'bank_conf': np.mean([f.get('bankConf') or 0 for f in F]),
        'salience': np.mean([f.get('nativeSalience') or 0 for f in F]),
        'isbeat_ac': ac_peak(ib),
        'centroid_sd': np.std([f['spectralCentroid'] for f in F]),
    }
    for k in range(6):
        fx[f'b{k}rise_ac'] = ac_peak(rise(b[:, k]))
    fx['b14rise_ac'] = ac_peak(rise(b[:, 1:5].sum(1)))
    t = np.nonzero(ib)[0] / FPS
    g = np.diff(t)
    fx['isbeat_cv'] = -(np.std(g) / np.mean(g)) if len(g) > 3 else np.nan   # negated: high = regular
    return fx


def auc(pos, neg):
    pos = [p for p in pos if np.isfinite(p)]; neg = [n for n in neg if np.isfinite(n)]
    if not pos or not neg: return np.nan
    r = np.concatenate([pos, neg]).argsort().argsort() + 1.0
    return (r[:len(pos)].sum() - len(pos) * (len(pos) + 1) / 2) / (len(pos) * len(neg))


def windows(rep, folder, at):
    out = []
    for tr in sorted(Path(f'eval/phone/traces/{folder}').glob('*.jsonl')):
        name = tr.stem; track = name.split('__')[0]
        evp = Path(f'eval/phone/{rep}/{name}/events.run1.jsonl')
        if not evp.exists(): continue
        start = marker_lag(metrics.load_events(evp), last=(at == 'end'))
        if start is None: continue
        # the matrix plays a 60 s window rendered into eval/device_corpus; full tracks play corpus/
        rd = next((p for p in [Path('eval/device_corpus/dry') / track] if p.exists() and folder not in
                   ('collect_real_l', 'devreal_P')), Path('corpus') / track)
        if folder == 'base':
            cond = name.split('__')[1].split('_')[1]
            from matrix import CONDS, RENDER
            rd = RENDER / CONDS[cond][0] / track
        ref = json.loads((rd / 'reference.json').read_text())
        lag = start - sf.info(rd / 'audio.wav').duration if at == 'end' else start
        F = [json.loads(l) for l in open(tr)]
        F = [f for f in F if f.get('type', 'features') == 'features']
        t = np.array([f['t'] / 1000 - lag for f in F])
        for s in ref['segments']:
            a = s['start'] + 2
            while a + WIN <= s["end"]:
                m = (t >= a) & (t < a + WIN)
                if m.sum() > WIN * 40:
                    out.append((s['label'], track, features([F[i] for i in np.nonzero(m)[0]])))
                a += WIN
    return out


if __name__ == '__main__':
    allw = []
    for spec in sys.argv[1:]:
        rep, folder, at = spec.split(':')
        w = windows(rep, folder, at); allw += w
        print(f'{folder}: {sum(x[0]=="pulse" for x in w)} pulse / {sum(x[0]=="no_pulse" for x in w)} no_pulse windows')
    keys = list(allw[0][2])
    print(f"{'feature':14} {'AUC all':>8} " + ' '.join(f'{s.split(":")[1][:10]:>10}' for s in sys.argv[1:]) + '   p50 pulse / no_pulse')
    per = {s: windows(*s.split(':')) for s in sys.argv[1:]} if len(sys.argv) > 2 else {sys.argv[1]: allw}
    for k in sorted(keys, key=lambda k: -abs(auc([x[2][k] for x in allw if x[0] == 'pulse'], [x[2][k] for x in allw if x[0] == 'no_pulse']) - 0.5)):
        P = [x[2][k] for x in allw if x[0] == 'pulse']; N = [x[2][k] for x in allw if x[0] == 'no_pulse']
        cols = ' '.join(f"{auc([x[2][k] for x in w if x[0]=='pulse'], [x[2][k] for x in w if x[0]=='no_pulse']):10.2f}" for w in per.values())
        print(f'{k:14} {auc(P, N):8.2f} {cols}   {np.nanmedian(P):.3f} / {np.nanmedian(N):.3f}')
