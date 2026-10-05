"""Can anything already measured tell a slow song (< 90 BPM) from a fast one read at half? (issue-25)

Reads `tempo.json` rows from `phone_eval.py --tempo-log` (column 13 = `perl`, the periodicity's raw
best lag before the 90-180 fold). Two questions, per arm:

1. fold: share of seconds the periodicity is within ±4 % of the truth with today's fold [90, 180),
   a [60, 120) fold, and no fold (raw lag) — all seconds and the truth < 90 subset.
2. witness: a counterfactual slow-octave trigger at 1 Hz. It fires on a second when S = 60000 / raw lag
   is < 90 BPM, at least K of the last W seconds have the raw lag within ±4 % of S at clarity >= C,
   and the witness agrees (bex: BEX's last stable value within M s is within ±4 % of S; bank: the
   bank within ±4 % of S on K of the last W seconds). right = S is the truth, WRONG = it is not.

    python tools/eval/slow_octave.py eval/phone/<arm> [eval/phone/<arm>_c1 ...]
"""
import json
import sys
from pathlib import Path

W, K, C, M, HI = 8, 5, 0.3, 4, 90.0


def near(a, b):
    return bool(a) and bool(b) and abs(a / b - 1) <= 0.04


def fold(bpm, lo):
    while bpm < lo:
        bpm *= 2
    while bpm >= 2 * lo:
        bpm /= 2
    return bpm


def main():
    tot = {"bex": [0, 0], "bank": [0, 0]}
    for arm in sys.argv[1:]:
        d = json.loads((Path(arm) / "tempo.json").read_text(encoding="utf-8"))
        rows_all = [x for r in d.values() if r for x in r["rows"] if len(x) > 12 and x[12] and (x[8] or 0) >= C]
        out = []
        for lo in (90, 60, None):
            v = [(near(fold(60000 / x[12], lo) if lo else 60000 / x[12], x[1]), x[1] < HI) for x in rows_all]
            a = sum(o for o, _ in v) / max(len(v), 1)
            s = [o for o, slow in v if slow]
            out.append(f"fold{lo or 'raw'} {100 * a:5.1f}% slow {100 * sum(s) / max(len(s), 1):5.1f}%")
        print(f"{Path(arm).name}: clarity>={C} n={len(rows_all)}  " + "  ".join(out))
        for k, r in sorted(d.items()):
            if not r:
                continue
            rows = r["rows"]
            hits = {"bex": [0, 0], "bank": [0, 0]}
            last_bex = (0, -99)
            for i, x in enumerate(rows):
                if x[9] and x[3]:
                    last_bex = (x[3], i)
                if len(x) < 13 or not x[12]:
                    continue
                s = 60000 / x[12]
                if s >= HI:
                    continue
                win = rows[max(0, i - W + 1):i + 1]
                if sum(1 for y in win if y[12] and (y[8] or 0) >= C and near(60000 / y[12], s)) < K:
                    continue
                ok = near(s, x[1])
                if i - last_bex[1] <= M and near(last_bex[0], s):
                    hits["bex"][0 if ok else 1] += 1
                if sum(1 for y in win if near(y[5], s)) >= K:
                    hits["bank"][0 if ok else 1] += 1
            for w in hits:
                tot[w][0] += hits[w][0]
                tot[w][1] += hits[w][1]
            if any(sum(h) for h in hits.values()):
                print(f"  {k[:46]:46s} ref {r['ref_bpm']:6.1f}  bex right {hits['bex'][0]:3d} WRONG {hits['bex'][1]:3d}"
                      f"  bank right {hits['bank'][0]:3d} WRONG {hits['bank'][1]:3d}  /{len(rows)}")
    for w, (g, b) in tot.items():
        print(f"TOTAL witness={w}: right {g}  WRONG {b}")


if __name__ == "__main__":
    main()
