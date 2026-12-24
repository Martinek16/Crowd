"""Many config arms on the phone field traces at once (work/issue-92.md).

    python tools/eval/sweep.py arms.json --name s1 [--jobs 6] [--traces "tools/results/*.golden.jsonl"]

arms.json: {"base": {}, "nsj": {"bph_no_stale_jump": 1, "bank_veto_cooldown_ms": 10000}, ...}
Every arm runs every trace through the real Dart pipeline (run_eval.dart, per-track `set`), split
over --jobs parallel flutter processes. Per arm it prints field_eval's measures (swaps/min, on-grid,
holds > 5 s, rate changes) plus tempo flicker: published-bpm jumps > 15 %, returns to the previous
tempo within 10 s, octave and 3:2/4:3 jumps. Results: eval/sweep/<name>/summary.json.
"""
import argparse
import json
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools/eval"))
from eval import java_env, default_config, load_config, IS_WIN  # noqa: E402
from field_eval import normalise, measure  # noqa: E402


def flicker(events):
    pts = [(e["t"], e["bpm"]) for e in events if isinstance(e.get("bpm"), (int, float)) and e["bpm"] > 0]
    jumps, last = [], pts[0][1] if pts else 0
    for t, b in pts[1:]:
        if abs(b / last - 1) > 0.15:
            jumps.append((t, last, b))
        last = b
    ratio = lambda a, b: max(a, b) / min(a, b)
    return {
        "jumps": len(jumps),
        "returns": sum(1 for a, c in zip(jumps, jumps[1:]) if abs(c[2] / a[1] - 1) <= 0.04 and c[0] - a[0] <= 10000),
        "octave": sum(1 for _, a, b in jumps if abs(ratio(a, b) / 2 - 1) <= 0.04),
        "r32_43": sum(1 for _, a, b in jumps if any(abs(ratio(a, b) / m - 1) <= 0.04 for m in (1.5, 4 / 3))),
    }


def main():
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    ap = argparse.ArgumentParser()
    ap.add_argument("arms", type=Path)
    ap.add_argument("--name", required=True)
    ap.add_argument("--jobs", type=int, default=6)
    ap.add_argument("--traces", default="tools/results/*.golden.jsonl")
    a = ap.parse_args()
    arms = json.loads(a.arms.read_text(encoding="utf-8"))
    cfg = load_config(default_config())["merged"]
    out = ROOT / "eval/sweep" / a.name
    traces = []
    for src in sorted(ROOT.glob(a.traces)):
        name = src.name.split(".")[0]
        tr = ROOT / "eval/field/traces" / f"{name}.jsonl"
        normalise(src, tr)
        traces.append((name, str(tr)))
    if not traces:
        raise SystemExit("no field traces")
    tracks = [{"name": f"{arm}/{n}", "trace": tr, "out": str(out / arm / n), "set": over}
              for arm, over in arms.items() for n, tr in traces]
    harness = ROOT / "tools/jvm-harness/build/install/jvm-harness/bin" / ("jvm-harness.bat" if IS_WIN else "jvm-harness")
    out.mkdir(parents=True, exist_ok=True)
    procs = []
    for i in range(a.jobs):
        part = tracks[i::a.jobs]
        if not part:
            continue
        job = out / f"job{i}.json"
        job.write_text(json.dumps({"config": cfg, "harness": str(harness), "cfg_delay_ms": 700, "runs": 1,
                                   "clock": "audio", "tracks": part}), encoding="utf-8")
        procs.append(subprocess.Popen(["flutter", "test", "tools/eval/run_eval.dart"], cwd=ROOT, shell=IS_WIN,
                                      env={**java_env(), "EVAL_JOB": str(job)},
                                      stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True))
    for p in procs:
        log = p.communicate()[0]
        if p.returncode != 0:
            raise SystemExit(log[-3000:])
    summary = {}
    for arm in arms:
        tot = {"music_min": 0.0, "swaps": 0.0, "on": 0.0, "holds_5s": 0, "longest_hold_s": 0.0, "rate_changes": 0.0,
               "jumps": 0, "returns": 0, "octave": 0, "r32_43": 0}
        for n, _ in traces:
            ev = [json.loads(l) for l in (out / arm / n / "events.run1.jsonl").read_text(encoding="utf-8").splitlines() if l.strip()]
            m, f = measure(ev), flicker(ev)
            mm = m.get("music_min") or 0
            tot["music_min"] += mm
            tot["swaps"] += (m.get("swaps_min") or 0) * mm
            tot["on"] += (m.get("on_grid") or 0) * mm
            tot["rate_changes"] += (m.get("rate_changes_min") or 0) * mm
            tot["holds_5s"] += m.get("holds_5s", 0)
            tot["longest_hold_s"] = max(tot["longest_hold_s"], m.get("longest_hold_s", 0))
            for k in f:
                tot[k] += f[k]
        mm = tot["music_min"] or 1
        s = {"swaps_min": round(tot["swaps"] / mm, 1), "on_grid": round(tot["on"] / mm, 4),
             "rate_changes_min": round(tot["rate_changes"] / mm, 3), "holds_5s": tot["holds_5s"],
             "longest_hold_s": tot["longest_hold_s"], "jumps_h": round(tot["jumps"] * 60 / mm, 1),
             "returns": tot["returns"], "octave": tot["octave"], "r32_43": tot["r32_43"], "jumps": tot["jumps"]}
        summary[arm] = s
        print(f"{arm:18s} " + "  ".join(f"{k} {v}" for k, v in s.items()))
    (out / "summary.json").write_text(json.dumps(summary, indent=1), encoding="utf-8")


if __name__ == "__main__":
    main()
