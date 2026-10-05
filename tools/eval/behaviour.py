"""What the owner sees, per reference section, from a phone_eval replay (owner 2026-10-04: "not
numbers — calm when there is no beat, follow the music's tempo, not too many changes, consistent
within the same part, like concert lights").

    python tools/eval/behaviour.py <replay name> [--marker-at end|start]

Per track, for `pulse` and `no_pulse` sections (2 s settle at each section start):
  swaps/min   colour changes per minute the viewer sees
  per beat    swaps per reference beat (pulse only; 0.5 = every 2nd beat)
  steady      share of consecutive swap gaps that repeat the section's most common gap (+-15 %):
              1.0 = one regular pattern, low = the rate keeps changing
  changes/min how often the gap jumps to a different class (1, 2, 4 beats or other)
"""
import argparse
import json
import sys
from collections import Counter
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools/eval"))
sys.path.insert(0, str(ROOT / "tools/device"))
import metrics  # noqa: E402
from score_device import marker_lag  # noqa: E402
import soundfile as sf  # noqa: E402

SETTLE_S = 2.0


def ref_for(name):
    track = name.split("__")[0]
    d = ROOT / "corpus" / track
    return track, json.loads((d / "reference.json").read_text()), sf.info(d / "audio.wav").duration


def calm_share(calm_ev, a, b):
    """Share of [a, b) in the calm path, from calm_on / calm_off rows (None: calm never ran)."""
    if not calm_ev:
        return None
    state, t0, on = calm_ev[0][1] == "calm_off", a, 0.0   # calm_start: calm until the first calm_off
    for t, why in calm_ev:
        if t >= b:
            break
        if t > t0 and state:
            on += min(t, b) - max(t0, a) if t > a else 0
        t0, state = max(t, a), why == "calm_on"
    if state:
        on += b - max(t0, a)
    return round(on / (b - a), 2)


def section_stats(sw, beats, a, b, label, calm_ev=None):
    s = [t for t in sw if a + SETTLE_S <= t < b]
    dur = max(1e-9, b - a - SETTLE_S)
    out = {"label": label, "dur": round(dur, 1), "swaps": len(s), "per_min": round(60 * len(s) / dur, 1)}
    edges = [a + SETTLE_S] + s + [b]
    out["max_gap"] = round(float(np.max(np.diff(edges))), 1)
    cs = calm_share(calm_ev, a + SETTLE_S, b)
    if cs is not None:
        out["calm"] = cs
    if label == "pulse" and len(beats) > 2:
        nb = np.sum((beats >= a + SETTLE_S) & (beats < b))
        out["per_beat"] = round(len(s) / nb, 2) if nb else None
        per = np.median(np.diff(beats[(beats >= a) & (beats < b)])) if nb > 2 else np.median(np.diff(beats))
    else:
        per = None
    gaps = np.diff(s)
    if len(gaps) >= 3:
        mode = Counter(np.round(gaps, 1)).most_common(1)[0][0]
        out["steady"] = round(float(np.mean(np.abs(gaps - mode) <= 0.15 * mode)), 2)
        if per:
            cls = [min((1, 2, 4), key=lambda k: abs(g / per - k)) if min(abs(g / per - k) for k in (1, 2, 4)) < 0.25 else 0
                   for g in gaps]
            out["changes_min"] = round(60 * sum(x != y for x, y in zip(cls, cls[1:])) / dur, 1)
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("name")
    ap.add_argument("--marker-at", choices=["end", "start"], default="end")
    a = ap.parse_args()
    rows = []
    for evp in sorted((ROOT / "eval/phone" / a.name).glob("*/events.run1.jsonl")):
        name = evp.parent.name
        track, ref, dur = ref_for(name)
        ev = metrics.load_events(evp)
        start = marker_lag(ev, last=(a.marker_at == "end"))
        if start is None:
            print(f"{name}: no marker")
            continue
        lag = start - dur if a.marker_at == "end" else start
        sw = sorted(e["t"] / 1000 - lag for e in ev if e["why"].startswith("swap:"))
        beats = np.asarray(ref["beats"], float)
        calm_ev = [(e["t"] / 1000 - lag, e["why"]) for e in ev if e["why"] in ("calm_on", "calm_off")]
        secs = [section_stats(sw, beats, s["start"], s["end"], s["label"], calm_ev) for s in ref["segments"]
                if s["end"] - s["start"] > SETTLE_S + 3]
        rows.append((track, secs))
    agg = {"pulse": [], "no_pulse": []}
    for track, secs in rows:
        print(track)
        for s in secs:
            agg.setdefault(s["label"], []).append(s)
            extra = " ".join(f"{k} {s[k]}" for k in ("per_beat", "steady", "changes_min", "calm", "max_gap") if s.get(k) is not None)
            print(f"   {s['label']:9} {s['dur']:6.1f} s  swaps/min {s['per_min']:6.1f}  {extra}")
    for lab, ss in agg.items():
        if not ss:
            continue
        w = np.array([s["dur"] for s in ss])
        f = lambda k: np.average([s[k] for s in ss if s.get(k) is not None],
                                 weights=[s["dur"] for s in ss if s.get(k) is not None]) if any(s.get(k) is not None for s in ss) else float("nan")
        print(f"ALL {lab:9} {w.sum():7.0f} s  swaps/min {f('per_min'):5.1f}  per_beat {f('per_beat'):.2f}  "
              f"steady {f('steady'):.2f}  changes/min {f('changes_min'):.1f}  calm {f('calm'):.2f}  "
              f"longest hold {max(s['max_gap'] for s in ss):.1f} s, holds > 5 s: {sum(s['max_gap'] > 5 for s in ss)}")


if __name__ == "__main__":
    main()
