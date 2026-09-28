"""Step-2 criteria on the spliced test traces (tools/splice_trace.py).

    python tools/step2_eval.py .off .a .ah .aha

Reads tools/results/<signal>.show.w0.25<TAG>.jsonl for every tag.
"""
import json
import os
import statistics as st
import sys

R = os.path.join(os.path.dirname(__file__), 'results')


def load(name, tag):
    p = os.path.join(R, f'{name}.show.w0.25{tag}.jsonl')
    if not os.path.exists(p):
        return None
    rows = [json.loads(l) for l in open(p)]
    t0 = rows[0]['t']
    swaps = [d['t'] - t0 for d in rows if d.get('e') == 'swap']
    bl = [d['t'] - t0 for d in rows if d.get('e') == 'swap' and d.get('p') == 'bl']
    st_rows = [(d['t'] - t0, d.get('bpm') or 0, d.get('clk')) for d in rows
               if d.get('e') == 'st']
    return swaps, bl, st_rows


def truth(name):
    return json.load(open(os.path.join(R, name + '.truth.json')))


def chords(name, tag):
    got = load(name, tag)
    if not got:
        return '-'
    swaps, _, _ = got
    tr = truth(name)
    beat = 60000 / tr['bpm']
    hits = tr['hits_ms']
    late = mid = 0
    end = tr.get('hit_len_ms', 0)
    for s in swaps:
        prev = [h for h in hits if h <= s]
        if not prev or s < hits[0]:
            continue
        # Silence starts when the chord ends; the rule counts from the last
        # heard onset, which is inside the chord.
        since = s - prev[-1] - end
        if since > 2 * beat + 50:
            late += 1
        elif since > beat:
            mid += 1
    covered = sum(1 for h in hits if any(-100 <= s - h <= 250 for s in swaps))
    return (f'swaps >2 beats into the silence: {late:3d}  1-2 beats: {mid:3d}  '
            f'chords with a swap: {covered}/{len(hits)}')


def rate(name, tag, bpm=None, t_from=0, t_to=1e12):
    got = load(name, tag)
    if not got:
        return None
    swaps, _, st_rows = got
    wins = {}
    for t, b, c in st_rows:
        if t_from <= t < t_to and b > 0 and c != 'searching':
            wins.setdefault(int(t // 10000), []).append(b)
    spb = []
    for w, bs in wins.items():
        if len(bs) < 5:
            continue
        tempo = bpm or st.median(bs)
        n = sum(1 for s in swaps if w * 10000 <= s < (w + 1) * 10000)
        spb.append(n / (tempo / 6))
    if not spb:
        return None
    return st.median(spb), sum(x >= 0.85 for x in spb) / len(spb), \
        sum(x >= 0.95 for x in spb) / len(spb), len(spb)


def enter(name, tag):
    got = load(name, tag)
    if not got:
        return '-'
    swaps, _, _ = got
    at = truth(name)['drums_at_ms']
    before = [s for s in swaps if 5000 <= s < at]
    after = [s for s in swaps if s >= at]
    first = (after[0] - at) / 1000 if after else None
    beat = 60000 / 124
    reg = None
    for i in range(len(after) - 3):
        g = [after[i + k + 1] - after[i + k] for k in range(3)]
        if all(abs(x - beat) <= 0.15 * beat or abs(x - 2 * beat) <= 0.15 * beat
               for x in g) and max(g) - min(g) <= 0.15 * beat:
            reg = (after[i + 3] - at) / 1000
            break
    return (f'intro swaps/min {len(before) / ((at - 5000) / 60000):5.1f}  '
            f'first swap after drums {first if first is None else round(first, 2)} s  '
            f'4 regular swaps by {reg if reg is None else round(reg, 2)} s')


def per_min(name, tag):
    got = load(name, tag)
    if not got:
        return '-'
    swaps, _, _ = got
    span = 85
    return f'swaps/min {len([s for s in swaps if s >= 5000]) / span * 60:5.1f}'


def sim(name, tag):
    """The native-simulated trace (tools/native_sim.dart EMIT=1 TAG=.sim)
    when it has been replayed — its native fields come from the spliced audio."""
    return name + '.sim' if load(name + '.sim', tag) else name


tags = sys.argv[1:]
for name in ['s1_chords_room', 's1_chords_silent']:
    for t in tags:
        n = sim(name, t)
        print(f'{n:21s} {t:6s} {chords(n, t)}')
for t in tags:
    n = sim('s2_drums_enter', t)
    print(f"{n:21s} {t:6s} {enter(n, t)}")
for t in tags:
    print(f"{'s3_vocal_only':17s} {t:6s} {per_min('s3_vocal_only', t)}")
for name, bpm in [('s4_steady_kick', 128), ('s5_field_drums', None)]:
    for t in tags:
        r = rate(name, t, bpm)
        print(f'{name:17s} {t:6s} ' + ('-' if not r else
              f'swaps/beat p50 {r[0]:.2f}  windows >=0.85 {r[1]:.0%}  >=0.95 {r[2]:.0%}  (n {r[3]})'))
