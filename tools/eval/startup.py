"""What holds the first stable swap (goal T5, issue-20)? Read-only diagnosis of a
phone_eval.py arm: per reference pulse segment (>= latency_min_segment_s) the
time from the segment's first reference beat S to

  tempo  - the published tempo (tick bpm) within ±4 % of the local reference and
           staying there for 2 s (the same truth as metrics.py tempo_strict),
  lock   - clock state `locked` for 2 s,
  ready  - max(tempo, lock),
  stable - metrics.py first stable swap (4 on-beat swaps, legal strides).

A segment is SLOW when stable is None or > 5 s. `cause` is the binding stage:
TEMPO (tempo right later than 5 s), SEARCH (tempo right but not locked by 5 s),
PHASE (tempo right and locked by 5 s, swaps off the beat — median signed offset of
the swaps seen in [ready, ready + 5 s], + = late), RATE (ready, < 4 swaps).
`breaks` replays metrics.first_stable up to the stable run (or S + 15 s) and
counts why each run reset: off_tempo (off-beat swap, published tempo wrong),
off_phase (off-beat swap, tempo right), stride (on-beat swap at a stride other
than 1/2/4), no_swaps; `break_cause` is the most frequent, `last_break` the last
(type:path). The lock state does not gate BarCadence swaps, so `breaks` is the
reading that decides; `cause` says which stage was late. References come from
corpus/ (or the rendered matrix condition), exactly as phone_eval.py.

    python tools/eval/startup.py eval/phone/<arm> --matrix base
    python tools/eval/startup.py eval/phone/<arm>_dP --dir ../crowd_dyn/eval/devreal_P --marker-at start
    python tools/eval/startup.py eval/<offline_arm> --offline      # tools/eval/eval.py --out (file clock)
"""
import argparse
import json
import sys
from collections import Counter
from pathlib import Path

import numpy as np
import soundfile as sf

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools/eval"))
sys.path.insert(0, str(ROOT / "tools/device"))
import metrics  # noqa: E402
import marker as sync  # noqa: E402
from tempo_sources import ratio_class  # noqa: E402

SUSTAIN_S = 2.0


def _first_sustained(rows, ok):
    """First t of a row with ok() true for every row in [t, t + SUSTAIN_S]."""
    for i, (t, e) in enumerate(rows):
        if not ok(e):
            continue
        j = i
        while j < len(rows) and rows[j][0] <= t + SUSTAIN_S and ok(rows[j][1]):
            j += 1
        if j == len(rows) or rows[j][0] > t + SUSTAIN_S:
            return t
    return None


