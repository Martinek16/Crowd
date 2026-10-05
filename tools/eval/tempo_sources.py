"""Which tempo detector is right, per track: selection or detection? (issue-19)

phone_eval.py --tempo-log writes `tempo.json` next to `score.json`, built by
`per_track` from the `tmp` rows run_eval.dart logs once a second (published
tempo + every candidate). Only rows inside reference `pulse` segments count;
truth is the local reference IBI, the same as metrics.py `tempo_strict`.

    python tools/eval/tempo_sources.py eval/phone/<arm> [--filter songwriter,waltz]
    python tools/eval/tempo_sources.py eval/phone/<armA> eval/phone/<armB>   # pub strict A vs B

Per detector: share within ±4 % (`ok`), and the published value's ratio class
(1, 2, 1/2, 3/2, 2/3, 3, 1/3, 4/3, 3/4, other). `any` = share of seconds where
at least one detector (bex, ioi, bank, nat, per) is within ±4 % — if `any` is
high and `pub` low it is a selection problem, if `any` is low a detection one.
"""
import json
import sys
from collections import Counter
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
from metrics import local_ibi, seg_at  # noqa: E402

TOL = 0.04
DETS = ("pub", "bex", "ioi", "bank", "nat", "per", "pll")
RATIOS = (("1", 1.0), ("2", 2.0), ("1/2", 0.5), ("3/2", 1.5), ("2/3", 2 / 3), ("3", 3.0),
          ("1/3", 1 / 3), ("4/3", 4 / 3), ("3/4", 0.75))


def ratio_class(v, ref):
    if not v or v <= 0:
        return "none"
    for name, f in RATIOS:
        if abs(v / (ref * f) - 1) <= TOL:
            return name
    return "other"


def per_track(events, ref):
    """events already shifted onto the reference time line."""
    beats = np.array(ref["beats"], float)
    segs = ref["segments"]
    n = 0
    ok = Counter()
    cls = {d: Counter() for d in DETS}
    anyok = anyoct = 0
    src = Counter()
    why = Counter()
    trace = []  # t, ref, pub, bex, ioi, bank, nat, per, perc, bexst, bph, tc, perl (raw lag ms)
    who = Counter()  # sel_one rows: which detector was the right one
    refs = []
    for e in events:
        if e.get("why") != "tmp":
            continue
        ts = e["t"] / 1000.0
        s = seg_at(segs, ts)
        if not s or s["label"] != "pulse":
            continue
        ibi = local_ibi(beats, ts)
        if not ibi:
            continue
        rb = 60.0 / ibi
        refs.append(rb)
        trace.append([round(ts, 1), round(rb, 1)] + [e.get(d) for d in ("pub", "bex", "ioi", "bank", "nat", "per")]
                     + [e.get("perc"), int(bool(e.get("bexst"))), int(bool(e.get("bph"))), e.get("tc"), e.get("perl")])
        n += 1
        for d in DETS:
            c = ratio_class(e.get(d), rb)
            cls[d][c] += 1
            ok[d] += c == "1"
        cands = [ratio_class(e.get(d), rb) for d in ("bex", "ioi", "bank", "nat", "per")]
        anyok += "1" in cands
        # Why the published value is wrong (or not): a consensus-eligible pair
        # (tempo_consensus.dart voters) right at the truth = selection problem.
        pc = ratio_class(e.get("pub"), rb)
        voters = [ratio_class(e.get("bank"), rb), ratio_class(e.get("ioi"), rb)]
        if e.get("bexst"):
            voters.append(ratio_class(e.get("bex"), rb))
        if (e.get("perc") or 0) >= 0.5:
            voters.append(ratio_class(e.get("per"), rb))
        if pc == "1":
            why["ok"] += 1
        elif voters.count("1") >= 2:
            why["sel_pair_alias" if pc in ("2", "1/2", "3/2", "2/3", "4/3", "3/4") else "sel_pair"] += 1
        elif "1" in cands:
            why["sel_one"] += 1
            for d, c in zip(("bex", "ioi", "bank", "nat", "per"), cands):
                who[d] += c == "1"
        elif any(c in ("2", "1/2") for c in cands):
            why["octave_only"] += 1
        else:
            why["none"] += 1
        anyoct += any(c in ("1", "2", "1/2") for c in cands)
        src["bex" if e.get("srcBex") else ("nat" if e.get("srcN") else "ioi")] += 1
        src["bph"] += bool(e.get("bph"))
    if not n:
        return None
    return {
        "n": n,
        "ref_bpm": round(float(np.median(refs)), 1),
        "ok": {d: round(ok[d] / n, 3) for d in DETS},
        "any": round(anyok / n, 3),
        "any_oct": round(anyoct / n, 3),
        "cls": {d: dict(cls[d].most_common(4)) for d in DETS},
        "src": {k: round(v / n, 3) for k, v in src.items()},
        "why": dict(why),
        "sel_one_who": dict(who),
        "rows": trace,
    }


def _load(arm):
    return json.loads((Path(arm) / "tempo.json").read_text(encoding="utf-8"))


def main():
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    flt = []
    if "--filter" in sys.argv:
        flt = sys.argv[sys.argv.index("--filter") + 1].split(",")
        args = [a for a in args if a != sys.argv[sys.argv.index("--filter") + 1]]
    arms = [_load(a) for a in args]
    names = sorted(arms[0])
    if flt:
        names = [k for k in names if any(f in k for f in flt)]
    if len(arms) == 1:
        print(f"{'track':44s} {'ref':>6s} " + " ".join(f"{d:>5s}" for d in DETS) + "   any  aoct  pub-class")
        for k in names:
            r = arms[0][k]
            if not r:
                continue
            print(f"{k[:44]:44s} {r['ref_bpm']:6.1f} " + " ".join(f"{100 * r['ok'][d]:5.0f}" for d in DETS)
                  + f"  {100 * r['any']:4.0f}  {100 * r['any_oct']:4.0f}  "
                  + ",".join(f"{c}:{v}" for c, v in r["cls"]["pub"].items()))
        rows = [arms[0][k] for k in names if arms[0][k]]
        print(f"{'MEAN':44s} {'':6s} " + " ".join(f"{100 * np.mean([r['ok'][d] for r in rows]):5.0f}" for d in DETS)
              + f"  {100 * np.mean([r['any'] for r in rows]):4.0f}  {100 * np.mean([r['any_oct'] for r in rows]):4.0f}"
              + f"   pub>=0.8: {sum(r['ok']['pub'] >= 0.8 for r in rows)}/{len(rows)}")
    else:
        print(f"{'track':44s} {'ref':>6s} " + " ".join(f"{Path(a).name[:9]:>9s}" for a in args))
        for k in names:
            rs = [a.get(k) for a in arms]
            if not rs[0]:
                continue
            print(f"{k[:44]:44s} {rs[0]['ref_bpm']:6.1f} "
                  + " ".join(f"{100 * r['ok']['pub']:9.0f}" if r else f"{'-':>9s}" for r in rs))
        for i, a in enumerate(arms):
            rows = [a[k] for k in names if a.get(k)]
            print(f"  {Path(args[i]).name}: pub strict mean {100 * np.mean([r['ok']['pub'] for r in rows]):.1f}"
                  f"  >=0.8 {sum(r['ok']['pub'] >= 0.8 for r in rows)}/{len(rows)}")


if __name__ == "__main__":
    main()
