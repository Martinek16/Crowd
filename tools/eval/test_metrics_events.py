"""eventless_share: swaps without a musical event.  python tools/eval/test_metrics_events.py"""
import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))
import metrics  # noqa: E402

SC = json.loads((Path(__file__).parent / "scoring.json").read_text())
EVENTS = [10.0 + 2.0 * i for i in range(20)]           # a chord every 2 s, 10-48 s
REF = {"beats": [i * 0.5 for i in range(120)], "duration_s": 60, "events": EVENTS,
       "segments": [{"start": 0, "end": 60, "label": "no_pulse"}]}


def run(swaps_s):
    lat = SC["thresholds"]["display_latency_ms"]
    ev = [{"t": int(t * 1000 - lat), "why": "swap:bl", "bpm": 120, "c": 0} for t in swaps_s]
    return metrics.compute(ev, REF, SC, deterministic=True)


# Swaps 150 ms after each chord (an onset-driven swap): none eventless.
m = run([e + 0.15 for e in EVENTS])
assert m["eventless_swaps"] == 0 and m["np_swaps_per_event"] == 1.0, m
# A flywheel every 0.5 s through the chords: most are eventless, near chance.
m = run([10.0 + 0.5 * i + 0.25 for i in range(80)])
assert m["eventless_share"] > 0.7, m
assert abs(m["eventless_share"] - m["eventless_chance"]) < 0.15, m
# A swap 400 ms BEFORE its chord does not count as caused by it.
assert run([e - 0.4 for e in EVENTS])["eventless_swaps"] == len(EVENTS)
# Tracks without `events` report nothing.
ref = {k: v for k, v in REF.items() if k != "events"}
assert "eventless_share" not in metrics.compute([], ref, SC, deterministic=True)
print("ok")