def per_track(events, ref, scoring):
    th = scoring["thresholds"]
    m = metrics.compute(events, ref, scoring, deterministic=True)
    beats = np.array(ref["beats"], float)
    lat, tol, cap = th["display_latency_ms"] / 1000.0, th["on_beat_ms"] / 1000.0, th["latency_max_s"]
    out = []
    lats = {round(x["segment_start"], 3): x["latency_s"] for x in m["latencies"]}
    for s in ref["segments"]:
        if s["label"] != "pulse" or round(s["start"], 3) not in lats:
            continue
        b0 = beats[(beats >= s["start"]) & (beats < s["end"])]
        S = float(b0[0]) if len(b0) else s["start"]
        ticks = [(e["t"] / 1000.0, e) for e in events if e["why"] == "tick" and S <= e["t"] / 1000.0 < s["end"]]

        def tempo_ok(e):
            ibi = metrics.local_ibi(beats, e["t"] / 1000.0)
            return bool(ibi and e["bpm"] > 0 and abs(e["bpm"] * ibi / 60.0 - 1) <= th["tempo_tol"])
        t_tempo = _first_sustained(ticks, tempo_ok)
        t_lock = _first_sustained(ticks, lambda e: e["st"] == "locked")
        rel = (lambda t: None if t is None else round(t - S, 2))
        ready = None if t_tempo is None or t_lock is None else max(t_tempo, t_lock)
        stable = lats[round(s["start"], 3)]
        early = [e for t, e in ticks if t < S + cap]
        cls = Counter(ratio_class(e["bpm"], 60.0 / ibi) for e in early
                      if (ibi := metrics.local_ibi(beats, e["t"] / 1000.0)))
        st = Counter(e["st"] for e in early)
        # tmp rows (phone_eval --tempo-log): who was right in the first 5 s
        tmp = [e for e in events if e["why"] == "tmp" and S <= e["t"] / 1000.0 < S + cap]
        anyok = sum(any(ratio_class(e.get(d), 60.0 / ibi) == "1" for d in ("bex", "ioi", "bank", "nat", "per"))
                    for e in tmp if (ibi := metrics.local_ibi(beats, e["t"] / 1000.0)))
        w0 = ready if ready is not None else S
        sw = []
        for e in events:
            if not e["why"].startswith("swap:"):
                continue
            ts = e["t"] / 1000.0 + lat
            if w0 <= ts < min(w0 + cap, s["end"]):
                i = int(np.searchsorted(beats, ts))
                b = min(beats[max(0, i - 1):i + 1], key=lambda x: abs(x - ts))
                sw.append((ts - b, e["why"][5:]))
        offs = [o for o, _ in sw]
        on = sum(abs(o) <= tol for o in offs)
        first_swap = next((e["t"] / 1000.0 + lat - S for e in events
                           if e["why"].startswith("swap:") and S <= e["t"] / 1000.0 + lat < s["end"]), None)
        # Run breaks (mirror of metrics.first_stable) up to the stable run, or
        # S + 15 s: an off-beat swap with the published tempo wrong (off_tempo)
        # or right (off_phase), or an on-beat swap at an illegal stride (stride:
        # a missing or extra swap). The binding cause is the most frequent one.
        stop = S + (stable if stable is not None else 15.0)
        tk = [(t, e["bpm"]) for t, e in ticks]
        breaks, run_t, last = Counter(), None, None
        for e in events:
            if not e["why"].startswith("swap:"):
                continue
            ts = e["t"] / 1000.0 + lat
            if not (S <= ts < min(stop, s["end"])):
                continue
            if metrics.nearest(beats, ts) > tol:
                j = int(np.searchsorted([t for t, _ in tk], ts - lat)) - 1
                okt = j >= 0 and tempo_ok({"t": tk[j][0] * 1000, "bpm": tk[j][1]})
                last = ("off_phase" if okt else "off_tempo") + ":" + e["why"][5:]
                breaks[last.split(":")[0]] += 1
                run_t = None
                continue
            if run_t is not None:
                k = int(np.sum((beats > run_t + tol) & (beats <= ts + tol)))
                if k not in (1, 2, 4):
                    last = f"stride{k if k < 5 else '5+'}:" + e["why"][5:]
                    breaks["stride"] += 1
            run_t = ts
        if stable is None and not breaks:
            breaks["no_swaps"] += 1
        b_cause = max(breaks, key=lambda k: (breaks[k], last and last.startswith(k))) if breaks else None
        if stable is not None and stable <= cap:
            cause = "OK"
        elif t_tempo is None or t_tempo - S > cap:
            cause = "TEMPO" if (t_lock is not None and t_lock - S <= cap) or t_tempo is None or \
                (t_lock is not None and t_tempo >= t_lock) else "SEARCH"
        elif t_lock is None or t_lock - S > cap:
            cause = "SEARCH"
        elif len(sw) < 4:
            cause = "RATE"
        else:
            cause = "PHASE"
        out.append({
            "seg": round(s["start"], 1), "len": round(s["end"] - s["start"], 1), "stable": stable,
            "tempo": rel(t_tempo), "lock": rel(t_lock), "ready": rel(ready),
            "first_swap": None if first_swap is None else round(first_swap, 2), "cause": cause,
            "breaks": dict(breaks), "break_cause": "OK" if cause == "OK" else b_cause, "last_break": last,
            "pub5": dict(cls.most_common(3)), "st5": dict(st), "any5": round(anyok / len(tmp), 2) if tmp else None,
            "sw_n": len(sw), "sw_on": round(on / len(sw), 2) if sw else None,
            "sw_med_ms": round(float(np.median(offs)) * 1000) if offs else None,
            "sw_paths": dict(Counter(p for _, p in sw)),
        })
    return out


