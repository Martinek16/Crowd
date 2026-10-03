"""The Dart pipeline on what a PHONE heard: native feature traces recorded during
`make device-test` with TRACE=1, replayed with any config and scored against the
corpus reference — real room, real mic, real AutoGain, but offline, deterministic
and with no speaker. Only Dart-side config can be varied (the native features are
already in the trace).

    python tools/eval/phone_eval.py --dir eval/device_trace --name base
    python tools/eval/phone_eval.py --dir ../crowd_dyn/eval/devreal_P --marker-at start --set calm_enabled=1 --name calm

Alignment: the replayed show log carries the sync marker's clicks in its tick rows
(tools/device/score_device.marker_lag), exactly as the phone's own log does.
"""
import argparse
import json
import subprocess
import sys
from pathlib import Path

import numpy as np
import soundfile as sf

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools/eval"))
sys.path.insert(0, str(ROOT / "tools/device"))
import metrics  # noqa: E402
import marker as sync  # noqa: E402
from eval import java_env, default_config, IS_WIN  # noqa: E402
from field_eval import normalise  # noqa: E402
from score_device import marker_lag  # noqa: E402


def main():
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    ap = argparse.ArgumentParser()
    ap.add_argument("--dir", type=Path, required=True, help="folder with <track>.trace.jsonl")
    ap.add_argument("--corpus", type=Path, default=ROOT / "corpus")
    ap.add_argument("--marker-at", choices=["end", "start"], default="end")
    ap.add_argument("--set", action="append", default=[], metavar="KEY=VALUE")
    ap.add_argument("--name", default="base")
    a = ap.parse_args()
    cfg = json.loads(default_config().read_text())["merged"]
    for kv in a.set:
        k, v = kv.split("=", 1)
        cfg[k] = json.loads(v)
    out = ROOT / "eval/phone" / a.name
    tracks = []
    for src in sorted(a.dir.glob("*.trace.jsonl")):
        name = src.name.split(".")[0]
        if not (a.corpus / name / "reference.json").exists():
            continue
        tr = ROOT / "eval/phone/traces" / a.dir.name / f"{name}.jsonl"
        normalise(src, tr)
        tracks.append({"name": name, "trace": str(tr), "out": str(out / name)})
    if not tracks:
        raise SystemExit(f"no traces with a reference in {a.dir}")
    harness = ROOT / "tools/jvm-harness/build/install/jvm-harness/bin" / ("jvm-harness.bat" if IS_WIN else "jvm-harness")
    job = {"config": cfg, "harness": str(harness), "cfg_delay_ms": 700, "runs": 1, "clock": "audio", "tracks": tracks}
    out.mkdir(parents=True, exist_ok=True)
    (out / "job.json").write_text(json.dumps(job), encoding="utf-8")
    r = subprocess.run(["flutter", "test", "tools/eval/run_eval.dart"], cwd=ROOT, shell=IS_WIN,
                       env={**java_env(), "EVAL_JOB": str(out / "job.json")}, capture_output=True, text=True)
    if r.returncode != 0:
        raise SystemExit(r.stdout[-2000:] + r.stderr[-2000:])
    scoring = json.loads((ROOT / "tools/eval/scoring.json").read_text())
    res = {}
    for t in tracks:
        events = metrics.load_events(Path(t["out"]) / "events.run1.jsonl")
        ref = json.loads((a.corpus / t["name"] / "reference.json").read_text())
        start = marker_lag(events, last=a.marker_at == "end")
        if start is None:
            print(f"  {t['name']:36s} marker not found")
            continue
        dur = sf.info(a.corpus / t["name"] / "audio.wav").duration
        lag = start - dur if a.marker_at == "end" else start + sync.MARKER_S
        shifted = [{**e, "t": int(round(e["t"] - lag * 1000))} for e in events
                   if 0 <= e["t"] / 1000.0 - lag <= ref["duration_s"]]
        m = metrics.compute(shifted, ref, scoring, deterministic=True)
        comp, score = metrics.score(m, scoring)
        g = metrics.gates(m, scoring)
        g.pop("deterministic", None)
        res[t["name"]] = {"score": score, "status": "PASS" if all(g.values()) else "FAIL", "gates": g,
                          "components": comp, "metrics": m}
        failed = [k for k, ok in g.items() if not ok]
        print(f"  {t['name']:36s} {score:6.2f}  {res[t['name']]['status']}"
              f"{'  (' + ', '.join(failed) + ')' if failed else ''}  off {m.get('swap_offset_ms')} ms"
              f" in1/8 {m.get('swap_in_eighth_share')}  np_viol {m.get('no_pulse_violations')}")
    if res:
        print(f"TOTAL {np.mean([x['score'] for x in res.values()]):.2f}  "
              f"FAIL {sum(x['status'] == 'FAIL' for x in res.values())}/{len(res)}  -> {out / 'score.json'}")
    (out / "score.json").write_text(json.dumps({"set": a.set, "dir": str(a.dir), "tracks": res}, indent=1),
                                    encoding="utf-8")


if __name__ == "__main__":
    main()
