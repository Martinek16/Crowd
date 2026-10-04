"""Is the marker alignment right? For each trace of a device batch: residual lag between what the
phone heard (trace rms envelope, aligned by the sync marker the scorer uses) and the source audio's
envelope, by cross-correlation over +-400 ms. ~0 everywhere = the scoring alignment is sound.
    python tools/eval/align_check.py <batch> <replay name>   e.g.  ab_pr abpr_off"""
import json, os, sys, glob, numpy as np, soundfile as sf
sys.path.insert(0, 'tools/eval'); sys.path.insert(0, 'tools/device')
from pathlib import Path
import metrics
from score_device import marker_lag
from matrix import CONDS, RENDER
batch, rep = sys.argv[1], sys.argv[2]
out = []
for tr in sorted(glob.glob(f'eval/phone/traces/{batch}/*.jsonl')):
    name = os.path.basename(tr)[:-6]; track, cell = name.split('__')
    evp = Path(f'eval/phone/{rep}/{name}/events.run1.jsonl')
    if not evp.exists(): continue
    start = marker_lag(metrics.load_events(evp), last=True)
    if start is None: print(name, 'no marker'); continue
    rd = RENDER / CONDS[cell.split('_')[1]][0] / track
    y, sr = sf.read(rd / 'audio.wav', always_2d=False); y = y.mean(1) if y.ndim > 1 else y
    lag = start - len(y) / sr
    F = [json.loads(l) for l in open(tr)]; F = [f for f in F if f.get('type', 'features') == 'features']
    t = np.array([f['t'] / 1000 - lag for f in F]); e = np.array([f['rms'] for f in F], float)
    hop = 0.005; grid = np.arange(0, len(y) / sr, hop)
    ph = np.interp(grid, t, e)                      # phone envelope on a 5 ms grid
    w = int(0.02 * sr); src = np.sqrt(np.convolve(y ** 2, np.ones(w) / w, 'same'))[(grid * sr).astype(int)]
    d = lambda x: np.maximum(np.diff(x, prepend=x[:1]), 0)   # onset-ish: rising edges
    a, b = d(ph), d(src); a = (a - a.mean()) / (a.std() + 1e-12); b = (b - b.mean()) / (b.std() + 1e-12)
    L = int(0.4 / hop); cc = [np.dot(a[max(0, k):len(a) + min(0, k)], b[max(0, -k):len(b) - max(0, k)]) for k in range(-L, L + 1)]
    cc = np.array(cc); k0 = int(np.argmax(cc)); best = (k0 - L) * hop * 1000
    far = [i for i in range(len(cc)) if abs(i - k0) * hop > 0.04]; k1 = max(far, key=lambda i: cc[i])
    k20 = L + int(-0.025 / hop)   # the typical residual
    wins = []
    for w0 in np.arange(0, len(grid) * hop - 15, 15):
        i0, i1 = int(w0 / hop), int((w0 + 15) / hop)
        aa, bb = a[i0:i1], b[i0:i1]
        cw = [np.dot(aa[max(0, k):len(aa) + min(0, k)], bb[max(0, -k):len(bb) - max(0, k)]) for k in range(-L, L + 1)]
        wins.append(f"{(int(np.argmax(cw)) - L) * hop * 1000:+.0f}")
    out.append(best); print('   windows 15 s:', ' '.join(wins)); print(f'{name[:48]:48} residual {best:+6.0f} ms  peak {cc[k0]/len(a):.2f}  2nd {cc[k1]/len(a):.2f} at {(k1-L)*hop*1000:+5.0f}  cc@-25ms {cc[k20]/len(a):.2f}')
print(f'median {np.median(out):+.0f} ms, spread p10..p90 {np.percentile(out,10):+.0f}..{np.percentile(out,90):+.0f}')
