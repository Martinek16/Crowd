"""Stops, changes without a beat, double tempo and Flash (issue-177).
python tools/eval/test_metrics_stops.py"""
import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))
import metrics  # noqa: E402
import shows  # noqa: E402

SC = json.loads((Path(__file__).parent / "scoring.json").read_text())
LAT = SC["thresholds"]["display_latency_ms"]
REF = {"beats": [i * 0.5 for i in range(80)], "duration_s": 100, "segments": [
    {"start": 0, "end": 40, "label": "pulse"},
    {"start": 40, "end": 100, "label": "no_pulse"}]}


def ev(seen_s, why, **more):
    return {"t": int(round(seen_s * 1000 - LAT)), "why": why, "bpm": 240, "c": 0, **more}


# Swaps each second, one 10 s hole in the music, three in the talk after it.
swaps = [ev(t, "swap:bl") for t in [*range(0, 20), *range(29, 40), 45, 50, 75]]
ticks = [ev(t, "tick", b=0.5) for t in range(10, 20)]  # 240 shown, 120 in the file
m = metrics.compute(swaps + ticks, REF, SC, deterministic=True)
assert m["pulse_stops"] == 1 and abs(m["pulse_stop_s"] - 10) < 0.05, m
assert m["no_pulse_changes"] == 3 and m["after_music_changes"] == 2 and m["after_music_parts"] == 1, m
assert m["tempo_double_share"] == 1.0 and m["tempo_half_share"] == 0.0 and m["tempo_ticks"] == 10, m

# Flash: on each beat to 20 s, dark and unchanged until 40 s, on for 2 s of talk.
torch = [ev(i * 0.5 + d, "torch", on=on) for i in range(40) for d, on in ((0.0, 1), (0.2, 0))]
torch += [ev(50, "torch", on=1), ev(52, "torch", on=0)]
f = metrics.compute_flash(torch, REF, SC)
assert f["steady_share"] == 1.0 and abs(f["offset_ms"] + LAT) < 2 and f["max_ons_per_s"] == 2, f
assert f["stops"] == 1 and abs(f["stop_s"] - 20.3) < 0.05 + LAT / 1000, f
assert f["no_pulse_ons"] == 1 and abs(f["no_pulse_lit_s"] - 2) < 0.05, f

# The replay of a real show: a hole in loud sound is a stop, one in quiet is not.
loud = [(t * 1000, 0.2 if t < 60 else 0.01) for t in range(100)]
run = {"changes": [(t * 1000, "bl") for t in [*range(0, 20), *range(30, 60)]],
       "tempo": [(t * 1000, 154 if t < 50 else 77) for t in range(100)]}
s = shows.measure(run, loud, [{"name": "piano", "from": 0, "to": 100, "bpm": 77, "note": ""}])
assert s["loud_stops"] == 1 and s["loud_stop_s"] == 11.0, s
assert s["tempo"]["piano"]["double"] == 0.5 and s["tempo"]["piano"]["right"] == 0.5, s
print("ok")
