"""pulse_max_hold_s at segment edges.  python tools/eval/test_metrics_hold.py"""
import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))
import metrics  # noqa: E402

SC = json.loads((Path(__file__).parent / "scoring.json").read_text())
REF = {"beats": [i * 0.5 for i in range(200)], "duration_s": 100, "segments": [
    {"start": 0, "end": 40, "label": "pulse"},
    {"start": 40, "end": 80, "label": "pulse"},
    {"start": 80, "end": 100, "label": "no_pulse"}]}


def hold(swaps_s):
    lat = SC["thresholds"]["display_latency_ms"]
    ev = [{"t": int(t * 1000 - lat), "why": "swap:bl", "bpm": 120, "c": 0} for t in swaps_s]
    return metrics.compute(ev, REF, SC, deterministic=True)["pulse_max_hold_s"]


# A hold across the pulse/pulse boundary is one hold (36 -> 45 s), not two short ones.
assert abs(hold([6 + i * 0.5 for i in range(61)] + [45 + i * 0.5 for i in range(70)]) - 9.0) < 0.1
# A hold already running when the start-up budget ends counts from its last swap.
assert abs(hold([1, 12] + [12.5 + i * 0.5 for i in range(130)]) - 11.0) < 0.1
# Swapping every half beat: no hold beyond one gap.
assert hold([5 + i * 0.5 for i in range(150)]) <= 0.6
print("ok")
