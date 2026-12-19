"""end_tails / np_rate_ratio (issue-140).  python tools/eval/test_metrics_tail.py"""
import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))
import metrics  # noqa: E402

SC = json.loads((Path(__file__).parent / "scoring.json").read_text())
# 120 BPM beats only in the pulse part (0-40 s), then 20 s without a beat.
REF = {"beats": [i * 0.5 for i in range(80)], "duration_s": 60, "segments": [
    {"start": 0, "end": 40, "label": "pulse"},
    {"start": 40, "end": 60, "label": "no_pulse"}]}
LAST = 39.5


def run(swaps_s):
    lat = SC["thresholds"]["display_latency_ms"]
    ev = [{"t": int(round(t * 1000 - lat)), "why": "swap:bl", "bpm": 120, "c": 0} for t in swaps_s]
    return metrics.compute(ev, REF, SC, deterministic=True)


every_beat = [i * 0.5 for i in range(80)]

# Stops on the last beat: no tail.
m = run(every_beat)
assert m["end_tail_swaps"] == 0 and m["end_tails"][0]["last_swap_after_s"] == 0.0, m["end_tails"]
assert m["np_rate_ratio"] == 0.0, m["np_rate_ratio"]

# Keeps swapping on the flywheel after the music stopped: 3 swaps, last 3 s after.
m = run(every_beat + [LAST + 1.0, LAST + 2.0, LAST + 3.0])
assert m["end_tail_swaps"] == 3 and abs(m["end_tails"][0]["last_swap_after_s"] - 3.0) < 0.02, m["end_tails"]

# A swap a hair after the last beat (inside half a beat) is still that beat, not a tail.
m = run(every_beat[:-1] + [LAST + 0.2])
assert m["end_tail_swaps"] == 0, m["end_tails"]

# A swap beyond the window is not counted in the tail.
m = run(every_beat + [LAST + metrics.END_TAIL_WINDOW_S + 1.0])
assert m["end_tail_swaps"] == 0, m["end_tails"]

# Same rate with and without a beat -> ratio 1 (the field picture on 167).
m = run(every_beat + [40 + i * 0.5 for i in range(40)])
assert abs(m["np_rate_ratio"] - 1.0) < 0.06, m["np_rate_ratio"]

# No pulse -> no_pulse transition at all: no tails, metric None.
m = metrics.compute([], {"beats": [], "duration_s": 30, "segments": [
    {"start": 0, "end": 30, "label": "no_pulse"}]}, SC, deterministic=True)
assert m["end_tails"] == [] and m["end_tail_swaps"] is None
print("ok")