def _aligned(arm, args):
    """(name, shifted events, ref) for every track of a phone_eval arm (same alignment as phone_eval.py)."""
    from score_device import marker_lag  # noqa: E402
    job = json.loads((arm / ("out/job.json" if args.offline else "job.json")).read_text())
    if args.matrix:
        from matrix import CONDS, RENDER  # noqa: E402
        plan = ROOT / "eval/device_matrix" / args.matrix / "plan.json"
        collect = plan.exists() and json.loads(plan.read_text()).get("plan") == "collect"
    for t in job["tracks"]:
        name = t["name"]
        if args.offline:
            rd = ROOT / "corpus" / name
        elif args.matrix:
            track, cell = name.split("__")
            rd = (ROOT / "corpus" if collect else RENDER / CONDS[cell.split("_", 1)[1].split("_")[0]][0]) / track
        else:
            rd = ROOT / "corpus" / name
        p = Path(t["out"]) / "events.run1.jsonl"
        if not p.exists() or not (rd / "reference.json").exists():
            continue
        events = metrics.load_events(p)
        ref = json.loads((rd / "reference.json").read_text())
        if args.offline:
            yield name, events, ref
            continue
        marker_at = "end" if args.matrix else args.marker_at
        start = marker_lag(events, last=marker_at == "end")
        if start is None:
            continue
        lag = start - sf.info(rd / "audio.wav").duration if marker_at == "end" else start + sync.MARKER_S
        yield name, [{**e, "t": int(round(e["t"] - lag * 1000))} for e in events
                     if 0 <= e["t"] / 1000.0 - lag <= ref["duration_s"]], ref


def main():
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    ap = argparse.ArgumentParser()
    ap.add_argument("arm", type=Path)
    ap.add_argument("--matrix", default="")
    ap.add_argument("--dir", type=Path)
    ap.add_argument("--marker-at", choices=["end", "start"], default="end")
    ap.add_argument("--offline", action="store_true", help="tools/eval/eval.py output (events on the file clock)")
    ap.add_argument("--first", action="store_true", help="only the first pulse segment of each track (the T5 gate)")
    ap.add_argument("-v", action="store_true", help="one line per segment")
    a = ap.parse_args()
    _al = _aligned(a.arm, a)
    scoring = json.loads((ROOT / "tools/eval/scoring.json").read_text())
    res, causes, bcauses, rows = {}, Counter(), Counter(), []
    for name, ev, ref in _al:
        segs = per_track(ev, ref, scoring)
        if a.first:
            segs = segs[:1]
        res[name] = segs
        for s in segs:
            causes[s["cause"]] += 1
            bcauses[s["break_cause"]] += 1
            rows.append(s)
            if a.v:
                print(f"{name[:46]:46s} {s['seg']:6.1f} {s['cause']:6s} stable {s['stable']}  tempo {s['tempo']}"
                      f"  lock {s['lock']}  sw1 {s['first_swap']}  pub5 {s['pub5']}  any5 {s['any5']}"
                      f"  sw {s['sw_n']} on {s['sw_on']} med {s['sw_med_ms']} {s['sw_paths']}  breaks {s['breaks']} last {s['last_break']}")
    n = len(rows)
    st = [r["stable"] for r in rows]
    ok5 = sum(x is not None and x <= 5 for x in st)
    med = np.median([x if x is not None else 99 for x in st]) if st else None
    print(f"{a.arm.name}: segments {n}  stable<=5s {ok5} ({100 * ok5 / max(n, 1):.0f} %)  never {st.count(None)}"
          f"  median {med}  stage {dict(causes.most_common())}  breaks {dict(bcauses.most_common())}")
    for k in ("tempo", "lock", "ready", "first_swap"):
        v = [r[k] for r in rows if r[k] is not None]
        print(f"  {k:10s} p25/50/75 {np.percentile(v, 25):.1f}/{np.median(v):.1f}/{np.percentile(v, 75):.1f}"
              f"  never {sum(r[k] is None for r in rows)}" if v else f"  {k}: none")
    ph = [r for r in rows if r["cause"] == "PHASE"]
    if ph:
        meds = [r["sw_med_ms"] for r in ph]
        print(f"  PHASE: median offset p25/50/75 {np.percentile(meds, 25):.0f}/{np.median(meds):.0f}/"
              f"{np.percentile(meds, 75):.0f} ms, late {sum(x > 0 for x in meds)} early {sum(x < 0 for x in meds)}"
              f", on-share median {np.median([r['sw_on'] for r in ph]):.2f}")
    tp = [r for r in rows if r["cause"] == "TEMPO"]
    if tp:
        c = Counter(max(r["pub5"], key=r["pub5"].get) if r["pub5"] else "none" for r in tp)
        print(f"  TEMPO: published class in the first 5 s {dict(c.most_common())}, any detector right"
              f" median {np.median([r['any5'] for r in tp if r['any5'] is not None] or [0]):.2f}")
    (a.arm / "startup.json").write_text(json.dumps(res, indent=1), encoding="utf-8")


if __name__ == "__main__":
    main()
