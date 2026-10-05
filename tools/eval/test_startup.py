"""startup.per_track break classification (issue-20).  python tools/eval/test_startup.py"""
import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))
import startup  # noqa: E402

SC = json.loads((Path(__file__).parent / "scoring.json").read_text())
LAT = SC["thresholds"]["display_latency_ms"]
REF = {"beats": [i * 0.5 for i in range(80)], "duration_s": 40,          # 120 BPM, beat 0 at 0 s
       "segments": [{"start": 0, "end": 40, "label": "pulse"}]}


def run(swaps, bpm_at):
    """swaps: seen times (s); bpm_at(t) = published tempo on the 100 ms tick rows."""
    ev = [{"t": int(t * 100), "why": "tick", "bpm": bpm_at(t / 10), "st": "locked", "c": 0, "b": 0.5, "rms": 0.1}
          for t in range(400)]
    ev += [{"t": int(t * 1000 - LAT), "why": "swap:bl", "bpm": bpm_at(t), "st": "locked", "c": 0} for t in swaps]
    ev.sort(key=lambda e: e["t"])
    return startup.per_track(ev, REF, SC)[0]


# 128 BPM published until 3 s (wrong), then 120: two off-beat swaps at the wrong
# tempo, two off-beat at the right one, then every beat from 6 s -> stable at 6.
s = run([0.25, 1.25, 3.25, 4.25] + [6 + 0.5 * i for i in range(8)], lambda t: 128 if t < 3 else 120)
assert s["stable"] == 6.0, s
assert s["breaks"] == {"off_tempo": 2, "off_phase": 2}, s
assert s["last_break"] == "off_phase:bl" and s["break_cause"] == "off_phase", s   # tie -> the last one
assert s["tempo"] == 3.0 and s["lock"] == 0.0, s
# On-beat from 0.5 s but every third beat (stride 3 is illegal): stride breaks, never stable.
s = run([0.5 + 1.5 * i for i in range(20)], lambda t: 120)
assert s["stable"] is None and s["break_cause"] == "stride" and s["last_break"].startswith("stride3"), s
# Silent segment: no swaps at all.
s = run([], lambda t: 120)
assert s["stable"] is None and s["breaks"] == {"no_swaps": 1}, s
# On-beat every beat from the first beat: OK at 0.
s = run([0.5 * i for i in range(10)], lambda t: 120)
assert s["stable"] == 0.0 and s["cause"] == "OK" and s["break_cause"] == "OK", s
print("ok")
