"""python eval/cmp.py <arm dir> : arm vs base (base_all for synth, base_realB for real_*)."""
import json, sys, statistics as st
base = json.load(open('eval/base_all/score.json'))['tracks']
base.update(json.load(open('eval/base_realB/score.json'))['tracks'])
arm = json.load(open(sys.argv[1] + '/score.json'))['tracks']
d = {n: arm[n]['score'] - base[n]['score'] for n in arm if n in base}
print(f"base {st.mean(base[n]['score'] for n in d):.2f} -> arm {st.mean(arm[n]['score'] for n in d):.2f}  n={len(d)}")
print("worst:", sorted(((round(v, 1), n) for n, v in d.items()))[:6])
print("best :", sorted(((round(v, 1), n) for n, v in d.items()), reverse=True)[:6])
print("regress > 2:", sum(v < -2 for v in d.values()), " newFAIL:", [n for n in d if arm[n]['status'] == 'FAIL' and base[n]['status'] == 'PASS'])
def agg(T, k): 
    v = [T[n]['metrics'].get(k) for n in d if T[n]['metrics'].get(k) is not None]; return round(st.mean(v), 3) if v else None
for k in ('on_beat_share', 'swap_in_eighth_share', 'tempo_strict', 'pulse_max_hold_s'):
    print(k, agg(base, k), '->', agg(arm, k))
